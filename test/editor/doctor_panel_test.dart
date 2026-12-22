import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/doctor.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/editor/hub/template_manifest.dart';
import 'package:ember_engine/editor/panels/doctor_panel.dart';
import 'package:ember_engine/editor/project_session.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/subsystems/two_d/sprite_animator.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/combat/combat.dart';
import 'package:ember_engine/subsystems/two_d/door.dart';
import 'package:ember_engine/subsystems/two_d/flame_components.dart';
import 'package:ember_engine/subsystems/ui/ui_widgets.dart';

DiagnosticReportItem item(List<DiagnosticReportItem> items, String title) => items.firstWhere((i) => i.title == title);

Future<List<DiagnosticReportItem>> check(EmberProject p, {bool unsaved = false, Set<String> presentAssets = const {}}) =>
    ProjectDoctor.run(
      DoctorInput.fromContent(ProjectSession.contentOf(p), hasUnsavedChanges: unsaved),
      checkExports: false,
      assetExists: (path) async => presentAssets.contains(path) || path.startsWith('assets/templates/'),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    registerAllSubsystems();
    EmberScripts.instance.loadAll(const {});
    GameValues.instance.set([]);
  });

  test('a fresh template project passes every check', () async {
    final project = TemplateCatalog.getByType(ProjectTemplateType.siege).createProject(name: 'Doctor Siege');
    final items = await check(project);
    for (final i in items.where((i) => i.status != HealthStatus.info)) {
      expect(i.status, HealthStatus.passed, reason: '${i.title}: ${i.details}');
    }
    expect(ProjectDoctor.score(items), 1.0);
  });

  test('finds real problems: script errors, missing scripts, broken scene links, missing files, unsaved work', () async {
    final scene = EmberScene(name: 'Main')
      ..addEntity(EmberEntity(name: 'Hero')
        ..addComponent(Transform2DComponent(position: Vector2.zero()))
        ..addComponent(FlameSpriteComponent(assetPath: 'assets/sprites/hero.png'))
        ..addComponent(ScriptComponent(scriptName: 'ghost.ember')))
      ..addEntity(EmberEntity(name: 'Exit')
        ..addComponent(Transform2DComponent(position: Vector2.zero()))
        ..addComponent(DoorComponent(targetLevel: 'Level 9')))
      ..addEntity(EmberEntity(name: 'Play')..addComponent(UIButtonComponent(action: 'level:Bonus')));
    final project = EmberProject(id: 'p', name: 'Broken', defaultSceneName: 'Main')
      ..scenes['Main'] = scene
      ..scripts['hero.ember'] = 'void onUpdate(dt) {\n  self.x += \n}'
      ..scripts['old.dart'] = 'class Old {}'
      ..scripts['menu.ember'] = 'void onStart() { loadLevel("Credits"); }';

    final items = await check(project, unsaved: true);
    final compile = item(items, 'Scripts compile');
    expect(compile.status, HealthStatus.failed);
    expect(compile.details, contains('hero.ember:'), reason: 'names the file and line');
    expect(item(items, 'Dart note files').status, HealthStatus.warning);
    expect(item(items, 'Script Components').details, contains('ghost.ember'));
    final links = item(items, 'Scene links');
    expect(links.status, HealthStatus.failed);
    expect(links.details, allOf(contains('Level 9'), contains('Bonus'), contains('Credits')));
    final assets = item(items, 'Images and sounds');
    expect(assets.status, HealthStatus.failed);
    expect(assets.details, contains('assets/sprites/hero.png'));
    expect(item(items, 'Saved').status, HealthStatus.warning);
    expect(ProjectDoctor.score(items), lessThan(0.5));

    // Once fixed, the same checks pass
    project.scripts['hero.ember'] = 'void onUpdate(dt) { self.x += 1; }';
    project.scripts.remove('old.dart');
    project.scripts['ghost.ember'] = 'var x = 1;';
    project.scripts['menu.ember'] = 'void onStart() { loadLevel("Main"); }';
    scene.findByName('Exit')!.getComponent<DoorComponent>()!.targetLevel = 'Main';
    scene.findByName('Play')!.getComponent<UIButtonComponent>()!.action = 'level:Main';
    final fixed = await check(project, presentAssets: {'assets/sprites/hero.png'});
    for (final i in fixed.where((i) => i.status != HealthStatus.info)) {
      expect(i.status, HealthStatus.passed, reason: '${i.title}: ${i.details}');
    }
  });

  test('the placeholder sprite of a new entity is not reported as a missing file', () async {
    final project = EmberProject(id: 'p', name: 'Blank', defaultSceneName: 'Main')
      ..scenes['Main'] = (EmberScene(name: 'Main')..addEntity(EmberEntity(name: 'Box')..addComponent(FlameSpriteComponent())));
    expect(item(await check(project), 'Images and sounds').status, HealthStatus.passed);
  });

  testWidgets('the dialog shows the checks, a fix button, and re-checks after saving', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final project = TemplateCatalog.getByType(ProjectTemplateType.flappy).createProject(name: 'Doctor Dialog');
    var unsaved = true;
    var saves = 0;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => ElevatedButton(
            onPressed: () => EmberDoctorDialog.show(ctx,
                project: project,
                hasUnsavedChanges: () => unsaved,
                onSave: () async {
                  saves++;
                  unsaved = false;
                },
                checkExports: false),
            child: const Text('Open Doctor'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open Doctor'));
    await tester.pumpAndSettle();

    expect(find.text('Ember Doctor'), findsOneWidget);
    expect(find.text('Scripts compile'), findsOneWidget);
    expect(find.text('Images and sounds'), findsOneWidget);
    expect(find.textContaining('checks passed'), findsOneWidget);
    expect(find.text('Save now'), findsOneWidget);

    await tester.tap(find.text('Save now'));
    await tester.pumpAndSettle();
    expect(saves, 1);
    expect(find.text('Save now'), findsNothing, reason: 'checked again after saving');
    expect(find.textContaining('All changes saved'), findsOneWidget);

    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(EmberDoctorDialog), findsNothing);
  });

  group('6. Add Health', () {
    EmberProject hurtProject() {
      final hurt = RowsDoc()
        ..rows.add(EventRow(id: 'r1', event: BlockUse(id: 'b1', blockId: 'event.frame'), actions: [
          BlockUse(id: 'b2', blockId: 'act.damage', args: {'who': 'self'}),
        ]));
      final p = EmberProject(id: 'h', name: 'Hurt', renderPipeline: RenderPipelineMode.twoD, defaultSceneName: 'Main')
        ..scripts['Hurt.rows'] = hurt.toJsonText()
        ..scripts['Hurt.rows.ember'] = generateRows(hurt, logicName: 'Hurt', gameValues: const []).source;
      p.scenes['Main'] = EmberScene(name: 'Main')
        ..addEntity(EmberEntity(name: 'Box')
          ..addComponent(Transform2DComponent(position: Vector2.zero()))
          ..addComponent(ScriptComponent(scriptName: 'Hurt.rows.ember')));
      return p;
    }

    Future<void> openDoctor(WidgetTester tester, EmberProject p, {Map<String, dynamic> Function()? content}) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      EmberEngine.instance.stop();
      EmberEngine.instance.loadScene(EmberScene(name: 'Elsewhere'));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => EmberDoctorDialog.show(ctx, project: p, content: content, checkExports: false),
              child: const Text('Open Doctor'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open Doctor'));
      await tester.pumpAndSettle();
    }

    testWidgets('says how many objects got Health', (tester) async {
      final p = hurtProject();
      await openDoctor(tester, p);
      await tester.tap(find.text('Add Health'));
      await tester.pumpAndSettle();
      expect(find.text('Added Health to 1 object.'), findsOneWidget);
      expect(p.scenes['Main']!.findByName('Box')!.hasComponent<HealthComponent>(), isTrue);
    });

    testWidgets('says so when there was nothing it could add Health to', (tester) async {
      final p = hurtProject();
      // The Doctor sees an object the project's scenes don't have (an unsaved scene).
      final content = ProjectSession.contentOf(p);
      final scenes = Map<String, dynamic>.of(content['scenes'] as Map<String, dynamic>);
      scenes['Draft'] = (EmberScene(name: 'Draft')
            ..addEntity(EmberEntity(name: 'Ghost')
              ..addComponent(Transform2DComponent(position: Vector2.zero()))
              ..addComponent(ScriptComponent(scriptName: 'Hurt.rows.ember'))))
          .toJson();
      p.scenes['Main']!.findByName('Box')!.addComponent(HealthComponent());
      content['scenes'] = scenes..['Main'] = p.scenes['Main']!.toJson();
      await openDoctor(tester, p, content: () => content);
      await tester.tap(find.text('Add Health'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing to add Health to — open the scene and add it in the Inspector.'), findsOneWidget);
    });
  });

  group('logic checks', () {
    late EmberProject p;
    late EmberScene scene;
    late EmberEntity coin;

    /// A project whose "Coin" object uses Coin.rows with one row: When [event] → Do [action].
    void logic(BlockUse event, List<BlockUse> actions) {
      scene = EmberScene(name: 'Main');
      p = EmberProject(id: 'p', name: 'Logic', defaultSceneName: 'Main')..scenes['Main'] = scene;
      final d = RowsDoc();
      d.rows.add(EventRow(id: d.newId('r'), event: event, actions: actions));
      final file = LogicFiles.create(p, 'Coin');
      LogicFiles.save(p, file, d);
      coin = EmberEntity(name: 'Coin')..addComponent(Transform2DComponent(position: Vector2.zero()));
      LogicFiles.attach(coin, file);
      scene.addEntity(coin);
    }

    BlockUse b(String id, String blockId, [Map<String, Object?> args = const {}]) => BlockUse(id: id, blockId: blockId, args: args);

    test('a clean logic passes every logic check', () async {
      logic(b('e1', 'event.start'), [b('a1', 'act.sound', {'sound': 'coin', 'volume': 1})]);
      final items = await check(p);
      for (final i in items.where((i) => i.category == 'Logic')) {
        expect(i.status, HealthStatus.passed, reason: '${i.title}: ${i.details}');
      }
      expect(items.where((i) => i.category == 'Logic'), isNotEmpty);
    });

    test('a damaged .rows file is reported by name', () async {
      logic(b('e1', 'event.start'), []);
      p.scripts['Coin.rows'] = '{broken';
      final i = item(await check(p), 'Logic files');
      expect(i.status, HealthStatus.failed);
      expect(i.details, contains('Coin.rows'));
    });

    test('a missing game value names the logic and the row', () async {
      logic(b('e1', 'event.start'), [b('a1', 'act.add', {'amount': 1, 'target': {'game': 'score'}})]);
      final i = item(await check(p), 'Logic blocks');
      expect(i.status, HealthStatus.failed);
      expect(i.details, allOf(contains('Coin.rows row 1'), contains('score')));
    });

    test('a missing game value inside a text with values names the logic, the row and the value', () async {
      logic(b('e1', 'event.start'), [
        b('a1', 'act.text', {
          'entityName': 'Coin',
          'text': {
            'parts': [
              {'text': 'Lives '},
              {'game': 'lives'},
            ],
          },
        }),
      ]);
      final i = item(await check(p), 'Logic blocks');
      expect(i.status, HealthStatus.failed);
      expect(i.details, allOf(contains('Coin.rows row 1'), contains('lives')));
    });

    test('a missing game value is fine once game.values declares it', () async {
      logic(b('e1', 'event.start'), [b('a1', 'act.add', {'amount': 1, 'target': {'game': 'score'}})]);
      p.scripts[GameValues.fileName] = '[{"name":"score","type":"number","initial":0}]';
      LogicFiles.save(p, 'Coin.rows', (RowsDoc.parse(p.scripts['Coin.rows']!) as RowsLoaded).doc);
      expect(item(await check(p), 'Logic blocks').status, HealthStatus.passed);
    });

    test('a tag no object has is reported', () async {
      logic(b('e1', 'event.touched', {'who': {'kind': 'tag', 'value': 'enemy'}}), []);
      final i = item(await check(p), 'Logic blocks');
      expect(i.status, isNot(HealthStatus.passed));
      expect(i.details, allOf(contains('Coin.rows row 1'), contains('enemy')));
    });

    test('a sound file that is not in the assets is reported', () async {
      logic(b('e1', 'event.start'), [b('a1', 'act.sound', {'sound': 'assets/audio/zap.wav', 'volume': 1})]);
      final i = item(await check(p), 'Logic blocks');
      expect(i.status, HealthStatus.failed);
      expect(i.details, allOf(contains('Coin.rows row 1'), contains('assets/audio/zap.wav')));
    });

    test('an animation clip the object does not have is reported', () async {
      logic(b('e1', 'event.start'), [b('a1', 'act.anim', {'clip': 'run'})]);
      coin.addComponent(SpriteAnimatorComponent(clips: 'idle=0'));
      final i = item(await check(p), 'Logic blocks');
      expect(i.status, HealthStatus.failed);
      expect(i.details, allOf(contains('Coin.rows row 1'), contains('run'), contains('Coin')));
    });

    test('a spawn template that is not in any scene is reported', () async {
      logic(b('e1', 'event.start'), [b('a1', 'act.spawn', {'template': 'Bullet', 'x': 0, 'y': 0})]);
      final i = item(await check(p), 'Logic blocks');
      expect(i.status, HealthStatus.failed);
      expect(i.details, allOf(contains('Coin.rows row 1'), contains('Bullet')));
    });

    test('a block needing a component the object lacks is reported', () async {
      logic(b('e1', 'event.start'), [b('a1', 'act.anim', {'clip': 'idle'})]);
      final i = item(await check(p), 'Logic components');
      expect(i.status, HealthStatus.failed);
      expect(i.details, allOf(contains('Coin.rows row 1'), contains('Sprite Animator'), contains('Coin')));
    });

    test('a missing or stale generated script is reported', () async {
      logic(b('e1', 'event.start'), [b('a1', 'act.sound', {'sound': 'coin', 'volume': 1})]);
      p.scripts['Coin.rows.ember'] = 'void onStart() {}';
      var i = item(await check(p), 'Logic scripts up to date');
      expect(i.status, isNot(HealthStatus.passed));
      expect(i.details, contains('Coin.rows'));
      p.scripts.remove('Coin.rows.ember');
      i = item(await check(p), 'Logic scripts up to date');
      expect(i.details, contains('Coin.rows'));
    });
  });
}
