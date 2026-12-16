extends SceneTree
## 隧道洞门预览/验收截图：石砌与混凝土两种默认样式、洞内衬砌、PBR 材质与洞外轨道衔接。
## 用法：godot --path . --rendering-driver d3d12 --script res://tools/tunnel_preview.gd
const OUT_DIR := "res://captures/tunnel_preview"
var cam: Camera3D

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png(OUT_DIR.path_join(shot_name + ".png"))
	print("[tunnel_preview] saved ", shot_name)

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	DisplayServer.window_set_size(Vector2i(1280, 720))
	var world := Node3D.new()
	root.add_child(world)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.55, 0.68, 0.82)
	sky_mat.sky_horizon_color = Color(0.78, 0.82, 0.84)
	sky_mat.ground_bottom_color = Color(0.35, 0.36, 0.30)
	sky_mat.ground_horizon_color = Color(0.72, 0.76, 0.72)
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color(0.72, 0.77, 0.80)
	env.fog_density = 0.0016
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 148.0, 0.0)
	sun.light_energy = 1.45
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 250.0
	world.add_child(sun)
	cam = Camera3D.new()
	cam.fov = 62.0
	cam.far = 900.0
	world.add_child(cam)
	cam.current = true

	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8801)
	field.apply_terrain_params({"relief_strength": 10.0, "surface_type": "meadow"})
	var terrain := Terrain.new()
	terrain.season = 1
	world.add_child(terrain)
	terrain.build(field)
	var res := TunnelGenerator.build(track, field, {"plaque_text": "京沪隧道"})
	world.add_child(res["root"])
	var track_nodes := TrackBuilder.build(track, {"tunnel_spans": field.tunnel_spans})
	world.add_child(track_nodes["root"])
	await _frames(12)
	var kinds: Array = res["stats"]["spans"]
	for i in min(4, kinds.size()):
		var sp: Dictionary = kinds[i]
		var s0 := float(sp["s0"])
		var s1 := float(sp["s1"])
		var kind := String(sp["kind"])
		var frame := TunnelGenerator._level_frame(track, s0, true)
		for side in [0.0, 1.0]:
			var pos := frame.origin + frame.basis.z * 17.0 + frame.basis.x * (5.5 if side > 0.0 else 0.0) + Vector3.UP * 3.2
			pos.y = maxf(pos.y, field.height_at(pos.x, pos.z) + 1.8)
			var tgt := frame.origin + Vector3.UP * 3.4
			cam.global_transform = Transform3D(Basis.looking_at((tgt - pos).normalized(), Vector3.UP), pos)
			await _frames(4)
			await _shot("t%d_%s_%s" % [i, kind, "side" if side > 0.0 else "front"])
		var eframe := TunnelGenerator._level_frame(track, s1, false)
		var epos := eframe.origin + eframe.basis.z * 17.0 + eframe.basis.x * 3.0 + Vector3.UP * 3.0
		epos.y = maxf(epos.y, field.height_at(epos.x, epos.z) + 1.8)
		var etgt := eframe.origin + Vector3.UP * 3.4
		cam.global_transform = Transform3D(Basis.looking_at((etgt - epos).normalized(), Vector3.UP), epos)
		await _frames(4)
		await _shot("t%d_%s_exit" % [i, kind])
		var mid_fr := track.sample_transform(s0 + minf(10.0, (s1 - s0) * 0.25))
		var fwd := -mid_fr.basis.z
		var ipos := mid_fr.origin + Vector3.UP * 2.0 - fwd * 2.0
		var itgt := mid_fr.origin + Vector3.UP * 2.2 + fwd * 25.0
		cam.global_transform = Transform3D(Basis.looking_at((itgt - ipos).normalized(), Vector3.UP), ipos)
		await _frames(4)
		await _shot("t%d_%s_inside" % [i, kind])
	quit()
