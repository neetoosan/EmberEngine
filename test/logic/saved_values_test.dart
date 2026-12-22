import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/save_data.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/logic/block_catalog.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

EmberEngine get engine => EmberEngine.instance;
EmberScripts get scripts => EmberScripts.instance;
SaveData get save => SaveData.instance;

const best = GameValue(name: 'best', type: GameValueType.number, initial: 0, lifetime: GameValueLifetime.saved);
const score = GameValue(name: 'score', type: GameValueType.number, initial: 0);

BlockUse b(String id, String block, [Map<String, Object?>? args]) => BlockUse(id: id, blockId: block, args: args);
LogicValue number(String name, num initial) => LogicValue(name: name, type: GameValueType.number, initial: initial);

/// A scene with one object running [script].
EmberScene sceneWith(String script, {String name = 'Level 1'}) => EmberScene(name: name)
  ..addEntity(EmberEntity(name: 'Thing')
    ..addComponent(Transform2DComponent(position: Vector2.zero()))
    ..addComponent(ScriptComponent(scriptName: script)));

/// No disk in these tests unless one sets a temporary folder.
Future<Directory> noDisk() async => throw const FileSystemException('no disk in tests');

/// A fake clock for the once-a-second writes.
double now = 0;

void step([int frames = 1]) {
  for (var i = 0; i < frames; i++) {
    now += 1 / 60;
    engine.step();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    now = 0;
    GameValues.clock = () => now;
    SaveData.supportDirectory = noDisk;
    await save.open('saved values test');
    scripts.loadAll({});
  });
  tearDown(() {
    expect(scripts.problems.map((p) => '$p'), isEmpty, reason: 'scripts ran without errors');
    engine.stop();
    GameValues.clock = GameValues.defaultClock;
  });
  tearDownAll(() => SaveData.supportDirectory = SaveData.defaultSupportDirectory);

  group('1. the saved lifetime', () {
    test('round-trips as "saved"; an unknown lifetime is resetOnRestart', () {
      expect(best.toJson()['lifetime'], 'saved');
      expect(GameValue.fromJson(best.toJson()).lifetime, GameValueLifetime.saved);
      expect(GameValue.fromJson({'name': 'x', 'type': 'number', 'initial': 1, 'lifetime': 'forever'}).lifetime, GameValueLifetime.resetOnRestart);
      GameValues.instance.set([best]);
      GameValues.instance.load(GameValues.instance.toJsonText());
      expect(GameValues.instance.all.single.lifetime, GameValueLifetime.saved);
    });
  });

  group('2. Play start', () {
    test('a saved value loads from SaveData if present, otherwise starts at its initial', () {
      GameValues.instance.set([best, const GameValue(name: 'unlocked', type: GameValueType.number, initial: 1, lifetime: GameValueLifetime.saved)]);
      save.setInt('best', 12);
      scripts.beginPlay();
      expect(scripts.gameData['best'], 12);
      expect(scripts.gameData['unlocked'], 1);
    });

    test('a wrong type, or a state not in the list, uses initial', () {
      GameValues.instance.set([
        best,
        const GameValue(name: 'name', type: GameValueType.text, initial: 'Ann', lifetime: GameValueLifetime.saved),
        const GameValue(name: 'sound', type: GameValueType.flag, initial: true, lifetime: GameValueLifetime.saved),
        const GameValue(name: 'level', type: GameValueType.text, initial: 'one', states: ['one', 'two'], lifetime: GameValueLifetime.saved),
        const GameValue(name: 'mode', type: GameValueType.text, initial: 'easy', states: ['easy', 'hard'], lifetime: GameValueLifetime.saved),
      ]);
      save.setString('best', 'lots');
      save.setInt('name', 5);
      save.setString('sound', 'off');
      save.setString('level', 'nine');
      save.setString('mode', 'hard');
      scripts.beginPlay();
      expect(scripts.gameData['best'], 0);
      expect(scripts.gameData['name'], 'Ann');
      expect(scripts.gameData['sound'], true);
      expect(scripts.gameData['level'], 'one');
      expect(scripts.gameData['mode'], 'hard', reason: 'a saved state that is in the list');
    });

    test('a value that is not saved ignores SaveData', () {
      GameValues.instance.set([score]);
      save.setInt('score', 50);
      scripts.beginPlay();
      expect(scripts.gameData['score'], 0);
    });
  });

  test('3. restart leaves a saved value alone; a reset-on-restart value next to it resets', () {
    GameValues.instance.set([best, score]);
    scripts.beginPlay();
    scripts.gameData['best'] = 9;
    scripts.gameData['score'] = 9;
    scripts.onRestart();
    expect(scripts.gameData['best'], 9);
    expect(scripts.gameData['score'], 0);
  });

  group('4. writing back', () {
    test('a block, Custom code and hand-written Game.data all reach SaveData', () {
      const values = [
        GameValue(name: 'coins', type: GameValueType.number, initial: 0, lifetime: GameValueLifetime.saved),
        GameValue(name: 'gems', type: GameValueType.number, initial: 0, lifetime: GameValueLifetime.saved),
        GameValue(name: 'hand', type: GameValueType.text, initial: '', lifetime: GameValueLifetime.saved),
      ];
      final doc = RowsDoc()
        ..rows.add(EventRow(id: 'r1', event: b('b1', 'event.start'), actions: [
          b('b2', 'act.add', {'amount': 3, 'target': {'game': 'coins'}}),
          b('b3', 'act.code', {'code': 'Game.data["gems"] = 5;'}),
        ]));
      final g = generateRows(doc, logicName: 'Rows', gameValues: values);
      expect(g.problems, isEmpty);
      scripts.loadAll({
        GameValues.fileName: jsonEncode([for (final v in values) v.toJson()]),
        'Rows.rows.ember': g.source,
        'hand.ember': 'void onStart() { Game.data["hand"] = "written"; }',
      });
      engine.loadScene(EmberScene(name: 'S')
        ..addEntity(EmberEntity(name: 'A')..addComponent(ScriptComponent(scriptName: 'Rows.rows.ember')))
        ..addEntity(EmberEntity(name: 'B')..addComponent(ScriptComponent(scriptName: 'hand.ember'))));
      step(2);
      expect(save.has('coins'), isTrue);
      expect(save.getInt('coins'), 3);
      expect(save.getInt('gems'), 5);
      expect(save.getString('hand'), 'written');
    });

    test('a value changing every frame is written at most once a second', () {
      GameValues.instance.set([best]);
      scripts.loadAll({
        GameValues.fileName: GameValues.instance.toJsonText(),
        'count.ember': 'void onUpdate(dt) { Game.data["best"] += 1; }',
      });
      engine.loadScene(sceneWith('count.ember'));
      final before = save.writes;
      step(120);
      final writes = save.writes - before;
      expect(writes, greaterThanOrEqualTo(2));
      expect(writes, lessThanOrEqualTo(3), reason: '2 seconds of frames');
      expect(save.getInt('best'), lessThan(scripts.gameData['best'] as int), reason: 'the last few frames wait for the next write');
    });

    test('nothing is written while nothing changes', () {
      GameValues.instance.set([best]);
      scripts.loadAll({GameValues.fileName: GameValues.instance.toJsonText(), 'idle.ember': 'void onUpdate(dt) {}'});
      engine.loadScene(sceneWith('idle.ember'));
      final before = save.writes;
      step(180);
      expect(save.writes, before);
      expect(save.has('best'), isFalse);
    });

    void changeThen(void Function() act) {
      GameValues.instance.set([best]);
      scripts.loadAll({
        GameValues.fileName: GameValues.instance.toJsonText(),
        'count.ember': 'void onUpdate(dt) { Game.data["best"] += 1; }',
      });
      engine.sceneLibrary = () => {'Level 2': sceneWith('count.ember', name: 'Level 2').toJson()};
      engine.loadScene(sceneWith('count.ember'));
      step(10); // the first change is written at once; the rest wait a second
      expect(save.getInt('best'), lessThan(scripts.gameData['best'] as int));
      act();
    }

    test('restart flushes at once', () {
      changeThen(() {
        engine.restartScene();
        step();
        // The frame after the restart changes best again: the flush wrote it
        // as it was when the restart happened.
        expect(save.getInt('best'), greaterThanOrEqualTo((scripts.gameData['best'] as int) - 1));
      });
    });

    test('level load flushes at once', () {
      changeThen(() {
        expect(engine.loadLevel('Level 2'), isTrue);
        step();
        expect(engine.activeScene.name, 'Level 2');
        expect(save.getInt('best'), greaterThanOrEqualTo((scripts.gameData['best'] as int) - 1));
      });
    });

    test('Stop flushes at once', () {
      changeThen(() {
        final last = scripts.gameData['best'];
        engine.stop();
        expect(save.getInt('best'), last);
      });
    });

    test('a number that is not finite, or a value of the wrong type, is not written', () {
      GameValues.instance.set([best]);
      scripts.beginPlay();
      scripts.gameData['best'] = double.infinity;
      GameValues.instance.sync(scripts.gameData, now: true);
      expect(save.has('best'), isFalse);
      scripts.gameData['best'] = 'lots';
      GameValues.instance.sync(scripts.gameData, now: true);
      expect(save.has('best'), isFalse);
      scripts.gameData['best'] = 4;
      GameValues.instance.sync(scripts.gameData, now: true);
      expect(save.getInt('best'), 4);
    });
  });

  group('5. persistence', () {
    late Directory temp;
    String inSaves(String file) => '${temp.path}${Platform.pathSeparator}EmberSaves${Platform.pathSeparator}$file';

    setUp(() => temp = Directory.systemTemp.createTempSync('ember_saves_'));
    tearDown(() async {
      await save.flush();
      SaveData.supportDirectory = noDisk;
      SaveData.webOverride = null;
      await save.open('saved values test');
      temp.deleteSync(recursive: true);
    });

    test('desktop: set a value, reopen, and it is back', () async {
      SaveData.supportDirectory = () async => temp;
      await save.open('Persist');
      GameValues.instance.set([best]);
      scripts.beginPlay();
      scripts.gameData['best'] = 42;
      GameValues.instance.sync(scripts.gameData, now: true);
      await save.flush();
      final file = File('${temp.path}${Platform.pathSeparator}EmberSaves${Platform.pathSeparator}Persist.json');
      expect(jsonDecode(file.readAsStringSync()), {'best': 42});

      await save.open('Persist');
      scripts.beginPlay();
      expect(scripts.gameData['best'], 42);
    });

    test('a damaged save file is set aside as .bad; the game still opens and saves', () async {
      SaveData.supportDirectory = () async => temp;
      Directory(inSaves('')).createSync(recursive: true);
      File(inSaves('Broken.json')).writeAsStringSync('{"best": 4, oops');
      await save.open('Broken');
      expect(save.has('best'), isFalse);
      expect(File(inSaves('Broken.json.bad')).readAsStringSync(), '{"best": 4, oops');
      save.setInt('best', 9);
      await save.flush();
      expect(jsonDecode(File(inSaves('Broken.json')).readAsStringSync()), {'best': 9});
      await save.open('Broken');
      expect(save.getInt('best'), 9);
    });

    test('a write goes through a .tmp file and leaves none behind', () async {
      SaveData.supportDirectory = () async => temp;
      await save.open('Tidy');
      for (var i = 0; i < 5; i++) {
        save.setInt('n', i);
      }
      await save.flush();
      expect(jsonDecode(File(inSaves('Tidy.json')).readAsStringSync()), {'n': 4});
      expect(Directory(inSaves('')).listSync().map((f) => f.uri.pathSegments.last), ['Tidy.json']);
    });

    test('names the sanitizer would change get distinct files; plain names keep theirs', () async {
      expect(SaveData.fileNameFor('Persist'), 'Persist.json');
      final names = ['ゲーム', 'ゲーム (editor)', 'ゲーム2', 'Flap editor', SaveData.editorName('Flap'), 'Flap: editor', '', '???'];
      final files = {for (final n in names) SaveData.fileNameFor(n)};
      expect(files, hasLength(names.length));
      expect(SaveData.fileNameFor('ゲーム'), SaveData.fileNameFor('ゲーム'), reason: 'stable');
      expect(SaveData.fileNameFor('Flap editor'), 'Flap editor.json');

      SaveData.supportDirectory = () async => temp;
      await save.open('ゲーム');
      save.setInt('best', 1);
      await save.open(SaveData.editorName('ゲーム'));
      expect(save.has('best'), isFalse, reason: 'the editor save is apart');
      save.setInt('best', 2);
      await save.flush();
      await save.open('ゲーム');
      expect(save.getInt('best'), 1);
    });

    test('a save under the old file name is read, then written under the new one', () async {
      SaveData.supportDirectory = () async => temp;
      Directory(inSaves('')).createSync(recursive: true);
      // Before: "My Game!" was saved as "My Game.json".
      File(inSaves('My Game.json')).writeAsStringSync('{"best": 12}');
      await save.open('My Game!');
      expect(save.getInt('best'), 12);
      save.setInt('best', 13);
      await save.flush();
      expect(jsonDecode(File(inSaves(SaveData.fileNameFor('My Game!'))).readAsStringSync()), {'best': 13});
      await save.open('My Game!');
      expect(save.getInt('best'), 13, reason: 'the new file wins once it exists');
    });

    test('Play started while the save is still opening gets the saved values once it opens, and writes nothing before', () async {
      SaveData.supportDirectory = () async => temp;
      Directory(inSaves('')).createSync(recursive: true);
      File(inSaves('Slow.json')).writeAsStringSync('{"best": 5}');
      GameValues.instance.set([best]);
      final opening = save.open('Slow');
      scripts.beginPlay();
      expect(scripts.gameData['best'], 0, reason: 'not read yet');
      GameValues.instance.sync(scripts.gameData, now: true);
      await opening;
      await Future<void>.delayed(Duration.zero);
      expect(scripts.gameData['best'], 5);
      await save.flush();
      expect(jsonDecode(File(inSaves('Slow.json')).readAsStringSync()), {'best': 5}, reason: 'the starting 0 was never written');
    });

    test('web: a fake SharedPreferences holds the JSON under EmberSaves/<game>', () async {
      SaveData.webOverride = true;
      SharedPreferences.setMockInitialValues({});
      await save.open('Web Game');
      GameValues.instance.set([best]);
      scripts.beginPlay();
      scripts.gameData['best'] = 17;
      GameValues.instance.sync(scripts.gameData, now: true);
      await save.flush();
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString('EmberSaves/Web Game')!), {'best': 17});

      await save.open('Web Game');
      scripts.beginPlay();
      expect(scripts.gameData['best'], 17);
    });
  });

  test('6. an old saveValue("best", 7) makes a saved game value best start at 7', () {
    scripts.loadAll({'old.ember': 'void onStart() { saveValue("best", 7); }'});
    engine.loadScene(sceneWith('old.ember'));
    step();
    engine.stop();
    expect(save.getInt('best'), 7);

    GameValues.instance.set([best]);
    scripts.loadAll({GameValues.fileName: GameValues.instance.toJsonText(), 'idle.ember': 'void onUpdate(dt) {}'});
    engine.loadScene(sceneWith('idle.ember'));
    step();
    expect(scripts.gameData['best'], 7);
  });

  group('7. the editor', () {
    test('editor Play writes to "<project> (editor)", never the game\'s own save', () async {
      final temp = Directory.systemTemp.createTempSync('ember_saves_');
      addTearDown(() async {
        await save.flush();
        SaveData.supportDirectory = noDisk;
        await save.open('saved values test');
        temp.deleteSync(recursive: true);
      });
      expect(SaveData.editorName('Flap'), 'Flap (editor)');
      SaveData.supportDirectory = () async => temp;
      await save.open(SaveData.editorName('Flap'));
      expect(save.name, 'Flap (editor)');
      GameValues.instance.set([best]);
      scripts.beginPlay();
      scripts.gameData['best'] = 3;
      GameValues.instance.sync(scripts.gameData, now: true);
      await save.flush();
      final dir = '${temp.path}${Platform.pathSeparator}EmberSaves${Platform.pathSeparator}';
      expect(File('$dir${SaveData.fileNameFor('Flap (editor)')}').existsSync(), isTrue);
      expect(File('${dir}Flap.json').existsSync(), isFalse);
      expect(File('${dir}Flap editor.json').existsSync(), isFalse, reason: 'a game called "Flap editor" keeps its own save');
    });

    test('"Forget saved values" removes only the saved game-value keys', () {
      save.setInt('best', 9);
      save.setInt('score', 4);
      save.setInt('arena_best', 2);
      save.setString('name', 'Ann');
      const values = [best, score, GameValue(name: 'name', type: GameValueType.text, initial: '', lifetime: GameValueLifetime.saved)];
      expect(GameValues.forgetSaved(values), 2);
      expect(save.has('best'), isFalse);
      expect(save.has('name'), isFalse);
      expect(save.getInt('score'), 4, reason: 'not a saved value');
      expect(save.getInt('arena_best'), 2, reason: 'not a game value');
    });
  });

  group('8. Raise and Lower', () {
    test('exact code', () {
      final doc = RowsDoc()
        ..values.add(number('bestTime', 99))
        ..rows.add(EventRow(id: 'r1', event: b('b1', 'event.start'), actions: [
          b('b2', 'act.raiseTo', {'target': {'game': 'best'}, 'value': {'game': 'score'}}),
          b('b3', 'act.lowerTo', {'target': {'logic': 'bestTime'}, 'value': {'formula': 'Game.time'}}),
        ]));
      final g = generateRows(doc, logicName: 'T', gameValues: const [best, score]);
      expect(g.problems, isEmpty);
      expect(
          g.source,
          contains('  Game.data["best"] = max(Game.data["best"], Game.data["score"]);\n'
              '  bestTime = min(bestTime, Game.time);\n'));
      expect(BlockCatalog.instance.byId('act.raiseTo')!.label, "Raise {target} to {value} if it's higher");
      expect(BlockCatalog.instance.byId('act.lowerTo')!.label, "Lower {target} to {value} if it's lower");
      expect(numberTargetBlocks, containsAll(['act.raiseTo', 'act.lowerTo']));
    });

    test('at runtime: raising 5 to 3 stays 5; raising 5 to 9 gives 9; lowering 5 to 3 gives 3', () {
      final doc = RowsDoc()
        ..values.addAll([number('a', 5), number('c', 5), number('d', 5)])
        ..rows.add(EventRow(id: 'r1', event: b('b1', 'event.start'), actions: [
          b('b2', 'act.raiseTo', {'target': {'logic': 'a'}, 'value': 3}),
          b('b3', 'act.raiseTo', {'target': {'logic': 'c'}, 'value': 9}),
          b('b4', 'act.lowerTo', {'target': {'logic': 'd'}, 'value': 3}),
        ]));
      final g = generateRows(doc, logicName: 'T', gameValues: const []);
      expect(g.problems, isEmpty);
      scripts.loadAll({'T.rows.ember': g.source});
      final scene = sceneWith('T.rows.ember');
      engine.loadScene(scene);
      step();
      final s = scene.findByName('Thing')!.getComponent<ScriptComponent>()!.scriptInstance as EmberScriptBehavior;
      expect(s.field('a'), 5);
      expect(s.field('c'), 9);
      expect(s.field('d'), 3);
      expect(scripts.problems, isEmpty);
    });

    test('a text, state or flag target is a problem', () {
      const values = [
        GameValue(name: 'name', type: GameValueType.text, initial: 'abc'),
        GameValue(name: 'alive', type: GameValueType.flag, initial: true),
        GameValue(name: 'mode', type: GameValueType.text, initial: 'menu', states: ['menu', 'playing']),
      ];
      final doc = RowsDoc()
        ..rows.add(EventRow(id: 'r1', event: b('b1', 'event.start'), actions: [
          b('b2', 'act.raiseTo', {'target': {'game': 'name'}, 'value': 1}),
          b('b3', 'act.lowerTo', {'target': {'game': 'alive'}, 'value': 1}),
          b('b4', 'act.raiseTo', {'target': {'game': 'mode'}, 'value': 1}),
        ]));
      final g = generateRows(doc, logicName: 'T', gameValues: values);
      expect({for (final p in g.problems) p.elementId: p.message}, {
        'b2': 'Pick a number value.',
        'b3': 'Pick a number value.',
        'b4': 'Pick a number value.',
      });
    });

    test('tray: Raise and Lower sit next to Add and Take; the save blocks are relabelled at the end of Change values', () {
      final values = [for (final d in BlockCatalog.instance.friendly) if (d.category == 'Change values') d.id];
      expect(values.indexOf('act.raiseTo'), values.indexOf('act.subtract') + 1);
      expect(values.indexOf('act.lowerTo'), values.indexOf('act.raiseTo') + 1);
      expect(values.sublist(values.length - 2), ['act.save', 'val.saved']);
      expect(BlockCatalog.instance.byId('act.save')!.label, 'Remember {value} on this device as {key}');
      expect(BlockCatalog.instance.byId('val.saved')!.label, 'Remembered {key} (or {fallback})');
    });
  });
}
