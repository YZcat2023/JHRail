extends SceneTree
const OUT := "res://captures/_sc3_probe"
func _initialize() -> void:
	_run.call_deferred()
func _frames(n: int) -> void:
	for i in n:
		await process_frame
func _shot(name: String) -> void:
	await _frames(8)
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
	var c3 = main.weather.clouds3
	var lay = c3.layers[0]
	print("[probe] coverage=", c3.coverage, " density=", c3.density, " layer.cov=", lay.cloud_coverage, " tint=", c3.cloud_tint, " en=", main.weather._clouds3_light.energy_multiplier, " sunE=", main.weather.sun.light_energy, " vf=", main.weather.sun.light_volumetric_fog_energy)
	for cv in [0.4, 0.6, 0.75, 0.9, 1.0]:
		c3.coverage = cv
		await _shot("cov_%03d" % int(cv * 100))
	# 关云影
	c3.cloud_shadows = false
	c3.coverage = 0.96
	await _shot("cov_096_noshadow")
	# 改密度
	c3.cloud_shadows = true
	c3.density = 0.4
	await _shot("cov_096_dens_040")
	# 关 atmosphere
	c3.atmosphere_enabled = false
	await _shot("cov_096_noatmo")
	quit()

