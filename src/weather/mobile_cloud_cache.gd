extends SubViewport
## 上半球缓存：白天存云量/受光量；晨昏存共用桌面配色算出的 HDR 天空。
## 云缓存刷新间隔：6 Hz（用户 2026-12-28 定，快了费 GPU、慢了拖影。）
const UPDATE_INTERVAL := 1.0 / 6.0
const Climate := preload("res://src/weather/cloud_climate.gd")
const CLEAR := 0.0001

var sky_material := ShaderMaterial.new()
var volume_material := ShaderMaterial.new()
var _next_update := -1.0
var _last_mode := -1
var _last_sun := Vector3.ZERO
var _last_coverage := -1.0

func _init() -> void:
	name = "MobileCloudCache"
	disable_3d = true
	use_hdr_2d = true # 与桌面 sky 一致的线性空间，保留日轮高光。
	size = Vector2i(640, 288)
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	var quad := ColorRect.new()
	quad.size = Vector2(size)
	volume_material.shader = preload("res://src/weather/cloud_volume_cache.gdshader")
	volume_material.set_shader_parameter("dome_radius", Climate.DOME_RADIUS_M)
	volume_material.set_shader_parameter("shape_tex", preload("res://addons/SunshineClouds3/Compute/NoiseTextures/NoiseComposite.res"))
	quad.material = volume_material
	add_child(quad)
	sky_material.shader = preload("res://src/weather/cloud_dome.gdshader")
	sky_material.set_shader_parameter("cloud_map", get_texture())

func refresh(seconds: float, offset_m: Vector2, mode: int, cloud: float, gray: float,
		skylight: float, sun_dir: Vector3, top: Color, horizon: Color, ground: Color, climate: Climate, redraw := false) -> void:
	var clear := cloud <= CLEAR
	# 转动视角不触发步进。切换天气、跳时或跨越晨昏边界，立即换图。
	if (not redraw and seconds < _next_update and mode == _last_mode and clear == (_last_coverage <= CLEAR)
			and absf(cloud - _last_coverage) < 0.08 and sun_dir.dot(_last_sun) > 0.998):
		return
	_next_update = seconds + UPDATE_INTERVAL
	_last_mode = mode
	_last_sun = sun_dir
	_last_coverage = cloud
	var twilight := mode == 1
	sky_material.set_shader_parameter("twilight", twilight)
	sky_material.set_shader_parameter("ground", ground)
	sky_material.set_shader_parameter("cloudy", not clear)
	if not twilight:
		# 只有天气系统已切到白天大气时才引入蓝色，不能绕过晨昏及雨雾判断。
		var daylight := 1.0 - gray if mode == 0 else 0.0
		var night := 1.0 - smoothstep(0.0, 0.42, skylight)
		top = top.lerp(Color(0.09, 0.32, 0.61), daylight)
		horizon = horizon.lerp(Color(0.70, 0.80, 0.89), daylight)
		var lit := Color(1.0, 0.99, 0.96).lerp(Color(0.79, 0.81, 0.84), gray)
		var shade := Color(0.34, 0.405, 0.51).lerp(Color(0.42, 0.45, 0.50), gray)
		var storm := climate.structure.z * gray
		lit = lit.lerp(Color(0.62, 0.65, 0.69), storm)
		shade = shade.lerp(Color(0.18, 0.20, 0.24), storm)
		sky_material.set_shader_parameter("zenith", top.lerp(Color(0.060, 0.072, 0.11), night))
		sky_material.set_shader_parameter("horizon", horizon.lerp(Color(0.09, 0.11, 0.16), night))
		sky_material.set_shader_parameter("sun_dir", sun_dir)
		sky_material.set_shader_parameter("sunlight", smoothstep(-0.055, 0.035, sun_dir.y) * (1.0 - gray))
		sky_material.set_shader_parameter("lit", Color(0.155, 0.175, 0.23).lerp(lit, skylight))
		sky_material.set_shader_parameter("shade", Color(0.07, 0.08, 0.112).lerp(shade, skylight))
		if clear:
			render_target_update_mode = SubViewport.UPDATE_DISABLED
			return
	volume_material.set_shader_parameter("twilight", twilight)
	volume_material.set_shader_parameter("offset", (offset_m / Climate.BASE_M).posmod(100.0))
	volume_material.set_shader_parameter("bank_offset", (offset_m / Climate.TILE_M - climate.origin).posmod(1.0))
	volume_material.set_shader_parameter("layer", climate.layer)
	volume_material.set_shader_parameter("structure", climate.structure)
	volume_material.set_shader_parameter("cloud_amount", climate.coverage)
	volume_material.set_shader_parameter("sun_direction", sun_dir)
	volume_material.set_shader_parameter("coverage", cloud)
	render_target_update_mode = SubViewport.UPDATE_ONCE
