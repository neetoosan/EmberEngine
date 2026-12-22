import 'package:flutter/material.dart';

import '../../core/game_script.dart';
import '../../core/save_data.dart';
import '../../editor/hub/project_manifest.dart';
import '../../logic/game_states.dart';
import '../../logic/logic_files.dart';
import '../../logic/logic_history.dart';
import '../../logic/object_values.dart';
import '../../logic/rows_generator.dart' show rowsGeneratedNames;
import '../../logic/rows_model.dart';
import '../../scripting/api.dart';
import '../../scripting/game_values.dart';
import '../../scripting/lexer.dart';
import '../theme/ember_theme.dart';

/// The types the dialog offers. A State is a text value with a list of states.
enum _Kind { number, text, state, flag }

_Kind _kindOf(GameValue v) => v.isState
    ? _Kind.state
    : switch (v.type) {
        GameValueType.number => _Kind.number,
        GameValueType.text => _Kind.text,
        GameValueType.flag => _Kind.flag,
      };

/// One state chip. It remembers the name it had when the dialog opened, so
/// renaming it can rename the blocks using it.
class _StateChip {
  String name;
  final String? origin;
  _StateChip(this.name, this.origin);
}

class _Draft {
  /// The value's name when the dialog opened (null: a new value).
  final String? origin;
  final _Kind originKind;
  final List<String> originStates;
  final GameValueLifetime originLifetime;
  final TextEditingController name;
  final TextEditingController initial;

  /// The name field's focus: a new value's name is focused when it is added.
  final FocusNode focus = FocusNode();
  _Kind kind;
  GameValueLifetime lifetime;
  final List<_StateChip> states;

  /// A State value's starting state.
  String? start;

  _Draft(String n, String i, this.kind, this.lifetime, {this.origin, List<String> states = const []})
      : originKind = kind,
        originStates = states,
        originLifetime = lifetime,
        name = TextEditingController(text: n),
        initial = TextEditingController(text: i),
        states = [for (final s in states) _StateChip(s, s)],
        start = states.isEmpty ? null : i;

  void dispose() {
    name.dispose();
    initial.dispose();
    focus.dispose();
  }

  /// A saved value under a new name starts over on players' devices (its
  /// save key is its name).
  bool get renamesSave =>
      origin != null && originLifetime == GameValueLifetime.saved && lifetime == GameValueLifetime.saved && name.text.trim() != origin;
}

/// The lifetime dropdown: what each choice is called, and an example.
const Map<GameValueLifetime, (String, String)> _lifetimes = {
  GameValueLifetime.resetOnRestart: ('Back to start on restart', 'Score.'),
  GameValueLifetime.keepForRun: ('Kept until the game closes', 'Lives, keys.'),
  GameValueLifetime.saved: (
    'Saved on this device',
    'Kept after the game is closed, on this computer, phone or browser. Best score, unlocked levels.'
  ),
};

/// What the Values dialog saved: the values, and what changed about states.
class ValuesEdit {
  final List<GameValue> values;
  final StateEdits states;
  const ValuesEdit(this.values, [this.states = const StateEdits()]);
}

/// The project's game values (Score, Lives…).
class GameValuesDialog {
  GameValuesDialog._();

  /// Shows the table; saving writes `game.values`, brings state blocks in
  /// step (renamed states, converted compares) and regenerates every logic.
  static Future<void> show(BuildContext context, EmberProject p) async {
    final docs = <String, RowsDoc>{};
    for (final f in LogicFiles.all(p)) {
      final r = RowsDoc.parse(p.scripts[f]!);
      if (r is RowsLoaded) docs[f] = r.doc;
    }
    final edit = await ValuesDialog.show(
      context,
      title: 'Game values',
      blurb: 'Values the whole game shares, like Score or Lives. Any block can use them.',
      values: GameValues.instance.all,
      keyPrefix: 'game-value',
      showLifetime: true,
      uses: StateUses('game', {for (final e in docs.entries) LogicFiles.displayName(e.key): e.value}),
    );
    if (edit == null) return;
    GameValues.instance.set(edit.values);
    p.scripts[GameValues.fileName] = GameValues.instance.toJsonText();
    // Regenerate every logic so blocks see the new values. A logic whose
    // blocks changed starts its undo history again: undoing only its part of
    // a rename would take it out of step with game.values (rename back to
    // reverse a rename).
    for (final e in docs.entries) {
      final changed = edit.states.applyTo(e.value, 'game');
      LogicFiles.save(p, e.key, e.value);
      if (changed) LogicHistory.instance.clear(LogicHistory.keyOf(p.id, e.key));
    }
  }
}

/// One logic's own values, called Object values (a coin's speed…): each
/// object using the logic gets its own copy, shown in the Inspector.
/// Settings (values the rows only read) come first, then Memory (values
/// the rows change).
class LogicValuesDialog {
  LogicValuesDialog._();

  /// Shows the table for [doc] (the logic [logicName]); returns a changed
  /// copy of [doc], or null if cancelled. [objects] are the Script
  /// Components running the logic (every scene): their own values follow
  /// renamed states, and a state one of them uses can't be removed.
  static Future<RowsDoc?> show(BuildContext context, RowsDoc doc, {String logicName = 'this logic', List<ScriptComponent> objects = const []}) async {
    final edit = await ValuesDialog.show(
      context,
      title: 'Object values',
      blurb: 'Each object using this logic gets its own copy. Settings can be changed per object in the Inspector; '
          'Memory is what the rows change while playing.',
      values: [for (final v in doc.values) GameValue(name: v.name, type: v.type, initial: v.initial, states: v.states)],
      keyPrefix: 'logic-value',
      showLifetime: false,
      memory: memoryValues(doc),
      uses: StateUses('logic', {logicName: doc}, objects: [for (final c in objects) (name: c.entity?.name ?? 'an object', vars: c.vars)]),
    );
    if (edit == null) return null;
    for (final c in objects) {
      edit.states.applyToVars(c.vars, (name, state) {
        final s = c.scriptInstance;
        if (s is ConfigurableScript) {
          (s as ConfigurableScript).setField(name, state); // the running copy too
        } else {
          c.vars[name] = state;
        }
      });
    }
    final after = doc.copy()
      ..values.clear()
      ..values.addAll([for (final v in edit.values) LogicValue(name: v.name, type: v.type, initial: v.initial, states: v.states)]);
    edit.states.applyTo(after, 'logic');
    return after;
  }
}

/// A table of named values: name, type, starting value and (for game
/// values) when it resets. A State value has a list of states instead of a
/// typed start. Pops a [ValuesEdit] on Save.
class ValuesDialog extends StatefulWidget {
  final String title;
  final String blurb;
  final List<GameValue> values;
  final String keyPrefix;
  final bool showLifetime;

  /// Where the values are used (for renaming and removing states, and
  /// turning text compares into state blocks). Null: nowhere.
  final StateUses? uses;

  /// When given, the values are shown under "Settings" and "Memory": these
  /// are the names (as they were when the dialog opened) of the Memory ones.
  final Set<String>? memory;

  const ValuesDialog({
    super.key,
    required this.title,
    required this.blurb,
    required this.values,
    required this.keyPrefix,
    required this.showLifetime,
    this.uses,
    this.memory,
  });

  static Future<ValuesEdit?> show(
    BuildContext context, {
    required String title,
    required String blurb,
    required List<GameValue> values,
    required String keyPrefix,
    required bool showLifetime,
    StateUses? uses,
    Set<String>? memory,
  }) =>
      showDialog<ValuesEdit>(
        context: context,
        builder: (_) =>
            ValuesDialog(title: title, blurb: blurb, values: values, keyPrefix: keyPrefix, showLifetime: showLifetime, uses: uses, memory: memory),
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
    for (final v in widget.values) _Draft(v.name, '${v.initial}', _kindOf(v), v.lifetime, origin: v.name, states: v.states ?? const []),
  ];
  String? _error;

  /// What "Forget saved values" did, shown under the button.
  String? _forgot;

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  void _setKind(_Draft r, _Kind kind) {
    if (kind == r.kind) return;
    if (kind == _Kind.state) {
      // From text: the chips start as the starting value plus every text the
      // value is compared with or set to.
      if (r.states.isEmpty && r.kind == _Kind.text) {
        final from = <String>[
          r.initial.text.trim(),
          if (r.origin != null && r.originKind == _Kind.text) ...?widget.uses?.texts(r.origin!),
        ];
        for (final s in from) {
          // A chip remembers the text it came from: renaming it converts
          // the blocks using that text to the new name.
          final t = s.trim();
          if (t.isNotEmpty && stateNameError(t) == null && !r.states.any((c) => c.name == t)) r.states.add(_StateChip(t, t));
        }
      }
      final typed = r.initial.text.trim();
      r.start = r.states.any((c) => c.name == typed) ? typed : r.states.firstOrNull?.name;
    } else if (r.kind == _Kind.state) {
      r.initial.text = r.start ?? r.states.firstOrNull?.name ?? '';
    }
    r.kind = kind;
  }

  Future<String?> _askStateName(String title, String initial) async {
    final name = await showDialog<String>(context: context, builder: (_) => _StateNameDialog(title: title, initial: initial));
    final t = name?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  Future<void> _addState(_Draft r) async {
    final name = await _askStateName('New state', '');
    if (name == null || !mounted) return;
    setState(() {
      r.states.add(_StateChip(name, null));
      r.start ??= name;
    });
  }

  Future<void> _renameState(_Draft r, _StateChip chip) async {
    final name = await _askStateName('Rename state', chip.name);
    if (name == null || !mounted) return;
    setState(() {
      if (r.start == chip.name) r.start = name;
      chip.name = name;
    });
  }

  /// Why [r]'s states can't be saved, or null.
  String? _stateError(_Draft r, String name) {
    if (r.states.isEmpty) return '"$name" needs at least one state.';
    final seen = <String>{};
    for (final c in r.states) {
      final error = stateNameError(c.name);
      if (error != null) return error;
      if (!seen.add(c.name.trim())) return 'The state "${c.name.trim()}" is in "$name" twice.';
    }
    // A removed state that blocks still use.
    final origin = r.origin, uses = widget.uses;
    if (origin != null && uses != null && r.originKind == _Kind.state) {
      final kept = {for (final c in r.states) c.origin};
      for (final old in r.originStates.where((s) => !kept.contains(s))) {
        final inUse = uses.inUse(origin, old);
        if (inUse != null) return inUse;
      }
    }
    return null;
  }

  /// For a Text value becoming a State: each text its blocks use → the state
  /// it becomes (the chip made from it, even renamed, else a chip of that name).
  Map<String, String> _convertNames(_Draft r, String origin) {
    final names = <String, String>{};
    for (final t in widget.uses?.texts(origin) ?? const <String>[]) {
      final chip = r.states.where((c) => c.origin == t.trim()).firstOrNull ?? r.states.where((c) => c.name.trim() == t.trim()).firstOrNull;
      if (chip != null) names[t] = chip.name.trim();
    }
    return names;
  }

  Future<void> _save() async {
    final names = <String>{};
    final values = <GameValue>[];
    final renames = <String, Map<String, String>>{};
    final toState = <_Draft, Map<String, String>>{};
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
      final isState = r.kind == _Kind.state;
      if (isState) {
        final error = _stateError(r, name);
        if (error != null) {
          setState(() => _error = error);
          return;
        }
        final origin = r.origin;
        if (origin != null) {
          final moved = {
            for (final c in r.states)
              if (c.origin != null && c.origin != c.name.trim()) c.origin!: c.name.trim(),
          };
          if (moved.isNotEmpty) renames[origin] = moved;
          if (r.originKind == _Kind.text) toState[r] = _convertNames(r, origin);
        }
      }
      final type = switch (r.kind) {
        _Kind.number => GameValueType.number,
        _Kind.text || _Kind.state => GameValueType.text,
        _Kind.flag => GameValueType.flag,
      };
      values.add(GameValue.fromJson({
        'name': name,
        'type': type.name,
        'initial': isState ? (r.start ?? '') : r.initial.text.trim(),
        'lifetime': r.lifetime.name,
        if (isState) 'states': [for (final c in r.states) c.name.trim()],
      }));
    }

    // Text values that became States: offer to turn their compares and Set
    // blocks into state blocks.
    final convert = <String, Map<String, String>>{};
    final uses = widget.uses;
    if (uses != null) {
      for (final e in toState.entries) {
        final c = uses.convertible(e.key.origin!, e.value);
        if (c.compares + c.sets == 0) continue;
        final name = e.key.origin!;
        final answer = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: EmberTheme.surfacePanel,
            content: Text("Also turn ${c.compares} '$name == …' check${c.compares == 1 ? '' : 's'} and ${c.sets} 'Set $name to …' "
                'block${c.sets == 1 ? '' : 's'} into state blocks?', style: const TextStyle(fontSize: 12)),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep as they are')),
              TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Convert')),
            ],
          ),
        );
        if (answer == null || !mounted) return; // dismissed: keep editing
        if (answer) convert[name] = e.value;
      }
    }
    if (!mounted) return;
    Navigator.of(context).pop(ValuesEdit(values, StateEdits(renames: renames, convert: convert)));
  }

  /// Deletes the editor's saves of the values saved on this device (as they
  /// were when the dialog opened). The editor's Play uses its own save file.
  void _forget() {
    final n = GameValues.forgetSaved(widget.values);
    setState(() => _forgot = 'Forgot $n saved value${n == 1 ? '' : 's'} (${SaveData.instance.name ?? 'editor'}).');
  }

  Widget _stateRow(_Draft r) {
    const small = TextStyle(fontSize: 12);
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('One of a list you name, like ready, playing, game over.', style: TextStyle(fontSize: 11, color: EmberTheme.textMuted)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          for (final (i, c) in r.states.indexed)
            InputChip(
              // A repeated name (an error until Save) keeps its own key.
              key: Key('${widget.keyPrefix}-state-${c.name}${r.states.indexWhere((x) => x.name == c.name) == i ? '' : '-$i'}'),
              label: Text(c.name, style: small),
              tooltip: 'Rename',
              onPressed: () => _renameState(r, c),
              deleteButtonTooltipMessage: 'Remove state',
              onDeleted: () => setState(() {
                r.states.remove(c);
                if (r.start == c.name) r.start = r.states.firstOrNull?.name;
              }),
            ),
          ActionChip(
            key: Key('${widget.keyPrefix}-add-state'),
            avatar: const Icon(Icons.add, size: 14),
            label: const Text('state', style: small),
            onPressed: () => _addState(r),
          ),
        ]),
        if (widget.showLifetime && r.lifetime != GameValueLifetime.resetOnRestart)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Rows that react when it switches run again after a restart or level change.',
                style: TextStyle(fontSize: 11, color: EmberTheme.accentAmber)),
          ),
      ]),
    );
  }

  /// The widgets for value [i]: its row, and its notes and states.
  List<Widget> _valueRow(int i) {
    const small = TextStyle(fontSize: 12);
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Expanded(
            flex: 3,
            child: TextField(
              key: Key('${widget.keyPrefix}-name'),
              controller: _rows[i].name,
              focusNode: _rows[i].focus,
              onChanged: (_) => setState(() {}), // the rename warning
              style: small,
              decoration: const InputDecoration(isDense: true, hintText: 'name'),
            ),
          ),
          const SizedBox(width: 6),
          DropdownButton<_Kind>(
            key: Key('${widget.keyPrefix}-type'),
            value: _rows[i].kind,
            style: small,
            items: const [
              DropdownMenuItem(value: _Kind.number, child: Text('Number')),
              DropdownMenuItem(value: _Kind.text, child: Text('Text')),
              DropdownMenuItem(value: _Kind.state, child: Text('State')),
              DropdownMenuItem(value: _Kind.flag, child: Text('Yes / no')),
            ],
            onChanged: (v) => setState(() => _setKind(_rows[i], v ?? _Kind.number)),
          ),
          const SizedBox(width: 6),
          Expanded(
            flex: 2,
            child: _rows[i].kind == _Kind.state
                ? DropdownButton<String>(
                    key: Key('${widget.keyPrefix}-start'),
                    isExpanded: true,
                    style: small,
                    hint: const Text('starts at', style: small),
                    value: _rows[i].states.any((c) => c.name == _rows[i].start) ? _rows[i].start : null,
                    items: [for (final name in {for (final c in _rows[i].states) c.name}) DropdownMenuItem(value: name, child: Text(name))],
                    onChanged: (v) => setState(() => _rows[i].start = v),
                  )
                : TextField(
                    key: Key('${widget.keyPrefix}-initial'),
                    controller: _rows[i].initial,
                    style: small,
                    decoration: const InputDecoration(isDense: true, hintText: 'starts at'),
                  ),
          ),
          if (widget.showLifetime) ...[
            const SizedBox(width: 6),
            DropdownButton<GameValueLifetime>(
              key: Key('${widget.keyPrefix}-lifetime'),
              value: _rows[i].lifetime,
              style: small,
              items: [
                for (final e in _lifetimes.entries)
                  DropdownMenuItem(value: e.key, child: Tooltip(message: e.value.$2, child: Text(e.value.$1))),
              ],
              onChanged: (v) => setState(() => _rows[i].lifetime = v ?? GameValueLifetime.resetOnRestart),
            ),
          ],
          IconButton(
            tooltip: 'Remove',
            iconSize: 16,
            onPressed: () {
              final removed = _rows[i];
              setState(() => _rows.removeAt(i));
              // Its fields let go of it in this frame's rebuild.
              WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
            },
            icon: const Icon(Icons.close),
          ),
        ]),
      ),
      if (widget.showLifetime && _rows[i].renamesSave)
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text("Players' saved ${_rows[i].origin} will start over.",
              style: const TextStyle(fontSize: 11, color: EmberTheme.accentAmber)),
        ),
      if (_rows[i].kind == _Kind.state) _stateRow(_rows[i]),
    
    ];
  }

  /// A Settings / Memory heading.
  Widget _heading(String text, Key key) => Padding(
        key: key,
        padding: const EdgeInsets.only(top: 6, bottom: 4),
        child: Text(text, style: EmberTheme.headerStyle.copyWith(fontSize: 11)),
      );

  /// The values in order, grouped under Settings and Memory when the
  /// dialog was given [ValuesDialog.memory], with values added since it
  /// opened last (under "New"). Their saved order is kept as is.
  List<Widget> _valueRows() {
    final memory = widget.memory;
    if (memory == null) return [for (var i = 0; i < _rows.length; i++) ..._valueRow(i)];
    final settings = [for (var i = 0; i < _rows.length; i++) if (_rows[i].origin != null && !memory.contains(_rows[i].origin)) i];
    final changing = [for (var i = 0; i < _rows.length; i++) if (memory.contains(_rows[i].origin)) i];
    final added = [for (var i = 0; i < _rows.length; i++) if (_rows[i].origin == null) i];
    return [
      if (settings.isNotEmpty) _heading('Settings', Key('${widget.keyPrefix}-settings')),
      for (final i in settings) ..._valueRow(i),
      if (changing.isNotEmpty) _heading('Memory', Key('${widget.keyPrefix}-memory')),
      for (final i in changing) ..._valueRow(i),
      if (added.isNotEmpty) _heading('New', Key('${widget.keyPrefix}-new')),
      for (final i in added) ..._valueRow(i),
    ];
  }

  /// Adds an empty value at the end, scrolls to it and focuses its name.
  void _addValue() {
    final draft = _Draft('', '0', _Kind.number, GameValueLifetime.resetOnRestart);
    setState(() => _rows.add(draft));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_rows.contains(draft)) return;
      draft.focus.requestFocus();
      final field = draft.focus.context;
      if (field != null) Scrollable.ensureVisible(field, alignment: 0.5, duration: const Duration(milliseconds: 150));
    });
  }

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(fontSize: 12);
    return AlertDialog(
      backgroundColor: EmberTheme.surfacePanel,
      title: Text(widget.title, style: const TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.blurb, style: const TextStyle(fontSize: 11, color: EmberTheme.textMuted)),
            const SizedBox(height: 8),
            ..._valueRows(),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _addValue,
                icon: const Icon(Icons.add, size: 14),
                label: const Text('Add value', style: small),
              ),
            ),
            if (widget.showLifetime)
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                Tooltip(
                  message: 'Deletes what editor Play saved for values "Saved on this device", so they start over. '
                      "The exported game's saves are kept apart and never touched.",
                  child: TextButton.icon(
                    onPressed: widget.values.any((v) => v.lifetime == GameValueLifetime.saved) ? _forget : null,
                    icon: const Icon(Icons.delete_sweep_outlined, size: 14),
                    label: const Text('Forget saved values (editor)', style: small),
                  ),
                ),
                if (_forgot != null) Text(_forgot!, style: const TextStyle(fontSize: 11, color: EmberTheme.textMuted)),
              ]),
            if (_error != null) Text(_error!, style: const TextStyle(fontSize: 11, color: EmberTheme.accentRed)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

/// Asks for a state's name.
class _StateNameDialog extends StatefulWidget {
  final String title, initial;
  const _StateNameDialog({required this.title, required this.initial});

  @override
  State<_StateNameDialog> createState() => _StateNameDialogState();
}

class _StateNameDialogState extends State<_StateNameDialog> {
  late final TextEditingController _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: EmberTheme.surfacePanel,
        title: Text(widget.title, style: const TextStyle(fontSize: 14)),
        content: TextField(
          key: const Key('state-name'),
          controller: _c,
          autofocus: true,
          maxLength: maxStateLength,
          decoration: const InputDecoration(isDense: true, hintText: 'like playing, or game over'),
          onSubmitted: (t) => Navigator.of(context).pop(t),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(context).pop(_c.text), child: const Text('OK')),
        ],
      );
}
