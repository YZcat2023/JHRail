extends SceneTree
const OUT_DIR := "D:/TempFiles/20261228-0500-proc-clouds/arc"

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _save(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT_DIR.path_join(n + ".png"))
	print("[probe] shot ", n)

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	DisplayServer.window_set_size(Vector2i(640, 360))
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(24)
	if main.hud != null:
		main.hud.set_root_visible(false)
	var wm: WeatherModel = main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.force(WeatherModel.Type.PARTLY_CLOUDY, true)
	wm.clear_manual()
	wm.set_time(11.0)
	wm.set_manual("cloud", 0.45)
	await _frames(60)
	var field: TerrainField = main.field
	var tr: Transform3D = main.track.sample_transform(600.0)
	var pos: Vector3 = tr.origin + Vector3(0.0, 4.2, 0.0)
	var cam: Camera3D = main.cam_rig.cam
	cam.global_transform = Transform3D(Basis.looking_at(Vector3(0.35, 0.30, 0.89).normalized(), Vector3.UP), pos)
	await _frames(14)
	await _save("a_clouds")
	quit()
