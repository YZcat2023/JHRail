extends SceneTree
## 电线杆 / 2000s–2010s 路灯视觉验收：独立模型近景 + 完整主场景城市/乡村日夜截图。
## 运行：godot_console.exe --path . --rendering-driver d3d12 --resolution 640x360 --script res://tools/utility_capture.gd

var out_dir := "res://captures/power_poles"
var main: Node
var cam: Camera3D
var env: Environment
var sun: DirectionalLight3D
var preview_root: Node3D
var pool: UtilityLightPool
var mats: Dictionary

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--out="):
			out_dir = String(a).substr(6)
	_run.call_deferred()

func _wait_frames(n: int) -> void:
	for _i in n:
		await process_frame

func _snap(name: String, cam_pos: Vector3, look: Vector3, fov: float = 52.0, wait_frames: int = 12) -> void:
	cam.global_position = cam_pos
	cam.fov = fov
	cam.look_at(look, Vector3.UP)
	await _wait_frames(wait_frames)
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	var path := out_dir.path_join(name + ".png")
	img.save_png(path)
	print("[utilitycap] ", name, " -> ", path)

func _make_env(parent: Node) -> WorldEnvironment:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.95
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_bloom = 0.08
	var we := WorldEnvironment.new()
	we.environment = env
	parent.add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46.0, -28.0, 0.0)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	parent.add_child(sun)
	return we

func _set_day() -> void:
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.95
	env.background_energy_multiplier = 1.0
	sun.visible = true
	sun.light_energy = 1.35
	if pool != null:
		pool.update_pool(0.0, cam.global_position, 200.0)

func _set_night(darkness: float = 1.0) -> void:
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.012, 0.022, 0.055)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.12, 0.18, 0.32)
	env.ambient_light_energy = 0.24
	sun.visible = false
	if not mats.is_empty():
		CityUtilityFactory.apply_night(mats, darkness)
	if pool != null:
		pool.set_lights(pool._lights)
		pool.update_pool(darkness, cam.global_position, 200.0)

func _run_standalone() -> void:
	print("[utilitycap] standalone lineup start")
	preview_root = Node3D.new()
	preview_root.name = "UtilityPreview"
	root.add_child(preview_root)
	_make_env(preview_root)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(110.0, 70.0)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.30, 0.33, 0.29)
	gm.roughness = 0.95
	ground.material_override = gm
	preview_root.add_child(ground)
	cam = Camera3D.new()
	cam.near = 0.08
	cam.far = 8000.0
	cam.current = true
	preview_root.add_child(cam)
	mats = CityUtilityFactory.create_materials()
	var batch := CityBatch.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261217
	var stats: Dictionary = {}
	var lights: Array = []
	var pole_xf := Transform3D(Basis.IDENTITY, Vector3(-10.0, 0.0, 0.0))
	CityUtilityFactory.build_utility_pole(batch, mats, pole_xf, 2.0, rng, {"transformer": true}, stats)
	CityUtilityFactory.build_utility_pole(batch, mats, Transform3D(Basis.IDENTITY, Vector3(-1.0, 0.0, -5.0)), 4.0, rng, {}, stats)
	var lamp_x := [-3.0, 3.0, 9.0, 15.0]
	var styles := ["sodium_single", "sodium_double", "yulan", "lantern"]
	for i in 4:
		var xf := Transform3D(Basis.IDENTITY, Vector3(float(lamp_x[i]), 0.0, 0.0))
		lights.append_array(CityUtilityFactory.build_street_lamp(batch, mats, xf, String(styles[i]), rng, stats, {"road_sign": -1.0, "rural": false}))
	batch.commit(preview_root, "PreviewUtility")
	pool = UtilityLightPool.new()
	pool.pool_size = 8
	preview_root.add_child(pool)
	pool.set_lights(lights)
	CityUtilityFactory.apply_night(mats, 0.0)
	_set_day()
	await _snap("01_lineup_day", Vector3(2.5, 8.6, 25.0), Vector3(2.5, 4.1, 0.0), 48.0, 16)
	await _snap("02_pole_transformer_closeup_day", Vector3(-5.5, 7.0, 9.5), Vector3(-10.0, 5.2, 0.0), 52.0, 12)
	await _snap("03_four_streetlights_closeup_day", Vector3(6.0, 5.2, 12.2), Vector3(6.0, 4.9, 0.0), 58.0, 12)
	_set_night(1.0)
	await _snap("04_four_streetlights_closeup_night", Vector3(6.0, 5.2, 12.2), Vector3(6.0, 4.9, 0.0), 58.0, 18)
	await _snap("05_pole_transformer_closeup_night", Vector3(-5.5, 7.0, 9.5), Vector3(-10.0, 5.2, 0.0), 52.0, 12)
	preview_root.queue_free()
	await _wait_frames(3)
	preview_root = null
	pool = null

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

func _run_main() -> void:
	print("[utilitycap] main scene start")
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	var guard := 0
	while (main.city_system == null or main.road_system == null or main.scenery == null or main.farmland == null or main.rural_utilities == null) and guard < 1800:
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
	cam.name = "UtilityCaptureCamera"
	cam.near = 0.1
	cam.far = 9000.0
	cam.current = true
	main.add_child(cam)
	await _wait_frames(10)
	# 选一块 96×64 m 旧城街，生成城市并随之重建乡村设施，保证城乡避让。
	var ca := _best_center([])
	var ra := Rect2(ca.x - 48.0, ca.y - 32.0, 96.0, 64.0)
	var doc := JHRailRouteDoc.from_catalog(JHCatalog.route_by_id(String(main.current_route_id)), main.track)
	doc.set_city_areas([{"id": "cap_utility", "x0": ra.position.x, "z0": ra.position.y, "x1": ra.end.x, "z1": ra.end.y, "style": "old_town", "density": 1.0, "variant": 20261217}])
	main.apply_editor_city(doc)
	await _wait_frames(20)
	var gy: float = main.field.height_at(ca.x, ca.y)
	print("[utilitycap] city spots: poles=", main.city_system.utility_pole_spots.size(), " lamps=", main.city_system.utility_lamp_spots.size())
	# 城市街景：街道沿 X，宽约 12 m（两侧立面 ±5.92 m），机位放在路面上沿街看，不能进店铺。
	await _snap("06_city_street_day", Vector3(ca.x - 24.0, gy + 2.8, ca.y + 1.6), Vector3(ca.x + 6.0, gy + 3.9, ca.y - 0.6), 60.0, 16)
	await _snap("07_city_poles_lamps_closeup_day", Vector3(ca.x - 7.0, gy + 2.4, ca.y + 2.6), Vector3(ca.x + 3.0, gy + 5.6, ca.y - 3.8), 62.0, 12)
	main.weather_model.set_time(21.0)
	await _wait_frames(30)
	await _snap("08_city_street_night", Vector3(ca.x - 24.0, gy + 2.8, ca.y + 1.6), Vector3(ca.x + 6.0, gy + 3.9, ca.y - 0.6), 60.0, 22)
	await _snap("09_city_poles_lamps_closeup_night", Vector3(ca.x - 7.0, gy + 2.4, ca.y + 2.6), Vector3(ca.x + 3.0, gy + 5.6, ca.y - 3.8), 62.0, 18)
	# 乡村：取靠得最近的一组乡道杆/灯，机位落在道路上方向杆列看。
	main.weather_model.set_time(15.6)
	await _wait_frames(8)
	var pspots: Array = main.rural_utilities.pole_spots
	var lspots: Array = main.rural_utilities.lamp_spots
	print("[utilitycap] rural spots: poles=", pspots.size(), " lamps=", lspots.size(), " stats=", main.rural_utilities.get_stats())
	if pspots.size() >= 2:
		var p0: Vector3 = pspots[0] as Vector3
		var best_i := 1
		var best_d := 1e9
		for i in range(1, pspots.size()):
			var d: float = p0.distance_to(pspots[i] as Vector3)
			if d > 16.0 and d < best_d:
				best_d = d
				best_i = i
		var p1: Vector3 = pspots[best_i] as Vector3
		var cen := (p0 + p1) * 0.5
		var tan := (p1 - p0)
		tan.y = 0.0
		tan = tan.normalized()
		var nrm := Vector3(-tan.z, 0.0, tan.x)
		var cpos := cen + nrm * 7.0
		var cneg := cen - nrm * 7.0
		var net = main.road_system.network
		var cam_side := cpos if net.distance_to_center(cpos.x, cpos.z) < net.distance_to_center(cneg.x, cneg.z) else cneg
		var road_sign := 1.0 if cam_side == cpos else -1.0
		var cam_pos := cam_side - tan * 11.0 + Vector3(0.0, 5.6, 0.0)
		var look := cen + Vector3(0.0, 4.3, 0.0)
		await _snap("10_rural_road_day", cam_pos, look, 56.0, 16)
		main.weather_model.set_time(21.0)
		await _wait_frames(30)
		await _snap("11_rural_road_night", cam_pos, look, 56.0, 22)
	print("[utilitycap] DONE")
	quit(0)

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	await _run_standalone()
	await _run_main()
