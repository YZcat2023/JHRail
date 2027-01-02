extends SceneTree
func _initialize() -> void:
	var has_prop := false
	for p in ClassDB.class_get_property_list("BaseMaterial3D"):
		if String(p["name"]) == "dither_enabled":
			has_prop = true
	print("BaseMaterial3D has dither_enabled: ", has_prop)
	var ps = load("res://assets/models/ss1/ss1_r24.glb") as PackedScene
	var inst = ps.instantiate()
	var names := {}
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var mesh = (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			var m = (mi as MeshInstance3D).get_active_material(s)
			if m is BaseMaterial3D:
				var bm := m as BaseMaterial3D
				var nm := String(bm.resource_name)
				if not names.has(nm):
					names[nm] = true
				if nm.begins_with("0809") or nm.begins_with("象牙白"):
					print("PAINT ", mi.name, " | ", nm, " | transp=", bm.transparency, " | scissor=", bm.alpha_scissor_threshold, " | dither=", bm.get("dither_enabled") if has_prop else "n/a", " | depth_draw=", bm.depth_draw_mode, " | cull=", bm.cull_mode, " | uv1_scale=", bm.uv1_scale, " | tex=", bm.albedo_texture.resource_path if bm.albedo_texture else "none")
	print("all materials: ", names.keys())
	quit()
