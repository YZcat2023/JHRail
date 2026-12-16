extends SceneTree
const OUT := "res://captures/_sc3_fix"

var c3: SunshineClouds3
var ls: CloudDirectionalLightSettings

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(name: String) -> void:
	await _frames(24)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT.path_join(name + ".png"))
	print("[fix] shot ", name, " cov=", c3.coverage, " dens=", c3.density, " msd=", c3.multiple_scattering_depth_power,
		" ambE=", c3.ambient_energy, " occ=", c3.ambient_occlusion, " amb=", c3.ambient_color, " ss=", ls.shadow_samples,
		" lmult=", ls.energy_multiplier, " sunE=", ls.get_meta("sE", 0.0))

func _reset() -> void:
	c3.atmosphere_enabled = true
	c3.density = 0.74
	c3.coverage = 0.96
	c3.multiple_scattering_depth_power = 0.07
	c3.ambient_energy = 1.0
	c3.ambient_occlusion = 0.99
	c3.ambient_color = Color(1.0, 0.3889187, 0.2613985)
	c3.ground_color = Color(1.0, 0.3889187, 0.2613985)
	c3.cloud_tint = Color(1, 1, 1)
	ls.shadow_samples = 4
	ls.energy_multiplier = 1.0
	c3.cloud_shadows = true
	c3.directional_energy_multiplier = 5.74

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
	ls.set_meta("sE", main.weather.sun.light_energy)
	print("[fix] after apply: cov=", c3.coverage, " dens=", c3.density, " sunE=", main.weather.sun.light_energy,
		" sunCol=", main.weather.sun.light_color, " lmult=", ls.energy_multiplier, " tint=", c3.cloud_tint,
		" fog=", main.weather.env.volumetric_fog_density)

	_reset()
	await _shot("00_baseline")

	_reset(); c3.coverage = 0.55; c3.density = 0.6
	await _shot("01_cov055_dens060")

	_reset(); c3.coverage = 0.70; c3.density = 0.6
	await _shot("02_cov070_dens060")

	_reset(); c3.coverage = 0.85; c3.density = 0.6
	await _shot("03_cov085_dens060")

	_reset(); c3.density = 0.30
	await _shot("04_cov096_dens030")

	_reset(); c3.multiple_scattering_depth_power = 0.35
	await _shot("05_msd035")

	_reset(); c3.multiple_scattering_depth_power = 0.5
	await _shot("06_msd050")

	_reset()
	c3.ambient_energy = 3.0
	c3.ambient_occlusion = 0.3
	c3.ambient_color = Color(0.72, 0.78, 0.88)
	c3.ground_color = Color(0.72, 0.78, 0.88)
	await _shot("07_ambient_tweak")

	_reset()
	c3.multiple_scattering_depth_power = 0.4
	c3.ambient_energy = 3.0
	c3.ambient_occlusion = 0.3
	c3.ambient_color = Color(0.72, 0.78, 0.88)
	c3.ground_color = Color(0.72, 0.78, 0.88)
	await _shot("08_msd040_ambient")

	_reset(); ls.shadow_samples = 0
	await _shot("09_shadow_samples0")

	_reset(); c3.coverage = 0.55; c3.density = 0.6; c3.multiple_scattering_depth_power = 0.4
	c3.ambient_energy = 2.0; c3.ambient_occlusion = 0.4
	c3.ambient_color = Color(0.75, 0.8, 0.9); c3.ground_color = Color(0.75, 0.8, 0.9)
	await _shot("10_cov055_msd040_amb")

	_reset(); c3.atmosphere_enabled = false
	await _shot("11_noatmo_ref")

	print("[fix] done")
	quit()
