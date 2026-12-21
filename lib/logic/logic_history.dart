/// Undo/redo for Logic, one history per logic file.
///
/// Separate from the scene's undo history: logic files belong to the whole
/// project (shared across scenes) and can be edited while the game plays.
/// Each entry is the logic's full JSON after an edit.
library;

class _Stack {
  final List<String> states = [];
  int index = -1;
}

class LogicHistory {
  static final LogicHistory instance = LogicHistory._();
  LogicHistory._();

  /// The history key of [logicFile] in the project with id [projectId]: undo
  /// steps are kept per project and file (another project's `Coin.rows` is
  /// another file).
  static String keyOf(String projectId, String logicFile) => '$projectId::$logicFile';

  /// Most states kept per file (the oldest are dropped).
  int limit = 100;

  final Map<String, _Stack> _stacks = {};

  /// Records [json] as the current state of [logicFile]. Record the first
  /// state when a logic is opened, then once after every edit.
  void record(String logicFile, String json) {
    final s = _stacks.putIfAbsent(logicFile, _Stack.new);
    if (s.index >= 0 && s.states[s.index] == json) return;
    s.states.removeRange(s.index + 1, s.states.length);
    s.states.add(json);
    s.index = s.states.length - 1;
    final extra = s.states.length - limit;
    if (extra > 0) {
      s.states.removeRange(0, extra);
      s.index -= extra;
    }
  }

  bool canUndo(String logicFile) => (_stacks[logicFile]?.index ?? -1) > 0;

  bool canRedo(String logicFile) {
    final s = _stacks[logicFile];
    return s != null && s.index < s.states.length - 1;
  }

  /// The previous state, or null if there is none.
  String? undo(String logicFile) {
    final s = _stacks[logicFile];
    if (s == null || s.index <= 0) return null;
    return s.states[--s.index];
  }

  /// The next state, or null if there is none.
  String? redo(String logicFile) {
    final s = _stacks[logicFile];
    if (s == null || s.index >= s.states.length - 1) return null;
    return s.states[++s.index];
  }

  /// Forgets one file's history (e.g. after it was converted to code), or all.
  void clear([String? logicFile]) {
    if (logicFile == null) {
      _stacks.clear();
    } else {
      _stacks.remove(logicFile);
    }
  }
}
