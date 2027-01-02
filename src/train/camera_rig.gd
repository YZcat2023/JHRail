class_name CameraRig
extends Node3D
## 相机控制：默认绕车自由旋转（环绕）；另含车内、自由视角与旧追尾/司机室/线路旁，按 C 依次切换。
## - 环绕视角（默认）：点击任意一节车即以其为轴心，左键拖动自由旋转、滚轮缩放；在车上长按 1.2 秒，或不断拉近到相机贴近/切入车体时，自动进入该车车内。
## - 自由视角：在空白处连续点击 4 下进入；相机脱离列车停在原地，左键拖动环顾、滚轮缩放视野，点空白地面滑行移动，双击任意车体（同一节、间隔 420ms 内）才重新追随该车回到环绕视角。
## - 车内视角：极简程序化内饰（见 VehicleInterior），拖动环顾、滚轮缩放视野，Esc 返回环绕视角（右键没有绑定返回）。
## - 环绕只在手动取景、换车或切机位时防穿地；松手后保持相对车体的取景，允许切入地形。
##   隧道洞身里的地表其实是洞顶，下方是空腔，这种位置不做抬升（由主场景注入 ground_open 判定）。

enum Mode { CHASE, CAB, LINESIDE, ORBIT, INTERIOR, FREE, COACH_CAB }
const MODE_NAMES := ["追尾视角", "司机室视角", "线路旁视角", "环绕视角", "车内视角", "自由视角"]
## 22B 驾驶位不在循环目录里（敲车进入），但日志与统计也要有名字。
const COACH_CAB_NAME := "22B 驾驶位"

static func mode_title(m: int) -> String:
	return MODE_NAMES[m] if m >= 0 and m < MODE_NAMES.size() else COACH_CAB_NAME
const MOTOR_HALF_LEN := TrainNode.TARGET_LOCO_LENGTH * 0.5
const CAB_EYE_HEIGHT := 3.45
const BASE_FOV := 62.0
const HOLD_SECONDS := 1.2
const HOLD_MOVE_CANCEL_PX := 8.0
const ORBIT_PITCH_MIN := -0.25
const ORBIT_PITCH_MAX := 1.38
const ORBIT_DIST_MIN := 0.3
const ORBIT_DIST_MAX := 180.0
const ORBIT_DEFAULT_YAW := 0.72
const ORBIT_DEFAULT_PITCH := 0.30
const ORBIT_FROM_CAMERA_MAX_DIST := 90.0
const INTERIOR_FOV_MIN := 28.0
const INTERIOR_FOV_MAX := 75.0
const INTERIOR_LOOK_YAW_LIMIT := 2.6
const INTERIOR_LOOK_PITCH_LIMIT := 1.15
const BLANK_CLICKS_FOR_FREE := 4
const BLANK_CLICK_INTERVAL_MS := 800
## 自由视角跟随改为双击：同一节车体、两次点击间隔与落点位移都在阈值内才算双击。
const FREE_FOLLOW_DOUBLE_MS := 420
const FREE_FOLLOW_DOUBLE_PX := 36.0
const FREE_DRAG_THRESHOLD := 2.0
const FREE_LOOK_PITCH_LIMIT := 1.45
const FREE_FOV_MIN := 28.0
const FREE_FOV_MAX := 75.0
const COUPLER_HOVER_HEIGHT := Consist.COUPLER_Y
const COUPLER_HOVER_HALF := Vector3(1.15, 0.85, 0.95)
const COUPLER_HOVER_MIN_PX := 18.0
const COUPLER_HOVER_MAX_PX := 110.0
const GROUND_CLEARANCE := 0.35     # 只管不穿地：贴到地面上（像趴在地上）也允许，只留一点避免近裁剪面切到地表
## 非环绕机位的地形跟随速度（米/秒），平滑过渡期间允许短暂低于地表。
const GROUND_FOLLOW_MPS := 10.0
const FREE_MIN_AGL := 0.35         # 自由视角同样不设最低高度，只保证机位不落到地表以下
## 22B 车厢驾驶位：直接用车体自己的结构当司机室——机位在端墙内侧，眼高按客车地板算。
const COACH_EYE_HEIGHT := 1.62
const COACH_FRONT_INSET := 1.05
const COACH_FOV_MIN := 32.0
const COACH_FOV_MAX := 72.0
const COACH_LOOK_YAW_LIMIT := 2.2
const COACH_LOOK_PITCH_LIMIT := 1.0

var mode: int = Mode.ORBIT
## 线路编辑器里禁止跟随：置 false 后 focus_from_free 一律拒绝，双击也回不到环绕。
var follow_allowed := true
## 有限场地（线路编辑器）自由视角的实体约束：世界坐标 AABB，机位照车库那套推出车体。
var free_solids: Array[AABB] = []
var cam: Camera3D
var train_node: TrainNode
var track: TrackPath
var _pos := Vector3.ZERO
# 贴地夹紧的平滑高度、上一帧 dt，以及“用户正在操作镜头”的剩余秒数（>0 时不做平滑，直接贴合）。
var _ground_y := INF
var _ground_dt := 0.0
var _user_touch := 0.0
var _look := Vector3.ZERO
var _lineside_s := 0.0

# 环绕视角状态（作用在选中车体上）
var orbit_target := 0
var orbit_yaw := ORBIT_DEFAULT_YAW
var orbit_pitch := ORBIT_DEFAULT_PITCH
var orbit_dist := 30.0
# 只记录取景时地面对相机的抬升量，不锁世界高度。NAN 表示下一次摆位需重新取景。
var _orbit_lift := NAN
var _body_lock := OS.has_feature("android")
var _local_clearance := Vector3.ZERO
# 自由视角状态（相机脱离列车，固定在进入时的世界位置）
var free_pos := Vector3.ZERO
var free_yaw := 0.0
var free_pitch := 0.0
var free_fov := BASE_FOV
var free_height_limit := 100.0
var free_agl := 1.8
var _free_agl_target := 1.8
var _free_fov_target := BASE_FOV
var _lift_steps := 0.0
var _height_trim := 0.0
const FREE_LIFT_STEPS := 16.0

func _reset_free_height() -> void:
	_lift_steps = 0.0
	_height_trim = 0.0
	free_fov = BASE_FOV
	free_agl = 1.8

func _free_base_height() -> float:
	var t := _lift_steps / FREE_LIFT_STEPS
	return lerpf(1.8, free_height_limit, t * t)

# 自由视角点击地面后的平滑飞行 + 移动抖动
var free_glide_active := false
var free_glide_from := Vector3.ZERO
var free_glide_to := Vector3.ZERO
var free_glide_t := 0.0
var free_glide_dur := 0.0
var free_shake_clock := 0.0
## 地面高度采样回调：(x, z) -> y；由主场景注入地形高度，自由视角贴地移动与相机防穿地共用。
var ground_height := Callable()
## 地表其实是洞顶（隧道洞身）时返回 true：下方是空腔，相机不做贴地抬升；由主场景注入。
var ground_open := Callable()
# 车内视角状态
var interior_target := 0
var interior_yaw := 0.0
var interior_pitch := -0.03
var interior_fov := BASE_FOV
# 22B 车厢驾驶位状态
var coach_target := 1
var coach_yaw := 0.0
var coach_pitch := -0.02
var coach_fov := BASE_FOV
# 长按进入车内
var hold_active := false
var hold_progress := 0.0
var hold_target := -1
# 鼠标悬停到的车辆（主控更新，-1 表示无）
var hover_target := -1
# 鼠标悬停到的相邻车钩间隙（连接口序号，-1 表示无）
var hover_coupler_gap := -1

func setup(p_train: TrainNode, p_track: TrackPath) -> void:
	train_node = p_train
	track = p_track
	cam = Camera3D.new()
	cam.name = "MainCamera"
	cam.fov = BASE_FOV
	cam.near = 0.1
	cam.far = 400.0
	add_child(cam)
	cam.current = true
	_snap()

func set_mode(m: int) -> void:
	var prev := mode
	mode = posmod(m, MODE_NAMES.size())
	cancel_hold()
	hover_target = -1
	hover_coupler_gap = -1
	if mode == Mode.FREE and prev != Mode.FREE:
		_enter_free_state()
		return
	if mode == Mode.ORBIT and prev != Mode.ORBIT:
		if prev == Mode.INTERIOR:
			# 从车内退出：沿用该车，给一个舒服的默认环绕机位
			orbit_target = interior_target
			_default_orbit_view(orbit_target)
		else:
			_orbit_from_camera()
	elif mode == Mode.INTERIOR and prev != Mode.INTERIOR:
		interior_target = clampi(interior_target, 0, maxi(_vehicle_count() - 1, 0))
		_reset_interior_view()
	_apply_interior_visibility()
	if cam != null:
		cam.fov = BASE_FOV
	_snap()

func cycle_mode() -> String:
	set_mode(mode + 1)
	return MODE_NAMES[mode]

# ---------------- 自由视角 ----------------

func _enter_free_state() -> void:
	free_pos = cam.global_position if cam != null else Vector3.ZERO
	var fwd := -cam.global_transform.basis.z if cam != null else Vector3.FORWARD
	free_yaw = atan2(-fwd.x, -fwd.z)
	free_pitch = clampf(asin(clampf(fwd.y, -1.0, 1.0)), -FREE_LOOK_PITCH_LIMIT, FREE_LOOK_PITCH_LIMIT)
	free_fov = clampf(cam.fov if cam != null else BASE_FOV, FREE_FOV_MIN, FREE_FOV_MAX)
	_reset_free_height()
	mode = Mode.FREE
	free_glide_active = false
	free_shake_clock = 0.0
	cancel_hold()
	hover_target = -1
	hover_coupler_gap = -1
	_apply_interior_visibility()
	if cam != null:
		cam.fov = free_fov
	_apply_free_pose()

## 脱离列车，保留当前机位和朝向。
func enter_free() -> bool:
	if cam == null or train_node == null:
		return false
	_enter_free_state()
	return true

func _free_look_dir() -> Vector3:
	var cp := cos(free_pitch)
	return Vector3(-sin(free_yaw) * cp, sin(free_pitch), -cos(free_yaw) * cp)

func _apply_free_pose() -> void:
	if cam == null:
		return
	cam.fov = free_fov
	free_pos.y = _free_ground_y(free_pos.x, free_pos.z) + free_agl
	free_pos = _push_out_of_train(free_pos)
	for box in free_solids:
		free_pos = push_out_of_body(free_pos, box)
	_clamp_free_height()
	var pos := free_pos
	var dir := _free_look_dir()
	var look := pos + dir
	if free_glide_active:
		# 飞行途中带很轻的柔和平稳抖动：两端平滑归零，中段最明显（低频、小幅度）
		var env := sin(clampf(free_glide_t, 0.0, 1.0) * PI)
		env = env * env
		if env > 0.0001:
			var right := Vector3(cos(free_yaw), 0.0, -sin(free_yaw))
			var t := free_shake_clock
			var sway_x := sin(t * 5.2) * 0.6 + sin(t * 8.3 + 0.9) * 0.4
			var sway_y := sin(t * 6.4 + 1.4) * 0.6 + sin(t * 9.1 + 2.3) * 0.4
			pos += (right * (sway_x * 0.012) + Vector3.UP * (sway_y * 0.016)) * env
			look += (right * (sin(t * 4.6 + 0.5) * 0.020) + Vector3.UP * (sin(t * 5.8 + 1.9) * 0.014)) * env
	_apply_look(pos, look)

## 推进点击空白地面后的平滑机位飞行（ease-in-out）与抖动时钟。
func _advance_free_glide(dt: float) -> void:
	if not free_glide_active:
		return
	free_shake_clock += dt
	free_glide_t = minf(1.0, free_glide_t + dt / maxf(free_glide_dur, 0.01))
	var k := free_glide_t
	k = k * k * k * (k * (k * 6.0 - 15.0) + 10.0)
	free_pos = free_glide_from.lerp(free_glide_to, k)
	if free_glide_t >= 1.0:
		free_pos = free_glide_to
		free_glide_active = false

func free_drag(delta: Vector2) -> void:
	_user_touch = 0.35
	if mode != Mode.FREE:
		return
	free_yaw = wrapf(free_yaw - delta.x * 0.0045, -PI, PI)
	free_pitch = clampf(free_pitch - delta.y * 0.0038, -FREE_LOOK_PITCH_LIMIT, FREE_LOOK_PITCH_LIMIT)
	_apply_free_pose()

func free_zoom(steps: float) -> void:
	_user_touch = 0.35
	if mode != Mode.FREE:
		return
	# Signed wheel travel from the widest lens; preserve fractional pinch steps.
	var travel := _lift_steps + log(free_fov / FREE_FOV_MAX) / log(1.0 / 0.90) - steps
	_lift_steps = clampf(travel, 0.0, FREE_LIFT_STEPS)
	free_fov = maxf(FREE_FOV_MIN, FREE_FOV_MAX * pow(0.90, maxf(-travel, 0.0)))
	_free_fov_target = free_fov
	_free_agl_target = clampf(_free_base_height() + _height_trim, FREE_MIN_AGL, free_height_limit)

func _free_ground_y(x: float, z: float) -> float:
	if ground_height.is_valid():
		return float(ground_height.call(x, z))
	return 0.0

## 该点地表下方是否为可通行空腔（隧道洞身）：是的话不能拿洞顶高度去顶相机。
func _ground_is_open(x: float, z: float) -> bool:
	if not ground_open.is_valid():
		return false
	return bool(ground_open.call(x, z))

## 自由视角机位不低于「地表 + FREE_MIN_AGL」：切视角、飞行落点、升降都在这里统一贴回。
func _clamp_free_height() -> void:
	var floor_y := _free_ground_y(free_pos.x, free_pos.z) + FREE_MIN_AGL
	if ground_height.is_valid() and free_pos.y < floor_y and not _ground_is_open(free_pos.x, free_pos.z):
		free_pos.y = floor_y
		free_agl = maxf(free_agl, FREE_MIN_AGL)

## 自由视角不许钻进车体：把机位推到这个位置周围车壳之外（留 FREE_BODY_CLEARANCE 余量）。
## 车体框沿用拾取用的 vehicle_pick_bounds，按各车的世界 transform 换算，沿穿入最浅的一侧推出。
const FREE_BODY_CLEARANCE := 0.85
func _push_out_of_train(p: Vector3) -> Vector3:
	if train_node == null or not is_instance_valid(train_node):
		return p
	# 编辑器里列车是隐藏的：不可见的车体不该再挡相机。
	if not train_node.visible:
		return p
	var out_pos := p
	for i in _vehicle_count():
		var tf := train_node.vehicle_world_transform(i)
		var inv := tf.affine_inverse()
		var local := inv * out_pos
		var base := train_node.vehicle_pick_bounds(i)
		var pushed := push_out_of_body(local, base)
		if pushed != local:
			out_pos = tf * pushed
	return out_pos

## 展车和线路车辆使用相同的安全距离和最近面判定。
static func push_out_of_body(point: Vector3, base: AABB) -> Vector3:
	var pad := AABB(base.position - Vector3.ONE * FREE_BODY_CLEARANCE,
			base.size + Vector3.ONE * (FREE_BODY_CLEARANCE * 2.0))
	if not pad.has_point(point):
		return point
	var best_depth := INF
	var best_axis := 0
	var best_low := true
	for a in 3:
		var lo := pad.position[a]
		var hi := lo + pad.size[a]
		if point[a] - lo < best_depth:
			best_depth = point[a] - lo
			best_axis = a
			best_low = true
		if hi - point[a] < best_depth:
			best_depth = hi - point[a]
			best_axis = a
			best_low = false
	var pushed := point
	var lo_face := pad.position[best_axis]
	pushed[best_axis] = lo_face - 0.05 if best_low else lo_face + pad.size[best_axis] + 0.05
	return pushed

## 相机在 (x, z) 处允许的最低高度：地表以上 GROUND_CLEARANCE；没有地形或下方是空腔时返回 -INF（不限制）。
func _ground_floor(x: float, z: float) -> float:
	if not ground_height.is_valid():
		return -INF
	if _ground_is_open(x, z):
		return -INF
	return _free_ground_y(x, z) + GROUND_CLEARANCE

func free_height_input(dt: float) -> void:
	var axis := int(Input.is_key_pressed(KEY_UP)) - int(Input.is_key_pressed(KEY_DOWN))
	if axis != 0:
		free_move_height(axis * 10.0 * dt)

## 自由视角升降（上下键）：只改高度，水平位置不动。
func free_move_height(amount: float) -> void:
	if mode != Mode.FREE:
		return
	if absf(amount) < 0.00001:
		return
	free_glide_active = false
	free_agl = clampf(free_agl + amount, FREE_MIN_AGL, free_height_limit)
	_height_trim = free_agl - _free_base_height()
	_apply_free_pose()

## 自由视角点击空白地面：沿屏幕射线找到地面交点，把机位移到该点上方（保持相对地面高度与朝向）。
## 返回落点地面坐标；没打中地面（比如点到天空）返回 (NAN, NAN, NAN)。
func free_click_move(screen_pos: Vector2) -> Vector3:
	var nan_pos := Vector3(NAN, NAN, NAN)
	if mode != Mode.FREE or cam == null:
		return nan_pos
	var origin := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	if dir.y > -0.001:
		return nan_pos
	var t := 1.0
	var prev_t := 0.0
	var hit := nan_pos
	while t <= cam.far:
		var p := origin + dir * t
		if p.y <= _free_ground_y(p.x, p.z):
			var lo := prev_t
			var hi := t
			for k in 16:
				var mid := (lo + hi) * 0.5
				var q := origin + dir * mid
				if q.y <= _free_ground_y(q.x, q.z):
					hi = mid
				else:
					lo = mid
			var g := origin + dir * hi
			hit = Vector3(g.x, _free_ground_y(g.x, g.z), g.z)
			break
		prev_t = t
		t += 1.5
	if is_nan(hit.x):
		return nan_pos
	var dest := Vector3(hit.x, hit.y + free_agl, hit.z)
	var dist := free_pos.distance_to(dest)
	if dist < 0.05:
		return hit
	free_glide_from = free_pos
	free_glide_to = dest
	free_glide_t = 0.0
	free_glide_dur = clampf(dist / 22.0, 0.45, 2.4)
	free_glide_active = true
	free_shake_clock = 0.0
	return hit

static func strict_pick_box(base: AABB) -> AABB:
	var len_z := base.size.z
	var shrink_z := minf(2.4, len_z * 0.16)
	var shrink_x := minf(0.38, base.size.x * 0.12)
	return AABB(
		base.position + Vector3(shrink_x, 0.55, shrink_z),
		Vector3(base.size.x - shrink_x * 2.0, base.size.y - 1.05, len_z - shrink_z * 2.0))

## 自由视角车体拾取（收紧版）：只认车体实心中段，车顶上方、车底下方、两端收窄、两侧收窄，
## 避免点空白草地/天空时被大包围盒误判成“点中车体”而被迫回到原车。
func pick_vehicle_strict(screen_pos: Vector2) -> int:
	if cam == null or train_node == null:
		return -1
	var origin := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var best := -1
	var best_t := INF
	for i in _vehicle_count():
		var tf := train_node.vehicle_world_transform(i)
		var inv := tf.affine_inverse()
		var local_origin := inv * origin
		var local_dir := inv.basis * dir
		var base := train_node.vehicle_pick_bounds(i)
		var box := strict_pick_box(base)
		if box.size.x <= 0.2 or box.size.y <= 0.2 or box.size.z <= 0.2:
			continue
		var t := ray_aabb(local_origin, local_dir, box)
		if t >= 0.0 and t < best_t:
			best_t = t
			best = i
	return best

## 自由视角下双击车体：重新追随该车并回到环绕视角（默认舒适机位）；单击不再触发。
func focus_from_free(idx: int) -> bool:
	var n := _vehicle_count()
	if not follow_allowed or mode != Mode.FREE or n <= 0 or idx < 0 or idx >= n:
		return false
	orbit_target = idx
	mode = Mode.ORBIT
	free_glide_active = false
	cancel_hold()
	hover_target = -1
	_default_orbit_view(idx)
	if cam != null:
		cam.fov = BASE_FOV
	_snap()
	return true

func exit_free() -> void:
	if mode != Mode.FREE:
		return
	mode = Mode.ORBIT
	free_glide_active = false
	cancel_hold()
	hover_target = -1
	if cam != null:
		cam.fov = BASE_FOV
	_snap()

# ---------------- 车辆查询 ----------------

func _vehicle_count() -> int:
	return train_node.vehicle_count() if train_node != null else 0

func _vehicle_transform(idx: int) -> Transform3D:
	return train_node.vehicle_world_transform(idx) if train_node != null else Transform3D.IDENTITY

func _vehicle_length(idx: int) -> float:
	return train_node.vehicle_length(idx) if train_node != null else 20.0

func _vehicle_anchor_local(idx: int) -> Vector3:
	if train_node != null:
		return train_node.vehicle_orbit_anchor(idx)
	return Vector3(0.0, 2.0, 0.0)

func _orbit_anchor() -> Vector3:
	return _vehicle_transform(orbit_target) * _vehicle_anchor_local(orbit_target)

func _default_orbit_view(idx: int) -> void:
	_orbit_lift = NAN
	orbit_yaw = ORBIT_DEFAULT_YAW
	orbit_pitch = ORBIT_DEFAULT_PITCH
	orbit_dist = clampf(_vehicle_length(idx) * 1.15 + 8.0, 18.0, ORBIT_DIST_MAX)

func _orbit_from_camera() -> void:
	if cam == null or train_node == null or _vehicle_count() == 0:
		return
	orbit_target = clampi(orbit_target, 0, _vehicle_count() - 1)
	var off_world := cam.global_position - _orbit_anchor()
	var d := off_world.length()
	if d < 0.5:
		_default_orbit_view(orbit_target)
		return
	# 方位角/俯仰角定义在车辆水平朝向坐标系里：切视角时先记录相对列车的机位，
	# 之后列车转弯/行驶时相机不会因为世界方位固定而自己绕着列车转。
	var off := _orbit_heading_basis(orbit_target).inverse() * off_world
	orbit_dist = clampf(d, ORBIT_DIST_MIN, ORBIT_FROM_CAMERA_MAX_DIST)
	orbit_yaw = atan2(off.x, off.z)
	orbit_pitch = clampf(asin(clampf(off.y / d, -1.0, 1.0)), ORBIT_PITCH_MIN, ORBIT_PITCH_MAX)

## 把环绕轴心切到 idx 号车（0 = 本务机车，其后按编组顺序）。reset_view=true 时重置到默认机位。
func focus_vehicle(idx: int, reset_view: bool = true) -> bool:
	var n := _vehicle_count()
	if n <= 0 or idx < 0 or idx >= n:
		return false
	var changed := idx != orbit_target
	orbit_target = idx
	if reset_view:
		_default_orbit_view(idx)
	elif changed:
		_orbit_lift = NAN
	return changed

# ---------------- 环绕 / 车内输入 ----------------

func orbit_drag(delta: Vector2) -> void:
	if mode != Mode.ORBIT:
		return
	_orbit_lift = NAN
	orbit_yaw = wrapf(orbit_yaw - delta.x * 0.0052, -PI, PI)
	orbit_pitch = clampf(orbit_pitch + delta.y * 0.0045, ORBIT_PITCH_MIN, ORBIT_PITCH_MAX)

## steps > 0 拉近，< 0 拉远：环绕模式下改变焦距，车内模式下缩放视野。
## 环绕模式下持续拉近直到相机进入目标车辆包围盒（近裁剪面开始切割车体）时，自动切到该车车内视角。
func orbit_zoom(steps: float) -> void:
	if mode == Mode.ORBIT:
		_orbit_lift = NAN
		orbit_dist = clampf(orbit_dist * pow(0.88, steps), ORBIT_DIST_MIN, ORBIT_DIST_MAX)
		if steps > 0.0 and _orbit_camera_inside_vehicle():
			enter_interior(orbit_target)
	elif mode == Mode.INTERIOR:
		_user_touch = 0.35
		interior_fov = clampf(interior_fov * pow(0.90, steps), INTERIOR_FOV_MIN, INTERIOR_FOV_MAX)
	elif mode == Mode.FREE:
		free_zoom(steps)
	elif mode == Mode.COACH_CAB:
		_user_touch = 0.35
		coach_fov = clampf(coach_fov * pow(0.90, steps), COACH_FOV_MIN, COACH_FOV_MAX)

## 安卓使用车辆完整姿态；桌面保留水平朝向基。
## 环绕角以该基为准，相机才会随车保持用户拖出来的相对视角，而不是被弯道带着自转。
func _orbit_heading_basis(idx: int) -> Basis:
	var tf := _vehicle_transform(idx)
	if _body_lock:
		return tf.basis.orthonormalized()
	var fwd := -tf.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.000001:
		fwd = Vector3.FORWARD
	return Basis.looking_at(fwd.normalized(), Vector3.UP)

func _orbit_local_offset() -> Vector3:
	var cp := cos(orbit_pitch)
	return Vector3(sin(orbit_yaw) * cp, sin(orbit_pitch), cos(orbit_yaw) * cp) * orbit_dist

## 滚轮的入车检测只预览取景位置，不推进平滑状态或提前锁定下一帧的高度。
func _orbit_camera_position(anchor: Vector3) -> Vector3:
	var basis := _orbit_heading_basis(orbit_target)
	var pos := anchor + basis * _orbit_local_offset()
	if _body_lock and not is_nan(_orbit_lift):
		return pos + basis * _local_clearance
	if is_nan(_orbit_lift):
		pos.y = maxf(pos.y, _ground_floor(pos.x, pos.z))
	else:
		pos.y += _orbit_lift
	return pos

## 环绕相机是否已进入目标车辆的包围盒（车体本地球坐标）。
func _orbit_camera_inside_vehicle() -> bool:
	var n := _vehicle_count()
	if n <= 0 or train_node == null:
		return false
	var idx := clampi(orbit_target, 0, n - 1)
	var tf := _vehicle_transform(idx)
	var local := tf.affine_inverse() * _orbit_camera_position(_orbit_anchor())
	return train_node.vehicle_pick_bounds(idx).has_point(local)

func interior_look(delta: Vector2) -> void:
	_user_touch = 0.35
	if mode != Mode.INTERIOR:
		return
	interior_yaw = clampf(interior_yaw - delta.x * 0.0042, -INTERIOR_LOOK_YAW_LIMIT, INTERIOR_LOOK_YAW_LIMIT)
	interior_pitch = clampf(interior_pitch - delta.y * 0.0036, -INTERIOR_LOOK_PITCH_LIMIT, INTERIOR_LOOK_PITCH_LIMIT)

func begin_hold(idx: int) -> void:
	if mode != Mode.ORBIT or idx < 0 or idx >= _vehicle_count():
		cancel_hold()
		return
	hold_target = idx
	hold_active = true
	hold_progress = 0.0

func cancel_hold() -> void:
	hold_active = false
	hold_progress = 0.0
	hold_target = -1

func _reset_interior_view() -> void:
	interior_yaw = 0.0
	interior_pitch = -0.03
	interior_fov = BASE_FOV

func enter_interior(idx: int) -> bool:
	var n := _vehicle_count()
	if n <= 0:
		return false
	interior_target = clampi(idx, 0, n - 1)
	orbit_target = interior_target
	cancel_hold()
	mode = Mode.INTERIOR
	_reset_interior_view()
	_apply_interior_visibility()
	if cam != null:
		cam.fov = interior_fov
	_snap()
	return true

func exit_interior() -> void:
	if mode != Mode.INTERIOR:
		return
	mode = Mode.ORBIT
	orbit_target = interior_target
	_default_orbit_view(orbit_target)
	_apply_interior_visibility()
	if cam != null:
		cam.fov = BASE_FOV
	_snap()

# ---------------- 22B 车厢驾驶位 ----------------

## 编组里第一节 22B 客车（本务机车是 0 号，所以从 1 开始找）。
func _first_coach_index() -> int:
	for i in range(1, _vehicle_count()):
		if train_node != null and train_node.vehicle_id(i) == "yz22":
			return i
	return -1

func coach_cab_available(idx: int) -> bool:
	return train_node != null and idx >= 0 and idx < _vehicle_count() and train_node.vehicle_id(idx) == "yz22"

func _reset_coach_view() -> void:
	coach_yaw = 0.0
	coach_pitch = -0.02
	coach_fov = BASE_FOV

## 敲 3 下进入：目标必须是 22B，机位用它自己的车体结构，不另做司机室内饰。
func enter_coach_cab(idx: int) -> bool:
	if not coach_cab_available(idx):
		return false
	coach_target = idx
	orbit_target = idx
	interior_target = idx
	cancel_hold()
	mode = Mode.COACH_CAB
	_reset_coach_view()
	_apply_interior_visibility()
	if cam != null:
		cam.fov = coach_fov
	_snap()
	return true

func exit_coach_cab() -> void:
	if mode != Mode.COACH_CAB:
		return
	mode = Mode.ORBIT
	orbit_target = coach_target
	_default_orbit_view(orbit_target)
	_apply_interior_visibility()
	if cam != null:
		cam.fov = BASE_FOV
	_snap()

func coach_look(delta: Vector2) -> void:
	if mode != Mode.COACH_CAB:
		return
	coach_yaw = clampf(coach_yaw - delta.x * 0.0032, -COACH_LOOK_YAW_LIMIT, COACH_LOOK_YAW_LIMIT)
	coach_pitch = clampf(coach_pitch - delta.y * 0.0024, -COACH_LOOK_PITCH_LIMIT, COACH_LOOK_PITCH_LIMIT)
	_user_touch = 0.35

## 机位：车体本地坐标里 -z 是车头方向，端墙在 ±length/2，取靠前的一端内侧。
## 眼高按客车地板到窗下的实际位置给 1.62 m，朝行驶方向看出去。
func _apply_coach_cab_pose() -> void:
	var idx := clampi(coach_target, 0, maxi(_vehicle_count() - 1, 0))
	var tf := _vehicle_transform(idx)
	var half := _vehicle_length(idx) * 0.5
	var inset := minf(COACH_FRONT_INSET, maxf(half * 0.25, 0.6))
	var eye_local := Vector3(0.0, COACH_EYE_HEIGHT, -(half - inset))
	if train_node != null and train_node.has_method("vehicle_cab_eye_local"):
		eye_local = train_node.vehicle_cab_eye_local(idx)
	var eye := tf * eye_local
	var cp := cos(coach_pitch)
	var dir_local := Vector3(-sin(coach_yaw) * cp, sin(coach_pitch), -cos(coach_yaw) * cp)
	var dir := (tf.basis * dir_local).normalized()
	cam.fov = coach_fov
	_apply_look(eye, eye + dir)

func _apply_interior_visibility() -> void:
	if train_node == null:
		return
	if mode == Mode.COACH_CAB:
		if train_node.has_method("set_coach_cab_vehicle"):
			train_node.set_coach_cab_vehicle(coach_target)
		return
	if train_node.has_method("set_coach_cab_vehicle"):
		train_node.set_coach_cab_vehicle(-1)
	train_node.set_interior_vehicle(interior_target if mode == Mode.INTERIOR else -1)

## 解挂后主编组变短：收拢目标索引；若当前车内/环绕目标已被解挂则退回仍在运行的车辆。
func handle_consist_changed() -> void:
	cancel_hold()
	hover_target = -1
	hover_coupler_gap = -1
	var n := _vehicle_count()
	if n <= 0:
		orbit_target = 0
		interior_target = 0
		if mode == Mode.INTERIOR:
			mode = Mode.ORBIT
			_apply_interior_visibility()
			if cam != null:
				cam.fov = BASE_FOV
			_snap()
		return
	var max_i := n - 1
	var interior_lost := interior_target > max_i
	var orbit_lost := orbit_target > max_i
	interior_target = clampi(interior_target, 0, max_i)
	orbit_target = clampi(orbit_target, 0, max_i)
	if mode == Mode.COACH_CAB and not coach_cab_available(coach_target):
		var fell_back := _first_coach_index()
		if fell_back >= 0:
			coach_target = fell_back
			orbit_target = fell_back
			_reset_coach_view()
		else:
			mode = Mode.ORBIT
			orbit_target = max_i
			_default_orbit_view(orbit_target)
			if cam != null:
				cam.fov = BASE_FOV
			_snap()
			return
	if mode == Mode.INTERIOR and interior_lost:
		mode = Mode.ORBIT
		orbit_target = max_i
		_default_orbit_view(orbit_target)
		_apply_interior_visibility()
		if cam != null:
			cam.fov = BASE_FOV
		_snap()
		return
	if mode == Mode.ORBIT and orbit_lost:
		_default_orbit_view(orbit_target)
	_apply_interior_visibility()

# ---------------- 拾取（射线 vs 车体本地包围盒） ----------------

func pick_vehicle(screen_pos: Vector2) -> int:
	if cam == null or train_node == null:
		return -1
	var origin := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var best := -1
	var best_t := INF
	for i in _vehicle_count():
		var tf := train_node.vehicle_world_transform(i)
		var inv := tf.affine_inverse()
		var local_origin := inv * origin
		var local_dir := inv.basis * dir
		var box := train_node.vehicle_pick_bounds(i).grow(0.12)
		var t := ray_aabb(local_origin, local_dir, box)
		if t >= 0.0 and t < best_t:
			best_t = t
			best = i
	return best

static func ray_aabb(o: Vector3, d: Vector3, box: AABB) -> float:
	var tmin := -1.0e9
	var tmax := 1.0e9
	var lo := box.position
	var hi := box.position + box.size
	for axis in 3:
		var oo: float = o[axis]
		var dd: float = d[axis]
		if absf(dd) < 1.0e-6:
			if oo < lo[axis] or oo > hi[axis]:
				return -1.0
		else:
			var t1: float = (lo[axis] - oo) / dd
			var t2: float = (hi[axis] - oo) / dd
			if t1 > t2:
				var tmp := t1
				t1 = t2
				t2 = tmp
			tmin = maxf(tmin, t1)
			tmax = minf(tmax, t2)
			if tmin > tmax:
				return -1.0
	if tmax < 0.0:
		return -1.0
	return maxf(tmin, 0.0)

# ---------------- 车钩间隙悬停拾取 ----------------

## 相邻两车连接处（第 gap_index 与 gap_index+1 节之间）的空隙中心，位于轨面以上车钩高度。
func coupler_gap_world_transform(gap_index: int) -> Transform3D:
	var n := _vehicle_count()
	if n < 2 or gap_index < 0 or gap_index >= n - 1 or track == null or train_node == null or train_node.sim == null:
		return Transform3D.IDENTITY
	var offsets: Array = train_node.sim.placement_offsets()
	if gap_index >= offsets.size():
		return Transform3D.IDENTITY
	var behind := float(offsets[gap_index]) + _vehicle_length(gap_index) * 0.5 + Consist.gap_between(train_node.sim.consist.vehicles[gap_index],train_node.sim.consist.vehicles[gap_index+1]) * 0.5
	var s_gap := float(train_node.sim.s) - behind
	var xf := track.sample_transform(s_gap)
	xf.origin += xf.basis.y * COUPLER_HOVER_HEIGHT
	return xf

func coupler_gap_screen_pos(gap_index: int, screen_pos_hint: Vector2 = Vector2.ZERO) -> Vector2:
	if cam == null or gap_index < 0:
		return screen_pos_hint
	var wp := coupler_gap_world_transform(gap_index).origin
	if cam.is_position_behind(wp):
		return screen_pos_hint
	return cam.unproject_position(wp)

func _nearest_vehicle_ray_t(origin: Vector3, dir: Vector3) -> float:
	var best := INF
	for i in _vehicle_count():
		var tf := train_node.vehicle_world_transform(i)
		var inv := tf.affine_inverse()
		var t := ray_aabb(inv * origin, inv.basis * dir, train_node.vehicle_pick_bounds(i))
		if t >= 0.0 and t < best:
			best = t
	return best

## 鼠标位于相邻车钩之间的空隙范围内时返回连接口序号（0 = 第1/2节之间），否则 -1。
func pick_coupler_gap(screen_pos: Vector2) -> int:
	hover_coupler_gap = -1
	var n := _vehicle_count()
	if cam == null or train_node == null or track == null or n < 2:
		return -1
	var origin := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var nearest_vehicle_t := _nearest_vehicle_ray_t(origin, dir)
	var half := COUPLER_HOVER_HALF
	var box := AABB(-half, half * 2.0)
	var best := -1
	var best_score := INF
	for gap in n - 1:
		var xf := coupler_gap_world_transform(gap)
		var wp := xf.origin
		if cam.is_position_behind(wp):
			continue
		var inv := xf.affine_inverse()
		var t_box := ray_aabb(inv * origin, inv.basis * dir, box)
		var sp := cam.unproject_position(wp)
		var scale_px := 0.0
		for corner in [Vector3(half.x, 0.0, 0.0), Vector3(-half.x, 0.0, 0.0), Vector3(0.0, half.y, 0.0), Vector3(0.0, -half.y, 0.0), Vector3(0.0, 0.0, half.z), Vector3(0.0, 0.0, -half.z)]:
			var cw: Vector3 = xf * (corner as Vector3)
			if not cam.is_position_behind(cw):
				scale_px = maxf(scale_px, cam.unproject_position(cw).distance_to(sp))
		var screen_r := clampf(scale_px, COUPLER_HOVER_MIN_PX, COUPLER_HOVER_MAX_PX)
		var screen_dist := screen_pos.distance_to(sp)
		var in_box := t_box >= 0.0
		var in_screen := screen_dist <= screen_r
		if not (in_box or in_screen):
			continue
		var depth := maxf((wp - origin).dot(dir), 0.0)
		var occluder_limit := t_box if in_box else maxf(depth - 0.35, 0.0)
		if nearest_vehicle_t < INF and nearest_vehicle_t + 0.05 < occluder_limit:
			continue
		var score := (depth - 1000.0) if in_box else screen_dist
		if score < best_score:
			best_score = score
			best = gap
	hover_coupler_gap = best
	return best

# ---------------- 姿态 ----------------

func _train_frame() -> Transform3D:
	if mode == Mode.CAB and train_node != null:
		return train_node.vehicle_world_transform(0)
	return train_node.global_transform if train_node != null else Transform3D.IDENTITY

func _tail_behind() -> float:
	return train_node.get_tail_behind_m() if train_node != null else MOTOR_HALF_LEN

func _chase_pos_look(tf: Transform3D) -> Array:
	var back := maxf(26.0, _tail_behind() + 15.0)
	var height := 8.2 + clampf((back - 26.0) * 0.075, 0.0, 8.5)
	var look_back := clampf(back * 0.32, 8.0, 42.0)
	var pos := tf.origin + tf.basis.z * back + tf.basis.y * height
	var look := tf.origin + tf.basis.y * 2.6 - tf.basis.z * look_back
	return [pos, look]

func _lineside_ahead() -> float:
	return maxf(70.0, _tail_behind() * 0.8 + 20.0)

func _lineside_look_back() -> float:
	return minf(_tail_behind() * 0.45, 38.0)

func _apply_orbit_pose() -> void:
	if _body_lock:
		var tf := _vehicle_transform(orbit_target).orthonormalized()
		var local_anchor := _vehicle_anchor_local(orbit_target)
		var offset := _orbit_local_offset()
		if is_nan(_orbit_lift):
			var eye := tf * (local_anchor + offset)
			_orbit_lift = maxf(0.0, _ground_floor(eye.x,eye.z) - eye.y)
			_local_clearance = tf.basis.inverse() * (Vector3.UP * _orbit_lift)
		offset += _local_clearance
		cam.global_transform = tf * Transform3D(Basis.looking_at(-offset.normalized(), Vector3.UP), local_anchor + offset)
		return
	var anchor := _orbit_anchor()
	var pos := _orbit_camera_position(anchor)
	if is_nan(_orbit_lift):
		_orbit_lift = pos.y - anchor.y - _orbit_local_offset().y
	# 地面只参与取景，不能再让通用的贴地逻辑改动镜头到车头的距离。
	_look_from(pos, anchor)

func _apply_interior_pose() -> void:
	var tf := _vehicle_transform(interior_target)
	var eye := tf * train_node.vehicle_eye_local(interior_target)
	var cp := cos(interior_pitch)
	var dir_local := Vector3(-sin(interior_yaw) * cp, sin(interior_pitch), -cos(interior_yaw) * cp)
	var dir := (tf.basis * dir_local).normalized()
	cam.fov = interior_fov
	_apply_look(eye, eye + dir)

func _cab_pose(tf: Transform3D) -> void:
	var spec := train_node._primary_vehicle()
	if spec != null and spec.eye_local_overridden and spec.raw.get("camera",{}).get("driver_seat",false):
		_pos = tf * spec.eye_local
		_look = _pos - tf.basis.z * 12.0 - tf.basis.y * 1.3
		return
	# Legacy vehicles without a fitted cab keep the forward exterior view.
	_pos = tf.origin + tf.basis.y * CAB_EYE_HEIGHT - tf.basis.x * 0.48 - tf.basis.z * (_vehicle_length(0) * 0.5 + 0.42)
	_look = tf.origin + tf.basis.y * 2.20 - tf.basis.x * 0.48 - tf.basis.z * 58.0

func _snap() -> void:
	if cam == null or train_node == null or track == null:
		return
	# 切机位、恢复存档、传送：不做平滑，直接贴合。
	_ground_dt = 0.0
	_user_touch = 0.5
	_orbit_lift = NAN
	if mode == Mode.FREE:
		_apply_free_pose()
		return
	if mode == Mode.ORBIT:
		_apply_orbit_pose()
		return
	if mode == Mode.INTERIOR:
		_apply_interior_pose()
		return
	if mode == Mode.COACH_CAB:
		_apply_coach_cab_pose()
		return
	cam.fov = BASE_FOV
	var tf := _train_frame()
	if mode == Mode.CHASE:
		var pl := _chase_pos_look(tf)
		_pos = pl[0]
		_look = pl[1]
	elif mode == Mode.CAB:
		_cab_pose(tf)
	else:
		_lineside_s = fposmod(train_node.sim.s + _lineside_ahead(), track.length)
		var fr := track.sample_transform(_lineside_s)
		_pos = fr.origin + fr.basis.x * 12.0 + fr.basis.y * 4.2
		_look = track.point_at(train_node.sim.s - _lineside_look_back(), 0.0, 2.4)
	_apply_look(_pos, _look)

## 非环绕机位：用户操作时直接抬到地面以上，自动跟随时平滑过渡。
func _ground_clamped_pos(pos: Vector3) -> Vector3:
	var floor_y := _ground_floor(pos.x, pos.z)
	var target := pos.y
	if floor_y != -INF:
		target = maxf(pos.y, floor_y)
	if _user_touch > 0.0 or _ground_dt <= 0.0 or not is_finite(_ground_y):
		_ground_y = target
		pos.y = target
		return pos
	_ground_y = move_toward(_ground_y, target, _ground_dt * GROUND_FOLLOW_MPS)
	pos.y = _ground_y
	return pos

func _apply_look(pos: Vector3, look: Vector3) -> void:
	if _body_lock and mode == Mode.CHASE:
		# Do not smooth train elevation in world space. Only actual obstacles lift the camera.
		pos.y = maxf(pos.y, _ground_floor(pos.x,pos.z))
		cam.global_transform = Transform3D(Basis.looking_at((look-pos).normalized(), _train_frame().basis.y), pos)
		return
	_look_from(_ground_clamped_pos(pos), look)

func _look_from(pos: Vector3, look: Vector3) -> void:
	var dir := look - pos
	if dir.length_squared() < 0.0001:
		return
	cam.global_transform = Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), pos)

func update(dt: float) -> void:
	# 独立展厅只挂相机，复用自由视角，不启动列车模拟和线路跟拍。
	if cam == null or (mode != Mode.FREE and (train_node == null or track == null)):
		return
	_ground_dt = dt
	_user_touch = maxf(_user_touch - dt, 0.0)
	if mode == Mode.FREE:
		_advance_free_glide(dt)
		free_agl = lerpf(free_agl,_free_agl_target,1.0-exp(-dt*12.0))
		free_fov = lerpf(free_fov,_free_fov_target,1.0-exp(-dt*12.0))
		_apply_free_pose()
		return
	if mode == Mode.ORBIT:
		if hold_active:
			hold_progress = clampf(hold_progress + dt / HOLD_SECONDS, 0.0, 1.0)
			if hold_progress >= 1.0:
				var tgt := hold_target
				cancel_hold()
				enter_interior(tgt)
				return
		_apply_orbit_pose()
		return
	if mode == Mode.INTERIOR:
		_apply_interior_pose()
		return
	if mode == Mode.COACH_CAB:
		_apply_coach_cab_pose()
		return
	var tf := _train_frame()
	if mode == Mode.CHASE:
		var pl := _chase_pos_look(tf)
		var tp: Vector3 = pl[0]
		var tl: Vector3 = pl[1]
		# Android: keep the chase pose in train space. World-space lag
		# moves the train in screen space even with no camera input.
		if _body_lock:
			_pos = tp
			_look = tl
		else:
			var k := 1.0 - exp(-dt * 3.2)
			_pos = _pos.lerp(tp, k)
			_look = _look.lerp(tl, 1.0 - exp(-dt * 5.0))
			_pos.y = maxf(_pos.y, tf.origin.y + 3.4)
		_apply_look(_pos, _look)
	elif mode == Mode.CAB:
		_cab_pose(tf)
		_apply_look(_pos, _look)
	else:
		var rel := wrapf(_lineside_s - train_node.sim.s, -track.length * 0.5, track.length * 0.5)
		if absf(rel) > 420.0 or rel < -20.0 or rel > _lineside_ahead() + 120.0:
			_lineside_s = fposmod(train_node.sim.s + _lineside_ahead(), track.length)
		var fr := track.sample_transform(_lineside_s)
		_pos = fr.origin + fr.basis.x * 12.0 + fr.basis.y * 4.2
		_look = track.point_at(train_node.sim.s - _lineside_look_back(), 0.0, 2.4)
		_apply_look(_pos, _look)

# ---------------- HUD 信息 ----------------

func get_focus_info() -> Dictionary:
	var n := _vehicle_count()
	var idx := coach_target if mode == Mode.COACH_CAB else interior_target if mode == Mode.INTERIOR else orbit_target
	idx = clampi(idx, 0, maxi(n - 1, 0))
	var vname := train_node.vehicle_display_name(idx) if train_node != null and n > 0 else ""
	var hint := ""
	if mode == Mode.FREE:
		vname = "自由视角"
		hint = "自由视角 · 拖动环顾 · 滚轮缩放 · ↑/↓ 升降高度 · 点击地面移动 · 双击车体跟随 · Esc 返回环绕"
	elif mode == Mode.ORBIT:
		hint = "环绕视角 · %s · 点车厢切换 · 拖动旋转 · 滚轮缩放（切到车体自动入车）· 长按 1.2 秒入车 · 空白处连点 4 下进入自由视角" % vname
	elif mode == Mode.INTERIOR:
		hint = "车内视角 · %s · 左键拖动环顾 · 滚轮缩放 · Esc 返回环绕" % vname
	elif mode == Mode.COACH_CAB:
		hint = "22B 车厢驾驶位 · %s · 左键拖动环顾 · 滚轮缩放 · Esc / 再敲 3 下退出" % vname
	return {
		"mode": mode,
		"target_index": idx,
		"target_name": vname,
		"hold_progress": hold_progress if mode == Mode.ORBIT else 0.0,
		"hold_active": hold_active,
		"hover_target": hover_target,
		"hint": hint,
	}
