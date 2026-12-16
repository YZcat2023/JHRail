extends SceneTree
const OUT := "res://captures/_roof_isolation"
func _initialize() -> void:
	_run.call_deferred()
func _frames(n: int) -> void:
	for i in n:
		await process_frame
func _shot(name: String) -> void:
	for i in 8:
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT.path_join(name))
	print("[shot] ", name)
func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(18)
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
	wm.set_time(10.5)
	var rig = main.cam_rig
	rig.set_mode(3)
	rig.focus_vehicle(0, false)
	rig.orbit_yaw = 0.0
	rig.orbit_pitch = 0.50
	rig.orbit_dist = 11.0
	var cap = main.train_node.get_node_or_null("RoofSnow") as MeshInstance3D
	print("CAP ", cap, " aabb=", cap.custom_aabb if cap else AABB(), " mesh=", cap.mesh.get_aabb() if cap else AABB(), " verts=", cap.mesh.surface_get_array_len(0) if cap else 0, " idx=", cap.mesh.surface_get_array_index_len(0) if cap else 0, " mat=", cap.material_override.shader.resource_path if cap and cap.material_override else "none")
	for state in [["with_s025", true, 0.25, 0], ["without_s025", false, 0.25, 0], ["without_s100", false, 1.0, 1], ["with_s100", true, 1.0, 1]]:
		if cap != null:
			cap.visible = bool(state[1])
		wm.snow_cover = float(state[2])
		wm.set_snow_thickness_level(int(state[3]))
		for k in 4:
			main.weather.update(0.016)
			main._apply_wetness(wm.wetness, wm.snow_cover, wm.frost)
		rig._apply_orbit_pose()
		main.weather.update_view(rig.cam, rig.mode)
		await _shot(String(state[0]) + ".png")
	quit()
