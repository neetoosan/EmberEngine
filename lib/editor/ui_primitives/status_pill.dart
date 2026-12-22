import 'package:flutter/material.dart';
import '../theme/ember_theme.dart';

/// Sleek glassmorphism status pill for displaying stats in HUD and Top Bar.
class StatusPill extends StatelessWidget {
  final double fps;
  final double frameTimeMs;
  final String modeName;
  final int entityCount;
  final Color? accentColor;

  const StatusPill({
    super.key,
    required this.fps,
    required this.frameTimeMs,
    required this.modeName,
    required this.entityCount,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    final accent = accentColor ?? EmberTheme.accentEmber;
    final dotColor = fps >= 55
        ? EmberTheme.accentGreen
        : (fps >= 30 ? EmberTheme.accentAmber : EmberTheme.accentRed);

    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: EmberTheme.surfaceInput,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: EmberTheme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Activity indicator dot
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: dotColor.withValues(alpha: 0.45),
                  blurRadius: 4,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),

          // FPS
          Text(
            '${fps.toInt()} FPS',
            style: EmberTheme.monoSmallStyle.copyWith(
              fontWeight: FontWeight.w700,
              color: EmberTheme.textPrimary,
            ),
          ),
          _divider(),

          // Frame Time
          Text(
            '${frameTimeMs.toStringAsFixed(1)}ms',
            style: EmberTheme.monoSmallStyle,
          ),
          _divider(),

          // Dimension Mode
          Text(
            modeName,
            style: EmberTheme.monoSmallStyle.copyWith(
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
          _divider(),

          // Entity Count
          Text(
            '$entityCount Ent',
            style: EmberTheme.monoSmallStyle,
          ),
        ],
      ),
    );
  }

  Widget _divider() {
    return Container(
      width: 1,
      height: 10,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: EmberTheme.borderMedium,
    );
  }
}
