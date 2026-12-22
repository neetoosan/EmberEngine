import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';
import 'package:ember_engine/core/entity.dart';
import 'package:ember_engine/core/transform2d.dart';
import 'package:ember_engine/core/transform3d.dart';
import 'package:ember_engine/logic/block_catalog.dart';
import 'package:ember_engine/scripting/api.dart';
import 'package:ember_engine/scripting/script_library.dart';
import 'package:ember_engine/subsystems/two_d/sprite_animator.dart';

/// Minimal slot rendering for this test (the real one is renderSlot in the generator).
String renderDefault(SlotDef s) {
  final v = s.defaultValue;
  // State blocks are filled when dropped: a State value and one of its states.
  if (s.type == SlotType.stateValue) return 'Game.data.state';
  if (s.type == SlotType.stateOption) return '"ready"';
  if (s.type == SlotType.target) return 'findNearest("player")';
  if (v is num || v is bool) return '$v';
  if (v is Map) {
    if (v.containsKey('text')) return jsonEncode(v['text']);
    if (v.containsKey('game')) return 'Game.data.${v['game']}';
    if (v.containsKey('logic')) return '${v['logic']}';
    if (v.containsKey('kind')) return v['kind'] == 'any' ? 'true' : 'other.hasTag(${jsonEncode(v['value'])})';
  }
  if (s.type == SlotType.who || s.type == SlotType.choice || s.type == SlotType.expression || s.type == SlotType.code) return '$v';
  return jsonEncode('$v');
}

/// [b]'s code with default slot values ([variant]: that variant's code), as block b1.
String render(BlockDef b, [String? variant]) => (variant == null ? b.code : b.variants![variant]!).replaceAll('{#id}', 'b1').replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
      final slot = b.slots.firstWhere((s) => s.name == m[1]);
      return renderDefault(slot);
    });

/// What generated scripts declare for player controls.
const controlsState = 'var _ctlRun = 0;\nvar _ctlJumpHeld = false;\nvar _ctlJumpPressed = false;\nvar _ctlWalk = vec(0, 0);\nvar _patrolDir = -1;\nvar _patrolOn = false;\n';

String wrapForCheck(BlockDef b, [String? variant]) {
  final code = render(b, variant);
  final pre = 'var score = 0;\n$controlsState';
  return switch (b.kind) {
    BlockKind.event => '${pre}void ${b.callback} { var _ctlJumped = false; if (${code.isEmpty ? 'true' : code}) {} }',
    BlockKind.condition => '${pre}void onUpdate(dt) { var other = self; if ($code) {} }',
    BlockKind.value => '${pre}void onUpdate(dt) { var x = $code; }',
    _ => '${pre}void onUpdate(dt) { var other = self; $code }',
  };
}

void main() {
  setUpAll(() => EmberScripts.instance); // registers the script API

  test('every friendly block compiles with its default slot values, in every variant', () {
    for (final b in BlockCatalog.instance.friendly.where((b) => b.id != 'act.wait')) {
      for (final v in <String?>[...?b.variants?.keys, if (b.variants == null) null]) {
        expect(EmberScripts.check('t.ember', wrapForCheck(b, v)), isNull, reason: '${b.id} $v: ${wrapForCheck(b, v)}');
      }
    }
  });

  test('variant blocks: the variant slot is a choice slot with the variants as its choices, default included', () {
    final variantBlocks = BlockCatalog.instance.friendly.where((b) => b.variants != null).map((b) => b.id).toSet();
    expect(variantBlocks, {'act.platformControls', 'act.moveWithKeys', 'act.dirMove', 'cond.stateIs', 'cond.offScreen', 'act.faceRun', 'act.faceToward'});
    for (final id in variantBlocks) {
      final b = BlockCatalog.instance.byId(id)!;
      final slot = b.slot(b.variantSlot!)!;
      expect(slot.type, SlotType.choice, reason: id);
      expect(slot.choices, b.variants!.keys.toList(), reason: id);
      expect(slot.choices, contains(slot.defaultValue), reason: id);
      for (final code in b.variants!.values) {
        expect(code, isNot(contains('{${slot.name}}')), reason: 'choices never appear in the code');
      }
    }
  });

  test('Movement blocks in tray order; Every frame is now Always', () {
    expect([for (final b in BlockCatalog.instance.friendly) if (b.category == 'Movement') b.id], [
      'act.platformControls',
      'act.topDownControls',
      'act.moveWithKeys',
      'act.dirMove',
      'act.setPos',
      'act.move',
      'act.faceRun',
      'act.chase',
      'act.flee',
      'act.walkToward',
      'act.patrol',
      'act.faceToward',
      'act.bounce',
    ]);
    expect(BlockCatalog.instance.byId('event.frame')!.label, 'Always');
    expect(BlockCatalog.instance.byId('event.jumps')!.category, 'Events');
    for (final id in ['cond.running', 'cond.inAir', 'cond.walking']) {
      expect(BlockCatalog.instance.byId(id)!.category, 'Conditions');
    }
    expect(BlockCatalog.instance.byId('val.count')!.category, 'Numbers and info');
    expect(BlockCatalog.instance.byId('act.platformControls')!.help, contains('← → or A D to run. On phones: the on-screen joystick and Jump button.'));
    expect(BlockCatalog.instance.byId('act.platformControls')!.help, contains('Inspector'));
  });

  test('forObject keeps blocks whose missing components can be added', () {
    final sprite = EmberEntity(name: 'Sprite')..addComponent(Transform2DComponent(position: Vector2.zero()));
    expect(BlockCatalog.instance.forObject(sprite).map((b) => b.id), isNot(contains('act.platformControls')));
    final ids = BlockCatalog.instance.forObject(sprite, addable: {'CharacterController2DComponent'}).map((b) => b.id);
    expect(ids, containsAll(['act.platformControls', 'cond.running', 'event.jumps']));
    expect(ids, isNot(contains('act.faceRun')), reason: 'it also needs a sprite, which is not addable here');
    expect(BlockCatalog.missingOn(BlockCatalog.instance.byId('act.faceRun')!, sprite), ['CharacterController2DComponent', 'FlameSpriteComponent']);
  });

  test('ids are unique', () {
    final ids = [...BlockCatalog.instance.friendly, ...BlockCatalog.instance.auto].map((b) => b.id).toList();
    expect(ids.toSet().length, ids.length);
  });

  test('every label placeholder is a slot and every slot is in the label', () {
    for (final b in BlockCatalog.instance.friendly) {
      final names = RegExp(r'\{(\w+)\}').allMatches(b.label).map((m) => m[1]).toSet();
      expect(names, b.slots.map((s) => s.name).toSet(), reason: b.id);
    }
  });

  test('events name their callback; other kinds do not', () {
    for (final b in BlockCatalog.instance.friendly) {
      expect(b.callback != null, b.kind == BlockKind.event, reason: b.id);
    }
  });

  test('auto blocks cover every global API entry', () {
    final globals = ScriptApi.globals.where((e) => e.name != 'logicRan').map((e) => 'auto.${e.name}').toSet();
    expect(BlockCatalog.instance.auto.map((b) => b.id).toSet(), containsAll(globals));
    expect(BlockCatalog.instance.auto.every((b) => b.category == 'Everything else (code)'), isTrue);
  });

  test('forObject hides blocks whose component is missing and marks 2D-only on 3D objects', () {
    final cube = EmberEntity(name: 'Cube')..addComponent(Transform3DComponent());
    final ids3d = BlockCatalog.instance.forObject(cube).map((b) => b.id).toSet();
    expect(ids3d, contains('event.touched'));
    expect(BlockCatalog.instance.byId('event.touched')!.twoDOnly, isTrue);
    expect(ids3d, isNot(contains('act.anim')));

    final hero = EmberEntity(name: 'Hero')
      ..addComponent(Transform2DComponent(position: Vector2.zero()))
      ..addComponent(SpriteAnimatorComponent(clips: 'idle=0'));
    expect(BlockCatalog.instance.forObject(hero).map((b) => b.id), contains('act.anim'));
  });

  test('"pressed or tapped" is one frame event for one-button games', () {
    final b = BlockCatalog.instance.byId('event.actionOrTap')!;
    expect(b.isFrameEvent, isTrue);
    expect(b.label, 'When the {action} button is pressed or the screen is tapped');
    expect(EmberScripts.check('t.ember', wrapForCheck(b)), isNull);
    expect(b.code, 'Input.actionPressed({action}) || Input.click');
  });

  test('blocks that need dt say so', () {
    expect(BlockCatalog.instance.byId('act.move')!.needsDt, isTrue);
    expect(BlockCatalog.instance.byId('act.addPerSecond')!.needsDt, isTrue);
    expect(BlockCatalog.instance.byId('act.add')!.needsDt, isFalse);
  });

  test('the Set text block opens the Text editor first; other expression slots do not', () {
    final text = BlockCatalog.instance.byId('act.text')!.slot('text')!;
    expect(text.textFirst, isTrue);
    expect(text.type, SlotType.expression);
    expect(text.defaultValue, {'text': 'Hello'});
    expect(BlockCatalog.instance.byId('act.set')!.slot('value')!.textFirst, isFalse);
    expect(BlockCatalog.instance.friendly.expand((b) => b.slots).where((s) => s.textFirst).length, 1);
  });
}
