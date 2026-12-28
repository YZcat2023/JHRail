class_name JHRailScreenTrail
extends CanvasLayer
## 手机端视觉暂留：屏幕空间拖影（Forward Mobile 写不回颜色，做不了 CompositorEffect）。
## 消失点方向 + 相机每帧位移换算成像素拖影长度，沿景物离开方向指数衰减取样。
## 只在 mobile_render 且暂留打开时工作；桌面端仍用 src/core/motion_blur.gd 的真·积分。

const SHADER := preload("res://src/ui/screen_trail.gdshader")
const REF_M := 24.0

var rect: ColorRect
var material: ShaderMaterial
var trail_ms := 12
var _last_pose := Transform3D.IDENTITY
var _last_fov := 0.0
var _last_camera := 0
var _step_px := 0.0
var _foe := Vector2(0.5, 0.5)

func _init() -> void:
	name = "ScreenTrail"
	layer = 0
	rect = ColorRect.new()
	rect.name = "Trail"
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.color = Color.WHITE
	material = ShaderMaterial.new()
	material.shader = SHADER
	rect.material = material
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	add_child(rect)
	visible = false

func set_trail(ms: int) -> void:
	trail_ms = maxi(ms, 0)
	visible = trail_ms > 0

func advance(cam: Camera3D, dt: float) -> void:
	if cam == null or not visible:
		return
	var pose := cam.get_camera_transform()
	var travel := pose.origin - _last_pose.origin
	var cut := _last_camera != cam.get_instance_id() or dt <= 0.0 or dt > 0.1 \
			or absf(cam.fov - _last_fov) > 5.0 \
			or travel.length() > maxf(3.0, dt * 150.0)
	var vp := cam.get_viewport().get_visible_rect().size
	if cut or vp.x < 2.0 or vp.y < 2.0 or cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		_step_px = 0.0
	else:
		# 相机每帧前进距离（米）换算成参考距离处的屏幕像素，近处由着色器按 1/深度... 这里只做均匀长度。
		var step_m := Vector2(travel.x, travel.z).length()
		var tan_half := tan(deg_to_rad(cam.fov) * 0.5)
		_step_px = step_m * (vp.y * 0.5) / maxf(tan_half * REF_M, 1e-3)
		var ahead := pose.origin - pose.basis.z * REF_M
		_foe = (cam.unproject_position(ahead) / vp).clamp(Vector2(-0.5, -0.5), Vector2(1.5, 1.5))
	_last_camera = cam.get_instance_id()
	_last_pose = pose
	_last_fov = cam.fov
	var smooth := 1.0 - exp(-dt / maxf(trail_ms * 0.001, 0.001))
	material.set_shader_parameter(&"foe", _foe)
	material.set_shader_parameter(&"step_px", _step_px)
	material.set_shader_parameter(&"aspect", vp.x / maxf(vp.y, 1.0))
	material.set_shader_parameter(&"strength", smooth)