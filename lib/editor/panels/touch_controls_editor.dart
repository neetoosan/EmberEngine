import 'package:flutter/material.dart';
import '../../core/input.dart';
import '../../core/touch_layout.dart';
import '../mobile/virtual_joystick.dart';
import '../theme/ember_theme.dart';

/// Edits a game's on-screen touch controls (a joystick and up to four
/// buttons) with a phone-shaped preview. Changes [layout] in place.
class TouchControlsEditor extends StatefulWidget {
  final TouchLayout layout;
  final GameOrientation orientation;
  final VoidCallback onChanged;

  const TouchControlsEditor({super.key, required this.layout, required this.orientation, required this.onChanged});

  /// Why [b]'s key cannot be used, or null when it can.
  static String? keyError(TouchButton b) {
    final k = b.key.trim();
    if (k.isEmpty) return 'Which key it presses';
    if (b.isAction) {
      const actions = ['jump', 'fire', 'sprint', 'crouch', 'interact'];
      return actions.contains(b.actionName) ? null : 'action:jump, fire, sprint, crouch or interact';
    }
    return Input.keyNamed(k) == null ? 'Unknown key (try F, Space, Shift, J)' : null;
  }

  static bool isValid(TouchLayout layout) => layout.buttons.every((b) => keyError(b) == null);

  @override
  State<TouchControlsEditor> createState() => _TouchControlsEditorState();
}

class _TouchControlsEditorState extends State<TouchControlsEditor> {
  TouchLayout get l => widget.layout;

  // Rows are rebuilt (fresh text fields) when buttons are added or removed
  int _generation = 0;

  void _changed() {
    setState(() {});
    widget.onChanged();
  }

  void _setPreset(String preset) {
    l.buttons.clear();
    switch (preset) {
      case 'none':
        l.stick = false;
        l.stickKeys = false;
      case 'stick':
        l.stick = true;
        l.buttons.add(TouchButton(label: 'Jump', key: 'Space', icon: 'jump'));
      case 'buttons':
        l.stick = false;
        l.buttons.add(TouchButton(label: 'Action', key: 'Space', icon: 'attack'));
      case 'classic':
        final c = TouchLayout.classic();
        l.stick = c.stick;
        l.stickKeys = false;
        l.buttons.addAll(c.buttons);
    }
    _generation++;
    _changed();
  }

  Widget _preview() {
    final portrait = widget.orientation == GameOrientation.portrait;
    final w = portrait ? 360.0 : 640.0, h = portrait ? 640.0 : 360.0;
    return Center(
      child: Container(
        height: portrait ? 220 : 150,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white24, width: 3),
          gradient: const LinearGradient(colors: [Color(0xFF1E1B4B), Color(0xFF0F172A)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        ),
        clipBehavior: Clip.antiAlias,
        child: AspectRatio(
          aspectRatio: w / h,
          child: FittedBox(
            child: SizedBox(
              width: w,
              height: h,
              child: Stack(children: [
                const Center(child: Text('your game', style: TextStyle(color: Colors.white24, fontSize: 28, letterSpacing: 4))),
                Positioned.fill(
                    child: MediaQuery.removePadding(
                        context: context, removeLeft: true, removeTop: true, removeRight: true, removeBottom: true, child: TouchControlsOverlay(layout: l, interactive: false))),
                if (l.isEmpty)
                  const Center(
                      child: Padding(
                    padding: EdgeInsets.only(top: 70),
                    child: Text('No on-screen controls: players touch and drag on the game itself', style: TextStyle(color: Colors.white54, fontSize: 16)),
                  )),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buttonRow(int i) {
    final b = l.buttons[i];
    final error = TouchControlsEditor.keyError(b);
    return Padding(
      key: ValueKey('touch-row-$_generation-$i'),
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: TextFormField(
              key: ValueKey('touch-label-$i'),
              initialValue: b.label,
              style: const TextStyle(color: Colors.white, fontSize: 12),
              decoration: InputDecoration(labelText: i == 0 ? 'Main button' : 'Button ${i + 1}', isDense: true),
              onChanged: (v) {
                b.label = v.trim();
                _changed();
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextFormField(
              key: ValueKey('touch-key-$i'),
              initialValue: b.key,
              style: const TextStyle(color: Colors.white, fontSize: 12),
              decoration: InputDecoration(labelText: 'Presses', hintText: 'F, Space, action:jump', isDense: true, errorText: error, errorMaxLines: 2),
              onChanged: (v) {
                b.key = v.trim();
                _changed();
              },
            ),
          ),
          const SizedBox(width: 8),
          DropdownButton<String>(
            value: b.icon,
            dropdownColor: EmberTheme.panelBg,
            style: const TextStyle(color: Colors.white, fontSize: 12),
            items: [
              const DropdownMenuItem(value: '', child: Text('No icon')),
              for (final name in TouchButton.icons)
                DropdownMenuItem(value: name, child: Row(children: [Icon(touchIcons[name], size: 16, color: Colors.white70), const SizedBox(width: 6), Text(name)])),
            ],
            onChanged: (v) {
              b.icon = v ?? '';
              _changed();
            },
          ),
          IconButton(
            tooltip: 'Remove this button',
            icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white54),
            onPressed: () {
              l.buttons.removeAt(i);
              _generation++;
              _changed();
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Text('On-screen controls', style: TextStyle(color: Colors.white70, fontSize: 12)),
          const Spacer(),
          PopupMenuButton<String>(
            key: const ValueKey('touch-preset'),
            tooltip: 'Start from a preset',
            color: EmberTheme.panelBg,
            onSelected: _setPreset,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'none', child: Text('None: tap and drag on the game', style: TextStyle(fontSize: 12))),
              PopupMenuItem(value: 'stick', child: Text('Joystick + a button', style: TextStyle(fontSize: 12))),
              PopupMenuItem(value: 'buttons', child: Text('Buttons only', style: TextStyle(fontSize: 12))),
              PopupMenuItem(value: 'classic', child: Text('Joystick + Jump, Fire, Sprint', style: TextStyle(fontSize: 12))),
            ],
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Row(children: [Icon(Icons.auto_awesome_rounded, size: 14, color: Colors.white60), SizedBox(width: 4), Text('Presets', style: TextStyle(color: Colors.white60, fontSize: 12))]),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        _preview(),
        const SizedBox(height: 8),
        SwitchListTile(
          key: const ValueKey('touch-stick'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Joystick (bottom left)', style: TextStyle(color: Colors.white, fontSize: 12)),
          subtitle: const Text('Moves the player: Input.move, Input.axis and player 1', style: TextStyle(color: Colors.white54, fontSize: 11)),
          value: l.stick,
          onChanged: (v) {
            l.stick = v;
            if (!v) l.stickKeys = false;
            _changed();
          },
        ),
        if (l.stick)
          CheckboxListTile(
            key: const ValueKey('touch-stick-keys'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('The joystick also presses W A S D', style: TextStyle(color: Colors.white, fontSize: 12)),
            subtitle: const Text('For scripts that read keys, like Input.key("D")', style: TextStyle(color: Colors.white54, fontSize: 11)),
            value: l.stickKeys,
            onChanged: (v) {
              l.stickKeys = v ?? false;
              _changed();
            },
          ),
        const SizedBox(height: 4),
        for (var i = 0; i < l.buttons.length; i++) _buttonRow(i),
        if (l.buttons.length < TouchLayout.maxButtons)
          TextButton.icon(
            key: const ValueKey('touch-add'),
            onPressed: () {
              l.buttons.add(TouchButton(label: 'Button', key: '', icon: ''));
              _generation++;
              _changed();
            },
            icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
            label: Text(l.buttons.isEmpty ? 'Add a button (bottom right)' : 'Add a button', style: const TextStyle(fontSize: 12)),
          ),
        const Text('A button holds its key while a finger is on it. Players with a keyboard or gamepad never see these controls.',
            style: TextStyle(color: Colors.white38, fontSize: 10.5)),
      ],
    );
  }
}
