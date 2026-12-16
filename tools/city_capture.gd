extends SceneTree
## 随机城市实机视觉验收：加载 main.tscn 完整场景，隐藏 UI，改用验收相机，
## 在远离铁路/公路的地块划两块城市区域（混合旧城 + 建筑工地），渲染多机位截图。

var main: Node
var cam: Camera3D
var out_dir := "res://captures/city"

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
	print("[citycap] ", name, " -> ", path, " cam=", cam_pos, " look=", look)

func _best_center(avoid: Array) -> Vector2:
	var best := Vector2.ZERO
	var best_score := -1e9
	for iz in range(-78, 79, 6):
		for ix in range(-78, 79, 6):
			var x := float(ix) * 4.0
			var z := float(iz) * 4.0
			if absf(x) > 320.0 or absf(z) > 320.0:
				continue
			var skip := false
			for r in avoid:
				var rr: Rect2 = r as Rect2
				if rr.grow(70.0).has_point(Vector2(x, z)):
					skip = true
					break
			if skip:
				continue
			var d: float = main.field.distance_to_track(x, z)
			var rd: float = main.road_system.network.distance_to_center(x, z)
			var score := minf(d, 70.0) + minf(rd, 34.0) * 1.6
			if score > best_score:
				best_score = score
				best = Vector2(x, z)
	return best

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	var guard := 0
	while (main.city_system == null or main.road_system == null or main.scenery == null or main.farmland == null) and guard < 1500:
		await process_frame
		guard += 1
	await _wait_frames(30)
	for ch in main.get_children():
		if ch is CanvasLayer:
			(ch as CanvasLayer).visible = false
	main.weather_model.auto_weather = false
	main.weather_model.time_scale = 0.0
	main.weather_model.force(WeatherModel.Type.CLEAR, true, true)
	main.weather_model.set_time(15.6)
	cam = Camera3D.new()
	cam.name = "CityCaptureCamera"
	cam.near = 0.1
	cam.far = 9000.0
	cam.current = true
	main.add_child(cam)
	await _wait_frames(12)

	# 选两块远离铁路与公路的地块：A=旧城混合 96×64 m；B=建筑工地 68×56 m
	var ca := _best_center([])
	var ra := Rect2(ca.x - 48.0, ca.y - 32.0, 96.0, 64.0)
	var cb := _best_center([ra])
	var rb := Rect2(cb.x - 34.0, cb.y - 28.0, 68.0, 56.0)
	print("[citycap] areaA center=", ca, " rect=", ra, " | areaB center=", cb, " rect=", rb)
	var doc := JHRailRouteDoc.from_catalog(JHCatalog.route_by_id(String(main.current_route_id)), main.track)
	doc.set_city_areas([
		{"id": "cap_old", "x0": ra.position.x, "z0": ra.position.y, "x1": ra.end.x, "z1": ra.end.y, "style": "auto", "density": 1.0, "variant": 20261217},
		{"id": "cap_site", "x0": rb.position.x, "z0": rb.position.y, "x1": rb.end.x, "z1": rb.end.y, "style": "construction", "density": 1.0, "variant": 7182818},
	])
	var t0 := Time.get_ticks_msec()
	main.apply_editor_city(doc)
	print("[citycap] apply_editor_city ms=", Time.get_ticks_msec() - t0, " stats=", main.city_system.get_stats())
	await _wait_frames(10)

	var gy_a: float = main.field.height_at(ca.x, ca.y)
	var gy_b: float = main.field.height_at(cb.x, cb.y)
	print("[citycap] ground y: A=", gy_a, " B=", gy_b)

	# 01 旧城区俯视
	await _snap("01_area_old_town_overview", Vector3(ca.x - 4.0, gy_a + 86.0, ca.y + 92.0), Vector3(ca.x, gy_a, ca.y + 2.0), 48.0, 16)
	# 02 人行道低机位沿街（正侧 z=+4.45）
	await _snap("02_sidewalk_along_street", Vector3(ca.x - 15.0, gy_a + 1.05, ca.y + 4.55), Vector3(ca.x + 6.0, gy_a + 0.05, ca.y + 4.35), 50.0)
	# 03 人行道俯拍方砖与路缘石
	await _snap("03_sidewalk_topdown_tiles", Vector3(ca.x + 4.0, gy_a + 2.7, ca.y + 4.8), Vector3(ca.x + 4.3, gy_a + 0.0, ca.y + 4.25), 50.0)
	# 03b 另一段俯拍
	await _snap("03b_sidewalk_topdown_b", Vector3(ca.x - 20.0, gy_a + 2.7, ca.y + 4.8), Vector3(ca.x - 19.7, gy_a + 0.0, ca.y + 4.25), 50.0)
	# 04 临街商铺立面（负侧 z=-5.92 朝向街道）
	await _snap("04_storefront_signs_a", Vector3(ca.x - 2.0, gy_a + 2.0, ca.y + 1.8), Vector3(ca.x - 7.0, gy_a + 3.0, ca.y - 5.9), 56.0)
	# 05 临街商铺另一角度（正侧）
	await _snap("05_storefront_signs_b", Vector3(ca.x + 10.0, gy_a + 2.0, ca.y - 1.6), Vector3(ca.x + 15.0, gy_a + 3.0, ca.y + 5.9), 56.0)
	# 06 工地俯视
	await _snap("06_construction_overview", Vector3(cb.x - 6.0, gy_b + 30.0, cb.y + 40.0), Vector3(cb.x, gy_b + 2.0, cb.y - 2.0), 55.0, 16)
	# 07 工地围挡 / 告示牌 / 桩基近景
	await _snap("07_construction_fence_piles", Vector3(cb.x - 12.0, gy_b + 2.3, cb.y + 2.2), Vector3(cb.x - 4.0, gy_b + 1.4, cb.y + 9.6), 56.0)
	# 08 工地挖机 / 工人 / 钢筋
	await _snap("08_construction_excavator_workers", Vector3(cb.x + 12.0, gy_b + 5.5, cb.y + 16.0), Vector3(cb.x + 2.0, gy_b + 1.6, cb.y + 12.5), 56.0)
	# 09 工地整体俯视（带塔吊）
	await _snap("09_construction_crane", Vector3(cb.x + 26.0, gy_b + 18.0, cb.y + 30.0), Vector3(cb.x - 2.0, gy_b + 9.0, cb.y + 6.0), 58.0, 16)
	# 10 雨天湿滑人行道 + 招牌
	main.weather_model.force(WeatherModel.Type.RAIN, true, true)
	main.weather_model.set_time(15.4)
	if main.weather != null:
		main.weather.prime_precipitation(1.0)
	await _wait_frames(40)
	await _snap("10_rain_sidewalk_storefront", Vector3(ca.x + 4.0, gy_a + 1.9, ca.y + 1.4), Vector3(ca.x - 3.0, gy_a + 2.5, ca.y - 5.9), 56.0, 20)
	await _snap("11_rain_sidewalk_wet", Vector3(ca.x - 13.0, gy_a + 1.0, ca.y + 4.55), Vector3(ca.x + 6.0, gy_a + 0.05, ca.y + 4.35), 50.0, 20)

	var st: Dictionary = main.city_system.get_stats()
	var f := FileAccess.open(out_dir.path_join("city_capture_stats.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"areas": [ra, rb], "stats": st}, "  "))
		f.close()
	print("[citycap] DONE")
	quit(0)
