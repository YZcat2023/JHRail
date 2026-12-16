extends SceneTree
const OUT := "res://captures/_roof_fix"
func _initialize() -> void:
	_run.call_deferred()
func _frames(n: int) -> void:
	for i in n:
		await process_frame
func _shot(name: String) -> void:
	for i in 10:
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT.path_join(name))
	print("[shot] ", name)
func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(20)
	if main.home != null:
		main.home.close_home()
	await _frames(4)
	if main.hud != null:
		main.hud.set_root_visible(false)
	main.set_process(false)
	var wm = main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.snap_to(wm.TYPE_KEYS.find("snow"))
	wm.set_time(18.0)
	var cam_rig = main.cam_rig
	cam_rig.mode = 3
	cam_rig.orbit_target = 0
	cam_rig.orbit_yaw = 0.02
	cam_rig.orbit_pitch = 0.42
	cam_rig.orbit_dist = 10.5
	var states := [
		["s012_t05", 0.12, 0],
		["s025_t05", 0.25, 0],
		["s050_t05", 0.50, 0],
		["s100_t13", 1.00, 1],
		["s100_t26", 1.00, 2],
	]
	for st in states:
		wm.snow_cover = float(st[1])
		wm.set_snow_thickness_level(int(st[2]))
		for i in 6:
			main.weather.update(0.016)
			main._apply_wetness(wm.wetness, wm.snow_cover, wm.frost)
		cam_rig._apply_orbit_pose()
		main.weather.update_view(cam_rig.cam, cam_rig.mode)
		main.weather.update(0.016)
		await _shot(String(st[0]) + ".png")
	quit()

