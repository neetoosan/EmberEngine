import 'package:flutter/material.dart';

import '../../editor/hub/project_manifest.dart';
import '../../logic/logic_files.dart';
import '../../logic/rows_generator.dart' show rowsGeneratedNames;
import '../../logic/rows_model.dart';
import '../../scripting/api.dart';
import '../../scripting/game_values.dart';
import '../../scripting/lexer.dart';
import '../theme/ember_theme.dart';

class _Draft {
  final TextEditingController name;
  final TextEditingController initial;
  GameValueType type;
  GameValueLifetime lifetime;
  _Draft(String n, String i, this.type, this.lifetime)
      : name = TextEditingController(text: n),
        initial = TextEditingController(text: i);
  void dispose() {
    name.dispose();
    initial.dispose();
  }
}

/// The project's game values (Score, Lives…).
class GameValuesDialog {
  GameValuesDialog._();

  /// Shows the table; saving writes `game.values` and regenerates every logic.
  static Future<void> show(BuildContext context, EmberProject p) async {
    final values = await ValuesDialog.show(
      context,
      title: 'Game values',
      blurb: 'Values the whole game shares, like Score or Lives. Any block can use them.',
      values: GameValues.instance.all,
      keyPrefix: 'game-value',
      showLifetime: true,
    );
    if (values == null) return;
    GameValues.instance.set(values);
    p.scripts[GameValues.fileName] = GameValues.instance.toJsonText();
    // Regenerate every logic so blocks see the new values.
    for (final f in LogicFiles.all(p)) {
      final r = RowsDoc.parse(p.scripts[f]!);
      if (r is RowsLoaded) LogicFiles.save(p, f, r.doc);
    }
  }
}

/// One logic's own values (a coin's speed…): each object using the logic
/// gets its own copy, shown in the Inspector.
class LogicValuesDialog {
  LogicValuesDialog._();

  /// Shows the table for [doc]; returns the new values, or null if cancelled.
  static Future<List<LogicValue>?> show(BuildContext context, RowsDoc doc) async {
    final values = await ValuesDialog.show(
      context,
      title: 'Logic values',
      blurb: 'Values of this logic, like a speed. Every object using it gets its own, which you can change in the Inspector.',
      values: [for (final v in doc.values) GameValue(name: v.name, type: v.type, initial: v.initial)],
      keyPrefix: 'logic-value',
      showLifetime: false,
    );
    return values == null ? null : [for (final v in values) LogicValue(name: v.name, type: v.type, initial: v.initial)];
  }
}

/// A table of named values: name, type, starting value and (for game
/// values) when it resets. Pops the checked values on Save.
class ValuesDialog extends StatefulWidget {
  final String title;
  final String blurb;
  final List<GameValue> values;
  final String keyPrefix;
  final bool showLifetime;

  const ValuesDialog({
    super.key,
    required this.title,
    required this.blurb,
    required this.values,
    required this.keyPrefix,
    required this.showLifetime,
  });

  static Future<List<GameValue>?> show(
    BuildContext context, {
    required String title,
    required String blurb,
    required List<GameValue> values,
    required String keyPrefix,
    required bool showLifetime,
  }) =>
      showDialog<List<GameValue>>(
        context: context,
        builder: (_) => ValuesDialog(title: title, blurb: blurb, values: values, keyPrefix: keyPrefix, showLifetime: showLifetime),
      );

  @override
  State<ValuesDialog> createState() => _ValuesDialogState();
}

/// Names a value can't have: Ember Script's own words and globals.
final Set<String> _reserved = {
  ...emberKeywords,
  'self', 'other', 'dt', 'Game', 'Input', 'amount', 'source', 'killer', 'action',
  for (final e in ScriptApi.globals) e.name,
  ...rowsGeneratedNames,
};

/// True if a game or logic value can't be called [name].
bool isReservedValueName(String name) => name.startsWith('_') || _reserved.contains(name);

class _ValuesDialogState extends State<ValuesDialog> {
  late final List<_Draft> _rows = [
    for (final v in widget.values) _Draft(v.name, '${v.initial}', v.type, v.lifetime),
  ];
  String? _error;

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  void _save() {
    final names = <String>{};
    final values = <GameValue>[];
    for (final r in _rows) {
      final name = r.name.text.trim();
      if (!RegExp(r'^[A-Za-z_]\w*$').hasMatch(name)) {
        setState(() => _error = '"$name" can\'t be a name: use letters, numbers and _, starting with a letter.');
        return;
      }
      if (isReservedValueName(name)) {
        setState(() => _error = '"$name" is a reserved word in Ember Script. Pick another name.');
        return;
      }
      if (!names.add(name)) {
        setState(() => _error = 'The name "$name" is used twice.');
        return;
      }
      values.add(GameValue.fromJson({'name': name, 'type': r.type.name, 'initial': r.initial.text.trim(), 'lifetime': r.lifetime.name}));
    }
    Navigator.of(context).pop(values);
  }

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(fontSize: 12);
    return AlertDialog(
      backgroundColor: EmberTheme.surfacePanel,
      title: Text(widget.title, style: const TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 620,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.blurb, style: const TextStyle(fontSize: 11, color: EmberTheme.textMuted)),
          const SizedBox(height: 8),
          for (var i = 0; i < _rows.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    key: Key('${widget.keyPrefix}-name'),
                    controller: _rows[i].name,
                    style: small,
                    decoration: const InputDecoration(isDense: true, hintText: 'name'),
                  ),
                ),
                const SizedBox(width: 6),
                DropdownButton<GameValueType>(
                  value: _rows[i].type,
                  style: small,
                  items: const [
                    DropdownMenuItem(value: GameValueType.number, child: Text('Number')),
                    DropdownMenuItem(value: GameValueType.text, child: Text('Text')),
                    DropdownMenuItem(value: GameValueType.flag, child: Text('Yes / no')),
                  ],
                  onChanged: (v) => setState(() => _rows[i].type = v ?? GameValueType.number),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: Key('${widget.keyPrefix}-initial'),
                    controller: _rows[i].initial,
                    style: small,
                    decoration: const InputDecoration(isDense: true, hintText: 'starts at'),
                  ),
                ),
                if (widget.showLifetime) ...[
                  const SizedBox(width: 6),
                  DropdownButton<GameValueLifetime>(
                    value: _rows[i].lifetime,
                    style: small,
                    items: const [
                      DropdownMenuItem(value: GameValueLifetime.resetOnRestart, child: Text('Reset on restart')),
                      DropdownMenuItem(value: GameValueLifetime.keepForRun, child: Text('Keep for the whole run')),
                    ],
                    onChanged: (v) => setState(() => _rows[i].lifetime = v ?? GameValueLifetime.resetOnRestart),
                  ),
                ],
                IconButton(
                  tooltip: 'Remove',
                  iconSize: 16,
                  onPressed: () => setState(() => _rows.removeAt(i).dispose()),
                  icon: const Icon(Icons.close),
                ),
              ]),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _rows.add(_Draft('', '0', GameValueType.number, GameValueLifetime.resetOnRestart))),
              icon: const Icon(Icons.add, size: 14),
              label: const Text('Add value', style: small),
            ),
          ),
          if (_error != null) Text(_error!, style: const TextStyle(fontSize: 11, color: EmberTheme.accentRed)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
