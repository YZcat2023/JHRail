extends SceneTree
## 2000s 东亚行人实机近景验收（D3D12，≤640×360，仅近景，不拍全图）：
## godot.exe --path . --rendering-driver d3d12 --resolution 640x360 --script res://tools/pedestrian_capture.gd -- --out=res://captures/pedestrians

var main: Node
var cam: Camera3D
var out_dir := "res://captures/pedestrians"
var _snaps := 0
var _last_station_agent_pos := Vector3(INF, INF, INF)

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--out="):
			out_dir = String(a).substr(6)
	_run.call_deferred()

func _wait_frames(n: int) -> void:
	for _i in n:
		await process_frame

func _find_center(avoid: Array, min_sep: float, flat_weight: float) -> Vector2:
	var best := Vector2.ZERO
	var best_score := -1e9
	for iz in range(-58, 59, 3):
		for ix in range(-58, 59, 3):
			var x := float(ix) * 6.0
			var z := float(iz) * 6.0
			if absf(x) > 300.0 or absf(z) > 300.0:
				continue
			if not main.field.in_bounds(x, z, 42.0):
				continue
			var dt: float = main.field.distance_to_track(x, z)
			var dr: float = main.road_system.network.distance_to_center(x, z)
			var score := minf(dt, 55.0) + minf(dr, 48.0) * 1.35
			score -= main.field.slope_at(x, z) * flat_weight
			for raw in avoid:
				var p: Vector2 = raw as Vector2
				var d := Vector2(x - p.x, z - p.y).length()
				if d < min_sep:
					score -= (min_sep - d) * 9.0
			if score > best_score:
				best_score = score
				best = Vector2(x, z)
	return best

func _manual_at(world: Vector2, type_id: String, y_off: float = 0.03, rot: float = 0.0, scale: float = 1.0) -> Dictionary:
	var tr: TrackPath = main.track
	var best_s := 0.0
	var best_lat := 0.0
	var best_d := 1e20
	var s := 0.0
	while s < tr.length:
		var xf := tr.sample_transform(s)
		var r := xf.basis.x
		var rel := Vector3(world.x - xf.origin.x, 0.0, world.y - xf.origin.z)
		var lat := rel.dot(r)
		var cx := xf.origin.x + r.x * lat
		var cz := xf.origin.z + r.z * lat
		var d := Vector2(cx - world.x, cz - world.y).length()
		if d < best_d:
			best_d = d
			best_s = s
			best_lat = lat
		s += 1.5
	return {"type": type_id, "s": best_s, "lateral": best_lat, "y_offset": y_off, "rot": rot, "scale": scale}

func _snap(name: String, cam_pos: Vector3, look: Vector3, fov: float = 46.0, wait_frames: int = 14) -> void:
	cam.position = cam_pos
	cam.fov = fov
	cam.look_at(look, Vector3.UP)
	await _wait_frames(wait_frames)
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	if img.get_width() > 640 or img.get_height() > 360:
		print("[pedcap] ERROR 图像超过 640×360，拒绝保存: ", img.get_size())
		quit(2)
		return
	var path := out_dir.path_join(name + ".png")
	img.save_png(path)
	_snaps += 1
	print("[pedcap] ", name, " -> ", path, " size=", img.get_size(), " cam=", cam_pos, " look=", look)

func _nearest_active(prefix: String, around: Vector3, max_d: float = 36.0, avoid_pos: Vector3 = Vector3(INF, INF, INF), carry_only: bool = false) -> Dictionary:
	var best := {}
	var best_d := max_d
	for raw in main.pedestrians.get_active_summary():
		var a: Dictionary = raw as Dictionary
		var src := String(a.get("source", ""))
		var ok := src.begins_with(prefix) if prefix != "" else true
		if not ok:
			continue
		if carry_only and String(a.get("carry", "none")) == "none":
			continue
		var p: Array = a.get("pos", [0, 0, 0]) as Array
		if avoid_pos.x < 1e9:
			var da := Vector2(float(p[0]) - avoid_pos.x, float(p[2]) - avoid_pos.z).length()
			if da < 1.2:
				continue
		var d := Vector2(float(p[0]) - around.x, float(p[2]) - around.z).length()
		if d < best_d:
			best_d = d
			best = a
	return best

func _layout_transform(type_id: String) -> Transform3D:
	for ch in main.scenery.chunks:
		if not (ch is Dictionary):
			continue
		for iraw in ((ch as Dictionary).get("layout", []) as Array):
			if not (iraw is Dictionary):
				continue
			var it: Dictionary = iraw as Dictionary
			if String(it.get("type", "")) == type_id:
				return it.get("transform", Transform3D.IDENTITY) as Transform3D
	return Transform3D.IDENTITY

func _landmark_centers() -> Array:
	var out: Array = []
	for ch in main.scenery.chunks:
		if not (ch is Dictionary):
			continue
		for iraw in ((ch as Dictionary).get("layout", []) as Array):
			if not (iraw is Dictionary):
				continue
			var it: Dictionary = iraw as Dictionary
			var t := String(it.get("type", ""))
			if not (t.begins_with("mill_") or t.begins_with("old_flat_")):
				continue
			var xf := it.get("transform", Transform3D.IDENTITY) as Transform3D
			var center := xf.origin
			if main.scenery.catalog.has(t):
				var mesh = (main.scenery.catalog[t] as Dictionary).get("_mesh", null)
				if mesh is Mesh:
					var ab: AABB = (mesh as Mesh).get_aabb()
					center = xf * ab.get_center()
			out.append({"type": t, "center": center, "pos": xf.origin})
	return out

func _nearest_landmark_center(pos: Vector3, centers: Array) -> Vector3:
	var best := Vector3(INF, INF, INF)
	var best_d := 1e20
	for raw in centers:
		var c: Vector3 = ((raw as Dictionary).get("center", Vector3.ZERO) as Vector3)
		var d := Vector2(c.x - pos.x, c.z - pos.z).length()
		if d < best_d:
			best_d = d
			best = c
	return best

func _pick_landmark_stand(centers: Array) -> Dictionary:
	for raw in main.pedestrians._candidates:
		var c: Dictionary = raw as Dictionary
		if String(c.get("source", "")) != "landmark_front":
			continue
		var p: Vector3 = c.get("pos", Vector3.ZERO) as Vector3
		var bc := _nearest_landmark_center(p, centers)
		if Vector2(bc.x - p.x, bc.z - p.z).length() < 30.0:
			return {"pos": p, "building": bc, "candidate": c}
	return {}

func _snap_station_agent(name: String, yard_xf: Transform3D, avoid_pos: Vector3 = Vector3(INF, INF, INF), wait_frames: int = 16) -> bool:
	var around := yard_xf.origin
	var a := _nearest_active("station_", around, 46.0, avoid_pos)
	if a.is_empty():
		a = _nearest_active("", around, 60.0, avoid_pos)
	if a.is_empty():
		print("[pedcap] WARN 站台没有可用活跃行人 -> ", name)
		return false
	var tp := _agent_pos(a)
	_last_station_agent_pos = tp
	var target := tp + Vector3(0.0, 0.92, 0.0)
	var local := yard_xf.affine_inverse() * tp
	# 站在站台正面(+Z)朝站房/雨棚方向拍，镜头略偏右避免和雨棚立柱重合。
	var cam_local := local + Vector3(1.45, 0.50, 2.65)
	var cam_pos := yard_xf * cam_local
	print("[pedcap] station closeup ", name, " variant=", a.get("variant", ""), " source=", a.get("source", ""), " pos=", tp)
	await _snap(name, cam_pos, target, 40.0, wait_frames)
	return true

func _agent_pos(a: Dictionary) -> Vector3:
	var p: Array = a.get("pos", [0, 0, 0]) as Array
	return Vector3(float(p[0]), float(p[1]), float(p[2]))

func _snap_agent(name: String, prefix: String, around: Vector3, station_or_landmark: bool, wait_frames: int = 16, avoid_pos: Vector3 = Vector3(INF, INF, INF), carry_only: bool = false, lateral_shift: float = 0.0) -> bool:
	var a := _nearest_active(prefix, around, 40.0, avoid_pos, carry_only)
	if a.is_empty() and carry_only:
		a = _nearest_active(prefix, around, 40.0, avoid_pos)
	if a.is_empty():
		a = _nearest_active("", around, 60.0, avoid_pos)
	if a.is_empty():
		print("[pedcap] WARN 没有可用的活跃行人物 -> ", name)
		return false
	var tp := _agent_pos(a)
	var target := tp + Vector3(0.0, 0.93, 0.0)
	var outward := Vector2(tp.x - around.x, tp.z - around.z)
	if outward.length() < 0.25:
		outward = Vector2(0.0, 1.0)
	outward = outward.normalized()
	var off_xz := Vector3(outward.x, 0.0, outward.y) * 2.85
	# 城市：站到靠街一侧看行人，背后是店面；站台/旧楼：站到外侧看行人，背后是建筑。
	var cam_pos := target + off_xz + Vector3(0.0, 0.40, 0.0)
	if not station_or_landmark:
		var side := Vector3(outward.y, 0.0, -outward.x) * lateral_shift
		cam_pos = target - off_xz + side + Vector3(0.0, 0.32, 0.0)
		print("[pedcap] closeup ", name, " variant=", a.get("variant", ""), " source=", a.get("source", ""), " carry=", a.get("carry", ""))
	await _snap(name, cam_pos, target, 42.0, wait_frames)
	return true

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	var guard := 0
	while (main.city_system == null or main.road_system == null or main.scenery == null or main.farmland == null or main.pedestrians == null) and guard < 1800:
		await process_frame
		guard += 1
	await _wait_frames(20)
	for ch in main.get_children():
		if ch is CanvasLayer:
			(ch as CanvasLayer).visible = false
	main.weather_model.auto_weather = false
	main.weather_model.time_scale = 0.0
	main.weather_model.force(WeatherModel.Type.CLEAR, true, true)
	main.weather_model.set_time(15.6)
	cam = Camera3D.new()
	cam.name = "PedestrianCaptureCamera"
	cam.near = 0.08
	cam.far = 9000.0
	cam.current = true
	main.add_child(cam)
	await _wait_frames(8)

	# 四处相距足够远的近景场地：旧城临街 / 工地 / 老站整组 / 千禧楼+家属院。
	var ca := _find_center([], 0.0, 8.0)
	var station_center := _find_center([ca], 105.0, 46.0)
	var site_center := _find_center([ca, station_center], 88.0, 36.0)
	var bld_center := _find_center([ca, station_center, site_center], 78.0, 24.0)
	print("[pedcap] centers city=", ca, " station=", station_center, " site=", site_center, " bld=", bld_center)

	var old_flat_key := ""
	var mill_key := ""
	for k in main.scenery.catalog.keys():
		var ks := String(k)
		if ks.begins_with("old_flat_") and old_flat_key == "":
			old_flat_key = ks
		if ks.begins_with("mill_") and mill_key == "":
			mill_key = ks
	if old_flat_key == "" or mill_key == "":
		print("[pedcap] ERROR 未找到 old_flat_* / mill_* 景物目录")
		quit(3)
		return
	print("[pedcap] manual landmark keys: ", old_flat_key, " + ", mill_key)
	var manual: Array = [
		_manual_at(station_center, "old_station_yard", 0.08, 0.0, 1.0),
		_manual_at(bld_center + Vector2(-14.0, 0.0), old_flat_key, 0.05, 0.0, 1.0),
		_manual_at(bld_center + Vector2(14.0, 0.0), mill_key, 0.05, 0.0, 1.0),
	]
	main.scenery_overrides["manual"] = manual
	main._generate_scenery(main.current_scenery_seed)
	var yard_xf := _layout_transform("old_station_yard")
	print("[pedcap] actual station yard xf.origin=", yard_xf.origin)

	var doc := JHRailRouteDoc.from_catalog(JHCatalog.route_by_id(String(main.current_route_id)), main.track)
	doc.set_city_areas([
		{"id": "pedcap_old", "x0": ca.x - 44.0, "z0": ca.y - 30.0, "x1": ca.x + 44.0, "z1": ca.y + 30.0, "style": "auto", "density": 1.0, "variant": 20261217},
		{"id": "pedcap_site", "x0": site_center.x - 32.0, "z0": site_center.y - 23.0, "x1": site_center.x + 32.0, "z1": site_center.y + 23.0, "style": "construction", "density": 1.0, "variant": 7182818},
	])
	var t0 := Time.get_ticks_msec()
	main.apply_editor_city(doc)
	print("[pedcap] apply_editor_city ms=", Time.get_ticks_msec() - t0, " city=", main.city_system.get_stats())
	print("[pedcap] pedestrians=", main.pedestrians.get_stats())
	await _wait_frames(10)

	# 01 旧城人行道街景 + 02 行人近景
	var gy_c: float = main.field.height_at(ca.x, ca.y)
	await _snap("01_city_sidewalk_context", Vector3(ca.x - 13.0, gy_c + 1.55, ca.y + 3.75), Vector3(ca.x + 6.0, gy_c + 1.05, ca.y + 4.65), 50.0, 24)
	await _snap_agent("02_city_sidewalk_closeup", "city_", Vector3(ca.x, gy_c, ca.y), false)
	var used_city_pos := Vector3(INF, INF, INF)
	for raw in main.pedestrians.get_active_summary():
		var aa0: Dictionary = raw as Dictionary
		if String(aa0.get("source", "")).begins_with("city_"):
			used_city_pos = _agent_pos(aa0)
			break
	await _snap_agent("03_city_storefront_closeup", "city_storefront", Vector3(ca.x, gy_c, ca.y), false, 16, used_city_pos, true, 1.15)

	# 04 工地附近 + 05 民工/建筑工近景
	var gy_s: float = main.field.height_at(site_center.x, site_center.y)
	await _snap("04_construction_sidewalk_context", Vector3(site_center.x - 8.0, gy_s + 1.55, site_center.y + 3.75), Vector3(site_center.x + 3.0, gy_s + 1.10, site_center.y + 5.1), 50.0, 24)
	await _snap_agent("05_construction_worker_closeup", "city_site_gate", Vector3(site_center.x, gy_s, site_center.y), false)

	# 06 老站台近景（真实 manual yard 坐标，站台正面 +Z 朝站房雨棚看）+ 07/08 两个不同站台行人
	var station_cam := yard_xf * Vector3(4.8, 2.25, 10.2)
	var station_look := yard_xf * Vector3(-1.2, 1.35, -0.8)
	await _snap("06_station_yard_context", station_cam, station_look, 56.0, 26)
	await _snap_station_agent("07_station_yard_closeup", yard_xf)
	var used_station_pos := _last_station_agent_pos
	await _snap_station_agent("08_station_canopy_closeup", yard_xf, used_station_pos)

	# 09 千禧楼/家属院外围（真实 landmark 建筑中心）+ 10 楼前行人近景
	main.weather_model.set_time(11.3)
	await _wait_frames(12)
	var centers := _landmark_centers()
	var lm := _pick_landmark_stand(centers)
	if lm.is_empty():
		print("[pedcap] WARN 没有 landmark_front 候选，退回中心机位")
		var gy_b: float = main.field.height_at(bld_center.x, bld_center.y)
		await _snap("09_landmark_buildings_context", Vector3(bld_center.x + 0.5, gy_b + 2.0, bld_center.y + 24.0), Vector3(bld_center.x, gy_b + 3.3, bld_center.y), 54.0, 26)
		await _snap_agent("10_landmark_people_closeup", "landmark_", Vector3(bld_center.x, gy_b, bld_center.y), true)
	else:
		var lpos: Vector3 = lm["pos"] as Vector3
		var lcenter: Vector3 = lm["building"] as Vector3
		var lout := Vector2(lpos.x - lcenter.x, lpos.z - lcenter.z)
		if lout.length() < 0.2:
			lout = Vector2(0.0, 1.0)
		lout = lout.normalized()
		var lout3 := Vector3(lout.x, 0.0, lout.y)
		var ltarget := lpos + Vector3(0.0, 1.05, 0.0)
		# 站在路人外侧，看回建筑立面；人物在近景中段，楼在身后。
		var lright := Vector3(lout3.z, 0.0, -lout3.x)
		await _snap("09_landmark_buildings_context", ltarget + lout3 * 7.4 + lright * 2.3 + Vector3(0.0, 0.55, 0.0), ltarget - lout3 * 2.6 + Vector3(0.0, 1.35, 0.0), 52.0, 28)
		await _snap_agent("10_landmark_people_closeup", "landmark_", lcenter, true)

	# 11 雨天湿衣近景：重新对焦旧城人行道。
	main.weather_model.force(WeatherModel.Type.RAIN, true, true)
	main.weather_model.set_time(15.4)
	if main.weather != null:
		main.weather.prime_precipitation(1.0)
	await _snap("11_rain_city_sidewalk_context", Vector3(ca.x - 13.0, gy_c + 1.55, ca.y + 3.75), Vector3(ca.x + 6.0, gy_c + 1.05, ca.y + 4.65), 50.0, 34)
	await _snap_agent("12_rain_pedestrian_closeup", "city_", Vector3(ca.x, gy_c, ca.y), false)

	var out := {
		"centers": {"city": [ca.x, ca.y], "station": [station_center.x, station_center.y], "site": [site_center.x, site_center.y], "buildings": [bld_center.x, bld_center.y]},
		"manual": manual, "city_stats": main.city_system.get_stats(), "pedestrian_stats": main.pedestrians.get_stats(),
		"active_summary": main.pedestrians.get_active_summary(), "snaps": _snaps,
	}
	var f := FileAccess.open(out_dir.path_join("pedestrian_capture_stats.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  "))
		f.close()
	print("[pedcap] DONE snaps=", _snaps, " stats=", main.pedestrians.get_stats())
	quit(0)

