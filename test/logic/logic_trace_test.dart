import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/logic/logic_trace.dart';
import 'package:ember_engine/scripting/script_library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final trace = LogicTrace.instance;

  var clock = DateTime(2026);
  setUp(() {
    trace.reset();
    trace.enabled = true;
    clock = DateTime(2026);
    trace.now = () => clock;
  });
  tearDown(() {
    trace.enabled = false;
    trace.now = DateTime.now;
  });
  void elapse(Duration d) => clock = clock.add(d);

  test('ran lights an element, then it goes out after the glow', () {
    trace.ran('Coin.rows.ember', 'r1');
    expect(trace.isLit('Coin.rows.ember', 'r1'), isTrue);
    expect(trace.isLit('Coin.rows.ember', 'r2'), isFalse);
    expect(trace.isLit('Other.rows.ember', 'r1'), isFalse);
    elapse(trace.glow + const Duration(milliseconds: 1));
    expect(trace.isLit('Coin.rows.ember', 'r1'), isFalse);
  });

  test('an every-frame row pulses a few times a second, not 60', () {
    var lightings = 0;
    void listener() => lightings++;
    trace.addListener(listener);
    for (var i = 0; i < 60; i++) {
      trace.ran('A', 'r1');
      elapse(const Duration(microseconds: 16667));
    }
    trace.removeListener(listener);
    expect(lightings, inInclusiveRange(1, 3));
  });

  test('disabled: nothing lights and nobody is notified', () {
    trace.enabled = false;
    var notified = 0;
    void listener() => notified++;
    trace.addListener(listener);
    trace.ran('A', 'r1');
    trace.removeListener(listener);
    expect(notified, 0);
    expect(trace.isLit('A', 'r1'), isFalse);
  });

  test('logicRan in a script lights the element of that script file', () {
    final engine = EmberEngine.instance;
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    EmberScripts.instance.loadAll({'T.rows.ember': 'void onStart() { logicRan("r7"); }'});
    final e = EmberEntity(name: 'T')
      ..addComponent(Transform2DComponent(position: Vector2.zero()))
      ..addComponent(ScriptComponent(scriptName: 'T.rows.ember'));
    engine.loadScene(EmberScene()..addEntity(e));
    engine.step();
    expect(EmberScripts.instance.problems, isEmpty);
    expect(trace.isLit('T.rows.ember', 'r7'), isTrue);
    engine.stop();
  });
}
