import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart' as vm;
import '../../core/engine_loop.dart';
import '../../core/entity.dart';
import '../../core/event_bus.dart';
import '../../core/transform2d.dart';
import '../../core/transform3d.dart';
import '../../subsystems/three_d/camera3d.dart';
import '../../subsystems/three_d/components3d.dart';
import '../../subsystems/three_d/lighting.dart';
import '../../subsystems/three_d/material.dart';
import '../../subsystems/two_d/flame_components.dart';
import '../theme/ember_theme.dart';
import '../ui_primitives/compact_controls.dart';

/// Left Shelf Hierarchy Panel (width controlled by [EmberPanelScope], default 240px).
///
/// Displays parent-child entity tree with indent guides, search filtering,
/// inline rename, right-click context menu, duplication, visibility toggles,
/// entity creation dropdown, and deletion.
class HierarchyPanel extends StatefulWidget {
  final EmberEngine engine;

  const HierarchyPanel({super.key, required this.engine});

  @override
  State<HierarchyPanel> createState() => _HierarchyPanelState();
}

class _HierarchyPanelState extends State<HierarchyPanel> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  String _searchFilter = '';
  bool _searchFocused = false;
  final Set<String> _collapsedEntityIds = {};
  String? _renamingEntityId;

  @override
  void initState() {
    super.initState();
    _searchFocusNode.addListener(_onSearchFocusChanged);
  }

  void _onSearchFocusChanged() {
    if (mounted) {
      setState(() => _searchFocused = _searchFocusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _searchFilter = '');
  }

  bool _matchesFilter(EmberEntity entity) {
    if (_searchFilter.isEmpty) return true;
    if (entity.name.toLowerCase().contains(_searchFilter)) return true;
    return entity.getAllDescendants().any(
          (d) => d.name.toLowerCase().contains(_searchFilter),
        );
  }

  int _countMatches(List<EmberEntity> entities) {
    var count = 0;
    for (final e in entities) {
      if (e.name.toLowerCase().contains(_searchFilter)) count++;
    }
    return count;
  }

  void _toggleExpandAll(List<EmberEntity> allEntities) {
    final parents = allEntities.where((e) => e.children.isNotEmpty).toList();
    final allCollapsed =
        parents.isNotEmpty && parents.every((p) => _collapsedEntityIds.contains(p.id));
    setState(() {
      if (allCollapsed) {
        _collapsedEntityIds.clear();
      } else {
        for (final p in parents) {
          _collapsedEntityIds.add(p.id);
        }
      }
    });
  }

  void _duplicateEntity(EmberEntity entity) {
    final copy = EmberEntity.fromJson(entity.toJson(), generateNewIds: true);
    copy.name = '${entity.name} (Copy)';
    final parent = entity.parent;
    if (parent != null) {
      parent.addChild(copy);
      _collapsedEntityIds.remove(parent.id);
    } else {
      widget.engine.activeScene.addEntity(copy);
    }
    widget.engine.selectEntity(copy);
    setState(() {});
  }

  void _addChildEmpty(EmberEntity parent) {
    final is2D = widget.engine.mode == EngineMode.twoD;
    final child = EmberEntity(name: 'Empty Entity');
    if (is2D) {
      child.addComponent(Transform2DComponent());
    } else {
      child.addComponent(Transform3DComponent());
    }
    parent.addChild(child);
    _collapsedEntityIds.remove(parent.id);
    widget.engine.selectEntity(child);
    setState(() {});
  }

  void _deleteEntity(EmberEntity entity) {
    if (_renamingEntityId == entity.id) {
      _renamingEntityId = null;
    }
    _collapsedEntityIds.remove(entity.id);
    widget.engine.activeScene.removeEntity(entity);
    setState(() {});
  }

  void _startRename(EmberEntity entity) {
    setState(() => _renamingEntityId = entity.id);
  }

  void _commitRename(EmberEntity entity, String newName) {
    final trimmed = newName.trim();
    if (trimmed.isNotEmpty && trimmed != entity.name) {
      entity.name = trimmed;
    }
    if (mounted) {
      setState(() {
        if (_renamingEntityId == entity.id) {
          _renamingEntityId = null;
        }
      });
    }
  }

  void _cancelRename(EmberEntity entity) {
    if (mounted) {
      setState(() {
        if (_renamingEntityId == entity.id) {
          _renamingEntityId = null;
        }
      });
    }
  }

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPosition,
    EmberEntity entity,
  ) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      color: EmberTheme.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
        side: const BorderSide(color: EmberTheme.borderHighlight),
      ),
      items: [
        _contextItem('rename', Icons.drive_file_rename_outline, 'Rename'),
        _contextItem('duplicate', Icons.copy_outlined, 'Duplicate'),
        _contextItem('add_child', Icons.create_new_folder_outlined, 'Add Child Empty'),
        _contextItem(
          'toggle_visible',
          entity.enabled ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          'Toggle Visible',
        ),
        const PopupMenuDivider(height: 1),
        _contextItem('delete', Icons.delete_outline, 'Delete', destructive: true),
      ],
    );

    if (!mounted || action == null) return;
    switch (action) {
      case 'rename':
        _startRename(entity);
        break;
      case 'duplicate':
        _duplicateEntity(entity);
        break;
      case 'add_child':
        _addChildEmpty(entity);
        break;
      case 'toggle_visible':
        setState(() => entity.enabled = !entity.enabled);
        break;
      case 'delete':
        _deleteEntity(entity);
        break;
    }
  }

  PopupMenuItem<String> _contextItem(
    String value,
    IconData icon,
    String label, {
    bool destructive = false,
  }) {
    final fg = destructive ? EmberTheme.accentRed : EmberTheme.textPrimary;
    final iconColor = destructive ? EmberTheme.accentRed : EmberTheme.textSecondary;
    return PopupMenuItem<String>(
      value: value,
      height: 28,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: iconColor),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(fontSize: 11, color: fg)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = EmberPanelScope.maybeOf(context)?.hierarchyWidth ?? 240;
    final mode = widget.engine.mode;
    final accentColor = EmberTheme.modeAccent(mode == EngineMode.twoD);
    final rootEntities = widget.engine.activeScene.rootEntities;
    final allEntities = widget.engine.activeScene.allEntities;
    final parentEntities = allEntities.where((e) => e.children.isNotEmpty).toList();
    final hasAnyChildren = parentEntities.isNotEmpty;
    final allCollapsed =
        hasAnyChildren && parentEntities.every((p) => _collapsedEntityIds.contains(p.id));
    final visibleRoots = rootEntities.where(_matchesFilter).toList();
    final badgeLabel = _searchFilter.isEmpty
        ? '${allEntities.length}'
        : '${_countMatches(allEntities)}/${allEntities.length}';

    return Container(
      width: width,
      decoration: const BoxDecoration(
        color: EmberTheme.surfacePanel,
        border: Border(
          right: BorderSide(color: EmberTheme.borderMedium, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Panel Header
          Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: const BoxDecoration(
              color: EmberTheme.surfaceElevated,
              border: Border(
                bottom: BorderSide(color: EmberTheme.borderSubtle, width: 1),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.account_tree_outlined,
                  size: 14,
                  color: EmberTheme.textSecondary,
                ),
                const SizedBox(width: 6),
                Semantics(
                  header: true,
                  child: const Text('Hierarchy', style: EmberTheme.panelTitleStyle),
                ),
                const SizedBox(width: 6),
                EmberPillBadge(
                  label: badgeLabel,
                  color: EmberTheme.textSecondary,
                ),
                const Spacer(),
                if (hasAnyChildren) ...[
                  EmberIconButton(
                    icon: allCollapsed
                        ? Icons.unfold_more_rounded
                        : Icons.unfold_less_rounded,
                    tooltip: allCollapsed ? 'Expand All' : 'Collapse All',
                    size: 22,
                    iconSize: 14,
                    onPressed: () => _toggleExpandAll(allEntities),
                  ),
                  const SizedBox(width: 2),
                ],
                _buildAddEntityButton(accentColor),
              ],
            ),
          ),

          // 2. Search Filter Field
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: 26,
            margin: const EdgeInsets.all(6),
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              color: EmberTheme.surfaceInput,
              borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
              border: Border.all(
                color: _searchFocused
                    ? accentColor.withValues(alpha: 0.7)
                    : EmberTheme.borderSubtle,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  size: 13,
                  color: _searchFocused ? accentColor : EmberTheme.textMuted,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Semantics(
                    label: 'Filter entities',
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      style: const TextStyle(
                        fontSize: 11,
                        color: EmberTheme.textPrimary,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'Filter entities...',
                        hintStyle: TextStyle(fontSize: 11, color: EmberTheme.textMuted),
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: (val) =>
                          setState(() => _searchFilter = val.toLowerCase()),
                    ),
                  ),
                ),
                if (_searchFilter.isNotEmpty)
                  EmberIconButton(
                    icon: Icons.close_rounded,
                    tooltip: 'Clear filter',
                    size: 18,
                    iconSize: 12,
                    color: EmberTheme.textMuted,
                    onPressed: _clearSearch,
                  ),
              ],
            ),
          ),

          // 3. Entity Tree List or Empty State
          Expanded(
            child: rootEntities.isEmpty
                ? _buildEmptySceneState(accentColor)
                : visibleRoots.isEmpty
                    ? _buildNoMatchesState(accentColor)
                    : ListView(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        children: visibleRoots
                            .map((e) => _buildEntityNode(e, 0, accentColor))
                            .toList(),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptySceneState(Color accentColor) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.layers_clear_outlined,
              size: 28,
              color: EmberTheme.textMuted,
            ),
            const SizedBox(height: 8),
            const Text(
              'No entities in scene',
              style: TextStyle(fontSize: 11, color: EmberTheme.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            InkWell(
              onTap: () => _spawnEntity('empty'),
              borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
                  border: Border.all(color: accentColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  'Add Empty Entity',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: accentColor,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoMatchesState(Color accentColor) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.search_off_rounded,
              size: 26,
              color: EmberTheme.textMuted,
            ),
            const SizedBox(height: 8),
            Text(
              'No matches for "$_searchFilter"',
              style: const TextStyle(fontSize: 11, color: EmberTheme.textSecondary),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _clearSearch,
              style: TextButton.styleFrom(
                foregroundColor: accentColor,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Clear filter', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntityNode(EmberEntity entity, int depth, Color accentColor) {
    if (!_matchesFilter(entity)) return const SizedBox.shrink();

    final isSelected = widget.engine.selectedEntity == entity;
    final hasChildren = entity.children.isNotEmpty;
    final isCollapsed = _collapsedEntityIds.contains(entity.id);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HierarchyRow(
          key: ValueKey('hierarchy-row-${entity.id}'),
          entity: entity,
          depth: depth,
          accentColor: accentColor,
          isSelected: isSelected,
          hasChildren: hasChildren,
          isCollapsed: isCollapsed,
          isRenaming: _renamingEntityId == entity.id,
          icon: _getEntityIcon(entity),
          onSelect: () => widget.engine.selectEntity(entity),
          onToggleCollapse: () {
            setState(() {
              if (isCollapsed) {
                _collapsedEntityIds.remove(entity.id);
              } else {
                _collapsedEntityIds.add(entity.id);
              }
            });
          },
          onToggleVisible: () => setState(() => entity.enabled = !entity.enabled),
          onDuplicate: () => _duplicateEntity(entity),
          onDelete: () => _deleteEntity(entity),
          onStartRename: () => _startRename(entity),
          onCommitRename: (val) => _commitRename(entity, val),
          onCancelRename: () => _cancelRename(entity),
          onContextMenu: (pos) => _showContextMenu(context, pos, entity),
        ),
        if (hasChildren && !isCollapsed)
          ...entity.children
              .map((child) => _buildEntityNode(child, depth + 1, accentColor)),
      ],
    );
  }

  IconData _getEntityIcon(EmberEntity entity) {
    if (entity.hasComponent<CameraComponent>()) return Icons.videocam_outlined;
    if (entity.hasComponent<LightComponent>()) return Icons.wb_sunny_outlined;
    if (entity.hasComponent<MeshRenderer3DComponent>()) return Icons.view_in_ar;
    if (entity.hasComponent<FlameSpriteComponent>()) return Icons.image_outlined;
    if (entity.hasComponent<FlameTileMapComponent>()) return Icons.grid_on;
    if (entity.hasComponent<FlameHitbox2DComponent>()) return Icons.shield_outlined;
    return Icons.folder_open;
  }

  Widget _buildAddEntityButton(Color accentColor) {
    return PopupMenuButton<String>(
      tooltip: 'Add Entity',
      color: EmberTheme.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
        side: const BorderSide(color: EmberTheme.borderHighlight),
      ),
      onSelected: _spawnEntity,
      itemBuilder: (context) => [
        _addHeader('GENERAL'),
        _addItem('empty', Icons.add_box_outlined, 'Empty Entity', EmberTheme.textSecondary),
        const PopupMenuDivider(height: 1),
        _addHeader('3D PRIMITIVES & SCENE'),
        _addItem('cube', Icons.view_in_ar, '3D Cube', EmberTheme.accentEmber),
        _addItem('sphere', Icons.circle_outlined, '3D Sphere', EmberTheme.accentEmber),
        _addItem('plane', Icons.crop_landscape_outlined, '3D Plane', EmberTheme.accentEmber),
        _addItem('light', Icons.wb_sunny_outlined, '3D Light', EmberTheme.accentAmber),
        _addItem('camera', Icons.videocam_outlined, 'Camera', EmberTheme.accentBlue),
        const PopupMenuDivider(height: 1),
        _addHeader('2D (FLAME)'),
        _addItem('sprite', Icons.image_outlined, '2D Sprite', EmberTheme.accentFlame),
        _addItem('tilemap', Icons.grid_on_rounded, '2D Tilemap', EmberTheme.accentFlame),
      ],
      child: _HoverAddTrigger(accentColor: accentColor),
    );
  }

  PopupMenuItem<String> _addHeader(String text) {
    return PopupMenuItem<String>(
      enabled: false,
      height: 22,
      child: Text(
        text,
        style: EmberTheme.labelStyle.copyWith(
          fontSize: 9,
          letterSpacing: 0.7,
          color: EmberTheme.textMuted,
        ),
      ),
    );
  }

  PopupMenuItem<String> _addItem(
    String value,
    IconData icon,
    String label,
    Color iconColor,
  ) {
    return PopupMenuItem<String>(
      value: value,
      height: 28,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: iconColor),
          const SizedBox(width: 8),
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: EmberTheme.textPrimary),
          ),
        ],
      ),
    );
  }

  void _spawnEntity(String type) {
    final is2D = widget.engine.mode == EngineMode.twoD;

    switch (type) {
      case 'empty':
        final e = EmberEntity(name: 'Empty Entity');
        if (is2D) {
          e.addComponent(Transform2DComponent());
        } else {
          e.addComponent(Transform3DComponent());
        }
        widget.engine.activeScene.addEntity(e);
        widget.engine.selectEntity(e);
        break;

      case 'cube':
        final e = EmberEntity(name: 'Cube');
        e.addComponent(Transform3DComponent(position: vm.Vector3(0, 1, 0)));
        e.addComponent(
          MeshRenderer3DComponent(primitiveType: MeshPrimitiveType.cube),
        );
        widget.engine.activeScene.addEntity(e);
        widget.engine.selectEntity(e);
        break;

      case 'sphere':
        final e = EmberEntity(name: 'Sphere');
        e.addComponent(Transform3DComponent(position: vm.Vector3(0, 1, 0)));
        e.addComponent(MeshRenderer3DComponent(
          primitiveType: MeshPrimitiveType.sphere,
          material: Material3D(color: const Color(0xFF10B981)),
        ));
        widget.engine.activeScene.addEntity(e);
        widget.engine.selectEntity(e);
        break;

      case 'plane':
        final e = EmberEntity(name: 'Plane');
        e.addComponent(Transform3DComponent(
          position: vm.Vector3(0, 0, 0),
          scale: vm.Vector3(10, 0.1, 10),
        ));
        e.addComponent(MeshRenderer3DComponent(
          primitiveType: MeshPrimitiveType.plane,
          material: Material3D(color: const Color(0xFF334155)),
        ));
        widget.engine.activeScene.addEntity(e);
        widget.engine.selectEntity(e);
        break;

      case 'light':
        final e = EmberEntity(name: 'Point Light');
        e.addComponent(Transform3DComponent(position: vm.Vector3(2, 4, 2)));
        e.addComponent(LightComponent(
          type: LightType.point,
          color: const Color(0xFFF59E0B),
          intensity: 2.0,
        ));
        widget.engine.activeScene.addEntity(e);
        widget.engine.selectEntity(e);
        break;

      case 'camera':
        final e = EmberEntity(name: 'Camera');
        e.addComponent(Transform3DComponent(position: vm.Vector3(0, 3, 6)));
        e.addComponent(CameraComponent());
        widget.engine.activeScene.addEntity(e);
        widget.engine.selectEntity(e);
        break;

      case 'sprite':
        final e = EmberEntity(name: 'Sprite Entity');
        e.addComponent(Transform2DComponent(
          position: vm.Vector2(200, 200),
          size: vm.Vector2(48, 48),
        ));
        e.addComponent(FlameSpriteComponent());
        widget.engine.activeScene.addEntity(e);
        widget.engine.selectEntity(e);
        break;

      case 'tilemap':
        final e = EmberEntity(name: 'Tilemap');
        e.addComponent(Transform2DComponent(size: vm.Vector2(512, 384)));
        e.addComponent(FlameTileMapComponent(columns: 16, rows: 12));
        widget.engine.activeScene.addEntity(e);
        widget.engine.selectEntity(e);
        break;
    }
    setState(() {});
  }
}

class _HoverAddTrigger extends StatefulWidget {
  final Color accentColor;
  const _HoverAddTrigger({required this.accentColor});

  @override
  State<_HoverAddTrigger> createState() => _HoverAddTriggerState();
}

class _HoverAddTriggerState extends State<_HoverAddTrigger> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _hovered
              ? widget.accentColor.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
          border: Border.all(
            color: _hovered
                ? widget.accentColor.withValues(alpha: 0.45)
                : Colors.transparent,
          ),
        ),
        child: Icon(Icons.add_rounded, size: 16, color: widget.accentColor),
      ),
    );
  }
}

class _HierarchyRow extends StatefulWidget {
  final EmberEntity entity;
  final int depth;
  final Color accentColor;
  final bool isSelected;
  final bool hasChildren;
  final bool isCollapsed;
  final bool isRenaming;
  final IconData icon;
  final VoidCallback onSelect;
  final VoidCallback onToggleCollapse;
  final VoidCallback onToggleVisible;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final VoidCallback onStartRename;
  final ValueChanged<String> onCommitRename;
  final VoidCallback onCancelRename;
  final ValueChanged<Offset> onContextMenu;

  const _HierarchyRow({
    super.key,
    required this.entity,
    required this.depth,
    required this.accentColor,
    required this.isSelected,
    required this.hasChildren,
    required this.isCollapsed,
    required this.isRenaming,
    required this.icon,
    required this.onSelect,
    required this.onToggleCollapse,
    required this.onToggleVisible,
    required this.onDuplicate,
    required this.onDelete,
    required this.onStartRename,
    required this.onCommitRename,
    required this.onCancelRename,
    required this.onContextMenu,
  });

  @override
  State<_HierarchyRow> createState() => _HierarchyRowState();
}

class _HierarchyRowState extends State<_HierarchyRow> {
  bool _hovered = false;
  DateTime? _lastTapTime;
  TextEditingController? _renameController;
  FocusNode? _renameFocusNode;
  bool _renameFinished = false;

  @override
  void initState() {
    super.initState();
    if (widget.isRenaming) {
      _beginRenameSession();
    }
  }

  @override
  void didUpdateWidget(covariant _HierarchyRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRenaming && !oldWidget.isRenaming) {
      _beginRenameSession();
    } else if (!widget.isRenaming && oldWidget.isRenaming) {
      _endRenameSession();
    }
  }

  void _beginRenameSession() {
    _endRenameSession();
    _renameFinished = false;
    final name = widget.entity.name;
    final controller = TextEditingController(text: name);
    controller.selection = TextSelection(baseOffset: 0, extentOffset: name.length);
    final focus = FocusNode(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          _cancelRename();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    );
    focus.addListener(() {
      if (!focus.hasFocus && !_renameFinished) {
        _commitRename();
      }
    });
    _renameController = controller;
    _renameFocusNode = focus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _renameFocusNode == focus && !_renameFinished) {
        focus.requestFocus();
        controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: controller.text.length,
        );
      }
    });
  }

  void _endRenameSession() {
    _renameFocusNode?.dispose();
    _renameFocusNode = null;
    _renameController?.dispose();
    _renameController = null;
  }

  void _commitRename() {
    if (_renameFinished) return;
    _renameFinished = true;
    final text = _renameController?.text ?? widget.entity.name;
    widget.onCommitRename(text);
  }

  void _cancelRename() {
    if (_renameFinished) return;
    _renameFinished = true;
    widget.onCancelRename();
  }

  @override
  void dispose() {
    _endRenameSession();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entity = widget.entity;
    final showActions = (_hovered || widget.isSelected) && !widget.isRenaming;
    final showEye = !entity.enabled || showActions;

    final bgColor = widget.isSelected
        ? widget.accentColor.withValues(alpha: 0.16)
        : (_hovered ? EmberTheme.surfaceHover : Colors.transparent);

    return Semantics(
      label: entity.name,
      selected: widget.isSelected,
      expanded: widget.hasChildren ? !widget.isCollapsed : null,
      enabled: entity.enabled,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.isRenaming
              ? null
              : () {
                  final now = DateTime.now();
                  final last = _lastTapTime;
                  widget.onSelect();
                  if (last != null &&
                      now.difference(last) <= const Duration(milliseconds: 350)) {
                    _lastTapTime = null;
                    widget.onStartRename();
                  } else {
                    _lastTapTime = now;
                  }
                },
          onSecondaryTapUp: (details) => widget.onContextMenu(details.globalPosition),
          child: Container(
            height: 26,
            padding: const EdgeInsets.only(right: 4),
            decoration: BoxDecoration(
              color: bgColor,
              border: widget.isSelected
                  ? Border(left: BorderSide(color: widget.accentColor, width: 2))
                  : const Border(left: BorderSide(color: Colors.transparent, width: 2)),
            ),
            child: Row(
              children: [
                const SizedBox(width: 6),

                // 1px vertical indent guides for nested children
                for (int i = 0; i < widget.depth; i++)
                  SizedBox(
                    width: 14,
                    height: 26,
                    child: Align(
                      alignment: Alignment.center,
                      child: Container(
                        width: 1,
                        height: 26,
                        color: EmberTheme.borderSubtle,
                      ),
                    ),
                  ),

                // Expand / Collapse toggle for parents
                if (widget.hasChildren)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: widget.onToggleCollapse,
                    child: SizedBox(
                      width: 16,
                      height: 26,
                      child: Icon(
                        widget.isCollapsed
                            ? Icons.arrow_right_rounded
                            : Icons.arrow_drop_down_rounded,
                        size: 16,
                        color: _hovered
                            ? EmberTheme.textPrimary
                            : EmberTheme.textMuted,
                      ),
                    ),
                  )
                else
                  const SizedBox(width: 16),

                // Entity Icon
                Icon(
                  widget.icon,
                  size: 13,
                  color: widget.isSelected
                      ? widget.accentColor
                      : (entity.enabled
                          ? EmberTheme.textSecondary
                          : EmberTheme.textMuted),
                ),
                const SizedBox(width: 6),

                // Entity Name or Inline Rename Field
                Expanded(
                  child: widget.isRenaming && _renameController != null
                      ? Container(
                          height: 20,
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: EmberTheme.surfaceInput,
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(color: widget.accentColor),
                          ),
                          alignment: Alignment.centerLeft,
                          child: TextField(
                            controller: _renameController,
                            focusNode: _renameFocusNode,
                            style: const TextStyle(
                              fontSize: 11,
                              color: EmberTheme.textPrimary,
                            ),
                            decoration: const InputDecoration(
                              isDense: true,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                            ),
                            onSubmitted: (_) => _commitRename(),
                          ),
                        )
                      : Text(
                          entity.name,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: widget.isSelected
                                ? FontWeight.w600
                                : FontWeight.normal,
                            color: entity.enabled
                                ? EmberTheme.textPrimary
                                : EmberTheme.textMuted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                ),

                // Inline Visibility Toggle (always visible when disabled)
                if (showEye)
                  _RowActionIcon(
                    icon: entity.enabled
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    tooltip: entity.enabled ? 'Hide entity' : 'Show entity',
                    color: entity.enabled
                        ? EmberTheme.textMuted
                        : EmberTheme.accentRed,
                    hoverColor: entity.enabled
                        ? EmberTheme.textPrimary
                        : EmberTheme.accentRed,
                    onTap: widget.onToggleVisible,
                  ),

                // Duplicate & Delete revealed on hover or selection
                if (showActions) ...[
                  _RowActionIcon(
                    icon: Icons.copy_outlined,
                    tooltip: 'Duplicate entity',
                    color: EmberTheme.textMuted,
                    hoverColor: EmberTheme.textPrimary,
                    onTap: widget.onDuplicate,
                  ),
                  _RowActionIcon(
                    icon: Icons.delete_outline_rounded,
                    tooltip: 'Delete entity',
                    color: EmberTheme.textMuted,
                    hoverColor: EmberTheme.accentRed,
                    onTap: widget.onDelete,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RowActionIcon extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final Color hoverColor;
  final VoidCallback onTap;

  const _RowActionIcon({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.hoverColor,
    required this.onTap,
  });

  @override
  State<_RowActionIcon> createState() => _RowActionIconState();
}

class _RowActionIconState extends State<_RowActionIcon> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: BorderRadius.circular(3),
            child: Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _hovered
                    ? widget.hoverColor.withValues(alpha: 0.14)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(3),
              ),
              child: Icon(
                widget.icon,
                size: 12.5,
                color: _hovered ? widget.hoverColor : widget.color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
