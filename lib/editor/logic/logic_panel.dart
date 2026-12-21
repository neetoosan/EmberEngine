import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/engine_loop.dart';
import '../../core/entity.dart';
import '../../core/event_bus.dart';
import '../../core/game_script.dart';
import '../../logic/logic_files.dart';
import '../../logic/logic_history.dart';
import '../../logic/rows_model.dart';
import '../hub/project_manifest.dart';
import '../script/script_workspace.dart';
import '../shortcuts/editor_shortcuts.dart';
import '../theme/ember_theme.dart';
import 'block_tray.dart';
import 'game_values_dialog.dart';
import 'rows_editor.dart';

/// Asks the editor to show the Logic tab (optionally on one logic file).
class LogicTabRequest extends ChangeNotifier {
  static final LogicTabRequest instance = LogicTabRequest._();
  LogicTabRequest._();

  /// The logic file to show, if one was named.
  String? file;

  void open([String? logicFile]) {
    file = logicFile;
    notifyListeners();
  }
}

const String stopToChange = 'Stop to change this';

/// Offers "New logic (Rows)" or an existing logic for [e]. Attaches the
/// choice, asks for the Logic tab and returns the file (null if cancelled).
Future<String?> showAddLogicDialog(BuildContext context, EmberProject p, EmberEntity e) async {
  final existing = LogicFiles.all(p);
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      backgroundColor: EmberTheme.surfacePanel,
      title: const Text('Add logic', style: TextStyle(fontSize: 14)),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.of(ctx).pop(''),
          child: const Row(children: [Icon(Icons.add, size: 16), SizedBox(width: 8), Text('New logic (Rows)')]),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 10, 24, 4),
          child: Text('Use existing logic', style: TextStyle(fontSize: 11, color: EmberTheme.textMuted)),
        ),
        if (existing.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('No logic in this project yet', style: TextStyle(fontSize: 11, color: EmberTheme.textMuted)),
          ),
        for (final f in existing)
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(f),
            child: Text(LogicFiles.displayName(f)),
          ),
      ],
    ),
  );
  if (choice == null) return null;
  final file = choice.isEmpty ? LogicFiles.create(p, e.name) : choice;
  LogicFiles.attach(e, file);
  LogicTabRequest.instance.open(file);
  return file;
}

enum _Mode { rows, script }

/// The Logic tab: the selected object's logic as rows (or its generated
/// script, read-only), with the block tray beside it.
class LogicPanel extends StatefulWidget {
  final EmberEngine engine;
  final EmberProject? project;

  const LogicPanel({super.key, required this.engine, required this.project});

  @override
  State<LogicPanel> createState() => _LogicPanelState();
}

class _LogicPanelState extends State<LogicPanel> {
  final FocusNode _focus = FocusNode(debugLabel: 'Logic panel');
  _Mode _mode = _Mode.rows;
  String? _chosen;
  Map<String, String> _problems = const {};
  bool _startRowChangedWhilePlaying = false;

  @override
  void initState() {
    super.initState();
    LogicTabRequest.instance.addListener(_onRequest);
  }

  @override
  void dispose() {
    LogicTabRequest.instance.removeListener(_onRequest);
    _focus.dispose();
    super.dispose();
  }

  void _onRequest() {
    final f = LogicTabRequest.instance.file;
    if (f != null && mounted) setState(() => _chosen = f);
  }

  bool get _playing => widget.engine.playState != PlayState.stopped;

  List<String> _logicsOf(EmberEntity e) => [
        for (final c in e.getComponents<ScriptComponent>())
          if (LogicFiles.isLogicScript(c.scriptName)) LogicFiles.logicFileOf(c.scriptName),
      ];

  String _startRows(RowsDoc d) =>
      jsonEncode([for (final r in d.rows) if (r.event.blockId == 'event.start') r.toJson()]);

  void _changed(EmberProject p, String file, RowsDoc before, RowsDoc after) {
    final problems = LogicFiles.save(p, file, after);
    LogicHistory.instance.record(file, p.scripts[file]!);
    setState(() {
      _problems = {for (final pr in problems) pr.elementId: pr.message};
      if (_playing && _startRows(before) != _startRows(after)) _startRowChangedWhilePlaying = true;
    });
  }

  void _restore(EmberProject p, String file, String? json) {
    if (json == null) return;
    final r = RowsDoc.parse(json);
    if (r is! RowsLoaded) return;
    final problems = LogicFiles.save(p, file, r.doc);
    setState(() => _problems = {for (final pr in problems) pr.elementId: pr.message});
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event, EmberProject p, String? file) {
    if (event is! KeyDownEvent || file == null) return KeyEventResult.ignored;
    final ctrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    if (!ctrl || EditorShortcutsWrapper.isTypingInTextField) return KeyEventResult.ignored;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyZ && !shift) {
      _restore(p, file, LogicHistory.instance.undo(file));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyY || (key == LogicalKeyboardKey.keyZ && shift)) {
      _restore(p, file, LogicHistory.instance.redo(file));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.engine,
      builder: (context, _) {
        final p = widget.project;
        final e = widget.engine.selectedEntity;
        if (p == null) return _message('Open a project to add logic.');
        if (e == null) return _message('Select an object to see its logic.');
        final logics = _logicsOf(e);
        if (logics.isEmpty) return _empty(p, e);
        final file = logics.contains(_chosen) ? _chosen! : logics.first;
        return Focus(
          focusNode: _focus,
          onKeyEvent: (node, event) => _onKey(node, event, p, file),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) {
              if (!EditorShortcutsWrapper.isTypingInTextField) _focus.requestFocus();
            },
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _header(p, e, logics, file),
              if (_playing && _startRowChangedWhilePlaying)
                const Padding(
                  padding: EdgeInsets.fromLTRB(10, 4, 10, 0),
                  child: Text("New 'When the game starts' rows run on the next Play",
                      style: TextStyle(fontSize: 11, color: EmberTheme.accentAmber)),
                ),
              Expanded(child: _body(p, e, file)),
            ]),
          ),
        );
      },
    );
  }

  Widget _message(String text) => Center(child: Text(text, style: const TextStyle(fontSize: 12, color: EmberTheme.textMuted)));

  Widget _empty(EmberProject p, EmberEntity e) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.account_tree_outlined, size: 28, color: EmberTheme.textMuted),
          const SizedBox(height: 6),
          const Text('This object has no logic yet', style: TextStyle(fontSize: 12, color: EmberTheme.textSecondary)),
          const SizedBox(height: 8),
          _guarded(
            disabled: _playing,
            child: (enabled) => FilledButton.icon(
              onPressed: enabled
                  ? () async {
                      final f = await showAddLogicDialog(context, p, e);
                      if (f != null && mounted) setState(() => _chosen = f);
                    }
                  : null,
              icon: const Icon(Icons.add, size: 14),
              label: const Text('Add logic'),
            ),
          ),
        ]),
      );

  /// Wraps a button that changes the scene: disabled with a tooltip during Play.
  Widget _guarded({required bool disabled, required Widget Function(bool enabled) child}) =>
      disabled ? Tooltip(message: stopToChange, child: child(false)) : child(true);

  Widget _header(EmberProject p, EmberEntity e, List<String> logics, String file) {
    const small = TextStyle(fontSize: 11);
    final scene = widget.engine.activeScene;
    final hasGameObject = scene.allEntities.any((x) => x.tags.contains('game'));
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: EmberTheme.borderSubtle))),
      child: Row(children: [
        Text(e.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: EmberTheme.textPrimary)),
        const SizedBox(width: 8),
        if (logics.length > 1)
          DropdownButton<String>(
            value: file,
            style: small,
            underline: const SizedBox.shrink(),
            items: [for (final f in logics) DropdownMenuItem(value: f, child: Text(LogicFiles.displayName(f)))],
            onChanged: (f) => setState(() => _chosen = f),
          )
        else
          Text(LogicFiles.displayName(file), style: const TextStyle(fontSize: 11, color: EmberTheme.textSecondary)),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: EmberTheme.accentFlame)),
          child: const Text('Rows', style: TextStyle(fontSize: 10, color: EmberTheme.accentFlame)),
        ),
        const SizedBox(width: 12),
        _modeButton('Rows', _Mode.rows, const Key('logic-mode-rows')),
        _modeButton('Script', _Mode.script, const Key('logic-mode-script')),
        const Spacer(),
        _guarded(
          disabled: _playing,
          child: (enabled) => TextButton.icon(
            key: const Key('logic-values'),
            onPressed: enabled ? () => _editLogicValues(p, file) : null,
            icon: const Icon(Icons.tune, size: 14),
            label: const Text('Logic values', style: small),
          ),
        ),
        TextButton.icon(
          onPressed: () => GameValuesDialog.show(context, p),
          icon: const Icon(Icons.functions, size: 14),
          label: const Text('Game values', style: small),
        ),
        _guarded(
          disabled: _playing && !hasGameObject,
          child: (enabled) => TextButton.icon(
            onPressed: enabled
                ? () {
                    final game = LogicFiles.ensureGameObject(scene);
                    widget.engine.selectEntity(game);
                  }
                : null,
            icon: const Icon(Icons.public, size: 14),
            label: const Text('Game rules', style: small),
          ),
        ),
      ]),
    );
  }

  Future<void> _editLogicValues(EmberProject p, String file) async {
    final r = RowsDoc.parse(p.scripts[file] ?? '');
    if (r is! RowsLoaded) return;
    final values = await LogicValuesDialog.show(context, r.doc);
    if (values == null || !mounted) return;
    final after = r.doc.copy()
      ..values.clear()
      ..values.addAll(values);
    _changed(p, file, r.doc, after);
  }

  Widget _modeButton(String label, _Mode mode, Key key) {
    final on = _mode == mode;
    return InkWell(
      key: key,
      onTap: () => setState(() => _mode = mode),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: on ? EmberTheme.accentEmber.withValues(alpha: 0.25) : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(label, style: TextStyle(fontSize: 11, color: on ? Colors.white : EmberTheme.textMuted)),
      ),
    );
  }

  Widget _body(EmberProject p, EmberEntity e, String file) {
    final text = p.scripts[file];
    final loaded = text == null ? const RowsUnreadable('The file is missing.') : RowsDoc.parse(text);
    if (loaded is RowsUnreadable) {
      return Center(
        child: Text("This logic can't be opened. ${loaded.reason}\nIt is left as it is.",
            textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: EmberTheme.accentRed)),
      );
    }
    final doc = (loaded as RowsLoaded).doc;
    LogicHistory.instance.record(file, text!);
    if (_mode == _Mode.script) return _scriptView(p, file);
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(width: 230, child: BlockTray(target: e)),
      const VerticalDivider(width: 1, color: EmberTheme.borderSubtle),
      Expanded(
        child: RowsEditor(
          logicFile: file,
          doc: doc,
          readOnly: false,
          problems: _problems,
          target: e,
          onChanged: (d) => _changed(p, file, doc, d),
        ),
      ),
    ]);
  }

  Widget _scriptView(EmberProject p, String file) {
    final source = p.scripts[LogicFiles.scriptOf(file)] ?? '';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
        child: Row(children: [
          const Expanded(
            child: Text('Made from the rows. Edit the rows to change it.', style: TextStyle(fontSize: 11, color: EmberTheme.textMuted)),
          ),
          _guarded(
            disabled: _playing,
            child: (enabled) => TextButton(onPressed: enabled ? () => _convert(p, file) : null, child: const Text('Convert to code')),
          ),
        ]),
      ),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(10),
          child: SelectableText(source, key: const Key('logic-script-text'), style: EmberTheme.codeStyle),
        ),
      ),
    ]);
  }

  Future<void> _convert(EmberProject p, String file) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: EmberTheme.surfacePanel,
        content: const Text('Turn this logic into an Ember Script you edit by hand? The rows will be removed. A backup is kept.',
            style: TextStyle(fontSize: 12)),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Convert to code')),
        ],
      ),
    );
    if (ok != true) return;
    final code = LogicFiles.convertToCode(p, file);
    LogicHistory.instance.clear(file);
    ScriptWorkspaceController.instance.open(code); // edit it by hand from now on
    if (mounted) setState(() => _mode = _Mode.rows);
  }
}
