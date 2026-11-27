"""Original low-poly gap-filler models (trains, infantry) in the same painted RTS style.

Built from primitives with Blender (bpy). All parts sample flat swatches from one small
palette texture, so they get the same Roblox map set as the pack units.

    python3 make_gapfill_models.py <out_dir>
"""
import json
import math
import os
import sys

import bpy
import tempfile
import bmesh
import numpy as np
from mathutils import Matrix, Vector
from PIL import Image

OUT = sys.argv[1]

def rgb_copy(path):
    """Opaque copy of a Color map for the embedded preview material (keeps the alpha tint mask out of GLB/FBX)."""
    from PIL import Image as _I
    out = os.path.join(tempfile.gettempdir(), "rgb_" + os.path.basename(path))
    _I.open(path).convert("RGB").save(out)
    return out


# ------------------------------------------------------------------ palette atlas
# 8x8 grid of swatches; (name -> rgb). Alpha = 255 on swatches that take the faction tint.
SW = {
    "paint": (98, 112, 72), "paint_dark": (74, 86, 58), "paint_light": (112, 126, 82),
    "iron": (46, 50, 52), "iron_light": (70, 76, 78), "rust": (112, 70, 44), "brass": (170, 140, 70),
    "wood": (128, 84, 48), "wood_dark": (92, 60, 36), "canvas": (176, 160, 118), "red": (130, 40, 34),
    "skin": (196, 150, 118), "uniform": (102, 104, 74), "uniform_dark": (72, 74, 52), "boots": (48, 38, 30),
    "helmet": (84, 94, 64), "strap": (120, 98, 64), "glass": (60, 70, 80), "black": (24, 24, 26),
    "stripe": (210, 200, 170),
}
TINT = {"stripe"}
NAMES = list(SW)
GRID = 8
CELL = 16  # px


def atlas_image(path, scheme=None):
    img = np.zeros((GRID * CELL, GRID * CELL, 4), np.uint8)
    rng = np.random.default_rng(7)
    for i, n in enumerate(NAMES):
        r, c = divmod(i, GRID)
        col = np.array(SW[n] if scheme is None or n not in scheme else scheme[n], np.float32)
        noise = rng.normal(0, 4, (CELL, CELL, 1))
        img[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL, :3] = np.clip(col + noise, 0, 255)
        img[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL, 3] = 255 if n in TINT else 0
    Image.fromarray(img, "RGBA").resize((256, 256), Image.NEAREST).save(path)


def uv_of(name):
    i = NAMES.index(name)
    r, c = divmod(i, GRID)
    u = (c + 0.5) / GRID
    v = 1.0 - (r + 0.5) / GRID
    return u, v


# ------------------------------------------------------------------ primitive helpers
parts = []


def add(obj, swatch):
    """Collapse obj's UVs onto a swatch and remember it for joining."""
    me = obj.data
    if not me.uv_layers:
        me.uv_layers.new(name="UVMap")
    u, v = uv_of(swatch)
    for loop in me.uv_layers.active.data:
        loop.uv = (u, v)
    parts.append(obj)
    return obj


def box(sx, sy, sz, loc, swatch, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object
    o.scale = (sx, sy, sz)
    return add(o, swatch)


def cyl(r, depth, loc, swatch, axis="Y", verts=10, r2=None):
    rot = {"X": (0, math.pi / 2, 0), "Y": (math.pi / 2, 0, 0), "Z": (0, 0, 0)}[axis]
    if r2 is None:
        bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth, location=loc, rotation=rot)
    else:
        bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r, radius2=r2, depth=depth, location=loc, rotation=rot)
    return add(bpy.context.object, swatch)


def sphere(r, loc, swatch, seg=8, rings=5, scale=(1, 1, 1), half=False):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=seg, ring_count=rings, radius=r, location=loc)
    o = bpy.context.object
    o.scale = scale
    if half:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < -1e-4], context="VERTS")
        bm.to_mesh(o.data)
        bm.free()
    return add(o, swatch)


def finish(name, length=None):
    """Join parts, ground at z=0, centre, nose toward -Y, return object + stats."""
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    ob = bpy.context.object
    ob.name = ob.data.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    vs = [v.co for v in ob.data.vertices]
    mn = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
    mx = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
    ob.data.transform(Matrix.Translation(Vector((-(mn.x + mx.x) / 2, -(mn.y + mx.y) / 2, -mn.z))))
    bpy.ops.object.shade_flat()
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    return ob, tris, tuple(round(x, 2) for x in (mx - mn))


def material(ob, color_png):
    m = bpy.data.materials.new(ob.name + "_Paint")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.8
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = bpy.data.images.load(rgb_copy(color_png))
    t.interpolation = "Closest"
    nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    ob.data.materials.clear()
    ob.data.materials.append(m)


def export(ob, dst, unit):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.export_scene.fbx(filepath=os.path.join(dst, f"{unit}.fbx"), use_selection=True, object_types={"MESH"},
                             axis_forward="-Z", axis_up="Y", apply_scale_options="FBX_SCALE_UNITS",
                             bake_anim=False, add_leaf_bones=False, path_mode="STRIP")
    bpy.ops.export_scene.gltf(filepath=os.path.join(dst, f"{unit}.glb"), use_selection=True, export_format="GLB",
                              export_animations=False)


# ------------------------------------------------------------------ models (front = -Y)
def wheelset(y, r, gauge=1.45, swatch="iron", verts=10):
    for x in (-gauge / 2, gauge / 2):
        cyl(r, 0.14, (x, y, r), swatch, axis="X", verts=verts)


def bogie(y):
    box(1.9, 2.2, 0.25, (0, y, 0.55), "iron")
    wheelset(y - 0.75, 0.42, verts=8)
    wheelset(y + 0.75, 0.42, verts=8)


def steam_locomotive():
    box(2.1, 11.0, 0.35, (0, 0.5, 1.15), "iron")                         # frame
    cyl(0.85, 7.2, (0, -1.2, 2.2), "paint", verts=10)                    # boiler
    cyl(0.9, 0.9, (0, -5.0, 2.2), "iron", verts=10)                      # smokebox
    cyl(0.62, 0.1, (0, -5.47, 2.2), "iron_light", verts=10)              # smokebox door
    cyl(0.25, 0.9, (0, -4.6, 3.35), "iron", axis="Z", verts=8)           # chimney
    sphere(0.42, (0, -1.6, 3.0), "paint_dark", seg=8, rings=4, half=True)  # steam dome
    cyl(0.18, 0.5, (0, 0.3, 3.15), "brass", axis="Z", verts=6)           # whistle/safety valve
    box(2.6, 2.6, 2.4, (0, 3.6, 2.5), "paint")                          # cab
    box(2.9, 3.0, 0.15, (0, 3.6, 3.78), "paint_dark")                   # cab roof
    for x in (-1.31, 1.31):
        box(0.02, 0.9, 0.7, (x, 3.2, 2.9), "glass")                     # cab windows
    box(2.3, 0.5, 0.7, (0, -6.0, 0.8), "red", rot=(math.radians(30), 0, 0))  # cowcatcher
    cyl(0.2, 0.15, (0, -5.55, 2.95), "brass", verts=8)                  # headlamp
    for y in (-2.4, -0.6, 1.2):                                         # driving wheels
        wheelset(y, 0.8, verts=12)
    wheelset(-4.4, 0.45, verts=8)                                       # pony truck
    box(0.12, 4.0, 0.15, (-1.0, -0.6, 1.0), "iron_light")               # coupling rods
    box(0.12, 4.0, 0.15, (1.0, -0.6, 1.0), "iron_light")
    for x in (-0.95, 0.95):
        cyl(0.32, 1.2, (x, -3.8, 1.25), "iron", verts=8)                # cylinders
    box(2.65, 0.25, 0.25, (0, 2.2, 1.9), "stripe")                      # faction band
    # tender
    box(2.4, 5.2, 1.9, (0, 7.9, 2.15), "paint_dark")
    box(2.0, 3.0, 0.4, (0, 7.4, 3.3), "black")                          # coal
    box(2.1, 5.6, 0.3, (0, 7.9, 1.05), "iron")
    for y in (6.3, 7.4, 8.5, 9.6):
        wheelset(y, 0.45, verts=8)


def boxcar():
    box(2.2, 9.0, 0.3, (0, 0, 1.0), "iron")
    box(2.5, 8.6, 2.4, (0, 0, 2.35), "wood")
    box(2.7, 9.0, 0.2, (0, 0, 3.65), "paint_dark")
    for x in (-1.26, 1.26):
        box(0.04, 1.8, 2.0, (x, 0, 2.3), "wood_dark")                  # sliding doors
        box(0.05, 8.4, 0.12, (x, 0, 3.1), "iron")
    box(2.52, 0.3, 0.3, (0, -4.0, 3.0), "stripe")
    bogie(-3.0)
    bogie(3.0)


def flatcar_with_load():
    box(2.4, 9.0, 0.35, (0, 0, 1.0), "wood")
    box(2.0, 9.2, 0.3, (0, 0, 0.75), "iron")
    for y in (-3.0, 0.0, 3.0):                                          # crates under canvas
        box(2.0, 2.4, 1.4, (0, y, 1.9), "canvas")
        box(2.05, 0.1, 1.42, (0, y - 0.6, 1.9), "strap")
        box(2.05, 0.1, 1.42, (0, y + 0.6, 1.9), "strap")
    bogie(-3.0)
    bogie(3.0)


def tank_wagon():
    box(2.0, 8.0, 0.3, (0, 0, 1.0), "iron")
    cyl(1.15, 7.0, (0, 0, 2.3), "iron_light", verts=12)
    cyl(0.4, 0.5, (0, 0, 3.55), "iron", axis="Z", verts=8)              # filler dome
    box(2.4, 0.2, 0.2, (0, -2.6, 3.0), "stripe")
    bogie(-2.8)
    bogie(2.8)


def soldier(pose="rifle", helmet="round"):
    # legs
    box(0.22, 0.24, 0.85, (-0.13, 0, 0.45), "uniform_dark")
    box(0.22, 0.24, 0.85, (0.13, 0.05 if pose == "rifle" else 0, 0.45), "uniform_dark")
    box(0.24, 0.32, 0.14, (-0.13, -0.04, 0.07), "boots")
    box(0.24, 0.32, 0.14, (0.13, -0.04, 0.07), "boots")
    # torso, belt, pack
    cyl(0.25, 0.62, (0, 0, 1.18), "uniform", axis="Z", verts=8, r2=0.29)
    box(0.56, 0.36, 0.08, (0, 0, 0.92), "strap")
    box(0.42, 0.18, 0.4, (0, 0.24, 1.2), "canvas")
    # head
    sphere(0.14, (0, 0, 1.68), "skin", seg=8, rings=5, scale=(1, 1, 1.12))
    # helmet styles (generic shapes, no insignia)
    if helmet == "round":
        sphere(0.17, (0, 0, 1.73), "helmet", seg=10, rings=5, half=True)
        cyl(0.18, 0.03, (0, 0, 1.73), "helmet", axis="Z", verts=10)
    elif helmet == "brimmed":
        sphere(0.15, (0, 0, 1.76), "helmet", seg=10, rings=4, half=True, scale=(1, 1, 0.75))
        cyl(0.26, 0.03, (0, 0, 1.76), "helmet", axis="Z", verts=10)
    elif helmet == "flared":
        sphere(0.165, (0, 0, 1.74), "helmet", seg=10, rings=5, half=True)
        cyl(0.2, 0.12, (0, 0.02, 1.70), "helmet", axis="Z", verts=10, r2=0.17)
    elif helmet == "cap":
        cyl(0.16, 0.12, (0, 0, 1.8), "uniform", axis="Z", verts=8)
        box(0.2, 0.12, 0.02, (0, -0.15, 1.76), "black")
    # arms + weapon
    if pose == "rifle":
        box(0.12, 0.12, 0.55, (-0.3, -0.12, 1.2), "uniform", rot=(math.radians(-50), 0, math.radians(-10)))
        box(0.12, 0.12, 0.55, (0.3, -0.12, 1.2), "uniform", rot=(math.radians(-60), 0, math.radians(15)))
        box(0.06, 1.15, 0.08, (0.05, -0.45, 1.3), "wood", rot=(math.radians(8), 0, math.radians(-6)))
        box(0.035, 0.5, 0.035, (0.08, -1.1, 1.38), "iron", rot=(math.radians(8), 0, math.radians(-6)))
    elif pose == "mg":
        box(0.12, 0.12, 0.55, (-0.3, -0.15, 1.15), "uniform", rot=(math.radians(-70), 0, 0))
        box(0.12, 0.12, 0.55, (0.3, -0.15, 1.15), "uniform", rot=(math.radians(-70), 0, 0))
        box(0.1, 1.3, 0.12, (0.0, -0.6, 1.15), "iron")
        box(0.05, 0.45, 0.05, (0.0, -1.45, 1.17), "iron")
        box(0.14, 0.22, 0.14, (0.08, -0.4, 1.05), "iron_light")
    elif pose == "officer":
        box(0.12, 0.12, 0.6, (-0.31, 0, 1.15), "uniform")
        box(0.12, 0.12, 0.55, (0.3, -0.15, 1.3), "uniform", rot=(math.radians(-80), 0, math.radians(-20)))
        box(0.06, 0.18, 0.1, (0.18, -0.4, 1.4), "black")  # binoculars
    box(0.3, 0.06, 0.06, (0, -0.2, 1.38), "stripe")      # faction armband stand-in on chest


MODELS = [
    ("trains", "steam_locomotive", steam_locomotive),
    ("trains", "boxcar", boxcar),
    ("trains", "flatcar_loaded", flatcar_with_load),
    ("trains", "tank_wagon", tank_wagon),
    ("infantry", "rifleman_round_helmet", lambda: soldier("rifle", "round")),
    ("infantry", "rifleman_brimmed_helmet", lambda: soldier("rifle", "brimmed")),
    ("infantry", "rifleman_flared_helmet", lambda: soldier("rifle", "flared")),
    ("infantry", "machine_gunner", lambda: soldier("mg", "round")),
    ("infantry", "officer", lambda: soldier("officer", "cap")),
]

SCHEMES = {
    "olive": {},
    "grey": {"paint": (92, 98, 100), "paint_dark": (70, 76, 78), "paint_light": (110, 116, 116),
             "uniform": (96, 100, 98), "uniform_dark": (70, 74, 74), "helmet": (88, 94, 94)},
    "sand": {"paint": (186, 160, 110), "paint_dark": (140, 120, 82), "paint_light": (198, 174, 124),
             "uniform": (176, 152, 108), "uniform_dark": (140, 118, 82), "helmet": (170, 148, 104)},
    "winter": {"paint": (206, 208, 202), "paint_dark": (124, 130, 122), "paint_light": (222, 223, 218),
               "uniform": (210, 212, 206), "uniform_dark": (150, 154, 148), "helmet": (220, 222, 218)},
}

manifest = []
for cat, unit, fn in MODELS:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    parts.clear()
    dst = os.path.join(OUT, cat, unit)
    os.makedirs(dst, exist_ok=True)
    colors = []
    for s, over in SCHEMES.items():
        p = os.path.join(dst, f"{unit}_Color_{s}.png")
        atlas_image(p, over)
        colors.append(os.path.basename(p))
    Image.fromarray(np.full((64, 64), 210, np.uint8), "L").save(os.path.join(dst, f"{unit}_Roughness.png"))
    Image.fromarray(np.zeros((64, 64), np.uint8), "L").save(os.path.join(dst, f"{unit}_Metalness.png"))
    fn()
    ob, tris, size = finish(unit)
    material(ob, os.path.join(dst, f"{unit}_Color_olive.png"))
    export(ob, dst, unit)
    e = dict(category=cat, unit=unit, triangles=tris, size_m=size, color_maps=colors,
             credit="Original model made for this project (Blender, procedural).")
    manifest.append(e)
    print("BUILT", json.dumps(e))

with open(os.path.join(OUT, "manifest_gapfill.json"), "w") as f:
    json.dump(manifest, f, indent=1)
