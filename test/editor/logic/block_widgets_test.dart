import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/transform3d.dart';
import 'package:ember_engine/editor/logic/block_chip.dart';
import 'package:ember_engine/editor/logic/block_tray.dart';
import 'package:ember_engine/logic/block_catalog.dart';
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

  testWidgets('the value pill of Add offers number values only; Set offers all', (tester) async {
    GameValues.instance.set([
      const GameValue(name: 'score', type: GameValueType.number, initial: 0),
      const GameValue(name: 'name', type: GameValueType.text, initial: ''),
    ]);
    const defs = [LogicValue(name: 'left', type: GameValueType.number, initial: 0), LogicValue(name: 'label', type: GameValueType.text, initial: '')];
    Future<void> open(BlockUse use) async {
      await tester.pumpWidget(host(BlockChip(
          use: use, logicFile: 'Coin.rows', readOnly: false, onChanged: (_) {}, logicValues: const ['left', 'label'], logicValueDefs: defs)));
      await tester.tap(find.text('score'));
      await tester.pumpAndSettle();
    }

    await open(addOne());
    expect(find.text('score (game)'), findsOneWidget);
    expect(find.text('left'), findsOneWidget);
    expect(find.text('name (game)'), findsNothing);
    expect(find.text('label'), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await open(BlockUse(id: 'b4', blockId: 'act.set', args: {'target': {'game': 'score'}, 'value': 1}));
    expect(find.text('name (game)'), findsOneWidget);
    expect(find.text('label'), findsOneWidget);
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

  group('text with values', () {
    const best = LogicValue(name: 'best', type: GameValueType.number, initial: 7);
    BlockUse setText(Object? text) => BlockUse(id: 'b5', blockId: 'act.text', args: {'entityName': 'Msg', 'text': text});

    Future<void> pumpChip(WidgetTester tester, BlockUse use, ValueChanged<BlockUse> onChanged) => tester.pumpWidget(host(BlockChip(
          use: use,
          logicFile: 'Coin.rows',
          readOnly: false,
          onChanged: onChanged,
          logicValues: const ['best'],
          logicValueDefs: const [best],
        )));

    final field = find.byKey(const Key('text-editor-field'));
    String fieldText(WidgetTester tester) => tester.widget<TextField>(field).controller!.text;

    test('the pill shows text with [name] for values and ⏎ for newlines, cut with …', () {
      final slot = BlockCatalog.instance.byId('act.text')!.slot('text')!;
      expect(
          slotDisplay(slot, {
            'parts': [
              {'text': 'GAME OVER\n\nScore '},
              {'game': 'score'},
              {'text': '    Best '},
              {'logic': 'best'},
              {'text': '\n\nClick or Space to retry'},
            ],
          }),
          '"GAME OVER⏎⏎Score [score]    Best [best]⏎…"');
      expect(slotDisplay(slot, {'text': 'GET READY\n\nClick'}), '"GET READY⏎⏎Click"');
      expect(slotDisplay(slot, null), '"Hello"');
      expect(slotDisplay(slot, {'parts': 'broken'}), 'damaged text');
    });

    testWidgets('+ Value inserts at the cursor, Enter keeps editing, Save stores the parts', (tester) async {
      BlockUse? changed;
      await pumpChip(tester, setText({'text': 'Score  pts'}), (u) => changed = u);
      await tester.tap(find.text('"Score  pts"'));
      await tester.pumpAndSettle();
      expect(field, findsOneWidget, reason: 'the text slot opens the Text editor first');

      await tester.tap(field);
      await tester.pump();
      tester.testTextInput.updateEditingValue(const TextEditingValue(text: 'Score  pts', selection: TextSelection.collapsed(offset: 6)));
      await tester.pump();
      await tester.tap(find.byKey(const Key('text-add-value')));
      await tester.pumpAndSettle();
      final logicItem = find.text('best'), gameItem = find.text('score · game');
      expect(tester.getTopLeft(logicItem).dy, lessThan(tester.getTopLeft(gameItem).dy), reason: "this logic's values come first");
      await tester.tap(gameItem);
      await tester.pumpAndSettle();
      expect(fieldText(tester), 'Score [score] pts');

      // Enter is a newline, not Save: the dialog stays open.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.testTextInput.receiveAction(TextInputAction.newline);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
      expect(changed, isNull);
      expect(tester.widget<TextField>(field).maxLines, isNot(1));
      expect(tester.widget<TextField>(field).keyboardType, TextInputType.multiline);

      tester.testTextInput.updateEditingValue(const TextEditingValue(text: 'Score [score] pts\nBest [best:1]', selection: TextSelection.collapsed(offset: 30)));
      await tester.pump();
      expect(find.byKey(const Key('text-preview')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('text-preview'))).data, 'Score 0 pts\nBest 7.0');

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(changed!.args['text'], {
        'parts': [
          {'text': 'Score '},
          {'game': 'score'},
          {'text': ' pts\nBest '},
          {'logic': 'best', 'digits': 1},
        ],
      });
      expect(field, findsNothing);
    });

    testWidgets('an unknown [x] is an inline error and blocks saving', (tester) async {
      BlockUse? changed;
      await pumpChip(tester, setText(null), (u) => changed = u);
      await tester.tap(find.text('"Hello"'));
      await tester.pumpAndSettle();
      await tester.enterText(field, 'Hi [x]');
      await tester.pump();
      expect(find.text('There is no value called x'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(changed, isNull);
      expect(field, findsOneWidget);
    });

    testWidgets('Ctrl+Enter saves; text without values saves as plain text', (tester) async {
      BlockUse? changed;
      await pumpChip(tester, setText(null), (u) => changed = u);
      await tester.tap(find.text('"Hello"'));
      await tester.pumpAndSettle();
      expect(fieldText(tester), 'Hello');
      await tester.enterText(field, 'Hi [[there]');
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(changed!.args['text'], {'text': 'Hi [there]'});
    });

    testWidgets('a stored text with values opens with [name] in the field', (tester) async {
      await pumpChip(
          tester,
          setText({
            'parts': [
              {'text': 'Best ['},
              {'logic': 'best'},
            ],
          }),
          (_) {});
      await tester.tap(find.text('"Best [[best]"'));
      await tester.pumpAndSettle();
      expect(fieldText(tester), 'Best [[[best]');
    });

    testWidgets('a chip holding damaged parts builds and says so', (tester) async {
      await pumpChip(
          tester,
          setText({
            'parts': [
              {'game': 5, 'logic': 'best'},
            ],
          }),
          (_) {});
      expect(tester.takeException(), isNull);
      expect(find.text('damaged text'), findsOneWidget);
    });

    testWidgets('any expression slot holding a text with values opens the Text editor', (tester) async {
      final set = BlockUse(id: 'b6', blockId: 'act.set', args: {
        'target': {'logic': 'best'},
        'value': {
          'parts': [
            {'text': 'Best '},
            {'logic': 'best'},
          ],
        },
      });
      await pumpChip(tester, set, (_) {});
      await tester.tap(find.text('"Best [best]"'));
      await tester.pumpAndSettle();
      expect(fieldText(tester), 'Best [best]');
    });

    testWidgets('saving without changing the text keeps the value as it was', (tester) async {
      var calls = 0;
      await pumpChip(tester, setText({'game': 'score'}), (_) => calls++);
      await tester.tap(find.text('score'));
      await tester.pumpAndSettle();
      expect(fieldText(tester), '[score]');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(calls, 0);
    });

    testWidgets('the formula dialog has a "Text with values" button that opens the Text editor', (tester) async {
      BlockUse? changed;
      final set = BlockUse(id: 'b6', blockId: 'act.set', args: {'target': {'logic': 'best'}, 'value': 0});
      await pumpChip(tester, set, (u) => changed = u);
      await tester.tap(find.text('0'));
      await tester.pumpAndSettle();
      expect(field, findsNothing, reason: 'other expression slots open the formula dialog');
      await tester.tap(find.text('Text with values'));
      await tester.pumpAndSettle();
      await tester.enterText(field, 'Best [best]');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(changed!.args['value'], {
        'parts': [
          {'text': 'Best '},
          {'logic': 'best'},
        ],
      });
    });
  });
}
