extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var track = TrackPath.new(); track.generate(20261215)
	var sim = TrainSim.new(Consist.by_preset("passenger"))
	var tn = TrainNode.new(); root.add_child(tn); tn.setup(sim, track)
	await process_frame
	var surfaces := []
	for mi in tn.model_root.find_children("*", "MeshInstance3D", true, false):
		var nm := str(mi.name)
		var use := nm.begins_with("SS1 | 连续外蒙皮") or ("主灯直筒" in nm) or ("包边盖板_001" in nm) or ("独立屋肩构件" in nm)
		if not use or not mi.visible or tn._is_plugin_part_node(mi): continue
		var tr: Transform3D = mi.transform
		var parent: Node = mi.get_parent()
		while parent != tn:
			tr = (parent as Node3D).transform * tr
			parent = parent.get_parent()
		surfaces.append([mi.mesh.generate_triangle_mesh(), tr, tr.affine_inverse(), nm])
		print("USE ", nm)
	var zs = [0.0, 5.5, 6.0, 7.0, 8.0, 8.5, 9.0, 9.5, 10.0, 10.5]
	var xs = [-1.9, -1.7, -1.6, -1.5, -1.4, -1.0, -0.5, 0.0, 0.5, 1.0, 1.4, 1.5, 1.6, 1.7, 1.9]
	for z in zs:
		var line := "z=%4.1f " % z
		for x in xs:
			var ray := Vector3(x, 6.5, z)
			var best_y := -999.0
			for item in surfaces:
				var inv: Transform3D = item[2]
				var hit: Dictionary = item[0].intersect_ray(inv * ray, inv.basis * Vector3.DOWN)
				if hit.is_empty(): continue
				var pt: Vector3 = item[1] * hit.position
				var nrm: Vector3 = (item[1].basis * (hit.normal as Vector3)).normalized()
				if pt.y > best_y and nrm.y > 0.2:
					best_y = pt.y
			line += " %4.2f" % best_y if best_y > 0.0 else "  -- "
		print(line)
	quit()
