/// Object values (a logic's own values) as Settings or Memory, worked out
/// from the rows: nothing is stored.
///
/// - **Memory**: a value some block in the logic changes while playing (Set,
///   Add, Take, Change per second, Raise, Lower, Switch, or Custom code
///   assigning it).
/// - **Settings**: every other value. The rows only read it, so it is what
///   you change per object in the Inspector.
library;

import 'block_catalog.dart';
import 'rows_model.dart';

/// Blocks that change their value: the slot naming it.
const Map<String, String> writingBlocks = {
  'act.set': 'target',
  'act.add': 'target',
  'act.subtract': 'target',
  'act.addPerSecond': 'target',
  'act.raiseTo': 'target',
  'act.lowerTo': 'target',
  'act.setState': 'value',
};

/// True if Ember Script [code] assigns [name] (`name =`, `+=`, `-=`, `*=`,
/// `/=`, `??=`, `++`, `--`), not a field like `self.name` or `other.name`,
/// and not a declaration of its own (`var name = 1;`, `final`, `const`: a new local).
bool codeWrites(String code, String name) {
  final n = RegExp.escape(name);
  return RegExp('(?<![\\w.\$])(?<!\\b(?:var|final|const)\\s+)$n\\s*(?:(?:[-+*/%]|\\?\\?)?=(?!=)|\\+\\+|--)').hasMatch(code) ||
      RegExp('(?:\\+\\+|--)\\s*$n(?![\\w(])').hasMatch(code);
}

/// The names of [doc]'s values that its rows change: Memory. Rows that are
/// turned off count too, so turning a row off doesn't move a value.
Set<String> memoryValues(RowsDoc doc, {BlockCatalog? catalog}) {
  final cat = catalog ?? BlockCatalog.instance;
  final names = {for (final v in doc.values) v.name};
  final out = <String>{};
  for (final row in doc.rows) {
    for (final use in row.blocks) {
      final slot = writingBlocks[use.blockId];
      if (slot != null) {
        final def = cat.byId(use.blockId);
        final ref = use.args[slot] ?? def?.slot(slot)?.defaultValue;
        if (ref is Map && ref['logic'] is String && names.contains(ref['logic'])) out.add(ref['logic'] as String);
      }
      final def = cat.byId(use.blockId);
      if (def == null) continue;
      for (final s in def.slots.where((s) => s.type == SlotType.code)) {
        final code = use.args[s.name] ?? s.defaultValue;
        if (code is! String) continue;
        for (final name in names) {
          if (codeWrites(code, name)) out.add(name);
        }
      }
    }
  }
  return out;
}

/// The names of [doc]'s values that its rows only read, in order: Settings.
List<String> settingValues(RowsDoc doc, {BlockCatalog? catalog}) {
  final memory = memoryValues(doc, catalog: catalog);
  return [for (final v in doc.values) if (!memory.contains(v.name)) v.name];
}
