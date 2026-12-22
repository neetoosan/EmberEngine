import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/logic/block_chip.dart';
import 'package:ember_engine/editor/logic/block_tray.dart';
import 'package:ember_engine/editor/theme/ember_theme.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/two_d/flame_components.dart';

Widget host(Widget child) => MaterialApp(home: Scaffold(body: SizedBox(width: 900, height: 1400, child: child)));

void main() {
  setUp(() {
    EmberScripts.instance;
    GameValues.instance.set([const GameValue(name: 'score', type: GameValueType.number, initial: 0)]);
  });

  Future<void> chip(WidgetTester tester, String blockId, Map<String, Object?> args) =>
      tester.pumpWidget(host(BlockChip(use: BlockUse(id: 'b1', blockId: blockId, args: args), logicFile: 'T.rows', readOnly: false, onChanged: (_) {})));

  Future<void> search(WidgetTester tester, String q) async {
    await tester.enterText(find.byType(TextField), q);
    await tester.pump();
  }

  group('chips read in words', () {
    testWidgets('4. >= shows "is at least"; self shows "this"', (tester) async {
      await chip(tester, 'cond.compare', {'a': {'game': 'score'}, 'op': '>=', 'b': 10});
      expect(find.text('is at least'), findsOneWidget);
      expect(find.text('>='), findsNothing);
      await chip(tester, 'act.destroy', {'who': 'self'});
      expect(find.text('Remove'), findsOneWidget);
      expect(find.text('this'), findsOneWidget);
      await chip(tester, 'act.damage', {'who': 'other', 'amount': 1});
      expect(find.text('the thing it touched'), findsOneWidget);
    });

    testWidgets('4. the choice menu offers the labels and stores the raw value', (tester) async {
      BlockUse? changed;
      await tester.pumpWidget(host(BlockChip(
          use: BlockUse(id: 'b1', blockId: 'cond.compare', args: {'a': {'game': 'score'}, 'op': '>=', 'b': 10}),
          logicFile: 'T.rows',
          readOnly: false,
          onChanged: (u) => changed = u)));
      await tester.tap(find.text('is at least'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('is less than').last);
      await tester.pumpAndSettle();
      expect(changed!.args['op'], '<');
    });

    testWidgets('5. the touch filter', (tester) async {
      await chip(tester, 'event.touched', {'who': {'kind': 'tag', 'value': 'player'}});
      expect(find.text('anything tagged player'), findsOneWidget);
      await chip(tester, 'event.touched', {'who': {'kind': 'name', 'value': 'ScoreGate'}});
      expect(find.text('the object named ScoreGate'), findsOneWidget);
      await chip(tester, 'event.touched', {'who': {'kind': 'any', 'value': ''}});
      expect(find.text('anything'), findsOneWidget);
    });

    testWidgets('6. Every 1 second, Every 2 seconds', (tester) async {
      await chip(tester, 'event.every', {'seconds': 1});
      expect(find.text('second'), findsOneWidget);
      await chip(tester, 'event.every', {'seconds': 2});
      expect(find.text('seconds'), findsOneWidget);
      await chip(tester, 'act.wait', {'seconds': 1, 'mode': 'ignore'});
      expect(find.text('second'), findsOneWidget);
      expect(find.text('ignore repeats'), findsOneWidget);
    });

    testWidgets('a value block inside a slot reads as its sentence', (tester) async {
      await chip(tester, 'act.setPos', {'x': {'block': BlockUse(id: 'b2', blockId: 'val.selfX').toJson()}, 'y': 0});
      expect(find.text('My x position'), findsOneWidget);
    });
  });

  group('the tray', () {
    testWidgets('16. the renamed categories show', (tester) async {
      await tester.pumpWidget(host(const BlockTray(target: null)));
      await search(tester, 'Set');
      expect(find.text('CHANGE VALUES'), findsOneWidget);
      expect(find.text('VALUES'), findsNothing);
      await search(tester, 'random');
      expect(find.text('NUMBERS AND INFO'), findsOneWidget);
      expect(find.text('EVERYTHING ELSE (CODE)'), findsOneWidget);
      expect(find.text('ALL OF EMBER SCRIPT'), findsNothing);
    });

    testWidgets('16. "needs …" uses the Inspector card title', (tester) async {
      final hero = EmberEntity(name: 'Hero')
        ..addComponent(Transform2DComponent(position: Vector2.zero()))
        ..addComponent(FlameSpriteComponent());
      await tester.pumpWidget(host(BlockTray(target: hero)));
      await search(tester, 'run and jump');
      expect(find.descendant(of: find.byKey(const ValueKey('tray-act.platformControls')), matching: find.text('needs Platformer Controller 2D')),
          findsOneWidget);
      await search(tester, 'walk with');
      expect(find.descendant(of: find.byKey(const ValueKey('tray-act.topDownControls')), matching: find.text('needs Top-Down Controller 2D')),
          findsOneWidget);
    });

    testWidgets('10. search words find renamed blocks', (tester) async {
      await tester.pumpWidget(host(const BlockTray(target: null)));
      await search(tester, 'destroy');
      expect(find.byKey(const ValueKey('tray-act.destroy')), findsOneWidget);
      await search(tester, 'spawn');
      expect(find.byKey(const ValueKey('tray-act.spawn')), findsOneWidget);
      await search(tester, 'UI');
      expect(find.byKey(const ValueKey('tray-event.button')), findsOneWidget);
    });

    testWidgets('11. an auto block shows its doc, with the signature muted; its chip shows the signature', (tester) async {
      await tester.pumpWidget(host(const BlockTray(target: null)));
      await search(tester, 'randomRange');
      final tile = find.byKey(const ValueKey('tray-auto.randomRange'));
      expect(tile, findsOneWidget);
      final spans = <TextSpan>[];
      for (final r in tester.widgetList<RichText>(find.descendant(of: tile, matching: find.byType(RichText)))) {
        r.text.visitChildren((s) {
          if (s is TextSpan) spans.add(s);
          return true;
        });
      }
      final sig = spans.firstWhere((s) => (s.text ?? '').startsWith('randomRange('));
      expect(sig.style?.color, EmberTheme.textMuted);
      final doc = spans.firstWhere((s) => (s.text ?? '').endsWith('.') && !(s.text ?? '').startsWith('randomRange('));
      expect(doc.text, isNot(contains('randomRange(')));

      await chip(tester, 'auto.randomRange', {});
      expect(find.textContaining('randomRange('), findsOneWidget);
    });
  });
}
