class_name FarmlandField
extends Node3D
## 参数化农田：扭曲 Voronoi 共享曲边 + 贴地土壤/垄沟/水田层 + 近景 MultiMesh 3D 作物。
## - CPU 分类与 GPU 地表着色器使用同一个 field_warp，因此相邻田块的边界严格重合；
## - 田块作物从目录中取，按四季 stages 自动收割为带垄沟露地；
## - 近景实例以相机为中心流式重建，不把 1 km² 的全部作物一次性放进场景。

const Catalog = preload("res://src/scenery/farmland_catalog.gd")
const CropMeshes = preload("res://src/scenery/farmland_crop_meshes.gd")
const GROUND_SHADER = preload("res://src/scenery/farmland_ground.gdshader")
const CROP_SHADER = preload("res://src/scenery/crop.gdshader")

const CAP := 96
const MASK_SIZE := 384
const MASK_RECT := Rect2(-TerrainField.HALF, -TerrainField.HALF, TerrainField.WORLD_SIZE, TerrainField.WORLD_SIZE)
const FIELDS_X := 9
const FIELDS_Z := 10
const STEP_X := 112.0
const STEP_Z := 100.0
const QUALITIES: Array[String] = ["off", "low", "medium", "high"]
const QUALITY_RADIUS := {"low": 62.0, "medium": 92.0, "high": 118.0}
const QUALITY_SPACING := {"low": 2.85, "medium": 2.35, "high": 2.15}
const QUALITY_DENSITY := {"low": 0.58, "medium": 0.86, "high": 1.0}
const QUALITY_LOD_NEAR := {"low": 12.0, "medium": 18.0, "high": 24.0}
const QUALITY_LOD_MID := {"low": 32.0, "medium": 46.0, "high": 60.0}
# [近, 中, 远]：密植作物（水稻）在远处大幅减密，普通作物适度减密；远景网格略放大补轮廓。
const LOD_DENSITY_DENSE := [1.0, 0.30, 0.085]
const LOD_DENSITY_NORMAL := [1.0, 0.72, 0.46]
const LOD_SCALE := [1.0, 1.10, 1.25]
const CROP_LODS := 3

var field: TerrainField
var quality := "medium"
var region := "north"          # "north" 华北一季稻 / "south" 华南双季稻（见 FarmlandCatalog.RICE_REGIONS）
var road_mask_query: Callable = Callable()
var pads: Array = []
var base_seed := 0
var fields: Array = []
## >0 时由全局 LOD 直接指定近/中景半径；<=0 回落到农田质量档自带的值。
var lod_near_override := -1.0
var lod_mid_override := -1.0

var _warp_phase := Vector2.ZERO
var _mask_bytes := PackedByteArray()
var _mask_tex: ImageTexture
var _coverage_noise: FastNoiseLite
var _ground_mesh_instance: MeshInstance3D
var _ground_mat: ShaderMaterial
var _crop_nodes: Dictionary = {}    # key → [LOD0节点, LOD1节点, LOD2节点]
var _crop_mats: Dictionary = {}     # key → 共享材质（三层 LOD 共用）
var _crop_meshes: Dictionary = {}   # key → [LOD0网格, LOD1网格, LOD2网格]
var _crop_tris: Dictionary = {}     # key → [LOD0三角数, LOD1三角数, LOD2三角数]
var _node_crop: Dictionary = {}     # 节点 key → 目录作物 id（水稻拆成 @transplant / @direct 两种）
var _node_method: Dictionary = {}   # 节点 key → 水稻播种方式（其它作物为空）
var _terrace_sites: Array = []      # 山地稻田梯田：参数化等高梯级
var _terrace_owner: Dictionary = {} # 梯田 owner 田块索引集合（非梯田作物免走梯田求值）
var _terrace_nodes: Array = []
var _field_x := PackedFloat32Array()
var _field_z := PackedFloat32Array()
var _cell_info: Dictionary = {}     # 作物格缓存：key → (owner, 边界间距, 遮罩)，跨重建复用
var _dry_cache: Dictionary = {}
var _cell_quality := ""
var _terrace_verts := 0
var _season := -1
var _weather_key := ""
var _wet := 0.0
var _snow := 0.0
var _frost := 0.0
var _snow_thickness := 0.13
var _wind_strength := -1.0
var _wind_dir := Vector2.ZERO
var _last_center := Vector2(1.0e9, 1.0e9)
var _active_instances := 0
var _active_crop_kinds := 0
var _active_triangles := 0
var _lod_counts: Array = [0, 0, 0]
var _last_instance_ms := 0.0
var _last_mask_ms := 0.0
var _last_ground_ms := 0.0
var _field_active_current := 0

func setup(p_field: TerrainField, p_road_mask: Callable, p_pads: Array = [], p_seed: int = 8801, p_quality: String = "medium", p_region: String = "") -> void:
	field = p_field
	road_mask_query = p_road_mask
	pads = p_pads if p_pads != null else []
	base_seed = p_seed
	quality = p_quality if QUALITIES.has(p_quality) else "medium"
	if p_region != "":
		region = _norm_region(p_region)
	_warp_phase = Vector2(fposmod(float(p_seed) * 0.0173 + 0.8, TAU), fposmod(float(p_seed) * 0.0119 + 2.1, TAU))
	_coverage_noise = FastNoiseLite.new()
	_coverage_noise.seed = p_seed + 41
	_coverage_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_coverage_noise.frequency = 0.0036
	_coverage_noise.fractal_octaves = 3
	_generate_fields()
	_rebuild_mask()
	_build_ground()
	_build_terraces()
	_build_bunds()
	_build_crop_nodes()
	_last_center = Vector2(1.0e9, 1.0e9)
	_season = -1
	set_wind(0.18, Vector2(1, 0.3))
	set_weather(0.0, 0.0, 0.0, 0.13)
	set_season(1)
	_apply_quality()

static func _norm_region(r: String) -> String:
	var k := r.strip_edges().to_lower()
	if k == "south" or k == "south_china" or k == "southwest" or k == "south-china":
		return "south"
	return "north"

## 切换区域（华北一季稻 / 华南双季稻）：水稻排程与稻作梯田随区域重排。
func set_region(r: String) -> void:
	var nr := _norm_region(r)
	if nr == region:
		return
	region = nr
	_apply_crop_season()
	_update_ground_state()
	if field != null:
		_update_field_counts()
		_last_center = Vector2(1.0e9, 1.0e9)

func refresh_pads(p_pads: Array = []) -> void:
	if field == null:
		return
	var keep_center := _last_center
	pads = p_pads if p_pads != null else []
	_rebuild_mask()
	_cell_info.clear()
	_dry_cache.clear()
	if _ground_mat != null:
		_ground_mat.set_shader_parameter("farm_mask", _mask_tex)
	_last_center = keep_center
	if keep_center.x < 90000.0 and quality != "off":
		_last_center = Vector2(1.0e9, 1.0e9)
		_rebuild_instances(keep_center)

func set_quality(q: String) -> void:
	if not QUALITIES.has(q):
		return
	quality = q
	_apply_quality()

## 全局 LOD 驱动的近/中景半径；草地与农田不再各自拥有独立 LOD 档。
static func global_radii(view_m: float) -> Vector2:
	return Vector2(clampf(view_m * 0.064, 14.0, 44.0), clampf(view_m * 0.13, 32.0, 90.0))

func set_lod_radii(near_m: float, mid_m: float) -> void:
	var nr := near_m if near_m > 0.0 else -1.0
	var mr := mid_m if mid_m > nr and nr > 0.0 else -1.0
	if is_equal_approx(nr, lod_near_override) and is_equal_approx(mr, lod_mid_override):
		return
	lod_near_override = nr
	lod_mid_override = mr
	_apply_quality()

func lod_near_m() -> float:
	if lod_near_override > 0.0:
		return lod_near_override
	return float(QUALITY_LOD_NEAR.get(quality, 18.0))

func lod_mid_m() -> float:
	if lod_mid_override > 0.0:
		return lod_mid_override
	return float(QUALITY_LOD_MID.get(quality, 46.0))
func _all_crop_nodes() -> Array:
	var out: Array = []
	for arr_v in _crop_nodes.values():
		for node in (arr_v as Array):
			if node != null and is_instance_valid(node):
				out.append(node)
	return out

func _apply_quality() -> void:
	var nodes := _all_crop_nodes()
	if quality == "off":
		for node in nodes:
			(node as MultiMeshInstance3D).visible = false
		_active_instances = 0
		_active_crop_kinds = 0
		_active_triangles = 0
		_lod_counts = [0, 0, 0]
		return
	for node in nodes:
		var mmi := node as MultiMeshInstance3D
		if mmi != null:
			mmi.visible = mmi.multimesh != null and mmi.multimesh.instance_count > 0
	_last_center = Vector2(1.0e9, 1.0e9)

func set_weather(wet: float, snow: float, frost: float = 0.0, thickness_m: float = 0.13) -> void:
	var w := clampf(wet, 0.0, 1.0)
	var sn := clampf(maxf(snow, frost * 0.45), 0.0, 1.0)
	var fr := clampf(frost, 0.0, 1.0)
	var th := clampf(thickness_m, 0.02, 0.40)
	var key := "%.2f:%.2f:%.2f:%.3f" % [w, sn, fr, th]
	if key == _weather_key:
		return
	_weather_key = key
	_wet = w
	_snow = sn
	_frost = fr
	_snow_thickness = th
	for mat in _crop_mats.values():
		var sm := mat as ShaderMaterial
		if sm == null:
			continue
		sm.set_shader_parameter("wetness", _wet)
		sm.set_shader_parameter("snow_cover", _snow)
		sm.set_shader_parameter("snow_thickness_m", _snow_thickness)
	if _ground_mat != null:
		_ground_mat.set_shader_parameter("wetness", _wet)
		_ground_mat.set_shader_parameter("frost", _frost)
		_ground_mat.set_shader_parameter("snow_cover", _snow)
		_ground_mat.set_shader_parameter("snow_thickness_m", _snow_thickness)

func set_wind(strength01: float, dir: Vector2) -> void:
	var s := clampf(strength01, 0.0, 1.0)
	var d := dir.normalized() if dir.length_squared() > 1e-8 else Vector2(1.0, 0.3)
	if absf(s - _wind_strength) < 0.006 and d.dot(_wind_dir) > 0.9994:
		return
	_wind_strength = s
	_wind_dir = d
	if _ground_mat != null:
		_ground_mat.set_shader_parameter("wind_dir", d)
	for mat in _crop_mats.values():
		var sm := mat as ShaderMaterial
		if sm == null:
			continue
		sm.set_shader_parameter("wind_strength", s)
		sm.set_shader_parameter("wind_dir", d)

func set_season(s: int) -> void:
	var ns := clampi(s, 0, 3)
	if ns == _season:
		return
	_dry_cache.clear()
	_season = ns
	_apply_crop_season()
	_update_ground_state()
	if field != null:
		_update_field_counts()
		_last_center = Vector2(1.0e9, 1.0e9)

## 把当前季节写进每个作物材质；水稻按 区域×播种方式 取自己的花/穗/成熟度。
func _apply_crop_season() -> void:
	var ns := clampi(_season, 0, 3)
	for key in _crop_mats.keys():
		var k := String(key)
		var mat: ShaderMaterial = _crop_mats.get(k, null)
		if mat == null:
			continue
		var cid := String(_node_crop.get(k, ""))
		var crop: Dictionary = Catalog.by_id(cid)
		var bloom_v := 0.0
		var fruit_v := 0.0
		var ripe_v := 0.0
		if cid == "rice":
			var method := String(_node_method.get(k, "transplant"))
			bloom_v = Catalog.rice_phase(region, method, ns, "bloom")
			fruit_v = Catalog.rice_phase(region, method, ns, "fruit")
			ripe_v = Catalog.rice_phase(region, method, ns, "ripe")
		else:
			bloom_v = Catalog.season_value(crop, "bloom", ns)
			fruit_v = Catalog.season_value(crop, "fruit", ns)
			ripe_v = Catalog.season_value(crop, "ripe", ns)
		mat.set_shader_parameter("season", float(ns))
		mat.set_shader_parameter("bloom", bloom_v)
		mat.set_shader_parameter("fruit", fruit_v)
		mat.set_shader_parameter("ripe", ripe_v)

## 相机移动后按阈值重建近景；无位置变化时直接返回。
func update_streaming(center_pos: Vector3, force: bool = false) -> void:
	if field == null or quality == "off":
		return
	var c := Vector2(center_pos.x, center_pos.z)
	var threshold := clampf(lod_near_m() * 0.32, 5.0, 12.0)
	if not force and c.distance_squared_to(_last_center) < threshold * threshold:
		return
	_last_center = c
	_rebuild_instances(c)

func get_stats() -> Dictionary:
	var crop_names := PackedStringArray()
	for f in fields:
		var crop: Dictionary = Catalog.CROPS[int(f["crop_idx"])]
		var nm := String(crop["name"])
		if not crop_names.has(nm):
			crop_names.append(nm)
	return {
		"fields": fields.size(),
		"crop_catalog": Catalog.count(),
		"field_crop_kinds": crop_names.size(),
		"active_fields": _field_active_current,
		"active_instances": _active_instances,
		"active_crop_kinds": _active_crop_kinds,
		"active_triangles": _active_triangles,
		"lod_counts": Array(_lod_counts),
		"lod_near_m": lod_near_m() if quality != "off" else 0.0,
		"lod_mid_m": lod_mid_m() if quality != "off" else 0.0,
		"quality": quality,
		"radius": float(QUALITY_RADIUS.get(quality, 0.0)) if quality != "off" else 0.0,
		"season": _season,
		"mask_ms": _last_mask_ms,
		"instance_ms": _last_instance_ms,
		"ground_ms": _last_ground_ms,
		"crop_names": Array(crop_names),
		"region": region,
		"terrace_hills": _terrace_sites.size(),
		"terrace_verts": _terrace_verts,
	}

func mask_at(x: float, z: float) -> float:
	if _mask_bytes.is_empty():
		return 0.0
	var fx := (x - MASK_RECT.position.x) / MASK_RECT.size.x * float(MASK_SIZE - 1)
	var fz := (z - MASK_RECT.position.y) / MASK_RECT.size.y * float(MASK_SIZE - 1)
	if fx < 0.0 or fz < 0.0 or fx > float(MASK_SIZE - 1) or fz > float(MASK_SIZE - 1):
		return 0.0
	var ix := clampi(int(round(fx)), 0, MASK_SIZE - 1)
	var iz := clampi(int(round(fz)), 0, MASK_SIZE - 1)
	return float(_mask_bytes[iz * MASK_SIZE + ix]) / 255.0

func grass_mask_at(x: float, z: float) -> float:
	return 1.0 - smoothstep(0.04, 0.55, mask_at(x, z))

func block_scenery_at(x: float, z: float, clearance: float = 0.0) -> bool:
	if mask_at(x, z) < 0.22:
		return false
	# 林缘/农舍与田边留出足够净空，避免树冠压到田埂和作物。
	var r := maxf(clearance, 4.0) * 0.72
	for o in [Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		if mask_at(x + o.x, z + o.y) > 0.12:
			return true
	return false

func warp_at(x: float, z: float) -> Vector2:
	return Vector2(
		sin(z * 0.0105 + x * 0.0031 + _warp_phase.x) * 7.5 + sin(z * 0.0240 - x * 0.0080 + 1.7) * 2.6 + sin((x + z) * 0.0390 + 0.4) * 0.7,
		cos(x * 0.0112 - z * 0.0038 + _warp_phase.y) * 7.5 + cos(x * 0.0220 + z * 0.0070 + 2.2) * 2.6 + cos((x - z) * 0.0360 + 1.1) * 0.7)

## 返回 [田块索引, 最近两条 Voronoi 边界的间距(m)]；间隙越大越靠田块内部。
func classify_at(x: float, z: float) -> Array:
	var w := warp_at(x, z)
	var qx := x + w.x
	var qz := z + w.y
	var d1 := 1.0e20
	var d2 := 1.0e20
	var bi := -1
	if _field_x.is_empty():
		return [-1, 1.0e20]
	# 田心按 9x10 抖动格排布；最近和次近田心都在 q 对应格子的 3x3 邻域内（与着色器同法）。
	var cx := clampi(int(round((qx + 448.0) / STEP_X)), 0, FIELDS_X - 1)
	var cz := clampi(int(round((qz + 450.0) / STEP_Z)), 0, FIELDS_Z - 1)
	for oz in range(-1, 2):
		var iz := cz + oz
		if iz < 0 or iz >= FIELDS_Z:
			continue
		for ox in range(-1, 2):
			var ix := cx + ox
			if ix < 0 or ix >= FIELDS_X:
				continue
			var i := iz * FIELDS_X + ix
			var dx: float = qx - _field_x[i]
			var dz: float = qz - _field_z[i]
			var d := dx * dx + dz * dz
			if d < d1:
				d2 = d1
				d1 = d
				bi = i
			elif d < d2:
				d2 = d
	return [bi, sqrt(maxf(d2, 0.0)) - sqrt(maxf(d1, 0.0))]

func _generate_fields() -> void:
	fields.clear()
	_cell_info.clear()
	_dry_cache.clear()
	_cell_quality = ""
	var rng := RandomNumberGenerator.new()
	rng.seed = base_seed * 7919 + 3107
	# 先保证目录里每一种作物至少出现一次，再按权重补足到 90 块。
	var bag: Array = []
	for c in Catalog.CROPS:
		bag.append(String(c["id"]))
	var total_weight := 0
	for c in Catalog.CROPS:
		total_weight += int(c.get("weight", 5))
	while bag.size() < FIELDS_X * FIELDS_Z:
		var pick := rng.randi_range(0, maxi(total_weight - 1, 0))
		for c in Catalog.CROPS:
			pick -= int(c.get("weight", 5))
			if pick < 0:
				bag.append(String(c["id"]))
				break
	# Fisher-Yates 确定性洗牌
	for i in range(bag.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = bag[i]
		bag[i] = bag[j]
		bag[j] = tmp
	var k := 0
	for iz in FIELDS_Z:
		for ix in FIELDS_X:
			var x := -STEP_X * float(FIELDS_X - 1) * 0.5 + float(ix) * STEP_X + rng.randf_range(-30.0, 30.0)
			var z := -STEP_Z * float(FIELDS_Z - 1) * 0.5 + float(iz) * STEP_Z + rng.randf_range(-27.0, 27.0)
			var cid := String(bag[k])
			var ci := Catalog.index_of(cid)
			k += 1
			var crop: Dictionary = Catalog.CROPS[ci]
			var row_angle := rng.randf_range(-0.46, 0.46)
			var soil_c: Color = Catalog.color3(crop.get("soil"), Color(0.33, 0.24, 0.15))
			var v := rng.randf_range(0.84, 1.14)
			soil_c = Color(soil_c.r * v, soil_c.g * v, soil_c.b * v)
			var fallow: bool = rng.randf() < float(crop.get("winter_fallow", 0.0))
			# 水稻统一按 区域×播种方式 排程；这里定下每块稻田是移栽还是直播。
			var rice_method := ""
			if cid == "rice":
				rice_method = "transplant" if rng.randf() < 0.62 else "direct"
			fields.append({
				"x": x, "z": z, "crop_idx": ci, "row_angle": row_angle,
				"soil": soil_c, "winter_fallow": fallow, "rice_method": rice_method,
			})
	_field_x.resize(fields.size())
	_field_z.resize(fields.size())
	for i in fields.size():
		_field_x[i] = float(fields[i]["x"])
		_field_z[i] = float(fields[i]["z"])
	_update_field_counts()

func _field_stage(idx: int) -> float:
	var f: Dictionary = fields[idx]
	var crop: Dictionary = Catalog.CROPS[int(f["crop_idx"])]
	if String(crop["id"]) == "rice":
		# 水稻：区域（华北一季 / 华南双季）× 播种方式（移栽 / 直播）决定当季长势；冬季未播种 = 0。
		return Catalog.rice_phase(region, String(f.get("rice_method", "transplant")), maxi(_season, 0), "stages")
	var st := Catalog.season_value(crop, "stages", maxi(_season, 0))
	if _season == 3 and bool(f.get("winter_fallow", false)):
		st = 0.0
	return st

func _field_state(idx: int) -> float:
	# 0=收割露地/留茬，1=旱作，2=水稻/藕田（有苗），3=精耕菜地，4=未播种的泡田水面。
	var st := _field_stage(idx)
	var f: Dictionary = fields[idx]
	var crop: Dictionary = Catalog.CROPS[int(f["crop_idx"])]
	if st <= 0.02:
		if Catalog.is_paddy(crop):
			return 4.0
		return 0.0
	if Catalog.is_paddy(crop):
		return 2.0
	if String(crop.get("group", "")) == "蔬菜" or String(crop.get("group", "")).begins_with("水生蔬菜"):
		return 3.0
	return 1.0

func _update_field_counts() -> void:
	var n := 0
	for i in fields.size():
		if _field_stage(i) > 0.02:
			n += 1
	_field_active_current = n

var _part_areas := {}

func _lod0_tint(key: String) -> Color:
	var mat: ShaderMaterial = _crop_mats[key]
	if not _part_areas.has(key):
		var mesh: ArrayMesh = _crop_meshes[key][0]
		var arrays := mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var parts: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var areas := {}
		for j in range(0, vertices.size() if indices.is_empty() else indices.size(), 3):
			var a := j if indices.is_empty() else indices[j]
			var b := j+1 if indices.is_empty() else indices[j+1]
			var c := j+2 if indices.is_empty() else indices[j+2]
			var part := roundi(parts[a].x)
			var area := (vertices[b]-vertices[a]).cross(vertices[c]-vertices[a]).length()
			areas[part] = areas.get(part, 0.0) + area
		_part_areas[key] = areas
	var ripe := float(mat.get_shader_parameter("ripe"))
	var bloom := float(mat.get_shader_parameter("bloom"))
	var fruit := float(mat.get_shader_parameter("fruit"))
	var mature: Color = mat.get_shader_parameter("mature_color").srgb_to_linear()
	var leaf: Color = mat.get_shader_parameter("leaf_color").srgb_to_linear().lerp(mature, ripe * 0.74)
	var total := 0.0
	var result := Color(0,0,0,0)
	for id in _part_areas[key]:
		var weight := float(_part_areas[key][id])
		var part := int(id)
		if part >= 7:
			weight *= bloom * 0.31
			part = 3 if part == 7 else part - 7
		elif (part == 1 and bloom < 0.35) or (part == 2 and fruit < 0.25):
			continue
		var tint := leaf
		match part:
			1: tint = mat.get_shader_parameter("flower_color").srgb_to_linear() * Color.WHITE.lerp(Color(0.75,0.68,0.48), ripe * 0.5)
			2: tint = mat.get_shader_parameter("fruit_color").srgb_to_linear().lerp(mature, maxf(0, (ripe - 0.55) * 0.45))
			3: tint = mat.get_shader_parameter("stem_color").srgb_to_linear().lerp(mature * 0.72, ripe * 0.48)
			5: tint = leaf.lerp(Color(0.38,0.51,0.16), 0.35)
			6: tint *= 0.91
		result += tint * weight
		total += weight
	return result / total if total > 0.0 else leaf

func _update_ground_state() -> void:
	if _ground_mat == null or fields.is_empty():
		return
	var states := PackedFloat32Array()
	states.resize(CAP)
	var canopy := PackedVector4Array()
	canopy.resize(CAP)
	var heights := PackedFloat32Array()
	heights.resize(CAP)
	var colors := {}
	for i in fields.size():
		states[i] = _field_state(i)
		var crop: Dictionary = Catalog.CROPS[int(fields[i]["crop_idx"])]
		var key := String(crop.id)
		if key == "rice":
			key += "@" + String(fields[i].rice_method)
		var stage := _field_stage(i)
		if stage <= 0.02 or not _crop_mats.has(key):
			continue
		if not colors.has(key):
			colors[key] = _lod0_tint(key)
		var tint: Color = colors[key]
		canopy[i] = Vector4(tint.r, tint.g, tint.b, stage)
		heights[i] = _crop_meshes[key][0].get_aabb().size.y * (0.48 + 0.52 * stage) * 0.78
	_ground_mat.set_shader_parameter("field_height", heights)
	_ground_mat.set_shader_parameter("field_canopy", canopy)
	_ground_mat.set_shader_parameter("field_state", states)

func _rebuild_mask() -> void:
	var t0 := Time.get_ticks_msec()
	var n := MASK_SIZE
	var bytes := PackedByteArray()
	bytes.resize(n * n)
	var ox := MASK_RECT.position.x
	var oz := MASK_RECT.position.y
	var sx := MASK_RECT.size.x / float(n)
	var sz := MASK_RECT.size.y / float(n)
	for iz in n:
		var z := oz + (float(iz) + 0.5) * sz
		var row := iz * n
		for ix in n:
			var x := ox + (float(ix) + 0.5) * sx
			var d := field.distance_to_track(x, z)
			var m := smoothstep(25.0, 34.0, d)
			if m > 0.0:
				# 片区级农田覆盖带：留出成片草甸/林缘，避免整张地图都是耕地。
				var cv := _coverage_noise.get_noise_2d(x, z)
				m *= smoothstep(-0.14, 0.10, cv)
			if m > 0.0:
				var edge := minf(471.0 - absf(x), 471.0 - absf(z))
				m *= smoothstep(0.0, 20.0, edge)
			if m > 0.0 and road_mask_query.is_valid():
				m *= clampf(float(road_mask_query.call(x, z)), 0.0, 1.0)
			if m > 0.0 and not pads.is_empty():
				for pad in pads:
					var pd: Dictionary = pad
					if bool(pd.get("yard", false)):
						continue
					var dx := x - float(pd.get("x", 0.0))
					var dz := z - float(pd.get("z", 0.0))
					var r := float(pd.get("radius", 3.0))
					var rr := r + float(pd.get("blend", 7.0)) * 0.8 + 3.5
					var dist := sqrt(dx * dx + dz * dz)
					if dist < rr:
						m *= smoothstep(r * 0.95, rr, dist)
						if m <= 0.002:
							break
			bytes[row + ix] = int(round(clampf(m, 0.0, 1.0) * 255.0))
	_mask_bytes = bytes
	var img := Image.create_from_data(n, n, false, Image.FORMAT_R8, bytes)
	_mask_tex = ImageTexture.create_from_image(img)
	_last_mask_ms = float(Time.get_ticks_msec() - t0)

func _build_ground() -> void:
	var t0 := Time.get_ticks_msec()
	if _ground_mesh_instance != null and is_instance_valid(_ground_mesh_instance):
		remove_child(_ground_mesh_instance)
		_ground_mesh_instance.queue_free()
	field.ensure_baked()
	var cols := TerrainField.COLS
	var rows := TerrainField.ROWS
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	verts.resize(cols * rows)
	norms.resize(cols * rows)
	for iz in rows:
		var z := -TerrainField.HALF + float(iz) * TerrainField.CELL_SIZE
		for ix in cols:
			var x := -TerrainField.HALF + float(ix) * TerrainField.CELL_SIZE
			var k := iz * cols + ix
			verts[k] = Vector3(x, field.grid_height(ix, iz) + 0.045, z)
			norms[k] = field.grid_normal(ix, iz)
	for iz in rows - 1:
		for ix in cols - 1:
			var center := (Vector2(ix,iz)+Vector2.ONE*0.5)*TerrainField.CELL_SIZE-Vector2.ONE*TerrainField.HALF
			if not field.in_bounds(center.x,center.y,2.0): continue
			var a := iz * cols + ix
			var b := a + 1
			var c := a + cols
			var d := c + 1
			idx.append(a); idx.append(b); idx.append(c)
			idx.append(b); idx.append(d); idx.append(c)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	if not idx.is_empty(): mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_ground_mat = ShaderMaterial.new()
	_ground_mat.shader = GROUND_SHADER
	_ground_mat.set_shader_parameter("wind_dir", _wind_dir)
	_ground_mat.set_shader_parameter("farm_mask", _mask_tex)
	_ground_mat.set_shader_parameter("soil_detail", preload("res://assets/textures/terrain/forrest_ground_01_Diffuse_2k.jpg"))
	_ground_mat.set_shader_parameter("soil_normal", preload("res://assets/textures/terrain/forrest_ground_01_nor_gl_2k.jpg"))
	_ground_mat.set_shader_parameter("mask_rect", Vector4(MASK_RECT.position.x, MASK_RECT.position.y, MASK_RECT.size.x, MASK_RECT.size.y))
	_ground_mat.set_shader_parameter("warp_phase", _warp_phase)
	_ground_mat.set_shader_parameter("field_count", fields.size())
	_ground_mat.set_shader_parameter("field_grid", Vector2i(FIELDS_X, FIELDS_Z))
	_ground_mat.set_shader_parameter("season", float(maxi(_season, 0)))
	_ground_mat.set_shader_parameter("mask_height_bias", 0.045)
	_apply_ground_static_uniforms()
	if not idx.is_empty(): mesh.surface_set_material(0, _ground_mat)
	_ground_mat.set_shader_parameter("retention", 0.93)
	_ground_mat.set_shader_parameter("snow_cover", _snow)
	_ground_mat.set_shader_parameter("snow_thickness_m", _snow_thickness)
	var snow_tex := load("res://assets/textures/terrain/snow_ground_Diffuse_2k.jpg") as Texture2D
	if snow_tex != null:
		_ground_mat.set_shader_parameter("snow_tex", snow_tex)
	_ground_mesh_instance = MeshInstance3D.new()
	_ground_mesh_instance.name = "FarmlandGround"
	_ground_mesh_instance.mesh = mesh
	_ground_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ground_mesh_instance)
	_attach_canopy(_ground_mesh_instance)
	_last_ground_ms = float(Time.get_ticks_msec() - t0)

func _attach_canopy(base: MeshInstance3D) -> void:
	var layer := MeshInstance3D.new()
	layer.name = "DistantCanopy"
	layer.mesh = base.mesh
	layer.material_override = _ground_mat
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.extra_cull_margin = 5.0
	base.add_child(layer)
	layer.set_instance_shader_parameter("is_canopy", true)

func _apply_ground_static_uniforms() -> void:
	if _ground_mat == null:
		return
	var centers := PackedVector2Array()
	var rows_v := PackedVector2Array()
	var colors := PackedVector3Array()
	var spacings := PackedFloat32Array()
	centers.resize(CAP); rows_v.resize(CAP); colors.resize(CAP); spacings.resize(CAP)
	for i in CAP:
		centers[i] = Vector2(99999.0, 99999.0)
		rows_v[i] = Vector2(1.0, 0.0)
		colors[i] = Vector3(0.3, 0.22, 0.14)
		spacings[i] = 0.4
	for i in fields.size():
		var f: Dictionary = fields[i]
		var crop: Dictionary = Catalog.CROPS[int(f["crop_idx"])]
		var a := float(f["row_angle"])
		centers[i] = Vector2(float(f["x"]), float(f["z"]))
		rows_v[i] = Vector2(cos(a), sin(a))
		var sc: Color = f["soil"]
		colors[i] = Vector3(sc.r, sc.g, sc.b)
		spacings[i] = float(crop.get("row_spacing", 0.45))
	_ground_mat.set_shader_parameter("field_centers", centers)
	_ground_mat.set_shader_parameter("field_rows", rows_v)
	_ground_mat.set_shader_parameter("field_colors", colors)
	_ground_mat.set_shader_parameter("field_row_spacing", spacings)
	_update_ground_state()

## ---- 山地稻田梯田：在选中的稻田上叠加参数化等高梯级（椭圆/起伏轮廓的梯级山包） ----
## 轮廓 = 带扰动的椭圆等高线；每级台面等高，外沿一道田埂唇边，梯壁/田埂用顶点色标出（不反光）。
## 只有台面抬升（始终高于原地形），不会挖穿地形；半径取整块落在本田内的最大值，不越界。
func _build_terrace_sites() -> void:
	_terrace_sites.clear()
	if field == null or _mask_bytes.is_empty():
		return
	var chips: Array = []
	for i in fields.size():
		var fd: Dictionary = fields[i]
		var crop: Dictionary = Catalog.CROPS[int(fd["crop_idx"])]
		if String(crop["id"]) != "rice":
			continue
		var x := float(fd["x"])
		var z := float(fd["z"])
		if mask_at(x, z) < 0.76:
			continue
		var elong := 0.80 + 0.14 * _hash01(i, 13, 211)
		var best_r := 0.0
		for r_v in [34.0, 29.0, 24.0, 19.0, 16.0]:
			var r := float(r_v)
			var fits := true
			for k in 16:
				var a := TAU * float(k) / 16.0
				var px := x + cos(a) * r * 1.30
				var pz := z + sin(a) * r * elong * 1.30
				var cl: Array = classify_at(px, pz)
				if int(cl[0]) != i or float(cl[1]) < 6.0:
					fits = false
					break
			if fits:
				best_r = r
				break
		if best_r < 15.0:
			continue
		# 有意选地势偏高的稻田（高程 + 哈希扰动打分）。
		var score := field.mesh_height_at(x, z) + _hash01(i, 73, 919) * 1.35
		chips.append({"idx": i, "x": x, "z": z, "r": best_r, "elong": elong, "score": score})
	chips.sort_custom(func(a, b): return float(a["score"]) > float(b["score"]))
	# 至少给地图留一块普通稻田（不把全部稻田都做成梯田）。
	var cap := 3 if region == "south" else 2
	var want := clampi(chips.size() - 1, 0, cap)
	for k in want:
		var c: Dictionary = chips[k]
		var idx := int(c["idx"])
		var step := 0.9
		var tiers := 4 + int(_hash01(idx, 11, 303) * 2.0)     # 4~5 级台面
		var r := float(c["r"])
		var ang := _hash01(idx, 17, 131) * PI
		var sa_sub := _hash01(idx, 29, 191) * TAU
		_terrace_sites.append({
			"owner": idx, "x": float(c["x"]), "z": float(c["z"]), "r": r,
			"elong": float(c["elong"]), "ang": ang,
			"h": step * (float(tiers) + 0.95), "step": step,
			"w1": 0.07 + 0.05 * _hash01(idx, 3, 71), "w2": 0.045 + 0.04 * _hash01(idx, 5, 83),
			"w3": 0.025 + 0.03 * _hash01(idx, 19, 151),
			"p1": _hash01(idx, 7, 97) * TAU, "p2": _hash01(idx, 9, 109) * TAU, "p3": _hash01(idx, 23, 173) * TAU,
			# 次峰：与主峰连成一个花生形山包，等高线不对称、更自然
			"x2": float(c["x"]) + cos(sa_sub) * r * 0.52, "z2": float(c["z"]) + sin(sa_sub) * r * 0.52,
			"r2": r * (0.52 + 0.12 * _hash01(idx, 31, 197)),
			"h2": step * (float(tiers) * 0.72 + 0.80), "ang2": ang + 0.6 * (_hash01(idx, 37, 213) - 0.5),
			"elong2": float(c["elong"]) * 0.9,
		})

## 单峰归一化高度：椭圆（长轴 r，短轴 r*elong）+ 角度扰动 → dn ∈ [0,1)，raw = h*(1-dn)。
func _terrace_bump(x: float, z: float, cx: float, cz: float, r: float, elong: float, ang: float, h: float, w1: float, w2: float, w3: float, p1: float, p2: float, p3: float) -> float:
	var dx := x - cx
	var dz := z - cz
	if dx * dx + dz * dz > r * r * (1.0 + w1 + w2 + w3) * (1.0 + w1 + w2 + w3):
		return 0.0
	var ca := cos(ang)
	var sa := sin(ang)
	var u := dx * ca + dz * sa
	var v := (-dx * sa + dz * ca) / elong
	var dn := sqrt(u * u + v * v) / r
	if dn >= 1.0:
		return 0.0
	var a := atan2(v, u)
	dn *= 1.0 + w1 * sin(a * 2.0 + p1) + w2 * sin(a * 3.0 + p2) + w3 * sin(a * 5.0 + p3)
	if dn >= 1.0:
		return 0.0
	return h * (1.0 - dn)

## 返回 [梯田相对原地形的抬升高度, 田埂唇边系数]；owner 给定时只有该田块能命中梯田。
func _terrace_eval(x: float, z: float, owner: int = -1) -> Vector2:
	if owner >= 0 and not _terrace_owner.has(owner):
		return Vector2.ZERO
	for s in _terrace_sites:
		if owner >= 0 and int(s["owner"]) != owner:
			continue
		var raw := _terrace_bump(x, z, float(s["x"]), float(s["z"]), float(s["r"]), float(s["elong"]), float(s["ang"]), float(s["h"]),
			float(s["w1"]), float(s["w2"]), float(s["w3"]), float(s["p1"]), float(s["p2"]), float(s["p3"]))
		var raw2 := _terrace_bump(x, z, float(s["x2"]), float(s["z2"]), float(s["r2"]), float(s["elong2"]), float(s["ang2"]), float(s["h2"]),
			float(s["w1"]) * 0.8, float(s["w2"]) * 0.8, float(s["w3"]) * 0.8, float(s["p1"]) + 1.3, float(s["p2"]) + 2.1, float(s["p3"]) + 0.7)
		raw = maxf(raw, raw2)
		if raw <= 0.02:
			continue
		var step := float(s["step"])
		var q := floorf(raw / step) * step
		var frac := raw - q
		# 每级外沿（frac 小的一侧）一道隆起田埂：约 0.25 m 高、2 m 宽的土埂/草埂。
		var lip := (1.0 - smoothstep(0.0, 0.42, frac)) * smoothstep(0.0, 0.045, frac)
		return Vector2(q + lip * step * 0.28, lip)
	return Vector2.ZERO

func terrace_height_at(x: float, z: float, owner: int = -1) -> float:
	return _terrace_eval(x, z, owner).x

## 农田可见地表高度（含梯田抬升）：作物落脚与梯田网格共用同一函数。
func ground_height_at(x: float, z: float, owner: int = -1) -> float:
	var h := field.mesh_height_at(x, z) if field != null else 0.0
	var th := terrace_height_at(x, z, owner)
	return h + maxf(th, 0.0)

func _build_terraces() -> void:
	_build_terrace_sites()
	_terrace_owner.clear()
	for ts in _terrace_sites:
		_terrace_owner[int(ts["owner"])] = true
	for n in _terrace_nodes:
		if n != null and is_instance_valid(n):
			remove_child(n)
			n.queue_free()
	_terrace_nodes.clear()
	_terrace_verts = 0
	if _terrace_sites.is_empty() or _ground_mat == null or field == null:
		return
	var cell := 1.0
	for s in _terrace_sites:
		var rr := float(s["r"]) * 1.36 + 1.0
		var n := int(ceil(2.0 * rr / cell)) + 1
		var x0 := float(s["x"]) - rr
		var z0 := float(s["z"]) - rr
		var owner := int(s["owner"])
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		var cols := PackedColorArray()
		var idxs := PackedInt32Array()
		var raised := PackedByteArray()
		verts.resize(n * n)
		norms.resize(n * n)
		cols.resize(n * n)
		raised.resize(n * n)
		var e := 0.55
		for iz in n:
			var z := z0 + float(iz) * cell
			for ix in n:
				var x := x0 + float(ix) * cell
				var k := iz * n + ix
				var ev := _terrace_eval(x, z, owner)
				var th := ev.x
				var base := field.mesh_height_at(x, z)
				verts[k] = Vector3(x, base + 0.045 + th + (0.035 if th > 0.0 else 0.0), z)
				raised[k] = 1 if th > 0.0 else 0
				var hx := field.mesh_height_at(x + e, z) + _terrace_eval(x + e, z, owner).x
				var hxm := field.mesh_height_at(x - e, z) + _terrace_eval(x - e, z, owner).x
				var hz := field.mesh_height_at(x, z + e) + _terrace_eval(x, z + e, owner).x
				var hzm := field.mesh_height_at(x, z - e) + _terrace_eval(x, z - e, owner).x
				norms[k] = Vector3(-(hx - hxm) / (2.0 * e), 1.0, -(hz - hzm) / (2.0 * e)).normalized()
				# 顶点色：1=普通台面（画水/土纹理），0=梯壁/田埂（不反光的湿土草皮）。
				var thx1 := _terrace_eval(x + 0.7, z, owner).x
				var thx0 := _terrace_eval(x - 0.7, z, owner).x
				var thz1 := _terrace_eval(x, z + 0.7, owner).x
				var thz0 := _terrace_eval(x, z - 0.7, owner).x
				var tslope := sqrt((thx1 - thx0) * (thx1 - thx0) + (thz1 - thz0) * (thz1 - thz0)) / 1.4
				var riser := clampf((tslope - 0.22) / 0.30, 0.0, 1.0)
				var bund := clampf(maxf(riser * 1.15, ev.y), 0.0, 1.0)
				cols[k] = Color(1.0 - bund, 1.0 - bund, 1.0 - bund, 1.0)
		for iz in n - 1:
			for ix in n - 1:
				var a := iz * n + ix
				var b := a + 1
				var c := a + n
				var d := c + 1
				if raised[a] == 0 and raised[b] == 0 and raised[c] == 0 and raised[d] == 0:
					continue
				idxs.append(a); idxs.append(b); idxs.append(c)
				idxs.append(b); idxs.append(d); idxs.append(c)
		if idxs.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_INDEX] = idxs
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.name = "TerraceHill_%d" % owner
		mi.mesh = mesh
		mi.material_override = _ground_mat
		_attach_canopy(mi)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_terrace_nodes.append(mi)
		_terrace_verts += n * n

# 在扭曲域裁剪两田心的垂直平分线，每条共享边只建一次。
func _build_bunds() -> void:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var offset := 0
	for i in fields.size():
		var a := Vector2(_field_x[i], _field_z[i])
		for j in range(i + 1, fields.size()):
			var b := Vector2(_field_x[j], _field_z[j])
			if a.distance_squared_to(b) > 300.0 * 300.0:
				continue
			var mid := (a + b) * 0.5
			var axis := (b - a).normalized().orthogonal()
			var lo := -155.0
			var hi := 155.0
			for k in fields.size():
				if k == i or k == j:
					continue
				var c := Vector2(_field_x[k], _field_z[k])
				var limit := mid.distance_squared_to(c) - mid.distance_squared_to(a)
				var rate := 2.0 * axis.dot(c - a)
				if rate > 0.0001:
					hi = minf(hi, limit / rate)
				elif rate < -0.0001:
					lo = maxf(lo, limit / rate)
				elif limit < 0.0:
					hi = lo
				if hi <= lo:
					break
			if hi <= lo:
				continue
			var steps := ceili((hi - lo) / 0.9)
			var previous := Vector2.ZERO
			for s in steps + 1:
				var q := mid + axis * lerpf(lo, hi, float(s) / steps)
				var point := q
				for iteration in 5:
					point = q - warp_at(point.x, point.y)
				if s > 0:
					_add_bund_segment(mesh, previous, point, axis.orthogonal(), offset)
					offset += 8
				previous = point
	if offset == 0:
		return
	var banks := MeshInstance3D.new()
	banks.name = "FieldBunds"
	banks.mesh = mesh.commit()
	banks.material_override = _ground_mat
	add_child(banks)

func _add_bund_segment(mesh: SurfaceTool, a: Vector2, b: Vector2, side: Vector2, offset: int) -> void:
	const PROFILE := [-0.46, -0.23, 0.23, 0.46]
	for pt: Vector2 in [a, b]:
		var h := 0.23 + 0.035 * sin(pt.x * 0.83 + pt.y * 0.56)
		for lane in 4:
			var edge := lane == 0 or lane == 3
			var p := pt + side * float(PROFILE[lane])
			var y := field.mesh_height_at(p.x, p.y) + (0.01 if edge else h + 0.045)
			var slope := (-1.0 if lane < 2 else 1.0) * (1.0 if edge else 0.32)
			mesh.set_normal(Vector3(side.x * slope, 1.0, side.y * slope).normalized())
			mesh.set_color(Color(0.0, 0.0 if edge else 1.0, 0.0))
			mesh.add_vertex(Vector3(p.x, y, p.y))
	for lane in 3:
		for index in [0, 1, 4, 4, 1, 5]:
			mesh.add_index(offset + lane + index)

func _build_crop_nodes() -> void:
	for arr_v in _crop_nodes.values():
		for n in (arr_v as Array):
			if n != null and is_instance_valid(n):
				remove_child(n)
				n.queue_free()
	_crop_nodes.clear()
	_crop_mats.clear()
	_crop_meshes.clear()
	_part_areas.clear()
	_crop_tris.clear()
	_node_crop.clear()
	_node_method.clear()
	for ci in Catalog.CROPS.size():
		var crop: Dictionary = Catalog.CROPS[ci]
		var id := String(crop["id"])
		# 水稻分「移栽」「直播」两套材质实例：两套株位/长势不同，同一块田里不会混。
		var suffixes: Array = [""]
		if id == "rice":
			suffixes = ["@transplant", "@direct"]
		for suf_v in suffixes:
			var suf := String(suf_v)
			var key := id + suf
			var mat := ShaderMaterial.new()
			mat.shader = CROP_SHADER
			mat.set_shader_parameter("leaf_color", Catalog.color3(crop.get("leaf")))
			mat.set_shader_parameter("mature_color", Catalog.color3(crop.get("mature")))
			mat.set_shader_parameter("fruit_color", Catalog.color3(crop.get("fruit_color")))
			mat.set_shader_parameter("flower_color", Catalog.color3(crop.get("flower")))
			mat.set_shader_parameter("stem_color", Catalog.color3(crop.get("leaf")).darkened(0.28))
			mat.set_shader_parameter("wetness", _wet)
			mat.set_shader_parameter("snow_cover", _snow)
			mat.set_shader_parameter("snow_thickness_m", _snow_thickness)
			mat.set_shader_parameter("wind_strength", maxf(_wind_strength, 0.0))
			mat.set_shader_parameter("wind_dir", _wind_dir if _wind_dir.length_squared() > 0.1 else Vector2(1, 0.3))
			_crop_mats[key] = mat
			var lods: Array = []
			var tris: Array = []
			var nodes: Array = []
			for lod in CROP_LODS:
				var mesh := CropMeshes.build(crop, lod)
				lods.append(mesh)
				var idxs: PackedInt32Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
				tris.append(idxs.size() / 3)
				var mm := MultiMesh.new()
				mm.transform_format = MultiMesh.TRANSFORM_3D
				mm.mesh = mesh
				mm.instance_count = 0
				var mmi := MultiMeshInstance3D.new()
				mmi.name = "Crop_%s_L%d" % [key, lod]
				mmi.multimesh = mm
				mmi.material_override = mat
				# 只有近景全模投影；中远景靠地表阴影渐变，避免多打一遍几十万三角的阴影。
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mmi.visible = false
				add_child(mmi)
				nodes.append(mmi)
			_crop_meshes[key] = lods
			_crop_tris[key] = tris
			_crop_nodes[key] = nodes
			_node_crop[key] = id
			_node_method[key] = suf.trim_prefix("@")
	_apply_crop_season()
	_update_ground_state()

func _hash01(a: int, b: int, salt: int = 0) -> float:
	var n: int = (a * 374761393 + b * 668265263 + salt * 1442695041 + base_seed * 1274126177) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	n = (n ^ (n >> 16)) & 0x7fffffff
	return float(n & 0xffffff) / 16777216.0

# 世界坐标行列格；半开区间分配给流式格，避免相邻格重复播种。
func _dry_sites(origin: Vector2, width: float, fd: Dictionary, crop: Dictionary, lod: int) -> PackedVector2Array:
	var sites := PackedVector2Array()
	var axis := Vector2.from_angle(float(fd["row_angle"]))
	var cross_row := axis.orthogonal()
	var pitch := float(crop["row_spacing"])
	var step := clampf(float(crop["spacing"]) * 0.31, 0.36, 0.66)
	if crop["archetype"] == "cereal":
		step = 0.41
	elif crop["id"] == "corn":
		step = 0.42
	var stride := 1 if lod == 0 else (3 if lod == 1 else 8)
	var row_stride := 1 if lod == 0 else (2 if lod == 1 else 8)
	var box := Rect2(origin, Vector2.ONE * width)
	var mid := box.get_center()
	var extent := width * 0.5 * (absf(axis.x) + absf(axis.y))
	var u := mid.dot(axis)
	var v := mid.dot(cross_row)
	for j in range(ceili((v - extent) / (pitch * row_stride)), floori((v + extent) / (pitch * row_stride)) + 1):
		var row := j * row_stride
		for i in range(ceili((u - extent) / (step * stride)), floori((u + extent) / (step * stride)) + 1):
			var col := i * stride
			var pos := axis * (col * step) + cross_row * (row * pitch)
			if not box.has_point(pos):
				continue
			var along := col * step + (_hash01(col, row, 51) - 0.5) * step * 0.38
			var across := pitch * (row - 0.09 * sin(along * 0.31) + (_hash01(col, row, 87) - 0.5) * 0.18)
			sites.append(axis * along + cross_row * across)
	return sites

func _rebuild_instances(center: Vector2) -> void:
	if field == null or quality == "off":
		return
	var t0 := Time.get_ticks_msec()
	var radius := float(QUALITY_RADIUS.get(quality, 92.0))
	var spacing := float(QUALITY_SPACING.get(quality, 2.35))
	var dens_scale := float(QUALITY_DENSITY.get(quality, 0.86))
	var near_r := lod_near_m()
	var mid_r := lod_mid_m()
	var near_r2 := near_r * near_r
	var mid_r2 := mid_r * mid_r
	var r2 := radius * radius
	# 一次重建里每块田的长势只算一遍（密植作物会有上万实例复用同一个值）。
	var stages := PackedFloat32Array()
	stages.resize(fields.size())
	for i in fields.size():
		stages[i] = _field_stage(i)
	if _cell_quality != quality:
		_cell_info.clear()
		_dry_cache.clear()
		_cell_quality = quality
	# 限制长途驾驶时的缓存占用。
	if _dry_cache.size() > 28000:
		_dry_cache.clear()
	var bins: Dictionary = {}
	var total := 0
	var gx0 := int(floor((center.x - radius) / spacing))
	var gx1 := int(floor((center.x + radius) / spacing))
	var gz0 := int(floor((center.y - radius) / spacing))
	var gz1 := int(floor((center.y + radius) / spacing))
	for gz in range(gz0, gz1 + 1):
		for gx in range(gx0, gx1 + 1):
			var bx := float(gx) * spacing
			var bz := float(gz) * spacing
			# 先用首采样点判断格子是否落在近景圆内，省掉圆外的分类。
			var jx0 := (_hash01(gx, gz, 11) - 0.5) * spacing * 0.80
			var jz0 := (_hash01(gx, gz, 23) - 0.5) * spacing * 0.80
			var dxc := bx + jx0 - center.x
			var dzc := bz + jz0 - center.y
			var cell_d2 := dxc * dxc + dzc * dzc
			if cell_d2 > r2:
				continue
			# 世界固定的作物格：owner / 边界间距 / 遮罩只算一次，随相机移动跨重建复用。
			var ck := (gx + 32768) * 65536 + (gz + 32768)
			var info: Vector3
			if _cell_info.has(ck):
				info = _cell_info[ck]
			else:
				var cls0 := classify_at(bx + jx0, bz + jz0)
				info = Vector3(float(int(cls0[0])), float(cls0[1]), mask_at(bx + jx0, bz + jz0))
				_cell_info[ck] = info
			var oi0 := int(info.x)
			var bnd0 := info.y
			if oi0 < 0:
				continue
			if info.z < 0.66:
				continue
			var crop0_fd: Dictionary = fields[oi0]
			var crop0: Dictionary = Catalog.CROPS[int(crop0_fd["crop_idx"])]
			var spacing0 := maxf(float(crop0.get("spacing", 1.8)), 0.25)
			var max_copies := maxi(int(crop0.get("max_copies", 3)), 1)
			var dense := max_copies > 3
			# 以世界格固定的过渡偏差打散层级切换，避免整圈同时换模。
			var lod_dist2 := cell_d2 * (0.76 + 0.52 * _hash01(gx, gz, 173))
			var cell_lod := 0 if lod_dist2 <= near_r2 else (1 if lod_dist2 <= mid_r2 else 2)
			var ring_mult := float((LOD_DENSITY_DENSE if dense else LOD_DENSITY_NORMAL)[cell_lod])
			var prob := clampf(pow(spacing / spacing0, 2.0) * dens_scale * ring_mult, 0.0, float(max_copies))
			if stages[oi0] <= 0.02:
				continue
			var planted: bool = bool(crop0["row"]) and crop0["id"] != "rice"
			var sites := PackedVector2Array()
			var cached: Array = []
			var cache_key := ck * 3 + cell_lod
			if planted:
				var plant_id := String(crop0["id"])
				if not bins.has(plant_id):
					bins[plant_id] = [[], [], []]
				if _dry_cache.has(cache_key):
					(bins[plant_id][cell_lod] as Array).append_array(_dry_cache[cache_key])
					total += (_dry_cache[cache_key] as Array).size()
					continue
				_dry_cache[cache_key] = cached
				sites = _dry_sites(Vector2(bx, bz) - Vector2.ONE * spacing * 0.5, spacing, crop0_fd, crop0, cell_lod)
			var copies := sites.size() if planted else int(ceil(prob))
			var spread := spacing * (0.98 if dense else 0.86)
			var reuse_owner := bnd0 > (spacing * 1.65 if dense else spacing * 1.25)
			for cpy in copies:
				var is_extra := cpy >= int(floor(prob))
				if not planted and is_extra and _hash01(gx, gz, 31 + cpy) > (prob - floor(prob)):
					continue
				var px := bx + (_hash01(gx, gz, 47 + cpy * 7) - 0.5) * spread
				var pz := bz + (_hash01(gx, gz, 59 + cpy * 7) - 0.5) * spread
				if planted:
					px = sites[cpy].x
					pz = sites[cpy].y
				elif String(crop0["id"]) == "rice" and String(crop0_fd.get("rice_method", "transplant")) == "transplant":
					# 育秧移栽：穴位按行距×穴距对齐，成行成穴只留很小抖动；直播则保持散撒随机。
					var ang0 := float(crop0_fd["row_angle"])
					var vdir := Vector2(cos(ang0), sin(ang0))
					var vperp := Vector2(-vdir.y, vdir.x)
					var rel := Vector2(px - float(crop0_fd["x"]), pz - float(crop0_fd["z"]))
					var rs := maxf(float(crop0.get("row_spacing", 0.55)), 0.30)
					var cs := maxf(spacing0, 0.30)
					var al := roundf(rel.dot(vdir) / cs) * cs + (_hash01(gx, gz, 131 + cpy) - 0.5) * 0.06
					var ac := roundf(rel.dot(vperp) / rs) * rs + (_hash01(gx, gz, 137 + cpy) - 0.5) * 0.06
					var np := Vector2(float(crop0_fd["x"]), float(crop0_fd["z"])) + vdir * al + vperp * ac
					px = np.x
					pz = np.y
				var dx := px - center.x
				var dz := pz - center.y
				var d2 := dx * dx + dz * dz
				if not planted and d2 > r2:
					continue
				var oi := oi0
				var bnd_i := bnd0
				if not reuse_owner or (planted and bnd0 < spacing * 3.0):
					var clsp := classify_at(px, pz)
					oi = int(clsp[0])
					bnd_i = float(clsp[1])
				if oi != oi0 or bnd_i < 1.30:
					continue
				var stage := stages[oi]
				if stage <= 0.02:
					continue
				if mask_at(px, pz) < 0.68:
					continue
				var fd: Dictionary = fields[oi]
				# 与地表着色器共用分畦坐标。按条带错开横埂，保留纵沟两侧的草肩。
				var axis := Vector2.from_angle(float(fd["row_angle"]))
				var offset := Vector2(px - float(fd["x"]), pz - float(fd["z"]))
				var strip_width := 14.0 + float(oi % 7) * 1.5
				var strip_pos := offset.dot(Vector2(-axis.y, axis.x)) / strip_width + 0.5
				var run_length := 36.0 + float(oi % 5) * 5.0
				var run_pos := offset.dot(axis) / run_length + 0.5 + floorf(strip_pos) * 0.37
				if absf(strip_pos - roundf(strip_pos)) * strip_width < 0.75 or absf(run_pos - roundf(run_pos)) * run_length < 0.48:
					continue
				var ci := int(fd["crop_idx"])
				var crop: Dictionary = Catalog.CROPS[ci]
				var cid := String(crop["id"])
				var node_key := cid
				var rice_method := String(fd.get("rice_method", "transplant")) if cid == "rice" else ""
				if cid == "rice":
					node_key = "rice@" + rice_method
				var lod_i := cell_lod if planted else (0 if d2 <= near_r2 else (1 if d2 <= mid_r2 else 2))
				var grow := 0.48 + 0.52 * stage
				var rv := _hash01(roundi(px * 10), roundi(pz * 10), 71)
				var s := grow * (0.86 + 0.28 * rv) * float(LOD_SCALE[lod_i])
				var yaw := _hash01(roundi(px * 10), roundi(pz * 10), 83) * TAU
				if cid == "rice" and rice_method != "direct":
					yaw = float(fd["row_angle"]) + (_hash01(gx + cpy * 9, gz + cpy * 5, 97) - 0.5) * (0.20 if cid == "rice" else 0.42)
				# 贴地：普通田用原地形高度；只有真正的梯田田块才走梯级高度求值。
				var py := (ground_height_at(px, pz, oi) if _terrace_owner.has(oi) else field.mesh_height_at(px, pz)) + 0.025
				var breadth := (1.0 if lod_i == 0 else (1.35 if lod_i == 1 else 1.65)) if planted else 1.0
				var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(breadth, 1.0, breadth) * s), Vector3(px, py, pz))
				if not bins.has(node_key):
					bins[node_key] = [[], [], []]
				var lod_bins: Array = bins[node_key]
				(lod_bins[lod_i] as Array).append(xf)
				if planted:
					cached.append(xf)
				total += 1
	var kinds := 0
	var tri_total := 0
	var lod_totals: Array = [0, 0, 0]
	for key in _crop_nodes.keys():
		var nk := String(key)
		var node_lods: Array = _crop_nodes[nk]
		var tri_lods: Array = _crop_tris.get(nk, [0, 0, 0])
		var any := false
		var lod_bins: Array = bins.get(nk, [[], [], []])
		for lod in CROP_LODS:
			var mmi: MultiMeshInstance3D = node_lods[lod]
			var arr: Array = lod_bins[lod]
			var count := arr.size()
			var mm := mmi.multimesh
			mm.instance_count = count
			for k in count:
				mm.set_instance_transform(k, arr[k])
			mmi.visible = count > 0
			if count > 0:
				any = true
				lod_totals[lod] += count
				tri_total += count * int(tri_lods[lod])
				var ring_r := near_r if lod == 0 else (mid_r if lod == 1 else radius)
				mmi.custom_aabb = AABB(
					Vector3(center.x - ring_r - 3.0, -10.0, center.y - ring_r - 3.0),
					Vector3(ring_r * 2.0 + 6.0, 36.0, ring_r * 2.0 + 6.0))
		if any:
			kinds += 1
	_active_instances = total
	_active_crop_kinds = kinds
	_active_triangles = tri_total
	_lod_counts = lod_totals
	_last_instance_ms = float(Time.get_ticks_msec() - t0)
