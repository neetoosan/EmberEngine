import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/logic/block_tray.dart';
import 'package:ember_engine/editor/logic/rows_editor.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/two_d/sprite_animator.dart';

RowsDoc twoRows() {
  final d = RowsDoc();
  d.rows.add(EventRow(id: d.newId('r'), event: BlockUse(id: d.newId('b'), blockId: 'event.start'), actions: [
    BlockUse(id: d.newId('b'), blockId: 'act.restart'),
  ]));
  d.rows.add(EventRow(id: d.newId('r'), event: BlockUse(id: d.newId('b'), blockId: 'event.frame')));
  return d;
}

class Harness extends StatefulWidget {
  final RowsDoc doc;
  final EmberEntity? target;
  final void Function(RowsDoc) onDoc;
  const Harness({super.key, required this.doc, required this.onDoc, this.target});
  @override
  State<Harness> createState() => _HarnessState();
}

class _HarnessState extends State<Harness> {
  late RowsDoc doc = widget.doc;
  @override
  Widget build(BuildContext context) => MaterialApp(
        home: Scaffold(
          body: Row(children: [
            const SizedBox(width: 260, height: 800, child: BlockTray(target: null)),
            Expanded(
              child: RowsEditor(
                logicFile: 'Coin.rows',
                doc: doc,
                readOnly: false,
                target: widget.target,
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

Future<void> dragTo(WidgetTester tester, Finder from, Finder to) async {
  final g = await tester.startGesture(tester.getCenter(from));
  await g.moveBy(const Offset(20, 0));
  await tester.pump();
  await g.moveTo(tester.getCenter(to));
  await tester.pump();
  await g.up();
  await tester.pumpAndSettle();
}

Future<void> findInTray(WidgetTester tester, String query) async {
  await tester.enterText(find.byType(TextField).first, query);
  await tester.pump();
}

void main() {
  setUp(() {
    EmberScripts.instance;
    GameValues.instance.set([]);
  });

  testWidgets('dragging a sound block into row 1 adds it to the Do column', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    RowsDoc? latest;
    await tester.pumpWidget(Harness(doc: twoRows(), onDoc: (d) => latest = d));
    await findInTray(tester, 'play sound');
    await dragTo(tester, find.byKey(const ValueKey('tray-act.sound')), find.byKey(const Key('do-r1')));
    expect(latest!.rows.first.actions.map((a) => a.blockId), ['act.restart', 'act.sound']);
  });

  testWidgets('an action dropped on the When column is refused', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    RowsDoc? latest;
    await tester.pumpWidget(Harness(doc: twoRows(), onDoc: (d) => latest = d));
    await findInTray(tester, 'play sound');
    await dragTo(tester, find.byKey(const ValueKey('tray-act.sound')), find.byKey(const Key('when-r1')));
    expect(latest, isNull);
  });

  testWidgets('dropping an event on "New event row" adds a row', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    RowsDoc? latest;
    await tester.pumpWidget(Harness(doc: twoRows(), onDoc: (d) => latest = d));
    await findInTray(tester, 'clicked');
    await dragTo(tester, find.byKey(const ValueKey('tray-event.click')), find.byKey(const Key('new-row')));
    expect(latest!.rows, hasLength(3));
    expect(latest!.rows.last.event.blockId, 'event.click');
  });

  testWidgets('move down reorders rows', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    RowsDoc? latest;
    await tester.pumpWidget(Harness(doc: twoRows(), onDoc: (d) => latest = d));
    await tester.tap(find.byKey(const Key('row-menu-r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move down'));
    await tester.pumpAndSettle();
    expect(latest!.rows.map((r) => r.id), ['r4', 'r1']);
  });

  testWidgets('disable greys the row and turns it off', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    RowsDoc? latest;
    await tester.pumpWidget(Harness(doc: twoRows(), onDoc: (d) => latest = d));
    await tester.tap(find.byKey(const Key('row-menu-r1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();
    expect(latest!.rows.first.enabled, isFalse);
    expect(find.byKey(const Key('row-off-r1')), findsOneWidget);
  });

  testWidgets('a block needing a missing component offers to add it', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final hero = EmberEntity(name: 'Hero')..addComponent(Transform2DComponent(position: Vector2.zero()));
    await tester.pumpWidget(Harness(doc: twoRows(), onDoc: (_) {}, target: hero));
    await findInTray(tester, 'animation');
    await dragTo(tester, find.byKey(const ValueKey('tray-act.anim')), find.byKey(const Key('do-r1')));
    expect(find.textContaining('Needs Sprite Animator'), findsOneWidget);
    await tester.tap(find.text('Add it'));
    await tester.pump();
    expect(hero.hasComponent<SpriteAnimatorComponent>(), isTrue);
  });
}
