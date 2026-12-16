extends SceneTree
const OUT := "res://captures/_sky_diag"
func _initialize() -> void:
	_run.call_deferred()
func _frames(n: int) -> void:
	for i in n:
		await process_frame
func _save(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT.path_join(n + ".png"))
	print("[sky_diag] shot ", n)
func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(12)
	main.hud.set_root_visible(false)
	var wm: WeatherModel = main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.force(WeatherModel.Type.PARTLY_CLOUDY, true)
	wm.clear_manual()
	wm.set_time(15.0)
	await _frames(20)
	var ws = main.weather
	var field: TerrainField = main.field
	var tr: Transform3D = main.track.sample_transform(430.0)
	var pos: Vector3 = tr.origin + tr.basis.x * 26.0
	pos.y = field.height_at(pos.x, pos.z) + 1.15
	var tr2: Transform3D = main.track.sample_transform(452.0)
	var tgt: Vector3 = tr2.origin + tr2.basis.x * 9.0
	tgt.y = field.height_at(tgt.x, tgt.z) + 0.45
	main.set_process(false)
	var cam: Camera3D = main.cam_rig.cam
	cam.global_transform = Transform3D(Basis.looking_at((tgt - pos).normalized(), Vector3.UP), pos)
	await _frames(10)
	await _save("1_base")
	print("[sky_diag] cloud_mesh=", ws.cloud_mesh != null, " visible=", ws.cloud_mesh.visible if ws.cloud_mesh else false, " pos=", ws.cloud_mesh.global_position if ws.cloud_mesh else Vector3.ZERO, " mat_alpha=", ws.cloud_mat.get_shader_parameter("coverage"), " cloud_cover=", wm.current.get("cloud"))
	ws.cloud_mesh.visible = false
	await _frames(6)
	await _save("2_no_cloud_mesh")
	ws.cloud_mesh.visible = true
	ws.env.volumetric_fog_enabled = false
	await _frames(6)
	await _save("3_no_volfog")
	ws.env.volumetric_fog_enabled = true
	ws.env.ssr_enabled = false
	ws.env.glow_enabled = false
	await _frames(6)
	await _save("4_no_ssr_glow")
	quit()
