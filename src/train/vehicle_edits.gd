extends RefCounted
## Each record is independent of its template. The JSON is the commit point:
## immutable GLB and preview files are in place before changing the selection.
const ROOT := "user://vehicle_edits"
const FIELDS := ["display_name", "model_name", "cargo", "summary", "length_m", "max_speed_kmh"]


static func _record(spec: VehicleSpec) -> String:
	return ROOT.path_join((spec.manifest_path + "|" + spec.id).sha256_text() + ".json")


static func _read(spec: VehicleSpec) -> Dictionary:
	var path := _record(spec)
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


static func apply(spec: VehicleSpec) -> void:
	if spec.manifest_path.is_empty():
		return
	var edit := _read(spec)
	for field in FIELDS:
		if not edit.has(field):
			continue
		if field == "max_speed_kmh":
			spec.max_speed_mps = float(edit[field]) / 3.6
		else:
			spec.set(field, edit[field])
		spec.raw[field] = edit[field]
	spec.raw["_edited_summary"] = edit.has("summary")
	var digest := String(edit.get("model", ""))
	if digest.length() == 64 and digest.is_valid_hex_number():
		spec.model_path = ROOT.path_join(digest + ".glb")
		spec.side_view_path = ""
		spec.raw.model_path = spec.model_path


static func replaced(spec: VehicleSpec) -> bool:
	return spec.model_path.begins_with(ROOT + "/")


static func _write(path: String, data: PackedByteArray) -> Error:
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	if not file.store_buffer(data):
		return ERR_FILE_CANT_WRITE
	file.flush()
	var err := file.get_error()
	file.close()
	if err != OK:
		return err
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(path + ".tmp"), ProjectSettings.globalize_path(path))


static func save(spec: VehicleSpec, values: Dictionary, replacement: Dictionary, restore: bool) -> String:
	if spec.manifest_path.is_empty():
		return "无法确定车辆所属插件。"
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(ROOT)) != OK:
		return "无法创建车辆设置目录。"
	var next := _read(spec)
	for field in FIELDS:
		if values.has(field):
			next[field] = values[field]
	if restore:
		next.erase("model")
	elif not replacement.is_empty():
		var data: PackedByteArray = replacement.bytes
		var hash_ctx := HashingContext.new()
		hash_ctx.start(HashingContext.HASH_SHA256)
		hash_ctx.update(data)
		var digest := hash_ctx.finish().hex_encode()
		var base := ROOT.path_join(digest)
		if _write(base + ".glb", data) != OK or _write(base + ".png", replacement.preview) != OK:
			return "无法保存模型或缩略图，原车未更改。"
		next.model = digest
	if _write(_record(spec), JSON.stringify(next).to_utf8_buffer()) != OK:
		return "车辆信息保存失败。"
	return ""


## Only embedded data: loading the copy must never depend on the selected folder.
static func decode(bytes: PackedByteArray) -> Node3D:
	if bytes.size() < 20 or bytes.decode_u32(0) != 0x46546c67 or bytes.decode_u32(4) != 2:
		return null
	var end := 20 + bytes.decode_u32(12)
	if bytes.decode_u32(8) != bytes.size() or bytes.decode_u32(16) != 0x4e4f534a or end > bytes.size():
		return null
	var doc = JSON.parse_string(bytes.slice(20, end).get_string_from_utf8())
	if not doc is Dictionary:
		return null
	for section in ["buffers", "images"]:
		if not doc.get(section, []) is Array:
			return null
		for entry in doc.get(section, []):
			if not entry is Dictionary or (entry.has("uri") and not str(entry.uri).begins_with("data:")):
				return null
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	if gltf.append_from_buffer(bytes, "", state) != OK:
		return null
	var scene := gltf.generate_scene(state) as Node3D
	if scene == null:
		return null
	for camera in scene.find_children("*", "Camera3D", true, false):
		camera.free()
	var box := bounds(scene)
	if not box.is_finite() or not box.has_surface() or maxf(box.size.x, box.size.z) < 0.001:
		scene.free()
		return null
	return scene


static func bounds(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var tr := mi.transform
		var parent := mi.get_parent()
		while parent != model:
			if parent is Node3D:
				tr = parent.transform * tr
			parent = parent.get_parent()
		var b := tr * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


static func instantiate_model(spec: VehicleSpec) -> Node3D:
	var model := decode(FileAccess.get_file_as_bytes(spec.model_path))
	if model == null:
		push_error("无法载入替换模型：" + spec.model_path)
	return model


## Keep node pivots intact. The outer root is positioned by the track sampler.
static func fitted_model(spec: VehicleSpec) -> Node3D:
	var model := instantiate_model(spec)
	if model == null:
		return null
	var box := bounds(model)
	var root := Node3D.new()
	var pivot := Node3D.new()
	root.add_child(pivot)
	pivot.add_child(model)
	if box.size.x > box.size.z:
		pivot.rotation.y = PI * 0.5
	pivot.scale = Vector3.ONE * (spec.length_m / maxf(box.size.x, box.size.z))
	model.position = -Vector3(box.get_center().x, box.position.y, box.get_center().z)
	return root
