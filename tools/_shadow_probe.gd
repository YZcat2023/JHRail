extends SceneTree
const OUT_DIR := "D:/TempFiles/20261228-0500-proc-clouds/shadow2"
var main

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
	main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(24)
	if main.hud != null:
		main.hud.set_root_visible(false)
	var wm: WeatherModel = main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.force(WeatherModel.Type.PARTLY_CLOUDY, true)
	wm.clear_manual()
	wm.set_time(9.2)
	await _frames(60)
	var tr: Transform3D = main.track.sample_transform(600.0)
	var side: Vector3 = -tr.basis.x
	var pos: Vector3 = tr.origin + side * 16.0 + Vector3(0.0, 5.5, 0.0)
	var cam: Camera3D = main.cam_rig.cam
	cam.global_transform = Transform3D(Basis.looking_at((tr.origin + Vector3(0.0, 2.0, 0.0) - pos).normalized(), Vector3.UP), pos)
	main.cam_rig.set_process(false)
	await _frames(10)
	var sun: DirectionalLight3D = main.weather.sun
	print("[probe] base bias=", sun.shadow_bias, " normal=", sun.shadow_normal_bias)
	await _save("1_bias_0035_065")
	sun.shadow_bias = 0.06
	sun.shadow_normal_bias = 1.1
	await _frames(8)
	await _save("2_bias_006_11")
	sun.shadow_bias = 0.09
	sun.shadow_normal_bias = 1.5
	RenderingServer.directional_soft_shadow_filter_set_quality(2)
	await _frames(8)
	await _save("3_bias_009_15_soft2")
	quit()
