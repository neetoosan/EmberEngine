import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/engine_loop.dart';
import '../../core/event_bus.dart' show PlayState;
import '../doctor.dart';
import '../hub/project_manifest.dart';
import '../hub/project_package.dart';
import '../hub/project_storage.dart';
import '../logic/game_values_dialog.dart';
import '../project_session.dart';
import '../theme/ember_theme.dart';
import '../ui_primitives/compact_controls.dart';

export '../doctor.dart' show DiagnosticReportItem, HealthStatus;

/// Ember Doctor: real checks of the open project and of this machine's
/// export setup (see [ProjectDoctor]), with buttons that open or fix problems.
class EmberDoctorDialog extends StatefulWidget {
  final EmberProject? project;

  /// The project as it would be saved now (`ProjectSession.contentOf`); defaults to [project] as stored.
  final Map<String, dynamic> Function()? content;
  final bool Function()? hasUnsavedChanges;
  final void Function(String file)? onOpenScript;
  final Future<void> Function()? onSave;
  final VoidCallback? onOpenSettings;

  /// Off in tests (they don't look at this machine's Flutter / Android setup).
  final bool checkExports;

  const EmberDoctorDialog({
    super.key,
    this.project,
    this.content,
    this.hasUnsavedChanges,
    this.onOpenScript,
    this.onSave,
    this.onOpenSettings,
    this.checkExports = !kIsWeb,
  });

  static void show(
    BuildContext context, {
    EmberProject? project,
    Map<String, dynamic> Function()? content,
    bool Function()? hasUnsavedChanges,
    void Function(String file)? onOpenScript,
    Future<void> Function()? onSave,
    VoidCallback? onOpenSettings,
    bool checkExports = !kIsWeb,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => EmberDoctorDialog(
        project: project,
        content: content,
        hasUnsavedChanges: hasUnsavedChanges,
        onOpenScript: onOpenScript,
        onSave: onSave,
        onOpenSettings: onOpenSettings,
        checkExports: checkExports,
      ),
    );
  }

  @override
  State<EmberDoctorDialog> createState() => _EmberDoctorDialogState();
}

class _EmberDoctorDialogState extends State<EmberDoctorDialog> {
  final List<DiagnosticReportItem> _reports = [];
  bool _isRunningDiagnostics = false;
  double _healthScore = 1.0;

  @override
  void initState() {
    super.initState();
    _runDiagnostics();
  }

  Future<void> _runDiagnostics() async {
    final project = widget.project;
    setState(() {
      _isRunningDiagnostics = true;
      _reports.clear();
    });
    if (project == null) {
      setState(() {
        _reports.add(const DiagnosticReportItem(
          title: 'No project open',
          category: 'Project',
          status: HealthStatus.info,
          details: 'Open a project from the Project Hub to check it.',
        ));
        _isRunningDiagnostics = false;
      });
      return;
    }
    final content = widget.content?.call() ?? ProjectSession.contentOf(project);
    final input = DoctorInput.fromContent(
      content,
      projectPath: ProjectStorage.hasDiskLocation(project) ? project.path : '',
      hasUnsavedChanges: widget.hasUnsavedChanges?.call() ?? false,
    );
    final items = await ProjectDoctor.run(
      input,
      checkExports: widget.checkExports,
      onOpenScript: widget.onOpenScript == null
          ? null
          : (file) {
              Navigator.of(context).pop();
              widget.onOpenScript!(file);
            },
      onSave: widget.onSave == null
          ? null
          : () async {
              await widget.onSave!();
              if (mounted) _runDiagnostics();
            },
      onOpenSettings: widget.onOpenSettings == null
          ? null
          : () {
              Navigator.of(context).pop();
              widget.onOpenSettings!();
            },
      onOpenGameValues: () async {
        await GameValuesDialog.show(context, project);
        if (mounted) _runDiagnostics();
      },
      onAddHealth: (objects) {
        final engine = EmberEngine.instance;
        if (engine.playState != PlayState.stopped) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('Stop the game to add Health.')),
          );
          return;
        }
        // The scene being edited lives in the engine; the others in the project.
        final n = ProjectDoctor.addHealth(
          objects,
          (scene) => engine.activeScene.name == scene
              ? engine.activeScene
              : project.scenes[scene],
        );
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
          content: Text(n == 0
              ? 'Nothing to add Health to — open the scene and add it in the Inspector.'
              : 'Added Health to $n object${n == 1 ? '' : 's'}.'),
        ));
        _runDiagnostics();
      },
    );
    if (!mounted) return;
    // Problems first, then warnings, passes and information (stable within each)
    const order = [
      HealthStatus.failed,
      HealthStatus.warning,
      HealthStatus.passed,
      HealthStatus.info,
    ];
    final sorted = [
      for (final st in order) ...items.where((i) => i.status == st),
    ];
    setState(() {
      _reports.addAll(sorted);
      _healthScore = ProjectDoctor.score(items);
      _isRunningDiagnostics = false;
    });
  }

  void _exportProjectPackage() {
    if (widget.project == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No active project to export.')),
      );
      return;
    }

    final pkgStr =
        ProjectPackageManager.exportToPackageString(widget.project!);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: EmberTheme.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
          side: const BorderSide(color: EmberTheme.borderMedium),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: EmberTheme.accentAmber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
                border: Border.all(
                  color: EmberTheme.accentAmber.withValues(alpha: 0.35),
                ),
              ),
              child: const Icon(
                Icons.inventory_2_rounded,
                color: EmberTheme.accentAmber,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Exported .emberpkg Bundle',
              style: TextStyle(
                color: EmberTheme.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Single-file package bundle for project "${widget.project!.name}" (${widget.project!.scenes.length} scenes, ${widget.project!.scripts.length} scripts):',
                style: const TextStyle(
                  color: EmberTheme.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: TextEditingController(text: pkgStr),
                readOnly: true,
                maxLines: 8,
                style: EmberTheme.codeStyle.copyWith(fontSize: 10),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: EmberTheme.surfaceInput,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
                    borderSide:
                        const BorderSide(color: EmberTheme.borderSubtle),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
                    borderSide:
                        const BorderSide(color: EmberTheme.accentEmber),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: EmberTheme.accentAmber,
              foregroundColor: EmberTheme.textDark,
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Package ready for sharing or archive storage.'),
                ),
              );
            },
            icon: const Icon(Icons.check_rounded, size: 16),
            label: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final healthPercent = (_healthScore * 100).round();
    final judged = _reports.where((r) => r.status != HealthStatus.info).length;
    final passed = _reports.where((r) => r.status == HealthStatus.passed).length;
    final badgeColor = _isRunningDiagnostics
        ? EmberTheme.textSecondary
        : (healthPercent == 100
            ? EmberTheme.accentGreen
            : EmberTheme.accentAmber);

    return AlertDialog(
      backgroundColor: EmberTheme.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
        side: const BorderSide(color: EmberTheme.borderMedium),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
      contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: EmberTheme.accentAmber.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
              border: Border.all(
                color: EmberTheme.accentAmber.withValues(alpha: 0.35),
              ),
            ),
            child: const Icon(
              Icons.health_and_safety_rounded,
              color: EmberTheme.accentAmber,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ember Doctor',
                  style: TextStyle(
                    color: EmberTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SizedBox(height: 1),
                Text(
                  'Checks your project and the export setup on this computer',
                  style: TextStyle(
                    color: EmberTheme.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          EmberPillBadge(
            label: _isRunningDiagnostics
                ? 'Checking…'
                : '$passed of $judged checks passed',
            color: badgeColor,
            icon: _isRunningDiagnostics
                ? Icons.hourglass_top_rounded
                : (healthPercent == 100
                    ? Icons.check_circle_outline
                    : Icons.warning_amber_rounded),
          ),
        ],
      ),
      content: Container(
        width: 650,
        height: 400,
        decoration: BoxDecoration(
          color: EmberTheme.surfaceInput,
          borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
          border: Border.all(color: EmberTheme.borderSubtle),
        ),
        child: _isRunningDiagnostics
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: EmberTheme.accentAmber,
                      ),
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Checking the project…',
                      style: TextStyle(
                        color: EmberTheme.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.all(8),
                itemCount: _reports.length,
                separatorBuilder: (ctx, i) => const SizedBox(height: 6),
                itemBuilder: (ctx, idx) {
                  final r = _reports[idx];
                  return _DoctorReportCard(item: r);
                },
              ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _isRunningDiagnostics ? null : _runDiagnostics,
          icon: const Icon(Icons.refresh_rounded, size: 15),
          label: const Text('Check again'),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: EmberTheme.textPrimary,
            side: const BorderSide(color: EmberTheme.borderHighlight),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          onPressed: _exportProjectPackage,
          icon: const Icon(Icons.archive_outlined, size: 15),
          label:
              const Text('Export .emberpkg', style: TextStyle(fontSize: 12)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: EmberTheme.accentAmber,
            foregroundColor: EmberTheme.textDark,
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close', style: TextStyle(fontSize: 12)),
        ),
      ],
    );
  }
}

class _DoctorReportCard extends StatelessWidget {
  final DiagnosticReportItem item;

  const _DoctorReportCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final r = item;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: EmberTheme.surfacePanel,
        borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
        border: Border.all(
          color: r.status == HealthStatus.failed
              ? EmberTheme.accentRed.withValues(alpha: 0.4)
              : (r.status == HealthStatus.warning
                  ? EmberTheme.accentAmber.withValues(alpha: 0.35)
                  : EmberTheme.borderSubtle),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(r.status.icon, color: r.status.color, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      r.title,
                      style: const TextStyle(
                        color: EmberTheme.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    EmberPillBadge(
                      label: r.category,
                      color: EmberTheme.textMuted,
                      mono: false,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  r.details,
                  style: const TextStyle(
                    color: EmberTheme.textSecondary,
                    fontSize: 11,
                    height: 1.35,
                  ),
                ),
                if (r.recommendation != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    r.recommendation!,
                    style: TextStyle(
                      color: r.status.color.withValues(alpha: 0.9),
                      fontSize: 10.5,
                    ),
                  ),
                ],
                if (r.action != null && r.actionLabel != null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: r.action,
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      side: BorderSide(color: r.status.color.withAlpha(160)),
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(EmberTheme.radiusSm),
                      ),
                    ),
                    child: Text(
                      r.actionLabel!,
                      style: TextStyle(
                        color: r.status.color,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
