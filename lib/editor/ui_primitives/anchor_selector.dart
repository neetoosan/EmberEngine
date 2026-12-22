import 'package:flutter/material.dart';
import '../../core/transform2d.dart';
import '../theme/ember_theme.dart';

/// Minimalist, space-saving 3x3 anchor picker designed specifically for 2D / Flame anchors.
class FlameAnchorSelector extends StatelessWidget {
  final EmberAnchor currentAnchor;
  final ValueChanged<EmberAnchor> onSelected;

  const FlameAnchorSelector({
    super.key,
    required this.currentAnchor,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: EmberTheme.surfaceInput,
        borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
        border: Border.all(color: EmberTheme.borderSubtle),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildRow([EmberAnchor.topLeft, EmberAnchor.topCenter, EmberAnchor.topRight]),
          const SizedBox(height: 3),
          _buildRow([EmberAnchor.centerLeft, EmberAnchor.center, EmberAnchor.centerRight]),
          const SizedBox(height: 3),
          _buildRow([EmberAnchor.bottomLeft, EmberAnchor.bottomCenter, EmberAnchor.bottomRight]),
        ],
      ),
    );
  }

  Widget _buildRow(List<EmberAnchor> anchors) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: anchors.map((anchor) {
        return _AnchorCell(
          anchor: anchor,
          isSelected: anchor == currentAnchor,
          isCenter: anchor == EmberAnchor.center,
          onTap: () => onSelected(anchor),
        );
      }).toList(),
    );
  }
}

class _AnchorCell extends StatefulWidget {
  final EmberAnchor anchor;
  final bool isSelected;
  final bool isCenter;
  final VoidCallback onTap;

  const _AnchorCell({
    required this.anchor,
    required this.isSelected,
    required this.isCenter,
    required this.onTap,
  });

  @override
  State<_AnchorCell> createState() => _AnchorCellState();
}

class _AnchorCellState extends State<_AnchorCell> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.isSelected
        ? EmberTheme.accentFlame
        : (_hovered ? EmberTheme.textSecondary : EmberTheme.borderHighlight);

    return Tooltip(
      message: widget.anchor.displayName,
      child: Semantics(
        button: true,
        selected: widget.isSelected,
        label: 'Anchor ${widget.anchor.displayName}',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              width: 14,
              height: 14,
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2.5),
                border: widget.isCenter && !widget.isSelected
                    ? Border.all(color: EmberTheme.textMuted, width: 1)
                    : null,
                boxShadow: widget.isSelected
                    ? [
                        BoxShadow(
                          color: EmberTheme.accentFlame.withValues(alpha: 0.45),
                          blurRadius: 6,
                        ),
                      ]
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
