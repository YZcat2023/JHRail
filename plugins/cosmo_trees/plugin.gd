extends JHPlugin
## 第三方 Cosmo Tree Gen（MIT，addons/cosmo_tree_gen）内容插件：
## 用它的参数化枝干 + 叶片卡片生成树种 LOD0/LOD2 网格，注册进随机景物目录。
## 全部树/灌木都从这里来，项目里不再保留自写树生成器。
## 叶片着色器 = addons/cosmo_tree_gen/shaders/leaves.gdshader（已接 JHRail 积雪 + 风场 uniform）。

const ASH_PRESET := "res://addons/cosmo_tree_gen/presets/ash.tres"
const SPRUCE_PRESET := "res://plugins/cosmo_trees/presets/cosmo_spruce.tres"
const BUSH_PRESET := "res://addons/cosmo_tree_gen/presets/bush.tres"

var _mesh_sets: Dictionary = {}
var _winter_materials: Array = []

func on_enable() -> void:
	# id, 预设, 生成种子（同预设不同种子 = 不同树形）, 权重, 尺寸范围, 是否落叶（冬季积雪会从落叶树冠滑落）
	var defs: Array = [
		["cosmo_ash", ASH_PRESET, 4201, 2.6, Vector2(1.08, 1.72), true],
		["cosmo_ash_b", ASH_PRESET, 8803, 2.0, Vector2(0.95, 1.45), true],
		["cosmo_spruce", SPRUCE_PRESET, 7331, 3.0, Vector2(0.80, 1.26), false],
		["cosmo_spruce_b", SPRUCE_PRESET, 9421, 2.0, Vector2(0.90, 1.42), false],
		["cosmo_bush", BUSH_PRESET, 5117, 1.8, Vector2(0.85, 1.55), true],
		["cosmo_bush_b", BUSH_PRESET, 6123, 1.4, Vector2(0.75, 1.35), true],
	]
	for d in defs:
		_register_tree(String(d[0]), String(d[1]), int(d[2]), float(d[3]), d[4], bool(d[5]))

func _winter_mesh(mesh: Mesh, deciduous: bool) -> void:
	for surface in mesh.get_surface_count():
		var original := mesh.surface_get_material(surface)
		if original is ShaderMaterial:
			var leaf := original.duplicate() as ShaderMaterial
			leaf.set_shader_parameter("deciduous", deciduous)
			mesh.surface_set_material(surface, leaf)
			PropMeshFactory.register_snow_material(leaf)
			PropMeshFactory.register_wind_material(leaf)
			if deciduous:
				PropMeshFactory.register_season_material(leaf)
			_winter_materials.append(leaf)
		elif original is StandardMaterial3D:
			var bark := original.duplicate() as StandardMaterial3D
			PropMeshFactory._attach_snow_coat(bark)
			var wood := ShaderMaterial.new()
			wood.shader = preload("res://plugins/cosmo_trees/bark.gdshader")
			wood.set_shader_parameter("tint", bark.albedo_color)
			wood.set_shader_parameter("bark_tex", bark.albedo_texture)
			wood.set_shader_parameter("bark_roughness", bark.roughness)
			wood.set_shader_parameter("use_color", bark.vertex_color_use_as_albedo)
			mesh.surface_set_material(surface, wood)
			PropMeshFactory.register_wind_material(wood)
			_winter_materials.append(wood)
			var coat := bark.next_pass as ShaderMaterial
			if coat != null:
				wood.next_pass = coat
				coat.set_shader_parameter("tree_coat", true)
				PropMeshFactory.register_wind_material(coat)
				_winter_materials.append(coat)

func on_unload() -> void:
	for mat in _winter_materials:
		if mat is ShaderMaterial:
			PropMeshFactory.unregister_snow_material(mat)
			PropMeshFactory.unregister_wind_material(mat)
			PropMeshFactory.unregister_season_material(mat)
	_winter_materials.clear()
	_mesh_sets.clear()

func _register_tree(id: String, preset_path: String, tree_seed: int, weight: float, scale_range: Vector2, deciduous: bool) -> void:
	# Registration also runs on phones with prebuilt scenery. Only build a tree
	# when a generator or the editor actually requests one of its meshes.
	api.register_prop(id, {
		"builder": _mesh.bind(id, preset_path, tree_seed, deciduous, "near"),
		"builder_far": _mesh.bind(id, preset_path, tree_seed, deciduous, "far"),
		"weight": weight,
		"category": "tree",
		"scale": scale_range,
		"shadow": true,
		"deciduous": deciduous,
		"leaf_form": "fine" if id.begins_with("cosmo_ash") else ("oval" if deciduous else "none"),
	})

func _mesh(id: String, preset_path: String, tree_seed: int, deciduous: bool, lod: String) -> Mesh:
	if not _mesh_sets.has(id) and not _build_mesh_set(id, preset_path, tree_seed, deciduous):
		return null
	return _mesh_sets[id][lod]

func _build_mesh_set(id: String, preset_path: String, tree_seed: int, deciduous: bool) -> bool:
	if not ResourceLoader.exists(preset_path):
		api.write_log("%s: 预设不存在 %s" % [id, preset_path])
		return false
	var preset := load(preset_path) as CosmoTreePreset
	if preset == null or not preset.is_valid():
		api.write_log("%s: Cosmo 预设无效 %s" % [id, preset_path])
		return false
	var t0 := Time.get_ticks_msec()
	var tree := CosmoTreeGen.new()
	tree.auto_generate = false
	tree.apply_preset(preset)
	tree.noise_seed = tree_seed
	tree.generate_lod = true
	tree.generate()
	var near := _lod_mesh(tree, 0)
	var mid := _lod_mesh(tree, 1)
	# 落叶树远景仍需次级枝条，所以 ash 用 LOD1 作远景；针叶树用 LOD2。
	var far := mid if deciduous and mid != null else _lod_mesh(tree, 2)
	if far == null:
		far = mid
	if far == null:
		far = near
	tree.free()
	if near == null or far == null:
		api.write_log("%s: Cosmo Tree Gen 未返回有效网格" % id)
		return false
	_winter_mesh(near, deciduous)
	if far != near:
		_winter_mesh(far, deciduous)
	_mesh_sets[id] = {"near": near, "far": far}
	var msg := "%s LOD0=%d tris / far=%d tris / %d ms" % [id, _tri_count(near), _tri_count(far), Time.get_ticks_msec() - t0]
	api.write_log(msg)
	print("[cosmo_trees] " + msg)
	return true

func _lod_mesh(tree: CosmoTreeGen, lod: int) -> Mesh:
	for mi in tree.get_meshes(lod):
		if mi != null and mi.mesh != null:
			return mi.mesh
	return null

func _tri_count(mesh: Mesh) -> int:
	var n := 0
	if mesh is ArrayMesh:
		var am := mesh as ArrayMesh
		for s in am.get_surface_count():
			var il := am.surface_get_array_index_len(s)
			n += int((il if il > 0 else am.surface_get_array_len(s)) / 3)
	return n
