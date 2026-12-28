class_name JHRailScreenTrail
extends Node3D
## 手机端动态模糊 / 视觉暂留的低开销近似。
## Forward Mobile 不能运行可回写颜色的 CompositorEffect，这里把一张全屏空间四边形挂在场景后段，
## 读取场景深度，按每个像素对应的真实世界位置重投影到上一帧相机：
## 近处位移大、远处位移小，消失点处自然归零，不再使用固定屏幕外圈或矩形保护区。
## 沿运动方向再探测 3 个深度接住前景扫过背景的残影；每像素 4 次深度 + 最多 3 次颜色采样，静止时整层隐藏。

const SHADER := preload("res://src/ui/screen_trail.gdshader")
const MIN_LINEAR_SPEED := 0.15
const MIN_ANGULAR_SPEED := 0.005
const GAIN_SOFT := 1.0
const GAIN_STRONG := 1.45
const MAX_SHIFT_FRAC := 0.055
const MIN_SHIFT_PX := 0.35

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

func advance(cam: Camera3D, dt: float) -> void:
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
	var pose := cam.global_transform
	var travel := pose.origin - _last_pose.origin
	var turn := _basis_angle(_last_pose.basis, pose.basis)
	var cut := not _have_pose or cam.get_instance_id() != _last_camera \
			or _last_tex_size != tex_f or _canvas_size != canvas_size \
			or dt <= 0.0 or dt > 0.1 or absf(cam.fov - _last_fov) > 5.0 \
			or travel.length() > maxf(3.0, dt * 150.0) or turn > deg_to_rad(50.0)
	if cut:
		_last_pose = pose
		_last_camera = cam.get_instance_id()
		_last_fov = cam.fov
		_last_tex_size = tex_f
		_canvas_size = canvas_size
		_held_pose = pose
		_have_pose = true
		visible = false
		return

	var moving := travel.length() / dt >= MIN_LINEAR_SPEED or turn / dt >= MIN_ANGULAR_SPEED
	var prev_pose: Transform3D
	var prev_fov := cam.fov
	if moving:
		prev_pose = _last_pose
		prev_fov = _last_fov
		# 下一帧若停下，用刚才这一帧的前一机位留下最后一段残影。
		_held_pose = _last_pose
	else:
		prev_pose = _held_pose

	var held_distance := _held_pose.origin.distance_to(pose.origin)
	var held_turn := _basis_angle(_held_pose.basis, pose.basis)
	var active := moving or held_distance > 0.006 or held_turn > 0.0008
	_last_pose = pose
	_last_camera = cam.get_instance_id()
	_last_fov = cam.fov
	_last_tex_size = tex_f
	_canvas_size = canvas_size
	_have_pose = true
	visible = active
	if not active:
		_held_pose = pose
		return

	var gain := GAIN_STRONG if trail_ms >= 22 else GAIN_SOFT
	material.set_shader_parameter(&"prev_view", prev_pose.affine_inverse())
	material.set_shader_parameter(&"prev_focal", 1.0 / tan(deg_to_rad(prev_fov * 0.5)))
	material.set_shader_parameter(&"prev_aspect", tex_f.x / tex_f.y)
	material.set_shader_parameter(&"motion_gain", gain)
	material.set_shader_parameter(&"max_shift_px", maxf(3.0, tex_f.y * MAX_SHIFT_FRAC))
	material.set_shader_parameter(&"min_shift_px", MIN_SHIFT_PX)
	material.set_shader_parameter(&"pixel_size", Vector2.ONE / tex_f)
	# 四边形顶点着色器直接写裁剪空间，位置只需跟上当前相机，避免被相机视锥裁掉。
	quad.global_transform = pose

	if not moving:
		# 原地停住后让虚拟上一机位按配置时间常数追近当前机位，残影逐帧变短。
		var decay := exp(-dt / maxf(float(trail_ms) * 0.001, 0.004))
		_held_pose = _held_pose.interpolate_with(pose, 1.0 - decay)

func _reset() -> void:
	visible = false
	_have_pose = false

func _basis_angle(a: Basis, b: Basis) -> float:
	return a.get_rotation_quaternion().angle_to(b.get_rotation_quaternion())

