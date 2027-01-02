extends SceneTree
## 单栋临街商铺近景探针：用 CityBuildingFactory 直接产一栋楼，拍檐口/女儿墙的近景截图。

var out_dir := "user://"

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--out="):
			out_dir = String(a).substr(6)
	_run.call_deferred()

func _wait(n: int) -> void:
	for _i in n:
		await process_frame

func _shot(cam: Camera3D, name: String, pos: Vector3, look: Vector3, fov: float = 52.0) -> void:
	cam.position = pos
	cam.fov = fov
	cam.look_at(look, Vector3.UP)
	await _wait(10)
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	var path := out_dir.path_join(name + ".png")
	img.save_png(path)
	print("[edgeprobe] ", name, " -> ", path)

func _run() -> void:
	root.size = Vector2i(640, 360)
	DisplayServer.window_set_size(Vector2i(640, 360))
	DirAccess.make_dir_recursive_absolute(out_dir)

	var world := Node3D.new()
	world.name = "ProbeWorld"
	root.add_child(world)

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.55, 0.68, 0.82)
	sky_mat.sky_horizon_color = Color(0.78, 0.84, 0.88)
	sky_mat.ground_bottom_color = Color(0.45, 0.47, 0.45)
	sky_mat.ground_horizon_color = Color(0.72, 0.76, 0.78)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, -46, 0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	world.add_child(sun)

	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(90, 90)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.42, 0.42, 0.40)
	ground.material_override = gm
	world.add_child(ground)

	var cs := CitySystem.new()
	world.add_child(cs)
	cs._ensure_materials()
	var mats: Dictionary = cs.materials

	var batch := CityBatch.new()
	var sign_parent := Node3D.new()
	world.add_child(sign_parent)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261220
	var xf := CityLayout.make_frame(Vector2(0, 0), true)
	var spec := {
		"side": 1.0, "u0": -6.0, "u1": 6.0, "depth": 7.0, "base_y": 0.0,
		"floors": 2, "wall_color": Color(0.90, 0.89, 0.86), "wall_style": "plaster",
	}
	var stats := {}
	CityBuildingFactory.build_shop(batch, mats, null, xf, spec, rng, sign_parent, stats)
	batch.commit(world, "ProbeShop")
	print("[edgeprobe] stats=", stats)

	var cam := Camera3D.new()
	cam.near = 0.05
	cam.far = 400.0
	cam.current = true
	world.add_child(cam)
	await _wait(8)

	# 沿街低机位，向上看檐口（对应玩家截图角度）
	await _shot(cam, "01_street_low_up", Vector3(-5.0, 1.65, -3.2), Vector3(-1.0, 4.4, 5.3))
	for s in sign_parent.get_children():
		print("[edgeprobe] sign ", s.name, " pos=", s.global_position)
	sign_parent.visible = false
	await _wait(4)
	await _shot(cam, "01b_street_low_up_no_signs", Vector3(-5.0, 1.65, -3.2), Vector3(-1.0, 4.4, 5.3))
	sign_parent.visible = true
	await _wait(4)
	# 斜侧看女儿墙与屋顶
	await _shot(cam, "02_oblique_corner", Vector3(13.5, 2.2, -3.6), Vector3(3.0, 4.0, 5.3))
	# 正侧近景拍檐口带
	await _shot(cam, "03_eave_close", Vector3(2.0, 2.4, -1.2), Vector3(2.0, 4.05, 6.4), 40.0)
	var ef := root.get_node_or_null("EdgeFinish")
	print("[edgeprobe] EdgeFinish node=", ef)
	if ef != null:
		ef.set_process(false)
		ef.visible = false
		await _wait(4)
		await _shot(cam, "04_eave_close_no_edgepass", Vector3(2.0, 2.4, -1.2), Vector3(2.0, 4.05, 6.4), 40.0)
		ef.set_process(true)
		ef.visible = true
		await _wait(4)
		await _shot(cam, "05_eave_close_edgepass", Vector3(2.0, 2.4, -1.2), Vector3(2.0, 4.05, 6.4), 40.0)
	print("[edgeprobe] DONE")
	quit(0)
