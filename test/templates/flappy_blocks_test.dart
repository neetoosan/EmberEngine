import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' as vm;
import 'package:ember_engine/core/engine_loop.dart';
import 'package:ember_engine/core/event_bus.dart';
import 'package:ember_engine/core/game_script.dart';
import 'package:ember_engine/core/input.dart';
import 'package:ember_engine/core/save_data.dart';
import 'package:ember_engine/core/scene.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/editor/doctor.dart';
import 'package:ember_engine/editor/hub/template_manifest.dart';
import 'package:ember_engine/editor/project_session.dart';
import 'package:ember_engine/logic/logic_files.dart';
import 'package:ember_engine/logic/rows_generator.dart';
import 'package:ember_engine/logic/rows_model.dart';
import 'package:ember_engine/scripting/api.dart';
import 'package:ember_engine/scripting/game_values.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/two_d/flame_components.dart';
import 'package:ember_engine/subsystems/two_d/sprite_animator.dart';
import 'package:ember_engine/subsystems/ui/ui_text.dart';
import 'package:ember_engine/templates/flappy_blocks.dart';
import 'package:ember_engine/templates/flappy_game.dart';

EmberEngine get engine => EmberEngine.instance;

EmberScriptBehavior scriptOf(String entity) =>
    engine.activeScene.findByName(entity)!.getComponent<ScriptComponent>()!.scriptInstance as EmberScriptBehavior;

/// A game value (Game.data).
Object? game(String name) => EmberScripts.instance.gameData[name];

double get birdY => engine.activeScene.findByName('Bird')!.getComponent<Transform2DComponent>()!.position.y;

String text(String entity) => engine.activeScene.findByName(entity)!.getComponent<UITextComponent>()!.text;

/// Spawned pipe pairs (copies keep the template's name; the template itself is disabled).
int get pipeCount => engine.activeScene.rootEntities.where((e) => e.name == 'Pipe Template' && e.enabled).length;

void spawnPipes(double gapCenter) =>
    spawnCopy(engine.activeScene.findByName('Pipe Template')!, vm.Vector2(328, gapCenter));

void run(double seconds, {bool Function()? flapWhen}) {
  for (var i = 0; i < (seconds * 60).round(); i++) {
    final flap = flapWhen?.call() ?? false;
    if (flap) Input.onKeyDown(LogicalKeyboardKey.space);
    engine.step();
    if (flap) Input.onKeyUp(LogicalKeyboardKey.space);
  }
}

void tapToFlap() {
  Input.onMouseDown(0);
  engine.step();
  Input.onMouseUp(0);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    registerAllSubsystems();
    await SaveData.instance.open('flappy blocks test');
    engine.stop();
    engine.preserveSceneOnModeSwitch = false;
    engine.setMode(EngineMode.twoD);
    EmberScripts.instance.loadAll(flappyBlocksFiles());
    engine.loadScene(buildFlappyBlocksScene());
    engine.step();
  });

  tearDown(() {
    expect(EmberScripts.instance.problems.map((p) => '$p'), isEmpty, reason: 'scripts ran without errors');
    engine.stop();
  });

  test('built only with rows: at most one Custom code block, scripts current and compiling', () {
    final files = flappyBlocksFiles();
    GameValues.instance.load(files[GameValues.fileName]);
    expect(GameValues.instance.all.map((v) => v.name), containsAll(['state', 'score']));
    final logics = files.keys.where(LogicFiles.isLogicFile).toList();
    expect(logics, containsAll(['Game.rows', 'Bird.rows', 'Pipe.rows', 'Scroller.rows', 'Cloud.rows']));
    var custom = 0;
    for (final f in logics) {
      final doc = (RowsDoc.parse(files[f]!) as RowsLoaded).doc;
      custom += doc.rows.expand((r) => r.blocks).where((b) => b.blockId == 'act.code').length;
      final clean = generateRows(doc, logicName: LogicFiles.displayName(f));
      expect(clean.problems, isEmpty, reason: '$f: ${clean.problems}');
      expect(files[LogicFiles.scriptOf(f)], clean.source, reason: '$f script is current');
      expect(EmberScripts.check(LogicFiles.scriptOf(f), clean.source), isNull, reason: f);
    }
    expect(custom, lessThanOrEqualTo(1));
    expect(files.keys.where((k) => k.endsWith('.ember') && !LogicFiles.isLogicScript(k)), isEmpty, reason: 'no hand-written scripts');
  });

  test('the template entry builds a project from these files', () async {
    final t = TemplateCatalog.getByType(ProjectTemplateType.flappyBlocks);
    expect(t.title, 'Flappy Blocks');
    expect(t.tags, ['2D', 'No code', 'Beginner', 'Arcade']);
    final project = t.createProject(name: 'Blocks');
    expect(project.scripts.keys, containsAll(flappyBlocksFiles().keys));
    for (final e in project.activeScene.allEntities) {
      for (final c in e.components.whereType<ScriptComponent>()) {
        expect(LogicFiles.isLogicScript(c.scriptName), isTrue, reason: '${e.name} uses ${c.scriptName}');
        expect(project.scripts.keys, contains(c.scriptName));
      }
    }
    final doctor = await ProjectDoctor.run(
      DoctorInput.fromContent(ProjectSession.contentOf(project)),
      checkExports: false,
      assetExists: (path) async => true,
    );
    for (final i in doctor.where((i) => i.category == 'Logic')) {
      expect(i.status, HealthStatus.passed, reason: '${i.title}: ${i.details}');
    }
    expect(doctor.where((i) => i.title == 'Logic states'), isEmpty, reason: 'state is a State value');
  });

  test('22. state is a State value; only state blocks use it', () {
    final files = flappyBlocksFiles();
    final state = GameValues.parse(files[GameValues.fileName]).firstWhere((v) => v.name == 'state');
    expect(state.isState, isTrue);
    expect(state.states, ['ready', 'playing', 'game over']);
    expect(state.initial, 'ready');
    expect(state.lifetime, GameValueLifetime.resetOnRestart);
    bool namesState(Object? v) => v is Map && v['game'] == 'state';
    var stateBlocks = 0;
    for (final f in files.keys.where(LogicFiles.isLogicFile)) {
      final doc = (RowsDoc.parse(files[f]!) as RowsLoaded).doc;
      for (final b in doc.rows.expand((r) => r.blocks)) {
        if (b.blockId == 'cond.compare') expect(namesState(b.args['a']) || namesState(b.args['b']), isFalse, reason: '$f ${b.id} compares state');
        if (b.blockId == 'act.set') expect(namesState(b.args['target']), isFalse, reason: '$f ${b.id} sets state');
        if (const {'cond.stateIs', 'act.setState', 'event.stateBecomes'}.contains(b.blockId) && namesState(b.args['value'])) stateBlocks++;
      }
      expect(generateRows(doc, logicName: LogicFiles.displayName(f)).problems, isEmpty, reason: f);
    }
    expect(stateBlocks, greaterThan(10));
    final game = (RowsDoc.parse(files['Game.rows']!) as RowsLoaded).doc;
    expect(game.rows.any((r) => r.event.blockId == 'event.start'), isFalse, reason: '"switches to ready" replaces the start row');
  });

  test('23. GET READY shows on the first frame and after a restart; the crash shows Score / Best and the crashed animation', () {
    expect(text('MessageText'), startsWith('GET READY'), reason: 'first frame');
    expect(text('ScoreText'), isEmpty);
    tapToFlap();
    expect(text('MessageText'), isEmpty);
    expect(text('ScoreText'), '0');
    EmberScripts.instance.gameData['best'] = 4;
    EmberScripts.instance.gameData['score'] = 2;
    scriptOf('Bird').instance!.fields['alive'] = false;
    run(0.1);
    expect(game('state'), 'game over');
    expect(text('MessageText'), 'GAME OVER\n\nScore 2    Best 4\n\nClick or Space to retry');
    final animator = engine.activeScene.findByName('Bird')!.getComponent<SpriteAnimatorComponent>()!;
    expect(animator.currentClip, 'crashed');
    run(1.0);
    tapToFlap();
    run(0.1);
    expect(game('state'), 'ready');
    expect(text('MessageText'), startsWith('GET READY'), reason: 'after the restart');
    expect(text('ScoreText'), isEmpty);
    expect(engine.activeScene.findByName('Bird')!.getComponent<SpriteAnimatorComponent>()!.currentClip, isNot('crashed'));
  });

  test('waits in Ready until the first flap, then the bird rises and falls', () {
    run(1.0);
    expect(game('state'), 'ready');
    expect(pipeCount, 0);
    expect(text('MessageText'), contains('GET READY'));

    final startY = birdY;
    tapToFlap();
    expect(game('state'), 'playing');
    run(0.15);
    expect(birdY, lessThan(startY - 20), reason: 'flap moves the bird up');
    run(0.6);
    expect(birdY, greaterThan(startY), reason: 'gravity pulls it back down');
    expect(text('MessageText'), isEmpty);
  });

  test('the first pipes come ~0.9 s after the first flap, scroll left, and never pile up', () {
    tapToFlap();
    run(0.8, flapWhen: () => birdY > 200);
    expect(pipeCount, 0);
    run(0.2, flapWhen: () => birdY > 200);
    expect(pipeCount, 1);
    final pair = engine.activeScene.rootEntities.firstWhere((e) => e.name == 'Pipe Template' && e.enabled);
    expect(pair.children.map((c) => c.name), contains('ScoreGate'));
    final firstX = pair.getComponent<Transform2DComponent>()!.position.x;
    run(0.5, flapWhen: () => birdY > 200);
    expect(pair.getComponent<Transform2DComponent>()!.position.x, lessThan(firstX));

    // A bird that cannot crash: no gravity, no hitbox. Just watch the pipe stream.
    final bird = engine.activeScene.findByName('Bird')!;
    bird.removeComponent(bird.getComponent<FlameHitbox2DComponent>()!);
    scriptOf('Bird').instance!.fields['gravity'] = 0;
    scriptOf('Bird').instance!.fields['velocity'] = 0;
    run(8.0);
    expect(game('state'), 'playing');
    expect(pipeCount, lessThanOrEqualTo(4));
  });

  test('passing through a gap scores; the score shows on screen', () {
    tapToFlap();
    spawnPipes(240);
    run(2.4, flapWhen: () => birdY > 250);
    expect(scriptOf('Bird').field('alive'), isTrue);
    expect(game('score'), 1);
    expect(text('ScoreText'), '1');
  });

  test('hitting a pipe ends the game, saves the best score, and a flap restarts', () {
    tapToFlap();
    spawnPipes(420);
    run(3.0, flapWhen: () => game('state') == 'playing' && birdY > 150);
    expect(game('state'), 'game over');
    expect(text('MessageText'), contains('GAME OVER'));
    expect(SaveData.instance.getInt('best'), greaterThanOrEqualTo(game('score') as num));

    final deadScene = engine.activeScene;
    run(1.0);
    tapToFlap();
    expect(identical(engine.activeScene, deadScene), isFalse, reason: 'scene restarted');
    expect(game('state'), 'ready');
    expect(game('score'), 0);
    expect(pipeCount, 0);
  });

  test('falling to the ground ends the game', () {
    tapToFlap();
    run(2.0);
    expect(game('state'), 'game over');
    expect(birdY, closeTo(Flappy.groundTop - 12, 0.01));
  });

  test('the ground and hills share one Scroller logic with their own values', () {
    final ground = scriptOf('Ground'), hills = scriptOf('Hills');
    expect(ground.file, hills.file);
    expect(hills.exposedFields['speed'], 30, reason: 'a quarter of the ground speed');
    expect(hills.exposedFields['wrapWidth'], 144);
    tapToFlap();
    final g0 = engine.activeScene.findByName('Ground')!.getComponent<Transform2DComponent>()!.position.x;
    final h0 = engine.activeScene.findByName('Hills')!.getComponent<Transform2DComponent>()!.position.x;
    run(0.2, flapWhen: () => birdY > 200);
    final gMoved = g0 - engine.activeScene.findByName('Ground')!.getComponent<Transform2DComponent>()!.position.x;
    final hMoved = h0 - engine.activeScene.findByName('Hills')!.getComponent<Transform2DComponent>()!.position.x;
    expect(hMoved, closeTo(gMoved * 0.25, 1.5));
  });

  test('texts use values directly: no finalScore copy, no formula building text with \$', () {
    final files = flappyBlocksFiles();
    final bird = (RowsDoc.parse(files['Bird.rows']!) as RowsLoaded).doc;
    expect(bird.values.map((v) => v.name), isNot(contains('finalScore')));
    final formulas = <String>[];
    void walk(Object? v) {
      if (v is Map) {
        if (v['formula'] is String) formulas.add(v['formula'] as String);
        v.values.forEach(walk);
      } else if (v is List) {
        v.forEach(walk);
      }
    }

    for (final f in files.keys.where(LogicFiles.isLogicFile)) {
      final doc = (RowsDoc.parse(files[f]!) as RowsLoaded).doc;
      for (final b in doc.rows.expand((r) => r.blocks)) {
        walk(b.args);
      }
    }
    expect(formulas, isNotEmpty);
    expect(formulas.where((f) => f.contains(r'$')), isEmpty);
    expect(files['Bird.rows.ember'], contains(r'${formatNumber(Game.data["score"], 0)}'));
  });

  test('pipes, clouds and scrollers keep moving left at their speed: no "-speed" formulas, no speedFactor', () {
    final files = flappyBlocksFiles();
    final formulas = <String>[];
    void walk(Object? v) {
      if (v is Map) {
        if (v['formula'] is String) formulas.add(v['formula'] as String);
        v.values.forEach(walk);
      } else if (v is List) {
        v.forEach(walk);
      }
    }

    for (final f in files.keys.where(LogicFiles.isLogicFile)) {
      final doc = (RowsDoc.parse(files[f]!) as RowsLoaded).doc;
      for (final b in doc.rows.expand((r) => r.blocks)) {
        walk(b.args);
      }
      expect(doc.values.map((v) => v.name), isNot(contains('speedFactor')), reason: f);
    }
    expect(formulas.where((f) => f.contains('-speed')), isEmpty);
    for (final name in ['Pipe', 'Cloud', 'Scroller']) {
      final doc = (RowsDoc.parse(files['$name.rows']!) as RowsLoaded).doc;
      final moves = doc.rows.expand((r) => r.actions).where((a) => a.blockId == 'act.dirMove').toList();
      expect(moves, hasLength(1), reason: name);
      expect(moves.single.args, {'direction': 'left', 'speed': {'logic': 'speed'}}, reason: name);
    }
    for (final e in buildFlappyBlocksScene().allEntities) {
      for (final c in e.getComponents<ScriptComponent>()) {
        expect(c.vars.keys, isNot(contains('speedFactor')), reason: e.name);
      }
    }
  });

  group('16. off-screen blocks', () {
    RowsDoc logic(String file) => (RowsDoc.parse(flappyBlocksFiles()[file]!) as RowsLoaded).doc;

    test('the pipe and the cloud use them; no -60 / -40 compares remain', () {
      final pipe = logic('Pipe.rows'), cloud = logic('Cloud.rows');
      expect(pipe.rows.expand((r) => r.conditions).where((c) => c.blockId == 'cond.offScreen').map((c) => c.args['side']), ['left']);
      final removal = pipe.rows.firstWhere((r) => r.conditions.any((c) => c.blockId == 'cond.offScreen'));
      expect(removal.actions.map((a) => (a.blockId, a.args['who'])), [('act.destroy', 'self')]);
      final wrap = cloud.rows.firstWhere((r) => r.event.blockId == 'event.leaves');
      expect(wrap.event.args['side'], 'left');
      expect(wrap.conditions, isEmpty);
      expect(wrap.actions.single.blockId, 'act.setPos');
      for (final doc in [pipe, cloud]) {
        for (final c in doc.rows.expand((r) => r.conditions).where((c) => c.blockId == 'cond.compare')) {
          expect([c.args['a'], c.args['b']], isNot(anyOf(contains(-60), contains(-40))), reason: '${c.args}');
        }
      }
      expect(flappyBlocksFiles()['Pipe.rows.ember'], isNot(contains('-60')));
      expect(flappyBlocksFiles()['Cloud.rows.ember'], isNot(contains('-40')));
    });

    test('the pipe count stays bounded over 60 s, and pipes go only once fully off the left', () {
      tapToFlap();
      final bird = engine.activeScene.findByName('Bird')!;
      bird.removeComponent(bird.getComponent<FlameHitbox2DComponent>()!);
      scriptOf('Bird').instance!.fields['gravity'] = 0;
      scriptOf('Bird').instance!.fields['velocity'] = 0;
      var most = 0;
      var lowestX = double.infinity;
      for (var f = 0; f < 60 * 60; f++) {
        engine.step();
        most = pipeCount > most ? pipeCount : most;
        for (final e in engine.activeScene.rootEntities.where((e) => e.name == 'Pipe Template' && e.enabled)) {
          final x = e.getComponent<Transform2DComponent>()!.position.x;
          if (x < lowestX) lowestX = x;
        }
      }
      expect(game('state'), 'playing');
      expect(most, lessThanOrEqualTo(4));
      expect(most, greaterThanOrEqualTo(2));
      // The caps, 8 wider than the pipe, leave the screen when the pair is at x -30.
      const capsGone = -(Flappy.pipeWidth + 8) / 2;
      expect(lowestX, lessThan(capsGone + 2), reason: 'kept while the caps show');
      expect(lowestX, greaterThanOrEqualTo(capsGone), reason: 'removed the frame they are gone');
    });

    test('clouds wrap back to the right edge once they have left on the left', () {
      final cloud = engine.activeScene.findByName('Cloud_1')!.getComponent<Transform2DComponent>()!;
      cloud.position = vm.Vector2(10, cloud.position.y);
      run(2.0);
      expect(cloud.position.x, closeTo(10 - 28, 1), reason: 'still partly visible');
      run(1.5); // its right edge passes x 0 after about 3 s
      expect(cloud.position.x, greaterThan(300), reason: 'wrapped to the right');
      run(3.0);
      expect(cloud.position.x, lessThan(300), reason: 'drifting in again');
    });
  });

  test('game over shows the score and the saved best', () {
    // Saved before this Play started: Play loads it.
    engine.stop();
    SaveData.instance.setInt('best', 7);
    engine.loadScene(buildFlappyBlocksScene());
    engine.step();
    expect(game('best'), 7);
    tapToFlap();
    EmberScripts.instance.gameData['score'] = 3;
    scriptOf('Bird').instance!.fields['alive'] = false;
    engine.step();
    expect(game('state'), 'game over');
    expect(text('MessageText'), 'GAME OVER\n\nScore 3    Best 7\n\nClick or Space to retry');
    expect(SaveData.instance.getInt('best'), 7);
  });

  group('17. best is saved on this device', () {
    test('best is a saved game value; no formula uses loadValue; no Save block; no logic value best', () {
      final files = flappyBlocksFiles();
      final best = GameValues.parse(files[GameValues.fileName]).firstWhere((v) => v.name == 'best');
      expect(best.type, GameValueType.number);
      expect(best.initial, 0);
      expect(best.lifetime, GameValueLifetime.saved);
      for (final f in files.keys.where(LogicFiles.isLogicFile)) {
        final doc = (RowsDoc.parse(files[f]!) as RowsLoaded).doc;
        expect(doc.values.map((v) => v.name), isNot(contains('best')), reason: f);
        expect(doc.rows.expand((r) => r.blocks).map((b) => b.blockId), isNot(contains('act.save')), reason: f);
        expect(files[f], isNot(contains('loadValue')), reason: f);
        expect(files[LogicFiles.scriptOf(f)], isNot(contains('loadValue')), reason: f);
      }
      final game = (RowsDoc.parse(files['Game.rows']!) as RowsLoaded).doc;
      final over = game.rows.firstWhere((r) => r.event.blockId == 'event.stateBecomes' && r.event.args['state'] == 'game over');
      expect(over.actions.map((a) => a.blockId), ['act.raiseTo', 'act.sound', 'act.text']);
      expect(over.actions.first.args, {'target': {'game': 'best'}, 'value': {'game': 'score'}});
    });

    test('the best score carries over between two Play sessions with the same store, and the message shows it', () {
      tapToFlap();
      EmberScripts.instance.gameData['score'] = 3;
      scriptOf('Bird').instance!.fields['alive'] = false;
      run(0.1);
      expect(text('MessageText'), 'GAME OVER\n\nScore 3    Best 3\n\nClick or Space to retry');
      engine.stop();
      expect(SaveData.instance.getInt('best'), 3);

      // A second Play, same store: a worse score keeps the best.
      engine.loadScene(buildFlappyBlocksScene());
      engine.step();
      expect(game('best'), 3);
      tapToFlap();
      EmberScripts.instance.gameData['score'] = 1;
      scriptOf('Bird').instance!.fields['alive'] = false;
      run(0.1);
      expect(text('MessageText'), 'GAME OVER\n\nScore 1    Best 3\n\nClick or Space to retry');
      engine.stop();
      expect(SaveData.instance.getInt('best'), 3);
    });
  });
}
