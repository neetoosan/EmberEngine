import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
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
import '../theme/ember_theme.dart';
import '../hub/project_assets.dart';
import '../hub/project_manifest.dart';
import '../logic/logic_panel.dart';

/// Bottom Drawer containing Console Logger, Asset Browser, Tilemap Palette, and Script Editor.
///
/// Can be expanded (~220-280px) or collapsed into a 28px status footer bar (toggle with ~).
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
  static const double topBarHeight = 36;

  static const int logicTab = 3;

  @override
  State<BottomDrawer> createState() => _BottomDrawerState();
}

class _BottomDrawerState extends State<BottomDrawer> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  LogSeverity? _severityFilter;
  String _searchFilter = '';
  final TextEditingController _cmdController = TextEditingController();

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

  @override
  void dispose() {
    LogicTabRequest.instance.removeListener(_showLogic);
    _tabController.dispose();
    _cmdController.dispose();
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
      e.addComponent(MeshRenderer3DComponent(primitiveType: MeshPrimitiveType.cube));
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
      widget.engine.log('Unknown command: "$trimmed". Type "help" for list.', severity: LogSeverity.warning, source: 'CLI');
    }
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
    return Container(
      height: _height.clamp(_minHeight, maxHeight < _minHeight ? _minHeight : maxHeight),
      decoration: const BoxDecoration(
        color: EmberTheme.surfacePanel,
        border: Border(
          top: BorderSide(color: EmberTheme.borderMedium, width: 1),
        ),
      ),
      child: Column(
        children: [
          // Drag to resize
          MouseRegion(
            cursor: SystemMouseCursors.resizeRow,
            child: GestureDetector(
              key: const ValueKey('drawer-resize-handle'),
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (d) => setState(() => _height = (_height - d.delta.dy).clamp(_minHeight, maxHeight)),
              onDoubleTap: () => setState(() => _height = _height < maxHeight - 1 ? maxHeight : 250),
              child: const SizedBox(
                height: 5,
                child: Center(child: SizedBox(width: 36, height: 2, child: ColoredBox(color: EmberTheme.borderMedium))),
              ),
            ),
          ),
          // Drawer Header Tab Bar
          Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: EmberTheme.borderSubtle, width: 1)),
            ),
            child: Row(
              children: [
                TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  labelColor: Colors.white,
                  unselectedLabelColor: EmberTheme.textMuted,
                  labelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  indicatorColor: EmberTheme.accentEmber,
                  indicatorSize: TabBarIndicatorSize.tab,
                  dividerColor: Colors.transparent,
                  tabAlignment: TabAlignment.start,
                  tabs: const [
                    Tab(child: Row(children: [Icon(Icons.terminal, size: 13), SizedBox(width: 4), Text('Console')])),
                    Tab(child: Row(children: [Icon(Icons.folder_outlined, size: 13), SizedBox(width: 4), Text('Asset Browser')])),
                    Tab(child: Row(children: [Icon(Icons.grid_view_rounded, size: 13), SizedBox(width: 4), Text('Tilemap Palette')])),
                    Tab(child: Row(children: [Icon(Icons.account_tree_outlined, size: 13), SizedBox(width: 4), Text('Logic')])),
                  ],
                ),
                const Spacer(),
                // Collapse button
                Tooltip(
                  message: 'Collapse Drawer (~)',
                  child: InkWell(
                    onTap: widget.onToggleExpand,
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.keyboard_arrow_down, size: 16, color: EmberTheme.textSecondary),
                    ),
                  ),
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
    final latestLog = widget.engine.logs.isNotEmpty ? widget.engine.logs.last : null;

    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: const BoxDecoration(
        color: EmberTheme.surfacePanel,
        border: Border(
          top: BorderSide(color: EmberTheme.borderMedium, width: 1),
        ),
      ),
      child: Row(
        children: [
          // Expand Button
          InkWell(
            onTap: widget.onToggleExpand,
            child: const Row(
              children: [
                Icon(Icons.terminal, size: 13, color: EmberTheme.textSecondary),
                SizedBox(width: 4),
                Text(
                  'Console & Assets',
                  style: TextStyle(color: EmberTheme.textSecondary, fontSize: 11, fontWeight: FontWeight.w500),
                ),
                SizedBox(width: 4),
                Icon(Icons.keyboard_arrow_up, size: 14, color: EmberTheme.textMuted),
              ],
            ),
          ),

          const SizedBox(width: 16),
          Container(width: 1, height: 14, color: EmberTheme.borderSubtle),
          const SizedBox(width: 16),

          // Latest log entry snippet
          if (latestLog != null) ...[
            Icon(
              latestLog.severity == LogSeverity.error
                  ? Icons.error_outline
                  : latestLog.severity == LogSeverity.warning
                      ? Icons.warning_amber_outlined
                      : Icons.info_outline,
              size: 13,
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
                style: EmberTheme.codeStyle.copyWith(fontSize: 10, color: EmberTheme.textSecondary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConsoleTab() {
    final logs = widget.engine.logs.where((l) {
      if (_severityFilter != null && l.severity != _severityFilter) return false;
      if (_searchFilter.isNotEmpty && !l.message.toLowerCase().contains(_searchFilter)) return false;
      return true;
    }).toList();

    return Column(
      children: [
        // Console Toolbar
        Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          color: EmberTheme.surfaceCard,
          child: Row(
            children: [
              _buildFilterBtn('All', null),
              const SizedBox(width: 4),
              _buildFilterBtn('Info', LogSeverity.info),
              const SizedBox(width: 4),
              _buildFilterBtn('Warn', LogSeverity.warning),
              const SizedBox(width: 4),
              _buildFilterBtn('Error', LogSeverity.error),
              const SizedBox(width: 12),
              // Search input
              Expanded(
                child: SizedBox(
                  height: 20,
                  child: TextField(
                    style: const TextStyle(fontSize: 10, color: EmberTheme.textPrimary),
                    decoration: const InputDecoration(
                      hintText: 'Filter logs...',
                      hintStyle: TextStyle(fontSize: 10, color: EmberTheme.textMuted),
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(horizontal: 4),
                    ),
                    onChanged: (val) => setState(() => _searchFilter = val.toLowerCase()),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Clear logs button
              Tooltip(
                message: 'Clear Console',
                child: InkWell(
                  onTap: () => widget.engine.clearLogs(),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.block, size: 13, color: EmberTheme.textMuted),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Logs Output Area
        Expanded(
          child: ListView.builder(
            reverse: true,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            itemCount: logs.length,
            itemBuilder: (context, index) {
              final log = logs[logs.length - 1 - index];
              Color textColor = EmberTheme.textPrimary;
              Color iconColor = EmberTheme.accentBlue;
              IconData icon = Icons.info_outline;

              if (log.severity == LogSeverity.error) {
                textColor = EmberTheme.accentRed;
                iconColor = EmberTheme.accentRed;
                icon = Icons.error_outline;
              } else if (log.severity == LogSeverity.warning) {
                textColor = EmberTheme.accentAmber;
                iconColor = EmberTheme.accentAmber;
                icon = Icons.warning_amber_outlined;
              }

              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      log.formattedTime,
                      style: EmberTheme.codeStyle.copyWith(color: EmberTheme.textMuted, fontSize: 10),
                    ),
                    const SizedBox(width: 6),
                    Icon(icon, size: 12, color: iconColor),
                    const SizedBox(width: 6),
                    if (log.source != null) ...[
                      Text(
                        '[${log.source}]',
                        style: EmberTheme.codeStyle.copyWith(
                          color: EmberTheme.textSecondary,
                          fontWeight: FontWeight.bold,
                          fontSize: 10,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        log.message,
                        style: EmberTheme.codeStyle.copyWith(color: textColor, fontSize: 10),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),

        // CLI Command Runner Input
        Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: const BoxDecoration(
            color: EmberTheme.surfaceCard,
            border: Border(top: BorderSide(color: EmberTheme.borderSubtle)),
          ),
          child: Row(
            children: [
              const Text('>', style: TextStyle(color: EmberTheme.accentEmber, fontWeight: FontWeight.bold)),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  controller: _cmdController,
                  style: EmberTheme.codeStyle.copyWith(fontSize: 11),
                  decoration: const InputDecoration(
                    hintText: 'Enter engine CLI command (e.g. spawn cube, mode 2d, play, help)...',
                    hintStyle: TextStyle(fontSize: 10, color: EmberTheme.textMuted),
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onSubmitted: _runCommand,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFilterBtn(String label, LogSeverity? severity) {
    final isSelected = _severityFilter == severity;
    return InkWell(
      onTap: () => setState(() => _severityFilter = severity),
      borderRadius: BorderRadius.circular(3),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: isSelected ? EmberTheme.borderHighlight : Colors.transparent,
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color: isSelected ? Colors.white : EmberTheme.textMuted,
          ),
        ),
      ),
    );
  }

  Future<void> _importAssets() async {
    if (EmberAssets.instance.root == null) {
      widget.engine.log('Save the project first so imported files have a folder to go in.',
          severity: LogSeverity.warning, source: 'Assets');
      return;
    }
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Import images or sounds',
      type: FileType.custom,
      allowedExtensions: [...ProjectAssets.imageExtensions, ...ProjectAssets.audioExtensions],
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
    final assets = ProjectAssets.list();

    return Container(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                hasFolder ? '${assets.length} files in assets/  ·  double-click an image to place it' : 'No project folder yet',
                style: const TextStyle(fontSize: 10, color: EmberTheme.textMuted),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: hasFolder ? _importAssets : null,
                icon: const Icon(Icons.file_upload_outlined, size: 14),
                label: const Text('Import…', style: TextStyle(fontSize: 11)),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: () => setState(() {}),
                icon: const Icon(Icons.refresh, size: 14, color: EmberTheme.textSecondary),
              ),
            ],
          ),
          Expanded(
            child: assets.isEmpty
                ? Center(
                    child: Text(
                      hasFolder ? 'Import PNG images or WAV/MP3/OGG sounds to use them in your game.' : 'Save the project (Ctrl+S) to create its assets folder.',
                      style: const TextStyle(fontSize: 11, color: EmberTheme.textMuted),
                    ),
                  )
                : GridView.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 110,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 1.0,
                    ),
                    itemCount: assets.length,
                    itemBuilder: (context, index) => _buildAssetTile(assets[index]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildAssetTile(String path) {
    final isImage = ProjectAssets.isImage(path);
    final image = isImage ? EmberAssets.instance.image(path) : null;
    final preview = image != null
        ? RawImage(image: image, fit: BoxFit.contain, filterQuality: FilterQuality.none)
        : Icon(
            isImage ? Icons.image : (ProjectAssets.isAudio(path) ? Icons.audiotrack : Icons.insert_drive_file),
            size: 24,
            color: isImage ? EmberTheme.accentFlame : EmberTheme.accentAmber,
          );

    return Tooltip(
      message: path,
      child: InkWell(
        onDoubleTap: isImage ? () => _placeSprite(path) : null,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: EmberTheme.surfaceCard,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: EmberTheme.borderSubtle),
          ),
          child: Column(
            children: [
              Expanded(child: Center(child: preview)),
              const SizedBox(height: 4),
              Text(
                path.split('/').last,
                style: const TextStyle(fontSize: 10, color: EmberTheme.textPrimary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Adds a sprite entity showing [path], sized to the image.
  void _placeSprite(String path) {
    final image = EmberAssets.instance.image(path);
    final name = path.split('/').last.split('.').first;
    final ent = EmberEntity(name: name);
    ent.addComponent(Transform2DComponent(
      size: image != null ? vm.Vector2(image.width.toDouble(), image.height.toDouble()) : vm.Vector2(48, 48),
      anchor: EmberAnchor.center,
    ));
    ent.addComponent(FlameSpriteComponent(assetPath: path));
    widget.engine.activeScene.addEntity(ent);
    widget.engine.selectEntity(ent);
    widget.engine.log('Placed sprite $path', source: 'Assets');
  }
}
