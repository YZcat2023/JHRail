extends SceneTree
## PC-only. Bake the Xihe or starter route, with a real renderer (MultiMesh buffers
## and procedural ImageTextures are empty with the dummy RenderingServer).
## godot_console --path . --rendering-method mobile --resolution 320x180
##   --script res://tools/bake_xihe_ground.gd -- --mobile-render

const Factory = preload("res://src/core/prop_mesh_factory.gd")
var used := {}
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var desktop := args.has("--desktop")
	var route := JHCatalog.route_by_id("blank" if args.has("--blank") else "xihe")
	var default_arg := ""
	for arg in args:
		if String(arg).begins_with("--default-json="): default_arg = String(arg).substr(15)
	if not default_arg.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(default_arg))
		if parsed is Dictionary:
			route = route.duplicate(true)
			route["name"] = "DEFAULT"
			route["control_points"] = parsed.get("control_points", [])
	if route.is_empty() or (not desktop and not args.has("--mobile-render")) or DisplayServer.get_name() == "headless" or OS.has_feature("mobile"):
		push_error("Use --mobile-render (phone profile) or --desktop (desktop profile) with a real renderer.")
		quit(2)
		return
	var started := Time.get_ticks_msec()
	var data := _bake(route, desktop)
	if failed or data.is_empty():
		quit(1)
		return
	var path := "res://assets/mobile_routes/%s%s.res" % [route.id, "" if not desktop else "_pc"]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var package := Resource.new()
	package.set_meta("route", data)
	var result := ResourceSaver.save(package, path, ResourceSaver.FLAG_COMPRESS)
	if result != OK:
		push_error("Cannot save %s: %s" % [path, error_string(result)])
		quit(1)
		return
	print("[route-bake] %s: %d chunks, %d materials, %d ms, profile=%s" % [path, data.chunks.size(), used.size(), Time.get_ticks_msec()-started, "desktop" if desktop else "mobile"])
	quit()

func _bake(route: Dictionary, desktop: bool = false) -> Dictionary:
	# Use the game's generators, not the live player's preferences, mods or save.
	SurfaceNormalManager.configure({})
	var w := preload("res://src/main.gd").new()
	w.current_route_id = route.id
	w.track_seed = route.seed
	w.terrain_seed = route.seed + 17
	# 两个平台的成品分别制作，装配时严格匹配。
	w.mobile_render = not desktop
	w.demo_no_farmland = not desktop
	w.demo_house_density = -1.0 if desktop else 2.0
	w.demo_fence = not desktop
	w.track = TrackPath.new()
	if route.has("control_points") and (route.control_points as Array).size() >= 3:
		var points := []
		for p in route.control_points: points.append(Vector2(float(p[0]),float(p[1])))
		w.track.from_control_points(points,TrackPath.BASE_Y,true,route.seed)
	else:
		w.track.generate(route.seed)
	w.field = TerrainField.new()
	w.field.build(w.track, w.terrain_seed)
	w.traffic_count = 0
	w._build_roads()
	var roads := w.road_system
	var opts := {"tunnel_spans": w.field.tunnel_spans}
	w.track_nodes = TrackBuilder.build(w.track, opts)
	w.add_child(w.track_nodes.root)
	w._rebuild_tunnels()
	var gen := preload("res://tools/offline_scenery.gd").new()
	w.scenery = gen
	w.add_child(gen)
	gen.road_clearance_query = w._road_blocks_scenery
	w.plugin_api = PluginAPI.new()
	w.plugin_api.scenery = gen
	w.plugin_api.weather_model = WeatherModel.new(20261215, 6.4)
	w.plugins = PluginManager.new()
	w.add_child(w.plugins)
	w.plugins.setup(PackedStringArray(["res://plugins"]), "", w.plugin_api)
	w.plugins.save_enabled = false
	w.plugins.scan_and_activate()
	w._apply_flora_region(w._resolve_flora_region())
	w._load_scenery_config(false)
	var seed_value := w._choose_scenery_seed()
	if route.id=="blank": gen.reset_catalog(false)
	gen.generate(w.track, w.field, seed_value, w.scenery_overrides)
	var chunks := {}
	for c in gen.chunks:
		chunks[c.index] = _chunk(c, gen.rain_eaves)
	var pads := gen.building_pads
	w.field.set_pads(pads)
	var terrain := Terrain.new()
	w.add_child(terrain)
	terrain.build(w.field)
	if not desktop:
		var draw := preload("res://src/core/mobile_rail_draw.gd").new()
		draw.mount(w.track_nodes.root,terrain)
		for node in draw._snow: node.set_meta("baked_snow",true)
		draw.free()
	var slope := SlopeProtection.new()
	w.add_child(slope)
	slope.setup(w.track, w.field)
	var grass := GrassField.new()
	w.add_child(grass)
	grass.road_mask_query = w._road_grass_mask
	grass.pads = pads
	grass.setup(w.field, w.track, "low")
	var utilities := RuralUtilitySystem.new()
	w.add_child(utilities)
	utilities.build(w.track, w.field, roads.network, null, null, gen, seed_value)

	w.field.ensure_baked()
	var baked := {}
	for key in w.field.footprint.tiles:
		var tile: Dictionary = terrain.tiles.build_tile(key)
		for level in 3: tile.meshes[level] = terrain.tiles.mesh_for(tile,level)
		baked[key] = {"node":null,"level":-1,"bounds":tile.bounds,"meshes":tile.meshes,"indices":[tile.indices[0]]}
	var expected := Vector2(3000,160) if not route.has("control_points") else Vector2(100,100)
	if not route.has("control_points") and (baked.size()!=w.field.footprint.tiles.size() or w.field.footprint.bounds.size!=expected):
		push_error("Incomplete ground bake")
		return {}
	print("[offline] ",expected," tiles=",baked.size()," grid=",terrain.tiles.histogram)
	var rain := RainImpacts.new()
	rain.track = w.track
	rain._build_ground_grid()
	var water := PuddleLayer.new()
	w.add_child(water)
	water.build_for_track(w.track,w.field,rain.ballast_shell)
	var snow := preload("res://src/weather/snow_accumulation.gd").new()
	w.add_child(snow)
	snow._field = w.field
	snow._track = w.track
	snow._apply_field()
	snow._build_probe_colliders()
	w.field.baked_weather = {
		"rain":_fields(rain,["ballast_shell","_ground_station","_ground_dist","_frame_pos","_frame_x","_frame_y","_frame_f","_grid_ready"]),
		"water":_fields(water,["mesh","noise_seed","mask_stats","mask_texture","mask_digest","has_mask","_terrain_version"]),
		"snow":_fields(snow,["_ground_tex","_ground_min","_ground_max","_baked_seen_version"]),
		"colliders":_pack(snow._collider)}
	rain.free()
	var d := {
		"version": 3, "id": route.id, "profile": "desktop" if desktop else "mobile",
		"track": _state(w.track), "field": _state(w.field, ["track","footprint"]), "footprint":_state(w.field.footprint),
		"rail": _pack(w.track_nodes.root), "finish": w.track_nodes.materials, "stats": w.track_nodes.stats,
		"tunnels": _pack(w.tunnels),
		"terrain": _state(terrain, ["field", "mesh_instance", "_verts", "_arrays","tiles"]),
		"ground": baked, "stations":w.track_nodes.stations,
		"slope": _state(slope, ["track", "field", "mesh_instance", "_verts", "_norms", "_cols", "_idx"]),
		"protection": _pack(slope.mesh_instance),
		"network": _state(roads.network, ["_field"]),
		"roads": _fields(roads, ["materials", "concrete_materials", "snow_pass_asphalt", "snow_pass_gravel"]),
		"road_mesh": _pack(roads.road_root),
		"underpass": roads.road_root.get_path_to(roads.underpass_root) if roads.underpass_root != null else NodePath(""),
		"grass": _fields(grass, ["_height_tex", "_mask_tex", "_slope_tex","_mask_rect","_height_rect", "_height_min", "_height_scale", "pads"]),
		"scenery": _fields(gen, ["base_seed", "layout_signature", "catalog_fingerprint", "density",
			"tree_density_scale", "house_density_scale", "near_density_scale", "prop_weights",
			"manual_placements", "keep_clear", "building_pads", "total_instances", "active_region"]),
		"catalog": gen.catalog.keys(), "chunks": chunks,
		"utilities": _fields(utilities, ["materials", "last_stats", "_lights", "pole_spots", "lamp_spots"]),
		"utility_mesh": _pack(utilities.utility_root)
	}
	d["weather"] = _weather(w.plugins)
	w.free()
	return d

func _fields(source: Object, fields: Array) -> Dictionary:
	var out := {}
	for key in fields:
		out[key] = source.get(key)
	return out

func _state(source: Object, omit: Array = []) -> Dictionary:
	var out := {}
	for prop in source.get_script().get_script_property_list():
		if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and prop.name not in omit:
			out[prop.name] = source.get(prop.name)
	return out

func _chunk(c: Dictionary, eaves: Array) -> Dictionary:
	var result := c.duplicate()
	result.erase("root")
	result.erase("eaves")
	result.erase("sig")
	result["scene"] = _pack(c.root)
	var edges := []
	for edge in eaves:
		if edge.owner.get_parent() == c.root:
			edges.append([edge.owner.name, edge.a, edge.b])
	result["drips"] = edges
	return result

func _pack(root_node: Node) -> PackedScene:
	if root_node == null:
		return null
	_own(root_node, root_node)
	var scene := PackedScene.new()
	if scene.pack(root_node) != OK:
		push_error("Could not pack " + str(root_node.name))
		failed = true
	return scene

func _own(node: Node, owner: Node) -> void:
	if node != owner:
		node.owner = owner
	if node is GeometryInstance3D:
		_mark(node.material_override)
		_mark(node.material_overlay)
	var mesh: Mesh
	if node is MultiMeshInstance3D and node.multimesh != null:
		mesh = node.multimesh.mesh
	if node is MeshInstance3D:
		mesh = node.mesh
		for i in node.get_surface_override_material_count():
			_mark(node.get_surface_override_material(i))
	if mesh != null:
		for i in mesh.get_surface_count():
			_mark(mesh.surface_get_material(i))
	for child in node.get_children():
		_own(child, owner)

func _mark(m: Material) -> void:
	while m != null and not used.has(m):
		used[m] = true
		m = m.next_pass

# Only keep registrations for actual geometry, never generators' unused models,
# weak references, instance IDs, or unrelated live vehicle materials.
func _weather(plugins: PluginManager) -> Dictionary:
	var table := {"snow": [], "wind": [], "season": [], "wet": [], "dry": [], "mud": [], "runoff": [], "lights": {}}
	for m in used:
		if m is ShaderMaterial and m in Factory._snow_coat_mats: table.snow.append(m)
		if m is ShaderMaterial and m in Factory._wind_mats: table.wind.append(m)
		if m is ShaderMaterial and m in Factory._season_mats: table.season.append(m)
		if m is ShaderMaterial and m in Factory._surface_wet_mats: table.wet.append(m)
		if Factory._wet_surfaces.has(m): table.dry.append([m, Factory._wet_surfaces[m]])
		var tail = Factory._runoff_tails.get(m.get_instance_id())
		if tail != null: table.runoff.append([m, tail[1]])
	for ref in Factory._mud_materials:
		if used.has(ref.get_ref()): table.mud.append(ref.get_ref())
	for id in ["old_flats", "millennium_buildings"]:
		var instance = plugins.plugins.get(id, {}).get("instance")
		if instance != null:
			table.lights[id] = instance.materials.filter(func(m): return used.has(m))
	return table
