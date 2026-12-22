import 'package:flutter/material.dart';
import '../../core/engine_loop.dart';
import '../../core/event_bus.dart';
import '../../core/scene_serializer.dart';
import '../theme/ember_theme.dart';
import '../ui_primitives/compact_controls.dart';
import '../ui_primitives/status_pill.dart';

/// 40px Elevated Header Top Bar for Ember Engine.
///
/// Organized into 3 responsive clusters (brand/workspace/scene, transport/mode/gizmos,
/// palette/history/file/panels/telemetry/actions) with a live Play/Pause accent underline.
class EditorTopBar extends StatelessWidget {
  final EmberEngine engine;
  final VoidCallback onOpenCommandPalette;
  final VoidCallback onToggleZenMode;
  final VoidCallback? onToggleVirtualJoystick;
  final bool showVirtualJoystick;
  final bool showHierarchy;
  final bool showInspector;
  final VoidCallback? onToggleHierarchy;
  final VoidCallback? onToggleInspector;
  final VoidCallback? onSaveScene;

  /// Shows a dot on the save button.
  final bool hasUnsavedChanges;
  final VoidCallback? onOpenProjectHub;
  final VoidCallback? onOpenDoctor;
  final VoidCallback? onExportGame;

  /// Replaces the plain scene name (e.g. a menu to switch levels).
  final Widget? sceneSelector;

  /// Scene | Script switch.
  final Widget? workspaceSwitch;

  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final bool canUndo;
  final bool canRedo;

  const EditorTopBar({
    super.key,
    required this.engine,
    required this.onOpenCommandPalette,
    required this.onToggleZenMode,
    this.onToggleVirtualJoystick,
    this.showVirtualJoystick = false,
    this.showHierarchy = true,
    this.showInspector = true,
    this.onToggleHierarchy,
    this.onToggleInspector,
    this.onSaveScene,
    this.hasUnsavedChanges = false,
    this.onOpenProjectHub,
    this.onOpenDoctor,
    this.onExportGame,
    this.sceneSelector,
    this.workspaceSwitch,
    this.onUndo,
    this.onRedo,
    this.canUndo = false,
    this.canRedo = false,
  });

  @override
  Widget build(BuildContext context) {
    final mode = engine.mode;
    final is2D = mode == EngineMode.twoD;
    final accent = EmberTheme.modeAccent(is2D);
    final playState = engine.playState;
    final isPlaying = playState == PlayState.playing;
    final isPaused = playState == PlayState.paused;
    final isSimLive = isPlaying || isPaused;
    final simAccent = isPlaying ? EmberTheme.playModeTint : EmberTheme.pauseModeTint;
    final screenWidth = MediaQuery.sizeOf(context).width;

    return Container(
      height: 40,
      decoration: const BoxDecoration(
        color: EmberTheme.surfaceElevated,
        border: Border(
          bottom: BorderSide(color: EmberTheme.borderMedium, width: 1),
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final avail = constraints.maxWidth;
                final showCtrlK = screenWidth >= 1400;
                final showTouch = onToggleVirtualJoystick != null && screenWidth >= 1650;
                final showStatusPill = avail >= 1160;
                final showPower = avail >= 980;
                final showWorkspace = avail >= 920;

                final brandAndSwitch = _buildBrandAndWorkspace(is2D, showWorkspace: showWorkspace);
                final scenePill = _buildScenePill();
                final centerCluster = _buildCenterCluster(is2D, playState, accent);
                final rightCluster = _buildRightCluster(
                  is2D: is2D,
                  accent: accent,
                  showCtrlK: showCtrlK,
                  showTouch: showTouch,
                  showStatusPill: showStatusPill,
                  showPower: showPower,
                );

                return Row(
                  children: [
                    brandAndSwitch,
                    const SizedBox(width: 6),
                    Flexible(
                      flex: 6,
                      child: scenePill,
                    ),
                    const Spacer(),
                    const SizedBox(width: 6),
                    centerCluster,
                    const SizedBox(width: 6),
                    const Spacer(),
                    rightCluster,
                  ],
                );
              },
            ),
          ),

          // Live simulation 1.5px bottom accent line
          if (isSimLive)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 1.5,
                  color: simAccent,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBrandAndWorkspace(bool is2D, {required bool showWorkspace}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Brand Mark
        InkWell(
          onTap: onOpenProjectHub,
          borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
          child: Tooltip(
            message: 'Project Hub / Switch Project',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: is2D
                            ? [EmberTheme.accentFlame, const Color(0xFF00B4D8)]
                            : [EmberTheme.accentEmber, const Color(0xFF8B5CF6)],
                      ),
                      borderRadius: BorderRadius.circular(EmberTheme.radiusSm + 1),
                    ),
                    child: Icon(
                      Icons.local_fire_department,
                      size: 14,
                      color: is2D ? EmberTheme.textDark : Colors.white,
                    ),
                  ),
                  const SizedBox(width: 7),
                  const Text(
                    'EMBER',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        _vDivider(),

        if (workspaceSwitch != null && showWorkspace) workspaceSwitch!,
      ],
    );
  }

  Widget _buildScenePill() {
    return Container(
      height: 26,
      constraints: const BoxConstraints(maxWidth: 190),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: EmberTheme.surfaceInput,
        borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
        border: Border.all(color: EmberTheme.borderSubtle),
      ),
      alignment: Alignment.centerLeft,
      child: sceneSelector ??
          Text(
            engine.activeScene.name,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: EmberTheme.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
    );
  }

  Widget _buildCenterCluster(bool is2D, PlayState playState, Color accent) {
    final isPlaying = playState == PlayState.playing;
    final isPaused = playState == PlayState.paused;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Transport Controls (Play/Pause, Step, Stop)
        Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: EmberTheme.surfaceInput,
            borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
            border: Border.all(
              color: isPlaying
                  ? EmberTheme.playModeTint.withValues(alpha: 0.45)
                  : (isPaused ? EmberTheme.pauseModeTint.withValues(alpha: 0.45) : EmberTheme.borderSubtle),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildTransportBtn(
                icon: isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                tooltip: isPlaying ? 'Pause Simulation' : 'Play Simulation',
                color: isPlaying ? EmberTheme.pauseModeTint : EmberTheme.playModeTint,
                isActive: isPlaying || isPaused,
                onPressed: () {
                  if (isPlaying) {
                    engine.pause();
                  } else {
                    engine.play();
                  }
                },
              ),
              const SizedBox(width: 2),
              _buildTransportBtn(
                icon: Icons.skip_next_rounded,
                tooltip: 'Step 1 Frame',
                color: EmberTheme.textSecondary,
                isActive: false,
                onPressed: () => engine.step(),
              ),
              const SizedBox(width: 2),
              _buildTransportBtn(
                icon: Icons.stop_rounded,
                tooltip: 'Stop & Reset Scene',
                color: playState != PlayState.stopped ? EmberTheme.accentRed : EmberTheme.textMuted,
                isActive: playState != PlayState.stopped,
                onPressed: playState != PlayState.stopped ? () => engine.stop() : null,
              ),
            ],
          ),
        ),

        const SizedBox(width: 8),

        // 2D / 3D Mode Switcher
        Container(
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
              _buildModeBtn(
                label: '2D (Flame)',
                isSelected: is2D,
                accentColor: EmberTheme.accentFlame,
                onPressed: () => engine.setMode(EngineMode.twoD),
              ),
              const SizedBox(width: 2),
              _buildModeBtn(
                label: '3D Native',
                isSelected: !is2D,
                accentColor: EmberTheme.accentEmber,
                onPressed: () => engine.setMode(EngineMode.threeD),
              ),
            ],
          ),
        ),

        // 3D Gizmos (W, E, R)
        if (!is2D) ...[
          const SizedBox(width: 8),
          Container(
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
                _buildGizmoBtn('W', Icons.open_with, GizmoType.translate, 'Translate (W)', accent),
                const SizedBox(width: 2),
                _buildGizmoBtn('E', Icons.rotate_right, GizmoType.rotate, 'Rotate (E)', accent),
                const SizedBox(width: 2),
                _buildGizmoBtn('R', Icons.aspect_ratio, GizmoType.scale, 'Scale (R)', accent),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRightCluster({
    required bool is2D,
    required Color accent,
    required bool showCtrlK,
    required bool showTouch,
    required bool showStatusPill,
    required bool showPower,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Command Palette Pill
        Tooltip(
          message: 'Command Palette (Ctrl+K)',
          child: InkWell(
            onTap: onOpenCommandPalette,
            borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
            child: Container(
              height: 26,
              padding: EdgeInsets.symmetric(horizontal: showCtrlK ? 8 : 6),
              decoration: BoxDecoration(
                color: EmberTheme.surfaceInput,
                borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
                border: Border.all(color: EmberTheme.borderSubtle),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.search, size: 13, color: EmberTheme.textSecondary),
                  if (showCtrlK) ...[
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: EmberTheme.surfaceCard,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(color: EmberTheme.borderSubtle),
                      ),
                      child: const Text(
                        'Ctrl+K',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontFamily: 'monospace',
                          color: EmberTheme.textMuted,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),

        const SizedBox(width: 6),

        // Undo / Redo (kept as IconButton to preserve widget test contracts)
        if (onUndo != null) ...[
          Tooltip(
            message: 'Undo (Ctrl+Z)',
            child: IconButton(
              key: const ValueKey('undo-button'),
              icon: Icon(
                Icons.undo,
                size: 15,
                color: canUndo ? EmberTheme.textSecondary : EmberTheme.textMuted.withValues(alpha: 0.4),
              ),
              onPressed: canUndo ? onUndo : null,
              style: _compactIconButtonStyle(),
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              padding: EdgeInsets.zero,
            ),
          ),
          Tooltip(
            message: 'Redo (Ctrl+Y)',
            child: IconButton(
              key: const ValueKey('redo-button'),
              icon: Icon(
                Icons.redo,
                size: 15,
                color: canRedo ? EmberTheme.textSecondary : EmberTheme.textMuted.withValues(alpha: 0.4),
              ),
              onPressed: canRedo ? onRedo : null,
              style: _compactIconButtonStyle(),
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              padding: EdgeInsets.zero,
            ),
          ),
          const SizedBox(width: 2),
        ],

        // Save Project Button (kept as IconButton + Badge descendant)
        Tooltip(
          message: hasUnsavedChanges
              ? 'Save Project (Ctrl+S) — unsaved changes'
              : 'Save Project (Ctrl+S) — all changes saved',
          child: IconButton(
            key: const ValueKey('save-button'),
            icon: Badge(
              isLabelVisible: hasUnsavedChanges,
              smallSize: 7,
              backgroundColor: EmberTheme.accentEmber,
              child: const Icon(Icons.save_outlined, size: 15, color: EmberTheme.textSecondary),
            ),
            onPressed: onSaveScene ??
                () {
                  final jsonStr = SceneSerializer.saveSceneToJson(engine.activeScene);
                  engine.log('Saved Scene "${engine.activeScene.name}" (${jsonStr.length} chars)', source: 'Serializer');
                },
            style: _compactIconButtonStyle(),
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            padding: EdgeInsets.zero,
          ),
        ),

        // Export standalone game
        if (onExportGame != null)
          EmberIconButton(
            icon: Icons.ios_share,
            tooltip: 'Export Game (standalone build)',
            onPressed: onExportGame,
            size: 26,
            iconSize: 14,
          ),

        // Panel Visibility Toggles
        if (onToggleHierarchy != null || onToggleInspector != null) ...[
          _vDivider(margin: 6),
          if (onToggleHierarchy != null)
            EmberIconButton(
              icon: Icons.view_sidebar_outlined,
              tooltip: showHierarchy ? 'Hide Hierarchy (Ctrl+B)' : 'Show Hierarchy (Ctrl+B)',
              isActive: showHierarchy,
              isToggle: true,
              activeColor: accent,
              onPressed: onToggleHierarchy,
              size: 26,
              iconSize: 15,
            ),
          if (onToggleInspector != null) ...[
            const SizedBox(width: 2),
            Transform.flip(
              flipX: true,
              child: EmberIconButton(
                icon: Icons.view_sidebar_outlined,
                tooltip: showInspector ? 'Hide Inspector (Ctrl+I)' : 'Show Inspector (Ctrl+I)',
                isActive: showInspector,
                isToggle: true,
                activeColor: accent,
                onPressed: onToggleInspector,
                size: 26,
                iconSize: 15,
              ),
            ),
          ],
        ],

        // Virtual Touch Controls Toggle
        if (showTouch) ...[
          const SizedBox(width: 2),
          EmberIconButton(
            icon: Icons.sports_esports_outlined,
            tooltip: showVirtualJoystick ? 'Hide Touch Controls' : 'Show Virtual Touch Controls',
            isActive: showVirtualJoystick,
            isToggle: true,
            activeColor: EmberTheme.accentFlame,
            color: EmberTheme.textMuted,
            onPressed: onToggleVirtualJoystick,
            size: 26,
            iconSize: 15,
          ),
        ],

        // Power Mode Toggle
        if (showPower) ...[
          const SizedBox(width: 2),
          EmberIconButton(
            icon: engine.powerMode == PowerMode.batterySaver30 ? Icons.battery_saver : Icons.bolt,
            tooltip: switch (engine.powerMode) {
              PowerMode.performance60 => 'Power Mode: Performance (60 FPS) — click to cycle',
              PowerMode.batterySaver30 => 'Power Mode: Battery Saver (30 FPS) — click to cycle',
              PowerMode.uncapped => 'Power Mode: Uncapped — click to cycle',
            },
            isActive: engine.powerMode == PowerMode.batterySaver30,
            isToggle: false,
            activeColor: EmberTheme.accentAmber,
            color: EmberTheme.accentGreen,
            size: 26,
            iconSize: 15,
            onPressed: () {
              final nextMode = engine.powerMode == PowerMode.performance60
                  ? PowerMode.batterySaver30
                  : (engine.powerMode == PowerMode.batterySaver30 ? PowerMode.uncapped : PowerMode.performance60);
              engine.setPowerMode(nextMode);
            },
          ),
        ],

        // Performance Status Pill
        if (showStatusPill) ...[
          const SizedBox(width: 6),
          StatusPill(
            fps: engine.fps,
            frameTimeMs: engine.frameTimeMs,
            modeName: is2D ? '2D' : '3D',
            entityCount: engine.entityCount,
            accentColor: accent,
          ),
        ],

        const SizedBox(width: 6),

        // Zen Mode Button
        EmberIconButton(
          icon: Icons.fullscreen,
          tooltip: 'Zen Mode (Tab)',
          onPressed: onToggleZenMode,
          size: 26,
          iconSize: 16,
        ),

        if (onOpenDoctor != null) ...[
          const SizedBox(width: 2),
          EmberIconButton(
            icon: Icons.health_and_safety_outlined,
            tooltip: 'Ember Doctor & Build Diagnostics',
            color: EmberTheme.accentGreen,
            onPressed: onOpenDoctor,
            size: 26,
            iconSize: 15,
          ),
        ],

        if (onOpenProjectHub != null) ...[
          const SizedBox(width: 2),
          EmberIconButton(
            icon: Icons.home_outlined,
            tooltip: 'Project Hub',
            onPressed: onOpenProjectHub,
            size: 26,
            iconSize: 15,
          ),
        ],
      ],
    );
  }

  ButtonStyle _compactIconButtonStyle() {
    return IconButton.styleFrom(
      hoverColor: EmberTheme.surfaceHover,
      highlightColor: EmberTheme.surfaceActive,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
      ),
      minimumSize: const Size(26, 26),
      fixedSize: const Size(26, 26),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }

  Widget _vDivider({double margin = 8}) {
    return Container(
      width: 1,
      height: 16,
      margin: EdgeInsets.symmetric(horizontal: margin),
      color: EmberTheme.borderMedium,
    );
  }

  Widget _buildTransportBtn({
    required IconData icon,
    required String tooltip,
    required Color color,
    required bool isActive,
    required VoidCallback? onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(EmberTheme.radiusSm - 1),
        hoverColor: EmberTheme.surfaceHover,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 24,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isActive ? color.withValues(alpha: 0.22) : Colors.transparent,
            borderRadius: BorderRadius.circular(EmberTheme.radiusSm - 1),
            border: isActive ? Border.all(color: color.withValues(alpha: 0.55), width: 1) : null,
          ),
          child: Icon(
            icon,
            size: 15,
            color: onPressed == null ? EmberTheme.textMuted.withValues(alpha: 0.5) : color,
          ),
        ),
      ),
    );
  }

  Widget _buildModeBtn({
    required String label,
    required bool isSelected,
    required Color accentColor,
    required VoidCallback onPressed,
  }) {
    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(EmberTheme.radiusSm - 1),
        hoverColor: EmberTheme.surfaceHover,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? accentColor.withValues(alpha: 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(EmberTheme.radiusSm - 1),
            border: isSelected ? Border.all(color: accentColor.withValues(alpha: 0.8), width: 1) : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: isSelected ? accentColor : EmberTheme.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGizmoBtn(String keyLabel, IconData icon, GizmoType gizmo, String tooltip, Color accent) {
    final isSelected = engine.activeGizmo == gizmo;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: isSelected,
        inMutuallyExclusiveGroup: true,
        label: tooltip,
        child: InkWell(
          onTap: () => engine.setGizmo(gizmo),
          borderRadius: BorderRadius.circular(EmberTheme.radiusSm - 1),
          hoverColor: EmberTheme.surfaceHover,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: isSelected ? EmberTheme.accentEmberFill : Colors.transparent,
              borderRadius: BorderRadius.circular(EmberTheme.radiusSm - 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 12, color: isSelected ? Colors.white : EmberTheme.textSecondary),
                const SizedBox(width: 3),
                Text(
                  keyLabel,
                  style: EmberTheme.monoSmallStyle.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? Colors.white : EmberTheme.textMuted,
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
