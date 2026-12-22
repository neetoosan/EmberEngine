/// Game values: game-wide numbers, texts and flags (Score, Lives, state…)
/// declared once per project in `game.values` and read by every script as
/// `Game.data.<name>`. Logic rows pick them from a list.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/save_data.dart';

enum GameValueType { number, text, flag }

/// When a value goes back to its starting value.
enum GameValueLifetime {
  /// Set when Play starts and again on every restart (Score).
  resetOnRestart,

  /// Set only when Play starts; kept through restarts and level changes (Lives).
  keepForRun,

  /// Kept on this device after the game closes (best score, unlocked
  /// levels). Its save key is its name, so `saveValue` / `loadValue` with
  /// the same key share it. An older Ember reads it as [resetOnRestart].
  saved,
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

  /// True if [v] fits this value: a number (not NaN or infinite, which
  /// can't be saved), a text (one of the states, for a State) or a flag.
  bool fits(Object? v) => switch (type) {
        GameValueType.number => v is num && v.isFinite,
        GameValueType.text => v is String && (states == null || states!.contains(v)),
        GameValueType.flag => v is bool,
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

  /// Play started: every value gets its starting value. A saved value
  /// ([GameValueLifetime.saved]) starts as saved on this device, unless
  /// nothing is saved or what is saved doesn't fit it (a wrong type, a state
  /// not in its list).
  ///
  /// When the save is still being read ([SaveData.isOpening], e.g. Play
  /// pressed right after the editor opened a project), saved values start
  /// at their starting value and nothing is written until it has been read;
  /// then each takes its saved value, unless the game already changed it.
  void applyAll(Map<Object?, Object?> data) {
    _written.clear();
    _lastWrite = null;
    final play = ++_play;
    final save = SaveData.instance;
    if (save.isOpening) {
      for (final v in _values) {
        data[v.name] = v.initial;
      }
      save.ready.then((_) {
        if (play != _play) return; // Play started again meanwhile
        for (final v in _values) {
          if (v.lifetime != GameValueLifetime.saved) continue;
          final stored = save.get(v.name);
          final saved = save.has(v.name) && v.fits(stored) ? stored! : v.initial;
          if (data[v.name] == v.initial) data[v.name] = saved;
          _written[v.name] = saved;
        }
      });
      return;
    }
    for (final v in _values) {
      var value = v.initial;
      if (v.lifetime == GameValueLifetime.saved) {
        final stored = save.get(v.name);
        if (save.has(v.name) && v.fits(stored)) value = stored!;
        _written[v.name] = value;
      }
      data[v.name] = value;
    }
  }

  /// The game restarted: only [GameValueLifetime.resetOnRestart] values reset.
  void applyRestart(Map<Object?, Object?> data) {
    for (final v in _values) {
      if (v.lifetime == GameValueLifetime.resetOnRestart) data[v.name] = v.initial;
    }
  }

  /// Saved values as last written to (or read from) [SaveData], by name.
  /// Only values saved when Play started are synced.
  final Map<String, Object> _written = {};
  double? _lastWrite;
  int _play = 0;

  /// Seconds on a clock that never goes back. Tests replace it.
  static double Function() clock = defaultClock;
  static final Stopwatch _watch = Stopwatch()..start();
  static double defaultClock() => _watch.elapsedMicroseconds / Duration.microsecondsPerSecond;

  /// Writes saved values that changed since they were last written to
  /// [SaveData], at most once a second ([now]: at once, e.g. on restart,
  /// level change, Stop or when the app goes to the background). Called
  /// after every game frame, so it catches every writer: blocks, Custom code
  /// and hand-written `Game.data`. A value that doesn't fit (see
  /// [GameValue.fits]) is not written.
  void sync(Map<Object?, Object?> data, {bool now = false}) {
    if (_written.isEmpty) return;
    final changed = <String, Object>{};
    for (final v in _values) {
      final last = _written[v.name];
      if (last == null || v.lifetime != GameValueLifetime.saved) continue;
      final value = data[v.name];
      if (value == last || !v.fits(value)) continue;
      changed[v.name] = value!;
    }
    if (changed.isEmpty) return;
    final t = clock();
    final last = _lastWrite;
    if (!now && last != null && t - last < 1) return;
    _lastWrite = t;
    _written.addAll(changed);
    SaveData.instance.setAll(changed);
  }

  /// Deletes the saved game values among [values] from the open save (the
  /// editor's, in the editor). Other keys stay. Returns how many it removed.
  static int forgetSaved(Iterable<GameValue> values) =>
      SaveData.instance.removeAll([for (final v in values) if (v.lifetime == GameValueLifetime.saved) v.name]);
}
