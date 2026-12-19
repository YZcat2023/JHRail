extends SceneTree
# Measure how much of a thin diagonal shadow survives camera retreat.
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	var light := DirectionalLight3D.new()
	light.shadow_enabled = true
	light.rotation_degrees = Vector3(-52,34,0)
	light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	light.directional_shadow_blend_splits = true
	light.directional_shadow_max_distance = 230
	light.directional_shadow_split_1 = 0.025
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
	rod.size = Vector3(4,0.04,0.04)
	bar.mesh = rod
	bar.position.y = 0.6
	bar.rotation.y = 0.21
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	root.add_child(bar)
	await process_frame
	await process_frame
	for child in bar.get_children(true):
		child.visible = false
	var original := light.directional_shadow_split_2
	print("initial splits ",light.directional_shadow_split_1," ",original," ",light.directional_shadow_split_3)
	for split in [original,0.09]:
		light.directional_shadow_split_2 = split
		for distance in [4.0,8.0,12.0,17.0]:
			cam.position = Vector3(0,0.8,0.6)*distance
			cam.look_at(Vector3.ZERO)
			for frame in 5:
				await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			var baseline := img.get_pixel(320,100).r
			var peaks := PackedFloat32Array()
			var span := int(290/distance)
			for x in range(320-span,320+span):
				var peak := 0.0
				for y in range(110,250):
					peak = maxf(peak,baseline-img.get_pixel(x,y).r)
				peaks.append(peak)
			var avg := 0.0
			var holes := 0
			for peak in peaks:
				avg += peak/peaks.size()
				if peak < baseline*0.15:
					holes += 1
			print("split2=",split," distance=",distance," baseline=",snappedf(baseline,0.01)," contrast=",snappedf(avg,0.001)," weak=",holes,"/",peaks.size())
	quit()
