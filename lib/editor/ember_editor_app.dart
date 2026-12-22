import 'dart:ui' show AppExitResponse;
import 'package:flutter/material.dart';
import '../core/assets.dart';
import '../core/engine_loop.dart';
import '../core/save_data.dart';
import '../core/event_bus.dart';
import '../core/input.dart';
import '../core/scene.dart';
import '../scripting/script_library.dart';
import 'hub/project_launcher.dart';
import 'hub/project_manifest.dart';
import 'hub/project_storage.dart';
import 'panels/export_dialog.dart';
import 'panels/project_settings_dialog.dart';
import 'mobile/virtual_joystick.dart';
import '../core/touch_layout.dart';
import '../logic/logic_files.dart';
import '../logic/logic_history.dart';
import '../logic/logic_trace.dart';
import 'panels/bottom_drawer.dart';
import 'panels/command_palette.dart';
import 'panels/doctor_panel.dart';
import 'panels/hierarchy_panel.dart';
import 'panels/inspector_panel.dart';
import 'panels/top_bar.dart';
import 'panels/viewport_container.dart';
import 'history.dart';
import 'logic/logic_panel.dart';
import 'project_session.dart';
import 'script/script_workspace.dart';
import 'shortcuts/editor_shortcuts.dart';
import 'theme/ember_theme.dart';
import 'ui_primitives/compact_controls.dart';

/// Screen mode for Ember Editor.
enum EditorScreenMode {
  /// Startup Hub / Project Launcher.
  launcher,

  /// Full Engine Workstation.
  editor,
}

/// Ember Engine Editor Application.
///
/// Implements the "Minimal Surface, Maximum Control" workstation UI:
/// - Startup Hub & Project Launcher with Starter Templates & Package Importer
/// - 40px Top Bar with Mode, Gizmo switchers, Doctor diagnostics, and Hub return
/// - Resizable Left Hierarchy Shelf (Ctrl+B)
/// - Adaptive Central Viewport (2D Flame vs 3D Native)
/// - Resizable Right Inspector Shelf (Ctrl+I)
/// - Collapsible Bottom Console/Asset/Tilemap/Script Drawer (~)
/// - Spotlight Command Palette (Ctrl+K)
/// - Zen Mode Canvas (Tab / F11)
/// - Mobile Virtual Joystick & Touch overlay
class EmberEditorApp extends StatefulWidget {
  final bool startInLauncher;
  final EmberProject? initialProject;

  const EmberEditorApp({super.key, this.startInLauncher = true, this.initialProject});

  @override
  State<EmberEditorApp> createState() => _EmberEditorAppState();
}

class _EmberEditorAppState extends State<EmberEditorApp> {
  final EmberEngine _engine = EmberEngine.instance;

  late EditorScreenMode _screenMode;
  EmberProject? _currentProject;

  bool _showHierarchy = true;
  bool _showInspector = true;
  double _hierarchyWidth = 240.0;
  double _inspectorWidth = 300.0;
  bool _isBottomDrawerExpanded = false;
  bool _isZenMode = false;
  bool _showVirtualJoystick = false;

  /// 0 = Scene (viewport, hierarchy, inspector), 1 = Script editor.
  int _workspace = 0;

  final GlobalKey<ScaffoldMessengerState> _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle;
  PlayState _lastPlayState = PlayState.stopped;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onExitRequested: _onExitRequested);
    ProjectSession.instance.addListener(_onSessionChanged);
    LogicTabRequest.instance.addListener(_onLogicTabRequest);
    registerAllSubsystems();
    LogicTrace.instance.enabled = true; // rows light up while playing in the editor
    Input.bindHardwareKeyboard();
    _currentProject = widget.initialProject;
    _screenMode = widget.startInLauncher && widget.initialProject == null ? EditorScreenMode.launcher : EditorScreenMode.editor;
    _engine.addListener(_onEngineUpdate);
    ScriptWorkspaceController.instance.addListener(_onScriptOpenRequest);
    EditorHistory.instance.attach(_engine);
    EditorHistory.instance.addListener(_onHistoryChanged);
    if (_currentProject != null) {
      EmberScripts.instance.loadAll(_currentProject!.scripts);
      LogicFiles.syncAll(_currentProject!);
      ProjectSession.instance.begin(_currentProject!, content: _currentContent);
      final project = _currentProject!;
      if (ProjectStorage.hasDiskLocation(project)) WidgetsBinding.instance.addPostFrameCallback((_) => _offerRecovery(project));
    }
  }

  /// "Edit script" from the Inspector: jump to the Script workspace.
  void _onScriptOpenRequest() {
    if (ScriptWorkspaceController.instance.pendingFile != null && _workspace != 1) {
      setState(() => _workspace = 1);
    }
  }

  void _onHistoryChanged() {
    if (mounted) setState(() {});
  }

  void _onSessionChanged() {
    if (mounted) setState(() {});
  }

  void _undo() {
    if (!EditorHistory.instance.undo()) return;
    _engine.log('Undo', source: 'Editor');
  }

  void _redo() {
    if (!EditorHistory.instance.redo()) return;
    _engine.log('Redo', source: 'Editor');
  }

  void _setWorkspace(int w) {
    if (_workspace != w) setState(() => _workspace = w);
  }

  Widget _workspaceSwitch(BuildContext context) {
    // Narrow windows: icons only (the top bar is full)
    final compact = MediaQuery.sizeOf(context).width < 1500;
    Widget seg(String label, IconData icon, int w, String tip) => Tooltip(
      message: tip,
      child: InkWell(
        key: ValueKey('workspace-$w'),
        onTap: () => _setWorkspace(w),
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 10, vertical: 4),
          decoration: BoxDecoration(
            color: _workspace == w ? EmberTheme.accentEmber.withValues(alpha: 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: _workspace == w ? EmberTheme.accentEmber : EmberTheme.textSecondary),
              if (!compact) ...[
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: _workspace == w ? FontWeight.w700 : FontWeight.w500,
                    color: _workspace == w ? Colors.white : EmberTheme.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return Container(
      height: 28,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: EmberTheme.surfaceInput,
        borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
        border: Border.all(color: EmberTheme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          seg('Scene', Icons.view_in_ar_outlined, 0, 'Scene workspace (Ctrl+1)'),
          seg('Script', Icons.code, 1, 'Script workspace (Ctrl+2)'),
        ],
      ),
    );
  }

  void _notify(String message, {bool isError = false}) {
    _engine.log(message, severity: isError ? LogSeverity.error : LogSeverity.info, source: 'Project');
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? Colors.redAccent : EmberTheme.surfaceCard,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  /// Copies the edited scene into the project and writes it to disk.
  /// New projects get a folder under Documents/EmberProjects on first save.
  Future<EmberProject?> _saveProject({bool quiet = false}) async {
    final project = _currentProject;
    if (project == null) {
      if (!quiet) _notify('Nothing to save — open or create a project from the Project Hub.', isError: true);
      return null;
    }
    project.scenes[_editingSceneName ?? project.defaultSceneName] = _engine.editableScene;
    if (!ProjectStorage.isSupported) return project;

    try {
      if (!ProjectStorage.hasDiskLocation(project)) {
        project.path = await ProjectStorage.allocateProjectPath(project.name);
      }
      await ProjectStorage.save(project);
      EmberAssets.instance.root = project.path;
      _rememberRecent(project);
      await ProjectSession.instance.markSaved();
      if (!quiet) _notify('Saved "${project.name}" to ${project.path}');
    } catch (e) {
      if (!quiet) _notify('Save failed: $e', isError: true);
      _engine.log('Project not written to disk: $e', severity: LogSeverity.warning, source: 'Project');
      return null;
    }
    return project;
  }

  /// Everything a save would write right now (for the unsaved-changes check and recovery copies).
  Map<String, dynamic> _currentContent() {
    final project = _currentProject!;
    return ProjectSession.contentOf(project,
        editingScene: _editingSceneName ?? project.defaultSceneName, editingJson: _engine.editableSceneJson);
  }

  /// Asks what to do with unsaved changes before leaving the project.
  /// Returns true when it is fine to leave.
  Future<bool> _confirmLeave() async {
    final session = ProjectSession.instance;
    if (_currentProject == null || _screenMode != EditorScreenMode.editor) return true;
    session.refresh();
    if (!session.isDirty) return true;
    final ctx = _navigatorKey.currentContext;
    if (ctx == null) return true;
    final choice = await showDialog<String>(
      context: ctx,
      builder: (dctx) => AlertDialog(
        key: const ValueKey('unsaved-dialog'),
        backgroundColor: EmberTheme.panelBg,
        title: const Text('Save changes?', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Text('"${_currentProject!.name}" has changes that are not saved.',
            style: const TextStyle(color: EmberTheme.textSecondary, fontSize: 13)),
        actions: [
          TextButton(key: const ValueKey('unsaved-cancel'), onPressed: () => Navigator.of(dctx).pop('cancel'), child: const Text('Cancel')),
          TextButton(key: const ValueKey('unsaved-discard'), onPressed: () => Navigator.of(dctx).pop('discard'), child: const Text("Don't Save")),
          ElevatedButton(key: const ValueKey('unsaved-save'), onPressed: () => Navigator.of(dctx).pop('save'), child: const Text('Save')),
        ],
      ),
    );
    switch (choice) {
      case 'save':
        return await _saveProject(quiet: true) != null;
      case 'discard':
        await ProjectSession.discardRecovery(_currentProject!);
        return true;
      default:
        return false;
    }
  }

  Future<void> _leaveToHub() async {
    if (!await _confirmLeave()) return;
    _engine.stop();
    ProjectSession.instance.end();
    setState(() => _screenMode = EditorScreenMode.launcher);
  }

  /// Window close button / Alt+F4 / system shutdown.
  Future<AppExitResponse> _onExitRequested() async => await _confirmLeave() ? AppExitResponse.exit : AppExitResponse.cancel;

  /// Offers to restore a recovery copy left by a session that didn't save (e.g. a crash).
  Future<void> _offerRecovery(EmberProject project) async {
    final copy = await ProjectSession.findRecovery(project);
    final ctx = _navigatorKey.currentContext;
    if (copy == null || ctx == null || !ctx.mounted || !identical(_currentProject, project)) return;
    final t = copy.savedAt;
    final when = '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} '
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final restore = await showDialog<bool>(
      context: ctx,
      barrierDismissible: false,
      builder: (dctx) => AlertDialog(
        key: const ValueKey('recovery-dialog'),
        backgroundColor: EmberTheme.panelBg,
        title: const Text('Restore unsaved work?', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Text(
          'Ember closed without saving "${project.name}". A recovery copy from $when was kept.\n\n'
          'Restore it to continue where you left off, or discard it to open the last saved version.',
          style: const TextStyle(color: EmberTheme.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(key: const ValueKey('recovery-discard'), onPressed: () => Navigator.of(dctx).pop(false), child: const Text('Discard')),
          ElevatedButton(key: const ValueKey('recovery-restore'), onPressed: () => Navigator.of(dctx).pop(true), child: const Text('Restore')),
        ],
      ),
    );
    if (!mounted || !identical(_currentProject, project)) return;
    if (restore != true) {
      await ProjectSession.discardRecovery(project);
      return;
    }
    ProjectSession.applyContent(project, copy.content);
    EmberScripts.instance.loadAll(project.scripts);
    LogicFiles.syncAll(project);
    final name = project.scenes.containsKey(_editingSceneName) ? _editingSceneName! : project.defaultSceneName;
    setState(() => _editingSceneName = name);
    _engine.loadScene(EmberScene.fromJson(project.scenes[name]!.toJson()));
    EditorHistory.instance.clear();
    LogicHistory.instance.clear();
    ProjectSession.instance.markRecovered();
    _notify('Restored unsaved work from $when — save to keep it');
  }

  void _rememberRecent(EmberProject project) {
    RecentProjectsManager.instance.addOrUpdateRecent(
      RecentProjectInfo(
        id: project.id,
        name: project.name,
        path: project.path,
        templateName: project.defaultSceneName,
        lastOpened: DateTime.now(),
        renderPipeline: project.renderPipeline,
        previewSnippet: project.description,
      ),
    );
  }

  /// Add → Logic (or Open logic) shows the drawer on the Logic tab.
  void _onLogicTabRequest() {
    if (!mounted) return;
    setState(() {
      _isBottomDrawerExpanded = true;
      _workspace = 0;
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    ProjectSession.instance.removeListener(_onSessionChanged);
    LogicTabRequest.instance.removeListener(_onLogicTabRequest);
    ProjectSession.instance.end();
    _engine.removeListener(_onEngineUpdate);
    ScriptWorkspaceController.instance.removeListener(_onScriptOpenRequest);
    EditorHistory.instance.removeListener(_onHistoryChanged);
    EditorHistory.instance.detach();
    super.dispose();
  }

  void _onEngineUpdate() {
    // Pressing Play is a good moment for a recovery copy (scripts may misbehave)
    final state = _engine.playState;
    if (_lastPlayState == PlayState.stopped && state != PlayState.stopped) ProjectSession.instance.writeRecovery();
    _lastPlayState = state;
    if (mounted) setState(() {});
  }

  // --- Scenes / levels ---

  /// Key in [EmberProject.scenes] of the scene open in the editor.
  String? _editingSceneName;

  /// Scene JSON by name for `EmberEngine.loadLevel`; the scene being edited is
  /// taken as it was when Play was pressed.
  Map<String, Map<String, dynamic>> _sceneLibrary() {
    final project = _currentProject;
    if (project == null) return {};
    return {
      for (final e in project.scenes.entries)
        e.key: e.key == _editingSceneName ? _engine.editableScene.toJson() : e.value.toJson(),
    };
  }

  /// Opens another scene of the project for editing (keeping the current one).
  void _openScene(String name) {
    final project = _currentProject;
    if (project == null || !project.scenes.containsKey(name) || name == _editingSceneName) return;
    _engine.stop();
    // Store a copy: loading the next scene destroys the one on screen.
    if (_editingSceneName != null) {
      project.scenes[_editingSceneName!] = EmberScene.fromJson(_engine.activeScene.toJson());
    }
    setState(() => _editingSceneName = name);
    _engine.loadScene(EmberScene.fromJson(project.scenes[name]!.toJson()));
  }

  Future<void> _newScene(BuildContext ctx) async {
    final project = _currentProject;
    if (project == null) return;
    var n = project.scenes.length + 1;
    while (project.scenes.containsKey('Level $n')) {
      n++;
    }
    final controller = TextEditingController(text: 'Level $n');
    final name = await showDialog<String>(
      context: ctx,
      builder: (dctx) => AlertDialog(
        backgroundColor: EmberTheme.panelBg,
        title: const Text('New Scene', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Scene name'),
          onSubmitted: (v) => Navigator.of(dctx).pop(v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dctx).pop(), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.of(dctx).pop(controller.text.trim()), child: const Text('Create')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    if (project.scenes.containsKey(name)) {
      _notify('A scene called "$name" already exists', isError: true);
      return;
    }
    project.scenes[name] = EmberScene.starterFor(name, is2D: _engine.mode == EngineMode.twoD);
    _openScene(name);
    _notify('Created scene "$name"');
  }

  void _setStartScene() {
    final project = _currentProject;
    final name = _editingSceneName;
    if (project == null || name == null) return;
    setState(() => project.defaultSceneName = name);
    _notify('"$name" is now the scene the game starts in');
  }

  void _deleteScene() {
    final project = _currentProject;
    final name = _editingSceneName;
    if (project == null || name == null || project.scenes.length < 2) return;
    project.scenes.remove(name);
    if (project.defaultSceneName == name) project.defaultSceneName = project.scenes.keys.first;
    _editingSceneName = null;
    _openScene(project.defaultSceneName);
    _notify('Deleted scene "$name"');
  }

  Widget? _buildSceneMenu(BuildContext ctx) {
    final project = _currentProject;
    if (project == null) return null;
    final current = _editingSceneName ?? project.defaultSceneName;
    return PopupMenuButton<String>(
      tooltip: 'Scenes / levels',
      color: EmberTheme.surfaceCard,
      onSelected: (v) {
        switch (v) {
          case '\u0000new':
            _newScene(ctx);
          case '\u0000start':
            _setStartScene();
          case '\u0000delete':
            _deleteScene();
          default:
            _openScene(v);
        }
      },
      itemBuilder: (_) => [
        for (final name in project.scenes.keys)
          PopupMenuItem(
            value: name,
            child: Text(
              '${name == current ? '● ' : '   '}$name${name == project.defaultSceneName ? '  (start)' : ''}',
              style: const TextStyle(fontSize: 11),
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: '\u0000new',
          child: Text('+ New scene…', style: TextStyle(fontSize: 11)),
        ),
        const PopupMenuItem(
          value: '\u0000start',
          child: Text('Set as start scene', style: TextStyle(fontSize: 11)),
        ),
        if (project.scenes.length > 1)
          const PopupMenuItem(
            value: '\u0000delete',
            child: Text('Delete this scene', style: TextStyle(fontSize: 11)),
          ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              current,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: EmberTheme.textSecondary, fontSize: 11, fontWeight: FontWeight.w500),
            ),
          ),
          // Flexible too: on a crowded top bar everything shrinks instead of overflowing
          const Flexible(child: Icon(Icons.arrow_drop_down, size: 16, color: EmberTheme.textSecondary)),
        ],
      ),
    );
  }

  void _onOpenProject(EmberProject project) {
    _engine.stop();
    // Sprites resolve against the project folder (template art falls back to the engine bundle).
    EmberAssets.instance.root = ProjectStorage.hasDiskLocation(project) ? project.path : null;
    // Not awaited: until it is read, Play starts saved values at their
    // starting value and takes the saved ones once SaveData.ready completes.
    SaveData.instance.open(SaveData.editorName(project.name));
    // Before the scene loads, so its Script Components find their .ember scripts
    EmberScripts.instance.loadAll(project.scripts);
    LogicFiles.syncAll(project);
    _engine.sceneLibrary = _sceneLibrary;
    setState(() {
      _currentProject = project;
      _editingSceneName = project.scenes.containsKey(project.defaultSceneName)
          ? project.defaultSceneName
          : (project.scenes.isEmpty ? project.defaultSceneName : project.scenes.keys.first);
      final targetMode = project.renderPipeline == RenderPipelineMode.twoD ? EngineMode.twoD : EngineMode.threeD;
      _engine.preserveSceneOnModeSwitch = false;
      _engine.setMode(targetMode);
      _engine.loadScene(project.activeScene);
      EditorHistory.instance.clear(); // steps from another project must not apply here
      LogicHistory.instance.clear();
      _engine.preserveSceneOnModeSwitch = true;
      _screenMode = EditorScreenMode.editor;
    });
    ProjectSession.instance.begin(project, content: _currentContent);

    if (ProjectStorage.hasDiskLocation(project)) {
      _rememberRecent(project);
      _offerRecovery(project);
    } else {
      // Brand-new project: give it a folder on disk right away (in the background).
      _saveProject(quiet: true).then((p) {
        if (p != null && ProjectStorage.hasDiskLocation(p)) {
          _notify('Created project folder ${p.path}');
        }
      });
    }
  }

  void _openCommandPalette(BuildContext ctx) {
    showDialog(
      context: ctx,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (dialogCtx) => CommandPaletteDialog(
        engine: _engine,
        onToggleHierarchy: () => setState(() => _showHierarchy = !_showHierarchy),
        onToggleInspector: () => setState(() => _showInspector = !_showInspector),
        onToggleBottomDrawer: () => setState(() => _isBottomDrawerExpanded = !_isBottomDrawerExpanded),
        onToggleZenMode: _toggleZenMode,
        onToggleTouchControls: () => setState(() => _showVirtualJoystick = !_showVirtualJoystick),
        onUndo: _undo,
        onRedo: _redo,
        onSwitchWorkspace: _setWorkspace,
        onOpenProjectSettings: _currentProject == null ? null : _openProjectSettings,
      ),
    );
  }

  Future<void> _openProjectSettings() async {
    final project = _currentProject;
    final ctx = _navigatorKey.currentContext;
    if (project == null || ctx == null) return;
    if (await ProjectSettingsDialog.show(ctx, project)) {
      ProjectSession.instance.refresh(); // shows the unsaved dot; Ctrl+S saves the settings
      _notify('Project settings changed: save to keep them');
    }
  }

  void _toggleZenMode() {
    setState(() {
      _isZenMode = !_isZenMode;
      if (_isZenMode) {
        _showHierarchy = false;
        _showInspector = false;
        _isBottomDrawerExpanded = false;
      } else {
        _showHierarchy = true;
        _showInspector = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ember Engine',
      scaffoldMessengerKey: _messengerKey,
      debugShowCheckedModeBanner: false,
      theme: EmberTheme.darkTheme,
      navigatorKey: _navigatorKey,
      // Shortcuts sit above the navigator, so they work wherever the focus is
      // (even after clicking out of a text field, when no widget has focus).
      builder: (context, child) => _screenMode == EditorScreenMode.editor
          ? EditorShortcutsWrapper(
              engine: _engine,
              onOpenCommandPalette: () {
                final ctx = _navigatorKey.currentContext;
                if (ctx != null) _openCommandPalette(ctx);
              },
              onToggleHierarchy: () => setState(() => _showHierarchy = !_showHierarchy),
              onToggleInspector: () => setState(() => _showInspector = !_showInspector),
              onToggleBottomDrawer: () => setState(() => _isBottomDrawerExpanded = !_isBottomDrawerExpanded),
              onToggleZenMode: _toggleZenMode,
              onSave: _saveProject,
              onSwitchWorkspace: _setWorkspace,
              onUndo: _undo,
              onRedo: _redo,
              child: child!,
            )
          : child!,
      home: Builder(
        builder: (appContext) {
          if (_screenMode == EditorScreenMode.launcher) {
            return ProjectLauncherScreen(onOpenProject: _onOpenProject);
          }

          return Scaffold(
            backgroundColor: EmberTheme.surfaceCanvas,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Top Bar (40px)
                EditorTopBar(
                  engine: _engine,
                  onOpenCommandPalette: () => _openCommandPalette(appContext),
                  onToggleZenMode: _toggleZenMode,
                  onToggleVirtualJoystick: () => setState(() => _showVirtualJoystick = !_showVirtualJoystick),
                  showVirtualJoystick: _showVirtualJoystick,
                  showHierarchy: _showHierarchy,
                  showInspector: _showInspector,
                  onToggleHierarchy: () => setState(() => _showHierarchy = !_showHierarchy),
                  onToggleInspector: () => setState(() => _showInspector = !_showInspector),
                  onOpenProjectHub: _leaveToHub,
                  hasUnsavedChanges: ProjectSession.instance.isDirty,
                  onOpenDoctor: () => EmberDoctorDialog.show(
                    appContext,
                    project: _currentProject,
                    content: _currentProject == null ? null : _currentContent,
                    hasUnsavedChanges: () {
                      ProjectSession.instance.refresh();
                      return ProjectSession.instance.isDirty;
                    },
                    onOpenScript: (file) {
                      _setWorkspace(1);
                      ScriptWorkspaceController.instance.open(file);
                    },
                    onSave: () async => _saveProject(),
                    onOpenSettings: _openProjectSettings,
                  ),
                  onSaveScene: _saveProject,
                  onExportGame: ProjectStorage.isSupported
                      ? () => ExportGameDialog.show(appContext, prepareProject: _saveProject, project: _currentProject)
                      : null,
                  sceneSelector: _buildSceneMenu(appContext),
                  workspaceSwitch: _workspaceSwitch(appContext),
                  onUndo: _undo,
                  onRedo: _redo,
                  canUndo: EditorHistory.instance.canUndo,
                  canRedo: EditorHistory.instance.canRedo,
                ),

                // 2. Middle: Scene workspace (Hierarchy + Viewport + Inspector) or the
                // Script workspace. Both stay alive so switching keeps their state.
                Expanded(
                  child: IndexedStack(
                    index: _workspace,
                    sizing: StackFit.expand,
                    children: [
                      EmberPanelScope(
                        hierarchyWidth: _hierarchyWidth,
                        inspectorWidth: _inspectorWidth,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Left Shelf: Hierarchy
                            if (_showHierarchy) ...[
                              HierarchyPanel(engine: _engine),
                              EmberResizeHandle(
                                axis: Axis.vertical,
                                semanticLabel: 'Resize hierarchy panel',
                                accentColor: EmberTheme.modeAccent(_engine.mode == EngineMode.twoD),
                                onDelta: (delta) => setState(
                                  () => _hierarchyWidth = (_hierarchyWidth + delta).clamp(180.0, 420.0),
                                ),
                                onReset: () => setState(() => _hierarchyWidth = 240.0),
                              ),
                            ],

                            // Central Viewport Canvas + Virtual Joystick
                            Expanded(
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: ViewportContainer(
                                      engine: _engine,
                                      isZenMode: _isZenMode,
                                      onExitZenMode: _isZenMode ? _toggleZenMode : null,
                                    ),
                                  ),
                                  // The game's own touch controls, to try them while playing
                                  if (_showVirtualJoystick)
                                    Positioned.fill(
                                      child: TouchControlsOverlay(
                                        layout: _currentProject?.game.touchLayout ?? TouchLayout.classic(),
                                      ),
                                    ),
                                ],
                              ),
                            ),

                            // Right Shelf: Inspector
                            if (_showInspector) ...[
                              EmberResizeHandle(
                                axis: Axis.vertical,
                                semanticLabel: 'Resize inspector panel',
                                accentColor: EmberTheme.modeAccent(_engine.mode == EngineMode.twoD),
                                onDelta: (delta) => setState(
                                  () => _inspectorWidth = (_inspectorWidth - delta).clamp(240.0, 480.0),
                                ),
                                onReset: () => setState(() => _inspectorWidth = 300.0),
                              ),
                              InspectorPanel(engine: _engine),
                            ],
                          ],
                        ),
                      ),
                      ScriptWorkspace(
                        engine: _engine,
                        project: _currentProject,
                        onSaveProject: () async => _saveProject(quiet: false),
                      ),
                    ],
                  ),
                ),

                // 3. Bottom Console, Asset, Tilemap & Script Drawer
                BottomDrawer(
                  engine: _engine,
                  project: _currentProject,
                  isExpanded: _isBottomDrawerExpanded,
                  onToggleExpand: () => setState(() => _isBottomDrawerExpanded = !_isBottomDrawerExpanded),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
