/// Game states: State values (a text that is always one of a named list) and
/// the blocks that use them.
///
/// Pure Dart: what the Values dialog and the Doctor need to keep blocks in
/// step when states are renamed or removed, and to turn text compares into
/// state blocks.
library;

import '../scripting/game_values.dart';
import 'block_catalog.dart';
import 'rows_model.dart';

/// The longest a state name can be.
const int maxStateLength = GameValue.maxStateLength;

final RegExp _lineBreak = RegExp('[\r\n\u0085\u2028\u2029]');

/// Why [name] can't be a state name, or null if it can. Any text up to
/// [maxStateLength] characters without line breaks (spaces and quotes are fine).
String? stateNameError(String name) {
  if (_lineBreak.hasMatch(name)) return "A state name can't have a line break: \"${name.replaceAll(_lineBreak, ' ')}\".";
  final t = name.trim();
  if (t.isEmpty) return 'A state needs a name.';
  if (t.length > maxStateLength) return 'The state "$t" is too long: $maxStateLength characters at most.';
  return null;
}

/// True if slot value [v] points at the [kind] (`game` / `logic`) value [name].
bool _points(Object? v, String kind, String name) => v is Map && v[kind] == name;

/// The value slot of a state block, or null for other blocks.
SlotDef? _valueSlot(BlockDef def) => def.slots.where((s) => s.type == SlotType.stateValue).firstOrNull;

/// The state blocks in [doc] pointing at the [kind] value [value].
Iterable<(BlockUse, BlockDef)> _stateBlocks(RowsDoc doc, String kind, String value) sync* {
  for (final b in doc.rows.expand((r) => r.blocks)) {
    final def = BlockCatalog.instance.byId(b.blockId);
    final slot = def == null ? null : _valueSlot(def);
    if (slot != null && _points(b.args[slot.name] ?? slot.defaultValue, kind, value)) yield (b, def!);
  }
}

/// How many blocks in [doc] name [state] of the [kind] value [value].
int stateUses(RowsDoc doc, String kind, String value, String state) => _stateBlocks(doc, kind, value)
    .where((e) => e.$2.slots.any((s) => s.type == SlotType.stateOption && e.$1.args[s.name] == state))
    .length;

/// Renames states of the [kind] value [value] in [doc] ([renames]: old → new,
/// all at once, so swapping two names works). True if a block changed.
bool renameStates(RowsDoc doc, String kind, String value, Map<String, String> renames) {
  var changed = false;
  for (final (b, def) in _stateBlocks(doc, kind, value).toList()) {
    for (final s in def.slots.where((s) => s.type == SlotType.stateOption)) {
      final old = b.args[s.name];
      final to = old is String ? renames[old] : null;
      if (to != null && to != old) {
        b.args[s.name] = to;
        changed = true;
      }
    }
  }
  return changed;
}

/// The text of a typed text slot value (`{'text': …}`), or null.
String? _textOf(Object? v) => v is Map && v.length == 1 && v['text'] is String ? v['text'] as String : null;

/// The text a compare (`==` / `!=`, the value on either side) checks the value against.
String? _comparedText(BlockUse b, String kind, String value) {
  if (b.blockId != 'cond.compare') return null;
  final op = b.args['op'];
  if (op != '==' && op != '!=') return null;
  final a = b.args['a'], c = b.args['b'];
  if (_points(a, kind, value)) return _textOf(c);
  if (_points(c, kind, value)) return _textOf(a);
  return null;
}

/// The text a Set block sets the value to.
String? _setText(BlockUse b, String kind, String value) =>
    b.blockId == 'act.set' && _points(b.args['target'], kind, value) ? _textOf(b.args['value']) : null;

/// The texts [doc] compares the [kind] value [value] with (and, with [sets],
/// sets it to), in the order they first appear.
List<String> textsUsedWith(RowsDoc doc, String kind, String value, {bool sets = true}) {
  final out = <String>[];
  for (final b in doc.rows.expand((r) => r.blocks)) {
    final t = _comparedText(b, kind, value) ?? (sets ? _setText(b, kind, value) : null);
    if (t != null && !out.contains(t)) out.add(t);
  }
  return out;
}

/// How many compares and Set blocks of [value] [convertToStateBlocks] would
/// turn into state blocks ([states]: text → the state it becomes).
({int compares, int sets}) convertibleBlocks(RowsDoc doc, String kind, String value, Map<String, String> states) {
  var compares = 0, sets = 0;
  for (final b in doc.rows.expand((r) => r.blocks)) {
    if (states.containsKey(_comparedText(b, kind, value))) compares++;
    if (states.containsKey(_setText(b, kind, value))) sets++;
  }
  return (compares: compares, sets: sets);
}

/// Turns `value == "x"` / `!=` compares into "value is / is not X" and
/// "Set value to x" into "Switch value to X", for every text x in [states]
/// (text → the state X it becomes: a chip renamed while converting). The
/// blocks keep their ids; with unrenamed states the generated code stays
/// the same. Other texts are left alone. True if a block changed.
bool convertToStateBlocks(RowsDoc doc, String kind, String value, Map<String, String> states) {
  var changed = false;
  final ref = {kind: value};
  for (final r in doc.rows) {
    for (var i = 0; i < r.conditions.length; i++) {
      final c = r.conditions[i], t = states[_comparedText(c, kind, value)];
      if (t == null) continue;
      r.conditions[i] = BlockUse(id: c.id, blockId: 'cond.stateIs', args: {'value': {...ref}, 'is': c.args['op'] == '==' ? 'is' : 'is not', 'state': t});
      changed = true;
    }
    for (final list in [r.actions, r.otherwise]) {
      for (var i = 0; i < list.length; i++) {
        final a = list[i], t = states[_setText(a, kind, value)];
        if (t == null) continue;
        list[i] = BlockUse(id: a.id, blockId: 'act.setState', args: {'value': {...ref}, 'state': t});
        changed = true;
      }
    }
  }
  return changed;
}

/// What a Values dialog changed about states, by each value's name when
/// the dialog opened.
class StateEdits {
  /// Value → (old state → new state).
  final Map<String, Map<String, String>> renames;

  /// Values whose text compares and Set blocks become state blocks: for
  /// each, text → the state it becomes.
  final Map<String, Map<String, String>> convert;

  const StateEdits({this.renames = const {}, this.convert = const {}});

  bool get isEmpty => renames.isEmpty && convert.isEmpty;

  /// Renames per-object overrides ([vars] of an object using a logic whose
  /// logic values these edits are about). True if one changed.
  bool applyToVars(Map<String, Object?> vars, void Function(String name, String state) set) {
    var changed = false;
    for (final e in renames.entries) {
      final v = vars[e.key];
      final to = v is String ? e.value[v] : null;
      if (to != null && to != v) {
        set(e.key, to);
        changed = true;
      }
    }
    return changed;
  }

  /// Applies the edits to [doc], whose values of [kind] they are about. True if it changed.
  bool applyTo(RowsDoc doc, String kind) {
    var changed = false;
    for (final e in renames.entries) {
      changed = renameStates(doc, kind, e.key, e.value) | changed;
    }
    for (final e in convert.entries) {
      changed = convertToStateBlocks(doc, kind, e.key, e.value) | changed;
    }
    return changed;
  }
}

/// Where values of one kind (`game` or `logic`) are used: the logics to
/// look in, by their display name, and (for logic values) the objects
/// using the logic, with their Inspector values.
class StateUses {
  final String kind;
  final Map<String, RowsDoc> logics;
  final List<({String name, Map<String, Object?> vars})> objects;
  const StateUses(this.kind, this.logics, {this.objects = const []});

  /// Blocks naming [state] of [value], the logics they are in (sorted), and
  /// the objects whose own value is [state].
  ({int count, List<String> logics, List<String> objects}) uses(String value, String state) {
    var count = 0;
    final where = <String>[];
    for (final e in logics.entries) {
      final n = stateUses(e.value, kind, value, state);
      if (n > 0) where.add(e.key);
      count += n;
    }
    return (count: count, logics: where..sort(), objects: [for (final o in objects) if (o.vars[value] == state) o.name]);
  }

  /// "'chase' is used by 2 blocks in Enemy and 1 object (Enemy 3). Change
  /// them first.", or null when nothing uses [state].
  String? inUse(String value, String state) {
    final u = uses(value, state);
    String n(int count, String what) => '$count $what${count == 1 ? '' : 's'}';
    final parts = [
      if (u.count > 0) '${n(u.count, 'block')} in ${u.logics.join(', ')}',
      if (u.objects.isNotEmpty) '${n(u.objects.length, 'object')} (${u.objects.join(', ')})',
    ];
    return parts.isEmpty ? null : "'$state' is used by ${parts.join(' and ')}. Change them first.";
  }

  /// The texts [value] is compared with or set to, anywhere.
  List<String> texts(String value) => {for (final d in logics.values) ...textsUsedWith(d, kind, value)}.toList();

  ({int compares, int sets}) convertible(String value, Map<String, String> states) {
    var compares = 0, sets = 0;
    for (final d in logics.values) {
      final c = convertibleBlocks(d, kind, value, states);
      compares += c.compares;
      sets += c.sets;
    }
    return (compares: compares, sets: sets);
  }
}
