import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector2;

import '../../core/component.dart';
import '../../core/engine_loop.dart';
import '../../core/entity.dart';
import '../../core/event_bus.dart';
import '../../logic/block_catalog.dart';
import '../../logic/logic_files.dart';
import '../../logic/logic_trace.dart';
import '../../logic/rows_model.dart';
import '../../core/touch_layout.dart';
import '../../core/transform2d.dart';
import '../../scripting/game_values.dart';
import '../../subsystems/combat/combat.dart';
import '../../subsystems/physics/character_controller2d.dart';
import '../../subsystems/two_d/camera2d.dart';
import '../../subsystems/two_d/flame_components.dart';
import '../../subsystems/two_d/sprite_animator.dart';
import '../../subsystems/two_d/top_down_controller.dart';
import '../history.dart';
import '../hub/project_manifest.dart';
import '../theme/ember_theme.dart';
import 'block_chip.dart';
import 'block_tray.dart';
import 'game_values_dialog.dart';

/// Components a block may need: its Inspector card title, the component's type as
/// saved in scenes, and how to make one for an object. Blocks needing only
/// these stay in the tray; dropping one adds what is missing.
final Map<String, (String, String, EmberComponent Function(EmberEntity target))> requiredComponents = {
  'SpriteAnimatorComponent': ('Sprite Animator', 'Sprite Animator', (_) => SpriteAnimatorComponent(clips: 'idle=0')),
  // Without a tile map, the invisible floor at y 500 keeps it from falling forever.
  'CharacterController2DComponent': ('Platformer Controller 2D', 'Character Controller 2D', (e) => CharacterController2DComponent(groundY: _hasTileMap(e) ? 1e6 : 500)),
  'TopDownController2DComponent': ('Top-Down Controller 2D', 'Top-Down Controller 2D', (_) => TopDownController2DComponent()),
  'FlameSpriteComponent': ('Flame Sprite', 'Flame Sprite', (_) => FlameSpriteComponent()),
  // A player gets team "player" and stays when its health runs out.
  'HealthComponent': ('Health', 'Health', HealthComponent.forObject),
};

bool _hasTileMap(EmberEntity e) =>
    (e.scene ?? EmberEngine.instance.activeScene).allEntities.any((x) => x.hasComponent<FlameTileMapComponent>());

/// Blocks that move an object with the arrow keys: phones need on-screen controls for them.
const _keyboardBlocks = {'act.platformControls', 'act.topDownControls', 'act.moveWithKeys'};

/// A block being moved within or between rows.
class _MoveBlock {
  final String blockId;
  const _MoveBlock(this.blockId);
}

/// "When ___ → Do ___" rows, edited by dragging blocks from the tray.
class RowsEditor extends StatefulWidget {
  final String logicFile;
  final RowsDoc doc;
  final ValueChanged<RowsDoc> onChanged;
  final bool readOnly;

  /// Problems by row or block id (from generation or compiling).
  final Map<String, String> problems;

  /// The object being edited (blocks dropped on it add the components they need).
  final EmberEntity? target;

  /// The project (for the on-screen controls offer).
  final EmberProject? project;

  const RowsEditor({
    super.key,
    required this.logicFile,
    required this.doc,
    required this.onChanged,
    required this.readOnly,
    this.problems = const {},
    this.target,
    this.project,
  });

  @override
  State<RowsEditor> createState() => _RowsEditorState();
}

class _RowsEditorState extends State<RowsEditor> {
  RowsDoc get doc => widget.doc;

  /// Applies [edit] to a copy of the doc and reports it.
  void _edit(void Function(RowsDoc d) edit) {
    final d = doc.copy();
    edit(d);
    widget.onChanged(d);
  }

  EventRow _row(RowsDoc d, String id) => d.rows.firstWhere((r) => r.id == id);

  bool _accepts(BlockDragData? data, BlockKind kind) {
    if (widget.readOnly || data == null) return false;
    return BlockCatalog.instance.byId(data.blockId)?.kind == kind;
  }

  void _snack(String text, {SnackBarAction? action}) =>
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text), action: action));

  /// Adds the components [blockId] needs to the object, as one scene undo
  /// step. Returns their names (empty when nothing was added).
  List<String> _addComponents(String blockId) {
    final target = widget.target;
    final def = BlockCatalog.instance.byId(blockId);
    if (target == null || def == null) return const [];
    final missing = BlockCatalog.missingOn(def, target);
    if (missing.isEmpty) return const [];
    final names = [for (final m in missing) requiredComponents[m]?.$1 ?? m].join(' and ');
    if (EmberEngine.instance.playState != PlayState.stopped) {
      _snack('Needs $names. Stop to change this.');
      return const [];
    }
    if (!BlockCatalog.is2D(target)) {
      _snack('Needs $names, which works on 2D objects only.');
      return const [];
    }
    if (missing.any((m) => !requiredComponents.containsKey(m))) {
      _snack('Needs $names. Add it in the Inspector.');
      return const [];
    }
    EditorHistory.instance.flush(); // earlier edits stay their own step
    for (final m in missing) {
      target.addComponent(requiredComponents[m]!.$3(target));
    }
    EditorHistory.instance.flush();
    return [for (final m in missing) requiredComponents[m]!.$1];
  }

  /// The first block in this logic that moves with the arrow keys: offers
  /// on-screen controls when the game has none.
  void _offerTouchControls(String blockId, {required bool first, required List<String> added}) {
    final p = widget.project;
    if (first && _keyboardBlocks.contains(blockId) && p != null && p.game.touchLayout.isEmpty) {
      _snack('Phones will need on-screen controls. Add them?',
          action: SnackBarAction(
            label: 'Add them',
            onPressed: () {
              if (!p.game.touchLayout.isEmpty) return; // set in the meantime: keep it
              p.game.touch = blockId == 'act.platformControls'
                  ? TouchLayout(stick: true, buttons: [TouchButton(label: 'Jump', key: 'action:jump', icon: 'jump')])
                  : TouchLayout(stick: true);
            },
          ));
    } else if (added.isNotEmpty) {
      _snack('Added ${added.join(' and ')} to ${widget.target!.name}.');
    }
  }

  /// An off-screen block dropped in a scene with no Camera 2D: offers to add
  /// one, as one scene undo step. Without a camera the game view follows the
  /// player character, so with one the new camera follows it too (centred
  /// on it); otherwise it stays still in the middle of the default design area.
  void _offerCamera(String blockId) {
    if (!offScreenBlocks.contains(blockId) || EmberEngine.instance.playState != PlayState.stopped) return;
    final scene = widget.target?.scene ?? EmberEngine.instance.activeScene;
    if (Camera2DComponent.findIn(scene) != null) return;
    final player = scene.allEntities
        .where((e) =>
            e.enabled &&
            e.hasComponent<Transform2DComponent>() &&
            (e.hasComponent<CharacterController2DComponent>() || e.hasComponent<TopDownController2DComponent>()))
        .firstOrNull;
    _snack(
        player == null
            ? 'Off-screen blocks need a Camera 2D. Add one? The view will stay still.'
            : 'Off-screen blocks need a Camera 2D. Add one that follows ${player.name}?',
        action: SnackBarAction(
          label: 'Add one',
          onPressed: () {
            if (Camera2DComponent.findIn(scene) != null) return; // added in the meantime
            EditorHistory.instance.flush(); // earlier edits stay their own step
            final at = player?.getComponent<Transform2DComponent>()!.worldPosition.clone() ?? Vector2(320, 180);
            scene.addEntity(EmberEntity(name: 'Camera')
              ..addComponent(Transform2DComponent(position: at, size: Vector2.zero()))
              ..addComponent(Camera2DComponent(designWidth: 640, designHeight: 360, followTarget: player?.name ?? '')));
            EditorHistory.instance.flush();
          },
        ));
  }

  /// The slot values a dropped block starts with. State blocks get the first
  /// game State value (else the first of this logic's) and its first state.
  static Map<String, Object?>? _dropArgs(RowsDoc d, String blockId) {
    final def = BlockCatalog.instance.byId(blockId);
    if (def == null || !def.slots.any((s) => s.type == SlotType.stateValue)) return null;
    final game = GameValues.instance.all.where((v) => v.isState).firstOrNull;
    final logic = d.values.where((v) => v.isState).firstOrNull;
    final Map<String, Object?> ref;
    final List<String> states;
    if (game != null) {
      (ref, states) = ({'game': game.name}, game.states!);
    } else if (logic != null) {
      (ref, states) = ({'logic': logic.name}, logic.states!);
    } else {
      return null;
    }
    return {
      for (final s in def.slots)
        if (s.type == SlotType.stateValue)
          s.name: ref
        else if (s.type == SlotType.stateOption)
          s.name: states.first
        else if (s.defaultValue != null)
          s.name: s.defaultValue,
    };
  }

  void _addBlock(String rowId, String blockId, String where) {
    final first = !doc.rows.any((r) => r.blocks.any((b) => _keyboardBlocks.contains(b.blockId)));
    _edit((d) {
      final row = _row(d, rowId);
      final use = BlockUse(id: d.newId('b'), blockId: blockId, args: _dropArgs(d, blockId));
      switch (where) {
        case 'when':
          row.event = use;
        case 'if':
          row.conditions.add(use);
        case 'otherwise':
          row.otherwise.add(use);
        default:
          row.actions.add(use);
      }
    });
    _offerTouchControls(blockId, first: first, added: _addComponents(blockId));
    _offerCamera(blockId);
  }

  /// Moves the block [blockId] in front of [beforeId] (or to the end of
  /// [rowId]'s [where] list when [beforeId] is null).
  void _moveBlock(String blockId, String rowId, String where, String? beforeId) {
    if (blockId == beforeId) return;
    _edit((d) {
      BlockUse? moved;
      for (final r in d.rows) {
        for (final list in [r.conditions, r.actions, r.otherwise]) {
          final i = list.indexWhere((b) => b.id == blockId);
          if (i >= 0) moved = list.removeAt(i);
        }
      }
      if (moved == null) return;
      final row = _row(d, rowId);
      final list = where == 'if' ? row.conditions : (where == 'otherwise' ? row.otherwise : row.actions);
      final at = beforeId == null ? -1 : list.indexWhere((b) => b.id == beforeId);
      list.insert(at < 0 ? list.length : at, moved);
    });
  }

  @override
  Widget build(BuildContext context) {
    final values = [for (final v in doc.values) v.name];
    return ListenableBuilder(
      listenable: LogicTrace.instance,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.all(8),
        children: [
          for (var i = 0; i < doc.rows.length; i++) _rowCard(context, doc.rows[i], i, values),
          _newRowTarget(),
        ],
      ),
    );
  }

  Widget _newRowTarget() => DragTarget<BlockDragData>(
        key: const Key('new-row'),
        onWillAcceptWithDetails: (d) => _accepts(d.data, BlockKind.event),
        onAcceptWithDetails: (d) {
          _edit((doc) => doc.rows.add(EventRow(
              id: doc.newId('r'), event: BlockUse(id: doc.newId('b'), blockId: d.data.blockId, args: _dropArgs(doc, d.data.blockId)))));
          // A new row's event may need a component too (the Health events)
          _offerTouchControls(d.data.blockId, first: false, added: _addComponents(d.data.blockId));
          _offerCamera(d.data.blockId);
        },
        builder: (context, candidates, _) => Container(
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: candidates.isNotEmpty ? EmberTheme.accentFlame : EmberTheme.borderMedium),
          ),
          child: const Text('+ New row: drop a "When…" block here', style: TextStyle(fontSize: 12, color: EmberTheme.textMuted)),
        ),
      );

  Widget _rowCard(BuildContext context, EventRow row, int index, List<String> values) {
    final lit = LogicTrace.instance.isLit(LogicFiles.scriptOf(widget.logicFile), row.id);
    final problem = widget.problems[row.id];
    final card = Container(
      key: Key(row.enabled ? 'row-${row.id}' : 'row-off-${row.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: EmberTheme.surfacePanel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: problem != null ? EmberTheme.accentRed : (lit ? EmberTheme.accentAmber : EmberTheme.borderMedium),
          width: lit ? 1.6 : 1,
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _rowHeader(context, row, index),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(flex: 4, child: _whenColumn(row, values)),
            const VerticalDivider(width: 1, color: EmberTheme.borderSubtle),
            Expanded(flex: 6, child: _doColumn(row, values)),
          ]),
        ),
      ]),
    );
    return Opacity(opacity: row.enabled ? 1 : 0.45, child: card);
  }

  Widget _rowHeader(BuildContext context, EventRow row, int index) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 4, 2, 0),
        child: Row(children: [
          Text('ROW ${index + 1}', style: EmberTheme.headerStyle.copyWith(fontSize: 10, letterSpacing: 1)),
          if (row.comment.isNotEmpty) ...[
            const SizedBox(width: 8),
            Expanded(child: Text(row.comment, style: const TextStyle(fontSize: 11, color: EmberTheme.textMuted), overflow: TextOverflow.ellipsis)),
          ] else
            const Spacer(),
          if (!widget.readOnly)
            PopupMenuButton<String>(
              key: Key('row-menu-${row.id}'),
              iconSize: 16,
              tooltip: 'Row options',
              onSelected: (v) => _rowAction(context, row, index, v),
              itemBuilder: (_) => [
                if (index > 0) const PopupMenuItem(value: 'up', child: Text('Move up')),
                if (index < doc.rows.length - 1) const PopupMenuItem(value: 'down', child: Text('Move down')),
                PopupMenuItem(value: 'toggle', child: Text(row.enabled ? 'Turn off' : 'Turn on')),
                const PopupMenuItem(value: 'comment', child: Text('Comment…')),
                const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                const PopupMenuItem(value: 'delete', child: Text('Delete row')),
              ],
            ),
        ]),
      );

  Future<void> _rowAction(BuildContext context, EventRow row, int index, String action) async {
    switch (action) {
      case 'up':
      case 'down':
        _edit((d) {
          final r = d.rows.removeAt(index);
          d.rows.insert(action == 'up' ? index - 1 : index + 1, r);
        });
      case 'toggle':
        _edit((d) => _row(d, row.id).enabled = !row.enabled);
      case 'delete':
        _edit((d) => d.rows.removeWhere((r) => r.id == row.id));
      case 'duplicate':
        _edit((d) {
          BlockUse fresh(BlockUse b) => BlockUse(id: d.newId('b'), blockId: b.blockId, args: b.copyWith().args);
          final copy = EventRow(
            id: d.newId('r'),
            event: fresh(row.event),
            conditions: [for (final c in row.conditions) fresh(c)],
            actions: [for (final a in row.actions) fresh(a)],
            otherwise: [for (final o in row.otherwise) fresh(o)],
            anyOf: row.anyOf,
            enabled: row.enabled,
            comment: row.comment,
          );
          d.rows.insert(index + 1, copy);
        });
      case 'comment':
        final c = TextEditingController(text: row.comment);
        final text = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Comment', style: TextStyle(fontSize: 14)),
            content: TextField(controller: c, autofocus: true),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.of(ctx).pop(c.text), child: const Text('OK')),
            ],
          ),
        );
        c.dispose();
        if (text != null) _edit((d) => _row(d, row.id).comment = text.trim());
    }
  }

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(s, style: const TextStyle(fontSize: 10, letterSpacing: 1, color: EmberTheme.textMuted)),
      );

  Widget _chip(EventRow row, BlockUse use, List<String> values, {VoidCallback? onRemove}) => BlockChip(
        use: use,
        logicFile: widget.logicFile,
        readOnly: widget.readOnly,
        problem: widget.problems[use.id],
        logicValues: values,
        logicValueDefs: doc.values,
        onMakeStateValue: widget.project == null || widget.readOnly ? null : () => GameValuesDialog.show(context, widget.project!),
        onRemove: onRemove,
        onChanged: (u) => _edit((d) {
          final r = _row(d, row.id);
          if (r.event.id == u.id) r.event = u;
          for (final list in [r.conditions, r.actions, r.otherwise]) {
            final i = list.indexWhere((b) => b.id == u.id);
            if (i >= 0) list[i] = u;
          }
        }),
      );

  Widget _removable(EventRow row, BlockUse use, List<String> values, String where) {
    final chip = _chip(row, use, values, onRemove: () => _edit((d) {
      final r = _row(d, row.id);
      for (final list in [r.conditions, r.actions, r.otherwise]) {
        list.removeWhere((b) => b.id == use.id);
      }
    }));
    if (widget.readOnly) return chip;
    // Drag a placed block to reorder it; drop other blocks on it to insert before it.
    return DragTarget<_MoveBlock>(
      onWillAcceptWithDetails: (d) => d.data.blockId != use.id,
      onAcceptWithDetails: (d) => _moveBlock(d.data.blockId, row.id, where, use.id),
      builder: (context, candidates, _) => Container(
        decoration: candidates.isEmpty
            ? null
            : const BoxDecoration(border: Border(top: BorderSide(color: EmberTheme.accentAmber, width: 2))),
        child: LongPressDraggable<_MoveBlock>(
          data: _MoveBlock(use.id),
          feedback: Material(color: Colors.transparent, child: SizedBox(width: 260, child: Opacity(opacity: 0.9, child: chip))),
          childWhenDragging: Opacity(opacity: 0.3, child: chip),
          child: chip,
        ),
      ),
    );
  }

  /// A column area that accepts tray blocks of [kind] and moved blocks.
  Widget _area({required Key key, required EventRow row, required BlockKind kind, required String where, required Widget child}) {
    return DragTarget<Object>(
      key: key,
      onWillAcceptWithDetails: (d) => switch (d.data) {
        final BlockDragData b => _accepts(b, kind),
        final _MoveBlock _ => !widget.readOnly && where != 'when',
        _ => false,
      },
      onAcceptWithDetails: (d) => switch (d.data) {
        final BlockDragData b => _addBlock(row.id, b.blockId, where),
        final _MoveBlock m => _moveBlock(m.blockId, row.id, where, null),
        _ => null,
      },
      builder: (context, candidates, _) => Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        color: candidates.isNotEmpty ? EmberTheme.surfaceHover : Colors.transparent,
        child: child,
      ),
    );
  }

  Widget _hint(String s) => Container(
        padding: const EdgeInsets.symmetric(vertical: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: EmberTheme.borderSubtle)),
        child: Text(s, style: const TextStyle(fontSize: 11, color: EmberTheme.textMuted)),
      );

  Widget _whenColumn(EventRow row, List<String> values) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _area(
        key: Key('when-${row.id}'),
        row: row,
        kind: BlockKind.event,
        where: 'when',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_label('WHEN'), _chip(row, row.event, values)]),
      ),
      _area(
        key: Key('if-${row.id}'),
        row: row,
        kind: BlockKind.condition,
        where: 'if',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (row.conditions.isNotEmpty)
            Row(children: [
              _label(row.conditions.length > 1 && row.anyOf ? 'IF ANY OF' : 'IF'),
              const Spacer(),
              if (row.conditions.length > 1 && !widget.readOnly)
                TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(40, 20)),
                  onPressed: () => _edit((d) => _row(d, row.id).anyOf = !row.anyOf),
                  child: Text(row.anyOf ? 'Any of' : 'All of', style: const TextStyle(fontSize: 10)),
                ),
            ]),
          for (final c in row.conditions) _removable(row, c, values, 'if'),
          if (!widget.readOnly) _hint('+ condition'),
        ]),
      ),
    ]);
  }

  Widget _doColumn(EventRow row, List<String> values) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _area(
        key: Key('do-${row.id}'),
        row: row,
        kind: BlockKind.action,
        where: 'do',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _label('DO'),
          for (final a in row.actions) _removable(row, a, values, 'do'),
          if (!widget.readOnly) _hint('+ action'),
        ]),
      ),
      if (row.conditions.isNotEmpty)
        _area(
          key: Key('otherwise-${row.id}'),
          row: row,
          kind: BlockKind.action,
          where: 'otherwise',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _label('OTHERWISE'),
            for (final a in row.otherwise) _removable(row, a, values, 'otherwise'),
            if (!widget.readOnly) _hint('+ action'),
          ]),
        ),
    ]);
  }
}
