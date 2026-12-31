extends SceneTree
## 手机渲染器回归：godot_console.exe --rendering-method mobile --rendering-driver d3d12 --resolution 640x360 --script res://tests/mobile_persistence.gd
## 不落图。检查真实深度重投影：近处模糊大于远处、屏幕中央同样参与、停下衰减、静止/切镜头零后处理。

const Trail := preload("res://src/ui/screen_trail.gd")
const DT := 1.0 / 30.0
var trail: Node3D
var cam := Camera3D.new()
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _box(pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = pos
	root.add_child(node)
	return node

func _frame(move_x := 0.0) -> Image:
	cam.position.x += move_x
	trail.advance(cam, DT)
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

func _check(name: String, ok: bool, detail: String = "") -> void:
	print(name, ": ", "OK" if ok else "FAIL", (" " + detail) if detail != "" else "")
	if not ok:
		failures += 1
		push_error(name)

func _nonbinary(img: Image, y: int, x0: int, x1: int) -> int:
	var n := 0
	for x in range(x0, x1):
		var r := img.get_pixel(x, y).r
		if r > 0.005 and r < 0.995:
			n += 1
	return n

func _left_extent(img: Image, y: int, right: int, left: int) -> int:
	for x in range(left, right):
		if img.get_pixel(x, y).r > 0.005:
			return right - x
	return 0

func _prepare(x: float, ms: int) -> void:
	cam.position = Vector3(x, 0, 0)
	cam.rotation = Vector3.ZERO
	trail.set_trail(ms)
	await process_frame
	await RenderingServer.frame_post_draw

func _run() -> void:
	if RenderingServer.get_current_rendering_method() != "mobile":
		push_error("请用 --rendering-method mobile 运行")
		quit(1)
		return
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(640, 360)
	root.msaa_3d = Viewport.MSAA_DISABLED
	cam.fov = 70.0
	root.add_child(cam)
	cam.current = true
	_box(Vector3(0, 0, -200), Vector3(2000, 1200, 0.1), Color.BLACK)
	# 两杆初始视角宽度相同（约 7 px），但一近一远；相机横移 1 m 后近处模糊应明显更长。
	_box(Vector3(2, 0, -10), Vector3(0.5, 30, 0.1), Color.WHITE)       # 当前画面正中央，10 m
	_box(Vector3(-20, 0, -40), Vector3(2.0, 120, 0.1), Color.WHITE)     # 左侧，40 m
	trail = Trail.new()
	root.add_child(trail)
	await _prepare(3.0, 22)
	var img: Image = await _frame(0.0)
	_check("静止时整层隐藏", not trail.visible and not trail.is_visible_in_tree() and trail.get_child_count() == 1)
	_check("静止画面无模糊", _nonbinary(img, 180, 0, 640) == 0)

	img = await _frame(-1.0)
	var near_extent := _left_extent(img, 180, 326, 280)
	var far_extent := _left_extent(img, 180, 186, 150)
	_check("运动后深度后处理启用", trail.visible)
	_check("屏幕中央按真实位移模糊", _nonbinary(img, 180, 290, 316) > 3,
			"center_mid=%d" % _nonbinary(img, 180, 290, 316))
	_check("近处模糊明显长于远处", near_extent >= far_extent + 5,
			"near=%d far=%d" % [near_extent, far_extent])
	_check("远处仍有少量视差模糊", far_extent >= 1, "far=%d" % far_extent)
	_check("模糊只在当前景物后方展开", _nonbinary(img, 180, 336, 350) == 0)

	# 停镜头第一帧仍保留最后一段，下一帧缩短，数帧后整层关闭。
	img = await _frame(0.0)
	var stop_extent := _left_extent(img, 180, 326, 280)
	_check("停镜头第一帧仍有暂留", trail.visible and stop_extent >= 6, "extent=%d" % stop_extent)
	for i in 12:
		img = await _frame(0.0)
	var stop2_extent := _left_extent(img, 180, 326, 280)
	_check("停镜头后逐帧缩短", stop2_extent < stop_extent or not trail.visible,
			"first=%d later=%d visible=%s" % [stop_extent, stop2_extent, str(trail.visible)])
	for i in 45:
		img = await _frame(0.0)
	_check("短暂留后自动关闭", not trail.visible)
	_check("关层后恢复清晰", _nonbinary(img, 180, 280, 350) == 0)

	# 22 ms 档在同一运动后的虚拟机位偏移应大于 12 ms 档。
	await _prepare(3.0, 12)
	await _frame(0.0)
	await _frame(-1.0)
	await _frame(0.0)
	var hold12: float = trail._held_pose.origin.distance_to(cam.position)
	await _prepare(3.0, 22)
	await _frame(0.0)
	await _frame(-1.0)
	await _frame(0.0)
	var hold22: float = trail._held_pose.origin.distance_to(cam.position)
	_check("明显档暂留大于自然档", hold22 > hold12 * 1.05 and hold22 > 0.0,
			"12ms=%.4f 22ms=%.4f" % [hold12, hold22])

	# 切镜头不能把上一机位的世界点重新投影到新画面。
	await _prepare(3.0, 22)
	await _frame(-1.0)
	img = await _frame(30.0)
	_check("大位移切镜头立即清空", not trail.visible)
	_check("切镜头后无旧尾迹", _nonbinary(img, 180, 0, 640) == 0)

	await _prepare(3.0, 22)
	await _frame(-1.0)
	trail.set_trail(0)
	img = await _frame(0.0)
	_check("关闭档完全隐藏", not trail.visible and _nonbinary(img, 180, 0, 640) == 0)

	# 范围挂在列车模型包围盒上：只糊车体附近世界，按实际距离逐渐衰减。
	await _prepare(3.0, 22)
	var tf_bar := Transform3D(Basis.IDENTITY, Vector3(2, 0, -10))
	var lmin := Vector3(-0.25, -15.0, -0.5)
	var lmax := Vector3(0.25, 15.0, 0.5)
	trail.advance(cam, DT, tf_bar, lmin, lmax)
	await process_frame
	await RenderingServer.frame_post_draw
	cam.position.x -= 1.0
	trail.advance(cam, DT, tf_bar, lmin, lmax)
	await process_frame
	await RenderingServer.frame_post_draw
	img = root.get_texture().get_image()
	var near_soft := _nonbinary(img, 180, 305, 335)
	var far_soft := _nonbinary(img, 180, 150, 200)
	_check("模型包围盒内的车体附近画面被模糊", near_soft >= 8, "soft=%d" % near_soft)
	_check("远离模型的景物逐渐衰减到很弱", far_soft <= 3 and far_soft < near_soft / 2, "near=%d far=%d" % [near_soft, far_soft])

	# 自由视角相机不动、车体自己运动：车体产生拖影，静止背景清晰。
	await _prepare(3.0, 22)
	var tf_a := Transform3D(Basis.IDENTITY, Vector3(2, 0, -10))
	var fmin := Vector3(-5.0, -20.0, -5.0)
	var fmax := Vector3(5.0, 20.0, 5.0)
	trail.advance(cam, DT, tf_a, fmin, fmax)
	await process_frame
	await RenderingServer.frame_post_draw
	var tf_b := Transform3D(Basis.IDENTITY, Vector3(3, 0, -10))
	trail.advance(cam, DT, tf_b, fmin, fmax)
	await process_frame
	await RenderingServer.frame_post_draw
	img = root.get_texture().get_image()
	_check("自由视角静止相机下车体自身模糊", trail.visible and _nonbinary(img, 180, 230, 305) > 3,
			"mid=%d" % _nonbinary(img, 180, 230, 305))
	_check("自由视角静止背景保持清晰", _nonbinary(img, 180, 350, 620) == 0)
	# 竖直方向：相机上移时景物在屏幕上向下移动，残影必须朝消失点（上方旧位置）展开，不能上下颠倒。
	_box(Vector3(-5, 3, -10), Vector3(0.6, 0.6, 0.1), Color.WHITE)
	await _prepare(3.0, 22)
	await _frame(0.0)
	cam.position.y += 0.5
	trail.advance(cam, DT)
	await process_frame
	await RenderingServer.frame_post_draw
	img = root.get_texture().get_image()
	var up_soft := 0
	for yy in range(92, 108):
		for xx in range(100, 130):
			var rr := img.get_pixel(xx, yy).r
			if rr > 0.02 and rr < 0.9:
				up_soft += 1
	var down_soft := 0
	for yy in range(126, 142):
		for xx in range(100, 130):
			var rr2 := img.get_pixel(xx, yy).r
			if rr2 > 0.02:
				down_soft += 1
	_check("竖直运动残影朝消失点方向展开(向上)", up_soft >= 10, "up=%d" % up_soft)
	_check("竖直运动不在运动前方(下方)拖尾", down_soft == 0, "down=%d" % down_soft)
	# 环绕/追车锁定：旋转或移动相机时车体不参与视觉暂留，保持锐利。
	await _prepare(3.0, 22)
	trail.advance(cam, DT, tf_bar, lmin, lmax, true)
	await process_frame
	await RenderingServer.frame_post_draw
	cam.position.x -= 1.0
	trail.advance(cam, DT, tf_bar, lmin, lmax, true)
	await process_frame
	await RenderingServer.frame_post_draw
	img = root.get_texture().get_image()
	_check("环绕/追车时旋转相机不模糊车体", _nonbinary(img, 180, 280, 345) == 0,
			"soft=%d" % _nonbinary(img, 180, 280, 345))
	await _prepare(3.0, 22)
	await _frame()
	cam.rotate_y(0.04)
	await _frame()
	_check("原地转动视角不产生拖影", not trail.visible)
	cam.rotation = Vector3.ZERO
	# Two white bars at the same depth. Camera moves half as far as the train.
	var train_bar := _box(Vector3(4,0,-10), Vector3(1.2,2,0.1),Color.WHITE)
	_box(Vector3(0,0,-10), Vector3(1.2,2,0.1),Color.WHITE)
	for direction in [-1.0, 1.0]:
		var dx := float(direction) * 0.3
		await _prepare(2.0 - dx, 22)
		var half := Vector3(0.65, 1.1, 0.2)
		train_bar.position.x = 4.0 - 2.0 * dx
		trail.advance(cam, DT, train_bar.global_transform, -half, half)
		await process_frame
		await RenderingServer.frame_post_draw
		cam.position.x = 2.0
		train_bar.position.x = 4.0
		trail.advance(cam, DT, train_bar.global_transform, -half, half)
		await process_frame
		await RenderingServer.frame_post_draw
		img = root.get_texture().get_image()
		for cx in [268,372]:
			var skew := 0.0
			for y in range(165,195):
				skew += img.get_pixel(cx-12,y).r - img.get_pixel(cx+12,y).r
			var expected := dx if cx == 372 else -dx
			_check("同帧车体与景物反向 dx=%s x=%s" % [dx,cx], skew*expected > 0.1, "left-right=%f" % skew)
	# 追车横移：同一车顶上方的接触线、吊弦和承力索固定在世界，车壳则跟随相机。
	# 在原场景右侧隔离测试，避免其它白杆干扰。用真实线高及接触线直径。
	var wire_y := preload("res://src/core/catenary.gd").HEIGHT
	var wire_r := preload("res://src/core/catenary.gd").CONTACT_RADIUS
	var roof := _box(Vector3(19.8,5.5,-6),Vector3(0.5,0.22,0.1),Color.WHITE)
	_box(Vector3(20,wire_y+wire_r,-6),Vector3(wire_r*2,0.35,wire_r*2),Color.WHITE)
	_box(Vector3(20,wire_y+1.0,-6),Vector3(0.04,0.4,0.04),Color.WHITE)
	var train_min := Vector3(-2.1,0.35,-10.0)
	var train_max := Vector3(2.1,Trail.CONTACT_CLEARANCE,10.0)
	cam.position = Vector3(19.8,6,0)
	trail.set_trail(12)
	trail.advance(cam,DT,Transform3D(Basis.IDENTITY,Vector3(19.8,0,-6)),train_min,train_max,true)
	await process_frame
	await RenderingServer.frame_post_draw
	cam.position.x = 20.0
	roof.position.x = 20.0
	trail.advance(cam,DT,Transform3D(Basis.IDENTITY,Vector3(20,0,-6)),train_min,train_max,true)
	await process_frame
	await RenderingServer.frame_post_draw
	img = root.get_texture().get_image()
	for y in [180,137,201]:
		var soft := _nonbinary(img,y,300,340)
		_check("接触网参与模糊、车顶保持清晰 y=%s" % y, soft==0 if y==201 else soft>0, "soft=%d" % soft)
	# A stationary train must never trigger the trail on a slow orbit.
	var center := Vector3(0,0,-20)
	for step in [0.02,0.035,0.05,0.35]:
		trail.set_trail(12)
		var false_starts := 0
		for i in 41:
			cam.position = center + Vector3(0,3,20).rotated(Vector3.UP, deg_to_rad(i*step))
			cam.look_at(center)
			trail.advance(cam,DT,Transform3D(Basis.IDENTITY,center),train_min,train_max,true)
			false_starts += int(trail.visible)
		_check("静止环绕 %s°" % step, false_starts == 0, "误触发=%d" % false_starts)
	# The screen snapshot predates transparent geometry. A late full-screen
	# trail erases this coat even on pixels with little or no motion.
	await _prepare(0.0,12)
	var coat := _box(Vector3(0,0,-4),Vector3(8,5,0.1),Color.GREEN)
	var mat := coat.mesh.surface_get_material(0) as StandardMaterial3D
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0,1,0,0.95)
	await _frame()
	img = await _frame(0.1)
	_check("暂留不抹除透明覆盖层", trail.visible and img.get_pixel(320,180).g > 0.85)
	print("mobile persistence failures: ", failures)
	quit(1 if failures else 0)


