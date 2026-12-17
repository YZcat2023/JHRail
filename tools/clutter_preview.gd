extends SceneTree
## 城乡杂物参数化预览：
## godot_console --path . --rendering-driver d3d12 --resolution 1280x900 --script res://tools/clutter_preview.gd -- --out=res://captures/clutter

var out_dir := "res://captures/clutter"
var cam: Camera3D

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--out="):
			out_dir = String(a).substr(6)
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _snap(name: String, pos: Vector3, look: Vector3, fov: float = 42.0, wait: int = 10) -> void:
	cam.position = pos
	cam.fov = fov
	cam.look_at(look, Vector3.UP)
	await _frames(wait)
	await RenderingServer.frame_post_draw
	var img := root.get_viewport().get_texture().get_image()
	var path := out_dir.path_join(name + ".png")
	img.save_png(path)
	print("[clutter] ", name, " -> ", path)

func _setup_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("4a7fb5")
	sky_mat.sky_horizon_color = Color("cfd8dd")
	sky_mat.ground_bottom_color = Color("5a5d55")
	sky_mat.ground_horizon_color = Color("b9c0bd")
	sky_mat.sun_angle_max = 12.0
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40.0, 35.0, 0.0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 80.0
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(200.0, 200.0)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color("8a877c")
	gm.roughness = 0.95
	ground.material_override = gm
	root.add_child(ground)
	cam = Camera3D.new()
	cam.fov = 42.0
	cam.near = 0.05
	cam.far = 400.0
	root.add_child(cam)
	cam.current = true

func _tri_count(mesh: Mesh) -> int:
	var total := 0
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var idx = arr[Mesh.ARRAY_INDEX]
		if idx != null and idx.size() > 0:
			total += idx.size() / 3
		else:
			total += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return total

func _run() -> void:
	# 打印每类杂物的 LOD0 / LOD1 面数（低面数只用于 LOD1）
	var probe_mats := CityClutterFactory.create_materials()
	for kind in CityClutterFactory.KINDS:
		var counts: Array = []
		for lod in [0, 1]:
			var pb := CityBatch.new()
			var prng := RandomNumberGenerator.new(); prng.seed = 4242
			var pstats: Dictionary = {}
			CityClutterFactory.build(pb, probe_mats, Vector3.ZERO, 0.0, kind, prng, pstats, lod)
			var ph := Node3D.new(); root.add_child(ph)
			pb.commit(ph, "TriProbe")
			var tr := 0
			for ch in ph.get_children():
				if ch is MeshInstance3D:
					tr += _tri_count((ch as MeshInstance3D).mesh)
			counts.append(tr)
			ph.queue_free()
		print("[clutter] tris %-12s LOD0=%d LOD1=%d" % [kind, int(counts[0]), int(counts[1])])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	_setup_scene()
	var batch := CityBatch.new()
	var mats := CityClutterFactory.create_materials()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261217
	var stats: Dictionary = {}
	# 第一排（z=0）：凳、伞+凳、二八大杠、马扎、蜂窝煤炉；多放几组看配色与做旧差异
	var row1 := [
		["stool", Vector3(0.0, 0.0, 0.0), 0.35],
		["stool", Vector3(0.62, 0.0, 0.15), 1.1],
		["umbrella", Vector3(2.55, 0.0, 0.0), 0.2],
		["bicycle", Vector3(5.45, 0.0, 0.0), 0.12],
		["bicycle", Vector3(5.55, 0.0, 1.25), -0.25],
		["maza", Vector3(7.85, 0.0, 0.15), 0.5],
		["coal_stove", Vector3(9.25, 0.0, 0.0), 0.2],
	]
	var row2 := [
		["bollard", Vector3(0.0, 0.0, -2.4), 0.0],
		["vat", Vector3(1.25, 0.0, -2.5), 0.4],
		["straw_stack", Vector3(2.95, 0.0, -2.8), 0.0],
		["trash_bin", Vector3(4.75, 0.0, -2.4), 0.3],
		["umbrella", Vector3(7.0, 0.0, -2.6), 2.3],
		["stool", Vector3(8.7, 0.0, -2.1), 0.8],
		["maza", Vector3(9.35, 0.0, -2.5), 2.1],
	]
	for it in row1 + row2:
		CityClutterFactory.build(batch, mats, it[1] as Vector3, float(it[2]), String(it[0]), rng, stats)
	var holder := Node3D.new()
	root.add_child(holder)
	var n := batch.commit(holder, "ClutterPreview")
	print("[clutter] streams=", n, " stats=", stats)
	await _frames(12)
	await _snap("01_overview", Vector3(4.6, 3.4, 6.6), Vector3(4.6, 0.9, -0.6), 52.0, 16)
	await _snap("02_stool_closeup", Vector3(0.6, 0.72, 1.35), Vector3(0.3, 0.27, 0.05), 38.0)
	await _snap("03_umbrella_closeup", Vector3(2.9, 1.75, 3.0), Vector3(2.55, 1.35, 0.0), 44.0)
	await _snap("04_bicycle_closeup", Vector3(5.3, 0.95, 2.55), Vector3(5.45, 0.62, 0.0), 40.0)
	await _snap("05_maza_coal_closeup", Vector3(8.55, 1.0, 2.7), Vector3(8.55, 0.42, -0.1), 48.0)
	await _snap("06_rural_closeup", Vector3(2.7, 1.35, 1.6), Vector3(2.7, 0.55, -2.6), 46.0)
	await _snap("07_bin_closeup", Vector3(5.0, 0.85, -0.5), Vector3(4.75, 0.42, -2.4), 38.0)
	await _snap("07b_bollard_closeup", Vector3(0.0, 0.8, -0.3), Vector3(0.0, 0.32, -2.4), 34.0)
	await _snap("07c_coal_closeup", Vector3(10.15, 0.42, 1.30), Vector3(9.55, 0.22, 0.05), 38.0)
	await _snap("08_bicycle_side", Vector3(5.45, 0.78, 3.15), Vector3(5.45, 0.58, 0.15), 27.0)
	await _snap("09_bicycle_front", Vector3(7.25, 0.82, 0.95), Vector3(5.50, 0.58, 0.15), 30.0)
	await _snap("10_vat_closeup", Vector3(1.25, 0.92, 0.45), Vector3(1.25, 0.56, -2.5), 34.0)
	await _snap("11_maza_closeup", Vector3(7.65, 0.78, 1.25), Vector3(7.85, 0.34, 0.15), 44.0)
	await _snap("12_coal_top", Vector3(9.95, 0.84, 1.10), Vector3(9.34, 0.24, 0.03), 38.0)
	quit(0)
