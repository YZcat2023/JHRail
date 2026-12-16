extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var track = TrackPath.new(); track.generate(20261215)
	var sim = TrainSim.new(Consist.by_preset("passenger"))
	var tn = TrainNode.new(); root.add_child(tn); tn.setup(sim, track)
	await process_frame
	print("--- meshes in loco rear/top box ---")
	for mi in tn.model_root.find_children("*", "MeshInstance3D", true, false):
		if not mi.visible or tn._is_plugin_part_node(mi): continue
		var tr: Transform3D = mi.transform
		var parent: Node = mi.get_parent()
		while parent != tn:
			tr = (parent as Node3D).transform * tr
			parent = parent.get_parent()
		var bb: AABB = tr * mi.mesh.get_aabb()
		if bb.position.y > 5.2 or bb.end.y < 3.9 or bb.end.z < 3.5 or bb.position.z > 11.2 or bb.end.x < -1.6 or bb.position.x > 1.6:
			continue
		if bb.size.x > 4.0 or bb.size.z > 24.0 or bb.size.y > 5.0: continue
		var mats := []
		for s in mi.mesh.get_surface_count():
			var m: Material = mi.get_active_material(s)
			mats.append("%s(snowpass=%s)" % [m.resource_name if m else "null", m.next_pass.shader.resource_path if m and m.next_pass and m.next_pass is ShaderMaterial else "-"])
		print("%-34s bb=(%.2f..%.2f, %.2f..%.2f, %.2f..%.2f) solid=%s mats=%s" % [str(mi.name), bb.position.x,bb.end.x,bb.position.y,bb.end.y,bb.position.z,bb.end.z, str(mi.has_meta("solid_snow")), str(mats)])
	print("--- trailer visual globals ---")
	for c in tn.trailer_visual.get_children():
		var n := c as Node3D
		if n != null: print(n.name, " pos=", n.global_position)
	print("camera? loco global=", tn.global_position)
	quit()

