import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/painting.dart' show Color;
import 'package:vector_math/vector_math_64.dart';
import 'material.dart';
import 'mesh.dart';

/// A glTF file that could not be read.
class GltfFormatException implements Exception {
  final String message;
  GltfFormatException(this.message);
  @override
  String toString() => 'glTF: $message';
}

/// One drawable part of a glTF mesh: triangles with a single material.
class GltfPrimitive {
  final Mesh3D mesh;
  final Material3D material;
  GltfPrimitive(this.mesh, this.material);
}

/// A node of the glTF scene graph (a Blender object): its local transform,
/// optional mesh, children, and any custom properties ("extras").
class GltfNode {
  final String name;
  final Vector3 translation;
  final Quaternion rotation;
  final Vector3 scale;
  final int? mesh;
  final List<int> children;
  final Map<String, dynamic> extras;

  GltfNode({required this.name, required this.translation, required this.rotation, required this.scale, this.mesh, this.children = const [], this.extras = const {}});

  bool get hasIdentityTransform =>
      translation.length2 < 1e-12 && (rotation.w.abs() - 1).abs() < 1e-9 && (scale - Vector3.all(1)).length2 < 1e-12;

  Matrix4 get localMatrix => Matrix4.compose(translation, rotation, scale);
}

/// A glTF 2.0 model (`.glb`, or `.gltf` with its buffers), read in pure Dart.
///
/// Reads meshes (positions, normals, indices; triangle lists, strips and
/// fans), node hierarchies with translation / rotation / scale or a matrix,
/// and materials: base colour, metallic, roughness, emissive (with
/// `KHR_materials_emissive_strength`) and alpha. Textures, skins and
/// animations are not read yet.
///
/// glTF and Ember agree on axes (Y up, -Z forward, metres) and on
/// counter-clockwise front faces, so nothing is converted.
class GltfModel {
  final List<GltfNode> nodes;

  /// Each glTF mesh as its primitives (one per material).
  final List<List<GltfPrimitive>> meshes;

  /// The nodes of the default scene.
  final List<int> roots;

  GltfModel(this.nodes, this.meshes, this.roots);

  /// The node called [name], or null.
  int? nodeNamed(String name) {
    for (var i = 0; i < nodes.length; i++) {
      if (nodes[i].name == name) return i;
    }
    return null;
  }

  int get triangleCount {
    var n = 0;
    void visit(int i, int times) {
      final node = nodes[i];
      if (node.mesh != null) {
        for (final p in meshes[node.mesh!]) {
          n += p.mesh.triangles.length * times;
        }
      }
      for (final c in node.children) {
        visit(c, times);
      }
    }

    for (final r in roots) {
      visit(r, 1);
    }
    return n;
  }

  /// The box around every mesh in the default scene, in model space.
  AABB3D get bounds {
    final lo = Vector3.all(double.infinity), hi = Vector3.all(double.negativeInfinity);
    void visit(int i, Matrix4 parent) {
      final node = nodes[i];
      final m = parent * node.localMatrix;
      if (node.mesh != null) {
        for (final p in meshes[node.mesh!]) {
          final b = p.mesh.bounds;
          for (final corner in [
            for (final x in [b.min.x, b.max.x])
              for (final y in [b.min.y, b.max.y])
                for (final z in [b.min.z, b.max.z]) Vector3(x, y, z)
          ]) {
            final w = m.transform3(corner);
            lo.setValues(math.min(lo.x, w.x), math.min(lo.y, w.y), math.min(lo.z, w.z));
            hi.setValues(math.max(hi.x, w.x), math.max(hi.y, w.y), math.max(hi.z, w.z));
          }
        }
      }
      for (final c in node.children) {
        visit(c, m);
      }
    }

    for (final r in roots) {
      visit(r, Matrix4.identity());
    }
    if (lo.x == double.infinity) return AABB3D(Vector3.zero(), Vector3.zero());
    return AABB3D(lo, hi);
  }

  /// Files a `.gltf` (text) refers to for its buffers; empty for a `.glb`.
  static List<String> externalUris(Uint8List bytes) {
    if (bytes.length >= 4 && ByteData.sublistView(bytes).getUint32(0, Endian.little) == _glbMagic) return const [];
    try {
      final json = jsonDecode(utf8.decode(bytes));
      return [
        for (final b in (json['buffers'] as List? ?? const []))
          if (b is Map && b['uri'] is String && !(b['uri'] as String).startsWith('data:')) Uri.decodeComponent(b['uri'] as String),
      ];
    } catch (_) {
      return const [];
    }
  }

  static const _glbMagic = 0x46546C67; // "glTF"
  static const _jsonChunk = 0x4E4F534A;
  static const _binChunk = 0x004E4942;

  /// Reads a `.glb` file, or the text of a `.gltf` file. External buffers of
  /// a `.gltf` are looked up in [files] by their uri.
  static GltfModel parse(Uint8List bytes, {Map<String, Uint8List> files = const {}}) {
    if (bytes.length >= 12 && ByteData.sublistView(bytes).getUint32(0, Endian.little) == _glbMagic) {
      return _parseGlb(bytes);
    }
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } catch (e) {
      throw GltfFormatException('not a .glb or .gltf file');
    }
    if (json is! Map<String, dynamic>) throw GltfFormatException('the JSON is not an object');
    return _Reader(json, null, files).read();
  }

  static GltfModel _parseGlb(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final version = data.getUint32(4, Endian.little);
    if (version != 2) throw GltfFormatException('glTF version $version (only 2 is supported)');
    final length = math.min(data.getUint32(8, Endian.little), bytes.length);
    Map<String, dynamic>? json;
    Uint8List? bin;
    var at = 12;
    while (at + 8 <= length) {
      final chunkLength = data.getUint32(at, Endian.little);
      final type = data.getUint32(at + 4, Endian.little);
      final start = at + 8;
      if (start + chunkLength > length) throw GltfFormatException('a chunk runs past the end of the file');
      final chunk = Uint8List.sublistView(bytes, start, start + chunkLength);
      if (type == _jsonChunk) {
        json = jsonDecode(utf8.decode(chunk)) as Map<String, dynamic>;
      } else if (type == _binChunk && bin == null) {
        bin = chunk;
      }
      at = start + ((chunkLength + 3) & ~3);
    }
    if (json == null) throw GltfFormatException('no JSON chunk');
    return _Reader(json, bin, const {}).read();
  }
}

class _Reader {
  final Map<String, dynamic> json;
  final Uint8List? glbBin;
  final Map<String, Uint8List> files;
  final Map<int, Uint8List> _buffers = {};

  _Reader(this.json, this.glbBin, this.files);

  List<dynamic> _list(String key) => json[key] as List<dynamic>? ?? const [];

  GltfModel read() {
    final asset = json['asset'];
    final version = asset is Map ? '${asset['version']}' : '';
    if (!version.startsWith('2')) throw GltfFormatException('glTF version "$version" (only 2.x is supported)');

    final materials = [for (final m in _list('materials')) _material(m as Map<String, dynamic>)];
    final meshes = <List<GltfPrimitive>>[];
    for (final (i, m) in _list('meshes').indexed) {
      final mesh = m as Map<String, dynamic>;
      final name = mesh['name'] as String? ?? 'Mesh $i';
      final prims = <GltfPrimitive>[];
      for (final (k, p) in (mesh['primitives'] as List? ?? const []).indexed) {
        final prim = _primitive(p as Map<String, dynamic>, '$name.$k');
        if (prim == null) continue;
        final mi = (p['material'] as num?)?.toInt();
        prims.add(GltfPrimitive(prim, mi != null && mi < materials.length ? materials[mi].clone() : Material3D(color: const Color(0xFFCCCCCC))));
      }
      meshes.add(prims);
    }

    final nodes = <GltfNode>[];
    for (final (i, n) in _list('nodes').indexed) {
      nodes.add(_node(n as Map<String, dynamic>, i));
    }

    List<int> roots;
    final scenes = _list('scenes');
    final sceneIndex = (json['scene'] as num?)?.toInt() ?? 0;
    if (scenes.isNotEmpty && sceneIndex < scenes.length) {
      roots = [for (final r in ((scenes[sceneIndex] as Map)['nodes'] as List? ?? const [])) (r as num).toInt()];
    } else {
      final children = {for (final n in nodes) ...n.children};
      roots = [for (var i = 0; i < nodes.length; i++) if (!children.contains(i)) i];
    }
    roots = [for (final r in roots) if (r >= 0 && r < nodes.length) r];
    return GltfModel(nodes, meshes, roots);
  }

  GltfNode _node(Map<String, dynamic> n, int i) {
    var t = Vector3.zero(), s = Vector3.all(1);
    var r = Quaternion.identity();
    final matrix = n['matrix'] as List?;
    if (matrix != null && matrix.length == 16) {
      final m = Matrix4.fromList([for (final v in matrix) (v as num).toDouble()]);
      m.decompose(t, r, s);
    } else {
      final tl = n['translation'] as List?, rl = n['rotation'] as List?, sl = n['scale'] as List?;
      if (tl != null && tl.length == 3) t = Vector3((tl[0] as num).toDouble(), (tl[1] as num).toDouble(), (tl[2] as num).toDouble());
      if (rl != null && rl.length == 4) {
        r = Quaternion((rl[0] as num).toDouble(), (rl[1] as num).toDouble(), (rl[2] as num).toDouble(), (rl[3] as num).toDouble());
      }
      if (sl != null && sl.length == 3) s = Vector3((sl[0] as num).toDouble(), (sl[1] as num).toDouble(), (sl[2] as num).toDouble());
    }
    final meshCount = _list('meshes').length;
    final mesh = (n['mesh'] as num?)?.toInt();
    return GltfNode(
      name: n['name'] as String? ?? 'Node $i',
      translation: t,
      rotation: r,
      scale: s,
      mesh: mesh != null && mesh < meshCount ? mesh : null,
      children: [for (final c in (n['children'] as List? ?? const [])) (c as num).toInt()],
      extras: n['extras'] is Map ? (n['extras'] as Map).cast<String, dynamic>() : const {},
    );
  }

  // --- Materials --------------------------------------------------------------

  static double _toSrgb(double c) {
    final v = c.clamp(0.0, 1.0);
    return v <= 0.0031308 ? v * 12.92 : 1.055 * math.pow(v, 1 / 2.4) - 0.055;
  }

  static Color _colour(double r, double g, double b, double a) =>
      Color.from(alpha: a.clamp(0.0, 1.0), red: _toSrgb(r), green: _toSrgb(g), blue: _toSrgb(b));

  /// glTF factors are linear; Ember colours are sRGB. Ember's emission blends
  /// a mesh toward its own colour, so a strongly glowing material takes the
  /// emissive hue as its colour.
  Material3D _material(Map<String, dynamic> m) {
    final pbr = m['pbrMetallicRoughness'] as Map<String, dynamic>? ?? const {};
    final base = [for (final v in (pbr['baseColorFactor'] as List? ?? const [1, 1, 1, 1])) (v as num).toDouble()];
    final metallic = (pbr['metallicFactor'] as num?)?.toDouble() ?? 1;
    final roughness = (pbr['roughnessFactor'] as num?)?.toDouble() ?? 1;
    final ext = m['extensions'] as Map<String, dynamic>? ?? const {};
    final strength = ((ext['KHR_materials_emissive_strength'] as Map?)?['emissiveStrength'] as num?)?.toDouble() ?? 1;
    final e = [for (final v in (m['emissiveFactor'] as List? ?? const [0, 0, 0])) (v as num).toDouble() * strength];
    final glow = e.fold<double>(0, math.max);
    final alpha = (m['alphaMode'] as String?) == 'BLEND' ? (base.length > 3 ? base[3] : 1.0) : 1.0;

    var colour = _colour(base[0], base[1], base[2], alpha);
    var emission = 0.0;
    if (glow > 1e-3) {
      emission = glow.clamp(0.0, 1.0).toDouble();
      final baseBright = math.max(base[0], math.max(base[1], base[2]));
      if (emission >= 0.5 || baseBright < 0.02) colour = _colour(e[0] / glow, e[1] / glow, e[2] / glow, alpha);
    }
    return Material3D(color: colour, metallic: metallic.clamp(0.0, 1.0), roughness: roughness.clamp(0.0, 1.0), emission: emission, opacity: alpha);
  }

  // --- Buffers and accessors -----------------------------------------------------

  Uint8List _buffer(int index) => _buffers.putIfAbsent(index, () {
        final buffers = _list('buffers');
        if (index >= buffers.length) throw GltfFormatException('buffer $index does not exist');
        final b = buffers[index] as Map<String, dynamic>;
        final uri = b['uri'] as String?;
        if (uri == null) {
          final bin = glbBin;
          if (bin == null) throw GltfFormatException('buffer $index has no data');
          return bin;
        }
        if (uri.startsWith('data:')) {
          final comma = uri.indexOf(',');
          if (comma < 0 || !uri.substring(0, comma).endsWith(';base64')) throw GltfFormatException('buffer $index: unsupported data uri');
          return base64Decode(uri.substring(comma + 1));
        }
        final file = files[Uri.decodeComponent(uri)] ?? files[uri];
        if (file == null) throw GltfFormatException('buffer file "$uri" is missing');
        return file;
      });

  static const _componentSize = {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4};
  static const _typeCount = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT2': 4, 'MAT3': 9, 'MAT4': 16};

  /// The values of accessor [index], flattened, and how many per element.
  (List<double>, int) _accessor(int index) {
    final accessors = _list('accessors');
    if (index < 0 || index >= accessors.length) throw GltfFormatException('accessor $index does not exist');
    final a = accessors[index] as Map<String, dynamic>;
    final count = (a['count'] as num).toInt();
    final type = _typeCount[a['type']] ?? (throw GltfFormatException('accessor $index: unknown type ${a['type']}'));
    final ct = (a['componentType'] as num).toInt();
    final size = _componentSize[ct] ?? (throw GltfFormatException('accessor $index: unknown component type $ct'));
    final normalized = a['normalized'] as bool? ?? false;
    final out = List<double>.filled(count * type, 0);
    final viewIndex = (a['bufferView'] as num?)?.toInt();
    if (viewIndex == null) return (out, type); // all zeros (sparse accessors are not read)
    final view = _list('bufferViews')[viewIndex] as Map<String, dynamic>;
    final buffer = _buffer((view['buffer'] as num).toInt());
    final start = ((view['byteOffset'] as num?)?.toInt() ?? 0) + ((a['byteOffset'] as num?)?.toInt() ?? 0);
    final stride = (view['byteStride'] as num?)?.toInt() ?? type * size;
    final data = ByteData.sublistView(buffer);
    final last = start + (count - 1) * stride + type * size;
    if (count > 0 && last > buffer.length) throw GltfFormatException('accessor $index runs past the end of its buffer');
    for (var i = 0; i < count; i++) {
      final at = start + i * stride;
      for (var k = 0; k < type; k++) {
        final o = at + k * size;
        out[i * type + k] = switch (ct) {
          5126 => data.getFloat32(o, Endian.little),
          5125 => data.getUint32(o, Endian.little).toDouble(),
          5123 => normalized ? data.getUint16(o, Endian.little) / 65535 : data.getUint16(o, Endian.little).toDouble(),
          5122 => normalized ? math.max(data.getInt16(o, Endian.little) / 32767, -1.0) : data.getInt16(o, Endian.little).toDouble(),
          5121 => normalized ? data.getUint8(o) / 255 : data.getUint8(o).toDouble(),
          _ => normalized ? math.max(data.getInt8(o) / 127, -1.0) : data.getInt8(o).toDouble(),
        };
      }
    }
    return (out, type);
  }

  // --- Meshes -------------------------------------------------------------------

  Mesh3D? _primitive(Map<String, dynamic> p, String name) {
    final mode = (p['mode'] as num?)?.toInt() ?? 4;
    if (mode != 4 && mode != 5 && mode != 6) return null; // points and lines are not drawn
    final attrs = p['attributes'] as Map<String, dynamic>? ?? const {};
    final posIndex = (attrs['POSITION'] as num?)?.toInt();
    if (posIndex == null) return null;
    final (pos, pc) = _accessor(posIndex);
    if (pc != 3) throw GltfFormatException('$name: POSITION must be VEC3');
    final count = pos.length ~/ 3;
    List<double>? nor;
    final norIndex = (attrs['NORMAL'] as num?)?.toInt();
    if (norIndex != null) {
      final (n, nc) = _accessor(norIndex);
      if (nc == 3 && n.length == pos.length) nor = n;
    }
    List<double>? uv;
    final uvIndex = (attrs['TEXCOORD_0'] as num?)?.toInt();
    if (uvIndex != null) {
      final (u, uc) = _accessor(uvIndex);
      if (uc == 2 && u.length == count * 2) uv = u;
    }

    // Triangle corner list
    final List<int> corners;
    final indexAccessor = (p['indices'] as num?)?.toInt();
    final order = indexAccessor == null ? [for (var i = 0; i < count; i++) i] : [for (final v in _accessor(indexAccessor).$1) v.toInt()];
    if (mode == 4) {
      corners = order.sublist(0, order.length - order.length % 3);
    } else if (mode == 5) {
      corners = [
        for (var i = 0; i + 2 < order.length; i++)
          ...(i.isEven ? [order[i], order[i + 1], order[i + 2]] : [order[i + 1], order[i], order[i + 2]])
      ];
    } else {
      corners = [for (var i = 1; i + 1 < order.length; i++) ...[order[0], order[i], order[i + 1]]];
    }
    for (final c in corners) {
      if (c < 0 || c >= count) throw GltfFormatException('$name: an index points past the vertices');
    }

    Vector3 at(int i) => Vector3(pos[i * 3], pos[i * 3 + 1], pos[i * 3 + 2]);
    if (nor != null) {
      final vertices = [
        for (var i = 0; i < count; i++)
          Vertex3D(
            position: at(i),
            normal: Vector3(nor[i * 3], nor[i * 3 + 1], nor[i * 3 + 2]),
            uv: uv == null ? Vector2.zero() : Vector2(uv[i * 2], uv[i * 2 + 1]),
          ),
      ];
      final triangles = [for (var t = 0; t + 2 < corners.length; t += 3) Triangle3D(corners[t], corners[t + 1], corners[t + 2])];
      return Mesh3D(name: name, vertices: vertices, triangles: triangles);
    }
    // No normals: every triangle gets its own corners with the face normal (flat shading)
    final vertices = <Vertex3D>[];
    final triangles = <Triangle3D>[];
    for (var t = 0; t + 2 < corners.length; t += 3) {
      final a = at(corners[t]), b = at(corners[t + 1]), c = at(corners[t + 2]);
      final n = (b - a).cross(c - a);
      if (n.length2 > 0) n.normalize();
      final base = vertices.length;
      for (final (k, v) in [a, b, c].indexed) {
        final i = corners[t + k];
        vertices.add(Vertex3D(position: v, normal: n.clone(), uv: uv == null ? Vector2.zero() : Vector2(uv[i * 2], uv[i * 2 + 1])));
      }
      triangles.add(Triangle3D(base, base + 1, base + 2));
    }
    return Mesh3D(name: name, vertices: vertices, triangles: triangles);
  }
}
