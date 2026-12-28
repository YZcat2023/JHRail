extends SceneTree
## 草地物候验收：同机位（离地 1.6 m，平视草层）拍 7/8/9/10 月，
## 检查 8 月是否「绿里见黄」、9 月是否「黄绿夹杂」。纬度由线路坐标决定。
## 用法：godot_console --path . --rendering-driver d3d12 --script res://tools/phenology_shots.gd

const OUT_DIR := "D:/TempFiles/20261229-phenology/shots"
const MONTHS := [7, 8, 9, 10]
var _main

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(shot_name: String) -> void:
	root.size = Vector2i(640, 360)
	DisplayServer.window_set_size(Vector2i(640, 360))
	await _frames(3)
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT_DIR.path_join(shot_name + ".png"))
	print("[phenology_shot] %s.png (%dx%d)" % [shot_name, img.get_width(), img.get_height()])

func _aim_free(pos: Vector3, tgt: Vector3) -> void:
	var rig = _main.cam_rig
	var dir := (tgt - pos).normalized()
	rig.set_mode(CameraRig.Mode.FREE)
	rig.free_glide_active = false
	rig.free_pos = pos
	rig.free_yaw = atan2(-dir.x, -dir.z)
	rig.free_pitch = asin(clampf(dir.y, -1.0, 1.0))
	rig.free_fov = 62.0

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	DisplayServer.window_set_size(Vector2i(640, 360))
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await _frames(30)
	if _main.home != null:
		_main.home.close_home()
	_main.set_hud_visible(false)
	if _main.hud != null:
		_main.hud.set_root_visible(false)
	var wm: WeatherModel = _main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.clear_manual()
	wm.force(WeatherModel.Type.CLEAR, true)
	wm.set_time(10.2)
	wm.set_manual("wind", 0.18)
	var field: TerrainField = _main.field
	var tr: Transform3D = _main.track.sample_transform(430.0)
	var pos: Vector3 = tr.origin + tr.basis.x * 22.0
	pos.y = field.height_at(pos.x, pos.z) + 1.6
	var tgt: Vector3 = tr.origin + tr.basis.x * 6.0
	tgt.y = field.height_at(tgt.x, tgt.z) + 0.25
	for m in MONTHS:
		wm.set_month(int(m))
		_aim_free(pos, tgt)
		await _frames(26)
		var wt: Vector2 = wm.phenology()
		print("[phenology_shot] %d 月：秋权重 %.2f 冬权重 %.2f（%s / 纬度 %.1f）" % [
			int(m), wt.x, wt.y, String(wm.calendar.place), float(wm.calendar.latitude)])
		await _shot("grass_%02d" % int(m))
	# 再拍一组落叶树近景：树与草吃同一套纬度+月份权重。
	var tree_pos := Vector3.ZERO
	var tree_ok := false
	for c in _main.scenery.chunks:
		for lay in c.get("layout", []):
			var lx: Dictionary = lay
			var tid := String(lx.get("type", ""))
			if tid.find("flora_") < 0 and tid.find("cosmo") < 0 and tid.find("ash") < 0:
				continue
			var xf: Transform3D = lx.get("transform", Transform3D.IDENTITY)
			tree_pos = xf.origin
			tree_ok = true
			break
		if tree_ok:
			break
	if tree_ok:
		var tp := tree_pos + Vector3(7.5, 0.0, 5.5)
		tp.y = field.height_at(tp.x, tp.z) + 3.2
		var tt := tree_pos + Vector3(0.0, 3.4, 0.0)
		for m in MONTHS:
			wm.set_month(int(m))
			_aim_free(tp, tt)
			await _frames(26)
			await _shot("tree_%02d" % int(m))
	else:
		print("[phenology_shot] 没找到落叶树实例，树近景跳过")
	quit()
