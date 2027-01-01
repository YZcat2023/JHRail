extends RefCounted
## The stock mobile route contains no player state. Only the live simulation,
## editing tools and weather bindings are constructed by the phone.
const Factory = preload("res://src/core/prop_mesh_factory.gd")
var data: Dictionary
var _catalog_meshes := {}
var _lit_plugins := {}

static func applies(host, id: String, seed_value: int) -> bool:
	return id in ["xihe","blank"] and JHCatalog.route_for_seed(seed_value)==id and not host.args.has("terrain-seed")

static func bind_flora(route: Dictionary, bank: Resource) -> bool:
	if bank == null or not bank.has_meta("models"): return false
	var models: Dictionary = bank.get_meta("models")
	var links: Array = route.get("flora_links", [])
	if route.get("flora_format") != 2 or links.size() != 6177: return false
	for row in links:
		if not row is Array or row.size()!=6 or not row[0] is MultiMesh: return false
		if not models.has(row[1]) or row[2] not in [0,1,2] or models[row[1]].size()!=3: return false
		var mesh = models[row[1]][row[2]]
		if not mesh is ArrayMesh or mesh.get_surface_count()==0: return false
		var mm: MultiMesh = row[0]
		if mm.instance_count != 0 or mm.mesh != null: return false
		if not row[3] is int or not row[4] is int or not row[5] is PackedFloat32Array: return false
		if row[3] <= 0 or row[4] < -1 or row[4] > row[3]: return false
		var stride := 12 if mm.transform_format == MultiMesh.TRANSFORM_3D else 8
		if mm.use_colors: stride += 4
		if mm.use_custom_data: stride += 4
		if row[5].size() != stride * row[3]: return false
		# Changing a populated MultiMesh forces a GPU readback to rebuild bounds.
		mm.mesh = mesh
		mm.instance_count = row[3]
		mm.buffer = row[5]
		mm.visible_instance_count = row[4]
	route.erase("flora_links")
	return true

func read_route(seed_value: int, desktop: bool = false) -> bool:
	var id := JHCatalog.route_for_seed(seed_value)
	if id not in ["xihe","blank"]: return false
	var start := Time.get_ticks_msec()
	var path := "res://assets/mobile_routes/%s%s.res" % [id,"_pc" if desktop else ""]
	var shared := OS.has_feature("jh_shared_xihe") and id=="xihe" and not desktop
	if shared: path = "res://assets/mobile_routes/xihe_shared.res"
	if not ResourceLoader.exists(path): return false
	var res := ResourceLoader.load(path,"Resource",ResourceLoader.CACHE_MODE_IGNORE)
	if res == null or not res.has_meta("route"): return false
	data = res.get_meta("route")
	if data.get("version")!=3 or data.get("id")!=id or data.get("profile")!=("desktop" if desktop else "mobile"): return false
	if not data.has_all(["track","field","footprint","rail","ground","grass","chunks","terrain","stations","weather","scenery","network","roads","utilities","stats","finish","slope","catalog","protection","tunnels","road_mesh","underpass","utility_mesh"]): return false
	if not data.field.has("baked_weather") or not data.field.baked_weather.has_all(["rain","water","snow","colliders"]): return false
	if not data.rail is PackedScene or data.track.seed_value!=seed_value or data.field.version!=data.field._baked_version or data.field._grid_h.size()!=TerrainField.COLS*TerrainField.ROWS: return false
	var custom_default: bool = id == "xihe" and data.track.control_points.size() <= 8
	if data.footprint.bounds.size != (Vector2(100,100) if custom_default else (Vector2(3000,160) if id=="xihe" else Vector2(100,100))) or data.ground.is_empty() or data.chunks.is_empty(): return false
	if data.field.seed_value!=seed_value+17 or not data.grass.has_all(["_height_tex","_mask_tex","_slope_tex","_mask_rect","_height_rect"]): return false
	for key in ["_height_tex","_mask_tex","_slope_tex"]:
		if not data.grass[key] is Texture2D: return false
	if data.ground.size() != (1 if custom_default else (40 if id=="xihe" else 4)) or data.chunks.size() != (1 if custom_default else (25 if id=="xihe" else 1)): return false
	if data.footprint.tiles.size()!=data.ground.size(): return false
	if id=="xihe" and not custom_default and (not is_equal_approx(data.track.length,3000.0) or data.stations.size() != (0 if shared else 3)): return false
	for key in data.footprint.tiles:
		if not data.ground.has(key) or data.ground[key].meshes.size()!=3: return false
		for mesh in data.ground[key].meshes:
			if not mesh is ArrayMesh or mesh.get_surface_count()==0: return false
	for c in data.chunks.values():
		if not c.scene is PackedScene: return false
	if shared:
		var read_end := Time.get_ticks_msec()
		var bank := load("res://assets/treegen_library.res")
		var bind_start := Time.get_ticks_msec()
		if not bind_flora(data,bank):
			push_error("Invalid Xihe vegetation bindings")
			return false
		print("[route] read_ms=",read_end-start," bank_ms=",bind_start-read_end," bind_ms=",Time.get_ticks_msec()-bind_start)
	print("[route] ",id," loaded ",Time.get_ticks_msec()-start," ms, tiles=",data.ground.size())
	return true

static func _restore(target: Object, fields: Dictionary) -> void:
	for key in fields:
		target.set(key, fields[key])

func mount(w) -> void:
	var start := Time.get_ticks_msec()
	var track := TrackPath.new()
	_restore(track, data.track)
	w.track = track
	var field := TerrainField.new()
	_restore(field, data.field)
	field.track = track
	w.field = field

	var ground := Terrain.new()
	ground.name = "Terrain"
	_restore(ground, data.terrain)
	ground.field = field
	_restore(field.footprint,data.footprint)
	ground.mesh_instance = MeshInstance3D.new()
	ground.add_child(ground.mesh_instance)
	ground.tiles = Terrain.Tiles.new()
	ground.tiles.field = field
	ground.tiles.material = ground.material
	ground.tiles.prepared = data.ground
	ground.tiles.frozen = true
	ground.update_view(track.point_at(track.length*0.06,0),w.object_load_distance)
	w.terrain = ground
	w.add_child(ground)
	var slope := SlopeProtection.new()
	slope.name = "SlopeProtection"
	_restore(slope, data.slope)
	slope.track = track
	slope.field = field
	if data.protection != null:
		slope.mesh_instance = data.protection.instantiate()
		slope.add_child(slope.mesh_instance)
	w.slope_protection = slope
	w.add_child(slope)
	w.track_nodes = {"root": data.rail.instantiate(), "materials": data.finish, "stats": data.stats,"stations":data.stations}
	w.add_child(w.track_nodes.root)
	if w.mobile_render:
		var snow := preload("res://src/core/mobile_rail_draw.gd").new()
		for node in w.track_nodes.root.find_children("*","MultiMeshInstance3D",true,false):
			if node.has_meta("baked_snow"):
				snow._snow.append(node)
				snow._snow_mat = node.material_override
		w.track_nodes.root.add_child(snow)
	w.tunnels = data.tunnels.instantiate() if data.tunnels != null else null
	if w.tunnels != null: w.add_child(w.tunnels)
	w._ensure_city_system()
	var roads := RoadSystem.new()
	roads.name = "Roads"
	_restore(roads, data.roads)
	roads.network = RoadNetwork.new()
	_restore(roads.network, data.network)
	roads.network._field = field
	roads.road_root = data.road_mesh.instantiate() if data.road_mesh != null else Node3D.new()
	roads.add_child(roads.road_root)
	roads.register_rain_surfaces()
	roads.underpass_root = roads.road_root.get_node(data.underpass) if not data.underpass.is_empty() else null
	w.road_system = roads
	w.add_child(roads)
	roads.built = true

	var utilities := RuralUtilitySystem.new()
	utilities.name = "RuralUtilities"
	_restore(utilities, data.utilities)
	utilities.utility_root = data.utility_mesh.instantiate() if data.utility_mesh != null else Node3D.new()
	utilities.add_child(utilities.utility_root)
	w.rural_utilities = utilities
	w.add_child(utilities)
	utilities.light_pool.set_lights(utilities._lights)
	w.grass.setup(field, track, w.grass_preset, data.grass)
	w.grass.set_load_radius(w._lod_grass_radius())
	_register_weather()
	print("[route] 静态场景装配 %d ms" % (Time.get_ticks_msec() - start))
	var traffic_start := Time.get_ticks_msec()
	roads.start_traffic(w.traffic_count, int(w.args.get("traffic-seed", str(w.track_seed + 31))))
	roads.last_build_stats = roads.get_stats()
	print("[route] 动态车流初始化 %d ms" % (Time.get_ticks_msec() - traffic_start))

static func _woody(id: String) -> bool:
	return id.begins_with("tg_") or id.begins_with("flora_") or id.begins_with("cosmo_") or id.begins_with("rail_scrub_")

func bind_scenery(w) -> void:
	var cut := 0
	var no_trees := OS.has_feature("jh_no_trees")
	var gen: SceneryGenerator = w.scenery
	var info: Dictionary = data.scenery
	# 成品文件即世界（用户 2026-12-28：永远禁止重新生成）：差异只做提示，绝不退回现场重算。
	if (gen.catalog.size() != data.catalog.size() or not gen.catalog.has_all(data.catalog)
			or w._choose_scenery_seed() != info.base_seed or w.flora_region != info.active_region
			or not is_equal_approx(float(w.scenery_overrides.density), info.density)
			or not is_equal_approx(w.demo_house_density, info.house_density_scale)):
		print("[route] 成品与当前设置有差异（仅提示，不重建）：目录 %d/%d · 种子 %d/%d · 区域 %s/%s · 密度 %.2f/%.2f · 房屋 %.2f/%.2f" % [
			gen.catalog.size(), data.catalog.size(), w._choose_scenery_seed(), int(info.base_seed),
			String(w.flora_region), String(info.active_region), float(w.scenery_overrides.density),
			float(info.density), w.demo_house_density, float(info.house_density_scale)])
	gen._clear_chunks()
	gen.rain_eaves.clear()
	_restore(gen, info)
	gen.track = w.track
	gen.field = w.field
	w.current_scenery_seed = gen.base_seed
	for key in data.chunks:
		var c: Dictionary = data.chunks[key].duplicate()
		var root := (c.scene as PackedScene).instantiate() as Node3D
		if no_trees:
			for part in root.get_children():
				var label := String(part.name)
				if label in ["MobileTreeCells","LeafLitter"] or _woody(label.trim_prefix("MM_")):
					part.free()
			c.layout = c.layout.filter(func(rec): return not _woody(String(rec.type)))
			cut += c.count - c.layout.size()
			c.count = c.layout.size()
			c.litter_count = 0
			c.litter_mat = null
		gen.add_child(root)
		c.root = root
		for edge in c.drips:
			gen.rain_eaves.append({"owner": root.get_node(NodePath(edge[0])), "a": edge[1], "b": edge[2], "acc": 0.0})
		for node in root.get_children():
			if not node is MultiMeshInstance3D or not String(node.name).begins_with("MM_"):
				continue
			var id := String(node.name).trim_prefix("MM_")
			var far := id.ends_with("_LOD1")
			id = id.trim_suffix("_LOD1")
			if not far and not _woody(id) and gen.catalog.has(id) and not SceneryGenerator.is_plant(id,gen.catalog[id].get("category","")):
				node.add_to_group("rain_receivers")
			if gen.catalog.has(id) and not id.begins_with("tg_"):
				gen.catalog[id]["_mesh_far" if far else "_mesh"] = node.multimesh.mesh
				_catalog_meshes[id] = true
		gen.chunks.append(c)
	if no_trees:
		gen.total_instances -= cut
		print("[no-trees] removed=",cut," remaining=",gen.total_instances," tree_groups=",gen.find_children("MobileTreeCells","",true,false).size())
	gen._pending_catalog_rebuild = false
	gen.set_load_distance(w.object_load_distance)
	gen.update_streaming(w.train_sim.s)
	for id in data.weather.lights:
		var plugin = w.plugins.plugins[id].instance
		_lit_plugins[id] = plugin
		plugin.materials.append_array(data.weather.lights[id])
		plugin.last_hour = -1.0
		plugin.update_lights()
	w.weather.impacts.building_eaves = gen.rain_eaves
	w.birds.bind_scenery(gen)
	if w.pedestrians != null:
		w.pedestrians.rebuild()
	gen.generated.emit(gen.get_stats())
	print("[route] 线路成品就绪：%d 块 / %d 实例 / %d 轨枕 / 草图 %.0f ms" % [
		gen.chunks.size(), gen.total_instances, data.stats.sleepers, w.grass.get_stats().tex_ms])

func _register_weather() -> void:
	var table: Dictionary = data.weather
	for m in table.snow: Factory.register_snow_material(m)
	for m in table.season: Factory.register_season_material(m)
	for m in table.wind: Factory.register_wind_material(m)
	for m in table.mud: Factory.register_mud_material(m)
	Factory._surface_wet_mats.append_array(table.wet)
	for pair in table.dry:
		Factory._wet_surfaces[pair[0]] = pair[1]
	for pair in table.runoff:
		Factory._runoff_tails[pair[0].get_instance_id()] = [weakref(pair[0]), pair[1]]

func release(gen: SceneryGenerator) -> void:
	for id in _lit_plugins:
		for m in data.weather.lights[id]:
			_lit_plugins[id].materials.erase(m)
	for id in _catalog_meshes:
		if gen.catalog.has(id) and not id.begins_with("tg_"):
			gen.catalog[id].erase("_mesh")
			gen.catalog[id].erase("_mesh_far")
	var table: Dictionary = data.weather
	for m in table.snow: Factory.unregister_snow_material(m)
	for m in table.season: Factory.unregister_season_material(m)
	for m in table.wind: Factory.unregister_wind_material(m)
	for m in table.wet: Factory._surface_wet_mats.erase(m)
	for pair in table.dry: Factory._wet_surfaces.erase(pair[0])
	for pair in table.runoff: Factory._runoff_tails.erase(pair[0].get_instance_id())
