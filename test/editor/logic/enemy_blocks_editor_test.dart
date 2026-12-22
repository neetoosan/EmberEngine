import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/doctor.dart';
import 'package:ember_engine/editor/history.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/editor/logic/block_chip.dart';
import 'package:ember_engine/editor/logic/block_tray.dart';
import 'package:ember_engine/editor/logic/rows_editor.dart';
import 'package:ember_engine/editor/project_session.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/physics/character_controller2d.dart';
import 'package:ember_engine/subsystems/two_d/flame_components.dart';

EmberEngine get engine => EmberEngine.instance;

Widget host(Widget child) => MaterialApp(home: Scaffold(body: SizedBox(width: 900, height: 700, child: child)));

BlockUse chase([Object? target = const {'kind': 'nearest', 'tag': 'player'}]) => BlockUse(id: 'b3', blockId: 'act.chase', args: {'target': target, 'speed': 80});

/// One Always row doing [action].
RowsDoc always(BlockUse action) {
  final d = RowsDoc();
  d.rows.add(EventRow(id: d.newId('r'), event: BlockUse(id: d.newId('b'), blockId: 'event.frame'), actions: [action]));
  return d;
}

void main() {
  setUp(() {
    EmberScripts.instance;
    GameValues.instance.set([]);
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    engine.loadScene(EmberScene(name: 'S')
      ..addEntity(EmberEntity(name: 'Hero', tags: {'player'})..addComponent(Transform2DComponent(position: Vector2.zero())))
      ..addEntity(EmberEntity(name: 'Bat', tags: {'enemy', 'flyer'})..addComponent(Transform2DComponent(position: Vector2.zero()))));
  });

  tearDown(() {
    EditorHistory.instance.detach();
    engine.stop();
  });

  group('15. the target pill', () {
    testWidgets('the chip reads "the nearest thing tagged player"', (tester) async {
      await tester.pumpWidget(host(BlockChip(use: chase(), logicFile: 'Bat.rows', readOnly: false, onChanged: (_) {})));
      expect(find.text('Move toward'), findsOneWidget);
      expect(find.text('the nearest thing tagged player'), findsOneWidget);
      expect(find.text('pixels a second'), findsOneWidget);
    });

    Future<BlockUse?> pick(WidgetTester tester, String menuItem, {String? type, String? suggestion}) async {
      BlockUse? changed;
      await tester.pumpWidget(host(BlockChip(use: chase(), logicFile: 'Bat.rows', readOnly: false, onChanged: (u) => changed = u)));
      await tester.tap(find.text('the nearest thing tagged player'));
      await tester.pumpAndSettle();
      expect(find.text('The nearest thing tagged…'), findsOneWidget);
      expect(find.text('The object named…'), findsOneWidget);
      expect(find.text('The mouse or finger'), findsOneWidget);
      await tester.tap(find.text(menuItem));
      await tester.pumpAndSettle();
      if (suggestion != null) await tester.tap(find.widgetWithText(ActionChip, suggestion));
      if (type != null) await tester.enterText(find.byType(TextField).last, type);
      if (suggestion != null || type != null) {
        await tester.pump();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }
      return changed;
    }

    testWidgets('the mouse or finger', (tester) async {
      expect((await pick(tester, 'The mouse or finger'))!.args['target'], {'kind': 'pointer'});
    });

    testWidgets('a tag, picked from the tags in the scene', (tester) async {
      BlockUse? changed;
      await tester.pumpWidget(host(BlockChip(use: chase(), logicFile: 'Bat.rows', readOnly: false, onChanged: (u) => changed = u)));
      await tester.tap(find.text('the nearest thing tagged player'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('The nearest thing tagged…'));
      await tester.pumpAndSettle();
      for (final tag in ['player', 'enemy', 'flyer']) {
        expect(find.widgetWithText(ActionChip, tag), findsOneWidget, reason: tag);
      }
      await tester.tap(find.widgetWithText(ActionChip, 'flyer'));
      await tester.pump();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(changed!.args['target'], {'kind': 'nearest', 'tag': 'flyer'});
      expect(changed!.args['speed'], 80, reason: 'the other slots stay');
    });

    testWidgets('an object, picked from the objects in the scene', (tester) async {
      final changed = await pick(tester, 'The object named…', suggestion: 'Hero');
      expect(changed!.args['target'], {'kind': 'name', 'name': 'Hero'});
    });

    testWidgets('a typed tag', (tester) async {
      final changed = await pick(tester, 'The nearest thing tagged…', type: ' coin ');
      expect(changed!.args['target'], {'kind': 'nearest', 'tag': 'coin'});
    });

    testWidgets('chips for the other kinds read in words', (tester) async {
      await tester.pumpWidget(host(Column(children: [
        BlockChip(use: chase({'kind': 'name', 'name': 'Hero'}), logicFile: 'Bat.rows', readOnly: false, onChanged: (_) {}),
        BlockChip(use: BlockUse(id: 'b4', blockId: 'act.walkToward', args: {'target': {'kind': 'pointer'}}), logicFile: 'Bat.rows', readOnly: false, onChanged: (_) {}),
      ])));
      expect(find.text('the object named Hero'), findsOneWidget);
      expect(find.text('the mouse or finger'), findsOneWidget);
    });
  });

  testWidgets('16. dropping "Walk back and forth" on a plain 2D sprite adds a Platformer Controller', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final slime = EmberEntity(name: 'Slime')
      ..addComponent(Transform2DComponent(position: Vector2.zero()))
      ..addComponent(FlameSpriteComponent());
    engine.loadScene(EmberScene(name: 'S')..addEntity(slime));
    EditorHistory.instance.attach(engine);
    EditorHistory.instance.clear();
    final d = RowsDoc();
    d.rows.add(EventRow(id: 'r1', event: BlockUse(id: 'b1', blockId: 'event.frame')));
    RowsDoc? latest;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Row(children: [
          const SizedBox(width: 260, height: 800, child: BlockTray(target: null)),
          Expanded(child: RowsEditor(logicFile: 'Slime.rows', doc: d, readOnly: false, target: slime, onChanged: (x) => latest = x)),
        ]),
      ),
    ));
    await tester.enterText(find.byType(TextField).first, 'back and forth');
    await tester.pump();
    final g = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('tray-act.patrol'))));
    await g.moveBy(const Offset(20, 0));
    await tester.pump();
    await g.moveTo(tester.getCenter(find.byKey(const Key('do-r1'))));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(latest!.rows.single.actions.single.blockId, 'act.patrol');
    expect(slime.hasComponent<CharacterController2DComponent>(), isTrue);
    await tester.pump(const Duration(seconds: 5)); // let the snack bar go
  });

  group('17. the Doctor', () {
    Future<DiagnosticReportItem> check(String title, BlockUse action, {bool controller = false}) async {
      final p = EmberProject(id: 'enemies', name: 'Enemies');
      final bat = EmberEntity(name: 'Bat')
        ..addComponent(Transform2DComponent(position: Vector2.zero(), size: Vector2(20, 20)))
        ..addComponent(FlameSpriteComponent());
      if (controller) bat.addComponent(CharacterController2DComponent(groundY: 1e6));
      LogicFiles.save(p, 'Bat.rows', always(action));
      LogicFiles.attach(bat, 'Bat.rows');
      p.scenes['MainScene'] = EmberScene(name: 'MainScene')
        ..addEntity(bat)
        ..addEntity(EmberEntity(name: 'Hero', tags: {'player'})..addComponent(Transform2DComponent(position: Vector2.zero())));
      final items = await ProjectDoctor.run(DoctorInput.fromContent(ProjectSession.contentOf(p)), checkExports: false, assetExists: (_) async => true);
      return items.firstWhere((i) => i.title == title);
    }

    test('chase on an object with a Platformer Controller: the gravity hint', () async {
      final item = await check('Logic blocks', chase(), controller: true);
      expect(item.status, HealthStatus.warning);
      expect(item.details, contains("It will fight gravity. Use 'Walk toward' or 'Walk back and forth'."));
      final flee = await check('Logic blocks', BlockUse(id: 'b3', blockId: 'act.flee', args: {}), controller: true);
      expect(flee.details, contains('It will fight gravity.'));
      expect((await check('Logic blocks', chase())).status, HealthStatus.passed, reason: 'no controller: no hint');
    });

    test('a target nothing in the scene has: a warning', () async {
      var item = await check('Logic blocks', chase({'kind': 'nearest', 'tag': 'ghost'}));
      expect(item.status, HealthStatus.warning);
      expect(item.details, contains('no object has the tag "ghost"'));
      item = await check('Logic blocks', chase({'kind': 'name', 'name': 'Boss'}));
      expect(item.details, contains('no object is called "Boss"'));
      expect((await check('Logic blocks', chase({'kind': 'name', 'name': 'Hero'}))).status, HealthStatus.passed);
      expect((await check('Logic blocks', chase({'kind': 'pointer'}))).status, HealthStatus.passed);
    });
  });
}
