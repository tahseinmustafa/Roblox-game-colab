"""Render a lineup of models into one image with Blender (bpy).

usage: python3 render_lineup.py out.png cols label1=path1 label2=path2 ...
Each model is normalised to fit a cell, viewed from a 3/4 angle.
"""
import sys, math, os
import bpy
from mathutils import Vector

out, cols, items = sys.argv[1], int(sys.argv[2]), [a.split("=", 1) for a in sys.argv[3:]]

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def import_any(path):
    before = set(bpy.data.objects)
    ext = os.path.splitext(path)[1].lower()
    if ext in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    elif ext == ".fbx":
        bpy.ops.import_scene.fbx(filepath=path)
    elif ext == ".obj":
        bpy.ops.wm.obj_import(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    return new


def bounds(objs):
    pts = []
    for o in objs:
        if o.type == "MESH":
            pts += [o.matrix_world @ Vector(c) for c in o.bound_box]
    mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return mn, mx


def fix_textures(objs, path, tex=None):
    """If a material has no image (FBX lost its path), plug in a texture found near the file."""
    explicit = tex is not None
    if tex is None and path.lower().endswith(".glb"):
        return
    if tex is None:
        d = os.path.dirname(path)
        cands = []
        for base in (d, os.path.dirname(d), os.path.dirname(os.path.dirname(d))):
            for root_, _, files in os.walk(base):
                cands += [os.path.join(root_, f) for f in files if f.lower().endswith((".png", ".jpg"))]
            if cands:
                break
        stem = os.path.splitext(os.path.basename(path))[0].lower()[:5]
        cands.sort(key=lambda p: (stem not in os.path.basename(p).lower(), len(p)))
        tex = cands[0] if cands else None
    if not tex:
        return
    img = bpy.data.images.load(tex, check_existing=True)
    img.alpha_mode = "CHANNEL_PACKED"  # alpha is the tint mask, not transparency
    if explicit:
        # explicit texture: swap the base-colour image (not track treads) in every material
        for o in objs:
            for slot in getattr(o, "material_slots", []):
                m = slot.material
                if m is None or not m.use_nodes:
                    continue
                for n in m.node_tree.nodes:
                    if n.type == "TEX_IMAGE" and n.image and "albedo" in n.image.name.lower() and "track" not in n.image.name.lower() or (n.type == "TEX_IMAGE" and n.image and n.image.name.startswith("rgb_")):
                        n.image = img
        return
    for o in objs:
        if o.type != "MESH":
            continue
        for slot in o.material_slots:
            m = slot.material
            if m is None or not m.use_nodes:
                continue
            nt = m.node_tree
            texnodes = [n for n in nt.nodes if n.type == "TEX_IMAGE"]
            ok = [n for n in texnodes if n.image and (n.image.packed_file or n.image.has_data or os.path.exists(bpy.path.abspath(n.image.filepath)))]
            if ok:
                continue
            if texnodes:
                for n in texnodes:
                    n.image = img
                continue
            bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
            if bsdf is None:
                continue
            tn = nt.nodes.new("ShaderNodeTexImage")
            tn.image = img
            nt.links.new(tn.outputs["Color"], bsdf.inputs["Base Color"])


cell = 4.0
for i, (label, path) in enumerate(items):
    tex = None
    if "|" in path:
        path, tex = path.split("|", 1)
    objs = import_any(path)
    fix_textures(objs, path, tex)
    # hide non-mesh helpers; parent everything under an empty to move/scale
    root = bpy.data.objects.new("root_" + label, None)
    scene.collection.objects.link(root)
    for o in objs:
        if o.parent is None:
            o.parent = root
    bpy.context.view_layer.update()
    mn, mx = bounds(objs)
    size = max(mx.x - mn.x, mx.y - mn.y, mx.z - mn.z)
    s = (cell * 0.8) / size
    root.scale = (s, s, s)
    c = (mn + mx) / 2
    r, col = divmod(i, cols)
    root.location = Vector((col * cell - c.x * s, -r * cell - c.y * s, -mn.z * s))
    # label
    bpy.ops.object.text_add(location=(col * cell - cell * 0.45, -r * cell - cell * 0.45, 0))
    t = bpy.context.object
    t.data.body = label
    t.data.size = 0.28
    mat = bpy.data.materials.new("txt")
    mat.diffuse_color = (0.9, 0.9, 0.9, 1)
    t.data.materials.append(mat)

rows = math.ceil(len(items) / cols)
# ground
bpy.ops.mesh.primitive_plane_add(size=1, location=((cols - 1) * cell / 2, -(rows - 1) * cell / 2, -0.01))
g = bpy.context.object
g.scale = (cols * cell + 4, rows * cell + 4, 1)
gm = bpy.data.materials.new("ground")
gm.use_nodes = True
gm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.08, 0.09, 0.1, 1)
g.data.materials.append(gm)

# camera: orthographic 3/4 view
cam = bpy.data.cameras.new("cam")
cam.type = "ORTHO"
cam.ortho_scale = max(cols, rows * 1.4) * cell * 1.05
co = bpy.data.objects.new("cam", cam)
scene.collection.objects.link(co)
center = Vector(((cols - 1) * cell / 2, -(rows - 1) * cell / 2, 0))
co.location = center + Vector((float(os.environ.get("CAMX", "28")), -40, float(os.environ.get("CAMZ", "22"))))
direction = center - co.location
co.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()
scene.camera = co

sun = bpy.data.lights.new("sun", "SUN")
sun.energy = 3.5
so = bpy.data.objects.new("sun", sun)
so.rotation_euler = (math.radians(50), math.radians(10), math.radians(35))
scene.collection.objects.link(so)
world = bpy.data.worlds.new("w")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs[0].default_value = (0.35, 0.37, 0.4, 1)
world.node_tree.nodes["Background"].inputs[1].default_value = 0.8
scene.world = world

scene.render.engine = "CYCLES"
scene.cycles.samples = 24
scene.cycles.use_denoising = False
scene.render.resolution_x = 1600
scene.render.resolution_y = int(1600 * (rows * 1.0 / cols) * 1.0) if rows / cols > 0.5 else 800
scene.render.filepath = out
scene.view_settings.view_transform = "Standard"
bpy.ops.render.render(write_still=True)
print("wrote", out)
