class_name PedestrianSystem
extends Node3D
## 2000 年代东亚行人库运行时：MakeHuman hm08 (MPFB2) 生成的 13 个行人变体。
## 刷新点：城市人行道 / 店前 / 工地门口、老站台/站房/站牌、millennium 与 old_flats 建筑外围。
## 省资源做法：26 个对象池槽位；只给镜头 95m 内的刷新点实例化 GLB，130m 外回收。

const CATALOG_PATH := "res://assets/models/pedestrians/catalog.json"
const MODEL_DIR := "res://assets/models/pedestrians/"
const DEFAULT_AGENTS := 26
const SPAWN_RADIUS := 95.0
const RELEASE_RADIUS := 130.0
const RETARGET_DISTANCE := 22.0
const SIDEWALK_Y_OFFSET := CityPavingBuilder.TILE_Y + 0.017
const GROUND_OFFSET := 0.055
const STATION_FLOOR_OFFSET := 0.017

const W_CITY_OLD := {"migrant": 0.33, "traveler": 0.27, "elder": 0.19, "office": 0.18, "worker": 0.03}
const W_CITY_SHOP := {"migrant": 0.26, "traveler": 0.28, "elder": 0.22, "office": 0.22, "worker": 0.02}
const W_CITY_SITE := {"worker": 0.52, "migrant": 0.38, "traveler": 0.05, "elder": 0.05}
const W_STATION := {"traveler": 0.39, "migrant": 0.33, "elder": 0.18, "office": 0.10}
const W_STATION_YARD := {"traveler": 0.28, "migrant": 0.42, "elder": 0.20, "office": 0.10}
const W_STATION_WORK := {"worker": 0.38, "migrant": 0.37, "traveler": 0.18, "elder": 0.07}
const W_LANDMARK := {"migrant": 0.34, "traveler": 0.22, "elder": 0.22, "office": 0.17, "worker": 0.05}

const ROLE_SPEED := {"migrant": 0.94, "worker": 0.98, "traveler": 1.0, "office": 1.12, "elder": 0.74}

const BONE_ALIASES := {
	"spine_01": ["spine_01", "spine1", "spine01"],
	"spine_02": ["spine_02", "spine2", "spine02"],
	"spine_03": ["spine_03", "spine3", "spine03"],
	"neck_01": ["neck_01", "neck1", "neck"],
	"head": ["head"],
	"thigh_l": ["thigh_l", "upperleg_l", "thigh_l_01"],
	"calf_l": ["calf_l", "lowerleg_l", "shin_l"],
	"foot_l": ["foot_l"],
	"thigh_r": ["thigh_r", "upperleg_r", "thigh_r_01"],
	"calf_r": ["calf_r", "lowerleg_r", "shin_r"],
	"foot_r": ["foot_r"],
	"upperarm_l": ["upperarm_l", "upperarm_l_01"],
	"lowerarm_l": ["lowerarm_l", "lowerarm_l_01", "forearm_l"],
	"upperarm_r": ["upperarm_r", "upperarm_r_01"],
	"lowerarm_r": ["lowerarm_r", "lowerarm_r_01", "forearm_r"],
}

var field: TerrainField
var city_system: CitySystem
var scenery: SceneryGenerator
var seed_value := 1
var max_agents := DEFAULT_AGENTS
var enabled := true

var _rng := RandomNumberGenerator.new()
var _catalog: Array = []
var _by_id: Dictionary = {}
var _variants_by_role: Dictionary = {}
var _scenes: Dictionary = {}
var _candidates: Array = []
var _assigned_counts: Array = []
var _slot_t: Array = []
var _agents: Array = []
var _agents_root: Node3D
var _variant_cursor: Dictionary = {}
var _last_focus := Vector3(INF, INF, INF)
var _initialized := false
var _spawned_total := 0
var _released_total := 0
var _material_bases: Dictionary = {}
var _weather_wet := 0.0
var _weather_snow := 0.0
var _weather_frost := 0.0
var _weather_cache := Vector3(-99.0, -99.0, -99.0)
var _stats_logged := false

func setup(p_field: TerrainField, p_city: CitySystem, p_scenery: SceneryGenerator, p_seed: int = 1, p_count: int = DEFAULT_AGENTS) -> void:
	field = p_field
	city_system = p_city
	scenery = p_scenery
	seed_value = maxi(1, int(p_seed) & 0x7fffffff)
	max_agents = clampi(p_count, 1, 48)
	_load_catalog()
	rebuild()

func _exit_tree() -> void:
	_free_pool()

func set_enabled(p_enabled: bool) -> void:
	enabled = p_enabled
	if _agents_root != null and is_instance_valid(_agents_root):
		_agents_root.visible = enabled

func _load_catalog() -> void:
	_catalog.clear()
	_by_id.clear()
	_variants_by_role.clear()
	_scenes.clear()
	if not FileAccess.file_exists(CATALOG_PATH):
		push_warning("[pedestrians] 缺少目录: " + CATALOG_PATH)
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if not (parsed is Dictionary):
		push_warning("[pedestrians] 目录 JSON 解析失败")
		return
	var vars: Variant = (parsed as Dictionary).get("variants", [])
	if not (vars is Array):
		return
	for raw in (vars as Array):
		if not (raw is Dictionary):
			continue
		var d: Dictionary = (raw as Dictionary).duplicate(true)
		var id := String(d.get("id", ""))
		if id == "" or String(d.get("file", "")) == "":
			continue
		_catalog.append(d)
		_by_id[id] = d
		var role := String(d.get("role", "migrant"))
		if not _variants_by_role.has(role):
			_variants_by_role[role] = []
		(_variants_by_role[role] as Array).append(d)
		_variant_cursor[role] = rng_seed_for_role(role)

func rng_seed_for_role(role: String) -> int:
	return int(hash("%d|ped-role|%s" % [seed_value, role]) & 0x7fffffff)

func rebuild() -> void:
	_collect_candidates()
	_reset_agents()
	_initialized = false
	_last_focus = Vector3(INF, INF, INF)
	_stats_logged = false
	_spawned_total = 0
	_released_total = 0
	_apply_weather_now()

func _free_pool() -> void:
	for ag in _agents:
		var inst: Node = ag.get("instance", null)
		if inst != null and is_instance_valid(inst):
			if inst.get_parent() != null:
				inst.get_parent().remove_child(inst)
			inst.free()
		var w: Node = ag.get("wrapper", null)
		if w != null and is_instance_valid(w):
			if w.get_parent() != null:
				w.get_parent().remove_child(w)
			w.free()
	_agents.clear()
	_assigned_counts.clear()
	_slot_t.clear()
	if _agents_root != null and is_instance_valid(_agents_root):
		if _agents_root.get_parent() != null:
			_agents_root.get_parent().remove_child(_agents_root)
		_agents_root.free()
	_agents_root = null

func _reset_agents() -> void:
	_free_pool()
	_agents_root = Node3D.new()
	_agents_root.name = "PedestrianAgents"
	_agents_root.visible = enabled
	add_child(_agents_root)
	_rng.seed = hash("%d|ped-build|%d" % [seed_value, _candidates.size()])
	_assigned_counts.resize(_candidates.size())
	for i in _candidates.size():
		_assigned_counts[i] = 0
		_slot_t.append(_rng.randf())
	for i in max_agents:
		var wrapper := Node3D.new()
		wrapper.name = "Pedestrian_%02d" % i
		wrapper.visible = false
		_agents_root.add_child(wrapper)
		_agents.append({
			"wrapper": wrapper, "instance": null, "skeleton": null, "bones": {}, "rest_q": {},
			"active": false, "candidate": -1, "kind": "", "role": "", "variant": "", "label": "",
			"carry": "", "speed": 1.0, "phase": 0.0, "clock": 0.0, "yaw": 0.0, "base_yaw": 0.0,
			"lane": 0.0, "dir_sign": 1.0, "t": 0.0, "heavy": false, "source": "",
		})

func _collect_candidates() -> void:
	_candidates.clear()
	_rng.seed = hash("%d|ped-candidates" % seed_value)
	_collect_city_candidates()
	_collect_scenery_candidates()

func _add_route(a: Vector3, b: Vector3, ground_off: float, cap: int, weights: Dictionary, source: String, lane_half: float = 0.5) -> void:
	var flat := b - a
	flat.y = 0.0
	var length := flat.length()
	if length < 2.0:
		return
	var dir := flat / length
	var lateral := Vector3(-dir.z, 0.0, dir.x)
	var idx := _candidates.size()
	_candidates.append({
		"kind": "route", "a": a, "b": b, "mid": (a + b) * 0.5, "dir": dir, "lateral": lateral,
		"length": length, "ground_off": ground_off, "lane_half": lane_half, "cap": maxi(1, cap),
		"weights": weights, "source": source,
	})
	_slot_t.append(_rng.randf())
	if idx >= _assigned_counts.size():
		_assigned_counts.append(0)

func _add_stand(pos: Vector3, facing: Vector3, weights: Dictionary, source: String) -> void:
	var f := facing
	f.y = 0.0
	if f.length_squared() < 0.001:
		f = Vector3.FORWARD
	f = f.normalized()
	_candidates.append({
		"kind": "stand", "pos": pos, "mid": pos, "facing": f, "ground_off": -999.0,
		"cap": 1, "weights": weights, "source": source,
	})
	if _candidates.size() > _assigned_counts.size():
		_assigned_counts.append(0)

func _collect_city_candidates() -> void:
	if city_system == null or not is_instance_valid(city_system) or field == null:
		return
	for raw_plan in city_system._plans:
		if not (raw_plan is Dictionary):
			continue
		var plan: Dictionary = raw_plan as Dictionary
		if not bool(plan.get("has_sidewalk", false)):
			continue
		var xf: Dictionary = plan.get("xf", {}) as Dictionary
		if xf.is_empty():
			continue
		var u0 := float(plan.get("u0", 0.0))
		var u1 := float(plan.get("u1", 0.0))
		if u1 - u0 < 4.0:
			continue
		var area_raw: Variant = plan.get("area", {})
		var style := String((area_raw as Dictionary).get("style", "auto")) if area_raw is Dictionary else "auto"
		var street_w: Dictionary = W_CITY_SITE if style == "construction" else W_CITY_OLD
		var v_walk := (CityPavingBuilder.SIDEWALK_IN + CityPavingBuilder.SIDEWALK_OUT) * 0.5
		var ua := u0 + 2.2
		var ub := u1 - 2.2
		if ub - ua >= 4.0:
			for sd in [-1.0, 1.0]:
				var side: float = float(sd)
				var v := side * v_walk
				var a := CityLayout.to_world3(xf, ua, v, 0.0)
				var b := CityLayout.to_world3(xf, ub, v, 0.0)
				var cap := clampi(int(ceil((ub - ua) / 17.0)), 1, 3)
				_add_route(a, b, SIDEWALK_Y_OFFSET, cap, street_w, "city_sidewalk", 0.52)
		# 临街商铺门口：有人停步看货、歇脚或刚买完东西。
		for braw in (plan.get("buildings", []) as Array):
			if not (braw is Dictionary):
				continue
			var bd: Dictionary = braw as Dictionary
			var side := float(bd.get("side", 1.0))
			var bu0 := float(bd.get("u0", ua))
			var bu1 := float(bd.get("u1", ub))
			var bu := (bu0 + bu1) * 0.5 + _rng.randf_range(-0.7, 0.7)
			var bv := side * (CitySystem.BUILDING_FRONT - 0.72)
			var w := CityLayout.to_world(xf, bu, bv)
			if not field.in_bounds(w.x, w.y, 0.5):
				continue
			var gy := field.height_at(w.x, w.y) + SIDEWALK_Y_OFFSET
			var facing := CityLayout.perp3(xf) * (-side)
			_add_stand(Vector3(w.x, gy, w.y), facing, W_CITY_SHOP, "city_storefront")
		# 工地门口：工人/民工蹲守或等活。
		for sraw in (plan.get("sites", []) as Array):
			if not (sraw is Dictionary):
				continue
			var site: Dictionary = sraw as Dictionary
			if not bool(site.get("gate", false)):
				continue
			var side := float(site.get("side", 1.0))
			var su0 := float(site.get("u0", ua))
			var su1 := float(site.get("u1", ub))
			var sv := side * (CitySystem.BUILDING_FRONT - 0.66)
			for uu in [su0 + 1.35, su1 - 1.35]:
				var w := CityLayout.to_world(xf, float(uu) + _rng.randf_range(-0.25, 0.25), sv)
				if not field.in_bounds(w.x, w.y, 0.5):
					continue
				var gy := field.height_at(w.x, w.y) + SIDEWALK_Y_OFFSET
				var facing := CityLayout.perp3(xf) * side
				_add_stand(Vector3(w.x, gy, w.y), facing, W_CITY_SITE, "city_site_gate")

func _collect_scenery_candidates() -> void:
	if scenery == null or not is_instance_valid(scenery) or field == null:
		return
	var blocks: Array = []
	for ch in scenery.chunks:
		if not (ch is Dictionary):
			continue
		for iraw in ((ch as Dictionary).get("layout", []) as Array):
			if not (iraw is Dictionary):
				continue
			var item: Dictionary = iraw as Dictionary
			var t := String(item.get("type", ""))
			if not _is_landmark_type(t) and not t.begins_with("old_station_"):
				continue
			var xf := item.get("transform", Transform3D.IDENTITY) as Transform3D
			if _is_landmark_type(t):
				blocks.append({"type": t, "xf": xf, "aabb": _scenery_aabb(t)})
	# 再把 all building（含农房）纳入避让，防止行人锚点落到别人屋里。
	for ch in scenery.chunks:
		if not (ch is Dictionary):
			continue
		for iraw in ((ch as Dictionary).get("layout", []) as Array):
			if not (iraw is Dictionary):
				continue
			var item: Dictionary = iraw as Dictionary
			var t := String(item.get("type", ""))
			if _is_landmark_type(t) or t.begins_with("old_station_"):
				continue
			if not scenery.catalog.has(t):
				continue
			var ce: Dictionary = scenery.catalog[t] as Dictionary
			if String(ce.get("category", "")) != "building":
				continue
			blocks.append({"type": t, "xf": item.get("transform", Transform3D.IDENTITY) as Transform3D, "aabb": _scenery_aabb(t)})
	blocks = blocks.filter(func(x: Variant) -> bool: return x is Dictionary and (x as Dictionary).get("aabb", null) != null)
	for ch in scenery.chunks:
		if not (ch is Dictionary):
			continue
		for iraw in ((ch as Dictionary).get("layout", []) as Array):
			if not (iraw is Dictionary):
				continue
			var item: Dictionary = iraw as Dictionary
			var t := String(item.get("type", ""))
			var xf := item.get("transform", Transform3D.IDENTITY) as Transform3D
			if t.begins_with("old_station_"):
				_collect_station_candidates(t, xf)
			elif _is_landmark_type(t):
				_collect_landmark_candidates(t, xf, blocks)

func _is_landmark_type(t: String) -> bool:
	return t.begins_with("mill_") or t.begins_with("old_flat_")

func _scenery_aabb(t: String) -> Variant:
	if scenery == null or not scenery.catalog.has(t):
		return null
	var entry: Dictionary = scenery.catalog[t] as Dictionary
	var mesh = entry.get("_mesh", null)
	if not (mesh is Mesh):
		return null
	return (mesh as Mesh).get_aabb()

func _station_local(xf: Transform3D, lx: float, ly: float, lz: float) -> Vector3:
	return xf * Vector3(lx, ly, lz)

func _station_dir(xf: Transform3D, lx: float, ly: float, lz: float) -> Vector3:
	var d := xf.basis * Vector3(lx, ly, lz)
	d.y = 0.0
	return d.normalized()

func _collect_station_candidates(t: String, xf: Transform3D) -> void:
	var floor_y := 0.495 + STATION_FLOOR_OFFSET
	match t:
		"old_station_yard":
			_add_route(
				_station_local(xf, -17.2, floor_y, 1.50), _station_local(xf, 16.2, floor_y, 1.50), -999.0, 4,
				W_STATION_YARD, "station_yard", 0.56)
			for lx in [-13.2, -9.2, -5.2, -1.2, 2.8]:
				var p := _station_local(xf, lx + _rng.randf_range(-0.35, 0.35), floor_y, -1.02)
				_add_stand(p, _station_dir(xf, 0.0, 0.0, -1.0), W_STATION, "station_yard_canopy")
		"old_station_deck":
			_add_route(
				_station_local(xf, -2.30, floor_y, 0.86), _station_local(xf, 2.30, floor_y, 0.86), -999.0, 2,
				W_STATION, "station_deck", 0.25)
			for lx in [-1.55, 1.45]:
				var p := _station_local(xf, lx + _rng.randf_range(-0.3, 0.3), floor_y, 1.92)
				_add_stand(p, _station_dir(xf, 0.0, 0.0, 1.0), W_STATION, "station_deck")
		"old_station_hall":
			var hall_y := 0.045
			_add_route(
				_station_local(xf, -9.4, hall_y, 4.55), _station_local(xf, 9.4, hall_y, 4.55), -999.0, 3,
				W_STATION, "station_hall_front", 0.36)
			for lx in [-6.2, -2.1, 2.3, 6.0]:
				var p := _station_local(xf, lx + _rng.randf_range(-0.35, 0.35), 0.04, 3.34)
				_add_stand(p, _station_dir(xf, 0.0, 0.0, -1.0), W_STATION, "station_hall_front")
		"old_station_hut":
			_add_stand(_station_local(xf, 0.15, 0.04, 2.55), _station_dir(xf, 0.0, 0.0, -1.0), W_STATION_WORK, "station_hut")
		"old_station_board":
			_add_stand(_station_local(xf, 0.10, 0.04, 0.92), _station_dir(xf, 0.0, 0.0, -1.0), W_STATION, "station_board")

func _collect_landmark_candidates(t: String, xf: Transform3D, blocks: Array) -> void:
	var ab_v: Variant = _scenery_aabb(t)
	if not (ab_v is AABB):
		return
	var ab: AABB = ab_v as AABB
	var center := ab.get_center()
	var half := ab.size * 0.5
	var faces_x := half.z >= half.x
	var s0 := 1.0 if _rng.randf() < 0.5 else -1.0
	for sign in [s0, -s0]:
		var stand_l: Vector3
		var route0_l: Vector3
		var route1_l: Vector3
		var face_l: Vector3
		if faces_x:
			var sz := maxf(0.0, half.z - 2.2)
			stand_l = Vector3(center.x + sign * (half.x + 1.45), 0.0, center.z + _rng.randf_range(-sz, sz))
			route0_l = Vector3(center.x + sign * (half.x + 2.35), 0.0, center.z - maxf(0.0, half.z - 1.0))
			route1_l = Vector3(center.x + sign * (half.x + 2.35), 0.0, center.z + maxf(0.0, half.z - 1.0))
			face_l = Vector3(-sign, 0.0, 0.0)
		else:
			var sx := maxf(0.0, half.x - 2.2)
			stand_l = Vector3(center.x + _rng.randf_range(-sx, sx), 0.0, center.z + sign * (half.z + 1.45))
			route0_l = Vector3(center.x - maxf(0.0, half.x - 1.0), 0.0, center.z + sign * (half.z + 2.35))
			route1_l = Vector3(center.x + maxf(0.0, half.x - 1.0), 0.0, center.z + sign * (half.z + 2.35))
			face_l = Vector3(0.0, 0.0, -sign)
		var stand_w: Vector3 = xf * stand_l
		if not _valid_landmark_spot(stand_w, blocks):
			continue
		stand_w.y = field.height_at(stand_w.x, stand_w.z) + GROUND_OFFSET
		_add_stand(stand_w, _station_dir(xf, face_l.x, 0.0, face_l.z), W_LANDMARK, "landmark_front")
		var rw0: Vector3 = xf * route0_l
		var rw1: Vector3 = xf * route1_l
		if _valid_landmark_route(rw0, rw1, blocks):
			rw0.y = field.height_at(rw0.x, rw0.z) + GROUND_OFFSET
			rw1.y = field.height_at(rw1.x, rw1.z) + GROUND_OFFSET
			var length := Vector2(rw1.x - rw0.x, rw1.z - rw0.z).length()
			_add_route(rw0, rw1, GROUND_OFFSET, clampi(int(ceil(length / 18.0)), 1, 3), W_LANDMARK, "landmark_side", 0.45)
		break

func _valid_landmark_spot(w: Vector3, blocks: Array) -> bool:
	if not field.in_bounds(w.x, w.z, 1.2):
		return false
	if field.distance_to_track(w.x, w.z) < 6.0:
		return false
	if field.slope_at(w.x, w.z) > 0.38:
		return false
	return not _blocked_by_buildings(w.x, w.z, blocks, 0.72)

func _valid_landmark_route(a: Vector3, b: Vector3, blocks: Array) -> bool:
	if Vector2(b.x - a.x, b.z - a.z).length() < 5.0:
		return false
	var hmin := 1e9
	var hmax := -1e9
	for i in 5:
		var t := float(i) / 4.0
		var x := lerpf(a.x, b.x, t)
		var z := lerpf(a.z, b.z, t)
		if not field.in_bounds(x, z, 1.0) or field.distance_to_track(x, z) < 6.0 or field.slope_at(x, z) > 0.4:
			return false
		if _blocked_by_buildings(x, z, blocks, 0.64):
			return false
		var h := field.height_at(x, z)
		hmin = minf(hmin, h)
		hmax = maxf(hmax, h)
	return hmax - hmin < 1.8

func _blocked_by_buildings(x: float, z: float, blocks: Array, margin: float) -> bool:
	for braw in blocks:
		if not (braw is Dictionary):
			continue
		var b: Dictionary = braw as Dictionary
		var ab_v: Variant = b.get("aabb", null)
		if not (ab_v is AABB):
			continue
		var bxf: Transform3D = b.get("xf", Transform3D.IDENTITY) as Transform3D
		var ab: AABB = ab_v as AABB
		var lp: Vector3 = bxf.affine_inverse() * Vector3(x, bxf.origin.y, z)
		if lp.x >= ab.position.x - margin and lp.x <= ab.end.x + margin and lp.z >= ab.position.z - margin and lp.z <= ab.end.z + margin:
			return true
	return false

func _pick_role(weights: Dictionary) -> String:
	var total := 0.0
	for k in weights.keys():
		total += maxf(float(weights[k]), 0.0)
	if total <= 0.0:
		return "migrant"
	var r := _rng.randf() * total
	for k in weights.keys():
		r -= maxf(float(weights[k]), 0.0)
		if r <= 0.0:
			return String(k)
	return String(weights.keys()[0])

func _pick_variant(role: String) -> Dictionary:
	var arr: Array = _variants_by_role.get(role, []) as Array
	if arr.is_empty():
		# 该角色没有对应变体时按全局顺序轮转，避免空刷。
		arr = _catalog
	if arr.is_empty():
		return {}
	var cur := int(_variant_cursor.get(role, 0))
	var picked: Dictionary = arr[posmod(cur, arr.size())] as Dictionary
	_variant_cursor[role] = cur + 1
	return picked

func _ensure_scene(def: Dictionary) -> PackedScene:
	var id := String(def.get("id", ""))
	if _scenes.has(id):
		return _scenes[id] as PackedScene
	var path := MODEL_DIR + String(def.get("file", ""))
	if not ResourceLoader.exists(path):
		return null
	var sc := load(path) as PackedScene
	_scenes[id] = sc
	return sc

func _clear_agent_instance(ag: Dictionary) -> void:
	var inst: Node = ag.get("instance", null)
	if inst != null and is_instance_valid(inst):
		if inst.get_parent() != null:
			inst.get_parent().remove_child(inst)
		inst.free()
	ag["instance"] = null
	ag["skeleton"] = null
	ag["bones"] = {}
	ag["rest_q"] = {}
	var wrapper: Node3D = ag.get("wrapper", null) as Node3D
	if wrapper != null and is_instance_valid(wrapper):
		wrapper.visible = false

func _deactivate_agent(ag: Dictionary) -> void:
	if not bool(ag.get("active", false)):
		return
	var ci := int(ag.get("candidate", -1))
	if ci >= 0 and ci < _assigned_counts.size():
		_assigned_counts[ci] = maxi(0, int(_assigned_counts[ci]) - 1)
	_clear_agent_instance(ag)
	ag["active"] = false
	ag["candidate"] = -1
	_released_total += 1

func _pick_candidate(focus: Vector3) -> int:
	var best := -1
	var best_score := 1e30
	for i in _candidates.size():
		var c: Dictionary = _candidates[i] as Dictionary
		var count := int(_assigned_counts[i]) if i < _assigned_counts.size() else 0
		if count >= int(c.get("cap", 1)):
			continue
		var mid: Vector3 = c.get("mid", Vector3.ZERO) as Vector3
		var d := Vector2(mid.x - focus.x, mid.z - focus.z).length()
		if d > SPAWN_RADIUS:
			continue
		# 距离优先，但同一条路线/同一个人行道不一口气塞满；新点略占优势。
		var score := d + float(count) * 14.5 + _rng.randf() * 1.2
		if score < best_score:
			best_score = score
			best = i
	return best

func _activate_agent(ag: Dictionary, ci: int, _focus: Vector3) -> void:
	if ci < 0 or ci >= _candidates.size():
		return
	var c: Dictionary = _candidates[ci] as Dictionary
	var role := _pick_role(c.get("weights", {}) as Dictionary)
	var def := _pick_variant(role)
	if def.is_empty():
		return
	var sc := _ensure_scene(def)
	if sc == null:
		return
	var inst := sc.instantiate() as Node3D
	if inst == null:
		return
	var wrapper: Node3D = ag.get("wrapper", null) as Node3D
	if wrapper == null or not is_instance_valid(wrapper):
		inst.free()
		return
	wrapper.add_child(inst)
	# Preserve the rig and its anchors: scale the complete character about the soles.
	var stature := 0.98 + float(posmod(hash(String(def["id"])), 10)) * 0.01
	inst.scale *= stature * (1.025 if role == "elder" else 1.06)
	var sk := _prepare_skeleton(inst)
	_record_materials(inst)
	ag["instance"] = inst
	ag["skeleton"] = sk.get("skeleton", null)
	ag["bones"] = sk.get("bones", {})
	ag["rest_q"] = sk.get("rest_q", {})
	ag["active"] = true
	ag["candidate"] = ci
	ag["kind"] = String(c.get("kind", "stand"))
	ag["role"] = role
	ag["variant"] = String(def.get("id", ""))
	ag["label"] = String(def.get("label", ""))
	ag["carry"] = String(def.get("carry", "none"))
	ag["source"] = String(c.get("source", ""))
	ag["phase"] = _rng.randf() * TAU
	ag["clock"] = _rng.randf() * 20.0
	ag["heavy"] = ag["carry"] == "l" or ag["carry"] == "r"
	var has_pole := false
	for lg in (def.get("luggage", []) as Array):
		if String(lg) == "shoulder_pole":
			has_pole = true
	var sp := float(ROLE_SPEED.get(role, 1.0)) * _rng.randf_range(0.90, 1.08)
	if bool(ag["heavy"]):
		sp *= 0.90
	if has_pole:
		sp *= 0.86
	ag["speed"] = maxf(sp, 0.45)
	_assigned_counts[ci] = int(_assigned_counts[ci]) + 1
	_spawned_total += 1
	if String(ag["kind"]) == "route":
		var t := float(_slot_t[ci]) if ci < _slot_t.size() else _rng.randf()
		_slot_t[ci] = fposmod(t + 0.37 + _rng.randf_range(0.03, 0.16), 1.0)
		ag["t"] = t
		ag["dir_sign"] = 1.0 if _rng.randf() < 0.5 else -1.0
		var lh := float(c.get("lane_half", 0.4))
		ag["lane"] = _rng.randf_range(-lh, lh)
		ag["yaw"] = atan2(float((c["dir"] as Vector3).x) * float(ag["dir_sign"]), float((c["dir"] as Vector3).z) * float(ag["dir_sign"]))
		ag["base_yaw"] = ag["yaw"]
	else:
		var facing: Vector3 = c.get("facing", Vector3.FORWARD) as Vector3
		ag["lane"] = 0.0
		ag["t"] = 0.0
		ag["dir_sign"] = 1.0
		ag["base_yaw"] = atan2(facing.x, facing.z) + _rng.randf_range(-0.24, 0.24)
		ag["yaw"] = ag["base_yaw"]
	wrapper.visible = true
	_place_agent_now(ag)

func _rebalance(focus: Vector3) -> void:
	_last_focus = focus
	_initialized = true
	for ag in _agents:
		if not bool(ag.get("active", false)):
			continue
		var ci := int(ag.get("candidate", -1))
		if ci < 0 or ci >= _candidates.size():
			_deactivate_agent(ag)
			continue
		var mid: Vector3 = (_candidates[ci] as Dictionary).get("mid", Vector3.ZERO) as Vector3
		if Vector2(mid.x - focus.x, mid.z - focus.z).length() > RELEASE_RADIUS:
			_deactivate_agent(ag)
	for ag in _agents:
		if bool(ag.get("active", false)):
			continue
		var ci := _pick_candidate(focus)
		if ci < 0:
			break
		_activate_agent(ag, ci, focus)
	if not _stats_logged:
		_stats_logged = true
		var st := get_stats()
		print("[pedestrians] 目录 %d 变体 | 刷新点 %d（路线 %d / 驻足 %d）| 池 %d | 当前活跃 %d | 来源 %s" % [
			int(st["catalog"]), int(st["candidates"]), int(st["routes"]), int(st["stands"]),
			int(st["pool"]), int(st["active"]), str(st["candidate_sources"])])

func _route_position(c: Dictionary, t: float, lane: float) -> Vector3:
	var a: Vector3 = c.get("a", Vector3.ZERO) as Vector3
	var b: Vector3 = c.get("b", Vector3.ZERO) as Vector3
	var p := a.lerp(b, clampf(t, 0.0, 1.0))
	p += (c.get("lateral", Vector3.ZERO) as Vector3) * lane
	var off := float(c.get("ground_off", -999.0))
	if off > -500.0 and field != null:
		p.y = field.height_at(p.x, p.z) + off
	return p

func _place_agent_now(ag: Dictionary) -> void:
	if not bool(ag.get("active", false)):
		return
	var ci := int(ag.get("candidate", -1))
	if ci < 0 or ci >= _candidates.size():
		return
	var c: Dictionary = _candidates[ci] as Dictionary
	var wrapper: Node3D = ag.get("wrapper", null) as Node3D
	if wrapper == null or not is_instance_valid(wrapper):
		return
	if String(ag.get("kind", "stand")) == "route":
		wrapper.position = _route_position(c, float(ag.get("t", 0.0)), float(ag.get("lane", 0.0)))
		wrapper.rotation.y = float(ag.get("yaw", 0.0))
	else:
		wrapper.position = c.get("pos", Vector3.ZERO) as Vector3
		wrapper.rotation.y = float(ag.get("yaw", 0.0))

func update_system(dt: float, focus: Vector3) -> void:
	if not enabled or _candidates.is_empty() or _agents.is_empty():
		return
	var step := clampf(dt, 0.0, 0.1)
	var flat_focus := Vector3(focus.x, 0.0, focus.z)
	if not _initialized or Vector2(_last_focus.x - flat_focus.x, _last_focus.z - flat_focus.z).length() > RETARGET_DISTANCE:
		_rebalance(focus)
	for ag in _agents:
		if not bool(ag.get("active", false)):
			continue
		var ci := int(ag.get("candidate", -1))
		if ci < 0 or ci >= _candidates.size():
			_deactivate_agent(ag)
			continue
		var c: Dictionary = _candidates[ci] as Dictionary
		if String(ag.get("kind", "stand")) == "route":
			var length := maxf(float(c.get("length", 1.0)), 1.0)
			var dirsgn := float(ag.get("dir_sign", 1.0))
			var t := float(ag.get("t", 0.0)) + dirsgn * float(ag.get("speed", 1.0)) * step / length
			if t > 1.0:
				t = 2.0 - t
				dirsgn = -dirsgn
			elif t < 0.0:
				t = -t
				dirsgn = -dirsgn
			ag["t"] = clampf(t, 0.0, 1.0)
			ag["dir_sign"] = dirsgn
			var rd: Vector3 = c.get("dir", Vector3.FORWARD) as Vector3
			ag["yaw"] = atan2(rd.x * dirsgn, rd.z * dirsgn)
			# One full phase spans two steps (left contact to left contact).
			var stride := 1.00 if String(ag.get("role", "")) == "elder" else 1.24
			ag["phase"] = fposmod(float(ag.get("phase", 0.0)) + step * float(ag.get("speed", 1.0)) / stride * TAU, TAU)
			_place_agent_now(ag)
		else:
			ag["clock"] = float(ag.get("clock", 0.0)) + step
			ag["yaw"] = float(ag.get("base_yaw", 0.0)) + sin(float(ag["clock"]) * 0.31 + float(ag.get("phase", 0.0))) * 0.055
			_place_agent_now(ag)
		_animate_agent(ag, step)

func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for ch in node.get_children():
		var got := _find_skeleton(ch)
		if got != null:
			return got
	return null

func _bone_global_rest(skel: Skeleton3D, idx: int, cache: Dictionary) -> Quaternion:
	if cache.has(idx):
		return cache[idx] as Quaternion
	var q := skel.get_bone_rest(idx).basis.get_rotation_quaternion()
	var p := skel.get_bone_parent(idx)
	if p >= 0:
		q = _bone_global_rest(skel, p, cache) * q
	cache[idx] = q
	return q

func _prepare_skeleton(inst: Node3D) -> Dictionary:
	var skel := _find_skeleton(inst)
	if skel == null:
		return {"skeleton": null, "bones": {}, "rest_q": {}}
	var names := {}
	for i in skel.get_bone_count():
		names[String(skel.get_bone_name(i)).to_lower()] = i
	var bones := {}
	for key in BONE_ALIASES.keys():
		for alias in (BONE_ALIASES[key] as Array):
			var an := String(alias).to_lower()
			if names.has(an):
				bones[key] = int(names[an])
				break
		if not bones.has(key):
			for nm in names.keys():
				if String(nm).ends_with(String(key).to_lower()):
					bones[key] = int(names[nm])
					break
	var rest_q := {}
	var cache := {}
	for key in bones.keys():
		var idx := int(bones[key])
		rest_q[key] = {
			"local": skel.get_bone_rest(idx).basis.get_rotation_quaternion(),
			"global": _bone_global_rest(skel, idx, cache),
		}
	return {"skeleton": skel, "bones": bones, "rest_q": rest_q}

func _carry_pose(actions: Dictionary, ag: Dictionary, is_walk: bool, s: float) -> void:
	var variant := String(ag.get("variant", ""))
	var carry := String(ag.get("carry", "none"))
	if variant == "migrant_m_pole":
		# 扁担挑两袋：双臂抬起扶住肩部附近的担子，左右各留一点晃动。
		var j := s * 0.035 if is_walk else 0.0
		actions["upperarm_l"] = Vector3(0.0, 0.0, 0.96 + j)
		actions["lowerarm_l"] = Vector3(0.0, 0.0, -1.18)
		actions["upperarm_r"] = Vector3(0.0, 0.0, -0.96 - j)
		actions["lowerarm_r"] = Vector3(0.0, 0.0, 1.18)
	elif carry == "l":
		# 左手提大包：这一侧手臂基本固定，另一侧照常摆。
		actions["upperarm_l"] = Vector3(0.025 * s, 0.0, 0.12)
		actions["lowerarm_l"] = Vector3(-0.035, 0.0, 0.0)
	elif carry == "r":
		actions["upperarm_r"] = Vector3(-0.025 * s, 0.0, -0.12)
		actions["lowerarm_r"] = Vector3(-0.035, 0.0, 0.0)

func _animate_agent(ag: Dictionary, dt: float) -> void:
	var skel := ag.get("skeleton", null) as Skeleton3D
	if skel == null or not is_instance_valid(skel):
		return
	var bones: Dictionary = ag.get("bones", {}) as Dictionary
	if bones.is_empty():
		return
	var rest_q: Dictionary = ag.get("rest_q", {}) as Dictionary
	var role := String(ag.get("role", "migrant"))
	var carry := String(ag.get("carry", "none"))
	var p := float(ag.get("phase", 0.0))
	var actions := {}
	if String(ag.get("kind", "stand")) == "route":
		var s := sin(p)
		var c := cos(p)
		var elder := role == "elder"
		var leg_amp := 0.30 if elder else 0.37
		var arm_amp := 0.28 * (1.16 if role == "office" else (0.86 if elder else 1.0))
		var arm_l := arm_amp
		var arm_r := arm_amp
		if carry == "l":
			arm_l = 0.0
		elif carry == "r":
			arm_r = 0.0
		actions["pelvis"] = Vector3(0.0, 0.0, sin(p) * 0.028)
		actions["spine_01"] = Vector3(0.025 if elder else 0.01, s * 0.055, sin(p) * 0.012)
		actions["spine_02"] = Vector3(0.045 if elder else 0.018, -s * 0.075, sin(p) * 0.02)
		actions["spine_03"] = Vector3(0.025 if elder else 0.01, -s * 0.04, 0.0)
		actions["neck_01"] = Vector3(-0.04 if elder else 0.0, s * 0.03, 0.0)
		actions["head"] = Vector3(-0.035 if elder else 0.0, s * 0.055, sin(p * 0.5) * 0.018)
		actions["thigh_l"] = Vector3(-s * leg_amp, 0.0, 0.012)
		actions["thigh_r"] = Vector3(s * leg_amp, 0.0, -0.012)
		# Facing +Z: the left thigh swings forward when cos(phase) is positive.
		var bend_l := maxf(0.0, c) * leg_amp * 1.35
		var bend_r := maxf(0.0, -c) * leg_amp * 1.35
		actions["calf_l"] = Vector3(bend_l, 0.0, 0.0)
		actions["calf_r"] = Vector3(bend_r, 0.0, 0.0)
		actions["foot_l"] = Vector3(s * leg_amp - bend_l * 0.65, 0.0, 0.0)
		actions["foot_r"] = Vector3(-s * leg_amp - bend_r * 0.65, 0.0, 0.0)
		actions["upperarm_l"] = Vector3(s * arm_l * 0.86, 0.0, 0.035)
		actions["upperarm_r"] = Vector3(-s * arm_r * 0.86, 0.0, -0.035)
		actions["lowerarm_l"] = Vector3(-0.13 - maxf(0.0, -s) * 0.30 * arm_l, 0.0, 0.0)
		actions["lowerarm_r"] = Vector3(-0.13 - maxf(0.0, s) * 0.30 * arm_r, 0.0, 0.0)
		_carry_pose(actions, ag, true, s)
		# 迈步时身体轻微起伏；代码中腿向下，这里把根节点抬一点避免脚深深插地。
		var wrapper: Node3D = ag.get("wrapper", null) as Node3D
		if wrapper != null and is_instance_valid(wrapper):
			wrapper.position.y += (absf(c) - 0.5) * 0.035 * (leg_amp / 0.45) + (0.012 if elder else 0.0)
	else:
		var clk := float(ag.get("clock", 0.0))
		var sway := sin(clk * 0.43 + p)
		actions["pelvis"] = Vector3(0.0, 0.0, sway * 0.018)
		actions["spine_01"] = Vector3(0.015, sway * 0.022, sway * 0.018)
		actions["spine_02"] = Vector3(0.03 if role == "elder" else 0.015, -sway * 0.03, sway * 0.024)
		actions["spine_03"] = Vector3(0.02, 0.0, 0.0)
		actions["neck_01"] = Vector3(-0.025, sin(clk * 0.25 + p * 2.0) * 0.04, 0.0)
		actions["head"] = Vector3(-0.02 if role == "elder" else 0.0, sin(clk * 0.33 + p * 2.0) * 0.14, 0.0)
		actions["thigh_l"] = Vector3(-0.035, 0.0, 0.04)
		actions["thigh_r"] = Vector3(-0.025, 0.0, -0.04)
		actions["calf_l"] = Vector3(0.075, 0.0, 0.0)
		actions["calf_r"] = Vector3(0.055, 0.0, 0.0)
		actions["foot_l"] = Vector3(-0.04, 0.0, 0.0)
		actions["foot_r"] = Vector3(-0.03, 0.0, 0.0)
		actions["upperarm_l"] = Vector3(sin(clk * 0.46 + p) * 0.025, 0.0, 0.04)
		actions["upperarm_r"] = Vector3(-sin(clk * 0.46 + p) * 0.025, 0.0, -0.04)
		actions["lowerarm_l"] = Vector3(-0.14, 0.0, 0.0)
		actions["lowerarm_r"] = Vector3(-0.14, 0.0, 0.0)
		_carry_pose(actions, ag, false, sin(clk * 0.5 + p))
	for key in bones.keys():
		if not rest_q.has(key):
			continue
		var rot: Vector3 = actions.get(key, Vector3.ZERO) as Vector3
		if rot.length_squared() < 0.00000001:
			continue
		var rq: Dictionary = rest_q[key] as Dictionary
		var q_global := rq["global"] as Quaternion
		var q_local := rq["local"] as Quaternion
		var qw := Quaternion(Vector3.UP, rot.y) * Quaternion(Vector3.RIGHT, rot.x) * Quaternion(Vector3.BACK, rot.z)
		var delta := q_global.inverse() * qw * q_global
		skel.set_bone_pose_rotation(int(bones[key]), q_local * delta)

func _record_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			for si in mi.mesh.get_surface_count():
				var mat: Material = mi.get_surface_override_material(si)
				if mat == null:
					mat = mi.mesh.surface_get_material(si)
				if mat is StandardMaterial3D and not _material_bases.has(mat.get_instance_id()):
					var sm := mat as StandardMaterial3D
					var id := sm.get_instance_id()
					_material_bases[id] = {"mat": sm, "color": sm.albedo_color, "roughness": sm.roughness}
					_apply_weather_entry(_material_bases[id] as Dictionary)
	for ch in node.get_children():
		_record_materials(ch)

func _apply_weather_entry(entry: Dictionary) -> void:
	var mat := entry.get("mat", null) as StandardMaterial3D
	if mat == null or not is_instance_valid(mat):
		return
	var base: Color = entry.get("color", Color.WHITE) as Color
	var base_r := float(entry.get("roughness", 0.86))
	var wet := clampf(_weather_wet, 0.0, 1.0)
	var snow := clampf(_weather_snow, 0.0, 1.0)
	var frost := clampf(_weather_frost, 0.0, 1.0)
	var damp_col := Color(base.r * 0.72, base.g * 0.76, base.b * 0.86, base.a)
	var c := base.lerp(damp_col, clampf(wet * 0.42 + snow * 0.14, 0.0, 0.55))
	c = c.lerp(Color(0.80, 0.85, 0.93, base.a), clampf(frost * 0.20 + snow * 0.12, 0.0, 0.32))
	mat.albedo_color = c
	mat.roughness = clampf(base_r - wet * 0.30 - snow * 0.10 - frost * 0.08, 0.25, 1.0)

func _apply_weather_now() -> void:
	for ent in _material_bases.values():
		_apply_weather_entry(ent as Dictionary)

func set_weather(wet: float, snow: float, frost: float = 0.0) -> void:
	var v := Vector3(clampf(wet, 0.0, 1.0), clampf(snow, 0.0, 1.0), clampf(frost, 0.0, 1.0))
	if v.distance_squared_to(_weather_cache) < 0.00002:
		return
	_weather_cache = v
	_weather_wet = v.x
	_weather_snow = v.y
	_weather_frost = v.z
	_apply_weather_now()

func get_active_summary() -> Array:
	var out: Array = []
	for ag in _agents:
		if not bool(ag.get("active", false)):
			continue
		var wrapper: Node3D = ag.get("wrapper", null) as Node3D
		var pos := wrapper.position if wrapper != null and is_instance_valid(wrapper) else Vector3.ZERO
		out.append({
			"variant": String(ag.get("variant", "")), "role": String(ag.get("role", "")),
			"kind": String(ag.get("kind", "")), "source": String(ag.get("source", "")),
			"carry": String(ag.get("carry", "")), "pos": [pos.x, pos.y, pos.z],
			"yaw": float(ag.get("yaw", 0.0)), "speed": float(ag.get("speed", 0.0)),
			"candidate": int(ag.get("candidate", -1)),
		})
	return out

func get_stats() -> Dictionary:
	var routes := 0
	var stands := 0
	var cand_sources := {}
	for c_raw in _candidates:
		var c: Dictionary = c_raw as Dictionary
		if String(c.get("kind", "")) == "route":
			routes += 1
		else:
			stands += 1
		var src := String(c.get("source", "?"))
		cand_sources[src] = int(cand_sources.get(src, 0)) + 1
	var roles := {}
	var kinds := {}
	var active := 0
	var max_d := 0.0
	for ag in _agents:
		if not bool(ag.get("active", false)):
			continue
		active += 1
		var role := String(ag.get("role", ""))
		roles[role] = int(roles.get(role, 0)) + 1
		var kind := String(ag.get("kind", ""))
		kinds[kind] = int(kinds.get(kind, 0)) + 1
		var wrapper: Node3D = ag.get("wrapper", null) as Node3D
		if wrapper != null and is_instance_valid(wrapper) and _last_focus.x < 1e20:
			max_d = maxf(max_d, Vector2(wrapper.position.x - _last_focus.x, wrapper.position.z - _last_focus.z).length())
	return {
		"catalog": _catalog.size(), "candidates": _candidates.size(), "routes": routes, "stands": stands,
		"candidate_sources": cand_sources, "pool": max_agents, "active": active, "roles": roles, "kinds": kinds,
		"spawned_total": _spawned_total, "released_total": _released_total,
		"materials": _material_bases.size(), "weather": [_weather_wet, _weather_snow, _weather_frost],
		"last_focus": [_last_focus.x, _last_focus.y, _last_focus.z], "active_max_distance": max_d,
		"enabled": enabled,
	}
