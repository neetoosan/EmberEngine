import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/input.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/core/transform3d.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/two_d/camera2d.dart';
import 'package:ember_engine/subsystems/two_d/flame_components.dart';

EmberEngine get engine => EmberEngine.instance;
EmberScripts get scripts => EmberScripts.instance;

/// Counts clicks on itself, and remembers whether this frame was one.
const probe = '''
var hits = 0;
var now = false;
void onUpdate(dt) {
  now = self.clicked;
  if (now) hits += 1;
}
''';

/// Reads what the screen blocks see.
const screenProbe = '''
var on = false;
var left = false;
var right = false;
var top = false;
var bottom = false;
var any = false;
void onUpdate(dt) {
  on = self.onScreen;
  left = self.offScreen("left");
  right = self.offScreen("right");
  top = self.offScreen("top");
  bottom = self.offScreen("bottom");
  any = self.offScreen("any");
}
''';

EmberEntity box(String name, double x, double y, double w, double h, {int z = 0, String? script, bool enabled = true}) {
  final e = EmberEntity(name: name, enabled: enabled)
    ..addComponent(Transform2DComponent(position: Vector2(x, y), size: Vector2(w, h), zIndex: z));
  if (script != null) e.addComponent(ScriptComponent(scriptName: script));
  return e;
}

/// A Camera 2D showing (0, 0)–(320, 240).
EmberEntity camera({double x = 160, double y = 120, double zoom = 1, String follow = ''}) => EmberEntity(name: 'Camera')
  ..addComponent(Transform2DComponent(position: Vector2(x, y), size: Vector2.zero()))
  ..addComponent(Camera2DComponent(designWidth: 320, designHeight: 240, zoom: zoom, followTarget: follow, smoothing: 0));

Object? field(EmberEntity e, String name) => (e.getComponent<ScriptComponent>()!.scriptInstance as EmberScriptBehavior).field(name);

void start(EmberScene scene) {
  engine.loadScene(scene);
  engine.step();
}

void tapAt(double x, double y) {
  Input.instance.mouseWorldPosition = Vector2(x, y);
  Input.onMouseDown(0);
  engine.step();
  Input.onMouseUp(0);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    scripts.loadAll({'probe.ember': probe, 'screen.ember': screenProbe});
    Input.reset();
  });

  tearDown(() {
    expect(scripts.problems.map((p) => '$p'), isEmpty);
    engine.stop();
  });

  group('self.clicked', () {
    test('1. a press inside the box is true for one frame; outside is false; the box counts, not the smaller hitbox', () {
      final coin = box('Coin', 100, 100, 40, 40, script: 'probe.ember')
        ..addComponent(FlameHitbox2DComponent(size: Vector2(10, 10), isSolid: false, debugDraw: false));
      start(EmberScene(name: 'S')..addEntity(camera())..addEntity(coin));
      tapAt(135, 135); // inside the 40×40 box, outside the 10×10 hitbox
      expect(field(coin, 'now'), isTrue);
      expect(field(coin, 'hits'), 1);
      engine.step();
      expect(field(coin, 'now'), isFalse, reason: 'one frame only');
      tapAt(10, 10);
      expect(field(coin, 'hits'), 1, reason: 'outside the box');
      Input.instance.mouseWorldPosition = Vector2(120, 120);
      engine.step();
      expect(field(coin, 'hits'), 1, reason: 'the pointer over it without a press');
    });

    test('2. of two overlapping objects that both check, the one on top wins: higher layer, else later in the scene', () {
      final low = box('Low', 100, 100, 40, 40, z: 0, script: 'probe.ember');
      final high = box('High', 110, 110, 40, 40, z: 2, script: 'probe.ember');
      // Same layer: the later one in scene order is on top.
      final first = box('First', 200, 100, 40, 40, z: 1, script: 'probe.ember');
      final later = box('Later', 210, 110, 40, 40, z: 1, script: 'probe.ember');
      start(EmberScene(name: 'S')..addEntity(camera())..addEntity(high)..addEntity(low)..addEntity(first)..addEntity(later));
      tapAt(120, 120);
      expect(field(high, 'hits'), 1);
      expect(field(low, 'hits'), 0);
      tapAt(105, 105); // only the low one is there
      expect(field(low, 'hits'), 1);
      tapAt(220, 120);
      expect(field(later, 'hits'), 1);
      expect(field(first, 'hits'), 0);
    });

    test('3. a decoration with no click row drawn on top does not block', () {
      final button = box('Button', 100, 100, 60, 30, script: 'probe.ember');
      final label = box('Label', 100, 100, 60, 30, z: 5);
      start(EmberScene(name: 'S')..addEntity(camera())..addEntity(button)..addEntity(label));
      tapAt(120, 110);
      expect(field(button, 'hits'), 1);
    });

    test('4. disabled, destroyed or hidden-parent objects never get clicks and never block them', () {
      const watcher = '''
var seen = 0;
void onUpdate(dt) {
  if (find("Off").clicked || find("Child").clicked) seen += 1;
}
''';
      scripts.update('watcher.ember', watcher);
      final under = box('Under', 100, 100, 40, 40, script: 'probe.ember');
      final off = box('Off', 100, 100, 40, 40, z: 3, script: 'probe.ember', enabled: false);
      final parent = EmberEntity(name: 'Parent', enabled: false)..addComponent(Transform2DComponent(size: Vector2.zero()));
      final child = box('Child', 100, 100, 40, 40, z: 4, script: 'probe.ember');
      parent.addChild(child);
      final gone = box('Gone', 100, 100, 40, 40, z: 5, script: 'probe.ember');
      final watch = EmberEntity(name: 'Watcher')..addComponent(ScriptComponent(scriptName: 'watcher.ember'));
      final scene = EmberScene(name: 'S')..addEntity(camera())..addEntity(under)..addEntity(off)..addEntity(parent)..addEntity(gone)..addEntity(watch);
      start(scene);
      tapAt(120, 120);
      expect(field(gone, 'hits'), 1, reason: 'on top and alive');
      expect(field(under, 'hits'), 0);
      // Gone between frames: it read clicked in the last frame, so it would still count.
      scene.destroyLater(gone);
      scene.flushDestroyed();
      expect(gone.scene, isNull);
      tapAt(120, 120);
      expect(field(under, 'hits'), 1, reason: 'disabled, hidden-parent and destroyed objects do not block');
      expect(field(watch, 'seen'), 0, reason: 'a disabled or hidden object is never clicked');
      expect(field(off, 'hits'), 0);
      expect(field(child, 'hits'), 0);
    });

    test('5. a tap in the letterbox bars hits nothing, even on an object that reaches past the view', () {
      final wall = box('Wall', -1000, -1000, 3000, 3000, script: 'probe.ember');
      start(EmberScene(name: 'S')..addEntity(camera())..addEntity(wall));
      final cam = engine.activeScene.findByName('Camera')!.getComponent<Camera2DComponent>()!;
      // A 1000×600 window: the 320×240 design area is 800 wide, bars of 100 on both sides.
      final view = cam.viewFor(const Size(1000, 600));
      expect(view.viewport.left, 100);
      final inBar = view.screenToWorld(const Offset(50, 300));
      tapAt(inBar.x, inBar.y);
      expect(field(wall, 'hits'), 0, reason: 'left bar');
      final inView = view.screenToWorld(const Offset(500, 300));
      tapAt(inView.x, inView.y);
      expect(field(wall, 'hits'), 1);
    });

    test('5. scrolled and zoomed (zoom 2, followed target moved): a screen tap maps to the right object', () {
      final target = EmberEntity(name: 'Target')..addComponent(Transform2DComponent(position: Vector2(500, 300), size: Vector2.zero()));
      final a = box('A', 500, 290, 20, 20, script: 'probe.ember');
      final b = box('B', 470, 290, 20, 20, script: 'probe.ember');
      start(EmberScene(name: 'S')..addEntity(camera(zoom: 2, follow: 'Target'))..addEntity(target)..addEntity(a)..addEntity(b));
      target.getComponent<Transform2DComponent>()!.position = Vector2(480, 300);
      engine.step(); // the camera follows
      final cam = engine.activeScene.findByName('Camera')!.getComponent<Camera2DComponent>()!;
      expect(cam.position.x, closeTo(480, 0.01));
      final view = cam.viewFor(const Size(640, 480)); // 2× the design size, zoom 2: 4 screen px per world px
      // A's middle (510, 300) is 30 world px right of the camera: 120 screen px right of the middle.
      final p = view.screenToWorld(const Offset(320 + 120, 240));
      tapAt(p.x, p.y);
      expect(field(a, 'hits'), 1);
      expect(field(b, 'hits'), 0);
      final q = view.screenToWorld(const Offset(320, 240)); // B's middle (480, 300), under the camera
      tapAt(q.x, q.y);
      expect(field(b, 'hits'), 1);
      expect(field(a, 'hits'), 1);
    });

    test('many readers: forgotten readers are pruned at most once a frame', () {
      final scene = EmberScene(name: 'S')..addEntity(camera());
      final readers = [for (var i = 0; i < 200; i++) box('B$i', (i % 30) * 10.0, (i ~/ 30) * 10.0, 8, 8, script: 'probe.ember')];
      for (final r in readers) {
        scene.addEntity(r);
      }
      start(scene);
      engine.step();
      final before = scripts.clickPrunes;
      for (var i = 0; i < 10; i++) {
        engine.step();
      }
      expect(scripts.clickPrunes - before, lessThanOrEqualTo(10), reason: '200 readers, 10 frames');
      // Readers that are gone are still forgotten.
      for (final r in readers.skip(100)) {
        scene.destroyLater(r);
      }
      scene.flushDestroyed();
      engine.step();
      engine.step();
      expect(scripts.clickReaders.length, 100);
    });

    test('a click on the first frame after timeScale 0 goes to the top object only', () {
      final low = box('Low', 100, 100, 40, 40, z: 0, script: 'probe.ember');
      final high = box('High', 100, 100, 40, 40, z: 5, script: 'probe.ember');
      start(EmberScene(name: 'S')..addEntity(camera())..addEntity(low)..addEntity(high));
      engine.step();
      engine.timeScale = 0;
      engine.step();
      engine.step();
      engine.timeScale = 1;
      tapAt(120, 120);
      expect(field(high, 'hits'), 1);
      expect(field(low, 'hits'), 0);
    });

    test('same layer with y-sort: the one drawn in front (lower bottom edge) gets the click', () {
      final front = box('Front', 100, 120, 40, 40, z: 1, script: 'probe.ember'); // bottom 160
      final back = box('Back', 110, 100, 40, 40, z: 1, script: 'probe.ember'); // bottom 140, later in the scene
      for (final e in [front, back]) {
        e.getComponent<Transform2DComponent>()!.ySort = true;
      }
      start(EmberScene(name: 'S')..addEntity(camera())..addEntity(front)..addEntity(back));
      tapAt(120, 130);
      expect(field(front, 'hits'), 1);
      expect(field(back, 'hits'), 0);
    });
  });

  test('7. viewRect is the camera position ± half the view, and shake does not move it', () {
    start(EmberScene(name: 'S')..addEntity(camera(x: 400, y: 300, zoom: 2)));
    final cam = engine.activeScene.findByName('Camera')!.getComponent<Camera2DComponent>()!;
    expect(cam.viewRect(), const Rect.fromLTRB(320, 240, 480, 360));
    cam.shake(30, 1);
    engine.step();
    expect(cam.viewFor(const Size(320, 240)).center.x, isNot(400), reason: 'the shake moves the picture');
    expect(cam.viewRect(), const Rect.fromLTRB(320, 240, 480, 360));
  });

  test('8. onScreen / offScreen: past the left edge is left only; partly visible is on; off left and top is both', () {
    final gone = box('Gone', -50, 100, 40, 20, script: 'screen.ember'); // right edge -10
    final part = box('Part', -20, 100, 40, 20, script: 'screen.ember');
    final corner = box('Corner', -50, -50, 20, 20, script: 'screen.ember');
    final inside = box('Inside', 100, 100, 20, 20, script: 'screen.ember');
    final below = box('Below', 100, 260, 20, 20, script: 'screen.ember');
    start(EmberScene(name: 'S')..addEntity(camera())..addEntity(gone)..addEntity(part)..addEntity(corner)..addEntity(inside)..addEntity(below));
    Map<String, Object?> read(EmberEntity e) => {for (final k in ['on', 'left', 'right', 'top', 'bottom', 'any']) k: field(e, k)};
    expect(read(gone), {'on': false, 'left': true, 'right': false, 'top': false, 'bottom': false, 'any': true});
    expect(read(part), {'on': true, 'left': false, 'right': false, 'top': false, 'bottom': false, 'any': false});
    expect(read(corner), {'on': false, 'left': true, 'right': false, 'top': true, 'bottom': false, 'any': true});
    expect(read(inside), {'on': true, 'left': false, 'right': false, 'top': false, 'bottom': false, 'any': false});
    expect(read(below), {'on': false, 'left': false, 'right': false, 'top': false, 'bottom': true, 'any': true});
  });

  test('9. without a Camera 2D, or on a 3D object: on screen, never off, never clicked, no error', () {
    final flat = box('Flat', -5000, -5000, 10, 10, script: 'screen.ember');
    start(EmberScene(name: 'S')..addEntity(flat));
    expect(field(flat, 'on'), isTrue);
    expect(field(flat, 'any'), isFalse);
    expect(field(flat, 'left'), isFalse);

    final cube = EmberEntity(name: 'Cube')
      ..addComponent(Transform3DComponent(position: Vector3(9999, 0, 0)))
      ..addComponent(ScriptComponent(scriptName: 'screen.ember'));
    final clicker = EmberEntity(name: 'Clicker')
      ..addComponent(Transform3DComponent())
      ..addComponent(ScriptComponent(scriptName: 'probe.ember'));
    engine.stop();
    start(EmberScene(name: 'S3')..addEntity(camera())..addEntity(cube)..addEntity(clicker));
    expect(field(cube, 'on'), isTrue);
    expect(field(cube, 'any'), isFalse);
    expect(field(cube, 'bottom'), isFalse);
    tapAt(0, 0);
    expect(field(clicker, 'hits'), 0);
  });
}
