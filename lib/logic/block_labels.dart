/// How blocks read: slot labels, choice labels, the touch filter, units and
/// whole block sentences. Shared by the chips, the tray, row comments and
/// problem messages. Display only: nothing here is stored or becomes code.
library;

import 'block_catalog.dart';
import 'rows_model.dart';
import 'text_parts.dart';

/// What [s] is called in the tray and in problem messages.
String slotLabel(SlotDef s) => s.label ?? s.name;

/// The words for the choice [value] of [s] (the value itself if it has none).
String choiceLabel(SlotDef s, Object? value) => s.choiceLabels['$value'] ?? '$value';

/// "When it touches …": anything, anything tagged player, the object named ScoreGate.
String touchFilterLabel(Object? filter) {
  final kind = filter is Map ? filter['kind'] : null, what = filter is Map ? '${filter['value'] ?? ''}' : '';
  return switch (kind) {
    'any' => 'anything',
    'name' => 'the object named $what',
    _ => 'anything tagged $what',
  };
}

/// What an enemy follows: the nearest thing tagged player, the object named
/// Hero, the mouse or finger.
String targetLabel(Object? target) {
  final t = target is Map ? target : const {};
  return switch (t['kind']) {
    'nearest' => 'the nearest thing tagged ${_orDots(t['tag'])}',
    'name' => 'the object named ${_orDots(t['name'])}',
    'pointer' => 'the mouse or finger',
    _ => '…',
  };
}

String _orDots(Object? s) => s is String && s.trim().isNotEmpty ? s : '…';

/// The word shown after [value] in [s], if it has one: "second" for 1,
/// "seconds" otherwise.
String? unitOf(SlotDef s, Object? value) {
  final unit = s.unit;
  if (unit == null) return null;
  final v = value ?? s.defaultValue;
  return v is num && v == 1 ? (s.unitOne ?? unit) : unit;
}

/// A short form of a slot value. [comment]: for a one-line `//` row comment
/// (typed text in quotes as typed), else for a chip's pill.
String slotText(SlotDef slot, Object? value, {bool comment = false, BlockCatalog? catalog}) {
  final v = value ?? slot.defaultValue;
  if (slot.type == SlotType.choice || slot.type == SlotType.who) return choiceLabel(slot, v);
  if (slot.type == SlotType.entityFilter) return touchFilterLabel(v);
  if (slot.type == SlotType.target) return targetLabel(v);
  if (comment && slot.type == SlotType.stateOption) return '"${v ?? ''}"';
  return switch (v) {
    final Map m when m['game'] != null => '${m['game']}',
    final Map m when m['logic'] != null => '${m['logic']}',
    final Map m when m['text'] != null => comment ? '"${m['text']}"' : textPartsDisplay([TextPiece('${m['text']}')]),
    final Map m when m.containsKey('parts') => textPartsOf(m) == null ? 'damaged text' : textPartsDisplay(textPartsOf(m)!, max: comment ? 200 : 40),
    final Map m when m['formula'] != null => '${m['formula']}',
    final Map m when m['block'] is Map => _valueBlock(m['block'] as Map, comment: comment, catalog: catalog),
    null => '…',
    _ => comment ? '$v' : '$v'.replaceAll('\n', ' ⏎ '),
  };
}

String _valueBlock(Map json, {required bool comment, BlockCatalog? catalog}) {
  try {
    final use = BlockUse.fromJson(json);
    final def = (catalog ?? BlockCatalog.instance).byId(use.blockId);
    return def == null ? 'value' : blockSentence(def, use, comment: comment, catalog: catalog);
  } on FormatException {
    return 'value';
  }
}

/// [def]'s label with every slot filled in from [use], and units after them:
/// "Every 1 second", "Remove this", "score is at least 10".
String blockSentence(BlockDef def, BlockUse use, {bool comment = false, BlockCatalog? catalog}) =>
    def.label.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
      final slot = def.slot(m[1]!);
      if (slot == null) return m[0]!;
      final value = use.args[slot.name];
      final unit = unitOf(slot, value);
      final text = slotText(slot, value, comment: comment, catalog: catalog);
      return unit == null ? text : '$text $unit';
    });

/// The tray's text for [def]: slots shown as `[label]`, followed by their
/// unit ("Move with the arrow keys at [speed] pixels a second").
String trayLabel(BlockDef def) =>
    def.trayText ??
    def.label.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
      final slot = def.slot(m[1]!);
      if (slot == null) return '[${m[1]}]';
      final label = slotLabel(slot), unit = slot.unit;
      return unit == null || unit == label ? '[$label]' : '[$label] $unit';
    });

/// True if tray search for [query] finds [def]: by its words, its slots'
/// and choices' words, its search words, its category or its id.
bool trayMatches(BlockDef def, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  final words = [
    def.label,
    trayLabel(def),
    def.id,
    def.category,
    ?def.doc,
    ...def.searchWords,
    for (final s in def.slots) ...s.choiceLabels.values,
  ];
  return words.any((w) => w.toLowerCase().contains(q));
}
