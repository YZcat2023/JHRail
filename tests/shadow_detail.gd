extends SceneTree
# Count two separate projected shadows, with a lit gap between them.
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	var light := DirectionalLight3D.new()
	light.shadow_enabled = true
	light.rotation_degrees = Vector3(-90,0,0)
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	light.directional_shadow_blend_splits = true
	light.directional_shadow_max_distance = 230
	light.directional_shadow_split_1 = 30.0 / 230.0
	light.shadow_blur = 0.55
	light.shadow_bias = 0.035
	light.shadow_normal_bias = 0.65
	root.add_child(light)
	var plane := MeshInstance3D.new()
	var ground := PlaneMesh.new()
	ground.size = Vector2(45,45)
	plane.mesh = ground
	root.add_child(plane)
	var bar := MeshInstance3D.new()
	var rod := BoxMesh.new()
	rod.size = Vector3(4,0.045,0.045)
	bar.mesh = rod
	bar.position.y = 0.6
	bar.rotation.y = 0.12
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	root.add_child(bar)
	var second := bar.duplicate() as MeshInstance3D
	second.position.z += 0.115
	root.add_child(second)
	await process_frame
	await process_frame
	for child in bar.get_children(true)+second.get_children(true):
		child.visible = false
	RenderingServer.directional_soft_shadow_filter_set_quality(3)
	cam.fov = 22
	cam.rotation_degrees = Vector3(-90,0,0)
	for atlas in [4096,8192]:
		RenderingServer.directional_shadow_atlas_set_size(atlas,false)
		for distance in [5.0,15.0,28.0]:
			cam.position = Vector3(0,distance,0.0575)
			for frame in 6:
				await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			var count := 0
			for x in range(280,360):
				var runs := 0
				var inside := false
				var threshold := img.get_pixel(x,90).r * 0.8
				for y in range(135,225):
					var dark := img.get_pixel(x,y).r < threshold
					if dark and not inside:
						runs += 1
					inside = dark
				if runs == 2:
					count += 1
			print("atlas=",atlas," distance=",distance," resolved=",count,"/80")
	quit()
