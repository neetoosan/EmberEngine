import 'dart:ui' show Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/input.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/logic/game_values_dialog.dart';
import 'package:ember_engine/logic/block_catalog.dart';
import 'package:ember_engine/logic/block_labels.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/physics/character_controller2d.dart';
import 'package:ember_engine/subsystems/two_d/camera2d.dart';
import 'package:ember_engine/subsystems/two_d/flame_components.dart';
import 'package:ember_engine/templates/quest_game.dart';
import 'package:ember_engine/templates/quest_scripts.dart';

EmberEngine get engine => EmberEngine.instance;
EmberScripts get scripts => EmberScripts.instance;
final cat = BlockCatalog.instance;

const nearest = {'kind': 'nearest', 'tag': 'player'};
const named = {'kind': 'name', 'name': 'Hero'};
const pointer = {'kind': 'pointer'};

/// The code each target kind turns into.
const targetCode = {'nearest': 'findNearest("player")', 'name': 'find("Hero")', 'pointer': 'Input.mouse'};

/// A logic with one row: [event] → [then] (if [when]), every block with a fixed id.
RowsDoc doc(String event, {List<BlockUse> when = const [], List<BlockUse> then = const [], Map<String, Object?> eventArgs = const {}}) {
  final d = RowsDoc();
  d.rows.add(EventRow(id: 'r1', event: BlockUse(id: 'e1', blockId: event, args: {...eventArgs}), conditions: [...when], actions: [...then]));
  return d;
}

BlockUse b(String id, String blockId, [Map<String, Object?> args = const {}]) => BlockUse(id: id, blockId: blockId, args: {...args});

GeneratedScript gen(RowsDoc d) => generateRows(d, logicName: 'E', gameValues: const []);

/// The lines of the first callback's body, without the row comment.
List<String> bodyOf(GeneratedScript g) {
  final lines = g.source.split('\n');
  final start = lines.indexWhere((l) => l.startsWith('void '));
  return [
    for (final l in lines.skip(start + 1).takeWhile((l) => l != '}'))
      if (!l.trim().startsWith('// Row')) l,
  ];
}

void frames(int n) {
  for (var i = 0; i < n; i++) {
    engine.step();
  }
}

void play(String file, String source, List<EmberEntity> entities) {
  expect(scripts.update(file, source), isNull, reason: source);
  final scene = EmberScene();
  for (final e in entities) {
    scene.addEntity(e);
  }
  engine.loadScene(scene);
  engine.step();
}

/// A free 20×20 box centred on ([x], [y]), with a script.
EmberEntity box(String name, double x, double y, {String? script, Set<String> tags = const {}}) => EmberEntity(name: name, tags: {...tags})
  ..addComponent(Transform2DComponent(position: Vector2(x, y), size: Vector2(20, 20), anchor: EmberAnchor.center))
  ..addComponent(FlameHitbox2DComponent(size: Vector2(20, 20), isSolid: false, debugDraw: false))
  ..addComponent(FlameSpriteComponent())
  ..addComponent(ScriptComponent(scriptName: script ?? ''));

Vector2 centreOf(EmberEntity e) => e.getComponent<Transform2DComponent>()!.position.clone();

Object? field(EmberEntity e, String name) => (e.getComponent<ScriptComponent>()!.scriptInstance as EmberScriptBehavior).field(name);

/// A logic with one Always row doing [then], playing on [mover] with [others] around it.
void runLogic(List<BlockUse> then, EmberEntity mover, List<EmberEntity> others, {List<BlockUse> when = const [], List<LogicValue> values = const []}) {
  final d = doc('event.frame', when: when, then: then)..values.addAll(values);
  final g = gen(d);
  expect(g.problems, isEmpty);
  play('M.rows.ember', g.source, [mover, ...others]);
}

/// A 28×32 walker standing (bottom centre) at ([x], [y]), on a Platformer Controller.
EmberEntity walker(double x, double y, {String script = 'M.rows.ember', double speed = 80}) => EmberEntity(name: 'Walker', tags: {'enemy'})
  ..addComponent(Transform2DComponent(position: Vector2(x, y), size: Vector2(28, 32), anchor: EmberAnchor.bottomCenter))
  ..addComponent(FlameSpriteComponent())
  ..addComponent(CharacterController2DComponent(moveSpeed: speed, gravity: 1500, groundY: 1e6))
  ..addComponent(ScriptComponent(scriptName: script));

const spikes = 8;

/// A 20×12 tile map (32 px tiles) with a floor on row 10 from column 2 to 14
/// (x 64–480, top at y 320) and the [extra] tiles.
EmberEntity level({List<(int, int, int)> extra = const []}) {
  final map = FlameTileMapComponent(columns: 20, rows: 12, tileSize: 32, tileKinds: {spikes: TileKind.hazard});
  for (var c = 2; c <= 14; c++) {
    map.setTile(c, 10, 1);
  }
  for (final (c, r, id) in extra) {
    map.setTile(c, r, id);
  }
  return EmberEntity(name: 'Level')
    ..addComponent(Transform2DComponent(size: Vector2.zero()))
    ..addComponent(map);
}

/// The old PatrolWalker test for turning at a ledge or a hazard ahead.
bool oldTurn(CharacterController2DComponent cc, Transform2DComponent t, int direction) {
  if (cc.hitWall) return true;
  if (!cc.isGrounded) return false;
  final left = t.worldPosition.x - t.anchorOffset.x;
  final width = t.size.x * t.scale.x;
  final frontX = direction > 0 ? left + width + 2 : left - 2;
  final feetY = t.worldPosition.y - t.anchorOffset.y + t.size.y * t.scale.y;
  return !cc.hasGroundAt(frontX, feetY + 4) || cc.hasHazardAt(frontX, feetY - 8);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    scripts.loadAll({});
    GameValues.instance.set([]);
    Input.reset();
  });

  tearDown(() {
    Input.reset();
    engine.stop();
  });

  group('code', () {
    test('1. exact code for chase, flee, walk toward, face toward, near, above and bounce, for each target kind; every script compiles', () {
      for (final MapEntry(key: kind, value: t) in targetCode.entries) {
        final target = {'nearest': nearest, 'name': named, 'pointer': pointer}[kind];
        void expectCode(RowsDoc d, List<String> body) {
          final g = gen(d);
          expect(g.problems, isEmpty, reason: '$kind ${g.problems}');
          expect(bodyOf(g), containsAllInOrder(body), reason: '$kind\n${g.source}');
          expect(EmberScripts.check('e.ember', g.source), isNull, reason: '$kind\n${g.source}');
        }

        expectCode(doc('event.frame', then: [b('b7', 'act.chase', {'target': target, 'speed': 80})]), [
          '  var _t_b7 = $t;',
          '  if (_t_b7 != null) self.moveToward(_t_b7, 80 * dt);',
        ]);
        expectCode(doc('event.frame', then: [b('b7', 'act.flee', {'target': target, 'speed': 80})]), [
          '  var _t_b7 = $t;',
          '  if (_t_b7 != null) {',
          '    var _away_b7 = self.directionTo(_t_b7) * -1;',
          '    self.x += _away_b7.x * 80 * dt;',
          '    self.y += _away_b7.y * 80 * dt;',
          '  }',
        ]);
        expectCode(doc('event.frame', then: [b('b7', 'act.walkToward', {'target': target})]), [
          '  var _t_b7 = $t;',
          '  if (_t_b7 != null && abs(_t_b7.x - self.x) > 4) _ctlRun = sign(_t_b7.x - self.x);',
        ]);
        expectCode(doc('event.frame', then: [b('b7', 'act.faceToward', {'target': target, 'art': 'right'})]), [
          '  var _t_b7 = $t;',
          '  if (_t_b7 != null && self.has("sprite")) self.sprite.flipX = _t_b7.x < self.x;',
        ]);
        expectCode(doc('event.frame', then: [b('b7', 'act.faceToward', {'target': target, 'art': 'left'})]), [
          '  if (_t_b7 != null && self.has("sprite")) self.sprite.flipX = _t_b7.x > self.x;',
        ]);
        expectCode(doc('event.frame', when: [b('c1', 'cond.near', {'target': target, 'distance': 150})], then: [b('b2', 'act.restart')]), [
          kind == 'pointer' ? '  if (self.distanceTo(Input.mouse) <= 150) {' : '  if (($t?.distanceTo(self) ?? 99999) <= 150) {',
        ]);
      }
      final touch = {'who': {'kind': 'tag', 'value': 'player'}};
      final g = generateRows(
          doc('event.touched', eventArgs: touch, when: [b('c1', 'cond.above')], then: [b('b7', 'act.bounce', {'who': 'other'}), b('b8', 'act.bounce', {'who': 'self'})]),
          logicName: 'E',
          gameValues: const []);
      expect(g.problems, isEmpty);
      expect(bodyOf(g), containsAllInOrder([
        '  if (other.hasTag("player")) {',
        '    if (other.isAbove(self)) {',
        '      if (other.has("controller")) other.controller.bounce();',
        '      if (self.has("controller")) self.controller.bounce();',
      ]));
      expect(EmberScripts.check('e.ember', g.source), isNull, reason: g.source);
    });

    test('1. patrol: the input, its state and the turn after the move', () {
      final g = gen(doc('event.frame', then: [b('b7', 'act.patrol')]));
      expect(g.problems, isEmpty);
      expect(g.source, '''
// Generated by Ember from E. Edit it in the Logic tab.

var _ctlRun = 0;
var _ctlJumpHeld = false;
var _ctlJumpPressed = false;
var _patrolDir = -1;
var _patrolOn = false;

void onUpdate(dt) {
  // Row 1: Always
  _ctlRun = _patrolDir;
  _patrolOn = true;

  // Platformer Controller: moves every frame so gravity keeps working
  self.controller.move(_ctlRun, _ctlJumpHeld, _ctlJumpPressed);
  if (_patrolOn && self.controller.blockedAhead(_patrolDir)) _patrolDir = -_patrolDir;
  _patrolOn = false;
  var _ctlJumped = self.controller.jumped;
  _ctlRun = 0;
  _ctlJumpHeld = false;
  _ctlJumpPressed = false;
}
''');
      expect(EmberScripts.check('e.ember', g.source), isNull);
      // Walk toward alone also drives the controller, with no patrol lines.
      final w = gen(doc('event.frame', then: [b('b7', 'act.walkToward', {'target': nearest})])).source;
      expect(w, contains('self.controller.move(_ctlRun, _ctlJumpHeld, _ctlJumpPressed);'));
      expect(w, isNot(contains('_patrol')));
    });

    test('2. only "Run and jump" makes the same code as before; adding patrol adds only its own lines', () {
      RowsDoc hero({bool patrol = false}) => doc('event.frame', then: [b('b1', 'act.platformControls', {'jump': 'Space'}), if (patrol) b('b2', 'act.patrol')]);
      final before = gen(hero()).source;
      expect(before, '''
// Generated by Ember from E. Edit it in the Logic tab.

var _ctlRun = 0;
var _ctlJumpHeld = false;
var _ctlJumpPressed = false;

void onUpdate(dt) {
  // Row 1: Always
  _ctlRun = Input.axis("horizontal");
  _ctlJumpHeld = Input.action("jump");
  _ctlJumpPressed = Input.actionPressed("jump");

  // Platformer Controller: moves every frame so gravity keeps working
  self.controller.move(_ctlRun, _ctlJumpHeld, _ctlJumpPressed);
  var _ctlJumped = self.controller.jumped;
  _ctlRun = 0;
  _ctlJumpHeld = false;
  _ctlJumpPressed = false;
}
''');
      final after = gen(hero(patrol: true)).source.split('\n');
      final added = [...after];
      for (final l in before.split('\n')) {
        added.remove(l);
      }
      expect(added, [
        'var _patrolDir = -1;',
        'var _patrolOn = false;',
        '  _ctlRun = _patrolDir;',
        '  _patrolOn = true;',
        '  if (_patrolOn && self.controller.blockedAhead(_patrolDir)) _patrolDir = -_patrolDir;',
        '  _patrolOn = false;',
      ]);
      expect(rowsGeneratedNames, containsAll(['_patrolDir', '_patrolOn']));
      expect(isReservedValueName('_patrolDir'), isTrue);
    });

    test('3. patrol with top-down controls is the one-kind problem; patrol or walk toward outside an Always row is a problem', () {
      final mixed = RowsDoc();
      mixed.rows.add(EventRow(id: 'r1', event: b('e1', 'event.frame'), actions: [b('b1', 'act.topDownControls')]));
      mixed.rows.add(EventRow(id: 'r2', event: b('e2', 'event.frame'), actions: [b('b2', 'act.patrol')]));
      var g = gen(mixed);
      expect(g.problems.map((p) => (p.elementId, p.message)), [('b2', "This logic already has 'Walk with the arrow keys'. A logic uses one kind of controls.")]);
      expect(g.source, isNot(contains('_patrol')));
      expect(EmberScripts.check('e.ember', g.source), isNull);

      final first = RowsDoc();
      first.rows.add(EventRow(id: 'r1', event: b('e1', 'event.frame'), actions: [b('b1', 'act.patrol')]));
      first.rows.add(EventRow(id: 'r2', event: b('e2', 'event.frame'), actions: [b('b2', 'act.topDownControls')]));
      g = gen(first);
      expect(g.problems.map((p) => (p.elementId, p.message)), [('b2', "This logic already has 'Walk back and forth'. A logic uses one kind of controls.")]);
      expect(EmberScripts.check('e.ember', g.source), isNull);

      for (final id in ['act.patrol', 'act.walkToward']) {
        g = gen(doc('event.key', eventArgs: {'key': 'Space'}, then: [b('b1', id)]));
        expect(g.problems.map((p) => (p.elementId, p.message)), [('b1', 'Put this in an Always row.')], reason: id);
        expect(g.source, isNot(contains('_ctl')), reason: id);
        expect(EmberScripts.check('e.ember', g.source), isNull);
      }
      // Chase and flee need dt: only rows that run every frame.
      g = gen(doc('event.start', then: [b('b1', 'act.chase')]));
      expect(g.problems.single.message, 'Put this in an Always row, or a key or click row.');
    });

    test('4. "The thing it touched is above this" outside a touch row is a problem', () {
      final g = gen(doc('event.frame', when: [b('c1', 'cond.above')], then: [b('b1', 'act.restart')]));
      expect(g.problems.map((p) => (p.elementId, p.message)), [('c1', '"The thing it touched" only works in rows that start with "When it touches".')]);
      expect(g.source, contains('if (false) {'));
      expect(EmberScripts.check('e.ember', g.source), isNull);
      expect(cat.byId('cond.above')!.needsOther, isTrue);
      // Bouncing the thing it touched also needs a touch row; bouncing this does not.
      expect(gen(doc('event.frame', then: [b('b1', 'act.bounce')])).problems.single.message, contains('When it touches'));
      expect(gen(doc('event.frame', then: [b('b1', 'act.bounce', {'who': 'self'})])).problems, isEmpty);
    });

    test('5. a target with no tag or no name: "Pick what to follow."', () {
      for (final target in [
        {'kind': 'nearest', 'tag': ''},
        {'kind': 'name', 'name': ' '},
        {'kind': 'nearest'},
        {'kind': 'unknown'},
        'player',
      ]) {
        for (final id in ['act.chase', 'act.faceToward']) {
          final g = gen(doc('event.frame', then: [b('b1', id, {'target': target})]));
          expect(g.problems.map((p) => (p.elementId, p.message)), [('b1', 'Pick what to follow.')], reason: '$id $target');
          expect(EmberScripts.check('e.ember', g.source), isNull);
        }
      }
    });

    test('6. "Face the way it\'s running": art faces left flips the comparison; right (the default) is the old line', () {
      const old = '  if (self.has("controller") && self.has("sprite") && self.controller.velocity.x.abs() > 1) self.sprite.flipX = self.controller.velocity.x < 0;';
      expect(bodyOf(gen(doc('event.frame', then: [b('b1', 'act.faceRun')]))), [old]);
      expect(bodyOf(gen(doc('event.frame', then: [b('b1', 'act.faceRun', {'art': 'right'})]))), [old]);
      expect(bodyOf(gen(doc('event.frame', then: [b('b1', 'act.faceRun', {'art': 'left'})]))),
          [old.replaceFirst('velocity.x < 0', 'velocity.x > 0')]);
      expect(blockSentence(cat.byId('act.faceRun')!, b('b1', 'act.faceRun', {'art': 'left'})), "Face the way it's running (art faces left)");
    });

    test('the blocks read in plain words', () {
      String s(String id, Map<String, Object?> args) => blockSentence(cat.byId(id)!, b('b1', id, args));
      expect(s('act.chase', {'target': nearest, 'speed': 80}), 'Move toward the nearest thing tagged player at 80 pixels a second');
      expect(s('act.flee', {'target': named, 'speed': 1}), 'Move away from the object named Hero at 1 pixel a second');
      expect(s('act.walkToward', {'target': pointer}), 'Walk toward the mouse or finger');
      expect(s('act.patrol', {}), 'Walk back and forth, turning at walls and edges');
      expect(s('cond.near', {'target': nearest, 'distance': 160}), 'the nearest thing tagged player is within 160 pixels');
      expect(s('act.faceToward', {'target': nearest, 'art': 'left'}), 'Face toward the nearest thing tagged player (art faces left)');
      expect(s('cond.above', {}), 'The thing it touched is above this');
      expect(s('act.bounce', {}), 'Bounce the thing it touched up');
      expect(s('act.bounce', {'who': 'self'}), 'Bounce this up');
      expect(trayLabel(cat.byId('act.chase')!), 'Move toward [who] at [speed] pixels a second');
      expect(trayLabel(cat.byId('cond.near')!), '[who] is within [distance] pixels');
    });

    test('search words find the new blocks', () {
      List<String> find(String q) => [for (final d in cat.friendly) if (trayMatches(d, q)) d.id];
      expect(find('follow'), containsAll(['act.chase', 'act.walkToward']));
      expect(find('enemy'), containsAll(['act.chase', 'act.flee', 'act.walkToward', 'act.patrol', 'cond.near', 'act.faceToward', 'cond.above', 'act.bounce']));
      expect(find('AI'), containsAll(['act.chase', 'act.flee', 'act.walkToward', 'act.patrol', 'cond.near']));
      expect(find('jump on'), containsAll(['cond.above', 'act.bounce']));
      expect(find('stomp'), containsAll(['cond.above', 'act.bounce']));
      expect(find('patrol'), contains('act.patrol'));
    });

    test('the new blocks: what they need', () {
      for (final id in ['act.chase', 'act.flee', 'act.walkToward', 'act.patrol', 'cond.near', 'act.faceToward', 'cond.above', 'act.bounce']) {
        expect(cat.byId(id)!.twoDOnly, isTrue, reason: id);
      }
      expect(cat.byId('act.chase')!.needsDt, isTrue);
      expect(cat.byId('act.flee')!.needsDt, isTrue);
      expect(cat.byId('act.walkToward')!.requires, ['CharacterController2DComponent']);
      expect(cat.byId('act.patrol')!.requires, ['CharacterController2DComponent']);
      expect(cat.byId('act.faceToward')!.requires, ['FlameSpriteComponent']);
      expect(cat.byId('act.bounce')!.requires, isEmpty);
      expect(cat.byId('act.chase')!.slot('target')!.type, SlotType.target);
      expect(cat.byId('act.chase')!.slot('target')!.defaultValue, nearest);
    });
  });

  group('how enemies move', () {
    tearDown(() => expect(scripts.problems.map((p) => '$p'), isEmpty, reason: 'scripts ran without errors'));

    test('7. chase: 100 px closer after 1 s at 100 pixels a second; stops on arrival without jitter; nothing tagged: no movement', () {
      final hunter = box('Hunter', 100, 100, script: 'M.rows.ember');
      final hero = box('Hero', 300, 100, tags: {'player'});
      runLogic([b('b1', 'act.chase', {'target': nearest, 'speed': 100})], hunter, [hero]);
      final start = centreOf(hunter);
      frames(60);
      expect(centreOf(hunter).x - start.x, closeTo(100, 1));
      expect(centreOf(hunter).y, 100);
      frames(90);
      expect(centreOf(hunter).x, closeTo(300, 1e-6), reason: 'arrived');
      for (var i = 0; i < 10; i++) {
        engine.step();
        expect(centreOf(hunter).x, closeTo(300, 1e-6), reason: 'stays put, no jitter');
      }
      engine.stop();
      final alone = box('Hunter', 100, 100, script: 'M.rows.ember');
      runLogic([b('b1', 'act.chase', {'target': nearest, 'speed': 100})], alone, [box('Rock', 300, 100)]);
      frames(30);
      expect(centreOf(alone), Vector2(100, 100), reason: 'nothing tagged player');
    });

    test('7. chase the object named Hero', () {
      final hunter = box('Hunter', 100, 100, script: 'M.rows.ember');
      runLogic([b('b1', 'act.chase', {'target': named, 'speed': 100})], hunter, [box('Hero', 100, 300)]);
      frames(29); // and the first frame
      expect(centreOf(hunter).y - 100, closeTo(50, 1));
    });

    test('8. flee: the distance grows by speed × time', () {
      final rabbit = box('Rabbit', 300, 100, script: 'M.rows.ember');
      final hero = box('Hero', 100, 100, tags: {'player'});
      runLogic([b('b1', 'act.flee', {'target': nearest, 'speed': 80})], rabbit, [hero]);
      final d0 = centreOf(rabbit).distanceTo(centreOf(hero));
      frames(60);
      expect(centreOf(rabbit).distanceTo(centreOf(hero)) - d0, closeTo(80, 1));
      expect(centreOf(rabbit).y, closeTo(100, 1e-6), reason: 'straight away');
    });

    test('9. the mouse or finger: follows the world point under a touch, with the camera scrolled', () {
      // The camera has scrolled to x 1000: a finger 100 px right of the middle of the screen is at world x 1100.
      final view = CameraView2D(viewport: const Rect.fromLTWH(0, 0, 320, 240), zoom: 1, center: Vector2(1000, 120));
      final world = view.screenToWorld(const Offset(260, 120));
      expect(world, Vector2(1100, 120));
      Input.instance.mouseWorldPosition = world;
      Input.onMouseDown(0);
      final hunter = box('Hunter', 1000, 120, script: 'M.rows.ember');
      runLogic([b('b1', 'act.chase', {'target': pointer, 'speed': 100})], hunter, []);
      frames(29);
      Input.onMouseUp(0);
      expect(centreOf(hunter).x, closeTo(1050, 1), reason: 'half a second at 100 pixels a second');
      frames(60);
      expect(centreOf(hunter).x, closeTo(1100, 1e-6), reason: 'arrived under the finger');
    });

    test('10. walk toward: runs toward it on the controller; not within 4 px; gravity works when the row does not run', () {
      final w = walker(100, 300);
      final hero = box('Hero', 300, 290, tags: {'player'});
      runLogic([b('b1', 'act.walkToward', {'target': nearest})], w, [hero]);
      frames(30);
      final cc = w.getComponent<CharacterController2DComponent>()!;
      expect(cc.velocity.x, closeTo(80, 2), reason: 'right, at the controller speed');
      hero.getComponent<Transform2DComponent>()!.position = Vector2(-200, 290);
      frames(30);
      expect(cc.velocity.x, closeTo(-80, 2), reason: 'turned to the left');
      hero.getComponent<Transform2DComponent>()!.position = Vector2(centreOf(w).x + 3, 290);
      frames(30);
      expect(cc.velocity.x.abs(), lessThan(1), reason: 'close enough: it stops');

      engine.stop();
      final faller = walker(100, 100);
      runLogic([b('b1', 'act.walkToward', {'target': nearest})], faller, [box('Hero', 600, 100, tags: {'player'})],
          when: [b('c1', 'cond.near', {'target': nearest, 'distance': 50})]);
      frames(20);
      expect(centreOf(faller).y, greaterThan(110), reason: 'falls');
      expect(centreOf(faller).x, 100, reason: 'too far: it does not walk');
    });

    group('11. walk back and forth', () {
      (double, double, double) patrol(EmberEntity map, double startX, {double startY = 320, int seconds = 10}) {
        final w = walker(startX, startY);
        runLogic([b('b1', 'act.patrol')], w, [map]);
        var minX = startX, maxX = startX;
        for (var i = 0; i < 60 * seconds; i++) {
          engine.step();
          final x = centreOf(w).x;
          minX = x < minX ? x : minX;
          maxX = x > maxX ? x : maxX;
        }
        return (minX, maxX, centreOf(w).y);
      }

      test('starts to the left, turns at a wall and at a ledge, stays on the floor', () {
        final w = walker(272, 320);
        runLogic([b('b1', 'act.patrol')], w, [level(extra: [(12, 9, 1)])]);
        frames(10);
        expect(centreOf(w).x, lessThan(272), reason: 'starts walking left');
        engine.stop();
        final (minX, maxX, y) = patrol(level(extra: [(12, 9, 1)]), 272);
        expect(minX, greaterThanOrEqualTo(64), reason: 'turned at the left ledge (floor starts at x 64)');
        expect(minX, lessThan(100), reason: 'walked to the ledge');
        expect(maxX, lessThanOrEqualTo(12 * 32 - 14 + 0.5), reason: 'turned at the wall');
        expect(maxX, greaterThan(12 * 32 - 14 - 2), reason: 'walked to the wall');
        expect(y, 320, reason: 'still on the floor');
      });

      test('turns in front of a hazard tile', () {
        final (minX, _, y) = patrol(level(extra: [(5, 9, spikes)]), 272);
        expect(minX, greaterThan(6 * 32), reason: 'never walked into the spikes at x 160–192');
        expect(y, 320);
      });

      test('does not turn in mid-air', () {
        final w = walker(272, 100);
        runLogic([b('b1', 'act.patrol')], w, [level()]);
        var x = centreOf(w).x;
        while (!w.getComponent<CharacterController2DComponent>()!.isGrounded) {
          engine.step();
          expect(centreOf(w).x, lessThanOrEqualTo(x), reason: 'keeps going left while falling');
          x = centreOf(w).x;
        }
        expect(field(w, '_patrolDir'), -1);
      });
    });

    test('12. blockedAhead decides as PatrolWalker did, on the Quest levels', () {
      for (final build in [buildQuestLevel1, buildQuestLevel2]) {
        engine.stop();
        scripts.loadAll({...questScripts});
        engine.loadScene(build());
        engine.step();
        var checks = 0, turns = 0;
        for (var i = 0; i < 60 * 8; i++) {
          engine.step();
          for (final e in engine.activeScene.allEntities.where((e) => e.name.startsWith('Slime_'))) {
            final cc = e.getComponent<CharacterController2DComponent>()!, t = e.getComponent<Transform2DComponent>()!;
            for (final dir in [-1, 1]) {
              final old = oldTurn(cc, t, dir);
              expect(cc.blockedAhead(dir), old, reason: '${e.name} at ${t.position} facing $dir');
              checks++;
              if (old) turns++;
            }
          }
        }
        expect(checks, greaterThan(1000));
        expect(turns, greaterThan(0), reason: 'some slimes reached a wall, a ledge or spikes');
      }
    });

    test('13. isAbove: landing from above is true; from the side and exactly level are false', () {
      const probe = 'var above = false;\nvoid onUpdate(dt) {\n  above = find("Hero").isAbove(find("Slime"));\n}\n';
      final slime = box('Slime', 200, 200); // its box: y 190–210
      final hero = box('Hero', 200, 175, script: 'P.ember'); // middle 175: above the top at 190
      play('P.ember', probe, [slime, hero]);
      expect(field(hero, 'above'), isTrue);
      hero.getComponent<Transform2DComponent>()!.position = Vector2(185, 200); // beside it
      engine.step();
      expect(field(hero, 'above'), isFalse);
      hero.getComponent<Transform2DComponent>()!.position = Vector2(200, 190); // its middle level with the top
      engine.step();
      expect(field(hero, 'above'), isFalse);
      hero.getComponent<Transform2DComponent>()!.position = Vector2(200, 189.9);
      engine.step();
      expect(field(hero, 'above'), isTrue);
    });

    test('14. near: within the distance, not beyond it, and not when nothing has the tag', () {
      const value = LogicValue(name: 'near', type: GameValueType.flag, initial: false);
      bool nearWith(List<EmberEntity> others) {
        engine.stop();
        final me = box('Me', 100, 100, script: 'M.rows.ember');
        final d = doc('event.frame', when: [b('c1', 'cond.near', {'target': nearest, 'distance': 150})], then: [
          b('b1', 'act.set', {'target': {'logic': 'near'}, 'value': true}),
        ])..values.add(value);
        d.rows.single.otherwise.add(b('b2', 'act.set', {'target': {'logic': 'near'}, 'value': false}));
        play('M.rows.ember', gen(d).source, [me, ...others]);
        return field(me, 'near') as bool;
      }

      expect(nearWith([box('Hero', 200, 100, tags: {'player'})]), isTrue, reason: '100 px');
      expect(nearWith([box('Hero', 300, 100, tags: {'player'})]), isFalse, reason: '200 px');
      expect(nearWith([box('Rock', 110, 100)]), isFalse, reason: 'nothing tagged player');
      expect(nearWith([box('Hero', 250, 100, tags: {'player'})]), isTrue, reason: 'exactly 150 px');
    });

    test('bounce: throws the thing it touched up as high as it jumps; something without a controller is left alone', () {
      final pad = box('Pad', 200, 300, script: 'M.rows.ember');
      final hero = walker(200, 305, script: '')..tags.add('player');
      hero.addComponent(FlameHitbox2DComponent(size: Vector2(28, 32), isSolid: false, debugDraw: false));
      final rock = box('Rock', 210, 300, tags: {'player'}); // no controller
      final d = doc('event.touched', eventArgs: {'who': {'kind': 'tag', 'value': 'player'}}, then: [b('b1', 'act.bounce')]);
      play('M.rows.ember', gen(d).source, [pad, hero, rock]);
      final cc = hero.getComponent<CharacterController2DComponent>()!;
      expect(cc.velocity.y, -cc.jumpVelocity);
      expect(cc.isGrounded, isFalse);
    });
  });
}

