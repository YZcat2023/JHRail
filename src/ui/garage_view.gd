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
## 库内可碰撞的车体包围盒（世界坐标）：自由行走时不许穿进车壳。
var _solids: Array[AABB] = []
const FREE_BODY_RADIUS := 0.55
## 车库内的自由视角（空白处连点 4 下）：可以到处看，但不出库房。
const FREE_MIN := Vector3(-21.2, 0.35, -41.0)
const FREE_MAX := Vector3(21.2, 7.3, 41.0)
const FREE_STEP := 1.6
var free_view := false
## 调试：五连击固定在白天/夜里后，不再被系统时间覆盖。
var _debug_hour := -1
var free_pos := Vector3.ZERO
var free_fov := 58.0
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
	_rebuild_solids()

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
	_rebuild_solids()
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
## 空白处连点 4 下：进出车库内的自由视角；自由视角只在库房里活动，控制方式与线路自由视角一致。
func _register_click(screen_pos: Vector2) -> void:
	var now := Time.get_ticks_msec()
	var burst := not _clicks.is_empty() and now - _clicks[_clicks.size() - 1] <= 800
	if not burst:
		_clicks.clear()
	_clicks.append(now)
	if _clicks.size() == 4:
		if free_view:
			free_view = false
		else:
			free_view = true
			# 自由视角从一人高起步：站进库里用眼睛看。
			free_pos = Vector3(camera.position.x, 1.8, camera.position.z).clamp(FREE_MIN, FREE_MAX)
			free_fov = clampf(camera.fov, 28.0, 75.0)
		_clicks.clear()
		_frame()
		return
	# 自由视角里单独一下点击 = 走到那块地面（与线路自由视角点地面一致）。
	if free_view and not burst:
		_free_click_move(screen_pos)

func _free_dir() -> Vector3:
	return Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))

## 把库内车体换算成世界包围盒：主展车在库房原点，旁边车位按 SPACING 偏移。
func _rebuild_solids() -> void:
	_solids.clear()
	if display_car != null and bounds.has_surface():
		_solids.append(bounds)
	for spec in _parked:
		var entry: Dictionary = _parked[spec]
		var car: Node3D = entry.car
		if not is_instance_valid(car):
			continue
		var box: AABB = entry.bounds
		_solids.append(AABB(box.position + car.global_position, box.size))

## 自由行走避开所有车体：按穿入最浅的一侧推到车壳外。
func _push_out_of_cars(p: Vector3) -> Vector3:
	var out := p
	for box in _solids:
		var pad := AABB(box.position - Vector3.ONE * FREE_BODY_RADIUS,
				box.size + Vector3.ONE * (FREE_BODY_RADIUS * 2.0))
		if not pad.has_point(out):
			continue
		var best := INF
		var axis := 0
		var low := true
		for a in 3:
			var lo := pad.position[a]
			var hi := lo + pad.size[a]
			if out[a] - lo < best:
				best = out[a] - lo
				axis = a
				low = true
			if hi - out[a] < best:
				best = hi - out[a]
				axis = a
				low = false
		var q := out
		q[axis] = pad.position[axis] - 0.02 if low else pad.position[axis] + pad.size[axis] + 0.02
		out = q
	return out

func _free_frame() -> void:
	free_pos = free_pos.clamp(FREE_MIN, FREE_MAX)
	free_pos = _push_out_of_cars(free_pos)
	free_pos = free_pos.clamp(FREE_MIN, FREE_MAX)
	camera.position = free_pos
	camera.look_at(free_pos + _free_dir(), Vector3.UP)
	camera.set_perspective(free_fov, camera.near, camera.far)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

## 与线路自由视角一致：射线打到库房地坪就把机位移过去，高度回到 1.8 m。
func _free_click_move(screen_pos: Vector2) -> void:
	if not free_view:
		return
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.001:
		return
	var t := (0.0 - origin.y) / dir.y
	if t <= 0.0:
		return
	var hit := origin + dir * t
	free_pos = Vector3(hit.x, 1.8, hit.z).clamp(FREE_MIN, FREE_MAX)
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
			if event.button_index == MOUSE_BUTTON_LEFT and not _moved:
				_register_click(event.position)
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
			# 与线路自由视角一致：滚轮改焦距，不是前后移动。
			free_fov = clampf(free_fov * pow(0.90, steps * event.factor), 28.0, 75.0)
		else:
			zoom = clampf(zoom * pow(1.13, steps * event.factor), 0.80, 2.8)
	elif event is InputEventMagnifyGesture:
		if free_view:
			free_fov = clampf(free_fov / maxf(event.factor, 0.01), 28.0, 75.0)
		else:
			zoom = clampf(zoom * event.factor, 0.80, 2.8)
	else:
		return
	_frame()
	accept_event()
