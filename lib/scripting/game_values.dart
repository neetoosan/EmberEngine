/// Game values: game-wide numbers, texts and flags (Score, Lives, state…)
/// declared once per project in `game.values` and read by every script as
/// `Game.data.<name>`. Logic rows pick them from a list.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

enum GameValueType { number, text, flag }

/// When a value goes back to its starting value.
enum GameValueLifetime {
  /// Set when Play starts and again on every restart (Score).
  resetOnRestart,

  /// Set only when Play starts; kept through restarts and level changes (Lives).
  keepForRun,
}

@immutable
class GameValue {
  final String name;
  final GameValueType type;
  final Object initial;
  final GameValueLifetime lifetime;

  /// A State value: a text that is always one of these names (ready,
  /// playing, game over). Null for any other value. On disk it stays a text
  /// value with a `states` list, so an older Ember reads plain text.
  final List<String>? states;

  const GameValue({
    required this.name,
    required this.type,
    required this.initial,
    this.lifetime = GameValueLifetime.resetOnRestart,
    this.states,
  });

  bool get isState => states != null;

  Map<String, Object?> toJson() => {
        'name': name,
        'type': type.name,
        'initial': initial,
        'lifetime': lifetime.name,
        if (states != null) 'states': [...states!],
      };

  /// Throws [FormatException] when [json] isn't a valid game value.
  factory GameValue.fromJson(Map json) {
    final name = json['name'];
    if (name is! String || !RegExp(r'^[A-Za-z_]\w*$').hasMatch(name)) {
      throw FormatException('game value name should be a word, not $name');
    }
    final type = GameValueType.values.asNameMap()[json['type']] ?? GameValueType.number;
    final lifetime = GameValueLifetime.values.asNameMap()[json['lifetime']] ?? GameValueLifetime.resetOnRestart;
    final states = type == GameValueType.text ? parseStates(json['states']) : null;
    var initial = _coerce(type, json['initial']);
    if (states != null && !states.contains(initial)) initial = states.first;
    return GameValue(name: name, type: type, initial: initial, lifetime: lifetime, states: states);
  }

  /// The longest a state name can be.
  static const int maxStateLength = 24;

  /// A stored list of states: trimmed, without empty names or repeats. Null
  /// (plain text) when nothing is left. Entries a hand-edited file may hold
  /// that the Values dialog would refuse (not a text, a line break, longer
  /// than [maxStateLength]) are dropped.
  static List<String>? parseStates(Object? raw) {
    if (raw is! List) return null;
    final out = <String>[];
    for (final s in raw) {
      if (s is! String) continue;
      final t = s.trim();
      if (t.isEmpty || t.length > maxStateLength || t.contains(RegExp('[\r\n\u0085\u2028\u2029]'))) continue;
      if (!out.contains(t)) out.add(t);
    }
    return out.isEmpty ? null : List.unmodifiable(out);
  }

  static Object _coerce(GameValueType type, Object? v) => switch (type) {
        GameValueType.number => v is num ? v : num.tryParse('$v') ?? 0,
        GameValueType.text => v?.toString() ?? '',
        GameValueType.flag => v == true || v == 'true',
      };
}

class GameValues extends ChangeNotifier {
  static final GameValues instance = GameValues._();
  GameValues._();

  /// The project file (a text entry in `EmberProject.scripts`).
  static const String fileName = 'game.values';

  List<GameValue> _values = const [];

  List<GameValue> get all => _values;

  GameValue? byName(String name) {
    for (final v in _values) {
      if (v.name == name) return v;
    }
    return null;
  }

  /// The values in a `game.values` text. Missing or damaged text means none.
  static List<GameValue> parse(String? json) {
    if (json == null || json.trim().isEmpty) return const [];
    try {
      final list = jsonDecode(json);
      if (list is List) return [for (final e in list) GameValue.fromJson(e as Map)];
    } catch (_) {
      // damaged: no values
    }
    return const [];
  }

  /// Reads `game.values` (see [parse]).
  void load(String? json) {
    _values = List.unmodifiable(parse(json));
    notifyListeners();
  }

  String toJsonText() => const JsonEncoder.withIndent('  ').convert([for (final v in _values) v.toJson()]);

  void set(List<GameValue> values) {
    _values = List.unmodifiable(values);
    notifyListeners();
  }

  /// Play started: every value gets its starting value.
  void applyAll(Map<Object?, Object?> data) {
    for (final v in _values) {
      data[v.name] = v.initial;
    }
  }

  /// The game restarted: only [GameValueLifetime.resetOnRestart] values reset.
  void applyRestart(Map<Object?, Object?> data) {
    for (final v in _values) {
      if (v.lifetime == GameValueLifetime.resetOnRestart) data[v.name] = v.initial;
    }
  }
}
