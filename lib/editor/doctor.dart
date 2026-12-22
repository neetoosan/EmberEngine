import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../core/assets.dart';
import '../core/crash_reporter.dart';
import '../core/game_script.dart';
import '../core/scene.dart';
import '../core/version.dart';
import '../logic/block_catalog.dart';
import '../logic/block_labels.dart';
import '../logic/game_states.dart';
import '../logic/logic_files.dart';
import '../logic/rows_generator.dart';
import '../logic/rows_model.dart';
import '../scripting/game_values.dart';
import '../scripting/script_library.dart';
import '../subsystems/combat/combat.dart';
import '../subsystems/two_d/sprite_animator.dart';
import '../subsystems/story/story_script.dart';
import 'hub/game_exporter.dart';
import 'hub/game_icons.dart';
import 'hub/project_manifest.dart';
import 'logic/rows_editor.dart' show requiredComponents;

/// Result of one Doctor check.
enum HealthStatus {
  passed('Passed', Colors.greenAccent, Icons.check_circle_rounded),
  warning('Warning', Colors.amberAccent, Icons.warning_amber_rounded),
  failed('Problem', Colors.redAccent, Icons.error_outline_rounded),
  info('Info', Color(0xFF93C5FD), Icons.info_outline_rounded);

  final String label;
  final Color color;
  final IconData icon;
  const HealthStatus(this.label, this.color, this.icon);
}

/// One line of the Doctor's report, optionally with a button that fixes or opens the problem.
class DiagnosticReportItem {
  final String title;
  final String category;
  final HealthStatus status;
  final String details;
  final String? recommendation;
  final String? actionLabel;
  final VoidCallback? action;

  const DiagnosticReportItem({
    required this.title,
    required this.category,
    required this.status,
    required this.details,
    this.recommendation,
    this.actionLabel,
    this.action,
  });
}

/// What the Doctor looks at: the project as it would be saved right now.
class DoctorInput {
  final String projectName;
  final String projectPath;
  final String startScene;
  final Map<String, Map<String, dynamic>> scenes;
  final Map<String, String> scripts;
  final bool hasUnsavedChanges;

  /// Version text and identity used by exports (Project Settings).
  final String version;
  final String author;
  final GameSettings game;

  DoctorInput({
    required this.projectName,
    this.projectPath = '',
    required this.startScene,
    required this.scenes,
    required this.scripts,
    this.hasUnsavedChanges = false,
    this.version = '1.0.0',
    this.author = '',
    GameSettings? game,
  }) : game = game ?? GameSettings();

  /// From the map produced by `ProjectSession.contentOf`.
  factory DoctorInput.fromContent(Map<String, dynamic> content, {String projectPath = '', bool hasUnsavedChanges = false}) => DoctorInput(
        projectName: content['name'] as String? ?? 'Project',
        projectPath: projectPath,
        startScene: content['start'] as String? ?? '',
        scenes: {for (final e in (content['scenes'] as Map).entries) '${e.key}': (e.value as Map).cast<String, dynamic>()},
        scripts: (content['scripts'] as Map).map((k, v) => MapEntry('$k', '$v')),
        hasUnsavedChanges: hasUnsavedChanges,
        version: content['version'] as String? ?? '1.0.0',
        author: content['author'] as String? ?? '',
        game: GameSettings.fromJson(content['game']),
      );
}

/// Real checks of a project and of this machine's export setup. Every line
/// it reports comes from something it actually looked at.
class ProjectDoctor {
  ProjectDoctor._();

  /// Sprite path used when no image was picked (drawn as a placeholder box on purpose).
  static const String placeholderSprite = 'assets/sprites/default_character.png';

  /// Runs every check. [onOpenScript], [onSave], [onOpenSettings],
  /// [onOpenGameValues] and [onAddHealth] become "fix" buttons.
  /// [assetExists] and [checkExports] are replaceable for tests.
  static Future<List<DiagnosticReportItem>> run(
    DoctorInput input, {
    void Function(String file)? onOpenScript,
    VoidCallback? onSave,
    Future<bool> Function(String path)? assetExists,
    VoidCallback? onOpenSettings,
    VoidCallback? onOpenGameValues,
    void Function(List<({String scene, String name})> objects)? onAddHealth,
    Future<IconCheck?> Function(String path)? inspectIcon,
    bool checkExports = !kIsWeb,
  }) async {
    final items = <DiagnosticReportItem>[
      DiagnosticReportItem(
        title: 'Engine',
        category: 'About',
        status: HealthStatus.info,
        details: '${EmberVersion.displayName} · ${CrashReporter.systemSummary()}',
      ),
      _startScene(input),
      ..._scriptCompile(input, onOpenScript),
      ?_stories(input, onOpenScript),
      ?_runtimeErrors(onOpenScript),
      _scriptReferences(input),
      ...await _logic(input, assetExists ?? _defaultAssetExists(input.projectPath), onOpenGameValues, onAddHealth),
      _sceneLinks(input),
      await _assets(input, assetExists ?? _defaultAssetExists(input.projectPath)),
      _saved(input, onSave),
      _identity(input, onOpenSettings),
      await _icon(input, onOpenSettings, inspectIcon ?? _defaultInspectIcon(input.projectPath)),
      if (checkExports) ..._exports(),
    ];
    return items;
  }

  /// Share of real checks that passed (info lines don't count).
  static double score(List<DiagnosticReportItem> items) {
    final judged = items.where((i) => i.status != HealthStatus.info).toList();
    if (judged.isEmpty) return 1;
    return judged.where((i) => i.status == HealthStatus.passed).length / judged.length;
  }

  // ---------------------------------------------------------------------------

  static DiagnosticReportItem _startScene(DoctorInput input) => input.scenes.containsKey(input.startScene)
      ? DiagnosticReportItem(
          title: 'Start scene',
          category: 'Scenes',
          status: HealthStatus.passed,
          details: '"${input.startScene}" opens first (${input.scenes.length} scene${input.scenes.length == 1 ? '' : 's'} in the project).',
        )
      : DiagnosticReportItem(
          title: 'Start scene',
          category: 'Scenes',
          status: HealthStatus.failed,
          details: 'The start scene "${input.startScene}" does not exist, so an exported game would not know where to begin.',
          recommendation: 'Open a scene and choose "Set as start scene" in the scene menu.',
        );

  static List<DiagnosticReportItem> _scriptCompile(DoctorInput input, void Function(String file)? onOpenScript) {
    final ember = input.scripts.entries.where((e) => EmberScripts.isScriptFile(e.key)).toList();
    final errors = <ScriptProblem>[];
    for (final e in ember) {
      final p = EmberScripts.check(e.key, e.value);
      if (p != null) errors.add(p);
    }
    final notes = input.scripts.keys.where((f) => f.endsWith('.dart')).toList();
    return [
      if (errors.isEmpty)
        DiagnosticReportItem(
          title: 'Scripts compile',
          category: 'Scripts',
          status: HealthStatus.passed,
          details: ember.isEmpty ? 'No Ember Scripts in this project.' : 'All ${ember.length} Ember Script file${ember.length == 1 ? '' : 's'} compile.',
        )
      else
        DiagnosticReportItem(
          title: 'Scripts compile',
          category: 'Scripts',
          status: HealthStatus.failed,
          details: errors.take(3).map((p) => '${p.location}  ${p.message}').join('\n') +
              (errors.length > 3 ? '\n…and ${errors.length - 3} more' : ''),
          recommendation: 'A script with an error does not run. Fix the line shown (it is also marked in the Script workspace).',
          actionLabel: onOpenScript == null ? null : 'Open ${errors.first.file}',
          action: onOpenScript == null ? null : () => onOpenScript(errors.first.file),
        ),
      if (notes.isNotEmpty)
        DiagnosticReportItem(
          title: 'Dart note files',
          category: 'Scripts',
          status: HealthStatus.warning,
          details: '${notes.join(', ')} ${notes.length == 1 ? 'is' : 'are'} kept as notes only: .dart files do not run in Ember games.',
          recommendation: 'Move the logic into an Ember Script (.ember) and attach it with a Script Component.',
        ),
    ];
  }

  /// Story files (Story Player) read without errors.
  static DiagnosticReportItem? _stories(DoctorInput input, void Function(String file)? onOpenScript) {
    final stories = input.scripts.entries.where((e) => e.key.endsWith('.story')).toList();
    if (stories.isEmpty) return null;
    final problems = <String>[];
    String? firstBad;
    for (final e in stories) {
      final p = StoryScript.parse(e.value);
      if (p.errors.isEmpty) continue;
      firstBad ??= e.key;
      problems.add('${e.key} ${p.errors.first}${p.errors.length > 1 ? ' (+${p.errors.length - 1} more)' : ''}');
    }
    if (problems.isEmpty) {
      return DiagnosticReportItem(
        title: 'Stories',
        category: 'Scripts',
        status: HealthStatus.passed,
        details: 'All ${stories.length} story file${stories.length == 1 ? '' : 's'} read without mistakes.',
      );
    }
    return DiagnosticReportItem(
      title: 'Stories',
      category: 'Scripts',
      status: HealthStatus.failed,
      details: problems.join('\n'),
      actionLabel: onOpenScript == null ? null : 'Open $firstBad',
      action: onOpenScript == null ? null : () => onOpenScript(firstBad!),
    );
  }

  static DiagnosticReportItem? _runtimeErrors(void Function(String file)? onOpenScript) {
    final runtime = EmberScripts.instance.problems.where((p) => p.runtime).toList();
    if (runtime.isEmpty) return null;
    return DiagnosticReportItem(
      title: 'Errors during the last Play',
      category: 'Scripts',
      status: HealthStatus.warning,
      details: runtime.take(3).map((p) => '${p.location}  ${p.message}${p.count > 1 ? '  (×${p.count})' : ''}').join('\n'),
      recommendation: 'The game kept running, but these lines did not work. See Problems in the Script workspace.',
      actionLabel: onOpenScript == null ? null : 'Open ${runtime.first.file}',
      action: onOpenScript == null ? null : () => onOpenScript(runtime.first.file),
    );
  }

  /// Every Script Component names a script that exists.
  static DiagnosticReportItem _scriptReferences(DoctorInput input) {
    final missing = <String>{};
    _visitComponents(input, (scene, entity, type, data) {
      if (type != 'Script Component') return;
      final name = data['scriptName'] as String? ?? '';
      if (name.isEmpty || input.scripts.containsKey(name) || ScriptRegistry.isBuiltIn(name)) return;
      missing.add('$entity uses "$name" ($scene)');
    });
    return missing.isEmpty
        ? const DiagnosticReportItem(
            title: 'Script Components',
            category: 'Scripts',
            status: HealthStatus.passed,
            details: 'Every Script Component points to a script that exists.',
          )
        : DiagnosticReportItem(
            title: 'Script Components',
            category: 'Scripts',
            status: HealthStatus.failed,
            details: _list(missing),
            recommendation: 'Pick an existing script on these entities, or create the script in the Script workspace.',
          );
  }

  /// Buttons, doors and scripts only lead to scenes that exist.
  static DiagnosticReportItem _sceneLinks(DoctorInput input) {
    final broken = <String>{};
    void check(String target, String from) {
      if (target.isNotEmpty && !input.scenes.containsKey(target)) broken.add('$from → "$target"');
    }

    _visitComponents(input, (scene, entity, type, data) {
      if (type == 'UI Button') {
        final action = data['action'] as String? ?? '';
        if (action.startsWith('level:')) check(action.substring(6), '$entity button ($scene)');
      } else if (type == 'Door') {
        check(data['targetLevel'] as String? ?? '', '$entity door ($scene)');
      }
    });
    final call = RegExp(r'''loadLevel\(\s*["']([^"'$]+)["']''');
    for (final e in input.scripts.entries) {
      for (final m in call.allMatches(e.value)) {
        check(m.group(1)!, e.key);
      }
    }
    return broken.isEmpty
        ? const DiagnosticReportItem(
            title: 'Scene links',
            category: 'Scenes',
            status: HealthStatus.passed,
            details: 'Every button, door and loadLevel() leads to a scene that exists.',
          )
        : DiagnosticReportItem(
            title: 'Scene links',
            category: 'Scenes',
            status: HealthStatus.failed,
            details: _list(broken),
            recommendation: 'Rename the target to an existing scene, or create the missing scene.',
          );
  }

  static Future<DiagnosticReportItem> _assets(DoctorInput input, Future<bool> Function(String path) exists) async {
    final paths = <String>{};
    void scan(Object? node) {
      if (node is String) {
        if (node.startsWith('assets/') && node != placeholderSprite) paths.add(node);
      } else if (node is Map) {
        node.values.forEach(scan);
      } else if (node is List) {
        node.forEach(scan);
      }
    }

    input.scenes.values.forEach(scan);
    final missing = <String>[];
    for (final p in paths) {
      if (!await exists(p)) missing.add(p);
    }
    missing.sort();
    return missing.isEmpty
        ? DiagnosticReportItem(
            title: 'Images and sounds',
            category: 'Assets',
            status: HealthStatus.passed,
            details: paths.isEmpty ? 'The scenes use no files.' : 'All ${paths.length} files used by the scenes were found.',
          )
        : DiagnosticReportItem(
            title: 'Images and sounds',
            category: 'Assets',
            status: HealthStatus.failed,
            details: 'Not found: ${_list(missing)}',
            recommendation: 'Import the files (Asset Browser → Import) or pick another file on the sprite / audio component.',
          );
  }

  static DiagnosticReportItem _saved(DoctorInput input, VoidCallback? onSave) => input.hasUnsavedChanges
      ? DiagnosticReportItem(
          title: 'Saved',
          category: 'Project',
          status: HealthStatus.warning,
          details: '"${input.projectName}" has changes that are not saved yet (a recovery copy is kept every minute).',
          actionLabel: onSave == null ? null : 'Save now',
          action: onSave,
        )
      : DiagnosticReportItem(
          title: 'Saved',
          category: 'Project',
          status: HealthStatus.passed,
          details: input.projectPath.isEmpty ? 'All changes saved.' : 'All changes saved in ${input.projectPath}.',
        );

  /// Name, version and app id that exports write into the game.
  static DiagnosticReportItem _identity(DoctorInput input, VoidCallback? onOpenSettings) {
    final game = input.game;
    final title = game.displayName.trim().isEmpty ? input.projectName : game.displayName.trim();
    final problems = [
      if (!GameSettings.isValidVersion(input.version)) 'version "${input.version}" is not like 1.0 or 1.2.3 (exports would use 1.0.0)',
      if (game.appId.isNotEmpty && !GameSettings.isValidAppId(game.appId))
        'app id "${game.appId}" is not valid (like com.studio.game: letters, digits and _, parts separated by dots)',
      if (game.msixName.isNotEmpty && !GameSettings.isValidMsixName(game.msixName)) 'MSIX package name "${game.msixName}" is not valid',
      if (game.msixPublisher.isNotEmpty && !GameSettings.isValidMsixPublisher(game.msixPublisher))
        'MSIX publisher "${game.msixPublisher}" is not a certificate subject like CN=My Studio',
    ];
    if (problems.isNotEmpty) {
      return DiagnosticReportItem(
        title: 'Game identity',
        category: 'Publishing',
        status: HealthStatus.failed,
        details: 'The ${problems.join(', and the ')}.',
        recommendation: 'Fix it in Project Settings before exporting for stores.',
        actionLabel: onOpenSettings == null ? null : 'Project Settings',
        action: onOpenSettings,
      );
    }
    final appId = game.appId.isNotEmpty ? game.appId : GameExporter.androidAppId(title);
    final publisher = game.publisher.trim().isNotEmpty ? game.publisher.trim() : input.author.trim();
    return DiagnosticReportItem(
      title: 'Game identity',
      category: 'Publishing',
      status: HealthStatus.passed,
      details: '"$title" version ${input.version} (build ${game.buildNumber}) · Android id $appId'
          '${publisher.isEmpty ? ' · no publisher set' : ' · by $publisher'}',
      recommendation: publisher.isEmpty ? 'Set a publisher in Project Settings: file properties, installers and stores show it.' : null,
      actionLabel: publisher.isEmpty && onOpenSettings != null ? 'Project Settings' : null,
      action: publisher.isEmpty ? onOpenSettings : null,
    );
  }

  /// The game's icon exists and is square and large enough.
  static Future<DiagnosticReportItem> _icon(DoctorInput input, VoidCallback? onOpenSettings, Future<IconCheck?> Function(String path) inspect) async {
    final path = input.game.iconPath.trim();
    final fix = onOpenSettings == null ? null : 'Project Settings';
    if (path.isEmpty) {
      return DiagnosticReportItem(
        title: 'Game icon',
        category: 'Publishing',
        status: HealthStatus.info,
        details: 'No icon picked: exports use the Ember icon.',
        recommendation: 'Pick a square PNG (512x512 is best) in Project Settings.',
        actionLabel: fix,
        action: onOpenSettings,
      );
    }
    IconCheck? check;
    try {
      check = await inspect(path);
    } catch (_) {
      check = null;
    }
    if (check == null) {
      return DiagnosticReportItem(
        title: 'Game icon',
        category: 'Publishing',
        status: HealthStatus.failed,
        details: 'The icon $path is missing or is not an image Ember can read.',
        actionLabel: fix,
        action: onOpenSettings,
      );
    }
    final warning = check.warning;
    return DiagnosticReportItem(
      title: 'Game icon',
      category: 'Publishing',
      status: warning == null ? HealthStatus.passed : HealthStatus.warning,
      details: warning ?? '$path (${check.width}x${check.height}).',
      actionLabel: warning == null ? null : fix,
      action: warning == null ? null : onOpenSettings,
    );
  }

  static Future<IconCheck?> Function(String path) _defaultInspectIcon(String projectPath) => (path) async {
        if (projectPath.isEmpty || kIsWeb) return null;
        final file = File('$projectPath${Platform.pathSeparator}${path.replaceAll('/', Platform.pathSeparator)}');
        if (!await file.exists()) return null;
        return GameIcons.inspect(await file.readAsBytes());
      };

  static List<DiagnosticReportItem> _exports() {
    final repo = GameExporter.findEngineRepo();
    final flutter = _onPath('flutter');
    final items = <DiagnosticReportItem>[];
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      final runtime = GameExporter.findPlayerRuntime();
      final os = Platform.isWindows ? 'Windows' : (Platform.isMacOS ? 'macOS' : 'Linux');
      items.add(runtime != null
          ? DiagnosticReportItem(title: '$os export', category: 'Export', status: HealthStatus.passed, details: 'Game player ready: ${runtime.path}')
          : DiagnosticReportItem(
              title: '$os export',
              category: 'Export',
              status: HealthStatus.warning,
              details: 'The $os game player has not been built yet.',
              recommendation: repo != null && flutter
                  ? 'Open Export and choose $os: the player is built once (a few minutes).'
                  : 'Building it needs the Ember Engine source folder and Flutter on this computer.',
            ));
    }
    final web = GameExporter.findWebRuntime();
    items.add(web != null
        ? DiagnosticReportItem(title: 'Web export', category: 'Export', status: HealthStatus.passed, details: 'Web player ready: ${web.path}')
        : DiagnosticReportItem(
            title: 'Web export',
            category: 'Export',
            status: HealthStatus.warning,
            details: 'The web player has not been built yet.',
            recommendation: repo != null && flutter
                ? 'Open Export and choose Web: the player is built once.'
                : 'Building it needs the Ember Engine source folder and Flutter on this computer.',
          ));
    final sdk = _androidSdk();
    final androidReady = repo != null && flutter && sdk != null;
    items.add(DiagnosticReportItem(
      title: 'Android export',
      category: 'Export',
      status: androidReady ? HealthStatus.passed : HealthStatus.warning,
      details: [
        repo != null ? 'Engine source: found' : 'Engine source: not found',
        flutter ? 'Flutter: found' : 'Flutter: not on PATH',
        sdk != null ? 'Android SDK: $sdk' : 'Android SDK: not found (set ANDROID_HOME)',
      ].join(' · '),
      recommendation: androidReady ? null : 'Android export builds the game with Flutter and the Android SDK; install what is missing.',
    ));
    items.add(const DiagnosticReportItem(
      title: 'Other platforms',
      category: 'Export',
      status: HealthStatus.info,
      details: 'macOS, Linux and iOS games cannot be exported yet.',
    ));
    return items;
  }

  /// Logic files: they open, every block can become code and finds what it
  /// names (game values, tags, sounds, clips, spawn templates), the objects
  /// using them have the components blocks need, and the generated script is
  /// current. Nothing is reported for a project without logic.
  static Future<List<DiagnosticReportItem>> _logic(
    DoctorInput input,
    Future<bool> Function(String path) exists,
    VoidCallback? onOpenGameValues,
    void Function(List<({String scene, String name})> objects)? onAddHealth,
  ) async {
    final files = input.scripts.keys.where(LogicFiles.isLogicFile).toList()..sort();
    if (files.isEmpty) return const [];
    final gameValues = GameValues.parse(input.scripts[GameValues.fileName]);
    final objects = _entities(input);
    final tags = {for (final o in objects) ...o.tags};
    final names = {for (final o in objects) o.name};

    final unreadable = <String>[];
    final problems = <String>[];
    var onlyWarnings = true;
    final components = <String>[];
    final stale = <String>[];
    // Logics that read the keyboard to move (player controls).
    final controlled = <String>[];
    // Text values compared with several texts: they look like states.
    final gameTexts = <String, Set<String>>{};
    final stateHints = <String>[];
    // Off-screen blocks need a Camera 2D in the scene of each object using them.
    var offScreenUsed = false;
    // Health blocks: this object needs Health; hurting the same team does nothing.
    var healthUsed = false;
    final healthNotes = <String>[];
    final needHealth = <({String scene, String name})>{};
    // Objects the health checks looked at: "passed" only means something then.
    var healthChecked = 0;
    final cameraNotes = <String>[];
    final cameraScenes = _scenesWithCamera(input);

    for (final file in files) {
      final r = RowsDoc.parse(input.scripts[file]!);
      if (r is RowsUnreadable) {
        unreadable.add('$file: ${r.reason}');
        continue;
      }
      final doc = (r as RowsLoaded).doc;
      if (doc.rows.any((row) => row.enabled && row.blocks.any((b) => _controlBlocks.contains(b.blockId)))) controlled.add(file);
      for (final v in gameValues.where((v) => v.type == GameValueType.text && !v.isState)) {
        gameTexts.putIfAbsent(v.name, () => {}).addAll(textsUsedWith(doc, 'game', v.name, sets: false));
      }
      for (final v in doc.values.where((v) => v.type == GameValueType.text && !v.isState)) {
        if (textsUsedWith(doc, 'logic', v.name, sets: false).length >= 2) {
          stateHints.add('${v.name} (${LogicFiles.displayName(file)}) looks like a list of states. Make it a State value in Object values?');
        }
      }
      final rowOf = <String, int>{};
      for (var i = 0; i < doc.rows.length; i++) {
        final row = doc.rows[i];
        rowOf[row.id] = i + 1;
        for (final b in row.blocks) {
          rowOf[b.id] = i + 1;
        }
      }
      String where(String id) => rowOf[id] == null ? file : '$file row ${rowOf[id]}';
      void fail(String id, String message, {bool warning = false}) {
        problems.add('${where(id)}: $message');
        if (!warning) onlyWarnings = false;
      }

      final clean = generateRows(doc, logicName: LogicFiles.displayName(file), gameValues: gameValues);
      for (final pr in clean.problems) {
        fail(pr.elementId, pr.message);
      }
      final current = input.scripts[LogicFiles.scriptOf(file)];
      if (current == null) {
        stale.add('$file: its script ${LogicFiles.scriptOf(file)} is missing');
      } else if (current != clean.source) {
        stale.add('$file: its script ${LogicFiles.scriptOf(file)} does not match the rows');
      }

      final users = objects.where((o) => o.components.any((c) => c.$1 == 'Script Component' && c.$2['scriptName'] == LogicFiles.scriptOf(file))).toList();
      if (doc.rows.any((r) => r.enabled && r.blocks.any((b) => offScreenBlocks.contains(b.blockId)))) {
        offScreenUsed = true;
        for (final o in users.where((o) => !cameraScenes.contains(o.scene))) {
          cameraNotes.add('${o.name} uses off-screen blocks ($file), but ${o.scene} has no enabled Camera 2D');
        }
      }
      for (final row in doc.rows.where((r) => r.enabled)) {
        for (final use in row.blocks) {
          final def = BlockCatalog.instance.byId(use.blockId);
          if (def == null) continue;
          final missing = <Object>{}; // objects already told what this block needs
          if (_healthBlocks.contains(def.id)) healthUsed = true;
          // Hurting, healing or watching this object's health: a warning
          // with a fix (it does nothing without Health, but runs).
          if (_healthOnSelf(def, use)) {
            healthChecked += users.length;
            for (final o in users.where((o) => !o.components.any((c) => c.$1 == 'Health'))) {
              final label = const {'act.damage': 'Hurt this object', 'act.heal': 'Heal this object', 'act.defeat': 'Take all the health of this object'}[def.id] ??
                  _labelOf(def, use);
              healthNotes.add('${where(use.id)}: "$label" needs Health on ${o.name} (${o.scene})');
              needHealth.add((scene: o.scene, name: o.name));
              missing.add(o);
            }
          }
          final touchedLabel = _touchedLabels[def.id];
          if (touchedLabel != null && row.event.blockId == 'event.touched' && (use.args['who'] ?? def.slot('who')!.defaultValue) == 'other') {
            final filter = row.event.args['who'] ?? BlockCatalog.instance.byId('event.touched')!.slot('who')!.defaultValue;
            final kind = filter is Map ? filter['kind'] : null, what = filter is Map ? '${filter['value'] ?? ''}' : '';
            final touched = [
              for (final v in objects)
                if ((kind == 'tag' && v.tags.contains(what)) || (kind == 'name' && v.name == what)) v,
            ];
            final victims = [for (final v in touched) if (_teamOf(v, health: true) != null) v];
            if (users.isNotEmpty) healthChecked += touched.length;
            // What it touches can't be hurt or healed: nothing has Health.
            if (users.isNotEmpty && touched.isNotEmpty && victims.isEmpty) {
              healthNotes.add('${where(use.id)}: "$touchedLabel": nothing ${kind == 'name' ? 'called' : 'tagged'} "$what" has Health '
                  '(${touched.map((v) => '${v.name} (${v.scene})').join(', ')})');
              needHealth.addAll([for (final v in touched) (scene: v.scene, name: v.name)]);
            }
            // Only hurting checks teams: healing a teammate is fine, taking all health ignores them.
            if (def.id == 'act.damage') {
              for (final o in users) {
                final team = _teamOf(o);
                if (team == null || victims.isEmpty || victims.any((v) => _teamOf(v, health: true) != team)) continue;
                healthNotes.add('${where(use.id)}: ${o.name} (${o.scene}) and every object ${kind == 'name' ? 'called' : 'tagged'} "$what" are on team "$team". '
                    "They're on the same team, so nothing gets hurt.");
              }
            }
          }
          for (final need in def.requires) {
            if (need == 'HealthComponent') continue; // reported under Logic health
            final label = requiredComponents[need]?.$1 ?? need, type = requiredComponents[need]?.$2 ?? need;
            for (final o in users.where((o) => !o.components.any((c) => c.$1 == type))) {
              components.add('${where(use.id)}: "${_labelOf(def, use)}" needs $label on ${o.name} (${o.scene})');
              missing.add(o);
            }
          }
          // Chase and flee move it freely: a Platformer Controller pulls it down at the same time.
          if (def.id == 'act.chase' || def.id == 'act.flee') {
            for (final o in users.where((o) => o.components.any((c) => c.$1 == 'Character Controller 2D'))) {
              fail(use.id, '"${_labelOf(def, use)}": ${o.name} (${o.scene}) has a Platformer Controller. '
                  "It will fight gravity. Use 'Walk toward' or 'Walk back and forth'.",
                  warning: true);
            }
          }
          if (def.twoDOnly) {
            for (final o in users.where((o) => !missing.contains(o) && !o.components.any((c) => c.$1 == 'Transform 2D'))) {
              components.add('${where(use.id)}: "${_labelOf(def, use)}" works on 2D objects only, and ${o.name} (${o.scene}) is not 2D');
            }
          }
          for (final slot in def.slots) {
            final v = use.args[slot.name] ?? slot.defaultValue;
            switch (slot.type) {
              case SlotType.tag:
                if (v is String && v.isNotEmpty && !tags.contains(v)) fail(use.id, 'no object has the tag "$v"', warning: true);
              case SlotType.entityFilter:
                if (v is Map && v['kind'] == 'tag' && !tags.contains('${v['value']}')) fail(use.id, 'no object has the tag "${v['value']}"', warning: true);
                if (v is Map && v['kind'] == 'name' && !names.contains('${v['value']}')) fail(use.id, 'no object is called "${v['value']}"', warning: true);
              case SlotType.target:
                // An empty tag or name is a problem of its own (Pick what to follow).
                final tag = v is Map && v['kind'] == 'nearest' ? '${v['tag'] ?? ''}' : '';
                final name = v is Map && v['kind'] == 'name' ? '${v['name'] ?? ''}' : '';
                if (tag.trim().isNotEmpty && !tags.contains(tag)) fail(use.id, 'no object has the tag "$tag"', warning: true);
                if (name.trim().isNotEmpty && !names.contains(name)) fail(use.id, 'no object is called "$name"', warning: true);
              case SlotType.sound:
                // Names without a dot are sounds Ember makes itself.
                if (v is String && v.contains('.') && !await exists(v)) fail(use.id, 'the sound "$v" is not in the assets');
              case SlotType.spawnTemplate:
                if (v is String && !names.contains(v)) fail(use.id, 'there is no object called "$v" to spawn copies of');
              case SlotType.animationClip:
                for (final o in users) {
                  final animator = o.components.where((c) => c.$1 == 'Sprite Animator').firstOrNull;
                  if (animator == null) continue;
                  final clips = SpriteAnimatorComponent.parseClips(animator.$2['clips'] as String? ?? '').map((c) => c.name);
                  if (!clips.contains(v)) fail(use.id, '${o.name} has no animation clip "$v" (${o.scene})');
                }
              default:
                break;
            }
          }
        }
      }
    }

    // Controls: phones need on-screen controls, and one object moved by two
    // logics would move twice each frame.
    final controlNotes = <String>[];
    if (controlled.isNotEmpty && input.game.touchLayout.isEmpty) {
      controlNotes.add('Phones will show no controls: ${controlled.join(', ')} read${controlled.length == 1 ? 's' : ''} the arrow keys, but the touch layout is empty');
    }
    for (final o in objects) {
      final mine = {
        for (final c in o.components)
          if (c.$1 == 'Script Component')
            for (final f in controlled)
              if (c.$2['scriptName'] == LogicFiles.scriptOf(f)) f,
      };
      if (mine.length > 1) controlNotes.add('${o.name} (${o.scene}) has controls in ${mine.length} logics: ${mine.join(', ')}. It would move twice each frame');
    }

    stateHints.insertAll(0, [
      for (final e in gameTexts.entries)
        if (e.value.length >= 2) '${e.key} looks like a list of states. Make it a State value?',
    ]);

    return [
      DiagnosticReportItem(
        title: 'Logic files',
        category: 'Logic',
        status: unreadable.isEmpty ? HealthStatus.passed : HealthStatus.failed,
        details: unreadable.isEmpty ? 'All ${files.length} logic file${files.length == 1 ? '' : 's'} open.' : _list(unreadable),
        recommendation: unreadable.isEmpty ? null : 'These logics do not run. Restore them from the .recovery folder or a backup, or update Ember.',
      ),
      DiagnosticReportItem(
        title: 'Logic blocks',
        category: 'Logic',
        status: problems.isEmpty ? HealthStatus.passed : (onlyWarnings ? HealthStatus.warning : HealthStatus.failed),
        details: problems.isEmpty ? 'Every block finds what it uses.' : _list(problems),
        recommendation: problems.isEmpty ? null : 'Open the logic in the Logic tab and fix the blocks marked in red.',
      ),
      DiagnosticReportItem(
        title: 'Logic components',
        category: 'Logic',
        status: components.isEmpty ? HealthStatus.passed : HealthStatus.failed,
        details: components.isEmpty ? 'Objects using logic have the components their blocks need.' : _list(components),
        recommendation: components.isEmpty ? null : 'Add the component to the object (Inspector → Add Component).',
      ),
      DiagnosticReportItem(
        title: 'Logic scripts up to date',
        category: 'Logic',
        status: stale.isEmpty ? HealthStatus.passed : HealthStatus.warning,
        details: stale.isEmpty ? 'Every logic\'s script matches its rows.' : _list(stale),
        recommendation: stale.isEmpty ? null : 'Reopen the project: Ember makes the scripts again from the rows.',
      ),
      if (controlled.isNotEmpty)
        DiagnosticReportItem(
          title: 'Logic controls',
          category: 'Logic',
          status: controlNotes.isEmpty ? HealthStatus.passed : HealthStatus.warning,
          details: controlNotes.isEmpty ? 'Player controls work with the keyboard and on phones.' : _list(controlNotes),
          recommendation: controlNotes.isEmpty
              ? null
              : 'Add on-screen controls in Project Settings → Phones and tablets, and keep one logic with controls per object.',
        ),
      if (offScreenUsed)
        DiagnosticReportItem(
          title: 'Logic camera',
          category: 'Logic',
          status: cameraNotes.isEmpty ? HealthStatus.passed : HealthStatus.warning,
          details: cameraNotes.isEmpty ? 'Every object with off-screen blocks has a Camera 2D in its scene.' : _list(cameraNotes),
          recommendation: cameraNotes.isEmpty
              ? null
              : 'Add a Camera 2D to the scene. Without one, objects always count as on the screen.',
        ),
      if (healthUsed)
        DiagnosticReportItem(
          title: 'Logic health',
          category: 'Logic',
          status: healthNotes.isNotEmpty ? HealthStatus.warning : (healthChecked > 0 ? HealthStatus.passed : HealthStatus.info),
          details: healthNotes.isNotEmpty
              ? _list(healthNotes)
              : (healthChecked > 0
                  ? 'Objects using health blocks have Health, and they can hurt what they touch.'
                  : 'Health blocks are used, but no object using them (or touched by them) was found to check.'),
          recommendation: healthNotes.isEmpty
              ? null
              : 'Add Health to the objects, and give the ones that hurt each other different teams (Health → Team).',
          actionLabel: needHealth.isEmpty || onAddHealth == null ? null : 'Add Health',
          action: needHealth.isEmpty || onAddHealth == null ? null : () => onAddHealth(needHealth.toList()),
        ),
      if (stateHints.isNotEmpty)
        DiagnosticReportItem(
          title: 'Logic states',
          category: 'Logic',
          status: HealthStatus.info,
          details: _list(stateHints),
          recommendation: 'A State value lists its states, so a typo becomes a problem you can see.',
          actionLabel: onOpenGameValues == null ? null : 'Game values',
          action: onOpenGameValues,
        ),
    ];
  }

  /// Health blocks acting on "the thing it touched", as the Doctor names them.
  static const _touchedLabels = {
    'act.damage': 'Hurt the thing it touched',
    'act.heal': 'Heal the thing it touched',
    'act.defeat': 'Take all the health of the thing it touched',
  };

  /// Blocks about health (and the two Health events).
  static const _healthBlocks = {'act.damage', 'act.heal', 'act.defeat', 'val.health', 'val.maxHealth', 'event.damaged', 'event.dies'};

  /// True if [use] needs Health on the object running it: a Health event, or
  /// hurting, healing or defeating "this".
  static bool _healthOnSelf(BlockDef def, BlockUse use) {
    if (def.id == 'event.damaged' || def.id == 'event.dies') return true;
    if (def.id != 'act.damage' && def.id != 'act.heal' && def.id != 'act.defeat') return false;
    return (use.args['who'] ?? def.slot('who')!.defaultValue) == 'self';
  }

  /// The team [o] fights for: its Health's team, else a `team:` tag (shots);
  /// null when it has neither (or, with [health], no Health: it can't be hurt).
  static String? _teamOf(({String scene, String name, Set<String> tags, List<(String, Map<String, dynamic>)> components}) o, {bool health = false}) {
    final h = o.components.where((c) => c.$1 == 'Health').firstOrNull;
    if (h != null) {
      final team = h.$2['team'];
      return team is String ? team : 'monster'; // a hand-edited file may hold anything
    }
    if (health) return null;
    for (final t in o.tags) {
      if (t.startsWith('team:')) return t.substring(5);
    }
    return null;
  }

  /// The "Add Health" fix: adds Health (as blocks add it, see
  /// [HealthComponent.forObject]) to every object called each name in its
  /// scene that has none. [sceneOf] finds a scene by name (null: skip it).
  /// Returns how many it added.
  static int addHealth(Iterable<({String scene, String name})> objects, EmberScene? Function(String scene) sceneOf) {
    var added = 0;
    for (final o in objects) {
      final scene = sceneOf(o.scene);
      if (scene == null) continue;
      for (final e in scene.allEntities.where((e) => e.name == o.name && !e.hasComponent<HealthComponent>()).toList()) {
        e.addComponent(HealthComponent.forObject(e));
        added++;
      }
    }
    return added;
  }

  /// Blocks that move an object with the arrow keys (player controls).
  static const _controlBlocks = {'act.platformControls', 'act.topDownControls', 'act.moveWithKeys'};

  /// [def] as it reads in the row, with [use]'s values: "Keep moving left at 100 pixels a second".
  static String _labelOf(BlockDef def, BlockUse use) => blockSentence(def, use).replaceAll(RegExp('[\r\n\u2028\u2029]'), ' ');

  /// The scenes with a Camera 2D the game uses for the screen: enabled, on
  /// an enabled object with a Transform 2D, with a design size.
  static Set<String> _scenesWithCamera(DoctorInput input) {
    final out = <String>{};
    void walk(String scene, Object? raw) {
      if (raw is! Map || raw['enabled'] == false) return;
      final components = (raw['components'] as List?) ?? const [];
      final has2D = components.any((c) => c is Map && c['type'] == 'Transform 2D');
      for (final c in components) {
        if (!has2D || c is! Map || c['type'] != 'Camera 2D') continue;
        final data = (c['data'] as Map?) ?? const {};
        final w = data['designWidth'], h = data['designHeight'];
        if (data['enabled'] != false && (w is! num || w > 0) && (h is! num || h > 0)) out.add(scene);
      }
      for (final child in (raw['children'] as List?) ?? const []) {
        walk(scene, child);
      }
    }

    for (final e in input.scenes.entries) {
      for (final raw in (e.value['entities'] as List?) ?? const []) {
        walk(e.key, raw);
      }
    }
    return out;
  }

  /// Every entity in every scene: where it is, its name, tags and components.
  static List<({String scene, String name, Set<String> tags, List<(String, Map<String, dynamic>)> components})> _entities(DoctorInput input) {
    final out = <({String scene, String name, Set<String> tags, List<(String, Map<String, dynamic>)> components})>[];
    void walk(String scene, Object? raw) {
      if (raw is! Map) return;
      out.add((
        scene: scene,
        name: raw['name'] as String? ?? 'Entity',
        tags: {for (final t in (raw['tags'] as List?) ?? const []) '$t'},
        components: [
          for (final c in (raw['components'] as List?) ?? const [])
            if (c is Map) (c['type'] as String? ?? '', (c['data'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{}),
        ],
      ));
      for (final child in (raw['children'] as List?) ?? const []) {
        walk(scene, child);
      }
    }

    for (final e in input.scenes.entries) {
      for (final raw in (e.value['entities'] as List?) ?? const []) {
        walk(e.key, raw);
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------

  static void _visitComponents(DoctorInput input, void Function(String scene, String entity, String type, Map<String, dynamic> data) visit) {
    void walk(String scene, Object? raw) {
      if (raw is! Map) return;
      final name = raw['name'] as String? ?? 'Entity';
      for (final c in (raw['components'] as List?) ?? const []) {
        if (c is Map) visit(scene, name, c['type'] as String? ?? '', (c['data'] as Map?)?.cast<String, dynamic>() ?? const {});
      }
      for (final child in (raw['children'] as List?) ?? const []) {
        walk(scene, child);
      }
    }

    for (final e in input.scenes.entries) {
      for (final raw in (e.value['entities'] as List?) ?? const []) {
        walk(e.key, raw);
      }
    }
  }

  static String _list(Iterable<String> things) {
    final l = things.toList();
    return l.take(5).join('\n') + (l.length > 5 ? '\n…and ${l.length - 5} more' : '');
  }

  static Future<bool> Function(String path) _defaultAssetExists(String projectPath) => (path) async {
        if (projectPath.isNotEmpty && !kIsWeb && File('$projectPath${Platform.pathSeparator}$path').existsSync()) return true;
        return await EmberAssets.instance.readBytes(path) != null;
      };

  static bool _onPath(String exe) {
    if (kIsWeb) return false;
    final names = Platform.isWindows ? ['$exe.bat', '$exe.exe', '$exe.cmd'] : [exe];
    final sep = Platform.isWindows ? ';' : ':';
    for (final dir in (Platform.environment['PATH'] ?? '').split(sep)) {
      for (final n in names) {
        if (dir.isNotEmpty && File('$dir${Platform.pathSeparator}$n').existsSync()) return true;
      }
    }
    return false;
  }

  static String? _androidSdk() {
    if (kIsWeb) return null;
    final env = Platform.environment;
    final candidates = [
      env['ANDROID_HOME'],
      env['ANDROID_SDK_ROOT'],
      if (Platform.isWindows && env['LOCALAPPDATA'] != null) '${env['LOCALAPPDATA']}\\Android\\Sdk',
      if (env['HOME'] != null) '${env['HOME']}/Library/Android/sdk',
      if (env['HOME'] != null) '${env['HOME']}/Android/Sdk',
    ];
    for (final c in candidates) {
      if (c != null && c.isNotEmpty && Directory(c).existsSync()) return c;
    }
    return null;
  }
}
