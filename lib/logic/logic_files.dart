/// Logic files in a project: creating, saving, sharing and converting them.
///
/// A logic lives in `EmberProject.scripts` as `<Name>.rows` (the rows, JSON)
/// plus `<Name>.rows.ember` (the clean generated script that exports run).
/// The editor's runtime gets a traced copy so rows glow while playing.
library;

import 'dart:io';

import '../core/engine_loop.dart';
import '../core/entity.dart';
import '../core/game_script.dart';
import '../core/scene.dart';
import '../editor/hub/project_manifest.dart';
import '../scripting/script_library.dart';
import 'rows_generator.dart';
import 'rows_model.dart';

class LogicFiles {
  LogicFiles._();

  static const String rowsExtension = '.rows';
  static const String generatedExtension = '.rows.ember';

  static bool isLogicFile(String name) => name.endsWith(rowsExtension);
  static bool isLogicScript(String scriptName) => scriptName.endsWith(generatedExtension);
  static String logicFileOf(String scriptName) => scriptName.substring(0, scriptName.length - '.ember'.length);
  static String scriptOf(String logicFile) => '$logicFile.ember';

  /// "Coin.rows" → "Coin".
  static String displayName(String logicFile) =>
      isLogicFile(logicFile) ? logicFile.substring(0, logicFile.length - rowsExtension.length) : logicFile;

  /// All logic files in [p], sorted.
  static List<String> all(EmberProject p) => p.scripts.keys.where(isLogicFile).toList()..sort();

  /// A name not used yet: `Coin.rows`, `Coin 2.rows`…
  static String _unique(EmberProject p, String base, String extension) {
    final clean = base.trim().isEmpty ? 'Logic' : base.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    var name = '$clean$extension';
    for (var i = 2; p.scripts.containsKey(name) || (extension == rowsExtension && p.scripts.containsKey(scriptOf(name))); i++) {
      name = '$clean $i$extension';
    }
    return name;
  }

  /// A new, empty Rows logic named after [objectName]. Returns its file name.
  static String create(EmberProject p, String objectName) {
    final file = _unique(p, objectName, rowsExtension);
    save(p, file, RowsDoc());
    return file;
  }

  /// Writes [doc] to the project (rows + clean script) and loads the traced
  /// script into the runtime. Running copies pick it up at once. Returns the
  /// problems found: blocks that couldn't become code, and compile errors
  /// (in which case the last good script keeps running).
  static List<GenerationProblem> save(EmberProject p, String logicFile, RowsDoc doc) {
    final name = displayName(logicFile);
    final clean = generateRows(doc, logicName: name);
    final traced = generateRows(doc, logicName: name, trace: true);
    p.scripts[logicFile] = doc.toJsonText();
    p.scripts[scriptOf(logicFile)] = clean.source;
    final problems = [...clean.problems];
    final error = EmberScripts.instance.update(scriptOf(logicFile), traced.source);
    if (error != null) {
      problems.add(GenerationProblem(traced.lineToElement[error.line] ?? 'script', error.message));
    }
    return problems;
  }

  /// Regenerates every logic in [p] (a missing or out-of-date clean script
  /// is written again) and loads the traced copies (call after
  /// `EmberScripts.loadAll(p.scripts)` in the editor).
  static void syncAll(EmberProject p) {
    for (final file in all(p)) {
      final r = RowsDoc.parse(p.scripts[file]!);
      if (r is! RowsLoaded) continue;
      final name = displayName(file);
      try {
        p.scripts[scriptOf(file)] = generateRows(r.doc, logicName: name).source;
        EmberScripts.instance.update(scriptOf(file), generateRows(r.doc, logicName: name, trace: true).source);
      } catch (_) {
        // A logic that can't be generated keeps its last script; the Doctor and the Logic tab show it.
      }
    }
  }

  /// Puts [logicFile] on [e] (a Script Component pointing at its script).
  static ScriptComponent attach(EmberEntity e, String logicFile) {
    final c = ScriptComponent(scriptName: scriptOf(logicFile));
    e.addComponent(c);
    return c;
  }

  /// The scene's "Game" object (tag `game`) for game-wide rules; made if missing.
  static EmberEntity ensureGameObject(EmberScene scene) {
    for (final e in scene.allEntities) {
      if (e.tags.contains('game')) return e;
    }
    final game = EmberEntity(name: 'Game', tags: {'game'});
    scene.addEntity(game);
    return game;
  }

  /// Gives [c] (on [e]) its own copy of its logic. Returns the new file.
  static String makeUnique(EmberProject p, EmberEntity e, ScriptComponent c) {
    final from = logicFileOf(c.scriptName);
    final file = _unique(p, e.name, rowsExtension);
    final r = RowsDoc.parse(p.scripts[from] ?? '');
    final doc = r is RowsLoaded ? r.doc : RowsDoc();
    save(p, file, doc);
    p.scripts[file] = p.scripts[from] ?? doc.toJsonText();
    _repoint(c, scriptOf(file));
    return file;
  }

  /// Turns [logicFile] into an ordinary script the user edits by hand: every
  /// object using it (in every scene) now uses the script, the rows are
  /// removed, and a backup of the rows is kept in the project's `.recovery`
  /// folder. Returns the new script's name.
  static String convertToCode(EmberProject p, String logicFile) {
    final oldScript = scriptOf(logicFile);
    final r = RowsDoc.parse(p.scripts[logicFile] ?? '');
    final name = displayName(logicFile);
    final source = r is RowsLoaded ? generateRows(r.doc, logicName: name).source : (p.scripts[oldScript] ?? '');
    final code = _unique(p, name, EmberScripts.extension);

    final backup = p.scripts[logicFile];
    if (backup != null && p.path.isNotEmpty && File(p.path).isAbsolute && Directory(p.path).existsSync()) {
      final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '');
      final dir = Directory('${p.path}${Platform.pathSeparator}.recovery')..createSync(recursive: true);
      File('${dir.path}${Platform.pathSeparator}$logicFile.$stamp.bak').writeAsStringSync(backup);
    }

    p.scripts[code] = source;
    EmberScripts.instance.update(code, source);
    final scenes = {...p.scenes.values, EmberEngine.instance.activeScene};
    for (final scene in scenes) {
      for (final e in scene.allEntities) {
        for (final c in e.getComponents<ScriptComponent>()) {
          if (c.scriptName == oldScript) _repoint(c, code);
        }
      }
    }
    p.scripts.remove(logicFile);
    p.scripts.remove(oldScript);
    EmberScripts.instance.remove(oldScript);
    return code;
  }

  /// Points [c] at [script], keeping its Inspector values.
  static void _repoint(ScriptComponent c, String script) {
    final vars = Map<String, Object?>.of(c.vars);
    c.scriptName = script;
    c.vars.addAll(vars);
  }
}
