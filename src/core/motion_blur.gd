extends CompositorEffect
## 快门曝光：直接使用 Forward+ 的逐像素运动矢量（包含物体自身运动），不累积历史颜色。
## 分块搜索的思路参考 McGuire et al., A Reconstruction Filter for Plausible Motion Blur (2012)。

const SHADER := preload("res://src/core/motion_blur.glsl")
const CONTEXT := &"jh_motion_blur"
const TILE := 16
const USAGE := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT

var shutter_hz := 120
var _last_mode := -1
var _last_pose := Transform3D.IDENTITY
var _last_fov := 0.0
var _last_camera := 0

# 下列状态仅在渲染线程更新。
var _half_frames := 0.0
var _rd: RenderingDevice
var _shaders: Array[RID] = []
var _pipelines: Array[RID] = []
var _nearest: RID
var _linear: RID

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	needs_motion_vectors = true
	RenderingServer.call_on_render_thread(_prepare)

func advance(cam: Camera3D, mode: int, dt: float) -> void:
	# 展示首页与正常环绕共用同一台相机，但首页有 20 m 横向镜头偏移。
	var pose := cam.get_camera_transform()
	# 切机位、路边相机跳站、瞬移或卡顿都不是一次连续曝光。
	var cut := _last_camera != cam.get_instance_id() or mode != _last_mode \
			or absf(cam.fov - _last_fov) > 5.0 or dt <= 0.0 or dt > 0.1 \
			or pose.origin.distance_to(_last_pose.origin) > maxf(3.0, dt * 150.0) \
			or pose.basis.z.dot(_last_pose.basis.z) < 0.94
	_last_camera = cam.get_instance_id()
	_last_mode = mode
	_last_pose = pose
	_last_fov = cam.fov
	var half_frames := 0.0 if cut or shutter_hz <= 0 else 0.5 / (dt * shutter_hz)
	RenderingServer.call_on_render_thread(_set_exposure.bind(half_frames))

func _set_exposure(value: float) -> void:
	_half_frames = value

func _prepare() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	for version in [&"tiles", &"expose"]:
		var shader := _rd.shader_create_from_spirv(SHADER.get_spirv(version))
		_shaders.append(shader)
		_pipelines.append(_rd.compute_pipeline_create(shader))
	var state := RDSamplerState.new()
	_nearest = _rd.sampler_create(state)
	state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	_linear = _rd.sampler_create(state)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		# 依赖的管线和 UniformSetCacheRD 描述集随 shader 一并释放。
		for rid in _shaders + [_nearest, _linear]:
			if rid.is_valid():
				_rd.free_rid(rid)

func _texture(binding: int, tex: RID, sampler := RID()) -> RDUniform:
	var u := RDUniform.new()
	u.binding = binding
	if sampler.is_valid():
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		u.add_id(sampler)
	else:
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.add_id(tex)
	return u

func _dispatch(stage: int, groups: Vector2i, params: PackedByteArray, uniforms: Array[RDUniform]) -> void:
	var bindings := UniformSetCacheRD.get_cache(_shaders[stage], 0, uniforms)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipelines[stage])
	_rd.compute_list_bind_uniform_set(list, bindings, 0)
	_rd.compute_list_set_push_constant(list, params, params.size())
	_rd.compute_list_dispatch(list, groups.x, groups.y, 1)
	_rd.compute_list_end()

func _render_callback(_type: int, data: RenderData) -> void:
	if _half_frames <= 0.0 or _rd == null:
		return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	var size := buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0:
		return
	var views := buffers.get_view_count()
	var grid := Vector2i(ceili(size.x / float(TILE)), ceili(size.y / float(TILE)))
	var groups := Vector2i(ceili(size.x / 8.0), ceili(size.y / 8.0))
	# 中间纹理由各视口的 RenderSceneBuffersRD 持有，分辨率、MSAA 变化时随之重建。
	if not buffers.has_texture(CONTEXT, &"source"):
		buffers.create_texture(CONTEXT, &"source", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
				USAGE, RenderingDevice.TEXTURE_SAMPLES_1, size, views, 1, true, false)
		buffers.create_texture(CONTEXT, &"tiles", RenderingDevice.DATA_FORMAT_R16G16_SFLOAT,
				USAGE, RenderingDevice.TEXTURE_SAMPLES_1, grid, views, 1, true, false)
	var radius := minf(float(TILE), size.x * 0.025)
	var params := PackedFloat32Array([size.x, size.y, _half_frames, radius]).to_byte_array()
	for view in views:
		var color := _texture(2, buffers.get_color_layer(view))
		var velocity := _texture(0, buffers.get_velocity_layer(view), _nearest)
		var depth := _texture(1, buffers.get_depth_layer(view), _nearest)
		var source := buffers.get_texture_slice(CONTEXT, &"source", view, 0, 1, 1)
		var tiles := buffers.get_texture_slice(CONTEXT, &"tiles", view, 0, 1, 1)
		_dispatch(0, grid, params, [velocity, color, _texture(3, source), _texture(4, tiles)])
		_dispatch(1, groups, params, [velocity, depth, color, _texture(3, source, _linear), _texture(4, tiles, _nearest)])
