import bpy, sys, time
from pathlib import Path
from mathutils import Vector, Matrix
out = Path(sys.argv[-1])
exclude = ("REF", "Z", "90 ", "R10", "R13", "99 ")
bpy.ops.object.select_all(action="DESELECT")
dg = bpy.context.evaluated_depsgraph_get()
baked = []
for o in list(bpy.data.objects):
    if o.type not in ("MESH", "CURVE"):
        continue
    if not o.visible_get():
        continue
    cols = [c.name for c in o.users_collection]
    if any(c.startswith(exclude) for c in cols):
        continue
    ev = o.evaluated_get(dg)
    try:
        me = bpy.data.meshes.new_from_object(ev, depsgraph=dg)
    except Exception as e:
        print("SKIP", o.name, e, flush=True)
        continue
    baked.append((o, me))
print("BAKED", len(baked), flush=True)
mn = Vector((1e18,1e18,1e18)); mx = Vector((-1e18,-1e18,-1e18))
for o, me in baked:
    mw = o.matrix_world.copy()
    me.transform(mw)
    me.update()
    o.modifiers.clear()
    o.data = me
    o.matrix_world = Matrix.Identity(4)
    o.select_set(True)
    for v in me.vertices:
        for i in range(3):
            mn[i] = min(mn[i], v.co[i]); mx[i] = max(mx[i], v.co[i])
print("WORLD_SIZE", tuple(round(x,2) for x in (mx-mn)), flush=True)
bpy.context.view_layer.update()
t0 = time.time()
bpy.ops.export_scene.gltf(
    filepath=str(out), export_format="GLB", use_selection=True,
    export_apply=False, export_yup=True, export_cameras=False,
    export_animations=False, export_materials="EXPORT",
    export_texcoords=True, export_normals=True, export_image_format="AUTO",
)
print("EXPORTED", out, round(out.stat().st_size / 1048576, 2), "MB in", round(time.time() - t0, 1), "s", flush=True)
