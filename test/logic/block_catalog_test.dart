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

String render(BlockDef b) => b.code.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
      final slot = b.slots.firstWhere((s) => s.name == m[1]);
      return renderDefault(slot);
    });

String wrapForCheck(BlockDef b) {
  final code = render(b);
  return switch (b.kind) {
    BlockKind.event => 'var score = 0;\nvoid ${b.callback} { if (${code.isEmpty ? 'true' : code}) {} }',
    BlockKind.condition => 'var score = 0;\nvoid onUpdate(dt) { var other = self; if ($code) {} }',
    BlockKind.value => 'var score = 0;\nvoid onUpdate(dt) { var x = $code; }',
    _ => 'var score = 0;\nvoid onUpdate(dt) { var other = self; $code }',
  };
}

void main() {
  setUpAll(() => EmberScripts.instance); // registers the script API

  test('every friendly block compiles with its default slot values', () {
    for (final b in BlockCatalog.instance.friendly.where((b) => b.id != 'act.wait')) {
      expect(EmberScripts.check('t.ember', wrapForCheck(b)), isNull, reason: '${b.id}: ${wrapForCheck(b)}');
    }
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
    expect(BlockCatalog.instance.auto.every((b) => b.category == 'All of Ember Script'), isTrue);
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
    expect(b.label, 'When {action} is pressed or the screen is tapped');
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
