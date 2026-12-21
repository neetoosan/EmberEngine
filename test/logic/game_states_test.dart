import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/doctor.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/api.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

EmberEngine get engine => EmberEngine.instance;
EmberScripts get scripts => EmberScripts.instance;

const stateValue = GameValue(name: 'state', type: GameValueType.text, initial: 'ready', states: ['ready', 'playing', 'game over']);
const firedValue = GameValue(name: 'fired', type: GameValueType.number, initial: 0, lifetime: GameValueLifetime.keepForRun);
const goValue = GameValue(name: 'go', type: GameValueType.flag, initial: false);
const scoreValue = GameValue(name: 'score', type: GameValueType.number, initial: 0);
const nameValue = GameValue(name: 'title', type: GameValueType.text, initial: 'Hi');
const allValues = [stateValue, firedValue, goValue, scoreValue, nameValue];

const modeValue = LogicValue(name: 'mode', type: GameValueType.text, initial: 'patrol', states: ['patrol', 'chase']);

BlockUse use(RowsDoc d, String block, [Map<String, Object?>? args]) => BlockUse(id: d.newId('b'), blockId: block, args: args);

EventRow row(RowsDoc d, BlockUse event, {List<BlockUse> when = const [], required List<BlockUse> then}) {
  final r = EventRow(id: d.newId('r'), event: event, conditions: [...when], actions: [...then]);
  d.rows.add(r);
  return r;
}

Map<String, Object?> game(String name) => {'game': name};
Map<String, Object?> logic(String name) => {'logic': name};

BlockUse stateIs(RowsDoc d, Map<String, Object?> value, String state, {bool not = false}) =>
    use(d, 'cond.stateIs', {'value': value, 'is': not ? 'is not' : 'is', 'state': state});
BlockUse setState(RowsDoc d, Map<String, Object?> value, String state) => use(d, 'act.setState', {'value': value, 'state': state});
BlockUse becomes(RowsDoc d, Map<String, Object?> value, String state) => use(d, 'event.stateBecomes', {'value': value, 'state': state});
BlockUse addFired(RowsDoc d) => use(d, 'act.add', {'amount': 1, 'target': game('fired')});

GeneratedScript gen(RowsDoc d) => generateRows(d, logicName: 'Game', gameValues: allValues);

EmberEntity thing(String script) => EmberEntity(name: 'Thing')
  ..addComponent(Transform2DComponent(position: Vector2(100, 100), size: Vector2(20, 20)))
  ..addComponent(ScriptComponent(scriptName: script));

/// Plays [d] on one object.
EmberEntity play(RowsDoc d) {
  final g = gen(d);
  expect(g.problems, isEmpty, reason: '${g.problems}');
  expect(scripts.update('Game.rows.ember', g.source), isNull, reason: g.source);
  final e = thing('Game.rows.ember');
  engine.loadScene(EmberScene()..addEntity(e));
  engine.step();
  return e;
}

void frames(int n) {
  for (var i = 0; i < n; i++) {
    engine.step();
  }
}

Object? data(String name) => scripts.gameData[name];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    scripts.loadAll({});
    GameValues.instance.set(allValues);
  });
  tearDown(() {
    expect(scripts.problems.map((p) => '$p'), isEmpty, reason: 'scripts ran without errors');
    engine.stop();
  });

  group('model', () {
    test('1. a State game value round-trips: on disk it is "type": "text" plus states', () {
      final json = stateValue.toJson();
      expect(json, {
        'name': 'state',
        'type': 'text',
        'initial': 'ready',
        'lifetime': 'resetOnRestart',
        'states': ['ready', 'playing', 'game over'],
      });
      final back = GameValue.fromJson(jsonDecode(jsonEncode(json)) as Map);
      expect(back.isState, isTrue);
      expect(back.type, GameValueType.text);
      expect(back.states, ['ready', 'playing', 'game over']);
      expect(back.toJson(), json);
      GameValues.instance.set([stateValue]);
      GameValues.instance.load(GameValues.instance.toJsonText());
      expect(GameValues.instance.all.single.toJson(), json);
      // Plain text stays as it was on disk.
      expect(nameValue.isState, isFalse);
      expect(nameValue.toJson().containsKey('states'), isFalse);
    });

    test('2. a start not in the list becomes the first state; an empty list is plain text; trimmed duplicates are dropped', () {
      final v = GameValue.fromJson({'name': 'state', 'type': 'text', 'initial': 'dead', 'states': [' ready ', 'playing', 'ready', '', '   ', 'playing ']});
      expect(v.states, ['ready', 'playing']);
      expect(v.initial, 'ready');
      final empty = GameValue.fromJson({'name': 'state', 'type': 'text', 'initial': 'dead', 'states': []});
      expect(empty.isState, isFalse);
      expect(empty.states, isNull);
      expect(empty.initial, 'dead');
      expect(GameValue.fromJson({'name': 'n', 'type': 'number', 'initial': 3, 'states': ['a']}).isState, isFalse, reason: 'only text values have states');
      expect(GameValue.fromJson({'name': 's', 'type': 'text', 'initial': 'b', 'states': ['a', 'b']}).initial, 'b');
    });

    test('3. a LogicValue with states round-trips and generates a plain-string var', () {
      final back = LogicValue.fromJson(jsonDecode(jsonEncode(modeValue.toJson())));
      expect(back.states, ['patrol', 'chase']);
      expect(back.isState, isTrue);
      expect(back.toJson(), modeValue.toJson());
      final d = RowsDoc(values: [modeValue]);
      final reloaded = (RowsDoc.parse(d.toJsonText()) as RowsLoaded).doc;
      expect(reloaded.values.single.states, ['patrol', 'chase']);
      expect(gen(reloaded).source, contains('var mode = "patrol";'));
    });
  });

  group('generator', () {
    test('4. cond.stateIs: is and is not, on a game value and a logic value', () {
      final d = RowsDoc(values: [modeValue]);
      row(d, use(d, 'event.frame'), when: [stateIs(d, game('state'), 'playing')], then: [use(d, 'act.restart')]);
      row(d, use(d, 'event.frame'), when: [stateIs(d, game('state'), 'game over', not: true)], then: [use(d, 'act.restart')]);
      row(d, use(d, 'event.frame'), when: [stateIs(d, logic('mode'), 'chase')], then: [use(d, 'act.restart')]);
      row(d, use(d, 'event.frame'), when: [stateIs(d, logic('mode'), 'chase', not: true)], then: [use(d, 'act.restart')]);
      final g = gen(d);
      expect(g.problems, isEmpty);
      expect(g.source, contains('if (Game.data["state"] == "playing") {'));
      expect(g.source, contains('if (Game.data["state"] != "game over") {'));
      expect(g.source, contains('if (mode == "chase") {'));
      expect(g.source, contains('if (mode != "chase") {'));
      expect(EmberScripts.check('g.ember', g.source), isNull);
    });

    test('5. act.setState: exact code', () {
      final d = RowsDoc(values: [modeValue]);
      row(d, use(d, 'event.start'), then: [setState(d, game('state'), 'game over'), setState(d, logic('mode'), 'chase')]);
      final g = gen(d);
      expect(g.problems, isEmpty);
      expect(g.source, contains('  Game.data["state"] = "game over";\n  mode = "chase";\n'));
    });

    test('6. event.stateBecomes matches the golden', () {
      final d = RowsDoc()
        ..rows.add(EventRow(
          id: 'r7',
          event: BlockUse(id: 'b8', blockId: 'event.stateBecomes', args: {'value': game('state'), 'state': 'game over'}),
          actions: [BlockUse(id: 'b9', blockId: 'act.sound', args: {'sound': 'hit', 'volume': 0.9})],
        ));
      final g = gen(d);
      expect(g.problems, isEmpty);
      expect(g.source, '''
// Generated by Ember from Game. Edit it in the Logic tab.

var _was_r7 = null;

void onUpdate(dt) {
  // Row 1: When state switches to "game over"
  var _now_r7 = Game.data["state"];
  if (_now_r7 == "game over" && _was_r7 != "game over") {
    playSound("hit", volume: 0.9);
  }
  _was_r7 = _now_r7;
}
''');
      expect(EmberScripts.check('g.ember', g.source), isNull);
    });

    test('7. switches to: once per switch, not while it stays, again after leaving and returning', () {
      final d = RowsDoc();
      row(d, becomes(d, game('state'), 'playing'), then: [addFired(d)]);
      play(d);
      frames(3);
      expect(data('fired'), 0, reason: 'state is ready');
      scripts.gameData['state'] = 'playing';
      engine.step();
      expect(data('fired'), 1);
      frames(10);
      expect(data('fired'), 1, reason: 'does not fire again while it stays');
      scripts.gameData['state'] = 'ready';
      engine.step();
      scripts.gameData['state'] = 'playing';
      engine.step();
      expect(data('fired'), 2, reason: 'fires again after leaving and returning');
    });

    test('7. switches to: fires on the first frame if the value already is that state, and for a spawned copy', () {
      GameValues.instance.set([
        const GameValue(name: 'state', type: GameValueType.text, initial: 'playing', states: ['ready', 'playing']),
        firedValue,
      ]);
      final d = RowsDoc();
      row(d, becomes(d, game('state'), 'playing'), then: [addFired(d)]);
      final e = play(d);
      expect(data('fired'), 1, reason: 'first frame');
      frames(5);
      expect(data('fired'), 1);
      spawnCopy(e, Vector2(10, 10));
      frames(2);
      expect(data('fired'), 2, reason: 'the copy fires on its first frame, the original does not');
    });

    test('8. an earlier switching row fires the event the same frame; a later one, the next frame', () {
      BlockUse goOn(RowsDoc d) => use(d, 'cond.compare', {'a': game('go'), 'op': '==', 'b': true});
      final earlier = RowsDoc();
      row(earlier, use(earlier, 'event.frame'), when: [goOn(earlier)], then: [setState(earlier, game('state'), 'playing')]);
      row(earlier, becomes(earlier, game('state'), 'playing'), then: [addFired(earlier)]);
      play(earlier);
      frames(2);
      scripts.gameData['go'] = true;
      engine.step();
      expect(data('fired'), 1, reason: 'same frame');

      engine.stop();
      scripts.loadAll({});
      GameValues.instance.set(allValues);
      final later = RowsDoc();
      row(later, becomes(later, game('state'), 'playing'), then: [addFired(later)]);
      row(later, use(later, 'event.frame'), when: [goOn(later)], then: [setState(later, game('state'), 'playing')]);
      play(later);
      frames(2);
      scripts.gameData['go'] = true;
      engine.step();
      expect(data('fired'), 0, reason: 'not this frame');
      engine.step();
      expect(data('fired'), 1, reason: 'the next frame');
    });

    test('9. a state not in the list: a problem, and the row does not run', () {
      final d = RowsDoc();
      final cond = stateIs(d, game('state'), 'dead');
      row(d, use(d, 'event.frame'), when: [cond], then: [use(d, 'act.restart')]);
      final act = setState(d, game('state'), 'dead');
      row(d, use(d, 'event.start'), then: [act, use(d, 'act.sound', {'sound': 'coin', 'volume': 1})]);
      final ev = becomes(d, game('state'), 'dead');
      row(d, ev, then: [use(d, 'act.restart')]);
      final g = gen(d);
      const message = '"dead" is not one of state\'s states (ready, playing, game over).';
      expect({for (final p in g.problems) p.elementId: p.message}, {cond.id: message, act.id: message, ev.id: message});
      expect(g.source, contains('if (false) {'));
      expect(g.source, isNot(contains('"dead"')));
      expect(g.source, isNot(contains('// Row 3')));
      expect(g.source, contains('playSound("coin"'));
      expect(EmberScripts.check('g.ember', g.source), isNull);
    });

    test('10. a state block on a number or a plain text value: "Pick a State value"', () {
      for (final value in [game('score'), game('title')]) {
        final d = RowsDoc();
        final cond = stateIs(d, value, 'ready');
        row(d, use(d, 'event.frame'), when: [cond], then: [setState(d, value, 'ready')]);
        final g = gen(d);
        expect(g.problems.map((p) => p.message), ['Pick a State value', 'Pick a State value'], reason: '$value');
        expect(g.source, contains('if (false) {'));
      }
    });

    test('11. a missing game value in a state block: a problem, no throw', () {
      final d = RowsDoc();
      row(d, becomes(d, game('ghost'), 'ready'), then: [use(d, 'act.restart')]);
      row(d, use(d, 'event.frame'), when: [stateIs(d, game('ghost'), 'ready')], then: [setState(d, game('ghost'), 'ready')]);
      row(d, use(d, 'event.frame'), when: [stateIs(d, logic('ghost'), 'ready')], then: [use(d, 'act.setState')]);
      final g = gen(d);
      expect(g.problems.map((p) => p.message), [
        'There is no game value called "ghost".',
        'There is no game value called "ghost".',
        'There is no game value called "ghost".',
        'This logic has no value called "ghost".',
        'Pick a value for "value".',
      ]);
      expect(EmberScripts.check('g.ember', g.source), isNull);
    });

    test('12. "When … reaches" on a state or text value suggests "switches to"', () {
      for (final value in [game('state'), game('title')]) {
        final d = RowsDoc();
        final ev = use(d, 'event.reaches', {'value': value, 'target': {'text': 'playing'}});
        row(d, ev, then: [use(d, 'act.restart')]);
        final g = gen(d);
        expect(g.problems.single.elementId, ev.id);
        expect(g.problems.single.message, "For states, use 'When … switches to'");
        expect(g.source, isNot(contains('// Row 1')));
      }
    });

    test('13. text with values prints a state as plain text, without formatNumber', () {
      final d = RowsDoc(values: [modeValue]);
      row(d, use(d, 'event.start'), then: [
        use(d, 'act.text', {
          'entityName': 'HUD',
          'text': {
            'parts': [
              {'text': 'Now '},
              game('state'),
              {'text': ' / '},
              logic('mode'),
            ],
          },
        }),
      ]);
      final g = gen(d);
      expect(g.problems, isEmpty);
      expect(g.source, contains(r'setText("HUD", "Now ${Game.data["state"]} / ${mode}");'));
    });

    test('14. restart: a reset-on-restart state goes back to its start and "switches to ready" fires again', () {
      final d = RowsDoc();
      row(d, becomes(d, game('state'), 'ready'), then: [addFired(d)]);
      play(d);
      expect(data('fired'), 1, reason: 'Play start');
      scripts.gameData['state'] = 'playing';
      frames(2);
      engine.restartScene();
      frames(2);
      expect(data('state'), 'ready');
      expect(data('fired'), 2, reason: 'after the restart');
    });
  });

  group('review fixes', () {
    test('I1. a compare or Set on a State value with a text not in its states is a problem; one in the list is fine', () {
      final d = RowsDoc();
      final bad = use(d, 'cond.compare', {'a': game('state'), 'op': '==', 'b': {'text': 'dead'}});
      final badLeft = use(d, 'cond.compare', {'a': {'text': 'dead'}, 'op': '!=', 'b': game('state')});
      final good = use(d, 'cond.compare', {'a': game('state'), 'op': '!=', 'b': {'text': 'playing'}});
      final badSet = use(d, 'act.set', {'target': game('state'), 'value': {'text': 'dead'}});
      final goodSet = use(d, 'act.set', {'target': game('state'), 'value': {'text': 'game over'}});
      final plainText = use(d, 'act.set', {'target': game('title'), 'value': {'text': 'dead'}});
      row(d, use(d, 'event.frame'), when: [bad, badLeft, good], then: [badSet, goodSet, plainText]);
      final g = gen(d);
      const message = '"dead" is not one of state\'s states (ready, playing, game over).';
      expect({for (final p in g.problems) p.elementId: p.message}, {bad.id: message, badLeft.id: message, badSet.id: message});
      expect(g.source, contains('if (false && false && Game.data["state"] != "playing") {'));
      expect(g.source, isNot(contains('Game.data["state"] = "dead";')));
      expect(g.source, contains('Game.data["state"] = "game over";'));
      expect(g.source, contains('Game.data["title"] = "dead";'), reason: 'a plain text value takes any text');
    });

    test('M1. a hand-edited states list loads cleaned: no non-texts, line breaks or overlong names', () {
      final v = GameValue.fromJson({
        'name': 'state',
        'type': 'text',
        'initial': 'x\ny',
        'states': [5, true, null, {'k': 1}, 'x\ny', 'x' * 25, 'a\u2028b', ' ok ', 'x' * 24, 'ok'],
      });
      expect(v.states, ['ok', 'x' * 24]);
      expect(v.initial, 'ok');
      expect(LogicValue.fromJson({'name': 'm', 'type': 'text', 'initial': 3, 'states': [3, 4]}).states, isNull);
    });

    test('M7. a row or block id that is not a plain word makes the file unreadable, so it never reaches code', () {
      final d = RowsDoc();
      row(d, use(d, 'event.every', {'seconds': 1}), then: [use(d, 'act.restart')]);
      final json = d.toJson();
      final rowJson = (json['rows'] as List).single as Map;
      rowJson['id'] = 'r1; restart(); var x';
      expect(RowsDoc.parse(jsonEncode(json)), isA<RowsUnreadable>());
      rowJson['id'] = 'r1';
      (rowJson['event'] as Map)['id'] = 'b1 = 0; restart(); var y';
      expect(RowsDoc.parse(jsonEncode(json)), isA<RowsUnreadable>());
      (rowJson['event'] as Map)['id'] = 'b_1';
      final ok = RowsDoc.parse(jsonEncode(json));
      expect(ok, isA<RowsLoaded>());
      expect(gen((ok as RowsLoaded).doc).source, contains('_every_r1'));
    });
  });

  group('doctor', () {
    BlockUse compare(RowsDoc d, Object? a, String op, Object? b) => use(d, 'cond.compare', {'a': a, 'op': op, 'b': b});
    Map<String, Object?> text(String t) => {'text': t};

    test('21. a Text value compared with two or more different texts gets the hint; a State value does not', () async {
      const mode = GameValue(name: 'mode', type: GameValueType.text, initial: 'walk');
      const once = GameValue(name: 'once', type: GameValueType.text, initial: 'x');
      final values = [stateValue, mode, once];
      final d = RowsDoc(values: [const LogicValue(name: 'phase', type: GameValueType.text, initial: 'up')]);
      row(d, use(d, 'event.frame'), when: [
        compare(d, game('mode'), '==', text('walk')),
        compare(d, text('run'), '!=', game('mode')), // either side
        compare(d, game('state'), '==', text('ready')),
        compare(d, game('state'), '!=', text('playing')),
        compare(d, game('once'), '==', text('x')),
        compare(d, logic('phase'), '==', text('up')),
        compare(d, logic('phase'), '==', text('down')),
      ], then: [use(d, 'act.restart')]);
      final scripts = {
        GameValues.fileName: jsonEncode([for (final v in values) v.toJson()]),
        'Hero.rows': d.toJsonText(),
        'Hero.rows.ember': generateRows(d, logicName: 'Hero', gameValues: values).source,
      };
      var opened = 0;
      final items = await ProjectDoctor.run(
        DoctorInput(projectName: 'P', startScene: 'Main', scenes: const {}, scripts: scripts),
        checkExports: false,
        assetExists: (_) async => true,
        onOpenGameValues: () => opened++,
      );
      final hint = items.singleWhere((i) => i.title == 'Logic states');
      expect(hint.category, 'Logic');
      expect(hint.status, HealthStatus.info);
      expect(hint.details, contains('mode looks like a list of states. Make it a State value?'));
      expect(hint.details, contains('phase (Hero) looks like a list of states.'));
      expect(hint.details, isNot(contains('state looks like')), reason: 'already a State value');
      expect(hint.details, isNot(contains('once')), reason: 'compared with one text only');
      expect(hint.actionLabel, 'Game values');
      hint.action!();
      expect(opened, 1);

      // Nothing to suggest: no item.
      final plain = await ProjectDoctor.run(
        DoctorInput(projectName: 'P', startScene: 'Main', scenes: const {}, scripts: {
          GameValues.fileName: jsonEncode([stateValue.toJson()]),
          'Hero.rows': RowsDoc().toJsonText(),
        }),
        checkExports: false,
        assetExists: (_) async => true,
      );
      expect(plain.where((i) => i.title == 'Logic states'), isEmpty);
    });
  });
}
