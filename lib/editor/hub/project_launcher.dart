import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../panels/about_panel.dart';
import '../theme/ember_theme.dart';
import '../ui_primitives/compact_controls.dart';
import 'project_manifest.dart';
import 'project_storage.dart';
import 'template_manifest.dart';
import '../../core/touch_layout.dart';
import 'project_package.dart';

enum _TemplateFilter {
  all('All'),
  twoD('2D'),
  threeD('3D'),
  visualLogic('Visual Logic');

  final String label;
  const _TemplateFilter(this.label);
}

Color _pipelineColor(RenderPipelineMode mode) => switch (mode) {
      RenderPipelineMode.twoD => EmberTheme.accentFlame,
      RenderPipelineMode.threeD => EmberTheme.accentEmber,
      RenderPipelineMode.hybrid => EmberTheme.accentAmber,
    };

String _formatRelativeTime(DateTime timestamp) {
  final diff = DateTime.now().difference(timestamp);
  if (diff.isNegative || diff.inSeconds < 60) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 30) return '${diff.inDays}d ago';
  final months = (diff.inDays / 30).floor();
  return '${months}mo ago';
}

bool _matchesTemplateFilter(ProjectTemplate t, _TemplateFilter filter) {
  switch (filter) {
    case _TemplateFilter.all:
      return true;
    case _TemplateFilter.twoD:
      return t.defaultPipeline == RenderPipelineMode.twoD;
    case _TemplateFilter.threeD:
      return t.defaultPipeline == RenderPipelineMode.threeD;
    case _TemplateFilter.visualLogic:
      if (t.type == ProjectTemplateType.platformerBlocks ||
          t.type == ProjectTemplateType.flappyBlocks ||
          t.type == ProjectTemplateType.tapBlocks) {
        return true;
      }
      final title = t.title.toLowerCase();
      if (title.contains('logic') || title.contains('blocks')) return true;
      return t.tags.any((tag) {
        final lower = tag.toLowerCase();
        return lower.contains('logic') || lower.contains('blocks');
      });
  }
}

/// Full-screen Startup Hub / Project Launcher for Ember Engine.
class ProjectLauncherScreen extends StatefulWidget {
  final void Function(EmberProject project) onOpenProject;

  const ProjectLauncherScreen({
    super.key,
    required this.onOpenProject,
  });

  @override
  State<ProjectLauncherScreen> createState() => _ProjectLauncherScreenState();
}

class _ProjectLauncherScreenState extends State<ProjectLauncherScreen> {
  int _selectedNavIndex = 0; // 0: Templates, 1: Recent, 2: Open/Import, 3: About
  String _searchQuery = '';
  _TemplateFilter _templateFilter = _TemplateFilter.all;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openNewProjectWizard([ProjectTemplate? initialTemplate]) {
    showDialog(
      context: context,
      builder: (ctx) => _NewProjectWizardDialog(
        initialTemplate: initialTemplate ?? TemplateCatalog.templates.first,
        // The editor gives the new project a folder on disk and records it in recents.
        onCreate: widget.onOpenProject,
      ),
    );
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _templateFilter = _TemplateFilter.all;
    });
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(color: EmberTheme.textPrimary)),
        backgroundColor: EmberTheme.accentRedFill,
      ),
    );
  }

  /// A recent project whose folder no longer exists (desktop only).
  static bool _isMissing(RecentProjectInfo item) =>
      ProjectStorage.isSupported && item.path.isNotEmpty && !Directory(item.path).existsSync();

  Future<void> _openFromDisk(String path) async {
    try {
      final project = await ProjectStorage.load(path);
      widget.onOpenProject(project);
    } catch (e) {
      if (mounted) _showError('Could not open project at $path: $e');
    }
  }

  Future<void> _browseForProject() async {
    if (!ProjectStorage.isSupported) {
      _showError('Opening project folders is not available in the web build.');
      return;
    }
    String? initial;
    try {
      initial = (await ProjectStorage.defaultProjectsRoot()).path;
    } catch (_) {}
    final picked = await FilePicker.getDirectoryPath(
      dialogTitle: 'Open Ember project folder (contains ${ProjectStorage.manifestFileName})',
      initialDirectory: initial,
    );
    if (picked != null) await _openFromDisk(picked);
  }

  void _openImportPackageDialog() {
    final textController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: EmberTheme.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
          side: const BorderSide(color: EmberTheme.borderMedium),
        ),
        title: const Row(
          children: [
            Icon(Icons.archive_outlined, color: EmberTheme.accentEmber, size: 20),
            SizedBox(width: 8),
            Text(
              'Import .emberpkg Package',
              style: TextStyle(color: EmberTheme.textPrimary, fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Paste the JSON content of an exported .emberpkg bundle to restore the project and its scenes:',
                style: TextStyle(color: EmberTheme.textSecondary, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: textController,
                maxLines: 8,
                style: EmberTheme.codeStyle.copyWith(fontSize: 11),
                decoration: InputDecoration(
                  hintText: '{\n  "signature": "EMBER_ENGINE_PROJECT_PACKAGE", ...\n}',
                  hintStyle: const TextStyle(color: EmberTheme.textMuted),
                  filled: true,
                  fillColor: EmberTheme.surfaceInput,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                    borderSide: const BorderSide(color: EmberTheme.borderSubtle),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                    borderSide: const BorderSide(color: EmberTheme.accentEmber),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel', style: TextStyle(color: EmberTheme.textSecondary)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: EmberTheme.accentEmber,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
            onPressed: () {
              final raw = textController.text.trim();
              if (raw.isEmpty) return;
              try {
                final project = ProjectPackageManager.importFromPackageString(raw);
                // Always import into a fresh folder; never overwrite the original project.
                project.path = 'imported/${ProjectStorage.slug(project.name)}';
                Navigator.of(ctx).pop();
                widget.onOpenProject(project);
              } catch (e) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Failed to import package: $e'),
                    backgroundColor: EmberTheme.accentRed,
                  ),
                );
              }
            },
            icon: const Icon(Icons.file_download_done_rounded, size: 16),
            label: const Text('Import & Launch'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: EmberTheme.surfaceCanvas,
      body: Row(
        children: [
          _buildSidebar(),
          Expanded(
            child: Column(
              children: [
                _buildTopHeader(),
                Expanded(
                  child: IndexedStack(
                    index: _selectedNavIndex,
                    children: [
                      _buildTemplatesView(),
                      _buildRecentProjectsView(),
                      _buildOpenImportView(),
                      _buildAboutView(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar() {
    return Container(
      width: 240,
      decoration: const BoxDecoration(
        color: EmberTheme.surfacePanel,
        border: Border(right: BorderSide(color: EmberTheme.borderMedium)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Brand Logo (signature 2D Teal -> 3D Indigo gradient)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [EmberTheme.accentFlame, EmberTheme.accentEmber],
                    ),
                    borderRadius: BorderRadius.circular(EmberTheme.radiusMd + 2),
                  ),
                  child: const Icon(
                    Icons.local_fire_department_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 11),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'EMBER',
                      style: TextStyle(
                        color: EmberTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        letterSpacing: 2.0,
                      ),
                    ),
                    Text(
                      'GAME ENGINE',
                      style: TextStyle(
                        color: EmberTheme.textMuted,
                        fontSize: 9,
                        letterSpacing: 1.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const Divider(color: EmberTheme.borderSubtle, height: 1),
          const SizedBox(height: 12),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Text(
              'WORKSPACE',
              style: EmberTheme.labelStyle.copyWith(
                color: EmberTheme.textMuted,
                fontSize: 9.5,
                letterSpacing: 1.0,
              ),
            ),
          ),
          const SizedBox(height: 4),

          _SidebarNavItem(
            label: 'Project Templates',
            icon: Icons.dashboard_customize_rounded,
            isSelected: _selectedNavIndex == 0,
            onTap: () => setState(() => _selectedNavIndex = 0),
          ),
          _SidebarNavItem(
            label: 'Recent Projects',
            icon: Icons.history_rounded,
            isSelected: _selectedNavIndex == 1,
            onTap: () => setState(() => _selectedNavIndex = 1),
          ),
          _SidebarNavItem(
            label: 'Open & Import',
            icon: Icons.folder_open_rounded,
            isSelected: _selectedNavIndex == 2,
            onTap: () => setState(() => _selectedNavIndex = 2),
          ),
          _SidebarNavItem(
            label: 'About',
            icon: Icons.info_outline_rounded,
            isSelected: _selectedNavIndex == 3,
            onTap: () => setState(() => _selectedNavIndex = 3),
          ),

          const Spacer(),

          const Divider(color: EmberTheme.borderSubtle, height: 1),
          Padding(
            padding: const EdgeInsets.all(14),
            child: SizedBox(
              width: double.infinity,
              height: 36,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: EmberTheme.accentEmber,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                  ),
                ),
                onPressed: () => _openNewProjectWizard(),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text(
                  'New Project',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 14),
            child: Text(
              'v1.0.0 • Pure Dart & Flutter ECS',
              style: EmberTheme.monoSmallStyle.copyWith(
                color: EmberTheme.textMuted,
                fontSize: 9.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: const BoxDecoration(
        color: EmberTheme.surfaceElevated,
        border: Border(bottom: BorderSide(color: EmberTheme.borderMedium)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    _getTitleForTab(),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: EmberTheme.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _getSubtitleForTab(),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: EmberTheme.textSecondary, fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          if (_selectedNavIndex == 0 || _selectedNavIndex == 1)
            SizedBox(
              width: 264,
              height: 34,
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _searchQuery = v),
                style: const TextStyle(fontSize: 12, color: EmberTheme.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Search projects or templates...',
                  hintStyle: const TextStyle(color: EmberTheme.textMuted, fontSize: 11.5),
                  prefixIcon: const Icon(Icons.search_rounded, size: 15, color: EmberTheme.textMuted),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.clear_rounded, size: 14, color: EmberTheme.textSecondary),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: EmberTheme.surfaceInput,
                  contentPadding: EdgeInsets.zero,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                    borderSide: const BorderSide(color: EmberTheme.borderSubtle),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                    borderSide: const BorderSide(color: EmberTheme.accentEmber),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _getTitleForTab() {
    switch (_selectedNavIndex) {
      case 0:
        return 'Starter Templates';
      case 1:
        return 'Recent Projects';
      case 2:
        return 'Open & Import Projects';
      case 3:
      default:
        return 'Ember Engine Overview';
    }
  }

  String _getSubtitleForTab() {
    switch (_selectedNavIndex) {
      case 0:
        return 'Jumpstart your game with ready-to-play 2D, 3D, and VFX architectures';
      case 1:
        return 'Quickly resume work on your local Ember game projects';
      case 2:
        return 'Load existing project folders or unpack portable .emberpkg archives';
      case 3:
      default:
        return 'Architecture, Subsystems, ECS Foundation & Performance Specs';
    }
  }

  // --- Views ---

  Widget _buildTemplatesView() {
    final query = _searchQuery.trim().toLowerCase();
    final templates = TemplateCatalog.templates.where((t) {
      if (!_matchesTemplateFilter(t, _templateFilter)) return false;
      if (query.isEmpty) return true;
      return t.title.toLowerCase().contains(query) ||
          t.subtitle.toLowerCase().contains(query) ||
          t.description.toLowerCase().contains(query) ||
          t.tags.any((tag) => tag.toLowerCase().contains(query));
    }).toList();

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final crossAxisCount = constraints.maxWidth >= 1240
            ? 3
            : constraints.maxWidth >= 780
                ? 2
                : 1;
        return CustomScrollView(
          slivers: [
            // Pipeline Filter Bar (scrolls cleanly with content so cards have full height)
            SliverToBoxAdapter(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
                decoration: const BoxDecoration(
                  color: EmberTheme.surfaceCanvas,
                  border: Border(bottom: BorderSide(color: EmberTheme.borderSubtle)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final filter in _TemplateFilter.values)
                            _PipelineFilterChip(
                              label: filter.label,
                              isSelected: _templateFilter == filter,
                              accentColor: switch (filter) {
                                _TemplateFilter.all => EmberTheme.accentEmber,
                                _TemplateFilter.twoD => EmberTheme.accentFlame,
                                _TemplateFilter.threeD => EmberTheme.accentEmber,
                                _TemplateFilter.visualLogic => EmberTheme.accentGreen,
                              },
                              onTap: () => setState(() => _templateFilter = filter),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    EmberPillBadge(
                      label: '${templates.length} ${templates.length == 1 ? 'template' : 'templates'}',
                      color: EmberTheme.textSecondary,
                      backgroundColor: EmberTheme.surfaceElevated,
                    ),
                  ],
                ),
              ),
            ),

            // Responsive Grid or Empty State
            if (templates.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: EmberTheme.surfaceCard,
                          borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
                          border: Border.all(color: EmberTheme.borderMedium),
                        ),
                        child: const Icon(
                          Icons.search_off_rounded,
                          size: 24,
                          color: EmberTheme.textMuted,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'No matching templates',
                        style: TextStyle(
                          color: EmberTheme.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Try a different search term or reset the pipeline filter.',
                        style: TextStyle(color: EmberTheme.textMuted, fontSize: 12),
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: EmberTheme.textPrimary,
                          backgroundColor: EmberTheme.surfaceCard,
                          side: const BorderSide(color: EmberTheme.borderHighlight),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                          ),
                        ),
                        onPressed: _clearFilters,
                        icon: const Icon(Icons.filter_alt_off_rounded, size: 15),
                        label: const Text('Clear filters', style: TextStyle(fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.all(24),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    mainAxisExtent: 236,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (ctx, idx) {
                      final t = templates[idx];
                      return _TemplateCard(
                        template: t,
                        onTap: () => _openNewProjectWizard(t),
                      );
                    },
                    childCount: templates.length,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildRecentProjectsView() {
    final recents = RecentProjectsManager.instance.search(_searchQuery);

    if (recents.isEmpty) {
      final hasQuery = _searchQuery.trim().isNotEmpty;
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: EmberTheme.surfaceCard,
                borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
                border: Border.all(color: EmberTheme.borderMedium),
              ),
              child: const Icon(
                Icons.folder_open_rounded,
                size: 26,
                color: EmberTheme.textMuted,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              hasQuery ? 'No matching recent projects' : 'No recent projects yet',
              style: const TextStyle(
                color: EmberTheme.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              hasQuery
                  ? 'Clear your search to see all recent projects.'
                  : 'Create a project from a starter template to get started.',
              style: const TextStyle(color: EmberTheme.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            if (hasQuery)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: EmberTheme.textPrimary,
                  backgroundColor: EmberTheme.surfaceCard,
                  side: const BorderSide(color: EmberTheme.borderHighlight),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                  ),
                ),
                onPressed: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
                icon: const Icon(Icons.clear_rounded, size: 15),
                label: const Text('Clear search', style: TextStyle(fontSize: 12)),
              )
            else
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: EmberTheme.accentEmber,
                  foregroundColor: Colors.white,
                  elevation: 0,
                ),
                onPressed: () => _openNewProjectWizard(),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Create New Project'),
              ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(24),
      itemCount: recents.length,
      itemBuilder: (ctx, idx) {
        final item = recents[idx];
        final isMissing = _isMissing(item);
        return _RecentProjectRow(
          item: item,
          isMissing: isMissing,
          onTogglePin: () {
            setState(() {
              RecentProjectsManager.instance.togglePin(item.id);
            });
          },
          onRemove: () {
            setState(() {
              RecentProjectsManager.instance.removeRecent(item.id);
            });
          },
          onOpen: isMissing
              ? () => setState(() => RecentProjectsManager.instance.removeRecent(item.id))
              : () => _openFromDisk(item.path),
        );
      },
    );
  }

  Widget _buildOpenImportView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Open or Import Project Packages',
            style: TextStyle(
              color: EmberTheme.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Ember Engine projects can be restored from disk folders or imported as single-file portable packages.',
            style: TextStyle(color: EmberTheme.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (ctx, constraints) {
              final packageCard = _ImportCard(
                title: 'Import .emberpkg Package',
                subtitle: 'Restore a complete single-file project archive (Scenes, Scripts, and Assets)',
                icon: Icons.inventory_2_rounded,
                accentColor: EmberTheme.accentEmber,
                buttonLabel: 'Import Package JSON',
                onTap: _openImportPackageDialog,
              );
              final folderCard = _ImportCard(
                title: 'Open Existing Project Folder',
                subtitle: 'Browse your local filesystem for a folder containing ${ProjectStorage.manifestFileName}',
                icon: Icons.folder_open_rounded,
                accentColor: EmberTheme.accentFlame,
                buttonLabel: 'Browse Folder',
                onTap: _browseForProject,
              );

              if (constraints.maxWidth < 680) {
                return Column(
                  children: [
                    packageCard,
                    const SizedBox(height: 16),
                    folderCard,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: packageCard),
                  const SizedBox(width: 16),
                  Expanded(child: folderCard),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAboutView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: EmberTheme.surfaceCard,
              borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
              border: Border.all(color: EmberTheme.borderMedium),
            ),
            child: const AboutEmberContent(),
          ),
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _SidebarNavItem({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.isSelected
        ? EmberTheme.accentEmber.withValues(alpha: 0.14)
        : (_hovered ? EmberTheme.surfaceHover : Colors.transparent);
    final borderColor = widget.isSelected
        ? EmberTheme.accentEmber.withValues(alpha: 0.4)
        : Colors.transparent;
    final iconColor = widget.isSelected
        ? EmberTheme.accentEmber
        : (_hovered ? EmberTheme.textPrimary : EmberTheme.textSecondary);
    final textColor = widget.isSelected
        ? EmberTheme.textPrimary
        : (_hovered ? EmberTheme.textPrimary : EmberTheme.textSecondary);

    return Semantics(
      button: true,
      selected: widget.isSelected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              children: [
                Icon(widget.icon, size: 17, color: iconColor),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    widget.label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 12.5,
                      fontWeight: widget.isSelected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PipelineFilterChip extends StatefulWidget {
  final String label;
  final bool isSelected;
  final Color accentColor;
  final VoidCallback onTap;

  const _PipelineFilterChip({
    required this.label,
    required this.isSelected,
    required this.accentColor,
    required this.onTap,
  });

  @override
  State<_PipelineFilterChip> createState() => _PipelineFilterChipState();
}

class _PipelineFilterChipState extends State<_PipelineFilterChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.isSelected
        ? widget.accentColor.withValues(alpha: 0.16)
        : (_hovered ? EmberTheme.surfaceHover : EmberTheme.surfaceElevated);
    final borderColor = widget.isSelected
        ? widget.accentColor.withValues(alpha: 0.55)
        : (_hovered ? EmberTheme.borderHighlight : EmberTheme.borderSubtle);
    final fg = widget.isSelected
        ? widget.accentColor
        : (_hovered ? EmberTheme.textPrimary : EmberTheme.textSecondary);

    return Semantics(
      button: true,
      selected: widget.isSelected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                color: fg,
                fontSize: 11,
                fontWeight: widget.isSelected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TemplateCard extends StatefulWidget {
  final ProjectTemplate template;
  final VoidCallback onTap;

  const _TemplateCard({
    required this.template,
    required this.onTap,
  });

  @override
  State<_TemplateCard> createState() => _TemplateCardState();
}

class _TemplateCardState extends State<_TemplateCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.template;
    final pipeColor = _pipelineColor(t.defaultPipeline);
    final visibleTags = t.tags.take(4).toList();
    final extraTags = t.tags.length - visibleTags.length;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: _hovered ? EmberTheme.surfaceHover : EmberTheme.surfaceCard,
          borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
          border: Border.all(
            color: _hovered
                ? t.accentColor.withValues(alpha: 0.65)
                : EmberTheme.borderMedium,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
            hoverColor: Colors.transparent,
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: t.accentColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(EmberTheme.radiusMd + 2),
                          border: Border.all(color: t.accentColor.withValues(alpha: 0.28)),
                        ),
                        child: Icon(t.icon, color: t.accentColor, size: 21),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: EmberTheme.textPrimary,
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              t.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: EmberTheme.textSecondary,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      EmberPillBadge(
                        label: t.defaultPipeline.shortCode,
                        color: pipeColor,
                      ),
                    ],
                  ),
                  const SizedBox(height: 11),
                  Text(
                    t.description,
                    style: const TextStyle(
                      color: EmberTheme.textSecondary,
                      fontSize: 11.5,
                      height: 1.4,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 11),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [
                      for (final tag in visibleTags)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: EmberTheme.surfaceInput,
                            borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
                            border: Border.all(color: EmberTheme.borderSubtle),
                          ),
                          child: Text(
                            tag,
                            style: const TextStyle(
                              color: EmberTheme.textMuted,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      if (extraTags > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: EmberTheme.surfaceInput,
                            borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
                            border: Border.all(color: EmberTheme.borderSubtle),
                          ),
                          child: Text(
                            '+$extraTags',
                            style: EmberTheme.monoSmallStyle.copyWith(
                              color: EmberTheme.textMuted,
                              fontSize: 9.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const Spacer(),
                  const Divider(color: EmberTheme.borderSubtle, height: 1),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${t.features.length} core features bundled',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: EmberTheme.mutedStyle.copyWith(fontSize: 10.5),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 30,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: EmberTheme.accentEmber,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 0),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                            ),
                          ),
                          onPressed: widget.onTap,
                          icon: const Icon(Icons.play_arrow_rounded, size: 15),
                          label: const Text(
                            'Create Project',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentProjectRow extends StatefulWidget {
  final RecentProjectInfo item;
  final bool isMissing;
  final VoidCallback onTogglePin;
  final VoidCallback onRemove;
  final VoidCallback onOpen;

  const _RecentProjectRow({
    required this.item,
    required this.isMissing,
    required this.onTogglePin,
    required this.onRemove,
    required this.onOpen,
  });

  @override
  State<_RecentProjectRow> createState() => _RecentProjectRowState();
}

class _RecentProjectRowState extends State<_RecentProjectRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final pipeColor = _pipelineColor(item.renderPipeline);
    final relativeTime = _formatRelativeTime(item.lastOpened);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: _hovered ? EmberTheme.surfaceHover : EmberTheme.surfaceCard,
          borderRadius: BorderRadius.circular(EmberTheme.radiusMd + 2),
          border: Border.all(
            color: _hovered
                ? (widget.isMissing
                    ? EmberTheme.accentAmber.withValues(alpha: 0.5)
                    : EmberTheme.borderHighlight)
                : EmberTheme.borderMedium,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: pipeColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                border: Border.all(color: pipeColor.withValues(alpha: 0.3)),
              ),
              child: Center(
                child: Text(
                  item.renderPipeline.shortCode,
                  style: EmberTheme.monoSmallStyle.copyWith(
                    color: pipeColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 10.5,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        item.name,
                        style: const TextStyle(
                          color: EmberTheme.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: EmberTheme.surfaceInput,
                          borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
                          border: Border.all(color: EmberTheme.borderSubtle),
                        ),
                        child: Text(
                          item.templateName,
                          style: const TextStyle(color: EmberTheme.textSecondary, fontSize: 9.5),
                        ),
                      ),
                      if (widget.isMissing)
                        const EmberPillBadge(
                          label: 'Folder missing',
                          icon: Icons.folder_off_outlined,
                          color: EmberTheme.accentAmber,
                          mono: false,
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: EmberTheme.monoSmallStyle.copyWith(
                            color: EmberTheme.textMuted,
                            fontSize: 10.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (item.previewSnippet != null && item.previewSnippet!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.previewSnippet!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: EmberTheme.textMuted, fontSize: 10),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.schedule_rounded, size: 12, color: EmberTheme.textMuted),
                const SizedBox(width: 4),
                Text(
                  relativeTime,
                  style: EmberTheme.monoSmallStyle.copyWith(
                    color: EmberTheme.textSecondary,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 10),
            EmberIconButton(
              icon: item.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              tooltip: item.isPinned ? 'Unpin project' : 'Pin project',
              isActive: item.isPinned,
              activeColor: EmberTheme.accentEmber,
              onPressed: widget.onTogglePin,
            ),
            const SizedBox(width: 2),
            EmberIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Remove from recents',
              onPressed: widget.onRemove,
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 30,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.isMissing
                      ? EmberTheme.surfaceElevated
                      : EmberTheme.accentEmber,
                  foregroundColor: widget.isMissing ? EmberTheme.textSecondary : Colors.white,
                  elevation: 0,
                  side: widget.isMissing
                      ? const BorderSide(color: EmberTheme.borderMedium)
                      : BorderSide.none,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                  ),
                ),
                onPressed: widget.onOpen,
                child: Text(
                  widget.isMissing ? 'Remove from list' : 'Open Project',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accentColor;
  final String buttonLabel;
  final VoidCallback onTap;

  const _ImportCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accentColor,
    required this.buttonLabel,
    required this.onTap,
  });

  @override
  State<_ImportCard> createState() => _ImportCardState();
}

class _ImportCardState extends State<_ImportCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final isTeal = widget.accentColor == EmberTheme.accentFlame;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: _hovered ? EmberTheme.surfaceHover : EmberTheme.surfaceCard,
            borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
            border: Border.all(
              color: _hovered
                  ? widget.accentColor.withValues(alpha: 0.6)
                  : EmberTheme.borderMedium,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: widget.accentColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(EmberTheme.radiusMd + 2),
                  border: Border.all(color: widget.accentColor.withValues(alpha: 0.28)),
                ),
                child: Icon(widget.icon, color: widget.accentColor, size: 24),
              ),
              const SizedBox(height: 16),
              Text(
                widget.title,
                style: const TextStyle(
                  color: EmberTheme.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                widget.subtitle,
                style: const TextStyle(
                  color: EmberTheme.textSecondary,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 22),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: isTeal ? EmberTheme.surfaceElevated : EmberTheme.accentEmber,
                  foregroundColor: isTeal ? EmberTheme.textPrimary : Colors.white,
                  elevation: 0,
                  side: isTeal
                      ? BorderSide(color: EmberTheme.accentFlame.withValues(alpha: 0.5))
                      : BorderSide.none,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                  ),
                ),
                onPressed: widget.onTap,
                icon: Icon(
                  Icons.arrow_forward_rounded,
                  size: 15,
                  color: isTeal ? EmberTheme.accentFlame : Colors.white,
                ),
                label: Text(
                  widget.buttonLabel,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Modal Wizard Dialog for creating a new project.
class _NewProjectWizardDialog extends StatefulWidget {
  final ProjectTemplate initialTemplate;
  final void Function(EmberProject project) onCreate;

  const _NewProjectWizardDialog({
    required this.initialTemplate,
    required this.onCreate,
  });

  @override
  State<_NewProjectWizardDialog> createState() => _NewProjectWizardDialogState();
}

class _NewProjectWizardDialogState extends State<_NewProjectWizardDialog> {
  late ProjectTemplate _selectedTemplate;
  late TextEditingController _nameController;
  late TextEditingController _authorController;
  late RenderPipelineMode _selectedPipeline;
  GameOrientation _orientation = GameOrientation.landscape;

  @override
  void initState() {
    super.initState();
    _selectedTemplate = widget.initialTemplate;
    _nameController = TextEditingController(text: 'My ${_selectedTemplate.title}');
    _authorController = TextEditingController(text: 'Ember Developer');
    _selectedPipeline = _selectedTemplate.defaultPipeline;
    _orientation = _selectedTemplate.orientation;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _authorController.dispose();
    super.dispose();
  }

  InputDecoration _fieldDecoration() => InputDecoration(
        filled: true,
        fillColor: EmberTheme.surfaceInput,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
          borderSide: const BorderSide(color: EmberTheme.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
          borderSide: const BorderSide(color: EmberTheme.accentEmber),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: EmberTheme.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
        side: const BorderSide(color: EmberTheme.borderMedium),
      ),
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
      contentPadding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 18),
      title: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: _selectedTemplate.accentColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
              border: Border.all(color: _selectedTemplate.accentColor.withValues(alpha: 0.35)),
            ),
            child: Icon(_selectedTemplate.icon, color: _selectedTemplate.accentColor, size: 17),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'New Ember Project Wizard',
              style: TextStyle(
                color: EmberTheme.textPrimary,
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          EmberPillBadge(
            label: _selectedPipeline.shortCode,
            color: _pipelineColor(_selectedPipeline),
          ),
        ],
      ),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SELECT STARTER TEMPLATE',
                style: EmberTheme.labelStyle.copyWith(letterSpacing: 0.8),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 88,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: TemplateCatalog.templates.length,
                  itemBuilder: (ctx, idx) {
                    final t = TemplateCatalog.templates[idx];
                    final isSelected = t.type == _selectedTemplate.type;
                    return _WizardTemplateTile(
                      template: t,
                      isSelected: isSelected,
                      onTap: () {
                        setState(() {
                          _selectedTemplate = t;
                          _selectedPipeline = t.defaultPipeline;
                          _orientation = t.orientation;
                          _nameController.text = 'My ${t.title}';
                        });
                      },
                    );
                  },
                ),
              ),

              const SizedBox(height: 18),

              const Text('Project Name', style: EmberTheme.labelStyle),
              const SizedBox(height: 6),
              TextField(
                controller: _nameController,
                style: const TextStyle(color: EmberTheme.textPrimary, fontSize: 13),
                decoration: _fieldDecoration(),
              ),

              const SizedBox(height: 14),

              const Text('Author', style: EmberTheme.labelStyle),
              const SizedBox(height: 6),
              TextField(
                controller: _authorController,
                style: const TextStyle(color: EmberTheme.textPrimary, fontSize: 13),
                decoration: _fieldDecoration(),
              ),

              const SizedBox(height: 14),

              const Text('Render Pipeline Mode', style: EmberTheme.labelStyle),
              const SizedBox(height: 6),
              Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: EmberTheme.surfaceInput,
                  borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                  border: Border.all(color: EmberTheme.borderSubtle),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<RenderPipelineMode>(
                    value: _selectedPipeline,
                    dropdownColor: EmberTheme.surfaceElevated,
                    isExpanded: true,
                    icon: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: EmberTheme.textMuted,
                    ),
                    style: const TextStyle(color: EmberTheme.textPrimary, fontSize: 12.5),
                    items: RenderPipelineMode.values.map((p) {
                      return DropdownMenuItem(
                        value: p,
                        child: Text(p.label),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedPipeline = val);
                    },
                  ),
                ),
              ),

              const SizedBox(height: 14),

              const Text('Screen on phones and tablets', style: EmberTheme.labelStyle),
              const SizedBox(height: 6),
              SegmentedButton<GameOrientation>(
                key: const ValueKey('wizard-orientation'),
                segments: [
                  for (final o in GameOrientation.values)
                    ButtonSegment(
                      value: o,
                      label: Text(o.label, style: const TextStyle(fontSize: 12)),
                      icon: Icon(
                        switch (o) {
                          GameOrientation.landscape => Icons.stay_current_landscape_rounded,
                          GameOrientation.portrait => Icons.stay_current_portrait_rounded,
                          GameOrientation.auto => Icons.screen_rotation_rounded,
                        },
                        size: 15,
                      ),
                    ),
                ],
                selected: {_orientation},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setState(() => _orientation = v.first),
              ),
              const SizedBox(height: 6),
              Text(
                '${_orientation.help}. On-screen controls: ${ProjectTemplate.touchLayoutFor(_selectedTemplate.type).summary}. Both can be changed later in Project Settings.',
                style: const TextStyle(color: EmberTheme.textMuted, fontSize: 10.5, height: 1.4),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel', style: TextStyle(color: EmberTheme.textSecondary)),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: EmberTheme.accentEmber,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          ),
          onPressed: () {
            final proj = _selectedTemplate.createProject(
              name: _nameController.text.trim(),
              author: _authorController.text.trim(),
              overridePipeline: _selectedPipeline,
              orientation: _orientation,
            );
            Navigator.of(context).pop();
            widget.onCreate(proj);
          },
          icon: const Icon(Icons.rocket_launch_rounded, size: 15),
          label: const Text('Create & Launch Editor'),
        ),
      ],
    );
  }
}

class _WizardTemplateTile extends StatefulWidget {
  final ProjectTemplate template;
  final bool isSelected;
  final VoidCallback onTap;

  const _WizardTemplateTile({
    required this.template,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_WizardTemplateTile> createState() => _WizardTemplateTileState();
}

class _WizardTemplateTileState extends State<_WizardTemplateTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.template;
    final bg = widget.isSelected
        ? t.accentColor.withValues(alpha: 0.16)
        : (_hovered ? EmberTheme.surfaceHover : EmberTheme.surfaceInput);
    final borderColor = widget.isSelected
        ? t.accentColor
        : (_hovered ? EmberTheme.borderHighlight : EmberTheme.borderSubtle);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          width: 136,
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
            border: Border.all(
              color: borderColor,
              width: widget.isSelected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    t.icon,
                    size: 16,
                    color: widget.isSelected ? t.accentColor : EmberTheme.textSecondary,
                  ),
                  const Spacer(),
                  Text(
                    t.defaultPipeline.shortCode,
                    style: EmberTheme.monoSmallStyle.copyWith(
                      fontSize: 9,
                      color: widget.isSelected ? t.accentColor : EmberTheme.textMuted,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                t.title,
                style: TextStyle(
                  color: widget.isSelected ? EmberTheme.textPrimary : EmberTheme.textSecondary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
