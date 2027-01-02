extends SceneTree
## 临时探针：轨道旁低视高看草边（带落盘日志，防崩丢失输出）。
const OUT := "res://captures/tmp_shoulder"
const LOG := "user://shoulder_probe.txt"

var _main

func _log(s: String) -> void:
	var f := FileAccess.open(LOG, FileAccess.WRITE) if false else FileAccess.open(LOG, FileAccess.READ_WRITE)
	print(s)

func _mark(s: String) -> void:
	var f := FileAccess.open(LOG, FileAccess.READ_WRITE)
	if f != null:
		f.seek_end()
		f.store_line(s)
		f.close()
	print(s)

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT.path_join(n + ".png"))
	_mark("[probe] %s %dx%d" % [n, img.get_width(), img.get_height()])

func _look(pos: Vector3, tgt: Vector3) -> void:
	_main.set_process(false)
	var cam: Camera3D = _main.cam_rig.cam
	cam.global_transform = Transform3D(Basis.looking_at((tgt - pos).normalized(), Vector3.UP), pos)
	await _frames(12)

func _run() -> void:
	var f := FileAccess.open(LOG, FileAccess.WRITE)
	if f != null:
		f.store_line("start")
		f.close()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	_mark("instanced")
	await _frames(10)
	_main.hud.set_root_visible(false)
	_main.home.close_home()
	_mark("ui hidden")
	var wm = _main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.force(WeatherModel.Type.CLEAR, true)
	wm.clear_manual()
	wm.set_time(15.0)
	await _frames(20)
	_mark("weather set")
	var field: TerrainField = _main.field
	await _frames(4)
	_mark("field ok")
	var gs: Dictionary = _main.grass.get_stats()
	_mark("[probe] grass preset=%s quality=%s radius=%.0f density=%.0f scale=%.2f" % [gs["preset"], gs["quality"], gs["radius"], gs["density"], gs["density_scale"]])
	for ly in gs["layers"]:
		_mark("[probe] layer %s preset=%s density=%.0f scale=%.2f h=%.2f" % [ly["role"], ly["preset"], ly["density"], ly["density_scale"], ly["blade_height"]])
	var tr: Transform3D = _main.track.sample_transform(430.0)
	for d in [4.0, 6.0, 8.0, 10.0, 12.0, 15.0, 20.0]:
		var p: Vector3 = tr.origin + tr.basis.x * d
		_mark("[probe] d=%.1f trackdist=%.2f mask=%.2f h=%.2f" % [d, field.distance_to_track(p.x, p.z), smoothstep(5.6, 15.0, field.distance_to_track(p.x, p.z)), field.height_at(p.x, p.z)])
	var pos: Vector3 = tr.origin + tr.basis.x * 7.0
	pos.y = field.height_at(pos.x, pos.z) + 1.55
	var tr2: Transform3D = _main.track.sample_transform(470.0)
	var tgt: Vector3 = tr2.origin + tr2.basis.x * 4.0
	tgt.y = field.height_at(tgt.x, tgt.z) + 1.2
	await _look(pos, tgt)
	_mark("look a")
	await _shot("shoulder_a")
	var pos2: Vector3 = tr.origin + tr.basis.x * 12.0
	pos2.y = field.height_at(pos2.x, pos2.z) + 1.55
	var tgt2: Vector3 = tr.origin + tr.basis.x * 0.0
	tgt2.y = field.height_at(tgt2.x, tgt2.z) + 0.2
	await _look(pos2, tgt2)
	await _shot("shoulder_b")
	var pos3: Vector3 = tr.origin + tr.basis.x * 11.0
	pos3.y = field.height_at(pos3.x, pos3.z) + 3.2
	var tgt3: Vector3 = tr.origin + tr.basis.x * 6.2
	tgt3.y = field.height_at(tgt3.x, tgt3.z) + 0.1
	await _look(pos3, tgt3)
	await _shot("shoulder_c")
	_main.set_process(true)
	_mark("done")
	quit()
