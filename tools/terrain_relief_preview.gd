extends SceneTree
## 地形起伏 / 中档法线验收：同一机位对比 detail_normal 开与关，并拍地表慢丘轮廓。
## 用法：godot --path . --rendering-driver d3d12 --script res://tools/terrain_relief_preview.gd

const OUT_DIR := "res://captures/terrain_relief_verify"

var _main
var _free_cam := false
var _free_pos := Vector3.ZERO
var _free_tgt := Vector3.ZERO

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT_DIR.path_join(shot_name + ".png"))
	print("[terrain_preview] shot %s.png (%dx%d)" % [shot_name, img.get_width(), img.get_height()])

func _on_pre_draw() -> void:
	if not _free_cam:
		return
	var cam: Camera3D = _main.cam_rig.cam
	cam.global_transform = Transform3D(Basis.looking_at((_free_tgt - _free_pos).normalized(), Vector3.UP), _free_pos)

func _aim(pos: Vector3, tgt: Vector3) -> void:
	_free_pos = pos
	_free_tgt = tgt
	var cam: Camera3D = _main.cam_rig.cam
	cam.global_transform = Transform3D(Basis.looking_at((tgt - pos).normalized(), Vector3.UP), pos)
	print("[terrain_preview] cam pos=%s y=%.2f tgt_dist=%.1f" % [str(pos), pos.y, pos.distance_to(tgt)])

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	DisplayServer.window_set_size(Vector2i(1280, 720))
	_main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_main)
	await _frames(20)
	_main.hud.set_root_visible(false)
	var wm: WeatherModel = _main.weather_model
	wm.auto_weather = false
	wm.time_scale = 0.0
	wm.force(WeatherModel.Type.CLEAR, true)
	wm.clear_manual()
	wm.set_time(16.35)
	_main._apply_wetness(wm.wetness, wm.snow_cover, wm.frost)
	_main.cam_rig.set_process(false)
	_main.cam_rig.set_physics_process(false)
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)
	_free_cam = true
	var field: TerrainField = _main.field
	var tr: Transform3D = _main.track.sample_transform(430.0)
	# 1) 草甸近地机位：顺光低角度，地面法线差异最容易看出来。
	var pos: Vector3 = tr.origin + tr.basis.x * 40.0
	pos.y = field.height_at(pos.x, pos.z) + 1.35
	var tgt: Vector3 = pos - tr.basis.x * 3.2 + tr.basis.z * 1.2
	tgt.y = field.height_at(tgt.x, tgt.z) + 0.10
	_aim(pos, tgt)
	await _frames(30)
	await _shot("30_ground_mid_normal_on")
	var mat: StandardMaterial3D = _main.terrain.material
	mat.detail_enabled = false
	await _frames(8)
	await _shot("31_ground_mid_normal_off")
	mat.detail_enabled = true
	# 2) 稍高机位看慢丘轮廓（几何起伏，非贴图）。
	var pos2: Vector3 = tr.origin + tr.basis.x * 55.0
	pos2.y = field.height_at(pos2.x, pos2.z) + 14.0
	var tgt2: Vector3 = tr.origin + tr.basis.z * 90.0 - tr.basis.x * 150.0
	tgt2.y = field.height_at(tgt2.x, tgt2.z) + 1.0
	_aim(pos2, tgt2)
	await _frames(30)
	await _shot("32_relief_overview")
	print("[terrain_preview] height_range=%s pads=%d" % [str(field.height_range()), field.pads_count()])
	quit()
