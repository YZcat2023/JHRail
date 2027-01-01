class_name SceneryGenerator
extends Node3D
## 轨旁随机景物生成器。
## - 未指定种子时由主程序掷随机种子；指定种子则完全可复现；
## - 沿轨道按 120m 分块，每块用独立 RNG（由 全局种子+块号+景物目录指纹 派生）；
## - 植被分布是随机的：近轨随机杂草、树丛簇状随机散布（正态偏移）、稀疏孤树，
##   并受距轨道净空、房屋避让、地形坡度约束；
## - 树木网格为参数化程序化生成（主干/分枝层级/冠层叶簇），带 250m 近景/远景 LOD 切换；
## - 支持用户手动覆盖（manual placements），自动生成的其余部分照常随机；
## - 按列车所在里程流式显示/隐藏分块。

signal generated(stats)

const CHUNK_LEN := 120.0
const ACTIVE_METERS := 470.0
const MAX_LATERAL := 88.0
## 物体加载距离（米）：默认等于 ACTIVE_METERS；可由画质设置实时调整，分块激活与各 LOD 可见距离按比例联动。
var load_distance := ACTIVE_METERS
var _last_stream_s := 0.0

var track: TrackPath
var field: TerrainField
var base_seed: int = 0
var chunk_len := CHUNK_LEN
var density := 1.0
var rail_scatter := false
var tree_density_scale := 1.0
var house_density_scale := 1.0
var near_density_scale := 1.0
var prop_weights: Dictionary = {}
var catalog: Dictionary = {}
## 非空时只生成带同名 regions 标签的景物；内置道具和无 regions 的旧插件始终启用。
var active_region: String = ""
var chunks: Array = []
var manual_placements: Array = []
## 擦除留下的永久禁植区（世界坐标圆）：自动散布的树/灌木不再落进这些圆。
var keep_clear: Array = []
# 手绘橡皮独立于生成参数；每个实例保留未擦除的原始批次，解除禁植时直接复原。
var _painted_clear: Array = []
var _prop_clear: Array = []
var _prop_grid := {}
var building_pads: Array = []
var rain_eaves: Array = []
var layout_signature: String = ""
var total_instances: int = 0
var last_active_chunks: int = 0
var last_active_instances: int = 0
var catalog_fingerprint: String = ""
var _builtin_ids: PackedStringArray = PackedStringArray()
var _pending_catalog_rebuild := false
## 最近一次 generate() 的分项耗时（毫秒）：网格 / 分块 / 院落。
var last_timings: Dictionary = {}
var _litter_quad: QuadMesh

## 主程序可注入 (x, z, clearance) -> bool；返回 true 时不放置该景物（用于公路避让）。
var road_clearance_query: Callable = Callable()

func _init() -> void:
	reset_catalog()

func reset_catalog(include_houses: bool = true) -> void:
	catalog.clear()
	_builtin_ids = PackedStringArray()
	# 三类植被共用 TreeGen 离线资源。
	_register_builtin("rock", func() -> Mesh: return PropMeshFactory.rock_mesh(), 0.7, "tree", Vector2(0.60, 1.80), true)
	if not include_houses:
		# 开屏速览：房屋会挡住环绕镜头，也不该在首屏花时间建网格，这里只留石材。
		_pending_catalog_rebuild = true
		return
	var styles := ["灰墙瓦房", "夯土老屋", "木廊楼", "半敞砖棚", "水泥挑廊楼", "瓷砖两层楼", "瓷砖平房", "红砖阳台楼", "红砖全墙房", "白瓷砖楼", "白色竖条瓷砖楼", "白色竖条瓷砖平房", "米白竖条瓷砖楼"]
	for kind in styles.size():
		var id := "house" if kind == 0 else "house_%d" % kind
		_register_builtin(id, PropMeshFactory.house_mesh.bind(kind), 1.0, "building", Vector2(0.93, 1.05), true)
		catalog[id]["display_name"] = styles[kind]
		SurfaceNormalManager.apply_builtin_metadata("house", catalog[id])
	_pending_catalog_rebuild = true

	_register_flora(preload("res://assets/treegen_library.res"))
	_register_flora(preload("res://assets/treegen_east_asia.res"),true)

const EAST_NAMES := {
	"longstalk_holly":"长梗冬青", "indian_almond":"榄仁树", "japanese_pagoda_tree":"国槐",
	"mango":"芒果", "camphor_tree":"香樟", "tatar_maple":"鞑靼槭", "korean_pine":"红松",
	"chinese_tallow_tree":"乌桕", "japanese_linden":"日本椴", "mongolian_oak":"蒙古栎",
	"dwarf_stone_pine":"偃松", "japanese_spicebush":"三桠乌药", "dwarf_labrador_tea":"杜香",
	"japanese_quince":"日本木瓜", "bridewort":"柳叶绣线菊", "alder_buckthorn":"桤叶鼠李",
	"bigleaf_hydrangea":"大花绣球", "panicle_hydrangea":"圆锥绣球",
	"japanese_rose":"玫瑰", "japanese_barberry":"日本小檗"
}

const PLANT_CATEGORIES := ["tree","bush","shrub","grass","vegetation"]

static func is_plant(id: String, category: String) -> bool:
	return id != "rock" and category in PLANT_CATEGORIES

func _register_flora(bank: Resource, east := false) -> void:
	var library: Dictionary = bank.get_meta("models")
	var forms: Dictionary = bank.get_meta("forms")
	for id in library:
		var levels: Array = library[id]
		var form: String = forms[id]
		catalog[id] = {"category":form,"weight":1.0,"scale":Vector2(0.76,1.12),"shadow":true,
			"builtin":true,"flora_form":form,"_mesh":levels[0],"_mesh_far":levels[1],"_distant":levels[2],
			"name":String(id).trim_prefix("tg_").capitalize()}
		if east:
			var key := String(id).trim_prefix("tg_")
			catalog[id]["display_name"] = EAST_NAMES[key]
			catalog[id]["aliases"] = ["东亚",key.capitalize(),"灌木" if form=="shrub" else "乔木"]
			catalog[id]["brush_only"] = true

static func tree_range(item: MultiMeshInstance3D, level: int, limit: float) -> void:
	var edges := [0.0,40.0,112.0,limit]
	match item.get_meta("tg_form","tree"):
		"grass": edges = [0.0,14.0,32.0,minf(65.0,limit)]
		"shrub": edges = [0.0,24.0,58.0,minf(145.0,limit)]
	item.visibility_range_begin = edges[level]
	item.visibility_range_end = edges[level+1]
	item.visibility_range_begin_margin = 0
	item.visibility_range_end_margin = 0
	item.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED

static func tree_batch(parent: Node3D, id: String, entry: Dictionary, transforms: Array, limit: float) -> void:
	# Godot selects one LOD for the entire MultiMesh, measured from its AABB centre.
	# Keep all three levels in identical spatial cells and preserve layout indices for erasing.
	if entry.flora_form == "grass":
		_tree_cell(parent,id,entry,transforms,limit,[],0)
		return
	var width := 24.0 if entry.flora_form == "tree" else 16.0
	var cells := {}
	for i in transforms.size():
		var p: Vector3 = transforms[i].origin
		var key := Vector2i(floori(p.x/width),floori(p.z/width))
		cells.get_or_add(key,[]).append(i)
	var serial := 0
	for indices in cells.values():
		var subset := []
		for i in indices: subset.append(transforms[i])
		_tree_cell(parent,id,entry,subset,limit,indices,serial)
		serial += 1

static func _tree_cell(parent: Node3D, id: String, entry: Dictionary, transforms: Array, limit: float, indices: Array, serial: int) -> void:
	var bounds := AABB()
	var levels := [entry._mesh,entry._mesh_far,entry._distant]
	for mesh in levels:
		for xf in transforms:
			var box: AABB = xf * mesh.get_aabb()
			bounds = bounds.merge(box) if bounds.has_volume() else box
	for level in 3:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = levels[level]
		batch.instance_count = transforms.size()
		for i in transforms.size(): batch.set_instance_transform(i,transforms[i])
		var item := MultiMeshInstance3D.new()
		var suffix := ""
		if not indices.is_empty():
			suffix = "_cell%d" % serial
			item.set_meta("tg_id",id)
			item.set_meta("tg_indices",PackedInt32Array(indices))
		item.name = "MM_"+id+suffix+["","_LOD1","_LOD2"][level]
		item.multimesh = batch
		item.custom_aabb = bounds.grow(.65)
		item.set_meta("tg_level",level)
		item.set_meta("tg_form",entry.flora_form)
		item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if level==2 or entry.flora_form=="grass" else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		tree_range(item,level,limit)
		parent.add_child(item)

func _register_builtin(id: String, builder: Callable, weight: float, category: String, scale_range: Vector2, shadow: bool, far_builder: Callable = Callable()) -> void:
	var def := {"builder": builder, "weight": weight, "category": category, "scale": scale_range, "shadow": shadow, "builtin": true}
	if far_builder.is_valid():
		def["builder_far"] = far_builder
	SurfaceNormalManager.apply_builtin_metadata(id, def)
	catalog[id] = def
	_builtin_ids.append(id)

static func supports_prop(def: Dictionary, capability: String) -> bool:
	for field_name in ["capabilities","model_attributes","accessory_types","accessory_type"]:
		var raw = def.get(field_name,[])
		if raw is String and raw==capability: return true
		if (raw is Array or raw is PackedStringArray) and raw.has(capability): return true
	return capability in ["rail_snap","endpoints"] and bool(def.get(capability,false))

func register_prop(id: String, def: Dictionary) -> void:
	if not def.has("builder") or not (def["builder"] is Callable):
		push_warning("register_prop 缺少 builder: " + id)
		return
	var d: Dictionary = def.duplicate(true)
	if not d.has("weight"): d["weight"] = 1.0
	if not d.has("category"): d["category"] = "tree"
	if not d.has("scale"): d["scale"] = Vector2(0.8, 1.25)
	if not d.has("shadow"): d["shadow"] = String(d["category"]) != "near"
	catalog[id] = d
	_pending_catalog_rebuild = true

func unregister_prop(id: String) -> void:
	if catalog.has(id) and not bool(catalog[id].get("builtin", false)):
		catalog.erase(id)
		_pending_catalog_rebuild = true

func set_active_region(region: String) -> void:
	active_region = region.strip_edges().to_lower()
	_pending_catalog_rebuild = true

func _prop_allowed_in_region(e: Dictionary) -> bool:
	if active_region == "":
		return true
	var rv = e.get("regions", null)
	if rv is Array:
		return active_region in (rv as Array)
	if rv is PackedStringArray:
		return active_region in (rv as PackedStringArray)
	if rv is String:
		return String(rv) == active_region
	return true

func _clear_chunks() -> void:
	_painted_clear = []
	_prop_clear = []
	_prop_grid = {}
	for c in chunks:
		var lm: ShaderMaterial = c.get("litter_mat", null)
		if lm != null:
			PropMeshFactory.unregister_season_material(lm)
			PropMeshFactory.unregister_wind_material(lm)
		var node: Node = c.get("root", null)
		if node != null and is_instance_valid(node):
			node.queue_free()
	chunks.clear()

func _trackside_scrub_tint(id: String, ci: int, xf: Transform3D) -> Color:
	var p := xf.origin
	# A soft 18 m patch bias keeps neighboring plants related; a per-plant seed
	# adds smaller leaf-color differences without changing any placement RNG.
	var patch_rng := RandomNumberGenerator.new()
	patch_rng.seed = hash([base_seed, floori(p.x / 18.0), floori(p.z / 18.0), "scrub_tint_patch"])
	var plant_rng := RandomNumberGenerator.new()
	plant_rng.seed = hash([base_seed, ci, id, roundi(p.x * 4.0), roundi(p.z * 4.0), "scrub_tint"])
	var patch_value := patch_rng.randf_range(0.93, 1.08)
	var patch_hue := patch_rng.randf_range(-0.045, 0.045)
	var plant_value := plant_rng.randf_range(0.93, 1.09)
	var value := patch_value * plant_value
	return Color(
		clampf(value * (0.96 + patch_hue + plant_rng.randf_range(-0.025, 0.025)), 0.86, 1.20),
		clampf(value * plant_rng.randf_range(0.97, 1.06), 0.88, 1.22),
		clampf(value * (0.86 - patch_hue + plant_rng.randf_range(-0.035, 0.035)), 0.74, 1.14),
		1.0)

## 对既有分块（含预制线路）做非破坏性筛选，不重新抽样整条线路、地基、电网或道路。
const CLEAR_CELL := 32.0

func set_prop_clear(areas: Array) -> void:
	if _prop_clear == areas:
		return
	_prop_clear = areas.duplicate(true)
	_prop_grid = _clear_grid(_prop_clear)
	for c in chunks:
		_mask_chunk(c.root, c.get("manual_counts", {}), _prop_grid, c.layout, c.index, true)

func set_painted_clear(areas: Array) -> void:
	# 主场景在读档、重建和撤销后均同步此处，生成参数未转发景物笔迹。
	var host := get_parent()
	if host != null and "current_route_doc" in host:
		var route: JHRailRouteDoc = host.current_route_doc
		set_prop_clear(route.scenery.get("prop_clear", []) if route != null else [])
	if _painted_clear == areas:
		return
	_painted_clear = areas.duplicate(true)
	var grid := _clear_grid(_painted_clear)
	for c in chunks:
		_mask_chunk(c.root, c.get("manual_counts", {}), grid, c.layout, c.index)

func _clear_grid(areas: Array) -> Dictionary:
	var grid := {}
	for area: Dictionary in areas:
		if area.has("rect"):
			var rect := JHRailRouteDoc.clear_rect(area).grow(0.0001)
			for z in range(floori(rect.position.y/CLEAR_CELL),floori(rect.end.y/CLEAR_CELL)+1):
				for x in range(floori(rect.position.x/CLEAR_CELL),floori(rect.end.x/CLEAR_CELL)+1):
					grid.get_or_add(Vector2i(x,z),[]).append(rect)
			continue
		var p := Vector2(area.x, area.z)
		var r := float(area.r)
		var lo := Vector2i(((p - Vector2.ONE * r) / CLEAR_CELL).floor())
		var hi := Vector2i(((p + Vector2.ONE * r) / CLEAR_CELL).floor())
		for z in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				grid.get_or_add(Vector2i(x, z), []).append(Vector3(p.x, p.y, -r * r if area.get("restore", false) else r * r))
	return grid

# 直接使用烘焙时保存的 CPU 变换，避免在首笔擦除时同步回读整批 GPU 缓冲。
func _mask_chunk(root: Node3D, manual: Dictionary, grid: Dictionary, layout: Array, ci: int, props := false) -> void:
	var batches := {}
	if not grid.is_empty():
		for rec in layout:
			batches.get_or_add(rec.type, []).append(rec.transform)
	for node in root.get_children():
		if not node is MultiMeshInstance3D or not node.name.begins_with("MM_") or node.name.ends_with("_LOD1") or node.name.ends_with("_LOD2"):
			continue
		var id := String(node.get_meta("tg_id",String(node.name).trim_prefix("MM_")))
		var is_prop: bool = not is_plant(id,catalog.get(id, {}).get("category", ""))
		if is_prop != props:
			continue
		var transforms: Array = batches.get(id, [])
		var skip := int(manual.get(id, 0))
		if node.has_meta("tg_indices") and not transforms.is_empty():
			var subset := []
			var local_skip := 0
			for index in node.get_meta("tg_indices"):
				if index < skip: local_skip += 1
				subset.append(transforms[index])
			transforms = subset
			skip = local_skip
		var hidden := clear_indices(transforms, skip, grid)
		_mask_batch(node, hidden, transforms, id, ci)
		var far := root.get_node_or_null(NodePath(String(node.name) + "_LOD1")) as MultiMeshInstance3D
		if far != null:
			_mask_batch(far, hidden, transforms, id, ci)
		var distant := root.get_node_or_null(NodePath(String(node.name)+"_LOD2")) as MultiMeshInstance3D
		if distant != null: _mask_batch(distant,hidden,transforms,id,ci)
	if root.has_node("MobileTreeCells"):
		preload("res://src/core/mobile_rail_draw.gd").trees(root, load_distance)

static func clear_indices(transforms: Array, manual_count: int, grid: Dictionary) -> PackedInt32Array:
	var hidden := PackedInt32Array()
	for i in range(manual_count, transforms.size()):
		var pos: Vector3 = transforms[i].origin
		var cell := Vector2i(floori(pos.x / CLEAR_CELL), floori(pos.z / CLEAR_CELL))
		if not grid.has(cell):
			continue
		# 最后一笔优先，负平方半径表示局部恢复。
		var stamps: Array = grid[cell]
		for j in range(stamps.size()-1, -1, -1):
			var disc = stamps[j]
			if disc is Rect2:
				if disc.has_point(Vector2(pos.x,pos.z)):
					hidden.append(i)
					break
				continue
			if Vector2(pos.x - disc.x, pos.z - disc.y).length_squared() <= absf(disc.z):
				if disc.z >= 0:
					hidden.append(i)
				break
	return hidden

func _mask_batch(node: MultiMeshInstance3D, hidden: PackedInt32Array, transforms: Array, id: String, ci: int) -> void:
	if hidden.is_empty():
		if node.has_meta(&"unpainted"):
			node.multimesh = node.get_meta(&"unpainted")
			node.remove_meta(&"unpainted")
			node.remove_meta(&"erased")
		return
	if node.has_meta(&"erased") and node.get_meta(&"erased") == hidden:
		return
	var src: MultiMesh = node.get_meta(&"unpainted", node.multimesh)
	node.set_meta(&"unpainted", src)
	node.set_meta(&"erased", hidden)
	# 不能复制/改写成品共享缓冲；先定格式和容量，再同序写入保留的实例。
	var edited := MultiMesh.new()
	edited.mesh = src.mesh
	edited.transform_format = src.transform_format
	edited.use_custom_data = src.use_custom_data
	edited.instance_count = transforms.size() - hidden.size()
	var removed := 0
	for i in transforms.size():
		if removed < hidden.size() and hidden[removed] == i:
			removed += 1
			continue
		var dst := i - removed
		edited.set_instance_transform(dst, transforms[i])
		if src.use_custom_data:
			edited.set_instance_custom_data(dst, _trackside_scrub_tint(id, ci, transforms[i]))
	node.multimesh = edited

func _lod_margin(base_margin: float) -> float:
	return clampf(base_margin * load_distance / ACTIVE_METERS, 10.0, 90.0)

func _near_lod_end() -> float:
	return load_distance * (250.0 / ACTIVE_METERS)

func _far_lod_begin() -> float:
	return load_distance * (218.0 / ACTIVE_METERS)

func _far_lod_end() -> float:
	return load_distance

func _litter_end() -> float:
	return load_distance * (320.0 / ACTIVE_METERS)

## 调整物体加载距离并按比例更新所有分块的可见范围；不重建景物。
func set_load_distance(m: float) -> void:
	load_distance = clampf(m, 220.0, 900.0)
	var west_test := OS.has_feature("editor") and OS.get_cmdline_user_args().has("--xibu-lod0") and track != null and track.seed_value in [TrackPath.DEFAULT, TrackPath.DEFAULT]
	var locked := {}
	for c in chunks:
		var root := c["root"] as Node3D
		if root == null:
			continue
		for child in root.get_children():
			var mmi := child as MultiMeshInstance3D
			if mmi == null:
				continue
			var nm := String(mmi.name)
			if mmi.has_meta("tg_level"):
				var level: int = mmi.get_meta("tg_level")
				tree_range(mmi,level,load_distance)
				# 西埠站中心 K0+180，限定站区及两侧各一块。仅调试启动时覆盖，不改成品。
				if west_test and absf(float(c.start_s)+chunk_len*0.5-180.0) <= chunk_len:
					mmi.visible = level == 0
					if level == 0:
						mmi.visibility_range_end = load_distance
						var form: String = mmi.get_meta("tg_form")
						locked[form] = int(locked.get(form,0)) + mmi.multimesh.instance_count
			elif nm == "LeafLitter":
				mmi.visibility_range_end = _litter_end()
				mmi.visibility_range_end_margin = _lod_margin(36.0)
			elif nm.ends_with("_LOD1"):
				mmi.visibility_range_begin = _far_lod_begin()
				mmi.visibility_range_begin_margin = _lod_margin(32.0)
				mmi.visibility_range_end = _far_lod_end()
				mmi.visibility_range_end_margin = _lod_margin(60.0)
			elif nm.begins_with("MM_"):
				var tid := nm.substr(3)
				var has_far := catalog.has(tid) and (catalog[tid] as Dictionary).has("_mesh_far")
				if has_far:
					mmi.visibility_range_end = _near_lod_end()
					mmi.visibility_range_end_margin = _lod_margin(32.0)
				else:
					mmi.visibility_range_end = _far_lod_end()
					mmi.visibility_range_end_margin = _lod_margin(60.0)
		var cells := root.get_node_or_null("MobileTreeCells")
		if cells != null:
			preload("res://src/core/mobile_rail_draw.gd").tree_ranges(cells,load_distance)
	if west_test: print("[xibu-lod0] K0+000..360 ",locked)
	update_streaming(_last_stream_s)

func update_streaming(ref_s: float,eye := Vector3.INF) -> void:
	if track == null or chunks.is_empty():
		return
	_last_stream_s = ref_s
	var half := track.length * 0.5
	var ac := 0
	var ai := 0
	for c in chunks:
		var center := float(c["start_s"]) + chunk_len * 0.5
		var dist := absf(wrapf(center - ref_s, -half, half)) if track.curve.closed else absf(center-ref_s)
		var vis := dist < load_distance + chunk_len * 0.5
		if eye.is_finite():
			if not c.has("view_bounds"):
				var p := track.point_at(center,0)
				var box := AABB(p,Vector3.ZERO)
				for item in c.get("layout",[]):
					box = box.expand(item.transform.origin)
				c["view_bounds"] = box.grow(14.0)
			var bounds: AABB = c.view_bounds
			vis = eye.distance_squared_to(eye.clamp(bounds.position,bounds.end)) < load_distance*load_distance
		if bool(c["active"]) != vis:
			c["active"] = vis
			(c["root"] as Node3D).visible = vis
		if vis:
			ac += 1
			ai += int(c["count"])
	last_active_chunks = ac
	last_active_instances = ai

func get_stats() -> Dictionary:
	var per_type := {}
	var leaf_litter_count := 0
	for id in catalog.keys():
		per_type[String(id)] = 0
	for c in chunks:
		leaf_litter_count += int(c.get("litter_count", 0))
		var root: Node3D = c["root"]
		for child in root.get_children():
			if child is MultiMeshInstance3D:
				var mmi := child as MultiMeshInstance3D
				var name := String(mmi.name)
				if name.begins_with("MM_") and not name.ends_with("_LOD1") and not name.ends_with("_LOD2"):
					var key := String(mmi.get_meta("tg_id",name.substr(3)))
					per_type[key] = int(per_type.get(key, 0)) + mmi.multimesh.instance_count
	return {
		"seed": base_seed,
		"active_region": active_region,
		"chunks": chunks.size(),
		"active_chunks": last_active_chunks,
		"total_instances": total_instances,
		"active_instances": last_active_instances,
		"signature": layout_signature,
		"catalog": catalog.keys(),
		"per_type": per_type,
		"leaf_litter": leaf_litter_count,
		"track_length": track.length if track != null else 0.0,
	}


