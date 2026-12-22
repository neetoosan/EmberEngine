import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/editor/logic/block_chip.dart';
import 'package:ember_engine/editor/logic/block_tray.dart';
import 'package:ember_engine/editor/logic/game_values_dialog.dart';
import 'package:ember_engine/editor/logic/logic_panel.dart';
import 'package:ember_engine/editor/logic/rows_editor.dart';
import 'package:ember_engine/editor/panels/inspector_panel.dart';
import 'package:ember_engine/editor/project_session.dart';
import 'package:ember_engine/logic/block_catalog.dart';
import 'package:ember_engine/logic/game_states.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/logic/logic_history.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

EmberEngine get engine => EmberEngine.instance;

const stateValue = GameValue(name: 'state', type: GameValueType.text, initial: 'ready', states: ['ready', 'playing', 'dead']);
const scoreValue = GameValue(name: 'score', type: GameValueType.number, initial: 0);
const modeValue = LogicValue(name: 'mode', type: GameValueType.text, initial: 'patrol', states: ['patrol', 'chase']);

Map<String, Object?> game(String name) => {'game': name};

BlockUse use(RowsDoc d, String block, [Map<String, Object?>? args]) => BlockUse(id: d.newId('b'), blockId: block, args: args);

EventRow row(RowsDoc d, BlockUse event, {List<BlockUse> when = const [], List<BlockUse> then = const []}) {
  final r = EventRow(id: d.newId('r'), event: event, conditions: [...when], actions: [...then]);
  d.rows.add(r);
  return r;
}

RowsDoc doc(EmberProject p, String file) => (RowsDoc.parse(p.scripts[file]!) as RowsLoaded).doc;

/// Every state slot in [d] that names [value].
List<String> statesIn(RowsDoc d) => [
      for (final b in d.rows.expand((r) => r.blocks))
        if (b.args['state'] is String) b.args['state'] as String,
    ];

Future<void> openGameValues(WidgetTester tester, EmberProject p) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
    builder: (ctx) => TextButton(onPressed: () => GameValuesDialog.show(ctx, p), child: const Text('open')),
  ))));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// Types [name] in the state name box and presses OK.
Future<void> typeStateName(WidgetTester tester, String name) async {
  await tester.enterText(find.byKey(const Key('state-name')), name);
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

Future<void> addState(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const Key('game-value-add-state')));
  await tester.pumpAndSettle();
  await typeStateName(tester, name);
}

Future<void> chooseType(WidgetTester tester, String type, {int row = 0}) async {
  await tester.tap(find.byKey(const Key('game-value-type')).at(row));
  await tester.pumpAndSettle();
  await tester.tap(find.text(type).last);
  await tester.pumpAndSettle();
}

Future<void> save(WidgetTester tester) async {
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
}

Widget host(Widget child) => MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 500, child: child))));

void main() {
  late EmberProject p;

  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    EmberScripts.instance.loadAll({});
    GameValues.instance.set([]);
    LogicHistory.instance.clear();
    p = EmberProject(id: 'p', name: 'P')..scenes['Main'] = EmberScene(name: 'Main');
  });
  tearDown(() {
    engine.stop();
    ProjectSession.instance.end();
  });

  /// Game value state (ready, playing, dead). Bird: 2 blocks on "dead"; Game: 1.
  void birdAndGame() {
    GameValues.instance.set([stateValue, scoreValue]);
    p.scripts[GameValues.fileName] = GameValues.instance.toJsonText();
    final bird = RowsDoc();
    row(bird, use(bird, 'event.frame'),
        when: [use(bird, 'cond.stateIs', {'value': game('state'), 'is': 'is', 'state': 'playing'})],
        then: [use(bird, 'act.setState', {'value': game('state'), 'state': 'dead'})]);
    row(bird, use(bird, 'event.stateBecomes', {'value': game('state'), 'state': 'dead'}), then: [use(bird, 'act.restart')]);
    LogicFiles.save(p, 'Bird.rows', bird);
    final g = RowsDoc();
    row(g, use(g, 'event.frame'), when: [use(g, 'cond.stateIs', {'value': game('state'), 'is': 'is not', 'state': 'dead'})], then: [use(g, 'act.restart')]);
    LogicFiles.save(p, 'Game.rows', g);
  }

  group('15. dialog', () {
    testWidgets('choosing State shows state chips and a "starts at" dropdown; spaces are allowed', (tester) async {
      await openGameValues(tester, p);
      await tester.tap(find.text('Add value'));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('game-value-name')), 'state');
      await chooseType(tester, 'State');
      expect(find.textContaining('One of a list you name, like ready, playing, game over.'), findsOneWidget);
      expect(find.byKey(const Key('game-value-initial')), findsNothing, reason: 'the start is picked from the states');
      expect(find.byKey(const Key('game-value-start')), findsOneWidget);
      await addState(tester, 'ready');
      await addState(tester, 'game over');
      expect(find.byKey(const Key('game-value-state-ready')), findsOneWidget);
      expect(find.byKey(const Key('game-value-state-game over')), findsOneWidget);
      await tester.tap(find.byKey(const Key('game-value-start')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('game over').last);
      await tester.pumpAndSettle();
      await save(tester);
      final v = GameValues.instance.byName('state')!;
      expect(v.states, ['ready', 'game over']);
      expect(v.initial, 'game over');
      expect(p.scripts[GameValues.fileName], contains('"states"'));
    });

    testWidgets('errors: no states, a duplicate', (tester) async {
      await openGameValues(tester, p);
      await tester.tap(find.text('Add value'));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('game-value-name')), 'state');
      await chooseType(tester, 'State');
      await save(tester);
      expect(find.textContaining('"state" needs at least one state.'), findsOneWidget);
      await addState(tester, 'ready');
      await addState(tester, 'ready');
      await save(tester);
      expect(find.textContaining('The state "ready" is in "state" twice.'), findsOneWidget);
      expect(p.scripts.containsKey(GameValues.fileName), isFalse, reason: 'nothing saved');
    });

    testWidgets('errors: a line break in a state name', (tester) async {
      GameValues.instance.set([const GameValue(name: 'state', type: GameValueType.text, initial: 'a', states: ['a', 'b\nc'])]);
      await openGameValues(tester, p);
      await save(tester);
      expect(find.textContaining("A state name can't have a line break"), findsOneWidget);
      expect(p.scripts.containsKey(GameValues.fileName), isFalse);
      expect(stateNameError('b\nc'), isNotNull);
      expect(stateNameError('game over'), isNull);
      expect(stateNameError('x' * 25), isNotNull, reason: 'up to 24 characters');
    });

    testWidgets('"Kept until the game closes" on a State value shows the hint', (tester) async {
      GameValues.instance.set([stateValue]);
      await openGameValues(tester, p);
      const hint = 'Rows that react when it switches run again after a restart or level change.';
      expect(find.text(hint), findsNothing);
      await tester.tap(find.text('Back to start on restart'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kept until the game closes').last);
      await tester.pumpAndSettle();
      expect(find.text(hint), findsOneWidget);
    });

    testWidgets('a State can go back to Text', (tester) async {
      GameValues.instance.set([stateValue]);
      await openGameValues(tester, p);
      await chooseType(tester, 'Text');
      await save(tester);
      expect(GameValues.instance.byName('state')!.isState, isFalse);
      expect(GameValues.instance.byName('state')!.initial, 'ready');
    });
  });

  testWidgets('16. renaming dead → game over updates every block in every logic and regenerates', (tester) async {
    birdAndGame();
    await openGameValues(tester, p);
    await tester.tap(find.byKey(const Key('game-value-state-dead')));
    await tester.pumpAndSettle();
    await typeStateName(tester, 'game over');
    await save(tester);
    expect(GameValues.instance.byName('state')!.states, ['ready', 'playing', 'game over']);
    expect(statesIn(doc(p, 'Bird.rows')), ['playing', 'game over', 'game over']);
    expect(statesIn(doc(p, 'Game.rows')), ['game over']);
    expect(p.scripts['Bird.rows.ember'], contains('Game.data["state"] = "game over";'));
    expect(p.scripts['Game.rows.ember'], contains('Game.data["state"] != "game over"'));
    expect(EmberScripts.instance.compileError('Bird.rows.ember'), isNull);
  });

  testWidgets('I2. after a state rename, Logic undo cannot take a logic back out of step with the game values', (tester) async {
    birdAndGame();
    // Earlier edits of Bird, before the rename.
    final key = LogicHistory.keyOf('p', 'Bird.rows');
    LogicHistory.instance.record(key, p.scripts['Bird.rows']!);
    final earlier = doc(p, 'Bird.rows')..rows.first.enabled = false;
    LogicFiles.save(p, 'Bird.rows', earlier);
    LogicHistory.instance.record(key, p.scripts['Bird.rows']!);
    await openGameValues(tester, p);
    await tester.tap(find.byKey(const Key('game-value-state-dead')));
    await tester.pumpAndSettle();
    await typeStateName(tester, 'over');
    await save(tester);
    // Undo everything there is to undo: every version still agrees with game.values.
    for (final f in ['Bird.rows', 'Game.rows']) {
      final k = LogicHistory.keyOf('p', f);
      for (var json = p.scripts[f]; json != null; json = LogicHistory.instance.undo(k)) {
        final g = generateRows((RowsDoc.parse(json) as RowsLoaded).doc, logicName: f);
        expect(g.problems, isEmpty, reason: '$f: ${g.problems}');
        expect(json, isNot(contains('"dead"')), reason: f);
      }
    }
  });

  testWidgets('17. deleting a used state is blocked, naming the logics; an unused one goes', (tester) async {
    birdAndGame();
    await openGameValues(tester, p);
    Future<void> remove(String state) async {
      await tester.tap(find.descendant(of: find.byKey(Key('game-value-state-$state')), matching: find.byTooltip('Remove state')));
      await tester.pumpAndSettle();
    }

    await remove('dead');
    await save(tester);
    expect(find.text("'dead' is used by 3 blocks in Bird, Game. Change them first."), findsOneWidget);
    expect(GameValues.instance.byName('state')!.states, ['ready', 'playing', 'dead'], reason: 'nothing saved');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byKey(const Key('game-value-state-ready')), matching: find.byTooltip('Remove state')));
    await tester.pumpAndSettle();
    await save(tester);
    expect(GameValues.instance.byName('state')!.states, ['playing', 'dead']);
    expect(GameValues.instance.byName('state')!.initial, 'playing', reason: 'the start was removed: the first state');
  });

  group('18. Text → State', () {
    late String birdScript;
    late List<String> ids;

    void textState() {
      GameValues.instance.set([const GameValue(name: 'state', type: GameValueType.text, initial: 'ready'), scoreValue]);
      p.scripts[GameValues.fileName] = GameValues.instance.toJsonText();
      final bird = RowsDoc();
      row(bird, use(bird, 'event.frame'), when: [
        use(bird, 'cond.compare', {'a': game('state'), 'op': '==', 'b': {'text': 'playing'}}),
        use(bird, 'cond.compare', {'a': game('state'), 'op': '!=', 'b': {'text': 'dead'}}),
      ], then: [
        use(bird, 'act.set', {'target': game('state'), 'value': {'text': 'dead'}}),
        use(bird, 'act.set', {'target': game('score'), 'value': 0}),
      ]);
      LogicFiles.save(p, 'Bird.rows', bird);
      birdScript = p.scripts['Bird.rows.ember']!;
      ids = [for (final b in bird.rows.single.blocks) b.id];
    }

    testWidgets('the chips are prefilled; Convert rewrites the blocks, keeps their ids, and the scripts stay byte-identical', (tester) async {
      textState();
      await openGameValues(tester, p);
      await chooseType(tester, 'State');
      for (final s in ['ready', 'playing', 'dead']) {
        expect(find.byKey(Key('game-value-state-$s')), findsOneWidget, reason: s);
      }
      await save(tester);
      expect(find.text("Also turn 2 'state == …' checks and 1 'Set state to …' block into state blocks?"), findsOneWidget);
      await tester.tap(find.text('Convert'));
      await tester.pumpAndSettle();
      final bird = doc(p, 'Bird.rows');
      final r = bird.rows.single;
      expect([for (final b in r.blocks) b.id], ids);
      expect(r.conditions.map((c) => (c.blockId, c.args['is'], c.args['state'])), [('cond.stateIs', 'is', 'playing'), ('cond.stateIs', 'is not', 'dead')]);
      expect(r.actions.map((a) => a.blockId), ['act.setState', 'act.set']);
      expect(r.actions.first.args, {'value': game('state'), 'state': 'dead'});
      expect(p.scripts['Bird.rows.ember'], birdScript);
      expect(GameValues.instance.byName('state')!.states, ['ready', 'playing', 'dead']);
    });

    testWidgets('"Keep as they are" changes nothing in the logics', (tester) async {
      textState();
      final before = p.scripts['Bird.rows'];
      await openGameValues(tester, p);
      await chooseType(tester, 'State');
      await save(tester);
      await tester.tap(find.text('Keep as they are'));
      await tester.pumpAndSettle();
      expect(p.scripts['Bird.rows'], before);
      expect(p.scripts['Bird.rows.ember'], birdScript);
      expect(GameValues.instance.byName('state')!.isState, isTrue);
    });

    testWidgets('I1. renaming a prefilled chip converts the blocks using the old text to the new name', (tester) async {
      textState();
      await openGameValues(tester, p);
      await chooseType(tester, 'State');
      await tester.tap(find.byKey(const Key('game-value-state-dead')));
      await tester.pumpAndSettle();
      await typeStateName(tester, 'game over');
      await save(tester);
      expect(find.text("Also turn 2 'state == …' checks and 1 'Set state to …' block into state blocks?"), findsOneWidget);
      await tester.tap(find.text('Convert'));
      await tester.pumpAndSettle();
      final r = doc(p, 'Bird.rows').rows.single;
      expect([for (final b in r.blocks) (b.blockId, b.args['state'])], [
        ('event.frame', null),
        ('cond.stateIs', 'playing'),
        ('cond.stateIs', 'game over'),
        ('act.setState', 'game over'),
        ('act.set', null),
      ]);
      expect(GameValues.instance.byName('state')!.states, ['ready', 'playing', 'game over']);
      expect(generateRows(doc(p, 'Bird.rows'), logicName: 'Bird').problems, isEmpty);
      expect(p.scripts['Bird.rows.ember'], isNot(contains('"dead"')));
    });

    testWidgets('I1. "Keep as they are" after removing a chip: the compare with a text not in the list is a problem', (tester) async {
      textState();
      await openGameValues(tester, p);
      await chooseType(tester, 'State');
      await tester.tap(find.descendant(of: find.byKey(const Key('game-value-state-dead')), matching: find.byTooltip('Remove state')));
      await tester.pumpAndSettle();
      await save(tester);
      await tester.tap(find.text('Keep as they are'));
      await tester.pumpAndSettle();
      final g = generateRows(doc(p, 'Bird.rows'), logicName: 'Bird');
      expect(g.problems.map((x) => x.message).toSet(), {'"dead" is not one of state\'s states (ready, playing).'});
    });

    testWidgets('M3. compare texts are trimmed into one chip, and Save works', (tester) async {
      GameValues.instance.set([const GameValue(name: 'state', type: GameValueType.text, initial: 'ready')]);
      p.scripts[GameValues.fileName] = GameValues.instance.toJsonText();
      final bird = RowsDoc();
      row(bird, use(bird, 'event.frame'), when: [
        use(bird, 'cond.compare', {'a': game('state'), 'op': '==', 'b': {'text': ' ready'}}),
        use(bird, 'cond.compare', {'a': game('state'), 'op': '==', 'b': {'text': 'go '}}),
      ]);
      LogicFiles.save(p, 'Bird.rows', bird);
      await openGameValues(tester, p);
      await chooseType(tester, 'State');
      expect(find.byKey(const Key('game-value-state-ready')), findsOneWidget);
      expect(find.byKey(const Key('game-value-state-go')), findsOneWidget);
      expect(find.byType(InputChip), findsNWidgets(2));
      await save(tester);
      await tester.tap(find.text('Convert'));
      await tester.pumpAndSettle();
      expect(GameValues.instance.byName('state')!.states, ['ready', 'go']);
      expect(statesIn(doc(p, 'Bird.rows')), ['ready', 'go']);
    });
  });

  testWidgets('M1. a malformed states list loads cleaned, and the dialog can Save', (tester) async {
    GameValues.instance.load('[{"name":"state","type":"text","initial":"a","states":["a", 5, "b\\nc", "${'x' * 30}", null, " a "]}]');
    expect(GameValues.instance.byName('state')!.states, ['a']);
    await openGameValues(tester, p);
    await save(tester);
    expect(find.byType(AlertDialog), findsNothing, reason: 'saved and closed');
    expect(GameValues.instance.byName('state')!.states, ['a']);
  });

  group('I3. per-object overrides of a logic State value', () {
    late EmberEntity enemy, enemy3;

    Future<void> openLogicValues(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final d = RowsDoc(values: [modeValue]);
      row(d, use(d, 'event.frame'), when: [use(d, 'cond.stateIs', {'value': {'logic': 'mode'}, 'is': 'is', 'state': 'patrol'})]);
      LogicFiles.save(p, 'Enemy.rows', d);
      EmberEntity make(String name) => EmberEntity(name: name)..addComponent(Transform2DComponent(position: Vector2.zero(), size: Vector2(10, 10)));
      enemy = make('Enemy');
      LogicFiles.attach(enemy, 'Enemy.rows');
      enemy3 = make('Enemy 3');
      LogicFiles.attach(enemy3, 'Enemy.rows').vars['mode'] = 'chase';
      final main = p.scenes['Main']!..addEntity(enemy);
      p.scenes['Level 2'] = EmberScene(name: 'Level 2')..addEntity(enemy3);
      engine.loadScene(main);
      engine.selectEntity(enemy);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: LogicPanel(engine: engine, project: p))));
      await tester.pump();
      await tester.tap(find.byKey(const Key('logic-values')));
      await tester.pumpAndSettle();
    }

    Object? modeOf(EmberEntity e) => e.getComponent<ScriptComponent>()!.vars['mode'];

    testWidgets('renaming chase → hunt renames the overrides too, in every scene', (tester) async {
      await openLogicValues(tester);
      enemy.getComponent<ScriptComponent>()!.vars['mode'] = 'chase';
      await tester.tap(find.byKey(const Key('logic-value-state-chase')));
      await tester.pumpAndSettle();
      await typeStateName(tester, 'hunt');
      await save(tester);
      expect(doc(p, 'Enemy.rows').values.single.states, ['patrol', 'hunt']);
      expect(modeOf(enemy), 'hunt');
      expect(modeOf(enemy3), 'hunt', reason: 'another scene');
    });

    testWidgets('removing a state only an override uses is blocked', (tester) async {
      await openLogicValues(tester);
      final before = p.scripts['Enemy.rows'];
      await tester.tap(find.descendant(of: find.byKey(const Key('logic-value-state-chase')), matching: find.byTooltip('Remove state')));
      await tester.pumpAndSettle();
      await save(tester);
      expect(find.text("'chase' is used by 1 object (Enemy 3). Change them first."), findsOneWidget);
      expect(p.scripts['Enemy.rows'], before);
      expect(modeOf(enemy3), 'chase');
    });
  });

  group('19. pills', () {
    setUp(() => GameValues.instance.set([scoreValue, stateValue]));

    Future<void> pumpChip(WidgetTester tester, BlockUse u) => tester.pumpWidget(host(BlockChip(
          use: u,
          logicFile: 'Enemy.rows',
          readOnly: false,
          logicValues: const ['mode', 'speed'],
          logicValueDefs: const [modeValue, LogicValue(name: 'speed', type: GameValueType.number, initial: 1)],
          onChanged: (_) {},
        )));

    testWidgets('the state menu lists only the chosen value\'s states', (tester) async {
      await pumpChip(tester, BlockUse(id: 'b1', blockId: 'cond.stateIs', args: {'value': game('state'), 'is': 'is', 'state': 'playing'}));
      expect(find.text('state'), findsOneWidget);
      expect(find.text('playing'), findsOneWidget);
      await tester.tap(find.text('playing'));
      await tester.pumpAndSettle();
      for (final s in ['ready', 'dead']) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(find.text('patrol'), findsNothing);
    });

    testWidgets('the value menu offers only State values; switching resets a state not in the new list', (tester) async {
      BlockUse? changed;
      await tester.pumpWidget(host(BlockChip(
        use: BlockUse(id: 'b1', blockId: 'act.setState', args: {'value': game('state'), 'state': 'dead'}),
        logicFile: 'Enemy.rows',
        readOnly: false,
        logicValues: const ['mode', 'speed'],
        logicValueDefs: const [modeValue, LogicValue(name: 'speed', type: GameValueType.number, initial: 1)],
        onChanged: (x) => changed = x,
      )));
      await tester.tap(find.text('state'));
      await tester.pumpAndSettle();
      expect(find.text('state (game)'), findsOneWidget);
      expect(find.text('mode'), findsOneWidget);
      expect(find.text('score (game)'), findsNothing);
      expect(find.text('speed'), findsNothing);
      await tester.tap(find.text('mode'));
      await tester.pumpAndSettle();
      expect(changed!.args, {'value': {'logic': 'mode'}, 'state': 'patrol'});
    });

    testWidgets('with no State value, the value pill offers "Make a state value…"', (tester) async {
      GameValues.instance.set([scoreValue]);
      var made = 0;
      await tester.pumpWidget(host(BlockChip(
        use: BlockUse(id: 'b1', blockId: 'act.setState'),
        logicFile: 'Enemy.rows',
        readOnly: false,
        onMakeStateValue: () => made++,
        onChanged: (_) {},
      )));
      await tester.tap(find.text('…').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make a state value…'));
      await tester.pumpAndSettle();
      expect(made, 1);
    });

    testWidgets('on drop, the first game State value and its first state are filled in; otherwise the first logic one', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      RowsDoc? latest;
      final d = RowsDoc(values: [modeValue]);
      row(d, use(d, 'event.frame'));
      await tester.pumpWidget(_Harness(doc: d, onDoc: (x) => latest = x));
      await _findInTray(tester, 'switch');
      await _dragTo(tester, find.byKey(const ValueKey('tray-act.setState')), find.byKey(const Key('do-r2')));
      expect(latest!.rows.single.actions.single.args, {'value': game('state'), 'state': 'ready'});

      GameValues.instance.set([scoreValue]);
      await tester.pumpWidget(_Harness(doc: d, onDoc: (x) => latest = x, key: const ValueKey('again')));
      await _findInTray(tester, 'state');
      await _dragTo(tester, find.byKey(const ValueKey('tray-cond.stateIs')), find.byKey(const Key('if-r2')));
      expect(latest!.rows.single.conditions.single.args, {'value': {'logic': 'mode'}, 'is': 'is', 'state': 'patrol'});
    });

    testWidgets('searching "state" finds all three state blocks, with readable tray text', (tester) async {
      tester.view.physicalSize = const Size(600, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: const SizedBox(width: 400, height: 2800, child: BlockTray(target: null)))));
      await _findInTray(tester, 'state');
      for (final id in ['event.stateBecomes', 'cond.stateIs', 'act.setState']) {
        expect(find.byKey(ValueKey('tray-$id')), findsOneWidget, reason: id);
      }
      expect(trayLabel(BlockCatalog.instance.byId('event.stateBecomes')!), 'When [value] switches to [state]');
      expect(trayLabel(BlockCatalog.instance.byId('cond.stateIs')!), '[value] is / is not [state]');
      expect(trayLabel(BlockCatalog.instance.byId('act.setState')!), 'Switch [value] to [state]');
    });
  });

  testWidgets('20. the Logic card shows a dropdown for a logic State value', (tester) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final d = RowsDoc(values: [modeValue, const LogicValue(name: 'speed', type: GameValueType.number, initial: 3)]);
    LogicFiles.save(p, 'Enemy.rows', d);
    final scene = p.scenes['Main']!;
    final enemy = EmberEntity(name: 'Enemy')..addComponent(Transform2DComponent(position: Vector2.zero(), size: Vector2(10, 10)));
    LogicFiles.attach(enemy, 'Enemy.rows');
    scene.addEntity(enemy);
    engine.loadScene(scene);
    ProjectSession.instance.begin(p, content: () => {});
    engine.selectEntity(enemy);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.topRight, child: InspectorPanel(engine: engine)))));
    await tester.pump();
    final dropdowns = tester.widgetList<DropdownButton<String>>(find.byType(DropdownButton<String>));
    final mode = dropdowns.where((dd) => dd.items?.map((i) => i.value).join(',') == 'patrol,chase');
    expect(mode, hasLength(1));
    expect(mode.single.value, 'patrol');
    ProjectSession.instance.end();
    await tester.pump();
  });
}

class _Harness extends StatefulWidget {
  final RowsDoc doc;
  final void Function(RowsDoc) onDoc;
  const _Harness({super.key, required this.doc, required this.onDoc});
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late RowsDoc doc = widget.doc;
  @override
  Widget build(BuildContext context) => MaterialApp(
        home: Scaffold(
          body: Row(children: [
            const SizedBox(width: 260, height: 800, child: BlockTray(target: null)),
            Expanded(
              child: RowsEditor(
                logicFile: 'Enemy.rows',
                doc: doc,
                readOnly: false,
                onChanged: (d) {
                  setState(() => doc = d);
                  widget.onDoc(d);
                },
              ),
            ),
          ]),
        ),
      );
}

Future<void> _dragTo(WidgetTester tester, Finder from, Finder to) async {
  final g = await tester.startGesture(tester.getCenter(from));
  await g.moveBy(const Offset(20, 0));
  await tester.pump();
  await g.moveTo(tester.getCenter(to));
  await tester.pump();
  await g.up();
  await tester.pumpAndSettle();
}

Future<void> _findInTray(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(TextField).first, query);
  await tester.pump();
}
