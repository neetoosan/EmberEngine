/// Which Logic row or block just ran, so the editor can light it up while
/// the game plays. Generated scripts call `logicRan(id)` only in the editor's
/// traced copy; exported games never call it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

class LogicTrace extends ChangeNotifier {
  static final LogicTrace instance = LogicTrace._();
  LogicTrace._();

  /// How long an element stays lit after it runs.
  Duration glow = const Duration(milliseconds: 350);

  /// Off in exported games and tests; the editor turns it on.
  bool enabled = false;

  /// The clock (tests replace it).
  DateTime Function() now = DateTime.now;

  final Map<String, DateTime> _litUntil = {};

  static String _key(String file, String elementId) => '$file\n$elementId';

  /// [elementId] in [file] just ran. An element that is still lit isn't
  /// re-announced, so a row that runs every frame pulses instead of strobing.
  void ran(String file, String elementId) {
    if (!enabled) return;
    final key = _key(file, elementId);
    final t = now();
    final until = _litUntil[key];
    if (until != null && until.isAfter(t)) return;
    _litUntil[key] = t.add(glow);
    notifyListeners();
    Timer(glow, () {
      final u = _litUntil[key];
      if (u != null && !u.isAfter(now())) {
        _litUntil.remove(key);
        notifyListeners();
      }
    });
  }

  bool isLit(String file, String elementId) {
    final until = _litUntil[_key(file, elementId)];
    return until != null && until.isAfter(now());
  }

  /// Everything goes dark (e.g. when Play stops).
  void reset() {
    if (_litUntil.isEmpty) return;
    _litUntil.clear();
    notifyListeners();
  }
}
