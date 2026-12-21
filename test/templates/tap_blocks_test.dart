import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' as vm;
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/input.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/doctor.dart';
import 'package:ember_engine/editor/hub/template_manifest.dart';
import 'package:ember_engine/editor/project_session.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/audio/audio_system.dart';
import 'package:ember_engine/subsystems/two_d/camera2d.dart';
import 'package:ember_engine/subsystems/two_d/flame_viewport.dart';
import 'package:ember_engine/subsystems/ui/ui_text.dart';
import 'package:ember_engine/templates/tap_blocks.dart';

EmberEngine get engine => EmberEngine.instance;

Object? game(String name) => EmberScripts.instance.gameData[name];

String text(String entity) => engine.activeScene.findByName(entity)!.getComponent<UITextComponent>()!.text;

/// The middle of [entity]'s box, in the world.
vm.Vector2 middleOf(String entity) {
  final t = engine.activeScene.findByName(entity)!.getComponent<Transform2DComponent>()!;
  final min = t.worldPosition - t.anchorOffset;
  return vm.Vector2(min.x + t.size.x * t.scale.x / 2, min.y + t.size.y * t.scale.y / 2);
}

/// Clicks [entity] with the mouse; returns the sounds that frame played.
List<String> tap(String entity) {
  AudioSystem.instance.stopAll();
  Input.instance.mouseWorldPosition = middleOf(entity);
  Input.onMouseDown(0);
  engine.step();
  Input.onMouseUp(0);
  final played = [for (final v in AudioSystem.instance.activeVoices) v.clip];
  engine.step();
  return played;
}

void run(double seconds) {
  for (var i = 0; i < (seconds * 60).round(); i++) {
    engine.step();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void start() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    Input.reset();
    EmberScripts.instance.loadAll(tapBlocksFiles());
    engine.loadScene(buildTapBlocksScene());
    engine.step();
  }

  group('17. Tap Blocks', () {
    setUp(start);
    tearDown(() {
      expect(EmberScripts.instance.problems.map((p) => '$p'), isEmpty, reason: 'scripts ran without errors');
      engine.stop();
    });

    test('built only with rows: 0 problems, no custom code, scripts current; the four game values', () {
      final files = tapBlocksFiles();
      final values = GameValues.parse(files[GameValues.fileName]);
      expect({for (final v in values) v.name: v.initial}, {'sparks': 0, 'perTap': 1, 'cost': 10, 'helpers': 0});
      expect(values.every((v) => v.type == GameValueType.number && v.lifetime == GameValueLifetime.resetOnRestart), isTrue);
      final logics = files.keys.where(LogicFiles.isLogicFile).toList();
      expect(logics, unorderedEquals(['Ember.rows', 'Upgrade.rows', 'Helper.rows', 'Game.rows']));
      for (final f in logics) {
        final doc = (RowsDoc.parse(files[f]!) as RowsLoaded).doc;
        expect(doc.rows.expand((r) => r.blocks).where((b) => b.blockId == 'act.code'), isEmpty, reason: f);
        final clean = generateRows(doc, logicName: LogicFiles.displayName(f), gameValues: values);
        expect(clean.problems, isEmpty, reason: '$f: ${clean.problems}');
        expect(files[LogicFiles.scriptOf(f)], clean.source, reason: '$f script is current');
      }
      expect(files.keys.where((k) => k.endsWith('.ember') && !LogicFiles.isLogicScript(k)), isEmpty, reason: 'no hand-written scripts');
      final upgrade = (RowsDoc.parse(files['Upgrade.rows']!) as RowsLoaded).doc;
      expect(upgrade.rows.single.event.blockId, 'event.clicked');
      expect(upgrade.rows.single.actions.map((a) => a.blockId), ['act.subtract', 'act.add', 'act.add', 'act.sound']);
      expect(upgrade.rows.single.otherwise.map((a) => a.args['sound']), ['hit']);
    });

    test('the template: portrait, touch layout none, a Camera 2D, and a clean Doctor', () async {
      final t = TemplateCatalog.getByType(ProjectTemplateType.tapBlocks);
      expect(t.title, 'Tap Blocks');
      expect(t.tags, ['2D', 'No code', 'Beginner', 'Clicker']);
      final project = t.createProject(name: 'Sparks');
      expect(project.game.orientation, 'portrait');
      expect(project.game.touchLayout.isEmpty, isTrue);
      final cam = Camera2DComponent.findIn(project.activeScene)!;
      expect((cam.designWidth, cam.designHeight), (360.0, 640.0));
      expect(project.scripts.keys, containsAll(tapBlocksFiles().keys));
      for (final a in project.assets) {
        expect(a, startsWith('assets/templates/'), reason: 'only art Ember already has');
      }
      final doctor = await ProjectDoctor.run(DoctorInput.fromContent(ProjectSession.contentOf(project)), checkExports: false, assetExists: (path) async => true);
      for (final i in doctor.where((i) => i.category == 'Logic')) {
        expect(i.status, HealthStatus.passed, reason: '${i.title}: ${i.details}');
      }
    });

    test('5 taps on the Ember give 5 sparks, each with a click', () {
      for (var i = 0; i < 5; i++) {
        expect(tap('Ember'), contains('click'));
      }
      expect(game('sparks'), 5);
      expect(text('SparksText'), 'Sparks 5');
    });

    test('an Upgrade tap with too few sparks plays hit and changes nothing', () {
      tap('Ember');
      expect(tap('Upgrade'), ['hit']);
      expect((game('sparks'), game('perTap'), game('cost')), (1, 1, 10));
      expect(text('UpgradeText'), 'Upgrade (10)');
    });

    test('with enough sparks, an upgrade makes perTap 2 and cost 20', () {
      for (var i = 0; i < 12; i++) {
        tap('Ember');
      }
      expect(tap('Upgrade'), ['coin']);
      expect((game('sparks'), game('perTap'), game('cost')), (2, 2, 20));
      expect(text('UpgradeText'), 'Upgrade (20)');
      tap('Ember');
      expect(game('sparks'), 4, reason: 'two sparks a tap now');
    });

    test('a helper adds 1 spark a second', () {
      EmberScripts.instance.gameData['sparks'] = 30;
      tap('Helper');
      expect((game('sparks'), game('helpers')), (5, 1));
      run(3.05);
      expect(game('sparks'), 8);
      tap('Helper');
      expect(game('helpers'), 1, reason: 'too few sparks for another');
    });

    test('a tap on the Upgrade label sprite counts as an Upgrade click', () {
      final label = engine.activeScene.findByName('UpgradeLabel')!;
      final button = engine.activeScene.findByName('Upgrade')!;
      expect(label.getComponent<Transform2DComponent>()!.zIndex, greaterThan(button.getComponent<Transform2DComponent>()!.zIndex),
          reason: 'drawn on top of the button');
      expect(label.getComponents<ScriptComponent>(), isEmpty, reason: 'no click row');
      EmberScripts.instance.gameData['sparks'] = 10;
      expect(tap('UpgradeLabel'), ['coin']);
      expect(game('perTap'), 2);
    });
  });

  testWidgets('17. it plays the same with touch at a portrait window size', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    start();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FlameViewportWidget(engine: engine))));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
    final cam = Camera2DComponent.findIn(engine.activeScene)!;
    final view = cam.viewFor(tester.getSize(find.byType(FlameViewportWidget)));
    Future<void> touch(String entity) async {
      final g = await tester.startGesture(view.worldToScreen(middleOf(entity)), kind: PointerDeviceKind.touch);
      engine.step();
      await g.up();
      engine.step();
    }

    for (var i = 0; i < 10; i++) {
      await touch('Ember');
    }
    expect(game('sparks'), 10);
    await touch('UpgradeLabel');
    expect((game('sparks'), game('perTap'), game('cost')), (0, 2, 20));
    await touch('Ember');
    expect(game('sparks'), 2);
    expect(EmberScripts.instance.problems.map((p) => '$p'), isEmpty);
    engine.stop();
    await tester.pumpWidget(const SizedBox());
  });
}
