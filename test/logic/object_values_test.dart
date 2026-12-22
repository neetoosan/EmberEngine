import 'package:flutter_test/flutter_test.dart';
import 'package:ember_engine/logic/object_values.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/templates/flappy_blocks.dart';

RowsDoc logic(String file) => (RowsDoc.parse(flappyBlocksFiles()[file]!) as RowsLoaded).doc;

LogicValue number(String name) => LogicValue(name: name, type: GameValueType.number, initial: 0);

/// One Always row doing [actions].
RowsDoc rows(List<BlockUse> actions, {List<String> values = const ['x', 'y']}) {
  final d = RowsDoc()..values.addAll([for (final v in values) number(v)]);
  d.rows.add(EventRow(id: 'r1', event: BlockUse(id: 'b1', blockId: 'event.frame'), actions: actions));
  return d;
}

BlockUse code(String c) => BlockUse(id: 'b2', blockId: 'act.code', args: {'code': c});

void main() {
  group('13. Settings and Memory', () {
    test('Flappy Bird: settings are what the rows only read, memory is what they change', () {
      final bird = logic('Bird.rows');
      expect(settingValues(bird), ['gravity', 'flapVelocity', 'maxFall', 'groundY']);
      expect(memoryValues(bird), {'velocity', 'alive', 'hoverTime', 'baseY'});
    });

    test('every writing block makes its value Memory; game values are not object values', () {
      for (final (id, slot) in [
        ('act.set', 'target'),
        ('act.add', 'target'),
        ('act.subtract', 'target'),
        ('act.addPerSecond', 'target'),
        ('act.raiseTo', 'target'),
        ('act.lowerTo', 'target'),
        ('act.setState', 'value'),
      ]) {
        expect(memoryValues(rows([BlockUse(id: 'b2', blockId: id, args: {slot: {'logic': 'x'}})])), {'x'}, reason: id);
        expect(memoryValues(rows([BlockUse(id: 'b2', blockId: id, args: {slot: {'game': 'x'}})])), isEmpty, reason: id);
      }
      // Flappy's Game logic raises the saved game value best: no object value changes.
      expect(memoryValues(logic('Game.rows')), {'spawnTimer', 'deadTime'});
    });

    test('a value written only by Custom code counts as Memory', () {
      expect(memoryValues(rows([code('x += 1;')])), {'x'});
      expect(memoryValues(rows([code('x = 2;')])), {'x'});
      expect(memoryValues(rows([code('x -= 1;')])), {'x'});
      expect(memoryValues(rows([code('x++;')])), {'x'});
    });

    test('a value only read counts as a Setting', () {
      for (final c in ['print(x);', 'if (x == 2) print(y);', 'var t = x >= 1;', 'self.x = 3;', 'var xs = 1; xs += x;', 'other.x += 1;']) {
        expect(memoryValues(rows([code(c)])), isEmpty, reason: c);
      }
      final read = rows([BlockUse(id: 'b2', blockId: 'act.set', args: {'target': {'game': 'score'}, 'value': {'logic': 'x'}})]);
      expect(memoryValues(read), isEmpty);
      expect(settingValues(read), ['x', 'y']);
    });

    test('rows that are turned off still count, so turning a row off does not move a value', () {
      final d = rows([code('x += 1;')]);
      d.rows.single.enabled = false;
      expect(memoryValues(d), {'x'});
    });
  });
}
