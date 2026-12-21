/// "Tap Blocks": a clicker built only with Logic rows. Tap the Ember for
/// sparks, spend them on stronger taps and on helpers that make sparks on
/// their own. No custom code, no hand-written scripts.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

import '../core/entity.dart';
import '../core/scene.dart';
import '../core/transform2d.dart';
import '../logic/logic_files.dart';
import '../logic/rows_generator.dart';
import '../logic/rows_model.dart';
import '../scripting/game_values.dart';
import '../subsystems/particles/particle_system.dart';
import '../subsystems/two_d/camera2d.dart';
import '../subsystems/two_d/flame_components.dart';
import '../subsystems/ui/ui_text.dart';

/// Sizes and art. The art is what Ember's other templates already ship.
class TapBlocks {
  TapBlocks._();

  static const double width = 360;
  static const double height = 640;

  /// A warm glow (Clash), a panel (Gems) and a star (Gems, frame 0 of 2).
  static const String glow = 'assets/templates/clash/spark.png';
  static const String panel = 'assets/templates/gems/panel.png';
  static const String star = 'assets/templates/gems/star.png';
  static const List<String> assetFiles = [glow, panel, star];

  /// What a helper costs, in sparks.
  static const int helperCost = 25;
}

/// Builds one logic's rows with short helpers.
class _Logic {
  final RowsDoc doc = RowsDoc();

  BlockUse b(String blockId, [Map<String, Object?> args = const {}]) => BlockUse(id: doc.newId('b'), blockId: blockId, args: args);

  void row(BlockUse event, {List<BlockUse> when = const [], required List<BlockUse> then, List<BlockUse> otherwise = const [], String comment = ''}) =>
      doc.rows.add(EventRow(id: doc.newId('r'), event: event, conditions: [...when], actions: [...then], otherwise: [...otherwise], comment: comment));

  Map<String, Object?> game(String name) => {'game': name};

  BlockUse clicked() => b('event.clicked');
  BlockUse atLeast(String value, Object? amount) => b('cond.compare', {'a': game(value), 'op': '>=', 'b': amount});
  BlockUse add(Object? amount, String value) => b('act.add', {'amount': amount, 'target': game(value)});
  BlockUse take(Object? amount, String value) => b('act.subtract', {'amount': amount, 'target': game(value)});
  BlockUse sound(String name, num volume) => b('act.sound', {'sound': name, 'volume': volume});
  BlockUse show(String entity, List<Object> parts) => b('act.text', {'entityName': entity, 'text': {'parts': parts}});
}

RowsDoc _ember() {
  final l = _Logic();
  l.row(l.clicked(), then: [l.add(l.game('perTap'), 'sparks'), l.sound('click', 0.8)]);
  return l.doc;
}

RowsDoc _upgrade() {
  final l = _Logic();
  l.row(l.clicked(), when: [l.atLeast('sparks', l.game('cost'))], comment: 'Stronger taps, and the next one costs more', then: [
    l.take(l.game('cost'), 'sparks'),
    l.add(1, 'perTap'),
    l.add(10, 'cost'),
    l.sound('coin', 0.8),
  ], otherwise: [
    l.sound('hit', 0.5),
  ]);
  return l.doc;
}

RowsDoc _helper() {
  final l = _Logic();
  l.row(l.clicked(), when: [l.atLeast('sparks', TapBlocks.helperCost)], comment: 'A helper makes a spark every second', then: [
    l.take(TapBlocks.helperCost, 'sparks'),
    l.add(1, 'helpers'),
  ]);
  return l.doc;
}

RowsDoc _game() {
  final l = _Logic();
  l.row(l.b('event.every', {'seconds': 1}), comment: 'Helpers at work', then: [l.add(l.game('helpers'), 'sparks')]);
  l.row(l.b('event.frame'), then: [
    l.show('SparksText', [{'text': 'Sparks '}, l.game('sparks')]),
    l.show('UpgradeText', [{'text': 'Upgrade ('}, l.game('cost'), {'text': ')'}]),
  ]);
  return l.doc;
}

const _gameValues = [
  GameValue(name: 'sparks', type: GameValueType.number, initial: 0),
  GameValue(name: 'perTap', type: GameValueType.number, initial: 1),
  GameValue(name: 'cost', type: GameValueType.number, initial: 10),
  GameValue(name: 'helpers', type: GameValueType.number, initial: 0),
];

/// The template's project files: `game.values`, each `.rows` logic and its
/// generated `.rows.ember`.
Map<String, String> tapBlocksFiles() {
  final files = <String, String>{
    GameValues.fileName: const JsonEncoder.withIndent('  ').convert([for (final v in _gameValues) v.toJson()]),
  };
  for (final (name, doc) in [('Ember', _ember()), ('Upgrade', _upgrade()), ('Helper', _helper()), ('Game', _game())]) {
    final file = '$name${LogicFiles.rowsExtension}';
    files[file] = doc.toJsonText();
    files[LogicFiles.scriptOf(file)] = generateRows(doc, logicName: name, gameValues: _gameValues).source;
  }
  return files;
}

/// The portrait 360×640 scene: the Ember, two buttons and the texts.
EmberScene buildTapBlocksScene() {
  final scene = EmberScene(name: 'MainScene');
  const w = TapBlocks.width, h = TapBlocks.height;

  EmberEntity thing(String name, double x, double y, double width, double height, {int z = 0}) => EmberEntity(name: name)
    ..addComponent(Transform2DComponent(position: vm.Vector2(x, y), size: vm.Vector2(width, height), anchor: EmberAnchor.center, zIndex: z));

  EmberEntity label(String name, String text, double y, double size, Color color, {bool glow = false}) => EmberEntity(name: name)
    ..addComponent(UITextComponent(text: text, fontSize: size, color: color, anchor: EmberAnchor.topCenter, offset: vm.Vector2(0, y), glow: glow));

  scene.addEntity(EmberEntity(name: 'Camera')
    ..addComponent(Transform2DComponent(position: vm.Vector2(w / 2, h / 2), size: vm.Vector2.zero()))
    ..addComponent(Camera2DComponent(designWidth: w, designHeight: h, backgroundColor: const Color(0xFF160D0A))));

  // The Ember: a warm glow with embers rising from it, and a bright core on top.
  final ember = thing('Ember', w / 2, 270, 170, 170, z: 1)
    ..addComponent(FlameSpriteComponent(assetPath: TapBlocks.glow, tint: const Color(0xFFFF7A1A), smooth: true, additive: true))
    ..addComponent(ParticleEmitter2DComponent(preset: ParticlePreset.emberFire, glow: true));
  LogicFiles.attach(ember, 'Ember.rows');
  scene.addEntity(ember);
  scene.addEntity(thing('EmberCore', w / 2, 270, 80, 80, z: 2)
    ..addComponent(FlameSpriteComponent(assetPath: TapBlocks.glow, tint: const Color(0xFFFFE08A), smooth: true, additive: true)));

  // Upgrade: a panel with a star drawn on top of it (the star has no logic, so taps on it reach the panel).
  final upgrade = thing('Upgrade', w / 2, 470, 250, 64, z: 1)..addComponent(FlameSpriteComponent(assetPath: TapBlocks.panel, smooth: true));
  LogicFiles.attach(upgrade, 'Upgrade.rows');
  scene.addEntity(upgrade);
  scene.addEntity(thing('UpgradeLabel', 84, 470, 32, 32, z: 2)..addComponent(FlameSpriteComponent(assetPath: TapBlocks.star, columns: 2)));

  final helper = thing('Helper', w / 2, 560, 250, 56, z: 1)..addComponent(FlameSpriteComponent(assetPath: TapBlocks.panel, smooth: true));
  LogicFiles.attach(helper, 'Helper.rows');
  scene.addEntity(helper);

  // Game-wide rules live on the scene's Game object (no picture, nothing to tap).
  final game = LogicFiles.ensureGameObject(scene);
  LogicFiles.attach(game, 'Game.rows');

  scene.addEntity(label('Title', 'TAP THE EMBER', 26, 16, const Color(0xFFFFB46B)));
  scene.addEntity(label('SparksText', 'Sparks 0', 56, 34, Colors.white, glow: true));
  scene.addEntity(label('UpgradeText', 'Upgrade (10)', 457, 20, Colors.white));
  scene.addEntity(label('HelperText', 'Helper (${TapBlocks.helperCost}): +1 a second', 549, 16, Colors.white));
  return scene;
}
