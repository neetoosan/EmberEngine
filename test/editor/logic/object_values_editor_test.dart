import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/save_data.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/editor/doctor.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/editor/hub/template_manifest.dart';
import 'package:ember_engine/editor/logic/logic_panel.dart';
import 'package:ember_engine/editor/panels/inspector_panel.dart';
import 'package:ember_engine/editor/project_session.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/logic/logic_history.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

EmberEngine get engine => EmberEngine.instance;

void main() {
  late EmberProject p;

  setUp(() async {
    registerAllSubsystems();
    await SaveData.instance.open('object values test');
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    LogicHistory.instance.clear();
    p = TemplateCatalog.getByType(ProjectTemplateType.flappyBlocks).createProject(name: 'Values');
    GameValues.instance.load(p.scripts[GameValues.fileName]);
    EmberScripts.instance.loadAll(p.scripts);
    LogicFiles.syncAll(p);
    engine.loadScene(p.activeScene);
    engine.selectEntity(engine.activeScene.findByName('Bird'));
  });
  tearDown(() {
    engine.stop();
    ProjectSession.instance.end();
  });

  Future<void> pumpPanel(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LogicPanel(engine: engine, project: p))));
    await tester.pump();
  }

  Future<void> openDialog(WidgetTester tester) async {
    await pumpPanel(tester);
    await tester.tap(find.byKey(const Key('logic-values')));
    await tester.pumpAndSettle();
  }

  group('12. naming', () {
    testWidgets('the panel button and the dialog say "Object values"', (tester) async {
      await pumpPanel(tester);
      expect(find.descendant(of: find.byKey(const Key('logic-values')), matching: find.text('Object values')), findsOneWidget);
      expect(find.text('Logic values'), findsNothing);
      await tester.tap(find.byKey(const Key('logic-values')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Object values')), findsOneWidget);
      expect(
          find.text('Each object using this logic gets its own copy. Settings can be changed per object in the Inspector; '
              'Memory is what the rows change while playing.'),
          findsOneWidget);
    });

    test('the Doctor state hint says "Object values"', () async {
      final doc = (RowsDoc.parse(p.scripts['Bird.rows']!) as RowsLoaded).doc;
      doc.values.add(const LogicValue(name: 'mode', type: GameValueType.text, initial: 'a'));
      for (final t in ['a', 'b']) {
        doc.rows.first.conditions.add(BlockUse(id: doc.newId('b'), blockId: 'cond.compare', args: {'a': {'logic': 'mode'}, 'op': '==', 'b': {'text': t}}));
      }
      LogicFiles.save(p, 'Bird.rows', doc);
      final report = await ProjectDoctor.run(DoctorInput.fromContent(ProjectSession.contentOf(p)), checkExports: false, assetExists: (_) async => true);
      final hint = report.firstWhere((i) => i.title == 'Logic states');
      expect(hint.details, contains('mode (Bird) looks like a list of states. Make it a State value in Object values?'));
    });
  });

  testWidgets('13. the dialog groups the values under Settings and Memory, keeping their order', (tester) async {
    await openDialog(tester);
    String nameAt(int i) => tester.widget<TextField>(find.byKey(const Key('logic-value-name')).at(i)).controller!.text;
    final names = [for (var i = 0; i < 8; i++) nameAt(i)];
    expect(names, ['gravity', 'flapVelocity', 'maxFall', 'groundY', 'velocity', 'alive', 'hoverTime', 'baseY']);
    final settings = tester.getTopLeft(find.text('Settings')).dy, memory = tester.getTopLeft(find.text('Memory')).dy;
    final fields = [for (var i = 0; i < 8; i++) tester.getTopLeft(find.byKey(const Key('logic-value-name')).at(i)).dy];
    expect(fields.take(4).every((y) => y > settings && y < memory), isTrue);
    expect(fields.skip(4).every((y) => y > memory), isTrue);
  });

  testWidgets('15. opening and saving the dialog without edits leaves the rows byte-identical', (tester) async {
    for (final bird in ['Bird.rows', 'Game.rows']) {
      final file = bird;
      engine.selectEntity(engine.activeScene.findByName(file == 'Bird.rows' ? 'Bird' : 'Game'));
      final before = p.scripts[file];
      await openDialog(tester);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(p.scripts[file], before, reason: file);
    }
  });

  testWidgets('a new value goes last, after Memory; the dialog scrolls to it and focuses its name; saved order unchanged', (tester) async {
    await pumpPanel(tester);
    tester.view.physicalSize = const Size(1400, 600);
    await tester.pump();
    await tester.tap(find.byKey(const Key('logic-values')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add value'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add value'));
    await tester.pumpAndSettle();
    final names = find.byKey(const Key('logic-value-name'));
    expect(names, findsNWidgets(9));
    final added = tester.widget<TextField>(names.last);
    expect(added.controller!.text, isEmpty, reason: 'the new value is the last row');
    expect(added.focusNode?.hasFocus, isTrue, reason: 'its name is focused');
    final y = tester.getTopLeft(names.last).dy;
    expect(y, greaterThan(tester.getTopLeft(find.text('Memory')).dy));
    expect(y, greaterThan(tester.getTopLeft(names.at(7)).dy), reason: 'after the last Memory value');
    final dialog = tester.getRect(find.byType(AlertDialog));
    expect(dialog.contains(tester.getCenter(names.last)), isTrue, reason: 'scrolled into view');
    await tester.enterText(names.last, 'extra');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final doc = (RowsDoc.parse(p.scripts['Bird.rows']!) as RowsLoaded).doc;
    expect([for (final v in doc.values) v.name], ['gravity', 'flapVelocity', 'maxFall', 'groundY', 'velocity', 'alive', 'hoverTime', 'baseY', 'extra']);
  });

  testWidgets('14. the Inspector Logic card: Settings shown, Memory collapsed and counting its overrides; an override applies at runtime', (tester) async {
    tester.view.physicalSize = const Size(1400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bird = engine.activeScene.findByName('Bird')!;
    final script = bird.getComponent<ScriptComponent>()!;
    script.vars['gravity'] = 900; // a Setting: not counted
    script.vars['hoverTime'] = 0; // the same as its start: not counted
    ProjectSession.instance.begin(p, content: () => {});
    engine.selectEntity(bird);
    Future<void> inspect() async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topRight, child: InspectorPanel(key: UniqueKey(), engine: engine)))));
      await tester.pump();
    }

    await inspect();
    final card = find.byKey(const Key('logic-memory'));
    expect(card, findsOneWidget);
    for (final s in ['Gravity', 'Flap Velocity', 'Max Fall', 'Ground Y']) {
      expect(find.textContaining(s), findsWidgets, reason: s);
    }
    expect(find.text('Memory (changes while playing)'), findsOneWidget);
    for (final m in ['Hover Time', 'Base Y']) {
      expect(find.textContaining(m), findsNothing, reason: '$m is collapsed');
    }

    script.vars['velocity'] = 55;
    await inspect();
    expect(find.text('Memory (changes while playing) · 1 set here'), findsOneWidget);
    await tester.tap(find.text('Memory (changes while playing) · 1 set here'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: card, matching: find.textContaining('Hover Time')), findsWidgets);
    expect(find.descendant(of: card, matching: find.textContaining('55')), findsWidgets, reason: 'the override shows in Memory');
    ProjectSession.instance.end();
    await tester.pumpWidget(const SizedBox());

    // At runtime the object starts with its own value (the rows don't change velocity while ready).
    engine.play();
    engine.step();
    final running = engine.activeScene.findByName('Bird')!.getComponent<ScriptComponent>()!.scriptInstance as EmberScriptBehavior;
    expect(running.instance!.fields['velocity'], 55);
    expect(running.instance!.fields['gravity'], 900);
    engine.stop();
  });
}
