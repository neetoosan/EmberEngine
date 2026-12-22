import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/ember_theme.dart';

/// A sleek numerical input field that allows dragging horizontally to scrub values
/// (hold Shift for 0.1x fine precision), or clicking directly to type in a number.
class ScrubbableField extends StatefulWidget {
  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final double step;
  final double? min;
  final double? max;
  final Color? labelColor;
  final int precision;

  const ScrubbableField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.step = 0.1,
    this.min,
    this.max,
    this.labelColor,
    this.precision = 2,
  });

  @override
  State<ScrubbableField> createState() => _ScrubbableFieldState();
}

class _ScrubbableFieldState extends State<ScrubbableField> {
  bool _isEditing = false;
  bool _hovered = false;
  bool _cancelled = false;
  late TextEditingController _textController;
  late FocusNode _focusNode;
  double _dragAccumulator = 0.0;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: _formatValue(widget.value));
    _focusNode = FocusNode();
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus && _isEditing) {
        if (_cancelled) {
          _cancelled = false;
          _textController.text = _formatValue(widget.value);
          setState(() => _isEditing = false);
        } else {
          _commitText();
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant ScrubbableField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isEditing && oldWidget.value != widget.value) {
      _textController.text = _formatValue(widget.value);
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String _formatValue(double val) {
    if (val == val.roundToDouble() && widget.precision == 0) {
      return val.toInt().toString();
    }
    return val.toStringAsFixed(widget.precision);
  }

  void _commitText() {
    final parsed = double.tryParse(_textController.text.trim());
    if (parsed != null) {
      var clamped = parsed;
      if (widget.min != null) clamped = clamped.clamp(widget.min!, double.infinity);
      if (widget.max != null) clamped = clamped.clamp(double.negativeInfinity, widget.max!);
      widget.onChanged(clamped);
    } else {
      _textController.text = _formatValue(widget.value);
    }
    setState(() => _isEditing = false);
  }

  void _cancelEdit() {
    _cancelled = true;
    _textController.text = _formatValue(widget.value);
    _focusNode.unfocus();
    setState(() => _isEditing = false);
  }

  void _beginEdit() {
    final raw = _formatValue(widget.value);
    setState(() {
      _isEditing = true;
      _cancelled = false;
      _textController.value = TextEditingValue(
        text: raw,
        selection: TextSelection(baseOffset: 0, extentOffset: raw.length),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isEditing) {
        _focusNode.requestFocus();
      }
    });
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    final fine = HardwareKeyboard.instance.isShiftPressed;
    final multiplier = fine ? 0.1 : 1.0;
    _dragAccumulator += details.delta.dx * widget.step * multiplier;
    final threshold = widget.step * (fine ? 0.05 : 0.5);
    if (_dragAccumulator.abs() >= threshold) {
      var newVal = widget.value + _dragAccumulator;
      if (widget.min != null) newVal = newVal.clamp(widget.min!, double.infinity);
      if (widget.max != null) newVal = newVal.clamp(double.negativeInfinity, widget.max!);
      widget.onChanged(newVal);
      _dragAccumulator = 0.0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.labelColor ?? EmberTheme.textSecondary;
    final borderColor = _isEditing
        ? EmberTheme.accentEmber
        : (_hovered ? EmberTheme.borderHighlight : EmberTheme.borderSubtle);

    return Semantics(
      label: widget.label,
      value: _formatValue(widget.value),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          height: 24,
          decoration: BoxDecoration(
            color: EmberTheme.surfaceInput,
            borderRadius: BorderRadius.circular(EmberTheme.radiusSm),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            children: [
              // Scrubbable Label Handle (shrinks with an ellipsis in narrow fields)
              Flexible(
                child: GestureDetector(
                  onHorizontalDragUpdate: _handleHorizontalDragUpdate,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    // Axis letters (X, Y) get a small square; names ("Speed") get room to be read
                    child: Container(
                      width: widget.label.length <= 2 ? 18 : null,
                      constraints: const BoxConstraints(maxWidth: 130),
                      padding: widget.label.length <= 2
                          ? null
                          : const EdgeInsets.symmetric(horizontal: 6),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        borderRadius: const BorderRadius.horizontal(
                          left: Radius.circular(3),
                        ),
                      ),
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: color,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          fontFamily: widget.label.length <= 2 ? 'monospace' : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Numeric Display or Text Input
              Expanded(
                child: _isEditing
                    ? KeyboardListener(
                        focusNode: FocusNode(skipTraversal: true),
                        onKeyEvent: (event) {
                          if (event is KeyDownEvent &&
                              event.logicalKey == LogicalKeyboardKey.escape) {
                            _cancelEdit();
                          }
                        },
                        child: TextField(
                          controller: _textController,
                          focusNode: _focusNode,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                            decimal: true,
                          ),
                          style: EmberTheme.codeStyle.copyWith(fontSize: 11),
                          decoration: const InputDecoration(
                            isDense: true,
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 2,
                            ),
                          ),
                          onSubmitted: (_) => _commitText(),
                        ),
                      )
                    : GestureDetector(
                        onTap: _beginEdit,
                        onHorizontalDragUpdate: _handleHorizontalDragUpdate,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _formatValue(widget.value),
                              style: EmberTheme.codeStyle.copyWith(fontSize: 11),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
