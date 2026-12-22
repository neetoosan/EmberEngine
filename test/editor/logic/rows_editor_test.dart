import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/touch_layout.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/core/transform3d.dart';
import 'package:ember_engine/editor/history.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/editor/logic/block_tray.dart';
import 'package:ember_engine/editor/logic/rows_editor.dart';
import 'package:ember_engine/logic/block_catalog.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/physics/character_controller2d.dart';
import 'package:ember_engine/subsystems/two_d/camera2d.dart';
import 'package:ember_engine/subsystems/two_d/flame_components.dart';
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
  final EmberProject? project;
  final void Function(RowsDoc) onDoc;
  const Harness({super.key, required this.doc, required this.onDoc, this.target, this.project});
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
                project: widget.project,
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

  testWidgets('dropping a block that needs an addable component adds it', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final hero = EmberEntity(name: 'Hero')..addComponent(Transform2DComponent(position: Vector2.zero()));
    await tester.pumpWidget(Harness(doc: twoRows(), onDoc: (_) {}, target: hero));
    await findInTray(tester, 'animation');
    await dragTo(tester, find.byKey(const ValueKey('tray-act.anim')), find.byKey(const Key('do-r1')));
    expect(hero.hasComponent<SpriteAnimatorComponent>(), isTrue);
    expect(find.textContaining('Added Sprite Animator'), findsOneWidget);
  });

  group('player controls', () {
    EmberEngine engine() => EmberEngine.instance;

    setUp(() {
      registerAllSubsystems();
      engine().stop();
      engine().preserveSceneOnModeSwitch = false;
      engine().setMode(EngineMode.twoD);
    });

    tearDown(() {
      EditorHistory.instance.detach();
      engine().stop();
    });

    EmberEntity plainSprite() => EmberEntity(name: 'Hero')
      ..addComponent(Transform2DComponent(position: Vector2.zero()))
      ..addComponent(FlameSpriteComponent());

    testWidgets('16. "Run and jump" is listed on a plain sprite with its needs note', (tester) async {
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 300, height: 1600, child: BlockTray(target: plainSprite())))));
      await findInTray(tester, 'run and jump');
      expect(find.byKey(const ValueKey('tray-act.platformControls')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('tray-act.platformControls')), matching: find.text('needs Platformer Controller 2D')), findsOneWidget);
      await findInTray(tester, 'walk with');
      expect(find.descendant(of: find.byKey(const ValueKey('tray-act.topDownControls')), matching: find.text('needs Top-Down Controller 2D')), findsOneWidget);
      await findInTray(tester, 'keep moving');
      expect(find.descendant(of: find.byKey(const ValueKey('tray-act.dirMove')), matching: find.textContaining('needs')), findsNothing);
    });

    for (final withTiles in [true, false]) {
      testWidgets('17. dropping it adds the controller in one undo step (tile map: $withTiles)', (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final hero = plainSprite();
        final scene = EmberScene(name: 'Controls')..addEntity(hero);
        if (withTiles) scene.addEntity(EmberEntity(name: 'Level')..addComponent(FlameTileMapComponent(columns: 2, rows: 2)));
        engine().loadScene(scene);
        EditorHistory.instance.attach(engine());
        EditorHistory.instance.clear();
        await tester.pumpWidget(Harness(doc: twoRows(), onDoc: (_) {}, target: hero));
        await findInTray(tester, 'run and jump');
        await dragTo(tester, find.byKey(const ValueKey('tray-act.platformControls')), find.byKey(const Key('do-r4')));
        final c = hero.getComponent<CharacterController2DComponent>();
        expect(c, isNotNull);
        expect(c!.groundY, withTiles ? 1e6 : 500);
        EditorHistory.instance.flush();
        expect(EditorHistory.instance.undoCount, 1);
        expect(EditorHistory.instance.undo(), isTrue);
        expect(engine().activeScene.findByName('Hero')!.hasComponent<CharacterController2DComponent>(), isFalse);
        await tester.pump(const Duration(seconds: 5)); // let the snack bar go
      });
    }

    Future<EmberProject> dropControls(WidgetTester tester, String blockId, String query, TouchLayout? touch, {bool accept = true}) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final p = EmberProject(id: 'touch', name: 'Touch')..game.touch = touch;
      await tester.pumpWidget(Harness(key: UniqueKey(), doc: twoRows(), onDoc: (_) {}, project: p));
      await findInTray(tester, query);
      await dragTo(tester, find.byKey(ValueKey('tray-$blockId')), find.byKey(const Key('do-r4')));
      if (accept && find.text('Add them').evaluate().isNotEmpty) {
        await tester.tap(find.text('Add them'));
        await tester.pump();
      }
      return p;
    }

    testWidgets('18. an empty touch layout gets the offer: platformer gets a stick and Jump', (tester) async {
      final p = await dropControls(tester, 'act.platformControls', 'run and jump', TouchLayout.none(), accept: false);
      expect(find.text('Phones will need on-screen controls. Add them?'), findsOneWidget);
      await tester.tap(find.text('Add them'));
      await tester.pump();
      final t = p.game.touchLayout;
      expect(t.stick, isTrue);
      expect(t.buttons.map((b) => (b.label, b.key, b.icon)), [('Jump', 'action:jump', 'jump')]);
    });

    testWidgets('18. top-down and move-with-keys get a stick only', (tester) async {
      for (final (id, query) in [('act.topDownControls', 'walk with'), ('act.moveWithKeys', 'move with the arrow')]) {
        final p = await dropControls(tester, id, query, TouchLayout.none());
        expect(p.game.touchLayout.stick, isTrue, reason: id);
        expect(p.game.touchLayout.buttons, isEmpty, reason: id);
        await tester.pump(const Duration(seconds: 5));
      }
    });

    testWidgets('M4. "Add them" leaves a layout set in the meantime alone', (tester) async {
      final p = await dropControls(tester, 'act.platformControls', 'run and jump', TouchLayout.none(), accept: false);
      final fire = TouchLayout(buttons: [TouchButton(label: 'Fire', key: 'F')]);
      p.game.touch = fire;
      await tester.tap(find.text('Add them'));
      await tester.pump();
      expect(p.game.touch, same(fire));
    });

    testWidgets('I3. dropping a block on a 3D object adds no 2D component', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final cube = EmberEntity(name: 'Cube')..addComponent(Transform3DComponent());
      await tester.pumpWidget(Harness(doc: twoRows(), onDoc: (_) {}, target: cube));
      await findInTray(tester, 'animation');
      await dragTo(tester, find.byKey(const ValueKey('tray-act.anim')), find.byKey(const Key('do-r1')));
      expect(cube.hasComponent<SpriteAnimatorComponent>(), isFalse);
      expect(find.textContaining('2D objects'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    Future<EmberScene> dropOffScreen(WidgetTester tester, String blockId, String where, {bool withCamera = false, EmberEntity? extra}) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final pipe = plainSprite();
      final scene = EmberScene(name: 'Pipes')..addEntity(pipe);
      if (extra != null) scene.addEntity(extra);
      if (withCamera) {
        scene.addEntity(EmberEntity(name: 'Cam')
          ..addComponent(Transform2DComponent(position: Vector2.zero()))
          ..addComponent(Camera2DComponent()));
      }
      engine().loadScene(scene);
      EditorHistory.instance.attach(engine());
      EditorHistory.instance.clear();
      await tester.pumpWidget(Harness(doc: twoRows(), onDoc: (_) {}, target: pipe));
      await findInTray(tester, blockId == 'event.leaves' ? 'leaves the screen' : 'off the screen');
      await dragTo(tester, find.byKey(ValueKey('tray-$blockId')), find.byKey(Key(where)));
      return scene;
    }

    testWidgets('13. dropping an off-screen block with no camera offers one; accepting adds a Camera 2D in one undo step', (tester) async {
      final scene = await dropOffScreen(tester, 'cond.offScreen', 'if-r1');
      expect(find.text('Off-screen blocks need a Camera 2D. Add one? The view will stay still.'), findsOneWidget);
      expect(Camera2DComponent.findIn(scene), isNull, reason: 'nothing changes before the answer');
      await tester.tap(find.text('Add one'));
      await tester.pump();
      final cam = Camera2DComponent.findIn(engine().activeScene)!;
      expect(cam.entity!.name, 'Camera');
      expect(cam.entity!.getComponent<Transform2DComponent>()!.position, Vector2(320, 180), reason: 'the middle of the default design area');
      expect((cam.designWidth, cam.designHeight), (640.0, 360.0));
      EditorHistory.instance.flush();
      expect(EditorHistory.instance.undoCount, 1);
      expect(EditorHistory.instance.undo(), isTrue);
      expect(Camera2DComponent.findIn(engine().activeScene), isNull);
      expect(engine().activeScene.findByName('Hero'), isNotNull);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('13. "When it leaves the screen" on a new row offers it too', (tester) async {
      await dropOffScreen(tester, 'event.leaves', 'new-row');
      expect(find.text('Off-screen blocks need a Camera 2D. Add one? The view will stay still.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('I2. with a player character, the added camera follows it, so the view still scrolls on Play', (tester) async {
      final runner = EmberEntity(name: 'Runner')
        ..addComponent(Transform2DComponent(position: Vector2(100, 300), size: Vector2(32, 32)))
        ..addComponent(CharacterController2DComponent());
      final scene = await dropOffScreen(tester, 'cond.offScreen', 'if-r1', extra: runner);
      expect(find.text('Off-screen blocks need a Camera 2D. Add one that follows Runner?'), findsOneWidget);
      await tester.tap(find.text('Add one'));
      await tester.pump();
      final cam = Camera2DComponent.findIn(scene)!;
      expect(cam.followTarget, 'Runner');
      expect(cam.entity!.getComponent<Transform2DComponent>()!.position, Vector2(100, 300), reason: 'centred on the player');
      engine().step(); // Play
      engine().activeScene.findByName('Runner')!.getComponent<Transform2DComponent>()!.position = Vector2(900, 300);
      for (var i = 0; i < 120; i++) {
        engine().step();
      }
      expect(Camera2DComponent.findIn(engine().activeScene)!.position.x, greaterThan(800), reason: 'the view scrolls with the player');
      engine().stop();
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('13. a scene with a camera gets no offer', (tester) async {
      await dropOffScreen(tester, 'cond.offScreen', 'if-r1', withCamera: true);
      expect(find.textContaining('need a Camera 2D'), findsNothing);
    });

    testWidgets('14. the two click events sit side by side in the Events tray with their new labels', (tester) async {
      tester.view.physicalSize = const Size(600, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 300, height: 1600, child: BlockTray(target: plainSprite())))));
      await findInTray(tester, 'clicked or tapped');
      final screen = find.byKey(const ValueKey('tray-event.click')), object = find.byKey(const ValueKey('tray-event.clicked'));
      expect(find.descendant(of: screen, matching: find.text('When anywhere on the screen is clicked or tapped')), findsOneWidget);
      expect(find.descendant(of: object, matching: find.text('When this is clicked or tapped')), findsOneWidget);
      expect(tester.getTopLeft(object).dy - tester.getBottomLeft(screen).dy, inInclusiveRange(0, 8), reason: 'right below it');
      await findInTray(tester, '');
      final events = [for (final b in BlockCatalog.instance.friendly) if (b.category == 'Events') b.id];
      expect(events.indexOf('event.clicked'), events.indexOf('event.click') + 1);
      expect(events.indexOf('event.leaves'), events.indexOf('event.clicked') + 1);
    });

    testWidgets('18. a layout with controls gets no offer', (tester) async {
      for (final touch in [TouchLayout(buttons: [TouchButton(label: 'Fire', key: 'F')]), null]) {
        final p = await dropControls(tester, 'act.platformControls', 'run and jump', touch, accept: false);
        expect(find.textContaining('Phones will need'), findsNothing);
        expect(p.game.touch, same(touch));
      }
    });
  });
}
