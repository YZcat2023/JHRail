extends SceneTree

func _initialize() -> void:
	var batch := preload("res://src/city/city_batch.gd").new()
	for size: Vector3 in [Vector3(9, 12, 7), Vector3(16, 0.08, 8), Vector3(1.6, 0.09, 0.22)]:
		if not _check_shape(batch, size):
			quit(1)
			return
	call_deferred("_render_probe")

func _check_shape(batch: CityBatch, size: Vector3) -> bool:
	var reference := PackedVector3Array()
	for scale_uv in [0.3, 1.7]:
		batch.streams.clear()
		batch.box("concrete", null, Vector3.ZERO, size, Basis.IDENTITY, Color.WHITE, scale_uv)
		var st: SurfaceTool = batch.streams["concrete"]["st"]
		var vertices: PackedVector3Array = st.commit_to_arrays()[Mesh.ARRAY_VERTEX]
		if vertices.size() != 36 or (not reference.is_empty() and vertices != reference):
			return false
		reference = vertices
		var edges := {}
		for i in range(0, vertices.size(), 3):
			var a := vertices[i]
			var b := vertices[i+1]
			var c := vertices[i+2]
			if (c-a).cross(b-a).length_squared() < 1e-12:
				return false
			for j in 3:
				var p := vertices[i+j]
				var q := vertices[i+(j+1)%3]
				var pair := [p,q]
				edges[pair] = edges.get(pair,0) + 1
		for pair in edges:
			if edges[pair] != 1 or not edges.has([pair[1],pair[0]]):
				return false
	print("Closed, consistent winding, UV independent: ", size, " triangles: ", reference.size()/3)
	return true

func _render_probe() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(6, 1, 6)
	camera.look_at(Vector3.ZERO)
	var box := MeshInstance3D.new()
	var shapes := CityBatch.new()
	shapes.box("concrete", null, Vector3.ZERO, Vector3(7, 3, 7))
	shapes.box("concrete", null, Vector3(0,1.54,0), Vector3(7.4,0.08,7.4))
	var mesh_stream: SurfaceTool = shapes.streams["concrete"]["st"]
	box.mesh = mesh_stream.commit()
	root.add_child(box)
	var light := DirectionalLight3D.new()
	root.add_child(light)
	light.rotation_degrees = Vector3(-30, 25, 0)
	for frame in 6:
		await process_frame
	print(RenderingServer.get_current_rendering_method(), " finish visible: ", root.get_node("EdgeFinish").visible)
	quit(0)
