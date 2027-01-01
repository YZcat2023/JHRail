class_name WeatherSystem
extends Node3D
## 天气渲染系统：把 WeatherModel 的状态映射到天空/太阳/环境光/雾/体积雾/云层/雨雪粒子/闪电，
## 3D 闪电实体采用第三方 UltimateWeather3D 的 LightningBolt（MIT，见 src/weather/lightning/）：
## model.lightning_count 增加时在相机前方落雷（主干 + 分支 + 局部 OmniLight 爆闪），与全局 flash 光照叠加。
## 并驱动雨滴撞击表现（RainImpacts：落地水花、涟漪、车顶溅水、檐口滴水）、地面积水层（PuddleLayer：随机水洼/水面反射/雨滴波纹）与司机室挡风玻璃雨滴。
## 同时负责把大气状态（湿轨、积雪、霜）暴露给主程序去驱动材质与列车黏着。

var model: WeatherModel
var env: Environment
var sky_mat: PhysicalSkyMaterial
var sky_dusk_mat: ProceduralSkyMaterial
var sky_twilight_mat: ShaderMaterial
var _sky_mode := -1
var world_env: WorldEnvironment
var sun: DirectionalLight3D
## 第三方体积云：SunshineClouds3（MIT，addons/SunshineClouds3，Godot 4.8 Forward+ 合成器效果）。
## 光线步进体积云 + 预计算大气散射；云量/密度/云色/风全部参数化，由 _apply_clouds3() 每帧按天气驱动。
## 只画云（skybox_enabled=false），天空仍由 JHRail 自己的 PhysicalSkyMaterial / 晨昏程序化天空负责。
const USE_SKYDOME := false
const SkydomeLayer := preload("res://src/weather/skydome_layer.gd")
var _skydome: SkydomeLayer
var clouds3: SunshineClouds3
var clouds_driver: SunshineClouds3Driver
var _clouds3_layer: CloudLayer
var _clouds3_light: CloudDirectionalLightSettings
var _clouds3_comp: Compositor
const MotionBlur := preload("res://src/core/motion_blur.gd")
var _motion_blur: MotionBlur
const SunFlare := preload("res://src/weather/sun_flare.gd")
var _flare: SunFlare
var _motion_only: Compositor
var rain_particles: GPUParticles3D
var snow_particles: GPUParticles3D
var impacts: RainImpacts
var puddles: PuddleLayer
var lightning_root: Node3D
var _lightning_rng := RandomNumberGenerator.new()
var _terrain_field: TerrainField
var _last_lightning_count: int = 0
var windshield_layer: CanvasLayer
var windshield_mat: ShaderMaterial
var elapsed: float = 0.0
var camera: Camera3D
var mist := FogVolume.new()
var mist_mat := ShaderMaterial.new()
## 雾天轮廓柔化 pass（屏幕空间多次散射近似；见 fog_soften.gdshader）
var fog_soft_quad: MeshInstance3D
var fog_soft_mat: ShaderMaterial
var drift := Vector2.ZERO
var mist_factor := 0.0
var beam_scatter := 0.0
## 画质设置：后处理开关由主程序写入；_apply 每帧遵守，不被天气逻辑覆盖。
var quality_ssao := true
var quality_ssr := true
var quality_glow := true
var quality_volumetric_fog := true
## 手机端：体积雾要独占 3D 雾纹理，显存与带宽都吃不消；关掉后连 FogVolume 都不建。
var volumetric_allowed := true
## 桌面合成器是否按天气挂载。手机端使用独立云缓存，不创建合成器。
var clouds_runtime_switch := true
var mobile_clouds := false
const MobileCloudCache := preload("res://src/weather/mobile_cloud_cache.gd")
var _mobile_cloud_cache: MobileCloudCache
## 太阳 4 级联按“相机到列车最近表面的距离”自适应分配，使各级联纹素在屏幕上始终接近像素大小；
## 30 m 以上的车体不会再跨进为几百米外准备的粗纹素级联。单位为米，比例随 max_distance 固定为分数。
const SUN_CASCADE_NEAR_SCALE := 1.6
const SUN_CASCADE_MIN_SPLIT_M := 3.0
const SUN_CASCADE_RATIO_2 := 2.8
const SUN_CASCADE_RATIO_3 := 2.4
const SUN_CASCADE_CAP_1 := 0.22
const SUN_CASCADE_CAP_2 := 0.42
const SUN_CASCADE_CAP_3 := 0.68
var _shadow_focus_m := 12.0

# Independent stream: gusts must not change weather events or rotate the cloud map.
var _gust_rng := RandomNumberGenerator.new()
const Climate := preload("res://src/weather/cloud_climate.gd")
const CloudBanks := preload("res://src/weather/cloud_banks.gd")
var climate := Climate.new()
var _banks: CloudBanks
var _gust_time := 0.0
var _gust_angle := 0.0
var _gust_target := 0.0
var _gust_gain := 1.0
var _gain_target := 1.0

func _advance_gust(dt: float) -> void:
	_gust_time -= dt
	if _gust_time <= 0.0:
		_gust_time = _gust_rng.randf_range(1.2, 4.2)
		_gust_target = _gust_rng.randf_range(-1.25, 1.25)
		_gain_target = _gust_rng.randf_range(0.58, 1.22)
	var weight := 1.0 - exp(-1.55 * dt)
	_gust_angle = lerpf(_gust_angle, _gust_target, weight)
	_gust_gain = lerpf(_gust_gain, _gain_target, weight)

var _view_mode: int = 0
var _train: Node3D
var _last_train_pos := Vector3.ZERO
var _has_last_train := false
var _train_vel := Vector3.ZERO

# 挡风玻璃雨滴状态（雨刷相位由 TrainNode 实际动画统一提供，保证玻璃清洁扇形与 3D 雨刷同步）
var _ws_wet: float = 0.0
var _ws_since: float = 9.0
var _ws_last_stroke: int = -1
var _ws_wipe_active: bool = false
var _ws_wipe_lo: float = -0.96
var _ws_wipe_hi: float = 0.96
var _ws_wipe_edge: float = 0.0
const WIPER_FROM_DEG := -55.0
const WIPER_TO_DEG := 55.0

func setup(p_model: WeatherModel) -> void:
	model = p_model
	model.cloud_shuffle_requested.connect(_apply.bind(true))
	_build()

func attach_world(p_track: TrackPath, p_train: Node3D, _p_field: Variant = null) -> void:
	_train = p_train
	_has_last_train = false
	var pf: TerrainField = _p_field as TerrainField
	_terrain_field = pf
	if impacts != null:
		impacts.attach_world(p_track, p_train, pf)
	if puddles != null:
		puddles.build_for_track(p_track,pf,impacts.ballast_shell if impacts != null else null)

func set_terrain(p_field: TerrainField) -> void:
	_terrain_field = p_field
	if impacts != null:
		impacts.set_terrain(p_field)
	if puddles != null:
		puddles.set_terrain(p_field)

func _build_desktop_sky() -> void:
	# 官方文档：ProceduralSkyMaterial 便宜但“unrealistic”；写实程序化天空用 PhysicalSkyMaterial（Preetham 日光大气散射）。
	sky_mat = PhysicalSkyMaterial.new()
	sky_mat.use_debanding = true
	sky_mat.sun_disk_scale = 1.0
	# PhysicalSkyMaterial 在太阳低于地平线时输出全黑（实测），所以晨昏/夜空另备一份程序化渐变材质，
	# 在 _apply 里按太阳高度切换。
	sky_dusk_mat = ProceduralSkyMaterial.new()
	sky_dusk_mat.sky_curve = 0.12
	sky_dusk_mat.ground_curve = 0.08
	sky_dusk_mat.sun_angle_max = 2.0
	sky_dusk_mat.sun_curve = 0.18
	sky_twilight_mat = ShaderMaterial.new()
	sky_twilight_mat.shader = preload("res://src/weather/twilight_sky.gdshader")
	sky_twilight_mat.set_shader_parameter("dome_radius", Climate.DOME_RADIUS_M)
	sky_twilight_mat.set_shader_parameter("bank_map", _banks.get_texture())
	env.sky.sky_material = sky_mat

func _build() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	_banks = CloudBanks.new()
	add_child(_banks)
	if mobile_clouds:
		_mobile_cloud_cache = MobileCloudCache.new()
		add_child(_mobile_cloud_cache)
		_mobile_cloud_cache.volume_material.set_shader_parameter("bank_map", _banks.get_texture())
		sky_twilight_mat = _mobile_cloud_cache.volume_material
		env.sky.radiance_size = Sky.RADIANCE_SIZE_32
		env.sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
		env.sky.sky_material = _mobile_cloud_cache.sky_material
	else:
		_build_desktop_sky()
	# 环境光以天空辐射图为主、纯色补光为辅（sky_contribution 在 _apply 里按昼夜天气驱动）。
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.8
	# ACES：实测在 PhysicalSkyMaterial 上比 AgX 更能保住晴天天空的蓝色（AgX 在本项目亮度区间明显发灰）。
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.22
	env.glow_bloom = 0.025
	env.ssao_enabled = not mobile_clouds
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.2
	env.ssr_enabled = not mobile_clouds
	env.ssr_max_steps = 32
	env.ssr_fade_in = 0.2
	env.ssr_fade_out = 2.0
	env.ssr_depth_tolerance = 0.3
	env.fog_enabled = true
	env.volumetric_fog_enabled = volumetric_allowed
	env.volumetric_fog_length = 220.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_anisotropy = 0.45
	env.volumetric_fog_ambient_inject = 0.22
	env.volumetric_fog_sky_affect = 0.10
	env.volumetric_fog_gi_inject = 0.0
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.12
	world_env = WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	# Cover the full fog range. Only the sampling bounds follow the camera.
	if volumetric_allowed:
		mist.name = "GroundMist"
		# FogVolume.shape 默认即 BOX(3)。采样范围随相机移动，覆盖近中景雾团；密度场用世界坐标，不随相机漂移。
		mist.size = Vector3(440, 96, 440)
		mist_mat.shader = preload("res://src/weather/mist.gdshader")
		mist.material = mist_mat
		add_child(mist)
	else:
		mist.free()
		mist = null

	# 雾天轮廓柔化：原生雾之后按视距做渐进模糊，让雾里的物体轮廓真正变虚（近景半径 0）。
	fog_soft_mat = ShaderMaterial.new()
	fog_soft_mat.shader = preload("res://src/weather/fog_soften.gdshader")
	# 屏幕纹理只含不透明场景，必须先柔化背景，再叠加积雪、水洼和雨雪粒子。
	fog_soft_mat.render_priority = Material.RENDER_PRIORITY_MIN
	var soft_mesh := QuadMesh.new()
	soft_mesh.size = Vector2(2.0, 2.0)
	fog_soft_quad = MeshInstance3D.new()
	fog_soft_quad.name = "FogSoftenPass"
	fog_soft_quad.mesh = soft_mesh
	fog_soft_quad.material_override = fog_soft_mat
	fog_soft_quad.extra_cull_margin = 16384.0
	fog_soft_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fog_soft_quad.visible = false
	add_child(fog_soft_quad)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	# Fixed PCF keeps thin cab trim stable. Contact blur adds screen-space noise
	# inside the shadow even with MSAA, so retain contact occlusion without jitter.
	sun.light_angular_distance = 0.0
	sun.shadow_contact_shadows_blur = 0.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = 230.0
	sun.directional_shadow_fade_start = 0.85
	sun.shadow_bias = 0.035
	sun.shadow_normal_bias = 0.65
	sun.shadow_blur = 0.55
	add_child(sun)
	_refresh_sun_split_m()

	_build_clouds3()

	rain_particles = _make_precipitation(false)
	add_child(rain_particles)
	snow_particles = _make_precipitation(true)
	add_child(snow_particles)

	impacts = RainImpacts.new()
	impacts.name = "RainImpacts"
	add_child(impacts)
	impacts.setup(model, null, null)
	impacts.air_draw = rain_particles.draw_pass_1.material

	puddles = PuddleLayer.new()
	add_child(puddles)

	lightning_root = Node3D.new()
	lightning_root.name = "LightningStrikes"
	add_child(lightning_root)
	_last_lightning_count = model.lightning_count if model != null else 0

	_build_windshield()
	_apply()

func motion_speed_kmh() -> float:
	if _motion_blur == null or not _motion_blur.enabled:
		return 0.0
	return _motion_blur.ground_speed_kmh

## 镜头快门独立于天气。深夜摘下体积云时仍需保留曝光，关快门时不再请求速度缓冲。
func set_motion_shutter(hz: int, persistence_ms: int = 0) -> void:
	if _clouds3_comp == null or RenderingServer.get_rendering_device() == null:
		return
	if hz > 0:
		if _motion_blur == null:
			_motion_blur = MotionBlur.new()
			_motion_only = Compositor.new()
			_motion_only.compositor_effects = [_motion_blur]
			_clouds3_comp.compositor_effects = [_motion_blur, _flare] if _skydome else [clouds3, _motion_blur, _flare]
			if world_env.compositor == null:
				world_env.compositor = _motion_only
		_motion_blur.shutter_hz = hz
		_motion_blur.persistence_ms = persistence_ms
	elif _motion_blur != null:
		if world_env.compositor == _motion_only:
			world_env.compositor = null
		_clouds3_comp.compositor_effects = [_flare] if _skydome else [clouds3, _flare]
		_motion_only = null
		_motion_blur = null

func _build_clouds3() -> void:
	# Forward Mobile 的颜色附件不保证可写 storage image，不启动桌面 compute。
	if mobile_clouds:
		return
	# 第三方 SunshineClouds3（MIT，https://github.com/Bonkahe/SunshineClouds3，addons/SunshineClouds3）。
	# 它在 Godot 4.8 Forward+ 里以 CompositorEffect（计算着色器）跑体积云与大气；默认参数取自上游客厅 demo。
	if USE_SKYDOME:
		_skydome = SkydomeLayer.new()
		add_child(_skydome)
		_flare = SunFlare.new()
		_clouds3_comp = Compositor.new()
		_clouds3_comp.compositor_effects = [_flare]
		world_env.compositor = _clouds3_comp
		return
	clouds3 = SunshineClouds3.new()
	clouds3.spherical_planet = true
	clouds3.planet_radius = Climate.DOME_RADIUS_M / 1000.0
	clouds3.planet_center = Vector3.DOWN * Climate.DOME_RADIUS_M
	clouds3.layers = [CloudLayer.new()]
	_clouds3_layer = clouds3.layers[0]
	# 插件默认基准值（资源默认 0.611 / 0.611）；运行中由 _apply_clouds3() 按天气覆写。
	clouds3.coverage = 0.611
	clouds3.density = 0.611
	# 天空仍用 JHRail 自己的 PhysicalSkyMaterial / 晨昏程序化天空；大气的预计算散射仍参与云的光照。
	clouds3.skybox_enabled = false
	clouds3.atmosphere_enabled = true
	clouds3.reflections_enabled = false
	# 云影用插件默认的 Light Projector；引擎不带 directional light projector 时插件自己回退屏幕空间（SunshineClouds3.gd:2190）
	clouds3.cloud_shadows = true
	clouds3.cloud_shadow_mode = SunshineClouds3.SHADOW_MODE_PROJECTOR
	clouds3.cloud_shadow_strength = 0.549
	clouds3.cloud_shadow_update_interval = 12
	clouds3.coverage_noise = _banks.get_texture()
	_clouds3_layer.coverage_noise_scale = Climate.TILE_M
	_clouds3_layer.noise_scale = Climate.BASE_M
	_clouds3_layer.detail_noise_scale = Climate.DETAIL_M
	_clouds3_layer.cloud_coverage = 1.0
	_clouds3_layer.base_wind_speed = 300.0
	_clouds3_layer.coverage_wind_speed = 300.0
	_clouds3_layer.detail_wind_speed = 230.0
	_flare = SunFlare.new()
	var comp := Compositor.new()
	comp.compositor_effects = [clouds3, _flare]
	_clouds3_comp = comp
	world_env.compositor = comp
	clouds_driver = SunshineClouds3Driver.new()
	clouds_driver.name = "SunshineCloudsDriver"
	clouds_driver.clouds_resource = clouds3
	clouds_driver.world_environment = world_env
	clouds_driver.iterate_wind_in_game = true
	clouds_driver.transition_speed = 0.5
	clouds_driver.wind_scale = 0.3
	add_child(clouds_driver)
	_clouds3_light = clouds_driver.add_directional_light(sun)
	# 太阳颜色/能量由 JHRail 天气模型自己算（晨昏变暖、阴雨变暗、闪电爆闪），禁止驱动覆盖 light_color
	_clouds3_light.drive_light_color = false
	_clouds3_light.energy_multiplier = 1.0

func _apply_clouds3(cloud: float, precip: float, overcast: float, flash: float, day: float, wv: Vector2, wind: float, fog: float, elevation: float) -> void:
	if clouds3 == null:
		return
	# 相机所在处为球顶切点。覆盖图仍按世界 XZ 和风位移采样，不随转头或行车平移。
	if is_instance_valid(camera):
		var eye := camera.global_position
		clouds3.planet_center = Vector3(eye.x, -Climate.DOME_RADIUS_M, eye.z)
	# 阴雨只关插件的大气背景，保留体积云、云影和快门。浓雾里云渐隐。
	var night := elevation <= -0.25
	var atmosphere := _sky_mode == 0
	if clouds3.atmosphere_enabled != atmosphere:
		clouds3.atmosphere_enabled = atmosphere
	var desired := _motion_only if night and clouds_runtime_switch else _clouds3_comp
	if world_env.compositor != desired:
		world_env.compositor = desired
	var layer := _clouds3_layer
	layer.cloud_floor = climate.layer.x
	layer.cloud_ceiling = layer.cloud_floor + climate.layer.y
	layer.density = climate.layer.z
	layer.detail_strength = climate.layer.w
	clouds3.coverage = 0.0 if night else climate.coverage
	var visible_k := smoothstep(-0.25, -0.10, elevation) * (1.0 - 0.97 * fog)
	clouds3.density = visible_k * smoothstep(0.0, 0.035, cloud) * lerpf(0.75, 1.0, overcast)
	clouds3.cloud_shadow_strength = 0.55 * (1.0 - overcast) * smoothstep(0.01, 0.24, elevation)
	clouds_driver.wind_scale = wind
	clouds_driver.wind_direction = Vector3(wv.x, 0.0, wv.y)

	# 云的散射独立于地面照明。无大气 LUT 时按天光补偿，不给地面加灯。
	var storm := climate.structure.z * precip
	var tw := climate.twilight
	var tint := Color.WHITE.lerp(Color(0.82, 0.86, 0.91), overcast)
	tint = tint.lerp(Color(0.55, 0.60, 0.66), storm)
	var lit := Color(1.0, 0.41, 0.14)
	var base := Color(0.35, 0.10, 0.09)
	if model.time_hours >= 12.0:
		lit = Color(1.0, 0.32, 0.057).lerp(Color(0.85, 0.06, 0.008), climate.afterglow)
		base = Color(0.54, 0.095, 0.027).lerp(Color(0.18, 0.015, 0.004), climate.afterglow)
	elif climate.dawn == Climate.Dawn.BLUE:
		# 只给云底少量灰紫，不能让无 LUT 时插件的蓝色散射再把它乘蓝一次。
		lit = Color(1.0, 0.74, 0.56)
		base = Color(0.50, 0.49, 0.54)
	elif climate.dawn == Climate.Dawn.MACKEREL:
		lit = Color(1.0, 0.27, 0.037)
		base = Color(0.78, 0.13, 0.048)
	clouds3.cloud_tint = tint.lerp(Color(0.93, 0.95, 1.0), flash)
	# 不使用 LUT 时插件的基础散射为 (0.04,0.06,0.1)，按通道校回中性雨幕。
	var neutral := Color(1.0, 0.52, 0.22) if not atmosphere else Color(1.0, 0.43, 0.31)
	var slate := not atmosphere and model.time_hours < 12.0 and climate.dawn == Climate.Dawn.BLUE
	var balance := Color(1.0, 0.53, 0.31) if slate else Color.WHITE
	clouds3.ambient_color = neutral.lerp(lit * balance, tw)
	clouds3.ground_color = neutral.lerp(base * balance, tw)
	var daylight := 1.0 if atmosphere else 2.35 + 1.35 * storm + precip * (1.0 - storm) * 1.3
	var sky_light := smoothstep(-0.20, 0.17, elevation)
	var warm_energy := 2.15
	if model.time_hours >= 12.0:
		warm_energy = lerpf(2.6, 1.55, climate.afterglow)
	elif climate.dawn == Climate.Dawn.MACKEREL:
		warm_energy = 2.8
		clouds3.density *= 1.0 - 0.75 * tw
	# 晨昏不许环境光钻进云体：消光保持白天量级，云底才会变暗、暖边只留在朝阳一侧。
	# 旧写法把 tw 处的消光降到 0.036（白天的 1/5）并放宽 AO，云整团被均匀点亮，
	# 远看像一排光滑椭球、近看像硬边团块，两套形态互不相干（用户 2026-12-29 圈图指出）。
	clouds3.ambient_energy = lerpf(daylight * sky_light, warm_energy * 0.55, tw) + flash * 2.5
	clouds3.ambient_ground_strength = 0.92
	clouds3.ambient_occlusion = 0.99 - 0.36 * storm - 0.34 * tw
	clouds3.ambient_extinction_scale = lerpf(0.1861, 0.145, maxf(precip, tw))
	clouds3.directional_energy_multiplier = lerpf(4.3 if atmosphere else 5.74, 6.9, tw)
	var sun_eff := maxf(sun.light_energy * sun.light_volumetric_fog_energy, 0.02)
	# 晨昏按 tw 给方向光保底：白天量级的 day 已经接近 0，云就只剩环境光而没有受光面。
	var warm_target := maxf(day, tw * 0.34)
	var target := warm_target * lerpf(1.08, 0.75, overcast) * (1.0 - precip * 0.5)
	_clouds3_light.color = Color.WHITE.lerp(lit, tw)
	_clouds3_light.energy_multiplier = clampf((target + flash) / sun_eff, 0.0, 16.0)

func _build_windshield() -> void:
	windshield_layer = CanvasLayer.new()
	windshield_layer.name = "WindshieldRainLayer"
	windshield_layer.layer = 5
	windshield_layer.visible = false
	add_child(windshield_layer)
	var rect := ColorRect.new()
	rect.name = "WindshieldRain"
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	windshield_mat = ShaderMaterial.new()
	windshield_mat.shader = load("res://src/weather/windshield_rain.gdshader")
	windshield_mat.set_shader_parameter("rain", 0.0)
	windshield_mat.set_shader_parameter("since_wipe", 9.0)
	windshield_mat.set_shader_parameter("wipe_active", 0.0)
	windshield_mat.set_shader_parameter("wipe_lo", deg_to_rad(-55.0))
	windshield_mat.set_shader_parameter("wipe_hi", deg_to_rad(55.0))
	windshield_mat.set_shader_parameter("wipe_edge", 0.0)
	windshield_mat.set_shader_parameter("wipe_strength", 0.96)
	windshield_mat.set_shader_parameter("aspect", 1.7777)
	windshield_mat.set_shader_parameter("drop_scale", 11.0)
	rect.material = windshield_mat
	windshield_layer.add_child(rect)

func prime_precipitation(amount: float = 1.0) -> void:
	# 截图/快进用：直接进入“已下了一段时间雨”的湿润状态
	_ws_wet = clampf(amount, 0.0, 1.0) * 1.4
	_ws_wet = clampf(_ws_wet, 0.0, 1.0)
	_ws_since = 9.0
	_ws_last_stroke = -1
	_ws_wipe_active = false
	if impacts != null:
		impacts.prime_precipitation(amount)
	if model != null:
		model.standing_water = maxf(model.standing_water, clampf(amount, 0.0, 1.0) * 0.92)

func update(dt: float) -> void:
	if model == null:
		return
	elapsed += dt
	model.update(dt)
	_maybe_spawn_lightning()
	drift += model.wind_vector() * float(model.current.get("wind", 0.0)) * dt * 5.0
	_advance_gust(dt)
	_update_train_velocity(dt)
	_apply()
	if impacts != null:
		var rain_now := float(model.current.get("rain", 0.0))
		var snow_now := float(model.current.get("snow", 0.0))
		var wind_now := float(model.current.get("wind", 0.0))
		impacts.step(dt, rain_now, snow_now, wind_now * _gust_gain, model.wind_vector().rotated(_gust_angle), camera, _train_vel)
	_update_puddles()
	_update_windshield(dt)

func _maybe_spawn_lightning() -> void:
	if model == null:
		return
	if model.lightning_count > _last_lightning_count:
		_last_lightning_count = model.lightning_count
		_spawn_lightning_strike()

func _spawn_lightning_strike() -> void:
	if lightning_root == null:
		return
	var cam: Camera3D = camera
	if cam == null or not is_instance_valid(cam):
		var vp := get_viewport()
		cam = vp.get_camera_3d() if vp != null else null
	if cam == null or not is_instance_valid(cam):
		return
	var rng := _lightning_rng
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length() < 0.01:
		fwd = Vector3(0.0, 0.0, -1.0)
	fwd = fwd.normalized()
	var right := cam.global_transform.basis.x
	right.y = 0.0
	if right.length() < 0.01:
		right = fwd.cross(Vector3.UP).normalized()
	if right.length() < 0.01:
		right = Vector3.RIGHT
	right = right.normalized()
	# 落点：以「相机 → 列车」轴线为基准做侧向偏移，横向至少离车/轨 75 m 以上，
	# 避免闪电落在列车车顶、车头正前方或轨道走廊上；同时保持落点在地形范围内。
	var lane_axis := fwd
	if _train != null and is_instance_valid(_train):
		var to_train := _train.global_position - cam.global_position
		to_train.y = 0.0
		if to_train.length() > 4.0:
			lane_axis = to_train.normalized()
	var lane_side := Vector3(lane_axis.z, 0.0, -lane_axis.x).normalized()
	var bounds_min := -TerrainField.HALF + 20.0
	var bounds_max := TerrainField.HALF - 20.0
	var safe_side := 75.0
	var dist := rng.randf_range(140.0, 360.0)
	var hit := Vector3.ZERO
	var picked := false
	for _attempt in 10:
		dist = rng.randf_range(140.0, 360.0)
		var side_sign := 1.0 if rng.randf() > 0.5 else -1.0
		var lateral := maxf(safe_side, dist * rng.randf_range(0.30, 0.52)) * side_sign
		var cand := cam.global_position + lane_axis * dist + lane_side * lateral
		if cand.x < bounds_min or cand.x > bounds_max or cand.z < bounds_min or cand.z > bounds_max:
			continue
		hit = cand
		picked = true
		break
	if not picked:
		# 兜底：相机→列车轴线侧向 75 m 外取点，再夹进地形范围。
		var side_sign2 := 1.0 if rng.randf() > 0.5 else -1.0
		hit = cam.global_position + lane_axis * 140.0 + lane_side * (safe_side * side_sign2)
		hit.x = clampf(hit.x, bounds_min, bounds_max)
		hit.z = clampf(hit.z, bounds_min, bounds_max)
		dist = Vector2(hit.x - cam.global_position.x, hit.z - cam.global_position.z).length()
	var ground_y := 0.0
	if _terrain_field != null:
		ground_y = _terrain_field.height_at(hit.x, hit.z)
	elif _train != null and is_instance_valid(_train):
		ground_y = _train.global_position.y - 0.6
	var end_pos := Vector3(hit.x, ground_y + 1.0, hit.z)
	var height := rng.randf_range(190.0, 330.0)
	var top_pos := end_pos + Vector3(rng.randf_range(-45.0, 45.0), height, rng.randf_range(-45.0, 45.0))
	var main_width := clampf(dist * 0.009, 2.2, 4.0)
	_spawn_lightning_bolt(top_pos, end_pos, 24, 6.5, main_width)
	# 分支：从主干 30%–72% 处岔出，朝侧下方延伸（沿用同一第三方 LightningBolt，仅参数不同）。
	var axis := end_pos - top_pos
	var main_dir := axis.normalized()
	var main_len := axis.length()
	var branch_count := rng.randi_range(1, 3)
	for _i in branch_count:
		var t := rng.randf_range(0.30, 0.72)
		var branch_start := top_pos + axis * t + Vector3(rng.randf_range(-3.0, 3.0), 0.0, rng.randf_range(-3.0, 3.0))
		var branch_len := main_len * rng.randf_range(0.22, 0.45)
		var branch_end := branch_start + main_dir * branch_len * rng.randf_range(0.5, 0.85) \
			+ right * (rng.randf_range(0.35, 0.9) * branch_len * (1.0 if rng.randf() > 0.5 else -1.0)) \
			+ Vector3(rng.randf_range(-6.0, 6.0), rng.randf_range(-10.0, 4.0), rng.randf_range(-6.0, 6.0))
		_spawn_lightning_bolt(branch_start, branch_end, 14, 4.2, main_width * 0.55)
	# 落点附近的局部照亮：短促爆闪后衰减并自毁（全局 flash 光照仍由 _apply 负责）。
	var flash_light := OmniLight3D.new()
	flash_light.name = "LightningFlashLight"
	flash_light.light_color = Color(0.78, 0.86, 1.0)
	flash_light.light_energy = 0.0
	flash_light.omni_range = 520.0
	flash_light.omni_attenuation = 1.0
	flash_light.shadow_enabled = false
	lightning_root.add_child(flash_light)
	flash_light.global_position = end_pos + Vector3(0.0, 45.0, 0.0)
	var tween := flash_light.create_tween()
	tween.tween_property(flash_light, "light_energy", 140.0, 0.04)
	tween.tween_property(flash_light, "light_energy", 0.0, 0.26)
	tween.tween_callback(flash_light.queue_free)

func _spawn_lightning_bolt(from_pos: Vector3, to_pos: Vector3, segments: int, jaggedness: float, width: float) -> void:
	var bolt := LightningBolt.new()
	bolt.name = "LightningBolt"
	lightning_root.add_child(bolt)
	bolt.generate(from_pos, to_pos, segments, jaggedness, width)

func _update_puddles() -> void:
	if puddles == null or model == null:
		return
	var rain_now := float(model.current.get("rain", 0.0))
	var snow_now := float(model.current.get("snow", 0.0))
	var liquid := RainImpacts.liquid_amount(rain_now, snow_now)
	puddles.update_state(
		model.standing_water, liquid, model.wetness, elapsed, camera,
		model.wind_vector(), model.daylight(model.time_hours), model.snow_cover
	)

func _update_train_velocity(dt: float) -> void:
	if _train == null or not is_instance_valid(_train) or not _train.is_inside_tree():
		_train_vel = Vector3.ZERO
		return
	# 直接读取 TrainSim.v 与车体前向（-Z），速度变化当帧生效；否则位置差分在切视角/瞬移后会滞后。
	var sim_obj: Variant = _train.get("sim")
	if sim_obj != null:
		var fwd := -_train.global_transform.basis.z
		if fwd.length_squared() < 1e-6:
			fwd = Vector3.FORWARD
		var v := fwd.normalized() * float(sim_obj.get("v")) * float(sim_obj.get("travel_sign"))
		if v.length() > 60.0:
			v = v.normalized() * 60.0
		_train_vel = v
		_last_train_pos = _train.global_position
		_has_last_train = true
		return
	var p := _train.global_position
	if _has_last_train:
		var v2 := (p - _last_train_pos) / maxf(dt, 0.001)
		if v2.length() > 60.0:
			v2 = v2.normalized() * 60.0
		_train_vel = _train_vel.lerp(v2, 0.5)
	else:
		_train_vel = Vector3.ZERO
		_has_last_train = true
	_last_train_pos = p

func _update_windshield(dt: float) -> void:
	var rain_now := float(model.current.get("rain", 0.0))
	var liquid := clampf(rain_now, 0.0, 1.0)
	_ws_wet = move_toward(_ws_wet, clampf(liquid * 1.4, 0.0, 1.0), dt / (3.0 if liquid > 0.05 else 9.0))

	var wi := {
		"active": false, "gain": 0.0, "phase": 0.0, "angle_deg": 0.0,
		"rest_deg": 0.0, "from_deg": WIPER_FROM_DEG, "to_deg": WIPER_TO_DEG,
	}
	if _train != null and is_instance_valid(_train) and _train.has_method("get_wiper_state"):
		var got: Variant = _train.get_wiper_state()
		if got is Dictionary:
			wi = got
	var gain := clampf(float(wi.get("gain", 0.0)), 0.0, 1.0)
	var wiping := bool(wi.get("active", false)) and gain > 0.01 and _ws_wet > 0.03
	if wiping:
		var phase := float(wi.get("phase", 0.0))
		var stroke := int(floor(phase * 2.0))
		if _ws_last_stroke < 0 or stroke != _ws_last_stroke:
			_ws_since = 0.0
		_ws_last_stroke = stroke
	else:
		_ws_last_stroke = -1
	_ws_since = minf(_ws_since + dt, 9.0)

	# 3D 雨刷绕本地 X 正角 = 车体左侧；窗面雨滴着色器约定「向下为 0、向右为正」，故取负。
	var rest_deg := float(wi.get("rest_deg", 0.0))
	var a_from := -(rest_deg + float(wi.get("from_deg", WIPER_FROM_DEG)) * gain)
	var a_to := -(rest_deg + float(wi.get("to_deg", WIPER_TO_DEG)) * gain)
	_ws_wipe_lo = deg_to_rad(minf(a_from, a_to))
	_ws_wipe_hi = deg_to_rad(maxf(a_from, a_to))
	_ws_wipe_edge = deg_to_rad(-float(wi.get("angle_deg", 0.0)))
	_ws_wipe_active = wiping

	if windshield_mat != null:
		windshield_mat.set_shader_parameter("rain", clampf(_ws_wet, 0.0, 1.0))
		windshield_mat.set_shader_parameter("since_wipe", _ws_since)
		windshield_mat.set_shader_parameter("wipe_active", 1.0 if _ws_wipe_active else 0.0)
		windshield_mat.set_shader_parameter("wipe_lo", _ws_wipe_lo)
		windshield_mat.set_shader_parameter("wipe_hi", _ws_wipe_hi)
		windshield_mat.set_shader_parameter("wipe_edge", _ws_wipe_edge)
		windshield_mat.set_shader_parameter("wipe_strength", 0.96)
	if _train != null and is_instance_valid(_train) and _train.has_method("update_window_rain"):
		_train.update_window_rain(
			clampf(_ws_wet, 0.0, 1.0), _train_vel.dot(-_train.global_basis.z.normalized()), elapsed,
			_ws_wipe_active, _ws_wipe_lo, _ws_wipe_hi, _ws_wipe_edge, _ws_since
		)
	_refresh_windshield_visible()

func _refresh_windshield_visible() -> void:
	if windshield_layer != null:
		windshield_layer.visible = (_view_mode == 1) and _ws_wet > 0.02

## 把 4 级联切分距离（米）换算成 DirectionalLight3D 需要的 max_distance 分数。
static func cascade_distances_m(focus: float, max_distance: float) -> Vector3:
	var maxd := maxf(max_distance, 1.0)
	var d1 := clampf(maxf(focus, 0.0) * SUN_CASCADE_NEAR_SCALE, SUN_CASCADE_MIN_SPLIT_M, maxd * SUN_CASCADE_CAP_1)
	var d2 := clampf(d1 * SUN_CASCADE_RATIO_2, d1 + 2.0, maxd * SUN_CASCADE_CAP_2)
	var d3 := clampf(d2 * SUN_CASCADE_RATIO_3, d2 + 4.0, maxd * SUN_CASCADE_CAP_3)
	return Vector3(d1, d2, d3)

func _refresh_sun_split_m() -> void:
	if sun == null:
		return
	var maxd := maxf(sun.directional_shadow_max_distance, 1.0)
	var d := cascade_distances_m(_shadow_focus_m, maxd)
	sun.directional_shadow_split_1 = d.x / maxd
	sun.directional_shadow_split_2 = d.y / maxd
	sun.directional_shadow_split_3 = d.z / maxd

## 主程序切换阴影档位时调用：max_distance 改变后按当前焦点距离重算各级联，而不是沿用会漂移的固定分数。
func set_shadow_max_distance(max_distance: float) -> void:
	if sun == null:
		return
	sun.directional_shadow_max_distance = max_distance
	_refresh_sun_split_m()

func _train_surface_distance(cam_pos: Vector3) -> float:
	if _train == null or not is_instance_valid(_train):
		return _shadow_focus_m
	if _train.has_method("vehicle_count") and _train.has_method("vehicle_world_transform") and _train.has_method("vehicle_pick_bounds"):
		var n := int(_train.call("vehicle_count"))
		var best := INF
		for i in n:
			var tf: Transform3D = _train.call("vehicle_world_transform", i)
			var box: AABB = _train.call("vehicle_pick_bounds", i)
			var p := tf.affine_inverse() * cam_pos
			var lo := box.position
			var hi := box.position + box.size
			var nearest := Vector3(clampf(p.x, lo.x, hi.x), clampf(p.y, lo.y, hi.y), clampf(p.z, lo.z, hi.z))
			best = minf(best, p.distance_to(nearest))
		if best < INF:
			return best
	return cam_pos.distance_to(_train.global_position)

func _update_sun_shadow_focus(cam_pos: Vector3) -> void:
	var focus := _train_surface_distance(cam_pos)
	# 司机室向前看、车内视角：焦点取前方中近景，避免被本车头/内饰表面拉到 0 m 而让整个视野落入最远级联。
	if _view_mode == 1:
		focus = maxf(focus, 16.0)
	elif _view_mode == 4:
		focus = maxf(focus, 10.0)
	# 滞回区：只有相机与车体表面的距离变化超过 25% 才改级联，避免拖动视角时级联连续滑动导致阴影抖动。
	if focus > _shadow_focus_m * 1.25 or focus < _shadow_focus_m * 0.8:
		_shadow_focus_m = focus
		_refresh_sun_split_m()

func update_view(cam: Camera3D, view_mode: int = -1) -> void:
	if view_mode >= 0:
		_view_mode = view_mode
	camera = cam
	if cam == null:
		return
	if _motion_blur != null:
		_motion_blur.advance(cam, _view_mode, get_process_delta_time())
	var cp := cam.global_position
	_update_sun_shadow_focus(cp)
	if puddles != null:
		puddles.set_camera(cp)
	var rail_y := _train.global_position.y if _train != null else 0.0
	if mist != null:
		mist.global_position = Vector3(cp.x, rail_y, cp.z)
	mist_mat.set_shader_parameter("rail_y", rail_y)
	mist_mat.set_shader_parameter("cam_pos", cp)
	if rain_particles != null:
		# 雨滴只在相机 4 m 内可见：发射盒贴着相机上方，滴子在离开可见球之前就落进来，
		# 否则高速行进时滴子降下来时早已被甩在身后 10 多米外。
		rain_particles.global_position = cp + Vector3(0.0, 2.6, 0.0)
	if snow_particles != null:
		snow_particles.global_position = cp + Vector3(0.0, 9.0, 0.0)
	var interior_view := _view_mode == 4
	if rain_particles != null:
		rain_particles.visible = not interior_view
	if snow_particles != null:
		snow_particles.visible = not interior_view
	if impacts != null and impacts.has_method("set_view_hidden"):
		impacts.set_view_hidden(interior_view)
	_refresh_windshield_visible()

var view_distance := 400.0

func set_view_distance(meters: float) -> void:
	view_distance = meters
	if env != null: _apply()

func _apply(redraw_clouds := false) -> void:
	# 月份 + 纬度 → 植被材质：枯黄与落叶按 0..1 连续权重（8 月零星见黄、9 月黄绿夹杂），
	# 落叶树冬季落光、秋季按比例落叶，常绿树不受影响；同时驱动树下落叶层。
	var phen: Vector2 = model.phenology()
	PropMeshFactory.set_phenology(phen.x, phen.y)
	var p := model.current
	var hour := model.time_hours
	var cloud := clampf(float(p.get("cloud", 0.0)), 0.0, 1.0)
	var rain := float(p.get("rain", 0.0))
	var snow := float(p.get("snow", 0.0))
	var wind := clampf(float(p.get("wind", 0.0)), 0.0, 1.0)
	var sun_factor := float(p.get("sun", 1.0))
	var flash := clampf(model.flash, 0.0, 1.0)
	var sun_dir := model.sun_direction(hour)
	var sin_elev := sun_dir.y
	# A curved roof can face grazing light even with a high sun. Keep the
	# desktop receiver offset stable across time and cascade changes.
	if not mobile_clouds:
		sun.shadow_normal_bias = 1.6 if sin_elev >= -0.02 else 0.65
	var day := WeatherModel.daylight_at(sin_elev)
	var low := clampf(1.0 - absf(sin_elev) * 4.0, 0.0, 1.0) * (1.0 if sin_elev > -0.3 else 0.0)
	var wv := model.wind_vector()

	# --- 天空：白天用 PhysicalSkyMaterial（Preetham 大气散射），日落后切回程序化晨昏/夜空 ---
	# top/hor 同时用于程序化晨昏天空、云层地平线、雾色与天空下半球地面色。
	var day_top := Color(0.09, 0.29, 0.72)
	var day_hor := Color(0.66, 0.79, 0.94)
	var dusk_top := Color(0.16, 0.20, 0.42)
	var dusk_hor := Color(0.96, 0.52, 0.28)
	var night_top := Color(0.008, 0.012, 0.035)
	var night_hor := Color(0.025, 0.035, 0.07)
	var top := night_top.lerp(day_top, day)
	var hor := night_hor.lerp(day_hor, day)
	# 低太阳高度（含日出后、日落前）保留暖色晨昏层，不让朝霞只在太阳越过地平线后才出现。
	var day_twilight := 0.0
	if sin_elev > 0.0:
		day_twilight = 1.0 - smoothstep(0.05, 0.58, sin_elev)
	var warm_weight := maxf(low, day_twilight * 0.95)
	top = top.lerp(dusk_top, clampf(warm_weight, 0.0, 1.0) * 0.72)
	hor = hor.lerp(dusk_hor, clampf(warm_weight, 0.0, 1.0) * 0.86)
	var ov_k := clampf((cloud - 0.15) / 0.85, 0.0, 1.0)
	var overcast_k := smoothstep(0.25, 0.92, cloud)
	var precip_k := clampf(maxf(rain, snow), 0.0, 1.0)
	# 雾天同样属于灰白雾幕：雾足够浓时并入灰白天空，不再用蓝天散射。
	# 雨雾可共存：雾的浓度只由 fog 决定，不再被雨雪压成 0。
	var fog_k := smoothstep(0.006, 0.020, float(p.get("fog", 0.0)))
	# 太阳削弱由当前“有效”云量/雨雪/雾推导，而不是锁止在天气预设的 sun 字段：
	# 手动把云/雨/雾滑杆调到 0 后，阳光也随之回来（否则自动天气仍是雨时，雨停了太阳却还只有 0.26 倍）。
	sun_factor = clampf(1.0 - cloud * 0.55 - rain * 0.30 - snow * 0.12 - fog_k * 0.30, 0.15, 1.0)
	# 中国大陆阴雨天：天空是均匀的灰白雨幕（不是深蓝晴空）。阴天先压成中性灰，
	# 降雨/雷雨再往明亮的灰白靠，保留少量层次但不发蓝。
	var gray_k := clampf(maxf(maxf(overcast_k, precip_k * 1.15), fog_k), 0.0, 1.0)
	var was_tower := climate.layer.y > 2000.0
	climate.sample(model, elapsed, sin_elev, gray_k, redraw_clouds)
	var refresh_clouds := redraw_clouds or (was_tower and climate.layer.y <= 2000.0)
	if _clouds3_layer != null and (redraw_clouds or _sky_mode < 0):
		_clouds3_layer.coverage_noise_offset = Vector3(climate.origin.x, 0.0, climate.origin.y) * Climate.TILE_M
	_banks.refresh(climate, elapsed, _clouds3_layer, refresh_clouds)
	var gray_top := Color(0.024, 0.028, 0.038).lerp(Color(0.50, 0.54, 0.59), day)
	var gray_hor := Color(0.050, 0.055, 0.065).lerp(Color(0.74, 0.77, 0.80), day)
	top = top.lerp(gray_top, gray_k * 0.95)
	hor = hor.lerp(gray_hor, gray_k * 0.95)
	var rain_k := smoothstep(0.20, 0.85, rain)
	top = top.lerp(Color(0.018, 0.021, 0.028).lerp(Color(0.56, 0.59, 0.62), day), rain_k * 0.55)
	hor = hor.lerp(Color(0.040, 0.045, 0.055).lerp(Color(0.78, 0.80, 0.82), day), rain_k * 0.60)
	top = top.lerp(Color(0.022, 0.025, 0.032).lerp(Color(0.60, 0.63, 0.66), day), fog_k * 0.60)
	hor = hor.lerp(Color(0.045, 0.050, 0.058).lerp(Color(0.80, 0.82, 0.84), day), fog_k * 0.65)
	var storm := clampf((rain - 0.5) * 1.6, 0.0, 1.0)
	var dim := 1.0 - storm * 0.18
	# 早晚雾和背日面共用低饱和底色，金橙色只在着色器中沿太阳方向添加。
	var evening := hour >= 12.0
	# 夏季日出早，即使太阳已升高也不要让早晚背景提前变成正午蓝。
	# 此处只管天空底色，不改日照轨迹、方向光或地表受光时间。
	var midday := smoothstep(8.5, 9.5, hour) * (1.0 - smoothstep(15.0, 16.0, hour))
	var day_sky := smoothstep(Climate.TWILIGHT_END, 0.50, sin_elev) * midday
	var dusk_mix := smoothstep(-0.25, -0.16, sin_elev) * (1.0 - day_sky)
	var skylight := smoothstep(-0.21, 0.10, sin_elev)
	if dusk_mix > 0.0:
		var lift := smoothstep(0.0, Climate.TWILIGHT_END, sin_elev)
		var dusk_sky := Color(0.35, 0.33, 0.37).lerp(Color(0.53, 0.51, 0.50), lift)
		var dusk_haze := Color(0.47, 0.40, 0.38).lerp(Color(0.78, 0.69, 0.60), lift)
		dusk_sky = dusk_sky.lerp(Color(0.37, 0.38, 0.40), gray_k)
		dusk_haze = dusk_haze.lerp(Color(0.50, 0.51, 0.52), gray_k)
		top = top.lerp(night_top.lerp(dusk_sky, skylight), dusk_mix)
		hor = hor.lerp(night_hor.lerp(dusk_haze, skylight), dusk_mix)
	top *= dim
	hor *= dim
	var fog_col := hor.lerp(Color(0.75, 0.78, 0.82), 0.35 * day)

	# 天空三态：高太阳用 PhysicalSky；低太阳用可调晨昏天空（含日出后/日落前的暖色层）；
	# 夜间和阴雨雾天用程序化灰天/夜空。
	var overcast_day_sky := day > 0.02 and (overcast_k > 0.55 or precip_k > 0.06 or fog_k > 0.5)
	if _flare != null:
		_flare.update_sun(sun_dir, gray_k, precip_k)
	var gray_sky := overcast_day_sky or gray_k > 0.45
	var sky_mode := 2
	if not gray_sky and day_sky >= 1.0:
		sky_mode = 0
	elif not gray_sky and sin_elev > -0.25:
		sky_mode = 1
	if sky_mode != _sky_mode:
		_sky_mode = sky_mode
		if not mobile_clouds:
			env.sky.sky_material = sky_twilight_mat if sky_mode == 1 else (sky_mat if sky_mode == 0 else sky_dusk_mat)

	var dusk_ground_hor := fog_col.lerp(Color(0.19, 0.21, 0.25), overcast_k * (1.0 - day) * 0.65)
	if not mobile_clouds:
		# 浑浊度：晴天通透(1.2) → 多云(3.2) → 阴雨雪(8~12)；清晨/黄昏略增霾感
		var turb := lerpf(1.4, 2.8, smoothstep(0.05, 0.40, cloud))
		turb = lerpf(turb, 8.0, smoothstep(0.55, 0.95, cloud))
		turb = lerpf(turb, 12.0, clampf(precip_k * 0.7, 0.0, 1.0))
		turb += low * 4.0 * (1.0 - overcast_k)
		sky_mat.turbidity = turb
		# 瑞利散射：晴天约 1.1 的深蓝；阴雨天改用较高散射 + 高浑浊度，让地平线变成明亮的灰白而不是暗带
		var ray := lerpf(0.65, 1.05, smoothstep(0.05, 0.40, cloud))
		ray = lerpf(ray, 2.4, smoothstep(0.55, 0.95, cloud))
		ray *= 1.0 - precip_k * 0.15
		sky_mat.rayleigh_coefficient = ray
		sky_mat.rayleigh_color = Color(0.26, 0.40, 0.66).lerp(Color(0.58, 0.62, 0.68), gray_k * 0.85)
		# 米氏散射：太阳周围与地平线的泛白/雾感；阴雨天加大，使天空与云层亮度衔接
		var mie := lerpf(0.0012, 0.004, smoothstep(0.05, 0.40, cloud))
		mie = lerpf(mie, 0.010, overcast_k)
		mie += precip_k * 0.004
		sky_mat.mie_coefficient = mie
		sky_mat.mie_eccentricity = 0.8
		sky_mat.mie_color = Color(0.69, 0.729, 0.812)
		# 天空亮度：晴天 1.9（ACES 下接近真实白天的天蓝），阴雨雪靠更高散射托亮成灰白幕
		var sky_energy := lerpf(0.10, 1.45, day)
		sky_energy *= lerpf(1.0, 1.80, overcast_k)  # 阴雨雪用高浑浊天空托成灰白幕（≈2.6）
		sky_energy *= 1.0 - storm * 0.12
		sky_mat.energy_multiplier = maxf(sky_energy, 0.01)
		# 下半球取与雾色一致的灰/雾色，避免阴雨天云层下方露出一条深色底板。
		# 实测 PhysicalSky 的 ground_color 进 shader 后输出约衰减到 0.42 倍（0.46→0.19、1.0→0.33），
		# 因此乘 2.2 才能让地平线以下的灰带与上方雾带、云底亮度衔接。
		sky_mat.ground_color = fog_col * 2.2

		# 程序化晨昏 / 夜空（日落后使用）
		sky_dusk_mat.sky_top_color = top
		sky_dusk_mat.sky_horizon_color = hor
		sky_dusk_mat.energy_multiplier = lerpf(1.0, 1.15, day * clampf(gray_k, 0.0, 1.0))
		sky_dusk_mat.ground_bottom_color = Color(0.03, 0.03, 0.035)
		# 地平线下半区与雾色一致；阴云夜（如傍晚雷暴）略托亮到深灰蓝，避免树后出现一条纯黑带
		sky_dusk_mat.ground_horizon_color = dusk_ground_hor
	if sky_mode == 1:
		# 只在霞光完全退场后交接白天大气。不要提早把蓝色乘进背日面和云隙。
		top = top.lerp(Color(0.23, 0.47, 0.67), day_sky)
		hor = hor.lerp(Color(0.64, 0.73, 0.80), day_sky)
		sky_twilight_mat.set_shader_parameter("zenith_color", top)
		sky_twilight_mat.set_shader_parameter("horizon_color", hor)
		sky_twilight_mat.set_shader_parameter("ground_horizon_color", dusk_ground_hor)
		sky_twilight_mat.set_shader_parameter("ground_bottom_color", Color(0.03, 0.03, 0.035))
		sky_twilight_mat.set_shader_parameter("sun_direction", sun_dir)
		sky_twilight_mat.set_shader_parameter("evening", evening)
		sky_twilight_mat.set_shader_parameter("style", int(climate.dusk) if evening else int(climate.dawn))
		sky_twilight_mat.set_shader_parameter("afterglow", climate.afterglow)
		sky_twilight_mat.set_shader_parameter("strength", climate.twilight)
		sky_twilight_mat.set_shader_parameter("cloud_amount", 0.0 if _skydome else climate.coverage)
		if not mobile_clouds:
			var cam_pos := camera.global_position if is_instance_valid(camera) else Vector3.ZERO
			var centre := (Vector2(cam_pos.x, cam_pos.z) - drift * 3.0) / Climate.TILE_M - climate.origin
			sky_twilight_mat.set_shader_parameter("bank_origin", centre.posmod(1.0))
	if mobile_clouds:
		var pos := camera.global_position if is_instance_valid(camera) else Vector3.ZERO
		_mobile_cloud_cache.refresh(elapsed, Vector2(pos.x, pos.z) - drift * 3.0,
				sky_mode, cloud, gray_k, skylight, sun_dir, top, hor, dusk_ground_hor, climate, refresh_clouds)
	env.background_energy_multiplier = 1.0 + flash * 2.4

	# --- 太阳 / 夜间月光 / 闪电 ---
	# Vertical panels still face the sun when horizontal ground receives grazing light.
	var clear_beam := (1.0 - overcast_k) * (1.0 - precip_k)
	# 日轮越过地平线后，短暂保留低强度的掠射光。Lambert 余弦让立面先受光。
	var grazing := 0.31 * smoothstep(0.0, 0.024, sin_elev)
	var beam := lerpf(grazing, 1.0, smoothstep(0.055, 0.36, sin_elev))
	# Restrict the warmer, stronger beam to high sun; keep sunset unchanged.
	var warm_season := model.season == WeatherModel.Season.SUMMER or model.season == WeatherModel.Season.AUTUMN
	var noon := smoothstep(0.48, 0.86, sin_elev)
	var direct := lerpf(day * 2.05, beam * lerpf(3.55, 5.35 if warm_season else 3.55, noon), clear_beam)
	var sun_energy := direct * (1.0 - fog_k * 0.85) * sun_factor * (1.0 - cloud * 0.72)
	var golden := beam * (1.0 - smoothstep(0.18, 0.48, sin_elev)) * clear_beam
	# 2026-12-27 用户要求：夜里高光压到原来的 1/3，月光下不再出现刺眼的镜面反射。
	var night_spec := 1.0 / 3.0 if sin_elev <= -0.02 else 1.0
	sun.light_specular = (1.0 + golden * 0.85) * night_spec
	# Optical path stays longer well beyond the short horizon tint of the sky.
	var warmth := (1.0 - smoothstep(0.0, 0.79, sin_elev)) * (1.0 - ov_k)
	var sun_col := Color(1.0, 0.95, 0.88).lerp(Color(1.0, 0.66, 0.29), warmth)
	sun_col = sun_col.lerp(Color(1.0, 0.92, 0.72), noon * clear_beam)
	var active_dir := sun_dir
	if sin_elev >= -0.02:
		sun.light_energy = maxf(sun_energy, 0.0) + flash * 3.5
		sun.light_color = sun_col.lerp(Color(0.82, 0.88, 1.0), flash)
	else:
		sun.light_energy = 0.042 * (1.0 - smoothstep(-0.23, -0.02, sin_elev)) * (1.0 - cloud * 0.5) + flash * 3.5
		sun.light_color = Color(0.62, 0.72, 1.0)
		active_dir = Vector3(0.35, 0.85, 0.4).normalized()
	var up := Vector3.FORWARD if absf(active_dir.y) > 0.9999 else Vector3.UP
	sun.global_transform = Transform3D(Basis.looking_at(-active_dir, up), Vector3.ZERO)

	# --- 环境光 / 曝光 ---
	# 去蓝不压暗（2027-01-01 用户要求）：只把偏蓝的环境光换成同亮度的中性色，
	# 天空辐射占比适度降低；早晚用同一条较弱曲线，背光面保持亮灰而不是压成纯黑。
	# 白天几乎全程生效，只在日出前/日落后随 day 收敛，夜里保持原来的冷调。
	var blue_k := (1.0 - smoothstep(5.0, 7.0, absf(hour - 12.0))) * smoothstep(0.02, 0.18, day)
	var fill_col := Color(0.10, 0.14, 0.26).lerp(Color(0.52, 0.64, 0.86), day)
	fill_col = fill_col.lerp(Color(0.52, 0.55, 0.60), ov_k * 0.5 * day)
	# 天光先于地面；霞光不写入无方向补光，避免背光面和地面被天空辐射图染亮。
	var ground_day := smoothstep(0.018, 0.36, sin_elev)
	var shade := Color(0.09, 0.115, 0.17).lerp(fill_col, ground_day)
	# 亮度取当前 shade 的亮度不变，色相收掉蓝色、略留暖调，避免背光面发黑或发蓝。
	var shade_lum := shade.get_luminance()
	var shade_neutral := Color(shade_lum * 1.02, shade_lum * 0.99, shade_lum * 0.94)
	shade = shade.lerp(shade_neutral, blue_k * 0.90)
	env.ambient_light_color = shade.lerp(Color(0.80, 0.86, 1.0), flash)
	var fill := lerpf(0.24, 0.38, sqrt(day)) * (1.0 - cloud * 0.15)
	fill += day * (overcast_k * 0.22 + precip_k * 0.12 + snow * 0.06)
	env.ambient_light_energy = lerpf(0.095, fill, ground_day) + flash * 2.2
	env.ambient_light_sky_contribution = ground_day * (lerpf(0.12, 0.58, day) - overcast_k * 0.28 * day) * (1.0 - blue_k * 0.55)
	env.tonemap_exposure = 1.0 + flash * 0.45
	# 夜间收紧泛光，避免车灯的高亮体积散射被 bloom 抹满整屏（含车尾后方）。
	env.glow_enabled = quality_glow
	env.glow_intensity = lerpf(0.10, 0.15, day) + golden * 0.22
	env.glow_bloom = lerpf(0.006, 0.017, day) + flash * 0.02
	env.ssao_enabled = quality_ssao and not mobile_clouds
	env.ssr_enabled = quality_ssr and not mobile_clouds

	# --- 深度雾 + 原生体积雾（Forward+）---
	# 深度雾统一用 FOG_MODE_DEPTH：fog_depth_begin 之前完全无雾（近景清晰），
	# fog_depth_begin..end 之间按曲线渐浓（远处轮廓随距离逐渐融进雾色），不再从镜头脚下就开始衰减。
	# 公式取自 Godot 场景前向着色器：fog_amount = pow(smoothstep(begin, end, dist), curve) * density。
	var fog_d := float(p.get("fog", 0.001))
	var vf := float(p.get("vol_fog", 0.0008))
	var precip := clampf(maxf(rain, snow), 0.0, 1.0)
	# 雾天程度（FOG 预设/手动雾趋于 1）；雨雪不再压掉雾团：雨雾可同时存在。
	# 阈值与 fog_k 对齐（0.006..0.020），普通雨雪预设自带的低雾量不会误开地面雾团。
	mist_factor = smoothstep(0.006, 0.020, fog_d)
	var dense := smoothstep(0.014, 0.033, vf)
	var mist_mix := smoothstep(0.0, 0.6, mist_factor)
	env.fog_enabled = true
	env.fog_light_color = fog_col
	env.fog_light_energy = 1.0
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = lerpf(view_distance*0.70,20.0,fog_k)
	env.fog_depth_end = lerpf(view_distance*0.97,110.0,fog_k)
	env.fog_depth_curve = lerpf(1.0, 1.3, fog_k)
	# 到远裁面之前完全融入雾色；天气雾可提前覆盖。
	env.fog_density = 1.0
	env.fog_sun_scatter = 0.12 * day * (1.0 - cloud) * (1.0 - fog_k)
	env.fog_sky_affect = lerpf(0.05,0.18,fog_k)
	env.fog_aerial_perspective = lerpf(0.35, 0.22, day * (1.0 - overcast_k))
	# 原生体积雾：非雾天保留原密度；雾天只留极低的全域底雾（约 1.5%，≈0.0004/m）。
	# 体积雾的散射色比深度雾的 fog_light_color 偏暗，且随路径长度累积：密度若到 0.002/m，
	# 400m 外背景会被压暗十几级，而 165m 处已到深度雾饱和色的树只被压暗几级，
	# 于是树反而比背后的雾更白（轮廓倒置）。压到 0.015 倍后两者差 ≤1 灰阶。
	env.volumetric_fog_enabled = quality_volumetric_fog and volumetric_allowed
	env.volumetric_fog_density = vf * (0.8 + (1.0 - day) * 0.5) * lerpf(1.0, 0.015, mist_mix)
	env.volumetric_fog_length = lerpf(190.0, 210.0, mist_mix)
	# 雨天降低体积散射，并把连续深度雾起点拉近，远端始终完全覆盖。
	if rain > 0.0:
		var rain_mix := 0.65*smoothstep(0.0,0.72,rain)*(1.0-mist_mix)
		env.fog_depth_begin *= 1.0-rain_mix
		if env.volumetric_fog_enabled: env.volumetric_fog_density *= 1.0-rain_mix
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_albedo = fog_col.lightened(0.25).lerp(Color(0.92, 0.95, 0.99), mist_mix)
	env.volumetric_fog_emission = fog_col * 0.08
	env.volumetric_fog_emission_energy = 0.4 * (1.0 - mist_mix)
	env.volumetric_fog_anisotropy = lerpf(0.45, 0.42 - 0.12 * dense, mist_mix)
	env.volumetric_fog_temporal_reprojection_amount = lerpf(0.9, 0.72, mist_mix)
	# 夜间太阳(月光)不再给整片体积雾供光；夜间体积雾的环境注入也从 0.04 起步。
	env.volumetric_fog_ambient_inject = lerpf(0.04, 0.22, day)
	env.volumetric_fog_sky_affect = lerpf(0.10, 0.65, mist_mix)
	sun.light_volumetric_fog_energy = day * (1.0 + mist_factor * (0.40 - 1.0 * dense) * (1.0 - ov_k))
	# 车灯在空气中的丁达尔散射系数：晴夜≈0.02、雾夜上限 0.45、雨雪夜 0.11~0.13，白天再压到 15%。
	# 不能直接用 mist_factor 驱动：它含 (1 - max(rain, snow))，雨夜归零，旧写法反而把散射开到满值 1.0。
	var beam_raw := 0.93 * mist_factor * (1.0 - 0.6 * precip) + 0.09 * precip
	beam_scatter = clampf((0.02 + beam_raw) * lerpf(0.15, 1.0, 1.0 - day), 0.0, 0.45)
	if mist != null:
		mist.visible = mist_factor > 0.01 and quality_volumetric_fog and volumetric_allowed
	if mist != null and mist.visible:
		# 雾团只补充贴近地面的雾带层次；主要远距消隐交给深度雾，避免 ~90m 以上整片漂成白色。
		mist_mat.set_shader_parameter("strength", vf * mist_factor * 0.40)
		mist_mat.set_shader_parameter("fog_color", fog_col.darkened(0.06))
		mist_mat.set_shader_parameter("drift", drift)
	# 雾天轮廓柔化 pass：按深度雾参数推导的视距渐进模糊（雾越浓最大半径越大）
	if fog_soft_quad != null:
		var soften_on := fog_k > 0.02 and env.fog_density > 0.01
		fog_soft_quad.visible = soften_on
		if soften_on:
			var fb: float = env.fog_depth_begin
			var fe: float = env.fog_depth_end
			fog_soft_mat.set_shader_parameter("blur_begin", fb + 4.0)
			fog_soft_mat.set_shader_parameter("blur_end", fb + (fe - fb) * 0.72)
			fog_soft_mat.set_shader_parameter("max_radius_px", 18.0 * fog_k)

	if _skydome:
		_skydome.sync_sky(sun_dir, day, cloud, drift, elapsed)
	_apply_clouds3(cloud, precip_k, overcast_k, flash, day, wv, wind, fog_k, sin_elev)

	# --- 雨雪粒子 ---
	var airflow := wv.rotated(_gust_angle) * wind * _gust_gain
	var speed_now := _train_vel.length()
	# 静止时只保留较少雨丝，列车提速后相对气流变强、更多雨滴被扫入视野。
	var rain_density := _precip_speed_density(speed_now)
	var interior_view := _view_mode == 4
	# 树冠 XZ 是水平风，Y 是实际降雨量，不随车速、视角或阵风改变。
	var liquid := RainImpacts.liquid_amount(rain, snow)
	RenderingServer.global_shader_parameter_set(&"foliage_weather", Vector3(wv.x * wind, liquid, wv.y * wind))
	if rain_particles != null:
		var emitting := liquid > 0.01 and not interior_view
		rain_particles.emitting = emitting
		rain_particles.amount_ratio = clampf(liquid * rain_density, 0.0, 1.0) if emitting else 0.0
		rain_particles.visible = not interior_view
		_set_precipitation(rain_particles, airflow, day, _train_vel)
	if snow_particles != null:
		var snow_emitting := snow > 0.02 and not interior_view
		snow_particles.emitting = snow_emitting
		snow_particles.amount_ratio = clampf(snow, 0.0, 1.0) if snow_emitting else 0.0
		snow_particles.visible = not interior_view
		_set_precipitation(snow_particles, airflow, day, _train_vel)

func _precip_speed_density(speed_now: float) -> float:
	return lerpf(0.34, 1.0, smoothstep(0.0, 22.0, speed_now))

func _set_precipitation(p: GPUParticles3D, airflow: Vector2, day: float, train_vel: Vector3 = Vector3.ZERO) -> void:
	var mat := p.process_material as ShaderMaterial
	mat.set_shader_parameter("airflow", airflow)
	mat.set_shader_parameter("train_velocity", train_vel)
	var draw := (p.draw_pass_1 as QuadMesh).material as ShaderMaterial
	draw.set_shader_parameter("daylight", day)

func _make_precipitation(snow: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "SnowParticles" if snow else "RainParticles"
	p.amount = 6200 if snow else RainImpacts.RAIN_COUNT
	p.lifetime = 5.6 if snow else RainImpacts.RAIN_LIFETIME
	p.local_coords = false
	p.preprocess = p.lifetime
	p.visibility_aabb = AABB(Vector3(-64, -40, -64), Vector3(128, 80, 128))
	var motion := ShaderMaterial.new()
	motion.shader = load("res://src/weather/precipitation_motion.gdshader")
	motion.set_shader_parameter("snow", snow)
	motion.set_shader_parameter("width_m", RainImpacts.SNOW_EMITTER_WIDTH if snow else RainImpacts.RAIN_EMITTER_WIDTH)
	p.process_material = motion
	var qm := QuadMesh.new()
	qm.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://src/weather/precipitation.gdshader")
	mat.set_shader_parameter("snow", snow)
	if not snow:
		mat.set_shader_parameter("visible_dist", RainImpacts.RAIN_VISIBLE_DIST)
	qm.material = mat
	p.draw_pass_1 = qm
	p.emitting = false
	p.amount_ratio = 0.0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p
