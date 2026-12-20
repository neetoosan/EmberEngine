import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

EmberEngine get engine => EmberEngine.instance;
EmberScripts get scripts => EmberScripts.instance;

const valuesJson =
    '[{"name":"score","type":"number","initial":0,"lifetime":"resetOnRestart"},'
    '{"name":"lives","type":"number","initial":3,"lifetime":"keepForRun"}]';

EmberScene sceneNamed(String name) => EmberScene(name: name)
  ..addEntity(EmberEntity(name: 'Thing')..addComponent(Transform2DComponent(position: Vector2.zero())));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    scripts.loadAll({});
  });
  tearDown(engine.stop);

  test('values are set when Play starts', () {
    scripts.loadAll({GameValues.fileName: valuesJson});
    scripts.beginPlay();
    expect(scripts.gameData['score'], 0);
    expect(scripts.gameData['lives'], 3);
  });

  test('restart resets only resetOnRestart values', () {
    scripts.loadAll({GameValues.fileName: valuesJson});
    scripts.beginPlay();
    scripts.gameData['score'] = 7;
    scripts.gameData['lives'] = 1;
    scripts.onRestart();
    expect(scripts.gameData['score'], 0);
    expect(scripts.gameData['lives'], 1);
  });

  test('engine.restartScene applies onRestart once the restart happens', () {
    scripts.loadAll({GameValues.fileName: valuesJson});
    engine.loadScene(sceneNamed('Level 1'));
    engine.step();
    scripts.gameData['score'] = 5;
    scripts.gameData['lives'] = 2;
    engine.restartScene();
    expect(scripts.gameData['score'], 5, reason: 'applied after the frame, not at once');
    engine.step();
    expect(scripts.gameData['score'], 0);
    expect(scripts.gameData['lives'], 2);
  });

  test('level change keeps all values', () {
    scripts.loadAll({GameValues.fileName: valuesJson});
    engine.loadScene(sceneNamed('Level 1'));
    engine.step();
    scripts.gameData['score'] = 5;
    engine.switchScene(sceneNamed('Level 2'));
    engine.step();
    expect(engine.activeScene.name, 'Level 2');
    expect(scripts.gameData['score'], 5);
  });

  test('missing or damaged game.values means no values, no throw', () {
    GameValues.instance.load('not json');
    expect(GameValues.instance.all, isEmpty);
    GameValues.instance.load(null);
    expect(GameValues.instance.all, isEmpty);
    scripts.loadAll({GameValues.fileName: '[{"name":5}]'});
    expect(GameValues.instance.all, isEmpty);
  });

  test('round trip', () {
    const v = GameValue(name: 'state', type: GameValueType.text, initial: 'ready', lifetime: GameValueLifetime.keepForRun);
    expect(GameValue.fromJson(v.toJson()).toJson(), v.toJson());
    GameValues.instance.set([v]);
    GameValues.instance.load(GameValues.instance.toJsonText());
    expect(GameValues.instance.all.single.toJson(), v.toJson());
  });
}
