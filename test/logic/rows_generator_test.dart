import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/two_d/flame_components.dart';

EmberEngine get engine => EmberEngine.instance;
EmberScripts get scripts => EmberScripts.instance;

EmberEntity box(String name, Vector2 at, {String? script, Set<String>? tags}) {
  final e = EmberEntity(name: name, tags: tags)
    ..addComponent(Transform2DComponent(position: at, size: Vector2(20, 20)))
    ..addComponent(FlameHitbox2DComponent(size: Vector2(20, 20), isSolid: false, debugDraw: false));
  if (script != null) e.addComponent(ScriptComponent(scriptName: script));
  return e;
}

EmberScriptBehavior scriptOf(EmberEntity e) => e.getComponent<ScriptComponent>()!.scriptInstance as EmberScriptBehavior;

void frames(int n) {
  for (var i = 0; i < n; i++) {
    engine.step();
  }
}

BlockUse use(RowsDoc d, String block, [Map<String, Object?>? args]) => BlockUse(id: d.newId('b'), blockId: block, args: args);

/// When touched by a "player" → add 1 to score, play coin sound, destroy self.
/// Every frame, if my x < 60 → custom code moves right.
RowsDoc coinDoc() {
  final d = RowsDoc();
  d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.touched', {'who': {'kind': 'tag', 'value': 'player'}}), actions: [
    use(d, 'act.add', {'amount': 1, 'target': {'game': 'score'}}),
    use(d, 'act.sound', {'sound': 'coin', 'volume': 0.6}),
    use(d, 'act.destroy', {'who': 'self'}),
  ]));
  d.rows.add(EventRow(
    id: d.newId('r'),
    event: use(d, 'event.frame'),
    conditions: [use(d, 'cond.compare', {'a': {'block': {'id': 'v1', 'block': 'val.selfX', 'args': {}}}, 'op': '<', 'b': 60})],
    actions: [use(d, 'act.code', {'code': 'self.x += 10 * dt;'})],
  ));
  return d;
}

const scoreValue = GameValue(name: 'score', type: GameValueType.number, initial: 0);

void runScript(String file, String source) {
  expect(scripts.update(file, source), isNull, reason: source);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    scripts.loadAll({});
    GameValues.instance.set([scoreValue]);
  });
  tearDown(engine.stop);

  test('coin rows match the golden', () {
    final golden = File('test/logic/goldens/coin.ember');
    expect(generateRows(coinDoc(), logicName: 'Coin').source, golden.readAsStringSync().replaceAll('\r\n', '\n'));
  });

  test('deterministic', () {
    expect(generateRows(coinDoc(), logicName: 'X').source, generateRows(coinDoc(), logicName: 'X').source);
  });

  test('trace only when asked', () {
    expect(generateRows(coinDoc(), logicName: 'Coin').source, isNot(contains('logicRan')));
    final traced = generateRows(coinDoc(), logicName: 'Coin', trace: true).source;
    expect(traced, contains('logicRan("r1");'));
    expect(traced, contains('logicRan("b3");'));
  });

  test('generated code compiles', () {
    expect(EmberScripts.check('c.ember', generateRows(coinDoc(), logicName: 'Coin').source), isNull);
  });

  test('logic values become top-level vars', () {
    final d = coinDoc()..values.add(const LogicValue(name: 'speed', type: GameValueType.number, initial: 120));
    expect(generateRows(d, logicName: 'Coin').source, contains('var speed = 120;'));
  });

  test('disabled rows are left out but keep their number', () {
    final d = coinDoc();
    d.rows.first.enabled = false;
    final src = generateRows(d, logicName: 'Coin').source;
    expect(src, isNot(contains('// Row 1')));
    expect(src, contains('// Row 2'));
  });

  test('missing game value → problem on the block, no throw', () {
    final d = RowsDoc();
    d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.start'), actions: [
      use(d, 'act.sound', {'sound': 'coin', 'volume': 1}),
      use(d, 'act.add', {'amount': 1, 'target': {'game': 'ghost'}}),
    ]));
    final g = generateRows(d, logicName: 'X');
    expect(g.problems.single.elementId, 'b4'); // r1, event b2, sound b3, add b4
    expect(EmberScripts.check('x.ember', g.source), isNull);
    expect(g.source, contains('playSound'));
  });

  test('a broken formula → problem, and the row does not run', () {
    final d = RowsDoc();
    d.rows.add(EventRow(
      id: d.newId('r'),
      event: use(d, 'event.start'),
      conditions: [use(d, 'cond.compare', {'a': {'formula': '3 +* 4'}, 'op': '>', 'b': 1})],
      actions: [use(d, 'act.restart')],
    ));
    final g = generateRows(d, logicName: 'X');
    expect(g.problems.single.elementId, 'b3'); // r1, event b2, condition b3
    expect(EmberScripts.check('x.ember', g.source), isNull);
    expect(g.source, contains('if (false)'));
  });

  test('a block that needs dt in a non-frame row → problem, left out', () {
    final d = RowsDoc();
    d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.start'), actions: [use(d, 'act.move', {'x': 1, 'y': 0})]));
    final g = generateRows(d, logicName: 'X');
    expect(g.problems.single.elementId, 'b3');
    expect(g.problems.single.message, contains('Every frame'));
    expect(g.source, isNot(contains('dt;')));
  });

  test('"other" outside a touch row → problem', () {
    final d = RowsDoc();
    d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.start'), actions: [use(d, 'act.destroy', {'who': 'other'})]));
    expect(generateRows(d, logicName: 'X').problems.single.elementId, 'b3');
  });

  test('unknown block → problem, no throw', () {
    final d = RowsDoc();
    d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.start'), actions: [use(d, 'act.fromTheFuture')]));
    expect(generateRows(d, logicName: 'X').problems.single.elementId, 'b3');
  });

  test('text slots are escaped', () {
    final d = RowsDoc();
    d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.start'), actions: [
      use(d, 'act.text', {'entityName': 'Msg', 'text': {'text': 'Say "hi" for \$5\nnow \\o/'}}),
    ]));
    expect(EmberScripts.check('x.ember', generateRows(d, logicName: 'X').source), isNull);
  });

  test('coin runtime: touching the player adds score, plays sound, destroys coin', () {
    runScript('Coin.rows.ember', generateRows(coinDoc(), logicName: 'Coin').source);
    final player = box('Player', Vector2(200, 0), tags: {'player'});
    final coin = box('Coin', Vector2(190, 0), script: 'Coin.rows.ember');
    engine.loadScene(EmberScene()..addEntity(player)..addEntity(coin));
    engine.step();
    frames(3);
    expect(scripts.problems, isEmpty);
    expect(scripts.gameData['score'], 1);
    expect(coin.scene, isNull);
  });

  test('"every N seconds" fires on time', () {
    final d = RowsDoc()..values.add(const LogicValue(name: 'n', type: GameValueType.number, initial: 0));
    d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.every', {'seconds': 0.5}), actions: [use(d, 'act.add', {'amount': 1, 'target': {'logic': 'n'}})]));
    runScript('E.rows.ember', generateRows(d, logicName: 'E').source);
    final e = box('E', Vector2.zero(), script: 'E.rows.ember');
    engine.loadScene(EmberScene()..addEntity(e));
    engine.step();
    frames(125);
    expect(scriptOf(e).field('n'), 4);
  });

  test('"when value reaches" fires once when it becomes true', () {
    final d = RowsDoc()
      ..values.add(const LogicValue(name: 't', type: GameValueType.number, initial: 0))
      ..values.add(const LogicValue(name: 'hits', type: GameValueType.number, initial: 0));
    d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.frame'), actions: [use(d, 'act.addPerSecond', {'target': {'logic': 't'}, 'amount': 1})]));
    d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.reaches', {'value': {'logic': 't'}, 'target': 1}), actions: [use(d, 'act.add', {'amount': 1, 'target': {'logic': 'hits'}})]));
    runScript('R.rows.ember', generateRows(d, logicName: 'R').source);
    final e = box('R', Vector2.zero(), script: 'R.rows.ember');
    engine.loadScene(EmberScene()..addEntity(e));
    engine.step();
    frames(120);
    expect(scriptOf(e).field('hits'), 1);
  });

  test('"when value reaches" also works counting down, and not on the first frame', () {
    final d = RowsDoc()
      ..values.add(const LogicValue(name: 'lives', type: GameValueType.number, initial: 3))
      ..values.add(const LogicValue(name: 'overs', type: GameValueType.number, initial: 0));
    d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.frame'), actions: [use(d, 'act.addPerSecond', {'target': {'logic': 'lives'}, 'amount': -1})]));
    d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.reaches', {'value': {'logic': 'lives'}, 'target': 0}), actions: [use(d, 'act.add', {'amount': 1, 'target': {'logic': 'overs'}})]));
    runScript('L.rows.ember', generateRows(d, logicName: 'L').source);
    final e = box('L', Vector2.zero(), script: 'L.rows.ember');
    engine.loadScene(EmberScene()..addEntity(e));
    engine.step();
    frames(60);
    expect(scriptOf(e).field('overs'), 0, reason: 'lives is 3, then 2: it has not reached 0');
    frames(150);
    expect(scriptOf(e).field('overs'), 1, reason: 'reached 0 once, then kept going down');
  });

  RowsDoc waitDoc(String mode, {required bool onlyFirstSecond}) {
    final d = RowsDoc()
      ..values.add(const LogicValue(name: 't', type: GameValueType.number, initial: 0))
      ..values.add(const LogicValue(name: 'n', type: GameValueType.number, initial: 0))
      ..values.add(const LogicValue(name: 'm', type: GameValueType.number, initial: 0));
    d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.frame'), actions: [use(d, 'act.addPerSecond', {'target': {'logic': 't'}, 'amount': 1})]));
    d.rows.add(EventRow(
      id: d.newId('r'),
      event: use(d, 'event.frame'),
      conditions: [if (onlyFirstSecond) use(d, 'cond.compare', {'a': {'logic': 't'}, 'op': '<', 'b': 1})],
      actions: [
        use(d, 'act.add', {'amount': 1, 'target': {'logic': 'n'}}),
        use(d, 'act.wait', {'seconds': mode == 'restart' ? 0.5 : 1, 'mode': mode}),
        use(d, 'act.add', {'amount': 1, 'target': {'logic': 'm'}}),
      ],
    ));
    return d;
  }

  EmberEntity runWait(RowsDoc d, int n) {
    runScript('W.rows.ember', generateRows(d, logicName: 'W').source);
    final e = box('W', Vector2.zero(), script: 'W.rows.ember');
    engine.loadScene(EmberScene()..addEntity(e));
    engine.step();
    frames(n);
    expect(scripts.problems, isEmpty);
    return e;
  }

  test('every-frame Wait (ignore) runs the delayed actions once per period', () {
    final e = runWait(waitDoc('ignore', onlyFirstSecond: false), 125);
    expect(scriptOf(e).field('m'), 2);
    expect(scriptOf(e).field('n'), greaterThan(120));
  });

  test('Wait (restart) only fires after the triggers stop', () {
    final e = runWait(waitDoc('restart', onlyFirstSecond: true), 120);
    expect(scriptOf(e).field('m'), 1);
  });

  test('line map points back to the block', () {
    final g = generateRows(coinDoc(), logicName: 'Coin');
    final lines = g.source.split('\n');
    final i = lines.indexWhere((l) => l.contains('Game.data["score"] += 1;'));
    expect(g.lineToElement[i + 1], 'b3');
  });

  test('a structurally damaged nested block is a problem, not a crash', () {
    final r = RowsDoc.parse('{"format":"ember-rows","version":1,"style":"rows","nextId":5,"values":[],"rows":[{"id":"r1",'
        '"event":{"id":"b1","block":"event.start","args":{}},"conditions":[],"anyOf":false,"otherwise":[],"enabled":true,"comment":"",'
        '"actions":[{"id":"b2","block":"act.setPos","args":{"x":{"block":{"block":"val.selfX"}},"y":0}}]}]}');
    final doc = r is RowsLoaded ? r.doc : null;
    if (doc == null) return; // refusing the file at parse time is also fine
    final g = generateRows(doc, logicName: 'Broken');
    expect(g.problems.map((p) => p.elementId), contains('b2'));
  });
}
