extends JHPlugin
## 四区铁路沿线植被插件：
## - regions.json 收录华北/华南/西南/东北各 16 种代表植被（乔木、灌木、草本）；
## - 乔木/灌木由第三方 Cosmo Tree Gen（MIT，addons/cosmo_tree_gen）按原型参数生成低面数 LOD0/LOD2；
##   叶片只用单层薄片卡片（leaf_double=false），枝条低分段、低周向面数，不追求水密；
## - 草本不生成单株高模，交给 OpenGrass 的 3 层区域群落（垫层、高草穗层、杂类草层）参数化呈现；
## - 运行时通过 set_region() 同时切换景物候选区与草层，不改动已有 cosmo_trees 的 6 个通用景物。

const DATA_PATH := "res://plugins/regional_flora/data/regions.json"
const DEFAULT_REGION := "north_china"
const REGION_ORDER: Array[String] = ["north_china", "south_china", "southwest", "northeast"]
const LEAF_SOURCES := {
	"broad": "res://addons/cosmo_tree_gen/materials/leaves_03.tres",
	"fine": "res://addons/cosmo_tree_gen/materials/leaves_01.tres",
	"needle": "res://plugins/cosmo_trees/materials/conifer_leaves.tres",
}
const BARK_SOURCE := "res://addons/cosmo_tree_gen/materials/bark.tres"
const FLOWER_META := "flora_flower"

var _regions: Dictionary = {}
var _region_order: Array[String] = []
var _species_by_prop: Dictionary = {}
var _prop_region: Dictionary = {}
var _region_props: Dictionary = {}
var _mesh_sets: Dictionary = {}
var _model_stats: Dictionary = {}
var _winter_materials: Array = []
var _active_region := ""
var _enabled := false

func on_load() -> void:
	_load_catalog()

func on_enable() -> void:
	_enabled = true
	if _regions.is_empty():
		_load_catalog()
	var total_wood := 0
	var total_herb := 0
	for rid in _region_order:
		var region: Dictionary = _regions[rid]
		var props: Array = []
		for sv in region.get("species", []):
			var sp: Dictionary = sv
			var form := String(sp.get("form", ""))
			if form == "herb":
				total_herb += 1
				continue
			if form != "tree" and form != "shrub":
				continue
			var sid := String(sp.get("id", ""))
			var prop_id := _prop_id(rid, sid)
			_species_by_prop[prop_id] = sp
			_prop_region[prop_id] = rid
			var hts: Array = sp.get("height_m", [1.0, 2.0])
			var hmin := float(hts[0]) if hts.size() > 0 else 1.0
			var hmax := maxf(float(hts[1]) if hts.size() > 1 else hmin, 0.2)
			var scale_min := clampf(hmin / hmax, 0.35, 1.0)
			var ok := api.register_prop(prop_id, {
				"builder": _make_builder(prop_id, false),
				"builder_far": _make_builder(prop_id, true),
				"weight": float(sp.get("weight", 1.0)),
				"category": "tree",
				"scale": Vector2(scale_min, 1.0),
				"shadow": true,
				"deciduous": bool(sp.get("deciduous", true)),
				"regions": [rid],
				"region": rid,
				"species_id": sid,
				"name_cn": String(sp.get("name_cn", sid)),
				"latin": String(sp.get("latin", "")),
				"flora_form": form,
			})
			if ok:
				props.append(prop_id)
				total_wood += 1
		_region_props[rid] = props
	var msg := "载入四区植被目录：%d 区 / 木本模型 %d / 草本(OpenGrass层) %d / 每区 %s 种" % [
		_region_order.size(), total_wood, total_herb,
		", ".join(PackedStringArray(_region_order.map(func(r: String) -> String: return "%s=%d" % [r, int((_regions[r] as Dictionary).get("species_count", 0))]))),
	]
	api.write_log(msg)
	print("[regional_flora] " + msg)

func on_disable() -> void:
	if api != null:
		if api.scenery != null:
			api.scenery.set_active_region("")
		if api.grass != null:
			api.grass.set_regional_mix("", [])
	_active_region = ""
	_enabled = false

func on_unload() -> void:
	for mat in _winter_materials:
		if mat is ShaderMaterial:
			PropMeshFactory.unregister_snow_material(mat)
			PropMeshFactory.unregister_wind_material(mat)
			PropMeshFactory.unregister_season_material(mat)
	_winter_materials.clear()
	_mesh_sets.clear()
	_model_stats.clear()
	_species_by_prop.clear()
	_prop_region.clear()
	_region_props.clear()

## 运行时切换区域：同时切换随机景物过滤与 OpenGrass 区域草层；返回是否生效。
func set_region(region: String) -> bool:
	var rid := region.strip_edges().to_lower()
	if not _regions.has(rid):
		rid = DEFAULT_REGION
	if not _regions.has(rid):
		return false
	_active_region = rid
	var reg: Dictionary = _regions[rid]
	if api != null:
		if api.scenery != null:
			api.scenery.set_active_region(rid)
		if api.grass != null:
			api.grass.set_regional_mix(rid, reg.get("grass_layers", []))
	var layers: Array = reg.get("grass_layers", [])
	var herb_count := 0
	for lv in layers:
		for sid in (lv as Dictionary).get("species", []):
			herb_count += 1
	var msg := "区域切换 -> %s (%s) | 木本候选 %d | 草层 %d 层 / 草本 %d 种 | 目录总物种 %d" % [
		rid, String(reg.get("name", rid)),
		(_region_props.get(rid, []) as Array).size(), layers.size(), herb_count,
		int(reg.get("species_count", 0)),
	]
	if api != null:
		api.write_log(msg)
	print("[regional_flora] " + msg)
	return true

func get_region_ids() -> Array:
	return _region_order.duplicate()

func get_stats() -> Dictionary:
	var regions := {}
	for rid in _region_order:
		var reg: Dictionary = _regions[rid]
		regions[rid] = {
			"name": String(reg.get("name", rid)),
			"species_count": int(reg.get("species_count", (reg.get("species", []) as Array).size())),
			"counts": reg.get("counts", {}),
			"grass_layers": (reg.get("grass_layers", []) as Array).size(),
			"woody_props": (_region_props.get(rid, []) as Array).size(),
		}
	return {
		"enabled": _enabled,
		"active_region": _active_region,
		"region_count": _region_order.size(),
		"regions": regions,
		"models": _model_stats.duplicate(true),
	}

func _load_catalog() -> void:
	_regions.clear()
	_region_order.clear()
	if not FileAccess.file_exists(DATA_PATH):
		push_warning("regional_flora: 缺少数据文件 " + DATA_PATH)
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if not (parsed is Dictionary):
		push_warning("regional_flora: regions.json 解析失败")
		return
	var data: Dictionary = parsed
	for rv in data.get("regions", []):
		if not (rv is Dictionary):
			continue
		var r: Dictionary = rv
		var rid := String(r.get("id", "")).strip_edges()
		if rid == "":
			continue
		_regions[rid] = r
		_region_order.append(rid)
	if _region_order.is_empty():
		push_warning("regional_flora: regions.json 无有效区域")

func _prop_id(region: String, species_id: String) -> String:
	return "flora_%s_%s" % [region, species_id]

func _make_builder(prop_id: String, far: bool) -> Callable:
	if far:
		return func() -> Mesh: return _get_mesh(prop_id, true)
	return func() -> Mesh: return _get_mesh(prop_id, false)

func _get_mesh(prop_id: String, far: bool) -> Mesh:
	if not _mesh_sets.has(prop_id):
		if not _build_mesh_set(prop_id):
			return null
	var setd: Dictionary = _mesh_sets[prop_id]
	return setd.get("far", null) if far else setd.get("near", null)

func _build_mesh_set(prop_id: String) -> bool:
	var sp: Dictionary = _species_by_prop.get(prop_id, {})
	if sp.is_empty():
		return false
	var t0 := Time.get_ticks_msec()
	var preset := _make_preset(sp)
	if preset == null:
		api.write_log("%s: 预设构建失败" % prop_id)
		return false
	var tree := CosmoTreeGen.new()
	tree.auto_generate = false
	tree.apply_preset(preset)
	tree.noise_seed = int(hash("jhrail-regional-flora:" + prop_id) & 0x7fffffff)
	tree.generate_lod = true
	tree.generate()
	var near := _lod_mesh(tree, 0)
	var mid := _lod_mesh(tree, 1)
	var deciduous := bool(sp.get("deciduous", true))
	# 落叶树远景保留次级枝干（LOD1），常绿针叶树用更省的 LOD2。
	var far := mid if deciduous and mid != null else _lod_mesh(tree, 2)
	if far == null:
		far = mid
	if far == null:
		far = near
	tree.free()
	if near == null or far == null:
		api.write_log("%s: Cosmo Tree Gen 未返回有效网格" % prop_id)
		return false
	# 春季显花种沿枝干挂低面数花/花序；先花后叶种（木棉、兴安杜鹃）预设不生成叶层。
	near = _attach_blossoms(near, sp, false)
	far = _attach_blossoms(far, sp, true)
	_winter_mesh(near, deciduous)
	if far != near:
		_winter_mesh(far, deciduous)
	_mesh_sets[prop_id] = {"near": near, "far": far}
	var near_tris := _tri_count(near)
	var far_tris := _tri_count(far)
	var bb := near.get_aabb()
	var ms := Time.get_ticks_msec() - t0
	_model_stats[prop_id] = {
		"name_cn": String(sp.get("name_cn", prop_id)),
		"latin": String(sp.get("latin", "")),
		"form": String(sp.get("form", "")),
		"archetype": String(sp.get("archetype", "")),
		"region": String(_prop_region.get(prop_id, "")),
		"tris_lod0": near_tris,
		"tris_far": far_tris,
		"height_m": snappedf(bb.size.y, 0.01),
		"spread_m": snappedf(maxf(bb.size.x, bb.size.z), 0.01),
		"build_ms": ms,
	}
	var msg := "%s [%s/%s] LOD0=%d tris / far=%d tris / H=%.1fm W=%.1fm / %d ms" % [
		prop_id, String(sp.get("name_cn", "")), String(sp.get("archetype", "")),
		near_tris, far_tris, bb.size.y, maxf(bb.size.x, bb.size.z), ms,
	]
	api.write_log(msg)
	print("[regional_flora] " + msg)
	return true

func _winter_mesh(mesh: Mesh, deciduous: bool) -> void:
	for surface in mesh.get_surface_count():
		var original := mesh.surface_get_material(surface)
		if original is ShaderMaterial:
			var leaf := original.duplicate() as ShaderMaterial
			if original.has_meta(FLOWER_META):
				# 花瓣不参与落叶/积雪/风动着色器参数，只登记以便卸载时回收。
				leaf.set_meta(FLOWER_META, true)
				mesh.surface_set_material(surface, leaf)
				_winter_materials.append(leaf)
				continue
			leaf.set_shader_parameter("deciduous", deciduous)
			mesh.surface_set_material(surface, leaf)
			PropMeshFactory.register_snow_material(leaf)
			PropMeshFactory.register_wind_material(leaf)
			if deciduous:
				PropMeshFactory.register_season_material(leaf)
			_winter_materials.append(leaf)
		elif original is StandardMaterial3D:
			var bark := original.duplicate() as StandardMaterial3D
			if original.has_meta(FLOWER_META):
				# 花瓣不覆雪，仅独立材质便于积雪系统清理时回收。
				mesh.surface_set_material(surface, bark)
				_winter_materials.append(bark)
			else:
				PropMeshFactory._attach_snow_coat(bark)
				mesh.surface_set_material(surface, bark)
				if bark.next_pass != null:
					_winter_materials.append(bark.next_pass)

func _lod_mesh(tree: CosmoTreeGen, lod: int) -> Mesh:
	for mi in tree.get_meshes(lod):
		if mi != null and mi.mesh != null:
			return mi.mesh
	return null

func _tri_count(mesh: Mesh) -> int:
	var n := 0
	if mesh is ArrayMesh:
		var am := mesh as ArrayMesh
		for s in am.get_surface_count():
			var il := am.surface_get_array_index_len(s)
			n += int((il if il > 0 else am.surface_get_array_len(s)) / 3)
	return n

func _make_preset(sp: Dictionary) -> CosmoTreePreset:
	var hts: Array = sp.get("height_m", [2.0, 5.0])
	var hmax := maxf(float(hts[1]) if hts.size() > 1 else float(hts[0]), 0.5)
	var crown := clampf(float(sp.get("crown_ratio", 1.0)), 0.45, 1.5)
	var arch := String(sp.get("archetype", "broad_spreading"))
	var shape := _archetype_params(arch, hmax, crown)
	var trunk_vals: Array = shape.get("trunk", [])
	if trunk_vals.size() < 9:
		return null
	var tp := CosmoTrunkParams.new()
	tp.quality = int(trunk_vals[0])
	tp.height = float(trunk_vals[1])
	tp.radius_bottom = float(trunk_vals[2])
	tp.radius_top = float(trunk_vals[3])
	tp.lean = float(trunk_vals[4])
	tp.wobble = float(trunk_vals[5])
	tp.flare = float(trunk_vals[6])
	tp.flare_height = float(trunk_vals[7])
	tp.sink_depth = float(trunk_vals[8])
	tp.amount = int(shape.get("amount", 1))
	tp.spread = float(shape.get("spread", 1.0))
	tp.flare_lobes = 0.45

	var levels: Array[CosmoBranchLevel] = []
	for lv in shape.get("levels", []):
		levels.append(_make_branch_level(lv as Dictionary))
	if levels.is_empty():
		return null

	var fp := CosmoFoliageParams.new()
	var fv: Dictionary = shape.get("foliage", {})
	fp.type = CosmoFoliageParams.Type.LEAVES
	fp.leaf_count = int(fv.get("leaf_count", 5))
	fp.leaf_tip = bool(fv.get("leaf_tip", true))
	fp.leaf_size = float(fv.get("leaf_size", 0.5))
	fp.leaf_size_variance = float(fv.get("leaf_size_variance", 0.25))
	fp.leaf_length_influence = float(fv.get("leaf_length_influence", 0.25))
	fp.leaf_start = float(fv.get("leaf_start", 0.15))
	fp.leaf_angle = float(fv.get("leaf_angle", 40.0))
	fp.leaf_gravity = float(fv.get("leaf_gravity", 0.0))
	fp.leaf_double = false
	fp.leaf_canopy_normals = float(fv.get("leaf_canopy_normals", 0.6))
	fp.leaf_inner_ao = float(fv.get("leaf_inner_ao", 0.22))
	if fv.get("leaf_size_curve", null) is Array:
		fp.leaf_size_curve = _curve(fv["leaf_size_curve"])

	# 按树形控制枝径、末级分枝和叶簇投影面积。保持原有树高和轮廓曲线。
	var shrub: bool = sp.get("form", "") == "shrub"
	var conifer := arch.begins_with("conifer_")
	var stem_scale := 0.39 if shrub else 0.53
	tp.radius_bottom *= stem_scale
	tp.radius_top *= stem_scale
	tp.flare *= 0.60
	if shrub:
		levels[0].start *= 0.30
		tp.lean *= 1.45
		levels[0].angle *= 1.12
		if arch != "shrub_round":
			levels[-1].count += 2
			fp.leaf_count += 3
			fp.leaf_size *= 1.26
	elif conifer:
		levels[0].count += 4
		fp.leaf_size *= 1.30
		fp.leaf_count += 3
	else:
		levels[0].count += 5
		levels[-1].count += 3
		fp.leaf_count += 3
		fp.leaf_size = maxf(fp.leaf_size * 1.4, hmax * 0.093)
		fp.leaf_double = true

	var preset := CosmoTreePreset.new()
	preset.trunk_params = tp
	preset.branch_levels = levels
	preset.foliage_params = fp
	preset.trunk_material = _make_bark_material(sp)
	preset.foliage_material = _make_leaf_material(sp)
	preset.combine_trunk_and_foliage = true
	preset.flat_shading = false
	var fl_d: Dictionary = sp.get("flower", {})
	var flower_before_leaves := String(fl_d.get("kind", "none")) != "none" and String(fl_d.get("phenology", "")) == "先花后叶"
	preset.create_trunk = bool(shape.get("create_trunk", true))
	preset.create_foliage = false if flower_before_leaves else bool(shape.get("create_foliage", true))
	preset.lod_trunk_share = 0.36
	return preset

func _make_branch_level(v: Dictionary) -> CosmoBranchLevel:
	var lv := CosmoBranchLevel.new()
	lv.count = maxi(0, int(v.get("count", 6)))
	lv.terminal = bool(v.get("terminal", false))
	lv.start = clampf(float(v.get("start", 0.2)), 0.0, 1.0)
	lv.end = clampf(float(v.get("end", 0.95)), 0.0, 1.0)
	lv.angle = clampf(float(v.get("angle", 50.0)), 0.0, 90.0)
	lv.length = clampf(float(v.get("length", 0.4)), 0.08, 1.0)
	lv.radius = clampf(float(v.get("radius", 0.5)), 0.08, 0.8)
	lv.segments = clampi(int(v.get("segments", 1)), 1, 4)
	lv.gnarl = clampf(float(v.get("gnarl", 0.2)), 0.0, 1.5)
	lv.up_force = clampf(float(v.get("up_force", 0.3)), -3.0, 3.0)
	lv.broken_chance = clampf(float(v.get("broken_chance", 0.0)), 0.0, 0.2)
	if v.get("length_curve", null) is Array:
		lv.length_curve = _curve(v["length_curve"])
	return lv

func _curve(points: Array) -> Curve:
	var c := Curve.new()
	c.min_value = 0.0
	c.max_value = 1.0
	for p in points:
		if p is Array and (p as Array).size() >= 2:
			c.add_point(Vector2(clampf(float(p[0]), 0.0, 1.0), maxf(float(p[1]), 0.0)))
	return c

func _arr_color(v: Variant, fallback: Color) -> Color:
	if v is Array and (v as Array).size() >= 3:
		var a: Array = v
		return Color(float(a[0]), float(a[1]), float(a[2]), float(a[3]) if a.size() > 3 else 1.0)
	return fallback

func _make_leaf_material(sp: Dictionary) -> ShaderMaterial:
	var tex_key := String(sp.get("leaf_tex", "broad"))
	var path := String(LEAF_SOURCES.get(tex_key, LEAF_SOURCES["broad"]))
	if not ResourceLoader.exists(path):
		path = String(LEAF_SOURCES["broad"])
	var src := load(path) as ShaderMaterial
	if src == null:
		return null
	var mat := src.duplicate() as ShaderMaterial
	var tint := _arr_color(sp.get("leaf_tint", null), Color(0.9, 1.0, 0.84))
	mat.set_shader_parameter("albedo", tint)
	mat.set_shader_parameter("alpha_scissor_threshold", 0.42 if tex_key == "needle" else 0.5)
	var back_base := Color(0.12, 0.17, 0.10) if tex_key == "needle" else Color(0.34, 0.43, 0.20)
	mat.set_shader_parameter("backlight", back_base.lerp(tint, 0.28))
	if tex_key == "needle":
		mat.set_shader_parameter("autumn_color", Color(0.86, 0.68, 0.22))
		mat.set_shader_parameter("autumn_color_dry", Color(0.66, 0.43, 0.14))
	else:
		mat.set_shader_parameter("autumn_color", Color(0.82, 0.58, 0.17))
		mat.set_shader_parameter("autumn_color_dry", Color(0.62, 0.36, 0.12))
	return mat

func _make_bark_material(sp: Dictionary) -> StandardMaterial3D:
	var src := load(BARK_SOURCE) as StandardMaterial3D
	if src == null:
		return null
	var bark := src.duplicate() as StandardMaterial3D
	bark.albedo_color = _arr_color(sp.get("bark_tint", null), Color.WHITE)
	return bark

func _make_flower_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.88;
	EMISSION = COLOR.rgb * 0.26;
}
"""
	var m := ShaderMaterial.new()
	m.resource_name = "flora_flower"
	m.shader = sh
	m.set_meta(FLOWER_META, true)
	return m

func _flower_color(fl_d: Dictionary) -> Color:
	# 顶点色按线性空间传入着色器；这里给的是目标 sRGB 花色的线性近似值，避免被光照冲淡。
	var c := String(fl_d.get("color", ""))
	if c.begins_with("大红"):
		return Color(0.58, 0.012, 0.005)
	if c.begins_with("金黄"):
		return Color(0.85, 0.50, 0.015)
	if c.begins_with("玫瑰"):
		return Color(0.58, 0.030, 0.110)
	if c.begins_with("白色"):
		return Color(0.90, 0.88, 0.78)
	if c.begins_with("蓝紫"):
		return Color(0.14, 0.045, 0.42)
	if c.begins_with("粉红/紫红"):
		return Color(0.64, 0.040, 0.220)
	if c.begins_with("粉红/红"):
		return Color(0.72, 0.080, 0.130)
	if c.begins_with("粉红"):
		return Color(0.78, 0.24, 0.34)
	if c.begins_with("黄色"):
		return Color(0.84, 0.50, 0.020)
	return Color(0.70, 0.10, 0.20)

## 把花/花序面片沿树干与枝条网格顶点附着到 LOD 网格，返回新的 ArrayMesh（不修改源网格）。
func _attach_blossoms(src: Mesh, sp: Dictionary, far: bool) -> Mesh:
	if src == null or not (src is ArrayMesh):
		return src
	var fl_d: Dictionary = sp.get("flower", {})
	var kind := String(fl_d.get("kind", "none"))
	if kind == "none" or kind == "":
		return src
	var src_am := src as ArrayMesh
	var bb := src_am.get_aabb()
	var candidates := _branch_candidates(src_am, bb)
	if candidates.is_empty():
		return src
	var verts: Array = []
	var norms: Array = []
	var cols: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash("flora-blossom:" + String(sp.get("id", "")) + ("-far" if far else "")) & 0x7fffffff)
	var diameter_m := float(fl_d.get("diameter_cm", 1.0)) * 0.01
	var count_scale := 0.45 if far else 1.0
	var ax := bb.position.x + bb.size.x * 0.5
	var az := bb.position.z + bb.size.z * 0.5
	var is_tree := String(sp.get("form", "")) == "tree"
	var base_col := _flower_color(fl_d)
	match kind:
		"blossom":
			var count := int((320.0 if is_tree else 230.0) * count_scale)
			# 低面数示意做 2× 视觉放大，保证 10–25m 全株视图仍能辨认花色与花位。
			var radius := maxf(diameter_m * 0.5 * 1.15 * 2.0, 0.028)
			for i in count:
				var p: Vector3 = candidates[rng.randi_range(0, candidates.size() - 1)]
				var outward := Vector3(p.x - ax, 0.0, p.z - az).normalized()
				p += outward * rng.randf_range(0.08, 0.22)
				var facing := (outward * 0.55 + Vector3.UP * 0.55 + Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.2, 0.3), rng.randf_range(-0.4, 0.4))).normalized()
				var col := base_col.lightened(rng.randf_range(-0.08, 0.12))
				_append_blossom(verts, norms, cols, p + facing * (radius * 0.35), facing, radius * rng.randf_range(0.82, 1.12), col)
		"puff":
			var count := int(230.0 * count_scale)
			var r0 := maxf(diameter_m * 0.5 * 6.0, 0.022)
			for i in count:
				var p: Vector3 = candidates[rng.randi_range(0, candidates.size() - 1)]
				var outward := Vector3(p.x - ax, 0.0, p.z - az).normalized()
				p += outward * rng.randf_range(0.15, 0.45) + Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(0.0, 0.16), rng.randf_range(-0.12, 0.12))
				var rr := r0 * rng.randf_range(0.8, 1.2)
				_append_octa(verts, norms, cols, p, rr, rr, rr, base_col.lightened(rng.randf_range(-0.1, 0.12)))
		"raceme":
			var count := int(120.0 * count_scale)
			var length := float(fl_d.get("inflorescence_cm", 14.0)) * 0.01 * 1.4
			var width := maxf(diameter_m * 3.2, 0.085)
			for i in count:
				var p: Vector3 = candidates[rng.randi_range(0, candidates.size() - 1)]
				p += Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(0.0, 0.08), rng.randf_range(-0.12, 0.12))
				var outward := Vector3(p.x - ax, 0.0, p.z - az).normalized()
				p += outward * 0.10
				_append_raceme(verts, norms, cols, p, outward, length * rng.randf_range(0.85, 1.2), width, base_col, rng)
		"spike":
			var count := int(220.0 * count_scale)
			var length := float(fl_d.get("inflorescence_cm", 10.0)) * 0.01 * 1.5
			var width := maxf(diameter_m * 2.6 * 1.7, 0.026)
			for i in count:
				var p: Vector3 = candidates[rng.randi_range(0, candidates.size() - 1)]
				var outward := Vector3(p.x - ax, 0.0, p.z - az).normalized()
				p += outward * rng.randf_range(0.06, 0.16) + Vector3(0.0, 0.02, 0.0)
				var axis := (Vector3.UP * 0.92 + outward * rng.randf_range(0.08, 0.38) + Vector3(rng.randf_range(-0.18, 0.18), 0.0, rng.randf_range(-0.18, 0.18))).normalized()
				var col := base_col.lightened(rng.randf_range(-0.12, 0.14))
				_append_spike(verts, norms, cols, p, axis, length * rng.randf_range(0.8, 1.2), width, col)
	if verts.is_empty():
		return src
	var out := ArrayMesh.new()
	for si in src_am.get_surface_count():
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src_am.surface_get_arrays(si))
		out.surface_set_material(out.get_surface_count() - 1, src_am.surface_get_material(si))
		out.surface_set_name(out.get_surface_count() - 1, src_am.surface_get_name(si))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(verts)
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(norms)
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray(cols)
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	out.surface_set_material(out.get_surface_count() - 1, _make_flower_material())
	out.surface_set_name(out.get_surface_count() - 1, "blossom")
	return out

func _branch_candidates(src_am: ArrayMesh, bb: AABB) -> Array:
	var out: Array = []
	var max_r := maxf(bb.size.x, bb.size.z) * 0.5
	var y_min := bb.position.y + bb.size.y * 0.32
	var ax := bb.position.x + bb.size.x * 0.5
	var az := bb.position.z + bb.size.z * 0.5
	var min_rad := max_r * 0.26
	for si in src_am.get_surface_count():
		if src_am.surface_get_name(si) != "bark":
			continue
		var arrays := src_am.surface_get_arrays(si)
		if arrays.size() <= Mesh.ARRAY_VERTEX or arrays[Mesh.ARRAY_VERTEX] == null:
			continue
		var vs: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for v in vs:
			if v.y < y_min:
				continue
			var dx := v.x - ax
			var dz := v.z - az
			if dx * dx + dz * dz < min_rad * min_rad:
				continue
			out.append(v)
	return out

func _append_tri(verts: Array, norms: Array, cols: Array, a: Vector3, b: Vector3, c: Vector3, col: Color, n: Vector3) -> void:
	verts.append(a)
	verts.append(b)
	verts.append(c)
	norms.append(n)
	norms.append(n)
	norms.append(n)
	cols.append(col)
	cols.append(col)
	cols.append(col)

func _append_blossom(verts: Array, norms: Array, cols: Array, center: Vector3, facing: Vector3, radius: float, col: Color) -> void:
	var n := facing.normalized()
	var ref := Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT
	var t1 := n.cross(ref).normalized()
	var t2 := n.cross(t1).normalized()
	for k in 5:
		var ang := TAU * float(k) / 5.0
		var d_axis := (t1 * cos(ang) + t2 * sin(ang)).normalized()
		var d_side := (t1 * -sin(ang) + t2 * cos(ang)).normalized()
		var base := center
		var tip := center + d_axis * radius + n * (radius * 0.22)
		var left := center + d_axis * (radius * 0.48) + d_side * (radius * 0.40) + n * (radius * 0.10)
		var right := center + d_axis * (radius * 0.48) - d_side * (radius * 0.40) + n * (radius * 0.10)
		var nn := (n + d_axis * 0.30).normalized()
		var petal_col := col.lightened(0.10)
		_append_tri(verts, norms, cols, base, left, tip, petal_col, nn)
		_append_tri(verts, norms, cols, base, tip, right, petal_col, nn)

func _append_octa(verts: Array, norms: Array, cols: Array, center: Vector3, rx: float, ry: float, rz: float, col: Color) -> void:
	var p: Array = [
		center + Vector3(rx, 0.0, 0.0), center + Vector3(-rx, 0.0, 0.0),
		center + Vector3(0.0, ry, 0.0), center + Vector3(0.0, -ry, 0.0),
		center + Vector3(0.0, 0.0, rz), center + Vector3(0.0, 0.0, -rz),
	]
	var faces: Array = [[0, 2, 4], [1, 2, 4], [0, 2, 5], [1, 2, 5], [0, 3, 4], [1, 3, 4], [0, 3, 5], [1, 3, 5]]
	for f in faces:
		var a: Vector3 = p[int(f[0])]
		var b: Vector3 = p[int(f[1])]
		var c: Vector3 = p[int(f[2])]
		var n := (b - a).cross(c - a).normalized()
		if n.dot((a + b + c) / 3.0 - center) < 0.0:
			n = -n
		_append_tri(verts, norms, cols, a, b, c, col, n)

func _append_raceme(verts: Array, norms: Array, cols: Array, base: Vector3, outward: Vector3, length: float, width: float, col: Color, rng: RandomNumberGenerator) -> void:
	var dir := (Vector3.DOWN * 0.92 + outward * rng.randf_range(0.12, 0.35) + Vector3(rng.randf_range(-0.2, 0.2), 0.0, rng.randf_range(-0.2, 0.2))).normalized()
	var helper := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
	var side := dir.cross(helper).normalized()
	var side2 := dir.cross(side).normalized()
	# 下垂总状花序：3 片交叉的纺锤形白花片 + 3 个花团，远看是一条条白色下垂花串。
	for k in 3:
		var ang := PI * float(k) / 3.0
		var s := (side * cos(ang) + side2 * sin(ang)).normalized()
		var perp := dir.cross(s).normalized()
		var p_top := base
		var p_left := base + dir * (length * 0.34) + s * (width * 0.5)
		var p_bot := base + dir * length
		var p_right := base + dir * (length * 0.34) - s * (width * 0.5)
		var nn := (perp + Vector3.UP * 0.2).normalized()
		_append_tri(verts, norms, cols, p_top, p_left, p_bot, col, nn)
		_append_tri(verts, norms, cols, p_top, p_bot, p_right, col.lightened(0.05), nn)
	for k in 3:
		var t := 0.24 + 0.24 * float(k)
		var p := base + dir * (length * t) + side * (sin(t * PI * 2.0) * width * 0.18)
		var rr := width * lerpf(0.24, 0.16, t)
		_append_octa(verts, norms, cols, p, rr, rr * 1.2, rr, col.lightened(rng.randf_range(0.0, 0.08)))

func _append_spike(verts: Array, norms: Array, cols: Array, base: Vector3, axis: Vector3, length: float, width: float, col: Color) -> void:
	var a := axis.normalized()
	var ref := Vector3.RIGHT if absf(a.x) < 0.9 else Vector3.FORWARD
	var t1 := a.cross(ref).normalized()
	var t2 := a.cross(t1).normalized()
	for k in 4:
		var ang := PI * float(k) / 4.0
		var side := (t1 * cos(ang) + t2 * sin(ang)).normalized()
		var perp := a.cross(side).normalized()
		var p0 := base
		var p1 := base + a * (length * 0.20) + side * (width * 0.5)
		var p2 := base + a * length
		var p3 := base + a * (length * 0.20) - side * (width * 0.5)
		var nn := (perp + Vector3.UP * 0.25).normalized()
		_append_tri(verts, norms, cols, p0, p1, p2, col, nn)
		_append_tri(verts, norms, cols, p0, p2, p3, col.lightened(0.06), nn)

## 树形原型参数：全部只给出低面数 Cosmo Tree Gen 参数，不含任何烘焙网格。
func _archetype_params(arch: String, h: float, crown: float) -> Dictionary:
	match arch:
		"broad_fastigiate":
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.68, clampf(h * 0.030, 0.16, 0.44), 0.045, 0.12, 0.18, 0.36, 0.20, 0.20],
				"levels": [
					{"count": 9, "terminal": false, "start": 0.28, "end": 0.95, "angle": 27.0, "length": 0.34 * crown, "radius": 0.42, "segments": 2, "gnarl": 0.16, "up_force": 1.15, "length_curve": [[0.0, 1.0], [0.55, 0.82], [1.0, 0.45]]},
					{"count": 3, "terminal": true, "start": 0.12, "end": 0.94, "angle": 38.0, "length": 0.42, "radius": 0.52, "segments": 1, "gnarl": 0.22, "up_force": 0.55},
				],
				"foliage": {"leaf_count": 5, "leaf_tip": true, "leaf_size": clampf(h * 0.046, 0.46, 0.70), "leaf_size_variance": 0.22, "leaf_length_influence": 0.25, "leaf_start": 0.16, "leaf_angle": 38.0, "leaf_gravity": 0.0, "leaf_canopy_normals": 0.58, "leaf_inner_ao": 0.18},
			}
		"weeping":
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.48, clampf(h * 0.028, 0.22, 0.42), 0.035, 0.55, 0.42, 0.55, 0.24, 0.24],
				"levels": [
					{"count": 8, "terminal": false, "start": 0.30, "end": 0.93, "angle": 56.0, "length": 0.56 * crown, "radius": 0.55, "segments": 2, "gnarl": 0.38, "up_force": 0.55, "length_curve": [[0.0, 1.0], [1.0, 0.88]]},
					{"count": 4, "terminal": true, "start": 0.08, "end": 0.98, "angle": 46.0, "length": 0.52, "radius": 0.44, "segments": 2, "gnarl": 0.48, "up_force": -1.50},
				],
				"foliage": {"leaf_count": 6, "leaf_tip": true, "leaf_size": clampf(h * 0.040, 0.36, 0.52), "leaf_size_variance": 0.25, "leaf_length_influence": 0.35, "leaf_start": 0.10, "leaf_angle": 30.0, "leaf_gravity": 0.32, "leaf_canopy_normals": 0.50, "leaf_inner_ao": 0.26},
			}
		"broad_airy":
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.56, clampf(h * 0.024, 0.14, 0.35), 0.035, 0.28, 0.28, 0.36, 0.20, 0.20],
				"levels": [
					{"count": 8, "terminal": false, "start": 0.34, "end": 0.95, "angle": 50.0 * clampf(0.82 + 0.18 * crown, 0.78, 1.08), "length": 0.48 * crown, "radius": 0.46, "segments": 2, "gnarl": 0.34, "up_force": 0.45, "length_curve": [[0.0, 1.0], [1.0, 0.65]]},
					{"count": 3, "terminal": true, "start": 0.16, "end": 0.98, "angle": 42.0, "length": 0.40, "radius": 0.48, "segments": 1, "gnarl": 0.36, "up_force": 0.25},
				],
				"foliage": {"leaf_count": 4, "leaf_tip": true, "leaf_size": clampf(h * 0.058, 0.34, 0.68), "leaf_size_variance": 0.30, "leaf_length_influence": 0.25, "leaf_start": 0.16, "leaf_angle": 42.0, "leaf_gravity": 0.03, "leaf_canopy_normals": 0.45, "leaf_inner_ao": 0.14},
			}
		"broad_pagoda":
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.84, clampf(h * 0.044, 0.28, 0.62), 0.035, 0.05, 0.10, 0.65, 0.26, 0.22],
				"levels": [
					{"count": 12, "terminal": false, "start": 0.38, "end": 0.93, "angle": 80.0, "length": 0.46 * crown, "radius": 0.52, "segments": 2, "gnarl": 0.22, "up_force": 0.10, "length_curve": [[0.0, 0.85], [0.45, 1.0], [1.0, 0.55]]},
					{"count": 4, "terminal": true, "start": 0.22, "end": 0.96, "angle": 48.0, "length": 0.52, "radius": 0.45, "segments": 1, "gnarl": 0.26, "up_force": 0.35},
				],
				"foliage": {"leaf_count": 5, "leaf_tip": true, "leaf_size": clampf(h * 0.052, 0.44, 0.76), "leaf_size_variance": 0.24, "leaf_length_influence": 0.25, "leaf_start": 0.18, "leaf_angle": 42.0, "leaf_gravity": 0.02, "leaf_canopy_normals": 0.58, "leaf_inner_ao": 0.18},
			}
		"broad_acacia":
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.55, clampf(h * 0.028, 0.16, 0.38), 0.030, 0.22, 0.20, 0.40, 0.22, 0.22],
				"levels": [
					{"count": 11, "terminal": false, "start": 0.30, "end": 0.92, "angle": 54.0 * clampf(0.84 + 0.16 * crown, 0.80, 1.06), "length": 0.50 * crown, "radius": 0.50, "segments": 2, "gnarl": 0.28, "up_force": 0.35, "length_curve": [[0.0, 1.0], [0.55, 0.92], [1.0, 0.58]]},
					{"count": 4, "terminal": true, "start": 0.20, "end": 0.98, "angle": 42.0, "length": 0.42, "radius": 0.46, "segments": 1, "gnarl": 0.30, "up_force": 0.30},
				],
				"foliage": {"leaf_count": 6, "leaf_tip": true, "leaf_size": clampf(h * 0.044, 0.38, 0.62), "leaf_size_variance": 0.22, "leaf_length_influence": 0.28, "leaf_start": 0.15, "leaf_angle": 38.0, "leaf_gravity": 0.02, "leaf_canopy_normals": 0.60, "leaf_inner_ao": 0.20},
			}
		"conifer_pine":
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.72, clampf(h * 0.022, 0.16, 0.42), 0.018, 0.16, 0.24, 0.34, 0.22, 0.24],
				"levels": [
					{"count": 16, "terminal": false, "start": 0.30, "end": 0.96, "angle": 68.0, "length": 0.46 * crown, "radius": 0.42, "segments": 2, "gnarl": 0.30, "up_force": 0.22, "length_curve": [[0.0, 0.75], [0.55, 1.0], [1.0, 0.45]]},
					{"count": 4, "terminal": true, "start": 0.28, "end": 0.98, "angle": 44.0, "length": 0.38, "radius": 0.40, "segments": 1, "gnarl": 0.32, "up_force": 0.40},
				],
				"foliage": {"leaf_count": 8, "leaf_tip": true, "leaf_size": clampf(h * 0.060, 0.55, 1.00), "leaf_size_variance": 0.22, "leaf_size_curve": [[0.0, 0.85], [0.5, 1.0], [1.0, 0.72]], "leaf_length_influence": 0.35, "leaf_start": 0.24, "leaf_angle": 24.0, "leaf_gravity": 0.04, "leaf_canopy_normals": 0.50, "leaf_inner_ao": 0.28},
			}
		"conifer_pine_red":
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.80, clampf(h * 0.032, 0.26, 0.60), 0.022, 0.08, 0.18, 0.50, 0.24, 0.24],
				"levels": [
					{"count": 14, "terminal": false, "start": 0.28, "end": 0.90, "angle": 78.0, "length": 0.46 * crown, "radius": 0.48, "segments": 2, "gnarl": 0.35, "up_force": 0.12, "length_curve": [[0.0, 0.82], [0.5, 1.0], [1.0, 0.52]]},
					{"count": 5, "terminal": true, "start": 0.25, "end": 0.98, "angle": 40.0, "length": 0.36, "radius": 0.44, "segments": 1, "gnarl": 0.30, "up_force": 0.50},
				],
				"foliage": {"leaf_count": 9, "leaf_tip": true, "leaf_size": clampf(h * 0.056, 0.50, 1.05), "leaf_size_variance": 0.22, "leaf_size_curve": [[0.0, 0.88], [0.5, 1.0], [1.0, 0.76]], "leaf_length_influence": 0.34, "leaf_start": 0.18, "leaf_angle": 26.0, "leaf_gravity": 0.04, "leaf_canopy_normals": 0.50, "leaf_inner_ao": 0.26},
			}
		"conifer_tall":
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.78, clampf(h * 0.021, 0.16, 0.42), 0.015, 0.08, 0.10, 0.32, 0.20, 0.24],
				"levels": [
					{"count": 26, "terminal": false, "start": 0.16, "end": 0.97, "angle": 78.0, "length": 0.34 * crown, "radius": 0.42, "segments": 2, "gnarl": 0.10, "up_force": -0.22, "length_curve": [[0.0, 0.95], [0.55, 0.72], [1.0, 0.28]]},
				],
				"foliage": {"leaf_count": 8, "leaf_tip": true, "leaf_size": clampf(h * 0.048, 0.55, 0.90), "leaf_size_variance": 0.20, "leaf_size_curve": [[0.0, 0.95], [0.5, 1.0], [1.0, 0.72]], "leaf_length_influence": 0.35, "leaf_start": 0.02, "leaf_angle": 22.0, "leaf_gravity": 0.05, "leaf_canopy_normals": 0.50, "leaf_inner_ao": 0.30},
			}
		"conifer_scale":
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.82, clampf(h * 0.032, 0.18, 0.32), 0.025, 0.05, 0.08, 0.24, 0.24, 0.20],
				"levels": [
					{"count": 24, "terminal": false, "start": 0.08, "end": 0.98, "angle": 40.0, "length": 0.35 * crown, "radius": 0.50, "segments": 1, "gnarl": 0.12, "up_force": 0.72, "length_curve": [[0.0, 1.0], [0.5, 0.90], [1.0, 0.35]]},
				],
				"foliage": {"leaf_count": 8, "leaf_tip": true, "leaf_size": clampf(h * 0.060, 0.34, 0.50), "leaf_size_variance": 0.18, "leaf_length_influence": 0.25, "leaf_start": 0.02, "leaf_angle": 35.0, "leaf_gravity": 0.0, "leaf_canopy_normals": 0.75, "leaf_inner_ao": 0.28},
			}
		"conifer_feathery":
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.68, clampf(h * 0.018, 0.14, 0.32), 0.015, 0.28, 0.20, 0.25, 0.22, 0.22],
				"levels": [
					{"count": 26, "terminal": false, "start": 0.16, "end": 0.98, "angle": 55.0, "length": 0.50 * crown, "radius": 0.38, "segments": 2, "gnarl": 0.30, "up_force": -0.25, "length_curve": [[0.0, 1.0], [0.5, 0.95], [1.0, 0.42]]},
					{"count": 4, "terminal": true, "start": 0.18, "end": 0.98, "angle": 46.0, "length": 0.38, "radius": 0.36, "segments": 1, "gnarl": 0.34, "up_force": -0.55},
				],
				"foliage": {"leaf_count": 8, "leaf_tip": true, "leaf_size": clampf(h * 0.028, 0.30, 0.50), "leaf_size_variance": 0.25, "leaf_length_influence": 0.42, "leaf_start": 0.12, "leaf_angle": 32.0, "leaf_gravity": 0.50, "leaf_canopy_normals": 0.40, "leaf_inner_ao": 0.22},
			}
		"conifer_deciduous":
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.74, clampf(h * 0.024, 0.16, 0.40), 0.018, 0.08, 0.15, 0.30, 0.22, 0.22],
				"levels": [
					{"count": 22, "terminal": false, "start": 0.20, "end": 0.97, "angle": 72.0, "length": 0.36 * crown, "radius": 0.40, "segments": 2, "gnarl": 0.14, "up_force": 0.12, "length_curve": [[0.0, 0.98], [0.55, 0.72], [1.0, 0.25]]},
				],
				"foliage": {"leaf_count": 7, "leaf_tip": true, "leaf_size": clampf(h * 0.042, 0.50, 0.80), "leaf_size_variance": 0.22, "leaf_size_curve": [[0.0, 0.95], [0.5, 1.0], [1.0, 0.75]], "leaf_length_influence": 0.35, "leaf_start": 0.02, "leaf_angle": 25.0, "leaf_gravity": 0.08, "leaf_canopy_normals": 0.50, "leaf_inner_ao": 0.24},
			}
		"shrub_round":
			return {
				"create_trunk": true, "amount": 2, "spread": 1.15,
				"trunk": [1, h * 0.60, clampf(h * 0.030, 0.035, 0.12), 0.012, 0.22, 0.18, 0.22, 0.25, 0.06],
				"levels": [
					{"count": 7, "terminal": false, "start": 0.12, "end": 0.94, "angle": 52.0 * clampf(0.82 + 0.18 * crown, 0.78, 1.08), "length": 0.66 * crown, "radius": 0.55, "segments": 2, "gnarl": 0.38, "up_force": 0.42, "length_curve": [[0.0, 0.90], [0.6, 1.0], [1.0, 0.80]]},
					{"count": 2, "terminal": true, "start": 0.18, "end": 0.96, "angle": 42.0, "length": 0.42, "radius": 0.50, "segments": 1, "gnarl": 0.34, "up_force": 0.30},
				],
				"foliage": {"leaf_count": 5, "leaf_tip": true, "leaf_size": clampf(h * 0.18, 0.22, 0.48), "leaf_size_variance": 0.25, "leaf_length_influence": 0.25, "leaf_start": 0.12, "leaf_angle": 45.0, "leaf_gravity": 0.02, "leaf_canopy_normals": 0.65, "leaf_inner_ao": 0.20},
			}
		"shrub_erect":
			return {
				"create_trunk": true, "amount": 2, "spread": 1.05,
				"trunk": [1, h * 0.66, clampf(h * 0.026, 0.030, 0.10), 0.010, 0.16, 0.14, 0.18, 0.25, 0.06],
				"levels": [
					{"count": 6, "terminal": false, "start": 0.12, "end": 0.93, "angle": 32.0 * clampf(0.90 + 0.10 * crown, 0.86, 1.02), "length": 0.60 * crown, "radius": 0.50, "segments": 2, "gnarl": 0.25, "up_force": 0.95, "length_curve": [[0.0, 0.90], [0.5, 1.0], [1.0, 0.80]]},
					{"count": 2, "terminal": true, "start": 0.18, "end": 0.97, "angle": 32.0, "length": 0.38, "radius": 0.48, "segments": 1, "gnarl": 0.26, "up_force": 0.65},
				],
				"foliage": {"leaf_count": 6, "leaf_tip": true, "leaf_size": clampf(h * 0.16, 0.24, 0.52), "leaf_size_variance": 0.22, "leaf_length_influence": 0.25, "leaf_start": 0.10, "leaf_angle": 35.0, "leaf_gravity": 0.02, "leaf_canopy_normals": 0.65, "leaf_inner_ao": 0.20},
			}
		"shrub_spiny":
			return {
				"create_trunk": true, "amount": 2, "spread": 1.0,
				"trunk": [1, h * 0.58, clampf(h * 0.024, 0.028, 0.075), 0.010, 0.28, 0.25, 0.18, 0.25, 0.05],
				"levels": [
					{"count": 7, "terminal": false, "start": 0.08, "end": 0.95, "angle": 46.0 * clampf(0.75 + 0.25 * crown, 0.72, 1.05), "length": 0.64 * crown, "radius": 0.32, "segments": 2, "gnarl": 0.62, "up_force": 0.22},
					{"count": 2, "terminal": true, "start": 0.20, "end": 0.98, "angle": 38.0, "length": 0.36, "radius": 0.34, "segments": 1, "gnarl": 0.65, "up_force": 0.12},
				],
				"foliage": {"leaf_count": 4, "leaf_tip": true, "leaf_size": clampf(h * 0.12, 0.20, 0.34), "leaf_size_variance": 0.25, "leaf_length_influence": 0.25, "leaf_start": 0.15, "leaf_angle": 42.0, "leaf_gravity": 0.02, "leaf_canopy_normals": 0.50, "leaf_inner_ao": 0.16},
			}
		"shrub_feathery":
			return {
				"create_trunk": true, "amount": 2, "spread": 1.0,
				"trunk": [1, h * 0.62, clampf(h * 0.020, 0.026, 0.075), 0.010, 0.20, 0.18, 0.16, 0.25, 0.05],
				"levels": [
					{"count": 8, "terminal": false, "start": 0.12, "end": 0.95, "angle": 44.0, "length": 0.62 * crown, "radius": 0.45, "segments": 2, "gnarl": 0.35, "up_force": 0.50},
					{"count": 2, "terminal": true, "start": 0.10, "end": 0.98, "angle": 40.0, "length": 0.48, "radius": 0.42, "segments": 1, "gnarl": 0.45, "up_force": -1.15},
				],
				"foliage": {"leaf_count": 6, "leaf_tip": true, "leaf_size": clampf(h * 0.11, 0.22, 0.36), "leaf_size_variance": 0.25, "leaf_length_influence": 0.30, "leaf_start": 0.08, "leaf_angle": 30.0, "leaf_gravity": 0.30, "leaf_canopy_normals": 0.45, "leaf_inner_ao": 0.20},
			}
		"shrub_rhodo":
			return {
				"create_trunk": true, "amount": 3, "spread": 1.15,
				"trunk": [1, h * 0.52, clampf(h * 0.030, 0.035, 0.10), 0.011, 0.22, 0.22, 0.20, 0.24, 0.06],
				"levels": [
					{"count": 9, "terminal": false, "start": 0.08, "end": 0.92, "angle": 46.0 * clampf(0.82 + 0.18 * crown, 0.78, 1.08), "length": 0.68 * crown, "radius": 0.52, "segments": 2, "gnarl": 0.45, "up_force": 0.38},
					{"count": 4, "terminal": true, "start": 0.15, "end": 0.97, "angle": 42.0, "length": 0.40, "radius": 0.45, "segments": 1, "gnarl": 0.40, "up_force": 0.35},
				],
				"foliage": {"leaf_count": 5, "leaf_tip": true, "leaf_size": clampf(h * 0.16, 0.22, 0.42), "leaf_size_variance": 0.24, "leaf_length_influence": 0.25, "leaf_start": 0.12, "leaf_angle": 40.0, "leaf_gravity": 0.02, "leaf_canopy_normals": 0.62, "leaf_inner_ao": 0.20},
			}
		"shrub_oleander":
			return {
				"create_trunk": true, "amount": 4, "spread": 1.2,
				"trunk": [1, h * 0.66, clampf(h * 0.024, 0.030, 0.085), 0.010, 0.18, 0.20, 0.16, 0.24, 0.05],
				"levels": [
					{"count": 5, "terminal": false, "start": 0.10, "end": 0.86, "angle": 26.0 * clampf(0.88 + 0.12 * crown, 0.84, 1.02), "length": 0.62 * crown, "radius": 0.45, "segments": 2, "gnarl": 0.20, "up_force": 1.00, "length_curve": [[0.0, 0.90], [0.5, 1.0], [1.0, 0.82]]},
					{"count": 2, "terminal": true, "start": 0.30, "end": 0.98, "angle": 24.0, "length": 0.34, "radius": 0.40, "segments": 1, "gnarl": 0.22, "up_force": 0.80},
				],
				"foliage": {"leaf_count": 8, "leaf_tip": true, "leaf_size": clampf(h * 0.10, 0.22, 0.40), "leaf_size_variance": 0.22, "leaf_length_influence": 0.30, "leaf_start": 0.08, "leaf_angle": 30.0, "leaf_gravity": 0.02, "leaf_canopy_normals": 0.62, "leaf_inner_ao": 0.20},
			}
		_:
			return {
				"create_trunk": true,
				"trunk": [1, h * 0.58, clampf(h * 0.030, 0.16, 0.48), 0.050, 0.25, 0.22, 0.55, 0.22, 0.22],
				"levels": [
					{"count": 9, "terminal": false, "start": 0.32, "end": 0.94, "angle": 58.0 * clampf(0.85 + 0.15 * crown, 0.80, 1.08), "length": 0.52 * crown, "radius": 0.55, "segments": 2, "gnarl": 0.28, "up_force": 0.32, "length_curve": [[0.0, 1.0], [0.55, 0.86], [1.0, 0.55]]},
					{"count": 3, "terminal": true, "start": 0.14, "end": 0.96, "angle": 48.0, "length": 0.42, "radius": 0.50, "segments": 1, "gnarl": 0.30, "up_force": 0.12},
				],
				"foliage": {"leaf_count": 5, "leaf_tip": true, "leaf_size": clampf(h * 0.052, 0.44, 0.82), "leaf_size_variance": 0.25, "leaf_length_influence": 0.25, "leaf_start": 0.16, "leaf_angle": 42.0, "leaf_gravity": 0.02, "leaf_canopy_normals": 0.65, "leaf_inner_ao": 0.22},
			}
