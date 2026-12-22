import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small persistent key/value store for game progress (best score, unlocked
/// levels, settings). Values are kept in memory and written to
/// `<app support>/EmberSaves/<game>.json` in the background.
///
/// ```dart
/// final best = SaveData.instance.getInt('best');
/// SaveData.instance.setInt('best', score);
/// ```
class SaveData {
  static final SaveData instance = SaveData._();
  SaveData._();

  final Map<String, Object?> _values = {};
  File? _file;
  SharedPreferences? _prefs;
  String? _webKey;
  String? _name;
  /// Writes not yet finished, in order; null once they all have.
  Future<void>? _pendingWrite;

  /// The save the editor's Play uses for [project], so playing in the editor
  /// never touches the exported game's own save.
  static String editorName(String project) => '$project (editor)';

  /// Where saves go on desktop and phones: `<this>/EmberSaves/<game>.json`.
  /// Tests point it at a temporary folder.
  @visibleForTesting
  static Future<Directory> Function() supportDirectory = defaultSupportDirectory;
  static Future<Directory> defaultSupportDirectory() => getApplicationSupportDirectory();

  /// Tests: use the browser's storage (shared_preferences) off the web too.
  @visibleForTesting
  static bool? webOverride;

  /// The game whose save is open (see [open]).
  String? get name => _name;

  /// How many times the values were written out (or would have been, in
  /// memory only). Tests use it to count writes.
  int writes = 0;

  /// The save file's name for [gameName]: the name with only letters,
  /// digits, spaces, `_` and `-` kept. When that changes the name (accents,
  /// other alphabets, punctuation like the editor's "(editor)"), a short
  /// hash of the whole name follows a `~`, which no kept name can contain:
  /// "ゲーム" and "ゲーム (editor)" get files of their own, and a game called
  /// "Flap editor" never shares the editor's save of "Flap".
  static String fileNameFor(String gameName) {
    final safe = _sanitize(gameName);
    if (safe == gameName && safe.isNotEmpty) return '$safe.json';
    return '${safe.isEmpty ? 'game' : safe}~${_hash(gameName)}.json';
  }

  static String _sanitize(String gameName) => gameName.replaceAll(RegExp(r'[^A-Za-z0-9_\- ]'), '').trim();

  /// The file name older Embers used (only the kept characters): read when
  /// the new file isn't there yet.
  static String _oldFileNameFor(String gameName) {
    final safe = _sanitize(gameName);
    return '${safe.isEmpty ? 'game' : safe}.json';
  }

  /// 32-bit FNV-1a of the UTF-8 name, as 8 hex digits (stable everywhere).
  static String _hash(String text) {
    var h = 0x811c9dc5;
    for (final b in utf8.encode(text)) {
      h = ((h ^ b) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  Future<void> _opening = Future.value();
  bool _isOpening = false;

  /// True while [open] is still reading the save: values aren't there yet.
  bool get isOpening => _isOpening;

  /// Completes when the save being opened has been read.
  Future<void> get ready => _opening;

  /// Loads the save file for [gameName]. Until this completes (or if storage
  /// is unavailable, e.g. in tests or on the web) values live in memory only.
  /// A file that can't be read is kept as `<file>.bad`, and saving goes on.
  Future<void> open(String gameName) {
    final f = _open(gameName);
    _opening = f;
    _isOpening = true;
    return f.whenComplete(() {
      if (identical(_opening, f)) _isOpening = false;
    });
  }

  /// The values in [file], or null when it isn't a JSON object.
  static Future<Map<String, dynamic>?> _read(File file) async {
    try {
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      // Not JSON, or not even text.
      return null;
    }
  }

  Future<void> _open(String gameName) async {
    _values.clear();
    _file = null;
    _prefs = null;
    _webKey = null;
    _name = gameName;
    if (webOverride ?? kIsWeb) {
      // Browsers: the save lives in the site's local storage
      try {
        final prefs = await SharedPreferences.getInstance();
        final key = 'EmberSaves/$gameName';
        final stored = prefs.getString(key);
        if (stored != null) {
          final decoded = jsonDecode(stored);
          if (decoded is Map<String, dynamic>) _values.addAll(decoded);
        }
        _prefs = prefs;
        _webKey = key;
      } catch (_) {
        // Storage unavailable (private mode): keep working in memory.
      }
      return;
    }
    try {
      final base = await supportDirectory();
      final dir = await Directory('${base.path}${Platform.pathSeparator}EmberSaves').create(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}${fileNameFor(gameName)}');
      final old = File('${dir.path}${Platform.pathSeparator}${_oldFileNameFor(gameName)}');
      if (await file.exists()) {
        final stored = await _read(file);
        if (stored != null) {
          _values.addAll(stored);
        } else {
          // Damaged (a crash mid-write in an older Ember, a hand edit): keep it aside, start empty.
          try {
            await file.rename('${file.path}.bad');
          } catch (_) {
            // Can't move it aside: the next write replaces it.
          }
        }
      } else if (old.path != file.path && await old.exists()) {
        // Saved by an older Ember under the plain name: carry it over (written to the new file from now on).
        final stored = await _read(old);
        if (stored != null) _values.addAll(stored);
      }
      _file = file;
    } catch (_) {
      // Storage unavailable: keep working in memory.
    }
  }

  int getInt(String key, {int defaultValue = 0}) => (_values[key] as num?)?.toInt() ?? defaultValue;
  double getDouble(String key, {double defaultValue = 0}) => (_values[key] as num?)?.toDouble() ?? defaultValue;
  bool getBool(String key, {bool defaultValue = false}) => _values[key] as bool? ?? defaultValue;
  String getString(String key, {String defaultValue = ''}) => _values[key] as String? ?? defaultValue;

  /// A JSON object stored under [key] (e.g. a whole save game), or null.
  Map<String, dynamic>? getMap(String key) {
    final v = _values[key];
    return v is Map ? Map<String, dynamic>.from(v) : null;
  }

  void setMap(String key, Map<String, dynamic> value) => _set(key, jsonDecode(jsonEncode(value)) as Object);

  bool has(String key) => _values.containsKey(key);

  /// The value stored under [key] as it is (a number, text, bool or map), or null.
  Object? get(String key) => _values[key];

  void remove(String key) {
    if (_values.remove(key) == null) return;
    _write();
  }

  /// Removes every one of [keys] with one write. Returns how many were there.
  int removeAll(Iterable<String> keys) {
    var removed = 0;
    for (final k in keys) {
      if (_values.containsKey(k)) {
        _values.remove(k);
        removed++;
      }
    }
    if (removed > 0) _write();
    return removed;
  }

  /// Stores every entry of [values] (numbers, texts, bools) with one write.
  void setAll(Map<String, Object> values) {
    if (values.isEmpty) return;
    _values.addAll(values);
    _write();
  }

  void setInt(String key, int value) => _set(key, value);
  void setDouble(String key, double value) => _set(key, value);
  void setBool(String key, bool value) => _set(key, value);
  void setString(String key, String value) => _set(key, value);

  void _set(String key, Object value) {
    _values[key] = value;
    _write();
  }

  void _write() {
    writes++;
    final prefs = _prefs, webKey = _webKey;
    if (prefs != null && webKey != null) {
      final snapshot = jsonEncode(_values);
      _queue(() => prefs.setString(webKey, snapshot));
      return;
    }
    final file = _file;
    if (file == null) return;
    final snapshot = jsonEncode(_values);
    // Written next to it, then moved over it: a crash mid-write never leaves half a file.
    final tmp = File('${file.path}.tmp');
    _queue(() async {
      await tmp.writeAsString(snapshot, flush: true);
      await tmp.rename(file.path);
    });
  }

  void _queue(Future<void> Function() write) {
    late final Future<void> next;
    next = (_pendingWrite ?? Future<void>.value()).then((_) => write()).then((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_pendingWrite, next)) _pendingWrite = null;
    });
    _pendingWrite = next;
  }

  /// Completes when all pending writes have reached disk. With none pending
  /// it is a new, already finished future (never one left over from an
  /// earlier write).
  Future<void> flush() => _pendingWrite ?? Future<void>.value();
}

/// Numbered save-game slots on top of [SaveData] (title-screen "Continue",
/// save points). Each slot holds any JSON map plus a `savedAt` timestamp.
///
/// ```dart
/// SaveSlots.save(1, {'level': 'Dungeon', 'hp': 5, 'inventory': inv.toJson()});
/// final game = SaveSlots.load(1);
/// ```
class SaveSlots {
  static String _key(int slot) => 'slot:$slot';

  static void save(int slot, Map<String, dynamic> data) =>
      SaveData.instance.setMap(_key(slot), {...data, 'savedAt': DateTime.now().toIso8601String()});

  static Map<String, dynamic>? load(int slot) => SaveData.instance.getMap(_key(slot));

  static bool exists(int slot) => SaveData.instance.has(_key(slot));

  static void delete(int slot) => SaveData.instance.remove(_key(slot));

  /// When the slot was last saved, or null if empty.
  static DateTime? savedAt(int slot) => DateTime.tryParse(load(slot)?['savedAt'] as String? ?? '');

  /// The most recently saved of slots 1..[count], or null if all are empty.
  static int? latest({int count = 3}) {
    int? best;
    DateTime? bestTime;
    for (var s = 1; s <= count; s++) {
      final t = savedAt(s);
      if (t != null && (bestTime == null || t.isAfter(bestTime))) {
        best = s;
        bestTime = t;
      }
    }
    return best;
  }
}
