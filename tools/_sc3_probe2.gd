extends SceneTree
const OUT := "res://captures/_sc3_probe2"
func _initialize() -> void:
	_run.call_deferred()
func _frames(n: int) -> void:
	for i in n:
		await process_frame
func _shot(name: String) -> void:
	await _frames(10)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT.path_join(name + ".png"))
func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(16)
	main.hud.set_root_visible(false)
	var wm: WeatherModel = main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.set_time(14.0)
	wm.snap_to(WeatherModel.Type.OVERCAST)
	main.weather._apply()
	await _frames(8)
	main.set_process(false)
	var ws = main.weather
	var c3 = ws.clouds3
	var ls = ws._clouds3_light
	c3.coverage = 0.96
	await _shot("01_base")
	ls.shadow_samples = 0
	await _shot("02_no_shadow_samples")
	ls.energy_multiplier = 12.0
	await _shot("03_light_x12")
	c3.ambient_occlusion = 0.0
	await _shot("04_no_amb_occ")
	c3.ambient_color = Color(0.7, 0.75, 0.85)
	c3.ambient_energy = 3.0
	await _shot("05_amb_cool_x3")
	c3.ambient_occlusion = 0.99
	await _shot("06_amb_cool_x3_occ")
	c3.atmosphere_glow_shadows = false
	await _shot("07_no_atmo_shadow")
	c3.cloud_shadows = false
	await _shot("08_no_cloud_shadow")
	c3.density = 0.3
	await _shot("09_density_03")
	print("[p2] done")
	quit()
