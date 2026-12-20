import 'package:flutter/painting.dart' show Color;
import 'package:vector_math/vector_math_64.dart' as vm;
import '../core/entity.dart';
import '../core/game_script.dart';
import '../core/scene.dart';
import '../core/transform2d.dart' show EmberAnchor;
import '../core/transform3d.dart';
import '../subsystems/particles/particle_system.dart';
import '../subsystems/three_d/camera3d.dart';
import '../subsystems/three_d/components3d.dart';
import '../subsystems/three_d/environment3d.dart';
import '../subsystems/three_d/lighting.dart';
import '../subsystems/three_d/material.dart';
import '../subsystems/three_d/model3d.dart';
import '../subsystems/ui/ui_text.dart';
import '../subsystems/ui/ui_widgets.dart';

/// "Ember Rush": an endless night drive through a neon city, in 3D. The cars
/// and the city are low-poly models made in Blender by
/// `tool/blender/rush_models.py` and loaded with Model 3D. The street is
/// endless because its pieces are moved ahead as the car passes them.
/// Logic: [rushScripts].
class Rush {
  static const String art = 'assets/templates/rush';
  static const String models = '$art/models';
  static const String garage = 'Garage';
  static const String drive = 'Drive';

  static String model(String name) => '$models/$name.glb';

  static const List<String> modelNames = [
    'player', 'sedan', 'taxi', 'van', 'bus', 'road', 'tower', 'office', 'hotel', 'apartment', 'shop', 'billboard', 'lamp', 'boost', 'roadworks',
  ];

  static final List<String> assetFiles = [
    for (final m in modelNames) model(m),
    '$art/panel.png',
    for (final s in ['rush', 'crash', 'boost', 'whoosh', 'pickup', 'beep', 'go']) '$art/$s.wav',
  ];

  /// A road piece is 40 m long; the pieces cover 320 m.
  static const double roadLength = 40;
  static const int roadPieces = 8;
  static const int buildingsPerSide = 14;
  static const int lampsPerSide = 8;
  static const int trafficCars = 14;

  /// Where buildings stand: beyond the 7 m half-road and 4 m sidewalk.
  static const double streetEdge = 11.5;

  /// Footprints (across the street, along it) of the building models, in metres.
  static const Map<String, (double, double)> footprints = {
    'tower': (14, 14), 'office': (16, 18), 'hotel': (14, 14), 'apartment': (13, 12), 'shop': (12, 16), 'billboard': (1, 13),
  };
  static const List<String> buildingOrder = ['tower', 'shop', 'office', 'apartment', 'hotel', 'billboard', 'office', 'tower', 'apartment', 'shop'];

  static const Color neon = Color(0xFF22D3EE);
  static const Color pink = Color(0xFFF472B6);
  static const Color ink = Color(0xFFF5F3FF);
}

EmberEntity _model(String name, String file, vm.Vector3 at, {double yaw = 0, bool enabled = true, String? tag}) => EmberEntity(name: name, enabled: enabled)
  ..tags.addAll([?tag])
  ..addComponent(Transform3DComponent(position: at, euler: vm.Vector3(0, yaw, 0)))
  ..addComponent(Model3DComponent(path: Rush.model(file)));

EmberEntity _text(String name, String text, double size, EmberAnchor anchor, vm.Vector2 offset,
        {Color color = Rush.ink, bool glow = false, double spacing = 0, bool enabled = true}) =>
    EmberEntity(name: name, enabled: enabled)
      ..addComponent(UITextComponent(text: text, fontSize: size, anchor: anchor, offset: offset, color: color, outline: true, glow: glow, letterSpacing: spacing));

EmberEntity _button(String name, String text, String action, vm.Vector2 offset, vm.Vector2 size,
        {String hotkey = '', Color color = Rush.neon, bool enabled = true, EmberAnchor anchor = EmberAnchor.center, double font = 15}) =>
    EmberEntity(name: name, enabled: enabled)
      ..addComponent(UIButtonComponent(text: text, action: action, hotkey: hotkey, anchor: anchor, offset: offset, size: size, color: color, style: 'outline', fontSize: font));

EmberEntity _fx(String name, Color start, Color end, {double size = 0.15, double speed = 6, double life = 0.6, double gravity = -9}) => EmberEntity(name: name)
  ..addComponent(Transform3DComponent(position: vm.Vector3(0, -50, 0)))
  ..addComponent(ParticleEmitter3DComponent(
      maxParticles: 260, spawnRate: 0, particleLifetime: life, startColor: start, endColor: end, size: size, speed: speed, gravity: vm.Vector3(0, gravity, 0)));

/// The night sky, the lights, and the street: road pieces, lamps, buildings
/// on both sides and a skyline further off.
void _city(EmberScene scene) {
  scene
    ..addEntity(EmberEntity(name: 'Night')
      ..addComponent(Environment3DComponent(
        skyTop: const Color(0xFF070414),
        horizon: const Color(0xFF3A1650),
        ground: const Color(0xFF0B0812),
        fogColor: const Color(0xFF2A1240),
        fogStart: 70,
        fogEnd: 215,
        fogMax: 1,
      )))
    ..addEntity(EmberEntity(name: 'City Glow')
      ..addComponent(Transform3DComponent())
      ..addComponent(LightComponent(type: LightType.ambient, color: const Color(0xFF8B8FD6), intensity: 0.42)))
    ..addEntity(EmberEntity(name: 'Moon')
      ..addComponent(Transform3DComponent(position: vm.Vector3(0, 40, 0), euler: vm.Vector3(-50, 35, 0)))
      ..addComponent(LightComponent(type: LightType.directional, color: const Color(0xFFC7D2FE), intensity: 0.55)));

  for (var i = 0; i < Rush.roadPieces; i++) {
    scene.addEntity(_model('Road', 'road', vm.Vector3(0, 0, 20 - i * Rush.roadLength), tag: 'road'));
  }
  for (var side = 0; side < 2; side++) {
    final s = side == 0 ? -1.0 : 1.0;
    for (var i = 0; i < Rush.lampsPerSide; i++) {
      // The lamp's arm reaches toward -X: on the left side it is turned round
      scene.addEntity(_model('Lamp', 'lamp', vm.Vector3(s * 8.3, 0, 10 - i * 40.0), yaw: side == 0 ? 180 : 0, tag: 'lamp'));
    }
  }
  // Buildings, laid out the same way the race script does it (it shuffles them at the start)
  for (var side = 0; side < 2; side++) {
    final s = side == 0 ? -1.0 : 1.0;
    var end = 40.0;
    for (var i = 0; i < Rush.buildingsPerSide; i++) {
      final kind = Rush.buildingOrder[(i + side * 3) % Rush.buildingOrder.length];
      final (depth, length) = Rush.footprints[kind]!;
      final x = kind == 'billboard' ? s * 13 : s * (Rush.streetEdge + depth / 2);
      final z = end - 3 - length / 2;
      end = z - length / 2;
      scene.addEntity(_model('Building', kind, vm.Vector3(x, 0, z), tag: 'building'));
    }
  }
  // A skyline beyond the street: tall dark blocks seen between and over the buildings
  const sky = Color(0xFF1C1033);
  for (var k = 0; k < 8; k++) {
    final side = k.isEven ? -1.0 : 1.0;
    final h = 70.0 + (k * 37 % 60);
    scene.addEntity(EmberEntity(name: 'Skyline', tags: {'skyline'})
      ..addComponent(Transform3DComponent(position: vm.Vector3(side * (55 + (k * 13 % 30)), h / 2, -60.0 - k * 22), scale: vm.Vector3(24, h, 24)))
      ..addComponent(MeshRenderer3DComponent(primitiveType: MeshPrimitiveType.cube, material: Material3D(color: sky, roughness: 0.9, metallic: 0))));
  }
}

EmberScene buildRushDrive() {
  final scene = EmberScene(name: Rush.drive);
  _city(scene);

  // Traffic, boost crystals and road works wait out of sight behind the start;
  // the race script places them ahead and recycles them
  const kinds = ['sedan', 'taxi', 'sedan', 'van', 'sedan', 'bus', 'taxi'];
  for (var i = 0; i < Rush.trafficCars; i++) {
    scene.addEntity(_model('Traffic', kinds[i % kinds.length], vm.Vector3(-5.25 + (i % 4) * 3.5, 0, 600.0 + i * 16), tag: 'traffic')
      ..addComponent(ScriptComponent(scriptName: 'rush_traffic.ember')));
  }
  for (var i = 0; i < 3; i++) {
    scene.addEntity(_model('Boost', 'boost', vm.Vector3(0, 0, 900), tag: 'boost')..addComponent(ScriptComponent(scriptName: 'rush_boost.ember')));
  }
  for (var i = 0; i < 2; i++) {
    scene.addEntity(_model('Roadworks', 'roadworks', vm.Vector3(0, 0, 900), tag: 'works'));
  }

  scene
    ..addEntity(_model('Player', 'player', vm.Vector3(1.75, 0, 0), tag: 'player')..addComponent(ScriptComponent(scriptName: 'rush_player.ember')))
    ..addEntity(EmberEntity(name: 'Camera')
      ..addComponent(Transform3DComponent(position: vm.Vector3(1.75, 6, 16)))
      ..addComponent(CameraComponent(fov: 62, near: 0.1, far: 400))
      ..addComponent(ScriptComponent(scriptName: 'rush_camera.ember')))
    ..addEntity(_fx('Spark FX', const Color(0xFFFFF7ED), const Color(0x00F97316), size: 0.14, speed: 9, life: 0.7, gravity: -14))
    ..addEntity(_fx('Boost FX', const Color(0xFFA5F3FC), const Color(0x0022D3EE), size: 0.18, speed: 1.5, life: 0.35, gravity: 0))
    ..addEntity(_fx('Pickup FX', const Color(0xFFE0F2FE), const Color(0x0022D3EE), size: 0.16, speed: 6, life: 0.6, gravity: -2))
    ..addEntity(EmberEntity(name: 'Race')..addComponent(ScriptComponent(scriptName: 'rush_game.ember')));

  // HUD
  scene
    ..addEntity(_text('DistanceText', '0.00 km', 24, EmberAnchor.topLeft, vm.Vector2(22, 16), glow: true))
    ..addEntity(_text('BestText', '', 13, EmberAnchor.topLeft, vm.Vector2(24, 48), color: const Color(0xFFC4B5FD)))
    ..addEntity(_text('ScoreText', '0', 30, EmberAnchor.topRight, vm.Vector2(-22, 12), color: const Color(0xFFFDE68A), glow: true))
    ..addEntity(_text('MultText', '', 15, EmberAnchor.topRight, vm.Vector2(-24, 50), color: Rush.pink))
    ..addEntity(_text('SpeedText', '0', 56, EmberAnchor.bottomRight, vm.Vector2(-26, -40), glow: true))
    ..addEntity(_text('UnitText', 'KM/H', 13, EmberAnchor.bottomRight, vm.Vector2(-28, -22), color: const Color(0xFFC4B5FD), spacing: 3))
    ..addEntity(_text('NitroLabel', 'NITRO', 12, EmberAnchor.bottomLeft, vm.Vector2(24, -46), color: Rush.neon, spacing: 3))
    ..addEntity(EmberEntity(name: 'NitroBar')
      ..addComponent(UIBarComponent(value: 50, max: 100, fillColor: Rush.neon, backColor: const Color(0x99120826), anchor: EmberAnchor.bottomLeft,
          offset: vm.Vector2(24, -24), size: vm.Vector2(230, 14))))
    ..addEntity(_text('ComboText', '', 24, EmberAnchor.topCenter, vm.Vector2(0, 92), color: Rush.pink, glow: true, spacing: 4))
    ..addEntity(_text('Banner', '', 92, EmberAnchor.center, vm.Vector2(0, -70), color: const Color(0xFFFDE68A), glow: true, spacing: 6))
    ..addEntity(_text('Subtitle', '', 16, EmberAnchor.center, vm.Vector2(0, 0), color: const Color(0xFFE9D5FF)))
    ..addEntity(_text('PausedText', 'PAUSED', 40, EmberAnchor.center, vm.Vector2(0, -60), glow: true, spacing: 8, enabled: false))
    ..addEntity(_button('ResumeButton', 'RESUME', 'resume', vm.Vector2(0, 10), vm.Vector2(180, 42), enabled: false))
    ..addEntity(_button('QuitButton', 'GARAGE', 'menu', vm.Vector2(0, 62), vm.Vector2(180, 42), enabled: false, color: Rush.pink))
    ..addEntity(EmberEntity(name: 'ResultsPanel', enabled: false)
      ..addComponent(UIImageComponent(assetPath: '${Rush.art}/panel.png', anchor: EmberAnchor.center, offset: vm.Vector2.zero(), size: vm.Vector2(480, 290))
        ..smooth = true))
    ..addEntity(_text('ResultsTitle', '', 36, EmberAnchor.center, vm.Vector2(0, -96), color: Rush.pink, glow: true, spacing: 6, enabled: false))
    ..addEntity(_text('ResultsLine', '', 18, EmberAnchor.center, vm.Vector2(0, -40), enabled: false))
    ..addEntity(_text('ResultsStats', '', 14, EmberAnchor.center, vm.Vector2(0, -8), color: const Color(0xFFC4B5FD), enabled: false))
    ..addEntity(_text('ResultsBest', '', 14, EmberAnchor.center, vm.Vector2(0, 20), color: const Color(0xFFFDE68A), enabled: false))
    ..addEntity(_button('RetryButton', 'DRIVE AGAIN', 'retry', vm.Vector2(-90, 82), vm.Vector2(160, 42), hotkey: 'Enter', enabled: false))
    ..addEntity(_button('MenuButton', 'GARAGE', 'menu', vm.Vector2(90, 82), vm.Vector2(160, 42), enabled: false, color: Rush.pink));
  return scene;
}

/// The title: the car parked in the middle of the street, the camera
/// circling it, paint colours to choose.
EmberScene buildRushGarage() {
  final scene = EmberScene(name: Rush.garage);
  _city(scene);
  scene
    ..addEntity(_model('Player', 'player', vm.Vector3(0, 0, 0), yaw: 25))
    ..addEntity(_model('Parked Taxi', 'taxi', vm.Vector3(5.25, 0, -14)))
    ..addEntity(_model('Parked Bus', 'bus', vm.Vector3(-5.25, 0, -32)))
    ..addEntity(EmberEntity(name: 'Camera')
      ..addComponent(Transform3DComponent(position: vm.Vector3(6, 2.4, 7)))
      ..addComponent(CameraComponent(fov: 55, near: 0.1, far: 400)))
    ..addEntity(EmberEntity(name: 'Garage')..addComponent(ScriptComponent(scriptName: 'rush_garage.ember')));
  scene
    ..addEntity(_text('Logo', 'EMBER RUSH', 72, EmberAnchor.topCenter, vm.Vector2(0, 34), color: const Color(0xFFFDE68A), glow: true, spacing: 14))
    ..addEntity(_text('Tagline', 'An endless night drive through a neon city', 16, EmberAnchor.topCenter, vm.Vector2(0, 118), color: const Color(0xFFE9D5FF)))
    ..addEntity(_button('PlayButton', 'DRIVE', 'play', vm.Vector2(0, -36), vm.Vector2(200, 50), hotkey: 'Enter', anchor: EmberAnchor.bottomCenter, font: 20))
    ..addEntity(_text('PaintLabel', 'PAINT', 12, EmberAnchor.bottomLeft, vm.Vector2(26, -78), color: const Color(0xFFC4B5FD), spacing: 3));
  const paints = [('EMBER', Color(0xFFF97316)), ('CYAN', Color(0xFF22D3EE)), ('VIOLET', Color(0xFFA855F7)), ('LIME', Color(0xFF84CC16)), ('PEARL', Color(0xFFE5E7EB))];
  for (final (i, (name, color)) in paints.indexed) {
    scene.addEntity(_button('Paint$i', name, 'paint$i', vm.Vector2(24 + i * 86.0, -30), vm.Vector2(78, 34), color: color, anchor: EmberAnchor.bottomLeft, font: 12));
  }
  scene
    ..addEntity(_text('BestText', '', 15, EmberAnchor.bottomRight, vm.Vector2(-26, -58), color: const Color(0xFFFDE68A)))
    ..addEntity(_text('Controls', 'A / D or arrows steer   ·   Space boost   ·   S brake   ·   gamepads and touch work too', 12, EmberAnchor.bottomRight,
        vm.Vector2(-26, -30), color: const Color(0xFFC4B5FD)));
  return scene;
}
