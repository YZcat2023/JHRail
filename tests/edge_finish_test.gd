extends SceneTree

func _initialize() -> void:
	var batch := preload("res://src/city/city_batch.gd").new()
	var size := Vector3(9, 12, 7)
	var reference := PackedVector3Array()
	for scale_uv in [0.3, 1.7]:
		batch.streams.clear()
		batch.box("concrete", null, Vector3.ZERO, size, Basis.IDENTITY, Color.WHITE, scale_uv)
		var st: SurfaceTool = batch.streams["concrete"]["st"]
		var vertices: PackedVector3Array = st.commit_to_arrays()[Mesh.ARRAY_VERTEX]
		if vertices.size() <= 36 or (not reference.is_empty() and vertices != reference):
			quit(1)
			return
		reference = vertices
		var edges := {}
		for i in range(0, vertices.size(), 3):
			var a := vertices[i]
			var b := vertices[i+1]
			var c := vertices[i+2]
			if (c-a).cross(b-a).dot(a) <= 0.0:
				quit(2)
				return
			for j in 3:
				var p := vertices[i+j]
				var q := vertices[i+(j+1)%3]
				var pair := [p,q] if p < q else [q,p]
				edges[pair] = edges.get(pair,0) + 1
		for count in edges.values():
			if count != 2:
				quit(3)
				return
	print("Closed outward mesh, UV independent: ", reference.size()/3, " triangles")
	call_deferred("_render_probe")

func _render_probe() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(6, 1, 6)
	camera.look_at(Vector3.ZERO)
	var box := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = Vector3(7, 3, 7)
	box.mesh = shape
	root.add_child(box)
	var light := DirectionalLight3D.new()
	root.add_child(light)
	light.rotation_degrees = Vector3(-30, 25, 0)
	for frame in 6:
		await process_frame
	print(RenderingServer.get_current_rendering_method(), " finish visible: ", root.get_node("EdgeFinish").visible)
	quit(0)
