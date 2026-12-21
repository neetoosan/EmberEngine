import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/engine_loop.dart';
import '../../core/entity.dart';
import '../../core/event_bus.dart';
import '../../core/game_script.dart';
import '../../logic/block_catalog.dart';
import '../../logic/logic_files.dart';
import '../../logic/logic_history.dart';
import '../../logic/rows_model.dart';
import '../../logic/rows_generator.dart';
import '../../scripting/game_values.dart';
import '../../scripting/script_library.dart';
import '../history.dart';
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
  /// The last generation: its key, problems by element, and line → element map.
  (String, Map<String, String>, Map<int, String>)? _generated;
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

  /// Undo steps are kept per project and file: another project's `Coin.rows` is another file.
  static String historyKey(EmberProject p, String file) => LogicHistory.keyOf(p.id, file);

  void _changed(EmberProject p, String file, RowsDoc before, RowsDoc after) {
    LogicFiles.save(p, file, after);
    LogicHistory.instance.record(historyKey(p, file), p.scripts[file]!);
    setState(() {
      if (_playing && _startRows(before) != _startRows(after)) _startRowChangedWhilePlaying = true;
    });
  }

  void _restore(EmberProject p, String file, String? json) {
    if (json == null) return;
    final r = RowsDoc.parse(json);
    if (r is! RowsLoaded) return;
    LogicFiles.save(p, file, r.doc);
    setState(() {});
  }

  /// The problems of [doc] by row or block id (blocks that can't become code,
  /// and the script's compile error), worked out whenever the logic is shown.
  Map<String, String> _problemsOf(EmberProject p, String file, RowsDoc doc, String text) {
    final key = '${p.id}::$file::${GameValues.instance.toJsonText()}::$text';
    if (_generated?.$1 != key) {
      final traced = generateRows(doc, logicName: LogicFiles.displayName(file), trace: true);
      _generated = (key, {for (final pr in traced.problems) pr.elementId: pr.message}, traced.lineToElement);
    }
    final (_, found, lines) = _generated!;
    final problems = {...found};
    final error = EmberScripts.instance.compileError(LogicFiles.scriptOf(file));
    if (error != null) problems[lines[error.line] ?? 'script'] = error.message;
    return problems;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event, EmberProject p, String? file) {
    if (event is! KeyDownEvent || file == null) return KeyEventResult.ignored;
    final ctrl = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    if (!ctrl || EditorShortcutsWrapper.isTypingInTextField) return KeyEventResult.ignored;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyZ && !shift) {
      _restore(p, file, LogicHistory.instance.undo(historyKey(p, file)));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyY || (key == LogicalKeyboardKey.keyZ && shift)) {
      _restore(p, file, LogicHistory.instance.redo(historyKey(p, file)));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      // Game values: saving them can rewrite state blocks in every logic.
      listenable: Listenable.merge([widget.engine, GameValues.instance]),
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
    // Objects running this logic in every scene: their own values follow renamed states.
    final script = LogicFiles.scriptOf(file);
    final objects = [
      for (final scene in {widget.engine.activeScene, ...p.scenes.values})
        for (final e in scene.allEntities)
          for (final c in e.getComponents<ScriptComponent>())
            if (c.scriptName == script) c,
    ];
    final after = await LogicValuesDialog.show(context, r.doc, logicName: LogicFiles.displayName(file), objects: objects);
    if (after == null || !mounted) return;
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
    LogicHistory.instance.record(historyKey(p, file), text!);
    if (_mode == _Mode.script) return _scriptView(p, file);
    final problems = _problemsOf(p, file, doc, text);
    if (!BlockCatalog.is2D(e)) {
      for (final pr in twoDOnlyProblems(doc)) {
        problems.putIfAbsent(pr.elementId, () => pr.message);
      }
    }
    final ids = {for (final r in doc.rows) ...[r.id, for (final b in r.blocks) b.id]};
    final loose = [for (final e in problems.entries) if (!ids.contains(e.key)) e.value];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (loose.isNotEmpty)
        Container(
          key: const Key('logic-problem-banner'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          color: EmberTheme.accentRed.withValues(alpha: 0.18),
          child: Text("This logic's script doesn't run: ${loose.join(' · ')}",
              style: const TextStyle(fontSize: 11, color: EmberTheme.textPrimary)),
        ),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: 230, child: BlockTray(target: e)),
          const VerticalDivider(width: 1, color: EmberTheme.borderSubtle),
          Expanded(
            child: RowsEditor(
              logicFile: file,
              doc: doc,
              readOnly: false,
              problems: problems,
              target: e,
              project: p,
              onChanged: (d) => _changed(p, file, doc, d),
            ),
          ),
        ]),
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
        content: const Text('Turn this logic into an Ember Script you edit by hand? The rows will be removed and scene undo starts over. A backup is kept.',
            style: TextStyle(fontSize: 12)),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Convert to code')),
        ],
      ),
    );
    if (ok != true) return;
    // Convert to code can't be undone through the scene history (spec): steps
    // from before it would point objects back at the removed logic.
    EditorHistory.instance.flush();
    final code = LogicFiles.convertToCode(p, file);
    EditorHistory.instance.clear();
    LogicHistory.instance.clear(historyKey(p, file));
    ScriptWorkspaceController.instance.open(code); // edit it by hand from now on
    if (mounted) setState(() => _mode = _Mode.rows);
  }
}
