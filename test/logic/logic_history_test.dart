import 'package:flutter_test/flutter_test.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/logic/logic_history.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final h = LogicHistory.instance;
  setUp(h.clear);

  test('undo and redo walk the recorded states', () {
    h.record('A.rows', '1');
    h.record('A.rows', '2');
    h.record('A.rows', '3');
    expect(h.canUndo('A.rows'), isTrue);
    expect(h.undo('A.rows'), '2');
    expect(h.undo('A.rows'), '1');
    expect(h.undo('A.rows'), isNull);
    expect(h.canUndo('A.rows'), isFalse);
    expect(h.redo('A.rows'), '2');
    expect(h.redo('A.rows'), '3');
    expect(h.redo('A.rows'), isNull);
    expect(h.canRedo('A.rows'), isFalse);
  });

  test('recording the same state twice is ignored', () {
    h.record('A.rows', '1');
    h.record('A.rows', '1');
    expect(h.canUndo('A.rows'), isFalse);
  });

  test('a new edit after undo clears redo', () {
    h.record('A.rows', '1');
    h.record('A.rows', '2');
    h.undo('A.rows');
    h.record('A.rows', '3');
    expect(h.canRedo('A.rows'), isFalse);
    expect(h.undo('A.rows'), '1');
  });

  test('limit drops the oldest states', () {
    h.limit = 100;
    for (var i = 0; i < 150; i++) {
      h.record('A.rows', '$i');
    }
    var undos = 0;
    while (h.undo('A.rows') != null) {
      undos++;
    }
    expect(undos, 99);
  });

  test('each file has its own history', () {
    h.record('A.rows', 'a1');
    h.record('A.rows', 'a2');
    h.record('B.rows', 'b1');
    expect(h.canUndo('B.rows'), isFalse);
    expect(h.undo('A.rows'), 'a1');
  });

  test('history survives Play and Stop', () {
    h.record('A.rows', '1');
    h.record('A.rows', '2');
    final engine = EmberEngine.instance;
    engine.loadScene(EmberScene());
    engine.play();
    engine.stop();
    expect(h.undo('A.rows'), '1');
  });
}
