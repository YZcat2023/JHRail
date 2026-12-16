extends SceneTree
const OUT := "res://captures/_boundary_fix"
var _main
func _initialize() -> void:
	_run.call_deferred()
func _wait(n: int) -> void:
	for i in n:
		await process_frame
func _shot(name: String) -> void:
	for i in 8:
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT.path_join(name))
	print("[shot] ", name)
func _set_weather(snow: float, thickness: int) -> void:
	var wm = _main.weather_model
	wm.snow_cover = snow
	wm.set_snow_thickness_level(thickness)
	for k in 4:
		_main.weather.update(0.016)
		_main._apply_wetness(wm.wetness, wm.snow_cover, wm.frost)
func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await _wait(18)
	if _main.home != null:
		_main.home.close_home()
	await _wait(4)
	if _main.hud != null:
		_main.hud.set_root_visible(false)
	_main.set_process(false)
	var wm = _main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.snap_to(wm.TYPE_KEYS.find("snow"))
	wm.set_time(10.5)
	var rig = _main.cam_rig
	rig.set_mode(3)
	# 1) 追尾视角：整列从后上方看
	rig.set_mode(0)
	rig._snap()
	for st in [[0.25, 0], [1.0, 1]]:
		_set_weather(float(st[0]), int(st[1]))
		rig._apply_look(rig._pos, rig._look)
		_main.weather.update_view(rig.cam, rig.mode)
		await _shot("chase_s%03d.png" % int(float(st[0]) * 100.0))
	# 2) 环绕 1 号客车，从后上方沿车列向前看
	rig.set_mode(3)
	rig.focus_vehicle(1, false)
	rig.orbit_yaw = 0.0
	rig.orbit_pitch = 0.55
	rig.orbit_dist = 18.0
	for st in [[0.12, 0], [0.25, 0], [0.60, 1], [1.0, 1]]:
		_set_weather(float(st[0]), int(st[1]))
		rig._apply_orbit_pose()
		_main.weather.update_view(rig.cam, rig.mode)
		await _shot("coach1_s%03d.png" % int(float(st[0]) * 100.0))
	# 3) 环绕 0 号机车，俯视车顶
	rig.focus_vehicle(0, false)
	rig.orbit_yaw = 0.0
	rig.orbit_pitch = 0.50
	rig.orbit_dist = 11.0
	for st in [[0.12, 0], [0.25, 0], [0.45, 0], [0.60, 1], [0.80, 1], [1.0, 1]]:
		_set_weather(float(st[0]), int(st[1]))
		rig._apply_orbit_pose()
		_main.weather.update_view(rig.cam, rig.mode)
		await _shot("loco_s%03d.png" % int(float(st[0]) * 100.0))
	quit()

