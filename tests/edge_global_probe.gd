extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position.z = 9.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.55,0.55,0.55)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	camera.environment = env
	for i in 3:
		var shape := BoxMesh.new()
		shape.size = [Vector3(3,5,2),Vector3(3,1.3,1),Vector3(4,2,1)][i]
		shape.material = mat
		var xf := Transform3D(Basis.IDENTITY,Vector3((i-1)*6,0,0))
		if i == 1:
			var instances := MultiMeshInstance3D.new()
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = shape
			mm.instance_count = 1
			mm.set_instance_transform(0,xf)
			instances.name = "Sleepers"
			instances.multimesh = mm
			root.add_child(instances)
		else:
			var obj := MeshInstance3D.new()
			obj.mesh = shape
			obj.name = "GreenBody" if i == 0 else "TreeCanopy"
			obj.transform = xf
			root.add_child(obj)
	await process_frame
	await process_frame
	var mats: Dictionary = root.get_node("EdgeFinish").finishes
	var frames: Array[Image] = []
	for strength in [0.0,0.05]:
		for finish in mats.values():
			finish.set_shader_parameter("edge_meters", strength)
		for i in 4:
			await RenderingServer.frame_post_draw
		frames.append(root.get_texture().get_image())
	var silhouette_changes := 0
	var counts := [0,0,0]
	for y in frames[0].get_height():
		for x in frames[0].get_width():
			if (frames[0].get_pixel(x,y).r > 0.08) != (frames[1].get_pixel(x,y).r > 0.08):
				silhouette_changes += 1
			if absf(frames[0].get_pixel(x,y).r - frames[1].get_pixel(x,y).r) > 0.006:
				counts[int(3.0*x/frames[0].get_width())] += 1
	print("Body / sleepers / tree changed pixels: ", counts)
	print("Silhouette changes: ", silhouette_changes)
	quit(0 if counts[0] > 20 and counts[1] > 20 and counts[2] == 0 and silhouette_changes == 0 else 1)
