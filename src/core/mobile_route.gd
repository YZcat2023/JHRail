extends RefCounted
## The stock mobile route contains no player state. Only the live simulation,
## editing tools and weather bindings are constructed by the phone.
const PATH := "res://assets/mobile_routes/jinghu_2000.res"
## 桌面成品单独烘一份：桌面默认参数（含农田、房屋密度 1.0）与手机演示档不同，
## 混用会在 bind_scenery 里被判成「自定义密度」从而整套重建（用户 2026-12-28）。
const DESKTOP_PATH := "res://assets/mobile_routes/jinghu_2000_pc.res"
const Factory = preload("res://src/core/prop_mesh_factory.gd")
var data: Dictionary
var _catalog_meshes := {}
var _lit_plugins := {}

static func applies(host, id: String, seed_value: int) -> bool:
	# 规则（用户 2026-12-28，当晚再次强调「永远禁止重新生成」）：世界只许从线路成品装配。
	# 桌面端不再依赖 --baked-route 手动参数，默认就按桌面档读 jinghu_2000_pc.res。
	# 早期版本要求「没有线路存档文档」，用户存一次档后就永久退回 50 秒重建；存档只影响编辑态参数。
	var ok: bool = id == "jinghu_2000" \
		and JHCatalog.route_for_seed(seed_value) == id and not host.args.has("terrain-seed")
	if not ok:
		print("[route] 该线路没有成品文件，禁止现场生成：id=%s seed=%d(%s) terrain_seed_arg=%s" % [
			id, seed_value, JHCatalog.route_for_seed(seed_value), host.args.has("terrain-seed")])
	return ok

func read_route(seed_value: int, desktop: bool = false) -> bool:
	var start := Time.get_ticks_msec()
	# Per-world mutable materials and masks must not leak into a later session.
	var res := ResourceLoader.load(DESKTOP_PATH if desktop else PATH, "Resource", ResourceLoader.CACHE_MODE_IGNORE)
	if res == null or not res.has_meta("route"):
		return false
	data = res.get_meta("route")
	print("[route] 读取京沪成品 %d ms" % (Time.get_ticks_msec() - start))
	return data.get("version") == 1 and data.get("id") == "jinghu_2000" \
		and data.get("profile", "mobile") == ("desktop" if desktop else "mobile") and data.has("rail") \
		and data.track.seed_value == seed_value and data.field.version == data.field._baked_version \
		and data.field._grid_h.size() == TerrainField.COLS * TerrainField.ROWS and not data.chunks.is_empty()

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
	ground.mesh_instance = data.ground.instantiate()
	ground.add_child(ground.mesh_instance)
	ground._arrays = ground.mesh_instance.mesh.surface_get_arrays(0)
	ground._verts = ground._arrays[Mesh.ARRAY_VERTEX]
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
	w.track_nodes = {"root": data.rail.instantiate(), "materials": data.finish, "stats": data.stats}
	w.add_child(w.track_nodes.root)
	if w.mobile_render and OS.has_feature("jh_rail_cells"):
		var draw := preload("res://src/core/mobile_rail_draw.gd").new()
		w.track_nodes.root.add_child(draw)
		draw.mount(w.track_nodes.root,ground)
	w.tunnels = data.tunnels.instantiate()
	w.add_child(w.tunnels)
	w._ensure_city_system()
	var roads := RoadSystem.new()
	roads.name = "Roads"
	_restore(roads, data.roads)
	roads.network = RoadNetwork.new()
	_restore(roads.network, data.network)
	roads.network._field = field
	roads.road_root = data.road_mesh.instantiate()
	roads.add_child(roads.road_root)
	roads.register_rain_surfaces()
	roads.underpass_root = roads.road_root.get_node(data.underpass)
	w.road_system = roads
	w.add_child(roads)
	roads.built = true

	var utilities := RuralUtilitySystem.new()
	utilities.name = "RuralUtilities"
	_restore(utilities, data.utilities)
	utilities.utility_root = data.utility_mesh.instantiate()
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

func bind_scenery(w) -> void:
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
			if gen.catalog.has(id):
				gen.catalog[id]["_mesh_far" if far else "_mesh"] = node.multimesh.mesh
				_catalog_meshes[id] = true
		gen.chunks.append(c)
	gen._pending_catalog_rebuild = false
	if w.mobile_render and OS.has_feature("jh_rail_cells"):
		for chunk in gen.chunks:
			preload("res://src/core/mobile_rail_draw.gd").trees(chunk.root,w.object_load_distance)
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
	print("[route] 京沪成品就绪：%d 块 / %d 实例 / %d 轨枕 / 草图 %.0f ms" % [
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
		if gen.catalog.has(id):
			gen.catalog[id].erase("_mesh")
			gen.catalog[id].erase("_mesh_far")
	var table: Dictionary = data.weather
	for m in table.snow: Factory.unregister_snow_material(m)
	for m in table.season: Factory.unregister_season_material(m)
	for m in table.wind: Factory.unregister_wind_material(m)
	for m in table.wet: Factory._surface_wet_mats.erase(m)
	for pair in table.dry: Factory._wet_surfaces.erase(pair[0])
	for pair in table.runoff: Factory._runoff_tails.erase(pair[0].get_instance_id())
