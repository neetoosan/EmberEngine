import 'package:flutter/material.dart';

import '../../core/entity.dart';
import '../../logic/block_catalog.dart';
import '../../logic/block_labels.dart';
import '../theme/ember_theme.dart';
import 'block_chip.dart';
import 'rows_editor.dart' show requiredComponents;

export '../../logic/block_labels.dart' show trayLabel, trayMatches;

/// What a block dragged from the tray carries.
class BlockDragData {
  final String blockId;
  const BlockDragData(this.blockId);
}


/// The blocks the tray offers for [target] (null: every block). Only 2D
/// objects are offered blocks whose (2D) components dropping them adds.
List<BlockDef> trayBlocks(EmberEntity? target) => target == null
    ? [...BlockCatalog.instance.friendly, ...BlockCatalog.instance.auto]
    : BlockCatalog.instance.forObject(target, addable: BlockCatalog.is2D(target) ? requiredComponents.keys.toSet() : const {});

/// Searchable, categorised blocks to drag into rows.
class BlockTray extends StatefulWidget {
  /// The object whose logic is being edited (null: show everything).
  final EmberEntity? target;
  const BlockTray({super.key, required this.target});

  @override
  State<BlockTray> createState() => _BlockTrayState();
}

class _BlockTrayState extends State<BlockTray> {
  String _query = '';

  bool _matches(BlockDef b) => trayMatches(b, _query);

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final available = trayBlocks(target);
    final not2D = target != null && !BlockCatalog.is2D(target);
    final friendly = available.where((b) => !b.auto && b.kind != BlockKind.flow && _matches(b)).toList();
    final auto = available.where((b) => b.auto && _matches(b)).toList();

    final byCategory = <String, List<BlockDef>>{};
    for (final b in friendly) {
      byCategory.putIfAbsent(b.category, () => []).add(b);
    }

    return Material(
      color: EmberTheme.surfacePanel,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: TextField(
            style: const TextStyle(fontSize: 12),
            decoration: const InputDecoration(
              isDense: true,
              prefixIcon: Icon(Icons.search, size: 16),
              hintText: 'Find a block',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _query = v.trim()),
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(horizontal: 8), children: [
            for (final e in byCategory.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(e.key.toUpperCase(), style: EmberTheme.headerStyle.copyWith(fontSize: 10, letterSpacing: 1)),
              ),
              for (final b in e.value) _tile(b, disabled: not2D && b.twoDOnly),
            ],
            if (auto.isNotEmpty)
              ExpansionTile(
                initiallyExpanded: _query.isNotEmpty,
                tilePadding: EdgeInsets.zero,
                title: Text(autoCategory.toUpperCase(), style: EmberTheme.headerStyle.copyWith(fontSize: 10, letterSpacing: 1)),
                children: [for (final b in auto) _tile(b, disabled: false)],
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _tile(BlockDef b, {required bool disabled}) {
    final target = widget.target;
    // Components dropping the block will add.
    final needs = target == null ? const <String>[] : [for (final r in BlockCatalog.missingOn(b, target)) requiredComponents[r]?.$1 ?? r];
    final tile = Container(
      key: ValueKey('tray-${b.id}'),
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: EmberTheme.surfaceCard,
        borderRadius: BorderRadius.circular(6),
        border: Border(left: BorderSide(color: disabled ? EmberTheme.textMuted : blockColor(b.kind), width: 3)),
      ),
      child: Row(children: [
        Text(b.icon, style: TextStyle(fontSize: 12, color: disabled ? EmberTheme.textMuted : blockColor(b.kind))),
        const SizedBox(width: 6),
        Expanded(
          // Auto blocks: what it does, then the signature, muted.
          child: Text.rich(
              TextSpan(children: [
                if (b.doc != null && b.doc!.isNotEmpty) ...[TextSpan(text: b.doc), const TextSpan(text: '  ')],
                TextSpan(text: trayLabel(b), style: b.auto && b.doc != null && b.doc!.isNotEmpty ? const TextStyle(color: EmberTheme.textMuted) : null),
              ]),
              style: TextStyle(fontSize: 12, color: disabled ? EmberTheme.textMuted : EmberTheme.textPrimary),
              overflow: TextOverflow.ellipsis),
        ),
        if (disabled)
          const Text('2D only', style: TextStyle(fontSize: 10, color: EmberTheme.textMuted))
        else if (needs.isNotEmpty)
          Flexible(
            child: Text('needs ${needs.join(' and ')}',
                style: const TextStyle(fontSize: 10, color: EmberTheme.textMuted), overflow: TextOverflow.ellipsis, textAlign: TextAlign.right),
          ),
      ]),
    );
    if (disabled) return Tooltip(message: 'This block works on 2D objects for now', child: tile);
    final help = b.help;
    final draggable = Draggable<BlockDragData>(
      data: BlockDragData(b.id),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: Opacity(opacity: 0.9, child: SizedBox(width: 240, child: tile)),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: tile),
      child: MouseRegion(cursor: SystemMouseCursors.grab, child: tile),
    );
    return help == null ? draggable : Tooltip(message: help, waitDuration: const Duration(milliseconds: 500), child: draggable);
  }
}
