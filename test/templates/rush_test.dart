import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/gamepad.dart';
import 'package:ember_engine/core/input.dart';
import 'package:ember_engine/core/save_data.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform3d.dart';
import 'package:ember_engine/editor/hub/template_manifest.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/three_d/components3d.dart';
import 'package:ember_engine/subsystems/three_d/gltf.dart';
import 'package:ember_engine/subsystems/three_d/model3d.dart';
import 'package:ember_engine/subsystems/ui/ui_text.dart';
import 'package:ember_engine/templates/rush_game.dart';
import 'package:ember_engine/templates/rush_scripts.dart';

EmberEngine get engine => EmberEngine.instance;
EmberEntity find(String name) => engine.activeScene.findByName(name)!;
EmberScriptBehavior scriptOf(EmberEntity e) => e.getComponent<ScriptComponent>()!.scriptInstance as EmberScriptBehavior;
EmberScriptBehavior get race => scriptOf(find('Race'));
EmberScriptBehavior get car => scriptOf(find('Player'));
Transform3DComponent t(EmberEntity e) => e.getComponent<Transform3DComponent>()!;
Vector3 pos(EmberEntity e) => t(e).position;
String text(String name) => find(name).getComponent<UITextComponent>()!.text;
List<EmberEntity> tagged(String tag) => [for (final e in engine.activeScene.allEntities) if (e.enabled && e.tags.contains(tag)) e];

void steps(int n) {
  for (var i = 0; i < n; i++) {
    engine.step();
  }
}

void preloadModels() {
  for (final m in Rush.modelNames) {
    ModelLibrary.instance.put(Rush.model(m), GltfModel.parse(File(Rush.model(m)).readAsBytesSync()));
  }
}

/// Loads [scene], waits out the countdown; [crashes] false lets the car drive through traffic.
void start({String scene = Rush.drive, bool crashes = true, bool countdown = true}) {
  engine.stop();
  final project = TemplateCatalog.getByType(ProjectTemplateType.rush).createProject(name: 'Rush Test');
  EmberScripts.instance.loadAll(project.scripts);
  final levels = {for (final e in project.scenes.entries) e.key: e.value.toJson()};
  engine.sceneLibrary = () => levels;
  engine.loadScene(project.scenes[scene]!);
  engine.step();
  if (scene != Rush.drive) return;
  race.setField('crashes', crashes);
  if (countdown) {
    steps(60 * 3 + 5);
    expect(race.field('state'), 'race');
  }
}

/// Clears the road of traffic (parks every car).
void clearTraffic() {
  for (final c in List<Object?>.from(race.field('active') as List)) {
    final e = c as EmberEntity;
    scriptOf(e).callFunction('park', [pos(find('Player')).z + 900]);
    (race.field('parked') as List).add(e);
  }
  (race.field('active') as List).clear();
}

/// Puts a traffic car in [lane] (0-3) [ahead] metres in front of the player.
EmberEntity placeCar(int lane, double ahead) {
  final parked = race.field('parked') as List;
  final e = parked.removeLast() as EmberEntity;
  final lanes = [-5.25, -1.75, 1.75, 5.25];
  final size = e.getComponent<Model3DComponent>()!.size;
  scriptOf(e).callFunction('place', [lane, lanes[lane], pos(find('Player')).z - ahead, 0.0, size.x / 2, size.z / 2]);
  (race.field('active') as List).add(e);
  return e;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    registerAllSubsystems();
    preloadModels();
    await SaveData.instance.open('rush test');
    for (final k in ['rush_best', 'rush_far', 'rush_paint']) {
      SaveData.instance.remove(k);
    }
    GamepadInput.instance.clear();
    engine.stop();
    engine.setMode(EngineMode.threeD);
  });
  tearDown(() {
    Input.reset();
    engine.timeScale = 1;
    engine.stop();
  });

  test('the template: garage and drive scenes, scripts that compile, every model and sound on disk', () {
    final project = TemplateCatalog.getByType(ProjectTemplateType.rush).createProject(name: 'Rush');
    expect(project.scenes.keys, containsAll([Rush.garage, Rush.drive]));
    expect(project.defaultSceneName, Rush.garage);
    EmberScripts.instance.loadAll(project.scripts);
    for (final file in rushScripts.keys) {
      expect(EmberScripts.instance.compileError(file), isNull, reason: file);
    }
    for (final asset in Rush.assetFiles) {
      expect(File(asset).existsSync(), isTrue, reason: asset);
    }
    expect(project.game.touchLayout.summary, 'Joystick + Boost, Brake');
  });

  test('3, 2, 1, GO: the car speeds up on its own and the distance counts up', () {
    start(countdown: false);
    expect(race.field('state'), 'countdown');
    expect(text('Banner'), '3');
    steps(70);
    expect(text('Banner'), '2');
    steps(60 * 2 + 10);
    expect(race.field('state'), 'race');
    race.setField('crashes', false);
    steps(60 * 3);
    expect(car.field('speed') as num, greaterThan(20));
    expect(race.field('distance') as num, greaterThan(40));
    expect(text('DistanceText'), endsWith(' km'));
    expect(int.parse(text('SpeedText')), greaterThan(70), reason: 'km/h');
    expect(EmberScripts.instance.problems, isEmpty);
  });

  test('steering moves the car across the lanes, but not off the road', () {
    start(crashes: false);
    final x0 = pos(find('Player')).x;
    Input.onKeyDown(LogicalKeyboardKey.keyD);
    steps(20);
    expect(pos(find('Player')).x, greaterThan(x0 + 1));
    expect(t(find('Player')).euler.y, lessThan(-3), reason: 'the nose turns right');
    steps(120);
    Input.onKeyUp(LogicalKeyboardKey.keyD);
    expect(pos(find('Player')).x, closeTo(6, 1e-6), reason: 'held at the edge of the road');
    Input.onKeyDown(LogicalKeyboardKey.arrowLeft);
    steps(180);
    Input.onKeyUp(LogicalKeyboardKey.arrowLeft);
    expect(pos(find('Player')).x, closeTo(-6, 1e-6));
  });

  test('the street never ends: pieces behind the car move ahead of it', () {
    start(crashes: false);
    steps(60 * 40); // over a kilometre
    final z = pos(find('Player')).z;
    expect(race.field('distance') as num, greaterThan(1000));
    for (final road in tagged('road')) {
      expect(pos(road).z, inInclusiveRange(z - 330, z + 60), reason: 'every road piece is near the car');
    }
    // Road pieces join up: 8 pieces, 40 m apart
    final zs = [for (final r in tagged('road')) pos(r).z]..sort();
    for (var i = 1; i < zs.length; i++) {
      expect(zs[i] - zs[i - 1], closeTo(40, 1e-6));
    }
    for (final b in tagged('building')) {
      expect(pos(b).z, lessThan(z + 60), reason: 'no building left far behind');
      expect(pos(b).x.abs(), greaterThan(11), reason: 'buildings stand beside the street');
    }
    expect(tagged('traffic').where((c) => pos(c).z < z && pos(c).z > z - 260), isNotEmpty, reason: 'traffic ahead');
    expect(EmberScripts.instance.problems, isEmpty);
  });

  test('hitting a car wrecks yours: it spins to a stop and the results show', () {
    start();
    clearTraffic();
    final lane = [-5.25, -1.75, 1.75, 5.25].indexWhere((x) => (x - pos(find('Player')).x).abs() < 0.1);
    placeCar(lane, 25);
    steps(120);
    expect(race.field('state'), isIn(['crashed', 'over']));
    expect(text('Banner'), 'WRECKED');
    steps(150);
    expect(race.field('state'), 'over');
    expect(find('RetryButton').enabled, isTrue);
    expect(text('ResultsTitle'), 'NEW BEST!', reason: 'the first drive is always the best');
    expect(SaveData.instance.getInt('rush_best'), greaterThan(0));
  });

  test('a near miss scores, fills nitro and builds a combo', () {
    start();
    clearTraffic();
    final px = pos(find('Player')).x; // lane 2 (x 1.75)
    final other = placeCar(px > 0 ? 3 : 1, 30); // the next lane over
    // Drive close to that lane's side, then pass the car
    t(find('Player')).position = Vector3(px > 0 ? 3.2 : 0.3, 0, pos(find('Player')).z);
    final nitro = race.field('nitro') as num;
    for (var i = 0; i < 200 && !(scriptOf(other).field('passed') as bool); i++) {
      engine.step();
    }
    expect(race.field('state'), 'race', reason: 'no touch');
    expect(race.field('nearMisses'), 1);
    expect(race.field('combo'), 1);
    expect(race.field('nitro') as num, greaterThan(nitro));
    expect(text('ComboText'), 'NEAR MISS');
  });

  test('boost uses nitro for speed; a crystal fills it up', () {
    start(crashes: false);
    steps(60);
    final cruise = race.field('cruise') as num;
    Input.onKeyDown(LogicalKeyboardKey.space);
    steps(60);
    expect(car.field('boosting'), isTrue);
    expect(car.field('speed') as num, greaterThan(cruise + 10));
    expect(race.field('nitro') as num, lessThan(50));
    expect(race.field('mult') as num, greaterThanOrEqualTo(2));
    Input.onKeyUp(LogicalKeyboardKey.space);
    steps(2);
    final before = race.field('nitro') as num;
    final crystal = tagged('boost').first;
    t(crystal).position = Vector3(pos(find('Player')).x, 0, pos(find('Player')).z - 15);
    steps(40);
    expect(race.field('nitro') as num, greaterThan(before + 30));
  });

  test('the garage: the camera circles the car; a paint colour is saved and used on the road', () {
    start(scene: Rush.garage);
    final camera = find('Camera');
    final a = pos(camera).clone();
    steps(60);
    expect(pos(camera).distanceTo(a), greaterThan(0.5), reason: 'orbiting');
    scriptOf(find('Garage')).callFunction('onUIAction', ['paint1']);
    expect(SaveData.instance.getString('rush_paint'), '#22D3EE');
    final body = find('Player').findChild('Body')!.getComponent<MeshRenderer3DComponent>()!;
    expect(body.material.color.toARGB32(), 0xFF22D3EE);
    start();
    final drive = find('Player').findChild('Body')!.getComponent<MeshRenderer3DComponent>()!;
    expect(drive.material.color.toARGB32(), 0xFF22D3EE);
    expect(EmberScripts.instance.problems, isEmpty);
  });

  test('P pauses everything', () {
    start(crashes: false);
    Input.onKeyDown(LogicalKeyboardKey.keyP);
    steps(1);
    Input.onKeyUp(LogicalKeyboardKey.keyP);
    final z = pos(find('Player')).z;
    steps(30);
    expect(pos(find('Player')).z, z);
    expect(find('PausedText').enabled, isTrue);
  });
}
