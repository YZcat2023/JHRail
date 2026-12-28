class_name JHRailGlbPropFactory
extends RefCounted
## 运行时 GLB 读取：user:// 下的 .glb 不会被编辑器导入，所以不能用 load()，
## 这里用 GLTFDocument 直接解析文件，并把场景里所有 MeshInstance3D 烘焙成一个 ArrayMesh。
## 结果按「路径 + 修改时间」缓存，避免每次生成/预览都重新解析。

static var _cache: Dictionary = {}


static func cache_clear() -> void:
	_cache.clear()


static func absolutize(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	return path


## 返回烘焙好的 Mesh；失败返回 null。
static func build(path: String) -> Mesh:
	var abs_path := absolutize(path)
	if abs_path.is_empty() or not FileAccess.file_exists(abs_path):
		push_warning("GLB 不存在：" + String(path))
		return null
	var stamp := FileAccess.get_modified_time(abs_path)
	var key := "%s|%d" % [abs_path, stamp]
	if _cache.has(key):
		var cached = _cache[key]
		if cached is Mesh:
			return cached
		return null
	var mesh := _bake(path)
	_cache[key] = mesh
	return mesh


static func triangle_count(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	var total := 0
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var idx = arrays[Mesh.ARRAY_INDEX]
		if idx is PackedInt32Array and idx.size() > 0:
			total += int(idx.size() / 3.0)
		else:
			var verts = arrays[Mesh.ARRAY_VERTEX]
			if verts is PackedVector3Array:
				total += int(verts.size() / 3.0)
	return total


static func _bake(path: String) -> Mesh:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(path, state)
	if err != OK:
		push_warning("GLB 解析失败：%s（%s）" % [String(path), error_string(err)])
		return null
	var scene := doc.generate_scene(state)
	if scene == null:
		push_warning("GLB 场景生成失败：" + String(path))
		return null
	var hits: Array = []
	_collect(scene, Transform3D.IDENTITY, hits)
	var out := ArrayMesh.new()
	for hit in hits:
		var hd: Dictionary = hit
		var src: Mesh = hd.get("mesh", null)
		if src == null:
			continue
		var xf: Transform3D = hd.get("xf", Transform3D.IDENTITY)
		var mats: Array = hd.get("materials", [])
		for i in src.get_surface_count():
			var st := SurfaceTool.new()
			st.begin(src.surface_get_primitive_type(i))
			st.append_from(src, i, xf)
			var mat: Material = null
			if i < mats.size():
				mat = mats[i]
			if mat != null:
				st.set_material(mat)
			st.commit(out)
	scene.free()
	if out.get_surface_count() == 0:
		return null
	return out


static func _collect(node: Node, parent_xf: Transform3D, out: Array) -> void:
	var xf := parent_xf
	if node is Node3D:
		xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var mats: Array = []
			for i in mi.mesh.get_surface_count():
				var mat: Material = mi.get_surface_override_material(i)
				if mat == null:
					mat = mi.mesh.surface_get_material(i)
				mats.append(mat)
			out.append({"mesh": mi.mesh, "xf": xf, "materials": mats})
	for child in node.get_children():
		_collect(child, xf, out)
