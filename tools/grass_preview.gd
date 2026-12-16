extends SceneTree
## OpenGrass 草地验收（第三方 addons/open_grass）：
##  - off / low / medium / high / ultra 五档：追尾行进 + 线路旁两种机位实测 FPS，并记录渲染三角面数；
##  - 草甸自由机位（1.55 m 视高）/ 线路旁 / 追尾三视角截图；
##  - 晴（wind=0.15）与雷暴（wind=0.95）风摆参数与连续帧对比。
## 用法：godot_console --path . --rendering-driver d3d12 --script res://tools/grass_preview.gd

const OUT_DIR := "res://captures/open_grass"
const QUALITIES := ["off", "low", "medium", "high", "ultra"]
var _main

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT_DIR.path_join(shot_name + ".png"))
	print("[open_grass] shot %s.png (%dx%d)" % [shot_name, img.get_width(), img.get_height()])

func _warm(seconds: float) -> void:
	# 切换质量档 / 机位后先空跑一段，让着色器管线与 GPU 频率稳定，再开始计时。
	var t0 := Time.get_ticks_usec()
	while float(Time.get_ticks_usec() - t0) / 1000000.0 < seconds:
		await process_frame

func _measure(seconds: float) -> Dictionary:
	var n := 0
	var t0 := Time.get_ticks_usec()
	var last := t0
	var worst := 0.0
	while true:
		await process_frame
		var now := Time.get_ticks_usec()
		var dt := float(now - last) / 1000000.0
		last = now
		worst = maxf(worst, dt)
		n += 1
		if float(now - t0) / 1000000.0 >= seconds:
			break
	var elapsed := float(Time.get_ticks_usec() - t0) / 1000000.0
	return {
		"fps": float(n) / elapsed,
		"frames": n,
		"worst_ms": worst * 1000.0,
		"prims": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)),
		"draws": int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)),
	}

func _place_train(s: float, v: float) -> void:
	_main.train_sim.throttle = 0.55 if v > 0.0 else 0.0
	_main.train_sim.brake = 0.0 if v > 0.0 else 1.0
	_main.train_sim.emergency = false
	_main.train_sim.set_state(s, v)
	_main.train_node.sync_to_track()

func _meadow_shot(shot_name: String) -> void:
	# 站到距轨 26 m 的草甸里，沿轨道方向看前方草甸；暂停 main._process 防止相机 rig 抢回相机。
	var field: TerrainField = _main.field
	var tr: Transform3D = _main.track.sample_transform(430.0)
	var pos: Vector3 = tr.origin + tr.basis.x * 26.0
	pos.y = field.height_at(pos.x, pos.z) + 1.55
	var tr2: Transform3D = _main.track.sample_transform(452.0)
	var tgt: Vector3 = tr2.origin + tr2.basis.x * 9.0
	tgt.y = field.height_at(tgt.x, tgt.z) + 0.5
	_main.set_process(false)
	var cam: Camera3D = _main.cam_rig.cam
	cam.global_transform = Transform3D(Basis.looking_at((tgt - pos).normalized(), Vector3.UP), pos)
	await _frames(10)
	await _shot(shot_name)
	_main.set_process(true)

func _grass_stats() -> Dictionary:
	return _main.grass.get_stats()

func _run() -> void:
	var t_start := Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await _frames(12)
	print("[open_grass] driver=%s method=%s adapter=%s vendor=%s" % [
		RenderingServer.get_current_rendering_driver_name(),
		RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name(),
		RenderingServer.get_video_adapter_vendor(),
	])
	_main.hud.set_root_visible(false)
	var wm: WeatherModel = _main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.force(WeatherModel.Type.CLEAR, true)
	wm.clear_manual()
	wm.set_time(15.0)
	await _frames(50)
	var results := {}
	var orig_preset: String = _main.grass_preset
	# 两遍交叉测量（升序 + 降序）：笔记本 GPU 频率/后台占用会漂移，单遍数字不具可比性；取两遍中位数代表值，并保留两遍原值。
	var passes := [["off", "low", "medium", "high", "ultra"], ["ultra", "high", "medium", "low", "off"]]
	for pi in passes.size():
		for quality in passes[pi]:
			_main._set_grass_preset(quality)
			await _warm(1.0)
			# 1) 草甸自由机位（只在第一遍截图）
			_place_train(420.0, 0.0)
			if pi == 0:
				await _meadow_shot("og_%s_0_meadow" % quality)
			# 2) 线路旁视角（侧向）
			_main.cam_rig.set_mode(CameraRig.Mode.LINESIDE)
			await _warm(1.0)
			var lineside: Dictionary = await _measure(1.5)
			if pi == 0:
				await _shot("og_%s_1_lineside" % quality)
			# 3) 追尾行进（16.5 m/s）
			_place_train(300.0, 16.5)
			_main.cam_rig.set_mode(CameraRig.Mode.CHASE)
			await _warm(1.2)
			var chase: Dictionary = await _measure(2.0)
			if pi == 0:
				await _shot("og_%s_2_chase" % quality)
			if not results.has(quality):
				results[quality] = {"runs": [], "grass": _grass_stats()}
			results[quality]["runs"].append({"chase": chase, "lineside": lineside})
			print("[open_grass] pass=%d quality=%-6s chase_fps=%.1f (worst %.1f ms, prims %d, draws %d) | lineside_fps=%.1f | blade_meshes=%d radius=%.0f density=%.0f×%.2f" % [
				pi, quality, float(chase["fps"]), float(chase["worst_ms"]), int(chase["prims"]), int(chase["draws"]),
				float(lineside["fps"]), int(results[quality]["grass"]["blades"]), float(results[quality]["grass"]["radius"]), float(results[quality]["grass"]["density"]), float(results[quality]["grass"]["density_scale"])])
	print("[open_grass] table (quality | chase fps pass0/pass1 | lineside fps pass0/pass1 | prims | draws | blades)")
	for quality in QUALITIES:
		var runs: Array = results[quality]["runs"]
		var c0: float = runs[0]["chase"]["fps"]
		var c1: float = runs[1]["chase"]["fps"]
		var l0: float = runs[0]["lineside"]["fps"]
		var l1: float = runs[1]["lineside"]["fps"]
		var gs: Dictionary = results[quality]["grass"]
		print("[open_grass] %-6s | %5.1f / %5.1f | %5.1f / %5.1f | %8d | %4d | %d" % [
			quality, c0, c1, l0, l1, int(runs[0]["chase"]["prims"]), int(runs[0]["chase"]["draws"]), int(gs["blades"])])
	# 风摆对比：晴（wind=0.15）与雷暴（wind=0.95），用同一草甸机位隔 0.6 s 连拍两张。
	_main._set_grass_preset("high")
	_place_train(420.0, 0.0)
	for wcase in [["calm", WeatherModel.Type.CLEAR], ["storm", WeatherModel.Type.THUNDERSTORM]]:
		var cname := String(wcase[0])
		wm.force(int(wcase[1]), true)
		wm.clear_manual()
		wm.set_time(15.0)
		await _frames(30)
		var gs: Dictionary = _grass_stats()
		var og: OpenGrass3D = _main.grass.open_grass
		print("[open_grass] wind=%s weather_wind=%.2f -> wind_strength=%.2f wind_dir=%s" % [cname, float(wm.current.get("wind", -1.0)), og.wind_strength, str(og.wind_direction)])
		var field: TerrainField = _main.field
		var tr: Transform3D = _main.track.sample_transform(430.0)
		var pos: Vector3 = tr.origin + tr.basis.x * 26.0
		pos.y = field.height_at(pos.x, pos.z) + 1.55
		var tr2: Transform3D = _main.track.sample_transform(452.0)
		var tgt: Vector3 = tr2.origin + tr2.basis.x * 9.0
		tgt.y = field.height_at(tgt.x, tgt.z) + 0.5
		_main.set_process(false)
		var cam: Camera3D = _main.cam_rig.cam
		cam.global_transform = Transform3D(Basis.looking_at((tgt - pos).normalized(), Vector3.UP), pos)
		await _frames(10)
		await _shot("og_wind_%s_a" % cname)
		await _frames(36)
		await _shot("og_wind_%s_b" % cname)
		_main.set_process(true)
		await _frames(4)
	_main._set_grass_preset(orig_preset)
	print("[open_grass] summary ", JSON.stringify(results))
	print("[open_grass] done in %.1fs" % (float(Time.get_ticks_msec() - t_start) / 1000.0))
	quit()
