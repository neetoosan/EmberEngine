import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart' as vm;
import '../../core/assets.dart';
import '../../core/engine_loop.dart';
import '../../core/entity.dart';
import '../../core/event_bus.dart';
import '../../core/transform2d.dart';
import '../../core/transform3d.dart';
import '../../subsystems/three_d/components3d.dart';
import '../../subsystems/three_d/material.dart';
import '../../subsystems/two_d/flame_components.dart';
import '../../subsystems/two_d/tilemap_editor.dart';
import '../hub/project_assets.dart';
import '../hub/project_manifest.dart';
import '../logic/logic_panel.dart';
import '../theme/ember_theme.dart';
import '../ui_primitives/compact_controls.dart';

enum _AssetTypeFilter { all, images, audio }

/// Bottom Drawer containing Console Logger, Asset Browser, Tilemap Palette, and Logic Editor.
///
/// Can be expanded (~220-280px) or collapsed into a 30px status footer bar (toggle with ~).
class BottomDrawer extends StatefulWidget {
  final EmberEngine engine;
  final EmberProject? project;
  final bool isExpanded;
  final VoidCallback onToggleExpand;

  const BottomDrawer({
    super.key,
    required this.engine,
    this.project,
    required this.isExpanded,
    required this.onToggleExpand,
  });

  /// Tallest the drawer may be while the Logic tab is open, out of the
  /// [available] height it shares with the game view: at most 70%, and the
  /// game view keeps at least 30% and 180 px.
  static double logicMaxHeight(double available) {
    final keep = (0.3 * available) < 180 ? 180.0 : 0.3 * available;
    final cap = 0.7 * available;
    final h = available - keep < cap ? available - keep : cap;
    return h < 0 ? 0 : h;
  }

  /// The top bar above the game view and drawer.
  static const double topBarHeight = 40;

  static const int consoleTab = 0;
  static const int assetsTab = 1;
  static const int tilemapTab = 2;
  static const int logicTab = 3;

  @override
  State<BottomDrawer> createState() => _BottomDrawerState();
}

class _BottomDrawerState extends State<BottomDrawer>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  LogSeverity? _severityFilter;
  String _searchFilter = '';
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _cmdController = TextEditingController();
  final TextEditingController _assetSearchController = TextEditingController();
  String _assetSearch = '';
  _AssetTypeFilter _assetType = _AssetTypeFilter.all;
  bool _copiedFlash = false;

  /// Drawer height; drag its top edge to resize, double-click to maximise.
  double _height = 250;
  static const double _minHeight = 120;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this)..addListener(_onTab);
    LogicTabRequest.instance.addListener(_showLogic);
  }

  void _onTab() {
    if (mounted) setState(() {});
  }

  void _showLogic() {
    if (!mounted) return;
    _tabController.animateTo(BottomDrawer.logicTab);
    setState(() {
      if (_height < 320) _height = 320;
    });
  }

  void _expandToTab(int tabIndex) {
    _tabController.animateTo(tabIndex);
    if (!widget.isExpanded) {
      widget.onToggleExpand();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    LogicTabRequest.instance.removeListener(_showLogic);
    _tabController.dispose();
    _searchController.dispose();
    _cmdController.dispose();
    _assetSearchController.dispose();
    super.dispose();
  }

  void _runCommand(String cmd) {
    final trimmed = cmd.trim().toLowerCase();
    _cmdController.clear();
    if (trimmed.isEmpty) return;

    widget.engine.log('> $trimmed', severity: LogSeverity.info, source: 'CLI');

    if (trimmed == 'clear') {
      widget.engine.clearLogs();
    } else if (trimmed == 'play') {
      widget.engine.play();
    } else if (trimmed == 'pause') {
      widget.engine.pause();
    } else if (trimmed == 'stop') {
      widget.engine.stop();
    } else if (trimmed == 'mode 2d') {
      widget.engine.setMode(EngineMode.twoD);
    } else if (trimmed == 'mode 3d') {
      widget.engine.setMode(EngineMode.threeD);
    } else if (trimmed.startsWith('spawn cube')) {
      final e = EmberEntity(name: 'Console Cube');
      e.addComponent(Transform3DComponent(position: vm.Vector3(0, 2, 0)));
      e.addComponent(
          MeshRenderer3DComponent(primitiveType: MeshPrimitiveType.cube));
      widget.engine.activeScene.addEntity(e);
      widget.engine.selectEntity(e);
      widget.engine.log('Spawned Cube at (0, 2, 0)', source: 'CLI');
    } else if (trimmed.startsWith('spawn sphere')) {
      final e = EmberEntity(name: 'Console Sphere');
      e.addComponent(Transform3DComponent(position: vm.Vector3(0, 2, 0)));
      e.addComponent(MeshRenderer3DComponent(
        primitiveType: MeshPrimitiveType.sphere,
        material: Material3D(color: const Color(0xFF10B981)),
      ));
      widget.engine.activeScene.addEntity(e);
      widget.engine.selectEntity(e);
      widget.engine.log('Spawned Sphere at (0, 2, 0)', source: 'CLI');
    } else if (trimmed == 'help') {
      widget.engine.log(
        'Commands: play, pause, stop, mode 2d, mode 3d, spawn cube, spawn sphere, clear, help',
        source: 'CLI',
      );
    } else {
      widget.engine.log(
        'Unknown command: "$trimmed". Type "help" for list.',
        severity: LogSeverity.warning,
        source: 'CLI',
      );
    }
  }

  Future<void> _copyAllLogs(List<EngineLog> logs) async {
    final text = logs
        .map((l) =>
            '${l.formattedTime} [${l.severity.name.toUpperCase()}]${l.source != null ? ' [${l.source}]' : ''}: ${l.message}')
        .join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copiedFlash = true);
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copiedFlash = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isExpanded) {
      return _buildCollapsedFooter();
    }

    final screen = MediaQuery.sizeOf(context).height;
    final maxHeight = _tabController.index == BottomDrawer.logicTab
        ? BottomDrawer.logicMaxHeight(screen - BottomDrawer.topBarHeight)
        : screen * 0.75;
    final accent = EmberTheme.modeAccent(widget.engine.mode == EngineMode.twoD);
    final errorCount =
        widget.engine.logs.where((l) => l.severity == LogSeverity.error).length;
    final warnCount = widget.engine.logs
        .where((l) => l.severity == LogSeverity.warning)
        .length;

    return Container(
      height:
          _height.clamp(_minHeight, maxHeight < _minHeight ? _minHeight : maxHeight),
      decoration: const BoxDecoration(
        color: EmberTheme.surfacePanel,
        border: Border(
          top: BorderSide(color: EmberTheme.borderMedium, width: 1),
        ),
      ),
      child: Column(
        children: [
          // Drag to resize with hover accent highlight
          EmberResizeHandle(
            key: const ValueKey('drawer-resize-handle'),
            axis: Axis.horizontal,
            hitSize: 5,
            accentColor: accent,
            semanticLabel: 'Resize bottom drawer',
            onDelta: (dy) => setState(() => _height =
                (_height - dy).clamp(_minHeight, maxHeight < _minHeight ? _minHeight : maxHeight)),
            onReset: () => setState(
                () => _height = _height < maxHeight - 1 ? maxHeight : 250),
          ),

          // Drawer Header Tab Bar
          Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: const BoxDecoration(
              color: EmberTheme.surfaceElevated,
              border: Border(
                bottom: BorderSide(color: EmberTheme.borderSubtle, width: 1),
              ),
            ),
            child: Row(
              children: [
                Flexible(
                  child: TabBar(
                    controller: _tabController,
                    isScrollable: true,
                    labelColor: EmberTheme.textPrimary,
                    unselectedLabelColor: EmberTheme.textMuted,
                    labelStyle: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.15,
                    ),
                    unselectedLabelStyle: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                    indicatorColor: accent,
                    indicatorWeight: 2,
                    indicatorSize: TabBarIndicatorSize.tab,
                    dividerColor: Colors.transparent,
                    overlayColor: WidgetStateProperty.all(
                      EmberTheme.surfaceHover.withValues(alpha: 0.5),
                    ),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 10),
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      Tab(
                        height: 30,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.terminal, size: 13),
                            const SizedBox(width: 5),
                            const Text('Console'),
                            if (errorCount > 0) ...[
                              const SizedBox(width: 5),
                              Semantics(
                                label: '$errorCount errors',
                                child: ExcludeSemantics(
                                  child: EmberPillBadge(
                                    label: '$errorCount',
                                    color: EmberTheme.accentRed,
                                  ),
                                ),
                              ),
                            ] else if (warnCount > 0) ...[
                              const SizedBox(width: 5),
                              Semantics(
                                label: '$warnCount warnings',
                                child: ExcludeSemantics(
                                  child: EmberPillBadge(
                                    label: '$warnCount',
                                    color: EmberTheme.accentAmber,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const Tab(
                        height: 30,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.folder_outlined, size: 13),
                            SizedBox(width: 5),
                            Text('Asset Browser'),
                          ],
                        ),
                      ),
                      const Tab(
                        height: 30,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.grid_view_rounded, size: 13),
                            SizedBox(width: 5),
                            Text('Tilemap Palette'),
                          ],
                        ),
                      ),
                      const Tab(
                        height: 30,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.account_tree_outlined, size: 13),
                            SizedBox(width: 5),
                            Text('Logic'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                EmberIconButton(
                  icon: Icons.keyboard_arrow_down_rounded,
                  tooltip: 'Collapse Drawer (~)',
                  onPressed: widget.onToggleExpand,
                  size: 24,
                  iconSize: 16,
                ),
              ],
            ),
          ),

          // Tab Content Views
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildConsoleTab(),
                _buildAssetBrowserTab(),
                TilemapPaletteWidget(engine: widget.engine),
                LogicPanel(engine: widget.engine, project: widget.project),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCollapsedFooter() {
    final logs = widget.engine.logs;
    final latestLog = logs.isNotEmpty ? logs.last : null;
    final errorCount =
        logs.where((l) => l.severity == LogSeverity.error).length;
    final warnCount =
        logs.where((l) => l.severity == LogSeverity.warning).length;

    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: EmberTheme.surfaceElevated,
        border: Border(
          top: BorderSide(color: EmberTheme.borderMedium, width: 1),
        ),
      ),
      child: Row(
        children: [
          // Expand Button (MUST keep exact 'Console & Assets' text)
          _HoverChip(
            onTap: widget.onToggleExpand,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.terminal, size: 13, color: EmberTheme.textSecondary),
                SizedBox(width: 5),
                Text(
                  'Console & Assets',
                  style: TextStyle(
                    color: EmberTheme.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(width: 3),
                Icon(
                  Icons.keyboard_arrow_up_rounded,
                  size: 14,
                  color: EmberTheme.textMuted,
                ),
              ],
            ),
          ),

          const SizedBox(width: 6),
          Container(width: 1, height: 14, color: EmberTheme.borderSubtle),
          const SizedBox(width: 6),

          // Quick-jump tab pills
          _QuickJumpPill(
            label: 'Console',
            icon: Icons.terminal,
            onTap: () => _expandToTab(BottomDrawer.consoleTab),
          ),
          const SizedBox(width: 4),
          _QuickJumpPill(
            label: 'Assets',
            icon: Icons.folder_outlined,
            onTap: () => _expandToTab(BottomDrawer.assetsTab),
          ),
          const SizedBox(width: 4),
          _QuickJumpPill(
            label: 'Tilemap',
            icon: Icons.grid_view_rounded,
            onTap: () => _expandToTab(BottomDrawer.tilemapTab),
          ),
          const SizedBox(width: 4),
          _QuickJumpPill(
            label: 'Logic',
            icon: Icons.account_tree_outlined,
            onTap: () => _expandToTab(BottomDrawer.logicTab),
          ),

          if (errorCount > 0) ...[
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () {
                _severityFilter = LogSeverity.error;
                _expandToTab(BottomDrawer.consoleTab);
              },
              child: EmberPillBadge(
                icon: Icons.error_outline,
                label: '$errorCount',
                color: EmberTheme.accentRed,
              ),
            ),
          ],
          if (warnCount > 0) ...[
            const SizedBox(width: 4),
            GestureDetector(
              onTap: () {
                _severityFilter = LogSeverity.warning;
                _expandToTab(BottomDrawer.consoleTab);
              },
              child: EmberPillBadge(
                icon: Icons.warning_amber_outlined,
                label: '$warnCount',
                color: EmberTheme.accentAmber,
              ),
            ),
          ],

          const SizedBox(width: 12),
          Container(width: 1, height: 14, color: EmberTheme.borderSubtle),
          const SizedBox(width: 10),

          // Latest log entry snippet
          if (latestLog != null)
            Expanded(
              child: InkWell(
                onTap: () => _expandToTab(BottomDrawer.consoleTab),
                borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Icon(
                        latestLog.severity == LogSeverity.error
                            ? Icons.error_outline
                            : latestLog.severity == LogSeverity.warning
                                ? Icons.warning_amber_outlined
                                : Icons.info_outline,
                        size: 12,
                        color: latestLog.severity == LogSeverity.error
                            ? EmberTheme.accentRed
                            : latestLog.severity == LogSeverity.warning
                                ? EmberTheme.accentAmber
                                : EmberTheme.accentBlue,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${latestLog.formattedTime} [${latestLog.source ?? "Core"}]: ${latestLog.message}',
                          style: EmberTheme.monoSmallStyle.copyWith(
                            color: latestLog.severity == LogSeverity.error
                                ? EmberTheme.accentRed.withValues(alpha: 0.9)
                                : latestLog.severity == LogSeverity.warning
                                    ? EmberTheme.accentAmber
                                        .withValues(alpha: 0.9)
                                    : EmberTheme.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: Text(
                'Ready',
                style: EmberTheme.mutedStyle,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildConsoleTab() {
    final allLogs = widget.engine.logs;
    final infoCount =
        allLogs.where((l) => l.severity == LogSeverity.info).length;
    final warnCount =
        allLogs.where((l) => l.severity == LogSeverity.warning).length;
    final errorCount =
        allLogs.where((l) => l.severity == LogSeverity.error).length;

    final logs = allLogs.where((l) {
      if (_severityFilter != null && l.severity != _severityFilter) {
        return false;
      }
      if (_searchFilter.isNotEmpty) {
        final q = _searchFilter;
        final matchesMsg = l.message.toLowerCase().contains(q);
        final matchesSrc = (l.source ?? '').toLowerCase().contains(q);
        if (!matchesMsg && !matchesSrc) return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        // Console Toolbar
        Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: const BoxDecoration(
            color: EmberTheme.surfacePanel,
            border: Border(
              bottom: BorderSide(color: EmberTheme.borderSubtle, width: 1),
            ),
          ),
          child: Row(
            children: [
              _buildFilterBtn('All', null, allLogs.length, EmberTheme.accentEmber),
              const SizedBox(width: 4),
              _buildFilterBtn(
                'Info',
                LogSeverity.info,
                infoCount,
                EmberTheme.accentBlue,
              ),
              const SizedBox(width: 4),
              _buildFilterBtn(
                'Warn',
                LogSeverity.warning,
                warnCount,
                EmberTheme.accentAmber,
              ),
              const SizedBox(width: 4),
              _buildFilterBtn(
                'Error',
                LogSeverity.error,
                errorCount,
                EmberTheme.accentRed,
              ),
              const SizedBox(width: 10),
              // Recessed Search Input
              Expanded(
                child: _RecessedSearchField(
                  controller: _searchController,
                  hintText: 'Filter logs...',
                  onChanged: (val) =>
                      setState(() => _searchFilter = val.toLowerCase()),
                  onClear: () {
                    _searchController.clear();
                    setState(() => _searchFilter = '');
                  },
                ),
              ),
              const SizedBox(width: 6),
              // Copy All Logs button
              EmberIconButton(
                icon: _copiedFlash
                    ? Icons.check_rounded
                    : Icons.copy_rounded,
                tooltip: _copiedFlash ? 'Copied!' : 'Copy All Logs',
                color: _copiedFlash ? EmberTheme.accentGreen : null,
                onPressed: logs.isEmpty ? null : () => _copyAllLogs(logs),
                size: 24,
                iconSize: 13,
              ),
              const SizedBox(width: 2),
              // Clear logs button
              EmberIconButton(
                icon: Icons.delete_sweep_outlined,
                tooltip: 'Clear Console',
                onPressed: allLogs.isEmpty ? null : () => widget.engine.clearLogs(),
                size: 24,
                iconSize: 14,
              ),
            ],
          ),
        ),

        // Logs Output Area
        Expanded(
          child: logs.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.terminal,
                        size: 22,
                        color: EmberTheme.textMuted,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        allLogs.isEmpty
                            ? 'No console output yet.'
                            : 'No logs match the current filter.',
                        style: const TextStyle(
                          fontSize: 11,
                          color: EmberTheme.textMuted,
                        ),
                      ),
                      if (allLogs.isNotEmpty &&
                          (_severityFilter != null ||
                              _searchFilter.isNotEmpty)) ...[
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: () {
                            _searchController.clear();
                            setState(() {
                              _severityFilter = null;
                              _searchFilter = '';
                            });
                          },
                          child: const Text(
                            'Clear filter',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ],
                  ),
                )
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: logs.length,
                  itemBuilder: (context, index) {
                    final log = logs[logs.length - 1 - index];
                    return _LogRow(log: log);
                  },
                ),
        ),

        // Recessed CLI Command Runner Input
        Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: const BoxDecoration(
            color: EmberTheme.surfaceInput,
            border: Border(
              top: BorderSide(color: EmberTheme.borderSubtle, width: 1),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.chevron_right_rounded,
                size: 15,
                color: EmberTheme.accentEmber,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Semantics(
                  label: 'Engine CLI command',
                  child: TextField(
                    controller: _cmdController,
                    style: EmberTheme.codeStyle.copyWith(fontSize: 11),
                    decoration: const InputDecoration(
                      hintText:
                          'Enter engine CLI command (e.g. spawn cube, mode 2d, play, help)...',
                      hintStyle:
                          TextStyle(fontSize: 10, color: EmberTheme.textMuted),
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                    onSubmitted: _runCommand,
                  ),
                ),
              ),
              Text(
                'Enter',
                style: EmberTheme.monoSmallStyle.copyWith(
                  fontSize: 9,
                  color: EmberTheme.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFilterBtn(
    String label,
    LogSeverity? severity,
    int count,
    Color accent,
  ) {
    final isSelected = _severityFilter == severity;
    return _SeverityFilterPill(
      label: label,
      count: count,
      isSelected: isSelected,
      accent: accent,
      onTap: () => setState(() => _severityFilter = severity),
    );
  }

  Future<void> _importAssets() async {
    if (EmberAssets.instance.root == null) {
      widget.engine.log(
        'Save the project first so imported files have a folder to go in.',
        severity: LogSeverity.warning,
        source: 'Assets',
      );
      return;
    }
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Import images or sounds',
      type: FileType.custom,
      allowedExtensions: [
        ...ProjectAssets.imageExtensions,
        ...ProjectAssets.audioExtensions,
      ],
    );
    for (final f in files) {
      final path = f.path;
      if (path == null) continue;
      final rel = await ProjectAssets.importFile(path);
      if (rel != null) widget.engine.log('Imported $rel', source: 'Assets');
    }
    if (mounted) setState(() {});
  }

  Widget _buildAssetBrowserTab() => ListenableBuilder(
        // Thumbnails decode asynchronously; repaint when one arrives.
        listenable: EmberAssets.instance,
        builder: (context, _) => _buildAssetBrowserContents(),
      );

  Widget _buildAssetBrowserContents() {
    final hasFolder = EmberAssets.instance.root != null;
    final allAssets = ProjectAssets.list();
    final filtered = allAssets.where((path) {
      if (_assetType == _AssetTypeFilter.images && !ProjectAssets.isImage(path)) {
        return false;
      }
      if (_assetType == _AssetTypeFilter.audio && !ProjectAssets.isAudio(path)) {
        return false;
      }
      if (_assetSearch.isNotEmpty &&
          !path.toLowerCase().contains(_assetSearch)) {
        return false;
      }
      return true;
    }).toList();

    final imageCount = allAssets.where(ProjectAssets.isImage).length;
    final audioCount = allAssets.where(ProjectAssets.isAudio).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Asset Toolbar
        Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: const BoxDecoration(
            color: EmberTheme.surfacePanel,
            border: Border(
              bottom: BorderSide(color: EmberTheme.borderSubtle, width: 1),
            ),
          ),
          child: Row(
            children: [
              _SeverityFilterPill(
                label: 'All',
                count: allAssets.length,
                isSelected: _assetType == _AssetTypeFilter.all,
                accent: EmberTheme.accentEmber,
                onTap: () => setState(() => _assetType = _AssetTypeFilter.all),
              ),
              const SizedBox(width: 4),
              _SeverityFilterPill(
                label: 'Images',
                count: imageCount,
                isSelected: _assetType == _AssetTypeFilter.images,
                accent: EmberTheme.accentFlame,
                onTap: () =>
                    setState(() => _assetType = _AssetTypeFilter.images),
              ),
              const SizedBox(width: 4),
              _SeverityFilterPill(
                label: 'Audio',
                count: audioCount,
                isSelected: _assetType == _AssetTypeFilter.audio,
                accent: EmberTheme.accentAmber,
                onTap: () =>
                    setState(() => _assetType = _AssetTypeFilter.audio),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _RecessedSearchField(
                  controller: _assetSearchController,
                  hintText: 'Search assets...',
                  onChanged: (val) =>
                      setState(() => _assetSearch = val.toLowerCase()),
                  onClear: () {
                    _assetSearchController.clear();
                    setState(() => _assetSearch = '');
                  },
                ),
              ),
              const SizedBox(width: 8),
              if (hasFolder)
                Text(
                  'Double-click image to place',
                  style: EmberTheme.mutedStyle,
                ),
              const SizedBox(width: 6),
              Tooltip(
                message: hasFolder
                    ? 'Import images or sounds'
                    : 'Save project (Ctrl+S) before importing',
                child: TextButton.icon(
                  onPressed: hasFolder ? _importAssets : null,
                  icon: const Icon(Icons.file_upload_outlined, size: 13),
                  label: const Text('Import…', style: TextStyle(fontSize: 11)),
                  style: TextButton.styleFrom(
                    foregroundColor: EmberTheme.textPrimary,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    minimumSize: const Size(0, 24),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              EmberIconButton(
                icon: Icons.refresh_rounded,
                tooltip: 'Refresh',
                onPressed: () => setState(() {}),
                size: 24,
                iconSize: 14,
              ),
            ],
          ),
        ),

        // Asset Grid
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: filtered.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          hasFolder
                              ? Icons.perm_media_outlined
                              : Icons.folder_off_outlined,
                          size: 24,
                          color: EmberTheme.textMuted,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          !hasFolder
                              ? 'Save the project (Ctrl+S) to create its assets folder.'
                              : allAssets.isEmpty
                                  ? 'Import PNG images or WAV/MP3/OGG sounds to use them in your game.'
                                  : 'No assets match the current filter.',
                          style: const TextStyle(
                            fontSize: 11,
                            color: EmberTheme.textMuted,
                          ),
                        ),
                        if (hasFolder && allAssets.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          TextButton(
                            onPressed: () {
                              _assetSearchController.clear();
                              setState(() {
                                _assetSearch = '';
                                _assetType = _AssetTypeFilter.all;
                              });
                            },
                            child: const Text(
                              'Clear filter',
                              style: TextStyle(fontSize: 11),
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 112,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 0.96,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final path = filtered[index];
                      return _AssetTile(
                        path: path,
                        onDoubleTap: ProjectAssets.isImage(path)
                            ? () => _placeSprite(path)
                            : null,
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  /// Adds a sprite entity showing [path], sized to the image.
  void _placeSprite(String path) {
    final image = EmberAssets.instance.image(path);
    final name = path.split('/').last.split('.').first;
    final ent = EmberEntity(name: name);
    ent.addComponent(Transform2DComponent(
      size: image != null
          ? vm.Vector2(image.width.toDouble(), image.height.toDouble())
          : vm.Vector2(48, 48),
      anchor: EmberAnchor.center,
    ));
    ent.addComponent(FlameSpriteComponent(assetPath: path));
    widget.engine.activeScene.addEntity(ent);
    widget.engine.selectEntity(ent);
    widget.engine.log('Placed sprite $path', source: 'Assets');
  }
}

class _HoverChip extends StatefulWidget {
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;
  final Widget child;

  const _HoverChip({
    required this.onTap,
    required this.padding,
    required this.child,
  });

  @override
  State<_HoverChip> createState() => _HoverChipState();
}

class _HoverChipState extends State<_HoverChip> {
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
          padding: widget.padding,
          decoration: BoxDecoration(
            color: _hovered ? EmberTheme.surfaceHover : Colors.transparent,
            borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _QuickJumpPill extends StatefulWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _QuickJumpPill({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  State<_QuickJumpPill> createState() => _QuickJumpPillState();
}

class _QuickJumpPillState extends State<_QuickJumpPill> {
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
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: _hovered ? EmberTheme.surfaceHover : EmberTheme.surfaceInput,
            borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
            border: Border.all(
              color: _hovered
                  ? EmberTheme.borderHighlight
                  : EmberTheme.borderSubtle,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                widget.icon,
                size: 11,
                color:
                    _hovered ? EmberTheme.textPrimary : EmberTheme.textMuted,
              ),
              const SizedBox(width: 4),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: _hovered
                      ? EmberTheme.textPrimary
                      : EmberTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeverityFilterPill extends StatefulWidget {
  final String label;
  final int count;
  final bool isSelected;
  final Color accent;
  final VoidCallback onTap;

  const _SeverityFilterPill({
    required this.label,
    required this.count,
    required this.isSelected,
    required this.accent,
    required this.onTap,
  });

  @override
  State<_SeverityFilterPill> createState() => _SeverityFilterPillState();
}

class _SeverityFilterPillState extends State<_SeverityFilterPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.isSelected
        ? widget.accent.withValues(alpha: 0.16)
        : (_hovered ? EmberTheme.surfaceHover : Colors.transparent);
    final border = widget.isSelected
        ? widget.accent.withValues(alpha: 0.5)
        : (_hovered ? EmberTheme.borderHighlight : EmberTheme.borderSubtle);
    final fg = widget.isSelected
        ? EmberTheme.textPrimary
        : (_hovered ? EmberTheme.textPrimary : EmberTheme.textSecondary);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
            border: Border.all(color: border, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight:
                      widget.isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: fg,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '${widget.count}',
                style: EmberTheme.monoSmallStyle.copyWith(
                  fontSize: 9.5,
                  color: widget.isSelected
                      ? widget.accent
                      : EmberTheme.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecessedSearchField extends StatefulWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const _RecessedSearchField({
    required this.controller,
    required this.hintText,
    required this.onChanged,
    required this.onClear,
  });

  @override
  State<_RecessedSearchField> createState() => _RecessedSearchFieldState();
}

class _RecessedSearchFieldState extends State<_RecessedSearchField> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (mounted) setState(() => _focused = _focusNode.hasFocus);
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final borderColor = _focused
        ? EmberTheme.accentEmber
        : (_hovered ? EmberTheme.borderHighlight : EmberTheme.borderSubtle);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        height: 22,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: EmberTheme.surfaceInput,
          borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.search_rounded,
              size: 12,
              color: EmberTheme.textMuted,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: TextField(
                controller: widget.controller,
                focusNode: _focusNode,
                style:
                    const TextStyle(fontSize: 10.5, color: EmberTheme.textPrimary),
                decoration: InputDecoration(
                  hintText: widget.hintText,
                  hintStyle: const TextStyle(
                    fontSize: 10.5,
                    color: EmberTheme.textMuted,
                  ),
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: widget.onChanged,
              ),
            ),
            if (widget.controller.text.isNotEmpty)
              Tooltip(
                message: 'Clear search',
                excludeFromSemantics: true,
                child: Semantics(
                  button: true,
                  label: 'Clear search',
                  child: InkWell(
                    onTap: widget.onClear,
                    borderRadius: BorderRadius.circular(3),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(
                        Icons.close_rounded,
                        size: 12,
                        color: EmberTheme.textMuted,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LogRow extends StatefulWidget {
  final EngineLog log;

  const _LogRow({required this.log});

  @override
  State<_LogRow> createState() => _LogRowState();
}

class _LogRowState extends State<_LogRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final log = widget.log;
    Color textColor = EmberTheme.textPrimary;
    Color iconColor = EmberTheme.accentBlue;
    IconData icon = Icons.info_outline;

    if (log.severity == LogSeverity.error) {
      textColor = const Color(0xFFFCA5A5);
      iconColor = EmberTheme.accentRed;
      icon = Icons.error_outline;
    } else if (log.severity == LogSeverity.warning) {
      textColor = const Color(0xFFFCD34D);
      iconColor = EmberTheme.accentAmber;
      icon = Icons.warning_amber_outlined;
    }

    final baseBg = log.severity == LogSeverity.error
        ? EmberTheme.accentRed.withValues(alpha: 0.06)
        : log.severity == LogSeverity.warning
            ? EmberTheme.accentAmber.withValues(alpha: 0.04)
            : Colors.transparent;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        color: _hovered
            ? EmberTheme.surfaceHover.withValues(alpha: 0.55)
            : baseBg,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              log.formattedTime,
              style: EmberTheme.monoSmallStyle
                  .copyWith(color: EmberTheme.textMuted, fontSize: 10),
            ),
            const SizedBox(width: 7),
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                icon,
                size: 12,
                color: iconColor,
                semanticLabel: log.severity.name.toUpperCase(),
              ),
            ),
            const SizedBox(width: 7),
            if (log.source != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
                decoration: BoxDecoration(
                  color: EmberTheme.surfaceCard,
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: EmberTheme.borderSubtle),
                ),
                child: Text(
                  log.source!,
                  style: EmberTheme.monoSmallStyle.copyWith(
                    color: EmberTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 9.5,
                  ),
                ),
              ),
              const SizedBox(width: 7),
            ],
            Expanded(
              child: Text(
                log.message,
                style: EmberTheme.codeStyle
                    .copyWith(color: textColor, fontSize: 10.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AssetTile extends StatefulWidget {
  final String path;
  final VoidCallback? onDoubleTap;

  const _AssetTile({
    required this.path,
    this.onDoubleTap,
  });

  @override
  State<_AssetTile> createState() => _AssetTileState();
}

class _AssetTileState extends State<_AssetTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final path = widget.path;
    final isImage = ProjectAssets.isImage(path);
    final isAudio = ProjectAssets.isAudio(path);
    final image = isImage ? EmberAssets.instance.image(path) : null;
    final fileName = path.split('/').last;
    final ext =
        fileName.contains('.') ? fileName.split('.').last.toUpperCase() : '';

    final Widget previewArea;
    if (isImage && image != null) {
      previewArea = ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: CustomPaint(
          painter: const _CheckerboardPainter(),
          child: SizedBox.expand(
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: RawImage(
                image: image,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.none,
              ),
            ),
          ),
        ),
      );
    } else if (isImage) {
      previewArea = ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: const CustomPaint(
          painter: _CheckerboardPainter(),
          child: Center(
            child: Icon(
              Icons.image_outlined,
              size: 24,
              color: EmberTheme.accentFlame,
            ),
          ),
        ),
      );
    } else {
      previewArea = Container(
        decoration: BoxDecoration(
          color: EmberTheme.surfaceInput,
          borderRadius: BorderRadius.circular(3),
        ),
        alignment: Alignment.center,
        child: Icon(
          isAudio ? Icons.audiotrack_rounded : Icons.insert_drive_file_outlined,
          size: 24,
          color: isAudio ? EmberTheme.accentAmber : EmberTheme.textSecondary,
        ),
      );
    }

    final hoverBorder =
        isImage ? EmberTheme.accentFlame : EmberTheme.borderHighlight;

    return Tooltip(
      message: isImage ? '$path\nDouble-click to place in scene' : path,
      child: MouseRegion(
        cursor: widget.onDoubleTap != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onDoubleTap: widget.onDoubleTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: _hovered ? EmberTheme.surfaceHover : EmberTheme.surfaceCard,
              borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
              border: Border.all(
                color: _hovered ? hoverBorder : EmberTheme.borderSubtle,
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: previewArea),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        fileName,
                        style: const TextStyle(
                          fontSize: 10,
                          color: EmberTheme.textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (ext.isNotEmpty) ...[
                      const SizedBox(width: 3),
                      Text(
                        ext,
                        style: EmberTheme.monoSmallStyle.copyWith(
                          fontSize: 8.5,
                          color: EmberTheme.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dark checkerboard backdrop so light and dark transparent sprites are clearly legible.
class _CheckerboardPainter extends CustomPainter {
  const _CheckerboardPainter();

  static const double _cellSize = 8.0;
  static const Color _dark = Color(0xFF1A1C22);
  static const Color _light = Color(0xFF262932);

  @override
  void paint(Canvas canvas, Size size) {
    final darkPaint = Paint()..color = _dark;
    final lightPaint = Paint()..color = _light;
    canvas.drawRect(Offset.zero & size, darkPaint);
    for (double y = 0; y < size.height; y += _cellSize) {
      final row = (y / _cellSize).floor();
      for (double x = (row.isEven ? 0 : _cellSize);
          x < size.width;
          x += _cellSize * 2) {
        canvas.drawRect(
          Rect.fromLTWH(x, y, _cellSize, _cellSize),
          lightPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CheckerboardPainter oldDelegate) => false;
}
