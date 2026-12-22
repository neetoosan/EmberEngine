/// "Platformer Blocks": the 2D Platformer Adventure level, played the same
/// way, but the hero, the coins and the HUD are Logic rows instead of Ember
/// Scripts. No custom code. It adds two spikes and three hearts: health
/// blocks with no code either. And two slimes made with the enemy blocks:
/// one walks back and forth, one walks toward the hero when it comes near.
/// Landing on a slime defeats it; touching it from the side costs a heart.
library;

import 'dart:convert';

import 'package:vector_math/vector_math_64.dart' as vm;

import '../core/entity.dart';
import '../core/game_script.dart';
import '../core/scene.dart';
import '../core/transform2d.dart';
import '../logic/logic_files.dart';
import '../logic/rows_generator.dart';
import '../logic/rows_model.dart';
import '../scripting/game_values.dart';
import '../subsystems/combat/combat.dart';
import '../subsystems/physics/character_controller2d.dart';
import '../subsystems/two_d/flame_components.dart';
import '../subsystems/two_d/sprite_animator.dart';
import '../subsystems/ui/ui_text.dart';
import '../subsystems/ui/ui_widgets.dart';
import 'platformer_starter.dart';
import 'quest_game.dart' show Quest;

/// Builds one logic's rows with short helpers.
class _Logic {
  final RowsDoc doc = RowsDoc();

  void value(String name, num initial) => doc.values.add(LogicValue(name: name, type: GameValueType.number, initial: initial));

  BlockUse b(String blockId, [Map<String, Object?> args = const {}]) => BlockUse(id: doc.newId('b'), blockId: blockId, args: args);

  void row(BlockUse event, {List<BlockUse> when = const [], required List<BlockUse> then, List<BlockUse> otherwise = const []}) =>
      doc.rows.add(EventRow(id: doc.newId('r'), event: event, conditions: [...when], actions: [...then], otherwise: [...otherwise]));

  BlockUse always() => b('event.frame');
  BlockUse anim(String clip) => b('act.anim', {'clip': clip});
  BlockUse sound(String name, num volume) => b('act.sound', {'sound': name, 'volume': volume});

  // The game state (playing, won)
  BlockUse stateIs(String s) => b('cond.stateIs', {'value': {'game': 'state'}, 'is': 'is', 'state': s});
  BlockUse switchTo(String s) => b('act.setState', {'value': {'game': 'state'}, 'state': s});
  BlockUse switchesTo(String s) => b('event.stateBecomes', {'value': {'game': 'state'}, 'state': s});
}

RowsDoc _hero() {
  final l = _Logic()..value('fallLimit', 600); // below this y the hero fell into a pit
  // Once every coin is found the hero stops taking input; it still falls and slows down.
  l.row(l.always(), when: [l.stateIs('playing')], then: [l.b('act.platformControls', {'jump': 'Space, W or ↑'}), l.b('act.faceRun')]);
  l.row(l.always(), when: [l.b('cond.running')], then: [l.anim('run')], otherwise: [l.anim('idle')]);
  l.row(l.always(), when: [l.b('cond.inAir')], then: [l.anim('jump')]);
  l.row(l.b('event.jumps'), then: [l.sound('jump', 0.5)]);
  // Hearts: the hero's Health, shown by the HUD
  l.row(l.always(), then: [
    l.b('act.set', {'target': {'game': 'hearts'}, 'value': {'block': l.b('val.health', {'who': 'self'}).toJson()}}),
  ]);
  l.row(l.b('event.damaged'), then: [l.sound('hit', 0.8)]);
  l.row(l.b('event.dies'), then: [l.b('act.restart')]);
  l.row(l.always(), when: [
    l.b('cond.compare', {
      'a': {'block': l.b('val.selfY').toJson()},
      'op': '>',
      'b': {'logic': 'fallLimit'},
    }),
  ], then: [
    l.b('act.restart'),
  ]);
  return l.doc;
}

RowsDoc _coin() {
  final l = _Logic()..value('points', 1);
  l.row(l.b('event.touched', {'who': {'kind': 'tag', 'value': 'player'}}), then: [
    l.b('act.add', {'amount': {'logic': 'points'}, 'target': {'game': 'coins'}}),
    l.sound('coin', 0.6),
    l.b('act.destroy', {'who': 'self'}),
  ]);
  return l.doc;
}

RowsDoc _spikes() {
  final l = _Logic();
  // Standing on spikes keeps hurting, once a second (after the safe time).
  l.row(l.b('event.touching', {'who': {'kind': 'tag', 'value': 'player'}, 'often': 'second'}), then: [
    l.b('act.damage', {'who': 'other', 'amount': 1}),
  ]);
  return l.doc;
}

/// A slime: [guard] waits until the hero is near, then walks toward it;
/// otherwise it walks back and forth. The slime art faces left.
RowsDoc _slime({required bool guard}) {
  final l = _Logic();
  const player = {'kind': 'nearest', 'tag': 'player'};
  final face = l.b('act.faceRun', {'art': 'left'});
  if (guard) {
    l.row(l.always(), when: [l.b('cond.near', {'target': player, 'distance': 160})], then: [l.b('act.walkToward', {'target': player}), face]);
  } else {
    l.row(l.always(), then: [l.b('act.patrol'), face]);
  }
  // Landing on it from above defeats it; touching it from the side hurts. Either way the hero bounces off.
  l.row(l.b('event.touched', {'who': {'kind': 'tag', 'value': 'player'}}), when: [l.b('cond.above')], then: [
    l.b('act.defeat', {'who': 'self'}),
    l.b('act.bounce', {'who': 'other'}),
    l.sound('hit', 0.7),
  ], otherwise: [
    l.b('act.damage', {'who': 'other', 'amount': 1}),
    l.b('act.bounce', {'who': 'other'}),
  ]);
  return l.doc;
}

RowsDoc _hud() {
  final l = _Logic()..value('total', 0);
  l.row(l.b('event.start'), then: [
    l.b('act.set', {
      'target': {'logic': 'total'},
      'value': {'block': l.b('val.count', {'tag': 'coin'}).toJson()},
    }),
  ]);
  l.row(l.always(), then: [
    l.b('act.text', {
      'entityName': 'HUD',
      'text': {
        'parts': [
          {'text': 'Coins '},
          {'game': 'coins'},
          {'text': ' / '},
          {'logic': 'total'},
          {'text': '   Hearts '},
          {'game': 'hearts'},
        ],
      },
    }),
  ]);
  l.row(l.b('event.reaches', {'value': {'game': 'coins'}, 'target': {'logic': 'total'}}), then: [l.switchTo('won')]);
  l.row(l.switchesTo('won'), then: [
    l.b('act.show', {'object': 'WinPanel'}),
    l.sound('coin', 0.9),
  ]);
  // The Pause button (or Escape) freezes the game and shows the pause panel.
  l.row(l.b('event.button', {'name': 'pause'}), when: [l.b('cond.paused', {'is': 'is'})], then: [
    l.b('act.resume'),
    l.b('act.hide', {'object': 'PausePanel'}),
  ], otherwise: [
    l.b('act.pause'),
    l.b('act.show', {'object': 'PausePanel'}),
  ]);
  return l.doc;
}

const _gameValues = [
  GameValue(name: 'coins', type: GameValueType.number, initial: 0),
  GameValue(name: 'state', type: GameValueType.text, initial: 'playing', states: ['playing', 'won']),
  GameValue(name: 'hearts', type: GameValueType.number, initial: 3),
];

/// The template's project files: `game.values`, each `.rows` logic and its
/// generated `.rows.ember`.
Map<String, String> platformerBlocksFiles() {
  final files = <String, String>{
    GameValues.fileName: const JsonEncoder.withIndent('  ').convert([for (final v in _gameValues) v.toJson()]),
  };
  for (final (name, doc) in [
    ('Hero', _hero()),
    ('Coin', _coin()),
    ('HUD', _hud()),
    ('Spikes', _spikes()),
    ('Slime', _slime(guard: false)),
    ('Guard Slime', _slime(guard: true)),
  ]) {
    final file = '$name${LogicFiles.rowsExtension}';
    files[file] = doc.toJsonText();
    files[LogicFiles.scriptOf(file)] = generateRows(doc, logicName: name, gameValues: _gameValues).source;
  }
  return files;
}

/// Every file the template uses: the starter level's, the spikes' tiles and the slimes.
const platformerBlocksAssets = [...platformerStarterAssets, '${Quest.art}/slime.png'];

/// The starter level with each object running its logic instead of its
/// script, plus the hero's three hearts, two spikes on the floor and two
/// slimes (Ember Quest's, with Logic rows instead of its script).
EmberScene buildPlatformerBlocksScene() {
  const logicOf = {'player.ember': 'Hero.rows', 'coin.ember': 'Coin.rows', 'hud.ember': 'HUD.rows'};
  final scene = buildPlatformerStarter();
  for (final e in scene.allEntities) {
    for (final c in e.getComponents<ScriptComponent>()) {
      final logic = logicOf[c.scriptName];
      if (logic != null) c.scriptName = LogicFiles.scriptOf(logic);
    }
  }
  // Three hearts; a second to get away after a hit. It stays when they run out: its logic restarts.
  scene.findByName('Hero')!.addComponent(HealthComponent(maxHealth: 3, team: 'player', destroyOnDeath: false, invulnerableTime: 1.0, showBar: true));
  const tile = Quest.tile;
  var n = 0;
  for (final c in [25, 31]) {
    scene.addEntity(EmberEntity(name: 'Spikes_${++n}', tags: {'spikes'})
      ..addComponent(Transform2DComponent(
          position: vm.Vector2(c * tile + tile / 2, 10 * tile), size: vm.Vector2(tile, tile), anchor: EmberAnchor.bottomCenter, zIndex: 3))
      ..addComponent(FlameSpriteComponent(assetPath: '${Quest.art}/tiles.png', columns: 8, rows: 2, frame: Quest.spikes - 1))
      ..addComponent(FlameHitbox2DComponent(size: vm.Vector2(tile - 8, tile / 2), offset: vm.Vector2(4, tile / 2), isSolid: false, debugDraw: false))
      ..addComponent(ScriptComponent(scriptName: LogicFiles.scriptOf('Spikes.rows'))));
  }
  // Slime walks between the stone wall (columns 14–15) and the pit (column 19);
  // Guard Slime waits near the end.
  for (final (name, c) in [('Slime', 17), ('Guard Slime', 40)]) {
    scene.addEntity(EmberEntity(name: name, tags: {'enemy'})
      ..addComponent(Transform2DComponent(
          position: vm.Vector2(c * tile + tile / 2, 10 * tile), size: vm.Vector2(32, 32), anchor: EmberAnchor.bottomCenter, zIndex: 3))
      ..addComponent(FlameSpriteComponent(assetPath: '${Quest.art}/slime.png', columns: 3))
      ..addComponent(SpriteAnimatorComponent(clips: 'walk=0-1@4; squashed=2', defaultClip: 'walk'))
      ..addComponent(FlameHitbox2DComponent(size: vm.Vector2(26, 18), offset: vm.Vector2(3, 13), isSolid: false, debugDraw: false))
      ..addComponent(CharacterController2DComponent(moveSpeed: 50, gravity: 1500, groundY: 1e6))
      ..addComponent(HealthComponent(maxHealth: 1, team: 'monster', hitFlash: 'white'))
      ..addComponent(ScriptComponent(scriptName: LogicFiles.scriptOf('$name.rows'))));
  }
  // Pause button and the two panels (hidden until a row shows them).
  scene.addEntity(EmberEntity(name: 'PauseButton')
    ..addComponent(UIButtonComponent(text: 'Pause', action: 'pause', hotkey: 'Escape', anchor: EmberAnchor.topRight, offset: vm.Vector2(-16, 12), size: vm.Vector2(110, 36))));
  scene.addEntity(EmberEntity(name: 'PausePanel')
    ..enabled = false
    ..addChild(EmberEntity(name: 'PausedText')
      ..addComponent(UITextComponent(text: 'PAUSED', fontSize: 40, anchor: EmberAnchor.center, offset: vm.Vector2(0, -40))))
    ..addChild(EmberEntity(name: 'ResumeButton')
      ..addComponent(UIButtonComponent(text: 'Resume', action: 'pause', anchor: EmberAnchor.center, offset: vm.Vector2(0, 30)))));
  scene.addEntity(EmberEntity(name: 'WinPanel')
    ..enabled = false
    ..addChild(EmberEntity(name: 'WinText')
      ..addComponent(UITextComponent(text: 'You found every coin!', fontSize: 32, anchor: EmberAnchor.center, offset: vm.Vector2(0, -40))))
    ..addChild(EmberEntity(name: 'PlayAgainButton')
      ..addComponent(UIButtonComponent(text: 'Play again', action: 'restart', anchor: EmberAnchor.center, offset: vm.Vector2(0, 30)))));
  return scene;
}
