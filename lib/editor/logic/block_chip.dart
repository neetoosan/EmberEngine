import 'package:flutter/material.dart';

import '../../core/engine_loop.dart';
import '../../logic/block_catalog.dart';
import '../../logic/block_labels.dart';
import '../../logic/logic_files.dart';
import '../../logic/logic_trace.dart';
import '../../logic/rows_model.dart';
import '../../logic/text_parts.dart';
import '../../scripting/game_values.dart';
import '../../scripting/script_library.dart';
import '../theme/ember_theme.dart';
import 'text_values_dialog.dart';

/// Short text for a slot value, as shown on its pill.
String slotDisplay(SlotDef slot, Object? value) => slotText(slot, value);

/// Accent color for a block kind.
Color blockColor(BlockKind kind) => switch (kind) {
      BlockKind.event => EmberTheme.accentFlame,
      BlockKind.condition => EmberTheme.accentBlue,
      BlockKind.action => EmberTheme.accentAmber,
      BlockKind.value => EmberTheme.accentGreen,
      BlockKind.flow => EmberTheme.accentEmber,
    };

/// Turns what the user typed into an expression slot value, or an error.
(Object?, String?) parseExpression(String text) {
  final t = text.trim();
  if (t.isEmpty) return (null, 'Type a number, "some text" or a formula.');
  final n = num.tryParse(t);
  if (n != null) return (n, null);
  if (t == 'true' || t == 'false') return (t == 'true', null);
  if (t.length >= 2 && t.startsWith('"') && t.endsWith('"')) return ({'text': t.substring(1, t.length - 1)}, null);
  if (EmberScripts.check('formula', 'var _f = ($t);') != null) return (null, 'This formula has a mistake.');
  return ({'formula': t}, null);
}

/// One block placed in a row: its label, with each slot as a tappable pill.
class BlockChip extends StatelessWidget {
  final BlockUse use;
  final String logicFile;
  final bool readOnly;
  final ValueChanged<BlockUse> onChanged;
  final VoidCallback? onRemove;
  final String? problem;

  /// The logic's own values (offered in value pickers).
  final List<String> logicValues;

  /// The same values with their types and starting values (for the Text
  /// editor's preview). Values only named in [logicValues] preview as blank.
  final List<LogicValue> logicValueDefs;

  /// Offered by a state block's value pill when there is no State value yet.
  final VoidCallback? onMakeStateValue;

  const BlockChip({
    super.key,
    required this.use,
    required this.logicFile,
    required this.readOnly,
    required this.onChanged,
    this.onRemove,
    this.problem,
    this.logicValues = const [],
    this.logicValueDefs = const [],
    this.onMakeStateValue,
  });

  @override
  Widget build(BuildContext context) {
    final def = BlockCatalog.instance.byId(use.blockId);
    if (def == null) {
      return _frame(
        key: Key('chip-problem-${use.id}'),
        color: EmberTheme.accentRed,
        border: EmberTheme.accentRed,
        children: [Text('A block from a newer Ember ("${use.blockId}")', style: const TextStyle(fontSize: 12, color: EmberTheme.accentRed))],
        tooltip: problem,
      );
    }
    final script = LogicFiles.scriptOf(logicFile);
    return ListenableBuilder(
      listenable: LogicTrace.instance,
      builder: (context, _) {
        final lit = LogicTrace.instance.isLit(script, use.id);
        final keyName = problem != null ? 'chip-problem-${use.id}' : (lit ? 'chip-lit-${use.id}' : 'chip-${use.id}');
        return _frame(
          key: Key(keyName),
          color: blockColor(def.kind),
          border: problem != null ? EmberTheme.accentRed : (lit ? EmberTheme.accentAmber : EmberTheme.borderMedium),
          glow: lit,
          tooltip: problem,
          children: [
            Text(def.icon, style: TextStyle(fontSize: 12, color: blockColor(def.kind))),
            const SizedBox(width: 6),
            ..._labelParts(context, def),
            if (onRemove != null && !readOnly) ...[
              const SizedBox(width: 4),
              InkWell(
                onTap: onRemove,
                child: const Icon(Icons.close, size: 12, color: EmberTheme.textMuted),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _frame({required Key key, required Color color, required Color border, required List<Widget> children, bool glow = false, String? tooltip}) {
    final box = AnimatedContainer(
      key: key,
      duration: const Duration(milliseconds: 150),
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: EmberTheme.surfaceCard,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border, width: glow ? 1.6 : 1),
        boxShadow: glow ? [BoxShadow(color: EmberTheme.accentAmber.withValues(alpha: 0.35), blurRadius: 8)] : null,
      ),
      child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 0, runSpacing: 4, children: children),
    );
    return tooltip == null ? box : Tooltip(message: tooltip, child: box);
  }

  List<Widget> _labelParts(BuildContext context, BlockDef def) {
    final parts = <Widget>[];
    var last = 0;
    for (final m in RegExp(r'\{(\w+)\}').allMatches(def.label)) {
      final text = def.label.substring(last, m.start).trim();
      if (text.isNotEmpty) parts.add(_text(text));
      final slot = def.slot(m[1]!);
      if (slot != null) {
        parts.add(_pill(context, slot));
        final unit = unitOf(slot, use.args[slot.name]);
        if (unit != null) parts.add(_text(unit));
      }
      last = m.end;
    }
    final tail = def.label.substring(last).trim();
    if (tail.isNotEmpty) parts.add(_text(tail));
    return parts;
  }

  Widget _text(String s) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Text(s, style: const TextStyle(fontSize: 12, color: EmberTheme.textPrimary)),
      );

  Widget _pill(BuildContext context, SlotDef slot) {
    final label = slotDisplay(slot, use.args[slot.name]);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: readOnly ? null : () => _edit(context, slot),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(color: EmberTheme.surfaceActive, borderRadius: BorderRadius.circular(4)),
          child: Text(label, style: const TextStyle(fontSize: 12, color: EmberTheme.textPrimary)),
        ),
      ),
    );
  }

  void _set(SlotDef slot, Object? value) {
    final args = Map<String, Object?>.of(use.args)..[slot.name] = value;
    onChanged(use.copyWith(args: args));
  }

  Future<void> _edit(BuildContext context, SlotDef slot) async {
    final current = use.args[slot.name] ?? slot.defaultValue;
    final games = [for (final v in GameValues.instance.all) v.name];
    switch (slot.type) {
      case SlotType.choice:
      case SlotType.who:
        final v = await _menu(context, [for (final c in slot.choices) (choiceLabel(slot, c), c)]);
        if (v != null) _set(slot, v);
      case SlotType.flag:
        final v = await _menu(context, [('yes', true), ('no', false)]);
        if (v != null) _set(slot, v);
      case SlotType.gameValue:
        final v = await _menu(context, [for (final g in games) (g, g)]);
        if (v != null) _set(slot, v);
      case SlotType.logicValue:
        final v = await _menu(context, [for (final l in logicValues) (l, l)]);
        if (v != null) _set(slot, v);
      case SlotType.valueRef:
        // Add / Take / Change-per-second do arithmetic: number values only.
        final numbers = slot.name == 'target' && numberTargetBlocks.contains(use.blockId);
        bool isNumber(GameValueType? t) => !numbers || t == null || t == GameValueType.number;
        final v = await _menu(context, [
          for (final g in GameValues.instance.all)
            if (isNumber(g.type)) ('${g.name} (game)', {'game': g.name}),
          for (final l in logicValues)
            if (isNumber(logicValueDefs.where((d) => d.name == l).firstOrNull?.type)) (l, {'logic': l}),
        ]);
        if (v != null) _set(slot, v);
      case SlotType.stateValue:
        final refs = [
          for (final g in GameValues.instance.all)
            if (g.isState) ('${g.name} (game)', <String, Object?>{'game': g.name}),
          for (final l in logicValueDefs)
            if (l.isState) (l.name, <String, Object?>{'logic': l.name}),
        ];
        if (refs.isEmpty) {
          final make = onMakeStateValue;
          if (make == null) return;
          if (await _menu(context, [('Make a state value…', true)]) == true) make();
          return;
        }
        final v = await _menu(context, refs);
        if (v is! Map) return;
        // A state the new value doesn't have becomes its first state.
        final states = _statesOf(v) ?? const <String>[];
        final args = Map<String, Object?>.of(use.args)..[slot.name] = v;
        for (final s in BlockCatalog.instance.byId(use.blockId)!.slots.where((s) => s.type == SlotType.stateOption)) {
          if (!states.contains(args[s.name])) args[s.name] = states.firstOrNull;
        }
        onChanged(use.copyWith(args: args));
      case SlotType.stateOption:
        final states = _statesOf(use.args['value']) ?? const <String>[];
        final v = await _menu(context, [for (final s in states) (s, s)]);
        if (v != null) _set(slot, v);
      case SlotType.entityFilter:
        final v = await showDialog<Object?>(context: context, builder: (_) => _FilterDialog(initial: current));
        if (v != null) _set(slot, v);
      case SlotType.target:
        final kind = await _menu(context, const [
          ('The nearest thing tagged…', 'nearest'),
          ('The object named…', 'name'),
          ('The mouse or finger', 'pointer'),
        ]);
        if (kind == null || !context.mounted) return;
        if (kind == 'pointer') {
          _set(slot, {'kind': 'pointer'});
          return;
        }
        // Tag or name: typed, or picked from the scene's tags or objects.
        final key = kind == 'name' ? 'name' : 'tag';
        final was = current is Map && current['kind'] == kind ? '${current[key] ?? ''}' : '';
        final v = await _textDialog(context, slot, was, (t) => t.trim().isEmpty ? (null, kind == 'name' ? 'Type a name.' : 'Type a tag.') : (t.trim(), null),
            title: kind == 'name' ? 'The object named…' : 'The nearest thing tagged…',
            suggestions: _suggestions(kind == 'name' ? SlotType.entityName : SlotType.tag));
        if (v != null) _set(slot, {'kind': kind, key: v});
      case SlotType.number:
        final v = await _textDialog(context, slot, current is num ? '$current' : '', (t) {
          final n = num.tryParse(t.trim());
          return n == null ? (null, 'Type a number.') : (n, null);
        });
        if (v != null) _set(slot, v);
      case SlotType.expression:
        final asText = _asText(current);
        // Text-first slots, and any slot already holding a text with values.
        if (asText != null && (slot.textFirst || (current is Map && current.containsKey('parts')))) {
          final v = await _textValues(context, asText);
          if (v != null) _set(slot, v);
          return;
        }
        final initial = switch (current) {
          final Map m when m['text'] != null => '"${m['text']}"',
          final Map m when m['formula'] != null => '${m['formula']}',
          final Map m when m['logic'] != null => '${m['logic']}',
          final Map m when m['game'] != null => 'Game.data["${m['game']}"]',
          null => '',
          final Map _ => '',
          _ => '$current',
        };
        final v = await _textDialog(context, slot, initial, parseExpression, picks: [
          for (final g in games) ('$g (game)', {'game': g}),
          for (final l in logicValues) (l, {'logic': l}),
        ], textWithValues: true);
        if (!context.mounted) return;
        if (identical(v, _openTextEditor)) {
          final t = await _textValues(context, asText ?? const []);
          if (t != null) _set(slot, t);
        } else if (v != null) {
          _set(slot, v);
        }
      case SlotType.code:
        final v = await _textDialog(context, slot, '${current ?? ''}', (t) {
          final ok = EmberScripts.check('code', 'void _f(dt, other) {\n$t\n}') == null;
          return ok ? (t, null) : (null, 'This code has a mistake.');
        }, multiline: true);
        if (v != null) _set(slot, v);
      default:
        final v = await _textDialog(context, slot, '${current ?? ''}', (t) => t.trim().isEmpty ? (null, 'Type a name.') : (t.trim(), null),
            suggestions: _suggestions(slot.type));
        if (v != null) _set(slot, v);
    }
  }

  /// The states of the State value [ref] points at (null: not a State value).
  List<String>? _statesOf(Object? ref) {
    if (ref is! Map) return null;
    if (ref['game'] is String) return GameValues.instance.byName(ref['game'] as String)?.states;
    return logicValueDefs.where((l) => l.name == ref['logic']).firstOrNull?.states;
  }

  /// [v] as a text with values, if it can be one: text, parts, a single
  /// value, a number or a flag. Null for formulas and value blocks.
  static List<TextPart>? _asText(Object? v) => textPartsOf(v) ?? (v is num || v is bool ? [TextPiece('$v')] : null);

  Future<Object?> _textValues(BuildContext context, List<TextPart> initial) {
    final defs = [
      ...logicValueDefs,
      for (final name in logicValues)
        if (!logicValueDefs.any((d) => d.name == name)) LogicValue(name: name, type: GameValueType.text, initial: ''),
    ];
    return showDialog<Object?>(
      context: context,
      builder: (_) => TextValuesDialog(initial: initial, logic: defs, game: GameValues.instance.all),
    );
  }

  List<String> _suggestions(SlotType type) {
    final scene = EmberEngine.instance.activeScene;
    final names = <String>{};
    switch (type) {
      case SlotType.tag:
        for (final e in scene.allEntities) {
          names.addAll(e.tags);
        }
      case SlotType.entityName:
      case SlotType.spawnTemplate:
        for (final e in scene.allEntities) {
          names.add(e.name);
        }
      case SlotType.sound:
        names.addAll(const ['coin', 'jump', 'hit', 'laser', 'explosion', 'click']);
      case SlotType.action:
        names.addAll(const ['jump', 'fire', 'interact', 'pause']);
      case SlotType.key:
        names.addAll(const ['Space', 'Enter', 'Up', 'Down', 'Left', 'Right', 'W', 'A', 'S', 'D']);
      default:
        break;
    }
    return names.toList()..sort();
  }

  Future<Object?> _menu(BuildContext context, List<(String, Object)> items) async {
    if (items.isEmpty) return null;
    final box = context.findRenderObject() as RenderBox?;
    final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    return showMenu<Object>(
      context: context,
      position: RelativeRect.fromLTRB(origin.dx, origin.dy + (box?.size.height ?? 0), origin.dx + 1, 0),
      items: [for (final (label, value) in items) PopupMenuItem(value: value, child: Text(label, style: const TextStyle(fontSize: 12)))],
    );
  }

  Future<Object?> _textDialog(
    BuildContext context,
    SlotDef slot,
    String initial,
    (Object?, String?) Function(String) parse, {
    bool multiline = false,
    List<String> suggestions = const [],
    List<(String, Object)> picks = const [],
    bool textWithValues = false,
    String? title,
  }) =>
      showDialog<Object?>(
        context: context,
        builder: (_) => _SlotTextDialog(
          title: title ?? slotLabel(slot),
          initial: initial,
          parse: parse,
          multiline: multiline,
          suggestions: suggestions,
          picks: picks,
          textWithValues: textWithValues,
        ),
      );
}

/// What the formula dialog pops when "Text with values" is chosen.
const Object _openTextEditor = #openTextEditor;

class _SlotTextDialog extends StatefulWidget {
  final String title, initial;
  final (Object?, String?) Function(String) parse;
  final bool multiline;
  final List<String> suggestions;
  final List<(String, Object)> picks;

  /// Offers a "Text with values" button that hands over to the Text editor.
  final bool textWithValues;
  const _SlotTextDialog({
    required this.title,
    required this.initial,
    required this.parse,
    required this.multiline,
    required this.suggestions,
    required this.picks,
    this.textWithValues = false,
  });

  @override
  State<_SlotTextDialog> createState() => _SlotTextDialogState();
}

class _SlotTextDialogState extends State<_SlotTextDialog> {
  late final TextEditingController _c = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _check() => setState(() => _error = _c.text.isEmpty ? null : widget.parse(_c.text).$2);

  void _ok() {
    final (value, error) = widget.parse(_c.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: EmberTheme.surfacePanel,
      title: Text(widget.title, style: const TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: _c,
            autofocus: true,
            maxLines: widget.multiline ? 8 : 1,
            style: widget.multiline ? EmberTheme.codeStyle.copyWith(fontSize: 12) : const TextStyle(fontSize: 13),
            onChanged: (_) => _check(),
            onSubmitted: widget.multiline ? null : (_) => _ok(),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_error!, style: const TextStyle(fontSize: 11, color: EmberTheme.accentRed)),
            ),
          if (widget.picks.isNotEmpty || widget.suggestions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (label, value) in widget.picks)
                ActionChip(label: Text(label, style: const TextStyle(fontSize: 11)), onPressed: () => Navigator.of(context).pop(value)),
              for (final s in widget.suggestions)
                ActionChip(label: Text(s, style: const TextStyle(fontSize: 11)), onPressed: () => setState(() => _c.text = s)),
            ]),
          ],
        ]),
      ),
      actions: [
        if (widget.textWithValues)
          TextButton(onPressed: () => Navigator.of(context).pop(_openTextEditor), child: const Text('Text with values')),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(onPressed: _error == null ? _ok : null, child: const Text('OK')),
      ],
    );
  }
}

/// Picks what "When it touches" means: anything, objects with a tag, or one object by name.
class _FilterDialog extends StatefulWidget {
  final Object? initial;
  const _FilterDialog({required this.initial});

  @override
  State<_FilterDialog> createState() => _FilterDialogState();
}

class _FilterDialogState extends State<_FilterDialog> {
  late String _kind = widget.initial is Map ? '${(widget.initial as Map)['kind'] ?? 'tag'}' : 'tag';
  late final TextEditingController _c = TextEditingController(text: widget.initial is Map ? '${(widget.initial as Map)['value'] ?? ''}' : '');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: EmberTheme.surfacePanel,
      title: const Text('What it touches', style: TextStyle(fontSize: 14)),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButton<String>(
          value: _kind,
          isExpanded: true,
          items: const [
            DropdownMenuItem(value: 'tag', child: Text('Anything tagged…')),
            DropdownMenuItem(value: 'name', child: Text('The object named…')),
            DropdownMenuItem(value: 'any', child: Text('Anything')),
          ],
          onChanged: (v) => setState(() => _kind = v ?? 'tag'),
        ),
        if (_kind != 'any') TextField(controller: _c, autofocus: true),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.of(context).pop({'kind': _kind, 'value': _c.text.trim()}),
          child: const Text('OK'),
        ),
      ],
    );
  }
}
