extends SceneTree
const OUT := "res://captures/_front_probe"

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(OUT.path_join(name + ".png"))
	print("[front] saved ", name)

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(30)
	if main.home != null and main.home.is_open():
		main.home.close_home()
	if main.splash != null and is_instance_valid(main.splash):
		main.splash.queue_free()
	if main.weather_model != null:
		main.weather_model.auto_weather = false
		main.weather_model.time_scale = 0.0
		print("[front] wet=%.3f snow_cover=%.3f weather=%s" % [main.weather_model.wetness, main.weather_model.snow_cover, main.weather_model.type_name()])
	if main.hud != null:
		main.hud.set_root_visible(false)
	var rig = main.cam_rig
	rig.orbit_target = 0
	rig.orbit_yaw = PI
	rig.orbit_pitch = 0.04
	rig.orbit_dist = 12.0
	rig.cam.h_offset = 0.0
	rig._snap()
	await _frames(20)
	for mode in ["taa", "msaa4", "off", "fxaa"]:
		main.set_quality_aa(mode)
		await _frames(30)
		await _snap("mode_" + mode)
	main.set_quality_aa("taa")
	await _frames(30)
	for k in ["ssr", "ssao", "volfog", "glow"]:
		main.set_post_effect(k, false)
		await _frames(20)
		await _snap("taa_no_" + k)
		main.set_post_effect(k, true)
	# restore TAA off (saved pref originally taa; leave as taa)
	main.set_quality_aa("taa")
	await _frames(5)
	quit()

