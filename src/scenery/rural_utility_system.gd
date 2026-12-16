class_name RuralUtilitySystem
extends Node3D
## 部分乡村/郊野区域电力与路灯：只在部分碎石田道、田埂支路与部分环外出口架设。
## 视觉年代：2000s–2010s 中国乡镇——拔梢混凝土杆、双横担 3+4 线、柱上变压器、
## 杆挂/独立挑臂高压钠灯，少量红灯笼灯；避让城市、农田、建筑、铁路与公路交叉。

const POLE_SPACING_MIN := 27.0
const POLE_SPACING_MAX := 34.0
const LAMP_SPACING_MIN := 42.0
const LAMP_SPACING_MAX := 52.0
const MAX_POLES := 90
const MAX_LAMPS := 30

var utility_root: Node3D
var materials: Dictionary = {}
var light_pool: UtilityLightPool
var last_stats: Dictionary = {}
var _lights: Array = []
var pole_spots: Array = []
var lamp_spots: Array = []
var _night_darkness := 0.0

func _ready() -> void:
	_ensure_nodes()

func _ensure_nodes() -> void:
	if utility_root == null or not is_instance_valid(utility_root):
		utility_root = Node3D.new()
		utility_root.name = "RuralUtilityGeometry"
		add_child(utility_root)
	if light_pool == null or not is_instance_valid(light_pool):
		light_pool = UtilityLightPool.new()
		light_pool.name = "RuralUtilityLights"
		light_pool.pool_size = 7
		add_child(light_pool)
	if materials.is_empty():
		materials = CityUtilityFactory.create_materials()

func clear() -> void:
	if utility_root != null and is_instance_valid(utility_root):
		utility_root.queue_free()
	utility_root = null
	_lights.clear()
	pole_spots.clear()
	lamp_spots.clear()
	last_stats = {}
	if light_pool != null and is_instance_valid(light_pool):
		light_pool.clear_lights()

func update_weather(wet: float, frost: float = 0.0) -> void:
	if materials.is_empty():
		materials = CityUtilityFactory.create_materials()
	CityUtilityFactory.apply_weather(materials, wet, frost)

func update_night(darkness: float, cam_pos: Vector3, active_radius: float = 205.0) -> void:
	_night_darkness = clampf(darkness, 0.0, 1.0)
	if materials.is_empty():
		materials = CityUtilityFactory.create_materials()
	CityUtilityFactory.apply_night(materials, _night_darkness)
	if light_pool != null and is_instance_valid(light_pool):
		light_pool.update_pool(_night_darkness, cam_pos, active_radius)

func get_stats() -> Dictionary:
	return last_stats

func build(track: TrackPath, field: TerrainField, network, city_system, farmland, scenery, seed: int) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	clear()
	_ensure_nodes()
	var stats := {
		"edges": 0, "poles": 0, "poles_concrete": 0, "transformer_poles": 0, "pole_lamps": 0,
		"lamps": 0, "lamps_sodium": 0, "lamps_double": 0, "lamps_yulan": 0, "lamps_lantern": 0,
		"lamps_rural": 0, "wires": 0, "wire_spans": 0, "light_points": 0,
	}
	if field == null or network == null or network.edges.is_empty():
		stats["build_ms"] = Time.get_ticks_msec() - t0
		last_stats = stats
		return stats
	var rng := RandomNumberGenerator.new()
	rng.seed = int(seed) ^ 0x5a17c0de
	var batch := CityBatch.new()
	var pads: Array = scenery.building_pads if scenery != null else []
	var pole_total := 0
	var lamp_total := 0
	var chosen_edges: Array = []
	for ei in network.edges.size():
		var e: Dictionary = network.edges[ei] as Dictionary
		var label := String(e.get("label", ""))
		var surf := String(e.get("surface", "asphalt"))
		var eligible := false
		if surf == "gravel":
			eligible = true
		elif label == "环外出口":
			eligible = _hash_unit(String(e["id"]) + "|exit|" + str(seed)) < 0.55
		if not eligible:
			continue
		if float(e.get("length", 0.0)) < 38.0:
			continue
		chosen_edges.append(ei)
		if chosen_edges.size() >= 14:
			break
	stats["edges"] = chosen_edges.size()
	for ci in chosen_edges.size():
		if pole_total >= MAX_POLES:
			break
		var ei: int = int(chosen_edges[ci])
		var e: Dictionary = network.edges[ei] as Dictionary
		var surf2 := String(e.get("surface", "asphalt"))
		var label2 := String(e.get("label", ""))
		var total_len := float(e.get("length", 0.0))
		var s_start := 5.0
		var s_end := total_len - 5.0
		# 环外出口只在远离城镇的外半段架设，形成“城乡过渡到乡村”的分布。
		if label2 == "环外出口":
			s_start = total_len * 0.48
		if s_end - s_start < 26.0:
			continue
		var half_w := float(e.get("width", 4.2)) * 0.5
		var offset := half_w + 1.05
		var side := _choose_edge_side(ei, network, field, city_system, farmland, pads, s_start, s_end, offset)
		if side == 0.0:
			continue
		var edge_hash := _hash_unit(String(e["id"]) + "|" + str(seed))
		var style_hash := _hash_unit(String(e["id"]) + "|lampstyle|" + str(seed))
		var tf_forced := ci % 3 == 1
		var tf_slot := 0 if (tf_forced or edge_hash < 0.24) else -1
		var edge_lamps := (surf2 == "gravel" and edge_hash < 0.78) or label2 == "环外出口"
		var prev_rec: Dictionary = {}
		var s := s_start + rng.randf_range(0.4, 2.6)
		var local_i := 0
		while s <= s_end and pole_total < MAX_POLES:
			var spot := _spot_on_edge(ei, network, field, s, side, offset)
			if _valid_spot(spot.x, spot.y, 0.8, field, network, city_system, farmland, pads, ei, 9.5):
				var x: float = spot.x
				var z: float = spot.y
				var smp: Dictionary = network.sample_edge_center(ei, s)
				var pxf := _pole_xf(smp, x, z, field)
				var want_tf := local_i == tf_slot and (tf_forced or edge_hash < 0.40)
				var want_clamp := rng.randf() < 0.16 and not want_tf
				var opts := {
					"road_sign": -side, "transformer": want_tf,
					"wood_arm": rng.randf() < 0.20, "clamp_lamp": want_clamp,
				}
				var out := CityUtilityFactory.build_utility_pole(batch, materials, pxf, rng.randf_range(0.0, 100.0), rng, opts, stats)
				pole_spots.append(pxf.origin)
				stats["poles"] = int(stats["poles"]) + 1
				stats["poles_concrete"] = int(stats["poles_concrete"]) + 1
				pole_total += 1
				if out.get("light", null) != null:
					_lights.append(out["light"])
				var rec := {
					"pos": pxf.origin, "anchors": out["anchors"] as Array,
					"edge": int(ei), "side": side,
				}
				if not prev_rec.is_empty() and int(prev_rec["edge"]) == int(ei) and is_equal_approx(float(prev_rec["side"]), side):
					var dist := (prev_rec["pos"] as Vector3).distance_to(pxf.origin)
					if dist <= 46.0:
						var aa: Array = prev_rec["anchors"] as Array
						var bb: Array = out["anchors"] as Array
						var sag := 0.58 + clampf(dist * 0.006, 0.0, 0.24)
						for k in mini(aa.size(), bb.size()):
							CityUtilityFactory.build_wire(batch, materials, aa[k] as Vector3, bb[k] as Vector3, sag, 0.027 if k < 3 else 0.020, 7)
							stats["wires"] = int(stats["wires"]) + 1
						stats["wire_spans"] = int(stats["wire_spans"]) + 1
				prev_rec = rec
				local_i += 1
			s += rng.randf_range(POLE_SPACING_MIN, POLE_SPACING_MAX) * (1.0 if edge_hash > 0.35 else 1.12)
		# 路灯：每条选中乡道稀疏布置 1–2 盏（不同侧，避免与电杆/横担重叠）。
		if edge_lamps and lamp_total < MAX_LAMPS:
			var lamp_side := -side
			var lamp_offset := half_w + 0.82
			var ls := s_start + rng.randf_range(14.0, 24.0)
			while ls <= s_end - 2.0 and lamp_total < MAX_LAMPS:
				var lspot := _spot_on_edge(ei, network, field, ls, lamp_side, lamp_offset)
				var placed := false
				for _try in 3:
					if _valid_spot(lspot.x, lspot.y, 0.7, field, network, city_system, farmland, pads, ei, 8.5):
						placed = true
						break
					ls += 4.5
					if ls > s_end - 2.0:
						break
					lspot = _spot_on_edge(ei, network, field, ls, lamp_side, lamp_offset)
				if placed:
					var lsmp: Dictionary = network.sample_edge_center(ei, ls)
					var lxf := _pole_xf(lsmp, lspot.x, lspot.y, field)
					var style := "sodium_single"
					if label2 == "环外出口" and style_hash < 0.58:
						style = "sodium_double"
					elif label2 == "田埂碎石路" and style_hash > 0.74:
						style = "lantern"
					lamp_spots.append(lxf.origin)
					var lts := CityUtilityFactory.build_street_lamp(batch, materials, lxf, style, rng, stats, {"road_sign": -lamp_side, "rural": true})
					_lights.append_array(lts)
					lamp_total += 1
				ls += rng.randf_range(LAMP_SPACING_MIN, LAMP_SPACING_MAX)
	# 提交到独立根节点，按材质合并成少量网格。
	batch.commit(utility_root, "RuralUtility")
	stats["light_points"] = _lights.size()
	stats["build_ms"] = Time.get_ticks_msec() - t0
	last_stats = stats
	if light_pool != null and is_instance_valid(light_pool):
		light_pool.set_lights(_lights)
		CityUtilityFactory.apply_night(materials, _night_darkness)
	print("[rural/utility] 选中道路 %d 条 | 混凝土杆 %d（变压器 %d / 杆挂灯 %d）| 路灯 %d（钠单臂 %d / 双挑 %d / 灯笼 %d）| 架空线 %d 根 / %d 跨 | 用时 %d ms" % [
		int(stats["edges"]), int(stats["poles_concrete"]), int(stats.get("transformer_poles", 0)), int(stats.get("pole_lamps", 0)),
		int(stats["lamps"]), int(stats.get("lamps_sodium", 0)) - int(stats.get("lamps_double", 0)), int(stats.get("lamps_double", 0)), int(stats.get("lamps_lantern", 0)),
		int(stats["wires"]), int(stats["wire_spans"]), int(stats["build_ms"])])
	return stats

func _hash_unit(text: String) -> float:
	return float(int(hash(text) & 0x7fffffff) % 10000) / 10000.0

func _spot_on_edge(ei: int, network, field: TerrainField, s: float, side: float, offset: float) -> Vector2:
	var smp: Dictionary = network.sample_edge_center(ei, s)
	var p: Vector3 = smp["pos"] as Vector3
	var tg: Vector3 = smp["tangent"] as Vector3
	var n := Vector2(-tg.z, tg.x)
	if n.length_squared() < 1e-6:
		n = Vector2.RIGHT
	else:
		n = n.normalized()
	return Vector2(p.x, p.z) + n * side * offset

func _pole_xf(smp: Dictionary, x: float, z: float, field: TerrainField) -> Transform3D:
	var tg: Vector3 = smp["tangent"] as Vector3
	var xa := Vector3(tg.x, 0.0, tg.z)
	if xa.length_squared() < 1e-6:
		xa = Vector3.RIGHT
	xa = xa.normalized()
	var za := xa.cross(Vector3.UP).normalized()
	return Transform3D(Basis(xa, Vector3.UP, za), Vector3(x, field.height_at(x, z) + 0.02, z))

func _choose_edge_side(ei: int, network, field: TerrainField, city_system, farmland, pads: Array, s_start: float, s_end: float, offset: float) -> float:
	var smp: Dictionary = network.sample_edge_center(ei, (s_start + s_end) * 0.5)
	var tg: Vector3 = smp["tangent"] as Vector3
	var n := Vector2(-tg.z, tg.x)
	if n.length_squared() < 1e-6:
		n = Vector2.RIGHT
	n = n.normalized()
	var best_side := 0.0
	var best_score := -1
	for sd in [-1.0, 1.0]:
		var score := 0
		var s := s_start + 3.0
		while s < s_end - 2.0:
			var sm2: Dictionary = network.sample_edge_center(ei, s)
			var p2: Vector3 = sm2["pos"] as Vector3
			var sp := Vector2(p2.x, p2.z) + n * float(sd) * offset
			if _valid_spot(sp.x, sp.y, 0.5, field, network, city_system, farmland, pads, ei, 9.0):
				score += 1
			s += 6.0
		if score > best_score:
			best_score = score
			best_side = float(sd)
	if best_score <= 0:
		return 0.0
	return best_side

func _valid_spot(x: float, z: float, clearance: float, field: TerrainField, network, city_system, farmland, pads: Array, skip_ei: int, track_clear: float) -> bool:
	if not field.in_bounds(x, z, 2.0):
		return false
	if field.distance_to_track(x, z) < track_clear:
		return false
	if city_system != null and is_instance_valid(city_system) and city_system.contains(x, z, 2.0 + clearance):
		return false
	if farmland != null and is_instance_valid(farmland) and farmland.block_scenery_at(x, z, clearance):
		return false
	if network.underpass_structure_at(x, z, 2.0 + clearance):
		return false
	if not _pads_clear(x, z, pads, 1.3 + clearance):
		return false
	if _near_other_road(network, skip_ei, x, z, 1.8 + clearance):
		return false
	return true

func _pads_clear(x: float, z: float, pads: Array, margin: float) -> bool:
	for raw in pads:
		if not (raw is Dictionary):
			continue
		var pd: Dictionary = raw as Dictionary
		var dx := x - float(pd.get("x", 0.0))
		var dz := z - float(pd.get("z", 0.0))
		var r := float(pd.get("radius", 3.5)) + margin
		if dx * dx + dz * dz < r * r:
			return false
	return true

func _near_other_road(network, skip_ei: int, x: float, z: float, margin: float) -> bool:
	for oi in network.edges.size():
		if int(oi) == skip_ei:
			continue
		var oe: Dictionary = network.edges[int(oi)] as Dictionary
		var rr := float(oe.get("width", 5.0)) * 0.5 + margin
		var rr2 := rr * rr
		var c2: PackedVector2Array = oe.get("center2d", PackedVector2Array()) as PackedVector2Array
		for p in c2:
			if absf(p.x - x) > rr or absf(p.y - z) > rr:
				continue
			var dx := p.x - x
			var dz := p.y - z
			if dx * dx + dz * dz < rr2:
				return true
	return false


