extends "res://plugins/cosmo_trees/plugin.gd"
## Generic leafy scrub, deliberately not assigned a botanical species name.
## Uses the existing Cosmo leaf-card workflow and seasonal/wind/snow materials.

const SCRUBS := {
	"rail_scrub_dense": {
		"seed": 7111, "weight": 1.30, "scale": Vector2(1.22, 1.86),
		"name": "沿线灌丛 · 密叶阔展", "height": 1.52, "branches": 10,
		"branch_length": 0.92, "branch_angle": 76.0, "leaves": 11,
		"leaf_size": 0.73, "leaf_start": 0.00, "leaf_double": true,
		"tint": Color("8eb85b"), "offset": Vector3(0.52, 0.00, -0.22),
	},
	"rail_scrub_tall": {
		"seed": 8327, "weight": 0.92, "scale": Vector2(1.16, 1.78),
		"name": "沿线灌丛 · 高枝杂叶", "height": 2.15, "branches": 8,
		"branch_length": 1.12, "branch_angle": 62.0, "leaves": 12,
		"leaf_size": 0.68, "leaf_start": 0.00, "leaf_double": true,
		"tint": Color("79a64e"), "offset": Vector3(-0.45, 0.00, 0.31),
	},
	"rail_scrub_spread": {
		"seed": 9509, "weight": 1.08, "scale": Vector2(1.28, 1.94),
		"name": "沿线灌丛 · 坡地铺展", "height": 1.22, "branches": 11,
		"branch_length": 1.22, "branch_angle": 82.0, "leaves": 10,
		"leaf_size": 0.79, "leaf_start": 0.00, "leaf_double": true,
		"tint": Color("9abb5b"), "offset": Vector3(0.36, 0.00, 0.48),
	},
}
const BROAD_LEAVES := "res://addons/cosmo_tree_gen/materials/leaves_03.tres"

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
	var spec: Dictionary = SCRUBS[id]
	# Each placed shrub is an uneven pair of overlapping crowns, not a single ball.
	# The offset and smaller companion crown break the silhouette at every angle.
	var near := ArrayMesh.new()
	var far := ArrayMesh.new()
	var lobe_data: Array = [
		{"offset": Vector3.ZERO, "scale": 1.0, "seed": tree_seed},
		{"offset": spec.offset, "scale": 0.72, "seed": tree_seed + 7919},
	]
	for lobe in lobe_data:
		var tree := CosmoTreeGen.new()
		tree.auto_generate = false
		tree.apply_preset(preset)
		tree.trunk_params.height = float(spec.height) * float(lobe.scale)
		if not tree.branch_levels.is_empty():
			var branch: CosmoBranchLevel = tree.branch_levels[0]
			branch.count = int(spec.branches)
			branch.length = float(spec.branch_length) * float(lobe.scale)
			branch.angle = float(spec.branch_angle)
			branch.up_force = 0.18
		var foliage: CosmoFoliageParams = tree.foliage_params
		foliage.leaf_count = int(spec.leaves)
		foliage.leaf_size = float(spec.leaf_size)
		foliage.leaf_start = float(spec.leaf_start)
		foliage.leaf_double = bool(spec.leaf_double)
		var source_leaves := load(BROAD_LEAVES) as ShaderMaterial
		if source_leaves != null:
			var leaves := source_leaves.duplicate() as ShaderMaterial
			leaves.set_shader_parameter("albedo", spec.tint)
			leaves.set_shader_parameter("multimesh_tint", true)
			tree.foliage_material = leaves
		tree.noise_seed = int(lobe.seed)
		tree.generate_lod = true
		tree.generate()
		var near_lobe := _lod_mesh(tree, 0)
		var mid_lobe := _lod_mesh(tree, 1)
		var far_lobe := mid_lobe if deciduous and mid_lobe != null else _lod_mesh(tree, 2)
		if far_lobe == null:
			far_lobe = mid_lobe if mid_lobe != null else near_lobe
		var lobe_xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * float(lobe.scale)), lobe.offset)
		if near_lobe != null:
			_append_transformed_mesh(near, near_lobe, lobe_xf)
		if far_lobe != null:
			_append_transformed_mesh(far, far_lobe, lobe_xf)
		tree.free()
	if near.get_surface_count() == 0 or far.get_surface_count() == 0:
		return false
	_winter_mesh(near, deciduous)
	_winter_mesh(far, deciduous)
	_mesh_sets[id] = {"near": near, "far": far}
	print("[rail_scrub] %s LOD0=%d tris / far=%d tris" % [id, _tri_count(near), _tri_count(far)])
	return true

func _append_transformed_mesh(target: ArrayMesh, source: Mesh, transform: Transform3D) -> void:
	for surface in source.get_surface_count():
		var surface_tool := SurfaceTool.new()
		surface_tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		surface_tool.append_from(source, surface, transform)
		var previous_surfaces := target.get_surface_count()
		surface_tool.commit(target)
		if target.get_surface_count() > previous_surfaces:
			target.surface_set_material(previous_surfaces, source.surface_get_material(surface))
