extends SceneTree
## 公路系统实机视觉验收：加载 main.tscn 的完整场景，仅隐藏 UI、改用验收相机，
## 从真实运行的交通流中取景，输出沥青/碎石/断头路/雨天和车辆近景。

var main: Node
var road: RoadSystem
var cam: Camera3D
var out_dir := "C:/Users/Administrator/Documents/Codex/2026-12-16/godot-pbr/outputs/road_shots"

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--out="):
			out_dir = String(a).substr(6)
	_run.call_deferred()

func _wait_frames(n: int) -> void:
	for _i in n:
		await process_frame

func _snap(name: String, cam_pos: Vector3, look: Vector3, fov: float = 50.0, wait_frames: int = 14) -> void:
	cam.position = cam_pos
	cam.fov = fov
	cam.look_at(look, Vector3.UP)
	await _wait_frames(wait_frames)
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	var path := out_dir.path_join(name + ".png")
	img.save_png(path)
	print("[roadcap] ", name, " -> ", path, " cam=", cam_pos, " look=", look)

func _pose(a: Dictionary) -> Dictionary:
	var li := int(a["lane"])
	var lane: Dictionary = road.network.lanes[li]
	var s := clampf(float(a["s"]), 0.0, float(lane["length"]))
	var sm := road.network.sample_lane(li, s)
	var tan: Vector3 = sm["tangent"] as Vector3
	tan.y = 0.0
	if tan.length_squared() < 1e-5:
		tan = Vector3.FORWARD
	tan = tan.normalized()
	var right := Vector3(-tan.z, 0.0, tan.x)
	return {
		"pos": sm["pos"] as Vector3, "tan": tan, "right": right, "lane": li,
		"surface": str(lane["surface"]), "remaining": float(lane["length"]) - s,
		"dead_end": road.network.is_dead_end_node(str(lane["to_node"])),
		"model": str(a.get("model_id", "")),
	}

func _find_asphalt_agent(prefer_model_part: String = "") -> Dictionary:
	var best := {}
	var best_score := -1.0
	for a in road.traffic.agents:
		var p := _pose(a)
		if p["surface"] != "asphalt":
			continue
		var score := 1.0
		if prefer_model_part != "" and p["model"].contains(prefer_model_part):
			score += 4.0
		# 同车道前后 40m 内有同伴的镜头更丰富
		var li := int(p["lane"])
		for b in road.traffic.agents:
			if b == a:
				continue
			if int(b["lane"]) == li and absf(float(b["s"]) - float(a["s"])) < 42.0:
				score += 2.0
		score += float(a.get("speed", 0.0)) * 0.02
		if score > best_score:
			best_score = score
			best = p
	return best

func _lane_center_pose(li: int, s: float) -> Dictionary:
	var lane: Dictionary = road.network.lanes[li]
	var sm := road.network.sample_lane(li, clampf(s, 0.0, float(lane["length"])))
	var tan: Vector3 = sm["tangent"] as Vector3
	tan.y = 0.0
	tan = tan.normalized()
	var right := Vector3(-tan.z, 0.0, tan.x)
	return {"pos": sm["pos"] as Vector3, "tan": tan, "right": right}

func _quiet_lane(surface: String) -> Dictionary:
	var best_li := -1
	var best_len := 0.0
	for li in road.network.lanes.size():
		var lane: Dictionary = road.network.lanes[li]
		if str(lane["surface"]) != surface or float(lane["length"]) < 30.0:
			continue
		# 碎石取景只选独立的田间支路，避开与沥青环线相接的外环角部支路。
		if surface == "gravel" and not str(lane["id"]).contains("field_spur"):
			continue
		var crowded := false
		for a in road.traffic.agents:
			if int(a["lane"]) == li:
				crowded = true
				break
		if crowded:
			continue
		if float(lane["length"]) > best_len:
			best_len = float(lane["length"])
			best_li = li
	return {"lane": best_li, "length": best_len}

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	# 等场景构建完成
	var guard := 0
	while (main.road_system == null or main.road_system.traffic == null) and guard < 1200:
		await process_frame
		guard += 1
	await _wait_frames(30)
	road = main.road_system
	# 隐藏全部 UI 层（首页、HUD），保留完整 3D 场景与光照
	for ch in main.get_children():
		if ch is CanvasLayer:
			(ch as CanvasLayer).visible = false
	main.weather_model.auto_weather = false
	main.weather_model.time_scale = 0.0
	main.weather_model.force(WeatherModel.Type.CLEAR, true, true)
	main.weather_model.set_time(16.1)
	cam = Camera3D.new()
	cam.name = "RoadCaptureCamera"
	cam.near = 0.12
	cam.far = 9000.0
	cam.current = true
	main.add_child(cam)
	await _wait_frames(20)

	# 冻结主循环交通更新，自行推进到所需场景
	road.traffic.frozen = true
	for _i in 14:
		road.traffic.update_traffic(0.25)
	road.traffic.sync_visuals()
	await _wait_frames(4)

	# 01 沥青环线 3/4 俯视：取景当前最热闹的沥青路段
	var busy := _find_asphalt_agent()
	if not busy.is_empty():
		var p: Vector3 = busy["pos"]
		var t: Vector3 = busy["tan"]
		var r: Vector3 = busy["right"]
		await _snap("01_asphalt_ring_traffic", p - t * 17.0 + r * 9.5 + Vector3.UP * 6.6, p + t * 5.0 + Vector3.UP * 1.0, 50.0)

	# 02 沥青路 2000s 民用车近景（优先家用轿车/掀背/2000s 车）
	var close := _find_asphalt_agent("2000s")
	if close.is_empty():
		close = _find_asphalt_agent("sedan")
	if not close.is_empty():
		var p: Vector3 = close["pos"]
		var t: Vector3 = close["tan"]
		var r: Vector3 = close["right"]
		print("[roadcap] close car=", close["model"], " remaining=", close["remaining"])
		await _snap("02_asphalt_2000s_car_closeup", p + t * 5.8 + r * 3.5 + Vector3.UP * 1.85, p + Vector3.UP * 0.72, 42.0)

	# 03 内侧碎石支路低机位：等一个真实车辆靠近断头路
	var dead := {}
	var steps := 0
	while steps < 2200 and dead.is_empty():
		road.traffic.update_traffic(0.1)
		for a in road.traffic.agents:
			var p := _pose(a)
			if p["surface"] == "gravel" and bool(p["dead_end"]) and float(p["remaining"]) > 5.0 and float(p["remaining"]) < 24.0:
				dead = p
				break
		steps += 1
	road.traffic.sync_visuals()
	if not dead.is_empty():
		var p: Vector3 = dead["pos"]
		var t: Vector3 = dead["tan"]
		var r: Vector3 = dead["right"]
		print("[roadcap] dead-end car=", dead["model"], " remaining=", dead["remaining"], " after steps=", steps)
		await _snap("03_gravel_dead_end_car", p - t * 7.8 + r * 3.1 + Vector3.UP * 2.9, p + t * 7.5 + Vector3.UP * 1.15, 50.0)
	else:
		print("[roadcap] warning: no gravel dead-end car found in ", steps, " steps")

	# 04 沥青 PBR 贴图近景：低机位沿无车路段看纹理
	var qa := _quiet_lane("asphalt")
	if int(qa["lane"]) >= 0:
		var q := _lane_center_pose(int(qa["lane"]), 18.0)
		var p: Vector3 = q["pos"]
		var t: Vector3 = q["tan"]
		var r: Vector3 = q["right"]
		await _snap("04_asphalt_pbr_macro", p + r * 1.1 + Vector3.UP * 0.62, p + t * 7.0 - r * 0.5 + Vector3.UP * 0.05, 52.0)

	# 05 碎石 PBR 贴图近景
	var qg := _quiet_lane("gravel")
	if int(qg["lane"]) >= 0:
		var q := _lane_center_pose(int(qg["lane"]), float(qg["length"]) * 0.42)
		var p: Vector3 = q["pos"]
		var t: Vector3 = q["tan"]
		var r: Vector3 = q["right"]
		await _snap("05_gravel_pbr_macro", p + r * 0.6 + Vector3.UP * 0.60, p + t * 6.0 + Vector3.UP * 0.10, 52.0)

	# 06 路网俯视总览
	await _snap("06_road_network_aerial", Vector3(0.0, 520.0, 690.0), Vector3(0.0, 0.0, 10.0), 52.0, 18)

	# 07 雨天湿沥青与车辆：切到真实 RAIN 天气，等待环境同步
	main.weather_model.force(WeatherModel.Type.RAIN, true, true)
	main.weather_model.set_time(15.4)
	if main.weather != null:
		main.weather.prime_precipitation(1.0)
	await _wait_frames(40)
	var wet_pose := _find_asphalt_agent("2000s")
	if wet_pose.is_empty():
		wet_pose = _find_asphalt_agent()
	if not wet_pose.is_empty():
		var p: Vector3 = wet_pose["pos"]
		var t: Vector3 = wet_pose["tan"]
		var r: Vector3 = wet_pose["right"]
		await _snap("07_wet_asphalt_rain", p + t * 8.5 + r * 3.6 + Vector3.UP * 2.0, p + Vector3.UP * 0.85, 45.0, 24)

	# 保存验收数据
	var stats := road.get_stats()
	stats["traffic_sim_extra_steps_for_dead_end_shot"] = steps
	stats["catalog_models"] = main.road_system.library.entry_count()
	var f := FileAccess.open(out_dir.path_join("road_capture_stats.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(stats, "  "))
		f.close()
	print("[roadcap] DONE stats=", JSON.stringify(stats))
	quit(0)
