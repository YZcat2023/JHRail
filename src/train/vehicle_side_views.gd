extends Node
## 透明正侧视图；同型车辆复用纹理，每帧最多烘一台车。
signal rendered(key: String)
const CACHE := "user://vehicle_side_views"
static var textures := {}
var _pending := {}
var _busy := false

static func key_for(v: VehicleSpec) -> String:
	var source := v.side_view_path if FileAccess.file_exists(v.side_view_path) else v.model_path
	var stamp := FileAccess.get_modified_time(source) if source != "" and FileAccess.file_exists(source) else 0
	var version := FileAccess.get_modified_time(v.manifest_path) if FileAccess.file_exists(v.manifest_path) else 0
	return ("side4|%s|%s|%s|%s|%s|%s" % [v.id, v.manifest_path, source, stamp, version, v.length_m]).md5_text()

static func _read(path: String) -> Image:
	if path.is_empty():
		return null
	if path.begins_with("res://") and ResourceLoader.exists(path, "Texture2D"):
		var tex := load(path) as Texture2D
		if tex != null:
			return tex.get_image()
	if FileAccess.file_exists(path):
		var img := Image.new()
		if img.load(path) == OK:
			return img
	return null

static func _crop(img: Image) -> Image:
	if img == null or img.is_empty():
		return null
	if img.is_compressed() and img.decompress() != OK:
		return null
	var rect := img.get_used_rect()
	if not rect.has_area():
		return null
	var result := img.get_region(rect)
	if result.get_width() > 640 or result.get_height() > 360:
		var scale := minf(640.0 / rect.size.x, 360.0 / rect.size.y)
		result.resize(maxi(1, roundi(rect.size.x * scale)), maxi(1, roundi(rect.size.y * scale)), Image.INTERPOLATE_LANCZOS)
	return result

func prepare(vehicles: Array, allow_render := true) -> void:
	for v: VehicleSpec in vehicles:
		var key := key_for(v)
		if textures.has(key) or _pending.has(key):
			continue
		var img := _crop(_read(v.side_view_path))
		if img == null:
			img = _crop(_read(CACHE.path_join(key + ".png")))
		if img != null:
			textures[key] = ImageTexture.create_from_image(img)
			rendered.emit(key)
		elif allow_render and DisplayServer.get_name() != "headless":
			_pending[key] = v
	if not _busy and not _pending.is_empty():
		_busy = true
		_drain.call_deferred()

func _drain() -> void:
	while not _pending.is_empty() and is_inside_tree():
		var key: String = _pending.keys()[0]
		var spec: VehicleSpec = _pending[key]
		var img := await _render(spec)
		_pending.erase(key)
		if img == null:
			push_warning("无法生成车辆侧视图：" + spec.id)
			continue
		textures[key] = ImageTexture.create_from_image(img)
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE))
		if img.save_png(CACHE.path_join(key + ".png")) != OK:
			push_warning("侧视图缓存写入失败：" + spec.id)
		rendered.emit(key)
	_busy = false

static func _body(v: VehicleSpec) -> Node3D:
	var path := v.model_path
	if path.is_empty():
		var factory := TrailerVisual.new()
		var car := factory._build_powered_visual(v) if v.kind == "powered" else factory._build_car(v)
		factory.free()
		return car
	if path.begins_with("res://") and ResourceLoader.exists(path, "PackedScene"):
		var scene := load(path) as PackedScene
		return scene.instantiate() as Node3D if scene != null else null
	if path.get_extension().to_lower() == "glb" and FileAccess.file_exists(path):
		var gltf := GLTFDocument.new()
		var state := GLTFState.new()
		if gltf.append_from_file(path, state) == OK:
			return gltf.generate_scene(state) as Node3D
	return null

# 只复制网格，避免激活车辆脚本、相机和声源。
static func _collect(n: Node, parent: Transform3D, stage: Node3D, boxes: Array[AABB], ss1: bool, bogie := false) -> void:
	var xf := parent
	bogie = bogie or (ss1 and String(n.name).begins_with("bogey_"))
	if n is Node3D:
		if not n.visible:
			return
		xf = parent * n.transform
	if n is MeshInstance3D and n.mesh != null:
		var copy := MeshInstance3D.new()
		copy.mesh = n.mesh
		copy.material_override = n.material_override
		for i in n.get_surface_override_material_count():
			copy.set_surface_override_material(i, n.get_surface_override_material(i))
		# 仅在预览副本上复用驾驶中的灰漆处理，保留轮心、轮箍原色。
		if bogie:
			for i in copy.mesh.get_surface_count():
				var paint := copy.get_active_material(i) as StandardMaterial3D
				if paint != null and paint.resource_name.get_slice(" | ", 0) in TrainNode.SS1_BOGIE_PAINT:
					var dark := paint.duplicate() as StandardMaterial3D
					dark.albedo_color = paint.albedo_color.darkened(0.42)
					copy.set_surface_override_material(i, dark)
		copy.transform = xf
		stage.add_child(copy)
		boxes.append(xf * copy.get_aabb())
	for c in n.get_children():
		_collect(c, xf, stage, boxes, ss1, bogie)

# 侧视图和检修库共用网格副本。SS1 在检修库用行车时的部件剔除、轮缘定位和灯罩。
static func build_meshes(v: VehicleSpec, stage: Node3D, garage := false) -> AABB:
	if preload("vehicle_edits.gd").replaced(v):
		var custom := preload("vehicle_edits.gd").fitted_model(v)
		if custom == null:
			return AABB()
		stage.add_child(custom)
		return preload("vehicle_edits.gd").bounds(custom)
	if v.id == "yz22":
		var options: Dictionary = v.raw.get("coach_options", preload("res://assets/yz22_rebuilt/settings.gd").saved())
		var coach := preload("res://assets/yz22_rebuilt/factory.gd").create(options)
		if coach == null: return AABB()
		stage.add_child(coach)
		return AABB(Vector3(-1.63, 0, -12.41), Vector3(3.26, 4.78 if options.get("ac", false) else 4.45, 24.82))
	var ss1 := v.model_path == TrainNode.LOCO_SCENE_PATH
	var boxes: Array[AABB] = []
	if garage and ss1:
		var train := TrainNode.new()
		train.sim = TrainSim.new(Consist.new().add(v))
		train._load_model()
		train._add_lights()
		if train.model_loaded:
			_collect(train.model_root, Transform3D.IDENTITY, stage, boxes, true)
		train.free()
	else:
		var body := _body(v)
		if body == null:
			return AABB()
		preload("body_info.gd").apply_to(body,v)
		if garage and body.has_method("set_nose_coupled"):
			# Preserve the independent leaves, per-car light state and cabin script.
			stage.add_child(body)
			return preload("vehicle_edits.gd").bounds(body)
		if garage and v.raw.get("scene_trailer",false):
			# Keep the plugin's LOD ranges, pivots, decals and material passes intact.
			stage.add_child(body)
			var bounds3 := AABB()
			var has_bounds := false
			for item: MeshInstance3D in body.find_children("*","MeshInstance3D",true,false):
				# Railway-island assets mark baked meshes by level; older scene
				# trailers use the node name. Include only explicitly marked LOD0.
				if item.has_meta("lod_level"):
					if int(item.get_meta("lod_level")) != 0:
						continue
				elif item.name != "LOD0":
					continue
				var transform3: Transform3D = item.transform
				var parent: Node = item.get_parent()
				while parent != body:
					transform3 = parent.transform * transform3
					parent = parent.get_parent()
				var mesh_bounds := transform3 * item.get_aabb()
				bounds3 = mesh_bounds if not has_bounds else bounds3.merge(mesh_bounds)
				has_bounds = true
			return bounds3
		_collect(body, Transform3D.IDENTITY, stage, boxes, ss1)
		body.free()
	if boxes.is_empty():
		return AABB()
	var bounds := boxes[0]
	for box in boxes:
		bounds = bounds.merge(box)
	if bounds.size.x > bounds.size.z:
		stage.rotation.y = PI * 0.5
		bounds = stage.transform * bounds
	if not garage:
		return bounds
	if not ss1 and not v.model_path.is_empty() and bounds.size.z > 0.0:
		var scale := v.length_m / bounds.size.z
		stage.scale *= scale
		bounds = Transform3D.IDENTITY.scaled(Vector3.ONE * scale) * bounds
	stage.position = -Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
	bounds.position += stage.position
	return bounds

func _render(v: VehicleSpec) -> Image:
	var stage := Node3D.new()
	var bounds := build_meshes(v, stage)
	if not bounds.has_surface():
		stage.free()
		return null
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.size = Vector2i(640, 256)
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.add_child(stage)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(bounds.size.y, bounds.size.z / 2.5) * 1.04
	cam.position = bounds.get_center() + Vector3.RIGHT * (bounds.size.x + 5.0)
	cam.rotation.y = PI * 0.5
	cam.environment = Environment.new()
	cam.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	cam.environment.ambient_light_color = Color.WHITE
	cam.environment.ambient_light_energy = 0.54
	cam.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	vp.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-36, 62, 0)
	sun.light_energy = 0.95
	vp.add_child(sun)
	add_child(vp)
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return _crop(img)
