import 'dart:convert';
import 'dart:io';
import '../../core/scene.dart';
import '../../core/scene_serializer.dart';
import '../../core/touch_layout.dart';
import '../../subsystems/two_d/camera2d.dart';

/// Render pipeline modes supported by Ember Engine.
enum RenderPipelineMode {
  twoD('2D Flat & Pixel Pipeline (Flame)', '2D'),
  threeD('3D Viewport & Spatial Mesh Pipeline', '3D'),
  hybrid('Hybrid 2D + 3D Viewport Pipeline', 'Hybrid');

  final String label;
  final String shortCode;
  const RenderPipelineMode(this.label, this.shortCode);
}

/// How the exported game presents itself: name, icon, publisher, version
/// number for stores. Empty fields fall back to the project's own values.
class GameSettings {
  /// Name shown to players (window title, app name, browser tab). Empty: the project name.
  String displayName;

  /// Who makes the game (shown in Windows file properties and installers). Empty: the author.
  String publisher;

  /// Increases with every release a store sees (Android version code). At least 1.
  int buildNumber;

  /// Android application id, e.g. com.mystudio.mygame. Empty: made from the name.
  String appId;

  /// Project-relative square PNG (e.g. assets/icon/icon.png). Empty: the Ember icon.
  String iconPath;

  /// MSIX package name (Partner Center: Package/Identity/Name). Empty: made from the app id.
  String msixName;

  /// MSIX publisher (Partner Center: Package/Identity/Publisher, e.g. CN=1A2B...). Empty: `CN=<publisher>`.
  String msixPublisher;

  /// Phones and tablets: "landscape", "portrait" or "auto". Empty (projects
  /// made before this setting): from the first scene's camera shape.
  String orientation;

  /// Phones and tablets: the on-screen controls. Null (projects made before
  /// this setting): the classic joystick, Sprint, Fire and Jump.
  TouchLayout? touch;

  GameSettings({
    this.displayName = '',
    this.publisher = '',
    this.buildNumber = 1,
    this.appId = '',
    this.iconPath = '',
    this.msixName = '',
    this.msixPublisher = '',
    this.orientation = '',
    this.touch,
  });

  /// The on-screen controls the game shows on touch screens.
  TouchLayout get touchLayout => touch ?? TouchLayout.classic();

  Map<String, dynamic> toJson() => {
        if (displayName.isNotEmpty) 'displayName': displayName,
        if (publisher.isNotEmpty) 'publisher': publisher,
        'buildNumber': buildNumber,
        if (appId.isNotEmpty) 'appId': appId,
        if (iconPath.isNotEmpty) 'iconPath': iconPath,
        if (msixName.isNotEmpty) 'msixName': msixName,
        if (msixPublisher.isNotEmpty) 'msixPublisher': msixPublisher,
        if (orientation.isNotEmpty) 'orientation': orientation,
        if (touch != null) 'touch': touch!.toJson(),
      };

  factory GameSettings.fromJson(Object? json) {
    if (json is! Map) return GameSettings();
    return GameSettings(
      displayName: json['displayName'] as String? ?? '',
      publisher: json['publisher'] as String? ?? '',
      buildNumber: ((json['buildNumber'] as num?)?.toInt() ?? 1).clamp(1, 2100000000),
      appId: json['appId'] as String? ?? '',
      iconPath: json['iconPath'] as String? ?? '',
      msixName: json['msixName'] as String? ?? '',
      msixPublisher: json['msixPublisher'] as String? ?? '',
      orientation: json['orientation'] as String? ?? '',
      touch: json['touch'] == null ? null : TouchLayout.fromJson(json['touch']),
    );
  }

  /// A valid Android application id: two or more dot-separated parts of letters, digits and _ (each starting with a letter).
  static bool isValidAppId(String id) => RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$').hasMatch(id);

  /// An MSIX package name: 3 to 50 letters, digits, dots and dashes.
  static bool isValidMsixName(String name) => RegExp(r'^[A-Za-z0-9.\-]{3,50}$').hasMatch(name) && !name.endsWith('.');

  /// An MSIX publisher: a certificate subject such as CN=My Studio or CN=1A2B3C4D-....
  static bool isValidMsixPublisher(String p) => RegExp(r'^CN=[^,=]+(,\s*[A-Z]+=[^,=]+)*$').hasMatch(p.trim());

  /// A version like 1.0.0 (one to three numbers).
  static bool isValidVersion(String v) => RegExp(r'^\d{1,5}(\.\d{1,5}){0,2}$').hasMatch(v);
}

/// Metadata model representing an Ember Project.
class EmberProject {
  final String id;
  String name;
  String version;
  String author;
  String description;
  RenderPipelineMode renderPipeline;
  DateTime createdAt;
  DateTime lastModified;
  String defaultSceneName;
  String path;

  /// In-memory or bundled scenes keyed by scene name.
  final Map<String, EmberScene> scenes = {};

  /// Custom user scripts stored in the project (filename -> source code).
  final Map<String, String> scripts = {};

  /// Custom project asset metadata or paths.
  final List<String> assets = [];

  /// How the exported game presents itself (name, icon, publisher, store version).
  GameSettings game = GameSettings();

  /// The name players see.
  String get gameTitle => game.displayName.trim().isEmpty ? name : game.displayName.trim();

  /// Who makes the game.
  String get publisherName => game.publisher.trim().isEmpty ? author : game.publisher.trim();

  /// Which way the game faces on phones: the setting, or (when unset) the
  /// shape of the first scene's 2D camera (taller than wide: portrait).
  GameOrientation get orientation {
    final set = GameOrientation.byName(game.orientation);
    if (set != null) return set;
    if (scenes.isEmpty) return GameOrientation.landscape;
    for (final cam in activeScene.componentsOf<Camera2DComponent>()) {
      if (cam.designWidth > 0 && cam.designHeight > cam.designWidth) return GameOrientation.portrait;
      return GameOrientation.landscape;
    }
    return GameOrientation.landscape;
  }

  EmberProject({
    required this.id,
    required this.name,
    this.version = '1.0.0',
    this.author = 'Ember Developer',
    this.description = 'Created with Ember Engine',
    this.renderPipeline = RenderPipelineMode.hybrid,
    DateTime? createdAt,
    DateTime? lastModified,
    this.defaultSceneName = 'MainScene',
    String? path,
  })  : createdAt = createdAt ?? DateTime.now(),
        lastModified = lastModified ?? DateTime.now(),
        path = path ?? 'projects/${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9_]'), '_')}';

  /// Returns the default active scene for this project.
  EmberScene get activeScene {
    if (scenes.containsKey(defaultSceneName)) {
      return scenes[defaultSceneName]!;
    }
    if (scenes.isNotEmpty) {
      return scenes.values.first;
    }
    final fallback = renderPipeline == RenderPipelineMode.twoD
        ? EmberScene.createDefault2DScene()
        : EmberScene.createDefault3DScene();
    scenes[defaultSceneName] = fallback;
    return fallback;
  }

  /// Serializes project manifest to JSON.
  Map<String, dynamic> toJson() {
    final serializedScenes = <String, dynamic>{};
    for (final entry in scenes.entries) {
      serializedScenes[entry.key] = SceneSerializer.serializeScene(entry.value);
    }

    return {
      'id': id,
      'name': name,
      'path': path,
      'version': version,
      'author': author,
      'description': description,
      'renderPipeline': renderPipeline.name,
      'createdAt': createdAt.toIso8601String(),
      'lastModified': lastModified.toIso8601String(),
      'defaultSceneName': defaultSceneName,
      'scenes': serializedScenes,
      'scripts': scripts,
      'assets': assets,
      'game': game.toJson(),
    };
  }

  /// Deserializes project manifest from JSON.
  factory EmberProject.fromJson(Map<String, dynamic> json) {
    final pipelineName = json['renderPipeline'] as String? ?? 'hybrid';
    final pipeline = RenderPipelineMode.values.firstWhere(
      (p) => p.name == pipelineName,
      orElse: () => RenderPipelineMode.hybrid,
    );

    final project = EmberProject(
      id: json['id'] as String? ?? 'proj_${DateTime.now().millisecondsSinceEpoch}',
      name: json['name'] as String? ?? 'Untitled Ember Project',
      path: json['path'] as String?,
      version: json['version'] as String? ?? '1.0.0',
      author: json['author'] as String? ?? 'Ember Developer',
      description: json['description'] as String? ?? '',
      renderPipeline: pipeline,
      createdAt: json['createdAt'] != null ? DateTime.tryParse(json['createdAt'] as String) : null,
      lastModified: json['lastModified'] != null ? DateTime.tryParse(json['lastModified'] as String) : null,
      defaultSceneName: json['defaultSceneName'] as String? ?? 'MainScene',
    );

    // Restore scenes
    if (json['scenes'] is Map) {
      final sceneMap = json['scenes'] as Map<String, dynamic>;
      for (final entry in sceneMap.entries) {
        if (entry.value is String) {
          project.scenes[entry.key] = SceneSerializer.deserializeScene(
            entry.value as String,
          );
        } else if (entry.value is Map) {
          project.scenes[entry.key] = SceneSerializer.deserializeSceneFromMap(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }

    // Restore scripts
    if (json['scripts'] is Map) {
      final scriptMap = json['scripts'] as Map<String, dynamic>;
      for (final entry in scriptMap.entries) {
        project.scripts[entry.key] = entry.value.toString();
      }
    }

    // Restore assets
    if (json['assets'] is List) {
      project.assets.addAll((json['assets'] as List).map((e) => e.toString()));
    }
    project.game = GameSettings.fromJson(json['game']);

    return project;
  }
}

/// Metadata item for recent projects in the Startup Hub.
class RecentProjectInfo {
  final String id;
  final String name;
  final String path;
  final String templateName;
  final RenderPipelineMode renderPipeline;
  final DateTime lastOpened;
  final bool isPinned;
  final String? previewSnippet;

  const RecentProjectInfo({
    required this.id,
    required this.name,
    required this.path,
    required this.templateName,
    required this.renderPipeline,
    required this.lastOpened,
    this.isPinned = false,
    this.previewSnippet,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'path': path,
        'templateName': templateName,
        'renderPipeline': renderPipeline.name,
        'lastOpened': lastOpened.toIso8601String(),
        'isPinned': isPinned,
        'previewSnippet': previewSnippet,
      };

  factory RecentProjectInfo.fromJson(Map<String, dynamic> json) {
    final pipelineName = json['renderPipeline'] as String? ?? 'hybrid';
    final pipeline = RenderPipelineMode.values.firstWhere(
      (p) => p.name == pipelineName,
      orElse: () => RenderPipelineMode.hybrid,
    );

    return RecentProjectInfo(
      id: json['id'] as String? ?? 'recent_${DateTime.now().millisecondsSinceEpoch}',
      name: json['name'] as String? ?? 'Untitled Project',
      path: json['path'] as String? ?? 'projects/untitled',
      templateName: json['templateName'] as String? ?? 'Blank Canvas',
      renderPipeline: pipeline,
      lastOpened: json['lastOpened'] != null
          ? DateTime.tryParse(json['lastOpened'] as String) ?? DateTime.now()
          : DateTime.now(),
      isPinned: json['isPinned'] as bool? ?? false,
      previewSnippet: json['previewSnippet'] as String?,
    );
  }
}

/// Manages recent projects persistence and list querying.
class RecentProjectsManager {
  static final RecentProjectsManager _instance = RecentProjectsManager._();
  static RecentProjectsManager get instance => _instance;
  RecentProjectsManager._();

  final List<RecentProjectInfo> _recentProjects = [];

  /// Where the list is persisted; null keeps it in memory only (e.g. in tests).
  File? _storageFile;

  List<RecentProjectInfo> get recentProjects => List.unmodifiable(_recentProjects);

  /// Loads the saved list from [file] and persists every later change to it.
  Future<void> attachStorage(File file) async {
    _storageFile = file;
    if (await file.exists()) {
      deserialize(await file.readAsString());
    }
  }

  Future<void> _pendingWrite = Future.value();

  /// Queues a write of the current list; writes never overlap on the same file.
  void _persist() {
    final file = _storageFile;
    if (file == null) return;
    final snapshot = serialize();
    _pendingWrite = _pendingWrite
        .then((_) => file.writeAsString(snapshot, flush: true))
        .then((_) {}, onError: (Object _) {});
  }

  /// Completes once every queued write has reached disk.
  Future<void> flush() => _pendingWrite;

  void addOrUpdateRecent(RecentProjectInfo info) {
    _recentProjects.removeWhere((p) => p.id == info.id || p.path == info.path);
    _recentProjects.insert(0, info);
    if (_recentProjects.length > 25) {
      _recentProjects.removeLast();
    }
    _persist();
  }

  void removeRecent(String id) {
    _recentProjects.removeWhere((p) => p.id == id);
    _persist();
  }

  void togglePin(String id) {
    final index = _recentProjects.indexWhere((p) => p.id == id);
    if (index != -1) {
      final item = _recentProjects[index];
      _recentProjects[index] = RecentProjectInfo(
        id: item.id,
        name: item.name,
        path: item.path,
        templateName: item.templateName,
        renderPipeline: item.renderPipeline,
        lastOpened: item.lastOpened,
        isPinned: !item.isPinned,
        previewSnippet: item.previewSnippet,
      );
      _persist();
    }
  }

  List<RecentProjectInfo> search(String query) {
    if (query.trim().isEmpty) return recentProjects;
    final q = query.toLowerCase();
    return _recentProjects
        .where((p) =>
            p.name.toLowerCase().contains(q) ||
            p.templateName.toLowerCase().contains(q) ||
            p.path.toLowerCase().contains(q))
        .toList();
  }

  String serialize() {
    return jsonEncode(_recentProjects.map((p) => p.toJson()).toList());
  }

  void deserialize(String jsonStr) {
    try {
      final list = jsonDecode(jsonStr);
      if (list is List) {
        _recentProjects.clear();
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            _recentProjects.add(RecentProjectInfo.fromJson(item));
          }
        }
      }
    } catch (_) {
      // Corrupt file: start with an empty list rather than failing to launch.
    }
  }
}
