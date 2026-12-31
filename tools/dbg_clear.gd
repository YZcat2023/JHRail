extends SceneTree
func _initialize() -> void:
	var t := TrackPath.new()
	t.generate(20261215)
	var f := TerrainField.new()
	f.build(t, 8801)
	var sg := preload("res://tools/offline_scenery.gd").new()
	get_root().add_child(sg)
	sg.generate(t, f, 424242, {})
	var tp := t.point_at(10.0, 0.0, 0.0)
	print("track_point_10=", tp, " len=", t.length)
	for c in sg.chunks.slice(0, 3):
		for child in (c["root"] as Node3D).get_children():
			if child is MultiMeshInstance3D:
				var mm: MultiMesh = (child as MultiMeshInstance3D).multimesh
				var o := mm.get_instance_transform(0).origin
				print("  ", (child as Node3D).name, " n=", mm.instance_count, " o0=", o, " d_to_p10=", Vector2(o.x, o.z).distance_to(Vector2(tp.x, tp.z)))
	quit()
