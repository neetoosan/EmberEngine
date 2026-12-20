import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vector_math/vector_math_64.dart' as vm;
import '../../core/input.dart';
import '../../core/touch_layout.dart';

/// The on-screen controls of a game on a touch screen, drawn from its
/// [TouchLayout]: an optional joystick at the bottom left and up to four
/// buttons at the bottom right. Touches anywhere else reach the game.
///
/// A button holds its key (or engine action) while a finger is on it. The
/// joystick drives `Input.move` and player 1's movement, and, with
/// [TouchLayout.stickKeys], holds W, A, S and D for games that read keys.
class TouchControlsOverlay extends StatefulWidget {
  final TouchLayout layout;

  /// False for a preview: drawn, but touches do nothing.
  final bool interactive;

  const TouchControlsOverlay({super.key, required this.layout, this.interactive = true});

  @override
  State<TouchControlsOverlay> createState() => _TouchControlsOverlayState();
}

/// Icons for [TouchButton.icon] names.
const Map<String, IconData> touchIcons = {
  'jump': Icons.keyboard_double_arrow_up_rounded,
  'attack': Icons.flash_on_rounded,
  'shoot': Icons.blur_on_rounded,
  'kick': Icons.sports_martial_arts_rounded,
  'guard': Icons.shield_rounded,
  'dash': Icons.keyboard_double_arrow_right_rounded,
  'sprint': Icons.directions_run_rounded,
  'bomb': Icons.brightness_7_rounded,
  'interact': Icons.touch_app_rounded,
  'swap': Icons.swap_horiz_rounded,
  'pause': Icons.pause_rounded,
};

/// Colours of the buttons, in order (first button: the main one).
const List<Color> _buttonColors = [Color(0xFFF97316), Color(0xFF38BDF8), Color(0xFFC084FC), Color(0xFF34D399)];

class _TouchControlsOverlayState extends State<TouchControlsOverlay> {
  static const double _baseRadius = 62;
  static const double _thumbRadius = 26;

  Offset _thumb = Offset.zero;
  bool _dragging = false;
  final Set<LogicalKeyboardKey> _stickKeysDown = {};
  final Set<int> _held = {};

  @override
  void dispose() {
    _releaseAll();
    super.dispose();
  }

  @override
  void didUpdateWidget(TouchControlsOverlay old) {
    super.didUpdateWidget(old);
    if (!identical(old.layout, widget.layout)) _releaseAll(old.layout);
  }

  void _releaseAll([TouchLayout? layout]) {
    final buttons = (layout ?? widget.layout).buttons;
    if (!widget.interactive) return;
    if (_dragging || _thumb != Offset.zero) Input.setVirtualJoystick(vm.Vector2.zero());
    for (final k in _stickKeysDown) {
      Input.onKeyUp(k);
    }
    _stickKeysDown.clear();
    for (final i in _held.toList()) {
      if (i < buttons.length) _press(buttons[i], false);
    }
    _held.clear();
  }

  // --- Joystick --------------------------------------------------------------

  void _moveThumb(Offset local) {
    var o = local - const Offset(_baseRadius, _baseRadius);
    const max = _baseRadius - _thumbRadius * 0.6;
    if (o.distance > max) o = o / o.distance * max;
    setState(() {
      _thumb = o;
      _dragging = true;
    });
    final v = vm.Vector2(o.dx / max, o.dy / max);
    Input.setVirtualJoystick(v);
    if (widget.layout.stickKeys) _updateStickKeys(v);
  }

  void _endThumb() {
    setState(() {
      _thumb = Offset.zero;
      _dragging = false;
    });
    Input.setVirtualJoystick(vm.Vector2.zero());
    _updateStickKeys(vm.Vector2.zero());
  }

  /// Holds W / A / S / D while the stick points that way (with a little
  /// hysteresis so a key does not flicker at the edge).
  void _updateStickKeys(vm.Vector2 v) {
    void hold(LogicalKeyboardKey key, double amount) {
      final down = _stickKeysDown.contains(key);
      final want = down ? amount > 0.3 : amount > 0.45;
      if (want && !down) {
        _stickKeysDown.add(key);
        Input.onKeyDown(key);
      } else if (!want && down) {
        _stickKeysDown.remove(key);
        Input.onKeyUp(key);
      }
    }

    hold(LogicalKeyboardKey.keyD, v.x);
    hold(LogicalKeyboardKey.keyA, -v.x);
    hold(LogicalKeyboardKey.keyS, v.y);
    hold(LogicalKeyboardKey.keyW, -v.y);
  }

  Widget _stick() {
    final ring = _dragging ? const Color(0xCCFFFFFF) : const Color(0x55FFFFFF);
    return Listener(
      onPointerDown: widget.interactive ? (e) => _moveThumb(e.localPosition) : null,
      onPointerMove: widget.interactive ? (e) => _moveThumb(e.localPosition) : null,
      onPointerUp: widget.interactive ? (_) => _endThumb() : null,
      onPointerCancel: widget.interactive ? (_) => _endThumb() : null,
      child: Container(
        width: _baseRadius * 2,
        height: _baseRadius * 2,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [const Color(0x22FFFFFF), const Color(0x33000000)], stops: const [0.4, 1]),
          border: Border.all(color: ring, width: 1.5),
        ),
        child: Center(
          child: Transform.translate(
            offset: _thumb,
            child: Container(
              width: _thumbRadius * 2,
              height: _thumbRadius * 2,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(colors: [Color(0xEEFFFFFF), Color(0x99CBD5E1)], center: Alignment(-0.3, -0.4)),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 3))],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- Buttons ---------------------------------------------------------------

  void _press(TouchButton b, bool down) {
    if (b.isAction) {
      Input.setVirtualAction(b.actionName, down);
      return;
    }
    final key = Input.keyNamed(b.key);
    if (key == null) return;
    if (down) {
      Input.onKeyDown(key);
    } else {
      Input.onKeyUp(key);
    }
  }

  Widget _button(int i, double size) {
    final b = widget.layout.buttons[i];
    final color = _buttonColors[i % _buttonColors.length];
    final held = _held.contains(i);
    final icon = touchIcons[b.icon];
    void set(bool down) {
      if (down == _held.contains(i)) return;
      setState(() => down ? _held.add(i) : _held.remove(i));
      _press(b, down);
    }

    return Listener(
      onPointerDown: widget.interactive ? (_) => set(true) : null,
      onPointerUp: widget.interactive ? (_) => set(false) : null,
      onPointerCancel: widget.interactive ? (_) => set(false) : null,
      child: AnimatedScale(
        scale: held ? 0.92 : 1,
        duration: const Duration(milliseconds: 70),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [color.withValues(alpha: held ? 0.75 : 0.42), color.withValues(alpha: held ? 0.45 : 0.16)],
              center: const Alignment(-0.3, -0.4),
            ),
            border: Border.all(color: color.withValues(alpha: held ? 1 : 0.8), width: 1.6),
            boxShadow: [
              BoxShadow(color: color.withValues(alpha: held ? 0.6 : 0.25), blurRadius: held ? 18 : 10),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) Icon(icon, size: size * 0.38, color: Colors.white),
              if (b.label.isNotEmpty)
                Text(
                  b.label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: TextStyle(color: Colors.white, fontSize: icon == null ? size * 0.2 : size * 0.15, fontWeight: FontWeight.w700, letterSpacing: 0.8),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Where button i sits, measured from the bottom-right corner (like the
  /// face buttons of a gamepad: the main one biggest, nearest the thumb).
  static const List<Offset> _slots = [Offset(0, 0), Offset(-96, 18), Offset(-14, -92), Offset(-106, -74)];

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout;
    if (layout.isEmpty) return const SizedBox.shrink();
    final count = layout.buttons.length.clamp(0, TouchLayout.maxButtons);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 0, 28, 22),
        child: Stack(
          children: [
            if (layout.stick) Positioned(left: 0, bottom: 0, child: _stick()),
            for (var i = 0; i < count; i++)
              Positioned(
                right: -_slots[i].dx + (i == 0 ? 0 : 6),
                bottom: -_slots[i].dy + (i == 0 ? 0 : 6),
                child: _button(i, i == 0 ? 82 : 68),
              ),
          ],
        ),
      ),
    );
  }
}
