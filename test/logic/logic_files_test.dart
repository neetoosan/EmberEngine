import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/hub/project_manifest.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';

EmberEngine get engine => EmberEngine.instance;
EmberScripts get scripts => EmberScripts.instance;

EmberEntity thing(String name) => EmberEntity(name: name)..addComponent(Transform2DComponent(position: Vector2.zero(), size: Vector2(10, 10)));

String scriptName(EmberEntity e) => e.getComponent<ScriptComponent>()!.scriptName;

/// Every frame → add [amount] to n (a logic value).
RowsDoc counter(num amount) {
  final d = RowsDoc()..values.add(const LogicValue(name: 'n', type: GameValueType.number, initial: 0));
  d.rows.add(EventRow(id: d.newId('r'), event: BlockUse(id: d.newId('b'), blockId: 'event.frame'), actions: [
    BlockUse(id: d.newId('b'), blockId: 'act.add', args: {'amount': amount, 'target': {'logic': 'n'}}),
  ]));
  return d;
}

Object? n(EmberEntity e) => (e.getComponent<ScriptComponent>()!.scriptInstance as EmberScriptBehavior).field('n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late EmberProject p;
  late EmberScene scene;

  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    scripts.loadAll({});
    GameValues.instance.set([]);
    scene = EmberScene(name: 'Main');
    p = EmberProject(id: 'p', name: 'P')..scenes['Main'] = scene;
  });
  tearDown(engine.stop);

  test('names are unique across scenes', () {
    expect(LogicFiles.create(p, 'Coin'), 'Coin.rows');
    expect(LogicFiles.create(p, 'Coin'), 'Coin 2.rows');
    expect(p.scripts.keys, containsAll(['Coin.rows', 'Coin.rows.ember', 'Coin 2.rows', 'Coin 2.rows.ember']));
  });

  test('isLogicScript / logicFileOf / scriptOf', () {
    expect(LogicFiles.isLogicScript('Coin.rows.ember'), isTrue);
    expect(LogicFiles.isLogicScript('coin.ember'), isFalse);
    expect(LogicFiles.logicFileOf('Coin.rows.ember'), 'Coin.rows');
    expect(LogicFiles.scriptOf('Coin.rows'), 'Coin.rows.ember');
  });

  test('save writes clean script to the project and traced one to the runtime', () {
    final file = LogicFiles.create(p, 'Coin');
    expect(LogicFiles.save(p, file, counter(1)), isEmpty);
    expect(p.scripts['Coin.rows.ember'], isNot(contains('logicRan')));
    expect(p.scripts['Coin.rows.ember'], contains('n += 1;'));
    expect(scripts.source('Coin.rows.ember'), contains('logicRan'));
    expect((RowsDoc.parse(p.scripts[file]!) as RowsLoaded).doc.rows, hasLength(1));
  });

  test('attach runs the logic on an object', () {
    final file = LogicFiles.create(p, 'Coin');
    LogicFiles.save(p, file, counter(1));
    final e = thing('Coin');
    LogicFiles.attach(e, file);
    expect(scriptName(e), 'Coin.rows.ember');
    engine.loadScene(scene..addEntity(e));
    engine.step();
    engine.step();
    expect(n(e), 2);
  });

  test('syncAll loads every logic into the runtime with tracing', () {
    final file = LogicFiles.create(p, 'Coin');
    LogicFiles.save(p, file, counter(3));
    scripts.loadAll(p.scripts);
    expect(scripts.source('Coin.rows.ember'), isNot(contains('logicRan')));
    LogicFiles.syncAll(p);
    expect(scripts.source('Coin.rows.ember'), contains('logicRan'));
  });

  test('syncAll repairs a stale clean script', () {
    final file = LogicFiles.create(p, 'Coin');
    LogicFiles.save(p, file, counter(3));
    final fresh = p.scripts['Coin.rows.ember'];
    p.scripts['Coin.rows.ember'] = 'void onStart() {}';
    LogicFiles.syncAll(p);
    expect(p.scripts['Coin.rows.ember'], fresh);
  });

  test('ensureGameObject creates once, then reuses', () {
    final a = LogicFiles.ensureGameObject(scene), b = LogicFiles.ensureGameObject(scene);
    expect(identical(a, b), isTrue);
    expect(a.tags, contains('game'));
    expect(a.name, 'Game');
    expect(scene.allEntities.where((e) => e.tags.contains('game')), hasLength(1));
  });

  test('Ctrl+D copies share the logic', () {
    final file = LogicFiles.create(p, 'Coin');
    final coin = thing('Coin');
    LogicFiles.attach(coin, file);
    final copy = coin.clone();
    expect(scriptName(copy), 'Coin.rows.ember');
  });

  test('make unique splits one copy off', () {
    final file = LogicFiles.create(p, 'Coin');
    LogicFiles.save(p, file, counter(1));
    final a = thing('Coin'), b = thing('Coin');
    LogicFiles.attach(a, file);
    final cb = LogicFiles.attach(b, file)..vars['n'] = 5;
    final fresh = LogicFiles.makeUnique(p, b, cb);
    expect(fresh, 'Coin 2.rows');
    expect(scriptName(a), 'Coin.rows.ember');
    expect(scriptName(b), 'Coin 2.rows.ember');
    expect(cb.vars['n'], 5, reason: 'Inspector values are kept');
    expect(p.scripts['Coin 2.rows'], p.scripts['Coin.rows']);
  });

  test('convert to code repoints objects in every scene and keeps a backup', () async {
    final dir = await Directory.systemTemp.createTemp('ember_logic_');
    addTearDown(() => dir.delete(recursive: true));
    p.path = dir.path;
    final file = LogicFiles.create(p, 'Coin');
    LogicFiles.save(p, file, counter(1));
    final a = thing('Coin'), b = thing('Coin');
    LogicFiles.attach(a, file).vars['n'] = 9;
    LogicFiles.attach(b, file);
    final other = EmberScene(name: 'Level 2')..addEntity(b);
    p.scenes['Level 2'] = other;
    scene.addEntity(a);
    final rowsJson = p.scripts[file];

    final code = LogicFiles.convertToCode(p, file);
    expect(code, 'Coin.ember');
    expect(p.scripts.containsKey('Coin.rows'), isFalse);
    expect(p.scripts.containsKey('Coin.rows.ember'), isFalse);
    expect(p.scripts['Coin.ember'], contains('n += 1;'));
    expect(p.scripts['Coin.ember'], isNot(contains('logicRan')));
    expect(scriptName(a), 'Coin.ember');
    expect(scriptName(b), 'Coin.ember');
    expect(a.getComponent<ScriptComponent>()!.vars['n'], 9);
    final backups = Directory('${dir.path}/.recovery').listSync().whereType<File>().where((f) => f.path.contains('Coin.rows.')).toList();
    expect(backups, hasLength(1));
    expect(backups.single.readAsStringSync(), rowsJson);
  });

  test('bad custom code keeps the rest of the logic running and reports the block', () {
    final file = LogicFiles.create(p, 'Coin');
    LogicFiles.save(p, file, counter(1));
    final e = thing('Coin');
    LogicFiles.attach(e, file);
    engine.loadScene(scene..addEntity(e));
    engine.step();
    final doc = counter(1);
    doc.rows.single.actions.add(BlockUse(id: doc.newId('b'), blockId: 'act.code', args: {'code': 'n += ;'}));
    final problems = LogicFiles.save(p, file, doc);
    expect(problems.single.elementId, 'b4');
    expect(scripts.compileError('Coin.rows.ember'), isNull);
    final before = n(e) as num;
    engine.step();
    expect(n(e), before + 1);
  });

  test('edits while playing hot-reload and survive stop', () {
    final file = LogicFiles.create(p, 'Coin');
    LogicFiles.save(p, file, counter(1));
    final e = thing('Coin');
    LogicFiles.attach(e, file);
    engine.loadScene(scene..addEntity(e));
    engine.step();
    final before = n(e) as num;
    LogicFiles.save(p, file, counter(10));
    engine.step();
    expect(n(e), before + 10);
    engine.stop();
    expect(p.scripts['Coin.rows.ember'], contains('n += 10;'));
  });

  test('syncAll keeps going past a logic that cannot be generated', () {
    p.scripts['Bad.rows'] = '{"format":"ember-rows","version":1,"style":"rows","nextId":5,"values":[],"rows":[{"id":"r1",'
        '"event":{"id":"b1","block":"event.start","args":{}},"conditions":[],"anyOf":false,"otherwise":[],"enabled":true,"comment":"",'
        '"actions":[{"id":"b2","block":"act.setPos","args":{"x":{"block":{"block":"val.selfX"}},"y":0}}]}]}';
    final good = LogicFiles.create(p, 'Good');
    p.scripts.remove(LogicFiles.scriptOf(good));
    LogicFiles.syncAll(p);
    expect(p.scripts[LogicFiles.scriptOf(good)], isNotNull);
  });

  test('a text with values round-trips through the file', () {
    GameValues.instance.set([const GameValue(name: 'score', type: GameValueType.number, initial: 0)]);
    final d = RowsDoc()..values.add(const LogicValue(name: 'best', type: GameValueType.number, initial: 0));
    d.rows.add(EventRow(id: d.newId('r'), event: BlockUse(id: d.newId('b'), blockId: 'event.start'), actions: [
      BlockUse(id: d.newId('b'), blockId: 'act.text', args: {
        'entityName': 'Msg',
        'text': {
          'parts': [
            {'text': 'GAME OVER\n\nScore {x} [y] \$z '},
            {'game': 'score'},
            {'text': '    Best '},
            {'logic': 'best', 'digits': 1},
          ],
        },
      }),
    ]));
    final text = d.toJsonText();
    final back = (RowsDoc.parse(text) as RowsLoaded).doc;
    expect(back.toJsonText(), text);
    expect(back.rows.single.actions.single.args['text'], d.rows.single.actions.single.args['text']);
    final before = generateRows(d, logicName: 'M'), after = generateRows(back, logicName: 'M');
    expect(after.problems, isEmpty);
    expect(after.source, before.source);
    expect(after.source, contains(r'${best.toStringAsFixed(1)}'));
  });
}
