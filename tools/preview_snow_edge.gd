extends SceneTree
func _initialize():
	preview.call_deferred()
func preview():
	var track := TrackPath.new()
	track.generate(123)
	var field := TerrainField.new()
	field.build(track,123)
	var terrain := Terrain.new()
	root.add_child(terrain)
	terrain.build(field)
	var tb := TrackBuilder.build(track)
	root.add_child(tb.root)
	var mat = tb.materials.ballast
	terrain.attach_patch_snow(mat,0.91)
	mat.next_pass.set_shader_parameter("stone_mask",mat.albedo_texture)
	mat.next_pass.set_shader_parameter("stone_cut",mat.alpha_scissor_threshold)
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	sun.rotation_degrees = Vector3(-47,32,0)
	sun.shadow_enabled = true
	sun.light_energy = 1.45
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.environment = Environment.new()
	cam.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	cam.environment.ambient_light_color = Color.WHITE
	cam.environment.ambient_light_energy = 0.48
	var snow := preload("res://src/weather/snow_accumulation.gd").new()
	root.add_child(snow)
	snow.setup(track,field)
	terrain.attach_patch_snow(tb.materials.sleeper,0.60)
	cam.position = track.point_at(10,3.25,1.55)
	cam.look_at(track.point_at(13,2.5,-0.53))
	await physics_frame
	await physics_frame
	for depth in [0.0,0.05,0.13,0.26]:
		var cov := 1.0 if depth > 0 else 0.0
		PropMeshFactory.set_snow_coat(cov,depth,Vector2.RIGHT)
		for i in 34:
			snow.update_snow(0.016,cam.position,cov,Vector2.RIGHT,depth)
		for j in 8: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png('res://captures/%s_%s.png'%[OS.get_cmdline_user_args()[0],depth])
	quit()
