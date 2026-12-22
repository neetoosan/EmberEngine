import 'package:flutter/material.dart';
import '../theme/ember_theme.dart';
import 'compact_controls.dart';

/// Ultra-thin, minimalist accordion header and collapsible body for component cards.
class CompactAccordion extends StatefulWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final bool isInitiallyExpanded;
  final bool isEnabled;
  final ValueChanged<bool>? onEnableChanged;
  final VoidCallback? onRemove;

  const CompactAccordion({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.isInitiallyExpanded = true,
    this.isEnabled = true,
    this.onEnableChanged,
    this.onRemove,
  });

  @override
  State<CompactAccordion> createState() => _CompactAccordionState();
}

class _CompactAccordionState extends State<CompactAccordion> {
  late bool _isExpanded;
  bool _headerHovered = false;
  bool _removeHovered = false;

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.isInitiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: EmberTheme.surfaceCard,
        borderRadius: BorderRadius.circular(EmberTheme.radiusMd),
        border: Border.all(
          color: _headerHovered
              ? EmberTheme.borderHighlight
              : EmberTheme.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Bar
          MouseRegion(
            onEnter: (_) => setState(() => _headerHovered = true),
            onExit: (_) => setState(() => _headerHovered = false),
            child: InkWell(
              onTap: () => setState(() => _isExpanded = !_isExpanded),
              borderRadius: BorderRadius.vertical(
                top: const Radius.circular(EmberTheme.radiusMd - 1),
                bottom: _isExpanded
                    ? Radius.zero
                    : const Radius.circular(EmberTheme.radiusMd - 1),
              ),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: _headerHovered
                      ? EmberTheme.surfaceHover
                      : EmberTheme.surfaceElevated,
                  borderRadius: BorderRadius.vertical(
                    top: const Radius.circular(EmberTheme.radiusMd - 1),
                    bottom: _isExpanded
                        ? Radius.zero
                        : const Radius.circular(EmberTheme.radiusMd - 1),
                  ),
                ),
                child: Row(
                  children: [
                    AnimatedRotation(
                      turns: _isExpanded ? 0.25 : 0.0,
                      duration: const Duration(milliseconds: 140),
                      curve: Curves.easeOutCubic,
                      child: const Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: EmberTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      widget.icon,
                      size: 13,
                      color: widget.isEnabled
                          ? EmberTheme.textSecondary
                          : EmberTheme.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 120),
                        opacity: widget.isEnabled ? 1.0 : 0.55,
                        child: Text(
                          widget.title,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: EmberTheme.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (widget.onEnableChanged != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: EmberCheckbox(
                          value: widget.isEnabled,
                          onChanged: widget.onEnableChanged,
                          tooltip: widget.isEnabled
                              ? 'Disable ${widget.title}'
                              : 'Enable ${widget.title}',
                        ),
                      ),
                    if (widget.onRemove != null)
                      Tooltip(
                        message: 'Remove component',
                        child: MouseRegion(
                          onEnter: (_) => setState(() => _removeHovered = true),
                          onExit: (_) => setState(() => _removeHovered = false),
                          child: InkWell(
                            onTap: widget.onRemove,
                            borderRadius: BorderRadius.circular(3),
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                color: _removeHovered
                                    ? EmberTheme.accentRed.withValues(alpha: 0.16)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Icon(
                                Icons.close_rounded,
                                size: 12,
                                color: _removeHovered
                                    ? EmberTheme.accentRed
                                    : EmberTheme.textMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

          // Collapsible Body
          if (_isExpanded) ...[
            const Divider(color: EmberTheme.borderSubtle, height: 1),
            Padding(
              padding: const EdgeInsets.all(8),
              child: widget.child,
            ),
          ],
        ],
      ),
    );
  }
}
