class_name CitySystem
extends Node3D
## 随机旧城系统：只在用户划定的矩形区域内生成（严格不越界）。
## 内容：沥青小街、逐块 0.42 m 压模方砖人行道（含破损/翘砖/缺砖/沙垫层）、
## 1990s–2000s 临街商铺（运行时参数化随机招牌、虚构店名、虚构 000-xxxx 号段）、
## 随机建筑/拆迁工地（蓝铁皮围挡、桩基钢筋、碎砖、挖机、工人、临时牌）、行道树/电线杆/路灯。

const SIDEWALK_OUT := CityPavingBuilder.SIDEWALK_OUT
const BUILDING_FRONT := SIDEWALK_OUT + 0.18
const AREA_STYLES := ["auto", "old_town", "construction"]
const AREA_STYLE_NAMES := {"auto": "自动混合（旧城 + 随机工地）", "old_town": "旧城商铺街", "construction": "建筑工地"}
const MIN_AREA_SIDE := 18.0

const WALL_PALETTE := [
	Color(0.87, 0.84, 0.76), Color(0.90, 0.89, 0.85), Color(0.60, 0.74, 0.66), Color(0.84, 0.68, 0.63),
	Color(0.86, 0.80, 0.63), Color(0.70, 0.76, 0.80), Color(0.75, 0.74, 0.70), Color(0.82, 0.70, 0.58),
]
const PAVING_PALETTES := [
	[3, 4, 7, 1], [1, 4, 7, 3], [2, 4, 7], [0, 4, 3, 1], [6, 4, 3, 7], [3, 5, 7, 2],
]

var area_rects: Array = []
var materials: Dictionary = {}
var city_root: Node3D
var pads: Array = []
var last_stats: Dictionary = {}
var _plans: Array = []
var _built := false
var _prim_meshes: Dictionary = {}
var _lamp_lights: Array = []
var utility_pole_spots: Array = []
var utility_lamp_spots: Array = []
var _light_pool: UtilityLightPool
var _night_darkness := 0.0

static func normalize_area(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var d: Dictionary = raw as Dictionary
	var xa := clampf(float(d.get("x0", 0.0)), -TerrainField.HALF + 2.0, TerrainField.HALF - 2.0)
	var xb := clampf(float(d.get("x1", 0.0)), -TerrainField.HALF + 2.0, TerrainField.HALF - 2.0)
	var za := clampf(float(d.get("z0", 0.0)), -TerrainField.HALF + 2.0, TerrainField.HALF - 2.0)
	var zb := clampf(float(d.get("z1", 0.0)), -TerrainField.HALF + 2.0, TerrainField.HALF - 2.0)
	var x0 := minf(xa, xb)
	var x1 := maxf(xa, xb)
	var z0 := minf(za, zb)
	var z1 := maxf(za, zb)
	if x1 - x0 < MIN_AREA_SIDE or z1 - z0 < MIN_AREA_SIDE:
		return {}
	var st := String(d.get("style", "auto"))
	if not AREA_STYLES.has(st):
		st = "auto"
	var id := String(d.get("id", ""))
	if id == "":
		id = "city_%d_%d" % [int(round(x0)), int(round(z0))]
	var seed_v := int(d.get("seed", d.get("variant", 0)))
	if seed_v == 0:
		seed_v = int(hash(id + "|%.1f|%.1f|%.1f|%.1f" % [x0, z0, x1, z1]) & 0x7fffffff) + 1
	return {
		"id": id, "x0": x0, "z0": z0, "x1": x1, "z1": z1,
		"seed": seed_v, "style": st,
		"density": clampf(float(d.get("density", 1.0)), 0.4, 1.6),
	}

## 写入线路文档用的区域字典（字段名用 variant，文档约定不出现 seed 字样）。
static func to_doc_area(a: Dictionary) -> Dictionary:
	return {
		"id": String(a.get("id", "")), "x0": float(a.get("x0", 0.0)), "z0": float(a.get("z0", 0.0)),
		"x1": float(a.get("x1", 0.0)), "z1": float(a.get("z1", 0.0)), "style": String(a.get("style", "auto")),
		"density": float(a.get("density", 1.0)), "variant": int(a.get("seed", a.get("variant", 0))),
	}

func set_areas(areas: Array) -> void:
	area_rects.clear()
	for raw in areas:
		var a := normalize_area(raw)
		if not a.is_empty():
			area_rects.append(a)

func clear_areas_mask() -> void:
	area_rects.clear()

func clear_geometry() -> void:
	if city_root != null and is_instance_valid(city_root):
		city_root.queue_free()
	city_root = null
	_plans.clear()
	_built = false
	_lamp_lights.clear()
	utility_pole_spots.clear()
	utility_lamp_spots.clear()
	if _light_pool != null and is_instance_valid(_light_pool):
		_light_pool.clear_lights()

func _free_root_only() -> void:
	if city_root != null and is_instance_valid(city_root):
		city_root.queue_free()
	city_root = null
	_lamp_lights.clear()
	utility_pole_spots.clear()
	utility_lamp_spots.clear()
	if _light_pool != null and is_instance_valid(_light_pool):
		_light_pool.clear_lights()

func _rect_depth(a: Dictionary, x: float, z: float) -> float:
	# 正数 = 在矩形内且到最近边的距离；负数 = 在矩形外到最近边的距离（取负）。
	var dx := minf(x - float(a["x0"]), float(a["x1"]) - x)
	var dz := minf(z - float(a["z0"]), float(a["z1"]) - z)
	if dx >= 0.0 and dz >= 0.0:
		return minf(dx, dz)
	return -maxf(maxf(-dx, 0.0), maxf(-dz, 0.0))

func area_at(x: float, z: float) -> int:
	for i in area_rects.size():
		if _rect_depth(area_rects[i] as Dictionary, x, z) >= 0.0:
			return i
	return -1

func contains(x: float, z: float, margin: float = 0.0) -> bool:
	for a in area_rects:
		if x >= float(a["x0"]) - margin and x <= float(a["x1"]) + margin and z >= float(a["z0"]) - margin and z <= float(a["z1"]) + margin:
			return true
	return false

func blocks_scenery(x: float, z: float, clearance: float = 0.0) -> bool:
	if area_rects.is_empty():
		return false
	return contains(x, z, 0.6 + clearance * 0.4)

func grass_mask_at(x: float, z: float) -> float:
	if area_rects.is_empty():
		return 1.0
	var m := 1.0
	for a in area_rects:
		var d := _rect_depth(a as Dictionary, x, z)
		if d >= 0.0:
			m = minf(m, clampf(1.0 - d / 1.6, 0.0, 1.0))
	return m

func _lot_clear(field: TerrainField, road_net, xf: Dictionary, uc: float, vc: float, bw: float, bd: float) -> bool:
	if road_net == null:
		pass
	var hs_u := bw * 0.5
	var hs_v := bd * 0.5
	var pts := [Vector2(0, 0), Vector2(-hs_u, -hs_v), Vector2(hs_u, -hs_v), Vector2(hs_u, hs_v), Vector2(-hs_u, hs_v)]
	var hmin := 1e9
	var hmax := -1e9
	for p in pts:
		var l: Vector2 = p as Vector2
		var w := CityLayout.to_world(xf, uc + l.x, vc + l.y)
		if not field.in_bounds(w.x, w.y, 2.5):
			return false
		if field.distance_to_track(w.x, w.y) < 16.0:
			return false
		if road_net != null and road_net.distance_to_center(w.x, w.y) < 5.4:
			return false
		if road_net != null and road_net.underpass_structure_at(w.x, w.y, 3.0):
			return false
		var h := field.height_at(w.x, w.y)
		hmin = minf(hmin, h)
		hmax = maxf(hmax, h)
	return (hmax - hmin) <= 2.6

func _subtract_interval(intervals: Array, a: float, b: float) -> Array:
	var out: Array = []
	for iv in intervals:
		var x0 := float((iv as Array)[0])
		var x1 := float((iv as Array)[1])
		if b <= x0 or a >= x1:
			out.append([x0, x1])
			continue
		if a > x0:
			out.append([x0, a])
		if b < x1:
			out.append([b, x1])
	return out

func _plan_area(a: Dictionary, field: TerrainField, road_net) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(a["seed"])
	var W := float(a["x1"]) - float(a["x0"])
	var D := float(a["z1"]) - float(a["z0"])
	var along_x := W >= D
	var center := Vector2((float(a["x0"]) + float(a["x1"])) * 0.5, (float(a["z0"]) + float(a["z1"])) * 0.5)
	var xf := CityLayout.make_frame(center, along_x)
	var L := W if along_x else D
	var A := D if along_x else W
	var u0 := -L * 0.5 + 1.2
	var u1 := L * 0.5 - 1.2
	var v_lim := A * 0.5 - 1.2
	var style := String(a["style"])
	var density := float(a["density"])
	var depth_avail := v_lim - BUILDING_FRONT
	var plan := {
		"area": a, "xf": xf, "u0": u0, "u1": u1, "v_lim": v_lim,
		"has_sidewalk": v_lim >= 6.3, "has_street": v_lim >= 6.0,
		"paving_styles": PAVING_PALETTES[rng.randi() % PAVING_PALETTES.size()],
		"sites": [], "buildings": [], "furniture": [],
	}
	if not bool(plan["has_street"]):
		_plans.append(plan)
		return

	# ---- 工地规划
	if depth_avail >= 3.6:
		if style == "construction":
			var sd := minf(depth_avail, 22.0)
			plan["sites"].append({"side": 1.0, "u0": u0 + 0.5, "u1": u1 - 0.5, "v_inner": BUILDING_FRONT + 0.02, "depth": sd, "gate": true, "crane": sd >= 8.0 and (u1 - u0) >= 18.0})
			if depth_avail >= 6.5 and (u1 - u0) >= 24.0:
				plan["sites"].append({"side": -1.0, "u0": u0 + 0.5, "u1": u1 - 0.5, "v_inner": BUILDING_FRONT + 0.02, "depth": minf(depth_avail, 20.0), "gate": false, "crane": false})
		elif style == "auto" and depth_avail >= 4.6 and (u1 - u0) >= 28.0 and rng.randf() < 0.64:
			var s_side := 1.0 if rng.randf() < 0.5 else -1.0
			var s_len := minf(rng.randf_range(17.0, 27.0), (u1 - u0) * 0.52)
			var s_start := rng.randf_range(u0 + 1.0, maxf(u0 + 1.0, u1 - s_len - 1.0))
			plan["sites"].append({"side": s_side, "u0": s_start, "u1": s_start + s_len, "v_inner": BUILDING_FRONT + 0.02, "depth": minf(depth_avail, 12.5), "gate": true, "crane": minf(depth_avail, 12.5) >= 8.0 and s_len >= 17.0})

	# ---- 商铺规划
	if depth_avail >= 5.2:
		for sd in [1.0, -1.0]:
			var side: float = float(sd)
			var intervals: Array = [[u0 + 0.25, u1 - 0.25]]
			for site in plan["sites"]:
				if is_equal_approx(float(site["side"]), side):
					intervals = _subtract_interval(intervals, float(site["u0"]) - 0.15, float(site["u1"]) + 0.15)
			for iv in intervals:
				var ia := float((iv as Array)[0])
				var ib := float((iv as Array)[1])
				var cur := ia + rng.randf_range(0.0, 0.6)
				while cur < ib - 5.0:
					if rng.randf() < (1.0 - density) * 0.42:
						cur += rng.randf_range(1.6, 3.4)
						continue
					var bw := rng.randf_range(5.4, 8.8)
					if cur + bw > ib - 0.05:
						break
					# 区域越深，商铺楼进深越大（2000 年代老城常见的前店后仓/商住楼），避免只占中间一条窄带。
					var bd_cap := clampf(depth_avail - 0.4, 5.0, 17.0)
					var bd := rng.randf_range(minf(6.4, bd_cap), bd_cap)
					var uc := cur + bw * 0.5
					var vc := side * (BUILDING_FRONT + bd * 0.5)
					if _lot_clear(field, road_net, xf, uc, vc, bw, bd):
						var wcen := CityLayout.to_world(xf, uc, vc)
						var base_y := field.height_at(wcen.x, wcen.y)
						var floors := 2
						var fr := rng.randf()
						if fr < 0.42:
							floors = 2
						elif fr < 0.80:
							floors = 3
						else:
							floors = 4
						var wc: Color = WALL_PALETTE[rng.randi() % WALL_PALETTE.size()]
						wc = wc.lerp(Color(0.70, 0.68, 0.62), rng.randf_range(0.0, 0.22))
						plan["buildings"].append({
							"side": side, "u0": cur, "u1": cur + bw, "depth": bd, "base_y": base_y,
							"floors": floors, "wall_color": wc,
							"wall_style": "tile" if rng.randf() < 0.42 else "plaster",
							"front": BUILDING_FRONT,
						})
						var rad := 0.5 * sqrt(bw * bw + bd * bd) + 0.9
						pads.append({"x": wcen.x, "z": wcen.y, "y": base_y, "radius": rad, "blend": 4.5})
						cur += bw + rng.randf_range(0.08, 0.55)
					else:
						cur += bw + 0.5
					if rng.randf() < 0.12:
						cur += rng.randf_range(1.8, 3.0)

	# ---- 行道树 / 电线杆 / 路灯（全部位于人行道或外沿，严格在矩形内）
	var tu := u0 + 3.0
	while tu < u1 - 2.0:
		for sd in [1.0, -1.0]:
			var side: float = float(sd)
			var blocked := false
			for site in plan["sites"]:
				if is_equal_approx(float(site["side"]), side) and tu > float(site["u0"]) - 0.8 and tu < float(site["u1"]) + 0.8 and String(a["style"]) == "construction":
					blocked = true
			if not blocked:
				plan["furniture"].append({"type": "tree", "u": tu + rng.randf_range(-0.6, 0.6), "v": side * 3.86, "size": rng.randf_range(0.85, 1.2)})
		tu += rng.randf_range(10.5, 15.0)
	# 2000s–2010s 城市路灯轮换：单臂钠灯 / 红灯笼杆 / 玉兰灯 / 双挑臂钠灯。
	var lamp_cycle: Array = ["sodium_single", "lantern", "yulan", "sodium_double"]
	if style == "construction":
		lamp_cycle = ["sodium_single", "sodium_double"]
	else:
		var rot := int(a["seed"]) % lamp_cycle.size()
		if rot > 0:
			lamp_cycle = lamp_cycle.slice(rot) + lamp_cycle.slice(0, rot)
	# 电杆站在人行道靠街心一侧，横担沿垂直街方向展开也不穿店面（5.92 m 立面红线）。
	var pu := u0 + 6.0
	var pole_idx := 0
	while pu < u1 - 4.0:
		var want_tf := pole_idx > 0 and (pole_idx % 4 == 1 or rng.randf() < 0.16)
		plan["furniture"].append({"type": "pole", "u": pu, "v": -4.72, "style": "concrete", "transformer": want_tf})
		pu += rng.randf_range(26.0, 32.0)
		pole_idx += 1
	var lu := u0 + 14.0
	var lamp_idx := 0
	while lu < u1 - 4.5:
		plan["furniture"].append({"type": "lamp", "u": lu, "v": 4.82, "style": String(lamp_cycle[lamp_idx % lamp_cycle.size()])})
		lu += rng.randf_range(26.0, 32.0)
		lamp_idx += 1
	_plans.append(plan)

func plan(areas: Array, field: TerrainField, road_net = null) -> Array:
	set_areas(areas)
	pads = []
	_plans = []
	for a in area_rects:
		_plan_area(a, field, road_net)
	return pads

func _tube(name_key: String) -> Mesh:
	if not _prim_meshes.has(name_key):
		if name_key == "cyl":
			var c := CylinderMesh.new()
			c.top_radius = 0.5
			c.bottom_radius = 0.5
			c.height = 1.0
			c.radial_segments = 8
			c.rings = 1
			_prim_meshes[name_key] = c
		elif name_key == "sphere":
			var s := SphereMesh.new()
			s.radius = 0.5
			s.height = 1.0
			s.radial_segments = 8
			s.rings = 5
			_prim_meshes[name_key] = s
	return _prim_meshes[name_key] as Mesh

func _pbr(dir_path: String, prefix: String, normal_scale: float, specular: float, vertex_color: bool = true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var base := dir_path + prefix
	if ResourceLoader.exists(base + "_albedo.png"):
		m.albedo_texture = load(base + "_albedo.png") as Texture2D
	if ResourceLoader.exists(base + "_normal.png"):
		m.normal_enabled = true
		m.normal_texture = load(base + "_normal.png") as Texture2D
		m.normal_scale = normal_scale
	var orm: Texture2D = null
	if ResourceLoader.exists(base + "_orm.png"):
		orm = load(base + "_orm.png") as Texture2D
		m.roughness_texture = orm
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.roughness = 1.0
		m.ao_enabled = orm != null
		m.ao_texture = orm
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.ao_light_affect = 0.5
	m.albedo_color = Color(1.0, 1.0, 1.0)
	m.vertex_color_use_as_albedo = vertex_color
	m.metallic = 0.0
	m.metallic_specular = specular
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

func _create_materials() -> Dictionary:
	var mats: Dictionary = {}
	var pm := PavingSurfaceFactory.create_materials()
	mats["paving_mats"] = pm
	mats["paving"] = pm["paving"]
	mats["curb"] = pm["curb"]
	mats["bed"] = pm["bed"]
	mats["asphalt"] = _pbr("res://assets/textures/road/", "asphalt", 1.1, 0.46)
	mats["earth"] = _pbr("res://assets/textures/road/", "gravel", 1.25, 0.3)
	mats["concrete"] = _pbr("res://assets/textures/concrete/", "concrete", 1.0, 0.32)
	mats["tile_wall"] = mats["concrete"]
	var plaster := StandardMaterial3D.new()
	var bp := "res://assets/textures/buildings/"
	if ResourceLoader.exists(bp + "clay_plaster_Diffuse_1k.jpg"):
		plaster.albedo_texture = load(bp + "clay_plaster_Diffuse_1k.jpg") as Texture2D
	if ResourceLoader.exists(bp + "clay_plaster_nor_gl_1k.jpg"):
		plaster.normal_enabled = true
		plaster.normal_texture = load(bp + "clay_plaster_nor_gl_1k.jpg") as Texture2D
		plaster.normal_scale = 0.8
	plaster.albedo_color = Color(1.0, 1.0, 1.0)
	plaster.vertex_color_use_as_albedo = true
	plaster.roughness = 0.92
	plaster.metallic_specular = 0.26
	plaster.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mats["plaster"] = plaster

	var plain := StandardMaterial3D.new()
	plain.resource_name = "City_PaintedPlain"
	plain.albedo_color = Color(1.0, 1.0, 1.0)
	plain.vertex_color_use_as_albedo = true
	plain.roughness = 0.74
	plain.metallic = 0.0
	plain.metallic_specular = 0.3
	mats["plain"] = plain

	var metal := StandardMaterial3D.new()
	metal.resource_name = "City_MetalPainted"
	metal.albedo_color = Color(1.0, 1.0, 1.0)
	metal.vertex_color_use_as_albedo = true
	metal.roughness = 0.46
	metal.metallic = 0.55
	metal.metallic_specular = 0.5
	mats["metal"] = metal

	var glass := StandardMaterial3D.new()
	glass.resource_name = "City_Glass"
	glass.albedo_color = Color(0.10, 0.13, 0.16)
	glass.vertex_color_use_as_albedo = true
	glass.roughness = 0.10
	glass.metallic = 0.55
	glass.metallic_specular = 0.8
	mats["glass"] = glass

	var markings := StandardMaterial3D.new()
	markings.albedo_color = Color(1.0, 1.0, 1.0)
	markings.vertex_color_use_as_albedo = true
	markings.roughness = 0.78
	markings.metallic_specular = 0.24
	markings.cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["markings"] = markings

	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.32, 0.24, 0.17)
	wood.roughness = 0.9
	mats["wood"] = wood
	for key in ["concrete", "plaster", "plain", "metal", "glass", "wood"]:
		var facade: Material = mats[key]
		PropMeshFactory.register_building_surface(facade)
		PropMeshFactory.attach_surface_wet_after(facade, false, PropMeshFactory.receives_beads(facade))
	PropMeshFactory.attach_surface_wet_after(mats["paving"], true)

	var fol := ShaderMaterial.new()
	fol.shader = preload("res://src/city/street_canopy.gdshader")
	fol.set_shader_parameter("tint", Color(0.19, 0.34, 0.15))
	mats["foliage"] = fol
	var fol2 := fol.duplicate() as ShaderMaterial
	fol2.set_shader_parameter("tint", Color(0.28, 0.43, 0.18))
	mats["foliage2"] = fol2

	var pole := StandardMaterial3D.new()
	pole.albedo_color = Color(0.70, 0.69, 0.65)
	pole.roughness = 0.9
	_prim_meshes["pole_mat"] = pole
	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color(0.30, 0.32, 0.34)
	lamp.roughness = 0.5
	lamp.metallic = 0.5
	_prim_meshes["lamp_mat"] = lamp
	mats["clutter"] = CityClutterFactory.create_materials()
	mats["utility"] = CityUtilityFactory.create_materials()
	return mats

func _ensure_materials() -> void:
	if materials.is_empty():
		_prim_meshes.clear()
		materials = _create_materials()

func update_weather(wet: float, frost: float = 0.0) -> void:
	if materials.is_empty():
		return
	var pm: Dictionary = materials.get("paving_mats", {}) as Dictionary
	PavingSurfaceFactory.apply_weather(pm, wet, frost)
	RoadSurfaceFactory.apply_weather({"asphalt": materials["asphalt"], "gravel": materials["earth"], "markings": materials["markings"]}, wet, frost)
	var um: Dictionary = materials.get("utility", {}) as Dictionary
	if not um.is_empty():
		CityUtilityFactory.apply_weather(um, wet, frost)

func _ensure_light_pool() -> void:
	if _light_pool != null and is_instance_valid(_light_pool):
		return
	_light_pool = UtilityLightPool.new()
	_light_pool.name = "UtilityLights"
	_light_pool.pool_size = 10
	add_child(_light_pool)
	_light_pool.set_lights(_lamp_lights)

func update_night(darkness: float, cam_pos: Vector3, active_radius: float = 165.0) -> void:
	_night_darkness = clampf(darkness, 0.0, 1.0)
	var um: Dictionary = materials.get("utility", {}) as Dictionary
	if not um.is_empty():
		CityUtilityFactory.apply_night(um, _night_darkness)
	if _light_pool != null and is_instance_valid(_light_pool):
		_light_pool.update_pool(_night_darkness, cam_pos, active_radius)

func build(field: TerrainField) -> void:
	_free_root_only()
	_ensure_materials()
	_ensure_light_pool()
	_lamp_lights.clear()
	utility_pole_spots.clear()
	utility_lamp_spots.clear()
	var t0 := Time.get_ticks_msec()
	city_root = Node3D.new()
	city_root.name = "CityGeometry"
	add_child(city_root)
	var total: Dictionary = {
		"areas": _plans.size(), "buildings": 0, "signs": 0, "signs_vertical": 0, "tiles": 0,
		"tiles_missing": 0, "tiles_lifted": 0, "tiles_cracked": 0, "tiles_sunken": 0,
		"sites": 0, "fence_panels": 0, "piles": 0, "workers": 0, "excavators": 0, "cranes": 0,
		"rubble_heaps": 0, "brick_stacks": 0, "trees": 0, "poles": 0, "lamps": 0,
		"poles_concrete": 0, "transformer_poles": 0, "pole_lamps": 0,
		"lamps_sodium": 0, "lamps_double": 0, "lamps_yulan": 0, "lamps_lantern": 0,
		"content_bounds": [], "area_bounds_from_rects": [],
		"clutter_total": 0, "clutter_stool": 0, "clutter_umbrella": 0, "clutter_bicycle": 0,
		"clutter_maza": 0, "clutter_coal_stove": 0, "clutter_bollard": 0, "clutter_vat": 0,
		"clutter_straw_stack": 0, "clutter_trash_bin": 0,
	}
	var area_reports: Array = []
	for plan in _plans:
		var a: Dictionary = plan["area"] as Dictionary
		var xf: Dictionary = plan["xf"] as Dictionary
		var u0 := float(plan["u0"])
		var u1 := float(plan["u1"])
		if not bool(plan["has_street"]):
			area_reports.append({"id": a["id"], "bounds": Rect2(), "stats": {}, "empty": true})
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = int(a["seed"]) ^ 0x5bd1e995
		var batch := CityBatch.new()
		var area_root := Node3D.new()
		area_root.name = "Area_" + String(a["id"])
		city_root.add_child(area_root)
		var sign_holder := Node3D.new()
		sign_holder.name = "ParametricSigns"
		area_root.add_child(sign_holder)
		var stats: Dictionary = {}
		var damage_n := clampi(int((u1 - u0) / 26.0) + 1, 1, 5)
		CityPavingBuilder.build_streets(batch, materials, field, xf, u0, u1, rng, {
			"paving_styles": plan["paving_styles"], "sidewalk": bool(plan["has_sidewalk"]),
			"damage_patches": damage_n,
		}, stats)
		for b in plan["buildings"]:
			CityBuildingFactory.build_shop(batch, materials, field, xf, b as Dictionary, rng, sign_holder, stats)
		for site in plan["sites"]:
			CityConstructionFactory.build_site(batch, materials, field, xf, site as Dictionary, rng, sign_holder, stats)
		_build_furniture(batch, materials, field, xf, plan, rng, stats)
		var clutter0 := CityBatch.new()
		var clutter1 := CityBatch.new()
		var clutter_pivot := _build_clutter(clutter0, clutter1, materials, field, xf, plan, rng, stats)
		_commit_clutter(clutter0, clutter1, clutter_pivot, area_root, "Area_" + String(a["id"]))
		batch.commit(area_root, "Area_" + String(a["id"]))
		# 网格 AABB 并集 → 严格边界证据
		var have := false
		var bmin := Vector3(1e9, 1e9, 1e9)
		var bmax := Vector3(-1e9, -1e9, -1e9)
		for ch in area_root.get_children():
			if ch is MeshInstance3D:
				var mi := ch as MeshInstance3D
				if mi.mesh == null:
					continue
				var ab := _world_aabb(mi)
				if not have:
					bmin = ab.position
					bmax = ab.end
					have = true
				else:
					bmin = bmin.min(ab.position)
					bmax = bmax.max(ab.end)
		var bounds := Rect2(bmin.x, bmin.z, bmax.x - bmin.x, bmax.z - bmin.z) if have else Rect2()
		stats["content_bounds"] = bounds
		stats["area_id"] = String(a["id"])
		var rect_a := Rect2(float(a["x0"]), float(a["z0"]), float(a["x1"]) - float(a["x0"]), float(a["z1"]) - float(a["z0"]))
		stats["area_rect"] = rect_a
		stats["inside_area"] = have and bounds.position.x >= rect_a.position.x - 0.05 and bounds.position.y >= rect_a.position.y - 0.05 and bounds.end.x <= rect_a.end.x + 0.05 and bounds.end.y <= rect_a.end.y + 0.05
		area_reports.append(stats)
		for k in stats.keys():
			if total.has(k) and stats[k] is int:
				total[k] = int(total[k]) + int(stats[k])
		total["area_bounds"] = total.get("area_bounds", [])
		(total["area_bounds"] as Array).append(bounds)
	total["area_reports"] = area_reports
	total["build_ms"] = Time.get_ticks_msec() - t0
	last_stats = total
	_built = true
	_ensure_light_pool()
	_light_pool.set_lights(_lamp_lights)
	print("[city] 区域 %d | 商铺 %d | 招牌 %d（竖 %d）| 地砖 %d（缺 %d 翘 %d 裂 %d 沉 %d）| 工地 %d（围挡 %d 桩 %d 工人 %d 挖机 %d 塔吊 %d）| 树 %d 杆 %d 灯 %d | 杂物 %d | 用时 %d ms" % [
		int(total["areas"]), int(total["buildings"]), int(total["signs"]), int(total["signs_vertical"]),
		int(total["tiles"]), int(total["tiles_missing"]), int(total["tiles_lifted"]), int(total["tiles_cracked"]), int(total["tiles_sunken"]),
		int(total["sites"]), int(total["fence_panels"]), int(total["piles"]), int(total["workers"]), int(total["excavators"]), int(total["cranes"]),
		int(total["trees"]), int(total["poles"]), int(total["lamps"]), int(total["clutter_total"]), int(total["build_ms"])])
	print("[city/utility] 混凝土杆 %d（柱上变压器 %d / 杆挂灯 %d）| 路灯 钠灯 %d（双挑 %d） / 玉兰 %d / 灯笼 %d | 夜间光点 %d" % [
		int(total.get("poles_concrete", 0)), int(total.get("transformer_poles", 0)), int(total.get("pole_lamps", 0)),
		int(total.get("lamps_sodium", 0)), int(total.get("lamps_double", 0)), int(total.get("lamps_yulan", 0)), int(total.get("lamps_lantern", 0)), _lamp_lights.size()])

func _world_aabb(mi: MeshInstance3D) -> AABB:
	var ab := mi.get_aabb()
	if mi.transform.is_equal_approx(Transform3D.IDENTITY):
		return ab
	var mn := Vector3(1e9, 1e9, 1e9)
	var mx := Vector3(-1e9, -1e9, -1e9)
	for i in 8:
		var c := ab.position + Vector3(ab.size.x * float(i & 1), ab.size.y * float((i >> 1) & 1), ab.size.z * float((i >> 2) & 1))
		var w := mi.transform * c
		mn = mn.min(w)
		mx = mx.max(w)
	return AABB(mn, mx - mn)

func _clutter_spot_ok(plan: Dictionary, u: float, v: float, hu: float, hv: float) -> bool:
	var u0 := float(plan["u0"])
	var u1 := float(plan["u1"])
	if u - hu < u0 + 0.25 or u + hu > u1 - 0.25:
		return false
	var av := absf(v)
	if av - hv < CityPavingBuilder.SIDEWALK_IN - 0.06:
		return false
	if av + hv > CityPavingBuilder.SIDEWALK_OUT + 0.14:
		return false
	for raw in plan["sites"]:
		var site: Dictionary = raw as Dictionary
		if is_equal_approx(signf(v), float(site["side"])) and u + hu > float(site["u0"]) - 0.45 and u - hu < float(site["u1"]) + 0.45:
			return false
	for raw in plan["furniture"]:
		var f: Dictionary = raw as Dictionary
		var fu := float(f["u"])
		var fv := float(f["v"])
		if absf(fv - v) < hv + 0.45 and absf(fu - u) < hu + 0.45:
			return false
	return true

func _clutter_overlaps(placed: Array, u: float, v: float, hu: float, hv: float) -> bool:
	for raw in placed:
		var it: Dictionary = raw as Dictionary
		if absf(float(it["u"]) - u) < float(it["hu"]) + hu + 0.12 and absf(float(it["v"]) - v) < float(it["hv"]) + hv + 0.12:
			return true
	return false

func _try_place_clutter(b0: CityBatch, b1: CityBatch, cmats: Dictionary, xf: Dictionary, field: TerrainField, pivot: Vector3, fb: Basis, plan: Dictionary, placed: Array, stats: Dictionary, rng: RandomNumberGenerator, kind: String, u: float, v: float, yaw: float, hu: float, hv: float) -> bool:
	if not _clutter_spot_ok(plan, u, v, hu, hv):
		return false
	if _clutter_overlaps(placed, u, v, hu, hv):
		return false
	var w := CityLayout.to_world(xf, u, v)
	var gy := field.height_at(w.x, w.y)
	var xf_obj := Transform3D(fb * Basis(Vector3.UP, yaw), Vector3(w.x - pivot.x, gy + CityPavingBuilder.TILE_Y - pivot.y, w.y - pivot.z))
	CityClutterFactory.build_lod(b0, b1, cmats, xf_obj, kind, rng, stats)
	placed.append({"u": u, "v": v, "hu": hu, "hv": hv})
	return true

## 人行道上的 2000s 城乡杂物。几何以区域中心为原点构建，提交后按区域原点切 LOD0/LOD1。
func _build_clutter(b0: CityBatch, b1: CityBatch, mats: Dictionary, field: TerrainField, xf: Dictionary, plan: Dictionary, rng: RandomNumberGenerator, stats: Dictionary) -> Vector3:
	var u0 := float(plan["u0"])
	var u1 := float(plan["u1"])
	var cw := CityLayout.to_world(xf, (u0 + u1) * 0.5, 0.0)
	var pivot := Vector3(cw.x, field.height_at(cw.x, cw.y) + CityPavingBuilder.TILE_Y, cw.y)
	if not bool(plan["has_sidewalk"]):
		return pivot
	var style := String((plan["area"] as Dictionary)["style"])
	var cmats: Dictionary = mats["clutter"] as Dictionary
	var fb := CityLayout.basis_yaw(xf)
	var placed: Array = []
	for sd in [1.0, -1.0]:
		var side: float = float(sd)
		# 遮阳伞：每侧最多 2 把，避开工地
		if style != "construction":
			var u := u0 + rng.randf_range(4.5, 9.0)
			var cnt := 0
			while u < u1 - 4.0 and cnt < 2:
				if rng.randf() < 0.62:
					if _try_place_clutter(b0, b1, cmats, xf, field, pivot, fb, plan, placed, stats, rng, "umbrella", u, side * 4.52, rng.randf_range(-0.25, 0.25), 1.45, 1.34):
						cnt += 1
				u += rng.randf_range(13.0, 21.0)
		# 二八大杠：靠店墙顺街停放
		var ub := u0 + rng.randf_range(2.5, 5.5)
		while ub < u1 - 2.5:
			if rng.randf() < (0.58 if style != "construction" else 0.34):
				var vb := side * rng.randf_range(4.88, 5.12)
				var yaw := (0.0 if rng.randf() < 0.5 else PI) + rng.randf_range(-0.08, 0.08)
				if _try_place_clutter(b0, b1, cmats, xf, field, pivot, fb, plan, placed, stats, rng, "bicycle", ub, vb, yaw, 0.98, 0.36):
					if rng.randf() < 0.25:
						_try_place_clutter(b0, b1, cmats, xf, field, pivot, fb, plan, placed, stats, rng, "bicycle", ub + 0.55, vb + side * 0.34, yaw + rng.randf_range(-0.10, 0.10), 0.98, 0.36)
			ub += rng.randf_range(8.0, 13.0)
		# 塑料凳（1~2 张一组）
		var us := u0 + rng.randf_range(3.0, 6.0)
		while us < u1 - 2.5:
			if rng.randf() < 0.44:
				var vs := side * rng.randf_range(4.50, 5.24)
				var sy := rng.randf_range(0.0, TAU)
				if _try_place_clutter(b0, b1, cmats, xf, field, pivot, fb, plan, placed, stats, rng, "stool", us, vs, sy, 0.27, 0.27):
					if rng.randf() < 0.45:
						_try_place_clutter(b0, b1, cmats, xf, field, pivot, fb, plan, placed, stats, rng, "stool", us + 0.50, vs + side * 0.08, rng.randf_range(0.0, TAU), 0.27, 0.27)
			us += rng.randf_range(5.5, 9.5)
		# 马扎
		var um := u0 + rng.randf_range(4.0, 8.0)
		while um < u1 - 2.5:
			if rng.randf() < 0.38:
				_try_place_clutter(b0, b1, cmats, xf, field, pivot, fb, plan, placed, stats, rng, "maza", um, side * rng.randf_range(4.65, 5.25), rng.randf_range(0.0, TAU), 0.34, 0.28)
			um += rng.randf_range(8.0, 13.0)
		# 绿漆铁皮垃圾桶：靠店墙
		var ut := u0 + rng.randf_range(4.0, 8.0)
		while ut < u1 - 2.0:
			if rng.randf() < 0.70:
				_try_place_clutter(b0, b1, cmats, xf, field, pivot, fb, plan, placed, stats, rng, "trash_bin", ut, side * rng.randf_range(5.05, 5.30), rng.randf_range(0.0, TAU), 0.25, 0.25)
			ut += rng.randf_range(11.0, 17.0)
		# 蜂窝煤炉：老城居民自用，工地不摆
		if style != "construction":
			var uc := u0 + rng.randf_range(5.0, 10.0)
			while uc < u1 - 3.0:
				if rng.randf() < 0.62:
					_try_place_clutter(b0, b1, cmats, xf, field, pivot, fb, plan, placed, stats, rng, "coal_stove", uc, side * rng.randf_range(4.60, 5.05), rng.randf_range(0.0, TAU), 0.62, 0.55)
				uc += rng.randf_range(14.0, 23.0)
		# 石墩：靠路缘
		var ul := u0 + rng.randf_range(5.0, 9.0)
		while ul < u1 - 2.0:
			if rng.randf() < 0.75:
				_try_place_clutter(b0, b1, cmats, xf, field, pivot, fb, plan, placed, stats, rng, "bollard", ul, side * 3.42, rng.randf_range(0.0, TAU), 0.24, 0.24)
			ul += rng.randf_range(15.0, 25.0)
	return pivot

func _commit_clutter(b0: CityBatch, b1: CityBatch, pivot: Vector3, area_root: Node3D, prefix: String) -> void:
	var before := area_root.get_child_count()
	var n0 := b0.commit(area_root, prefix + "_Clutter_LOD0")
	var n1 := b1.commit(area_root, prefix + "_Clutter_LOD1")
	if n0 + n1 == 0:
		return
	for i in range(before, area_root.get_child_count()):
		var mi := area_root.get_child(i) as MeshInstance3D
		if mi == null:
			continue
		mi.position = pivot
		CityClutterFactory.apply_lod_ranges(mi, 0 if i < before + n0 else 1)

func _build_furniture(batch: CityBatch, mats: Dictionary, field: TerrainField, xf: Dictionary, plan: Dictionary, rng: RandomNumberGenerator, stats: Dictionary) -> void:
	var earth: Material = mats["earth"]
	var wood: Material = mats["wood"]
	var cyl := _tube("cyl")
	var sph := _tube("sphere")
	var tile_top := CityPavingBuilder.TILE_Y
	var umats: Dictionary = mats["utility"] as Dictionary
	var pole_records: Array = []
	var yaw := CityLayout.basis_yaw(xf)
	for raw in plan["furniture"]:
		var f: Dictionary = raw as Dictionary
		var u := float(f["u"])
		var v := float(f["v"])
		var w := CityLayout.to_world(xf, u, v)
		var gy := field.height_at(w.x, w.y)
		var t := String(f["type"])
		if t == "tree":
			var sz := float(f.get("size", 1.0))
			var r := 0.125 * sz
			var th := 3.0 * sz
			# 树池（深色土）
			var pit := 0.55
			batch.quad("earth", earth,
				Vector3(CityLayout.to_world(xf, u - pit, v + pit).x, gy + tile_top + 0.006, CityLayout.to_world(xf, u - pit, v + pit).y),
				Vector3(CityLayout.to_world(xf, u + pit, v + pit).x, gy + tile_top + 0.006, CityLayout.to_world(xf, u + pit, v + pit).y),
				Vector3(CityLayout.to_world(xf, u + pit, v - pit).x, gy + tile_top + 0.006, CityLayout.to_world(xf, u + pit, v - pit).y),
				Vector3(CityLayout.to_world(xf, u - pit, v - pit).x, gy + tile_top + 0.006, CityLayout.to_world(xf, u - pit, v - pit).y),
				Color(0.36, 0.30, 0.22), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0))
			var trunk_xf := Transform3D(Basis.IDENTITY.scaled(Vector3(r * 2.0, th, r * 2.0)), Vector3(w.x, gy + tile_top + th * 0.5, w.y))
			batch.primitive("trunk", wood, cyl, trunk_xf)
			var blobs := 3
			for bi in blobs:
				var key := "foliage" if bi % 2 == 0 else "foliage2"
				var fm: Material = mats[key] as Material
				var br := (1.55 - float(bi) * 0.28) * sz * rng.randf_range(0.88, 1.12)
				var bx := w.x + (0.0 if bi == 0 else rng.randf_range(-0.85, 0.85) * sz)
				var bz := w.y + (0.0 if bi == 0 else rng.randf_range(-0.85, 0.85) * sz)
				var by := gy + tile_top + th + (0.55 if bi == 0 else rng.randf_range(0.2, 1.1)) * sz
				batch.primitive(key, fm, sph, Transform3D(Basis.IDENTITY.scaled(Vector3(br * 2.0, br * 2.0 * 0.82, br * 2.0)), Vector3(bx, by, bz)))
			stats["trees"] = int(stats.get("trees", 0)) + 1
		elif t == "pole":
			var pxf := Transform3D(yaw, Vector3(w.x, gy + tile_top, w.y))
			var opts := {
				"road_sign": -signf(v), "transformer": bool(f.get("transformer", false)),
				"wood_arm": bool(f.get("wood_arm", false)), "clamp_lamp": bool(f.get("clamp_lamp", false)),
			}
			var out := CityUtilityFactory.build_utility_pole(batch, umats, pxf, rng.randf_range(0.0, 90.0), rng, opts, stats)
			utility_pole_spots.append(pxf.origin)
			stats["poles"] = int(stats.get("poles", 0)) + 1
			stats["poles_concrete"] = int(stats.get("poles_concrete", 0)) + 1
			if out.get("light", null) != null:
				_lamp_lights.append(out["light"])
			pole_records.append({"pos": Vector3(w.x, gy + tile_top, w.y), "anchors": out["anchors"] as Array})
		elif t == "lamp":
			var lxf := Transform3D(yaw, Vector3(w.x, gy + tile_top, w.y))
			utility_lamp_spots.append(lxf.origin)
			var style := String(f.get("style", "sodium_single"))
			var lights := CityUtilityFactory.build_street_lamp(batch, umats, lxf, style, rng, stats, {"road_sign": -signf(v), "rural": false})
			_lamp_lights.append_array(lights)
	# 7 根架空线（上层 3 根 10kV + 下层 4 根低压），抛物线垂度 0.6–0.9 m。
	for pi in range(0, pole_records.size() - 1):
		var pa: Dictionary = pole_records[pi] as Dictionary
		var pb: Dictionary = pole_records[pi + 1] as Dictionary
		var dist := (pa["pos"] as Vector3).distance_to(pb["pos"] as Vector3)
		if dist > 70.0:
			continue
		var aa: Array = pa["anchors"] as Array
		var bb: Array = pb["anchors"] as Array
		var sag := 0.62 + clampf(dist * 0.006, 0.0, 0.26)
		for k in mini(aa.size(), bb.size()):
			CityUtilityFactory.build_wire(batch, umats, aa[k] as Vector3, bb[k] as Vector3, sag, 0.028 if k < 3 else 0.020, 7)

func get_stats() -> Dictionary:
	return last_stats
