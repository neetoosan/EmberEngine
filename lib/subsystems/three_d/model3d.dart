import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart';
import '../../core/assets.dart';
import '../../core/component.dart';
import '../../core/entity.dart';
import '../../core/inspectable.dart';
import '../../core/transform3d.dart';
import 'components3d.dart';
import 'gltf.dart';
import 'mesh.dart';

/// Loads and keeps glTF models by project-relative path (the same lookup as
/// images: the game package, the project folder, the engine's own assets).
class ModelLibrary extends ChangeNotifier {
  static final ModelLibrary instance = ModelLibrary._();
  ModelLibrary._();

  final Map<String, GltfModel> _models = {};
  final Map<String, Future<GltfModel?>> _loading = {};

  /// Why a model could not be loaded, by path.
  final Map<String, String> errors = {};

  /// The model at [path] if it is loaded (otherwise starts loading it and returns null).
  GltfModel? get(String path) {
    if (path.isEmpty) return null;
    final m = _models[path];
    if (m == null && !errors.containsKey(path)) load(path);
    return m;
  }

  bool isLoaded(String path) => _models.containsKey(path);

  /// Puts an already-read model in the library (tests, importers).
  void put(String path, GltfModel model) {
    _models[path] = model;
    errors.remove(path);
    notifyListeners();
  }

  Future<GltfModel?> load(String path) {
    final have = _models[path];
    if (have != null) return SynchronousFuture(have);
    return _loading.putIfAbsent(path, () async {
      try {
        final bytes = await EmberAssets.instance.readBytes(path);
        if (bytes == null) throw GltfFormatException('file not found');
        final files = <String, Uint8List>{};
        if (!path.toLowerCase().endsWith('.glb')) {
          // A .gltf may keep its buffers in files next to it
          final dir = path.contains('/') ? path.substring(0, path.lastIndexOf('/') + 1) : '';
          for (final uri in GltfModel.externalUris(bytes)) {
            final data = await EmberAssets.instance.readBytes('$dir$uri');
            if (data != null) files[uri] = data;
          }
        }
        final model = GltfModel.parse(bytes, files: files);
        _models[path] = model;
        errors.remove(path);
        notifyListeners();
        return model;
      } catch (e) {
        errors[path] = '$e';
        debugPrint('Ember: could not load model "$path": $e');
        notifyListeners();
        return null;
      } finally {
        _loading.remove(path);
      }
    });
  }

  /// Loads every model in [paths] (the game's .glb/.gltf assets) before play,
  /// trying again any that failed earlier.
  Future<void> preload(Iterable<String> paths) async {
    for (final p in paths) {
      errors.remove(p);
    }
    await Future.wait([for (final p in paths) if (isModelPath(p)) load(p)]);
  }

  static bool isModelPath(String p) {
    final l = p.toLowerCase();
    return l.endsWith('.glb') || l.endsWith('.gltf');
  }

  /// Forgets a model so it is read again (it changed on disk).
  void invalidate(String path) {
    _models.remove(path);
    errors.remove(path);
    notifyListeners();
  }
}

/// Shows a glTF model (`.glb` / `.gltf`, e.g. exported from Blender): each
/// object of the file becomes a child entity with its name, transform and a
/// Mesh Renderer 3D, so scripts can reach parts with `self.child("Body")`.
///
/// Only the file path is saved; the parts are rebuilt from the file when the
/// scene loads (and for every copy made with `spawn`). Hints from Blender:
/// an object name ending in `-ground` is drawn as ground (under everything
/// else, like a plane), the custom property `depthBias` nudges draw order,
/// and `-noimp` leaves an object out.
class Model3DComponent extends EmberComponent {
  String _path;

  /// Show only the object of this name (and its children); empty: the whole file.
  String _node;

  Model3DComponent({this._path = '', this._node = ''});

  String get path => _path;
  set path(String value) {
    if (value == _path) return;
    _path = value;
    _rebuild();
  }

  String get node => _node;
  set node(String value) {
    if (value == _node) return;
    _node = value;
    _rebuild();
  }

  bool _built = false;
  final List<EmberEntity> _parts = [];
  AABB3D _bounds = AABB3D(Vector3.zero(), Vector3.zero());

  /// True once the file is loaded and the parts exist.
  bool get loaded => _built;

  /// Size of the model (model space, before this entity's scale).
  Vector3 get size => _bounds.size;
  AABB3D get bounds => _bounds;

  /// Why the model is not showing, or null.
  String? get problem {
    if (_path.isEmpty) return 'No model file chosen';
    final e = ModelLibrary.instance.errors[_path];
    if (e != null) return e;
    if (_built && _node.isNotEmpty && _parts.isEmpty) return 'No object called "$_node" in $_path';
    return null;
  }

  @override
  void attach(EmberEntity entity) {
    super.attach(entity);
    _build();
  }

  @override
  void detach() {
    _clear();
    ModelLibrary.instance.removeListener(_onLibrary);
    super.detach();
  }

  void _onLibrary() {
    if (!_built) _build();
  }

  void _rebuild() {
    _clear();
    _build();
    notifyListeners();
  }

  void _clear() {
    for (final p in _parts) {
      p.destroy();
    }
    _parts.clear();
    _built = false;
  }

  void _build() {
    final owner = entity;
    if (owner == null || _built || _path.isEmpty) return;
    final model = ModelLibrary.instance.get(_path);
    if (model == null) {
      // Builds when the file arrives (also after a failed load is retried)
      ModelLibrary.instance.removeListener(_onLibrary);
      ModelLibrary.instance.addListener(_onLibrary);
      return;
    }
    ModelLibrary.instance.removeListener(_onLibrary);
    _built = true;

    var roots = model.roots;
    if (_node.isNotEmpty) {
      final i = model.nodeNamed(_node);
      roots = i == null ? const [] : [i];
    } else if (roots.length == 1 && model.nodes[roots.first].mesh == null && model.nodes[roots.first].hasIdentityTransform) {
      // A Blender export is usually one empty holding the parts: the entity itself stands for it
      roots = model.nodes[roots.first].children;
    }
    final lo = Vector3.all(double.infinity), hi = Vector3.all(double.negativeInfinity);
    for (final r in roots) {
      final part = _buildNode(model, r, Matrix4.identity(), lo, hi, isRoot: _node.isNotEmpty);
      if (part != null) {
        owner.addChild(part);
        _parts.add(part);
      }
    }
    _bounds = lo.x == double.infinity ? AABB3D(Vector3.zero(), Vector3.zero()) : AABB3D(lo, hi);
    notifyListeners();
  }

  static String _cleanName(String name) => name.replaceAll(RegExp(r'-(ground|noimp)$', caseSensitive: false), '');

  EmberEntity? _buildNode(GltfModel model, int index, Matrix4 parent, Vector3 lo, Vector3 hi, {bool isRoot = false}) {
    final n = model.nodes[index];
    final lower = n.name.toLowerCase();
    if (lower.endsWith('-noimp')) return null;
    final ground = lower.endsWith('-ground') || n.extras['ground'] == true;
    final bias = (n.extras['depthBias'] as num?)?.toDouble() ?? 0;
    // Showing one object: it sits at this entity's origin
    final local = isRoot ? Matrix4.identity() : n.localMatrix;
    final world = parent * local;
    final e = EmberEntity(name: _cleanName(n.name))
      ..generated = true
      ..addComponent(isRoot
          ? Transform3DComponent()
          : Transform3DComponent(position: n.translation.clone(), rotation: Quaternion.copy(n.rotation), scale: n.scale.clone()));
    final prims = n.mesh == null ? const <GltfPrimitive>[] : model.meshes[n.mesh!];
    for (final (k, p) in prims.indexed) {
      MeshRenderer3DComponent renderer() => MeshRenderer3DComponent(customMesh: p.mesh, material: p.material.clone())
        ..ground = ground
        ..depthBias = bias;
      if (k == 0) {
        e.addComponent(renderer());
      } else {
        // More materials on one object: one child per extra material
        e.addChild(EmberEntity(name: '${e.name} ${k + 1}')
          ..generated = true
          ..addComponent(Transform3DComponent())
          ..addComponent(renderer()));
      }
      final b = p.mesh.bounds;
      for (final x in [b.min.x, b.max.x]) {
        for (final y in [b.min.y, b.max.y]) {
          for (final z in [b.min.z, b.max.z]) {
            final w = world.transform3(Vector3(x, y, z));
            lo.setValues(lo.x < w.x ? lo.x : w.x, lo.y < w.y ? lo.y : w.y, lo.z < w.z ? lo.z : w.z);
            hi.setValues(hi.x > w.x ? hi.x : w.x, hi.y > w.y ? hi.y : w.y, hi.z > w.z ? hi.z : w.z);
          }
        }
      }
    }
    for (final c in n.children) {
      final child = _buildNode(model, c, world, lo, hi);
      if (child != null) e.addChild(child);
    }
    return e;
  }

  @override
  String get displayName => 'Model 3D';

  @override
  List<InspectableProperty> get inspectableProperties => [
        InspectableProperty<String>(
          name: 'path',
          label: 'Model File',
          type: InspectableType.string,
          getter: () => _path,
          setter: (v) => path = v.trim(),
          tooltip: 'A .glb or .gltf file in the project, e.g. assets/models/car.glb',
        ),
        InspectableProperty<String>(
          name: 'node',
          label: 'Only Object',
          type: InspectableType.string,
          getter: () => _node,
          setter: (v) => node = v.trim(),
          tooltip: 'Show just this object of the file (empty: all of it)',
        ),
      ];

  @override
  Map<String, dynamic> toJson() => {'path': _path, if (_node.isNotEmpty) 'node': _node};

  @override
  void fromJson(Map<String, dynamic> json) {
    _path = json['path'] as String? ?? '';
    _node = json['node'] as String? ?? '';
    _rebuild();
  }

  @override
  Model3DComponent clone() => Model3DComponent(path: _path, node: _node);
}

/// Registers Model 3D for scene loading.
void registerModel3D() {
  ComponentRegistry.register('Model 3D', (json) => Model3DComponent()..fromJson(json));
}
