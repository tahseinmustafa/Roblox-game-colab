"""Build Roblox-ready WW2 unit models from the free winyunq packs (+ gap fillers).

Run with the `bpy` Python module (Blender as a module):
    python3 build_roblox_models.py <packs_dir> <out_dir>

For every unit it writes <out_dir>/<category>/<unit>/:
    <unit>.fbx                 mesh, forward = -Z, up = +Y (Roblox LookVector convention), metres
    <unit>.glb                 same mesh with the default (olive) paint embedded, for quick preview
    <unit>_Color_<scheme>.png  ColorMap per paint scheme; alpha = faction tint mask
                               (use SurfaceAppearance.AlphaMode = TintMask and set .Color to the faction colour)
    <unit>_Normal.png          OpenGL tangent-space normal map (Roblox convention)
    <unit>_Roughness.png       greyscale, from glTF ORM green channel
    <unit>_Metalness.png       greyscale, from glTF ORM blue channel
and a manifest.json with triangle counts, sizes and credits.
"""
import json
import math
import os
import shutil
import sys

import bpy
import tempfile
import numpy as np
from mathutils import Matrix, Vector
from PIL import Image

PACKS, OUT = sys.argv[1], sys.argv[2]

def rgb_copy(path):
    """Opaque copy of a Color map for the embedded preview material (keeps the alpha tint mask out of GLB/FBX)."""
    from PIL import Image as _I
    out = os.path.join(tempfile.gettempdir(), "rgb_" + os.path.basename(path))
    _I.open(path).convert("RGB").save(out)
    return out


# ---------------------------------------------------------------- paint schemes
# One shared palette per scheme so every land unit reads as the same army.
# Keys follow the winyunq palette.json zones. Values are sRGB 0-255.
SCHEMES = {
    "olive":  {"body": (98, 112, 72),   "turret": (112, 126, 82),  "second": (74, 86, 58),    "trim": (46, 52, 40)},
    "grey":   {"body": (92, 98, 100),   "turret": (110, 116, 116), "second": (70, 76, 78),    "trim": (44, 48, 50)},
    "sand":   {"body": (186, 160, 110), "turret": (198, 174, 124), "second": (140, 120, 82),  "trim": (92, 80, 60)},
    "winter": {"body": (206, 208, 202), "turret": (222, 223, 218), "second": (124, 130, 122), "trim": (70, 74, 70)},
}
DEFAULT_SCHEME = "olive"
RECOLOR_KEYS = ("body", "turret", "second")
ALL_KEYS = ("body", "turret", "second", "accent", "trim", "cloth", "wood")
MATCH_RADIUS = 75.0
PROTECT_RADIUS = 24.0
PROTECTED = {"_rubber": (40, 46, 45), "_steel": (87, 104, 107), "_black": (17, 23, 26), "_slats": (38, 49, 50)}  # RGB distance within which a pixel counts as part of a palette zone


def recolor(albedo_rgb, palette, scheme):
    """Shift each painted zone toward the scheme colour, keeping the hand-painted shading."""
    img = albedo_rgb.astype(np.float32)
    keys = [k for k in ALL_KEYS if k in palette]
    cols = [palette[k] for k in keys]
    src = np.array(cols, dtype=np.float32)  # K x 3
    # protected anchors shared by every winyunq atlas (rubber band, gun steel, black, track slats):
    # pixels very close to one of them keep their colour
    # drop anchors that sit too close to this unit's own paint (e.g. steel-blue heavy tanks)
    paint = np.array([palette[k] for k in RECOLOR_KEYS if k in palette], np.float32)
    prot = np.array([c for c in PROTECTED.values()
                     if np.linalg.norm(paint - np.array(c, np.float32), axis=1).min() > 32], np.float32).reshape(-1, 3)
    pd = (np.linalg.norm(img[:, :, None, :] - prot[None, None], axis=-1).min(-1) if len(prot)
          else np.full(img.shape[:2], 1e9, np.float32))
    d = np.linalg.norm(img[:, :, None, :] - src[None, None, :, :], axis=-1)  # H x W x K
    nearest = d.argmin(-1)
    dist = d.min(-1)
    keep = (pd < PROTECT_RADIUS) & (pd < dist)
    out = img.copy()
    for i, k in enumerate(keys):
        if k not in RECOLOR_KEYS:
            continue
        delta = np.array(scheme[k], np.float32) - src[i]
        w = np.clip(1.0 - dist / MATCH_RADIUS, 0.0, 1.0) ** 0.5
        m = ((nearest == i) & ~keep)[..., None] * w[..., None]
        out += delta[None, None, :] * m
    return np.clip(out, 0, 255).astype(np.uint8)


def write_maps(unit, tex_dir, prefix, dst, palette_path=None, team_mask=None, schemes=True):
    """Write Roblox SurfaceAppearance maps. Returns list of written colour-map filenames."""
    albedo = np.array(Image.open(os.path.join(tex_dir, f"{prefix}albedo_1024.png")).convert("RGB"))
    if team_mask and os.path.exists(team_mask):
        mask = np.array(Image.open(team_mask).convert("L").resize(albedo.shape[1::-1]))
    else:
        mask = np.zeros(albedo.shape[:2], np.uint8)
    written = []
    palette = json.load(open(palette_path)) if (palette_path and os.path.exists(palette_path)) else None
    scheme_names = list(SCHEMES) if (schemes and palette) else [DEFAULT_SCHEME]
    for name in scheme_names:
        rgb = recolor(albedo, palette, SCHEMES[name]) if (palette and schemes) else albedo
        rgba = np.dstack([rgb, mask])
        fn = f"{unit}_Color_{name}.png"
        Image.fromarray(rgba, "RGBA").save(os.path.join(dst, fn), optimize=True)
        written.append(fn)
    normal = os.path.join(tex_dir, f"{prefix}normal_1024.png")
    if os.path.exists(normal):
        shutil.copy(normal, os.path.join(dst, f"{unit}_Normal.png"))
    orm = os.path.join(tex_dir, f"{prefix}orm_1024.png")
    if os.path.exists(orm):
        o = np.array(Image.open(orm).convert("RGB"))
        Image.fromarray(o[:, :, 1], "L").save(os.path.join(dst, f"{unit}_Roughness.png"), optimize=True)
        Image.fromarray(o[:, :, 2], "L").save(os.path.join(dst, f"{unit}_Metalness.png"), optimize=True)
    return written


# ---------------------------------------------------------------- mesh handling
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_file(path):
    ext = os.path.splitext(path)[1].lower()
    if ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    elif ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=path)
    elif ext == ".obj":
        bpy.ops.wm.obj_import(filepath=path)


def prepare_mesh(name, yaw_deg, length=None):
    """Delete helpers/armatures, join meshes, face the nose to Blender -Y, drop to ground, centre."""
    for o in list(bpy.data.objects):
        if o.type == "ARMATURE":
            for c in o.children:
                mw = c.matrix_world.copy()
                c.parent = None
                c.matrix_world = mw
            bpy.data.objects.remove(o)
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o)
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    for o in meshes:
        for m in list(o.modifiers):
            o.modifiers.remove(m)
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    ob.name = name
    ob.data.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    ob.data.transform(Matrix.Rotation(math.radians(yaw_deg), 4, "Z"))
    # centre on X/Y, base on Z=0
    vs = [v.co for v in ob.data.vertices]
    mn = Vector((min(v.x for v in vs), min(v.y for v in vs), min(v.z for v in vs)))
    mx = Vector((max(v.x for v in vs), max(v.y for v in vs), max(v.z for v in vs)))
    ob.data.transform(Matrix.Translation(Vector((-(mn.x + mx.x) / 2, -(mn.y + mx.y) / 2, -mn.z))))
    if length:
        k = length / (mx.y - mn.y)
        ob.data.transform(Matrix.Scale(k, 4))
        mn, mx = mn * k, mx * k
    ob.data.update()
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    return ob, tris, tuple(round(x, 2) for x in (mx - mn))


def set_base_color(ob, image_path):
    """Point the body albedo texture at image_path (for the preview GLB).

    The glTF importer can route the texture through Mix/vertex-colour nodes, so search
    upstream of Base Color. Track materials (own tread texture) are left alone."""
    img = bpy.data.images.load(rgb_copy(image_path))

    def upstream_tex(sock):
        seen, stack = set(), [l.from_node for l in sock.links]
        while stack:
            n = stack.pop()
            if n in seen:
                continue
            seen.add(n)
            if n.type == "TEX_IMAGE":
                return n
            stack += [l.from_node for i in n.inputs for l in i.links]
        return None

    done = False
    for slot in ob.material_slots:
        m = slot.material
        if not m or not m.use_nodes:
            continue
        bsdf = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if bsdf is None or not bsdf.inputs["Base Color"].is_linked:
            continue
        node = upstream_tex(bsdf.inputs["Base Color"])
        if node is None or (node.image and "track" in node.image.name.lower()):
            continue
        node.image = img
        # tint mask lives in alpha; keep the preview opaque
        if bsdf.inputs["Alpha"].is_linked:
            m.node_tree.links.remove(bsdf.inputs["Alpha"].links[0])
        done = True
    return done


def export(ob, dst, unit):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.export_scene.fbx(
        filepath=os.path.join(dst, f"{unit}.fbx"), use_selection=True, object_types={"MESH"},
        axis_forward="-Z", axis_up="Y", apply_scale_options="FBX_SCALE_UNITS",
        bake_anim=False, add_leaf_bones=False, path_mode="STRIP")
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(dst, f"{unit}.glb"), use_selection=True, export_format="GLB",
        export_animations=False, export_skins=False, export_extras=False)


# ---------------------------------------------------------------- unit list
T = os.path.join(PACKS, "tank/Generic_Tank_Line")
V = os.path.join(PACKS, "vehicle/Battlefield_Vehicles")
N = os.path.join(PACKS, "naval/WW2_RTS_SLG_Naval_Fleet_Pack")
B = os.path.join(PACKS, "buildings/Production_Buildingss")
A = os.path.join(PACKS, "air")

CREDIT = {
    "tank": "Generic Tank Line - Color v2 by Winyunq, CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Modified: repainted to shared schemes, re-oriented, re-exported for Roblox.",
    "vehicle": "WW2 RTS & SLG Battlefield Vehicle Pack by Winyunq, CC BY 4.0. Modified: repainted to shared schemes, re-oriented, re-exported for Roblox.",
    "naval": "WW2 RTS & SLG Naval Fleet Pack by Winyunq, CC BY 4.0. Modified: re-oriented, re-exported for Roblox.",
    "building": "WW2 RTS & SLG Production Buildings Pack by Winyunq, CC BY 4.0. Modified: re-exported for Roblox.",
    "coynese": "WW2 aircraft by Coynese (itch.io). Modified: parts merged, re-oriented, re-exported.",
    "mesenes": "Low Poly Aircrafts Pack by MesEnes (itch.io). Modified: re-oriented, re-exported.",
}

units = []
for u in sorted(os.listdir(os.path.join(T, "models"))):
    units.append(dict(cat="tanks", unit=u, src=f"{T}/models/{u}/{u}_static.glb", tex=f"{T}/textures/{u}", prefix="",
                      palette=f"{T}/textures/{u}/palette.json", mask=f"{T}/textures/{u}/team_mask_1024.png",
                      yaw=-90, credit=CREDIT["tank"]))
for u in sorted(os.listdir(os.path.join(V, "models"))):
    units.append(dict(cat="vehicles", unit=u, src=f"{V}/models/{u}/{u}_static.glb", tex=f"{V}/textures/{u}", prefix="",
                      palette=f"{V}/textures/{u}/palette.json", mask=f"{V}/textures/{u}/team_mask_1024.png",
                      yaw=-90, credit=CREDIT["vehicle"]))
for u in sorted(os.listdir(os.path.join(N, "models"))):
    units.append(dict(cat="naval", unit=u, src=f"{N}/models/{u}/{u}_LOD0.glb", tex=f"{N}/textures/{u}", prefix=f"{u}_",
                      palette=None, mask=f"{N}/textures/{u}/{u}_team_mask_1024.png", yaw=-90, credit=CREDIT["naval"]))
for u in sorted(os.listdir(os.path.join(B, "models"))):
    units.append(dict(cat="buildings", unit=u, src=f"{B}/models/{u}/{u}_static.glb", tex=f"{B}/textures", prefix="buildings_",
                      palette=None, mask=f"{B}/textures/buildings_team_mask_1024.png", yaw=0, credit=CREDIT["building"]))
# aircraft gap fillers (single texture, no palette)
units += [
    dict(cat="aircraft", unit="fighter", src=[f"{A}/WW2FighterPlane/Base/FBX/{p}.fbx" for p in
         ("FighterPlaneBody", "FighterPlanePropeller", "FighterPlaneFrontWheels", "FighterPlaneBackWheel")],
         image=f"{A}/WW2FighterPlane/Texture/WW2FightTexture.jpg", yaw=90, length=9.5, credit=CREDIT["coynese"]),
    dict(cat="aircraft", unit="bomber", src=[f"{A}/WW2Bomber/{p}" for p in sorted(os.listdir(f"{A}/WW2Bomber")) if p.endswith(".fbx")],
         image=f"{A}/WW2Bomber/WW2PlaneTexture.jpg", yaw=90, length=22.0, credit=CREDIT["coynese"]),
    dict(cat="aircraft", unit="interceptor", src=[f"{A}/Spitfire.fbx"], image=f"{A}/spitfiretexture.png", yaw=0, length=9.1, credit=CREDIT["mesenes"]),
    dict(cat="aircraft", unit="biplane", src=[f"{A}/Gladiator.fbx"], image=f"{A}/galadiatortexture.png", yaw=0, length=8.4, credit=CREDIT["mesenes"]),
]


def nose_yaw(ob):
    """For aircraft: the long axis with the propeller end is the nose. Use wing span vs length:
    length axis = axis whose extent is NOT the max (wingspan) among X/Y... fall back to heuristics."""
    return 0


manifest = []
only = os.environ.get("ONLY")
for spec in units:
    if only and spec["unit"] not in only.split(","):
        continue
    dst = os.path.join(OUT, spec["cat"], spec["unit"])
    os.makedirs(dst, exist_ok=True)
    reset()
    srcs = spec["src"] if isinstance(spec["src"], list) else [spec["src"]]
    for s in srcs:
        import_file(s)
    yaw = spec["yaw"] if spec["yaw"] is not None else float(os.environ.get("YAW_" + spec["unit"], "0"))
    ob, tris, size = prepare_mesh(spec["unit"], yaw, spec.get("length"))
    if "image" in spec:
        im = np.array(Image.open(spec["image"]).convert("RGB"))
        if max(im.shape[:2]) > 1024:
            im = np.array(Image.fromarray(im).resize((1024, 1024)))
        fn = f"{spec['unit']}_Color_{DEFAULT_SCHEME}.png"
        Image.fromarray(np.dstack([im, np.zeros(im.shape[:2], np.uint8)]), "RGBA").save(os.path.join(dst, fn), optimize=True)
        colors = [fn]
        # FBX parts may have lost their texture path: point every material at the image
        img = bpy.data.images.load(rgb_copy(os.path.join(dst, fn)))
        for slot in ob.material_slots:
            m = slot.material
            if not m:
                continue
            m.use_nodes = True
            nt = m.node_tree
            bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
            for n in [n for n in nt.nodes if n.type == "TEX_IMAGE"]:
                nt.nodes.remove(n)
            tn = nt.nodes.new("ShaderNodeTexImage")
            tn.image = img
            nt.links.new(tn.outputs["Color"], bsdf.inputs["Base Color"])
    else:
        colors = write_maps(spec["unit"], spec["tex"], spec["prefix"], dst, spec.get("palette"), spec.get("mask"),
                            schemes=spec["cat"] in ("tanks", "vehicles"))
        set_base_color(ob, os.path.join(dst, colors[0] if len(colors) == 1 else f"{spec['unit']}_Color_{DEFAULT_SCHEME}.png"))
    export(ob, dst, spec["unit"])
    entry = dict(category=spec["cat"], unit=spec["unit"], triangles=tris, size_m=size, color_maps=colors,
                 credit=spec["credit"])
    manifest.append(entry)
    print("BUILT", json.dumps(entry))

with open(os.path.join(OUT, "manifest.json" if not only else "manifest_partial.json"), "w") as f:
    json.dump(manifest, f, indent=1)
