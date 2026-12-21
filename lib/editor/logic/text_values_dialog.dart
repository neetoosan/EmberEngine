import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../logic/rows_model.dart';
import '../../logic/text_parts.dart';
import '../../scripting/game_values.dart';
import '../theme/ember_theme.dart';

/// The "Text" editor for a slot: typed text with values in it. Values show
/// as `[name]`; "+ Value" inserts one at the cursor. Enter adds a new line,
/// Save (or Ctrl+Enter) saves. Pops the slot value to store
/// (`{'text': …}` or `{'parts': …}`, see [textSlotValue]), or null.
class TextValuesDialog extends StatefulWidget {
  final List<TextPart> initial;

  /// This logic's values (offered first) and the project's game values.
  final List<LogicValue> logic;
  final List<GameValue> game;

  const TextValuesDialog({super.key, required this.initial, required this.logic, required this.game});

  @override
  State<TextValuesDialog> createState() => _TextValuesDialogState();
}

class _TextValuesDialogState extends State<TextValuesDialog> {
  late final Set<String> _logicNames = {for (final v in widget.logic) v.name};
  late final Set<String> _gameNames = {for (final v in widget.game) v.name};
  late final String _initialField = partsToField(widget.initial, logicNames: _logicNames);
  late final TextEditingController _c = TextEditingController(text: _initialField);
  late List<TextPart> _parts = widget.initial;
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  TextFieldParse _parse() => parseTextField(_c.text, logicNames: _logicNames, gameNames: _gameNames);

  void _changed() {
    final r = _parse();
    setState(() {
      _error = r.error;
      if (r.error == null) _parts = r.parts;
    });
  }

  void _save() {
    // Unchanged: keep the value as it was (a single value or a number stays one).
    if (_c.text == _initialField) {
      Navigator.of(context).pop();
      return;
    }
    final r = _parse();
    if (r.error != null) {
      setState(() => _error = r.error);
      return;
    }
    Navigator.of(context).pop(textSlotValue(r.parts));
  }

  /// Puts [token] where the cursor is (replacing a selection), cursor after it.
  void _insert(String token) {
    final text = _c.text, sel = _c.selection;
    final start = sel.isValid ? sel.start : text.length, end = sel.isValid ? sel.end : text.length;
    _c.value = TextEditingValue(
      text: text.replaceRange(start, end, token),
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    _changed();
  }

  List<PopupMenuEntry<String>> _valueItems(BuildContext context) {
    final items = <PopupMenuEntry<String>>[
      for (final v in widget.logic)
        PopupMenuItem(value: valueToken(ValuePiece(v.name, isGame: false)), child: Text(v.name, style: const TextStyle(fontSize: 12))),
      for (final v in widget.game)
        PopupMenuItem(
          value: valueToken(ValuePiece(v.name, isGame: true), logicNames: _logicNames),
          child: Text('${v.name} · game', style: const TextStyle(fontSize: 12)),
        ),
    ];
    if (items.isEmpty) {
      return const [PopupMenuItem(enabled: false, child: Text('No values yet. Add them in Values or Game values.', style: TextStyle(fontSize: 12)))];
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final preview = textPreview(_parts, logic: widget.logic, game: widget.game);
    return AlertDialog(
      backgroundColor: EmberTheme.surfacePanel,
      title: const Text('Text', style: TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
              const SingleActivator(LogicalKeyboardKey.enter, meta: true): _save,
            },
            child: TextField(
              key: const Key('text-editor-field'),
              controller: _c,
              autofocus: true,
              minLines: 3,
              maxLines: 8,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              style: const TextStyle(fontSize: 13),
              onChanged: (_) => _changed(),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_error!, style: const TextStyle(fontSize: 11, color: EmberTheme.accentRed)),
            ),
          const SizedBox(height: 8),
          Row(children: [
            PopupMenuButton<String>(
              key: const Key('text-add-value'),
              tooltip: 'Insert a value at the cursor',
              onSelected: _insert,
              itemBuilder: _valueItems,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text('+ Value', style: TextStyle(fontSize: 12, color: EmberTheme.accentAmber)),
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('[score:1] shows 1 decimal · [[ is a plain [', style: TextStyle(fontSize: 10, color: EmberTheme.textMuted)),
            ),
          ]),
          const SizedBox(height: 10),
          const Text('PREVIEW (starting values)', style: TextStyle(fontSize: 10, letterSpacing: 1, color: EmberTheme.textMuted)),
          const SizedBox(height: 4),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: EmberTheme.surfaceCard, borderRadius: BorderRadius.circular(4)),
            child: Text(preview, key: const Key('text-preview'), style: const TextStyle(fontSize: 12, color: EmberTheme.textPrimary)),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(onPressed: _error == null ? _save : null, child: const Text('Save')),
      ],
    );
  }
}
