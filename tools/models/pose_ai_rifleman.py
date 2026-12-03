"""Pose the rigged Tripo rifleman (T-pose GLB) into a standing pose and bake a static mesh for Roblox.

usage: python3 pose_ai_rifleman.py -- <rigged.glb> <out_dir> [arm_angle=75] [lite_tris=2000]
Needs bpy (pip install bpy). Writes <out_dir>/AIRifleman_Full.glb (all triangles) and
AIRifleman_Lite.glb (decimated), feet at the origin, facing glTF -Z (Roblox LookVector), 1024 texture.
"""
import bpy, sys, math
from mathutils import Matrix, Vector
a = sys.argv[sys.argv.index('--')+1:]
src, outdir = a[0], a[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
for o in list(bpy.data.objects):
    if o.type == 'MESH' and len(o.data.polygons) < 200: bpy.data.objects.remove(o)
arm = [o for o in bpy.data.objects if o.type == 'ARMATURE'][0]
mesh = [o for o in bpy.data.objects if o.type == 'MESH'][0]
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode='POSE')
def rot(name, toward, deg):
    pb = arm.pose.bones[name]
    h = pb.head.copy(); d = (pb.tail - pb.head).normalized()
    t = (arm.matrix_world.inverted().to_3x3() @ Vector(toward)).normalized()
    axis = d.cross(t).normalized()
    pb.matrix = Matrix.Translation(h) @ Matrix.Rotation(math.radians(deg), 4, axis) @ Matrix.Translation(-h) @ pb.matrix
    bpy.context.view_layer.update()
ang = float(a[2]) if len(a) > 2 else 72
rot('mixamorig:LeftArm', (0, 0, -1), ang)
rot('mixamorig:RightArm', (0, 0, -1), ang)
rot('mixamorig:LeftForeArm', (0, -1, 0), 15)
rot('mixamorig:RightForeArm', (0, -1, 0), 15)
bpy.ops.object.mode_set(mode='OBJECT')
bpy.context.view_layer.objects.active = mesh
mesh.select_set(True)
for m in mesh.modifiers:
    if m.type == 'ARMATURE': bpy.ops.object.modifier_apply(modifier=m.name)
mw = mesh.matrix_world.copy(); mesh.parent = None; mesh.matrix_world = mw
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
for o in list(bpy.data.objects):
    if o != mesh: bpy.data.objects.remove(o)
mesh.vertex_groups.clear()
# feet on origin, centred
bb = [Vector(c) for c in mesh.bound_box]
mn = Vector((min(v.x for v in bb), min(v.y for v in bb), min(v.z for v in bb))); mx = Vector((max(v.x for v in bb), max(v.y for v in bb), max(v.z for v in bb)))
mesh.data.transform(Matrix.Translation(Vector((-(mn.x+mx.x)/2, -(mn.y+mx.y)/2, -mn.z))))
# face Blender +Y = glTF -Z = Roblox LookVector
mesh.data.transform(Matrix.Rotation(math.pi, 4, 'Z'))
for img in bpy.data.images:
    if img.size[0] > 1024:
        img.scale(1024, 1024); img.pack()
mesh.name = 'AIRifleman'; mesh.data.name = 'AIRifleman'
def tris(): return sum(len(p.vertices) - 2 for p in mesh.data.polygons)
def export(name):
    bpy.ops.export_scene.gltf(filepath=f'{outdir}/{name}.glb', export_format='GLB', use_selection=False, export_yup=True, export_image_format='JPEG')
    print('EXPORT', name, tris(), tuple(round(d, 3) for d in mesh.dimensions))
mesh.name = 'AIRifleman_Full'; export('AIRifleman_Full')
target = int(a[3]) if len(a) > 3 else 1500
d = mesh.modifiers.new('dec', 'DECIMATE'); d.ratio = target / tris(); d.delimit = {'UV', 'SEAM', 'SHARP'}
bpy.ops.object.modifier_apply(modifier='dec')
mesh.name = 'AIRifleman_Lite'; export('AIRifleman_Lite')
