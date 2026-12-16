extends SceneTree
## 铁路下穿框架桥实机视觉验收：加载 main.tscn 完整场景，隐藏 UI、冻结天气与交通，
## 取景正交穿心干道、双孔框架桥、混凝土 PBR、路堑坡道与车辆驶入桥下。

var main: Node
var road: RoadSystem
var cam: Camera3D
var out_dir := "C:/Users/Administrator/Documents/Codex/2026-12-17/underpass_shots"

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--out="):
			out_dir = String(a).substr(6)
	_run.call_deferred()

func _wait_frames(n: int) -> void:
	for _i in n:
		await process_frame

func _ground_clamp(p: Vector3, margin: float = 1.2) -> Vector3:
	var gh: float = main.field.mesh_height_at(p.x, p.z)
	if p.y < gh + margin:
		p.y = gh + margin
	return p

func _snap(name: String, cam_pos: Vector3, look: Vector3, fov: float = 50.0, wait_frames: int = 16) -> void:
	cam.position = _ground_clamp(cam_pos)
	cam.fov = fov
	cam.look_at(look, Vector3.UP)
	await _wait_frames(wait_frames)
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	var path := out_dir.path_join(name + ".png")
	img.save_png(path)
	print("[upcap] ", name, " -> ", path, " cam=", cam.position, " look=", look)

func _lane_edge_of(lane_idx: int) -> int:
	return int(road.network.lanes[lane_idx]["edge"])

func _find_approaching_agent(edge_idx: int, near_point: Vector2, min_d: float, max_d: float, prefer_far_side: float = 0.0) -> Dictionary:
	var steps := 0
	while steps < 2600:
		steps += 1
		for a in road.traffic.agents:
			var li := int(a["lane"])
			if _lane_edge_of(li) != edge_idx:
				continue
			var lane: Dictionary = road.network.lanes[li]
			var sm := road.network.sample_lane(li, clampf(float(a["s"]), 0.0, float(lane["length"])))
			var pos: Vector3 = sm["pos"] as Vector3
			var tan: Vector3 = sm["tangent"] as Vector3
			var flat_p := Vector2(pos.x, pos.z)
			var d := flat_p.distance_to(near_point)
			if d < min_d or d > max_d:
				continue
			var to_cross := Vector2(near_point.x - pos.x, near_point.y - pos.z)
			var t2 := Vector2(tan.x, tan.z)
			if t2.length_squared() < 1e-5 or t2.normalized().dot(to_cross.normalized()) < 0.75:
				continue
			if prefer_far_side != 0.0 and (flat_p - near_point).dot(to_cross) * prefer_far_side < 0.0:
				pass
			road.traffic.sync_visuals()
			return {
				"agent": a, "lane": li, "pos": pos, "tan": tan,
				"right": Vector3(-tan.z, 0.0, tan.x).normalized(),
				"model": str(a.get("model_id", "")), "dist": d,
			}
		road.traffic.update_traffic(0.1)
	return {}

func _find_agent_in_lane_window(edge_idx: int, near_point: Vector2, max_d: float) -> Dictionary:
	var steps := 0
	while steps < 2600:
		steps += 1
		for a in road.traffic.agents:
			var li := int(a["lane"])
			if _lane_edge_of(li) != edge_idx:
				continue
			var lane: Dictionary = road.network.lanes[li]
			var sm := road.network.sample_lane(li, clampf(float(a["s"]), 0.0, float(lane["length"])))
			var pos: Vector3 = sm["pos"] as Vector3
			var d := Vector2(pos.x - near_point.x, pos.z - near_point.y).length()
			if d > max_d:
				continue
			var tan: Vector3 = sm["tangent"] as Vector3
			road.traffic.sync_visuals()
			return {"agent": a, "lane": li, "pos": pos, "tan": tan, "right": Vector3(-tan.z, 0.0, tan.x).normalized()}
		road.traffic.update_traffic(0.1)
	return {}

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	var guard := 0
	while (main.road_system == null or main.road_system.traffic == null) and guard < 1600:
		await process_frame
		guard += 1
	await _wait_frames(30)
	road = main.road_system
	for ch in main.get_children():
		if ch is CanvasLayer:
			(ch as CanvasLayer).visible = false
	main.weather_model.auto_weather = false
	main.weather_model.time_scale = 0.0
	main.weather_model.force(WeatherModel.Type.CLEAR, true, true)
	main.weather_model.set_time(15.6)
	cam = Camera3D.new()
	cam.name = "UnderpassCaptureCamera"
	cam.near = 0.08
	cam.far = 9000.0
	cam.current = true
	main.add_child(cam)
	await _wait_frames(20)
	road.traffic.frozen = true
	for _i in 10:
		road.traffic.update_traffic(0.2)
	road.traffic.sync_visuals()
	await _wait_frames(4)

	var ups: Array = road.network.underpasses
	if ups.is_empty():
		print("[upcap] ERROR no underpasses")
		quit(1)
		return
	var c0: Dictionary = ups[0]
	var p0: Vector2 = c0["point"]
	var d0: Vector2 = c0["dir"]
	var r0: Vector2 = c0["right"]
	var up0 := Vector3(p0.x, 0.0, p0.y)
	var dir0 := Vector3(d0.x, 0.0, d0.y)
	var right0 := Vector3(r0.x, 0.0, r0.y)
	var road_y := RoadUnderpass.ROAD_SURFACE_BOTTOM_Y

	# 01 桥面与铁路正交关系俯视：桥孔轴线垂直于铁路，桥面横跨铁路走廊
	await _snap("01_underpass_orthogonal_aerial", up0 - dir0 * 34.0 + right0 * 26.0 + Vector3.UP * 34.0, up0 + Vector3.UP * (-2.2), 46.0, 18)
	# 02 路堑坡道与双孔门洞：从路侧高处看整座框架桥
	await _snap("02_underpass_portal_valley", up0 + dir0 * 40.0 + right0 * 18.0 + Vector3.UP * 9.5, up0 + Vector3.UP * (-2.4), 48.0, 16)
	# 03 桥下净空与中墩：站在桥孔内看向另一侧洞口
	await _snap("03_inside_tunnel_pier", Vector3(up0.x, road_y + 1.55, up0.z) + dir0 * 0.6 + right0 * (-0.4), Vector3(up0.x, road_y + 1.2, up0.z) - dir0 * 6.0, 68.0, 16)
	# 04 混凝土 PBR 近景：桥台/中墩/顶板模板缝、气孔与水渍
	await _snap("04_concrete_frame_macro", up0 + dir0 * (float(c0["half_len"]) + 5.2) + right0 * 2.6 + Vector3.UP * (road_y + 2.7), up0 + dir0 * float(c0["half_len"]) + right0 * 1.9 + Vector3.UP * (road_y + 2.1), 40.0, 16)
	# 05 限高牌与桥台近景
	await _snap("05_clearance_sign_portal", up0 + dir0 * (float(c0["half_len"]) + 6.5) + right0 * 0.6 + Vector3.UP * (road_y + 1.5), up0 + dir0 * float(c0["half_len"]) + right0 * 1.4 + Vector3.UP * (road_y + 4.05), 34.0, 16)

	# 06 等待一辆车沿正交干道驶向桥下，从车后上方取景
	var approach := _find_approaching_agent(int(c0["edge"]), p0, 10.0, 34.0)
	if not approach.is_empty():
		var pos: Vector3 = approach["pos"]
		var tan: Vector3 = approach["tan"]
		tan.y = 0.0
		tan = tan.normalized()
		var right := Vector3(-tan.z, 0.0, tan.x)
		print("[upcap] approach car=", approach["model"], " dist=", approach["dist"])
		await _snap("06_car_approaching_underpass", pos - tan * 15.0 + right * 4.2 + Vector3.UP * 5.0, pos + tan * 9.0 + Vector3.UP * (-1.4), 52.0, 16)
		# 07 车辆驶入桥孔近景：取同一辆车前进 16m 后的位置（直接推进该车沿车道）
		var a: Dictionary = approach["agent"]
		var li := int(a["lane"])
		var lane: Dictionary = road.network.lanes[li]
		var s0 := float(a["s"])
		var s1 := minf(s0 + 18.0, float(lane["length"]) - 1.0)
		var sm2 := road.network.sample_lane(li, s1)
		var p2: Vector3 = sm2["pos"] as Vector3
		var t2: Vector3 = sm2["tangent"] as Vector3
		t2.y = 0.0
		t2 = t2.normalized()
		if p2.y < road_y + 0.6:
			# 车已在桥孔内：用另一辆稍远的车或直接把相机放在洞口内侧对准这辆车
			await _snap("07_car_under_bridge", p2 - t2 * 7.5 + Vector3(t2.z, 0.0, -t2.x) * 1.4 + Vector3.UP * 1.5, p2 + t2 * 2.0 + Vector3.UP * 0.9, 50.0, 16)
	else:
		print("[upcap] warning: no approaching car found for shot 06")

	# 08 车辆在桥下行驶（若已找到 agent）
	var in_tunnel := _find_agent_in_lane_window(int(c0["edge"]), p0, float(c0["half_len"]) + 1.5)
	if not in_tunnel.is_empty():
		var pos: Vector3 = in_tunnel["pos"]
		var tan: Vector3 = in_tunnel["tan"]
		tan.y = 0.0
		tan = tan.normalized()
		print("[upcap] tunnel car=", str(in_tunnel["agent"].get("model_id", "")), " y=", pos.y)
		await _snap("08_traffic_inside_underpass", pos - tan * 8.5 + Vector3(tan.z, 0.0, -tan.x) * 1.5 + Vector3.UP * 1.35, pos + tan * 3.5 + Vector3.UP * 0.7, 56.0, 16)
	else:
		print("[upcap] warning: no car inside underpass window found for shot 08")

	# 09 全部 4 座下穿总览（世界俯视）
	await _snap("09_network_underpasses_overview", Vector3(0.0, 620.0, 760.0), Vector3(0.0, 0.0, 0.0), 54.0, 18)

	# 天气：雨天湿混凝土与桥下车辆
	main.weather_model.force(WeatherModel.Type.RAIN, true, true)
	main.weather_model.set_time(15.2)
	if main.weather != null:
		main.weather.prime_precipitation(1.0)
	await _wait_frames(36)
	var wet := _find_agent_in_lane_window(int(c0["edge"]), p0, float(c0["half_len"]) + 12.0)
	var wet_cam_from := up0 + dir0 * (float(c0["half_len"]) + 14.0) + right0 * 7.5 + Vector3.UP * 4.2
	var wet_look := up0 + Vector3.UP * (road_y + 1.6)
	if not wet.is_empty():
		var wp: Vector3 = wet["pos"]
		wet_cam_from = wp - dir0 * 10.0 + right0 * 4.6 + Vector3.UP * (wp.y - road_y + 3.2)
		wet_look = wp + dir0 * 4.0 + Vector3.UP * 0.8
	await _snap("10_wet_concrete_rain", wet_cam_from, wet_look, 50.0, 22)

	# 保存验收数据
	var stats := road.get_stats()
	stats["underpass_details"] = []
	for c in ups:
		stats["underpass_details"].append({
			"id": str(c["id"]), "edge": str(road.network.edges[int(c["edge"])]["id"]),
			"angle_deg": float(c["angle_deg"]), "sin_angle": float(c["sin_angle"]),
			"half_len": float(c["half_len"]), "ramp_len": float(c["ramp_len"]),
			"depth": float(c["depth"]), "road_bottom_y": float(c["road_bottom_y"]),
			"point": [float(c["point"].x), float(c["point"].y)],
		})
	stats["catalog_models"] = main.road_system.library.entry_count()
	var f := FileAccess.open(out_dir.path_join("underpass_capture_stats.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(stats, "  "))
		f.close()
	print("[upcap] DONE stats=", JSON.stringify(stats.get("network", {})))
	quit(0)
