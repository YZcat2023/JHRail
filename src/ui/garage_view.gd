extends TextureRect
## 自己的 World3D，与行车世界、HUD 摄像机、列车物理完全隔离。
const Hall := preload("res://src/ui/garage_hall.gd")
const Meshes := preload("res://src/train/vehicle_side_views.gd")
const START_YAW := -0.52
const START_PITCH := -0.012
const EMPTY_BOUNDS := AABB(Vector3(-1.7, 0, -10), Vector3(3.4, 4.8, 20))

var viewport := SubViewport.new()
var camera := Camera3D.new()
var hall := Hall.new()
var display_car: Node3D
var bounds := EMPTY_BOUNDS
var yaw := START_YAW
var pitch := START_PITCH
var zoom := 1.0
var _lengths := Vector3.ZERO
var _inset := Vector2.ZERO
var _parked := {}
## 车库内的自由视角（空白处连点 4 下）：可以到处看，但不出库房。
const FREE_MIN := Vector3(-21.2, 0.35, -41.0)
const FREE_MAX := Vector3(21.2, 7.3, 41.0)
const FREE_STEP := 1.6
var free_view := false
## 调试：五连击固定在白天/夜里后，不再被系统时间覆盖。
var _debug_hour := -1
var free_pos := Vector3.ZERO
var _clicks: Array[int] = []
var _moved := false

func setup(catalog: Array[VehicleSpec]) -> void:
	name = "GarageView"
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	mouse_force_pass_scroll_events = false
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.gui_disable_input = true
	add_child(viewport)
	texture = viewport.get_texture()
	viewport.add_child(hall)
	hall.build()
	viewport.add_child(camera)
	camera.current = true
	camera.near = 0.25
	camera.far = 115.0
	_park_neighbours(catalog)
	var clock := Timer.new()
	clock.wait_time = 10.0
	clock.timeout.connect(_sync_lighting)
	add_child(clock)
	clock.start()
	_sync_lighting()
	resized.connect(_resize)
	get_viewport().size_changed.connect(_resize)
	_resize()

func _sync_lighting() -> void:
	var local := Time.get_time_dict_from_system()
	if hall.set_hour(local.hour):
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _park_neighbours(catalog: Array[VehicleSpec]) -> void:
	# 每次入库只抽一次，左右各有 40% 空位；局部随机源不影响运行世界。
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var pool := catalog.duplicate()
	for side in [-1, 1]:
		var bay := Node3D.new()
		bay.name = "BayLeft" if side < 0 else "BayRight"
		bay.position.x = Hall.SPACING * side
		hall.add_child(bay)
		if pool.is_empty() or rng.randf() < 0.4:
			continue
		var spec: VehicleSpec = pool.pop_at(rng.randi_range(0, pool.size() - 1))
		var car := Node3D.new()
		var box := Meshes.build_meshes(spec, car, true)
		if not box.has_surface():
			car.free()
			continue
		car.name = spec.id.validate_node_name()
		bay.add_child(car)
		_parked[spec] = {"car": car, "bounds": box}
		_lengths[side + 1] = box.size.z * 0.5

func present(spec: VehicleSpec) -> bool:
	if display_car != null:
		hall.remove_child(display_car)
		display_car.queue_free()
		display_car = null
	bounds = EMPTY_BOUNDS
	if spec != null:
		var car: Node3D
		var box: AABB
		if _parked.has(spec):
			# 同款车只复制静态节点，共享网格和灯罩材质，不重复导入 GLB。
			car = _parked[spec].car.duplicate(0)
			box = _parked[spec].bounds
		else:
			car = Node3D.new()
			box = Meshes.build_meshes(spec, car, true)
		if box.has_surface():
			bounds = box
			display_car = car
			car.name = "Display_" + spec.id.validate_node_name()
			hall.add_child(car)
		else:
			car.free()
	_lengths.y = bounds.size.z * 0.5 if display_car != null else 0.0
	hall.floor_paint.set_shader_parameter("lengths", _lengths)
	_frame()
	return display_car != null

func _resize() -> void:
	# Canvas 缩放后的实际像素，而不是项目的逻辑分辨率。
	var pixels := get_window().size
	if pixels.x < 2 or pixels.y < 2:
		return
	viewport.size = Vector2i(pixels)
	_frame()

func set_inset(left: float, bottom: float) -> void:
	_inset = Vector2(left, bottom)
	_frame()

func reset_view() -> void:
	free_view = false
	_clicks.clear()
	yaw = START_YAW
	pitch = START_PITCH
	zoom = 1.0
	_frame()

## 空白处连点 4 下：在车库内切自由视角（再连点 4 下退出）；自由视角只在库房里活动。
func _register_click() -> void:
	var now := Time.get_ticks_msec()
	if _clicks.is_empty() or now - _clicks[_clicks.size() - 1] > 800:
		_clicks.clear()
	_clicks.append(now)
	if _clicks.size() < 4:
		return
	if _clicks.size() == 4:
		# 第 4 下：进出车库内的自由视角。
		if free_view:
			free_view = false
			set_process(false)
		else:
			free_view = true
			# 自由视角从一人高起步：站进库里用眼睛看，而不是从吊车高度俯看。
			free_pos = Vector3(camera.position.x, 1.8, camera.position.z).clamp(FREE_MIN, FREE_MAX)
			set_process(true)
		_frame()
		return
	# 第 5 下：调试用，切车库白天 / 夜里（不再跟随系统时间）。
	_clicks.clear()
	_toggle_day()

func _toggle_day() -> void:
	var hour := 2 if hall._hour >= 6 and hall._hour < 18 else 12
	_debug_hour = hour
	hall.set_hour(hour)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _free_dir() -> Vector3:
	return Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))

func _free_frame() -> void:
	free_pos = free_pos.clamp(FREE_MIN, FREE_MAX)
	camera.position = free_pos
	camera.look_at(free_pos + _free_dir(), Vector3.UP)
	camera.set_perspective(58.0, camera.near, camera.far)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

## 自由视角靠键盘走：WASD / 方向键平移，Shift 快走；鼠标滚轮前进一步。高度锁在人眼 1.8 m。
func _process(delta: float) -> void:
	if not free_view:
		return
	var move := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move.y += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move.y -= 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move.x += 1.0
	if move != Vector2.ZERO:
		move = move.normalized()
		var speed := 7.0 if Input.is_key_pressed(KEY_SHIFT) else 3.0
		var forward := Vector3(sin(yaw), 0.0, -cos(yaw))
		var right := Vector3(cos(yaw), 0.0, sin(yaw))
		free_pos += (forward * move.y + right * move.x) * speed * delta
		free_pos.y = 1.8
		_frame()

func _frame() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	if free_view:
		_free_frame()
		return
	var aim := bounds.get_center()
	var direction := Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	# 轨道之间与桥吊下方留净空。用焦距变倍，近看也不会穿车，侧视不会撞邻车。
	var dist := maxf(bounds.size.z * 0.92, 13.0)
	dist = minf(dist, 14.7 / maxf(absf(direction.x), 0.01))
	dist = minf(dist, (7.65 - aim.y) / maxf(direction.y, 0.01))
	dist = minf(dist, (aim.y - 0.32) / maxf(-direction.y, 0.01))
	camera.position = aim + direction * dist
	camera.look_at(aim, Vector3.UP)
	# 前向体积散射需要对称透视；用转动光轴而非离轴视锥给面板让位。
	# 迭代投影包围盒，兼顾长车斜视下前后端透视缩短的差异。
	var aspect := size.x / size.y
	var left := _inset.x / size.x
	var bottom := _inset.y / size.y
	var half_height := 0.0
	for step in 5:
		var inv := camera.transform.affine_inverse()
		var projected := Rect2()
		for i in 8:
			var point := inv * bounds.get_endpoint(i)
			var uv := Vector2(point.x, point.y) / maxf(-point.z, 0.1)
			projected = Rect2(uv, Vector2.ZERO) if i == 0 else projected.expand(uv)
		# 取景留白别留太多：宽屏下竖直项会把焦距推到 80° 以上，广角一大，车就显得又矮又偏。
		half_height = maxf(projected.size.x / (aspect * (1.0 - left) * 0.81),
				projected.size.y / ((1.0 - bottom) * 0.63)) * 0.5 / zoom
		if step < 4:
			var error := projected.get_center() - Vector2(left * aspect, bottom - 0.057) * half_height
			var max_x := maxf(absf(projected.position.x), absf(projected.end.x))
			camera.rotate_y(-error.x / (1.0 + max_x * max_x * 0.65))
			camera.rotate_object_local(Vector3.RIGHT, atan(error.y) * 0.84)
	# 宽屏下焦距别超过 66°：再宽就是鱼眼，车会看成斜躺的；方屏（1:1 视口）塞不下长车，按比例放宽。
	var max_fov := clampf(66.0 + (1.78 - aspect) * 120.0, 66.0, 146.0)
	camera.set_perspective(clampf(rad_to_deg(2.0 * atan(half_height)), 6.0, max_fov), camera.near, camera.far)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		if event.relative.length() > 3.0:
			_moved = true
		if free_view:
			yaw = wrapf(yaw + event.relative.x * 0.0065, -PI, PI)
			pitch = clampf(pitch - event.relative.y * 0.0065, -0.85, 0.85)
		else:
			yaw = wrapf(yaw + event.relative.x * TAU / size.x, -PI, PI)
			pitch = clampf(pitch + event.relative.y * 1.2 / size.y, -0.05, 0.37)
	elif event is InputEventMouseButton:
		if not event.pressed:
			# 松开时位移很小才算一次“敲击”，拖拽不计数。
			if event.button_index == MOUSE_BUTTON_LEFT and not _moved:
				_register_click()
			_moved = false
			accept_event()
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			_moved = false
			accept_event()
			return
		if event.button_index not in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			return
		var steps := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
		if free_view:
			var flat := Vector3(sin(yaw), 0.0, -cos(yaw))
			free_pos += flat * steps * event.factor * 2.5
			free_pos.y = 1.8
		else:
			zoom = clampf(zoom * pow(1.13, steps * event.factor), 0.80, 2.8)
	elif event is InputEventMagnifyGesture:
		if free_view:
			free_pos += _free_dir() * (event.factor - 1.0) * 3.0
		else:
			zoom = clampf(zoom * event.factor, 0.80, 2.8)
	else:
		return
	_frame()
	accept_event()
	accept_event()
