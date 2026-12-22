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
import '../../logic/rows_generator.dart';
import '../../logic/rows_model.dart';
import '../../scripting/game_values.dart';
import '../../scripting/script_library.dart';
import '../history.dart';
import '../hub/project_manifest.dart';
import '../script/script_workspace.dart';
import '../shortcuts/editor_shortcuts.dart';
import '../theme/ember_theme.dart';
import '../ui_primitives/compact_controls.dart';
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

/// Offers "New logic" or an existing logic for [e]. Attaches the
/// choice, asks for the Logic tab and returns the file (null if cancelled).
Future<String?> showAddLogicDialog(
  BuildContext context,
  EmberProject p,
  EmberEntity e,
) async {
  final existing = LogicFiles.all(p);
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      backgroundColor: EmberTheme.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
        side: const BorderSide(color: EmberTheme.borderMedium),
      ),
      title: const Row(
        children: [
          Icon(
            Icons.account_tree_outlined,
            size: 16,
            color: EmberTheme.accentFlame,
          ),
          SizedBox(width: 8),
          Text(
            'Add logic',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: EmberTheme.textPrimary,
            ),
          ),
        ],
      ),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.of(ctx).pop(''),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: EmberTheme.accentEmber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
              border: Border.all(
                color: EmberTheme.accentEmber.withValues(alpha: 0.45),
              ),
            ),
            child: const Row(
              children: [
                Icon(Icons.add_rounded, size: 16, color: EmberTheme.textPrimary),
                SizedBox(width: 8),
                Text(
                  'New logic',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: EmberTheme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(24, 12, 24, 4),
          child: Text(
            'USE EXISTING LOGIC',
            style: EmberTheme.labelStyle,
          ),
        ),
        if (existing.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 2, 24, 8),
            child: Text(
              'No logic in this project yet',
              style: TextStyle(fontSize: 11, color: EmberTheme.textMuted),
            ),
          ),
        for (final f in existing)
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(f),
            child: Row(
              children: [
                const Icon(
                  Icons.description_outlined,
                  size: 14,
                  color: EmberTheme.textSecondary,
                ),
                const SizedBox(width: 8),
                Text(
                  LogicFiles.displayName(f),
                  style: const TextStyle(
                    fontSize: 12,
                    color: EmberTheme.textPrimary,
                  ),
                ),
              ],
            ),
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
          if (LogicFiles.isLogicScript(c.scriptName))
            LogicFiles.logicFileOf(c.scriptName),
      ];

  String _startRows(RowsDoc d) => jsonEncode([
        for (final r in d.rows)
          if (r.event.blockId == 'event.start') r.toJson(),
      ]);

  /// Undo steps are kept per project and file: another project's `Coin.rows` is another file.
  static String historyKey(EmberProject p, String file) =>
      LogicHistory.keyOf(p.id, file);

  void _changed(EmberProject p, String file, RowsDoc before, RowsDoc after) {
    LogicFiles.save(p, file, after);
    LogicHistory.instance.record(historyKey(p, file), p.scripts[file]!);
    setState(() {
      if (_playing && _startRows(before) != _startRows(after)) {
        _startRowChangedWhilePlaying = true;
      }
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
  Map<String, String> _problemsOf(
    EmberProject p,
    String file,
    RowsDoc doc,
    String text,
  ) {
    final key = '${p.id}::$file::${GameValues.instance.toJsonText()}::$text';
    if (_generated?.$1 != key) {
      final traced = generateRows(
        doc,
        logicName: LogicFiles.displayName(file),
        trace: true,
      );
      _generated = (
        key,
        {for (final pr in traced.problems) pr.elementId: pr.message},
        traced.lineToElement,
      );
    }
    final (_, found, lines) = _generated!;
    final problems = {...found};
    final error = EmberScripts.instance.compileError(LogicFiles.scriptOf(file));
    if (error != null) problems[lines[error.line] ?? 'script'] = error.message;
    return problems;
  }

  KeyEventResult _onKey(
    FocusNode node,
    KeyEvent event,
    EmberProject p,
    String? file,
  ) {
    if (event is! KeyDownEvent || file == null) return KeyEventResult.ignored;
    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    if (!ctrl || EditorShortcutsWrapper.isTypingInTextField) {
      return KeyEventResult.ignored;
    }
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.keyZ && !shift) {
      _restore(p, file, LogicHistory.instance.undo(historyKey(p, file)));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyY ||
        (key == LogicalKeyboardKey.keyZ && shift)) {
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
        if (p == null) {
          return _message(
            Icons.folder_open_outlined,
            'Open a project to add logic.',
          );
        }
        if (e == null) {
          return _message(
            Icons.select_all_rounded,
            'Select an object to see its logic.',
          );
        }
        final logics = _logicsOf(e);
        if (logics.isEmpty) return _empty(p, e);
        final file = logics.contains(_chosen) ? _chosen! : logics.first;
        return Focus(
          focusNode: _focus,
          onKeyEvent: (node, event) => _onKey(node, event, p, file),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) {
              if (!EditorShortcutsWrapper.isTypingInTextField) {
                _focus.requestFocus();
              }
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(p, e, logics, file),
                if (_playing && _startRowChangedWhilePlaying)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: EmberTheme.accentAmber.withValues(alpha: 0.12),
                      border: const Border(
                        bottom: BorderSide(color: EmberTheme.borderSubtle),
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 13,
                          color: EmberTheme.accentAmber,
                        ),
                        SizedBox(width: 6),
                        Text(
                          "New 'When this appears' rows run on the next Play",
                          style: TextStyle(
                            fontSize: 11,
                            color: EmberTheme.accentAmber,
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(child: _body(p, e, file)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _message(IconData icon, String text) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: EmberTheme.surfaceElevated,
                shape: BoxShape.circle,
                border: Border.all(color: EmberTheme.borderSubtle),
              ),
              child: Icon(icon, size: 20, color: EmberTheme.textMuted),
            ),
            const SizedBox(height: 8),
            Text(
              text,
              style: const TextStyle(fontSize: 12, color: EmberTheme.textMuted),
            ),
          ],
        ),
      );

  Widget _empty(EmberProject p, EmberEntity e) => Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
          decoration: BoxDecoration(
            color: EmberTheme.surfaceElevated,
            borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
            border: Border.all(color: EmberTheme.borderSubtle),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: EmberTheme.accentFlame.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: EmberTheme.accentFlame.withValues(alpha: 0.35),
                  ),
                ),
                child: const Icon(
                  Icons.account_tree_outlined,
                  size: 22,
                  color: EmberTheme.accentFlame,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'This object has no logic yet',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: EmberTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              _guarded(
                disabled: _playing,
                child: (enabled) => FilledButton.icon(
                  onPressed: enabled
                      ? () async {
                          final f = await showAddLogicDialog(context, p, e);
                          if (f != null && mounted) setState(() => _chosen = f);
                        }
                      : null,
                  icon: const Icon(Icons.add_rounded, size: 15),
                  label: const Text('Add logic'),
                ),
              ),
            ],
          ),
        ),
      );

  /// Wraps a button that changes the scene: disabled with a tooltip during Play.
  Widget _guarded({
    required bool disabled,
    required Widget Function(bool enabled) child,
  }) =>
      disabled ? Tooltip(message: stopToChange, child: child(false)) : child(true);

  Widget _header(
    EmberProject p,
    EmberEntity e,
    List<String> logics,
    String file,
  ) {
    const small = TextStyle(fontSize: 11, fontWeight: FontWeight.w500);
    final scene = widget.engine.activeScene;
    final hasGameObject = scene.allEntities.any((x) => x.tags.contains('game'));

    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: EmberTheme.surfaceElevated,
        border: Border(bottom: BorderSide(color: EmberTheme.borderSubtle)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.widgets_outlined,
            size: 13,
            color: EmberTheme.textMuted,
          ),
          const SizedBox(width: 5),
          Text(
            e.name,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: EmberTheme.textPrimary,
            ),
          ),
          const SizedBox(width: 8),
          if (logics.length > 1)
            EmberDropdownPill<String>(
              value: file,
              height: 22,
              items: [
                for (final f in logics)
                  DropdownMenuItem(
                    value: f,
                    child: Text(LogicFiles.displayName(f)),
                  ),
              ],
              onChanged: (f) => setState(() => _chosen = f),
            )
          else
            Text(
              LogicFiles.displayName(file),
              style: const TextStyle(
                fontSize: 11,
                color: EmberTheme.textSecondary,
              ),
            ),
          const SizedBox(width: 8),
          const EmberPillBadge(
            label: 'Rows',
            color: EmberTheme.accentFlame,
            mono: false,
          ),
          const SizedBox(width: 12),
          // Recessed segmented toggle
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: EmberTheme.surfaceInput,
              borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
              border: Border.all(color: EmberTheme.borderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ModeSegmentButton(
                  key: const Key('logic-mode-rows'),
                  label: 'Rows',
                  icon: Icons.view_list_rounded,
                  isActive: _mode == _Mode.rows,
                  onTap: () => setState(() => _mode = _Mode.rows),
                ),
                const SizedBox(width: 2),
                _ModeSegmentButton(
                  key: const Key('logic-mode-script'),
                  label: 'Script',
                  icon: Icons.code_rounded,
                  isActive: _mode == _Mode.script,
                  onTap: () => setState(() => _mode = _Mode.script),
                ),
              ],
            ),
          ),
          const Spacer(),
          _guarded(
            disabled: _playing,
            child: (enabled) => TextButton.icon(
              key: const Key('logic-values'),
              onPressed: enabled ? () => _editLogicValues(p, file) : null,
              icon: const Icon(Icons.tune_rounded, size: 13),
              label: const Text('Object values', style: small),
              style: TextButton.styleFrom(
                foregroundColor: EmberTheme.textSecondary,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: const Size(0, 26),
              ),
            ),
          ),
          const SizedBox(width: 2),
          TextButton.icon(
            onPressed: () => GameValuesDialog.show(context, p),
            icon: const Icon(Icons.functions_rounded, size: 13),
            label: const Text('Game values', style: small),
            style: TextButton.styleFrom(
              foregroundColor: EmberTheme.textSecondary,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: const Size(0, 26),
            ),
          ),
          const SizedBox(width: 2),
          _guarded(
            disabled: _playing && !hasGameObject,
            child: (enabled) => TextButton.icon(
              onPressed: enabled
                  ? () {
                      final game = LogicFiles.ensureGameObject(scene);
                      widget.engine.selectEntity(game);
                    }
                  : null,
              icon: const Icon(Icons.public_rounded, size: 13),
              label: const Text('Game rules', style: small),
              style: TextButton.styleFrom(
                foregroundColor: EmberTheme.textSecondary,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: const Size(0, 26),
              ),
            ),
          ),
        ],
      ),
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
    final after = await LogicValuesDialog.show(
      context,
      r.doc,
      logicName: LogicFiles.displayName(file),
      objects: objects,
    );
    if (after == null || !mounted) return;
    _changed(p, file, r.doc, after);
  }

  Widget _body(EmberProject p, EmberEntity e, String file) {
    final text = p.scripts[file];
    final loaded = text == null
        ? const RowsUnreadable('The file is missing.')
        : RowsDoc.parse(text);
    if (loaded is RowsUnreadable) {
      return Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          decoration: BoxDecoration(
            color: EmberTheme.accentRed.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
            border: Border.all(
              color: EmberTheme.accentRed.withValues(alpha: 0.35),
            ),
          ),
          child: Text(
            "This logic can't be opened. ${loaded.reason}\nIt is left as it is.",
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Color(0xFFFCA5A5)),
          ),
        ),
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
    final ids = {
      for (final r in doc.rows) ...[
        r.id,
        for (final b in r.blocks) b.id,
      ],
    };
    final loose = [
      for (final e in problems.entries)
        if (!ids.contains(e.key)) e.value,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (loose.isNotEmpty)
          Container(
            key: const Key('logic-problem-banner'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: EmberTheme.accentRed.withValues(alpha: 0.14),
              border: Border(
                bottom: BorderSide(
                  color: EmberTheme.accentRed.withValues(alpha: 0.35),
                ),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline,
                  size: 13,
                  color: EmberTheme.accentRed,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    "This logic can't run: ${loose.join(' · ')}",
                    style: const TextStyle(
                      fontSize: 11,
                      color: EmberTheme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
            ],
          ),
        ),
      ],
    );
  }

  Widget _scriptView(EmberProject p, String file) {
    final source = p.scripts[LogicFiles.scriptOf(file)] ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: const BoxDecoration(
            color: EmberTheme.surfacePanel,
            border: Border(bottom: BorderSide(color: EmberTheme.borderSubtle)),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.visibility_outlined,
                size: 13,
                color: EmberTheme.textMuted,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Made from the rows. Edit the rows to change it.',
                  style: TextStyle(fontSize: 11, color: EmberTheme.textMuted),
                ),
              ),
              _guarded(
                disabled: _playing,
                child: (enabled) => TextButton.icon(
                  onPressed: enabled ? () => _convert(p, file) : null,
                  icon: const Icon(Icons.transform_rounded, size: 13),
                  label: const Text('Convert to code'),
                  style: TextButton.styleFrom(
                    foregroundColor: EmberTheme.accentEmber,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: const Size(0, 26),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: EmberTheme.surfaceInput,
              borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
              border: Border.all(color: EmberTheme.borderSubtle),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: SelectableText(
                source,
                key: const Key('logic-script-text'),
                style: EmberTheme.codeStyle.copyWith(fontSize: 11.5, height: 1.45),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _convert(EmberProject p, String file) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: EmberTheme.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
          side: const BorderSide(color: EmberTheme.borderMedium),
        ),
        title: const Row(
          children: [
            Icon(
              Icons.transform_rounded,
              size: 18,
              color: EmberTheme.accentEmber,
            ),
            SizedBox(width: 8),
            Text('Convert to code?'),
          ],
        ),
        content: const Text(
          'Turn this logic into an Ember Script you edit by hand? The rows will be removed and scene undo starts over. A backup is kept.',
          style: TextStyle(fontSize: 12, color: EmberTheme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: EmberTheme.accentEmber,
            ),
            child: const Text('Convert to code'),
          ),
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

class _ModeSegmentButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final bool isActive;
  final VoidCallback onTap;

  const _ModeSegmentButton({
    super.key,
    required this.label,
    required this.icon,
    required this.isActive,
    required this.onTap,
  });

  @override
  State<_ModeSegmentButton> createState() => _ModeSegmentButtonState();
}

class _ModeSegmentButtonState extends State<_ModeSegmentButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: widget.isActive
                ? EmberTheme.accentEmber.withValues(alpha: 0.24)
                : (_hovered ? EmberTheme.surfaceHover : Colors.transparent),
            borderRadius: BorderRadius.circular(3),
            border: widget.isActive
                ? Border.all(
                    color: EmberTheme.accentEmber.withValues(alpha: 0.5),
                    width: 1,
                  )
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 11,
                color: widget.isActive
                    ? EmberTheme.textPrimary
                    : EmberTheme.textMuted,
              ),
              const SizedBox(width: 4),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight:
                      widget.isActive ? FontWeight.w600 : FontWeight.w500,
                  color: widget.isActive
                      ? EmberTheme.textPrimary
                      : (_hovered
                          ? EmberTheme.textPrimary
                          : EmberTheme.textMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
