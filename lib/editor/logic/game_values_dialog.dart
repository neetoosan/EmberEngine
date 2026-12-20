import 'package:flutter/material.dart';

import '../../editor/hub/project_manifest.dart';
import '../../logic/logic_files.dart';
import '../../logic/rows_model.dart';
import '../../scripting/game_values.dart';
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

/// Edits the project's game values (Score, Lives…): name, type, starting
/// value and when it resets.
class GameValuesDialog extends StatefulWidget {
  final EmberProject project;
  const GameValuesDialog({super.key, required this.project});

  /// Shows the dialog; saving writes `game.values` and regenerates the logic.
  static Future<void> show(BuildContext context, EmberProject project) =>
      showDialog<void>(context: context, builder: (_) => GameValuesDialog(project: project));

  @override
  State<GameValuesDialog> createState() => _GameValuesDialogState();
}

class _GameValuesDialogState extends State<GameValuesDialog> {
  late final List<_Draft> _rows = [
    for (final v in GameValues.instance.all) _Draft(v.name, '${v.initial}', v.type, v.lifetime),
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
      if (!names.add(name)) {
        setState(() => _error = 'The name "$name" is used twice.');
        return;
      }
      values.add(GameValue.fromJson({'name': name, 'type': r.type.name, 'initial': r.initial.text.trim(), 'lifetime': r.lifetime.name}));
    }
    GameValues.instance.set(values);
    final p = widget.project;
    p.scripts[GameValues.fileName] = GameValues.instance.toJsonText();
    // Regenerate every logic so blocks see the new values.
    for (final f in LogicFiles.all(p)) {
      final r = RowsDoc.parse(p.scripts[f]!);
      if (r is RowsLoaded) LogicFiles.save(p, f, r.doc);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(fontSize: 12);
    return AlertDialog(
      backgroundColor: EmberTheme.surfacePanel,
      title: const Text('Game values', style: TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 620,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Values the whole game shares, like Score or Lives. Any block can use them.',
              style: TextStyle(fontSize: 11, color: EmberTheme.textMuted)),
          const SizedBox(height: 8),
          for (var i = 0; i < _rows.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    key: const Key('game-value-name'),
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
                    controller: _rows[i].initial,
                    style: small,
                    decoration: const InputDecoration(isDense: true, hintText: 'starts at'),
                  ),
                ),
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
