class_name JHRailScreenTrail
extends Node3D
## 手机端动态模糊 / 视觉暂留的低开销近似。
## Forward Mobile 不能运行可回写颜色的 CompositorEffect，这里把一张全屏空间四边形挂在场景后段，
## 读取场景深度，按每个像素对应的真实世界位置重投影到上一帧相机。
## 范围围绕列车模型的真实世界包围盒：盒内及附近 range_inner 米内满强度，到 range_outer 米平滑衰减到 0，
## 是逐渐过渡而不是瞬间截断；远处的山、田和其它区域不受影响。
## 盒内车体按车体上一帧位姿重投影：追车时车体相对相机静止保持清晰，自由视角相机不动时才由车体自身运动产生拖影。
## 沿运动方向再探测 3 个深度接住前景扫过附近背景的残影；每像素最多 4 次深度 + 3 次颜色采样，静止时整层隐藏。

const SHADER := preload("res://src/ui/screen_trail.gdshader")
const MIN_LINEAR_SPEED := 0.15
const MIN_ANGULAR_SPEED := 0.005
const GAIN_SOFT := 3.2
const GAIN_STRONG := 5.0
const MAX_SHIFT_FRAC := 0.12
const MIN_SHIFT_PX := 0.2
const RANGE_INNER_M := 12.0
const RANGE_OUTER_M := 46.0

var material: ShaderMaterial
var quad: MeshInstance3D
var trail_ms := 12
var _last_pose := Transform3D.IDENTITY
var _last_camera := 0
var _last_fov := 0.0
var _last_tex_size := Vector2.ZERO
var _canvas_size := Vector2.ZERO
var _have_pose := false
var _held_pose := Transform3D.IDENTITY
var _last_train := Transform3D.IDENTITY
var _held_train := Transform3D.IDENTITY
var _last_had_train := false

func _init() -> void:
	name = "ScreenTrail"
	material = ShaderMaterial.new()
	material.shader = SHADER
	material.render_priority = 127
	var mesh := QuadMesh.new()
	mesh.size = Vector2(2.0, 2.0)
	mesh.material = material
	quad = MeshInstance3D.new()
	quad.name = "DepthBlurQuad"
	quad.mesh = mesh
	quad.extra_cull_margin = 100000.0
	quad.custom_aabb = AABB(Vector3(-100000.0, -100000.0, -100000.0), Vector3(200000.0, 200000.0, 200000.0))
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(quad)
	visible = false

func set_trail(ms: int) -> void:
	trail_ms = maxi(ms, 0)
	_have_pose = false
	visible = false

## train_tf: 列车模型当前世界位姿；box_min / box_max: 车体局部空间包围盒（米）。
## 不传列车盒时（测试或非列车场景）退回全屏按相机运动。
func advance(cam: Camera3D, dt: float, train_tf := Transform3D.IDENTITY, box_min := Vector3.ZERO, box_max := Vector3.ZERO, lock_train := false) -> void:
	if cam == null or trail_ms <= 0 or cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		_reset()
		return
	var vp := cam.get_viewport()
	if vp == null:
		_reset()
		return
	var canvas_size := vp.get_visible_rect().size
	var tex_f := Vector2(vp.get_texture().get_size())
	if canvas_size.x < 2.0 or canvas_size.y < 2.0 or tex_f.x < 2.0 or tex_f.y < 2.0:
		_reset()
		return
	var has_train := box_max.x > box_min.x and box_max.y > box_min.y and box_max.z > box_min.z
	var pose := cam.global_transform
	var travel := pose.origin - _last_pose.origin
	var turn := _basis_angle(_last_pose.basis, pose.basis)
	var cut := not _have_pose or cam.get_instance_id() != _last_camera \
			or _last_tex_size != tex_f or _canvas_size != canvas_size \
			or dt <= 0.0 or dt > 0.1 or absf(cam.fov - _last_fov) > 5.0 \
			or has_train != _last_had_train \
			or travel.length() > maxf(3.0, dt * 150.0) or turn > deg_to_rad(50.0)
	if cut:
		_last_pose = pose
		_last_camera = cam.get_instance_id()
		_last_fov = cam.fov
		_last_tex_size = tex_f
		_canvas_size = canvas_size
		_held_pose = pose
		_have_pose = true
		_last_train = train_tf
		_held_train = train_tf
		_last_had_train = has_train
		visible = false
		return

	# Cancel orbit displacement as well as view rotation; retain train travel.
	if turn / dt >= MIN_ANGULAR_SPEED:
		_last_pose.origin = pose.origin
		if has_train and lock_train:
			_last_pose.origin -= train_tf.origin - _last_train.origin
		_held_pose = _last_pose
		travel = pose.origin - _last_pose.origin
	_last_pose.basis = pose.basis
	_held_pose.basis = pose.basis
	var cam_moving := travel.length() / dt >= MIN_LINEAR_SPEED
	var train_rel_moving := false
	if has_train:
		var rel_now := pose.affine_inverse() * train_tf.origin
		var rel_prev := _last_pose.affine_inverse() * _last_train.origin
		var rel_turn := _basis_angle((pose.basis.inverse() * train_tf.basis), (_last_pose.basis.inverse() * _last_train.basis))
		train_rel_moving = rel_now.distance_to(rel_prev) / dt >= MIN_LINEAR_SPEED or rel_turn / dt >= MIN_ANGULAR_SPEED
	var moving := cam_moving or train_rel_moving
	var prev_pose: Transform3D
	var prev_fov := cam.fov
	var prev_train := train_tf
	if moving:
		prev_pose = _last_pose
		prev_fov = _last_fov
		prev_train = _last_train
		_held_pose = _last_pose
		_held_train = _last_train
	else:
		prev_pose = _held_pose
		prev_train = _held_train

	var held_distance := _held_pose.origin.distance_to(pose.origin)
	var held_turn := _basis_angle(_held_pose.basis, pose.basis)
	var held_train_dist := _held_train.origin.distance_to(train_tf.origin) if has_train else 0.0
	var active := moving or held_distance > 0.0008 or held_turn > 0.0001 or held_train_dist > 0.0008
	_last_pose = pose
	_last_camera = cam.get_instance_id()
	_last_fov = cam.fov
	_last_tex_size = tex_f
	_canvas_size = canvas_size
	_have_pose = true
	_last_train = train_tf
	_last_had_train = has_train
	visible = active
	if not active:
		_held_pose = pose
		_held_train = train_tf
		return

	# 拖影长度按 60fps 归一，帧率越高不会越短；档位越高拖得越长。
	var fps_scale := clampf((1.0 / 60.0) / dt, 0.5, 2.0)
	var gain := (GAIN_STRONG if trail_ms >= 22 else GAIN_SOFT) * fps_scale
	material.set_shader_parameter(&"prev_view", prev_pose.affine_inverse())
	material.set_shader_parameter(&"prev_focal", 1.0 / tan(deg_to_rad(prev_fov * 0.5)))
	material.set_shader_parameter(&"prev_aspect", tex_f.x / tex_f.y)
	material.set_shader_parameter(&"motion_gain", gain)
	material.set_shader_parameter(&"max_shift_px", maxf(3.0, tex_f.y * MAX_SHIFT_FRAC))
	material.set_shader_parameter(&"min_shift_px", MIN_SHIFT_PX)
	material.set_shader_parameter(&"pixel_size", Vector2.ONE / tex_f)
	material.set_shader_parameter(&"use_train", 1.0 if has_train else 0.0)
	if has_train:
		material.set_shader_parameter(&"train_inv", train_tf.affine_inverse())
		material.set_shader_parameter(&"prev_train", prev_train)
		material.set_shader_parameter(&"box_min", box_min)
		material.set_shader_parameter(&"box_max", box_max)
		material.set_shader_parameter(&"range_inner", RANGE_INNER_M)
		material.set_shader_parameter(&"range_outer", RANGE_OUTER_M)
		material.set_shader_parameter(&"lock_train", 1.0 if lock_train else 0.0)
	# 四边形顶点着色器直接写裁剪空间，位置只需跟上当前相机，避免被相机视锥裁掉。
	quad.global_transform = pose

	if not moving:
		# 原地停住后让虚拟上一机位/上一车体位姿按配置时间常数追近，残影逐帧变短。
		# 暂留时间常数按档位放大到人眼可见的 ~0.12 s / ~0.19 s，不再一两帧就消失。
		var tau := _decay_tau()
		var decay := exp(-dt / tau)
		_held_pose = _held_pose.interpolate_with(pose, 1.0 - decay)
		if has_train:
			_held_train = _held_train.interpolate_with(train_tf, 1.0 - decay)

# Project all eight corners independently per vehicle so curves do not
# leave the rear coaches outside the head vehicle's straight bounding box.
func protect_follow(cam: Camera3D, train: Node) -> void:
	material.set_shader_parameter("protected_count", 0)
	if not visible or train == null or cam == null:
		return
	var size := cam.get_viewport().get_visible_rect().size
	var rects := PackedVector4Array()
	rects.resize(64)
	var count := 0
	for i in train.vehicle_count():
		var tf: Transform3D = train.vehicle_world_transform(i)
		var box: AABB = train.vehicle_pick_bounds(i)
		var half_length: float = train.vehicle_length(i) * 0.5 + 0.35
		box = box.merge(AABB(Vector3(-2.2, -0.3, -half_length), Vector3(4.4, 8.5 if i == 0 else 5.8, half_length * 2.0)))
		var lo := Vector2.INF
		var hi := -Vector2.INF
		var behind := 0
		for j in 8:
			var point := tf * box.get_endpoint(j)
			if cam.is_position_behind(point):
				behind += 1
				continue
			var uv := cam.unproject_position(point) / size
			lo = lo.min(uv)
			hi = hi.max(uv)
		if behind == 8:
			continue
		if behind > 0:
			lo = Vector2.ZERO
			hi = Vector2.ONE
		lo -= Vector2(3, 3) / size
		hi += Vector2(3, 3) / size
		if hi.x < 0 or hi.y < 0 or lo.x > 1 or lo.y > 1:
			continue
		if count == rects.size():
			visible = false
			return
		rects[count] = Vector4(lo.x, lo.y, hi.x, hi.y)
		count += 1
	if count > 0:
		material.set_shader_parameter("protected_rects", rects)
		material.set_shader_parameter("protected_count", count)

func _decay_tau() -> float:
	return 0.035 + float(trail_ms) * 0.007

func _reset() -> void:
	visible = false
	_have_pose = false

func _basis_angle(a: Basis, b: Basis) -> float:
	return a.get_rotation_quaternion().angle_to(b.get_rotation_quaternion())