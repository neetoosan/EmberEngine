/// "Flappy Blocks": Flappy Arcade rebuilt only with Logic rows (one Custom
/// code block, for the bird's nose tilt). It is both the proof that rows can
/// make a whole game and the "built only with blocks" beginner template.
library;

import 'dart:convert';

import 'package:vector_math/vector_math_64.dart' as vm;

import '../core/game_script.dart';
import '../core/scene.dart';
import '../core/transform2d.dart';
import '../logic/logic_files.dart';
import '../logic/rows_generator.dart';
import '../logic/rows_model.dart';
import '../scripting/game_values.dart';
import '../subsystems/two_d/sprite_animator.dart';
import 'flappy_game.dart';

/// Builds one logic's rows with short helpers.
class _Logic {
  final RowsDoc doc = RowsDoc();

  void value(String name, Object initial) => doc.values.add(LogicValue(
        name: name,
        type: initial is bool ? GameValueType.flag : (initial is num ? GameValueType.number : GameValueType.text),
        initial: initial,
      ));

  BlockUse b(String blockId, [Map<String, Object?> args = const {}]) => BlockUse(id: doc.newId('b'), blockId: blockId, args: args);

  void row(BlockUse event, {List<BlockUse> when = const [], required List<BlockUse> then, String? comment}) =>
      doc.rows.add(EventRow(id: doc.newId('r'), event: event, conditions: [...when], actions: [...then], comment: comment ?? ''));

  // Values in slots
  Map<String, Object?> game(String name) => {'game': name};
  Map<String, Object?> logic(String name) => {'logic': name};
  Map<String, Object?> text(String t) => {'text': t};
  Map<String, Object?> formula(String f) => {'formula': f};

  /// A text with values: typed `{'text': …}` parts and [game]/[logic] values.
  Map<String, Object?> textWith(List<Object> parts) => {'parts': parts};
  Map<String, Object?> block(String blockId, [Map<String, Object?> args = const {}]) => {'block': b(blockId, args).toJson()};

  // Common blocks
  BlockUse start() => b('event.start');
  BlockUse frame() => b('event.frame');
  BlockUse flapOrTap() => b('event.actionOrTap', {'action': 'jump'});
  BlockUse compare(Object? a, String op, Object? c) => b('cond.compare', {'a': a, 'op': op, 'b': c});

  // The game state (ready, playing, game over)
  BlockUse stateIs(String s) => b('cond.stateIs', {'value': game('state'), 'is': 'is', 'state': s});
  BlockUse stateIsNot(String s) => b('cond.stateIs', {'value': game('state'), 'is': 'is not', 'state': s});
  BlockUse switchTo(String s) => b('act.setState', {'value': game('state'), 'state': s});
  BlockUse switchesTo(String s) => b('event.stateBecomes', {'value': game('state'), 'state': s});

  BlockUse set(Map<String, Object?> target, Object? value) => b('act.set', {'target': target, 'value': value});
  BlockUse setText(String entity, Object? value) => b('act.text', {'entityName': entity, 'text': value});
  BlockUse sound(String name, num volume) => b('act.sound', {'sound': name, 'volume': volume});
  BlockUse move(Object? x, Object? y) => b('act.move', {'x': x, 'y': y});
  BlockUse setPos(Object? x, Object? y) => b('act.setPos', {'x': x, 'y': y});

  /// Keep moving left at the logic value `speed`.
  BlockUse moveLeft() => b('act.dirMove', {'direction': 'left', 'speed': logic('speed')});
}

RowsDoc _game() {
  final l = _Logic()
    ..value('pipeInterval', 1.45)
    ..value('lowestGap', 150)
    ..value('highestGap', 330)
    ..value('spawnTimer', 0.0)
    ..value('deadTime', 0.0);
  // Runs at Play and after every restart: state starts as ready.
  l.row(l.switchesTo('ready'), then: [
    l.setText('ScoreText', l.text('')),
    l.setText('MessageText', l.text('GET READY\n\nClick, tap or press Space\nto flap')),
  ]);
  l.row(l.flapOrTap(), when: [l.stateIs('ready')], comment: 'The first flap starts the game', then: [
    l.switchTo('playing'),
  ]);
  l.row(l.switchesTo('playing'), then: [
    l.set(l.logic('spawnTimer'), 0.9),
    l.setText('MessageText', l.text('')),
    l.setText('ScoreText', l.textWith([l.game('score')])),
  ]);
  l.row(l.frame(), when: [l.stateIs('playing')], then: [
    l.b('act.addPerSecond', {'target': l.logic('spawnTimer'), 'amount': -1}),
  ]);
  l.row(l.frame(), when: [l.stateIs('playing'), l.compare(l.logic('spawnTimer'), '<=', 0)], comment: 'A pipe pair at a random height', then: [
    l.b('act.add', {'amount': l.logic('pipeInterval'), 'target': l.logic('spawnTimer')}),
    l.b('act.spawn', {
      'template': 'Pipe Template',
      'x': 328,
      'y': l.block('val.random', {'a': l.logic('lowestGap'), 'b': l.logic('highestGap')}),
    }),
  ]);
  l.row(l.switchesTo('game over'), then: [
    // best is "Saved on this device": raising it is all it takes.
    l.b('act.raiseTo', {'target': l.game('best'), 'value': l.game('score')}),
    l.sound('hit', 0.9),
    l.setText('MessageText', l.textWith([
      {'text': 'GAME OVER\n\nScore '},
      l.game('score'),
      {'text': '    Best '},
      l.game('best'),
      {'text': '\n\nClick or Space to retry'},
    ])),
  ]);
  l.row(l.frame(), when: [l.stateIs('game over')], then: [
    l.b('act.addPerSecond', {'target': l.logic('deadTime'), 'amount': 1}),
  ]);
  l.row(l.flapOrTap(), when: [l.stateIs('game over'), l.compare(l.logic('deadTime'), '>', 0.8)], comment: 'Retry', then: [
    l.b('act.restart'),
  ]);
  return l.doc;
}

RowsDoc _bird() {
  final l = _Logic()
    ..value('gravity', 1500)
    ..value('flapVelocity', -430)
    ..value('maxFall', 620)
    ..value('groundY', 448)
    ..value('velocity', 0.0)
    ..value('alive', true)
    ..value('hoverTime', 0.0)
    ..value('baseY', 0.0);
  final myX = l.block('val.selfX'), myY = l.block('val.selfY');
  l.row(l.start(), then: [l.set(l.logic('baseY'), myY)]);
  l.row(l.frame(), when: [l.stateIs('ready')], comment: 'Hover while waiting', then: [
    l.b('act.addPerSecond', {'target': l.logic('hoverTime'), 'amount': 1}),
    l.setPos(myX, l.formula('baseY + sin(hoverTime * 6) * 6')),
  ]);
  l.row(l.flapOrTap(), when: [l.compare(l.logic('alive'), '==', true), l.stateIsNot('game over')], comment: 'Flap', then: [
    l.set(l.logic('velocity'), l.logic('flapVelocity')),
    l.sound('jump', 0.5),
  ]);
  l.row(l.frame(), when: [l.stateIsNot('ready')], comment: 'Gravity', then: [
    l.set(l.logic('velocity'), l.formula('min(velocity + gravity * dt, maxFall)')),
    l.move(0, l.logic('velocity')),
  ]);
  l.row(l.frame(), when: [l.compare(myY, '<', -20)], comment: 'Not above the sky', then: [
    l.setPos(myX, -20),
    l.set(l.logic('velocity'), 0),
  ]);
  l.row(l.frame(), when: [l.compare(l.formula('self.y + 12'), '>=', l.logic('groundY'))], comment: 'Landing on the ground is a crash', then: [
    l.setPos(myX, l.formula('groundY - 12')),
    l.set(l.logic('velocity'), 0),
    l.set(l.logic('alive'), false),
  ]);
  l.row(l.b('event.touched', {'who': {'kind': 'name', 'value': 'ScoreGate'}}),
      when: [l.stateIs('playing'), l.compare(l.logic('alive'), '==', true)], comment: 'Through a gap', then: [
    l.b('act.add', {'amount': 1, 'target': l.game('score')}),
    l.setText('ScoreText', l.textWith([l.game('score')])),
    l.sound('coin', 0.6),
  ]);
  l.row(l.b('event.touched', {'who': {'kind': 'tag', 'value': 'deadly'}}), when: [l.compare(l.logic('alive'), '==', true)], comment: 'Hit a pipe', then: [
    l.set(l.logic('alive'), false),
  ]);
  l.row(l.frame(), when: [l.compare(l.logic('alive'), '==', false), l.stateIs('playing')], comment: 'Game over', then: [
    l.switchTo('game over'),
  ]);
  l.row(l.switchesTo('game over'), then: [
    l.set(l.logic('velocity'), l.formula('max(velocity, 0)')),
    l.b('act.anim', {'clip': 'crashed'}),
  ]);
  l.row(l.frame(), when: [l.stateIsNot('ready')], comment: 'Nose up while rising, dive as it falls', then: [
    l.b('act.code', {
      'code': 'var target = !alive ? 90 : (velocity < 0 ? -25 : min(90, velocity / maxFall * 110));\n'
          'var current = degrees(self.rotation);\n'
          'self.rotation = radians(current + (target - current) * min(1, dt * (velocity < 0 ? 20 : 6)));',
    }),
  ]);
  return l.doc;
}

RowsDoc _pipe() {
  final l = _Logic()..value('speed', 120);
  l.row(l.frame(), when: [l.stateIs('playing')], then: [l.moveLeft()]);
  l.row(l.frame(), when: [l.b('cond.offScreen', {'side': 'left'})], comment: 'Gone off the left edge', then: [
    l.b('act.destroy', {'who': 'self'}),
  ]);
  return l.doc;
}

RowsDoc _scroller() {
  final l = _Logic()
    ..value('speed', 120)
    ..value('wrapWidth', 32);
  l.row(l.frame(), when: [l.stateIsNot('game over')], then: [l.moveLeft()]);
  l.row(l.frame(), when: [l.compare(l.block('val.selfX'), '<=', l.formula('-wrapWidth'))], comment: 'Wrap around seamlessly', then: [
    l.setPos(l.formula('self.x + wrapWidth'), l.block('val.selfY')),
  ]);
  return l.doc;
}

RowsDoc _cloud() {
  final l = _Logic()..value('speed', 14);
  l.row(l.frame(), then: [l.moveLeft()]);
  l.row(l.b('event.leaves', {'side': 'left'}), comment: 'Back to the right edge', then: [
    l.setPos(328, l.block('val.selfY')),
  ]);
  return l.doc;
}

const _gameValues = [
  GameValue(name: 'state', type: GameValueType.text, initial: 'ready', states: ['ready', 'playing', 'game over']),
  GameValue(name: 'score', type: GameValueType.number, initial: 0),
  GameValue(name: 'best', type: GameValueType.number, initial: 0, lifetime: GameValueLifetime.saved),
];

/// The template's project files: `game.values`, each `.rows` logic and its
/// generated `.rows.ember`.
Map<String, String> flappyBlocksFiles() {
  final files = <String, String>{
    GameValues.fileName: const JsonEncoder.withIndent('  ').convert([for (final v in _gameValues) v.toJson()]),
  };
  for (final (name, doc) in [('Game', _game()), ('Bird', _bird()), ('Pipe', _pipe()), ('Scroller', _scroller()), ('Cloud', _cloud())]) {
    final file = '$name${LogicFiles.rowsExtension}';
    files[file] = doc.toJsonText();
    files[LogicFiles.scriptOf(file)] = generateRows(doc, logicName: name, gameValues: _gameValues).source;
  }
  return files;
}

/// The Flappy scene with each object running its logic, and a Sprite
/// Animator flapping the bird's wings.
EmberScene buildFlappyBlocksScene() {
  const logicOf = {
    'flappy_game.ember': 'Game.rows',
    'flappy_bird.ember': 'Bird.rows',
    'flappy_pipe.ember': 'Pipe.rows',
    'flappy_scroller.ember': 'Scroller.rows',
    'flappy_cloud.ember': 'Cloud.rows',
  };
  final scene = buildFlappyScene();
  for (final e in scene.allEntities) {
    for (final c in e.getComponents<ScriptComponent>()) {
      final logic = logicOf[c.scriptName];
      if (logic == null) continue;
      final vars = Map<String, Object?>.of(c.vars);
      // The scrolling layers set their own speed: a quarter of 120 for the hills.
      final factor = vars.remove('speedFactor');
      if (factor is num) vars['speed'] = 120 * factor;
      c.scriptName = LogicFiles.scriptOf(logic);
      c.vars.addAll(vars);
    }
  }
  scene.findByName('Bird')!.addComponent(SpriteAnimatorComponent(clips: 'flap=0-2@11; crashed=1', defaultClip: 'flap'));
  // The pair's box spans the caps, so "off the screen (left)" waits until they are gone.
  scene.findByName('Pipe Template')!.getComponent<Transform2DComponent>()!
    ..size = vm.Vector2(Flappy.pipeWidth + 8, Flappy.gap)
    ..anchor = EmberAnchor.center;
  return scene;
}
