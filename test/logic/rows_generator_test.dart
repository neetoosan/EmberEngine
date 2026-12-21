import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/logic/block_catalog.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/two_d/flame_components.dart';
import 'package:ember_engine/subsystems/ui/ui_text.dart';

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

  group('text with values', () {
    const stateValue = GameValue(name: 'state', type: GameValueType.text, initial: 'ready');
    const best = LogicValue(name: 'best', type: GameValueType.number, initial: 0);

    setUp(() => GameValues.instance.set([scoreValue, stateValue]));

    /// When the game starts → set the text of Msg to [text]. The action is b3.
    RowsDoc textDoc(Object? text, {List<LogicValue> values = const []}) {
      final d = RowsDoc()..values.addAll(values);
      d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.start'), actions: [
        use(d, 'act.text', {'entityName': 'Msg', 'text': text}),
      ]));
      return d;
    }

    /// Runs [d] with [data] as game values and returns what Msg shows.
    String shown(RowsDoc d, {Map<String, Object?> data = const {}}) {
      engine.stop();
      final g = generateRows(d, logicName: 'T');
      expect(g.problems, isEmpty);
      runScript('T.rows.ember', g.source);
      final msg = EmberEntity(name: 'Msg')..addComponent(UITextComponent(text: ''));
      final e = box('T', Vector2.zero(), script: 'T.rows.ember');
      // Play resets Game.data to the starting values, so start there.
      GameValues.instance.set([
        for (final v in GameValues.instance.all) data.containsKey(v.name) ? GameValue(name: v.name, type: v.type, initial: data[v.name]!) : v,
      ]);
      engine.loadScene(EmberScene()..addEntity(msg)..addEntity(e));
      engine.step();
      expect(scripts.problems, isEmpty);
      return msg.getComponent<UITextComponent>()!.text;
    }

    Map<String, Object?> parts(List<Object> p) => {'parts': p};

    test('game and logic values render inside one string, and it compiles', () {
      final d = textDoc(
          parts([
            {'text': 'GAME OVER\n\nScore '},
            {'game': 'score'},
            {'text': '    Best '},
            {'logic': 'best', 'digits': 0},
            {'text': '\n\nClick or Space to retry'},
          ]),
          values: [best]);
      final src = generateRows(d, logicName: 'T').source;
      expect(src.split('\n'), contains(r'  setText("Msg", "GAME OVER\n\nScore ${formatNumber(Game.data["score"], 0)}    Best ${formatNumber(best, 0)}\n\nClick or Space to retry");'));
      expect(EmberScripts.check('t.ember', src), isNull);
    });

    test('numbers print rounded, or with the digits asked for', () {
      final d = textDoc(parts([
        {'game': 'score'},
      ]));
      expect(shown(d, data: {'score': 12.6}), '13');
      expect(shown(d, data: {'score': 5.0}), '5');
      expect(shown(d, data: {'score': 12.5}), '13');
      final one = textDoc(parts([
        {'game': 'score', 'digits': 1},
      ]));
      expect(generateRows(one, logicName: 'T').source, contains(r'${formatNumber(Game.data["score"], 1)}'));
      expect(shown(one, data: {'score': 12.64}), '12.6');
      final two = textDoc(parts([
        {'game': 'score', 'digits': 2},
      ]));
      expect(shown(two, data: {'score': 3}), '3.00');
    });

    test('a text value is not rounded', () {
      final d = textDoc(parts([
        {'text': 'State: '},
        {'game': 'state'},
      ]));
      final src = generateRows(d, logicName: 'T').source;
      expect(src, contains(r'"State: ${Game.data["state"]}"'));
      expect(src, isNot(contains('.round()')));
      expect(src, isNot(contains('formatNumber')));
      expect(shown(d, data: {'state': 'dead'}), 'State: dead');
    });

    test('typed text is only data: quotes, \$, \${}, backslashes, braces and brackets print as typed', () {
      const typed = 'He said "hi" \$score \${1+1} C:\\dir {x} [y]\nnext line';
      expect(shown(textDoc(parts([{'text': typed}]))), typed);
      expect(shown(textDoc(parts([{'text': typed}, {'game': 'score'}])), data: {'score': 2}), '${typed}2');
    });

    test('text cannot break out of its string', () {
      const evil = '"); restart(); ("';
      final d = textDoc(parts([{'text': evil}, {'game': 'score'}]));
      expect(shown(d, data: {'score': 1}), '${evil}1');
      final before = engine.activeScene;
      frames(3);
      expect(identical(engine.activeScene, before), isTrue, reason: 'restart was not called');
    });

    test('a missing game value inside text → a problem on the action, which is left out', () {
      final d = textDoc(parts([{'text': 'Lives '}, {'game': 'ghost'}]));
      final g = generateRows(d, logicName: 'T');
      expect(g.problems.single.elementId, 'b3');
      expect(g.problems.single.message, contains('ghost'));
      expect(g.source, isNot(contains('setText')));
      expect(EmberScripts.check('t.ember', g.source), isNull);
    });

    test('a missing logic value inside text → a problem on the action, which is left out', () {
      final d = textDoc(parts([{'text': 'Best '}, {'logic': 'nope'}]));
      final g = generateRows(d, logicName: 'T');
      expect(g.problems.single.elementId, 'b3');
      expect(g.problems.single.message, contains('nope'));
      expect(g.source, isNot(contains('setText')));
    });

    test('malformed parts → a problem, not a crash', () {
      for (final bad in <Object>[
        {'parts': 'GAME OVER'}, // not a list
        parts([{'colour': 'red'}]), // unknown key
        parts([{'text': 'a', 'game': 'score'}]), // unknown key next to text
        parts(['plain']), // a part that is not an object
        parts([{'game': 'score', 'digits': 3}]), // digits out of range
        parts([{'game': 'score', 'digits': 'two'}]),
        parts([{'game': 5, 'logic': 'best'}]), // the name is not text
        parts([{'game': 'score', 'logic': 7}]), // both keys
        parts([{'game': 'a', 'logic': 'b'}]),
        parts([{'logic': 5}]),
      ]) {
        final g = generateRows(textDoc(bad), logicName: 'T');
        expect(g.problems.map((p) => p.elementId), ['b3'], reason: '$bad');
        expect(g.source, isNot(contains('setText')), reason: '$bad');
      }
    });

    test('a number that is not finite, or a number value holding text, still shows', () {
      final d = RowsDoc()..values.add(best);
      d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.start'), actions: [
        use(d, 'act.set', {'target': {'logic': 'best'}, 'value': {'formula': '1e308 * 10'}}),
        use(d, 'act.text', {'entityName': 'Msg', 'text': parts([{'logic': 'best'}])}),
      ]));
      expect(shown(d), 'Infinity');
      expect(shown(textDoc(parts([{'game': 'score', 'digits': 1}])), data: {'score': 'abc'}), 'abc');
    });

    test('formatNumber: finite numbers rounded or fixed, anything else as it is', () {
      runScript('F.ember', 'var a = formatNumber(12.6, 0);\nvar b = formatNumber(12.64, 1);\nvar c = formatNumber(3, 2);\n'
          'var d = formatNumber(1e308 * 10, 0);\nvar e = formatNumber("abc", 1);\nvar f = formatNumber(5.0, 0);\nvar g = formatNumber(true, 0);');
      final e = box('F', Vector2.zero(), script: 'F.ember');
      engine.loadScene(EmberScene()..addEntity(e));
      engine.step();
      expect(scripts.problems, isEmpty);
      final s = scriptOf(e);
      expect([for (final k in ['a', 'b', 'c', 'd', 'e', 'f', 'g']) s.field(k)], ['13', '12.6', '3.00', 'Infinity', 'abc', '5', 'true']);
    });

    test('a logic name that is not a word is refused, never written into the code', () {
      final slot = BlockCatalog.instance.byId('act.text')!.slot('text')!;
      expect(
          () => renderSlot(slot, {
                'parts': [
                  {'logic': 'x}"); restart(); ("'},
                ],
              }),
          throwsA(isA<SlotRenderError>()));
      expect(() => renderSlot(slot, {'logic': 'x; restart()'}), throwsA(isA<SlotRenderError>()));
    });

    test('damaged parts in an event slot (shown in the row comment) do not crash', () {
      final d = RowsDoc();
      d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.button', {
        'name': parts([{'game': 5, 'logic': 'best'}]),
      }), actions: [use(d, 'act.restart')]));
      expect(() => generateRows(d, logicName: 'T'), returnsNormally);
    });

    test('parts without values generate the same code as plain text', () {
      final plain = generateRows(textDoc({'text': r'Say "hi" for $5' '\n' r'now \o/'}), logicName: 'T').source;
      final split = generateRows(
          textDoc(parts([
            {'text': 'Say "hi" '},
            {'text': r'for $5' '\n'},
            {'text': r'now \o/'},
          ])),
          logicName: 'T');
      expect(split.problems, isEmpty);
      expect(split.source, plain);
    });

    test('empty parts → ""', () {
      final src = generateRows(textDoc(parts([])), logicName: 'T').source;
      expect(src, contains('setText("Msg", "");'));
    });

    test('values are always written as \${...}, so text right after them stays text', () {
      final d = textDoc(parts([{'logic': 'best'}, {'text': 'pts'}]), values: [const LogicValue(name: 'best', type: GameValueType.text, initial: '')]);
      expect(generateRows(d, logicName: 'T').source, contains(r'"${best}pts"'));
    });

    test('newlines in text never break a row comment', () {
      Object nasty(int i) => i.isEven ? {'text': 'a\nrestart();\r\nb'} : parts([{'text': 'a\nrestart();\n'}, {'game': 'score'}]);
      for (var i = 0; i < 2; i++) {
        final d = RowsDoc()..values.add(const LogicValue(name: 'n', type: GameValueType.number, initial: 0));
        d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.reaches', {'value': {'logic': 'n'}, 'target': nasty(i)}), actions: [use(d, 'act.restart')]));
        d.rows.add(EventRow(id: d.newId('r'), event: use(d, 'event.button', {'name': 'go\nrestart();'}), actions: [use(d, 'act.restart')]));
        final g = generateRows(d, logicName: 'T');
        for (final line in g.source.split('\n')) {
          final t = line.trim();
          // restart(); only as a real action line, or as data inside a string
          expect(t.startsWith('//') || !t.contains('restart();') || t == 'restart();' || t.contains('"'), isTrue, reason: line);
          expect(line.trim(), isNot(startsWith('b')), reason: line);
        }
        expect(g.source.split('\n').where((l) => l.contains('// Row')), hasLength(2));
        expect(EmberScripts.check('t.ember', g.source), isNull);
      }
    });
  });
}
