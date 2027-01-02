extends Node3D
## JHRail 主控：程序化轨道/地形 + 随机景物 + 韶山一型电力机车驾驶 + 真实天气 + 插件管理器 + HUD/捕获模式。

const CAPTURE_DEFAULT_DIR := "res://captures"
const QUALITY_PRESETS := {
	"low": {"name": "低", "aa": "off", "scale": 0.67, "ssao": false, "ssr": false, "glow": true, "volfog": false, "grass": "low", "farmland": "low", "lod": 400.0, "shadow": "low", "texture": "low"},
	"medium": {"name": "中", "aa": "msaa4", "scale": 1.0, "ssao": true, "ssr": true, "glow": true, "volfog": true, "grass": "medium", "farmland": "medium", "lod": 470.0, "shadow": "medium", "texture": "medium"},
	"high": {"name": "高", "aa": "msaa4", "scale": 1.0, "ssao": true, "ssr": true, "glow": true, "volfog": true, "grass": "high", "farmland": "high", "lod": 620.0, "shadow": "high", "texture": "high"},
	"ultra": {"name": "极致", "aa": "msaa8", "scale": 1.0, "ssao": true, "ssr": true, "glow": true, "volfog": true, "grass": "ultra", "farmland": "high", "lod": 760.0, "shadow": "high", "texture": "high"},
}
## 阴影质量档：atlas=平行光阴影图集边长；soft=软阴影过滤档（RenderingServer.SHADOW_QUALITY_*，0 硬边）；pos=位置阴影图集；contact=接触阴影。
const SHADOW_TIERS := {
	"off": {"atlas": 2048, "soft": 0, "pos": 2048, "contact": false, "max_distance": 230.0},
	"low": {"atlas": 2048, "soft": 1, "pos": 2048, "contact": false, "max_distance": 180.0},
	"medium": {"atlas": 4096, "soft": 3, "pos": 4096, "contact": true, "max_distance": 230.0},
	"high": {"atlas": 8192, "soft": 4, "pos": 4096, "contact": true, "max_distance": 300.0},
}
## 贴图质量档 → Viewport.texture_mipmap_bias：正值更省带宽但远景更糊，0.0 最锐利。
const TEXTURE_TIERS := {"low": 1.0, "medium": 0.5, "high": 0.0}
## 手机端阴影档：按移动端独立设置图集、接触阴影一律关掉（移动 GPU 上性价比太低）。
## 旧写法把所有非“关”档都压成同一个低档，导致选“中”也没变化；现在每档真的不同。
const SHADOW_TIERS_MOBILE := {
	"off": {"atlas": 2048, "soft": 0, "pos": 2048, "contact": false, "max_distance": 230.0},
	"low": {"atlas": 1024, "soft": 0, "pos": 1024, "contact": false, "max_distance": 150.0},
	"medium": {"atlas": 4196, "soft": 1, "pos": 4196, "contact": false, "max_distance": 220.0},
	"high": {"atlas": 8192, "soft": 3, "pos": 8192, "contact": false, "max_distance": 220.0},
}
const QUALITY_AA_MODES := JHRailHome.QUALITY_AA_LABELS


var args: Dictionary = {}
var capture_mode := false
var capture_dir := CAPTURE_DEFAULT_DIR
var track_seed := TrackPath.DEFAULT
var terrain_seed := 8801
var scenery_seed_cli := 0
var config_seed := 0
var initial_weather := "partly_cloudy"
## 进入驾驶的默认时刻 7:50（清晨）。
var initial_time := 7.833333
var time_scale_override := -1.0
var consist_preset := "solo"  # 2026-12-27：默认只跑 SS1 单机，之前自建的 3 节客车不再出现。
var snow_thickness_cli := -1
var grass_preset := "medium"
var farmland_quality := "medium"
# 演示开关（2026-12-27 临时）：--no-farmland 关掉农田、--house-density=N 覆盖房屋密度、--fence 全线生成护栏。
var demo_no_farmland := false
var demo_house_density := -1.0
var demo_fence := false
var aa_mode := "msaa4"
var render_scale := 1.0
var dlss_active := false
var dlss_available := false
var dlss_requested := false
var fsr_available := false
var fsr_active := false
var quality_post_ssao := true
var quality_post_ssr := true
var quality_post_glow := true
var quality_post_volfog := true
var motion_shutter := 120  # 镜头曝光秒数的倒数，0 关闭；不随画质预设改变。
var motion_persistence := 12  # 暂留的衰减时间常数（毫秒），快门关闭时不参与渲染。
var shadow_quality := "medium"
var texture_quality := "medium"
var object_load_distance := 400.0
var quality_preset := "medium"
## 手机端渲染：关体积雾、云合成器常驻，省显存也避免切天气时重建管线。
var mobile_render := false
## 双指捏合缩放：记录活动触点和上一帧位置。
var _touch_points := {}
var _touch_previous := {}
var traffic_count := 34
var pedestrians_enabled := true
# 紧急制动锁存：按一下即施加，停稳后自动缓解；信号冒进停车仍由信号系统强制保持。
var _emergency_latched := false
var _emergency_moved := false
var _emergency_stopped_for := 0.0

const MobileRoute = preload("res://src/core/mobile_route.gd")
const LoadTransition = preload("res://src/ui/load_transition.gd")
const ScreenTrail = preload("res://src/ui/screen_trail.gd")
var _mobile_route: MobileRoute


var _world_overlay: CanvasLayer = null
## 手机端视觉暂留：Forward Mobile 写不回颜色，只能在画布层做屏幕空间拖影。
var screen_trail: Node

# 演示快捷键：按住 T 时间加速、G 四季演示、Z/V 前后切换季节。
const TIME_FAST_SCALE := 600.0 / 3600.0
var _time_fast_prev := -1.0
var _paused := false

var track: TrackPath
var field: TerrainField
var grass: GrassField
var farmland: FarmlandField
var terrain: Terrain
var slope_protection: SlopeProtection
var road_system: RoadSystem
var city_system: CitySystem
var birds: BirdSystem
var pedestrians: PedestrianSystem
var snow_field
var track_nodes: Dictionary
var tunnels: Node3D = null
var scenery: SceneryGenerator
## 景物流的参考里程：取摄像机在线路上的投影，没有摄像机时才退回列车位置。
var _scenery_stream_s := 0.0
var rural_utilities: RuralUtilitySystem
var vegetation_layer: VegetationLayer
var vegetation_brush: VegetationBrush
var _veg_mode_active := false
var _veg_grass_dirty := false
var _veg_grass_last_ms := 0
var _veg_stats_last_ms := 0
var _veg_clear_dirty := false
var _veg_clear_last_ms := 0
var _veg_groups_dirty := {}
var _veg_pending := false
var _veg_position := Vector2.ZERO
var _veg_camera := Transform3D.IDENTITY
var train_sim: TrainSim
var driver_controller: DriverController
var train_node: TrainNode
var signal_system: SignalSystem
var _branch_run := preload("res://src/core/branch_run.gd").new()
var weather: WeatherSystem
var weather_model: WeatherModel
var plugins: PluginManager
var plugin_api: PluginAPI
var gui_mods: JHRailGuiModManager
var key_bindings: JHRailKeyBindings
var voice_link: JHRailVoiceLink
var voice_audio: JHRailVoiceAudio
var voice_tones: JHRailUiTones
var remote_trains: JHRailRemoteTrains
var _ptt_held := false
var _horn_was_playing := false
var _horn_serial := 0
var hud: JHRailHUD
var home: JHRailHome
var plugin_window: JHRailPluginManagerWindow
var splash: JHRailSplash
var route_editor: JHRailRouteEditor
var task_editor: JHRailTaskEditor
var current_route_doc: JHRailRouteDoc
var current_task_doc: JHRailTaskDoc
var _editor_built_sleeper := -1.0
var _editor_built_mast := -1.0
var _editor_camera_locked := false
var cam_rig: CameraRig
var current_scenery_seed := 0
var current_route_id := JHCatalog.DEFAULT_ROUTE
var flora_region := ""
var scenery_overrides: Dictionary = {}
var _prefs: Dictionary = {}
# Android-only boot policy. Never overwrite the user's saved scale or multiplier.
var _android_scale_guard := 0
var _android_boot_guard := false
var _probe_sky: Sky = null

var _sim_accum := 0.0
var _hud_visible := true
var frame_stats := false
var _stats_label: Label
var _stats_last_us := 0
var _stats_sum_us := 0
var _stats_times := PackedInt64Array()
var _fps_last_us := 0
var _fps_accum := 0.0
var _fps_frames := 0
var _fps_measured := 0.0
var _capture_running := false
var _cam_pointer_down := false
var _cam_press_pos := Vector2.ZERO
var _cam_drag_moved := false
var _last_hover_target := -2
var _last_cam_mode := 0
var _mouse_screen_pos := Vector2.ZERO
var _coupler_hover_gap := -1
var _cam_press_on_blank := false
var _blank_release_pending := false
var _blank_click_count := 0
var _blank_click_last_ms := 0
## 22B 车厢驾驶位：对着同一节 22B 车体连点 3 下进入 / 退出。
var _coach_tap_count := 0
var _coach_tap_last_ms := 0
var _coach_tap_index := -1
const COACH_TAPS := 3
const COACH_TAP_INTERVAL_MS := 1000
## 自由视角双击跟随的连击状态：单击车体不再跟随，只有同一节车连点两下才回环绕。
var _free_tap_index := -1
var _free_tap_last_ms := 0
var _free_tap_pos := Vector2.ZERO
var _free_follow_hint_shown := false

func _ready() -> void:
	var startup = get_meta("startup_overlay",null) if has_meta("startup_overlay") else null
	_parse_args()
	if startup:
		remove_meta("startup_overlay")
		await startup.show_stage("正在读取离线线路和地形",55)
	if OS.has_feature("android"):
		if OS.has_feature("jh_zero_test") and OS.has_method("jh_zerofg"):
			var scale_guard := str(OS.call("jh_zerofg", -11))
			_android_boot_guard = scale_guard.is_valid_int()
			if _android_boot_guard:
				_android_scale_guard = scale_guard.to_int()
		_set_frame_overlay(bool(_prefs.get("frame_stats", false)))
	# 桌面插件管理使用原生子窗口，Android 只能嵌入主视口。
	get_tree().root.gui_embed_subwindows = OS.has_feature("android")
	var profile := preload("res://src/core/render_profile.gd")
	var lighting := String(args.get("lighting", "standard"))
	if not mobile_render and Engine.has_singleton("LatencyUpscaling") and RenderingServer.get_current_rendering_method() == "forward_plus":
		var addon := Engine.get_singleton("LatencyUpscaling")
		dlss_available = bool(addon.call("is_dlss_supported"))
		dlss_requested = dlss_available and bool(_prefs.get("dlss", true))
		addon.set("dlss_enabled", dlss_requested)
		# DLSS becomes active only after the first viewport frame on some builds. Keep the
		# requested state during startup so the quality panel does not disable RTX/FSR
		# controls for the whole session before Streamline reports its first active frame.
		dlss_active = bool(addon.call("is_dlss_active")) if addon.has_method("is_dlss_active") else dlss_requested
		if dlss_requested and not dlss_active:
			dlss_active = true
	fsr_available = not mobile_render and not dlss_active and RenderingServer.get_current_rendering_method() == "forward_plus"
	fsr_active = fsr_available and bool(_prefs.get("fsr", false))
	if not profile.supported(lighting):
		set_process(false)
		set_physics_process(false)
		get_tree().quit.call_deferred(2)
		return
	SurfaceNormalManager.configure(args)
	if MobileRoute.applies(self, current_route_id, track_seed):
		_mobile_route = MobileRoute.new()
		if not _mobile_route.read_route(track_seed, not mobile_render):
			push_error("线路资源缺失或版本不符，已停止加载。")
			set_process(false)
			get_tree().quit.call_deferred(2)
			return
	else:
		push_error("No matching baked route")
		set_process(false)
		get_tree().quit.call_deferred(2)
		return
	if startup:
		await startup.show_stage("正在装配轨道、车辆和沿线景物",72)
	_build_world()
	_sync_blank_scene()
	if not profile.configure(get_viewport(), weather.env, lighting):
		set_process(false)
		set_physics_process(false)
		get_tree().quit.call_deferred(2)
		return
	if _android_boot_guard and render_scale < 1.0 and _android_scale_guard < 2:
		var enhanced := (_android_scale_guard == 0 and bool(_prefs.get("zero_sgsr", true)))
		OS.call("jh_zerofg", 130 if enhanced else 133)
	_apply_quality_settings()
	# Give scaling its own startup window before the first FG allocation.
	if OS.has_feature("android"):
		if OS.has_feature("jh_zero_test") and OS.has_method("jh_zerofg"):
			OS.call("jh_zerofg",101 if bool(_prefs.get("zero_sgsr",true)) else 100)
			if not _android_boot_guard:
				_start_android_fg(_prefs)
	if startup:
		await startup.show_stage("正在加载插件和首页",94)
	_setup_plugins()
	_build_ui()
	if startup:
		await startup.show_stage("首页已就绪",100)
		process_mode = Node.PROCESS_MODE_INHERIT
		startup.queue_free()
	if OS.has_feature("jh_rail_only"): _rail_only.call_deferred()
	if _gpu_probe_requested():
		if _android_boot_guard:
			OS.call("jh_zerofg", 131)
		_run_gpu_probe.call_deferred()
		return
	if _android_boot_guard:
		_confirm_android_boot()
	if args.has("plugin-window"):
		open_plugin_manager_window()
	_mouse_screen_pos = get_viewport().get_mouse_position()
	_last_cam_mode = cam_rig.mode
	if cam_rig.mode == CameraRig.Mode.ORBIT:
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	if capture_mode:
		_capture_running = true
		_run_capture.call_deferred()
	else:
		print("[JHRail] 就绪。毛玻璃首页已打开；进入驾驶后 F8 返回首页，%s/%s 牵引，%s/%s 制动，%s/%s/%s 换向，%s 紧急制动，%s 喇叭，%s 视角，%s 控制中心，%s 暂停/继续，F12 截图。" % [key_bindings.key_name("throttle_up"), key_bindings.key_name("throttle_down"), key_bindings.key_name("brake_up"), key_bindings.key_name("brake_down"), key_bindings.key_name("direction_forward"), key_bindings.key_name("direction_neutral"), key_bindings.key_name("direction_reverse"), key_bindings.key_name("emergency"), key_bindings.key_name("horn"), key_bindings.key_name("camera_cycle"), key_bindings.key_name("control_center"), key_bindings.key_name("pause")])

func _start_android_fg(prefs: Dictionary) -> void:
	var factor := int(prefs.get("zero_factor", 2))
	if factor not in [2, 3, 4]:
		factor = 2
	OS.call("jh_zerofg", 111 if bool(prefs.get("zero_adaptive", false)) else 110)
	OS.call("jh_zerofg", factor if bool(prefs.get("zero_enabled", true)) else 0)

func _confirm_android_boot() -> void:
	for i in 8:
		await RenderingServer.frame_post_draw
	_start_android_fg(JHRailPrefs.load_data())
	var start := Time.get_ticks_msec()
	var frames := 0
	while frames < 60 or Time.get_ticks_msec() - start < 3000:
		await RenderingServer.frame_post_draw
		if _zero_background:
			frames = 0
			start = Time.get_ticks_msec()
		else:
			frames += 1
	OS.call("jh_zerofg", 131)

func _parse_args() -> void:
	var all: Array = []
	all.append_array(OS.get_cmdline_args())
	all.append_array(OS.get_cmdline_user_args())
	for a in all:
		var s := String(a)
		if s.begins_with("--"):
			var body := s.substr(2)
			var eq := body.find("=")
			if eq >= 0:
				args[body.substr(0, eq)] = body.substr(eq + 1)
			else:
				args[body] = "1"
	capture_mode = String(args.get("capture", "0")) == "1"
	capture_dir = String(args.get("capture-dir", CAPTURE_DEFAULT_DIR))
	_prefs = JHRailPrefs.load_data()
	current_route_id = JHCatalog.DEFAULT_ROUTE
	var saved_route := JHCatalog.route_by_id(current_route_id)
	if saved_route.is_empty():
		current_route_id = JHCatalog.DEFAULT_ROUTE
		saved_route = JHCatalog.route_by_id(current_route_id)
	var has_cli_seed := args.has("track-seed")
	track_seed = int(args.get("track-seed", str(saved_route.get("seed", TrackPath.DEFAULT))))
	if has_cli_seed:
		current_route_id = JHCatalog.route_for_seed(track_seed)
	terrain_seed = int(args.get("terrain-seed", str(track_seed + 17)))
	scenery_seed_cli = int(args.get("scenery-seed", "0"))
	initial_weather = String(args.get("weather", "partly_cloudy"))
	initial_time = float(args.get("time", "7.833333"))
	time_scale_override = float(args.get("time-scale", "-1"))
	consist_preset = "solo" if current_route_id == "qingling" else String(args.get("consist", "solo"))
	snow_thickness_cli = int(args.get("snow-thickness", "-1"))
	grass_preset = String(args.get("grass", str(_prefs.get("grass_preset", "low")))).to_lower()
	traffic_count = int(args.get("traffic", "34"))
	if args.has("no-traffic"):
		traffic_count = 0
	pedestrians_enabled = not args.has("no-pedestrians")
	if not GrassField.QUALITIES.has(grass_preset):
		grass_preset = GrassField.DEFAULT_QUALITY
	farmland_quality = String(args.get("farmland", str(_prefs.get("farmland_quality", "low")))).to_lower()
	if not FarmlandField.QUALITIES.has(farmland_quality):
		farmland_quality = "medium"
	demo_no_farmland = args.has("no-farmland")
	demo_house_density = float(args.get("house-density", "-1"))
	demo_fence = args.has("fence")
	# 画质设置（设置页可调，改动即时生效并保存）
	aa_mode = String(_prefs.get("quality_aa", "off")).to_lower()
	if not QUALITY_AA_MODES.has(aa_mode):
		aa_mode = "off"
	render_scale = clampf(float(_prefs.get("render_scale", 0.67)), _min_render_scale(), 1.0)
	quality_post_ssao = bool(_prefs.get("post_ssao", false))
	quality_post_ssr = bool(_prefs.get("post_ssr", false))
	quality_post_glow = bool(_prefs.get("post_glow", true))
	quality_post_volfog = bool(_prefs.get("post_volfog", false))
	motion_shutter = int(_prefs.get("motion_shutter", 120))
	if not JHRailHome.MOTION_SHUTTERS.has(motion_shutter):
		motion_shutter = 120
	motion_persistence = int(_prefs.get("motion_persistence", 12))
	if not JHRailHome.MOTION_PERSISTENCE.has(motion_persistence):
		motion_persistence = 12
	shadow_quality = String(_prefs.get("shadow_quality", "low")).to_lower()
	if not SHADOW_TIERS.has(shadow_quality):
		shadow_quality = "low"
	texture_quality = String(_prefs.get("texture_quality", "low")).to_lower()
	if not TEXTURE_TIERS.has(texture_quality):
		texture_quality = "low"
	object_load_distance = clampf(float(_prefs.get("object_load_distance", 400.0)), 220.0, 900.0)
	if object_load_distance == 250.0: object_load_distance = 400.0
	quality_preset = String(_prefs.get("quality_preset", "low"))
	# Earlier Android low presets stored 50%. Manual scale edits use "custom".
	if OS.has_feature("android") and quality_preset == "low" and is_equal_approx(render_scale, 0.5):
		render_scale = float(QUALITY_PRESETS["low"]["scale"])
	mobile_render = preload("res://src/core/render_profile.gd").mobile_geometry()
	if mobile_render:
		quality_post_volfog = false
		# ZeroFG 测试不限制原生帧率，正式移动版仍按 30 FPS 控制功耗。
		Engine.max_fps = 0 if OS.has_feature("android") and OS.has_feature("jh_zero_test") else 30
	if quality_preset != "custom" and not QUALITY_PRESETS.has(quality_preset):
		quality_preset = "custom"

	# 手机端拿不到命令行参数：桌面录片用的这三项在手机上直接当默认值，桌面端行为不变。
	if mobile_render:
		demo_fence = true
		demo_no_farmland = true
		if demo_house_density < 0.0:
			demo_house_density = 2.0
		# 手机端画质基线（只迁移一次，之后仍以设置页为准）：抗锯齿打到最低档（关闭）、阴影中档。
		if int(_prefs.get("mobile_quality_v", 0)) < 2:
			aa_mode = "off"
			shadow_quality = "medium"
			_prefs["mobile_quality_v"] = 2
			JHRailPrefs.save_patch({"mobile_quality_v": 2, "quality_aa": aa_mode, "shadow_quality": shadow_quality})

## 进入驾驶的起始环境：7:50、云量 0%、风 70%、无雨无雪。
## 命令行显式给了 --time/--weather 时不覆盖，方便录片和测试指定现场。
func _apply_start_environment() -> void:
	if weather_model == null:
		return
	if not args.has("time"):
		weather_model.set_time(7.833333)
	if not args.has("weather"):
		weather_model.snap_to(WeatherModel.Type.PARTLY_CLOUDY)
		weather_model.set_manual("cloud", 0.0)
		weather_model.set_manual("wind", 0.70)
		weather_model.set_manual("rain", 0.0)
		weather_model.set_manual("snow", 0.0)

func _set_start_month() -> void:
	# 先定月份，再判断能不能下雪，首帧太阳位置也与驾驶时一致。
	if args.has("month"):
		weather_model.set_month(int(args["month"]))
	elif initial_weather.to_lower() == "snow" and args.has("weather"):
		weather_model.set_season(WeatherModel.Season.WINTER)
	elif current_route_doc != null:
		weather_model.set_month(current_route_doc.env["month"])
	else:
		weather_model.set_month(9)

func _weather_index(key: String) -> int:
	var idx := WeatherModel.TYPE_KEYS.find(key.to_lower())
	return idx if idx >= 0 else WeatherModel.Type.PARTLY_CLOUDY

func _sync_blank_scene() -> void:
	# 空白文档只用内部基准线建立相机和模拟器，用户铺的轨道独立显示。
	var blank := current_route_id == "blank"
	track_nodes.root.visible = not blank
	train_node.visible = not blank
	signal_system.visible = not blank
	if birds != null: birds.visible = not blank
	if blank:
		cam_rig.enter_free()
		cam_rig.free_pos = Vector3(0,12,26)
		cam_rig.free_agl = 12.0
		cam_rig.free_pitch = -0.47
		cam_rig.free_yaw = 0.0
		cam_rig._apply_free_pose()

# 首页只保留相机和天气引用的空锚点，不加载机车、灯光或音频。
func _bind_empty_train() -> void:
	train_node.sim = train_sim
	train_node.track = track
	train_node.set_process(false)
	train_node.global_transform = track.sample_transform(train_sim.s)

func _bind_driver_lamps() -> void:
	if train_node.vehicle_count() == 0: return
	hud.lamp_changed.connect(train_node.switch_lamp)
	for i in hud.lamps.size():
		train_node.switch_lamp(i, bool(hud.lamps[i]))

var _editor_reference: TrackPath
var _edge_sets: Array = []

func _bind_drive_path(path: TrackPath) -> void:
	track = path
	cam_rig.track = path
	signal_system.reset_for_track(path)
	weather.attach_world(path, train_node, field)

func _reset_player() -> void:
	if _editor_reference != null:
		_bind_drive_path(_editor_reference)
		_editor_reference = null
	_picked_up.clear()
	_branch_run.clear()
	_sim_accum = 0.0
	if train_node.vehicle_count() > 0:
		if hud.lamp_changed.is_connected(train_node.switch_lamp):
			hud.lamp_changed.disconnect(train_node.switch_lamp)
		remove_child(train_node)
		train_node.queue_free()
		train_node = TrainNode.new()
		train_node.name = "Train"
		add_child(train_node)
		cam_rig.train_node = train_node
		weather.attach_world(track, train_node, field)
	train_sim.reset()
	train_sim.set_consist(Consist.new())
	if not track.curve.closed: train_sim.s = _start_m()
	_bind_empty_train()
	signal_system.signalling.player_present = false
	signal_system.set_parked_segments([])
	signal_system.reset_runtime(train_sim.s, 0.0)

var driving_notice := ""

func _report_takeover_failure(reason: String) -> bool:
	driving_notice = reason
	return false

func prepare_driving() -> bool:
	driving_notice = ""
	if train_node.vehicle_count() > 0: return true
	sync_static_vehicles(current_route_doc)
	var records: Array = current_route_doc.scenery.get("vehicles", []) if current_route_doc != null else []
	var chosen := Consist.new()
	if records.is_empty():
		if current_route_id == "blank":
			return _report_takeover_failure("请在线路编辑器的轨道上放置一台机车")
		chosen = Consist.single_ss1("单5700") if current_route_id == "qingling" else Consist.by_preset(consist_preset)
	else:
		# Hidden legacy records do not participate in driving on a built edge.
		for group in _yard_sets + _edge_sets:
			var first := VehicleRegistry.build(Yard.normalized_id(group.rows[0]))
			if first == null or first.used_fallback or first.kind != "powered": continue
			for row in group.rows:
				var spec := VehicleRegistry.build(Yard.normalized_id(row))
				if spec == null or spec.used_fallback:
					return _report_takeover_failure("车辆未加载，请检查插件：" + Yard.normalized_id(row))
				Yard.Info.bind_spec(spec, row)
				spec.raw["yard_reverse"] = row.reverse
				chosen.add(spec)
			var path := vehicle_rail(group.rows[0])
			if path == null: return _report_takeover_failure("编组所在轨道不可用，请在线路编辑器检查")
			if path != track:
				_editor_reference = track
				_bind_drive_path(path)
				_yard_sets = _edge_sets.filter(func(other): return vehicle_rail(other.rows[0]) == path)
			train_sim.s = Yard.station(path, group.rows[0])
			_take_parked_group(group)
			break
	if chosen.vehicles.is_empty():
		var on_track := false
		for record in records:
			if vehicle_rail(record) == null: continue
			on_track = true
			var id := Yard.normalized_id(record)
			var spec := VehicleRegistry.build(id)
			if spec == null or spec.used_fallback:
				return _report_takeover_failure("车辆未加载，请检查插件：" + id)
			if spec.kind == "powered":
				if not _static_cars.values().any(func(node): return node.get_meta("vehicle_id") == record.id):
					return _report_takeover_failure("机车模型未加载，请检查插件：" + id)
				return _report_takeover_failure("机车不在编组首位，请在线路编辑器调整顺序")
		if not on_track: return _report_takeover_failure("车辆所在轨道不可用，请在线路编辑器检查")
		return _report_takeover_failure("只有拖车，请在线路编辑器给编组前端加机车")
	train_sim.set_consist(chosen)
	train_node.setup(train_sim, track)
	train_node.set_process(true)
	train_node.show()
	_bind_driver_lamps()
	cam_rig.handle_consist_changed()
	signal_system.signalling.player_present = true
	signal_system.reset_runtime(train_sim.s, train_sim.train_length_m)
	return true

func _start_m() -> float:
	if current_route_id == "blank": return track.length*0.5
	return track.length*(0.06 if current_route_id=="default" else 0.03)

func _build_world() -> void:
	current_route_doc = JHRailRouteDoc.load_saved(current_route_id)
	grass = GrassField.new()
	grass.name = "GrassField"
	add_child(grass)
	grass.road_mask_query = _road_grass_mask
	_mobile_route.mount(self)
	_build_live_world()

func _build_live_world() -> void:
	snow_field = preload("res://src/weather/snow_accumulation.gd").new()
	snow_field.name = "SnowAccumulation"
	add_child(snow_field)
	snow_field.setup(track, field)
	scenery = SceneryGenerator.new()
	scenery.name = "Scenery"
	add_child(scenery)
	scenery.road_clearance_query = Callable(self, "_road_blocks_scenery")
	train_sim = TrainSim.new(Consist.new())
	driver_controller = DriverController.new()
	driver_controller.setup(train_sim)
	if not track.curve.closed: train_sim.s = _start_m()
	var cls := train_sim.classification()
	print("[train] 车次 %s | 编组: %s | 共 %d 辆: 可动车辆 %d · 拖车 %d | 总重 %.0f t | 长 %.1f m" % [String(cls["train_number_label"]), consist_preset, int(cls["vehicle_count"]), int(cls["motored_count"]), int(cls["trailer_count"]), float(cls["total_mass_t"]), float(cls["train_length_m"])])
	train_node = TrainNode.new()
	train_node.name = "Train"
	add_child(train_node)
	_bind_empty_train()
	sync_static_vehicles(current_route_doc)

	signal_system = SignalSystem.new()
	signal_system.name = "SignalSystem"
	add_child(signal_system)
	signal_system.setup(track)
	signal_system.signalling.player_present = false
	if current_route_doc != null: signal_system.apply_layout(current_route_doc.signal_layout)
	signal_system.reset_runtime(train_sim.s, train_sim.train_length_m)

	var wseed := int(args.get("weather-seed", "20261215"))
	weather_model = WeatherModel.new(wseed, initial_time)
	weather_model.set_calendar(_route_calendar())
	_set_start_month()
	if time_scale_override >= 0.0:
		weather_model.time_scale = time_scale_override
	weather_model.snap_to(_weather_index(initial_weather))
	if snow_thickness_cli >= 0:
		weather_model.set_snow_thickness_level(snow_thickness_cli)
	weather = WeatherSystem.new()
	if args.has("weather-seed"):
		weather.climate = WeatherSystem.Climate.new(wseed)
	# 开关必须在 setup 前落定：FogVolume 与云合成器都在 _build 里一次成型。
	weather.volumetric_allowed = not mobile_render
	weather.clouds_runtime_switch = not mobile_render
	weather.mobile_clouds = mobile_render
	weather.name = "Weather"
	add_child(weather)
	weather.setup(weather_model)
	weather.attach_world(track, train_node, field)
	_apply_start_environment()

	cam_rig = CameraRig.new()
	cam_rig.name = "CameraRig"
	add_child(cam_rig)
	cam_rig.setup(train_node, track)
	cam_rig.ground_height = Callable(self, "_ground_height_at")
	cam_rig.ground_open = Callable(self, "_ground_open_at")

	birds = BirdSystem.new()
	birds.name = "Birds"
	add_child(birds)
	birds.setup(track, field, _bird_seed(), not capture_mode, int(weather_model.season))

	if pedestrians_enabled:
		pedestrians = PedestrianSystem.new()
		pedestrians.name = "Pedestrians"
		add_child(pedestrians)
		pedestrians.setup(field, city_system, scenery, _pedestrian_seed(), PedestrianSystem.DEFAULT_AGENTS)

func _bird_seed() -> int:
	return int(hash("jhrail-birds-%d" % track_seed) & 0x7fffffff) + 1

func _pedestrian_seed() -> int:
	return int(hash("jhrail-pedestrians-%d" % track_seed) & 0x7fffffff) + 1

func _setup_plugins() -> void:
	plugin_api = PluginAPI.new()
	plugin_api.view_host = self
	plugin_api.scenery = scenery
	plugin_api.grass = grass
	plugin_api.weather_model = weather_model
	plugin_api.train_sim = train_sim
	plugins = PluginManager.new()
	plugins.name = "PluginManager"
	add_child(plugins)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://plugins"))
	plugins.setup(PackedStringArray(["res://plugins", "user://plugins"]), "user://plugins.json", plugin_api)
	_load_scenery_config()
	plugins.scan_and_activate()
	# Activation emits changed; the initial scene is attached exactly once below.
	plugins.changed.connect(_on_plugins_changed)
	_apply_flora_region(_resolve_flora_region())
	_mobile_route.bind_scenery(self)

func _route_calendar() -> WeatherModel.Calendar:
	if current_route_doc != null and current_route_doc.route_id == current_route_id:
		return current_route_doc.calendar()
	var route := JHCatalog.route_by_id(current_route_id)
	return WeatherModel.Calendar.new(String(route.get("climate_region", WeatherModel.Calendar.BASE)), route.get("latitude"), route.get("longitude"))

func _resolve_flora_region() -> String:
	var explicit := String(args.get("flora-region", "")).strip_edges().to_lower()
	if explicit != "":
		return explicit
	# 插件只有四套群落；华中的物候独立，群落仍沿用原来默认的北方素材。
	var region := _route_calendar().region
	return "north_china" if region == WeatherModel.Calendar.BASE else region

## 农田稻作区划：华南/西南双季稻，其余（京沪等）华北一季稻；可用 --farmland-region=south 覆盖。
func _farmland_region() -> String:
	var explicit := String(args.get("farmland-region", "")).strip_edges().to_lower()
	if explicit != "":
		return explicit
	var fr := _resolve_flora_region()
	return "south" if (fr == "south_china" or fr == "southwest") else "north"

func _regional_flora_instance():
	if plugins == null:
		return null
	# 插件记录按 plugin.json 的 10 位 ID 索引，不能用目录名作字典键。
	for rec_v in plugins.plugins.values():
		var rec: Dictionary = rec_v
		var dir := String(rec.get("dir", "")).trim_suffix("/")
		if dir.get_file() != "regional_flora" or not bool(rec.get("enabled", false)):
			continue
		var inst = rec.get("instance")
		if inst != null and is_instance_valid(inst):
			return inst
	return null

func _set_flora_month(month: int) -> void:
	var inst = _regional_flora_instance()
	if inst != null and inst.has_method("set_month"):
		inst.call("set_month", month, weather_model.calendar if weather_model != null else null)

func _apply_flora_region(region: String) -> void:
	var rid := region.strip_edges().to_lower()
	var inst = _regional_flora_instance()
	if inst != null and inst.has_method("set_region") and bool(inst.call("set_region", rid)):
		flora_region = rid
		_set_flora_month(int(weather_model.month) if weather_model != null else 7)
		return
	flora_region = ""
	if scenery != null and is_instance_valid(scenery):
		scenery.set_active_region("")
	if grass != null and is_instance_valid(grass):
		grass.set_regional_mix("", [])
	if rid != "":
		print("[flora] regional_flora 未启用，保持全局植被")

func _load_scenery_config(use_saved: bool = true) -> void:
	scenery_overrides = {"density": 1.0, "manual": []}
	config_seed = 0
	var path := "res://config/scenery.json"
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		var cfg: Dictionary = parsed
		config_seed = int(cfg.get("seed", 0))
		scenery_overrides["density"] = float(cfg.get("density", 1.0))
		if cfg.get("manual", []) is Array:
			scenery_overrides["manual"] = cfg["manual"]
	if _prefs.has("scenery_density"):
		scenery_overrides["density"] = clampf(float(_prefs["scenery_density"]), 0.4, 1.6)
	# 线路文档里的自动散布参数与永久禁植区：开局就生效，不必等用户打开编辑页。
	var saved_doc := JHRailRouteDoc.load_saved(current_route_id) if use_saved else null
	if saved_doc != null:
		_apply_editor_scenery_overrides(saved_doc)
		if current_route_doc == null:
			current_route_doc = saved_doc

	if demo_house_density >= 0.0:
		# 临时：把原农田带改由房屋占据，房屋密度可调到 2.5 上限。
		scenery_overrides["house_density"] = clampf(demo_house_density, 0.0, 2.5)
		print("[demo] 房屋密度 ×%.2f（临时覆盖）" % float(scenery_overrides["house_density"]))

func _choose_scenery_seed() -> int:
	if scenery_seed_cli != 0:
		return scenery_seed_cli
	if config_seed != 0:
		return config_seed
	return int(hash("jhrail-route-scenery-%d" % track_seed) & 0x7fffffff)

func _build_roads() -> void:
	if road_system != null and is_instance_valid(road_system):
		road_system.queue_free()
	road_system = RoadSystem.new()
	road_system.name = "Roads"
	add_child(road_system)
	var traffic_seed := int(args.get("traffic-seed", str(track_seed + 31)))
	road_system.setup(field, traffic_count, traffic_seed)

func _road_blocks_scenery(x: float, z: float, clearance: float = 0.0) -> bool:
	if current_route_id == "qingling" and _reserved_line(x,z,clearance):
		return true
	if road_system != null and is_instance_valid(road_system) and road_system.traffic_block_at(x, z, clearance):
		return true
	if city_system != null and is_instance_valid(city_system) and city_system.blocks_scenery(x, z, clearance):
		return true
	return farmland != null and is_instance_valid(farmland) and farmland.block_scenery_at(x, z, clearance)

func _road_mask_only(x: float, z: float) -> float:
	if not field.in_bounds(x,z): return 0.0
	if current_route_id == "blank": return 1.0
	if current_route_id=="default" and preload("res://src/core/default_route.gd").reserved(x,z): return 0.0
	if current_route_id == "qingling" and _reserved_line(x,z,0):
		return 0.0
	var m := 1.0
	if road_system != null and is_instance_valid(road_system):
		m = road_system.grass_mask_at(x, z)
	if city_system != null and is_instance_valid(city_system):
		m *= city_system.grass_mask_at(x, z)
	return m

func _road_grass_mask(x: float, z: float) -> float:
	var m := _road_mask_only(x, z)
	if farmland != null and is_instance_valid(farmland):
		m *= farmland.grass_mask_at(x, z)
	return m

func _refresh_slope_protection() -> void:
	if slope_protection == null or not is_instance_valid(slope_protection):
		return
	slope_protection.setup(track, field)
	var st := slope_protection.get_stats()
	if int(st["triangles"]) > 0:
		print("[slope] 拱形骨架植草护坡：%d 跨 / %d 段 / %d 三角形 / 切坡长 %.0f m" % [int(st["bays"]), int(st["runs"]), int(st["triangles"]), float(st["cut_length"])])

func _pads_equal(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		var pa: Dictionary = a[i] if a[i] is Dictionary else {}
		var pb: Dictionary = b[i] if b[i] is Dictionary else {}
		for k in ["x", "z", "y", "radius", "blend"]:
			if absf(float(pa.get(k, 0.0)) - float(pb.get(k, 0.0))) > 0.015:
				return false
	return true

func _rebuild_rural_utilities(scenery_seed: int) -> void:
	if rural_utilities == null or not is_instance_valid(rural_utilities):
		return
	if track == null or field == null or road_system == null or not is_instance_valid(road_system):
		return
	rural_utilities.build(track, field, road_system.network, city_system, farmland, scenery, scenery_seed)
	if weather_model != null:
		rural_utilities.update_weather(weather_model.wetness, weather_model.frost)
		var d := clampf(1.0 - weather_model.daylight(weather_model.time_hours) * 1.2, 0.0, 1.0)
		_update_utility_night(d)

func _update_utility_night(darkness: float) -> void:
	var cp := Vector3.ZERO
	var vcam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if vcam != null and is_instance_valid(vcam):
		cp = vcam.global_position
	elif cam_rig != null and cam_rig.cam != null and is_instance_valid(cam_rig.cam):
		cp = cam_rig.cam.global_position
	elif train_node != null and is_instance_valid(train_node):
		cp = train_node.global_position + Vector3(0.0, 8.0, 0.0)
	if city_system != null and is_instance_valid(city_system):
		city_system.update_night(darkness, cp)
	if rural_utilities != null and is_instance_valid(rural_utilities):
		rural_utilities.update_night(darkness, cp)

func _on_plugins_changed() -> void:
	if hud != null:
		hud.refresh_plugins()

func open_plugin_manager_window() -> void:
	if plugin_window == null:
		plugin_window = JHRailPluginManagerWindow.new()
		plugin_window.name = "PluginManagerWindow"
		add_child(plugin_window)
		plugin_window.setup(plugins, gui_mods, self)
	# 手机端没有子窗口，直接画在当前视口里（用户 2026-12-28）。
	if mobile_render or not DisplayServer.has_feature(DisplayServer.FEATURE_SUBWINDOWS):
		plugin_window.embed_into(self)
	else:
		plugin_window.open_window()

func _build_ui() -> void:
	key_bindings = JHRailKeyBindings.new()
	_setup_voice()
	hud = JHRailHUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.driver_sim = train_sim
	_bind_driver_lamps()
	hud.setup(plugins)
	hud.attach_key_bindings(key_bindings)
	hud.attach_weather_model(weather_model)
	hud.route_requested.connect(_on_route_requested)
	hud.scenery_density_changed.connect(_on_scenery_density_changed)
	hud.camera_cycle_requested.connect(_on_camera_cycle_requested)
	hud.train_reset_requested.connect(_on_train_reset_requested)
	hud.yz22_requested.connect(_add_yz22)
	hud.pause_toggle_requested.connect(toggle_pause)
	hud.horn_requested.connect(_on_horn_requested)
	hud.emergency_pressed.connect(_on_emergency_pressed)
	hud.signal_manual_occupancy_toggled.connect(_on_signal_manual_occupancy_toggled)
	hud.signal_lamp_fault_toggled.connect(_on_signal_lamp_fault_toggled)
	hud.signal_quick_test_requested.connect(_on_signal_quick_test_requested)
	hud.signal_trip_ack_requested.connect(_ack_signal_trip_requested)
	hud.home_page_requested.connect(_on_home_page_requested)
	hud.quality_requested.connect(_on_drive_quality)
	hud.plugin_window_requested.connect(open_plugin_manager_window)
	gui_mods = JHRailGuiModManager.new()
	gui_mods.name = "GuiModManager"
	add_child(gui_mods)
	gui_mods.setup(PackedStringArray(["res://plugins/gui_mods", "user://gui_mods"]), hud.get_gui_mod_context(), "user://gui_mods.json")
	hud.attach_gui_mods(gui_mods)
	gui_mods.scan_and_attach()
	if capture_mode and args.has("capture-mods"):
		gui_mods.save_enabled = false
		for mid in gui_mods.load_order:
			if bool(gui_mods.mods[mid]["enabled"]):
				gui_mods.set_enabled(String(mid), false)
	# 默认即为绕车自由旋转视角；不再从旧偏好恢复视角模式。
	hud.set_route_info(_route_info())
	var st := scenery.get_stats()
	hud.set_scenery_info(current_scenery_seed, float(scenery_overrides.get("density", 1.0)), int(st["total_instances"]), int(st["active_instances"]))
	hud.set_camera_mode(cam_rig.mode)
	hud.set_camera_focus(cam_rig.get_focus_info())
	hud.update_hud(_hud_data())
	_setup_home()
	_setup_editors()

func _on_drive_quality() -> void:
	if home == null or home.is_open():
		return
	_reset_camera_pointer()
	_touch_points.clear()
	_touch_previous.clear()
	_clear_coupler_hover()
	home.open_drive_quality()

func _on_home_page_requested(page_id: String) -> void:
	if page_id == "plugins":
		open_plugin_manager_window()
		return
	if home == null:
		return
	_clear_coupler_hover()
	home.open_home()
	if page_id != "":
		home.show_page(page_id)

func _setup_home() -> void:
	# 毛玻璃首页独立挂在旧 HUD 之外；旧 --capture 流程与 headless 测试默认不显示首页。
	if plugin_window == null:
		plugin_window = JHRailPluginManagerWindow.new()
		plugin_window.name = "PluginManagerWindow"
		add_child(plugin_window)
		plugin_window.setup(plugins, gui_mods, self)
	home = JHRailHome.new()
	home.name = "Home"
	add_child(home)
	home.setup(self)
	if capture_mode or DisplayServer.get_name() == "headless":
		home.close_home()
	else:
		home.open_home()
		_show_splash()

func _show_splash() -> void:
	if splash != null and is_instance_valid(splash):
		return
	splash = JHRailSplash.new()
	splash.name = "Splash"
	add_child(splash)
	splash.finished.connect(_on_splash_finished)

func _on_splash_finished() -> void:
	splash = null

func _route_info() -> Dictionary:
	var preset := JHCatalog.route_by_id(current_route_id)
	var doc := current_route_doc if current_route_doc != null and String(current_route_doc.route_id) == current_route_id else null
	var stats: Dictionary = track_nodes.get("stats", {}) if track_nodes != null else {}
	var ident: Dictionary = route_identity(current_route_id)
	return {
		"route_id": current_route_id,
		"diagram_track": track,
		"stations": track_nodes.get("stations", []),
		"code": String(ident.get("code", "")),
		"name": String(ident.get("name", "自建线路")),
		"year": String(ident.get("year", "——")),
		"tagline": String(ident.get("tagline", "")),
		"accent": String(doc.accent) if doc != null else String(preset.get("accent", "vermilion")),
		"surface_type": String(doc.ground.get("surface_type", "meadow")) if doc != null else (String(field.surface_type) if field != null else "meadow"),
		"seed": track_seed,
		"length": track.length,
		"min_radius": track.min_radius,
		"max_cant_deg": rad_to_deg(track.max_cant),
		"sleepers": int(stats.get("sleepers", 0)),
		"masts": int(stats.get("masts", 0)),
		"scenery_seed": current_scenery_seed,
		"density": float(scenery_overrides.get("density", 1.0)),
		"track_len": track.length,
	}

func _on_route_requested(route_id: String, seed_value: int) -> void:
	request_route_switch(route_id, seed_value)

## 线路身份（名称 / 代号 / 年份 / 标语）：自建线路存在线路存档里，内置线路存在 prefs 的覆盖表里。
## 首页线路卡片上的「信息」按钮改的就是这一份。
func route_identity(route_id: String) -> Dictionary:
	var preset := JHCatalog.route_by_id(route_id)
	var out := {
		"name": String(preset.get("name", "自建线路")),
		"code": String(preset.get("code", "")),
		"year": String(preset.get("year", "——")),
		"tagline": String(preset.get("tagline", "")),
	}
	var saved := JHRailRouteDoc.load_saved(route_id)
	if saved != null:
		out = {"name": saved.name, "code": saved.code, "year": saved.year, "tagline": saved.tagline}
	elif route_id == "blank":
		# 自建线路没有代号就是没有，不要显示目录里的占位 "EDIT"。
		out["code"] = ""
	var overrides = JHRailPrefs.load_data().get("route_identity", {})
	if overrides is Dictionary and (overrides as Dictionary).has(route_id) and overrides[route_id] is Dictionary:
		var ov: Dictionary = overrides[route_id]
		for key in ["name", "code", "year", "tagline"]:
			if ov.has(key):
				out[key] = String(ov[key])
	return out

func set_route_identity(route_id: String, data: Dictionary) -> bool:
	if route_id.is_empty():
		return false
	var saved := JHRailRouteDoc.load_saved(route_id)
	if saved != null:
		if data.has("name"):
			var nm := String(data["name"]).strip_edges()
			if nm != "":
				saved.name = nm
		if data.has("code"):
			saved.set_code(String(data["code"]))
		if data.has("year"):
			saved.year = String(data["year"])
		if data.has("tagline"):
			saved.tagline = String(data["tagline"])
		if saved.save_to_disk().is_empty():
			return false
		if current_route_doc != null and String(current_route_doc.storage_id) == route_id:
			current_route_doc = saved
		return true
	var overrides: Dictionary = {}
	var raw = JHRailPrefs.load_data().get("route_identity", {})
	if raw is Dictionary:
		overrides = (raw as Dictionary).duplicate(true)
	overrides[route_id] = {
		"name": String(data.get("name", "")),
		"code": String(data.get("code", "")),
		"year": String(data.get("year", "")),
		"tagline": String(data.get("tagline", "")),
	}
	JHRailPrefs.save_patch({"route_identity": overrides})
	return true

func select_saved_line(key: String) -> bool:
	var saved := JHRailRouteDoc.load_saved(key)
	if saved == null or saved.route_id != "blank": return false
	if not restore_editor_state(saved): return false
	apply_editor_environment(saved.env,saved.calendar())
	return true

## 这条线路现在是不是装在世界里：内置线路看 current_route_id，自建线路看存档 ID。
func is_line_loaded(key: String) -> bool:
	if key.is_empty():
		return false
	if key == current_route_id:
		return true
	return current_route_doc != null and String(current_route_doc.storage_id) == key

## 用当前画面生成线路缩略图（引擎内渲染出图，不抓桌面窗口）。
## 首页正在显示时先把它藏起来两帧，取到的是线路本身而不是磨砂背景。
func capture_route_thumb(route_id: String) -> bool:
	if not is_line_loaded(route_id):
		return false
	var home_was_visible := home != null and home.root != null and home.root.visible
	if home_was_visible:
		home.root.visible = false
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if home_was_visible and home != null and home.root != null:
		home.root.visible = true
	if img == null:
		return false
	return JHRailRouteDoc.store_thumb_image(route_id, img)

## 删除自建线路存档。删的是正在跑的线路时先切回默认线路，切不回去就中止，避免运行中的线路指向空存档。
func delete_saved_line(key: String) -> bool:
	key = key.strip_edges()
	if key.is_empty() or not JHRailRouteDoc.has_saved(key):
		return false
	var was_running: bool = current_route_doc != null and String(current_route_doc.storage_id) == key
	if was_running:
		var fallback := String(JHCatalog.DEFAULT_ROUTE)
		_apply_route_choice(fallback, int(JHCatalog.route_by_id(fallback).get("seed", 0)))
		if current_route_doc != null and String(current_route_doc.storage_id) == key:
			if hud != null:
				hud.show_toast("该线路仍在运行，删除已中止", "error")
			return false
	if not JHRailRouteDoc.delete_saved(key):
		if hud != null:
			hud.show_toast("删除线路失败：存档未能移入回收目录", "error")
		return false
	return true

func open_blank_line(key: String) -> void:
	var line := JHRailRouteDoc.load_saved(key) if not key.is_empty() else JHRailRouteDoc.from_catalog(JHCatalog.route_by_id("blank"), null)
	if line == null or line.route_id != "blank":
		hud.show_toast("线路存档无法读取", "error")
		return
	_apply_route_choice("blank", TrackPath.BLANK, line)
	if current_route_doc != line: return
	if key.is_empty():
		line.control_points = track.control_points_xz()
	open_route_editor("railway")
	_restore_editor_layers()

func restore_editor_state(restored: JHRailRouteDoc) -> bool:
	_apply_route_choice(restored.route_id, int(JHCatalog.route_by_id(restored.route_id).seed), restored)
	if current_route_doc != restored: return false
	_restore_editor_layers()
	return true

func _restore_editor_layers() -> void:
	field.apply_terrain_params(current_route_doc.terrain_params())
	if current_route_id == "blank" and current_route_doc.ground.coverage != JHRailRouteDoc.Footprint.starter():
		refresh_ground_coverage(current_route_doc)
	else:
		refresh_route_water()
	sync_rail_links(current_route_doc)
	sync_props(current_route_doc, true)
	refresh_ground_paint()
	_apply_vegetation_doc(current_route_doc)

func _apply_route_choice(route_id: String, seed_value: int, editing: JHRailRouteDoc = null) -> void:
	if track == null or field == null:
		return
	var next_route: MobileRoute
	var target_id := route_id if route_id != "" else JHCatalog.route_for_seed(seed_value)
	if not MobileRoute.applies(self, target_id, seed_value):
		push_error("No matching baked route")
		return
	else:
		next_route = MobileRoute.new()
		if not next_route.read_route(seed_value, not mobile_render):
			push_error("无法读取线路成品，保留当前线路。")
			if hud != null:
				hud.show_toast("线路成品不可用", "error")
			return
	if _mobile_route != null:
		_mobile_route.release(scenery)
	_editor_reference = null
	_mobile_route = next_route
	if current_route_id == "blank" and target_id != "blank": cam_rig.set_mode(CameraRig.Mode.ORBIT)
	current_route_id = target_id
	current_route_doc = editing if editing != null else JHRailRouteDoc.load_saved(current_route_id)
	weather_model.set_calendar(_route_calendar())
	track_seed = seed_value
	terrain_seed = seed_value + 17
	var t0 := Time.get_ticks_msec()
	if track_nodes.has("root") and is_instance_valid(track_nodes["root"]):
		(track_nodes["root"] as Node).queue_free()
	if terrain != null and is_instance_valid(terrain):
		terrain.queue_free()
	if _mobile_route != null:
		for old in [road_system, slope_protection, rural_utilities, tunnels, city_system]:
			if is_instance_valid(old):
				old.queue_free()
		city_system = null
		_load_scenery_config(editing == null)
		if editing != null: _apply_editor_scenery_overrides(editing)
		_mobile_route.mount(self)
	for old_link in _rail_links.values():
		old_link.hide()
		old_link.queue_free()
	_rail_links.clear()
	sync_rail_links(current_route_doc)
	_reset_route_runtime(t0)

func _reset_route_runtime(t0: int) -> void:
	if snow_field != null:
		snow_field.reset_for_track(track, field)
	_emergency_latched = false
	_emergency_moved = false
	if not track.curve.closed and track_nodes.has("stream"): track_nodes.stream.restart()
	_reset_player()
	sync_static_vehicles(current_route_doc)
	if remote_trains != null:
		remote_trains.clear_all()
		remote_trains.attach(track)
	if voice_link != null and voice_link.is_online():
		# 换线后本机线路指纹已经变了，继续待在房里就是"线路不一致"。
		voice_link.disconnect_user()
		print("[voice] 切换线路，已退出联机房间")
		if hud != null:
			hud.show_toast("切换线路后已退出联机房间，请重新进房", "warning")
	if signal_system != null:
		signal_system.reset_for_track(track)
		signal_system.signalling.player_present = false
		signal_system.set_parked_segments([])
		signal_system.reset_runtime(train_sim.s, train_sim.train_length_m)
	weather.attach_world(track, train_node, field)
	if birds != null and is_instance_valid(birds):
		birds.set_capture_ui_hidden(capture_mode)
		birds.setup(track, field, _bird_seed(), not capture_mode, int(weather_model.season))
	if pedestrians != null and is_instance_valid(pedestrians):
		pedestrians.setup(field, city_system, scenery, _pedestrian_seed(), PedestrianSystem.DEFAULT_AGENTS)
	cam_rig.track = track
	cam_rig.set_mode(cam_rig.mode)
	_sync_blank_scene()
	_apply_wetness(weather_model.wetness, weather_model.snow_cover, weather_model.frost)
	_apply_flora_region(_resolve_flora_region())
	_mobile_route.bind_scenery(self)
	JHRailPrefs.save_patch({"route_id": current_route_id,"test_route_revision":JHCatalog.DEFAULT_ROUTE})
	if hud != null:
		hud.set_route_info(_route_info())
		var st := scenery.get_stats()
		hud.set_scenery_info(current_scenery_seed, float(scenery_overrides.get("density", 1.0)), int(st["total_instances"]), int(st["active_instances"]))
		hud.show_toast("已切换线路：" + String(_route_info()["name"]), "success")
	print("[world] 切换线路 %s | 长 %.1f m | Rmin %.1f m | 用时 %.2fs" % [current_route_id, track.length, track.min_radius, float(Time.get_ticks_msec() - t0) / 1000.0])

func _on_scenery_density_changed(value: float) -> void:
	var d := clampf(snappedf(value, 0.05), 0.4, 1.6)
	scenery_overrides["density"] = d
	JHRailPrefs.save_patch({"scenery_density": d})
	if hud != null:
		var st := scenery.get_stats()
		hud.set_scenery_info(current_scenery_seed, d, int(st["total_instances"]), int(st["active_instances"]))

func _set_grass_preset(p_name: String) -> void:
	if not GrassField.QUALITIES.has(p_name):
		return
	grass_preset = p_name
	quality_preset = "custom"
	_prefs["grass_preset"] = p_name
	_prefs["quality_preset"] = "custom"
	JHRailPrefs.save_patch({"grass_preset": p_name, "quality_preset": "custom"})
	if grass == null:
		return
	grass.set_quality(p_name)
	grass.set_load_radius(_lod_grass_radius())
	var gs := grass.get_stats()
	print("[grass] 密度档 → %s | 半径 %.0f m | 密度 %.0f 根/m² ×%.2f" % [p_name, float(gs["radius"]), float(gs["density"]), float(gs["density_scale"])])
	if hud != null:
		hud.show_toast("草地密度档：%s（F1 关 / F2 低 / F3 中 / F4 高 / F5 极高）" % p_name, "info")

# ---------------------------------------------------------------- 画质设置
func _apply_aa_mode(mode: String) -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var samples := Viewport.MSAA_DISABLED
	var screen := Viewport.SCREEN_SPACE_AA_DISABLED
	match mode:
		"msaa2": samples = Viewport.MSAA_2X
		"msaa4": samples = Viewport.MSAA_4X
		"msaa8": samples = Viewport.MSAA_8X
		"fxaa": screen = Viewport.SCREEN_SPACE_AA_FXAA
		"smaa": screen = Viewport.SCREEN_SPACE_AA_SMAA
	# Release temporal history before allocating multisample buffers, and vice versa.
	if vp.use_taa and mode != "taa":
		vp.use_taa = false
	if vp.msaa_3d != samples:
		vp.msaa_3d = samples
	if vp.screen_space_aa != screen:
		vp.screen_space_aa = screen
	if mode == "taa" and not vp.use_taa:
		vp.use_taa = true

## 全局 LOD 派生量：草地近景半径与农田近/中景 LOD 都只由 object_load_distance 决定。
func _lod_grass_radius() -> float:
	var r := clampf(roundf(object_load_distance * 0.14), 28.0, 150.0)
	# 手机端草量减半：草的顶点着色与片元填充是第二大头。
	return r * 0.6 if mobile_render else r

func _lod_farmland_near() -> float:
	return FarmlandField.global_radii(object_load_distance).x

func _lod_farmland_mid() -> float:
	return FarmlandField.global_radii(object_load_distance).y

func _apply_lod_targets() -> void:
	if cam_rig != null and cam_rig.cam != null: cam_rig.cam.far = object_load_distance
	if weather != null: weather.set_view_distance(object_load_distance)
	if scenery != null:
		scenery.set_load_distance(object_load_distance)
	if grass != null:
		grass.set_load_radius(_lod_grass_radius())
	if farmland != null:
		farmland.set_lod_radii(_lod_farmland_near(), _lod_farmland_mid())
	var vp := get_viewport()
	if vp != null:
		# 网格 LOD 阈值随全局 LOD 联动：视距越短，切低模越积极。
		vp.mesh_lod_threshold = clampf(376.0 / maxf(object_load_distance, 1.0), 0.30, 2.0)

func _apply_shadow_quality() -> void:
	# 手机端阴影默认且最低就是「中」（用户 2026-12-28）：旧存档/预设写下的 low 一律抬到 medium，off 仍可手动关。
	var q := shadow_quality
	if mobile_render and q == "low":
		q = "medium"
	var tier: Dictionary = SHADOW_TIERS.get(q, SHADOW_TIERS["medium"])
	if mobile_render:
		tier = SHADOW_TIERS_MOBILE.get(q, SHADOW_TIERS_MOBILE["medium"])
	var on := shadow_quality != "off"
	if weather != null and weather.sun != null:
		weather.sun.shadow_enabled = on
		if on:
			weather.set_shadow_max_distance(float(tier["max_distance"]))
			weather.sun.shadow_contact_shadows_allow = bool(tier["contact"])
			if mobile_render:
				# 小图集下掠射光会让车侧自阴影露出斜纹。沿法线偏移并收窄过滤范围，
				# 保留窗框、百叶的投影，不增加图集尺寸或采样档位。
				weather.sun.shadow_normal_bias = 1.25
				weather.sun.shadow_blur = 0.85 if q == "high" else 0.38
	var vp := get_viewport()
	if vp != null:
		vp.positional_shadow_atlas_size = int(tier["pos"])
	if not on:
		return
	RenderingServer.directional_shadow_atlas_set_size(int(tier["atlas"]), false)
	RenderingServer.directional_soft_shadow_filter_set_quality(int(tier["soft"]))

func _apply_texture_quality() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	vp.texture_mipmap_bias = float(TEXTURE_TIERS.get(texture_quality, 0.5))

func _save_quality_prefs() -> void:
	_prefs["quality_preset"] = quality_preset
	_prefs["quality_aa"] = aa_mode
	_prefs["render_scale"] = render_scale
	_prefs["post_ssao"] = quality_post_ssao
	_prefs["post_ssr"] = quality_post_ssr
	_prefs["post_glow"] = quality_post_glow
	_prefs["post_volfog"] = quality_post_volfog
	_prefs["shadow_quality"] = shadow_quality
	_prefs["texture_quality"] = texture_quality
	_prefs["grass_preset"] = grass_preset
	_prefs["farmland_quality"] = farmland_quality
	_prefs["object_load_distance"] = object_load_distance
	JHRailPrefs.save_patch({
		"quality_preset": quality_preset, "quality_aa": aa_mode, "render_scale": render_scale,
		"post_ssao": quality_post_ssao, "post_ssr": quality_post_ssr,
		"post_glow": quality_post_glow, "post_volfog": quality_post_volfog,
		"shadow_quality": shadow_quality, "texture_quality": texture_quality,
		"grass_preset": grass_preset, "farmland_quality": farmland_quality,
		"object_load_distance": object_load_distance,
	})

func set_hybrid_rt(value: bool) -> void:
	var effect := get_viewport().get_meta("jh_hybrid", null) as CompositorEffect
	if effect == null:
		return
	effect.enabled = value
	JHRailPrefs.save_patch({"rtx": value})

func set_fsr(enabled: bool) -> void:
	if not fsr_available or enabled == fsr_active:
		return
	fsr_active = enabled
	_apply_upscaling()
	JHRailPrefs.save_patch({"fsr": fsr_active})

func set_frame_stats(enabled: bool) -> void:
	if not OS.has_feature("android"):
		return
	_set_frame_overlay(enabled)
	JHRailPrefs.save_patch({"frame_stats": enabled})

func _set_frame_overlay(enabled: bool) -> void:
	frame_stats = enabled
	_stats_last_us = 0
	_stats_sum_us = 0
	_stats_times.clear()
	if enabled and _stats_label == null:
		var layer := CanvasLayer.new()
		layer.name = "FrameStats"
		layer.layer = 120
		add_child(layer)
		_stats_label = Label.new()
		_stats_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_stats_label.add_theme_font_size_override("font_size", 15)
		_stats_label.add_theme_constant_override("outline_size", 5)
		_stats_label.add_theme_color_override("font_outline_color", Color.BLACK)
		layer.add_child(_stats_label)
		_stats_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		_stats_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_stats_label.position.y = 10
	if _stats_label != null:
		_stats_label.visible = enabled
		_stats_label.text = "FPS …"

func _sample_frame(now_us: int) -> void:
	var elapsed := now_us - _stats_last_us
	var first := _stats_last_us == 0
	_stats_last_us = now_us
	if first or elapsed <= 0:
		return
	_stats_times.append(elapsed)
	_stats_sum_us += elapsed
	if _stats_sum_us < 1000000:
		return
	_stats_times.sort()
	var n := _stats_times.size()
	var avg := float(_stats_sum_us) / n
	var p95 := _stats_times[ceili(n * 0.95) - 1]
	# _stats_label.text = "%.1f FPS   %.1f ms   P95 %.1f ms" % [1000000.0 / avg, avg / 1000.0, p95 / 1000.0]
	# if OS.has_feature("jh_auto_pacing"):
	# 	var cap_text := "OFF" if Engine.max_fps == 0 else str(Engine.max_fps)
	# 	_stats_label.text += "   CAP %s · SW %d" % [cap_text, int(ProjectSettings.get_setting_with_override("display/window/frame_pacing/android/swappy_mode"))]
	# if OS.has_feature("android") and OS.has_feature("jh_zero_test") and OS.has_method("jh_zerofg"):
	# 	var fg := str(OS.call("jh_zerofg",-1))
	# 	if fg != "0|关":
	# 		_stats_label.text += "\nAI 插帧 " + (fg.get_slice("|",1) if "|" in fg else fg)
	# 	var sr := str(OS.call("jh_zerofg",-4))
	# 	if not sr.is_empty():
	# 		_stats_label.text += "\n" + sr.replace("SGSR: bypass","SGSR 未放大")
	if OS.has_feature("android") and OS.has_feature("jh_zero_test"):
		_stats_label.text = "%.1f FPS" % (1000000.0 / avg)
		if OS.has_method("jh_zerofg"):
			var sizes := str(OS.call("jh_zerofg",-4)).trim_prefix("SGSR 3D ").split(" → ")
			if sizes.size()==2:
				_stats_label.text += "   %s ← %s" % [sizes[1],sizes[0]]
	else:
		_stats_label.text = "%.1f FPS   %.1f ms   P95 %.1f ms" % [1000000.0 / avg, avg / 1000.0, p95 / 1000.0]
		if OS.has_feature("jh_auto_pacing"):
			var cap_text := "OFF" if Engine.max_fps == 0 else str(Engine.max_fps)
			_stats_label.text += "   CAP %s · SW %d" % [cap_text, int(ProjectSettings.get_setting_with_override("display/window/frame_pacing/android/swappy_mode"))]
	_stats_sum_us = 0
	_stats_times.clear()

func _apply_upscaling() -> void:
	var vp := get_viewport()
	if vp == null or dlss_active:
		return
	if fsr_active:
		_apply_aa_mode("off")
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		vp.scaling_3d_scale = 0.67
		return
	if fsr_available and vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	_apply_aa_mode(aa_mode)
	vp.scaling_3d_scale = 1.0 if _android_scale_guard == 2 else clampf(render_scale, _min_render_scale(), 1.0)

func _apply_quality_settings() -> void:
	_apply_upscaling()
	if weather != null:
		weather.quality_ssao = quality_post_ssao
		weather.quality_ssr = quality_post_ssr
		weather.quality_glow = quality_post_glow
		weather.quality_volumetric_fog = quality_post_volfog
		if supports_motion_blur():
			weather.set_motion_shutter(motion_shutter, motion_persistence)
		weather._apply()
	_apply_lod_targets()
	_apply_shadow_quality()
	_apply_texture_quality()

func apply_quality_preset(preset_id: String) -> void:
	var p: Dictionary = QUALITY_PRESETS.get(preset_id, {})
	if p.is_empty():
		return
	quality_preset = preset_id
	aa_mode = String(p["aa"])
	render_scale = float(p["scale"])
	quality_post_ssao = bool(p["ssao"])
	quality_post_ssr = bool(p["ssr"])
	quality_post_glow = bool(p["glow"])
	quality_post_volfog = bool(p["volfog"])
	shadow_quality = String(p.get("shadow", "medium"))
	texture_quality = String(p.get("texture", "medium"))
	grass_preset = String(p["grass"])
	farmland_quality = String(p["farmland"])
	object_load_distance = float(p["lod"])
	if grass != null:
		grass.set_quality(grass_preset)
	if farmland != null:
		farmland.set_quality(farmland_quality)
	_apply_quality_settings()
	_save_quality_prefs()
	if hud != null:
		hud.show_toast("画质预设：%s" % String(p["name"]), "info")

func set_quality_aa(mode: String) -> void:
	if dlss_active or fsr_active:
		return
	if mode == aa_mode or not QUALITY_AA_MODES.has(mode):
		return
	aa_mode = mode
	quality_preset = "custom"
	_apply_aa_mode(mode)
	_save_quality_prefs()

func _min_render_scale() -> float:
	return 0.35 if OS.has_feature("android") else 0.5

func set_render_scale(v: float) -> void:
	if dlss_active or fsr_active or _android_scale_guard == 2:
		return
	render_scale = clampf(v, _min_render_scale(), 1.0)
	quality_preset = "custom"
	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_scale = render_scale
	_save_quality_prefs()

func set_post_effect(key: String, enabled: bool) -> void:
	match key:
		"ssao": quality_post_ssao = enabled
		"ssr": quality_post_ssr = enabled
		"glow": quality_post_glow = enabled
		"volfog":
			if mobile_render:
				return
			quality_post_volfog = enabled
		_: return
	quality_preset = "custom"
	if weather != null:
		weather.quality_ssao = quality_post_ssao
		weather.quality_ssr = quality_post_ssr
		weather.quality_glow = quality_post_glow
		weather.quality_volumetric_fog = quality_post_volfog
		weather._apply()
	_save_quality_prefs()

func supports_persistence() -> bool:
	# 手机端没有可写颜色附件，用场景深度重投影的全屏近似；桌面端走真正的快门合成器。
	return supports_motion_blur() or (mobile_render and RenderingServer.get_rendering_device() != null)

func supports_motion_blur() -> bool:
	return not mobile_render and RenderingServer.get_current_rendering_method() == "forward_plus" \
			and RenderingServer.get_rendering_device() != null

func set_motion_shutter(hz: int) -> void:
	if not supports_motion_blur() or not JHRailHome.MOTION_SHUTTERS.has(hz) or hz == motion_shutter:
		return
	motion_shutter = hz
	weather.set_motion_shutter(hz, motion_persistence)
	_prefs["motion_shutter"] = hz
	JHRailPrefs.save_patch({"motion_shutter": hz})

func set_motion_persistence(ms: int) -> void:
	if not supports_persistence() or not JHRailHome.MOTION_PERSISTENCE.has(ms) or ms == motion_persistence:
		return
	motion_persistence = ms
	if supports_motion_blur():
		weather.set_motion_shutter(motion_shutter, ms)
	if screen_trail != null:
		screen_trail.set_trail(ms)
	_prefs["motion_persistence"] = ms
	JHRailPrefs.save_patch({"motion_persistence": ms})

func set_shadow_quality(q: String) -> void:
	if not SHADOW_TIERS.has(q) or q == shadow_quality:
		return
	shadow_quality = q
	quality_preset = "custom"
	_apply_shadow_quality()
	_save_quality_prefs()

func set_texture_quality(q: String) -> void:
	if not TEXTURE_TIERS.has(q) or q == texture_quality:
		return
	texture_quality = q
	quality_preset = "custom"
	_apply_texture_quality()
	_save_quality_prefs()

## 全局 LOD：景物分块、草地近景半径、农田近/中景 LOD 与网格 LOD 阈值一起联动。
func set_object_load_distance(m: float) -> void:
	object_load_distance = clampf(m, 220.0, 900.0)
	quality_preset = "custom"
	_apply_lod_targets()
	_save_quality_prefs()

func set_farmland_quality(q: String) -> void:
	if not FarmlandField.QUALITIES.has(q):
		return
	farmland_quality = q
	quality_preset = "custom"
	if farmland != null:
		farmland.set_quality(q)
		farmland.set_lod_radii(_lod_farmland_near(), _lod_farmland_mid())
	_save_quality_prefs()

func _on_camera_mode_requested(mode: int) -> void:
	if _editor_open():
		if cam_rig != null and cam_rig.mode != CameraRig.Mode.FREE: cam_rig.enter_free()
		return
	if mode == CameraRig.Mode.FREE and cam_rig.mode != CameraRig.Mode.FREE:
		_enter_free_view()
		return
	var prev := cam_rig.mode
	cam_rig.set_mode(mode)
	_after_camera_mode_change(prev)

func _on_camera_cycle_requested() -> void:
	if _editor_open():
		if cam_rig != null and cam_rig.mode != CameraRig.Mode.FREE: cam_rig.enter_free()
		return
	var prev := cam_rig.mode
	if cam_rig.mode == CameraRig.Mode.INTERIOR:
		_enter_free_view()
		return
	cam_rig.cycle_mode()
	_after_camera_mode_change(prev)

func _ground_height_at(x: float, z: float) -> float:
	return field.height_at(x, z) if field != null else 0.0

## 相机防穿地的例外：隧道洞身里的地表其实是洞顶，下方是通行空腔，不能把相机往上顶。
func _ground_open_at(x: float, z: float) -> bool:
	return field != null and field.is_in_tunnel_sector(x, z, 0.0, TerrainField.TUNNEL_WALL_HALF)

func _enter_free_view() -> void:
	if cam_rig == null or cam_rig.mode == CameraRig.Mode.FREE:
		return
	var prev := cam_rig.mode
	if not cam_rig.enter_free():
		return
	_after_camera_mode_change(prev)

func _exit_free_to_orbit() -> void:
	if cam_rig == null or cam_rig.mode != CameraRig.Mode.FREE:
		return
	var prev := cam_rig.mode
	cam_rig.exit_free()
	_after_camera_mode_change(prev)

## 环绕视角下空白处有效敲击计数：连续 4 下（间隔不超过 0.8s）进入自由视角。
func _register_blank_click() -> void:
	var now := Time.get_ticks_msec()
	if _blank_click_count <= 0 or now - _blank_click_last_ms > CameraRig.BLANK_CLICK_INTERVAL_MS:
		_blank_click_count = 1
	else:
		_blank_click_count += 1
	_blank_click_last_ms = now
	if _blank_click_count >= CameraRig.BLANK_CLICKS_FOR_FREE:
		_blank_click_count = 0
		_enter_free_view()

## 敲 3 下：只认同一节 22B 车体，1 秒内连点。
func _register_coach_tap(idx: int) -> bool:
	if cam_rig == null or not cam_rig.coach_cab_available(idx):
		return false
	var now := Time.get_ticks_msec()
	if _coach_tap_count <= 0 or _coach_tap_index != idx or now - _coach_tap_last_ms > COACH_TAP_INTERVAL_MS:
		_coach_tap_count = 1
	else:
		_coach_tap_count += 1
	_coach_tap_index = idx
	_coach_tap_last_ms = now
	if _coach_tap_count < COACH_TAPS:
		return true
	_coach_tap_count = 0
	_coach_tap_index = -1
	_toggle_coach_cab(idx)
	return true

func _toggle_coach_cab(idx: int) -> void:
	if cam_rig == null:
		return
	var prev := cam_rig.mode
	if cam_rig.mode == CameraRig.Mode.COACH_CAB:
		cam_rig.exit_coach_cab()
		_after_camera_mode_change(prev)
		return
	if cam_rig.enter_coach_cab(idx):
		_after_camera_mode_change(prev)
	elif hud != null:
		hud.show_toast("只有 22 型客车能进车厢驾驶位", "info")

func _exit_coach_cab_to_orbit() -> void:
	if cam_rig == null or cam_rig.mode != CameraRig.Mode.COACH_CAB:
		return
	var prev := cam_rig.mode
	cam_rig.exit_coach_cab()
	_after_camera_mode_change(prev)

func _coach_tap_at(screen_pos: Vector2) -> void:
	if cam_rig == null:
		return
	var hit := cam_rig.pick_vehicle(screen_pos)
	if hit < 0 and cam_rig.mode == CameraRig.Mode.COACH_CAB:
		hit = cam_rig.coach_target
	if hit >= 0:
		_register_coach_tap(hit)
	else:
		_coach_tap_count = 0
		_coach_tap_index = -1

## 自由视角单击落点：空白处照旧滑行到地面落点；车体要连点两下（同一节、间隔与位移都在
## CameraRig.FREE_FOLLOW_DOUBLE_* 阈值内）才回到环绕跟随。线路编辑器里禁止跟随，
## 任何点击都只当点地面处理。
func _free_click_at(screen_pos: Vector2) -> void:
	if cam_rig == null or cam_rig.mode != CameraRig.Mode.FREE:
		return
	var hit := -1
	if not (_editor_open() or capture_mode) and cam_rig.follow_allowed:
		hit = cam_rig.pick_vehicle_strict(screen_pos)
	if hit < 0:
		_free_tap_index = -1
		cam_rig.free_click_move(screen_pos)
		return
	var now := Time.get_ticks_msec()
	var dbl := (
			_free_tap_index == hit
			and now - _free_tap_last_ms <= CameraRig.FREE_FOLLOW_DOUBLE_MS
			and _free_tap_pos.distance_to(screen_pos) <= CameraRig.FREE_FOLLOW_DOUBLE_PX)
	print("[cam] 自由视角车体单击：第 %d 节，双击=%s" % [hit + 1, str(dbl)])
	if not dbl:
		_free_tap_index = hit
		_free_tap_last_ms = now
		_free_tap_pos = screen_pos
		if not _free_follow_hint_shown:
			_free_follow_hint_shown = true
			if hud != null:
				hud.show_toast("自由视角：双击车体跟随该车（单击不再切换）", "info")
		return
	_free_tap_index = -1
	var prev := cam_rig.mode
	if cam_rig.focus_from_free(hit):
		_after_camera_mode_change(prev)

## 视角切换后统一收口：重置输入/光标状态、同步 HUD 与偏好、打印日志。
func _after_camera_mode_change(prev_mode: int) -> void:
	_last_cam_mode = cam_rig.mode
	_cam_pointer_down = false
	_cam_drag_moved = false
	_cam_press_on_blank = false
	_blank_release_pending = false
	_blank_click_count = 0
	_coach_tap_count = 0
	_coach_tap_index = -1
	_free_tap_index = -1
	_free_follow_hint_shown = false
	_last_hover_target = -2
	cam_rig.hover_target = -1
	_clear_coupler_hover()
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if cam_rig.mode == CameraRig.Mode.ORBIT else Input.CURSOR_ARROW)
	if hud != null:
		hud.set_camera_mode(cam_rig.mode)
		hud.set_camera_focus(cam_rig.get_focus_info())
		if cam_rig.mode == CameraRig.Mode.COACH_CAB and prev_mode != CameraRig.Mode.COACH_CAB:
			hud.show_toast("已进入 %s 车厢驾驶位 · 拖动环顾，再敲 3 下或 Esc 返回" % String(cam_rig.get_focus_info()["target_name"]), "success")
		elif cam_rig.mode == CameraRig.Mode.ORBIT and prev_mode == CameraRig.Mode.COACH_CAB:
			hud.show_toast("已离开车厢驾驶位：%s" % String(cam_rig.get_focus_info()["target_name"]), "info")
		elif cam_rig.mode == CameraRig.Mode.INTERIOR and prev_mode != CameraRig.Mode.INTERIOR:
			hud.show_toast("已进入 %s 车内 · 拖动环顾，Esc 返回环绕" % String(cam_rig.get_focus_info()["target_name"]), "success")
		elif cam_rig.mode == CameraRig.Mode.ORBIT and prev_mode == CameraRig.Mode.FREE:
			hud.show_toast("已重新跟随：%s" % String(cam_rig.get_focus_info()["target_name"]), "success")
		elif cam_rig.mode == CameraRig.Mode.ORBIT and prev_mode == CameraRig.Mode.INTERIOR:
			hud.show_toast("已返回环绕视角：%s" % String(cam_rig.get_focus_info()["target_name"]), "info")
	if capture_mode:
		return
	if cam_rig.mode != prev_mode:
		print("[ui] 视角 → ", CameraRig.mode_title(cam_rig.mode))

func _on_horn_requested() -> void:
	if train_node != null:
		train_node.blow_horn()

func _on_train_reset_requested() -> void:
	_branch_run.clear()
	if train_node != null:
		train_node.clear_detached_cuts()
	if weather != null and weather.impacts != null:
		weather.impacts.refresh_vehicles()
	train_sim.reset()
	if not track.curve.closed:
		train_sim.s = _start_m()
		if track_nodes.has("stream"): track_nodes.stream.restart()
	if signal_system != null:
		signal_system.set_parked_segments([])
		signal_system.reset_runtime(train_sim.s, train_sim.train_length_m)
	cam_rig.set_mode(cam_rig.mode)
	if hud != null:
		hud.show_toast("已重新开始：0 m · 0 km/h", "success")
		hud.update_hud(_hud_data())
	print("[ui] 重新开始: s=0 m, v=0 km/h")

func _on_signal_manual_occupancy_toggled(block_index: int, occupied: bool) -> void:
	if signal_system == null or train_sim == null:
		return
	signal_system.set_manual_occupied(block_index, occupied, train_sim.s, train_sim.train_length_m)
	print("[signal] 人工占用 B%d = %s" % [block_index + 1, "占用" if occupied else "空闲"])
	if hud != null:
		hud.update_hud(_hud_data())

func _on_signal_lamp_fault_toggled(signal_index: int, lamp_index: int, failed: bool) -> void:
	if signal_system == null or train_sim == null:
		return
	signal_system.set_lamp_fault(signal_index, lamp_index, failed, train_sim.s, train_sim.train_length_m)
	print("[signal] T%d %s = %s" % [signal_index + 1, ["红灯", "黄灯", "绿灯"][lamp_index], "断丝" if failed else "恢复"])
	if hud != null:
		hud.update_hud(_hud_data())

func _on_signal_quick_test_requested(kind: String) -> void:
	if signal_system == null or train_sim == null:
		return
	signal_system.apply_quick_test(kind, train_sim.s, train_sim.train_length_m)
	if hud != null:
		var next_info: Dictionary = signal_system.build_snapshot(train_sim.s, train_sim.speed_kmh()).get("next", {})
		var msg := "信号试验：已清除人工占用与断丝"
		if kind == "yellow":
			msg = "信号试验：前方 %s 已设为黄灯" % String(next_info.get("signal_id", "T?"))
		elif kind == "red":
			msg = "信号试验：前方 %s 已设为红灯 · 越过将自动停车" % String(next_info.get("signal_id", "T?"))
		elif kind == "red_yellow":
			msg = "红黄灯引导 · 限速 25 km/h"
		elif kind == "green_yellow":
			msg = "绿黄灯预告 · 前方两区空闲"
		elif kind == "white":
			msg = "信号试验：前方 %s 白灯调车显示" % String(next_info.get("signal_id", "T?"))
		hud.show_toast(msg, "info")
		hud.update_hud(_hud_data())
	print("[signal] 快捷试验 = %s" % kind)

func _ack_signal_trip_requested() -> void:
	_ack_signal_trip()

func _ack_signal_trip() -> bool:
	if signal_system == null or train_sim == null:
		return false
	var unlocked := signal_system.acknowledge_trip(train_sim.speed_kmh())
	if unlocked:
		train_sim.throttle = 0.0
		train_sim.emergency = false
		_emergency_latched = false
		_emergency_moved = false
		if hud != null:
			hud.show_toast("自动停车已解锁，确认前方信号后再发车", "success")
			hud.update_hud(_hud_data())
		print("[signal] 停稳后人工解锁冒进停车")
	elif signal_system.is_trip_active() and hud != null:
		hud.show_toast("需先将列车停稳至 0.5 km/h 以下，再按 R 解锁", "warning")
	return unlocked

func _diagram_trains() -> Array:
	var trains := []
	for cut in train_node.detached_cuts:
		var consist := cut.get("consist") as Consist
		if consist != null and not consist.vehicles.is_empty():
			trains.append({"s": cut.head_s, "consist": consist})
	if track_nodes.has("stream"):
		var stream = track_nodes.stream
		if is_instance_valid(stream.other):
			var opposing: Consist = stream.other.sim.consist
			trains.append({"s": stream.ai_s, "consist": opposing, "reverse_line": true})
	return trains

func _hud_data() -> Dictionary:
	var snap := weather_model.snapshot()
	var signal_snap: Dictionary = signal_system.build_snapshot(train_sim.s, train_sim.speed_kmh()) if signal_system != null else {}
	var cls := train_sim.classification()
	var hour := float(snap["time_hours"])
	var hh := int(floor(hour))
	var mm := int(floor((hour - float(hh)) * 60.0))
	return {
		"speed_kmh": train_sim.speed_kmh(), "throttle": train_sim.throttle, "brake": train_sim.brake, "emergency": train_sim.emergency,
		"te_kn": train_sim.last_te / 1000.0, "mu": train_sim.last_mu, "slipping": train_sim.slipping, "power_kw": train_sim.power_kw(),
		"weather": String(snap["name"]), "hour": "%02d:%02d" % [hh, mm], "cloud": float(snap["cloud"]) * 100.0,
		"temp": float(snap["temp"]), "wetness": float(snap["wetness"]) * 100.0, "snow_cover": float(snap["snow_cover"]) * 100.0,
		"wind": float(snap["wind"]) * 100.0, "frost": float(snap["frost"]) * 100.0,
		"manual_weather": ", ".join(PackedStringArray(weather_model.manual_active())),
		"seed": current_scenery_seed, "total_instances": scenery.total_instances, "active_instances": scenery.last_active_instances,
		"active_chunks": scenery.last_active_chunks, "chunks": scenery.chunks.size(),
		"plugins_on": plugins.enabled_count(), "plugins_valid": plugins.valid_count(), "plugins_total": plugins.plugins.size(),
		"fps": _fps_measured, "camera": CameraRig.mode_title(cam_rig.mode), "track_len": track.length, "s": train_sim.s,
		"diagram_trains": _diagram_trains(),
		"diagram_consist": train_sim.consist,
		"model_mode": String(train_node.model_info.get("mode", "-")),
		"train_number": String(cls["train_number"]), "train_number_label": String(cls["train_number_label"]),
		"vehicle_count": int(cls["vehicle_count"]), "motored_count": int(cls["motored_count"]), "trailer_count": int(cls["trailer_count"]),
		"total_mass_t": float(cls["total_mass_t"]),
		"signal": signal_snap,
	}

# Development-only camera telemetry. Retain only the latest local pose, never pixels.
var _view_next_ms := 0
func _record_editor_view() -> void:
	var now := Time.get_ticks_msec()
	if now < _view_next_ms or current_route_doc == null: return
	_view_next_ms = now + 500
	var cam: Camera3D = cam_rig.cam
	var xf := cam.global_transform
	var state := {"unix":Time.get_unix_time_from_system(),"pid":OS.get_process_id(),
		"route":current_route_doc.name,"storage_id":current_route_doc.storage_id,
		"position":[xf.origin.x,xf.origin.y,xf.origin.z],
		"yaw":cam_rig.free_yaw,"pitch":cam_rig.free_pitch,"agl":cam_rig.free_agl,
		"fov":cam.fov,"offset":[cam.h_offset,cam.v_offset],"viewport":[get_viewport().size.x,get_viewport().size.y],
		"hour":weather_model.time_hours,"month":weather_model.month,"cloud":weather_model.current.get("cloud",0)}
	var sun := weather_model.sun_direction(weather_model.time_hours)
	state["sun_direction"] = [sun.x,sun.y,sun.z]
	state["weather"] = weather_model.snapshot()
	state["wind_azimuth_deg"] = weather_model.wind_azimuth_deg
	state["region"] = current_route_doc.climate_region
	state["latitude"] = weather_model.calendar.latitude
	state["longitude"] = current_route_doc.longitude
	state["time_scale"] = weather_model.time_scale
	var path := "res://.godot/jhrail_view.json"
	var file := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(state))
	file.close()
	DirAccess.rename_absolute(path+".tmp",path)

func _process(delta: float) -> void:
	if _editor_camera_locked:
		if cam_rig != null and cam_rig.mode != CameraRig.Mode.FREE: cam_rig.enter_free()
		if train_node != null:
			train_node.visible = false
			if train_node.model_root != null: train_node.model_root.visible = false
			if train_node.trailer_visual != null: train_node.trailer_visual.visible = false
	if frame_stats:
		_sample_frame(Time.get_ticks_usec())
	_apply_two_finger_motion()
	var dt := minf(delta, 0.1)
	# Do not use the simulation's 100 ms clamp for Android statistics.
	if OS.has_feature("android"):
		var now_us := Time.get_ticks_usec()
		if _fps_last_us > 0:
			_fps_accum += (now_us - _fps_last_us) / 1000000.0
			_fps_frames += 1
		_fps_last_us = now_us
	else:
		_fps_accum += dt
		_fps_frames += 1
	if _fps_accum >= 0.5:
		_fps_measured = float(_fps_frames) / _fps_accum
		_fps_accum = 0.0
		_fps_frames = 0
	if train_node.vehicle_count() > 0 and not _capture_running and not _paused:
		_update_emergency_latch(dt)
		_handle_continuous_input(dt)
	if not _capture_running:
		_sync_vegetation_paint_mode()
		if _route_camera_active() and cam_rig.mode == CameraRig.Mode.FREE and not _text_input_focused():
			cam_rig.free_height_input(dt)
		_flush_vegetation_grass(false)
		_flush_vegetation_keep_clear(false)
	var driving := train_node.vehicle_count() > 0
	if driving and not _paused:
		_sim_accum += dt
	var step := 1.0 / 60.0
	var guard := 0
	var couple_events: Array = []
	while _sim_accum >= step and guard < 8:
		train_sim.wetness = weather_model.wetness
		train_sim.snow = weather_model.snow_cover
		train_sim.frost = weather_model.frost
		if signal_system != null and signal_system.is_trip_active():
			train_sim.throttle = 0.0
			train_sim.emergency = true
		var prev_head := train_sim.s
		var guided := signal_system != null and signal_system.guide_limit_active(prev_head)
		var cap := current_route_doc.speed_at(prev_head,track.length,track.curve.closed) if current_route_doc != null else INF
		prev_head = _branch_run.step(train_sim,step,minf(cap,BlockSignalling.GUIDE_KMH) if guided else cap,track,signal_system)
		if track_nodes.has("stream"):
			track_nodes.stream.advance(train_sim,step)
		var detached_events: Array = train_node.step_detached(step)
		if _branch_run.main == null and not _yard_sets.is_empty():
			_resolve_yard_motion(prev_head,detached_events)
		if not detached_events.is_empty():
			couple_events.append_array(detached_events)
		if signal_system != null:
			_branch_run.signal_step(signal_system,prev_head,train_sim,_parked_signal_segments())
			if signal_system.is_trip_active():
				train_sim.throttle = 0.0
				train_sim.emergency = true
		_sim_accum -= step
		guard += 1
	if guard >= 8:
		_sim_accum = 0.0
	if not couple_events.is_empty():
		_on_detached_couple_events(couple_events)
	# 渲染里程 = 物理里程 + 本帧还没消化的余量（按当前速度折算）。
	# 整步推进每步固定 1/60 s，高速时一帧可能拿到 0 步或 2 步（90 km/h 下差 0.42 m）；
	# 直接拿 sim.s 摆车，追尾机位的滞后会把这点量化放大成车体单帧后退约 16 px。
	# 补上余量后每帧位移严格正比于帧时长，物理与信号系统仍只看 sim.s。
	var render_accum := clampf(_sim_accum, 0.0, step)
	var s_render := float(train_sim.s) + float(train_sim.v) * float(train_sim.travel_sign) * render_accum
	if driving and _branch_run.main == null and not _yard_sets.is_empty():
		s_render = _yard_limit(train_sim.s,s_render)
	if driving: _branch_run.render(train_node,s_render)
	if not _paused:
		weather.update(dt)
	train_node.set_wiper_intensity(clampf(float(weather_model.current.get("rain", 0.0)), 0.0, 1.0))
	var darkness := clampf(1.0 - weather_model.daylight(weather_model.time_hours) * 1.2, 0.0, 1.0)
	var gloom := float(weather_model.current.get("cloud", 0.0)) * 0.6 + float(weather_model.current.get("fog", 0.0)) * 30.0
	if driving: train_node.set_headlight(2.2 + darkness * 9.0 + clampf(gloom, 0.0, 1.0) * 4.0, weather.mist_factor, weather.beam_scatter, darkness)
	_update_voice(dt, 2.2 + darkness * 9.0 + clampf(gloom, 0.0, 1.0) * 4.0, weather.mist_factor, weather.beam_scatter, darkness)
	_update_utility_night(darkness)
	cam_rig.update(dt)
	if OS.has_feature("editor") and _route_camera_active() and not args.has("no-view-record"): _record_editor_view()
	terrain.update_view(cam_rig.cam.global_position,object_load_distance)
	if _veg_mode_active and vegetation_brush != null:
		_update_brush_pointer()
	var wind01 := clampf(float(weather_model.current.get("wind", 0.2)), 0.0, 1.0)
	var wind_dir := weather_model.wind_vector()
	if _editor_open() and (field != _water_field_ref or current_route_doc != _water_doc_ref):
		refresh_route_water()
		sync_rail_links(current_route_doc)
		sync_props(current_route_doc,true)
		sync_static_vehicles(current_route_doc)
		refresh_ground_paint()
	for surface in _water_surfaces.values():
		var mat: ShaderMaterial = surface.material_override
		mat.set_shader_parameter("wind",wind_dir*wind01)
	if grass != null:
		if _flood_dirty:
			_sync_flood()
		grass.set_wind(wind01, wind_dir)
	if farmland != null:
		farmland.set_wind(wind01, wind_dir)
		if cam_rig != null and cam_rig.cam != null:
			farmland.update_streaming(cam_rig.cam.global_position)
	PropMeshFactory.set_wind(wind01, wind_dir)
	if not _capture_running:
		if cam_rig.mode != _last_cam_mode:
			_after_camera_mode_change(_last_cam_mode)
		if hud != null:
			if (home != null and home.is_open()) or hud.is_overlay_open() or (_editor_open() and not _route_camera_active()):
				_cam_pointer_down = false
				if _last_hover_target != -2:
					_last_hover_target = -2
					cam_rig.hover_target = -1
				_clear_coupler_hover()
				Input.set_default_cursor_shape(Input.CURSOR_ARROW)
			else:
				_update_coupler_hover(_mouse_screen_pos)
			hud.set_camera_focus(cam_rig.get_focus_info())
	weather.update_view(cam_rig.cam, cam_rig.mode)
	# 手机端动态模糊 / 视觉暂留：节点常驻但默认隐藏；模糊范围跟随列车模型包围盒，并随实际距离逐渐衰减。
	if screen_trail == null and mobile_render and RenderingServer.get_rendering_device() != null:
		screen_trail = ScreenTrail.new()
		add_child(screen_trail)
		screen_trail.set_trail(motion_persistence)
	if screen_trail != null:
		# 模糊范围挂在列车模型的真实世界包围盒上：车体局部 X 半宽、Y 高度、Z 从车头到车尾。
		var trail_tf := Transform3D.IDENTITY
		var trail_min := Vector3.ZERO
		var trail_max := Vector3.ZERO
		if train_node != null and train_node.vehicle_count() > 0:
			trail_tf = train_node.global_transform
			var head_half := train_node.vehicle_length(0) * 0.5
			trail_min = Vector3(-2.1, 0.35, -head_half)
			# 接触线、吊弦和承力索属于世界，不要把它们当成跟车的车顶。
			var roof_limit := ScreenTrail.CONTACT_CLEARANCE if OS.has_feature("android") else 8.0
			trail_max = Vector3(2.1, roof_limit, train_node.get_tail_behind_m())
		# 环绕/追车/车内锁定车体不参与暂留（旋转模型时车体保持锐利）；自由视角与路边视角照常按相对运动模糊车体。
		var trail_lock := cam_rig.mode == CameraRig.Mode.CHASE or cam_rig.mode == CameraRig.Mode.CAB \
				or cam_rig.mode == CameraRig.Mode.ORBIT or cam_rig.mode == CameraRig.Mode.INTERIOR
		screen_trail.advance(cam_rig.cam, dt, trail_tf, trail_min, trail_max, trail_lock)

	if grass != null:
		grass.update_motion_lod(weather.motion_speed_kmh(), dt)
	if birds != null and is_instance_valid(birds) and cam_rig != null and cam_rig.cam != null:
		birds.set_capture_ui_hidden(capture_mode or _capture_running or (home != null and home.is_open()) or (hud != null and hud.is_overlay_open()) or _editor_open() or not _hud_visible)
		if birds.season != int(weather_model.season):
			birds.set_season(int(weather_model.season))
		var precip01 := maxf(float(weather_model.current.get("rain", 0.0)), float(weather_model.current.get("snow", 0.0)))
		if not _paused:
			birds.update_system(dt, cam_rig.cam.global_position, weather_model.daylight(weather_model.time_hours), wind01, Vector3(wind_dir.x, 0.0, wind_dir.y), weather_model.time_hours, precip01)
	if pedestrians != null and is_instance_valid(pedestrians):
		var ped_cam: Camera3D = get_viewport().get_camera_3d()
		if ped_cam == null and cam_rig != null:
			ped_cam = cam_rig.cam
		if ped_cam != null:
			if not _paused:
				pedestrians.update_system(dt, ped_cam.global_position)
	if snow_field != null and cam_rig.cam != null:
		if not _paused:
			snow_field.update_snow(dt, cam_rig.cam.global_position, weather_model.snow_cover, weather_model.wind_vector(), weather_model.snow_thickness_m())
	# 景物按摄像机加载：车开远了、镜头还停在原地时，眼前这片景物不能跟着车一起卸掉。
	if cam_rig != null and cam_rig.cam != null:
		_scenery_stream_s = track.closest_s(cam_rig.cam.global_position)
	else:
		_scenery_stream_s = train_sim.s
	scenery.update_streaming(_scenery_stream_s,cam_rig.cam.global_position if cam_rig != null and cam_rig.cam != null else Vector3.INF)
	_apply_wetness(weather_model.wetness, weather_model.snow_cover, weather_model.frost)
	if hud != null:
		hud.update_hud(_hud_data())

func _handle_continuous_input(dt: float) -> void:
	if home != null and home.is_open():
		return
	if birds != null and is_instance_valid(birds) and birds.is_guide_open():
		return
	if _editor_open():
		return
	if hud != null and hud.is_overlay_open():
		return
	if hud != null:
		hud.apply_touch_driving(dt, train_sim)
	if cam_rig != null and cam_rig.mode == CameraRig.Mode.FREE and not _capture_running:
		cam_rig.free_height_input(dt)
	if driver_controller != null:
		driver_controller.update(dt, key_bindings)

## 驾驶输入被首页/教学/编辑器/控制中心挡住时，快捷键不应生效。
func _driving_blocked() -> bool:
	if home != null and home.is_open():
		return true
	if birds != null and is_instance_valid(birds) and birds.is_guide_open():
		return true
	if _editor_open():
		return true
	if hud != null and hud.is_overlay_open():
		return true
	return false

func _on_emergency_pressed() -> void:
	if _driving_blocked() or train_sim == null:
		return
	if signal_system != null and signal_system.is_trip_active():
		if hud != null:
			hud.show_toast("信号冒进停车：停稳后按 R 解锁", "warning")
		return
	if train_sim.release_terminal_brake():
		_emergency_latched = false
		_emergency_moved = false
		_emergency_stopped_for = 0.0
		if hud != null:
			hud.show_toast("端点制动已缓解，换向后可驶离", "success")
			hud.update_hud(_hud_data())
		return
	if _emergency_latched:
		if hud != null:
			hud.show_toast("紧急制动已施加，列车停稳后自动缓解", "warning")
		return
	_emergency_latched = true
	_emergency_moved = false
	_emergency_stopped_for = 0.0
	train_sim.throttle = 0.0
	if hud != null:
		hud.show_toast("紧急制动：按一下已锁存，停稳后自动缓解", "danger")
		hud.update_hud(_hud_data())

## 锁存期间持续施加紧急制动；确认列车真的走过车并停稳后自动缓解。
func _update_emergency_latch(dt: float) -> void:
	if train_sim == null:
		return
	var tripped := signal_system != null and signal_system.is_trip_active()
	if _emergency_latched:
		if train_sim.speed_kmh() > 0.8:
			_emergency_moved = true
		if train_sim.speed_kmh() <= 0.5:
			_emergency_stopped_for += dt
		else:
			_emergency_stopped_for = 0.0
		# 允许列车从任意速度正常停稳后缓解；不再要求先跨过 0.8 km/h 的采样门槛。
		if _emergency_stopped_for >= 0.25 and not tripped:
			_emergency_latched = false
			_emergency_moved = false
			_emergency_stopped_for = 0.0
			if hud != null:
				hud.show_toast("列车已停稳，紧急制动自动缓解", "success")
	train_sim.emergency = _emergency_latched or train_sim.stopped_at_terminal

## 鼠标抬起可能被 HUD 控件消费而到不了 _unhandled_input：这里先兜底清掉拖动状态，
## 避免松开左键后相机仍跟着鼠标移动“自行旋转”。窗口失焦同样收手。
# 移动端线路画布没有右键，按“单击=左键单击、双击=右键单击、拖动=左键拖动、
# 单击后拖动=右键拖动”把触屏手势翻译成鼠标事件。
var _route_finger := -1
var _route_right := false
var _vehicle_dragging := false
var _route_origin := Vector2.ZERO
var _route_started := false
var _route_tap_ms := -10000
var _route_tap_pos := Vector2.ZERO

func _route_touch_button(pos: Vector2, down: bool) -> void:
	var button := InputEventMouseButton.new()
	button.position = pos
	button.global_position = pos
	button.button_index = MOUSE_BUTTON_RIGHT if _route_right else MOUSE_BUTTON_LEFT
	button.pressed = down
	if not _handle_vegetation_input(button):
		_handle_camera_mouse_button(button)

func _cancel_route_touch() -> void:
	if _route_started:
		if route_editor != null:
			route_editor._drag_point = -1
		_reset_camera_pointer()
		_finish_brush_stroke()
	_route_finger = -1
	_route_started = false

func _route_touch(event: InputEvent) -> bool:
	if capture_mode or not _route_camera_active() or cam_rig == null:
		_cancel_route_touch()
		return false
	if event is InputEventMouse:
		# Godot 还会为首指合成鼠标事件，侧栏仍需正常接收。
		return event.device == -1 and (_route_finger >= 0 or _route_view_contains(event.position))
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled:
			if not _touch_points.is_empty():
				_cancel_route_touch()
			elif _route_view_contains(event.position):
				var tap_ms := Time.get_ticks_msec()
				var dbl := tap_ms - _route_tap_ms <= 420 and _route_tap_pos.distance_to(event.position) <= 28.0
				_route_right = dbl
				if dbl:
					_route_tap_ms = -10000
				_route_origin = event.position
				_route_finger = event.index
				var focus := get_viewport().gui_get_focus_owner()
				if focus != null:
					focus.release_focus()
			else:
				_cancel_route_touch()
		elif event.index == _route_finger:
			if not event.canceled and _route_view_contains(event.position):
				_mouse_screen_pos = event.position
				if not _route_started:
					# 单击/双击（没有拖动）：按本次手势的键位执行一次按下+抬起。
					_route_touch_button(_route_origin, true)
					_route_touch_button(event.position, false)
					if not _route_right:
						# 记下这次单击，紧接着的下一击才判成双击（＝右键）。
						_route_tap_ms = Time.get_ticks_msec()
						_route_tap_pos = event.position
				else:
					_route_touch_button(event.position, false)
				_route_started = false
			_cancel_route_touch()
	elif event is InputEventScreenDrag and event.index == _route_finger:
		if not _route_view_contains(event.position):
			_cancel_route_touch()
			return false
		# 小幅抖动不落笔，避免第二指按下前误画。
		if not _route_started and _route_origin.distance_to(event.position) < 6.0:
			return false
		var motion := InputEventMouseMotion.new()
		motion.position = event.position
		motion.global_position = event.position
		motion.relative = event.relative if _route_started else event.position - _route_origin
		motion.button_mask = MOUSE_BUTTON_MASK_RIGHT if _route_right else MOUSE_BUTTON_MASK_LEFT
		if not _route_started:
			_route_touch_button(_route_origin, true)
			_route_started = true
		_mouse_screen_pos = event.position
		if not _handle_vegetation_input(motion):
			_handle_camera_mouse_motion(motion)
	return false

func _input(event: InputEvent) -> void:
	if hud != null and hud.quality_open:
		return
	# 应用内弹窗是最高优先：它一在场，鼠标和触屏都先归弹窗，画布不再吃输入
	# （否则点「继续编辑」这类按钮时左键还绑在相机/画刷上，按钮点不动）。
	if JHRailAppModal.any_open():
		if vegetation_brush != null and vegetation_brush.stroke_active:
			_finish_brush_stroke()
		_reset_camera_pointer()
		return
	if OS.has_feature("mobile") and (_route_finger >= 0 or (route_editor != null and route_editor.is_open())) and _route_touch(event):
		get_viewport().set_input_as_handled()
		return
	# 触屏：双指捏合缩放（手机没有滚轮，靠指距变化换算成与滚轮同样的缩放步长）。
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		_apply_two_finger_motion()
		if st.pressed and not st.canceled:
			_touch_points[st.index] = st.position
		else:
			_touch_points.erase(st.index)
		_touch_previous = _touch_points.duplicate()
		if _touch_points.size() >= 2:
			_reset_camera_pointer()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _touch_points.has(sd.index):
			return
		_touch_points[sd.index] = sd.position
		if _touch_points.size() >= 2:
			get_viewport().set_input_as_handled()
			return
	if event is InputEventKey and event.pressed and not event.echo and key_bindings != null and key_bindings.matches_event(event as InputEventKey, "emergency"):
		if not _driving_blocked():
			_on_emergency_pressed()
			get_viewport().set_input_as_handled()
			return
	# 线路编辑器的右侧是三维画布。左栏控件仍走 GUI，松到栏内也要收尾。
	if not capture_mode and _route_camera_active() and cam_rig != null and event is InputEventMouse:
		_mouse_screen_pos = event.position
		var inside := _route_view_contains(event.position)
		if not inside and event is InputEventMouseButton and not event.pressed:
			route_editor._drag_point = -1
			if route_editor.active_tab == "vehicles": _reset_camera_pointer()
		if _veg_mode_active and vegetation_brush != null:
			if not inside:
				_veg_pending = false
				vegetation_brush.clear_hover()
			if vegetation_brush.stroke_active and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
				_finish_brush_stroke()
				get_viewport().set_input_as_handled()
				return
		if inside:
			if event is InputEventMouseButton and event.pressed:
				var focus := get_viewport().gui_get_focus_owner()
				if focus != null:
					focus.release_focus()
			if not _handle_vegetation_input(event):
				if event is InputEventMouseButton:
					_handle_camera_mouse_button(event)
				elif event is InputEventMouseMotion:
					_handle_camera_mouse_motion(event)
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		_mouse_screen_pos = mb.position
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if not mb.pressed:
				# _input 早于 _unhandled_input：这里仍要同步清掉拖动状态（抬起事件可能被 HUD 吞掉），
				# 但先记下这次“未拖动的空白单击”，供随后 _unhandled_input 的抬起分支登记连击。
				var mode := cam_rig.mode if cam_rig != null else -1
				if mode == CameraRig.Mode.ORBIT:
					_blank_release_pending = _cam_pointer_down and _cam_press_on_blank and not _cam_drag_moved
				else:
					_blank_release_pending = _cam_pointer_down and not _cam_drag_moved
				_reset_camera_pointer()
			else:
				_blank_release_pending = false
	elif event is InputEventMouseMotion:
		_mouse_screen_pos = (event as InputEventMouseMotion).position

var _zero_background := false

func _notification(what: int) -> void:
	if OS.has_feature("android") and OS.has_feature("jh_zero_test") and is_node_ready() and OS.has_method("jh_zerofg"):
		if what == NOTIFICATION_APPLICATION_PAUSED and not _zero_background:
			_zero_background = true
			OS.call("jh_zerofg",120)
		elif what == NOTIFICATION_APPLICATION_RESUMED and _zero_background:
			_zero_background = false
			# The driving panel may have changed these after _ready().
			var prefs := JHRailPrefs.load_data()
			var factor := int(prefs.get("zero_factor",2))
			if factor not in [2,3,4]:
				factor = 2
			OS.call("jh_zerofg",120+factor if bool(prefs.get("zero_enabled",true)) else 121)
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_reset_camera_pointer()
		_finish_brush_stroke()
		_clear_coupler_hover()
		_touch_points.clear()
		_touch_previous.clear()
		_cancel_route_touch()

## 同帧合并两指事件，避免先到的一指把平移误判为捏合。
func _apply_two_finger_motion() -> void:
	if _touch_points.size() != 2 or _touch_points == _touch_previous:
		return
	var ids := _touch_points.keys()
	var a: Vector2 = _touch_points[ids[0]]
	var b: Vector2 = _touch_points[ids[1]]
	var prev_a: Vector2 = _touch_previous[ids[0]]
	var prev_b: Vector2 = _touch_previous[ids[1]]
	_touch_previous = _touch_points.duplicate()
	if cam_rig == null:
		return
	if _route_camera_active():
		if capture_mode or not (_route_view_contains(a) and _route_view_contains(b) and _route_view_contains(prev_a) and _route_view_contains(prev_b)):
			return
	elif _driving_blocked():
		return
	var dy_a := a.y - prev_a.y
	var dy_b := b.y - prev_b.y
	var span := a.distance_to(b)
	var old_span := prev_a.distance_to(prev_b)
	if dy_a * dy_b > 0.0 and absf(dy_a + dy_b) > absf(span - old_span):
		# 屏幕 Y 向下为正：双指上拖下降，下拖上升。
		var travel := (dy_a + dy_b) * 0.5 / maxf(get_viewport().get_visible_rect().size.y, 1.0)
		if cam_rig.mode == CameraRig.Mode.FREE:
			cam_rig.free_move_height(travel * 20.0)
			return
		if cam_rig.mode == CameraRig.Mode.ORBIT:
			cam_rig.orbit_drag(Vector2(0.0, travel * 360.0))
			return
	if old_span > 1.0 and span > 1.0 and not is_equal_approx(span, old_span):
		cam_rig.orbit_zoom(log(span / old_span) / 0.2556)

func _reset_camera_pointer() -> void:
	if _vehicle_dragging:
		_vehicle_dragging = false
		route_editor.cancel_vehicle_drag()
	_cam_pointer_down = false
	_cam_drag_moved = false
	_cam_press_on_blank = false
	if cam_rig != null:
		cam_rig.cancel_hold()

func _unhandled_input(event: InputEvent) -> void:
	if hud != null and hud.quality_open:
		return
	if capture_mode:
		return
	if _editor_open():
		if _route_camera_active() and cam_rig != null:
			if event is InputEventKey and event.pressed and not event.echo and not _text_input_focused():
				if key_bindings != null and key_bindings.matches_event(event, "camera_cycle"):
					_on_camera_cycle_requested()
					get_viewport().set_input_as_handled()
					return
				if event.keycode == KEY_ESCAPE and _camera_escape():
					get_viewport().set_input_as_handled()
					return
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			if task_editor != null and task_editor.is_open():
				task_editor.close_editor()
			elif route_editor != null and route_editor.is_open():
				route_editor.close_editor()
			get_viewport().set_input_as_handled()
		return
	if home != null and event is InputEventKey:
		var home_key := event as InputEventKey
		if home_key.pressed and not home_key.echo and home_key.keycode == KEY_F8:
			home.open_home()
			get_viewport().set_input_as_handled()
			return
	if home != null and home.is_open():
		return
	if birds != null and is_instance_valid(birds) and birds.is_guide_open():
		return
	if hud != null and hud.is_overlay_open():
		return
	if event is InputEventMouseButton:
		_handle_camera_mouse_button(event as InputEventMouseButton)
		return
	if event is InputEventMouseMotion:
		_handle_camera_mouse_motion(event as InputEventMouseMotion)
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.keycode == KEY_T and not ke.pressed and not _paused and _time_fast_prev >= 0.0:
			# 松开 T：恢复按下前的时流，按 T 加速是「临时」的。
			weather_model.time_scale = _time_fast_prev
			_time_fast_prev = -1.0
			return
		if not ke.pressed or ke.echo:
			return
		if _dispatch_bound_shortcut(ke):
			get_viewport().set_input_as_handled()
			return
		if ke.keycode == KEY_B and birds != null and is_instance_valid(birds):
			birds.toggle_guide()
			get_viewport().set_input_as_handled()
			return
		match ke.keycode:
			KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5:
				_set_grass_preset(GrassField.QUALITIES[ke.keycode - KEY_F1])
			KEY_F6:
				var message := "有解挂车列，不能转换道岔"
				if train_node.detached_cuts.is_empty():
					message = _branch_run.toggle(current_route_doc,track,_rail_links.values(),train_sim)
				if hud != null: hud.show_toast(message,"info")
				get_viewport().set_input_as_handled()
			KEY_ESCAPE:
				if _camera_escape():
					get_viewport().set_input_as_handled()
			KEY_T:
				if not _paused and _time_fast_prev < 0.0:
					_time_fast_prev = weather_model.time_scale
					weather_model.time_scale = TIME_FAST_SCALE
					print("[ui] 按住 T 时间加速 ×600")
				get_viewport().set_input_as_handled()
			KEY_G:
				weather_model.toggle_season_demo()
				get_viewport().set_input_as_handled()
			KEY_Z:
				if event.ctrl_pressed: return
				_step_season(-1)
				get_viewport().set_input_as_handled()
			KEY_V:
				_step_season(1)
				get_viewport().set_input_as_handled()
			KEY_BRACKETLEFT:
				weather_model.cycle(-1)
				print("[weather] → ", weather_model.type_name())
			KEY_BRACKETRIGHT:
				weather_model.cycle(1)
				print("[weather] → ", weather_model.type_name())
			KEY_F12:
				_save_screenshot_user()
			KEY_1: weather_model.force(WeatherModel.Type.CLEAR, false, true)
			KEY_2: weather_model.force(WeatherModel.Type.PARTLY_CLOUDY, false, true)
			KEY_3: weather_model.force(WeatherModel.Type.OVERCAST, false, true)
			KEY_4: weather_model.force(WeatherModel.Type.RAIN, false, true)
			KEY_5: weather_model.force(WeatherModel.Type.THUNDER_RAIN, false, true)
			KEY_6: weather_model.force(WeatherModel.Type.THUNDERSTORM, false, true)
			KEY_7: weather_model.force(WeatherModel.Type.SNOW, false, true)
			KEY_8: weather_model.force(WeatherModel.Type.FOG, false, true)

func _camera_escape() -> bool:
	match cam_rig.mode:
		CameraRig.Mode.INTERIOR:
			_exit_interior_to_orbit()
		CameraRig.Mode.FREE:
			_exit_free_to_orbit()
		CameraRig.Mode.COACH_CAB:
			_exit_coach_cab_to_orbit()
		CameraRig.Mode.ORBIT:
			_on_camera_mode_requested(CameraRig.Mode.CHASE)
		_:
			return false
	return true

func _step_season(step: int) -> void:
	var s := posmod(int(weather_model.season) + step, 4)
	weather_model.set_season(s)
	print("[weather] 季节 → ", WeatherModel.SEASON_NAMES[s])

func _dispatch_bound_shortcut(ke: InputEventKey) -> bool:
	if key_bindings == null:
		return false
	if key_bindings.matches_event(ke, "hud_toggle"):
		set_hud_visible(not _hud_visible)
	elif key_bindings.matches_event(ke, "pause"):
		toggle_pause()
	elif key_bindings.matches_event(ke, "horn"):
		train_node.blow_horn()
	elif key_bindings.matches_event(ke, "signal_ack"):
		_ack_signal_trip()
	elif key_bindings.matches_event(ke, "camera_cycle"):
		_on_camera_cycle_requested()
	elif key_bindings.matches_event(ke, "direction_forward"):
		_set_direction(1)
	elif key_bindings.matches_event(ke, "direction_neutral"):
		_set_direction(0)
	elif key_bindings.matches_event(ke, "direction_reverse"):
		_set_direction(-1)
	else:
		return false
	return true

## 暂停：冻结列车推进、时流、天气与飞鸟行人，镜头和 HUD 仍按真实时间更新，方便停下来观察。
func toggle_pause() -> void:
	set_paused(not _paused)

func set_paused(v: bool) -> void:
	v = bool(v)
	if _paused == v:
		return
	_paused = v
	_sim_accum = 0.0
	_time_fast_prev = -1.0
	_reset_camera_pointer()
	if hud != null:
		hud.set_paused(v)
		if v:
			hud.show_toast("已暂停", "info")
	print("[ui] ", "暂停" if v else "继续")

func set_hud_visible(v: bool) -> void:
	_hud_visible = v
	if hud != null:
		hud.set_root_visible(v)

func _set_direction(value: int) -> void:
	if train_sim == null:
		return
	var dir_names := {-1: "向后", 0: "中立", 1: "向前"}
	if not train_sim.select_direction(clampi(value, -1, 1)):
		if hud != null:
			hud.show_toast("请先停稳并将速度手柄回零后换向", "warning")
		return
	var dir_label := String(dir_names.get(train_sim.direction, "中立"))
	if hud != null:
		hud.show_toast("换向 → " + dir_label, "success")
	print("[ui] 换向 → ", dir_label)

func _clear_coupler_hover() -> void:
	_coupler_hover_gap = -1
	if cam_rig != null:
		cam_rig.hover_coupler_gap = -1
	if hud != null:
		hud.clear_coupler_hover()

func _refresh_cursor_shape(orbit_hit: int = -999) -> void:
	var hit := cam_rig.hover_target if orbit_hit == -999 and cam_rig != null else orbit_hit
	var pointing := _coupler_hover_gap >= 0
	if not pointing and cam_rig != null and (cam_rig.mode == CameraRig.Mode.ORBIT or cam_rig.mode == CameraRig.Mode.FREE) and hit >= 0:
		pointing = true
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if pointing else Input.CURSOR_ARROW)

func _update_coupler_hover(screen_pos: Vector2) -> int:
	if capture_mode or _editor_open() or cam_rig == null or hud == null or cam_rig.mode == CameraRig.Mode.INTERIOR or cam_rig.mode == CameraRig.Mode.FREE or (home != null and home.is_open()) or hud.is_overlay_open():
		_clear_coupler_hover()
		return -1
	var gap := cam_rig.pick_coupler_gap(screen_pos)
	if gap >= 0:
		_coupler_hover_gap = gap
		hud.set_coupler_hover(gap, cam_rig.coupler_gap_screen_pos(gap, screen_pos))
	else:
		_coupler_hover_gap = -1
		hud.clear_coupler_hover()
	_refresh_cursor_shape()
	return gap

func _parked_signal_segments() -> Array:
	var out: Array = []
	if train_node == null:
		return out
	for item in train_node.detached_cuts:
		var cut: Dictionary = item
		var first_len := 0.0
		var con := cut.get("consist", null) as Consist
		if con != null and not con.vehicles.is_empty():
			first_len = float(con.vehicles[0].length_m)
		out.append({
			"head_s": float(cut.get("head_s", 0.0)) + first_len * 0.5,
			"length": float(cut.get("length", 0.0)),
		})
	return out

func _try_uncouple(gap_index: int) -> bool:
	if _branch_run.main != null:
		if hud != null: hud.show_toast("支线进路中不能解挂","warning")
		return false
	if train_sim == null or train_node == null:
		return false
	if gap_index < 0 or gap_index >= train_sim.consist.vehicles.size() - 1:
		return false
	var gap: int = gap_index
	var was_moving := train_sim.speed_kmh() > 0.5
	var res: Dictionary = train_node.uncouple_at(gap)
	if not bool(res.get("ok", false)):
		if hud != null:
			hud.show_toast("解挂失败：" + String(res.get("reason", "无法解挂")), "warning")
		return false
	_clear_coupler_hover()
	_last_hover_target = -2
	cam_rig.hover_target = -1
	if weather != null and weather.impacts != null:
		weather.impacts.refresh_vehicles()
	var prev_mode: int = cam_rig.mode
	cam_rig.handle_consist_changed()
	if cam_rig.mode != prev_mode:
		_after_camera_mode_change(prev_mode)
	elif hud != null:
		hud.set_camera_focus(cam_rig.get_focus_info())
	if signal_system != null:
		signal_system.set_parked_segments(_parked_signal_segments())
		signal_system.refresh_occupancy(train_sim.s, train_sim.train_length_m)
	if hud != null:
		var cut_a := gap + 1
		var tail_desc := "惯性溜行" if was_moving else "留在原地"
		hud.show_toast("已解挂：第 %d 节与第 %d 节分离，后部 %d 节%s" % [cut_a, cut_a + 1, int(res.get("detached_vehicles", 0)), tail_desc], "success")
		hud.update_hud(_hud_data())
	print("[train] 解挂: 连接口 %d | 前部 %d 辆继续运行, 后部 %d 辆%s (head_s=%.1f, v_tail=%.1f km/h, 长 %.1f m)" % [gap, int(res.get("front_vehicles", 0)), int(res.get("detached_vehicles", 0)), ("惯性溜行" if was_moving else "留在原地"), train_sim.s, absf(float(res.get("tail_velocity_mps", 0.0))) * 3.6, train_sim.train_length_m])
	return true

## 解挂车列溜行中重新接触主车列或彼此接触：自动连挂后的 UI/信号/相机/天气收口。
func _on_detached_couple_events(events: Array) -> void:
	if events.is_empty():
		return
	var main_added := 0
	var main_total := train_sim.consist.vehicles.size()
	var cut_pairs := 0
	for ev in events:
		if not (ev is Dictionary):
			continue
		var d: Dictionary = ev
		var kind := str(d.get("type", ""))
		if kind == "couple_main":
			main_added += int(d.get("vehicles", 0))
			main_total = int(d.get("total_vehicles", main_total))
			print("[train] 自动连挂: 后部 %d 辆车接回主车列 | 当前共 %d 辆, %.1f km/h" % [int(d.get("vehicles", 0)), main_total, float(d.get("speed_kmh", 0.0))])
		elif kind == "couple_cuts":
			cut_pairs += 1
			print("[train] 自动连挂: 两段停留车列合并为 %d 辆, %.1f km/h" % [int(d.get("total_vehicles", 0)), float(d.get("speed_kmh", 0.0))])
	if weather != null and weather.impacts != null:
		weather.impacts.refresh_vehicles()
	if main_added > 0:
		_clear_coupler_hover()
		_last_hover_target = -2
		cam_rig.hover_target = -1
		cam_rig.handle_consist_changed()
	if signal_system != null:
		signal_system.set_parked_segments(_parked_signal_segments())
		signal_system.refresh_occupancy(train_sim.s, train_sim.train_length_m)
	if hud != null:
		if main_added > 0:
			hud.show_toast("自动连挂：后部 %d 节已接回，当前共 %d 节（%.1f km/h）" % [main_added, main_total, train_sim.speed_kmh()], "success")
		elif cut_pairs > 0:
			hud.show_toast("自动连挂：两段停留车列已合并", "success")
		hud.update_hud(_hud_data())

func _handle_camera_mouse_button(mb: InputEventMouseButton) -> void:
	_mouse_screen_pos = mb.position
	if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and cam_rig.mode != CameraRig.Mode.INTERIOR and cam_rig.mode != CameraRig.Mode.FREE and not capture_mode:
		if (home == null or not home.is_open()) and (hud == null or not hud.is_overlay_open()):
			var gap := _update_coupler_hover(mb.position)
			if gap >= 0:
				if _try_uncouple(gap):
					_update_coupler_hover(mb.position)
				return
			_coach_tap_at(mb.position)
	if cam_rig.mode == CameraRig.Mode.ORBIT:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_blank_release_pending = false
				_cam_pointer_down = true
				_cam_press_pos = mb.position
				_cam_drag_moved = false
				var hit := cam_rig.pick_vehicle(mb.position)
				_cam_press_on_blank = hit < 0
				if hit >= 0:
					_blank_click_count = 0
					print("[cam] 环绕视角单击换焦点 → 第 %d 节" % (hit + 1))
					cam_rig.focus_vehicle(hit, hit != cam_rig.orbit_target)
					cam_rig.begin_hold(hit)
				else:
					cam_rig.cancel_hold()
			else:
				var was_blank_click := (_blank_release_pending or (_cam_pointer_down and _cam_press_on_blank and not _cam_drag_moved)) and cam_rig.pick_vehicle(mb.position) < 0
				_blank_release_pending = false
				_cam_pointer_down = false
				_cam_drag_moved = false
				_cam_press_on_blank = false
				cam_rig.cancel_hold()
				if was_blank_click:
					_register_blank_click()
					if cam_rig.mode == CameraRig.Mode.FREE:
						return
			_update_coupler_hover(mb.position)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_rig.orbit_zoom(1.0)
			_update_coupler_hover(mb.position)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_rig.orbit_zoom(-1.0)
			_update_coupler_hover(mb.position)
	elif cam_rig.mode == CameraRig.Mode.FREE:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_blank_release_pending = false
				_cam_pointer_down = true
				_cam_press_pos = mb.position
				_cam_drag_moved = false
			else:
				var was_click := _blank_release_pending or (_cam_pointer_down and not _cam_drag_moved)
				_blank_release_pending = false
				_cam_pointer_down = false
				_cam_drag_moved = false
				if was_click:
					_free_click_at(mb.position)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_rig.orbit_zoom(1.0)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_rig.orbit_zoom(-1.0)
		_clear_coupler_hover()
	elif cam_rig.mode == CameraRig.Mode.COACH_CAB:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_blank_release_pending = false
				_cam_pointer_down = true
				_cam_press_pos = mb.position
				_cam_drag_moved = false
			else:
				_cam_pointer_down = false
				_cam_drag_moved = false
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_rig.orbit_zoom(1.0)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_rig.orbit_zoom(-1.0)
		_clear_coupler_hover()
	elif cam_rig.mode == CameraRig.Mode.INTERIOR:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_blank_release_pending = false
				_cam_pointer_down = true
				_cam_press_pos = mb.position
				_cam_drag_moved = false
			else:
				var was_blank_click := _blank_release_pending or (_cam_pointer_down and not _cam_drag_moved)
				_blank_release_pending = false
				_cam_pointer_down = false
				_cam_drag_moved = false
				if was_blank_click:
					_register_blank_click()
					if cam_rig.mode == CameraRig.Mode.FREE:
						return
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_rig.orbit_zoom(1.0)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_rig.orbit_zoom(-1.0)
		_clear_coupler_hover()
	else:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_blank_release_pending = false
				_cam_pointer_down = true
				_cam_press_pos = mb.position
				_cam_drag_moved = false
			else:
				var was_blank_click := _blank_release_pending or (_cam_pointer_down and not _cam_drag_moved)
				_blank_release_pending = false
				_cam_pointer_down = false
				_cam_drag_moved = false
				if was_blank_click:
					_register_blank_click()
					if cam_rig.mode == CameraRig.Mode.FREE:
						return
		_update_coupler_hover(mb.position)

func _handle_camera_mouse_motion(mm: InputEventMouseMotion) -> void:
	_mouse_screen_pos = mm.position
	if cam_rig.mode == CameraRig.Mode.ORBIT:
		if _cam_pointer_down:
			if not _cam_drag_moved and mm.position.distance_to(_cam_press_pos) > CameraRig.HOLD_MOVE_CANCEL_PX:
				_cam_drag_moved = true
				cam_rig.cancel_hold()
			if _cam_drag_moved:
				cam_rig.orbit_drag(mm.relative)
		else:
			var hit := cam_rig.pick_vehicle(mm.position)
			if hit != _last_hover_target:
				_last_hover_target = hit
				cam_rig.hover_target = hit
		_update_coupler_hover(mm.position)
	elif cam_rig.mode == CameraRig.Mode.COACH_CAB:
		if _cam_pointer_down:
			if mm.position.distance_to(_cam_press_pos) > 2.0:
				_cam_drag_moved = true
				_coach_tap_count = 0
			if _cam_drag_moved:
				cam_rig.coach_look(mm.relative)
		_clear_coupler_hover()
	elif cam_rig.mode == CameraRig.Mode.INTERIOR:
		if _cam_pointer_down:
			if mm.position.distance_to(_cam_press_pos) > 2.0:
				_cam_drag_moved = true
			if _cam_drag_moved:
				cam_rig.interior_look(mm.relative)
		_clear_coupler_hover()
	elif cam_rig.mode == CameraRig.Mode.FREE:
		if _cam_pointer_down:
			if not _cam_drag_moved and mm.position.distance_to(_cam_press_pos) > CameraRig.FREE_DRAG_THRESHOLD:
				_cam_drag_moved = true
				# 拖动起手就不算连击，免得环顾后紧接着一敲被误判成双击跟随。
				_free_tap_index = -1
			if _cam_drag_moved:
				cam_rig.free_drag(mm.relative)
		else:
			var fhover := cam_rig.pick_vehicle_strict(mm.position)
			if fhover != _last_hover_target:
				_last_hover_target = fhover
				cam_rig.hover_target = fhover
				_refresh_cursor_shape(fhover)
		_clear_coupler_hover()
	else:
		if _cam_pointer_down and mm.position.distance_to(_cam_press_pos) > 2.0:
			_cam_drag_moved = true
		_update_coupler_hover(mm.position)

func _exit_interior_to_orbit() -> void:
	if cam_rig.mode != CameraRig.Mode.INTERIOR:
		return
	var prev := cam_rig.mode
	cam_rig.exit_interior()
	_after_camera_mode_change(prev)

func _apply_wetness(wet: float, snow: float, frost: float = 0.0) -> void:
	var mats: Dictionary = track_nodes["materials"]
	var ballast_mat: StandardMaterial3D = mats["ballast"]
	var rail_mat: StandardMaterial3D = mats["rail"]
	var sleeper_mat: StandardMaterial3D = mats["sleeper"]
	var sn := clampf(snow, 0.0, 1.0)
	var fr := clampf(frost, 0.0, 1.0) * (1.0 - sn * 0.6) * (1.0 - clampf(wet, 0.0, 1.0) * 0.35)
	var w := clampf(wet, 0.0, 1.0)
	if OS.has_feature("mobile") and sn == 0.0:
		var layer := terrain.material.next_pass as ShaderMaterial
		if layer != null and layer.shader != null and layer.shader.resource_path == "res://src/weather/patch_snow.gdshader":
			PropMeshFactory.unregister_snow_material(layer)
			terrain.material.next_pass = null
	elif terrain.material.next_pass == null:
		terrain.attach_patch_snow(terrain.material, 1.0)
	if ballast_mat.next_pass == null:
		terrain.attach_patch_snow(ballast_mat, 0.91)
		ballast_mat.next_pass.set_shader_parameter("stone_mask", ballast_mat.albedo_texture)
		ballast_mat.next_pass.set_shader_parameter("stone_cut", ballast_mat.alpha_scissor_threshold)
		terrain.attach_patch_snow(sleeper_mat, 0.60)
	PropMeshFactory.update_wet_surfaces(w)
	var frost_tint := Color(0.80, 0.86, 0.94)
	ballast_mat.albedo_color = PropMeshFactory.wet_color(mats.bed_color, w, 0.28).lerp(frost_tint, fr*0.72)
	ballast_mat.roughness = lerpf(0.96, 0.86, w)
	ballast_mat.metallic_specular = lerpf(0.29, 0.33, w)
	rail_mat.roughness = lerpf(0.24, 0.07, w)
	rail_mat.albedo_color = PropMeshFactory.wet_color(Color(0.76,0.78,0.82), w, 0.07).lerp(frost_tint, fr*0.45)
	sleeper_mat.albedo_color = PropMeshFactory.wet_color(mats.tie_color, w, 0.25).lerp(frost_tint, fr*0.5)
	sleeper_mat.roughness = lerpf(0.9, 0.72, w)
	var phen: Vector2 = weather_model.phenology()
	# 草先算，地表再取草色：地表远景与草色共用同一套季节色，不再各调一套。
	if grass != null:
		grass.set_phenology(phen.x, phen.y)
		grass.set_calendar(weather_model.month, weather_model.calendar)
		grass.set_weather(w, sn, fr, weather_model.snow_thickness_m())
	if terrain != null:
		terrain.set_phenology(phen.x, phen.y, int(weather_model.season))
		if grass != null:
			terrain.set_grass_reference(grass.ground_albedo())
	terrain.material.albedo_color = PropMeshFactory.wet_color(terrain.season_base_color, w, 0.23).lerp(Color(1.52,1.62,1.78),fr*0.80)
	terrain.material.roughness = lerpf(0.95, 0.80, w)
	terrain.material.metallic_specular = lerpf(0.22, 0.34, w)
	if road_system != null:
		road_system.update_weather(w, fr)
	if city_system != null and is_instance_valid(city_system):
		city_system.update_weather(w, fr)
	if rural_utilities != null and is_instance_valid(rural_utilities):
		rural_utilities.update_weather(w, fr)
	# 薄霜只做表面着色，不生成车顶、屋檐等处的实体雪层。
	PropMeshFactory.set_snow_coat(sn, weather_model.snow_thickness_m(), weather_model.wind_vector())
	if pedestrians != null and is_instance_valid(pedestrians):
		pedestrians.set_weather(w, sn, fr)
	PropMeshFactory.set_surface_wet(w, weather_model.standing_water, float(weather_model.current.get("rain", 0.0)), sn, float(Time.get_ticks_msec()) * 0.001)
	_set_flora_month(int(weather_model.month))
	if farmland != null:
		farmland.set_season(int(weather_model.season))
		farmland.set_weather(w, sn, fr, weather_model.snow_thickness_m())

func _save_screenshot_user() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var dir := "user://screenshots"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var path := "%s/jhrail_%s.png" % [dir, stamp]
	img.save_png(path)
	print("[screenshot] ", ProjectSettings.globalize_path(path))

func _wait_frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame

func _set_capture_shot_state(sd: Dictionary) -> void:
	weather_model.clear_manual()
	weather_model.set_season(int(sd.get("season", WeatherModel.Season.SUMMER)))
	weather_model.force(int(sd["weather"]), true)
	var ovr = sd.get("overrides", {})
	if ovr is Dictionary:
		for k in (ovr as Dictionary).keys():
			weather_model.set_manual(String(k), float(ovr[k]))
	weather_model.set_time(float(sd["time"]))
	weather_model.set_snow_thickness_level(int(sd.get("snow_thickness", 1)))
	if bool(sd.get("prime_rain", false)):
		weather.prime_precipitation(1.0)
	train_sim.throttle = float(sd.get("throttle", 0.0))
	train_sim.brake = float(sd.get("brake", 0.0))
	train_sim.emergency = false
	_emergency_latched = false
	_emergency_moved = false
	train_sim.set_state(float(sd["s"]), float(sd.get("speed", 0.0)))
	if signal_system != null:
		signal_system.reset_runtime(train_sim.s, train_sim.train_length_m)
		var sig_test := String(sd.get("signal_test", ""))
		if sig_test != "":
			signal_system.apply_quick_test(sig_test, train_sim.s, train_sim.train_length_m)
	train_node.sync_to_track()
	train_sim.wetness = weather_model.wetness
	train_sim.snow = weather_model.snow_cover
	train_sim.frost = weather_model.frost
	cam_rig.set_mode(int(sd.get("cam", 0)))
	if sd.has("orbit_pitch"):
		cam_rig.orbit_yaw = float(sd["orbit_yaw"])
		cam_rig.orbit_pitch = float(sd["orbit_pitch"])
		cam_rig.orbit_dist = float(sd["orbit_dist"])
		cam_rig._snap()
	hud.set_camera_mode(cam_rig.mode)
	if sd.has("plugin_subtab"):
		hud._set_plugin_subtab(String(sd["plugin_subtab"]), false)
	if bool(sd.get("overlay_open", false)):
		hud.set_overlay_visible(true, String(sd.get("overlay_page", "routes")))
	else:
		hud.set_overlay_visible(false)
	if bool(sd.get("weather_panel", false)):
		hud.set_weather_panel_visible(true)
	else:
		hud.set_weather_panel_visible(false)
	if hud != null and hud.train_diagram != null:
		hud.train_diagram.reset_view()
		if sd.has("diagram_zoom"):
			hud.train_diagram.update_state(_hud_data())
			var dz := float(sd.get("diagram_zoom", 1.0))
			if String(sd.get("diagram_focus", "")) == "active":
				hud.train_diagram.focus_active(dz)
			else:
				hud.train_diagram.set_zoom(dz)

func _save_capture_png(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var out_path := capture_dir.path_join(shot_name + ".png")
	img.save_png(out_path)
	print("[capture] %s -> %s" % [shot_name, ProjectSettings.globalize_path(out_path)])

func _run_capture() -> void:
	var cap_editor := String(args.get("capture-editor", ""))
	if cap_editor != "":
		await _run_editor_capture(cap_editor)
		get_tree().quit()
		return
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(capture_dir)):
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(capture_dir))
	weather_model.auto_weather = false
	weather_model.time_scale = 0.0
	var warm_t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - warm_t0 < 2000:
		await get_tree().process_frame
	var shots: Array = [
		{"name": "01_sunny_noon", "weather": WeatherModel.Type.CLEAR, "time": 12.5, "s": 0.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 0},
		{"name": "02_sunny_driving", "weather": WeatherModel.Type.CLEAR, "time": 15.2, "s": 240.0, "speed": 16.5, "throttle": 0.55, "brake": 0.0, "cam": 0},
		{"name": "03_partly_cloudy", "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 11.0, "s": 420.0, "speed": 12.0, "throttle": 0.4, "brake": 0.0, "cam": 0},
		{"name": "04_overcast", "weather": WeatherModel.Type.OVERCAST, "time": 14.0, "s": 600.0, "speed": 12.0, "throttle": 0.4, "brake": 0.0, "cam": 0},
		{"name": "05_rain", "weather": WeatherModel.Type.RAIN, "time": 15.0, "s": 780.0, "speed": 14.0, "throttle": 0.45, "brake": 0.0, "cam": 0},
		{"name": "06_thunderstorm", "weather": WeatherModel.Type.THUNDERSTORM, "time": 18.6, "s": 900.0, "speed": 10.0, "throttle": 0.35, "brake": 0.0, "cam": 0, "flash": true},
		{"name": "07_snow", "weather": WeatherModel.Type.SNOW, "time": 10.5, "s": 1020.0, "speed": 10.0, "throttle": 0.35, "brake": 0.0, "cam": 0, "season": WeatherModel.Season.WINTER},
		{"name": "08_fog", "weather": WeatherModel.Type.FOG, "time": 8.2, "s": 1140.0, "speed": 8.0, "throttle": 0.3, "brake": 0.0, "cam": 0},
		{"name": "09_clear_dusk", "weather": WeatherModel.Type.CLEAR, "time": 18.1, "s": 1260.0, "speed": 10.0, "throttle": 0.35, "brake": 0.0, "cam": 0},
		{"name": "10_clear_night", "weather": WeatherModel.Type.CLEAR, "time": 22.0, "s": 240.0, "speed": 10.0, "throttle": 0.35, "brake": 0.0, "cam": 0},
		{"name": "11_cab_view", "weather": WeatherModel.Type.CLEAR, "time": 15.0, "s": 300.0, "speed": 15.0, "throttle": 0.5, "brake": 0.0, "cam": 1},
		{"name": "12_settings_routes", "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 11.5, "s": 300.0, "speed": 8.0, "throttle": 0.3, "brake": 0.0, "cam": 0, "overlay_open": true, "overlay_page": "routes"},
		{"name": "13_settings_vehicles", "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 11.5, "s": 300.0, "speed": 8.0, "throttle": 0.3, "brake": 0.0, "cam": 0, "overlay_open": true, "overlay_page": "vehicles"},
		{"name": "14_plugins_content", "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 11.5, "s": 300.0, "speed": 8.0, "throttle": 0.3, "brake": 0.0, "cam": 0, "overlay_open": true, "overlay_page": "plugins", "plugin_subtab": "content"},
		{"name": "15_gui_mods", "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 11.5, "s": 300.0, "speed": 8.0, "throttle": 0.3, "brake": 0.0, "cam": 0, "overlay_open": true, "overlay_page": "plugins", "plugin_subtab": "mods"},
		{"name": "16_lineside_view", "weather": WeatherModel.Type.CLEAR, "time": 16.2, "s": 480.0, "speed": 14.0, "throttle": 0.45, "brake": 0.0, "cam": 2},		{"name": "17_rain_lineside_splash", "weather": WeatherModel.Type.RAIN, "time": 15.0, "s": 820.0, "speed": 12.0, "throttle": 0.4, "brake": 0.0, "cam": 2, "prime_rain": true},
		{"name": "18_rain_cab_windshield", "weather": WeatherModel.Type.RAIN, "time": 15.0, "s": 300.0, "speed": 15.0, "throttle": 0.5, "brake": 0.0, "cam": 1, "prime_rain": true},
		{"name": "19_frost_dawn", "weather": WeatherModel.Type.CLEAR, "time": 7.2, "s": 600.0, "speed": 10.0, "throttle": 0.35, "brake": 0.0, "cam": 0, "overrides": {"frost": 0.85}},
		{"name": "20_weather_panel", "weather": WeatherModel.Type.RAIN, "time": 15.3, "s": 240.0, "speed": 10.0, "throttle": 0.35, "brake": 0.0, "cam": 1, "prime_rain": true, "weather_panel": true, "overrides": {"wind": 0.7, "rain": 0.8, "snow": 0.2}},
		{"name": "21_snow_thin", "weather": WeatherModel.Type.SNOW, "time": 10.5, "s": 1020.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 2, "season": WeatherModel.Season.WINTER, "snow_thickness": 0},
		{"name": "22_snow_medium", "weather": WeatherModel.Type.SNOW, "time": 10.5, "s": 1020.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 2, "season": WeatherModel.Season.WINTER, "snow_thickness": 1},
		{"name": "23_snow_heavy", "weather": WeatherModel.Type.SNOW, "time": 10.5, "s": 1020.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 2, "season": WeatherModel.Season.WINTER, "snow_thickness": 2},
		{"name": "24_signal_hud_yellow", "weather": WeatherModel.Type.CLEAR, "time": 15.2, "s": 280.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 0, "signal_test": "yellow"},
		{"name": "25_signal_panel_red", "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 11.5, "s": 280.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 0, "overlay_open": true, "overlay_page": "signals", "signal_test": "red"},
		{"name": "26_train_diagram", "weather": WeatherModel.Type.CLEAR, "time": 15.4, "s": 420.0, "speed": 42.0, "throttle": 0.45, "brake": 0.0, "cam": 0, "overlay_open": true, "overlay_page": "diagram"},
		{"name": "27_train_diagram_zoom", "weather": WeatherModel.Type.CLEAR, "time": 15.4, "s": 420.0, "speed": 42.0, "throttle": 0.45, "brake": 0.0, "cam": 0, "overlay_open": true, "overlay_page": "diagram", "diagram_zoom": 2.6, "diagram_focus": "active"},
		{"name": "28_thunder_rain", "weather": WeatherModel.Type.THUNDER_RAIN, "time": 18.2, "s": 900.0, "speed": 10.0, "throttle": 0.35, "brake": 0.0, "cam": 0, "flash": true},
		{"name": "29_autumn_litter", "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 15.0, "s": 1020.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 2, "season": WeatherModel.Season.AUTUMN, "overrides": {"wind": 0.55}},
		{"name": "30_winter_bare", "weather": WeatherModel.Type.CLEAR, "time": 13.0, "s": 1020.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 2, "season": WeatherModel.Season.WINTER},
	]
	var only := String(args.get("capture-only", "")).strip_edges()
	for shot in shots:
		var sd: Dictionary = shot
		if only != "" and not _capture_shot_matches(String(sd["name"]), only):
			continue
		_set_capture_shot_state(sd)
		if bool(sd.get("flash", false)):
			await _wait_frames(40)
			weather_model.trigger_lightning()
			await _wait_frames(2)
		else:
			await _wait_frames(42)
		if sd.has("diagram_zoom") and String(sd.get("diagram_focus", "")) == "active":
			hud.train_diagram.focus_active(float(sd.get("diagram_zoom", 1.0)))
			await _wait_frames(2)
		await _save_capture_png(String(sd["name"]))
	var capture_mod_ids := String(args.get("capture-mods", "")).split(",", false)
	var mod_shot_idx := 17
	if only != "":
		capture_mod_ids = PackedStringArray()
	for raw_id in capture_mod_ids:
		var mid := String(raw_id).strip_edges()
		if mid == "" or not gui_mods.mods.has(mid):
			continue
		for other_id in gui_mods.load_order:
			if other_id != mid and bool(gui_mods.mods[other_id]["enabled"]):
				gui_mods.set_enabled(String(other_id), false)
		if not gui_mods.set_enabled(mid, true):
			continue
		_set_capture_shot_state({
			"weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 11.5, "s": 300.0,
			"speed": 8.0, "throttle": 0.3, "brake": 0.0, "cam": 0,
			"overlay_open": true, "overlay_page": "plugins", "plugin_subtab": "mods",
		})
		await _wait_frames(42)
		await _save_capture_png("%02d_%s_center" % [mod_shot_idx, mid])
		mod_shot_idx += 1
		_set_capture_shot_state({
			"weather": WeatherModel.Type.CLEAR, "time": 15.2, "s": 240.0,
			"speed": 16.5, "throttle": 0.55, "brake": 0.0, "cam": 0,
			"overlay_open": false,
		})
		await _wait_frames(32)
		await _save_capture_png("%02d_%s_hud" % [mod_shot_idx, mid])
		mod_shot_idx += 1
	hud.set_overlay_visible(false)
	hud.set_weather_panel_visible(false)
	if only == "":
		var frames := 0
		var t0 := Time.get_ticks_usec()
		while Time.get_ticks_usec() - t0 < 3000000:
			await get_tree().process_frame
			frames += 1
		var avg_fps := float(frames) / ((Time.get_ticks_usec() - t0) / 1000000.0)
		var st := scenery.get_stats()
		print("[capture] perf_fps=%.1f frames=%d" % [avg_fps, frames])
		print("[capture] summary scenery_total=%d scenery_active=%d chunks=%d plugins=%d/%d model=%s" % [int(st["total_instances"]), int(st["active_instances"]), int(st["chunks"]), plugins.enabled_count(), plugins.plugins.size(), str(train_node.model_info)])
		if snow_field != null:
			var ss: Dictionary = snow_field.get_stats()
			print("[capture] snow_probes queries=%d cache=%d hits=%d misses=%d masks=%d" % [int(ss["queries_total"]), int(ss["cache_cells"]), int(ss["hits_total"]), int(ss["misses_total"]), int(ss["collider_shapes"])])
	get_tree().quit()

func _capture_shot_matches(shot_name: String, filter: String) -> bool:
	for tok in filter.split(",", false):
		var t := tok.strip_edges()
		if t != "" and shot_name.contains(t):
			return true
	return false





# ================================================================ 线路编辑 / 任务编辑（独立于驾驶模式）
func _setup_editors() -> void:
	route_editor = JHRailRouteEditor.new()
	route_editor.name = "RouteEditor"
	add_child(route_editor)
	route_editor.setup(self)
	route_editor.closed.connect(_on_editor_closed)
	task_editor = JHRailTaskEditor.new()
	task_editor.name = "TaskEditor"
	add_child(task_editor)
	task_editor.setup(self)
	task_editor.closed.connect(_on_editor_closed)

func _editor_open() -> bool:
	return (route_editor != null and route_editor.is_open()) or (task_editor != null and task_editor.is_open())

func open_route_editor(tab_id: String = "") -> void:
	if route_editor == null:
		return
	if task_editor != null and task_editor.is_open():
		task_editor.close_editor()
	_enter_editor_mode()
	route_editor.open(tab_id)

func open_task_editor(tab_id: String = "") -> void:
	if task_editor == null:
		return
	if route_editor != null and route_editor.is_open():
		route_editor.close_editor()
		if route_editor.is_open(): return
	_enter_editor_mode()
	task_editor.open(tab_id)

func _enter_editor_mode() -> void:
	_editor_camera_locked = true
	_cam_pointer_down = false
	_cam_drag_moved = false
	_last_hover_target = -2
	if cam_rig != null:
		cam_rig.enter_free()
		cam_rig.hover_target = -1
		cam_rig.follow_allowed = false
		cam_rig.free_solids.clear()
	if train_node != null:
		train_node.visible = false
	_reset_player()
	sync_static_vehicles(current_route_doc)
	_refresh_editor_free_solids()
	_clear_coupler_hover()
	if home != null and home.is_open():
		home.close_home()
	if hud != null:
		hud.set_overlay_visible(false)
		hud.set_weather_panel_visible(false)
		hud.set_root_visible(false)
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)

func _on_editor_closed() -> void:
	_editor_camera_locked = false
	if cam_rig != null:
		cam_rig.follow_allowed = true
		cam_rig.free_solids.clear()
	if train_node != null:
		train_node.visible = current_route_id != "blank"
		if train_node.model_root != null: train_node.model_root.visible = true
		if train_node.trailer_visual != null: train_node.trailer_visual.visible = true
	_sync_vegetation_paint_mode()
	if _editor_open():
		return
	_reset_camera_pointer()
	if capture_mode:
		return
	if home != null:
		home.open_home()
	elif hud != null:
		hud.set_root_visible(_hud_visible)

func get_or_create_route_doc() -> JHRailRouteDoc:
	if current_route_doc != null and String(current_route_doc.route_id) == current_route_id:
		return current_route_doc
	var saved := JHRailRouteDoc.load_saved(current_route_id)
	if saved != null:
		current_route_doc = saved
		return current_route_doc
	var preset := JHCatalog.route_by_id(current_route_id)
	if preset.is_empty():
		preset = JHRailRouteDoc.default_catalog_route()
	current_route_doc = JHRailRouteDoc.from_catalog(preset, track)
	return current_route_doc

func set_current_route_doc(doc: JHRailRouteDoc) -> void:
	if doc == null:
		return
	current_route_doc = doc
	if String(doc.route_id) != "":
		current_route_id = String(doc.route_id)
	JHRailPrefs.save_patch({"route_id": current_route_id,"test_route_revision":JHCatalog.DEFAULT_ROUTE})
	if hud != null:
		hud.set_route_info(_route_info())

func get_or_create_task_doc() -> JHRailTaskDoc:
	var tasks := preload("res://src/plugins/task_catalog.gd").enabled(plugins)
	var selected := hud.selected_task_plugin if hud != null else ""
	if selected.is_empty() and not tasks.is_empty():
		selected = String(tasks.keys()[0])
	var source: JHRailTaskDoc = tasks.get(selected)
	if current_task_doc != null and (source == null or current_task_doc.task_id == source.task_id):
		return current_task_doc
	if source != null:
		current_task_doc = source
	else:
		current_task_doc = JHRailTaskDoc.new()
	return current_task_doc

func set_current_task_doc(doc: JHRailTaskDoc) -> void:
	if doc == null:
		return
	current_task_doc = doc

func _apply_editor_scenery_overrides(doc: JHRailRouteDoc) -> void:
	if doc == null:
		return
	scenery_overrides["density"] = clampf(float(doc.scenery.get("density", 1.0)), 0.4, 1.6)
	scenery_overrides["rail_scatter"] = bool(doc.scenery.get("rail_scatter", false))
	scenery_overrides["tree_density"] = clampf(float(doc.scenery.get("tree_density", 1.0)), 0.0, 2.5)
	scenery_overrides["house_density"] = clampf(float(doc.scenery.get("house_density", 1.0)), 0.0, 2.5)
	scenery_overrides["near_density"] = clampf(float(doc.scenery.get("near_density", 1.0)), 0.0, 2.5)
	var raw_w = doc.scenery.get("weights", {})
	var w_in: Dictionary = raw_w if raw_w is Dictionary else {}
	var w_out := {}
	for k in w_in.keys():
		w_out[String(k)] = clampf(float(w_in[k]), 0.0, 3.0)
	scenery_overrides["weights"] = w_out
	if grass != null and grass.has_method("set_herb_weights"):
		grass.set_herb_weights(w_out)

## 植被系统（画刷 + 手植层 + 手绘草区）的懒创建；目录与地形切线后会重挂。
func _ensure_vegetation_systems() -> bool:
	if scenery == null or field == null:
		return false
	if vegetation_layer == null or not is_instance_valid(vegetation_layer):
		vegetation_layer = VegetationLayer.new()
		vegetation_layer.name = "VegetationLayer"
		add_child(vegetation_layer)
	if vegetation_layer.field != field:
		vegetation_layer.setup(field, scenery.catalog)
	if vegetation_brush == null or not is_instance_valid(vegetation_brush):
		vegetation_brush = VegetationBrush.new()
		vegetation_brush.name = "VegetationBrush"
		add_child(vegetation_brush)
		vegetation_brush.setup(field, track, scenery.catalog, vegetation_layer, current_route_doc)
		vegetation_brush.road_block = Callable(self, "_road_blocks_scenery")
		vegetation_brush.changed.connect(_on_vegetation_brush_changed)
		vegetation_brush.status.connect(_on_vegetation_brush_status)
	else:
		vegetation_brush.field = field
		vegetation_brush.track = track
		vegetation_brush.catalog = scenery.catalog
		vegetation_brush.layer = vegetation_layer
	if cam_rig != null:
		vegetation_brush.cam = cam_rig.cam
	return true

## 把线路文档的绿植数据落到世界：手植树整层重画、草区重铺、禁植区交给自动散布。
func _apply_vegetation_doc(doc: JHRailRouteDoc, _regen_scenery: bool = false) -> void:
	if doc == null:
		doc = JHRailRouteDoc.load_saved(current_route_id)
		if doc == null:
			if is_instance_valid(vegetation_layer):
				vegetation_layer.clear()
			if is_instance_valid(grass):
				grass.set_painted_grass([], [], [], [])
			return
	if not _ensure_vegetation_systems():
		return
	current_route_doc = doc
	if vegetation_brush != null:
		vegetation_brush.doc = doc
	if vegetation_layer != null:
		vegetation_layer.catalog = scenery.catalog if scenery != null else {}
		vegetation_layer.apply(doc.painted_trees())
	if grass != null and is_instance_valid(grass):
		grass.set_painted_grass(doc.grass_zones(), doc.vegetation_groups("grass"), doc.keep_clear_areas(), doc.grass_clear_areas())
	scenery.set_painted_clear(doc.keep_clear_areas())
	_veg_groups_dirty.clear()
	_veg_grass_dirty = false
	_veg_clear_dirty = false

func _on_vegetation_brush_changed(reason: String) -> void:
	var now := Time.get_ticks_msec()
	if route_editor != null and route_editor.is_open() and now - _veg_stats_last_ms >= 200:
		_veg_stats_last_ms = now
		route_editor._refresh_vegetation_stats()
	match reason:
		"grass":
			_veg_grass_dirty = true
			var zones: Array = vegetation_brush.doc.grass_zones()
			if zones.size() >= 900:
				_veg_groups_dirty["*"] = true
			else:
				_veg_groups_dirty[zones.back().group] = true
		"erase":
			_veg_grass_dirty = true
			_veg_clear_dirty = true
			_veg_groups_dirty["*"] = true

func _schedule_vegetation_refresh() -> void:
	_veg_groups_dirty.clear()
	_veg_grass_dirty = true

func _on_vegetation_brush_status(text: String) -> void:
	if route_editor != null and route_editor.is_open():
		route_editor._set_status(text)

## 连续拖动时合并遮罩更新；松键补齐最后一笔，不重建未改动的层。
func _flush_vegetation_grass(force: bool = false) -> void:
	if not _veg_grass_dirty or current_route_doc == null or grass == null:
		return
	var now := Time.get_ticks_msec()
	if not force and now - _veg_grass_last_ms < 420:
		return
	_veg_grass_dirty = false
	_veg_grass_last_ms = now
	var doc := current_route_doc
	if _veg_groups_dirty.is_empty():
		grass.set_painted_grass(doc.grass_zones(), doc.vegetation_groups("grass"), doc.keep_clear_areas(), doc.grass_clear_areas())
	else:
		grass.refresh_painted_masks(doc.grass_zones(), doc.vegetation_groups("grass"), doc.keep_clear_areas(), _veg_groups_dirty, doc.grass_clear_areas())
	_veg_groups_dirty.clear()

func _flush_vegetation_keep_clear(force: bool = false) -> void:
	if not _veg_clear_dirty or current_route_doc == null or scenery == null:
		return
	var now := Time.get_ticks_msec()
	if not force and now - _veg_clear_last_ms < 160:
		return
	_veg_clear_dirty = false
	_veg_clear_last_ms = now
	scenery.set_painted_clear(current_route_doc.keep_clear_areas())

func _route_camera_active() -> bool:
	return route_editor != null and route_editor.is_open() and not (task_editor != null and task_editor.is_open())

func _sync_vegetation_paint_mode() -> void:
	var water := _route_camera_active() and (route_editor.active_tab in ["water","ground","scenery"] or (route_editor.active_tab=="railway" and route_editor.rail_tool in ["speed","fence","catenary"]))
	var want: bool = water or (_route_camera_active() and route_editor.active_tab == "vegetation" and route_editor.doc.vegetation_tool().get("mode") != "auto_scatter")
	if vegetation_brush != null:
		vegetation_brush.box_editor = route_editor
		vegetation_brush.water_editor = route_editor if water else null
	if want == _veg_mode_active:
		return
	_veg_mode_active = want
	if want:
		if not _ensure_vegetation_systems():
			_veg_mode_active = false
			return
		current_route_doc = route_editor.doc
		vegetation_brush.box_editor = route_editor
		vegetation_brush.water_editor = route_editor if water else null
		vegetation_brush.doc = current_route_doc
		vegetation_brush.set_active_on(true)
		if cam_rig != null and cam_rig.cam != null:
			_enter_free_view()
	else:
		_finish_brush_stroke()
		if vegetation_brush != null:
			vegetation_brush.set_active_on(false)
		_flush_vegetation_grass(true)
		_flush_vegetation_keep_clear(true)

func _route_view_contains(pos: Vector2) -> bool:
	if get_tree().has_group("choice_overlay"):
		return false
	if not _route_camera_active() or not get_viewport().get_visible_rect().has_point(pos):
		return false
	if route_editor.root.has_node("CoachOptions") or route_editor.root.has_node("BodyInfoPanel"): return false
	for id in ["AIButton","AIStudio"]:
		var widget := route_editor.root.get_node_or_null(id) as Control
		if widget != null and widget.is_visible_in_tree() and widget.get_global_rect().has_point(pos):
			return false
	if route_editor.tree_picker != null and route_editor.tree_picker.get_global_rect().has_point(pos):
		return false
	var history := route_editor.root.get_node_or_null("StrokeHistory") as Control
	if history != null and history.get_global_rect().has_point(pos):
		return false
	return not route_editor.column.get_global_rect().has_point(pos)

## 每帧只拾取最新光标；左键环顾、点地飞行和滚轮缩放沿用行车处理器。
func _handle_vegetation_input(event: InputEventMouse) -> bool:
	if _route_camera_active() and route_editor.active_tab == "vehicles":
		var placing := route_editor._vehicle_mode == "place"
		if event is InputEventMouseMotion and _vehicle_dragging:
			route_editor.vehicle_drag_preview(event.position, cam_rig.cam)
			return true
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and not placing:
			if event.pressed and not event.canceled:
				if route_editor._vehicle_mode == "erase":
					route_editor.vehicle_click(event.position,cam_rig.cam)
				else:
					_vehicle_dragging = route_editor.vehicle_drag_start(event.position, cam_rig.cam)
			else:
				if _vehicle_dragging and not event.canceled:
					route_editor.vehicle_drag_end(event.position, cam_rig.cam)
				elif _vehicle_dragging:
					route_editor.cancel_vehicle_drag()
				_vehicle_dragging = false
			return true
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and placing:
			if event.pressed and not event.canceled:
				route_editor.vehicle_click(event.position,cam_rig.cam)
			return true
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and route_editor._vehicle_mode == "erase":
			if event.pressed:
				_cam_pointer_down = true
				_cam_drag_moved = false
				_cam_press_pos = event.position
			else:
				var click := _cam_pointer_down and not _cam_drag_moved and event.position.distance_to(_cam_press_pos) < 6.0
				_reset_camera_pointer()
				if not placing and click and not event.canceled: route_editor.vehicle_click(event.position,cam_rig.cam)
			return true
		return false
	if _route_camera_active() and route_editor.active_tab=="railway" and route_editor.rail_tool in ["move","delete","add"] and cam_rig.cam != null:
		return route_editor.rail_input(event,cam_rig.cam)
	if not _veg_mode_active or vegetation_brush == null or cam_rig.mode == CameraRig.Mode.INTERIOR:
		return false
	_veg_position = event.position
	if event is InputEventMouseMotion:
		_veg_pending = true
		return vegetation_brush.stroke_active
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed and not _cam_pointer_down:
			_veg_pending = false
			vegetation_brush.press(event.position)
		elif not event.pressed:
			_finish_brush_stroke()
		return true
	if event is InputEventMouseButton and event.pressed:
		_veg_pending = true
	return vegetation_brush.stroke_active

func _update_brush_pointer() -> void:
	if _cam_pointer_down or cam_rig.mode == CameraRig.Mode.INTERIOR or not _route_view_contains(_mouse_screen_pos):
		vegetation_brush.clear_hover()
		return
	if not _veg_pending and _veg_camera == cam_rig.cam.global_transform:
		return
	_veg_camera = cam_rig.cam.global_transform
	_veg_pending = false
	if vegetation_brush.stroke_active:
		vegetation_brush.drag(_veg_position)
	else:
		vegetation_brush.pick(_mouse_screen_pos)

func _finish_brush_stroke() -> void:
	if vegetation_brush == null or not vegetation_brush.stroke_active:
		return
	if _veg_pending and _route_view_contains(_veg_position):
		vegetation_brush.drag(_veg_position)
	_veg_pending = false
	vegetation_brush.release()
	if _route_camera_active():
		route_editor._refresh_vegetation_stats()
	_flush_vegetation_grass(true)
	_flush_vegetation_keep_clear(true)

func apply_editor_route(doc: JHRailRouteDoc, rebuild_track: bool) -> void:
	if doc == null:
		return
	current_route_doc = doc
	if doc.route_id != "":
		current_route_id = String(doc.route_id)
	if rebuild_track:
		if doc.route_id == "blank":
			sync_rail_links(doc)
			return
		if track != null and field != null and terrain != null and _route_camera_active() and track.curve.closed == (not JHCatalog.is_open_line(doc.route_id)):
			_edit_line(doc)
			return
		if doc.route_id in ["default","blank"]:
			_apply_route_choice(doc.route_id,int(JHCatalog.route_by_id(doc.route_id).seed))
	else:
		_apply_editor_ground_and_spacing(doc)

func _apply_editor_ground_and_spacing(doc: JHRailRouteDoc) -> void:
	if field == null or terrain == null:
		return
	var tunnel_sig_before := _tunnel_span_signature()
	field.apply_terrain_params(doc.terrain_params())
	var tunnel_changed := _tunnel_span_signature() != tunnel_sig_before
	var spacing_changed := not is_equal_approx(_editor_built_sleeper, float(doc.sleeper_spacing_m)) or not is_equal_approx(_editor_built_mast, float(doc.mast_spacing_m))
	var finish: Dictionary = track_nodes["materials"]
	var style_changed := doc.bed_style != String(finish.bed_style) or doc.sleeper_style != String(finish.sleeper_style)
	if spacing_changed or tunnel_changed or style_changed:
		_rebuild_track_node(doc)
	_rebuild_tunnels()
	terrain.rebuild(field)
	sync_rail_links(doc)
	_refresh_slope_protection()
	if grass != null:
		grass.refresh_terrain(field, scenery.building_pads if scenery != null else [])
	if snow_field != null:
		snow_field.set_terrain(field)
	if weather != null:
		weather.set_terrain(field)
	_apply_wetness(weather_model.wetness, weather_model.snow_cover, weather_model.frost)
	if pedestrians != null and is_instance_valid(pedestrians):
		pedestrians.rebuild()
	_rebuild_rural_utilities(current_scenery_seed)
	if hud != null:
		hud.set_route_info(_route_info())
	if spacing_changed:
		print("[editor] 轨道结构已重铺：轨枕 %.2f m / 支柱 %.0f m → %d 根轨枕 / %d 根支柱" % [float(doc.sleeper_spacing_m), float(doc.mast_spacing_m), int(track_nodes["stats"]["sleepers"]), int(track_nodes["stats"]["masts"])])

func _saved_track_options() -> Dictionary:
	var opts := {"tunnel_spans": field.tunnel_spans}
	var saved := JHRailRouteDoc.load_saved(current_route_id)
	if saved != null:
		opts["bed_style"] = saved.bed_style
		opts["sleeper_style"] = saved.sleeper_style
		# 启动/换线时同样按线路文档铺设“线路附属”，否则重启后围栏等附属会消失。
		if track != null and track.length > 0.0:
			var acc := {}
			for spec in JHRailRouteDoc.ACCESSORY_SPECS:
				var aid := String(spec["id"])
				var spans := saved.accessory_allowed_spans(track, aid)
				acc[aid] = saved.accessory_options(aid,scenery.catalog if scenery!=null else {},spans)
			opts["accessories"] = acc
	if demo_fence and track != null and track.length > 0.0:
		# 临时：整环两侧连续护栏，隧道口由 TrackBuilder 自动扣掉。
		opts["accessories"] = {"fence": {"enabled": true, "spans": [Vector2(0.0, track.length)]}}
	return opts

func _track_build_options(doc: JHRailRouteDoc, p_track: TrackPath) -> Dictionary:
	var acc := {}
	for spec in JHRailRouteDoc.ACCESSORY_SPECS:
		var aid := String(spec["id"])
		var spans := doc.accessory_allowed_spans(p_track, aid)
		acc[aid] = doc.accessory_options(aid,scenery.catalog if scenery!=null else {},spans)
	return {
		"bed_style": doc.bed_style, "sleeper_style": doc.sleeper_style,
		"sleeper_spacing": float(doc.sleeper_spacing_m),
		"mast_spacing": float(doc.mast_spacing_m),
		"accessories": acc,
		"tunnel_spans": field.tunnel_spans if field != null else [],
	}

func _tunnel_span_signature() -> String:
	if field == null or field.tunnel_spans.is_empty():
		return ""
	var parts := PackedStringArray()
	for sp in field.tunnel_spans:
		parts.append("%.1f-%.1f" % [float(sp["s0"]), float(sp["s1"])])
	return ",".join(parts)

func _tunnel_plaque_text() -> String:
	match current_route_id:
		"chengyu_1999":
			return "成渝隧道"
		"guangnan_2001":
			return "广南隧道"
		_:
			return "京沪隧道"

func _rebuild_tunnels() -> void:
	if tunnels != null and is_instance_valid(tunnels):
		if tunnels.get_parent() != null:
			tunnels.get_parent().remove_child(tunnels)
		tunnels.queue_free()
	tunnels = null
	if track == null or field == null:
		return
	if not track.curve.closed: return
	var res := TunnelGenerator.build(track, field, {"plaque_text": _tunnel_plaque_text(),"portal_kind":current_route_doc.ground.get("portal_kind","auto") if current_route_doc!=null else "auto"})
	tunnels = res["root"] as Node3D
	add_child(tunnels)
	var stats: Dictionary = res.get("stats", {})
	if int(stats.get("tunnels", 0)) > 0:
		print("[tunnel] 自动生成 %d 座隧道 / %d 个洞门，总长 %.1f m，样式 %s" % [int(stats["tunnels"]), int(stats["portals"]), float(stats["total_length"]), str(stats["kinds"])])

func _rebuild_track_node(doc: JHRailRouteDoc, p_track: TrackPath = null) -> void:
	if doc.route_id == "blank":
		track_nodes.root.hide()
		return
	var use_track: TrackPath = p_track if p_track != null else track
	if use_track == null:
		return
	if track_nodes.has("root") and is_instance_valid(track_nodes["root"]):
		(track_nodes["root"] as Node).queue_free()
	track_nodes = TrackBuilder.build(use_track, _track_build_options(doc, use_track))
	add_child(track_nodes["root"])
	_editor_built_sleeper = float(doc.sleeper_spacing_m)
	_editor_built_mast = float(doc.mast_spacing_m)

func apply_editor_accessories(doc: JHRailRouteDoc) -> void:
	if doc == null or field == null or track == null:
		return
	current_route_doc = doc
	_rebuild_track_node(doc)
	sync_rail_links(doc)
	if hud != null:
		hud.set_route_info(_route_info())
	var stats: Dictionary = track_nodes.get("stats", {})
	print("[editor] 线路附属已重铺：接触网 %s（%d 支柱）· 围栏 %s（%d 立柱）" % [
		"整段铺设" if doc.accessory_enabled("catenary") else "关闭", int(stats.get("masts", 0)),
		"整段铺设" if doc.accessory_enabled("fence") else "关闭", int(stats.get("fence_posts", 0)),
	])

func apply_editor_ground_type(doc: JHRailRouteDoc) -> void:
	if doc == null or field == null or terrain == null:
		return
	current_route_doc = doc
	field.apply_terrain_params(doc.terrain_params())
	terrain.rebuild(field)
	_refresh_slope_protection()
	if grass != null:
		grass.refresh_terrain(field, scenery.building_pads if scenery != null else [])
	if snow_field != null:
		snow_field.set_terrain(field)
	if weather != null:
		weather.set_terrain(field)
	_apply_wetness(weather_model.wetness, weather_model.snow_cover, weather_model.frost)
	if pedestrians != null and is_instance_valid(pedestrians):
		pedestrians.rebuild()
	if hud != null:
		hud.set_route_info(_route_info())
	print("[editor] 地表类型 → %s (%s)" % [TerrainField.surface_name(String(doc.ground.get("surface_type", "meadow"))), String(doc.ground.get("surface_type", "meadow"))])

func apply_editor_signal(doc: JHRailRouteDoc) -> void:
	if doc == null or signal_system == null:
		return
	current_route_doc = doc
	signal_system.apply_layout(doc.signal_layout)
	signal_system.reset_runtime(train_sim.s, train_sim.train_length_m)
	if hud != null:
		hud.set_route_info(_route_info())
		hud.update_hud(_hud_data())

func apply_editor_scenery(doc: JHRailRouteDoc) -> void:
	if doc == null or scenery == null:
		return
	current_route_doc = doc
	_apply_editor_scenery_overrides(doc)
	if hud != null:
		var st := scenery.get_stats()
		hud.set_scenery_info(current_scenery_seed, float(scenery_overrides.get("density", 1.0)), int(st["total_instances"]), int(st["active_instances"]))
		hud.set_route_info(_route_info())
	var w_now: Dictionary = scenery_overrides.get("weights", {}) if scenery_overrides.get("weights", {}) is Dictionary else {}
	print("[editor] 景物/绿植已刷新：总密度 %.2f× · 乔木 %.2f× · 建筑 %.2f× · 权重覆盖 %d 项" % [float(scenery_overrides.get("density", 1.0)), float(scenery_overrides.get("tree_density", 1.0)), float(scenery_overrides.get("house_density", 1.0)), w_now.size()])

func _ensure_city_system() -> void:
	# 城市不接入世界（用户 2026-12-28：那个城市做的稀烂，不要接进来）。
	# CitySystem 及其工厂文件保持原样不动；这里不实例化，所有 city_system 判空分支自然跳过。
	return

func _all_pads() -> Array:
	var merged: Array = []
	if city_system != null and is_instance_valid(city_system):
		merged.append_array(city_system.pads)
	if scenery != null and is_instance_valid(scenery):
		merged.append_array(scenery.building_pads)
	return merged

func _apply_all_pads() -> void:
	if field == null:
		return
	var pads := _all_pads()
	field.set_pads(pads)
	if terrain != null and is_instance_valid(terrain):
		terrain.rebuild(field)
	_refresh_slope_protection()
	if farmland != null and is_instance_valid(farmland):
		farmland.refresh_pads(pads)
	if grass != null and is_instance_valid(grass):
		grass.refresh_terrain(field, pads)
	if snow_field != null and is_instance_valid(snow_field):
		snow_field.set_terrain(field)
	if weather != null and is_instance_valid(weather):
		weather.set_terrain(field)

func _city_build_and_wet() -> void:
	# 城市不接入：原来按文档矩形 plan/build CitySystem，现在整段不执行。
	return

func _prepare_city_from_saved_route() -> void:
	# 城市不接入：开局与换线路都不再规划城市区域，也不改动地形 pads。
	return

func apply_editor_environment(env: Dictionary, location: WeatherModel.Calendar = null) -> void:
	if env.is_empty() or weather_model == null:
		return
	if location != null:
		weather_model.set_calendar(location)
	_apply_editor_env_values(
		int(env.get("season", 3)), float(env.get("temp_c", 0.0)), int(env.get("weather", 0)),
		float(env.get("snow_cm", 8.0)), float(env.get("wind_pct", 20.0)),
		float(env.get("time_flow_x", 1.0)), float(env.get("time_hours", 6.5)), int(env.get("month", 0)), WeatherPanel.editor_values(env), bool(env.get("snow_depth_set",false)))

func apply_editor_task_environment(doc: JHRailTaskDoc) -> void:
	if doc == null:
		return
	_apply_editor_env_values(doc.season, doc.temp_c, doc.weather_type, doc.snow_cm, doc.wind_pct, doc.time_flow_x, fposmod(doc.start_sec / 3600.0, 24.0),0,doc.manual_weather,doc.snow_depth_set)

func _apply_editor_env_values(season_v: int, temp_c: float, weather_v: int, snow_cm: float, wind_pct: float, time_flow_x: float, time_hours: float, month: int = 0, manual_weather: Dictionary = {}, snow_depth_set := false) -> void:
	if weather_model == null:
		return
	var s := clampi(season_v, 0, 3)
	var w := clampi(weather_v, 0, WeatherModel.TYPE_COUNT - 1)
	var scm := clampf(snow_cm, 5.0, 26.0)
	weather_model.set_time(time_hours)
	if month > 0:
		weather_model.set_month(month)
		s = weather_model.season
	else:
		weather_model.set_season(s)
	weather_model.force(w, true, true)
	WeatherPanel.sync_overrides(weather_model,manual_weather)
	weather_model.set_snow_thickness_m(scm / 100.0)
	# The default depth is a thickness parameter, not an instruction to cover dry ground.
	weather_model.set_snow_cover(scm / 26.0 if snow_depth_set else -1.0)
	weather_model.time_scale = maxf(time_flow_x, 0.0) / 3600.0
	if terrain != null:
		terrain.set_season(s)
	_apply_wetness(weather_model.wetness, weather_model.snow_cover, weather_model.frost)
	if hud != null:
		hud.set_route_info(_route_info())
		hud.update_hud(_hud_data())
	print("[editor] 环境预览：%s %s %.1f°C 积雪 %.0f cm 风 %.0f%%（积雪独立于天气）" % [WeatherModel.SEASON_NAMES[s], weather_model.type_name(), weather_model.effective_temp(), scm, clampf(wind_pct, 0.0, 100.0)])

# ---------------------------------------------------------------- 编辑器捕获模式（仅 --capture-editor 时走）
func _run_editor_capture(kind: String) -> void:
	var edir := capture_dir
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(edir)):
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(edir))
	weather_model.auto_weather = false
	var warm_t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - warm_t0 < 1800:
		await get_tree().process_frame
	if home != null:
		home.close_home()
	if hud != null:
		hud.set_root_visible(false)
	if kind == "home-routes" or kind == "home-vehicles":
		capture_mode = false
		home.open_home()
		home.show_page("routes" if kind == "home-routes" else "vehicles")
		await _wait_frames(24)
		await _save_capture_png("editor_" + kind)
		capture_mode = true
		return
	var only := String(args.get("editor-tab", ""))
	if kind == "task":
		open_task_editor(only if only != "" else "mission")
		var ttabs: Array = ["mission", "route", "fleet", "timetable", "environment", "objective", "rules"]
		for tab in ttabs:
			if only != "" and tab != only:
				continue
			task_editor._on_tab_pressed(String(tab))
			if String(tab) == "environment":
				task_editor.doc.set_season(3)
				task_editor.doc.set_weather(WeatherModel.Type.CLEAR)
				task_editor.doc.set_temperature(24.0)
				task_editor.doc.set_snow_cm(18.0)
				task_editor.doc.set_wind_pct(32.0)
				task_editor._preview_task_env()
				task_editor._rebuild_panel()
			await _wait_frames(30)
			await _save_capture_png("editor_task_%s" % String(tab))
		return
	open_route_editor(only if only != "" else "railway")
	var rtabs: Array = ["railway", "ground", "scenery", "vegetation", "signal", "water", "environment"]
	for tab in rtabs:
		if only != "" and tab != only:
			continue
		route_editor._on_tab_pressed(String(tab))
		if String(tab) == "water":
			await _wait_frames(12)
			route_editor.water_tool = "lake"
			route_editor.finish_water_path([[-14,8,field.height_at(-14,8)],[0,8,field.height_at(0,8)]])
			# 水流是水体的属性：画完整片水再给它取起点/终点。
			var bodies: Array = route_editor.doc.water.get("strokes", [])
			if not bodies.is_empty():
				route_editor.doc.set_water_flow(bodies.size() - 1, "start", Vector2(-14.0, 8.0))
				route_editor.doc.set_water_flow(bodies.size() - 1, "end", Vector2(0.0, 8.0))
				refresh_route_water()
			await _save_capture_png("editor_route_water")
			continue
		elif String(tab) == "ground":
			route_editor._on_ground_type_selected("saline")
			await _wait_frames(4)
		await _wait_frames(30)
		await _save_capture_png("editor_route_%s" % String(tab))

func request_route_switch(route_id: String, seed_value: int) -> void:
	if _mobile_route != null and route_id == current_route_id and track_seed == seed_value:
		return
	_load_route_with_overlay(route_id, seed_value)

func _load_route_with_overlay(route_id: String, seed_value: int) -> void:
	_world_overlay_show(route_id)
	await get_tree().process_frame
	await get_tree().process_frame
	_apply_route_choice(route_id, seed_value)
	await _world_overlay_hide()
	if home != null and home.is_open() and home.has_method("refresh_state"):
		home.refresh_state()

func _world_overlay_show(route_id: String) -> void:
	_world_overlay_clear()
	var preset := JHCatalog.route_by_id(route_id)
	var route_name := String(preset.get("name", route_id))
	var layer := CanvasLayer.new()
	layer.name = "WorldBuildOverlay"
	layer.layer = 240
	var transition := LoadTransition.new()
	transition.name = "RouteLoadTransition"
	layer.add_child(transition)
	_world_overlay = layer
	add_child(layer)
	transition.play("route", _overlay_vehicles(), "正在载入线路", "《%s》· 正在读取线路资源" % route_name)

func _overlay_vehicles() -> Array[VehicleSpec]:
	if train_sim != null and train_sim.consist != null and not train_sim.consist.vehicles.is_empty():
		return train_sim.consist.vehicles
	return []

func _world_overlay_clear() -> void:
	if _world_overlay != null and is_instance_valid(_world_overlay):
		_world_overlay.queue_free()
	_world_overlay = null

func _world_overlay_hide() -> void:
	var layer := _world_overlay
	_world_overlay = null
	if layer == null or not is_instance_valid(layer):
		return
	var transition := layer.get_node_or_null("RouteLoadTransition") as JHRailLoadTransition
	if transition != null:
		await transition.finish()
	if is_instance_valid(layer):
		layer.queue_free()

func _reserved_line(x: float, z: float, margin: float) -> bool:
	return (x > -318-margin and x < -42+margin and absf(z)>230-margin) or (absf(x)<55+margin and absf(z+117)<110+margin) or field.distance_to_track(x,z)<5.5+margin

## ---------------------------------------------------------------- GPU 分项探针
## 触发：命令行 --gpu-probe，或 APK 里烘焙了 res://gpu_probe.json（导出时烘进包才有）。
## 做法：解除 30 帧上限；每个项目都按「参考 35 帧 → 关闭 35 帧」成对交替测 2 轮，取中位数里更快的一轮，
## 抵掉手机发热造成的整体漂移。delta 为正表示关掉它省下的帧时间占比。
func _gpu_probe_requested() -> bool:
	return args.has("gpu-probe") or FileAccess.file_exists("res://gpu_probe.json") \
			or FileAccess.file_exists("res://terrain_probe.json")

func _run_gpu_probe() -> void:
	Engine.max_fps = 0
	# 插帧会让帧间隔翻倍，分项耗时先关掉再测（探针结束即退出，不改用户偏好）。
	if OS.has_method("jh_zerofg"):
		OS.call("jh_zerofg", 0)
	print("[gpuprobe] device=%s android=%s render=%s scale=%.2f zerofg=%s" % [OS.get_model_name(), OS.get_version(), RenderingServer.get_current_rendering_method(), get_viewport().scaling_3d_scale, str(OS.call("jh_zerofg", -1)) if OS.has_method("jh_zerofg") else "n/a"])
	if home != null:
		home.visible = false
	if hud != null:
		hud.visible = false
	if splash != null:
		splash.visible = false
	if weather != null and weather.env != null:
		_probe_sky = weather.env.sky
	if FileAccess.file_exists("res://terrain_probe.json"):
		await _run_terrain_probe()
		return
	var base_scale: float = get_viewport().scaling_3d_scale
	var vs: Vector2 = get_viewport().get_visible_rect().size
	print("[gpuprobe] start viewport=%dx%d scale=%.2f" % [int(vs.x), int(vs.y), base_scale])
	var cases := [
		["all_scene_off", "all_off"],
		["no_weather", "weather"],
		["no_sky", "sky"],
		["no_fog", "fog"],
		["no_shadow", "shadow"],
		["no_scenery", "scenery"],
		["no_terrain", "terrain"],
		["no_grass", "grass"],
		["no_train", "train"],
		["no_rural", "rural"],
		["no_city", "city"],
		["half_res", "half_res"],
	]
	for item in cases:
		var key := String(item[1])
		var refs: Array = []
		var offs: Array = []
		for rep in 2:
			_probe_reset(base_scale)
			await _probe_frames(14)
			refs.append(await _probe_median(35))
			_probe_apply(key)
			if key == "half_res":
				get_viewport().scaling_3d_scale = base_scale * 0.5
			await _probe_frames(6)
			offs.append(await _probe_median(35))
		_probe_reset(base_scale)
		var ref_ms: float = minf(float(refs[0]), float(refs[1]))
		var off_ms: float = minf(float(offs[0]), float(offs[1]))
		var delta := (ref_ms - off_ms) / maxf(ref_ms, 0.001) * 100.0
		print("[gpuprobe] %-18s ref=%.1fms off=%.1fms delta=%+.1f%%  (refs %.1f/%.1f offs %.1f/%.1f)" % [
			String(item[0]), ref_ms, off_ms, delta, float(refs[0]), float(refs[1]), float(offs[0]), float(offs[1])])
	print("[gpuprobe] ---- fine ----")
	var fine := _probe_fine_targets()
	print("[gpuprobe] fine_targets=%d" % fine.size())
	for item in fine:
		await _probe_measure_nodes(String(item["label"]), item["nodes"])
	await _probe_frames(10)
	print("[gpuprobe] done")
	await get_tree().create_timer(1.0).timeout
	get_tree().quit()

## 回到满血状态：全可见、脚本全开、天空与雾恢复、渲染比例复位。
func _probe_reset(base_scale: float) -> void:
	_probe_apply("")
	get_viewport().scaling_3d_scale = base_scale

func _probe_apply(key: String) -> void:
	var off := key
	var hide_all := off == "all_off"
	var weather_scripts := true
	if weather != null:
		weather.visible = not hide_all and off != "weather"
		if off == "sky" or off == "fog":
			weather_scripts = false
		weather.process_mode = Node.PROCESS_MODE_INHERIT if weather_scripts else Node.PROCESS_MODE_DISABLED
		if weather.sun != null:
			weather.sun.shadow_enabled = off != "shadow"
		if weather.env != null:
			weather.env.background_mode = Environment.BG_COLOR if off == "sky" else Environment.BG_SKY
			weather.env.sky = null if off == "sky" else _probe_sky
			weather.env.fog_enabled = off != "fog"
	if grass != null:
		grass.visible = not (hide_all or off == "grass")
	if scenery != null:
		scenery.visible = not (hide_all or off == "scenery")
	if city_system != null:
		city_system.visible = not (hide_all or off == "city")
	if rural_utilities != null:
		rural_utilities.visible = not (hide_all or off == "rural")
	if road_system != null:
		road_system.visible = not (hide_all or off == "rural")
	if pedestrians != null:
		pedestrians.visible = not (hide_all or off == "rural")
	if birds != null:
		birds.visible = not hide_all
	if terrain != null:
		terrain.visible = not (hide_all or off == "terrain")
	if slope_protection != null:
		slope_protection.visible = not (hide_all or off == "terrain")
	if tunnels != null:
		tunnels.visible = not (hide_all or off == "rural")
	if snow_field != null and is_instance_valid(snow_field) and snow_field is Node3D:
		(snow_field as Node3D).visible = not hide_all
	if train_node != null:
		train_node.visible = not (hide_all or off == "train")

func _probe_frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func _probe_median(n: int) -> float:
	var times: Array = []
	var last := Time.get_ticks_usec()
	for i in n:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		times.append(float(now - last) / 1000.0)
		last = now
	times.sort()
	return float(times[times.size() / 2])

## ---------------- 地形专项探针 ----------------
## 触发：APK 里烘焙了 res://terrain_probe.json。移动端地形由 GroundCells 瓦片绘制，
## 材质与 Terrain.material 共用；本探针逐个关掉材质特性与绘制方式，看各占多少帧时间。
func _run_terrain_probe() -> void:
	await _probe_frames(30)
	print("[gpuprobe] terrain begin tiles=%d detail=%s snow_pass=%s" % [_probe_terrain_tiles().size(), str(terrain.material.detail_enabled), str(terrain.material.next_pass != null)])
	var cases := [
		["shadow", "地形·不投阴影"],
		["detail", "地形·去三平面detail"],
		["normal", "地形·去法线贴图"],
		["ao", "地形·去AO"],
		["rough", "地形·去粗糙度贴图"],
		["snow", "地形·去积雪next_pass"],
		["albedo", "地形·只留albedo"],
		["half", "地形·只画一半瓦片"],
		["occluder", "地形·去遮挡体"],
		["none", "地形·完全不画"],
	]
	for item in cases:
		var refs: Array = []
		var offs: Array = []
		for rep in 2:
			_probe_terrain_variant("")
			await _probe_frames(8)
			refs.append(await _probe_median(25))
			_probe_terrain_variant(String(item[0]))
			await _probe_frames(5)
			offs.append(await _probe_median(25))
		_probe_terrain_variant("")
		_probe_report(String(item[1]), refs, offs)
	await _probe_frames(10)
	print("[gpuprobe] terrain done")
	await get_tree().create_timer(1.0).timeout
	get_tree().quit()

func _probe_terrain_tiles() -> Array:
	var out: Array = []
	if terrain == null or terrain.mesh_instance == null:
		return out
	for n in terrain.mesh_instance.get_children():
		if n is MeshInstance3D:
			out.append(n)
	return out

func _probe_terrain_variant(key: String) -> void:
	if terrain == null or terrain.material == null:
		return
	var mat := terrain.material
	var tiles := _probe_terrain_tiles()
	if not has_meta("probe_terrain_saved"):
		set_meta("probe_terrain_saved", true)
		set_meta("probe_tex_albedo", mat.albedo_texture)
		set_meta("probe_tex_rough", mat.roughness_texture)
		set_meta("probe_pass_snow", mat.next_pass)
		set_meta("probe_flag_normal", mat.normal_enabled)
		set_meta("probe_flag_detail", mat.detail_enabled)
		set_meta("probe_flag_ao", mat.ao_enabled)
		if not tiles.is_empty():
			set_meta("probe_tile_shadow", (tiles[0] as GeometryInstance3D).cast_shadow)
	# 先全部还原，再按 key 打一个补丁。
	mat.albedo_texture = get_meta("probe_tex_albedo")
	mat.roughness_texture = get_meta("probe_tex_rough")
	mat.next_pass = get_meta("probe_pass_snow")
	mat.normal_enabled = bool(get_meta("probe_flag_normal"))
	mat.detail_enabled = bool(get_meta("probe_flag_detail"))
	mat.ao_enabled = bool(get_meta("probe_flag_ao"))
	for i in tiles.size():
		var tile := tiles[i] as MeshInstance3D
		tile.material_override = null
		tile.visible = true
		if has_meta("probe_tile_shadow"):
			tile.cast_shadow = int(get_meta("probe_tile_shadow"))
	var proxy := terrain.get_meta("mobile_proxy", null) as OccluderInstance3D
	if proxy != null:
		proxy.occluder = proxy.get_meta("probe_saved_occ", proxy.occluder)
		if not proxy.has_meta("probe_saved_occ"):
			proxy.set_meta("probe_saved_occ", proxy.occluder)
	match key:
		"shadow":
			for tile in tiles:
				(tile as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		"detail":
			mat.detail_enabled = false
		"normal":
			mat.normal_enabled = false
		"ao":
			mat.ao_enabled = false
		"rough":
			mat.roughness_texture = null
		"snow":
			mat.next_pass = null
		"albedo":
			var flat := StandardMaterial3D.new()
			flat.albedo_color = Color(1, 1, 1)
			flat.vertex_color_use_as_albedo = true
			flat.roughness = 1.0
			for tile in tiles:
				(tile as MeshInstance3D).material_override = flat
		"half":
			for i in tiles.size():
				if i % 2 == 1:
					(tiles[i] as MeshInstance3D).visible = false
		"occluder":
			if proxy != null:
				proxy.occluder = null
		"none":
			for tile in tiles:
				(tile as MeshInstance3D).visible = false

func _probe_report(label: String, refs: Array, offs: Array) -> void:
	var ref_ms: float = minf(float(refs[0]), float(refs[1]))
	var off_ms: float = minf(float(offs[0]), float(offs[1]))
	var delta := (ref_ms - off_ms) / maxf(ref_ms, 0.001) * 100.0
	print("[gpuprobe] %-26s ref=%.1fms off=%.1fms delta=%+.1f%%  (refs %.1f/%.1f offs %.1f/%.1f)" % [
		label, ref_ms, off_ms, delta, float(refs[0]), float(refs[1]), float(offs[0]), float(offs[1])])

func _probe_measure_nodes(label: String, nodes: Array) -> void:
	var refs: Array = []
	var offs: Array = []
	for rep in 2:
		_probe_show(nodes, true)
		await _probe_frames(10)
		refs.append(await _probe_median(35))
		_probe_show(nodes, false)
		await _probe_frames(6)
		offs.append(await _probe_median(35))
	_probe_show(nodes, true)
	_probe_report(label, refs, offs)

func _probe_show(nodes: Array, shown: bool) -> void:
	for n in nodes:
		if is_instance_valid(n) and n is Node3D:
			(n as Node3D).visible = shown

func _probe_push(groups: Dictionary, key: String, n: Node) -> void:
	if not groups.has(key):
		groups[key] = []
	groups[key].append(n)

func _probe_type_id(node_name: String) -> String:
	var tid := node_name.substr(3)
	if tid.ends_with("_LOD1"):
		tid = tid.substr(0, tid.length() - 5)
	return tid

## 农田一个作物会按 LOD 拆成 Crop_<key>_L0/L1，按 <key> 合并成一项测。
func _probe_crop_key(node_name: String) -> String:
	var i := node_name.rfind("_L")
	if i > 0 and node_name.length() - i <= 3 and node_name.substr(i + 2).is_valid_int():
		return node_name.substr(0, i)
	return node_name

## 细项清单：景物按目录 category 分组，其余子系统按各自子节点逐个列出。
func _probe_fine_targets() -> Array:
	var out: Array = []
	if scenery != null:
		var by_cat := {}
		for chunk in scenery.get_children():
			for n in chunk.get_children():
				if not (n is Node3D):
					continue
				var nm := String(n.name)
				if nm == "LeafLitter":
					_probe_push(by_cat, "leaf_litter", n)
					continue
				if not nm.begins_with("MM_"):
					continue
				var tid := _probe_type_id(nm)
				var cat := "other"
				var entry = scenery.catalog.get(tid, null)
				if entry is Dictionary:
					cat = String((entry as Dictionary).get("category", "other"))
				_probe_push(by_cat, cat, n)
		for cat in by_cat.keys():
			out.append({"label": "景物·" + String(cat), "nodes": by_cat[cat]})
	for pair in [["草地", grass], ["农田", farmland], ["城市", city_system], ["道路", road_system], ["乡村电网", rural_utilities], ["隧道", tunnels], ["信号", signal_system], ["列车", train_node], ["飞鸟", birds], ["行人", pedestrians]]:
		var host = pair[1]
		if host == null:
			continue
		var groups := {}
		for n in host.get_children():
			if not (n is Node3D):
				continue
			var key := String(n.name)
			if String(pair[0]) == "农田":
				key = _probe_crop_key(key)
			_probe_push(groups, key, n)
		for key in groups.keys():
			out.append({"label": String(pair[0]) + "·" + String(key), "nodes": groups[key]})
	if weather != null:
		for pair in [["天气·雨雪粒子", weather.rain_particles], ["天气·雪粒子", weather.snow_particles], ["天气·雨点涟漪", weather.impacts], ["天气·地面雾", weather.mist], ["天气·雾软化", weather.fog_soft_quad], ["天气·云层", weather.clouds_driver], ["天气·挡风雨", weather.get_node_or_null("WindshieldRainLayer")]]:
			var node = pair[1]
			if node != null and node is Node3D:
				out.append({"label": String(pair[0]), "nodes": [node]})
	return out



# ---------------- 联机：语音与对方车体 ----------------

func _setup_voice() -> void:
	voice_tones = JHRailUiTones.new()
	voice_tones.name = "UiTones"
	add_child(voice_tones)
	voice_audio = JHRailVoiceAudio.new()
	voice_audio.name = "VoiceAudio"
	add_child(voice_audio)
	voice_link = JHRailVoiceLink.new()
	voice_link.name = "VoiceLink"
	add_child(voice_link)
	remote_trains = JHRailRemoteTrains.new()
	remote_trains.name = "RemoteTrains"
	add_child(remote_trains)
	remote_trains.attach(track)
	voice_link.tone.connect(_on_voice_tone)
	voice_link.log_line.connect(_on_voice_log)
	voice_link.status_changed.connect(_on_voice_status_changed)
	voice_link.peer_state.connect(_on_peer_state)
	voice_link.peer_left.connect(_on_peer_left)
	voice_link.peers_changed.connect(_on_peers_changed)
	voice_link.voice_downlink.connect(_on_voice_downlink)
	voice_audio.voice_frame.connect(_on_voice_frame)
	var prefs := JHRailPrefs.load_data()
	var mic := String(prefs.get("voice_mic", ""))
	var out_dev := String(prefs.get("voice_out", ""))
	if mic != "":
		voice_audio.select_input_device(mic)
	if out_dev != "":
		voice_audio.select_output_device(out_dev)

func _on_voice_tone(kind: String) -> void:
	if voice_tones != null:
		voice_tones.play(kind)

func _on_voice_log(text: String) -> void:
	print("[voice] ", text)

func _on_voice_status_changed(state: String, detail: String) -> void:
	print("[voice] 状态 %s：%s" % [state, detail])
	if hud == null:
		return
	if state == JHRailVoiceLink.STATE_ONLINE:
		hud.show_toast(detail, "info")
	elif state == JHRailVoiceLink.STATE_OFFLINE and detail != "":
		hud.show_toast(detail, "warning")

func _on_voice_downlink(payload: PackedByteArray, _slot: int) -> void:
	if voice_audio != null:
		voice_audio.push_downlink(payload)

func _on_voice_frame(payload: PackedByteArray) -> void:
	if voice_link != null:
		voice_link.send_voice(payload)

func _on_peer_state(peer_id: String, st: Dictionary) -> void:
	if remote_trains == null:
		return
	remote_trains.apply_state(peer_id, st, current_route_id)

func _on_peer_left(peer_id: String, _reason: String) -> void:
	if remote_trains != null:
		remote_trains.remove_peer(peer_id)

func _on_peers_changed() -> void:
	if remote_trains == null or voice_link == null:
		return
	for pid in remote_trains.peer_ids():
		if not voice_link.peers.has(String(pid)):
			remote_trains.remove_peer(String(pid))

func _text_input_focused() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit

func _push_voice_state() -> void:
	if voice_link == null or train_sim == null:
		return
	var playing := train_node != null and train_node.is_horn_playing()
	if playing and not _horn_was_playing:
		_horn_serial += 1
	_horn_was_playing = playing
	var cls := train_sim.classification()
	var info := _route_info()
	var line_key := "%s#%d" % [current_route_id, track_seed]
	var line_label := "%s · %s" % [String(info.get("code", current_route_id)), String(info.get("name", ""))]
	voice_link.set_local_state({
		"route": current_route_id,
		"line": line_key,
		"line_label": line_label,
		"s": train_sim.s,
		"v": train_sim.v,
		"thr": train_sim.throttle,
		"brk": train_sim.brake,
		"dir": train_sim.direction,
		"no": String(cls.get("train_number", "")),
		"consist": consist_preset,
		"len": train_sim.train_length_m,
		"horn": _horn_serial,
		"emg": train_sim.emergency,
		"train": {
			"no": String(cls.get("train_number", "")),
			"consist": consist_preset,
			"route": current_route_id,
			"line": line_key,
			"line_label": line_label,
			"len": train_sim.train_length_m,
		},
	})

func _update_voice(delta: float, energy: float, mist: float, beam: float, darkness: float) -> void:
	if voice_link == null or voice_audio == null:
		return
	_push_voice_state()
	remote_trains.set_headlight(energy, mist, beam, darkness)
	var ptt := false
	if voice_link.is_online() and not _driving_blocked() and not _text_input_focused():
		var code := key_bindings.keycode("voice_ptt")
		ptt = code > 0 and Input.is_key_pressed(code)
	voice_audio.set_transmitting(ptt)
	_ptt_held = ptt

## 首页「联机」页要用的即时读数（电平、延迟、状态）。
func voice_snapshot() -> Dictionary:
	if voice_link == null:
		return {"state": "offline", "detail": "联机模块尚未就绪"}
	return {
		"state": voice_link.state,
		"detail": voice_link.status_detail,
		"address": voice_link.address,
		"code": voice_link.session_code,
		"name": voice_link.nickname,
		"rtt": voice_link.rtt_ms,
		"peers": voice_link.peer_count(),
		"error": voice_link.last_error,
		"mic_level": voice_audio.mic_level if voice_audio != null else 0.0,
		"peer_level": voice_audio.peer_level if voice_audio != null else 0.0,
		"transmitting": _ptt_held,
		"online": voice_link.is_online(),
	}

var _water_field_ref: TerrainField
var _water_doc_ref: JHRailRouteDoc
var _water_surfaces := {}
var _water_cells := {}
var _flood_dirty := false
const ROUTE_WATER_SHADER := preload("res://src/water/route_surface.gdshader")

func update_water_params(index: int, body: Dictionary) -> void:
	if not _water_surfaces.has(index):
		return
	var surface: MeshInstance3D = _water_surfaces[index]
	_flood_dirty = _flood_dirty or surface.position.y != float(body.level)
	surface.position.y = float(body.level)
	var mat: ShaderMaterial = surface.material_override
	mat.set_shader_parameter("mud",float(body.mud))
	mat.set_shader_parameter("speed",float(body.speed))

func refresh_route_water() -> void:
	_water_field_ref = field
	_water_doc_ref = current_route_doc
	for surface in _water_surfaces.values():
		surface.hide()
		surface.queue_free()
	_water_surfaces.clear()
	_water_cells.clear()
	_flood_dirty = true
	if field == null:
		return
	var offsets := {}
	var strokes: Array = current_route_doc.water.get("strokes",[]) if current_route_doc != null else []
	var sculpt_changed := field.set_sculpt(strokes)
	if not sculpt_changed and strokes.is_empty() and field.water_offsets.is_empty():
		return
	for i in strokes.size():
		var body: Dictionary = strokes[i]
		if body.kind in ["raise","dig","flatten"]: continue
		var depths := {}
		var weights := {}
		var directions := {}
		if body.get("box",false):
			var rect := JHRailRouteDoc.path_rect(body.path)
			var step := TerrainField.CELL_SIZE
			for x in range(ceili(rect.position.x/step),floori(rect.end.x/step)+1):
				for z in range(ceili(rect.position.y/step),floori(rect.end.y/step)+1):
					var cell := Vector2i(x,z)
					offsets[cell] = offsets.get(cell,0.0)+float(body.depth)*(1 if body.kind=="raise" else -1)
			continue
		var path: Array = JHRailRouteDoc.sample_path(body)
		for j in path.size():
			var radius := JHRailRouteDoc.water_radius_at(body,path[j])
			var depth := float(path[j][4]) if path[j].size()>4 else float(body.depth)
			var p := Vector2(path[j][0],path[j][1])
			var q: Array = path[maxi(0,j-1)]
			var u: Array = path[mini(path.size()-1,j+1)]
			if path[j].size()>5 and path[j][5]:
				q = path[j]
			if u.size()>5 and u[5]:
				u = path[j]
			var direction := Vector2(u[0]-q[0],u[1]-q[1]).normalized()
			var extent := ceili(radius / TerrainField.CELL_SIZE)+1
			var mid := Vector2i((p/TerrainField.CELL_SIZE).round())
			for x in range(mid.x-extent,mid.x+extent+1):
				for z in range(mid.y-extent,mid.y+extent+1):
					var cell := Vector2i(x,z)
					var pos := Vector2(cell)*TerrainField.CELL_SIZE
					if not field.in_bounds(pos.x,pos.y):
						continue
					var weight := 1.0-smoothstep(0.4,1.0,p.distance_to(pos)/radius)
					if weight*depth > float(depths.get(cell,0.0)):
						depths[cell] = weight*depth
						weights[cell] = weight
						directions[cell] = direction
		var verts := PackedVector3Array()
		var flow := PackedVector2Array()
		for cell in weights:
			var delta := float(depths[cell])
			offsets[cell] = float(offsets.get(cell,0.0)) + (delta if body.kind=="raise" else -delta)
			if body.kind not in ["lake","river"]:
				continue
			if not (weights.has(cell+Vector2i.ONE) and weights.has(cell+Vector2i.RIGHT) and weights.has(cell+Vector2i.DOWN)):
				continue
			_water_cells[cell] = i
			for corner in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE,Vector2i.ZERO,Vector2i.ONE,Vector2i.DOWN]:
				var pt := Vector2(cell+corner)*TerrainField.CELL_SIZE
				verts.append(Vector3(pt.x,0,pt.y))
				flow.append(directions[cell+corner])
		if verts.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_TEX_UV] = flow
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		var surface := MeshInstance3D.new()
		surface.mesh = mesh
		var mat := ShaderMaterial.new()
		mat.shader = ROUTE_WATER_SHADER
		surface.material_override = mat
		surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(surface)
		_water_surfaces[i] = surface
		update_water_params(i,body)
	if sculpt_changed or offsets != field.water_offsets:
		field.set_water_offsets(offsets)
		if not _rail_links.is_empty(): sync_rail_links(current_route_doc)
		if terrain != null:
			terrain.rebuild(field)
			_refresh_slope_protection()

func _edit_line(doc: JHRailRouteDoc) -> void:
	var old := track.control_points_xz()
	var points := doc.control_points
	if old == points:
		return
	_branch_run.clear()
	var first := 0
	while first < mini(old.size(),points.size()) and old[first]==points[first]:
		first += 1
	var tail := 0
	while tail < mini(old.size(),points.size())-first and old[-1-tail]==points[-1-tail]:
		tail += 1
	var bounds := Rect2(points[mini(first,points.size()-1)],Vector2.ZERO)
	for path in [old,points]:
		for i in range(first-3,path.size()-tail+3):
			bounds = bounds.expand(path[posmod(i,path.size())])
	var old_tunnels := not field.tunnel_spans.is_empty()
	var train_pos := track.sample_transform(train_sim.s).origin if train_sim != null else Vector3.ZERO
	var prior_frames := {}
	if track_nodes.has("stream"):
		for k in track_nodes.stream.blocks:
			prior_frames[k] = track_nodes.stream.block_frames(k)
	doc.build_track(track)
	var patch := field.edit_corridor(bounds)
	terrain.edit_patch(patch)
	_refresh_slope_protection()
	if track.seed_value == TrackPath.DEFAULT:
		_rebuild_track_node(doc)
	elif not track_nodes.has("stream"):
		var old_root: Node3D = track_nodes.root
		track_nodes = TrackBuilder.edit_sections(track,_track_build_options(doc,track),track_nodes)
		if old_root != track_nodes.root:
			old_root.queue_free()
			add_child(track_nodes.root)
		if old_tunnels or not field.tunnel_spans.is_empty():
			_rebuild_tunnels()
	else:
		track_nodes.stream.edit_line(_track_build_options(doc,track),prior_frames)
	if train_sim != null:
		train_sim.s = track.closest_s(train_pos)
		if train_node != null:
			train_node.set_track(track)
		if signal_system != null:
			signal_system.reset_for_track(track)
			signal_system.signalling.player_present = train_node.vehicle_count() > 0
			signal_system.apply_layout(doc.signal_layout)
			signal_system.reset_runtime(train_sim.s,train_sim.train_length_m)
	if hud != null:
		hud.set_route_info(_route_info())

var _rail_links := {}
# Vehicle stations are local to the visible edge, never the blank camera spline.
var vehicle_edges := {}

func vehicle_rail(rec: Dictionary) -> TrackPath:
	if rec.has("rail_edge"): return vehicle_edges.get(rec.rail_edge)
	return null if current_route_id == "blank" else track

func closest_vehicle_rail(point: Vector3) -> TrackPath:
	var best: TrackPath
	var distance := INF
	var rails := vehicle_edges.values()
	if current_route_id != "blank": rails.append(track)
	for rail: TrackPath in rails:
		var at := Yard.station(rail,{"x":point.x,"z":point.z})
		var pos := rail.sample_transform(at).origin
		var d := Vector2(pos.x-point.x,pos.z-point.z).length_squared()
		if d < distance:
			distance = d
			best = rail
	return best

func sync_rail_links(doc: JHRailRouteDoc) -> void:
	vehicle_edges.clear()
	var live := {}
	if doc != null:
		for edge in doc.rail_links:
			var a := doc.rail_pos(edge[0])
			var b := doc.rail_pos(edge[1])
			var from := Vector3(a.x,doc.rail_height(edge[0]),a.y)
			var dest := Vector3(b.x,doc.rail_height(edge[1]),b.y)
			var ends := [from,dest]
			var tangents := [(dest-from).normalized(),(from-dest).normalized()]
			var forks := [false,false]
			for i in 2:
				var neighbors := doc.rail_neighbors(edge[i])
				if neighbors.size()!=3 or neighbors.back()!=edge[1-i]: continue
				var delta := doc.rail_pos(neighbors[1])-doc.rail_pos(neighbors[0])
				if delta.length()<0.001: continue
				var axis := Vector3(delta.x,0,delta.y).normalized()
				tangents[i] = axis if axis.dot(tangents[i])>=0 else -axis
				forks[i] = true
			var key := [from,dest,tangents.duplicate(),forks,doc.bed_style,doc.sleeper_style,doc.sleeper_spacing_m,doc.mast_spacing_m,hash(doc.accessories),hash(doc.rail_paint),terrain_seed,hash(doc.terrain_params()),doc.ground.get("portal_kind","auto"),doc.ground.get("bridge_drop_m",5.0),field.tunnel_trigger_m,hash(field.water_offsets)]
			var edge_id := "%d:%d" % [edge[0],edge[1]]
			if _rail_links.has(key):
				vehicle_edges[edge_id] = _rail_links[key].get_meta("line")
				live[key] = _rail_links[key]
				continue
			var node := Node3D.new()
			add_child(node)
			live[key] = node
			var paths := []
			for i in 2:
				if not forks[i]: continue
				var tangent: Vector3 = tangents[i]
				var turnout := preload("res://src/core/turnout.gd").new()
				turnout.number = 6
				var side := tangent.cross(Vector3.UP)
				turnout.left_hand = side.dot(ends[1-i]-ends[i])<0
				if turnout.left_hand: side = -side
				turnout.transform = Transform3D(Basis.looking_at(tangent),ends[i])
				turnout.track_materials = track_nodes.get("materials",{})
				node.add_child(turnout)
				var finish := (TrackPath.GAUGE+1.375)*turnout.number
				var exit: Vector3 = ends[i]+tangent*finish+side*turnout._offset(finish)
				paths.append(PackedVector3Array([ends[i],exit]))
				ends[i] = exit
				tangents[i] = (tangent+side/turnout.number).normalized()
			from = ends[0]
			dest = ends[1]
			var line := TrackPath.new()
			line.curve.closed = false
			line.curve.bake_interval = 0.5
			var handle := minf(12,from.distance_to(dest)*0.35)
			line.curve.add_point(from,Vector3.ZERO,tangents[0]*handle)
			line.curve.add_point(dest,tangents[1]*handle)
			node.set_meta("line",line)
			line.length = line.curve.get_baked_length()
			if line.length < 0.5: continue
			line.control_points = PackedVector3Array([from,dest])
			line._build_samples()
			line.set_meta("rail_edge",edge_id)
			vehicle_edges[edge_id] = line
			var works := preload("res://src/core/branch_works.gd").new()
			works.bridge_drop = float(doc.ground.get("bridge_drop_m",5.0))
			works.portal_kind = doc.ground.get("portal_kind","auto")
			works.analyse(line,field)
			var profiles := []
			for path in paths: profiles.append([])
			profiles.append(works.sections)
			paths.append(works.sections[0])
			node.set_meta("branch_paths",paths)
			node.set_meta("profiles",profiles)
			node.set_meta("works",works)
			var acc := {}
			for id in ["catenary","fence"]:
				var spans := [Vector2(0,line.length)] if doc.accessory_enabled(id) else []
				# 道岔喉部和尖轨区不铺连续护栏，避免护栏穿过分叉、占用检修空间。
				if id == "fence" and not spans.is_empty():
					var cut := 24.0
					var trimmed := []
					for span in spans:
						var span_a := float(span.x)
						var span_b := float(span.y)
						if forks[0] and span_a < cut: span_a = minf(span_b, cut)
						if forks[1] and span_b > line.length-cut: span_b = maxf(span_a, line.length-cut)
						if span_b-span_a > 0.5: trimmed.append(Vector2(span_a,span_b))
					spans = trimmed
				acc[id] = doc.accessory_options(id,scenery.catalog if scenery!=null else {},spans)
			var built := TrackBuilder.build(line,{"bed_style":doc.bed_style,"sleeper_style":doc.sleeper_style,"sleeper_spacing":doc.sleeper_spacing_m,"mast_spacing":doc.mast_spacing_m,"accessories":acc,"tunnel_spans":works.tunnels})
			node.add_child(built.root)
	for key in _rail_links:
		if not live.has(key):
			_rail_links[key].queue_free()
	var changed := live != _rail_links
	if changed: _branch_run.clear()
	_rail_links = live
	if field!=null and (changed or (not live.is_empty() and field.branch_cells.is_empty())):
		var paths := []
		var profiles := []
		for node in live.values():
			paths.append_array(node.get_meta("branch_paths"))
			profiles.append_array(node.get_meta("profiles"))
		var area := field.set_branch_lines(paths,profiles)
		if area.has_area() and terrain!=null:
			terrain.edit_patch(area)
			if grass!=null: grass.refresh_terrain(field,scenery.building_pads if scenery!=null else [])
			if snow_field!=null: snow_field.set_terrain(field)
		for node in live.values():
			if not node.has_meta("constructed"):
				node.get_meta("works").build(node,node.get_meta("line"),field)
				node.set_meta("constructed",true)

	if changed and doc != null and not doc.scenery.get("vehicles",[]).is_empty():
		sync_static_vehicles(doc)

func refresh_ground_coverage(doc: JHRailRouteDoc) -> void:
	current_route_doc = doc
	if field == null or terrain == null: return
	field.apply_terrain_params({"coverage":doc.ground.coverage})
	terrain._reset_tiles()
	if snow_field != null: snow_field.set_terrain(field)
	if weather != null: weather.set_terrain(field)
	refresh_route_water()
	if farmland != null:
		farmland.refresh_pads(_all_pads())
		farmland._build_ground()
	if grass != null: grass.refresh_terrain(field,_all_pads())
	if vegetation_layer != null: vegetation_layer.apply(doc.painted_trees())

func refresh_ground_paint() -> void:
	if terrain != null:
		terrain.apply_paint(current_route_doc.ground.get("paint",[]) if current_route_doc!=null else [])

func _sync_flood() -> void:
	if grass==null or field==null: return
	var levels := {}
	for cell in _water_cells:
		levels[cell] = _water_surfaces[_water_cells[cell]].position.y
	grass.set_flood(levels,field)
	_flood_dirty = false

var _props_root: Node3D
var _static_cars: Dictionary = {}
const Yard := preload("res://src/editor/vehicle_placement.gd")
var _yard_sets: Array = []
var _picked_up: Dictionary = {}

func _add_yz22() -> void:
	if train_sim == null or train_node == null or track == null: return
	if train_sim.v > .001 or _branch_run.main != null:
		hud.show_toast("请在主线停车后挂车","warning")
		return
	var spec := VehicleRegistry.build("yz22")
	if spec == null or spec.id != "yz22" or spec.used_fallback:
		hud.show_toast("未加载 YZ22","warning")
		return
	var tail := train_sim.s-train_sim.consist.tail_behind_first_m()
	var center := tail-Consist.VEHICLE_GAP_M-spec.length_m*.5
	if (not track.curve.closed and center-spec.length_m*.5<0.) or train_sim.train_length_m+spec.length_m+2*Consist.VEHICLE_GAP_M>track.length:
		hud.show_toast("列尾轨道长度不足","warning")
		return
	var events: Array = []
	if _collect_yard_set(events):
		_on_detached_couple_events(events)
		return
	for rec in _static_cars.values():
		if absf(Yard.delta(track,rec.get_meta("rail_s"),center)) < spec.length_m*.5+float(rec.get_meta("half_length"))+Consist.VEHICLE_GAP_M-.02:
			hud.show_toast("列尾已有车辆，请倒车靠近联挂","warning")
			return
	for cut in train_node.detached_cuts:
		if absf(Yard.delta(track,cut.head_s,center)) < spec.length_m*.5+float(cut.length)+Consist.VEHICLE_GAP_M:
			hud.show_toast("列尾有解挂车组，请倒车联挂","warning")
			return
	var config := preload("res://assets/yz22_rebuilt/settings.gd").saved()
	var used := {}
	for car in train_sim.consist.vehicles:
		if car.raw.has("coach_options"):used[int(car.raw.coach_options.serial)] = true
	while used.has(int(config.serial)):config.serial = randi_range(300000,499999)
	spec.raw["coach_options"] = config
	train_node.join_parked(Consist.new().add(spec),events)
	_on_detached_couple_events(events)

func _take_parked_group(group: Dictionary) -> void:
	for key in group.keys_list:
		_picked_up[key] = true
		var node: Node3D = _static_cars[key]
		node.hide()
		node.queue_free()
		_static_cars.erase(key)
	_yard_sets.erase(group)

# A parked powered unit is not ordinary collectible rolling stock. Only
# admit it when both exposed noses can actually mate, in decreasing s order.
func _yard_nose_gap(group: Dictionary) -> float:
	var tail: VehicleSpec = train_sim.consist.vehicles.back()
	if not tail.raw.has("nose_reach_m") or not tail.raw.get("yard_reverse",false): return -1.0
	if group.get("rows",[]).is_empty(): return -1.0
	var first: Dictionary = group.rows[0]
	var id := Yard.normalized_id(first)
	if first.get("reverse",false) or not Yard.nose_reaches.has(id): return -1.0
	return float(tail.raw.nose_reach_m)+float(Yard.nose_reaches[id])

func _collect_yard_set(events:Array) -> bool:
	var tail := train_sim.s - train_sim.consist.tail_behind_first_m()
	for group in _yard_sets:
		var reach := _yard_nose_gap(group)
		if not group.collectable and reach<0: continue
		var pitch := reach if reach>=0 else Consist.VEHICLE_GAP_M
		var gap := Yard.delta(track,tail,group.front)
		if gap > pitch+.05 or gap < pitch-maxf(.12,train_sim.v/50.): continue
		var consist := Consist.new()
		for row in group.rows:
			var spec := VehicleRegistry.build(row.id)
			if spec==null or spec.id!=row.id or spec.used_fallback:return false
			Yard.Info.bind_spec(spec,row)
			spec.raw["yard_reverse"]=row.reverse
			consist.add(spec)
		train_node.join_parked(consist,events)
		_take_parked_group(group)
		return true
	return false

# Test the full swept interval, not just the gap after a simulation tick.
# Station values can cross zero on a loop. The leading SS1 stays at index 0.
func _yard_limit(start:float, finish:float)->float:
	var step_distance := finish-start
	if is_zero_approx(step_distance):return finish
	var forward := step_distance>0.
	var end_s := start+train_sim.consist.vehicles[0].length_m*.5 if forward else start-train_sim.consist.tail_behind_first_m()
	var permitted := absf(step_distance)
	for group in _yard_sets:
		var gap := Yard.delta(track,group.rear,end_s) if forward else Yard.delta(track,end_s,group.front)
		if gap < -.001:continue
		var reach := -1.0 if forward else _yard_nose_gap(group)
		var pitch := reach if reach>=0 else Consist.VEHICLE_GAP_M
		permitted=minf(permitted,maxf(0.,gap-pitch))
	return start+signf(step_distance)*permitted

func _resolve_yard_motion(previous:float,events:Array)->void:
	var requested := train_sim.s
	var contact := _yard_limit(previous,requested)
	if contact == requested:return
	train_sim.odometer=maxf(0.,train_sim.odometer-absf(requested-contact))
	train_sim.s=contact
	if requested<previous and not _route_camera_active() and _collect_yard_set(events):return
	train_sim.v=0.
	train_sim.last_te=0.
	train_sim.last_accel=0.
	train_sim.slipping=false
	if hud!=null and absf(previous-contact)>.00001:
		hud.show_toast("已在车钩处停车，使用列尾倒车联挂","warning")

## 线路编辑器自由视角的穿模限制：把编辑器里摆着的车体包围盒交给相机，机位照车库那套
## CameraRig.push_out_of_body 推出，和车库展车同一套判定。
func _refresh_editor_free_solids() -> void:
	if cam_rig == null:
		return
	cam_rig.free_solids.clear()
	if not _route_camera_active():
		return
	for node in _static_cars.values():
		var car := node as Node3D
		if car == null or not is_instance_valid(car):
			continue
		var box: AABB = car.get_meta("pick_bounds", AABB())
		if box.size.x <= 0.05 or box.size.y <= 0.05 or box.size.z <= 0.05:
			continue
		# 和车库一样把包围盒向下延到地坪以下：机位永远从侧面或车顶出去，不会被贴地限制顶回车底。
		cam_rig.free_solids.append(car.global_transform * box.expand(box.position + Vector3.DOWN * 5.0))

func sync_static_vehicles(doc: JHRailRouteDoc, positions_only := false) -> void:
	var pending := _static_cars
	var editable := {}
	if not positions_only and doc != null:
		for old_key in pending:
			if pending[old_key].has_meta("editable_options"):
				editable[old_key.slice(0,4)] = old_key
	if positions_only:
		pending = {}
		for node in _static_cars.values():
			pending[node.get_meta("record_index")] = node
	_static_cars = {}
	_yard_sets.clear()
	_edge_sets.clear()
	if doc != null and track != null:
		var records: Array = []
		var keys: Array = []
		var vehicles: Array = doc.scenery.get("vehicles",[])
		var active_rails := {}
		for rec in vehicles:
			var rail := vehicle_rail(rec)
			if rail != null: active_rails[rail] = true
		for rail in active_rails: Yard.reconcile(rail,vehicles)
		for index in vehicles.size():
			var rec = vehicles[index]
			var rail := vehicle_rail(rec)
			if rail == null: continue
			var key := [rec.id,float(rec.x),float(rec.z),rec.reverse]
			var identity := JSON.stringify([rec.get("body",{}),rec.get("formation",{}),rec.get("coach_options",{})])
			key.append(identity)
			if _static_cars.has(key) or _picked_up.has(key): continue
			var lookup: Variant = key
			if positions_only and pending.has(index) and pending[index].get_meta("identity","")==identity: lookup = index
			var car: Node3D = pending.get(lookup)
			var options := JSON.stringify(rec.get("coach_options",{}))
			if car == null and editable.has(key.slice(0,4)):
				var previous: Array = editable[key.slice(0,4)]
				var existing: Node3D = pending.get(previous)
				if is_instance_valid(existing) and existing.get_meta("editable_options")==options:
					var updated := VehicleRegistry.build(Yard.normalized_id(rec))
					if updated != null and not updated.used_fallback:
						Yard.Info.bind_spec(updated,rec)
						Yard.Info.apply_to(existing.get_child(0).get_child(0),updated)
						car = existing
						lookup = previous
			if is_instance_valid(car):
				pending.erase(lookup)
			else:
				var spec := VehicleRegistry.build(Yard.normalized_id(rec))
				if spec == null or spec.used_fallback: continue
				Yard.Info.bind_spec(spec,rec)
				car = Node3D.new()
				var stage := Node3D.new()
				car.add_child(stage)
				var bounds := JHRailRouteEditor.VehicleMeshes.build_meshes(spec,stage,true)
				if not bounds.has_surface():
					car.free()
					continue
				car.set_meta("pick_bounds",bounds)
				if spec.raw.get("scene_trailer",false) and stage.get_child_count()==1 and stage.get_child(0).has_method("set_body_info"):
					car.set_meta("editable_options",options)
				add_child(car)
			car.set_meta("identity",identity)
			car.set_meta("vehicle_id",String(rec.id))
			car.set_meta("record_index",index)
			var station := Yard.station(rail,rec)
			car.transform = rail.sample_transform(station)
			car.set_meta("rail_s",station)
			car.set_meta("half_length",Yard.size_of(rec)*.5)
			if rec.reverse: car.rotate_object_local(Vector3.UP,PI)
			_static_cars[key] = car
			records.append(rec)
			keys.append(key)
		var formations := []
		for rail in active_rails: formations.append_array(Yard.groups(rail,records))
		for group in formations:
			var ids: Array=[]
			var rows: Array=[]
			var gangways: Array = []
			for row in group:
				var model: Node3D
				for child in _static_cars[keys[row.i]].get_child(0).get_children():
					if child.has_method("link_gangway"): model = child
				gangways.append(model)
			for pos in group.size():
				var row: Dictionary = group[pos]
				if gangways[pos]:
					for step: int in [-1,1]:
						var next: int = pos+step
						var peer: Node3D = gangways[next] if next>=0 and next<group.size() else null
						var peer_end := step if peer and records[group[next].i].reverse else -step
						gangways[pos].link_gangway(-step if records[row.i].reverse else step,peer,peer_end)
				ids.append(keys[row.i])
				rows.append(records[row.i])
				# The order is along the rail, not insertion order. Only a reversed
				# body changes its local rear axis, not the position of the train tail.
				var signal_end := 0
				if group.size()>1 and row.i==group.back().i:
					signal_end = -1 if records[row.i].reverse else 1
				var stage: Node = _static_cars[keys[row.i]].get_child(0)
				for vehicle in stage.get_children():
					if vehicle.has_method("set_nose_coupled"):
						var first: int = pos if records[row.i].reverse else pos-1
						var paired: bool = first>=0 and first+1<group.size() and Yard.nose_join(records[group[first].i],records[group[first+1].i])
						vehicle.call("set_nose_coupled",paired)
					if vehicle.has_method("set_tail_end"): vehicle.call("set_tail_end",signal_end)
			var yard := _edge_sets if rows[0].has("rail_edge") else _yard_sets
			yard.append({"front":group[0].s+group[0].length*.5,
				"rear":group[-1].s-group[-1].length*.5,
				"collectable":rows.all(func(row):return Yard.couplable(row)),"keys_list":ids,"rows":rows})
	for car in pending.values():
		car.hide()
		car.queue_free()
	_refresh_editor_free_solids()

var _prop_groups := {}

func sync_props(doc: JHRailRouteDoc, reset := false) -> void:
	if reset or doc==null or scenery==null or field==null:
		if is_instance_valid(_props_root):
			_props_root.hide()
			_props_root.queue_free()
		_props_root = null
		_prop_groups.clear()
	if doc==null or scenery==null or field==null: return
	if not is_instance_valid(_props_root):
		_props_root = Node3D.new()
		add_child(_props_root)
	var unused := _prop_groups
	_prop_groups = {}
	for rec in doc.scenery.get("placed",[]):
		var pool: Array = unused.get(rec,[])
		if not pool.is_empty():
			var cached: Node3D = pool.pop_back()
			_prop_groups.get_or_add(rec.duplicate(),[]).append(cached)
			continue
		var def: Dictionary = scenery.catalog.get(rec.id,{})
		var mesh := def.get("_mesh") as Mesh
		if mesh==null and def.get("builder") is Callable:
			mesh = def.builder.call() as Mesh
			def["_mesh"] = mesh
		if mesh==null: continue
		var a := Vector2(rec.x,rec.z)
		var b := Vector2(rec.bx,rec.bz)
		var angle := deg_to_rad(float(rec.rot))
		var count := 1
		var width := maxf(mesh.get_aabb().size.x,0.1)
		var scale_x := 1.0
		if SceneryGenerator.supports_prop(def,"endpoints"):
			if SceneryGenerator.supports_prop(def,"rail_snap") and rec.snap and track!=null:
				var points := [a,b]
				for j in 2:
					var pos: Vector2 = points[j]
					var rail := track.sample_transform(track.closest_s(Vector3(pos.x,TrackPath.BASE_Y,pos.y))).origin
					if pos.distance_to(Vector2(rail.x,rail.z))<=35:
						points[j] = Vector2(rail.x,rail.z)
				a = points[0]
				b = points[1]
			var span := b-a
			if span.length()<0.1: continue
			count = maxi(1,roundi(span.length()/width))
			scale_x = span.length()/count/width
			angle -= span.angle()
			b = a+span.rotated(-deg_to_rad(float(rec.rot)))
		elif SceneryGenerator.supports_prop(def,"rail_snap") and rec.snap and track!=null:
			var xf := track.sample_transform(track.closest_s(Vector3(a.x,TrackPath.BASE_Y,a.y)))
			var rail := Vector2(xf.origin.x,xf.origin.z)
			if a.distance_to(rail)<=35:
				var side := Vector2(xf.basis.x.x,xf.basis.x.z).normalized()
				if (a-rail).dot(side)<0: side = -side
				var offset := 0.0 if rec.id=="old_station_crossing" else maxf(2.1,2.1+mesh.get_aabb().end.z)
				a = rail+side*offset
				b = a
				angle -= side.orthogonal().angle()
				rec.x = a.x
				rec.z = a.y
				rec.bx = a.x
				rec.bz = a.y
		var group := Node3D.new()
		_props_root.add_child(group)
		_prop_groups.get_or_add(rec.duplicate(),[]).append(group)
		for i in count:
			var pos := a.lerp(b,(i+0.5)/count)
			var model := MeshInstance3D.new()
			model.mesh = mesh
			model.position = Vector3(pos.x,field.height_at(pos.x,pos.y)+rec.height,pos.y)
			model.rotation.y = angle
			model.scale.x = scale_x
			group.add_child(model)
	for pool in unused.values():
		for group in pool:
			group.hide()
			group.queue_free()

func _rail_only() -> void:
	for layer in [terrain,grass,farmland,scenery,city_system,rural_utilities,road_system,pedestrians,birds,snow_field,slope_protection,weather.puddles]:
		if layer is Node3D: layer.visible = false
	for station in JHCatalog.station_names(current_route_id):
		var building := (track_nodes.root as Node).find_child(station,true,false)
		if building is Node3D: building.visible = false
	home.enter_driving()
	for n in 65: await get_tree().process_frame
	var vp := get_viewport()
	print("[rail-only] drive=",not home.is_open()," rail=",track_nodes.root.visible," train=",train_node.visible," ground=",terrain.visible," scenery=",scenery.visible," primitives=",vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)," shadow=",vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW,Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))



