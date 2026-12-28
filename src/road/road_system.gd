class_name RoadSystem
extends Node3D
## JHRail 公路系统总成：路网 + PBR 路面网格 + 标线/路肩/示廓桩/断头路挡板 + 公路交通。

var network: RoadNetwork
var traffic: RoadTrafficSystem
var library: RoadVehicleLibrary
var materials: Dictionary = {}
var concrete_materials: Dictionary = {}
var snow_pass_asphalt: ShaderMaterial
var snow_pass_gravel: ShaderMaterial
var road_root: Node3D
var underpass_root: Node3D
var traffic_root: Node3D
var built := false
var last_build_stats: Dictionary = {}

func setup(field: TerrainField, target_vehicles: int = 34, p_seed: int = 20261216, build_traffic: bool = true) -> void:
	var t0 := Time.get_ticks_msec()
	_clear_built()
	road_root = Node3D.new()
	road_root.name = "RoadGeometry"
	add_child(road_root)
	network = RoadNetwork.new()
	network.build_demo(field.track)
	network.finalize(field)
	materials = RoadSurfaceFactory.create_materials()
	var snow_tex: Texture2D = null
	var snow_path := "res://assets/textures/terrain/snow_ground_Diffuse_2k.jpg"
	if ResourceLoader.exists(snow_path):
		snow_tex = load(snow_path) as Texture2D
	snow_pass_asphalt = RoadSurfaceFactory.apply_snow_pass(materials["asphalt"], 0.93, snow_tex)
	snow_pass_gravel = RoadSurfaceFactory.apply_snow_pass(materials["gravel"], 0.84, snow_tex)
	var meshes := RoadMeshBuilder.build_meshes(network)
	var names := {"asphalt": "AsphaltRoads", "gravel": "GravelRoadsAndShoulders", "mark": "LaneMarkings"}
	names["bank"] = "RoadEmbankments"
	for key in ["asphalt", "gravel", "mark", "bank"]:
		var mesh: Mesh = meshes.get(key)
		if mesh == null:
			continue
		var mat_key: String = "markings" if key == "mark" else key
		if key == "bank":
			mat_key = "gravel"
		var mi := MeshInstance3D.new()
		mi.name = names[key]
		mi.mesh = mesh
		mi.material_override = materials[mat_key]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		road_root.add_child(mi)
	road_root.add_child(RoadMeshBuilder.build_roadside_posts(network))
	_add_dead_end_barriers()
	concrete_materials = ConcreteSurfaceFactory.create_materials()
	underpass_root = RoadUnderpassBuilder.build_all(network, concrete_materials)
	road_root.add_child(underpass_root)
	register_rain_surfaces()
	start_traffic(target_vehicles if build_traffic else 0, p_seed)
	built = true
	last_build_stats = get_stats()
	last_build_stats["build_ms"] = Time.get_ticks_msec() - t0
	print("[road] 路网 %d 节点 / %d 边 / %d 车道 / %d 断头路 / %d 座铁路下穿框架桥 | 沥青 %.0f m / 碎石 %.0f m | 车辆 %d 辆（素材 %d，回退可用）| 用时 %.0f ms" % [
		int(last_build_stats["network"]["nodes"]), int(last_build_stats["network"]["edges"]), int(last_build_stats["network"]["lanes"]),
		int(last_build_stats["network"]["dead_ends"]), int(last_build_stats["network"]["underpasses"]),
		float(last_build_stats["network"]["asphalt_m"]), float(last_build_stats["network"]["gravel_m"]),
		target_vehicles, library.entry_count(), float(last_build_stats["build_ms"])])

func register_rain_surfaces() -> void:
	# 现场路网与烘焙线路走同一入口，按材质而非道路节点名登记。
	for node in road_root.get_children():
		if node is MeshInstance3D and node.material_override != null \
				and node.material_override in [materials.get("asphalt"),materials.get("gravel")]:
			node.add_to_group("rain_receivers")
	if snow_pass_gravel != null and snow_pass_gravel.next_pass is ShaderMaterial:
		snow_pass_gravel.next_pass.set_shader_parameter("porous_ground",true)

func start_traffic(target_vehicles: int, p_seed: int) -> void:
	library = RoadVehicleLibrary.new()
	library.load_catalog()
	if target_vehicles > 0:
		traffic = RoadTrafficSystem.new()
		traffic.name = "Traffic"
		add_child(traffic)
		traffic.setup(network, library, target_vehicles, p_seed)
		traffic_root = traffic

func _clear_built() -> void:
	if road_root != null and is_instance_valid(road_root):
		road_root.queue_free()
	road_root = null
	if traffic != null and is_instance_valid(traffic):
		traffic.queue_free()
	traffic = null
	traffic_root = null
	network = null
	materials.clear()
	concrete_materials.clear()
	underpass_root = null
	snow_pass_asphalt = null
	snow_pass_gravel = null
	built = false

func _add_dead_end_barriers() -> void:
	var root := Node3D.new()
	root.name = "DeadEndBarriers"
	road_root.add_child(root)
	for nid in network.nodes.keys():
		var id := String(nid)
		if not network.is_dead_end_node(id):
			continue
		var incident: Array = network.nodes[id]["edges"] as Array
		if incident.is_empty():
			continue
		var ei := int(incident[0])
		var e: Dictionary = network.edges[ei]
		var at_b := String(e["b"]) == id
		var s := float(e["length"]) - 1.2 if at_b else 1.2
		var sm := network.sample_edge_center(ei, s)
		var tan: Vector3 = sm["tangent"] as Vector3
		if not at_b:
			tan = -tan
		var barrier := RoadMeshBuilder.build_dead_end_barrier(float(e["width"]))
		barrier.name = "Barrier_" + id
		barrier.transform = Transform3D(Basis.looking_at(tan.normalized(), Vector3.UP), sm["pos"] as Vector3)
		root.add_child(barrier)

func update_weather(wet: float, frost: float = 0.0) -> void:
	if materials.is_empty():
		return
	RoadSurfaceFactory.apply_weather(materials, wet, frost)
	if not concrete_materials.is_empty():
		ConcreteSurfaceFactory.apply_weather(concrete_materials, wet, frost)

func traffic_block_at(x: float, z: float, clearance: float = 0.0) -> bool:
	return network != null and built and network.blocks_scenery(x, z, clearance)

func grass_mask_at(x: float, z: float) -> float:
	if network == null or not built:
		return 1.0
	return network.grass_mask_at(x, z)

func reset_traffic(prewarm_seconds: float = 10.0) -> void:
	if traffic != null:
		traffic.reset_traffic(prewarm_seconds)

func set_traffic_enabled(on: bool) -> void:
	if traffic != null:
		traffic.frozen = not on

func get_stats() -> Dictionary:
	var ns: Dictionary = network.get_stats() if network != null else {}
	var ts: Dictionary = traffic.get_stats() if traffic != null else {}
	var cat: Dictionary = library.catalog_summary() if library != null else {}
	return {
		"network": ns, "traffic": ts, "catalog": cat,
		"underpasses": network.underpasses.size() if network != null else 0,
		"has_pbr": bool(materials.get("has_asphalt_textures", false)) and bool(materials.get("has_gravel_textures", false)),
		"has_concrete_pbr": bool(concrete_materials.get("has_textures", false)),
	}
