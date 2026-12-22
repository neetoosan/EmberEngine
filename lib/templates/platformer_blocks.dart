/// "Platformer Blocks": the 2D Platformer Adventure level, played the same
/// way, but the hero, the coins and the HUD are Logic rows instead of Ember
/// Scripts. No custom code. It adds two spikes and three hearts: health
/// blocks with no code either.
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
import '../subsystems/two_d/flame_components.dart';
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
  l.row(l.b('event.touched', {'who': {'kind': 'tag', 'value': 'player'}}), then: [
    l.b('act.damage', {'who': 'other', 'amount': 1}),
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
    l.b('act.text', {'entityName': 'Message', 'text': {'text': 'You found every coin!'}}),
    l.sound('coin', 0.9),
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
  for (final (name, doc) in [('Hero', _hero()), ('Coin', _coin()), ('HUD', _hud()), ('Spikes', _spikes())]) {
    final file = '$name${LogicFiles.rowsExtension}';
    files[file] = doc.toJsonText();
    files[LogicFiles.scriptOf(file)] = generateRows(doc, logicName: name, gameValues: _gameValues).source;
  }
  return files;
}

/// The starter level with each object running its logic instead of its
/// script, plus the hero's three hearts and two spikes on the floor.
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
  return scene;
}
