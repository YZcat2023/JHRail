extends SubViewport
## 共用 Sunshine 的三维噪声和覆盖场。形态不变时只在世界空间移动采样坐标。
const Climate := preload("res://src/weather/cloud_climate.gd")
const SHAPE := preload("res://addons/SunshineClouds3/Compute/NoiseTextures/NoiseComposite.res")
var _mat := ShaderMaterial.new()
var _pattern := Vector4.INF
var _structure := Vector3.INF
var _refresh_at := -1.0
var _profile := Vector2.INF

func _init() -> void:
	name = "CloudBanks"
	disable_3d = true
	size = Vector2i(320, 320)
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	var quad := ColorRect.new()
	quad.size = Vector2(size)
	_mat.shader = preload("res://src/weather/cloud_banks.gdshader")
	_mat.set_shader_parameter("shape_tex", SHAPE)
	quad.material = _mat
	add_child(quad)

func refresh(climate: Climate, seconds: float, layer: CloudLayer, redraw := false) -> void:
	if not redraw and seconds < _refresh_at:
		return
	if _pattern != climate.pattern or _structure != climate.structure:
		_refresh_at = seconds + 1.0 / 6.0
		_pattern = climate.pattern
		_structure = climate.structure
		_mat.set_shader_parameter("pattern", _pattern)
		_mat.set_shader_parameter("structure", _structure)
		render_target_update_mode = SubViewport.UPDATE_ONCE
	if layer == null:
		return
	# 低而平的云底、积云向上收窄；积雨云顶部再次铺开成砧。只在轮廓改变时烘焙。
	var profile := Vector2(_structure.y, smoothstep(2000.0, 6000.0, climate.layer.y))
	if _profile == profile:
		return
	_profile = profile
	_refresh_at = seconds + 1.0 / 6.0
	var curve := Curve.new()
	curve.add_point(Vector2.ZERO)
	curve.add_point(Vector2(0.11, 0.74 + 0.26 * profile.x))
	curve.add_point(Vector2(0.30, 1.0 - 0.18 * profile.x))
	curve.add_point(Vector2(0.62, 0.94 - 0.48 * profile.x))
	curve.add_point(Vector2(0.88, 0.54 - 0.29 * profile.x + 0.56 * profile.y))
	curve.add_point(Vector2(1.0, 0.0))
	layer.vertical_profile_curve = curve
