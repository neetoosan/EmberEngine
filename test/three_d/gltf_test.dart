import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' hide Colors;
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/scene_serializer.dart';
import 'package:ember_engine/core/transform3d.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/three_d/components3d.dart';
import 'package:ember_engine/subsystems/three_d/gltf.dart';
import 'package:ember_engine/subsystems/three_d/model3d.dart';
import 'package:ember_engine/subsystems/three_d/renderer3d.dart';

const models = 'assets/templates/rush/models';
EmberEngine get engine => EmberEngine.instance;

GltfModel read(String name) => GltfModel.parse(File('$models/$name.glb').readAsBytesSync());

/// Loads [names] from disk into the model library (the way a game preloads them).
void preload(List<String> names) {
  for (final n in names) {
    ModelLibrary.instance.put('$models/$n.glb', read(n));
  }
}

/// A small .gltf with its buffer inline: a triangle strip (a square) under a
/// node placed by matrix, no normals, and an emissive material.
Uint8List squareGltf() {
  final data = ByteData(4 * 3 * 4 + 4 * 2);
  final pts = [0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0, 0.0];
  for (var i = 0; i < pts.length; i++) {
    data.setFloat32(i * 4, pts[i], Endian.little);
  }
  for (var i = 0; i < 4; i++) {
    data.setUint16(48 + i * 2, i, Endian.little);
  }
  final json = {
    'asset': {'version': '2.0'},
    'buffers': [
      {'byteLength': 56, 'uri': 'data:application/octet-stream;base64,${base64Encode(data.buffer.asUint8List())}'}
    ],
    'bufferViews': [
      {'buffer': 0, 'byteOffset': 0, 'byteLength': 48},
      {'buffer': 0, 'byteOffset': 48, 'byteLength': 8},
    ],
    'accessors': [
      {'bufferView': 0, 'componentType': 5126, 'count': 4, 'type': 'VEC3', 'min': [0, 0, 0], 'max': [1, 1, 0]},
      {'bufferView': 1, 'componentType': 5123, 'count': 4, 'type': 'SCALAR'},
    ],
    'materials': [
      {
        'name': 'Neon',
        'pbrMetallicRoughness': {'baseColorFactor': [0.0, 0.0, 0.0, 1.0], 'metallicFactor': 0.0},
        'emissiveFactor': [1.0, 0.2, 0.0],
        'extensions': {'KHR_materials_emissive_strength': {'emissiveStrength': 2.0}},
      }
    ],
    'meshes': [
      {
        'name': 'Square',
        'primitives': [
          {'attributes': {'POSITION': 0}, 'indices': 1, 'mode': 5, 'material': 0}
        ]
      }
    ],
    'nodes': [
      {'name': 'Sign', 'mesh': 0, 'matrix': [2, 0, 0, 0, 0, 2, 0, 0, 0, 0, 2, 0, 5, 1, -3, 1]},
    ],
    'scenes': [
      {'nodes': [0]}
    ],
    'scene': 0,
  };
  return Uint8List.fromList(utf8.encode(jsonEncode(json)));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.threeD);
  });

  test('a Blender car: one node per object, with its materials and size', () {
    final m = read('sedan');
    expect(m.roots, hasLength(1));
    final root = m.nodes[m.roots.single];
    expect(root.name, 'Sedan');
    expect([for (final c in root.children) m.nodes[c].name], containsAll(['Body', 'Glass', 'Wheels', 'Rims', 'Headlights', 'Taillights']));
    expect(m.triangleCount, inInclusiveRange(300, 450));
    // Blender +Y (the front) became -Z; the car is about 4.7 m long, 1.85 wide, 1.45 high
    final b = m.bounds;
    expect(b.size.z, closeTo(4.7, 0.1));
    expect(b.size.x, closeTo(1.85, 0.15));
    expect(b.max.y, closeTo(1.45, 0.05));
    expect(b.min.y, closeTo(0, 0.03), reason: 'the wheels stand on the ground (10-sided, so not quite at 0)');
    final headlights = m.nodes.firstWhere((n) => n.name == 'Headlights');
    final lights = m.meshes[headlights.mesh!].single;
    expect(lights.material.emission, 1);
    final body = m.meshes[m.nodes.firstWhere((n) => n.name == 'Body').mesh!].single.material;
    // "#64748b" in Blender (stored linear in the file) comes back as the same sRGB colour
    expect((body.color.r * 255).round(), closeTo(0x64, 2));
    expect((body.color.g * 255).round(), closeTo(0x74, 2));
    expect((body.color.b * 255).round(), closeTo(0x8b, 2));
    expect(body.emission, 0);
    // Headlights at the front (-Z), taillights at the back
    final headZ = m.meshes[headlights.mesh!].single.mesh.bounds.center.z;
    final tail = m.nodes.firstWhere((n) => n.name == 'Taillights');
    expect(headZ, lessThan(m.meshes[tail.mesh!].single.mesh.bounds.center.z));
  });

  test('a hand-written .gltf: inline buffer, triangle strip, matrix, no normals, emissive strength', () {
    final m = GltfModel.parse(squareGltf());
    final node = m.nodes.single;
    expect(node.translation, Vector3(5, 1, -3));
    expect(node.scale.x, closeTo(2, 1e-9));
    final prim = m.meshes.single.single;
    expect(prim.mesh.triangles, hasLength(2), reason: 'a 4-vertex strip is two triangles');
    for (final v in prim.mesh.vertices) {
      expect(v.normal.z, closeTo(1, 1e-9), reason: 'flat normals made from the faces (facing +Z)');
    }
    expect(prim.material.emission, 1);
    expect(prim.material.color.r, closeTo(1, 0.01), reason: 'a black material that glows takes its glow colour');
    expect(m.bounds.max, Vector3(7, 3, -3));
    expect(() => GltfModel.parse(Uint8List.fromList(utf8.encode('{"asset": {"version": "1.0"}}'))), throwsA(isA<GltfFormatException>()));
    expect(() => GltfModel.parse(Uint8List.fromList([1, 2, 3])), throwsA(isA<GltfFormatException>()));
  });

  test('every Ember Rush model reads, with ground pieces and draw-order hints', () {
    for (final f in Directory(models).listSync().whereType<File>().where((f) => f.path.endsWith('.glb'))) {
      final m = GltfModel.parse(f.readAsBytesSync());
      expect(m.triangleCount, greaterThan(0), reason: f.path);
      expect(m.triangleCount, lessThan(600), reason: '${f.path}: keep models light for the CPU renderer');
    }
    final road = read('road');
    final asphalt = road.nodes.firstWhere((n) => n.name == 'Asphalt-ground');
    expect(asphalt.name.endsWith('-ground'), isTrue);
    expect(road.nodes.firstWhere((n) => n.name == 'Curb').extras['depthBias'], closeTo(0.1, 1e-6));
    expect(road.bounds.size.z, closeTo(40, 0.01), reason: 'a road piece is 40 m long');
  });

  test('Model 3D: parts become child entities; only the path is saved; spawned copies get their own parts', () {
    preload(['road', 'taxi']);
    final taxi = EmberEntity(name: 'Taxi')
      ..addComponent(Transform3DComponent())
      ..addComponent(Model3DComponent(path: '$models/taxi.glb'));
    final model = taxi.getComponent<Model3DComponent>()!;
    expect(model.loaded, isTrue);
    expect(taxi.findChild('Body'), isNotNull);
    expect(taxi.findChild('Sign')!.getComponent<MeshRenderer3DComponent>()!.material.emission, 1);
    expect(model.size.z, closeTo(4.7, 0.1));

    final json = taxi.toJson();
    expect(json['children'], isEmpty, reason: 'the parts come from the file, not the scene');
    final loaded = EmberEntity.fromJson(json);
    expect(loaded.findChild('Wheels'), isNotNull, reason: 'rebuilt when the scene loads');

    // Each copy has its own materials, so one taxi can be recoloured alone
    final copy = taxi.clone();
    expect(copy.children.length, taxi.children.length);
    copy.findChild('Body')!.getComponent<MeshRenderer3DComponent>()!.material.color = const Color(0xFF00FF00);
    expect(taxi.findChild('Body')!.getComponent<MeshRenderer3DComponent>()!.material.color, isNot(const Color(0xFF00FF00)));

    final road = EmberEntity(name: 'Road')..addComponent(Model3DComponent(path: '$models/road.glb'));
    expect(road.findChild('Asphalt')!.getComponent<MeshRenderer3DComponent>()!.ground, isTrue, reason: '"-ground" is a hint, not part of the name');
    expect(road.findChild('Curb')!.getComponent<MeshRenderer3DComponent>()!.depthBias, closeTo(0.1, 1e-6));

    // One object of a file
    final wheels = EmberEntity(name: 'W')..addComponent(Model3DComponent(path: '$models/taxi.glb', node: 'Wheels'));
    expect(wheels.children.single.name, 'Wheels');
    final missing = Model3DComponent(path: '$models/taxi.glb', node: 'Nope');
    EmberEntity(name: 'X').addComponent(missing);
    expect(missing.problem, contains('Nope'));
  });

  test('a scene with a model saves, reloads, and scripts reach its parts', () {
    preload(['sedan']);
    EmberScripts.instance.loadAll({
      'paint.ember': '''
var ok = false;
var long = 0.0;
void onStart() {
  self.child("Body").mesh.color = "#FF0000";
  ok = self.model.loaded;
  long = self.model.size.z;
}
''',
    });
    final scene = EmberScene(name: 'Garage')
      ..addEntity(EmberEntity(name: 'Car')
        ..addComponent(Transform3DComponent())
        ..addComponent(Model3DComponent(path: '$models/sedan.glb'))
        ..addComponent(ScriptComponent(scriptName: 'paint.ember')));
    final reloaded = SceneSerializer.deserializeScene(SceneSerializer.serializeScene(scene));
    engine.loadScene(reloaded);
    engine.step();
    final car = engine.activeScene.findByName('Car')!;
    final s = car.getComponent<ScriptComponent>()!.scriptInstance as EmberScriptBehavior;
    expect(EmberScripts.instance.problems, isEmpty);
    expect(s.field('ok'), isTrue);
    expect(s.field('long') as double, closeTo(4.7, 0.1));
    expect(car.findChild('Body')!.getComponent<MeshRenderer3DComponent>()!.material.color, const Color(0xFFFF0000));
    engine.stop();
  });

  testWidgets('an imported car is drawn: seen from behind, its paint and red taillights show', (tester) async {
    preload(['sedan']);
    engine.loadScene(EmberScene()
      ..addEntity(EmberEntity(name: 'Car')
        ..addComponent(Transform3DComponent())
        ..addComponent(Model3DComponent(path: '$models/sedan.glb'))));
    const size = Size(200, 150);
    final recorder = ui.PictureRecorder();
    // Behind the car (+Z), a little above, looking forward (-Z)
    Renderer3D.renderScene(
      canvas: Canvas(recorder),
      size: size,
      engine: engine,
      cameraPosition: Vector3(0, 0.8, 6),
      cameraRotation: Quaternion.identity(),
      showGrid: false,
      showSelection: false,
    );
    final bytes = (await tester.runAsync(() async {
      final image = await recorder.endRecording().toImage(200, 150);
      return image.toByteData(format: ui.ImageByteFormat.rawRgba);
    }))!;
    var red = 0, drawn = 0;
    for (var i = 0; i < 200 * 150; i++) {
      final r = bytes.getUint8(i * 4), g = bytes.getUint8(i * 4 + 1), b = bytes.getUint8(i * 4 + 2), a = bytes.getUint8(i * 4 + 3);
      if (a > 0) drawn++;
      if (r > 180 && g < 110 && b < 110) red++;
    }
    expect(drawn, greaterThan(2000), reason: 'the car covers part of the view');
    expect(red, greaterThan(20), reason: 'the taillight bar faces the camera');
    expect(Renderer3D.stats.triangles, greaterThan(40));
  });
}
