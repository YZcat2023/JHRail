extends "res://plugins/cosmo_trees/plugin.gd"
## Generic leafy scrub, deliberately not assigned a botanical species name.
## Uses the existing Cosmo leaf-card workflow and seasonal/wind/snow materials.

const SCRUBS := {
	"rail_scrub_mound": {
		"seed": 7111, "weight": 1.35, "scale": Vector2(0.96, 1.46),
		"name": "野生灌丛 · 矮圆团", "height": 0.90, "branches": 16,
		"branch_length": 0.66, "branch_angle": 68.0, "leaves": 16,
		"leaf_size": 0.83, "leaf_start": 0.00, "leaf_double": true,
		"tint": Color("86b854"),
	},
	"rail_scrub_spread": {
		"seed": 8327, "weight": 1.10, "scale": Vector2(0.94, 1.50),
		"name": "野生灌丛 · 铺展阔叶", "height": 0.55, "branches": 20,
		"branch_length": 0.78, "branch_angle": 77.0, "leaves": 14,
		"leaf_size": 0.96, "leaf_start": 0.00, "leaf_double": true,
		"tint": Color("9ac654"),
	},
	"rail_scrub_upright": {
		"seed": 9509, "weight": 0.85, "scale": Vector2(0.92, 1.42),
		"name": "野生灌丛 · 疏枝高冠", "height": 1.15, "branches": 12,
		"branch_length": 0.70, "branch_angle": 55.0, "leaves": 16,
		"leaf_size": 0.77, "leaf_start": 0.04, "leaf_double": true,
		"tint": Color("79a346"),
	},
}
const BROAD_LEAVES := "res://addons/cosmo_tree_gen/materials/leaves_01.tres"

func on_enable() -> void:
	for raw_id in SCRUBS:
		var id := String(raw_id)
		var spec: Dictionary = SCRUBS[id]
		api.register_prop(id, {
			"builder": _scrub_mesh.bind(id, BUSH_PRESET, int(spec.seed), true, "near"),
			"builder_far": _scrub_mesh.bind(id, BUSH_PRESET, int(spec.seed), true, "far"),
			"weight": float(spec.weight),
			"category": "tree",
			"flora_form": "shrub",
			"trackside_scrub": true,
			"scale": spec.scale,
			"shadow": false,
			"deciduous": true,
			"leaf_form": "oval",
			"display_name": String(spec.name),
			"name_cn": String(spec.name),
		})

func _scrub_mesh(id: String, preset_path: String, tree_seed: int, deciduous: bool, lod: String) -> Mesh:
	if not _mesh_sets.has(id) and not _build_mesh_set(id, preset_path, tree_seed, deciduous):
		return null
	return _mesh_sets[id][lod]

func _build_mesh_set(id: String, preset_path: String, tree_seed: int, deciduous: bool) -> bool:
	if not SCRUBS.has(id) or not ResourceLoader.exists(preset_path):
		return false
	var preset := load(preset_path) as CosmoTreePreset
	if preset == null or not preset.is_valid():
		return false
	var tree := CosmoTreeGen.new()
	tree.auto_generate = false
	tree.apply_preset(preset)
	var spec: Dictionary = SCRUBS[id]
	# Fanned, low multi-branch profiles keep these distinct from miniature trees.
	tree.trunk_params.height = float(spec.height)
	if not tree.branch_levels.is_empty():
		var branch: CosmoBranchLevel = tree.branch_levels[0]
		branch.count = int(spec.branches)
		branch.length = float(spec.branch_length)
		branch.angle = float(spec.branch_angle)
		branch.up_force = 0.22
	var foliage: CosmoFoliageParams = tree.foliage_params
	foliage.leaf_count = int(spec.leaves)
	foliage.leaf_size = float(spec.leaf_size)
	foliage.leaf_start = float(spec.leaf_start)
	foliage.leaf_double = bool(spec.leaf_double)
	var source_leaves := load(BROAD_LEAVES) as ShaderMaterial
	if source_leaves != null:
		var leaves := source_leaves.duplicate() as ShaderMaterial
		leaves.set_shader_parameter("albedo", spec.tint)
		tree.foliage_material = leaves
	tree.noise_seed = tree_seed
	tree.generate_lod = true
	tree.generate()
	var near := _lod_mesh(tree, 0)
	var mid := _lod_mesh(tree, 1)
	var far := mid if deciduous and mid != null else _lod_mesh(tree, 2)
	if far == null:
		far = mid if mid != null else near
	tree.free()
	if near == null or far == null:
		return false
	_winter_mesh(near, deciduous)
	if far != near:
		_winter_mesh(far, deciduous)
	_mesh_sets[id] = {"near": near, "far": far}
	print("[rail_scrub] %s LOD0=%d tris / far=%d tris" % [id, _tri_count(near), _tri_count(far)])
	return true
