extends SceneTree
const OUT := "res://captures/_sc3_fix3"

var c3: SunshineClouds3
var ls: CloudDirectionalLightSettings
var lmult0 := 1.0

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	await _frames(24)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT.path_join(name + ".png"))
	print("[fix3] shot ", name, " tint=", c3.cloud_tint, " amb=", c3.ambient_color, " ambE=", c3.ambient_energy, " occ=", c3.ambient_occlusion, " lmult=", ls.energy_multiplier)

func _reset() -> void:
	c3.coverage = 0.96
	c3.density = 0.74
	c3.ambient_energy = 1.0
	c3.ambient_occlusion = 0.99
	c3.ambient_color = Color(1.0, 0.3889187, 0.2613985)
	c3.ground_color = Color(1.0, 0.3889187, 0.2613985)
	ls.shadow_samples = 0
	ls.energy_multiplier = lmult0
	c3.cloud_tint = Color(0.88, 0.91, 0.94)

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
	await _frames(10)
	main.set_process(false)
	c3 = main.weather.clouds3
	ls = main.weather._clouds3_light
	lmult0 = ls.energy_multiplier

	_reset(); c3.cloud_tint = Color(0.72, 0.75, 0.80)
	await _shot("a_tint72")

	_reset(); c3.cloud_tint = Color(0.60, 0.63, 0.68)
	await _shot("b_tint60")

	_reset(); c3.cloud_tint = Color(0.50, 0.53, 0.58)
	await _shot("c_tint50")

	_reset(); c3.cloud_tint = Color(0.72, 0.75, 0.80)
	c3.ambient_color = Color(0.62, 0.68, 0.80); c3.ground_color = Color(0.5, 0.55, 0.62)
	c3.ambient_energy = 1.0; c3.ambient_occlusion = 0.5
	await _shot("d_tint72_ambcool")

	_reset(); c3.cloud_tint = Color(0.60, 0.63, 0.68)
	c3.ambient_color = Color(0.62, 0.68, 0.80); c3.ground_color = Color(0.5, 0.55, 0.62)
	c3.ambient_energy = 1.0; c3.ambient_occlusion = 0.5
	await _shot("e_tint60_ambcool")

	_reset(); c3.cloud_tint = Color(0.50, 0.53, 0.58)
	c3.ambient_color = Color(0.62, 0.68, 0.80); c3.ground_color = Color(0.5, 0.55, 0.62)
	c3.ambient_energy = 1.0; c3.ambient_occlusion = 0.5
	await _shot("f_tint50_ambcool")

	_reset(); c3.cloud_tint = Color(0.60, 0.63, 0.68)
	c3.ambient_color = Color(0.62, 0.68, 0.80); c3.ground_color = Color(0.5, 0.55, 0.62)
	c3.ambient_energy = 1.0; c3.ambient_occlusion = 0.5
	c3.density = 0.9
	await _shot("g_tint60_ambcool_dens090")

	print("[fix3] done")
	quit()
