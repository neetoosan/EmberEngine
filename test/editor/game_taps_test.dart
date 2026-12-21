import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' as vm;
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/input.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/touch_layout.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/mobile/virtual_joystick.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/two_d/camera2d.dart';
import 'package:ember_engine/subsystems/two_d/flame_viewport.dart';
import 'package:ember_engine/subsystems/ui/ui_widgets.dart';

EmberEngine get engine => EmberEngine.instance;

const probe = '''
var hits = 0;
void onUpdate(dt) {
  if (self.clicked) hits += 1;
}
''';

EmberEntity box(String name, double x, double y, double w, double h) => EmberEntity(name: name)
  ..addComponent(Transform2DComponent(position: vm.Vector2(x, y), size: vm.Vector2(w, h)))
  ..addComponent(ScriptComponent(scriptName: 'probe.ember'));

int hits(String name) =>
    (engine.activeScene.findByName(name)!.getComponent<ScriptComponent>()!.scriptInstance as EmberScriptBehavior).field('hits') as int;

void main() {
  setUpAll(registerAllSubsystems);

  // A 640×480 window shows the 320×240 design area at 2×: world (x, y) is on screen at (2x, 2y).
  Future<void> playIn(WidgetTester tester) async {
    tester.view.physicalSize = const Size(640, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    Input.reset();
    EmberScripts.instance.loadAll({'probe.ember': probe});
    engine.loadScene(EmberScene(name: 'Taps')
      ..addEntity(EmberEntity(name: 'Camera')
        ..addComponent(Transform2DComponent(position: vm.Vector2(160, 120), size: vm.Vector2.zero()))
        ..addComponent(Camera2DComponent(designWidth: 320, designHeight: 240)))
      ..addEntity(box('Coin', 100, 100, 40, 40)) // screen 200–280
      ..addEntity(box('Gem', 200, 100, 40, 40)) // screen 400–480
      ..addEntity(box('Under', 10, 10, 40, 20)) // under the UI button
      ..addEntity(EmberEntity(name: 'Go')..addComponent(UIButtonComponent(text: 'Go', action: 'go', anchor: EmberAnchor.topLeft))));
    engine.step(); // playing, paused between test frames
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          Positioned.fill(child: FlameViewportWidget(engine: engine)),
          Positioned.fill(child: TouchControlsOverlay(layout: TouchLayout(stick: true, buttons: [TouchButton(label: 'Jump', key: 'Space', icon: 'jump')]))),
        ]),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 20));
  }

  Future<void> done(WidgetTester tester) async {
    expect(EmberScripts.instance.problems.map((p) => '$p'), isEmpty);
    engine.stop();
    await tester.pumpWidget(const SizedBox());
    Input.reset();
  }

  testWidgets('6. a finger on an object clicks it; a UI Button or the on-screen controls do not', (tester) async {
    await playIn(tester);

    final tap = await tester.startGesture(const Offset(240, 240), kind: PointerDeviceKind.touch);
    engine.step();
    await tap.up();
    expect(hits('Coin'), 1, reason: 'a touch counts as a click');

    final onButton = await tester.startGesture(const Offset(60, 30), kind: PointerDeviceKind.touch);
    engine.step();
    await onButton.up();
    expect(hits('Under'), 0, reason: 'the UI Button takes it');

    final stickCentre = tester.getCenter(find.descendant(of: find.byType(TouchControlsOverlay), matching: find.byType(Listener)).first);
    final stick = await tester.startGesture(stickCentre, kind: PointerDeviceKind.touch);
    await stick.moveBy(const Offset(40, 0));
    engine.step();
    expect(Input.getMovementVector().x, greaterThan(0.5));
    expect(Input.isMouseButtonPressed(0), isFalse, reason: 'the joystick is not a click');
    final jump = await tester.startGesture(tester.getCenter(find.text('JUMP')), kind: PointerDeviceKind.touch);
    engine.step();
    expect(Input.isMouseButtonPressed(0), isFalse, reason: 'a touch button is not a click');
    await jump.up();

    final whileSteering = await tester.startGesture(const Offset(440, 240), kind: PointerDeviceKind.touch);
    engine.step();
    await whileSteering.up();
    await stick.up();
    expect(hits('Gem'), 1, reason: 'tapping an object while holding the joystick works');
    expect(hits('Coin'), 1);
    await done(tester);
  });

  testWidgets('6. a second finger on the game is a fresh press: it clicks too', (tester) async {
    await playIn(tester);
    final first = await tester.startGesture(const Offset(440, 240), kind: PointerDeviceKind.touch);
    engine.step();
    expect(hits('Gem'), 1);
    final second = await tester.startGesture(const Offset(240, 240), kind: PointerDeviceKind.touch, pointer: 7);
    engine.step();
    expect(hits('Coin'), 1, reason: 'the second finger clicked');
    await first.up();
    engine.step();
    expect(Input.isMouseButtonPressed(0), isTrue, reason: 'the second finger is still down');
    await second.up();
    engine.step();
    expect(Input.isMouseButtonPressed(0), isFalse);
    expect(hits('Gem'), 1);
    expect(hits('Coin'), 1);
    await done(tester);
  });

  testWidgets('a cancelled finger releases the button', (tester) async {
    await playIn(tester);
    final finger = await tester.startGesture(const Offset(240, 240), kind: PointerDeviceKind.touch, pointer: 101);
    engine.step();
    expect(Input.isMouseButtonPressed(0), isTrue);
    await finger.cancel();
    expect(Input.isMouseButtonPressed(0), isFalse);
    await done(tester);
  });

  testWidgets('a finger left on the game after Stop does not keep the editor dragging', (tester) async {
    await playIn(tester);
    final held = await tester.startGesture(const Offset(100, 100), kind: PointerDeviceKind.touch, pointer: 111);
    engine.step();
    engine.stop();
    await tester.pump(const Duration(milliseconds: 20));
    // A huge object under every point of the editor view.
    final floor = EmberEntity(name: 'Floor')..addComponent(Transform2DComponent(position: vm.Vector2(-5000, -5000), size: vm.Vector2(10000, 10000)));
    engine.activeScene.addEntity(floor);
    await tester.pump(const Duration(milliseconds: 20));
    final drag = await tester.startGesture(const Offset(300, 300), pointer: 112);
    expect(engine.selectedEntity, same(floor));
    await drag.up();
    final before = floor.getComponent<Transform2DComponent>()!.position.clone();
    await held.moveBy(const Offset(60, 0));
    expect(floor.getComponent<Transform2DComponent>()!.position, before, reason: 'the drag ended with its finger');
    await held.up();
    await done(tester);
  });

  testWidgets('fingers from before Stop do not count in the next Play', (tester) async {
    await playIn(tester);
    final held = await tester.startGesture(const Offset(100, 100), kind: PointerDeviceKind.touch, pointer: 121);
    engine.step();
    engine.stop();
    await tester.pump(const Duration(milliseconds: 20));
    engine.step(); // Play again
    await tester.pump(const Duration(milliseconds: 20));
    final tap = await tester.startGesture(const Offset(240, 240), kind: PointerDeviceKind.touch, pointer: 122);
    engine.step();
    await tap.up();
    expect(Input.isMouseButtonPressed(0), isFalse, reason: 'the only finger in this run was lifted');
    await held.up();
    await done(tester);
  });
}
