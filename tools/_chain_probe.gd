extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _chain(m: Material) -> String:
	var out := []
	var cur := m
	var n := 0
	while cur != null and n < 8:
		var sp := ""
		if cur is ShaderMaterial and (cur as ShaderMaterial).shader != null:
			sp = (cur as ShaderMaterial).shader.resource_path
		out.append("%s[%s]" % [cur.resource_name if cur.resource_name != "" else cur.get_class(), sp])
		cur = cur.next_pass
		n += 1
	return " -> ".join(out)
func _run() -> void:
	var track = TrackPath.new(); track.generate(20261215)
	var sim = TrainSim.new(Consist.by_preset("passenger"))
	var tn = TrainNode.new(); root.add_child(tn); tn.setup(sim, track)
	await process_frame
	for mi in tn.model_root.find_children("*", "MeshInstance3D", true, false):
		var nm := str(mi.name)
		if not (nm.begins_with("SS1 | 连续外蒙皮") or ("主灯直筒" in nm) or nm.begins_with("R21 屋顶平面底板") or nm.begins_with("R24 独立屋肩构件")):
			continue
		print("NODE ", nm, " override=", mi.material_override)
		for s in mi.mesh.get_surface_count():
			var base: Material = mi.get_active_material(s)
			print("  ", s, " base=", base, " chain=", _chain(base))
	quit()
