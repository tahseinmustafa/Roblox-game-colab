import sys,bpy
bpy.ops.wm.read_factory_settings(use_empty=True)
for p in sys.argv[sys.argv.index('--')+1:]:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if p.endswith('.fbx'): bpy.ops.import_scene.fbx(filepath=p)
    else: bpy.ops.import_scene.gltf(filepath=p)
    print('==',p.split('/')[-1])
    for o in bpy.data.objects:
        tris=sum(len(f.vertices)-2 for f in o.data.polygons) if o.type=='MESH' else ''
        print(' ',o.type,o.name,tris,[s.material.name for s in o.material_slots if s.material] if o.type=='MESH' else '', tuple(round(d,2) for d in o.dimensions))
    for m in bpy.data.materials:
        imgs=[n.image.name+f"({n.image.size[0]})" for n in m.node_tree.nodes if n.type=='TEX_IMAGE' and n.image] if m.use_nodes else []
        print('  mat',m.name,imgs)
