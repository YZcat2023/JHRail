class_name CameraRig
extends Node3D
## 相机控制：追尾 / 司机室 / 线路旁 / 环绕 / 车内 五种视角，按 C 依次切换。
## - 追尾与轨旁取景会根据编组长度（可动车辆 + 拖车）自动拉远，保证整列可见。
## - 环绕视角：点击任意一节车即以其为轴心，左键拖动自由旋转、滚轮缩放；在车上长按 1.2 秒，或不断拉近到相机贴近/切入车体时，自动进入该车车内。
## - 车内视角：极简程序化内饰（见 VehicleInterior），拖动环顾、滚轮缩放视野，右键 / Esc 返回环绕视角。

enum Mode { CHASE, CAB, LINESIDE, ORBIT, INTERIOR }
const MODE_NAMES := ["追尾视角", "司机室视角", "线路旁视角", "环绕视角", "车内视角"]
const MOTOR_HALF_LEN := 10.75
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

var mode: int = Mode.CHASE
var cam: Camera3D
var train_node: TrainNode
var track: TrackPath
var _pos := Vector3.ZERO
var _look := Vector3.ZERO
var _lineside_s := 0.0

# 环绕视角状态（作用在选中车体上）
var orbit_target := 0
var orbit_yaw := ORBIT_DEFAULT_YAW
var orbit_pitch := ORBIT_DEFAULT_PITCH
var orbit_dist := 30.0
# 车内视角状态
var interior_target := 0
var interior_yaw := 0.0
var interior_pitch := -0.03
var interior_fov := BASE_FOV
# 长按进入车内
var hold_active := false
var hold_progress := 0.0
var hold_target := -1
# 鼠标悬停到的车辆（主控更新，-1 表示无）
var hover_target := -1

func setup(p_train: TrainNode, p_track: TrackPath) -> void:
	train_node = p_train
	track = p_track
	cam = Camera3D.new()
	cam.name = "MainCamera"
	cam.fov = BASE_FOV
	cam.near = 0.1
	cam.far = 60000.0
	add_child(cam)
	cam.current = true
	_snap()

func set_mode(m: int) -> void:
	var prev := mode
	mode = posmod(m, MODE_NAMES.size())
	cancel_hold()
	hover_target = -1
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
	return changed

# ---------------- 环绕 / 车内输入 ----------------

func orbit_drag(delta: Vector2) -> void:
	if mode != Mode.ORBIT:
		return
	orbit_yaw = wrapf(orbit_yaw - delta.x * 0.0052, -PI, PI)
	orbit_pitch = clampf(orbit_pitch + delta.y * 0.0045, ORBIT_PITCH_MIN, ORBIT_PITCH_MAX)

## steps > 0 拉近，< 0 拉远：环绕模式下改变焦距，车内模式下缩放视野。
## 环绕模式下持续拉近直到相机进入目标车辆包围盒（近裁剪面开始切割车体）时，自动切到该车车内视角。
func orbit_zoom(steps: float) -> void:
	if mode == Mode.ORBIT:
		orbit_dist = clampf(orbit_dist * pow(0.88, steps), ORBIT_DIST_MIN, ORBIT_DIST_MAX)
		if steps > 0.0 and _orbit_camera_inside_vehicle():
			enter_interior(orbit_target)
	elif mode == Mode.INTERIOR:
		interior_fov = clampf(interior_fov * pow(0.90, steps), INTERIOR_FOV_MIN, INTERIOR_FOV_MAX)

## 目标车辆的水平朝向基（车头 -Z 在水平面上的投影，不含轨道超高侧倾）。
## 环绕角以该基为准，相机才会随车保持用户拖出来的相对视角，而不是被弯道带着自转。
func _orbit_heading_basis(idx: int) -> Basis:
	var tf := _vehicle_transform(idx)
	var fwd := -tf.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.000001:
		fwd = Vector3.FORWARD
	return Basis.looking_at(fwd.normalized(), Vector3.UP)

func _orbit_local_offset() -> Vector3:
	var cp := cos(orbit_pitch)
	return Vector3(sin(orbit_yaw) * cp, sin(orbit_pitch), cos(orbit_yaw) * cp) * orbit_dist

func _orbit_camera_position() -> Vector3:
	var anchor := _orbit_anchor()
	return anchor + _orbit_heading_basis(orbit_target) * _orbit_local_offset()

## 环绕相机是否已进入目标车辆的包围盒（车体本地球坐标）。
func _orbit_camera_inside_vehicle() -> bool:
	var n := _vehicle_count()
	if n <= 0 or train_node == null:
		return false
	var idx := clampi(orbit_target, 0, n - 1)
	var tf := _vehicle_transform(idx)
	var local := tf.affine_inverse() * _orbit_camera_position()
	return train_node.vehicle_pick_bounds(idx).has_point(local)

func interior_look(delta: Vector2) -> void:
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

func _apply_interior_visibility() -> void:
	if train_node == null:
		return
	train_node.set_interior_vehicle(interior_target if mode == Mode.INTERIOR else -1)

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

# ---------------- 姿态 ----------------

func _train_frame() -> Transform3D:
	return train_node.global_transform if train_node != null else Transform3D.IDENTITY

func _tail_behind() -> float:
	return train_node.get_tail_behind_m() if train_node != null else 10.75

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
	var anchor := _orbit_anchor()
	_apply_look(_orbit_camera_position(), anchor)

func _apply_interior_pose() -> void:
	var tf := _vehicle_transform(interior_target)
	var eye := tf * train_node.vehicle_eye_local(interior_target)
	var cp := cos(interior_pitch)
	var dir_local := Vector3(-sin(interior_yaw) * cp, sin(interior_pitch), -cos(interior_yaw) * cp)
	var dir := (tf.basis * dir_local).normalized()
	cam.fov = interior_fov
	_apply_look(eye, eye + dir)

func _snap() -> void:
	if cam == null or train_node == null or track == null:
		return
	if mode == Mode.ORBIT:
		_apply_orbit_pose()
		return
	if mode == Mode.INTERIOR:
		_apply_interior_pose()
		return
	cam.fov = BASE_FOV
	var tf := _train_frame()
	if mode == Mode.CHASE:
		var pl := _chase_pos_look(tf)
		_pos = pl[0]
		_look = pl[1]
	elif mode == Mode.CAB:
		# 车头前端的“司机室前窗”机位：GLB 车体没有可用的驾驶室内饰，旧机位落在空心车壳里，
		# 会看到车厢内壁挡住视野。放到机车鼻端前方 0.4 m、略高于车鼻，得到干净的前向线路视野。
		_pos = tf.origin + tf.basis.y * CAB_EYE_HEIGHT - tf.basis.x * 0.48 - tf.basis.z * (MOTOR_HALF_LEN + 0.42)
		_look = tf.origin + tf.basis.y * 2.20 - tf.basis.x * 0.48 - tf.basis.z * 58.0
	else:
		_lineside_s = fposmod(train_node.sim.s + _lineside_ahead(), track.length)
		var fr := track.sample_transform(_lineside_s)
		_pos = fr.origin + fr.basis.x * 12.0 + fr.basis.y * 4.2
		_look = track.point_at(train_node.sim.s - _lineside_look_back(), 0.0, 2.4)
	_apply_look(_pos, _look)

func _apply_look(pos: Vector3, look: Vector3) -> void:
	var dir := look - pos
	if dir.length_squared() < 0.0001:
		return
	cam.global_transform = Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), pos)

func update(dt: float) -> void:
	if cam == null or train_node == null or track == null:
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
	var tf := _train_frame()
	if mode == Mode.CHASE:
		var pl := _chase_pos_look(tf)
		var tp: Vector3 = pl[0]
		var tl: Vector3 = pl[1]
		var k := 1.0 - exp(-dt * 3.2)
		_pos = _pos.lerp(tp, k)
		_look = _look.lerp(tl, 1.0 - exp(-dt * 5.0))
		_pos.y = maxf(_pos.y, tf.origin.y + 3.4)
		_apply_look(_pos, _look)
	elif mode == Mode.CAB:
		_pos = tf.origin + tf.basis.y * CAB_EYE_HEIGHT - tf.basis.x * 0.48 - tf.basis.z * (MOTOR_HALF_LEN + 0.42)
		_look = tf.origin + tf.basis.y * 2.20 - tf.basis.x * 0.48 - tf.basis.z * 58.0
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
	var idx := interior_target if mode == Mode.INTERIOR else orbit_target
	idx = clampi(idx, 0, maxi(n - 1, 0))
	var vname := train_node.vehicle_display_name(idx) if train_node != null and n > 0 else ""
	var hint := ""
	if mode == Mode.ORBIT:
		hint = "环绕视角 · %s · 点车厢切换 · 拖动旋转 · 滚轮缩放（切到车体自动入车）· 长按 1.2 秒入车 · Esc 回追尾" % vname
	elif mode == Mode.INTERIOR:
		hint = "车内视角 · %s · 左键拖动环顾 · 滚轮缩放 · 右键 / Esc 返回环绕" % vname
	return {
		"mode": mode,
		"target_index": idx,
		"target_name": vname,
		"hold_progress": hold_progress if mode == Mode.ORBIT else 0.0,
		"hold_active": hold_active,
		"hover_target": hover_target,
		"hint": hint,
	}
