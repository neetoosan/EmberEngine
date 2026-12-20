"""Ember Rush: low-poly cars and a neon city kit, built in Blender and exported
as glTF binaries (.glb) for Ember Engine.

    blender --background --factory-startup --python tool/blender/rush_models.py -- assets/templates/rush/models [--preview out.png]

Every model is an empty named after it (Sedan, Tower...) with one child object
per material (Body, Glass, Wheels, Headlights...). Ember imports each child as
an entity with that name, so scripts can recolour `Body` or hide `Glow`.

Hints for Ember, in the object name or as custom properties (glTF "extras"):
  name ending "-ground"     drawn as part of the ground (under everything else)
  custom property depthBias draw-order nudge in metres (thin strips on walls)

Conventions: metres, Blender +Y is the front (glTF -Z), +Z up, origin on the
ground at the middle of the footprint. Emissive materials glow in Ember.
Kept to a few hundred triangles per car and about a hundred per building:
Ember draws 3D on the CPU.
"""
import math
import os
import sys

import bmesh
import bpy

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = os.path.abspath(ARGS[0] if ARGS else "assets/templates/rush/models")
PREVIEW = ARGS[ARGS.index("--preview") + 1] if "--preview" in ARGS else None
ONLY = ARGS[ARGS.index("--only") + 1].split(",") if "--only" in ARGS else None  # preview just these


# ---------------------------------------------------------------------------
# Materials


def _lin(c):
    """sRGB 0..1 to linear (Blender colours are linear)."""
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _rgb(hex_colour):
    h = hex_colour.lstrip("#")
    return tuple(_lin(int(h[i:i + 2], 16) / 255) for i in (0, 2, 4))


def material(name, colour, metallic=0.1, roughness=0.6, glow=None, strength=1.0):
    """A Principled BSDF material; [glow] makes it emissive (that colour, times [strength])."""
    m = bpy.data.materials.new(name)
    try:
        m.use_nodes = True  # always on (and deprecated) in newer Blender
    except AttributeError:
        pass
    bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (*_rgb(colour), 1)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if glow:
        bsdf.inputs["Emission Color"].default_value = (*_rgb(glow), 1)
        bsdf.inputs["Emission Strength"].default_value = strength
    m.diffuse_color = (*_rgb(glow or colour), 1)  # viewport / Workbench preview
    return m


# ---------------------------------------------------------------------------
# Geometry: parts that share a material are collected into one mesh


class Geo:
    """Vertices and faces of one part. Closed shapes get outward normals
    automatically; open ones (planes, strips) are wound by hand."""

    def __init__(self):
        self.verts, self.closed, self.open = [], [], []

    def _add(self, pts, faces, closed):
        base = len(self.verts)
        self.verts += pts
        (self.closed if closed else self.open).extend([tuple(base + i for i in f) for f in faces])
        return self

    def box(self, cx, cy, cz, sx, sy, sz):
        """A box centred at (cx, cy) whose bottom is at cz."""
        x0, x1, y0, y1, z0, z1 = cx - sx / 2, cx + sx / 2, cy - sy / 2, cy + sy / 2, cz, cz + sz
        pts = [(x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
        return self._add(pts, [(0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], True)

    def prism(self, profile, x0, x1):
        """A side profile [(y, z), ...] (clockwise or not) extruded from x0 to x1."""
        n = len(profile)
        pts = [(x0, y, z) for y, z in profile] + [(x1, y, z) for y, z in profile]
        faces = [tuple(range(n))[::-1], tuple(range(n, 2 * n))]
        faces += [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
        return self._add(pts, faces, True)

    def cylinder_x(self, cx, cy, cz, radius, width, segments=10):
        """A wheel: a cylinder along X."""
        x0, x1 = cx - width / 2, cx + width / 2
        ring = [(cy + radius * math.cos(2 * math.pi * k / segments), cz + radius * math.sin(2 * math.pi * k / segments)) for k in range(segments)]
        return self.prism(ring, x0, x1)

    def cylinder_z(self, cx, cy, cz, radius, height, segments=8, top_radius=None):
        """An upright cylinder (or a cone with top_radius=0) standing at cz."""
        tr = radius if top_radius is None else top_radius
        pts = [(cx + radius * math.cos(2 * math.pi * k / segments), cy + radius * math.sin(2 * math.pi * k / segments), cz) for k in range(segments)]
        if tr > 0:
            pts += [(cx + tr * math.cos(2 * math.pi * k / segments), cy + tr * math.sin(2 * math.pi * k / segments), cz + height) for k in range(segments)]
            faces = [tuple(range(segments))[::-1], tuple(range(segments, 2 * segments))]
            faces += [(k, (k + 1) % segments, segments + (k + 1) % segments, segments + k) for k in range(segments)]
        else:
            pts.append((cx, cy, cz + height))
            faces = [tuple(range(segments))[::-1]] + [(k, (k + 1) % segments, segments) for k in range(segments)]
        return self._add(pts, faces, True)

    def octahedron(self, cx, cy, cz, r):
        pts = [(cx + r, cy, cz), (cx - r, cy, cz), (cx, cy + r, cz), (cx, cy - r, cz), (cx, cy, cz + r * 1.4), (cx, cy, cz - r * 1.4)]
        return self._add(pts, [(0, 2, 4), (2, 1, 4), (1, 3, 4), (3, 0, 4), (2, 0, 5), (1, 2, 5), (3, 1, 5), (0, 3, 5)], True)

    def floor(self, x0, x1, y0, y1, z=0.0):
        """A flat rectangle facing up."""
        return self._add([(x0, y0, z), (x1, y0, z), (x1, y1, z), (x0, y1, z)], [(0, 1, 2, 3)], False)

    def disc(self, cx, cy, radius, z=0.0, segments=8):
        pts = [(cx + radius * math.cos(2 * math.pi * k / segments), cy + radius * math.sin(2 * math.pi * k / segments), z) for k in range(segments)]
        return self._add(pts, [tuple(range(segments))], False)

    def wall_x(self, x, y0, y1, z0, z1, facing):
        """A vertical rectangle in the plane x, facing +X ([facing] = 1) or -X (-1)."""
        pts = [(x, y0, z0), (x, y1, z0), (x, y1, z1), (x, y0, z1)]
        return self._add(pts, [(0, 1, 2, 3) if facing > 0 else (3, 2, 1, 0)], False)

    def wall_y(self, y, x0, x1, z0, z1, facing):
        """A vertical rectangle in the plane y, facing +Y (1) or -Y (-1)."""
        pts = [(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)]
        return self._add(pts, [(3, 2, 1, 0) if facing > 0 else (0, 1, 2, 3)], False)

    def band(self, sx, sy, z, height, out=0.06):
        """A glowing strip around a box of footprint sx × sy (centred), just outside its walls."""
        hx, hy = sx / 2 + out, sy / 2 + out
        self.wall_x(hx, -hy, hy, z, z + height, 1)
        self.wall_x(-hx, -hy, hy, z, z + height, -1)
        self.wall_y(hy, -hx, hx, z, z + height, 1)
        return self.wall_y(-hy, -hx, hx, z, z + height, -1)


def part(model, name, geo, mat, bias=0.0):
    """Turns [geo] into a triangulated mesh object under [model]."""
    me = bpy.data.meshes.new(name)
    me.from_pydata(geo.verts, [], geo.closed + geo.open)
    me.update()
    bm = bmesh.new()
    bm.from_mesh(me)
    closed = set(range(len(geo.closed)))
    bm.faces.ensure_lookup_table()
    bmesh.ops.recalc_face_normals(bm, faces=[f for f in bm.faces if f.index in closed])
    bmesh.ops.triangulate(bm, faces=bm.faces[:], quad_method="BEAUTY", ngon_method="BEAUTY")
    bm.to_mesh(me)
    bm.free()
    me.materials.append(mat)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    ob.parent = model
    if bias:
        ob["depthBias"] = bias
    return ob


def new_model(name):
    root = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(root)
    return root


def export(root):
    bpy.ops.object.select_all(action="DESELECT")
    root.select_set(True)
    for c in root.children_recursive:
        c.select_set(True)
    path = os.path.join(OUT, root.name.lower() + ".glb")
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=True,
        export_yup=True,
        export_extras=True,
        export_texcoords=False,
        export_normals=True,
        export_materials="EXPORT",
        export_animations=False,
        export_cameras=False,
    )
    tris = sum(len(c.data.polygons) for c in root.children_recursive if c.type == "MESH")
    print(f"wrote {path} ({tris} triangles)")


def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


# ---------------------------------------------------------------------------
# Cars (front = +Y)


def wheels(model, track, axle_front, axle_rear, radius, width, rim_colour="#cbd5e1", segments=10):
    tyre, rim = Geo(), Geo()
    for x in (-track, track):
        for y in (axle_front, axle_rear):
            tyre.cylinder_x(x, y, radius, radius, width, segments)
            side = 1 if x > 0 else -1
            rim.cylinder_x(x + side * (width / 2 + 0.01), y, radius, radius * 0.62, 0.03, segments)
    part(model, "Wheels", tyre, material("Tyre", "#141519", roughness=0.9))
    part(model, "Rims", rim, material("Rim", rim_colour, metallic=0.9, roughness=0.25))


def car(name, paint, hull, cabin, half_width, cabin_half_width, axles, wheel_radius=0.36, extras=None):
    clear()
    m = new_model(name)
    part(m, "Body", Geo().prism(hull, -half_width, half_width), material("Paint", paint, metallic=0.55, roughness=0.32))
    part(m, "Glass", Geo().prism(cabin, -cabin_half_width, cabin_half_width), material("Glass", "#0b1222", metallic=0.85, roughness=0.12))
    wheels(m, half_width - 0.1, axles[0], axles[1], wheel_radius, 0.28)
    front = max(y for y, _ in hull)
    rear = min(y for y, _ in hull)
    head, tail = Geo(), Geo()
    for x in (-half_width + 0.32, half_width - 0.32):
        head.box(x, front - 0.06, 0.55, 0.42, 0.14, 0.1)
    tail.box(0, rear + 0.04, 0.66, half_width * 1.7, 0.1, 0.09)  # a modern light bar
    part(m, "Headlights", head, material("Headlight", "#e0f2fe", glow="#e0f2fe", strength=3))
    part(m, "Taillights", tail, material("Taillight", "#ef4444", glow="#ef4444", strength=3))
    if extras:
        extras(m)
    return m


def player_gt():
    hull = [(-2.2, 0.28), (-2.26, 0.62), (-2.05, 0.83), (-1.15, 0.87), (0.75, 0.87), (2.05, 0.66), (2.25, 0.45), (2.15, 0.26)]
    cabin = [(-1.15, 0.87), (0.75, 0.87), (0.05, 1.2), (-0.8, 1.2)]

    def extras(m):
        trim = Geo().box(0, -1.95, 0.98, 1.75, 0.3, 0.05).box(-0.6, -1.95, 0.85, 0.06, 0.08, 0.14).box(0.6, -1.95, 0.85, 0.06, 0.08, 0.14)
        trim.box(0, 2.18, 0.28, 1.6, 0.12, 0.08)  # front splitter
        part(m, "Trim", trim, material("Carbon", "#111318", metallic=0.4, roughness=0.4))
        stripe = Geo().prism([(-1.15, 0.871), (0.75, 0.871), (2.05, 0.661), (2.051, 0.67), (0.75, 0.88), (-1.15, 0.88)], -0.16, 0.16)
        part(m, "Stripe", stripe, material("Stripe", "#22d3ee", glow="#22d3ee", strength=1.5), bias=0.05)
        part(m, "Glow-ground", Geo().floor(-1.15, 1.15, -2.35, 2.35, 0.02), material("Underglow", "#0b3b48", glow="#0e7490", strength=0.8))

    return car("Player", "#f97316", hull, cabin, 0.95, 0.72, (1.35, -1.35), extras=extras)


def sedan(name="Sedan", paint="#64748b", extras=None):
    hull = [(-2.3, 0.3), (-2.35, 0.7), (-2.12, 0.92), (-1.2, 0.96), (0.9, 0.96), (2.15, 0.8), (2.32, 0.55), (2.22, 0.3)]
    cabin = [(-1.2, 0.96), (0.9, 0.96), (0.25, 1.45), (-0.85, 1.45)]
    return car(name, paint, hull, cabin, 0.92, 0.78, (1.4, -1.45), extras=extras)


def taxi():
    def extras(m):
        part(m, "Sign", Geo().box(0, -0.3, 1.45, 0.6, 0.25, 0.18), material("TaxiSign", "#fde047", glow="#fde047", strength=2))
        part(m, "Checker", Geo().prism([(-1.0, 0.93), (0.8, 0.93), (0.8, 0.99), (-1.0, 0.99)], -0.93, 0.93), material("Checker", "#111111", roughness=0.8))

    return sedan("Taxi", "#facc15", extras)


def van():
    clear()
    m = new_model("Van")
    hull = [(-2.45, 0.35), (-2.45, 2.05), (1.25, 2.05), (2.25, 1.15), (2.45, 0.95), (2.42, 0.35)]
    part(m, "Body", Geo().prism(hull, -1.0, 1.0), material("Paint", "#e5e7eb", metallic=0.3, roughness=0.45))
    glass = Geo().prism([(1.3, 1.25), (2.2, 1.18), (1.25, 1.98), (1.0, 1.98), (1.0, 1.25)], -0.92, 0.92)
    glass.box(-1.01, 0.2, 1.3, 0.02, 1.4, 0.5).box(1.01, 0.2, 1.3, 0.02, 1.4, 0.5)  # side windows
    part(m, "Glass", glass, material("Glass", "#0b1222", metallic=0.85, roughness=0.12), bias=0.05)
    stripe = Geo().box(-1.01, -0.8, 0.95, 0.02, 2.6, 0.2).box(1.01, -0.8, 0.95, 0.02, 2.6, 0.2)
    part(m, "Stripe", stripe, material("Stripe", "#f97316", glow="#f97316", strength=1), bias=0.05)
    wheels(m, 0.9, 1.55, -1.6, 0.38, 0.3)
    head = Geo().box(-0.68, 2.39, 0.7, 0.4, 0.1, 0.14).box(0.68, 2.39, 0.7, 0.4, 0.1, 0.14)
    part(m, "Headlights", head, material("Headlight", "#e0f2fe", glow="#e0f2fe", strength=3))
    tail = Geo().box(-0.8, -2.47, 0.6, 0.18, 0.06, 0.6).box(0.8, -2.47, 0.6, 0.18, 0.06, 0.6)
    part(m, "Taillights", tail, material("Taillight", "#ef4444", glow="#ef4444", strength=3))
    return m


def bus():
    clear()
    m = new_model("Bus")
    part(m, "Body", Geo().box(0, 0, 0.35, 2.5, 11, 2.75), material("Paint", "#1d4ed8", metallic=0.3, roughness=0.5))
    windows = Geo()
    for x, f in ((1.25, 1), (-1.25, -1)):
        windows.wall_x(x + f * 0.03, -4.6, 4.4, 1.5, 2.55, f)
    windows.wall_y(5.53, -1.15, 1.15, 1.3, 2.7, 1)
    part(m, "Windows", windows, material("Cabin", "#fef3c7", glow="#fde68a", strength=0.9), bias=0.2)
    part(m, "Sign", Geo().wall_y(5.53, -0.9, 0.9, 2.75, 3.0, 1), material("BusSign", "#fb923c", glow="#fb923c", strength=2), bias=0.25)
    part(m, "Roof", Geo().box(0, -1.5, 3.1, 1.8, 4, 0.3), material("Roof", "#cbd5e1", metallic=0.4, roughness=0.5))
    wheels(m, 1.1, 3.6, -3.3, 0.5, 0.34, rim_colour="#94a3b8")
    part(m, "Headlights", Geo().box(-0.85, 5.52, 0.6, 0.4, 0.06, 0.18).box(0.85, 5.52, 0.6, 0.4, 0.06, 0.18), material("Headlight", "#e0f2fe", glow="#e0f2fe", strength=3))
    part(m, "Taillights", Geo().box(-1.0, -5.52, 0.6, 0.3, 0.06, 0.5).box(1.0, -5.52, 0.6, 0.3, 0.06, 0.5), material("Taillight", "#ef4444", glow="#ef4444", strength=3))
    return m


# ---------------------------------------------------------------------------
# The city (roads run along Y; a road piece is 40 m long)

ROAD_LENGTH = 40.0
LANES = 4
LANE_WIDTH = 3.5
ROAD_HALF = LANES * LANE_WIDTH / 2  # 7 m
WALK = 4.0  # sidewalk width


def road():
    clear()
    m = new_model("Road")
    h = ROAD_LENGTH / 2
    part(m, "Asphalt-ground", Geo().floor(-ROAD_HALF, ROAD_HALF, -h, h), material("Asphalt", "#1a1c25", roughness=0.95))
    dashes = Geo()
    for k in range(1, LANES):
        x = -ROAD_HALF + k * LANE_WIDTH
        for d in range(5):
            y = -h + d * 8 + 2
            dashes.floor(x - 0.08, x + 0.08, y, y + 3.2, 0.01)
    part(m, "Lines-ground", dashes, material("LaneLine", "#e2e8f0", glow="#e2e8f0", strength=0.75))
    edges = Geo().floor(-ROAD_HALF + 0.15, -ROAD_HALF + 0.32, -h, h, 0.01).floor(ROAD_HALF - 0.32, ROAD_HALF - 0.15, -h, h, 0.01)
    part(m, "Edges-ground", edges, material("EdgeLine", "#22d3ee", glow="#22d3ee", strength=1.4))
    walk = Geo().floor(-ROAD_HALF - WALK, -ROAD_HALF, -h, h, 0.15).floor(ROAD_HALF, ROAD_HALF + WALK, -h, h, 0.15)
    part(m, "Sidewalk-ground", walk, material("Sidewalk", "#353a4a", roughness=0.9))
    joints = Geo()
    for side in (-1, 1):
        for d in range(1, 8):
            y = -h + d * 5
            x0, x1 = sorted((side * ROAD_HALF, side * (ROAD_HALF + WALK)))
            joints.floor(x0, x1, y - 0.04, y + 0.04, 0.16)
    part(m, "Joints-ground", joints, material("Joint", "#2a2e3b", roughness=0.9))
    curb = Geo().wall_x(-ROAD_HALF, -h, h, 0, 0.15, 1).wall_x(ROAD_HALF, -h, h, 0, 0.15, -1)
    part(m, "Curb", curb, material("Curb", "#f472b6", glow="#f472b6", strength=1.2), bias=0.1)
    return m


def building(name, sx, sy, height, wall, band_colour, band_every, band_height, first_band=4.0, extras=None, metallic=0.2, strength=1.0):
    """A block of footprint sx (across the road) × sy (along it) with glowing window bands."""
    clear()
    m = new_model(name)
    part(m, "Walls", Geo().box(0, 0, 0, sx, sy, height), material("Wall", wall, metallic=metallic, roughness=0.6))
    bands = Geo()
    z = first_band
    while z + band_height < height - 1.5:
        bands.band(sx, sy, z, band_height)
        z += band_every
    part(m, "Windows", bands, material("Window", band_colour, glow=band_colour, strength=strength), bias=0.3)
    if extras:
        extras(m, sx, sy, height)
    return m


def tower():
    def extras(m, sx, sy, h):
        part(m, "Crown", Geo().box(0, 0, h, sx * 0.7, sy * 0.7, 5), material("Crown", "#0f172a", metallic=0.7, roughness=0.3))
        part(m, "Mast", Geo().cylinder_z(0, 0, h + 5, 0.25, 9, 6), material("Mast", "#64748b", metallic=0.8, roughness=0.3))
        part(m, "Beacon", Geo().octahedron(0, 0, h + 14.4, 0.6), material("Beacon", "#ef4444", glow="#ef4444", strength=3))
        part(m, "Halo", Geo().band(sx * 0.7, sy * 0.7, h + 4.2, 0.5), material("Halo", "#a78bfa", glow="#a78bfa", strength=1.5), bias=0.3)

    return building("Tower", 14, 14, 64, "#111a2e", "#67e8f9", 5, 0.55, 6, extras, metallic=0.7, strength=1.1)


def office():
    def extras(m, sx, sy, h):
        ac = Geo().box(-3, -4, h, 4, 3, 1.6).box(3, 4, h, 3, 4, 2.2)
        part(m, "Roof", ac, material("Roof", "#2b2f3a", roughness=0.8))

    return building("Office", 16, 18, 34, "#3a3e4b", "#fbbf24", 4, 1.3, 4, extras, strength=0.85)


def hotel():
    def extras(m, sx, sy, h):
        neon = Geo()
        for x in (-sx / 2, sx / 2):
            for y in (-sy / 2, sy / 2):
                neon.box(x, y, 2, 0.5, 0.5, h - 2.5)
        part(m, "Neon", neon, material("Neon", "#f472b6", glow="#f472b6", strength=2))
        part(m, "Sign", Geo().box(0, 0, h, sx * 0.85, 1.0, 4), material("HotelSign", "#f0abfc", glow="#e879f9", strength=2))

    return building("Hotel", 14, 14, 46, "#3b1530", "#fdba74", 6, 0.9, 5, extras, strength=0.8)


def apartment():
    def extras(m, sx, sy, h):
        part(m, "Roof", Geo().box(0, 0, h, sx * 0.4, sy * 0.4, 3), material("Roof", "#1e293b", roughness=0.8))

    return building("Apartment", 13, 12, 24, "#1e293b", "#93c5fd", 3.2, 1.0, 3.5, extras, strength=0.8)


def shop():
    clear()
    m = new_model("Shop")
    sx, sy, h = 12, 16, 9
    part(m, "Walls", Geo().box(0, 0, 0, sx, sy, h), material("Wall", "#312e81", roughness=0.6))
    front = Geo()
    for x, f in ((sx / 2 + 0.05, 1), (-sx / 2 - 0.05, -1)):
        front.wall_x(x, -sy / 2 + 1.2, sy / 2 - 1.2, 0.4, 3.6, f)
    part(m, "Storefront", front, material("Storefront", "#fde68a", glow="#fde68a", strength=0.9), bias=0.3)
    awning = Geo().box(sx / 2 + 0.6, 0, 3.9, 1.2, sy - 1.5, 0.25).box(-sx / 2 - 0.6, 0, 3.9, 1.2, sy - 1.5, 0.25)
    part(m, "Awning", awning, material("Awning", "#22d3ee", glow="#22d3ee", strength=1.5))
    sign = Geo().box(sx / 2 + 0.15, 0, h - 2.6, 0.3, sy * 0.6, 1.8).box(-sx / 2 - 0.15, 0, h - 2.6, 0.3, sy * 0.6, 1.8)
    part(m, "Sign", sign, material("ShopSign", "#fb7185", glow="#fb7185", strength=2))
    return m


def billboard():
    clear()
    m = new_model("Billboard")
    frame = Geo().cylinder_z(0, -4, 0, 0.3, 9, 6).cylinder_z(0, 4, 0, 0.3, 9, 6).box(0, 0, 8.6, 0.8, 13, 6.8)
    part(m, "Frame", frame, material("Frame", "#1f2937", metallic=0.6, roughness=0.4))
    panel = Geo().wall_x(0.42, -6.2, 6.2, 9, 15, 1).wall_x(-0.42, -6.2, 6.2, 9, 15, -1)
    part(m, "Screen", panel, material("Screen", "#e879f9", glow="#c026d3", strength=1.4), bias=0.3)
    part(m, "Logo", Geo().wall_x(0.45, -2.5, 2.5, 10.5, 13.5, 1).wall_x(-0.45, -2.5, 2.5, 10.5, 13.5, -1),
         material("Logo", "#fef08a", glow="#fde047", strength=2), bias=0.4)
    return m


def lamp():
    """A street lamp for the +X sidewalk: its arm reaches over the road (-X)."""
    clear()
    m = new_model("Lamp")
    part(m, "Pole", Geo().cylinder_z(0, 0, 0, 0.13, 7.2, 6).box(-1.4, 0, 7.0, 2.8, 0.16, 0.16), material("Pole", "#475569", metallic=0.7, roughness=0.4))
    part(m, "Light", Geo().box(-2.7, 0, 6.85, 0.9, 0.36, 0.18), material("LampLight", "#fef3c7", glow="#fef3c7", strength=3))
    return m


def boost():
    clear()
    m = new_model("Boost")
    part(m, "Crystal", Geo().octahedron(0, 0, 1.0, 0.55), material("Crystal", "#67e8f9", glow="#22d3ee", strength=2.5))
    part(m, "Ring-ground", Geo().disc(0, 0, 1.1, 0.03, 10), material("BoostRing", "#0e7490", glow="#0e7490", strength=1))
    return m


def cones():
    """Road works closing one lane: a barrier and cones."""
    clear()
    m = new_model("Roadworks")
    part(m, "Barrier", Geo().box(0, 0, 0.3, 3.0, 0.3, 0.7).box(-1.3, 0, 0, 0.2, 0.3, 0.3).box(1.3, 0, 0, 0.2, 0.3, 0.3),
         material("Barrier", "#f97316", roughness=0.6))
    part(m, "Flasher", Geo().box(-1.2, 0, 1.0, 0.25, 0.25, 0.25).box(1.2, 0, 1.0, 0.25, 0.25, 0.25),
         material("Flasher", "#fbbf24", glow="#fbbf24", strength=3))
    cone = Geo()
    for x, y in ((-1.2, -3), (0, -6), (1.2, -9)):
        cone.cylinder_z(x, y, 0, 0.3, 0.8, 6, top_radius=0)
    part(m, "Cones", cone, material("Cone", "#fb923c", roughness=0.6))
    return m


# ---------------------------------------------------------------------------


def preview(models, path):
    """Imports every exported model back in a row and renders a contact sheet."""
    clear()
    x = 0.0
    for name in models:
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=os.path.join(OUT, name.lower() + ".glb"))
        new = [o for o in bpy.data.objects if o not in before]
        xs = [(o.matrix_world @ v.co).x for o in new if o.type == "MESH" for v in o.data.vertices]
        width = max(xs) - min(xs) if xs else 4
        for o in new:
            if o.parent is None:
                o.location.x += x + width / 2
        x += width + 3
    scene = bpy.context.scene
    cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    scene.collection.objects.link(cam)
    scene.camera = cam
    span = max(x, 10)
    cam.location = (x / 2, -span * 0.62, span * 0.42)
    cam.rotation_euler = (math.radians(60), 0, 0)
    cam.data.lens = 24
    world = bpy.data.worlds.new("Night")
    world.color = (0.02, 0.02, 0.05)
    scene.world = world
    sun = bpy.data.objects.new("Moon", bpy.data.lights.new("Moon", "SUN"))
    sun.data.energy = 1.5
    sun.rotation_euler = (math.radians(50), 0, math.radians(30))
    scene.collection.objects.link(sun)
    scene.render.resolution_x, scene.render.resolution_y = 1800, 700
    scene.render.filepath = os.path.abspath(path)
    for engine in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT", "BLENDER_WORKBENCH"):
        try:
            scene.render.engine = engine
            bpy.ops.render.render(write_still=True)
            print(f"preview {path} ({engine})")
            return
        except Exception as e:  # noqa: BLE001 - try the next engine
            print(f"{engine} failed: {e}")


def main():
    os.makedirs(OUT, exist_ok=True)
    builders = [player_gt, sedan, taxi, van, bus, road, tower, office, hotel, apartment, shop, billboard, lamp, boost, cones]
    names = []
    for build in builders:
        root = build()
        export(root)
        names.append(root.name)
    if PREVIEW:
        preview([n for n in names if not ONLY or n in ONLY], PREVIEW)


main()
