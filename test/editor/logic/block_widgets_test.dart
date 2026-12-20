import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/transform3d.dart';
import 'package:ember_engine/editor/logic/block_chip.dart';
import 'package:ember_engine/editor/logic/block_tray.dart';
import 'package:ember_engine/logic/logic_trace.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

Widget host(Widget child) => MaterialApp(home: Scaffold(body: SizedBox(width: 900, height: 700, child: child)));

void main() {
  setUp(() {
    EmberScripts.instance;
    GameValues.instance.set([const GameValue(name: 'score', type: GameValueType.number, initial: 0)]);
  });

  BlockUse addOne() => BlockUse(id: 'b3', blockId: 'act.add', args: {'amount': 1, 'target': {'game': 'score'}});

  testWidgets('chip shows the label with its slot values', (tester) async {
    await tester.pumpWidget(host(BlockChip(use: addOne(), logicFile: 'Coin.rows', readOnly: false, onChanged: (_) {})));
    expect(find.text('Add'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('to'), findsOneWidget);
    expect(find.text('score'), findsOneWidget);
  });

  testWidgets('editing the amount pill to 5 reports the new args', (tester) async {
    BlockUse? changed;
    await tester.pumpWidget(host(BlockChip(use: addOne(), logicFile: 'Coin.rows', readOnly: false, onChanged: (u) => changed = u)));
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '5');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(changed!.args['amount'], 5);
    expect(changed!.id, 'b3');
  });

  testWidgets('an invalid formula shows the mistake and is not applied', (tester) async {
    BlockUse? changed;
    await tester.pumpWidget(host(BlockChip(use: addOne(), logicFile: 'Coin.rows', readOnly: false, onChanged: (u) => changed = u)));
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '3 +* 4');
    await tester.pump();
    expect(find.textContaining('mistake'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(changed, isNull);
  });

  testWidgets('read-only chips do not open editors', (tester) async {
    await tester.pumpWidget(host(BlockChip(use: addOne(), logicFile: 'Coin.rows', readOnly: true, onChanged: (_) {})));
    await tester.tap(find.text('1'));
    await tester.pumpAndSettle();
    expect(find.text('OK'), findsNothing);
  });

  testWidgets('a lit chip and a chip with a problem look different', (tester) async {
    LogicTrace.instance
      ..reset()
      ..enabled = true;
    addTearDown(() => LogicTrace.instance.enabled = false);
    await tester.pumpWidget(host(Column(children: [
      BlockChip(key: const Key('lit'), use: addOne(), logicFile: 'Coin.rows', readOnly: false, onChanged: (_) {}),
      BlockChip(key: const Key('bad'), use: addOne(), logicFile: 'Coin.rows', readOnly: false, onChanged: (_) {}, problem: 'There is no game value called "ghost".'),
    ])));
    LogicTrace.instance.ran('Coin.rows.ember', 'b3');
    await tester.pump();
    expect(find.byKey(const Key('chip-lit-b3')), findsOneWidget);
    expect(find.byKey(const Key('chip-problem-b3')), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('tray search finds blocks', (tester) async {
    await tester.pumpWidget(host(const BlockTray(target: null)));
    await tester.enterText(find.byType(TextField), 'sound');
    await tester.pump();
    expect(find.byKey(const ValueKey('tray-act.sound')), findsOneWidget);
    expect(find.byKey(const ValueKey('tray-act.restart')), findsNothing);
  });

  testWidgets('tray blocks can be dragged', (tester) async {
    await tester.pumpWidget(host(const BlockTray(target: null)));
    await tester.enterText(find.byType(TextField), 'play sound');
    await tester.pump();
    final tile = find.byKey(const ValueKey('tray-act.sound'));
    expect(find.ancestor(of: tile, matching: find.byType(Draggable<BlockDragData>)), findsOneWidget);
  });

  testWidgets('on a 3D object, 2D-only blocks are greyed and cannot be dragged', (tester) async {
    final cube = EmberEntity(name: 'Cube')..addComponent(Transform3DComponent(position: Vector3.zero()));
    await tester.pumpWidget(host(BlockTray(target: cube)));
    final tile = find.byKey(const ValueKey('tray-event.touched'));
    expect(tile, findsOneWidget);
    expect(find.descendant(of: tile, matching: find.text('2D only')), findsOneWidget);
    expect(find.ancestor(of: tile, matching: find.byType(Draggable<BlockDragData>)), findsNothing);
  });
}
