extends SceneTree

func _initialize() -> void:
	var track := TrackPath.new()
	track.generate(123)
	var built := TrackBuilder.build(track, {"accessories":{"catenary":{"enabled":false}}})
	var model: Node3D = built.root
	var ties: MultiMesh = model.get_node("Sleepers").multimesh
	var surface := ties.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = surface[Mesh.ARRAY_NORMAL]
	var center := -INF
	var seat := -INF
	var ends := 0
	for i in vertices.size():
		var v := vertices[i]
		if normals[i].y > 0.99:
			if absf(v.x) < 0.31:
				center = maxf(center,v.y)
			if absf(v.x) > 0.50:
				seat = maxf(seat,v.y)
		if absf(normals[i].x) > 0.999:
			assert(normals[i].x * v.x > 0)
			ends |= 1 if v.x < 0 else 2
	assert(ends == 3 and seat > center + 0.04)
	assert(is_equal_approx(center,TrackBuilder.sleeper_height(0)))
	assert(is_equal_approx(seat,TrackBuilder.sleeper_height(TrackBuilder.RAIL_HALF_GAUGE)))
	assert(ties.mesh.get_aabb().position.y < TrackBuilder.BALLAST_TOP)
	var count := 0
	for node in model.get_children():
		if node.name.begins_with("Fasteners_"):
			var clips: MultiMesh = node.multimesh
			assert(clips.mesh.get_aabb().size.x > 1.5)
			for i in clips.instance_count:
				assert(clips.get_instance_transform(i).is_equal_approx(ties.get_instance_transform(count)))
				count += 1
	assert(count == ties.instance_count and count > 0)
	print("PASS sleepers=",count," center=",center," seat=",seat)
	model.free()
	quit()
