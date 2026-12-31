extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.environment = Environment.new()
	cam.environment.background_mode = Environment.BG_COLOR
	cam.environment.background_color = Color.WHITE
	cam.environment.background_energy_multiplier = 3.0
	cam.environment.tonemap_mode = Environment.TONE_MAPPER_REINHARDT
	cam.environment.tonemap_white = 6.0
	var effect := preload("res://src/weather/sun_flare.gd").new()
	cam.compositor = Compositor.new()
	cam.compositor.compositor_effects = [effect]
	var sun := Vector3(-0.6,0.38,-1).normalized()
	var results := {}
	for mode in range(-1,5):
		if mode >= 0:
			effect.update_sun(sun,0,0)
			effect._style = mode
			effect.update_sun(sun,0,0)
			assert(effect._style == mode)
		for frame in 3:
			await RenderingServer.frame_post_draw
		var fingerprint := hash(root.get_texture().get_image().get_data())
		print(mode, ": ", fingerprint)
		results[fingerprint] = true
	for weather in [Vector2(0.6,0),Vector2(0,0.01)]:
		effect.update_sun(sun,weather.x,weather.y)
		assert(effect._sun.w == 0)
	effect.update_sun(Vector3.DOWN,0,0)
	assert(effect._sun.w == 0)
	var blocker := MeshInstance3D.new()
	blocker.mesh = BoxMesh.new()
	blocker.position = sun * 3
	root.add_child(blocker)
	var blocked := {}
	for gain in [0,1]:
		effect.update_sun(sun,0,gain)
		for frame in 3:
			await RenderingServer.frame_post_draw
		blocked[hash(root.get_texture().get_image().get_data())] = true
	print("Blocked variants: ", blocked.size())
	quit(0 if blocked.size() == 1 and results.size() == 6 else 1)
