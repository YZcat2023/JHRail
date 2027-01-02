extends SceneTree
const OUT_DIR := "D:/TempFiles/20261228-0500-proc-clouds/dawn"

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
	main.cam_rig.set_process(false)
	main.set_process(false)
	var wm: WeatherModel = main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.force(WeatherModel.Type.PARTLY_CLOUDY, true)
	wm.clear_manual()
	wm.set_time(6.6)
	await _frames(30)
	var field: TerrainField = main.field
	var tr: Transform3D = main.track.sample_transform(600.0)
	var fwd: Vector3 = main.track.sample_transform(660.0).origin - tr.origin
	var pos: Vector3 = tr.origin + Vector3(0.0, 4.2, 0.0)
	var cam: Camera3D = main.cam_rig.cam
	cam.global_transform = Transform3D(Basis.looking_at(fwd.normalized(), Vector3.UP), pos)
	await _frames(12)
	await _save("a_dawn_fwd")
	wm.set_time(18.2)
	await _frames(30)
	await _save("b_dusk_fwd")
	quit()
