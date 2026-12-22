import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/input.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/doctor.dart';
import 'package:ember_engine/editor/hub/template_manifest.dart';
import 'package:ember_engine/editor/project_session.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/combat/combat.dart';
import 'package:ember_engine/subsystems/physics/character_controller2d.dart';
import 'package:ember_engine/subsystems/two_d/flame_components.dart';
import 'package:ember_engine/subsystems/two_d/sprite_animator.dart';
import 'package:ember_engine/subsystems/ui/ui_text.dart';
import 'package:ember_engine/templates/platformer_blocks.dart';
import 'package:ember_engine/templates/platformer_starter.dart';
import 'package:ember_engine/templates/quest_game.dart' show Quest;

EmberEngine get engine => EmberEngine.instance;

EmberEntity get hero => engine.activeScene.findByName('Hero')!;
Vector2 get heroAt => hero.getComponent<Transform2DComponent>()!.position.clone();
String text(String entity) => engine.activeScene.findByName(entity)!.getComponent<UITextComponent>()!.text;

void play(Map<String, String> scripts, EmberScene scene) {
  engine.stop();
  Input.reset();
  EmberScripts.instance.loadAll(scripts);
  engine.loadScene(scene);
  engine.step();
}

void frames(int n) {
  for (var i = 0; i < n; i++) {
    engine.step();
  }
}

/// 1 s holding Right, then Space held while it rises: where it ends up and how high it got.
(double x, double peakY) runAndJump() {
  frames(10); // settle on the ground
  Input.onKeyDown(LogicalKeyboardKey.arrowRight);
  frames(60);
  Input.onKeyUp(LogicalKeyboardKey.arrowRight);
  Input.onKeyDown(LogicalKeyboardKey.space);
  var peak = heroAt.y;
  for (var i = 0; i < 40; i++) {
    engine.step();
    if (heroAt.y < peak) peak = heroAt.y;
  }
  Input.onKeyUp(LogicalKeyboardKey.space);
  return (heroAt.x, peak);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    registerAllSubsystems();
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    final files = platformerBlocksFiles();
    GameValues.instance.load(files[GameValues.fileName]);
    play(files, buildPlatformerBlocksScene());
  });

  tearDown(() {
    expect(EmberScripts.instance.problems.map((p) => '$p'), isEmpty, reason: 'scripts ran without errors');
    Input.reset();
    engine.stop();
  });

  group('22. the template', () {
    test('built only with rows: no problems, no custom code, scripts current and compiling', () {
      final files = platformerBlocksFiles();
      final logics = files.keys.where(LogicFiles.isLogicFile).toList();
      expect(logics, unorderedEquals(['Hero.rows', 'Coin.rows', 'HUD.rows', 'Spikes.rows', 'Slime.rows', 'Guard Slime.rows']));
      final values = GameValues.parse(files[GameValues.fileName]);
      expect(values.map((v) => (v.name, v.type, v.initial, v.lifetime)), [
        ('coins', GameValueType.number, 0, GameValueLifetime.resetOnRestart),
        ('state', GameValueType.text, 'playing', GameValueLifetime.resetOnRestart),
        ('hearts', GameValueType.number, 3, GameValueLifetime.resetOnRestart),
      ]);
      expect(values[1].states, ['playing', 'won']);
      for (final f in logics) {
        final doc = (RowsDoc.parse(files[f]!) as RowsLoaded).doc;
        expect(doc.rows.expand((r) => r.blocks).where((b) => b.blockId == 'act.code'), isEmpty, reason: f);
        final clean = generateRows(doc, logicName: LogicFiles.displayName(f), gameValues: values);
        expect(clean.problems, isEmpty, reason: '$f: ${clean.problems}');
        expect(files[LogicFiles.scriptOf(f)], clean.source, reason: '$f script is current');
        expect(EmberScripts.check(LogicFiles.scriptOf(f), clean.source), isNull, reason: f);
      }
      expect(files.keys.where((k) => k.endsWith('.ember') && !LogicFiles.isLogicScript(k)), isEmpty, reason: 'no hand-written scripts');
      expect(files['HUD.rows.ember'],
          contains(r'"Coins ${formatNumber(Game.data["coins"], 0)} / ${formatNumber(total, 0)}   Hearts ${formatNumber(Game.data["hearts"], 0)}"'));
      expect(files['Hero.rows.ember'], contains('self.controller.move(_ctlRun, _ctlJumpHeld, _ctlJumpPressed);'));
      expect(files['Hero.rows.ember'], contains('Input.action("up")'), reason: 'Space, W or Up jump');
      expect(files['Hero.rows.ember'], contains('if (Game.data["state"] == "playing") {'), reason: 'controls only while playing');
      expect(files['HUD.rows.ember'], contains('Game.data["state"] = "won";'));
    });

    test('every object runs a .rows.ember logic; the project passes the Doctor', () async {
      final t = TemplateCatalog.getByType(ProjectTemplateType.platformerBlocks);
      expect(t.title, 'Platformer Blocks');
      final project = t.createProject(name: 'Blocks');
      expect(project.scripts.keys, containsAll(platformerBlocksFiles().keys));
      final users = <String>[];
      for (final e in project.activeScene.allEntities) {
        for (final c in e.components.whereType<ScriptComponent>()) {
          expect(LogicFiles.isLogicScript(c.scriptName), isTrue, reason: '${e.name} uses ${c.scriptName}');
          expect(project.scripts.keys, contains(c.scriptName));
          users.add(c.scriptName);
        }
      }
      expect(users.toSet(), {'Hero.rows.ember', 'Coin.rows.ember', 'HUD.rows.ember', 'Spikes.rows.ember', 'Slime.rows.ember', 'Guard Slime.rows.ember'});
      expect(project.assets, contains('${Quest.art}/slime.png'));
      expect(project.activeScene.findByName('Hero')!.getComponent<ScriptComponent>()!.vars['fallLimit'], anyOf(isNull, 600));
      final doctor = await ProjectDoctor.run(
        DoctorInput.fromContent(ProjectSession.contentOf(project)),
        checkExports: false,
        assetExists: (path) async => true,
      );
      final logic = doctor.where((i) => i.category == 'Logic').toList();
      expect(logic.map((i) => i.title), containsAll(['Logic controls', 'Logic health']));
      for (final i in logic) {
        expect(i.status, HealthStatus.passed, reason: '${i.title}: ${i.details}');
      }
    });

    test('phones get a joystick and a Jump button that presses the jump action', () {
      final t = ProjectTemplate.touchLayoutFor(ProjectTemplateType.platformerBlocks);
      expect(t.stick, isTrue);
      expect(t.buttons.map((b) => (b.label, b.key, b.icon)), [('Jump', 'action:jump', 'jump')]);
      expect(TemplateCatalog.getByType(ProjectTemplateType.platformerBlocks).createProject(name: 'B').game.touchLayout.buttons.single.key, 'action:jump');
    });
  });

  group('23. plays like the starter', () {
    test('1 s Right then a jump: same distance and height', () {
      final (bx, bPeak) = runAndJump();
      GameValues.instance.set([]);
      play(platformerStarterScripts, buildPlatformerStarter());
      final (sx, sPeak) = runAndJump();
      expect(bx, greaterThan(150), reason: 'it ran');
      expect(bPeak, lessThan(9 * Quest.tile + Quest.tile - 60), reason: 'it jumped');
      expect(bx, closeTo(sx, 2));
      expect(bPeak, closeTo(sPeak, 2));
    });

    test('the pit restarts the level', () {
      final before = engine.activeScene;
      hero.getComponent<Transform2DComponent>()!.position = Vector2(20 * Quest.tile + Quest.tile / 2, 6 * Quest.tile);
      hero.getComponent<CharacterController2DComponent>()!.velocity.setZero();
      frames(120);
      expect(identical(engine.activeScene, before), isFalse, reason: 'the level restarted');
      expect(heroAt.x, lessThan(5 * Quest.tile), reason: 'back at the start');
    });

    test('24. collecting every coin switches the state to won and shows the message; controls stop, gravity stays', () {
      frames(5);
      final coins = engine.activeScene.allEntities.where((e) => e.tags.contains('coin')).toList();
      expect(coins, hasLength(12));
      expect(text('HUD'), 'Coins 0 / 12   Hearts 3');
      for (final c in coins) {
        c.getComponent<Transform2DComponent>()!.position = heroAt - Vector2(0, 6);
        frames(3);
      }
      expect(EmberScripts.instance.gameData['coins'], 12);
      expect(text('HUD'), 'Coins 12 / 12   Hearts 3');
      expect(engine.activeScene.findByName('WinPanel')!.enabled, isTrue);
      expect(EmberScripts.instance.gameData['state'], 'won');

      frames(30); // stand still
      final at = heroAt;
      Input.onKeyDown(LogicalKeyboardKey.arrowRight);
      frames(30);
      Input.onKeyUp(LogicalKeyboardKey.arrowRight);
      expect(heroAt.x, closeTo(at.x, 0.5), reason: 'the controls stopped');
      hero.getComponent<Transform2DComponent>()!.position = at - Vector2(0, 60);
      frames(60);
      expect(heroAt.y, closeTo(at.y, 1), reason: 'gravity still pulls it down');
    });
  });

  group('18. spikes and hearts', () {
    List<EmberEntity> spikes() => engine.activeScene.allEntities.where((e) => e.name.startsWith('Spikes')).toList();
    HealthComponent heroHealth() => hero.getComponent<HealthComponent>()!;

    /// Puts the hero on the first spikes for a few frames, then back at the start.
    void step0nSpikes() {
      final at = spikes().first.getComponent<Transform2DComponent>()!.position.clone();
      hero.getComponent<Transform2DComponent>()!.position = at;
      hero.getComponent<CharacterController2DComponent>()!.velocity.setZero();
      frames(3);
      hero.getComponent<Transform2DComponent>()!.position = Vector2(2 * Quest.tile + Quest.tile / 2, 10 * Quest.tile);
      hero.getComponent<CharacterController2DComponent>()!.velocity.setZero();
      frames(3);
    }

    test('the hero has player Health, kept when it runs out; two spikes sit on the floor, away from the start', () {
      final h = heroHealth();
      expect((h.maxHealth, h.team, h.destroyOnDeath, h.invulnerableTime, h.showBar), (3, 'player', false, 1.0, true));
      expect(spikes(), hasLength(2));
      for (final s in spikes()) {
        expect(s.getComponent<ScriptComponent>()!.scriptName, 'Spikes.rows.ember');
        expect(s.getComponent<Transform2DComponent>()!.position.x, greaterThan(10 * Quest.tile), reason: 'not on the first run');
        expect(s.getComponent<Transform2DComponent>()!.position.y, 10 * Quest.tile, reason: 'on the floor');
      }
      final spikesDoc = (RowsDoc.parse(platformerBlocksFiles()['Spikes.rows']!) as RowsLoaded).doc;
      final row = spikesDoc.rows.single;
      expect(row.event.args['who'], {'kind': 'tag', 'value': 'player'});
      expect(row.actions.single.blockId, 'act.damage');
      expect(row.actions.single.args, {'who': 'other', 'amount': 1});
    });

    test('spikes take the hearts 3 -> 2 and the HUD shows it', () {
      frames(5);
      expect(text('HUD'), 'Coins 0 / 12   Hearts 3');
      step0nSpikes();
      expect(heroHealth().health, 2);
      expect(EmberScripts.instance.gameData['hearts'], 2);
      expect(text('HUD'), 'Coins 0 / 12   Hearts 2');
    });

    test('three hits restart the level with the hearts back to 3', () {
      final before = engine.activeScene;
      for (var i = 0; i < 3; i++) {
        step0nSpikes();
        frames(65); // past the second of invulnerability
      }
      expect(identical(engine.activeScene, before), isFalse, reason: 'the level restarted');
      frames(3);
      expect(heroHealth().health, 3);
      expect(EmberScripts.instance.gameData['hearts'], 3);
      expect(text('HUD'), 'Coins 0 / 12   Hearts 3');
    });
  });

  group('iteration 7: two slimes', () {
    EmberEntity? slime(String name) => engine.activeScene.findByName(name);
    Transform2DComponent t(EmberEntity e) => e.getComponent<Transform2DComponent>()!;
    HealthComponent heroHealth() => hero.getComponent<HealthComponent>()!;

    /// Puts the hero at [at] (bottom centre), standing still.
    void putHero(Vector2 at) {
      t(hero).position = at;
      hero.getComponent<CharacterController2DComponent>()!.velocity.setZero();
    }

    test('18. no problems; the slimes have a Platformer Controller, Health and the enemy tag, and use the Quest slime art', () {
      for (final name in ['Slime', 'Guard Slime']) {
        final e = slime(name)!;
        expect(e.tags, contains('enemy'), reason: name);
        final cc = e.getComponent<CharacterController2DComponent>()!;
        expect((cc.moveSpeed, cc.gravity, cc.groundY), (50, 1500, 1e6), reason: name);
        final h = e.getComponent<HealthComponent>()!;
        expect((h.maxHealth, h.team, h.hitFlash, h.destroyOnDeath), (1, 'monster', 'white', true), reason: name);
        final sprite = e.getComponent<FlameSpriteComponent>()!;
        expect((sprite.assetPath, sprite.columns), ('${Quest.art}/slime.png', 3), reason: name);
        expect(e.getComponent<SpriteAnimatorComponent>()!.clips.map((c) => c.name), ['walk', 'squashed'], reason: name);
        final box = e.getComponent<FlameHitbox2DComponent>()!;
        expect((box.size, box.offset, box.isSolid), (Vector2(26, 18), Vector2(3, 13), false), reason: name);
        expect(e.getComponent<ScriptComponent>()!.scriptName, '$name.rows.ember');
      }
      final placed = buildPlatformerBlocksScene();
      expect(t(placed.findByName('Slime')!).position, Vector2(17 * Quest.tile + Quest.tile / 2, 10 * Quest.tile));
      expect(t(placed.findByName('Guard Slime')!).position, Vector2(40 * Quest.tile + Quest.tile / 2, 10 * Quest.tile));
      final files = platformerBlocksFiles();
      final rows = (RowsDoc.parse(files['Slime.rows']!) as RowsLoaded).doc.rows;
      expect(rows.first.actions.map((a) => a.blockId), ['act.patrol', 'act.faceRun']);
      expect(rows.first.actions.last.args, {'art': 'left'});
      expect(rows.last.conditions.single.blockId, 'cond.above');
      expect(rows.last.actions.map((a) => a.blockId), ['act.defeat', 'act.bounce', 'act.sound']);
      expect(rows.last.otherwise.map((a) => a.blockId), ['act.damage', 'act.bounce']);
      final guard = (RowsDoc.parse(files['Guard Slime.rows']!) as RowsLoaded).doc.rows;
      expect(guard.first.conditions.single.args, {'target': {'kind': 'nearest', 'tag': 'player'}, 'distance': 160});
      expect(guard.first.actions.map((a) => a.blockId), ['act.walkToward', 'act.faceRun']);
    });

    test('19. Slime walks between the stone wall and the pit ledge, turning at both, within 10 s', () {
      final s = slime('Slime')!;
      final start = t(s).position.x;
      var minX = start, maxX = start, turns = 0, lastDx = 0.0;
      for (var i = 0; i < 600; i++) {
        final x = t(s).position.x;
        engine.step();
        final dx = t(s).position.x - x;
        if (dx.abs() > 0.01) {
          if (lastDx != 0 && dx.sign != lastDx.sign) turns++;
          lastDx = dx;
        }
        minX = t(s).position.x < minX ? t(s).position.x : minX;
        maxX = t(s).position.x > maxX ? t(s).position.x : maxX;
      }
      expect(minX, closeTo(16 * Quest.tile + 16, 1.5), reason: 'turned at the stone wall (columns 14–15)');
      expect(maxX, lessThan(19 * Quest.tile - 14), reason: 'turned before the pit (column 19)');
      expect(maxX, greaterThan(19 * Quest.tile - 24), reason: 'walked to the ledge');
      expect(turns, greaterThanOrEqualTo(2));
      expect(t(s).position.y, 10 * Quest.tile, reason: 'still on the floor');
      expect(s.getComponent<FlameSpriteComponent>()!.flipX, lastDx > 0, reason: 'the art faces left: flipped when walking right');
    });

    test('20. landing on Slime from above defeats it and bounces the hero up', () {
      frames(5);
      final s = slime('Slime')!;
      putHero(t(s).position - Vector2(0, 40));
      var bounced = false;
      for (var i = 0; i < 30 && !bounced; i++) {
        engine.step();
        // Not holding jump, the controller cuts the bounce short (as in Ember Quest): it is up, briefly.
        bounced = hero.getComponent<CharacterController2DComponent>()!.velocity.y < -200;
      }
      expect(bounced, isTrue, reason: 'bounced up');
      frames(2);
      expect(engine.activeScene.allEntities.where((e) => e.name == 'Slime' && e.enabled), isEmpty, reason: 'defeated');
      expect(heroHealth().health, 3, reason: 'no heart lost');
    });

    test('20. walking into Slime from the side costs one heart and bounces the hero', () {
      frames(5);
      final s = slime('Slime')!;
      putHero(t(s).position - Vector2(20, 0));
      var bounced = false;
      for (var i = 0; i < 10 && !bounced; i++) {
        engine.step();
        // Not holding jump, the controller cuts the bounce short (as in Ember Quest): it is up, briefly.
        bounced = hero.getComponent<CharacterController2DComponent>()!.velocity.y < -200;
      }
      expect(bounced, isTrue);
      expect(heroHealth().health, 2);
      frames(2);
      expect(EmberScripts.instance.gameData['hearts'], 2);
      expect(slime('Slime'), isNotNull, reason: 'the slime is still there');
    });

    test('21. Guard Slime stays put until the hero is within 160 px, then walks toward the hero', () {
      final g = slime('Guard Slime')!;
      final home = t(g).position.clone();
      frames(120);
      expect(t(g).position.x, closeTo(home.x, 0.01), reason: 'the hero is far away');
      expect(t(g).position.y, home.y);
      putHero(home + Vector2(150, 0));
      frames(60);
      final moved = t(g).position.x - home.x;
      expect(moved, greaterThan(25), reason: 'walked right, toward the hero');
      expect(g.getComponent<FlameSpriteComponent>()!.flipX, isTrue, reason: 'the art faces left: flipped to face right');
      putHero(home + Vector2(-400, 0)); // out of reach again
      frames(60);
      final stopped = t(g).position.x;
      frames(30);
      expect(t(g).position.x, closeTo(stopped, 0.01), reason: 'too far: it stops');
    });
  });
}
