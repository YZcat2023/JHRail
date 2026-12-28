extends SceneTree
## 真实 GPU 回归：godot_console.exe --rendering-driver d3d12 --resolution 640x360 --script res://tests/motion_blur.gd
## 不落图。视场 90°、物距 4.5 m 时，每帧平移 0.6 m 正好覆盖 24 个像素。

const MotionBlur := preload("res://src/core/motion_blur.gd")
var blur := MotionBlur.new()
var cam := Camera3D.new()
var car: MeshInstance3D
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _box(pos: Vector3, size: Vector2, color: Color) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mesh := BoxMesh.new()
	mesh.size = Vector3(size.x, size.y, 0.01)
	mesh.material = material
	var obj := MeshInstance3D.new()
	obj.mesh = mesh
	obj.position = pos
	root.add_child(obj)
	return obj

func _frame(shift: float, tracking := false, mode := 0, dt := 1.0 / 60.0) -> void:
	await process_frame
	car.position.x = shift
	cam.position.x = shift if tracking else 0.0
	blur.advance(cam, mode, dt)
	await RenderingServer.frame_post_draw

func _image() -> Image:
	return root.get_texture().get_image()

func _transition(img: Image, x: int, y: int, green := false) -> int:
	var count := 0
	for i in range(x - 15, x + 15):
		var c := img.get_pixel(i, y)
		var value := c.g if green else c.r
		# sRGB 编码后，24 像素曝光带最亮一格是 253/255。
		if value > 0.0 and value < 1.0:
			count += 1
	return count

func _check(name: String, actual: int, expected: int) -> void:
	print(name, ": ", actual, ", expected ", expected)
	if actual != expected:
		failures += 1
		push_error(name)

func _check_light(name: String, actual: float, expected: float, tolerance: float) -> void:
	print("%s: %.3f, expected %.3f ± %.3f" % [name, actual, expected, tolerance])
	if absf(actual - expected) > tolerance:
		failures += 1
		push_error(name)

func _run() -> void:
	if RenderingServer.get_rendering_device() == null:
		push_error("需要在 Forward+ 图形设备运行，不能用 --headless。")
		quit(1)
		return
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(640, 360)
	root.msaa_3d = Viewport.MSAA_DISABLED
	cam.fov = 90.0
	root.add_child(cam)
	cam.current = true
	cam.compositor = Compositor.new()
	cam.compositor.compositor_effects = [blur]
	_box(Vector3(0, 0, -12), Vector2(64, 40), Color.BLACK)
	_box(Vector3(0, 2, -9.005), Vector2(4, 1.4), Color.GREEN)
	car = _box(Vector3(0, 0, -4.505), Vector2(3, 1), Color.RED)
	# 宽两像素的近处立杆挡在车身前面，静止时不应被后方移动的红色拖染。
	_box(Vector3(0, 0, -2.255), Vector2(0.025, 1), Color.BLUE)
	for i in 4:
		await _frame(0.0)
	_check("static", _transition(_image(), 260, 180), 0)
	for hz in [240, 120, 60]:
		blur.shutter_hz = hz
		await _frame(-0.6)
		await _frame(0.0)
		var img := _image()
		_check("shutter 1/%d" % hz, _transition(img, 260, 180), roundi(1440.0 / hz))
		_check("stationary background", _transition(img, 280, 140, true), 0)
		_check("pole protected", roundi(img.get_pixel(320, 180).r * 255), 0)
	blur.shutter_hz = 120
	for fps in [30, 60, 120]:
		await _frame(-36.0 / fps)
		await _frame(0.0, false, 0, 1.0 / fps)
		_check("same speed at %d fps" % fps, _transition(_image(), 260, 180), 12)
	await _frame(0.0)
	_check("stop without trails", _transition(_image(), 260, 180), 0)
	await _frame(-0.6, true)
	await _frame(0.0, true)
	var tracked := _image()
	_check("tracked car", _transition(tracked, 260, 180), 0)
	_check("moving background", _transition(tracked, 280, 140, true), 6)
	await _frame(-0.6)
	await _frame(0.0, false, 1)
	_check("camera cut", _transition(_image(), 260, 180), 0)
	cam.h_offset = -20.0
	await _frame(-0.6)
	cam.h_offset = 0.0
	await _frame(0.0)
	_check("leave showcase", _transition(_image(), 260, 180), 0)
	await _frame(-0.6)
	await _frame(0.0, false, 0, 0.25)
	_check("hitch", _transition(_image(), 260, 180), 0)
	root.msaa_3d = Viewport.MSAA_4X
	for i in 3:
		await _frame(-0.6)
	await _frame(0.0)
	_check("MSAA 4x", _transition(_image(), 260, 180), 12)
	await _test_persistence()
	await _test_near_ground()
	print("motion blur failures: ", failures)
	quit(1 if failures else 0)

func _test_persistence() -> void:
	blur.persistence_ms = 12
	await _frame(-0.6)
	await _frame(0.0)
	_check("static pole with persistence", roundi(_image().get_pixel(320, 180).r * 255), 0)
	await _frame(-0.6, true)
	await _frame(0.0, true)
	_check("tracked car with persistence", _transition(_image(), 260, 180), 0)
	await _frame(0.0)
	_check("stop clears persistence", _transition(_image(), 260, 180), 0)

	# 同一深度的红色竖条向右匀速运动。左侧应逐渐淡去，右侧不得提前出现残像。
	root.msaa_3d = Viewport.MSAA_DISABLED
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var panel := QuadMesh.new()
	panel.size = Vector2(640, 360) / 45.0
	panel.material = mat
	car = MeshInstance3D.new()
	car.mesh = panel
	car.position.z = -4.0
	root.add_child(car)
	var stripe := Image.create(640, 360, false, Image.FORMAT_RGB8)
	stripe.fill(Color.BLACK)
	stripe.fill_rect(Rect2i(300, 0, 40, 360), Color.RED)
	mat.albedo_texture = ImageTexture.create_from_image(stripe)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	for fps in [30, 60, 120]:
		var dt := 1.0 / float(fps)
		for i in range(12, -1, -1):
			await _frame(-i * 16.0 * dt, false, 0, dt)
		var img := _image()
		var tail := img.get_pixel(288, 180).srgb_to_linear().r
		# 720 px/s × 12 ms = 8.64 px。离边界 11.5 px 的位置应保留约 26% 线性亮度。
		_check_light("decay at %d fps" % fps, tail, 0.26, 0.035)
		_check("no leading echo at %d fps" % fps, roundi(img.get_pixel(352, 180).r * 255), 0)
		var monotonic := true
		for x in range(270, 299):
			if img.get_pixel(x, 180).r > img.get_pixel(x + 1, 180).r:
				monotonic = false
		_check("continuous trail at %d fps" % fps, int(monotonic), 1)

	# 恒色板突然熄灭，单帧空间模糊无法通过此项；检验真的保留了上一帧。
	mat.albedo_texture = null
	for i in 5:
		await _frame(i * 0.2)
	mat.albedo_color = Color.BLACK
	await _frame(1.0)
	var first := _image().get_pixel(260, 180).srgb_to_linear().r
	await _frame(1.2)
	var second := _image().get_pixel(260, 180).srgb_to_linear().r
	_check_light("retained light", first, 0.249, 0.015)
	_check_light("decaying light", second, 0.062, 0.01)
	await _frame(1.4, false, 1)
	_check("cut clears temporal color", roundi(_image().get_pixel(260, 180).r * 255), 0)
	await _frame(1.6, false, 1)
	_check("no stale color after cut", roundi(_image().get_pixel(260, 180).r * 255), 0)
	blur.persistence_ms = 22
	mat.albedo_color = Color.WHITE
	await _frame(1.8, false, 1)
	_check_light("setting change resets history", _image().get_pixel(260, 180).r, 1.0, 0.001)
	mat.albedo_color = Color.BLACK
	await _frame(2.0, false, 1)
	_check_light("strong persistence", _image().get_pixel(260, 180).srgb_to_linear().r, 0.469, 0.015)
	blur.persistence_ms = 0
	await _frame(2.2, false, 1)
	_check("shutter only after switch", roundi(_image().get_pixel(260, 180).r * 255), 0)

func _test_near_ground() -> void:
	# 89.5 km/h、30 fps、离地 14 cm 横移。第 288 行开始，地表每帧位移超过一屏。
	# 对比同一块地面上下两段的细纹，不能刚越过一屏就整段恢复成静止的锐度。
	var plane := PlaneMesh.new()
	plane.size = Vector2(24, 24)
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """shader_type spatial;
	render_mode unshaded, world_vertex_coords;
	varying float x;
	void vertex() { x = VERTEX.x; }
	void fragment() { ALBEDO = vec3(0.5 + 0.48 * sin(x * 690.0)); }"""
	plane.material = mat
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	root.add_child(ground)
	cam.fov = 62.0
	cam.position.y = 0.14
	var step := 89.5 / 3.6 / 30.0
	for ms in [0, 12]:
		blur.persistence_ms = ms
		await _frame(-step, true, 2, 1.0 / 30.0)
		await _frame(0.0, true, 2, 1.0 / 30.0)
		var img := _image()
		for y in [282, 288, 320, 348]:
			_check_light("ground %d ms row %d" % [ms, y], _row_contrast(img, y), 0.0, 0.12)
	await _frame(0.0, true, 2, 1.0 / 30.0)
	_check_light("stationary ground detail", _row_contrast(_image(), 320), 0.84, 0.04)

	# 贴地向车尾看，上一帧的镜头平面穿过地面。用连续的亮度坡道测跨线跳变，
	# 而非只测锐度：反向的暂留一样会糊，却会把另一侧的颜色拖过来。
	mat.shader.code = """shader_type spatial;
	render_mode unshaded, world_vertex_coords;
	varying float z;
	void vertex() { z = VERTEX.z; }
	void fragment() { ALBEDO = vec3(clamp(-1.25 * z - 0.55, 0.0, 1.0)); }"""
	for height in [0.24, 0.32]:
		cam.position.y = height
		var crossing := roundi(180.0 + 180.0 * height / (tan(deg_to_rad(cam.fov * 0.5)) * step))
		for ms in [0, 12, 22]:
			blur.persistence_ms = ms
			for i in range(3, -1, -1):
				cam.position.z = -i * step
				await _frame(0.0, true, 3, 1.0 / 30.0)
			var img := _image()
			var jump := 0.0
			for y in range(crossing - 6, crossing + 6):
				jump = maxf(jump, absf(img.get_pixel(320, y).r - img.get_pixel(320, y + 1).r))
			_check_light("rear ground %d ms row %d" % [ms, crossing], jump, 0.0, 0.025)

func _row_contrast(img: Image, y: int) -> float:
	var lo := 1.0
	var hi := 0.0
	for x in range(80, 560):
		var r := img.get_pixel(x, y).r
		lo = minf(lo, r)
		hi = maxf(hi, r)
	return hi - lo
