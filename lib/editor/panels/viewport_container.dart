import 'package:flutter/material.dart';
import '../../core/engine_loop.dart';
import '../../core/event_bus.dart';
import '../../core/mouse_lock.dart';
import '../../subsystems/three_d/viewport3d.dart';
import '../../subsystems/two_d/flame_viewport.dart';
import '../theme/ember_theme.dart';

/// Central Adaptive Viewport Canvas.
///
/// Seamlessly swaps between Flame's 2D game canvas and the high-throughput 3D viewport
/// based on [engine.mode]. While a running game wants the mouse captured
/// (first-person mouse-look), a click captures it; until then the game waits
/// behind a "Click to play" note.
class ViewportContainer extends StatelessWidget {
  final EmberEngine engine;
  final bool isZenMode;
  final VoidCallback? onExitZenMode;

  const ViewportContainer({
    super.key,
    required this.engine,
    this.isZenMode = false,
    this.onExitZenMode,
  });

  @override
  Widget build(BuildContext context) {
    final is2D = engine.mode == EngineMode.twoD;
    final playState = engine.playState;
    final isPlaying = playState == PlayState.playing;
    final isPaused = playState == PlayState.paused;
    final isSimLive = isPlaying || isPaused;
    final simTint = isPlaying ? EmberTheme.playModeTint : EmberTheme.pauseModeTint;

    return Container(
      color: EmberTheme.surfaceCanvas,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (engine.playState == PlayState.playing && MouseLock.wanted && !MouseLock.locked) MouseLock.lock();
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            is2D ? FlameViewportWidget(engine: engine) : Viewport3DWidget(engine: engine),

            // Non-interactive Play / Pause perimeter framing
            if (isSimLive)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: simTint, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: simTint.withValues(alpha: 0.16),
                          blurRadius: 10,
                          spreadRadius: -2,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Top-center floating simulation status pill
            if (isSimLive)
              Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _SimStatusPill(
                    isPlaying: isPlaying,
                    tint: simTint,
                    onStop: () => engine.stop(),
                  ),
                ),
              ),

            // Top-right Zen Mode exit pill (offset below 3D gizmo pill in edit mode)
            if (isZenMode)
              Positioned(
                top: (!is2D && !isSimLive) ? 48 : 12,
                right: 12,
                child: _ZenExitPill(onExit: onExitZenMode),
              ),

            ValueListenableBuilder<int>(
              valueListenable: engine.frame,
              builder: (context, _, _) => engine.waitingForMouse ? _ClickToPlay(is2D: is2D) : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

class _SimStatusPill extends StatelessWidget {
  final bool isPlaying;
  final Color tint;
  final VoidCallback onStop;

  const _SimStatusPill({
    required this.isPlaying,
    required this.tint,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      padding: const EdgeInsets.only(left: 10, right: 4),
      decoration: BoxDecoration(
        color: EmberTheme.surfaceElevated.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: tint.withValues(alpha: 0.75), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: tint,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: tint.withValues(alpha: 0.65),
                  blurRadius: 5,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            isPlaying ? 'PLAYING' : 'PAUSED',
            style: EmberTheme.monoSmallStyle.copyWith(
              color: tint,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(width: 6),
          Container(width: 1, height: 12, color: EmberTheme.borderMedium),
          const SizedBox(width: 2),
          Tooltip(
            message: 'Stop & Reset Scene',
            child: InkWell(
              onTap: onStop,
              borderRadius: BorderRadius.circular(10),
              child: const SizedBox(
                width: 20,
                height: 20,
                child: Icon(Icons.stop_rounded, size: 14, color: EmberTheme.accentRed),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ZenExitPill extends StatefulWidget {
  final VoidCallback? onExit;

  const _ZenExitPill({this.onExit});

  @override
  State<_ZenExitPill> createState() => _ZenExitPillState();
}

class _ZenExitPillState extends State<_ZenExitPill> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onExit,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: EmberTheme.surfaceElevated.withValues(alpha: _hovered ? 0.96 : 0.78),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: _hovered ? EmberTheme.borderHighlight : EmberTheme.borderMedium,
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.fullscreen_exit,
                size: 13,
                color: _hovered ? EmberTheme.textPrimary : EmberTheme.textSecondary,
              ),
              const SizedBox(width: 5),
              Text(
                'Zen Mode · Exit',
                style: EmberTheme.labelStyle.copyWith(
                  fontSize: 10.5,
                  color: _hovered ? EmberTheme.textPrimary : EmberTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClickToPlay extends StatelessWidget {
  final bool is2D;

  const _ClickToPlay({required this.is2D});

  @override
  Widget build(BuildContext context) {
    final accent = EmberTheme.modeAccent(is2D);
    return IgnorePointer(
      child: Container(
        color: EmberTheme.surfaceCanvas.withValues(alpha: 0.45),
        alignment: Alignment.center,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          decoration: BoxDecoration(
            color: EmberTheme.surfaceElevated.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(EmberTheme.radiusLg),
            border: Border.all(color: accent, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: accent.withValues(alpha: 0.16),
                blurRadius: 18,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.mouse_outlined, color: accent, size: 26),
              const SizedBox(height: 8),
              const Text(
                'Click to play',
                style: TextStyle(
                  color: EmberTheme.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: 3),
              const Text(
                'The mouse aims. Press Esc to free it.',
                style: TextStyle(color: EmberTheme.textSecondary, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
