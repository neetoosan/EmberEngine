import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/history.dart';
import 'package:ember_engine/editor/logic/block_tray.dart';
import 'package:ember_engine/editor/logic/rows_editor.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/combat/combat.dart';

EmberEngine get engine => EmberEngine.instance;

Future<void> dropEvent(WidgetTester tester, EmberEntity target, String blockId, String query) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final doc = RowsDoc();
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Row(children: [
        const SizedBox(width: 260, height: 800, child: BlockTray(target: null)),
        Expanded(child: RowsEditor(logicFile: 'Hero.rows', doc: doc, readOnly: false, target: target, onChanged: (_) {})),
      ]),
    ),
  ));
  await tester.enterText(find.byType(TextField).first, query);
  await tester.pump();
  final g = await tester.startGesture(tester.getCenter(find.byKey(ValueKey('tray-$blockId'))));
  await g.moveBy(const Offset(20, 0));
  await tester.pump();
  await g.moveTo(tester.getCenter(find.byKey(const Key('new-row'))));
  await tester.pump();
  await g.up();
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 5)); // let the snack bar go
}

void main() {
  setUpAll(() => EmberScripts.instance);
  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
  });
  tearDown(() {
    EditorHistory.instance.detach();
    engine.stop();
  });

  EmberEntity sprite(String name, {Set<String> tags = const {}}) =>
      EmberEntity(name: name, tags: {...tags})..addComponent(Transform2DComponent(position: Vector2.zero()));

  testWidgets('15. dropping "When it gets hurt" on an object tagged player adds Health: team player, kept when it dies', (tester) async {
    final hero = sprite('Hero', tags: {'player'});
    engine.loadScene(EmberScene(name: 'S')..addEntity(hero));
    await dropEvent(tester, hero, 'event.damaged', 'gets hurt');
    final h = hero.getComponent<HealthComponent>();
    expect(h, isNotNull);
    expect(h!.team, 'player');
    expect(h.destroyOnDeath, isFalse);
  });

  testWidgets('15. on an untagged object it adds the defaults', (tester) async {
    final slime = sprite('Slime');
    engine.loadScene(EmberScene(name: 'S')..addEntity(slime));
    await dropEvent(tester, slime, 'event.dies', 'health runs out');
    final h = slime.getComponent<HealthComponent>();
    expect(h, isNotNull);
    expect(h!.team, 'monster');
    expect(h.destroyOnDeath, isTrue);
  });
}
