extends SceneTree
const OUT := "res://captures/_sc3_fix2"

var c3: SunshineClouds3
var ls: CloudDirectionalLightSettings
var lmult0 := 1.0
var tint0 := Color(1, 1, 1)

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	await _frames(24)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT.path_join(name + ".png"))
	print("[fix2] shot ", name, " cov=", c3.coverage, " dens=", c3.density, " ss=", ls.shadow_samples,
		" msd=", c3.multiple_scattering_depth_power, " lmd=", c3.light_march_distance,
		" ambE=", c3.ambient_energy, " occ=", c3.ambient_occlusion, " amb=", c3.ambient_color, " tint=", c3.cloud_tint,
		" lmult=", ls.energy_multiplier)

func _reset() -> void:
	c3.atmosphere_enabled = true
	c3.coverage = 0.96
	c3.density = 0.74
	c3.multiple_scattering_depth_power = 0.07
	c3.light_march_distance = 2000.0
	c3.ambient_energy = 1.0
	c3.ambient_occlusion = 0.99
	c3.ambient_color = Color(1.0, 0.3889187, 0.2613985)
	c3.ground_color = Color(1.0, 0.3889187, 0.2613985)
	c3.cloud_tint = tint0
	c3.cloud_shadows = true
	c3.directional_energy_multiplier = 5.74
	ls.shadow_samples = 4
	ls.energy_multiplier = lmult0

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
	tint0 = c3.cloud_tint
	print("[fix2] captured lmult0=", lmult0, " tint0=", tint0)

	_reset()
	await _shot("00_baseline")

	_reset(); ls.shadow_samples = 0
	await _shot("01_ss0")

	_reset(); ls.shadow_samples = 0
	c3.ambient_color = Color(0.62, 0.68, 0.78); c3.ground_color = Color(0.5, 0.55, 0.62)
	c3.ambient_energy = 1.5; c3.ambient_occlusion = 0.6
	await _shot("02_ss0_amb_cool")

	_reset(); ls.shadow_samples = 1
	c3.ambient_color = Color(0.62, 0.68, 0.78); c3.ground_color = Color(0.5, 0.55, 0.62)
	c3.ambient_energy = 1.5; c3.ambient_occlusion = 0.6
	await _shot("03_ss1_amb_cool")

	_reset(); ls.shadow_samples = 2
	c3.ambient_color = Color(0.62, 0.68, 0.78); c3.ground_color = Color(0.5, 0.55, 0.62)
	c3.ambient_energy = 1.5; c3.ambient_occlusion = 0.6
	await _shot("04_ss2_amb_cool")

	_reset(); ls.shadow_samples = 0; c3.density = 0.5
	c3.ambient_color = Color(0.62, 0.68, 0.78); c3.ground_color = Color(0.5, 0.55, 0.62)
	c3.ambient_energy = 1.5; c3.ambient_occlusion = 0.6
	await _shot("05_ss0_dens050")

	_reset(); ls.shadow_samples = 0; c3.coverage = 0.85; c3.density = 0.6
	c3.ambient_color = Color(0.62, 0.68, 0.78); c3.ground_color = Color(0.5, 0.55, 0.62)
	c3.ambient_energy = 1.5; c3.ambient_occlusion = 0.6
	await _shot("06_ss0_cov085")

	_reset(); c3.light_march_distance = 300.0
	await _shot("07_lmd300_ss4")

	_reset(); c3.light_march_distance = 300.0; c3.multiple_scattering_depth_power = 0.3
	await _shot("08_lmd300_msd030")

	_reset(); c3.density = 0.25
	await _shot("09_dens025_ss4")

	_reset(); ls.shadow_samples = 0; c3.density = 0.25
	await _shot("10_ss0_dens025")

	print("[fix2] done")
	quit()
