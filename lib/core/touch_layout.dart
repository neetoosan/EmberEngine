/// How an exported game looks and plays on phones and tablets: which way the
/// screen faces, and which on-screen controls (if any) it shows.
library;

/// Which way the screen faces.
enum GameOrientation {
  landscape('Landscape', 'Wide screen; turns either way on its side'),
  portrait('Portrait', 'Tall screen, held upright'),
  auto('Auto-rotate', 'Follows the device');

  final String label;
  final String help;
  const GameOrientation(this.label, this.help);

  static GameOrientation? byName(String name) {
    for (final o in values) {
      if (o.name == name) return o;
    }
    return null;
  }
}

/// One on-screen button: while it is held, [key] is held.
///
/// [key] is a key name as scripts use it ("F", "Space", "Shift", "Enter") or
/// an engine action as `action:jump` (jump, fire, sprint, crouch, interact).
class TouchButton {
  String label;
  String key;

  /// One of [icons] ("jump", "attack", ...), or "" for the label only.
  String icon;

  TouchButton({required this.label, required this.key, this.icon = ''});

  /// Icon names the on-screen controls can draw.
  static const List<String> icons = ['jump', 'attack', 'shoot', 'kick', 'guard', 'dash', 'sprint', 'bomb', 'interact', 'swap', 'pause'];

  bool get isAction => key.startsWith('action:');
  String get actionName => key.substring('action:'.length);

  TouchButton copy() => TouchButton(label: label, key: key, icon: icon);

  Map<String, dynamic> toJson() => {'label': label, 'key': key, if (icon.isNotEmpty) 'icon': icon};

  factory TouchButton.fromJson(Map json) => TouchButton(
        label: json['label'] as String? ?? '',
        key: json['key'] as String? ?? '',
        icon: json['icon'] as String? ?? '',
      );
}

/// The on-screen controls of a game: an optional joystick (bottom left) and
/// up to [maxButtons] buttons (bottom right). Games played by tapping and
/// dragging on the screen itself use [TouchLayout.none].
class TouchLayout {
  static const int maxButtons = 4;

  /// A joystick on the left: drives `Input.move`, `Input.axis(...)` and
  /// player 1's movement.
  bool stick;

  /// The joystick also holds W, A, S and D, for games that read keys
  /// (`Input.key("D")`): push up for W, left for A and so on.
  bool stickKeys;

  List<TouchButton> buttons;

  TouchLayout({this.stick = false, this.stickKeys = false, List<TouchButton>? buttons}) : buttons = buttons ?? [];

  /// No on-screen controls: the game is played by touching the screen.
  factory TouchLayout.none() => TouchLayout();

  /// The controls used before games chose their own: joystick, Sprint, Fire, Jump.
  factory TouchLayout.classic() => TouchLayout(stick: true, buttons: [
        TouchButton(label: 'Jump', key: 'action:jump', icon: 'jump'),
        TouchButton(label: 'Fire', key: 'action:fire', icon: 'shoot'),
        TouchButton(label: 'Sprint', key: 'action:sprint', icon: 'sprint'),
      ]);

  bool get isEmpty => !stick && buttons.isEmpty;

  TouchLayout copy() => TouchLayout(stick: stick, stickKeys: stickKeys, buttons: [for (final b in buttons) b.copy()]);

  /// A short description, e.g. "Joystick + Jump, Attack" or "None (touch the screen)".
  String get summary {
    if (isEmpty) return 'None (touch the screen)';
    final names = buttons.map((b) => b.label).join(', ');
    if (!stick) return names;
    return names.isEmpty ? 'Joystick' : 'Joystick + $names';
  }

  Map<String, dynamic> toJson() => {
        'stick': stick,
        if (stickKeys) 'stickKeys': true,
        'buttons': [for (final b in buttons) b.toJson()],
      };

  factory TouchLayout.fromJson(Object? json) {
    if (json is! Map) return TouchLayout.classic();
    return TouchLayout(
      stick: json['stick'] as bool? ?? false,
      stickKeys: json['stickKeys'] as bool? ?? false,
      buttons: [
        for (final b in (json['buttons'] as List? ?? const []))
          if (b is Map) TouchButton.fromJson(b),
      ].take(maxButtons).toList(),
    );
  }
}
