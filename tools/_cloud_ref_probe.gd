extends SceneTree
const OUT_DIR := "D:/TempFiles/20261228-0500-proc-clouds/shots4"

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _save(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT_DIR.path_join(n + ".png"))
	print("[probe] shot ", n)

func _aim(main, pos: Vector3, dir: Vector3) -> void:
	var cam: Camera3D = main.cam_rig.cam
	cam.global_transform = Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), pos)
	for i in 6:
		await process_frame

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	DisplayServer.window_set_size(Vector2i(640, 360))
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(24)
	if main.hud != null:
		main.hud.set_root_visible(false)
	main.cam_rig.set_process(false)
	main.set_process(false)
	var wm: WeatherModel = main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.force(WeatherModel.Type.PARTLY_CLOUDY, true)
	wm.clear_manual()
	wm.set_time(10.5)
	await _frames(20)
	var field: TerrainField = main.field
	var tr: Transform3D = main.track.sample_transform(430.0)
	var pos: Vector3 = tr.origin + tr.basis.x * 26.0
	pos.y = field.height_at(pos.x, pos.z) + 1.7
	await _aim(main, pos, Vector3(0.30, 0.13, 0.95))
	await _save("a_horizon")
	await _aim(main, pos, Vector3(0.25, 0.55, 0.80))
	await _save("b_mid")
	await _aim(main, pos, Vector3(0.10, 0.92, 0.30))
	await _save("c_zenith")
	wm.set_manual("cloud", 0.75)
	await _aim(main, pos, Vector3(0.25, 0.35, 0.90))
	await _save("d_overcast")
	wm.set_manual("cloud", 0.20)
	wm.set_time(17.6)
	await _aim(main, pos, Vector3(0.45, 0.22, 0.86))
	await _save("e_golden")
	quit()
