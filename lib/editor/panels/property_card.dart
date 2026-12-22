import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' show Vector2;
import '../../core/component.dart';
import '../../core/inspectable.dart';
import '../../core/transform2d.dart';
import '../theme/ember_theme.dart';
import '../ui_primitives/anchor_selector.dart';
import '../ui_primitives/compact_accordion.dart';
import '../ui_primitives/compact_controls.dart';
import '../ui_primitives/scrubbable_field.dart';
import '../ui_primitives/vector2_field.dart';

/// Inspector card built from a component's [EmberComponent.inspectableProperties].
/// Used for components that don't have a hand-made card (Camera 2D, UI Text,
/// and any new component), so everything added to the engine is editable.
class GenericComponentCard extends StatelessWidget {
  final EmberComponent component;
  final IconData icon;

  /// Called after any edit so the panel can rebuild.
  final VoidCallback onChanged;

  /// Optional callback to remove this component from its entity.
  final VoidCallback? onRemove;

  /// Overrides the title and the properties shown (default: all of them).
  final String? title;
  final List<InspectableProperty>? properties;

  /// Extra rows above / below the properties (e.g. buttons).
  final Widget? header;
  final Widget? footer;

  /// Shows the properties without letting them change (e.g. during Play).
  final bool readOnly;

  /// More properties in a section that starts collapsed, titled [moreTitle].
  final List<InspectableProperty> moreProperties;
  final String moreTitle;
  final Key? moreKey;

  const GenericComponentCard({
    super.key,
    required this.component,
    required this.onChanged,
    this.onRemove,
    this.icon = Icons.tune,
    this.title,
    this.properties,
    this.header,
    this.footer,
    this.readOnly = false,
    this.moreProperties = const [],
    this.moreTitle = 'More',
    this.moreKey,
  });

  @override
  Widget build(BuildContext context) {
    final props = properties ?? component.inspectableProperties;
    return CompactAccordion(
      title: title ?? component.displayName,
      icon: icon,
      isEnabled: component.enabled,
      onEnableChanged: (val) {
        component.enabled = val;
        onChanged();
      },
      onRemove: onRemove,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?header,
          IgnorePointer(
            ignoring: readOnly,
            child: Opacity(
              opacity: readOnly ? 0.55 : 1,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final p in props) ...[
                    _buildProperty(p),
                    const SizedBox(height: 6),
                  ],
                ],
              ),
            ),
          ),
          if (moreProperties.isNotEmpty)
            _Collapsible(
              key: moreKey,
              title: moreTitle,
              // It opens during Play too, to watch the values change.
              child: IgnorePointer(
                ignoring: readOnly,
                child: Opacity(
                  opacity: readOnly ? 0.55 : 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final p in moreProperties) ...[
                        _buildProperty(p),
                        const SizedBox(height: 6),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ?footer,
        ],
      ),
    );
  }

  Widget _label(InspectableProperty p) => Tooltip(
        message: p.tooltip ?? '',
        child: Text(
          '${p.label}:',
          style: const TextStyle(fontSize: 11, color: EmberTheme.textSecondary),
        ),
      );

  void _set(InspectableProperty p, Object? value) {
    p.setValue(value);
    onChanged();
  }

  Widget _buildProperty(InspectableProperty p) {
    final value = p.getValue();
    switch (p.type) {
      case InspectableType.number:
        return ScrubbableField(
          label: p.label,
          value: (value as num).toDouble(),
          step: p.step,
          min: p.min,
          max: p.max,
          onChanged: (v) => _set(p, v),
        );
      case InspectableType.integer:
        return ScrubbableField(
          label: p.label,
          value: (value as num).toDouble(),
          step: p.step < 1 ? 1 : p.step,
          min: p.min,
          max: p.max,
          precision: 0,
          onChanged: (v) => _set(p, v.round()),
        );
      case InspectableType.boolean:
        return Row(
          children: [
            Expanded(child: _label(p)),
            EmberCheckbox(
              value: value as bool,
              activeColor: EmberTheme.accentFlame,
              semanticLabel: p.label,
              onChanged: (v) => _set(p, v),
            ),
          ],
        );
      case InspectableType.string:
        return _StringPropertyField(
          label: p.label,
          value: value as String,
          onSubmitted: (v) => _set(p, v),
          multiline: p.multiline,
          describe: p.hasDescription ? (v) => p.describeValue(v) ?? '' : null,
        );
      case InspectableType.color:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _label(p),
                const Spacer(),
                _HexBadge(color: value as Color),
              ],
            ),
            const SizedBox(height: 5),
            ColorSwatchPicker(
              current: value,
              showHex: false,
              onSelected: (c) => _set(p, c),
            ),
          ],
        );
      case InspectableType.vector2:
        return Vector2Field(
          label: p.label,
          value: (value as Vector2).clone(),
          step: p.step,
          onChanged: (v) => _set(p, v),
        );
      case InspectableType.anchor:
        return Row(
          children: [
            _label(p),
            const Spacer(),
            FlameAnchorSelector(
              currentAnchor: value as EmberAnchor,
              onSelected: (a) => _set(p, a),
            ),
          ],
        );
      case InspectableType.options:
        return _buildOptions(p, value);
      default:
        return Text(
          '${p.label}: $value',
          style: const TextStyle(fontSize: 11, color: EmberTheme.textMuted),
        );
    }
  }

  Widget _buildOptions(InspectableProperty p, Object? value) {
    final options = p.options ?? const [];
    // Enum-valued options are shown read-only here (the setter needs the enum type).
    if (value is! String || options.isEmpty) {
      final shown = value is Enum ? value.name : '$value';
      return Row(
        children: [
          _label(p),
          const Spacer(),
          Text(shown, style: const TextStyle(fontSize: 11, color: EmberTheme.textPrimary)),
        ],
      );
    }
    return Row(
      children: [
        Flexible(
          child: Tooltip(
            message: p.tooltip ?? '',
            child: Text(
              '${p.label}:',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: EmberTheme.textSecondary,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: EmberDropdownPill<String>(
            isExpanded: true,
            value: options.contains(value) ? value : null,
            hint: Text(
              value.isEmpty ? '(none)' : value,
              style: const TextStyle(fontSize: 11, color: EmberTheme.textMuted),
              overflow: TextOverflow.ellipsis,
            ),
            items: options
                .map(
                  (o) => DropdownMenuItem(
                    value: o,
                    child: Text(o, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) _set(p, v);
            },
          ),
        ),
      ],
    );
  }
}

/// Compact monospace `#RRGGBB` readout with a miniature color preview dot.
class _HexBadge extends StatelessWidget {
  final Color color;
  const _HexBadge({required this.color});

  static String formatHex(Color color) {
    final rgb = color.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).toUpperCase().padLeft(6, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: EmberTheme.surfaceInput,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: EmberTheme.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.2),
                width: 0.5,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            formatHex(color),
            style: EmberTheme.monoSmallStyle.copyWith(
              fontSize: 9.5,
              color: EmberTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Small palette of common colours with hover rings and compact hex readout.
class ColorSwatchPicker extends StatelessWidget {
  final Color current;
  final ValueChanged<Color> onSelected;
  final List<Color>? palette;
  final bool showHex;

  const ColorSwatchPicker({
    super.key,
    required this.current,
    required this.onSelected,
    this.palette,
    this.showHex = true,
  });

  static const colors = [
    Color(0xFFFFFFFF),
    Color(0xFF000000),
    Color(0xFFEF4444),
    Color(0xFFF59E0B),
    Color(0xFFFACC15),
    Color(0xFF22C55E),
    Color(0xFF38BDF8),
    Color(0xFF6366F1),
    Color(0xFF4EC0CA),
    Color(0xFF334155),
  ];

  @override
  Widget build(BuildContext context) {
    final swatches = palette ?? colors;
    final wrap = Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final c in swatches)
          _ColorSwatchTile(
            color: c,
            isSelected: c.toARGB32() == current.toARGB32(),
            onTap: () => onSelected(c),
          ),
      ],
    );

    if (!showHex) return wrap;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: wrap),
        const SizedBox(width: 6),
        _HexBadge(color: current),
      ],
    );
  }
}

class _ColorSwatchTile extends StatefulWidget {
  final Color color;
  final bool isSelected;
  final VoidCallback onTap;

  const _ColorSwatchTile({
    required this.color,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_ColorSwatchTile> createState() => _ColorSwatchTileState();
}

class _ColorSwatchTileState extends State<_ColorSwatchTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final hex = _HexBadge.formatHex(widget.color);
    return Tooltip(
      message: hex,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            width: 16,
            height: 16,
            padding: const EdgeInsets.all(1.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: widget.isSelected
                    ? Colors.white
                    : (_hovered
                        ? EmberTheme.accentFlame.withValues(alpha: 0.85)
                        : EmberTheme.borderSubtle),
                width: widget.isSelected ? 1.5 : 1,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: widget.color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Text field that commits on Enter or when focus leaves.
class _StringPropertyField extends StatefulWidget {
  final String label;
  final String value;
  final ValueChanged<String> onSubmitted;
  final bool multiline;
  final String Function(String value)? describe;

  const _StringPropertyField({
    required this.label,
    required this.value,
    required this.onSubmitted,
    this.multiline = false,
    this.describe,
  });

  @override
  State<_StringPropertyField> createState() => _StringPropertyFieldState();
}

class _StringPropertyFieldState extends State<_StringPropertyField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.value);
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(covariant _StringPropertyField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && widget.value != _controller.text) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    if (_controller.text != widget.value) widget.onSubmitted(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final describe = widget.describe;
    return TextField(
      controller: _controller,
      focusNode: _focus,
      onSubmitted: (_) => _commit(),
      onChanged: describe == null ? null : (_) => setState(() {}),
      minLines: widget.multiline ? 3 : 1,
      maxLines: widget.multiline ? 10 : 1,
      keyboardType:
          widget.multiline ? TextInputType.multiline : TextInputType.text,
      style: const TextStyle(fontSize: 11, color: EmberTheme.textPrimary),
      decoration: InputDecoration(
        isDense: true,
        labelText: widget.label,
        helperText: describe?.call(_controller.text),
        helperStyle:
            const TextStyle(fontSize: 10, color: EmberTheme.textSecondary),
        helperMaxLines: 3,
        labelStyle:
            const TextStyle(fontSize: 11, color: EmberTheme.textSecondary),
        filled: true,
        fillColor: EmberTheme.surfaceInput,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
          borderSide: const BorderSide(color: EmberTheme.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
          borderSide: const BorderSide(color: EmberTheme.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
          borderSide: const BorderSide(color: EmberTheme.accentEmber),
        ),
      ),
    );
  }
}

/// A titled section that starts collapsed; tapping the title opens it.
class _Collapsible extends StatefulWidget {
  final String title;
  final Widget child;
  const _Collapsible({super.key, required this.title, required this.child});

  @override
  State<_Collapsible> createState() => _CollapsibleState();
}

class _CollapsibleState extends State<_Collapsible> {
  bool _open = false;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Icon(
                _open ? Icons.expand_more : Icons.chevron_right,
                size: 14,
                color: EmberTheme.textSecondary,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  widget.title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: EmberTheme.textSecondary,
                  ),
                ),
              ),
            ]),
          ),
        ),
        if (_open) widget.child,
      ]);
}
