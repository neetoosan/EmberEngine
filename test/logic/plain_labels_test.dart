import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ember_engine/editor/doctor.dart';
import 'package:ember_engine/editor/hub/template_manifest.dart';
import 'package:ember_engine/editor/project_session.dart';
import 'package:ember_engine/logic/block_catalog.dart';
import 'package:ember_engine/logic/block_labels.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

final cat = BlockCatalog.instance;

BlockUse use(String blockId, [Map<String, Object?> args = const {}]) => BlockUse(id: 'b1', blockId: blockId, args: args);

/// The words a beginner shouldn't have to know.
final codeWords = RegExp(r'\b(entity|entities|component|components|var|onUpdate|onStart|dt|self|other|spawn|destroy|UI|formula)\b', caseSensitive: false);

/// One row "When [event] → [actions]", for generating.
RowsDoc doc(BlockUse event, {List<BlockUse> when = const [], List<BlockUse> then = const [], List<LogicValue> values = const []}) {
  final d = RowsDoc()..values.addAll(values);
  d.rows.add(EventRow(id: 'r1', event: event, conditions: [...when], actions: [...then]));
  return d;
}

String rowComment(RowsDoc d) =>
    generateRows(d, logicName: 'T', gameValues: const []).source.split('\n').firstWhere((l) => l.contains('// Row 1:')).trim();

void main() {
  setUp(() {
    EmberScripts.instance;
    GameValues.instance.set([const GameValue(name: 'score', type: GameValueType.number, initial: 0)]);
  });

  test('2. label lint: no friendly label, tray text, choice label or category uses code words', () {
    for (final b in cat.friendly.where((b) => b.id != 'act.code')) {
      final label = b.label.replaceAll(RegExp(r'\{\w+\}'), '');
      expect(codeWords.hasMatch(label), isFalse, reason: '${b.id} label "${b.label}"');
      expect(codeWords.hasMatch(trayLabel(b)), isFalse, reason: '${b.id} tray "${trayLabel(b)}"');
      expect(codeWords.hasMatch(b.category), isFalse, reason: '${b.id} category "${b.category}"');
      for (final s in b.slots) {
        for (final c in s.choiceLabels.values) {
          expect(codeWords.hasMatch(c), isFalse, reason: '${b.id}.${s.name} choice "$c"');
        }
      }
    }
  });

  test('3. every slot of every friendly block has a label; the tray shows no camelCase and no [a]', () {
    for (final b in cat.friendly) {
      for (final s in b.slots) {
        expect(s.label, isNotNull, reason: '${b.id}.${s.name}');
      }
      final tray = trayLabel(b);
      expect(RegExp(r'\[[A-Za-z]\]').hasMatch(tray), isFalse, reason: '${b.id}: $tray');
      expect(RegExp(r'\[[^\]]*[a-z][A-Z][^\]]*\]').hasMatch(tray), isFalse, reason: '${b.id}: $tray');
      expect(tray, isNot(contains('{')), reason: '${b.id}: $tray');
    }
    expect(trayLabel(cat.byId('cond.compare')!), '[value] [is…] [value]');
    expect(trayLabel(cat.byId('act.text')!), 'Show [text] in [text object]');
    expect(trayLabel(cat.byId('act.spawn')!), 'Make a copy of [object] at x [value], y [value]');
    expect(trayLabel(cat.byId('act.destroy')!), 'Remove [who]');
    expect(trayLabel(cat.byId('event.every')!), 'Every [seconds]');
  });

  group('4. choice labels', () {
    test('every choice slot has a label for each of its choices', () {
      for (final b in cat.friendly) {
        for (final s in b.slots.where((s) => s.type == SlotType.choice || s.type == SlotType.who)) {
          expect(s.choiceLabels.keys.toSet(), s.choices.toSet(), reason: '${b.id}.${s.name}');
        }
      }
    });

    test('>= reads "is at least" while the code keeps >=', () {
      final compare = use('cond.compare', {'a': {'game': 'score'}, 'op': '>=', 'b': 10});
      expect(blockSentence(cat.byId('cond.compare')!, compare), 'score is at least 10');
      final code = generateRows(doc(use('event.frame'), when: [compare]), logicName: 'T').source;
      expect(code, contains('if (Game.data["score"] >= 10) {'));
      final op = cat.byId('cond.compare')!.slot('op')!;
      expect([for (final c in op.choices) choiceLabel(op, c)], ['is', 'is not', 'is less than', 'is at most', 'is more than', 'is at least']);
    });

    test('self / other read "this" / "the thing it touched"', () {
      expect(blockSentence(cat.byId('act.destroy')!, use('act.destroy', {'who': 'self'})), 'Remove this');
      expect(blockSentence(cat.byId('act.damage')!, use('act.damage', {'who': 'other', 'amount': 1})), 'Hurt the thing it touched by 1');
      expect(blockSentence(cat.byId('act.defeat')!, use('act.defeat', {'who': 'self'})), 'Take all the health of this object');
      expect(blockSentence(cat.byId('act.wait')!, use('act.wait', {'seconds': 2, 'mode': 'restart'})), 'Wait 2 seconds (start over on repeat)');
    });

    test('a choice in an event reads its label in the row comment, and the code is the same', () {
      final d = doc(use('event.leaves', {'side': 'left'}), then: [use('act.destroy', {'who': 'self'})]);
      expect(rowComment(d), '// Row 1: When it leaves the screen (left)');
      expect(generateRows(d, logicName: 'T').source, contains('self.offScreen("left")'));
    });
  });

  test('5. the touch filter reads in words, in sentences and in comments', () {
    expect(touchFilterLabel({'kind': 'tag', 'value': 'player'}), 'anything tagged player');
    expect(touchFilterLabel({'kind': 'name', 'value': 'ScoreGate'}), 'the object named ScoreGate');
    expect(touchFilterLabel({'kind': 'any', 'value': ''}), 'anything');
    expect(rowComment(doc(use('event.touched', {'who': {'kind': 'tag', 'value': 'player'}}))), '// Row 1: When it touches anything tagged player');
    expect(rowComment(doc(use('event.touched', {'who': {'kind': 'name', 'value': 'ScoreGate'}}))), '// Row 1: When it touches the object named ScoreGate');
    expect(rowComment(doc(use('event.touched', {'who': {'kind': 'any'}}))), '// Row 1: When it touches anything');
  });

  test('6. one second, two seconds', () {
    expect(rowComment(doc(use('event.every', {'seconds': 1}))), '// Row 1: Every 1 second');
    expect(rowComment(doc(use('event.every', {'seconds': 2}))), '// Row 1: Every 2 seconds');
    expect(rowComment(doc(use('event.every', {'seconds': 0.5}))), '// Row 1: Every 0.5 seconds');
    expect(blockSentence(cat.byId('act.wait')!, use('act.wait', {'seconds': 1})), 'Wait 1 second (ignore repeats)');
    expect(blockSentence(cat.byId('act.dirMove')!, use('act.dirMove', {'direction': 'left', 'speed': 1})), 'Keep moving left at 1 pixel a second');
    expect(blockSentence(cat.byId('act.dirMove')!, use('act.dirMove', {'direction': 'left', 'speed': 120})), 'Keep moving left at 120 pixels a second');
  });

  test('renamed blocks read as designed', () {
    String s(String id, [Map<String, Object?> args = const {}]) => blockSentence(cat.byId(id)!, use(id, args));
    expect(s('event.start'), 'When this appears');
    expect(s('event.action', {'action': 'jump'}), 'When the jump button is pressed');
    expect(s('event.key', {'key': 'Space'}), 'When the Space key is pressed');
    expect(s('event.actionOrTap', {'action': 'jump'}), 'When the jump button is pressed or the screen is tapped');
    expect(s('event.button', {'name': 'start'}), 'When menu button start is clicked');
    expect(s('cond.chance', {'percent': 50}), 'With a 50% chance');
    expect(s('cond.tagged', {'who': 'other', 'tag': 'coin'}), 'the thing it touched is tagged coin');
    expect(s('cond.grounded'), 'It is on the ground');
    expect(s('act.setPos', {'x': 1, 'y': 2}), 'Place it at x 1, y 2');
    expect(s('act.text', {'entityName': 'ScoreText', 'text': {'text': 'Hi'}}), 'Show "Hi" in ScoreText');
    expect(s('act.spawn', {'template': 'Bullet', 'x': 0, 'y': 0}), 'Make a copy of Bullet at x 0, y 0');
    expect(s('act.restart'), 'Restart the level');
    expect(s('val.saved', {'key': 'best', 'fallback': 0}), 'Remembered best (or 0)');
    expect(s('val.selfX'), 'My x position');
    expect(s('val.selfY'), 'My y position');
    expect(s('act.setPos', {'x': {'block': use('val.selfX').toJson()}, 'y': 3}), 'Place it at x My x position, y 3');
    expect(cat.byId('act.set')!.category, 'Change values');
    expect(cat.byId('val.random')!.category, 'Numbers and info');
    expect(cat.auto.first.category, 'Everything else (code)');
  });

  test('8. an old project: scripts with old comments are written again on load, and the Doctor finds them up to date', () async {
    final project = TemplateCatalog.getByType(ProjectTemplateType.flappyBlocks).createProject(name: 'Old');
    for (final f in LogicFiles.all(project)) {
      final old = File('test/logic/goldens/templates/Flappy-${LogicFiles.scriptOf(f)}').readAsStringSync().replaceAll('\r\n', '\n');
      project.scripts[LogicFiles.scriptOf(f)] = old;
    }
    final bird = project.scripts['Bird.rows.ember']!;
    expect(bird, contains('When touched by name ScoreGate'), reason: 'the old comments');
    EmberScripts.instance.loadAll(project.scripts);
    LogicFiles.syncAll(project);
    expect(project.scripts['Bird.rows.ember'], contains('// Row 7: When it touches the object named ScoreGate'));
    expect(project.scripts['Bird.rows.ember'], isNot(contains('touched by')));
    final doctor = await ProjectDoctor.run(DoctorInput.fromContent(ProjectSession.contentOf(project)), checkExports: false, assetExists: (_) async => true);
    final upToDate = doctor.firstWhere((i) => i.title == 'Logic scripts up to date');
    expect(upToDate.status, HealthStatus.passed, reason: upToDate.details);
  });

  group('9. problem messages', () {
    List<String> problems(RowsDoc d) => [for (final p in generateRows(d, logicName: 'T').problems) p.message];
    final camel = RegExp(r'"[a-z]+[A-Z]\w*"');

    test('none quotes a slot name written in code', () {
      final all = [
        ...problems(doc(use('event.every', {'seconds': 'soon'}))),
        ...problems(doc(use('event.frame'), then: [use('act.text', {'entityName': 'T', 'text': {'parts': 'broken'}})])),
        ...problems(doc(use('event.frame'), then: [use('act.text', {'entityName': 'T', 'text': {'parts': [7]}})])),
        ...problems(doc(use('event.frame'), then: [use('act.set', {'target': 'nope', 'value': 1})])),
        ...problems(doc(use('event.frame'), then: [use('act.set', {'target': {'logic': 'ghost'}, 'value': 1})])),
        ...problems(doc(use('event.frame'), when: [use('cond.compare', {'a': 1, 'op': '=>', 'b': 2})])),
        ...problems(doc(use('event.frame'), then: [use('act.dirMove', {'direction': 'sideways', 'speed': 1})])),
        ...problems(doc(use('event.frame'), then: [use('act.setPos', {'x': {'block': 'broken'}, 'y': 0})])),
        ...problems(doc(use('event.frame'), then: [use('act.setPos', {'x': {'block': use('val.nope').toJson()}, 'y': 0})])),
        ...problems(doc(use('event.frame'), then: [use('act.setPos', {'x': {'what': 1}, 'y': 0})])),
        ...problems(doc(use('event.frame'), then: [use('act.destroy', {'who': 'other'})])),
        ...problems(doc(use('event.start'), then: [use('act.move', {'x': 1, 'y': 1})])),
        ...problems(doc(use('event.nope'))),
        ...problems(doc(use('event.frame'), when: [use('cond.nope')], then: [use('act.nope')])),
      ];
      expect(all.length, greaterThanOrEqualTo(14));
      for (final m in all) {
        expect(camel.hasMatch(m), isFalse, reason: m);
        for (final name in ['"entityName"', '"target"', '"op"', '"x"', '"a"']) {
          expect(m, isNot(contains(name)), reason: m);
        }
        expect(m.trimRight(), anyOf(endsWith('.'), endsWith('?')), reason: 'a full stop: $m');
      }
      expect(all, contains('This text is damaged. Type it again.'));
      expect(all, contains('This object has no value called "ghost".'));
      expect(all, contains('Put this in an Always row, or a key or click row.'));
      expect(all.where((m) => m.contains('is at least')), isNotEmpty, reason: 'choices are listed by their labels');
    });

    test('the "other" message mentions "When it touches"; an unknown block mentions a newer Ember', () {
      expect(problems(doc(use('event.frame'), then: [use('act.destroy', {'who': 'other'})])).single, contains('When it touches'));
      expect(problems(doc(use('event.frame'), then: [use('act.destroy', {'who': 'other'})])).single, contains('The thing it touched'));
      expect(problems(doc(use('event.nope'))).single, 'This block comes from a newer Ember ("event.nope"). Update Ember or remove it.');
      expect(problems(doc(use('event.frame'), then: [use('act.nope')])).single, contains('newer Ember'));
      expect(problems(doc(use('event.frame'), when: [use('cond.nope')])).single, contains('newer Ember'));
      expect(problems(doc(use('event.frame'), then: [use('act.setPos', {'x': {'block': use('val.nope').toJson()}, 'y': 0})])).single,
          contains('newer Ember'));
    });

    test('states: full stops', () {
      final states = [const LogicValue(name: 'mode', type: GameValueType.text, initial: 'a')];
      expect(problems(doc(use('event.frame'), then: [use('act.setState', {'value': {'logic': 'mode'}, 'state': 'a'})], values: states)),
          ['Pick a State value.']);
      expect(problems(doc(use('event.reaches', {'value': {'logic': 'mode'}, 'target': 1}), values: states)), ["For states, use 'When … switches to'."]);
    });
  });

  test('10. search words: destroy finds Remove, spawn finds Make a copy, UI finds menu button', () {
    List<String> find(String q) => [for (final b in cat.friendly) if (trayMatches(b, q)) b.id];
    expect(find('destroy'), contains('act.destroy'));
    expect(find('spawn'), contains('act.spawn'));
    expect(find('UI'), contains('event.button'));
    expect(find('remove'), contains('act.destroy'));
    expect(find('at least'), contains('cond.compare'), reason: 'choice labels are searched too');
    expect(find('zzz'), isEmpty);
  });

  test('11. auto blocks: the tray text is the first sentence of the doc; the chip label stays the signature', () {
    final random = cat.byId('auto.randomRange')!;
    expect(random.doc, isNotNull);
    expect(random.doc, isNot(contains('\n')));
    expect(random.doc!.endsWith('.'), isTrue, reason: random.doc);
    expect(random.label, startsWith('randomRange('));
  });
}
