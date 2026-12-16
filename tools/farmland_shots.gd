extends SceneTree
## D3D12 农田实拍：四季、油菜/水稻/小麦/白菜近景、冬季收割裸地、共享曲边俯视。
## godot_console --path . --rendering-driver d3d12 --script res://tools/farmland_shots.gd

const OUT := "res://captures/farmland"
var _main
var _jobs: Array = [
	{"name": "01_spring_rapeseed_close", "crop": "rapeseed", "season": 0, "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 10.5, "mode": "close"},
	{"name": "02_spring_rapeseed_wide", "crop": "rapeseed", "season": 0, "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 11.0, "mode": "wide"},
	{"name": "03_summer_rice_close", "crop": "rice", "season": 1, "weather": WeatherModel.Type.CLEAR, "time": 13.0, "mode": "close"},
	{"name": "04_summer_wheat_close", "crop": "winter_wheat", "season": 1, "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 12.0, "mode": "close"},
	{"name": "05_summer_cabbage_close", "crop": "cabbage", "season": 1, "weather": WeatherModel.Type.CLEAR, "time": 12.5, "mode": "low"},
	{"name": "06_summer_corn_close", "crop": "corn", "season": 1, "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 14.0, "mode": "wide"},
	{"name": "07_autumn_rice_close", "crop": "rice", "season": 2, "weather": WeatherModel.Type.PARTLY_CLOUDY, "time": 15.0, "mode": "close"},
	{"name": "08_autumn_patchwork", "crop": "winter_wheat", "season": 2, "weather": WeatherModel.Type.CLEAR, "time": 15.5, "mode": "top"},
	{"name": "09_winter_harvest_close", "crop": "__fallow", "season": 3, "weather": WeatherModel.Type.CLEAR, "time": 13.0, "mode": "low"},
	{"name": "10_winter_patchwork", "crop": "__fallow", "season": 3, "weather": WeatherModel.Type.CLEAR, "time": 13.5, "mode": "top"},
	{"name": "11_winter_wheat_snow", "crop": "winter_wheat", "season": 3, "weather": WeatherModel.Type.SNOW, "time": 11.0, "mode": "wide", "snow": 0.82},
	{"name": "12_spring_napa_close", "crop": "napa", "season": 0, "weather": WeatherModel.Type.CLEAR, "time": 9.5, "mode": "low"},
]

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _find_field(crop_id: String) -> Dictionary:
	# 选田心 mask 最高的同作物田块；"__fallow" 选当季收割/休耕的裸田（田心 mask 最高）。
	var fm = _main.farmland
	var best: Dictionary = {}
	var best_m := -1.0
	for i in fm.fields.size():
		var fd: Dictionary = fm.fields[i]
		var crop: Dictionary = fm.Catalog.CROPS[int(fd["crop_idx"])]
		var want_fallow := crop_id == "__fallow"
		if want_fallow:
			if int(fm._field_stage(i)) != 0:
				continue
		elif String(crop["id"]) != crop_id:
			continue
		var m: float = fm.mask_at(float(fd["x"]), float(fd["z"]))
		if m > best_m:
			best_m = m
			best = fd
	if not best.is_empty():
		return best
	return fm.fields[0]

func _set_env(job: Dictionary) -> void:
	var wm: WeatherModel = _main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.clear_manual()
	wm.force(int(job["weather"]), true)
	wm.set_season(int(job["season"]))
	wm.set_time(float(job["time"]))
	wm.set_snow_thickness_m(0.20)
	wm.set_snow_cover(float(job.get("snow", 0.0)))
	_main.weather.update(0.05)
	_main.terrain.set_season(int(job["season"]))
	_main.grass.set_season(int(job["season"]))
	_main.farmland.set_season(int(job["season"]))
	var w01 := clampf(float(wm.current.get("wind", 0.25)), 0.0, 1.0)
	var wd := wm.wind_vector()
	_main.grass.set_wind(w01, wd)
	_main.farmland.set_wind(w01, wd)
	_main._apply_wetness(wm.wetness, wm.snow_cover, wm.frost)

func _take(job: Dictionary) -> void:
	_set_env(job)
	_main.set_process(false)
	var fd := _find_field(String(job["crop"]))
	var f: TerrainField = _main.farmland.field
	var cx := float(fd["x"])
	var cz := float(fd["z"])
	var ym := f.mesh_height_at(cx, cz)
	var pos := Vector3.ZERO
	var tgt := Vector3.ZERO
	var mode := String(job["mode"])
	if mode == "close":
		pos = Vector3(cx - 7.5, ym + 1.55, cz + 4.0)
		tgt = Vector3(cx + 1.5, ym + 0.72, cz - 2.0)
	elif mode == "low":
		pos = Vector3(cx - 4.8, ym + 1.15, cz + 2.4)
		tgt = Vector3(cx + 0.5, ym + 0.35, cz - 1.2)
	elif mode == "top":
		pos = Vector3(cx - 26.0, ym + 24.0, cz + 34.0)
		tgt = Vector3(cx + 14.0, ym - 1.0, cz - 12.0)
	else:
		pos = Vector3(cx - 18.0, ym + 5.2, cz + 12.0)
		tgt = Vector3(cx + 18.0, ym + 0.65, cz - 8.0)
	var cam: Camera3D = _main.cam_rig.cam
	cam.fov = 58.0 if mode != "top" else 62.0
	cam.near = 0.05
	cam.far = 1600.0
	cam.global_transform = Transform3D(Basis.looking_at((tgt - pos).normalized(), Vector3.UP), pos)
	_main.farmland.update_streaming(pos, true)
	await _frames(14)
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var path := OUT.path_join(String(job["name"]) + ".png")
	img.save_png(path)
	var st: Dictionary = _main.farmland.get_stats()
	print("[farmland_shot] %s.png | crop=%s season=%d instances=%d kinds=%d fields_active=%d" % [String(job["name"]), String(job["crop"]), int(job["season"]), int(st["active_instances"]), int(st["active_crop_kinds"]), int(st["active_fields"])])
	_main.set_process(true)

func _run() -> void:
	var t0 := Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await _frames(14)
	print("[farmland_shot] driver=%s adapter=%s startup=%.1fs" % [RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_video_adapter_name(), float(Time.get_ticks_msec() - t0) / 1000.0])
	_main.hud.set_root_visible(false)
	if _main.home != null:
		_main.home.close_home()
	for job in _jobs:
		await _take(job)
	print("[farmland_shot] done %.1fs" % [float(Time.get_ticks_msec() - t0) / 1000.0])
	quit(0)
