extends SceneTree
## 临时验收脚本：雪地草甸近景，看草叶挂雪 + 自动变色（薄/中/厚 + 晴对照）。
const OUT := "res://captures/grassa_snow"

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(12)
	main.hud.set_root_visible(false)
	var wm: WeatherModel = main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.set_time(10.5)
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
	# 晴对照
	wm.force(WeatherModel.Type.CLEAR, true)
	wm.clear_manual()
	await _frames(2)
	main._apply_wetness(wm.wetness, wm.snow_cover, wm.frost)
	await _frames(20)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT.path_join("closeup_clear.png"))
	# 雪：薄 / 中 / 厚
	for lv in [[0, "thin"], [1, "medium"], [2, "heavy"]]:
		wm.force(WeatherModel.Type.SNOW, true)
		wm.clear_manual()
		wm.set_snow_thickness_level(int(lv[0]))
		await _frames(2)
		# 放置相机时已暂停 main._process，这里手动推一次天气到草/树/地形
		main._apply_wetness(wm.wetness, wm.snow_cover, wm.frost)
		await _frames(20)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(OUT.path_join("closeup_snow_%s.png" % String(lv[1])))
		var gs: Dictionary = main.grass.get_stats()
		print("[snow_closeup] %s snow_cover=%.2f thickness=%.2f -> grass snow_cover=%.2f snow_thickness_m=%.2f" % [
			String(lv[1]), float(wm.snow_cover), float(wm.snow_thickness_m()), float(gs.get("snow_cover", -1.0)), float(gs.get("snow_thickness_m", -1.0))])
	quit()

