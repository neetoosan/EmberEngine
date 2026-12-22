import 'package:flutter/material.dart';
import '../theme/ember_theme.dart';

/// Carries resizable side-shelf widths from [EmberEditorApp] down to
/// [HierarchyPanel] and [InspectorPanel] without breaking standalone tests.
class EmberPanelScope extends InheritedWidget {
  final double? hierarchyWidth;
  final double? inspectorWidth;

  const EmberPanelScope({
    super.key,
    this.hierarchyWidth,
    this.inspectorWidth,
    required super.child,
  });

  static EmberPanelScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<EmberPanelScope>();
  }

  @override
  bool updateShouldNotify(EmberPanelScope oldWidget) {
    return hierarchyWidth != oldWidget.hierarchyWidth ||
        inspectorWidth != oldWidget.inspectorWidth;
  }
}

/// Thin interactive drag divider for resizing side shelves or bottom drawers.
class EmberResizeHandle extends StatefulWidget {
  final Axis axis;
  final ValueChanged<double> onDelta;
  final VoidCallback? onReset;
  final Color? accentColor;
  final double hitSize;
  final String? semanticLabel;

  const EmberResizeHandle({
    super.key,
    required this.axis,
    required this.onDelta,
    this.onReset,
    this.accentColor,
    this.hitSize = 5,
    this.semanticLabel,
  });

  @override
  State<EmberResizeHandle> createState() => _EmberResizeHandleState();
}

class _EmberResizeHandleState extends State<EmberResizeHandle> {
  bool _hovered = false;
  bool _dragging = false;

  @override
  Widget build(BuildContext context) {
    final isHorizontalDrag = widget.axis == Axis.vertical;
    final active = _hovered || _dragging;
    final lineColor = active
        ? (widget.accentColor ?? EmberTheme.accentEmber)
        : EmberTheme.borderMedium;

    Widget bar = MouseRegion(
      cursor: isHorizontalDrag
          ? SystemMouseCursors.resizeColumn
          : SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: widget.onReset,
        onHorizontalDragStart: isHorizontalDrag
            ? (_) => setState(() => _dragging = true)
            : null,
        onHorizontalDragUpdate: isHorizontalDrag
            ? (d) => widget.onDelta(d.delta.dx)
            : null,
        onHorizontalDragEnd: isHorizontalDrag
            ? (_) => setState(() => _dragging = false)
            : null,
        onHorizontalDragCancel: isHorizontalDrag
            ? () => setState(() => _dragging = false)
            : null,
        onVerticalDragStart: !isHorizontalDrag
            ? (_) => setState(() => _dragging = true)
            : null,
        onVerticalDragUpdate: !isHorizontalDrag
            ? (d) => widget.onDelta(d.delta.dy)
            : null,
        onVerticalDragEnd: !isHorizontalDrag
            ? (_) => setState(() => _dragging = false)
            : null,
        onVerticalDragCancel: !isHorizontalDrag
            ? () => setState(() => _dragging = false)
            : null,
        child: SizedBox(
          width: isHorizontalDrag ? widget.hitSize : null,
          height: isHorizontalDrag ? null : widget.hitSize,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: isHorizontalDrag ? (active ? 2 : 1) : double.infinity,
              height: isHorizontalDrag ? double.infinity : (active ? 2 : 1),
              color: lineColor,
            ),
          ),
        ),
      ),
    );

    if (widget.semanticLabel != null) {
      bar = Semantics(label: widget.semanticLabel, child: bar);
    }
    return bar;
  }
}

/// Compact 30x16 animated toggle switch for dense inspector cards.
class EmberToggleSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;
  final String? semanticLabel;

  const EmberToggleSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.activeColor,
    this.semanticLabel,
  });

  @override
  State<EmberToggleSwitch> createState() => _EmberToggleSwitchState();
}

class _EmberToggleSwitchState extends State<EmberToggleSwitch> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final active = widget.activeColor ?? EmberTheme.accentEmber;
    final thumbColor = widget.value
        ? (active.computeLuminance() > 0.45 ? EmberTheme.textDark : Colors.white)
        : EmberTheme.textSecondary;
    final trackColor = widget.value
        ? active.withValues(alpha: enabled ? 0.9 : 0.45)
        : (_hovered && enabled
            ? EmberTheme.surfaceHover
            : EmberTheme.surfaceInput);
    final borderColor = _focused
        ? EmberTheme.textPrimary
        : (widget.value
            ? active
            : (_hovered && enabled
                ? EmberTheme.borderHighlight
                : EmberTheme.borderMedium));

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: FocusableActionDetector(
          enabled: enabled,
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onChanged?.call(!widget.value);
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? () => widget.onChanged!(!widget.value) : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              width: 30,
              height: 16,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderColor, width: _focused ? 2 : 1),
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                alignment: widget.value
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: thumbColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp 15x15 compact checkbox with hover border and smooth fill.
class EmberCheckbox extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;
  final String? tooltip;
  final String? semanticLabel;

  const EmberCheckbox({
    super.key,
    required this.value,
    this.onChanged,
    this.activeColor,
    this.tooltip,
    this.semanticLabel,
  });

  @override
  State<EmberCheckbox> createState() => _EmberCheckboxState();
}

class _EmberCheckboxState extends State<EmberCheckbox> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final active = widget.activeColor ?? EmberTheme.accentGreen;
    Widget box = Semantics(
      checked: widget.value,
      enabled: enabled,
      label: widget.semanticLabel ?? widget.tooltip,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: FocusableActionDetector(
          enabled: enabled,
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onChanged?.call(!widget.value);
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? () => widget.onChanged!(!widget.value) : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 15,
              height: 15,
              decoration: BoxDecoration(
                color: widget.value
                    ? active.withValues(alpha: enabled ? 1.0 : 0.5)
                    : (_hovered && enabled
                        ? EmberTheme.surfaceHover
                        : EmberTheme.surfaceInput),
                borderRadius: BorderRadius.circular(3),
                border: Border.all(
                  color: _focused
                      ? EmberTheme.textPrimary
                      : (widget.value
                          ? active
                          : (_hovered && enabled
                              ? EmberTheme.borderHighlight
                              : EmberTheme.textMuted)),
                  width: _focused ? 1.5 : 1,
                ),
              ),
              child: widget.value
                  ? const Icon(Icons.check, size: 11, color: EmberTheme.textDark)
                  : null,
            ),
          ),
        ),
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      box = Tooltip(message: widget.tooltip!, excludeFromSemantics: true, child: box);
    }
    return box;
  }
}

/// Compact 26x26 hover-highlighted icon button for toolbars and HUDs.
class EmberIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool isActive;
  final bool isToggle;
  final Color? color;
  final Color? activeColor;
  final double size;
  final double iconSize;

  const EmberIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.isActive = false,
    this.isToggle = false,
    this.color,
    this.activeColor,
    this.size = 26,
    this.iconSize = 15,
  });

  @override
  State<EmberIconButton> createState() => _EmberIconButtonState();
}

class _EmberIconButtonState extends State<EmberIconButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final active = widget.activeColor ?? EmberTheme.accentEmber;
    final fg = !enabled
        ? EmberTheme.textMuted.withValues(alpha: 0.45)
        : widget.isActive
            ? active
            : (_hovered
                ? EmberTheme.textPrimary
                : (widget.color ?? EmberTheme.textSecondary));
    final bg = widget.isActive
        ? active.withValues(alpha: 0.16)
        : (_hovered && enabled ? EmberTheme.surfaceHover : Colors.transparent);

    return Tooltip(
      message: widget.tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: enabled,
        toggled: widget.isToggle ? widget.isActive : null,
        label: widget.tooltip,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: InkWell(
            onTap: widget.onPressed,
            borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              width: widget.size,
              height: widget.size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
                border: widget.isActive
                    ? Border.all(color: active.withValues(alpha: 0.45), width: 1)
                    : null,
              ),
              child: Icon(widget.icon, size: widget.iconSize, color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact pill badge for counts, pipeline indicators, and status tags.
class EmberPillBadge extends StatelessWidget {
  final String label;
  final Color? color;
  final Color? backgroundColor;
  final IconData? icon;
  final bool mono;

  const EmberPillBadge({
    super.key,
    required this.label,
    this.color,
    this.backgroundColor,
    this.icon,
    this.mono = true,
  });

  @override
  Widget build(BuildContext context) {
    final fg = color ?? EmberTheme.textSecondary;
    final bg = backgroundColor ?? fg.withValues(alpha: 0.12);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: fg.withValues(alpha: 0.28), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10, color: fg),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: (mono ? EmberTheme.monoSmallStyle : EmberTheme.labelStyle)
                .copyWith(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: fg,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Recessed 24px dropdown container that matches [ScrubbableField] height and style.
class EmberDropdownPill<T> extends StatefulWidget {
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final Widget? hint;
  final bool isExpanded;
  final double height;
  final String? semanticLabel;

  const EmberDropdownPill({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
    this.isExpanded = false,
    this.height = 24,
    this.semanticLabel,
  });

  @override
  State<EmberDropdownPill<T>> createState() => _EmberDropdownPillState<T>();
}

class _EmberDropdownPillState<T> extends State<EmberDropdownPill<T>> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final dropdown = DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        value: widget.value,
        hint: widget.hint,
        items: widget.items,
        onChanged: widget.onChanged,
        isExpanded: widget.isExpanded,
        isDense: true,
        dropdownColor: EmberTheme.surfaceElevated,
        icon: const Icon(
          Icons.keyboard_arrow_down_rounded,
          size: 14,
          color: EmberTheme.textMuted,
        ),
        style: const TextStyle(
          color: EmberTheme.textPrimary,
          fontSize: 11,
        ),
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        height: widget.height,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(
          color: EmberTheme.surfaceInput,
          borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
          border: Border.all(
            color: _hovered
                ? EmberTheme.borderHighlight
                : EmberTheme.borderSubtle,
            width: 1,
          ),
        ),
        child: widget.semanticLabel != null
            ? Semantics(
                label: widget.semanticLabel,
                container: true,
                child: dropdown,
              )
            : dropdown,
      ),
    );
  }
}
