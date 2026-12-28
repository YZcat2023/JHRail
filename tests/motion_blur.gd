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
	print(name, ": ", actual, " px, expected ", expected)
	if actual != expected:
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
	print("motion blur failures: ", failures)
	quit(1 if failures else 0)
