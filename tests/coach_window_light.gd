extends SceneTree
## Forward+ GPU test: godot.exe --resolution 640x360 --script res://tests/coach_window_light.gd

var camera := Camera3D.new()
var env := Environment.new()
var lamp := OmniLight3D.new()

func _initialize() -> void:
	_run.call_deferred()

func _frame() -> Image:
	for i in 5: await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

# Compare the same lit interior at exactly the same exposure. Disable only
# the optical passes, one at a time, to isolate halo and extra diffusion.
func _measure(car, fill: float, energy: float, side := -1.0) -> Vector2:
	env.ambient_light_energy = fill
	lamp.light_energy = energy
	camera.position = Vector3(side * 9.56, 2.55, 0)
	camera.look_at(Vector3(0, 2.55, 0))
	var full := await _frame()
	car._window_rim.next_pass = car._halo.next_pass
	var glass := await _frame()
	car._transmission.set_shader_parameter("saloon_lit", false)
	var base := await _frame()
	car._transmission.set_shader_parameter("saloon_lit", true)
	car._window_rim.next_pass = car._halo
	var delta := Vector2.ZERO
	for x in range(100, 540, 2):
		for y in range(104, 256, 2):
			var filtered := glass.get_pixel(x, y).get_luminance()
			delta.x += absf(full.get_pixel(x, y).get_luminance() - filtered)
			delta.y += absf(filtered - base.get_pixel(x, y).get_luminance())
	return delta * 255.0 / (220 * 76)

func _run() -> void:
	if RenderingServer.get_rendering_device() == null or RenderingServer.get_current_rendering_method() != "forward_plus":
		push_error("需要使用 Forward+ 图形设备运行车窗测光测试。")
		quit(1)
		return
	root.size = Vector2i(640, 360)
	root.use_taa = false
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	root.scaling_3d_scale = 1.0
	var world := WorldEnvironment.new()
	world.environment = env
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	root.add_child(world)
	camera.fov = 34
	root.add_child(camera)
	lamp.light_cull_mask = 1
	lamp.position = Vector3(-4.55, 3.65, 0)
	lamp.omni_range = 12.0
	lamp.omni_attenuation = 0.82
	root.add_child(lamp)
	for scene in [preload("res://plugins/vehicles/yz25k/coach.tscn"), preload("res://plugins/vehicles/yz25k/yz25g.tscn")]:
		var car = scene.instantiate()
		root.add_child(car)
		car.set_sun_height(-1.0)
		for i in 12: await RenderingServer.frame_post_draw
		var dark := await _measure(car, 0.003, 0.0)
		var mid := await _measure(car, 0.003, 0.75)
		var bright := await _measure(car, 0.003, 7.0)
		var back := await _measure(car, 0.003, 7.0, 1.0)
		var ambient := await _measure(car, 0.3, 0.0)
		print(car.name, " halo / pane: ", [dark, mid, bright, back, ambient])
		for i in 2:
			if not (dark[i] > mid[i] and mid[i] > 0.1 and bright[i] < 0.05 and back[i] > 0.1 and ambient[i] < 0.05 and car.cabin_lights[0].visible):
				push_error("车窗夜间效果未随车外照度变化或影响了客室照明。")
				quit(1)
				return
		car.free()
	print("PASS local and ambient light response on both sides of YZ25K and YZ25G")
	quit()
