import bpy, json, sys
from pathlib import Path
from mathutils import Vector

out = {"file": bpy.data.filepath, "objects": [], "collections": []}
for c in bpy.data.collections:
    out["collections"].append({"name": c.name, "objects": len(c.objects), "hide_render": c.hide_render})
dg = bpy.context.evaluated_depsgraph_get()
total_tris = 0
for o in bpy.data.objects:
    row = {
        "name": o.name, "type": o.type,
        "visible": o.visible_get(), "hide_render": o.hide_render,
        "parent": o.parent.name if o.parent else None,
        "collections": [c.name for c in o.users_collection],
        "modifiers": [(m.name, m.type, getattr(m, "show_viewport", None), getattr(m, "show_render", None)) for m in o.modifiers],
    }
    if o.type == "MESH":
        ev = o.evaluated_get(dg)
        try:
            me = ev.to_mesh()
            tris = sum(len(p.vertices) - 2 for p in me.polygons)
            row["eval_verts"] = len(me.vertices); row["eval_tris"] = tris
            row["materials"] = [m.name if m else None for m in me.materials]
            if o.visible_get():
                total_tris += tris
            ev.to_mesh_clear()
        except Exception as e:
            row["eval_error"] = str(e)
    out["objects"].append(row)
# scene bounds of visible evaluated meshes
mn = Vector((1e18, 1e18, 1e18)); mx = Vector((-1e18, -1e18, -1e18))
for o in bpy.data.objects:
    if o.type != "MESH" or not o.visible_get():
        continue
    ev = o.evaluated_get(dg)
    for corner in ev.bound_box:
        w = ev.matrix_world @ Vector(corner)
        for i in range(3):
            mn[i] = min(mn[i], w[i]); mx[i] = max(mx[i], w[i])
out["bounds_min"] = list(mn); out["bounds_max"] = list(mx)
out["size"] = [mx[i] - mn[i] for i in range(3)]
out["visible_eval_tris"] = total_tris
out["unit_system"] = bpy.context.scene.unit_settings.system
out["scale_length"] = bpy.context.scene.unit_settings.scale_length
out["gltf_props"] = [p.identifier for p in bpy.ops.export_scene.gltf.get_rna_type().properties][:80]
Path(sys.argv[-1]).write_text(json.dumps(out, ensure_ascii=False, indent=1), "utf8")
print("INSPECT_DONE", out["visible_eval_tris"], out["size"])
