extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var weather := preload("res://src/weather/weather_system.gd").new()
	root.add_child(weather)
	weather.mist.free() # Isolated test skips _build(), which normally owns this node.
	weather.world_env = WorldEnvironment.new()
	weather.add_child(weather.world_env)
	if not weather.USE_SKYDOME:
		weather.world_env.environment = Environment.new()
		weather.sun = DirectionalLight3D.new()
		weather.add_child(weather.sun)
		weather._banks = weather.CloudBanks.new()
		weather.add_child(weather._banks)
		weather._build_clouds3()
		assert(weather._skydome == null and weather.clouds_driver != null)
		assert(weather.clouds3 != null and weather.clouds3.cloud_shadows)
		var comp := weather.world_env.compositor
		weather.set_motion_shutter(120)
		assert(comp.compositor_effects == [weather.clouds3, weather._motion_blur, weather._flare])
		weather.set_motion_shutter(0)
		assert(comp.compositor_effects == [weather.clouds3, weather._flare])
		print("SunshineClouds3 active; cloud shadows and shutter stack OK")
		quit()
		return
	weather._build_clouds3()
	assert(weather.clouds3 == null and weather.clouds_driver == null)
	weather.set_motion_shutter(120)
	assert(weather.world_env.compositor.compositor_effects.size() == 2)
	weather.set_motion_shutter(0)
	assert(weather.world_env.compositor.compositor_effects.size() == 1)
	var cam := Camera3D.new()
	root.add_child(cam)
	var layer := weather._skydome
	for key in ["cloud_tex_a","cloud_tex_b"]:
		var tex: NoiseTexture2D = layer.mat.get_shader_parameter(key)
		if tex.get_image() == null:
			await tex.changed
	var results := {}
	for amount in [0.,.5,1.]:
		layer.sync_sky(Vector3.UP,1.,amount,Vector2.ZERO,0.)
		for i in 4:
			await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var fingerprint := hash(frame.get_data())
		results[fingerprint] = true
		print(amount," ",fingerprint," ",frame.get_pixel(160,30)," ",frame.get_pixel(160,150))
	quit(0 if results.size() == 3 else 1)
