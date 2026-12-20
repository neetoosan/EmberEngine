import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';

RowsDoc sampleDoc() {
  final doc = RowsDoc();
  doc.values.add(const LogicValue(name: 'speed', type: GameValueType.number, initial: 120));
  doc.rows.add(EventRow(
    id: doc.newId('r'),
    event: BlockUse(id: doc.newId('b'), blockId: 'event.touched', args: {'who': {'kind': 'tag', 'value': 'player'}}),
    conditions: [BlockUse(id: doc.newId('b'), blockId: 'cond.chance', args: {'percent': 50})],
    actions: [
      BlockUse(id: doc.newId('b'), blockId: 'act.add', args: {'amount': 1, 'target': {'game': 'score'}}),
      BlockUse(id: doc.newId('b'), blockId: 'act.future', args: {'mystery': [1, 2, 3]}),
    ],
    otherwise: [BlockUse(id: doc.newId('b'), blockId: 'act.destroy', args: {'who': 'self'})],
    anyOf: true,
    enabled: false,
    comment: 'coins',
  ));
  return doc;
}

void main() {
  test('round trip is identical', () {
    final json = sampleDoc().toJson();
    final r = RowsDoc.parse(jsonEncode(json));
    expect(r, isA<RowsLoaded>());
    expect((r as RowsLoaded).doc.toJson(), json);
  });

  test('unknown block args are kept verbatim', () {
    final r = RowsDoc.parse(jsonEncode(sampleDoc().toJson())) as RowsLoaded;
    expect(r.doc.rows.single.actions[1].args['mystery'], [1, 2, 3]);
  });

  test('newer version is refused without throwing', () {
    final r = RowsDoc.parse('{"format":"ember-rows","version":99,"style":"rows","rows":[]}');
    expect(r, isA<RowsUnreadable>());
    expect((r as RowsUnreadable).reason, contains('newer version of Ember'));
  });

  test('damaged JSON is refused', () {
    expect((RowsDoc.parse('{oops') as RowsUnreadable).reason, contains('damaged'));
    expect((RowsDoc.parse('[1,2]') as RowsUnreadable).reason, contains('damaged'));
    expect((RowsDoc.parse('{"format":"ember-rows","version":1,"style":"rows","rows":[{"id":5}]}') as RowsUnreadable).reason, contains('damaged'));
  });

  test('graph style is refused by the rows loader', () {
    expect(RowsDoc.parse('{"format":"ember-rows","version":1,"style":"graph","rows":[]}'), isA<RowsUnreadable>());
  });

  test('newId never repeats after load', () {
    final r = RowsDoc.parse('{"format":"ember-rows","version":1,"style":"rows","nextId":5,"rows":[]}') as RowsLoaded;
    expect(r.doc.newId('b'), 'b5');
    expect(r.doc.newId('r'), 'r6');
  });

  test('migrate keeps v1 as is', () {
    final json = sampleDoc().toJson();
    expect(migrateRows(json), json);
  });
}
