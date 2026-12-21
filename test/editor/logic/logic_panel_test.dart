import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/core/transform3d.dart';
import 'package:ember_engine/editor/history.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/editor/logic/game_values_dialog.dart';
import 'package:ember_engine/editor/logic/logic_panel.dart';
import 'package:ember_engine/editor/panels/bottom_drawer.dart';
import 'package:ember_engine/editor/panels/inspector_panel.dart';
import 'package:ember_engine/editor/project_session.dart';
import 'package:ember_engine/editor/script/script_workspace.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/logic/logic_history.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

EmberEngine get engine => EmberEngine.instance;

EmberEntity thing(String name) => EmberEntity(name: name)..addComponent(Transform2DComponent(position: Vector2.zero(), size: Vector2(10, 10)));

RowsDoc oneRow() {
  final d = RowsDoc();
  d.rows.add(EventRow(id: d.newId('r'), event: BlockUse(id: d.newId('b'), blockId: 'event.start'), actions: [
    BlockUse(id: d.newId('b'), blockId: 'act.sound', args: {'sound': 'coin', 'volume': 1}),
  ]));
  return d;
}

void main() {
  late EmberProject p;
  late EmberScene scene;

  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    EmberScripts.instance.loadAll({});
    GameValues.instance.set([]);
    LogicHistory.instance.clear();
    scene = EmberScene(name: 'Main');
    p = EmberProject(id: 'p', name: 'P')..scenes['Main'] = scene;
    engine.loadScene(scene);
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

  EmberEntity coinWithLogic() {
    final file = LogicFiles.create(p, 'Coin');
    LogicFiles.save(p, file, oneRow());
    final coin = thing('Coin');
    LogicFiles.attach(coin, file);
    scene.addEntity(coin);
    engine.selectEntity(coin);
    return coin;
  }

  testWidgets('selecting an object with logic shows its rows', (tester) async {
    coinWithLogic();
    await pumpPanel(tester);
    expect(find.text('ROW 1'), findsOneWidget);
    expect(find.text('Coin'), findsWidgets);
    expect(find.text('Rows'), findsWidgets);
  });

  testWidgets('the Script view shows clean code and Convert to code', (tester) async {
    coinWithLogic();
    await pumpPanel(tester);
    await tester.tap(find.byKey(const Key('logic-mode-script')));
    await tester.pumpAndSettle();
    final code = tester.widget<SelectableText>(find.byKey(const Key('logic-script-text'))).data!;
    expect(code, contains('playSound("coin"'));
    expect(code, isNot(contains('logicRan')));
    expect(find.text('Convert to code'), findsOneWidget);
  });

  testWidgets('Ctrl+Z in the panel undoes the last row edit', (tester) async {
    coinWithLogic();
    await pumpPanel(tester);
    await tester.tap(find.byKey(const Key('row-menu-r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();
    expect((RowsDoc.parse(p.scripts['Coin.rows']!) as RowsLoaded).doc.rows.single.enabled, isFalse);
    await tester.tap(find.text('ROW 1'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect((RowsDoc.parse(p.scripts['Coin.rows']!) as RowsLoaded).doc.rows.single.enabled, isTrue);
  });

  testWidgets('Add logic on a fresh object creates <Name>.rows and asks for the Logic tab', (tester) async {
    final hero = thing('Hero');
    scene.addEntity(hero);
    engine.selectEntity(hero);
    var opened = 0;
    void listener() => opened++;
    LogicTabRequest.instance.addListener(listener);
    addTearDown(() => LogicTabRequest.instance.removeListener(listener));
    await pumpPanel(tester);
    expect(find.text('This object has no logic yet'), findsOneWidget);
    await tester.tap(find.text('Add logic'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New logic (Rows)'));
    await tester.pumpAndSettle();
    expect(p.scripts.containsKey('Hero.rows'), isTrue);
    expect(hero.getComponent<ScriptComponent>()!.scriptName, 'Hero.rows.ember');
    expect(opened, greaterThan(0));
  });

  testWidgets('a damaged .rows file says it cannot be opened and is left alone', (tester) async {
    final coin = coinWithLogic();
    p.scripts['Coin.rows'] = '{broken';
    engine.selectEntity(coin);
    await pumpPanel(tester);
    expect(find.textContaining("This logic can't be opened"), findsOneWidget);
    await tester.tap(find.byKey(const Key('logic-mode-script')));
    await tester.pumpAndSettle();
    expect(p.scripts['Coin.rows'], '{broken');
  });

  testWidgets('game values dialog rejects a duplicate name', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (ctx) => TextButton(onPressed: () => GameValuesDialog.show(ctx, p), child: const Text('open')),
    ))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add value'));
    await tester.pump();
    await tester.tap(find.text('Add value'));
    await tester.pump();
    final names = find.byKey(const Key('game-value-name'));
    await tester.enterText(names.at(0), 'score');
    await tester.enterText(names.at(1), 'score');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.textContaining('used twice'), findsOneWidget);
    expect(p.scripts.containsKey(GameValues.fileName), isFalse);
  });

  testWidgets('during Play, Make unique is disabled with "Stop to change this"', (tester) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final coin = coinWithLogic();
    final other = thing('Coin 2');
    LogicFiles.attach(other, 'Coin.rows');
    scene.addEntity(other);
    ProjectSession.instance.begin(p, content: () => {});
    engine.selectEntity(coin);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topRight, child: InspectorPanel(engine: engine)))));
    await tester.pump();
    expect(tester.widget<TextButton>(find.byKey(const Key('logic-make-unique'))).onPressed, isNotNull);
    engine.play();
    engine.pause();
    await tester.pump();
    expect(tester.widget<TextButton>(find.byKey(const Key('logic-make-unique'))).onPressed, isNull);
    expect(find.byTooltip('Stop to change this'), findsWidgets);
    engine.stop();
    ProjectSession.instance.end();
    await tester.pump();
  });

  testWidgets('Logic values: add one and it becomes a variable of the logic', (tester) async {
    coinWithLogic();
    await pumpPanel(tester);
    await tester.tap(find.byKey(const Key('logic-values')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add value'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('logic-value-name')), 'speed');
    await tester.enterText(find.byKey(const Key('logic-value-initial')), '5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final doc = (RowsDoc.parse(p.scripts['Coin.rows']!) as RowsLoaded).doc;
    expect(doc.values.single.name, 'speed');
    expect(doc.values.single.initial, 5);
    expect(p.scripts['Coin.rows.ember'], contains('var speed = 5;'));
  });

  testWidgets('Logic values reject a duplicate name and save nothing', (tester) async {
    coinWithLogic();
    await pumpPanel(tester);
    final before = p.scripts['Coin.rows'];
    await tester.tap(find.byKey(const Key('logic-values')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add value'));
    await tester.pump();
    await tester.tap(find.text('Add value'));
    await tester.pump();
    final names = find.byKey(const Key('logic-value-name'));
    await tester.enterText(names.at(0), 'speed');
    await tester.enterText(names.at(1), 'speed');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.textContaining('used twice'), findsOneWidget);
    expect(p.scripts['Coin.rows'], before);
  });

  testWidgets('Logic values are locked during Play', (tester) async {
    coinWithLogic();
    await pumpPanel(tester);
    engine.play();
    engine.pause();
    await tester.pump();
    expect(tester.widget<TextButton>(find.byKey(const Key('logic-values'))).onPressed, isNull);
    expect(find.byTooltip('Stop to change this'), findsWidgets);
    engine.stop();
    await tester.pump();
  });

  testWidgets('Convert to code opens the new script in the Script workspace', (tester) async {
    coinWithLogic();
    await pumpPanel(tester);
    final opened = <String>[];
    void listener() => opened.add(ScriptWorkspaceController.instance.pendingFile!);
    ScriptWorkspaceController.instance.addListener(listener);
    addTearDown(() => ScriptWorkspaceController.instance.removeListener(listener));
    await tester.tap(find.byKey(const Key('logic-mode-script')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Convert to code'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Convert to code').last);
    await tester.pumpAndSettle();
    expect(p.scripts.containsKey('Coin.rows'), isFalse);
    expect(opened, ['Coin.ember']);
  });

  // --- Final review fixes ---

  testWidgets('undo history belongs to its project: Ctrl+Z never brings in another project\'s rows', (tester) async {
    coinWithLogic();
    await pumpPanel(tester);
    await tester.tap(find.byKey(const Key('row-menu-r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();

    // Another project with its own Coin.rows (same name), opened in the same editor
    final other = EmberProject(id: 'q', name: 'Q')..scenes['Main'] = EmberScene(name: 'Main');
    final d = oneRow()..rows.single.comment = 'from Q';
    LogicFiles.save(other, 'Coin.rows', d);
    final qCoin = thing('Coin');
    LogicFiles.attach(qCoin, 'Coin.rows');
    final qScene = other.scenes['Main']!..addEntity(qCoin);
    engine.loadScene(qScene);
    engine.selectEntity(qCoin);
    final before = other.scripts['Coin.rows'];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LogicPanel(engine: engine, project: other))));
    await tester.pump();
    await tester.tap(find.text('ROW 1'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(other.scripts['Coin.rows'], before);
  });

  testWidgets('problem markers show when a logic opens, and only on that logic', (tester) async {
    final file = LogicFiles.create(p, 'Coin');
    final d = RowsDoc();
    d.rows.add(EventRow(id: d.newId('r'), event: BlockUse(id: d.newId('b'), blockId: 'event.start'), actions: [
      BlockUse(id: d.newId('b'), blockId: 'act.add', args: {'amount': 1, 'target': {'game': 'gone'}}),
    ]));
    LogicFiles.save(p, file, d);
    final coin = thing('Coin');
    LogicFiles.attach(coin, file);
    scene.addEntity(coin);
    final hero = thing('Hero');
    final heroFile = LogicFiles.create(p, 'Hero');
    final h = RowsDoc();
    h.rows.add(EventRow(id: h.newId('r'), event: BlockUse(id: h.newId('b'), blockId: 'event.start'), actions: [
      BlockUse(id: h.newId('b'), blockId: 'act.sound', args: {'sound': 'coin', 'volume': 1}),
    ]));
    LogicFiles.save(p, heroFile, h);
    LogicFiles.attach(hero, heroFile);
    scene.addEntity(hero);

    engine.selectEntity(coin);
    await pumpPanel(tester);
    expect(find.byKey(const Key('chip-problem-b3')), findsOneWidget, reason: 'shown without any edit');
    engine.selectEntity(hero);
    await tester.pump();
    expect(find.byKey(const Key('chip-problem-b3')), findsNothing, reason: "Coin's problem is not shown on Hero");
  });

  testWidgets('12. on a 3D object, the click and off-screen blocks are marked "2D only"', (tester) async {
    final file = LogicFiles.create(p, 'Cube');
    final d = RowsDoc();
    d.rows.add(EventRow(id: d.newId('r'), event: BlockUse(id: d.newId('b'), blockId: 'event.clicked'), actions: [
      BlockUse(id: d.newId('b'), blockId: 'act.sound', args: {'sound': 'coin', 'volume': 1}),
    ]));
    LogicFiles.save(p, file, d);
    final cube = EmberEntity(name: 'Cube')..addComponent(Transform3DComponent());
    LogicFiles.attach(cube, file);
    scene.addEntity(cube);
    engine.selectEntity(cube);
    await pumpPanel(tester);
    expect(find.byKey(const Key('chip-problem-b2')), findsOneWidget);
    expect(find.byKey(const Key('chip-problem-b3')), findsNothing);

    final flat = thing('Flat');
    LogicFiles.attach(flat, file);
    scene.addEntity(flat);
    engine.selectEntity(flat);
    await tester.pump();
    expect(find.byKey(const Key('chip-problem-b2')), findsNothing, reason: 'fine on a 2D object');
  });

  testWidgets('logic value names cannot be reserved words', (tester) async {
    coinWithLogic();
    await pumpPanel(tester);
    final before = p.scripts['Coin.rows'];
    await tester.tap(find.byKey(const Key('logic-values')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add value'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('logic-value-name')), 'if');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.textContaining('reserved'), findsOneWidget);
    expect(p.scripts['Coin.rows'], before);
  });

  testWidgets('a problem that belongs to no block is shown in a banner', (tester) async {
    final file = LogicFiles.create(p, 'Coin');
    final d = oneRow()..values.add(const LogicValue(name: 'while', type: GameValueType.number, initial: 1));
    LogicFiles.save(p, file, d);
    final coin = thing('Coin');
    LogicFiles.attach(coin, file);
    scene.addEntity(coin);
    engine.selectEntity(coin);
    await pumpPanel(tester);
    expect(find.byKey(const Key('logic-problem-banner')), findsOneWidget);
  });

  testWidgets('during Play, Add → Logic and the Logic card values are locked', (tester) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final coin = coinWithLogic();
    ProjectSession.instance.begin(p, content: () => {});
    engine.selectEntity(coin);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topRight, child: InspectorPanel(engine: engine)))));
    await tester.pump();
    engine.play();
    engine.pause();
    await tester.pump();
    await tester.tap(find.byTooltip('Add Component'));
    await tester.pump(const Duration(milliseconds: 500)); // the engine ticks while paused: no pumpAndSettle
    final item = tester.widget<PopupMenuItem<String>>(find.ancestor(of: find.textContaining('Logic (no code)'), matching: find.byType(PopupMenuItem<String>)));
    expect(item.enabled, isFalse);
    await tester.tapAt(const Offset(5, 5));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('logic-values-locked')), findsOneWidget);
    engine.stop();
    ProjectSession.instance.end();
    await tester.pump();
  });

  testWidgets('Make unique shows when another scene of the project uses the same logic', (tester) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final coin = coinWithLogic();
    final level2 = EmberScene(name: 'Level 2');
    final other = thing('Coin');
    LogicFiles.attach(other, 'Coin.rows');
    level2.addEntity(other);
    p.scenes['Level 2'] = level2;
    ProjectSession.instance.begin(p, content: () => {});
    engine.selectEntity(coin);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topRight, child: InspectorPanel(engine: engine)))));
    await tester.pump();
    expect(find.byKey(const Key('logic-make-unique')), findsOneWidget);
    ProjectSession.instance.end();
  });

  testWidgets('scene undo right after Convert to code never points objects at the removed script', (tester) async {
    final coin = coinWithLogic();
    EditorHistory.instance.attach(engine);
    addTearDown(EditorHistory.instance.detach);
    EditorHistory.instance.clear();
    coin.name = 'Coin!'; // an ordinary scene edit before converting
    EditorHistory.instance.flush();
    await pumpPanel(tester);
    await tester.tap(find.byKey(const Key('logic-mode-script')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Convert to code'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Convert to code').last);
    await tester.pumpAndSettle();
    EditorHistory.instance.undo();
    final names = engine.activeScene.allEntities.expand((e) => e.getComponents<ScriptComponent>()).map((c) => c.scriptName);
    expect(names, isNot(contains('Coin.rows.ember')));
  });

  test('with the Logic tab open the game view keeps at least 30% and 180 px', () {
    expect(BottomDrawer.logicMaxHeight(600), 420);
    expect(600 - BottomDrawer.logicMaxHeight(600), greaterThanOrEqualTo(180));
    expect(500 - BottomDrawer.logicMaxHeight(500), greaterThanOrEqualTo(180));
    expect(BottomDrawer.logicMaxHeight(1200), closeTo(840, 0.001));
  });
}
