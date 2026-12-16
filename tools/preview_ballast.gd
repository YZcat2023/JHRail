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
	for x in [3.25,0.0]:
		cam.position = track.point_at(10,x,1.55)
		cam.look_at(track.point_at(13,x*0.77,-0.53))
		for j in 6: await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png('res://captures/ballast_%s.png'%x)
	quit()
