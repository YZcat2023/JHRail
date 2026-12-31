extends SceneTree
## Fast deterministic regression check for the generated trackside scrub belt.

const SCRUB_PLUGIN := preload("res://plugins/rail_scrub/plugin.gd")
var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS | ", label)
	else:
		failed += 1
		push_error("FAIL | " + label)

func _run() -> void:
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8801)

	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/rail_scrub/plugin.json"))
	_check(manifest is Dictionary and bool((manifest as Dictionary).get("default_enabled", false)), "generic scrub plugin is enabled by default")

	var baseline := preload("res://tools/offline_scenery.gd").new()
	root.add_child(baseline)
	baseline.reset_catalog(false)
	baseline.register_prop("probe_tree", {"builder": func() -> Mesh: return BoxMesh.new(),
		"weight": 1.8, "category": "tree", "scale": Vector2(0.9, 1.1), "shadow": false})
	baseline.generate(track, field, 424242, {"house_density": 0.0})
	var ordinary_before := _regular_signature(baseline)

	var scenery := preload("res://tools/offline_scenery.gd").new()
	root.add_child(scenery)
	scenery.reset_catalog(false)
	scenery.register_prop("probe_tree", {"builder": func() -> Mesh: return BoxMesh.new(),
		"weight": 1.8, "category": "tree", "scale": Vector2(0.9, 1.1), "shadow": false})
	var api := PluginAPI.new()
	api.scenery = scenery
	var plugin = SCRUB_PLUGIN.new()
	plugin.plugin_id = "0398471592"
	plugin.api = api
	api.current_plugin_id = plugin.plugin_id
	api.current_manifest = manifest
	api.current_instance = plugin
	plugin.on_enable()
	scenery.generate(track, field, 424242, {"house_density": 0.0})
	var stats: Dictionary = scenery.get_stats()
	var counts: Dictionary = stats.per_type
	var total := 0
	var variants := 0
	var budget_ok := true
	for id in ["rail_scrub_dense", "rail_scrub_spread", "rail_scrub_tall"]:
		var count := int(counts.get(id, 0))
		total += count
		if count > 0:
			variants += 1
		var mesh: Mesh = scenery.catalog[id].get("_mesh")
		var tris := plugin._tri_count(mesh) if mesh != null else 0
		budget_ok = budget_ok and tris > 0 and tris <= 1200
	_check(variants == 3 and total > 400, "all three low-poly scrub variants participate in scatter (%d plants)" % total)
	_check(budget_ok, "each shrub LOD0 stays within 1200 triangles")
	_check(_regular_signature(scenery) == ordinary_before, "adding scrub does not reshuffle existing tree/rock layout")

	var tint_keys := {}
	var tint_data_enabled := true
	var tint_shader_enabled := true
	var tint_values_in_range := true
	for chunk in scenery.chunks:
		var chunk_root: Node3D = chunk.root
		for child in chunk_root.get_children():
			if not (child is MultiMeshInstance3D) or not String(child.name).begins_with("MM_rail_scrub_"):
				continue
			var mm := (child as MultiMeshInstance3D).multimesh
			tint_data_enabled = tint_data_enabled and mm.use_custom_data
			var shader_tint_found := false
			for surface in mm.mesh.get_surface_count():
				var material := mm.mesh.surface_get_material(surface)
				if material is ShaderMaterial and bool((material as ShaderMaterial).get_shader_parameter("multimesh_tint")):
					shader_tint_found = true
			tint_shader_enabled = tint_shader_enabled and shader_tint_found
			var type_id := String(child.name).trim_prefix("MM_").trim_suffix("_LOD1")
			for layout_item in chunk.layout:
				if String(layout_item.type) != type_id:
					continue
				var tint: Color = scenery._trackside_scrub_tint(type_id, int(chunk.index), layout_item.transform)
				tint_values_in_range = tint_values_in_range and tint.r >= 0.859 and tint.r <= 1.201 and tint.g >= 0.879 and tint.g <= 1.221 and tint.b >= 0.739 and tint.b <= 1.141
				tint_keys["%.3f,%.3f,%.3f" % [tint.r, tint.g, tint.b]] = true
	_check(tint_data_enabled and tint_shader_enabled and tint_values_in_range and tint_keys.size() >= 12, "scrub foliage receives natural deterministic per-instance and patch tint variation (%d distinct colors)" % tint_keys.size())

	var min_margin := INF
	var max_margin := -INF
	var measured := 0
	for chunk in scenery.chunks:
		for item in chunk.layout:
			var id := String(item.type)
			if not bool(scenery.catalog.get(id, {}).get("trackside_scrub", false)):
				continue
			var p: Vector3 = item.transform.origin
			var s := track.closest_s(p)
			var frame := track.sample_transform(s)
			var axis := Vector2(frame.basis.x.x, frame.basis.x.z).normalized()
			var lateral := absf(Vector2(p.x - frame.origin.x, p.z - frame.origin.z).dot(axis))
			var margin := lateral - track.line_offset(s)
			min_margin = minf(min_margin, margin)
			max_margin = maxf(max_margin, margin)
			measured += 1
	_check(measured == total and min_margin >= 2.7 and max_margin <= 24.0,
		"scrub stays outside the running line and within the roadside belt (%.1f..%.1f m)" % [min_margin, max_margin])

	var first_signature := String(stats.signature)
	scenery.generate(track, field, 424242, {"house_density": 0.0})
	_check(first_signature == String(scenery.get_stats().signature), "scrub layout is deterministic for the route seed")
	print("[rail_scrub] shrubs=", total, " variants=", variants, " triangles<=1200, failures=", failed)
	plugin.on_unload()
	baseline.queue_free()
	scenery.queue_free()
	quit(1 if failed > 0 else 0)

func _regular_signature(generator: SceneryGenerator) -> String:
	var rows := PackedStringArray()
	for chunk in generator.chunks:
		for item in chunk.layout:
			var id := String(item.type)
			if bool(generator.catalog.get(id, {}).get("trackside_scrub", false)):
				continue
			var xf: Transform3D = item.transform
			rows.append("%s:%.3f,%.3f,%.3f,%.3f" % [id, xf.origin.x, xf.origin.y, xf.origin.z, xf.basis.get_scale().x])
	rows.sort()
	return "|".join(rows)
