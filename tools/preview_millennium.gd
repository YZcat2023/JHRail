extends SceneTree
## 千禧年老建筑逐栋预览：
## godot_console --path . --rendering-driver d3d12 --resolution 1280x900 --script res://tools/preview_millennium.gd

const OUT_DIR := "res://captures/millennium"
const Block = preload("res://plugins/millennium_buildings/block.gd")
const Settings = preload("res://plugins/millennium_buildings/variants.gd")

func _initialize() -> void:
	_run.call_deferred()

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _setup_scene() -> Camera3D:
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
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.glow_enabled = false
	var we := WorldEnvironment.new()
	we.environment = env
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, 38.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	root.add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(600.0, 600.0)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color("7d8072")
	gm.roughness = 0.95
	ground.material_override = gm
	ground.position.y = 0.0
	root.add_child(ground)
	var cam := Camera3D.new()
	cam.fov = 38.0
	cam.near = 0.2
	cam.far = 800.0
	root.add_child(cam)
	cam.current = true
	return cam

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var cam := _setup_scene()
	var meshes: Array = []
	for spec in Settings.TYPES:
		var mats: Dictionary = Block.materials_for(spec)
		var mesh: ArrayMesh = Block.make(spec, 0, mats)
		var mi := MeshInstance3D.new()
		mi.name = "Mill_" + String(spec.id)
		mi.mesh = mesh
		root.add_child(mi)
		mi.visible = false
		var bb := mesh.get_aabb()
		var verts := 0
		for s in mesh.get_surface_count():
			var arr = mesh.surface_get_arrays(s)
			verts += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		print("[millennium] %s surfs=%d verts=%d aabb=%s" % [String(spec.id), mesh.get_surface_count(), verts, str(bb)])
		meshes.append({"spec": spec, "node": mi, "aabb": bb})
	await _frames(8)
	for entry in meshes:
		for m in meshes:
			(m["node"] as MeshInstance3D).visible = false
		var mi2: MeshInstance3D = entry["node"]
		mi2.visible = true
		var bb: AABB = entry["aabb"]
		var center := bb.get_center()
		var dir := Vector3(0.62, 0.20, 1.0).normalized()
		# 按相机视场角求能完整装下 AABB 的最小距离
		var inv := Basis.looking_at(-dir, Vector3.UP).inverse()
		var corners: Array[Vector3] = []
		for sx in [0.0, 1.0]:
			for sy in [0.0, 1.0]:
				for sz in [0.0, 1.0]:
					corners.append(center + Vector3((sx - 0.5), (sy - 0.5), (sz - 0.5)) * bb.size)
		var rv := deg_to_rad(cam.fov) * 0.5
		var rh := atan(tan(rv) * (float(1280) / float(900)))
		var dist := 0.0
		for c in corners:
			var q: Vector3 = inv * (c - center)
			dist = maxf(dist, absf(q.y) / tan(rv) + q.z)
			dist = maxf(dist, absf(q.x) / tan(rh) + q.z)
		dist *= 1.10
		cam.position = center + dir * dist
		cam.look_at(center, Vector3.UP)
		await _frames(6)
		await RenderingServer.frame_post_draw
		var img: Image = root.get_texture().get_image()
		var path := OUT_DIR.path_join(String(entry["spec"].id) + ".png")
		img.save_png(path)
		print("[millennium] saved %s" % path)
	quit()
