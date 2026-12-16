extends Node3D
## JHRail 主控：程序化轨道/地形 + 随机景物 + 韶山1型驾驶 + 真实天气 + 插件管理器 + HUD/捕获模式。

const CAPTURE_DEFAULT_DIR := "res://captures"

var args: Dictionary = {}
var capture_mode := false
var capture_dir := CAPTURE_DEFAULT_DIR
var track_seed := 20261215
var terrain_seed := 8801
var scenery_seed_cli := 0
var config_seed := 0
var initial_weather := "partly_cloudy"
var initial_time := 10.5
var time_scale_override := -1.0
var consist_preset := "passenger"
var snow_thickness_cli := -1
var grass_preset := "medium"
var traffic_count := 34

var track: TrackPath
var field: TerrainField
var grass: GrassField
var terrain: Terrain
var road_system: RoadSystem
var snow_field
var track_nodes: Dictionary
var scenery: SceneryGenerator
var train_sim: TrainSim
var train_node: TrainNode
var signal_system: SignalSystem
var weather: WeatherSystem
var weather_model: WeatherModel
var plugins: PluginManager
var plugin_api: PluginAPI
var gui_mods: JHRailGuiModManager
var hud: JHRailHUD
var cam_rig: CameraRig
var current_scenery_seed := 0
var current_route_id := "jinghu_2000"
var scenery_overrides: Dictionary = {}
var _prefs: Dictionary = {}

var _sim_accum := 0.0
var _hud_visible := true
var _fps_accum := 0.0
var _fps_frames := 0
var _fps_measured := 0.0
var _capture_running := false
var _cam_pointer_down := false
var _cam_press_pos := Vector2.ZERO
var _cam_drag_moved := false
var _last_hover_target := -2
var _last_cam_mode := 0

func _ready() -> void:
	_parse_args()
	var profile := preload("res://src/core/render_profile.gd")
	var lighting := String(args.get("lighting", "standard"))
	if not profile.supported(lighting):
		set_process(false)
		set_physics_process(false)
		get_tree().quit.call_deferred(2)
		return
	SurfaceNormalManager.configure(args)
	_build_world()
	if not profile.configure(get_viewport(), weather.env, lighting):
		set_process(false)
		set_physics_process(false)
		get_tree().quit.call_deferred(2)
		return
	_setup_plugins()
	_build_ui()
	_last_cam_mode = cam_rig.mode
	if cam_rig.mode == CameraRig.Mode.ORBIT:
		Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND)
	if capture_mode:
		_capture_running = true
		_run_capture.call_deferred()
	else:
		print("[JHRail] 就绪。TAB 控制中心（线路/车辆/插件管理），触屏七键可驾驶，P 直达插件管理，W/S 牵引，A/D 制动，空格 紧急制动，F 喇叭，C 视角，F12 截图。")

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
	current_route_id = String(_prefs.get("route_id", "jinghu_2000"))
	var saved_route := JHCatalog.route_by_id(current_route_id)
	if saved_route.is_empty():
		current_route_id = "jinghu_2000"
		saved_route = JHCatalog.route_by_id(current_route_id)
	var has_cli_seed := args.has("track-seed")
	track_seed = int(args.get("track-seed", str(saved_route.get("seed", 20261215))))
	if has_cli_seed:
		current_route_id = JHCatalog.route_for_seed(track_seed)
	terrain_seed = int(args.get("terrain-seed", str(track_seed + 17)))
	scenery_seed_cli = int(args.get("scenery-seed", "0"))
	initial_weather = String(args.get("weather", "partly_cloudy"))
	initial_time = float(args.get("time", "10.5"))
	time_scale_override = float(args.get("time-scale", "-1"))
	consist_preset = String(args.get("consist", "passenger"))
	snow_thickness_cli = int(args.get("snow-thickness", "-1"))
	grass_preset = String(args.get("grass", str(_prefs.get("grass_preset", GrassField.DEFAULT_QUALITY)))).to_lower()
	traffic_count = int(args.get("traffic", "34"))
	if args.has("no-traffic"):
		traffic_count = 0
	if not GrassField.QUALITIES.has(grass_preset):
		grass_preset = GrassField.DEFAULT_QUALITY

func _weather_index(key: String) -> int:
	var idx := WeatherModel.TYPE_KEYS.find(key.to_lower())
	return idx if idx >= 0 else WeatherModel.Type.PARTLY_CLOUDY

func _build_world() -> void:
	var t0 := Time.get_ticks_msec()
	track = TrackPath.new()
	track.generate(track_seed)
	print("[world] 程序化线形: 长 %.1f m, 最小曲线半径 %.1f m, 最大超高 %.2f°, 采样 %d 点" % [track.length, track.min_radius, rad_to_deg(track.max_cant), int(ceil(track.length / TrackPath.SAMPLE_STEP))])
	field = TerrainField.new()
	field.build(track, terrain_seed)
	terrain = Terrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.build(field)
	_build_roads()
	var hr := field.height_range()
	print("[world] 地形: %d 三角形, 栅格 %dx%d, 自然起伏 %.2f..%.2f m, 距开始 %.2fs" % [terrain.triangle_count, field.cols, field.rows, hr.x, hr.y, float(Time.get_ticks_msec() - t0) / 1000.0])
	track_nodes = TrackBuilder.build(track)
	add_child(track_nodes["root"])
	grass = GrassField.new()
	grass.name = "GrassField"
	add_child(grass)
	grass.road_mask_query = Callable(self, "_road_grass_mask")
	grass.setup(field, track, grass_preset)
	var gs := grass.get_stats()
	print("[grass] 第三方 OpenGrass 预设 %s | 质量 %s | 半径 %.0f m | 密度 %.0f 根/m² ×%.2f | 草高 %.2f m / 宽 %.3f m | 高度图 %.2f..%.2f m | 纹理 %.0f ms" % [String(gs["preset"]), String(gs["quality"]), float(gs["radius"]), float(gs["density"]), float(gs["density_scale"]), float(gs["blade_height"]), float(gs["blade_width"]), float(gs["height_min"]), float(gs["height_min"]) + float(gs["height_scale"]), float(gs["tex_ms"])])
	snow_field = preload("res://src/weather/snow_accumulation.gd").new()
	snow_field.name = "SnowAccumulation"
	add_child(snow_field)
	snow_field.setup(track, field)
	print("[world] 轨道连续扫掠: 轨枕 %d 根, 接触网支柱 %d 根, 距开始 %.2fs" % [int(track_nodes["stats"]["sleepers"]), int(track_nodes["stats"]["masts"]), float(Time.get_ticks_msec() - t0) / 1000.0])

	scenery = SceneryGenerator.new()
	scenery.name = "Scenery"
	add_child(scenery)
	scenery.road_clearance_query = Callable(self, "_road_blocks_scenery")

	train_sim = TrainSim.new(Consist.by_preset(consist_preset))
	var cls := train_sim.classification()
	print("[train] 车次 %s | 编组: %s | 共 %d 辆: 可动车辆 %d · 拖车 %d | 总重 %.0f t | 长 %.1f m" % [String(cls["train_number_label"]), consist_preset, int(cls["vehicle_count"]), int(cls["motored_count"]), int(cls["trailer_count"]), float(cls["total_mass_t"]), float(cls["train_length_m"])])
	train_node = TrainNode.new()
	train_node.name = "Train"
	add_child(train_node)
	train_node.setup(train_sim, track)

	signal_system = SignalSystem.new()
	signal_system.name = "SignalSystem"
	add_child(signal_system)
	signal_system.setup(track)
	signal_system.reset_runtime(train_sim.s, train_sim.train_length_m)

	var wseed := int(args.get("weather-seed", "20261215"))
	weather_model = WeatherModel.new(wseed, initial_time)
	if time_scale_override >= 0.0:
		weather_model.time_scale = time_scale_override
	weather_model.snap_to(_weather_index(initial_weather))
	if snow_thickness_cli >= 0:
		weather_model.set_snow_thickness_level(snow_thickness_cli)
	weather = WeatherSystem.new()
	weather.name = "Weather"
	add_child(weather)
	weather.setup(weather_model)
	weather.attach_world(track, train_node, field)

	cam_rig = CameraRig.new()
	cam_rig.name = "CameraRig"
	add_child(cam_rig)
	cam_rig.setup(train_node, track)

func _setup_plugins() -> void:
	plugin_api = PluginAPI.new()
	plugin_api.scenery = scenery
	plugin_api.weather_model = weather_model
	plugin_api.train_sim = train_sim
	plugins = PluginManager.new()
	plugins.name = "PluginManager"
	add_child(plugins)
	plugins.setup(PackedStringArray(["res://plugins"]), "user://plugins.json", plugin_api)
	plugins.scan_and_activate()
	plugins.changed.connect(_on_plugins_changed)
	_load_scenery_config()
	_generate_scenery(_choose_scenery_seed())

func _load_scenery_config() -> void:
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

func _choose_scenery_seed() -> int:
	if scenery_seed_cli != 0:
		return scenery_seed_cli
	if config_seed != 0:
		return config_seed
	return int(Time.get_ticks_usec() & 0x7fffffff)

func _build_roads() -> void:
	if road_system != null and is_instance_valid(road_system):
		road_system.queue_free()
	road_system = RoadSystem.new()
	road_system.name = "Roads"
	add_child(road_system)
	var traffic_seed := int(args.get("traffic-seed", str(track_seed + 31)))
	road_system.setup(field, traffic_count, traffic_seed)

func _road_blocks_scenery(x: float, z: float, clearance: float = 0.0) -> bool:
	return road_system != null and is_instance_valid(road_system) and road_system.traffic_block_at(x, z, clearance)

func _road_grass_mask(x: float, z: float) -> float:
	if road_system == null or not is_instance_valid(road_system):
		return 1.0
	return road_system.grass_mask_at(x, z)

func _generate_scenery(seed: int) -> void:
	current_scenery_seed = seed
	var t0 := Time.get_ticks_msec()
	scenery.generate(track, field, seed, scenery_overrides)
	weather.impacts.building_eaves = scenery.rain_eaves
	# 建筑落点确定后登记地基约束并重铺地形；积雪/雨滴地面采样同步到新高度场。
	field.set_pads(scenery.building_pads)
	if terrain != null and is_instance_valid(terrain):
		terrain.rebuild(field)
	if grass != null:
		grass.refresh_terrain(field, scenery.building_pads)
	if snow_field != null:
		snow_field.set_terrain(field)
	if weather != null:
		weather.set_terrain(field)
	scenery.update_streaming(train_sim.s)
	var st := scenery.get_stats()
	var source := "自动随机（用户未指定）" if scenery_seed_cli == 0 and config_seed == 0 else "用户指定"
	print("[scenery] 生成 %.2fs | 种子 %d (%s) | 共 %d 个实例 | 当前加载 %d 个 | 块 %d/%d | 建筑地基 %d | 签名 %s | 目录 %s" % [float(Time.get_ticks_msec() - t0) / 1000.0, seed, source, int(st["total_instances"]), int(st["active_instances"]), int(st["active_chunks"]), int(st["chunks"]), field.pads_count(), String(st["signature"]).substr(0, 12), str(st["catalog"])])

func _on_plugins_changed() -> void:
	# 插件目录变化后按同一景物种子重生成（新注册的景物类型进入随机目录）
	if track == null or field == null:
		return
	_generate_scenery(current_scenery_seed)
	if hud != null:
		hud.refresh_plugins()

func _build_ui() -> void:
	hud = JHRailHUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.driver_sim = train_sim
	hud.setup(plugins)
	hud.lamp_changed.connect(train_node.switch_lamp)
	hud.attach_weather_model(weather_model)
	hud.route_requested.connect(_on_route_requested)
	hud.scenery_density_changed.connect(_on_scenery_density_changed)
	hud.reseed_scenery_requested.connect(_on_reseed_scenery_requested)
	hud.camera_mode_requested.connect(_on_camera_mode_requested)
	hud.camera_cycle_requested.connect(_on_camera_cycle_requested)
	hud.train_reset_requested.connect(_on_train_reset_requested)
	hud.horn_requested.connect(_on_horn_requested)
	hud.signal_manual_occupancy_toggled.connect(_on_signal_manual_occupancy_toggled)
	hud.signal_lamp_fault_toggled.connect(_on_signal_lamp_fault_toggled)
	hud.signal_quick_test_requested.connect(_on_signal_quick_test_requested)
	hud.signal_trip_ack_requested.connect(_ack_signal_trip_requested)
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
	if not capture_mode and _prefs.has("camera_mode"):
		cam_rig.set_mode(int(_prefs["camera_mode"]))
	hud.set_route_info(_route_info())
	var st := scenery.get_stats()
	hud.set_scenery_info(current_scenery_seed, float(scenery_overrides.get("density", 1.0)), int(st["total_instances"]), int(st["active_instances"]))
	hud.set_camera_mode(cam_rig.mode)
	hud.set_camera_focus(cam_rig.get_focus_info())
	hud.update_hud(_hud_data())

func _route_info() -> Dictionary:
	var preset := JHCatalog.route_by_id(current_route_id)
	var stats: Dictionary = track_nodes.get("stats", {}) if track_nodes != null else {}
	return {
		"route_id": current_route_id,
		"code": String(preset.get("code", "USER")),
		"name": String(preset.get("name", "自定义环线")),
		"year": String(preset.get("year", "——")),
		"tagline": String(preset.get("tagline", "命令行指定种子的程序化环线")),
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
	_apply_route_choice(route_id, seed_value)

func _apply_route_choice(route_id: String, seed_value: int) -> void:
	if track == null or field == null:
		return
	current_route_id = route_id if route_id != "" else JHCatalog.route_for_seed(seed_value)
	track_seed = seed_value
	terrain_seed = seed_value + 17
	var t0 := Time.get_ticks_msec()
	if track_nodes.has("root") and is_instance_valid(track_nodes["root"]):
		(track_nodes["root"] as Node).queue_free()
	if terrain != null and is_instance_valid(terrain):
		terrain.queue_free()
	track = TrackPath.new()
	track.generate(track_seed)
	field = TerrainField.new()
	field.build(track, terrain_seed)
	terrain = Terrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.build(field, track)
	track_nodes = TrackBuilder.build(track)
	add_child(track_nodes["root"])
	_build_roads()
	if grass != null:
		grass.road_mask_query = Callable(self, "_road_grass_mask")
		grass.setup(field, track, grass_preset)
	if snow_field != null:
		snow_field.reset_for_track(track, field)
	train_sim.reset()
	train_node.set_track(track)
	if signal_system != null:
		signal_system.reset_for_track(track)
		signal_system.reset_runtime(train_sim.s, train_sim.train_length_m)
	weather.attach_world(track, train_node, field)
	cam_rig.track = track
	cam_rig.set_mode(cam_rig.mode)
	_apply_wetness(weather_model.wetness, weather_model.snow_cover, weather_model.frost)
	var sc_seed := int(hash("jhrail-route-scenery-%d" % seed_value) & 0x7fffffff)
	_generate_scenery(sc_seed)
	JHRailPrefs.save_patch({"route_id": current_route_id})
	if hud != null:
		hud.set_route_info(_route_info())
		var st := scenery.get_stats()
		hud.set_scenery_info(current_scenery_seed, float(scenery_overrides.get("density", 1.0)), int(st["total_instances"]), int(st["active_instances"]))
		hud.show_toast("已切换线路：" + String(_route_info()["name"]), "success")
	print("[world] 切换线路 %s | seed=%d | 长 %.1f m | Rmin %.1f m | 用时 %.2fs" % [current_route_id, track_seed, track.length, track.min_radius, float(Time.get_ticks_msec() - t0) / 1000.0])

func _on_scenery_density_changed(value: float) -> void:
	var d := clampf(snappedf(value, 0.05), 0.4, 1.6)
	scenery_overrides["density"] = d
	JHRailPrefs.save_patch({"scenery_density": d})
	_generate_scenery(current_scenery_seed)
	if hud != null:
		var st := scenery.get_stats()
		hud.set_scenery_info(current_scenery_seed, d, int(st["total_instances"]), int(st["active_instances"]))

func _set_grass_preset(p_name: String) -> void:
	if not GrassField.QUALITIES.has(p_name):
		return
	grass_preset = p_name
	_prefs["grass_preset"] = p_name
	JHRailPrefs.save_patch({"grass_preset": p_name})
	if grass == null:
		return
	grass.set_quality(p_name)
	var gs := grass.get_stats()
	print("[grass] 画质 → %s | 半径 %.0f m | 密度 %.0f 根/m² ×%.2f" % [p_name, float(gs["radius"]), float(gs["density"]), float(gs["density_scale"])])
	if hud != null:
		hud.show_toast("草地画质：%s（F1 关 / F2 低 / F3 中 / F4 高 / F5 极高）" % p_name, "info")

func _on_reseed_scenery_requested() -> void:
	var new_seed := int(Time.get_ticks_usec() & 0x7fffffff)
	_generate_scenery(new_seed)
	if hud != null:
		var st := scenery.get_stats()
		hud.set_scenery_info(current_scenery_seed, float(scenery_overrides.get("density", 1.0)), int(st["total_instances"]), int(st["active_instances"]))
		hud.show_toast("景物种子已重掷：%d" % new_seed, "success")

func _on_camera_mode_requested(mode: int) -> void:
	var prev := cam_rig.mode
	cam_rig.set_mode(mode)
	_after_camera_mode_change(prev)

func _on_camera_cycle_requested() -> void:
	var prev := cam_rig.mode
	cam_rig.cycle_mode()
	_after_camera_mode_change(prev)

## 视角切换后统一收口：重置输入/光标状态、同步 HUD 与偏好、打印日志。
func _after_camera_mode_change(prev_mode: int) -> void:
	_last_cam_mode = cam_rig.mode
	_cam_pointer_down = false
	_cam_drag_moved = false
	_last_hover_target = -2
	cam_rig.hover_target = -1
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if cam_rig.mode == CameraRig.Mode.ORBIT else Input.CURSOR_ARROW)
	if hud != null:
		hud.set_camera_mode(cam_rig.mode)
		hud.set_camera_focus(cam_rig.get_focus_info())
		if cam_rig.mode == CameraRig.Mode.INTERIOR and prev_mode != CameraRig.Mode.INTERIOR:
			hud.show_toast("已进入 %s 车内 · 拖动环顾，右键 / Esc 返回环绕" % String(cam_rig.get_focus_info()["target_name"]), "success")
		elif cam_rig.mode == CameraRig.Mode.ORBIT and prev_mode == CameraRig.Mode.INTERIOR:
			hud.show_toast("已返回环绕视角：%s" % String(cam_rig.get_focus_info()["target_name"]), "info")
	if capture_mode:
		return
	JHRailPrefs.save_patch({"camera_mode": cam_rig.mode})
	if cam_rig.mode != prev_mode:
		print("[ui] 视角 → ", CameraRig.MODE_NAMES[cam_rig.mode])

func _on_horn_requested() -> void:
	if train_node != null:
		train_node.blow_horn()

func _on_train_reset_requested() -> void:
	train_sim.reset()
	if signal_system != null:
		signal_system.reset_runtime(train_sim.s, train_sim.train_length_m)
	cam_rig.set_mode(cam_rig.mode)
	if hud != null:
		hud.show_toast("已回段重置：0 m · 0 km/h", "success")
		hud.update_hud(_hud_data())
	print("[ui] 回段重置: s=0 m, v=0 km/h")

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
		if hud != null:
			hud.show_toast("自动停车已解锁，确认前方信号后再发车", "success")
			hud.update_hud(_hud_data())
		print("[signal] 停稳后人工解锁冒进停车")
	elif signal_system.is_trip_active() and hud != null:
		hud.show_toast("需先将列车停稳至 0.5 km/h 以下，再按 R 解锁", "warning")
	return unlocked

func _hud_data() -> Dictionary:
	var snap := weather_model.snapshot()
	var st := scenery.get_stats()
	var signal_snap: Dictionary = signal_system.build_snapshot(train_sim.s, train_sim.speed_kmh()) if signal_system != null else {}
	var cls := train_sim.classification()
	var hour := float(snap["time_hours"])
	var hh := int(floor(hour))
	var mm := int(floor((hour - float(hh)) * 60.0))
	return {
		"speed_kmh": train_sim.speed_kmh(), "throttle": train_sim.throttle, "brake": train_sim.brake, "emergency": train_sim.emergency,
		"te_kn": train_sim.last_te / 1000.0, "mu": train_sim.last_mu, "slipping": train_sim.slipping, "power_kw": train_sim.power_kw(),
		"weather": String(snap["name"]), "hour": "%02d:%02d" % [hh, mm], "cloud": float(snap["cloud"]) * 100.0,
		"temp": 20.0 + float(snap["temp"]), "wetness": float(snap["wetness"]) * 100.0, "snow_cover": float(snap["snow_cover"]) * 100.0,
		"wind": float(snap["wind"]) * 100.0, "frost": float(snap["frost"]) * 100.0,
		"manual_weather": ", ".join(PackedStringArray(weather_model.manual_active())),
		"seed": current_scenery_seed, "total_instances": int(st["total_instances"]), "active_instances": int(st["active_instances"]),
		"active_chunks": int(st["active_chunks"]), "chunks": int(st["chunks"]),
		"plugins_on": plugins.enabled_count(), "plugins_valid": plugins.valid_count(), "plugins_total": plugins.plugins.size(),
		"fps": _fps_measured, "camera": CameraRig.MODE_NAMES[cam_rig.mode], "track_len": track.length, "s": train_sim.s,
		"model_mode": String(train_node.model_info.get("mode", "-")),
		"train_number": String(cls["train_number"]), "train_number_label": String(cls["train_number_label"]),
		"vehicle_count": int(cls["vehicle_count"]), "motored_count": int(cls["motored_count"]), "trailer_count": int(cls["trailer_count"]),
		"total_mass_t": float(cls["total_mass_t"]),
		"signal": signal_snap,
	}

func _process(delta: float) -> void:
	var dt := minf(delta, 0.1)
	_fps_accum += dt
	_fps_frames += 1
	if _fps_accum >= 0.5:
		_fps_measured = float(_fps_frames) / _fps_accum
		_fps_accum = 0.0
		_fps_frames = 0
	if not _capture_running:
		_handle_continuous_input(dt)
	_sim_accum += dt
	var step := 1.0 / 60.0
	var guard := 0
	while _sim_accum >= step and guard < 8:
		train_sim.wetness = weather_model.wetness
		train_sim.snow = weather_model.snow_cover
		train_sim.frost = weather_model.frost
		if signal_system != null and signal_system.is_trip_active():
			train_sim.throttle = 0.0
			train_sim.emergency = true
		var prev_head := train_sim.s
		train_sim.update(step)
		if signal_system != null:
			signal_system.on_train_step(prev_head, train_sim.s, train_sim.train_length_m, train_sim.speed_kmh())
			if signal_system.is_trip_active():
				train_sim.throttle = 0.0
				train_sim.emergency = true
		_sim_accum -= step
		guard += 1
	if guard >= 8:
		_sim_accum = 0.0
	train_node.sync_to_track()
	weather.update(dt)
	train_node.set_wiper_intensity(clampf(float(weather_model.current.get("rain", 0.0)), 0.0, 1.0))
	var darkness := clampf(1.0 - weather_model.daylight(weather_model.time_hours) * 1.2, 0.0, 1.0)
	var gloom := float(weather_model.current.get("cloud", 0.0)) * 0.6 + float(weather_model.current.get("fog", 0.0)) * 30.0
	train_node.set_headlight(2.2 + darkness * 9.0 + clampf(gloom, 0.0, 1.0) * 4.0, weather.mist_factor, weather.beam_scatter, darkness)
	cam_rig.update(dt)
	var wind01 := clampf(float(weather_model.current.get("wind", 0.2)), 0.0, 1.0)
	var wind_dir := weather_model.wind_vector()
	if grass != null:
		grass.set_wind(wind01, wind_dir)
	PropMeshFactory.set_wind(wind01, wind_dir)
	if not _capture_running:
		if cam_rig.mode != _last_cam_mode:
			_after_camera_mode_change(_last_cam_mode)
		if hud != null:
			if hud.is_overlay_open():
				_cam_pointer_down = false
				if _last_hover_target != -2:
					_last_hover_target = -2
					cam_rig.hover_target = -1
					Input.set_default_cursor_shape(Input.CURSOR_ARROW)
			hud.set_camera_focus(cam_rig.get_focus_info())
	weather.update_view(cam_rig.cam, cam_rig.mode)
	if snow_field != null and cam_rig.cam != null:
		snow_field.update_snow(dt, cam_rig.cam.global_position, weather_model.snow_cover, weather_model.wind_vector(), weather_model.snow_thickness_m())
	scenery.update_streaming(train_sim.s)
	_apply_wetness(weather_model.wetness, weather_model.snow_cover, weather_model.frost)
	if hud != null:
		hud.update_hud(_hud_data())

func _handle_continuous_input(dt: float) -> void:
	if hud != null and hud.is_overlay_open():
		return
	if hud != null:
		hud.apply_touch_driving(dt, train_sim)
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		train_sim.throttle = clampf(train_sim.throttle + dt * 0.55, 0.0, 1.0)
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		train_sim.throttle = clampf(train_sim.throttle - dt * 0.75, 0.0, 1.0)
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		train_sim.brake = clampf(train_sim.brake + dt * 0.85, 0.0, 1.0)
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		train_sim.brake = clampf(train_sim.brake - dt * 1.0, 0.0, 1.0)
	train_sim.emergency = Input.is_key_pressed(KEY_SPACE) or (hud != null and hud.is_touch_emergency_held())

## 鼠标抬起可能被 HUD 控件消费而到不了 _unhandled_input：这里先兜底清掉拖动状态，
## 避免松开左键后相机仍跟着鼠标移动“自行旋转”。窗口失焦同样收手。
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			_reset_camera_pointer()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_reset_camera_pointer()

func _reset_camera_pointer() -> void:
	_cam_pointer_down = false
	_cam_drag_moved = false
	if cam_rig != null:
		cam_rig.cancel_hold()

func _unhandled_input(event: InputEvent) -> void:
	if capture_mode:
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
		if not ke.pressed or ke.echo:
			return
		match ke.keycode:
			KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5:
				_set_grass_preset(GrassField.QUALITIES[ke.keycode - KEY_F1])
			KEY_H:
				_hud_visible = not _hud_visible
				hud.set_root_visible(_hud_visible)
			KEY_F:
				train_node.blow_horn()
			KEY_R:
				_ack_signal_trip()
			KEY_C:
				var prev_c := cam_rig.mode
				cam_rig.cycle_mode()
				_after_camera_mode_change(prev_c)
			KEY_ESCAPE:
				if cam_rig.mode == CameraRig.Mode.INTERIOR:
					_exit_interior_to_orbit()
					get_viewport().set_input_as_handled()
				elif cam_rig.mode == CameraRig.Mode.ORBIT:
					_on_camera_mode_requested(CameraRig.Mode.CHASE)
					get_viewport().set_input_as_handled()
			KEY_T:
				weather_model.time_scale = 0.0 if weather_model.time_scale > 0.05 else 0.4
				print("[ui] time_scale=", weather_model.time_scale)
			KEY_BRACKETLEFT:
				weather_model.cycle(-1)
				print("[weather] → ", weather_model.type_name())
			KEY_BRACKETRIGHT:
				weather_model.cycle(1)
				print("[weather] → ", weather_model.type_name())
			KEY_G:
				_on_reseed_scenery_requested()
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

func _handle_camera_mouse_button(mb: InputEventMouseButton) -> void:
	if cam_rig.mode == CameraRig.Mode.ORBIT:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_cam_pointer_down = true
				_cam_press_pos = mb.position
				_cam_drag_moved = false
				var hit := cam_rig.pick_vehicle(mb.position)
				if hit >= 0:
					cam_rig.focus_vehicle(hit, hit != cam_rig.orbit_target)
					cam_rig.begin_hold(hit)
				else:
					cam_rig.cancel_hold()
			else:
				_cam_pointer_down = false
				_cam_drag_moved = false
				cam_rig.cancel_hold()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_rig.orbit_zoom(1.0)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_rig.orbit_zoom(-1.0)
	elif cam_rig.mode == CameraRig.Mode.INTERIOR:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_cam_pointer_down = mb.pressed
			_cam_press_pos = mb.position
			_cam_drag_moved = false
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			_exit_interior_to_orbit()
			get_viewport().set_input_as_handled()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_rig.orbit_zoom(1.0)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_rig.orbit_zoom(-1.0)

func _handle_camera_mouse_motion(mm: InputEventMouseMotion) -> void:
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
				Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if hit >= 0 else Input.CURSOR_ARROW)
	elif cam_rig.mode == CameraRig.Mode.INTERIOR:
		if _cam_pointer_down:
			if mm.position.distance_to(_cam_press_pos) > 2.0:
				_cam_drag_moved = true
			if _cam_drag_moved:
				cam_rig.interior_look(mm.relative)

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
	if terrain.material.next_pass == null:
		terrain.attach_patch_snow(terrain.material, 1.0)
	if ballast_mat.next_pass == null:
		terrain.attach_patch_snow(ballast_mat, 0.91)
		ballast_mat.next_pass.set_shader_parameter("stone_mask", ballast_mat.albedo_texture)
		ballast_mat.next_pass.set_shader_parameter("stone_cut", ballast_mat.alpha_scissor_threshold)
		terrain.attach_patch_snow(sleeper_mat, 0.60)
	PropMeshFactory.update_wet_surfaces(w)
	var frost_tint := Color(0.80, 0.86, 0.94)
	ballast_mat.albedo_color = PropMeshFactory.wet_color(Color(0.58, 0.56, 0.53), w, 0.28).lerp(frost_tint, fr*0.72)
	ballast_mat.roughness = lerpf(0.96, 0.86, w)
	ballast_mat.metallic_specular = lerpf(0.29, 0.33, w)
	rail_mat.roughness = lerpf(0.24, 0.07, w)
	rail_mat.albedo_color = PropMeshFactory.wet_color(Color(0.76,0.78,0.82), w, 0.07).lerp(frost_tint, fr*0.45)
	sleeper_mat.albedo_color = PropMeshFactory.wet_color(Color(0.52,0.50,0.46), w, 0.25).lerp(frost_tint, fr*0.5)
	sleeper_mat.roughness = lerpf(0.9, 0.72, w)
	if terrain != null:
		terrain.set_season(int(weather_model.season))
	terrain.material.albedo_color = PropMeshFactory.wet_color(terrain.season_base_color, w, 0.23).lerp(Color(1.52,1.62,1.78),fr*0.80)
	terrain.material.roughness = lerpf(0.95, 0.80, w)
	terrain.material.metallic_specular = lerpf(0.22, 0.34, w)
	if road_system != null:
		road_system.update_weather(w, fr)
	PropMeshFactory.set_snow_coat(maxf(sn,fr*0.53), weather_model.snow_thickness_m(), weather_model.wind_vector())
	PropMeshFactory.set_surface_wet(w, weather_model.standing_water, float(weather_model.current.get("rain", 0.0)), sn, float(Time.get_ticks_msec()) * 0.001)
	if grass != null:
		grass.set_season(int(weather_model.season))
		grass.set_weather(w, sn, fr, weather_model.snow_thickness_m())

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
	weather_model.force(int(sd["weather"]), true)
	weather_model.clear_manual()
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
		{"name": "07_snow", "weather": WeatherModel.Type.SNOW, "time": 10.5, "s": 1020.0, "speed": 10.0, "throttle": 0.35, "brake": 0.0, "cam": 0},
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
		{"name": "21_snow_thin", "weather": WeatherModel.Type.SNOW, "time": 10.5, "s": 1020.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 2, "snow_thickness": 0},
		{"name": "22_snow_medium", "weather": WeatherModel.Type.SNOW, "time": 10.5, "s": 1020.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 2, "snow_thickness": 1},
		{"name": "23_snow_heavy", "weather": WeatherModel.Type.SNOW, "time": 10.5, "s": 1020.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 2, "snow_thickness": 2},
		{"name": "24_signal_hud_yellow", "weather": WeatherModel.Type.CLEAR, "time": 15.2, "s": 280.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 0, "signal_test": "yellow"},
		{"name": "25_signal_panel_red", "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 11.5, "s": 280.0, "speed": 0.0, "throttle": 0.0, "brake": 1.0, "cam": 0, "overlay_open": true, "overlay_page": "signals", "signal_test": "red"},
		{"name": "26_train_diagram", "weather": WeatherModel.Type.CLEAR, "time": 15.4, "s": 420.0, "speed": 42.0, "throttle": 0.45, "brake": 0.0, "cam": 0, "overlay_open": true, "overlay_page": "diagram"},
		{"name": "27_train_diagram_zoom", "weather": WeatherModel.Type.CLEAR, "time": 15.4, "s": 420.0, "speed": 42.0, "throttle": 0.45, "brake": 0.0, "cam": 0, "overlay_open": true, "overlay_page": "diagram", "diagram_zoom": 2.6, "diagram_focus": "active"},
		{"name": "28_thunder_rain", "weather": WeatherModel.Type.THUNDER_RAIN, "time": 18.2, "s": 900.0, "speed": 10.0, "throttle": 0.35, "brake": 0.0, "cam": 0, "flash": true},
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
		print("[capture] summary seed=%d scenery_total=%d scenery_active=%d chunks=%d plugins=%d/%d model=%s" % [current_scenery_seed, int(st["total_instances"]), int(st["active_instances"]), int(st["chunks"]), plugins.enabled_count(), plugins.plugins.size(), str(train_node.model_info)])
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



