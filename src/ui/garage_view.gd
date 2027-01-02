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
var _bays: Array[Node3D] = []

signal mode_changed
signal clock_changed(text: String)
signal crane_clicked(index: int)
signal parked_selected(spec: VehicleSpec)

const FAST_SPEED := 1200.0
const DAY_SECONDS := 86400.0
var _seconds := 0.0
var fast_time := false
var input_blocked := false
var _last_minute := -1
var _last_draw_second := -1
var _rendered_pose := Transform3D.IDENTITY
var _rendered_fov := 0.0
var _pressed := false
var _press_pos := Vector2.ZERO
var _moved := false
var _blank_press := false
var _click_count := 0
var _last_click := 0
## 自由视角里双击展车才回环绕跟随，单击不再跳动（和驾驶画面的规则一致）。
var _free_tap_index := -1
var _free_tap_ms := 0
var _free_tap_pos := Vector2.ZERO
var _orbit_box := EMPTY_BOUNDS
var _cars: Array[VehicleSpec] = []
var rig := GarageRig.new()
var free_view: bool:
	get: return rig.mode == CameraRig.Mode.FREE

## 只替换场地约束。姿态、焦距、升降、射线落地和带缓动的飞行全部由线路相机执行。
class GarageRig extends CameraRig:
	func _init() -> void:
		free_height_limit = MAX_POS.y

	const MIN_POS := Vector3(-21.2, FREE_MIN_AGL, -40.65)
	const MAX_POS := Vector3(21.2, 7.65, 40.65)
	var solids: Array[AABB] = []

	func _push_out_of_train(p: Vector3) -> Vector3:
		p = p.clamp(MIN_POS, MAX_POS)
		for box in solids:
			# 地坪以下不可通行，不把贴地机位推出车底再夹回车内。
			p = push_out_of_body(p, box.expand(box.position + Vector3.DOWN * 5.0))
		return p.clamp(MIN_POS, MAX_POS)

	func _clamp_free_height() -> void:
		free_agl = free_pos.y

	func pick_car(pixel: Vector2, strict: bool) -> int:
		var origin := cam.project_ray_origin(pixel)
		var direction := cam.project_ray_normal(pixel)
		var nearest := INF
		var index := -1
		for i in solids.size():
			var box := strict_pick_box(solids[i]) if strict else solids[i].grow(0.12)
			var t := ray_aabb(origin, direction, box)
			if t >= 0.0 and t < nearest:
				nearest = t
				index = i
		return index

func setup(catalog: Array[VehicleSpec]) -> void:
	_visit.clear()
	_serial_rng.randomize()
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
	viewport.add_child(rig)
	rig.cam = camera
	_sync_lighting()
	resized.connect(_resize)
	get_viewport().size_changed.connect(_resize)
	_resize()

func apply_mobile_quality(driving: Viewport, shadows: bool, glow: bool) -> void:
	viewport.scaling_3d_scale = driving.scaling_3d_scale
	viewport.scaling_3d_mode = driving.scaling_3d_mode
	viewport.msaa_3d = driving.msaa_3d
	viewport.screen_space_aa = driving.screen_space_aa
	viewport.texture_mipmap_bias = driving.texture_mipmap_bias
	viewport.mesh_lod_threshold = driving.mesh_lod_threshold
	viewport.positional_shadow_atlas_size = driving.positional_shadow_atlas_size
	hall.apply_mobile_quality(shadows, glow)
	_redraw()

func _sync_lighting() -> void:
	var local := Time.get_time_dict_from_system()
	_last_draw_second = -1
	_seconds = local.hour * 3600.0 + local.minute * 60.0 + local.second
	_refresh_clock()

func toggle_time() -> void:
	fast_time = not fast_time
	_last_minute = -1
	_refresh_clock()

var _cabin_night := false
var _active_rotors: Array[Node] = []
var _cabin_clock_ready := false

func _sync_cabins(force_update := false) -> void:
	# Garage daylight ramps from 05–07 and 17–19. The midpoint is the horizon.
	var hour := _seconds / 3600.0
	var dark := hour<6.0 or hour>=18.0
	if not force_update and _cabin_clock_ready and dark==_cabin_night: return
	if force_update:
		_active_rotors.clear()
		if OS.has_feature("mobile") or RenderingServer.get_current_rendering_method() in ["mobile","gl_compatibility"]:
			if display_car: display_car.propagate_call("align_mobile_preview_lights")
			for entry in _parked.values():
				entry.car.propagate_call("align_mobile_preview_lights")
		if display_car: _active_rotors.append_array(display_car.find_children("ACRotors","",true,false))
		for entry in _parked.values():
			_active_rotors.append_array(entry.car.find_children("ACRotors","",true,false))
	_cabin_night = dark
	_cabin_clock_ready = true
	var height := -1.0 if dark else 1.0
	if display_car: display_car.propagate_call("set_sun_height",[height])
	for entry in _parked.values():
		entry.car.propagate_call("set_sun_height",[height])
	_redraw()

func _refresh_clock() -> void:
	_sync_cabins()
	var minute := int(_seconds / 60.0)
	if minute != _last_minute:
		_last_minute = minute
		clock_changed.emit("%02d:%02d  ·  %s" % [minute / 60, minute % 60, "1200×" if fast_time else "1×"])
	# 平时按秒更新；快进时逐帧插值，夜里光照恒定则不重绘。
	if fast_time or int(_seconds) != _last_draw_second:
		_last_draw_second = int(_seconds)
		if hall.set_hour(_seconds / 3600.0):
			_redraw()

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_seconds = fposmod(_seconds + delta * (FAST_SPEED if fast_time else 1.0), DAY_SECONDS)
	_refresh_clock()
	for fans in _active_rotors:
		if is_instance_valid(fans) and fans.running and fans.is_visible_in_tree():
			_redraw()
			break
	if free_view:
		if not input_blocked and not (get_viewport().gui_get_focus_owner() is LineEdit):
			rig.free_height_input(delta)
		rig.update(delta)
		_redraw_if_moved()

# ZeroFG samples the window before Canvas. Keep the isolated world and its
# picking coordinates, but render it directly into the same target as driving.
var _main_target: Viewport

func present_on_main(target: Viewport) -> void:
	_main_target = target
	texture = null
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	RenderingServer.viewport_set_scenario(target.get_viewport_rid(), viewport.find_world_3d().scenario)
	RenderingServer.viewport_attach_camera(target.get_viewport_rid(), camera.get_camera_rid())
	tree_exiting.connect(_restore_main, CONNECT_ONE_SHOT)

func _restore_main() -> void:
	if is_instance_valid(_main_target):
		var rid := _main_target.get_viewport_rid()
		var current := _main_target.get_camera_3d()
		RenderingServer.viewport_set_scenario(rid, _main_target.find_world_3d().scenario)
		RenderingServer.viewport_attach_camera(rid, current.get_camera_rid() if current else RID())
	_main_target = null

func _redraw() -> void:
	if _main_target != null: return
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_pressed = false
		_click_count = 0

func _redraw_if_moved() -> void:
	if camera.transform != _rendered_pose or camera.fov != _rendered_fov:
		_rendered_fov = camera.fov
		_rendered_pose = camera.transform
		_redraw()

# Per-visit previews only. Do not write a random garage identity into route/catalog data.
var _visit := {}
var board_store := preload("res://src/train/body_info.gd").LAST_BOARD
var _serial_rng := RandomNumberGenerator.new()

func _preview_spec(spec: VehicleSpec, parked := false) -> VehicleSpec:
	var info := preload("res://src/train/body_info.gd")
	if not info.rules(spec).get("board",false): return spec
	var key := spec.id + ("_parked" if parked else "_display")
	if not _visit.has(key):
		var copy := VehicleRegistry.build(spec.id)
		var identity := info.garage_identity(copy,_serial_rng,board_store)
		if not identity.is_empty(): info.bind_spec(copy,identity)
		_visit[key] = copy
	return _visit[key]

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
		_bays.append(bay)
		if pool.is_empty() or rng.randf() < 0.4:
			continue
		var spec: VehicleSpec = pool.pop_at(rng.randi_range(0, pool.size() - 1))
		var car := Node3D.new()
		var box := Meshes.build_meshes(_preview_spec(spec,true), car, true)
		if not box.has_surface():
			car.free()
			continue
		car.name = spec.id.validate_node_name()
		bay.add_child(car)
		_parked[spec] = {"car": car, "bounds": box}
		_lengths[side + 1] = box.size.z * 0.5

## 开发者热刷新：重扫插件后重建展车与两侧工位。镜头角度、缩放和自由视角保持不动，
## 只清掉旧车辆节点，避免旧网格与旧贴图继续留在场景里。
func refresh_catalog(catalog: Array[VehicleSpec]) -> void:
	if display_car != null:
		hall.remove_child(display_car)
		display_car.queue_free()
		display_car = null
	for bay in _bays:
		if is_instance_valid(bay):
			hall.remove_child(bay)
			bay.queue_free()
	_bays.clear()
	_parked.clear()
	_visit.clear()
	_lengths = Vector3.ZERO
	_serial_rng.randomize()
	bounds = EMPTY_BOUNDS
	_orbit_box = EMPTY_BOUNDS
	rig.solids.clear()
	_cars.clear()
	_park_neighbours(catalog)
	hall.floor_paint.set_shader_parameter("lengths", _lengths)
	_redraw()

func present(spec: VehicleSpec) -> bool:
	if display_car != null:
		hall.remove_child(display_car)
		display_car.queue_free()
		display_car = null
	bounds = EMPTY_BOUNDS
	if spec != null:
		var car: Node3D
		var box: AABB
		if _parked.has(spec) and spec.id != "yz22" and not spec.raw.get("scene_trailer",false) and not spec.raw.get("integrated_interior",false):
			# 同款车只复制静态节点，共享网格和灯罩材质，不重复导入 GLB。
			car = _parked[spec].car.duplicate(0)
			box = _parked[spec].bounds
		else:
			car = Node3D.new()
			box = Meshes.build_meshes(_preview_spec(spec), car, true)
		if box.has_surface():
			bounds = box
			display_car = car
			car.name = "Display_" + spec.id.validate_node_name()
			hall.add_child(car)
		else:
			car.free()
	_lengths.y = bounds.size.z * 0.5 if display_car != null else 0.0
	hall.floor_paint.set_shader_parameter("lengths", _lengths)
	_orbit_box = bounds
	rig.solids.clear()
	_cars.clear()
	if display_car != null:
		rig.solids.append(bounds)
		_cars.append(spec)
	for parked_spec in _parked:
		var entry: Dictionary = _parked[parked_spec]
		rig.solids.append(entry.car.global_transform * entry.bounds)
		_cars.append(parked_spec)
	_sync_cabins(true)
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
	_orbit_box = bounds
	yaw = START_YAW
	pitch = START_PITCH
	zoom = 1.0
	exit_free()

func exit_free() -> void:
	_click_count = 0
	_pressed = false
	_free_tap_index = -1
	rig.exit_free()
	_frame()
	mode_changed.emit()

func _focus_car(index: int) -> void:
	# 点中邻位时以该处实车为中心，而不是跳到中间轨道的复制品。
	var box := rig.solids[index]
	parked_selected.emit(_cars[index])
	_orbit_box = box
	yaw = START_YAW if box.get_center().x > -Hall.SPACING * 0.5 else -START_YAW
	pitch = START_PITCH
	zoom = 1.0
	exit_free()

func _register_click(pixel: Vector2) -> void:
	var crane := hall.pick_crane(camera, pixel, rig.solids)
	if crane >= 0:
		_click_count = 0
		crane_clicked.emit(crane)
		return
	if free_view:
		var hit := rig.pick_car(pixel, true)
		if hit < 0:
			_free_tap_index = -1
			rig.free_click_move(pixel)
			return
		var now := Time.get_ticks_msec()
		var dbl := (
				_free_tap_index == hit
				and now - _free_tap_ms <= CameraRig.FREE_FOLLOW_DOUBLE_MS
				and _free_tap_pos.distance_to(pixel) <= CameraRig.FREE_FOLLOW_DOUBLE_PX)
		if dbl:
			_free_tap_index = -1
			_focus_car(hit)
			return
		_free_tap_index = hit
		_free_tap_ms = now
		_free_tap_pos = pixel
		return
	if not _blank_press or rig.pick_car(pixel, false) >= 0:
		_click_count = 0
		return
	var now := Time.get_ticks_msec()
	if now - _last_click > CameraRig.BLANK_CLICK_INTERVAL_MS:
		_click_count = 0
	_last_click = now
	_click_count += 1
	if _click_count >= CameraRig.BLANK_CLICKS_FOR_FREE:
		_click_count = 0
		rig.set_mode(CameraRig.Mode.FREE)
		_redraw()
		mode_changed.emit()

func _frame() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	if free_view:
		rig.update(0.0)
		_redraw()
		return
	var aim := _orbit_box.get_center()
	# 邻位外侧紧靠库墙，只允许从有足够净空的一侧环绕。
	if absf(aim.x) > Hall.SPACING * 0.5:
		yaw = clampf(yaw, -PI, 0.0) if aim.x > 0.0 else clampf(yaw, 0.0, PI)
	var direction := Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	# 轨道之间与桥吊下方留净空。用焦距变倍，近看也不会穿车，侧视不会撞邻车。
	var dist := maxf(_orbit_box.size.z * 0.92, 13.0)
	dist = minf(dist, 14.7 / maxf(absf(direction.x), 0.01))
	# 高俯角下只限制高度；沿视线缩短距离会把镜头推进车头，切入自由视角时还会被车体推出。
	camera.position = aim + direction * dist
	camera.position.y = clampf(camera.position.y, CameraRig.FREE_MIN_AGL, GarageRig.MAX_POS.y)
	camera.look_at(aim, Vector3.UP)
	# 前向体积散射需要对称透视；用转动光轴而非离轴视锥给面板让位。
	# 迭代投影包围盒，兼顾长车斜视下前后端透视缩短的差异。
	var aspect := size.x / size.y
	var left := _inset.x / size.x
	var bottom := _inset.y / size.y
	var half_height := 0.0
	var fit_height := 0.0
	for step in 5:
		var inv := camera.transform.affine_inverse()
		var projected := Rect2()
		for i in 8:
			var point := inv * _orbit_box.get_endpoint(i)
			var uv := Vector2(point.x, point.y) / maxf(-point.z, 0.1)
			projected = Rect2(uv, Vector2.ZERO) if i == 0 else projected.expand(uv)
		# 取景留白别留太多：宽屏下竖直项会把焦距推到 80° 以上，广角一大，车就显得又矮又偏。
		half_height = maxf(projected.size.x / (aspect * (1.0 - left) * 0.81),
				projected.size.y / ((1.0 - bottom) * 0.63)) * 0.5 / zoom
		if step == 4:
			# 侧视受相邻工位限距时，66° 有时会切掉车头。计算刚好容纳整车的最小视锥。
			var min_x := maxf(1.0 - 2.0 * (left + 0.012), 0.1)
			var min_y := maxf(1.0 - 2.0 * bottom - 0.15, 0.1)
			fit_height = maxf(maxf(-projected.position.x / min_x, projected.end.x / 0.976) / aspect,
					maxf(-projected.position.y / min_y, projected.end.y / 0.976))
		else:
			var error := projected.get_center() - Vector2(left * aspect, bottom - 0.057) * half_height
			var max_x := maxf(absf(projected.position.x), absf(projected.end.x))
			camera.rotate_y(-error.x / (1.0 + max_x * max_x * 0.65))
			camera.rotate_object_local(Vector3.RIGHT, atan(error.y) * 0.84)
	# 保留原来的宽屏焦距；只有车体会被裁掉才放宽，滚轮拉近时按相同比例缩放。
	var normal_fov := clampf(66.0 + (1.78 - aspect) * 120.0, 66.0, 146.0)
	var height := maxf(minf(half_height, tan(deg_to_rad(normal_fov * 0.5))), fit_height / zoom)
	camera.set_perspective(clampf(rad_to_deg(2.0 * atan(height)), 6.0, 146.0), camera.near, camera.far)
	_redraw()


## TextureRect 用逻辑坐标，SubViewport 射线用实际像素（含 DPI 缩放）。
func _pixel(pos: Vector2) -> Vector2:
	return pos * Vector2(viewport.size) / size

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if not _pressed:
			var pixel := _pixel(event.position)
			var hit := hall.pick_crane(camera, pixel, rig.solids) >= 0 or (free_view and rig.pick_car(pixel, true) >= 0)
			mouse_default_cursor_shape = CURSOR_POINTING_HAND if hit else CURSOR_DRAG
			return
		var threshold := CameraRig.FREE_DRAG_THRESHOLD if free_view else CameraRig.HOLD_MOVE_CANCEL_PX
		_moved = _moved or event.position.distance_to(_press_pos) > threshold
		if not _moved:
			return
		_free_tap_index = -1
		if free_view:
			rig.free_drag(event.relative)
		else:
			yaw += event.relative.x * TAU / size.x
			if absf(_orbit_box.get_center().x) < Hall.SPACING * 0.5:
				yaw = wrapf(yaw, -PI, PI)
			pitch = clampf(pitch + event.relative.y * 1.2 / size.y, -0.05, 0.37)
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			var pixel := _pixel(event.position)
			if event.pressed:
				var focus := get_viewport().gui_get_focus_owner()
				if focus != null:
					focus.release_focus()
				_pressed = true
				_press_pos = event.position
				_moved = false
				var hit := rig.pick_car(pixel, free_view)
				_blank_press = hit < 0
				if hit >= 0:
					_click_count = 0
			else:
				if _pressed and not _moved and not event.canceled:
					_register_click(pixel)
				_pressed = false
			accept_event()
			return
		if not event.pressed or event.button_index not in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			return
		var steps := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
		if free_view:
			rig.free_zoom(steps * event.factor)
		else:
			zoom = clampf(zoom * pow(1.13, steps * event.factor), 0.80, 2.8)
	elif event is InputEventMagnifyGesture:
		if free_view:
			rig.free_zoom(log(maxf(event.factor, 0.01)) / 0.2556)
		else:
			zoom = clampf(zoom * event.factor, 0.80, 2.8)
	else:
		return
	_frame()
	accept_event()
