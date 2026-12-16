extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var track = TrackPath.new(); track.generate(20261215)
	var sim = TrainSim.new(Consist.by_preset("passenger"))
	var tn = TrainNode.new(); root.add_child(tn); tn.setup(sim, track)
	await process_frame
	var n := 0
	for mi in tn.model_root.find_children("*", "MeshInstance3D", true, false):
		if not mi.visible or tn._is_plugin_part_node(mi):
			continue
		var tr: Transform3D = mi.transform
		var parent: Node = mi.get_parent()
		while parent != tn:
			tr = (parent as Node3D).transform * tr
			parent = parent.get_parent()
		var bb: AABB = tr * mi.mesh.get_aabb()
		if bb.end.y > 5.12 and bb.end.z > -11.2 and bb.position.z < 11.2 and bb.end.x > -2.2 and bb.position.x < 2.2 and bb.position.y < 6.5:
			n += 1
			print("HIGH %-36s pos=(%.2f,%.2f,%.2f) size=(%.2f,%.2f,%.2f)" % [str(mi.name), bb.position.x,bb.position.y,bb.position.z,bb.size.x,bb.size.y,bb.size.z])
	print("high=", n)
	quit()
