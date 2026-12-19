class_name BirdSystem
extends Node3D
## 飞鸟系统：沿铁路环线划分 7 个区域并投放 10 种共 54 只鸟。
## 主世界用 generate(track, field, seed) 接入；独立展台用 generate_custom(defs, seed, floor_y) 接入。
## 负责：区域空间换算、栖枝实体、邻鸟避让、昼夜/视距/雨雪裁剪、随机事件记录、B 键图鉴面板。

signal action_logged(event: Dictionary)

## 降水屏蔽阈值：传入的降水强度（max(rain, snow)）超过它即视为正在下雨/下雪，
## 全群撤场——雨雪天气天上不该有任何鸟；手动雨量/雪量覆盖同样生效。
const PRECIP_BLOCK := 0.05

var track: TrackPath
var field: TerrainField
var seed_value := 0
var _custom_mode := false
var _custom_defs: Array = []
var _use_floor_override := false
var _floor_override := 0.0

var agents: Array = []
var by_species: Dictionary = {}
var by_region: Dictionary = {}
var planned_counts: Dictionary = {}
var by_flock: Dictionary = {}
var region_arenas: Dictionary = {}
var prototypes: Dictionary = {}
var events: Array = []
var _events_seq := 0
var _next_bird_id := 1
var _agents_root: Node3D
var _perch_root: Node3D
var _guide = null
var _enable_ui := false
var _capture_ui_hidden := false
var _last_active_count := 0
var _last_visible_count := 0
var _last_daylight := 1.0
var _last_precip := 0.0
var paused := false
var force_active := false
var season := 1
var _hour := 10.0
var _scenery = null
var _tree_perch_count := 0
var _tree_perch_regions := 0
var _active_time := 0.0
var _stats_printed := false
var _guide_ui_script = preload("res://src/wildlife/bird_guide_panel.gd")

func _exit_tree() -> void:
	for sid in prototypes.keys():
		var p = prototypes[sid]
		if p != null and is_instance_valid(p):
			p.free()
	prototypes.clear()

func ground_height(x: float, z: float) -> float:
	if _use_floor_override:
		return _floor_override
	if field != null:
		return field.height_at(x, z)
	return 0.0

func setup(p_track: TrackPath, p_field: TerrainField, p_seed_value: int, p_enable_ui: bool = true, p_season: int = -1) -> void:
	track = p_track
	field = p_field
	seed_value = int(p_seed_value) & 0x7fffffff
	_custom_mode = false
	_enable_ui = p_enable_ui and DisplayServer.get_name() != "headless"
	_use_floor_override = false
	_scenery = null
	if p_season >= 0:
		season = clampi(p_season, 0, 3)
	generate_world(p_enable_ui)

## 四季切换：按新季节的出现数量与活动规律重建鸟群；树栖锚点从已绑定的景物重新读取。
func set_season(p_season: int) -> void:
	var s := clampi(p_season, 0, 3)
	if s == season:
		return
	season = s
	if _custom_mode:
		generate_custom(_custom_defs, seed_value, _floor_override, _enable_ui)
	else:
		generate_world(_enable_ui)

func generate_world(p_enable_ui: bool = true) -> void:
	if track == null or field == null:
		return
	_ensure_prototypes()
	_clear_generated()
	_next_bird_id = 1
	_events_seq = 0
	_active_time = 0.0
	var tree_candidates: Array = _scan_tree_candidates()
	for rid in BirdCatalog.REGION_ORDER:
		var rd: Dictionary = BirdCatalog.region(rid)
		if rd.is_empty():
			continue
		var center_s := fposmod(float(rd.get("center_frac", 0.0)), 1.0) * track.length
		var frame := track.sample_transform(center_s)
		var side := float(rd.get("flight_side", 1.0))
		side = signf(side) if absf(side) > 0.01 else 1.0
		var near := maxf(4.0, float(rd.get("flight_near", 12.0)))
		var far := maxf(near + 8.0, float(rd.get("flight_far", 58.0)))
		var base_lateral := side * (near + far) * 0.5
		var u_half := (far - near) * 0.5
		var cp := track.point_at(center_s, base_lateral, 0.0)
		var ax := Vector3(frame.basis.x.x, 0.0, frame.basis.x.z)
		if ax.length_squared() < 1e-6:
			ax = Vector3.RIGHT
		ax = ax.normalized()
		var az := Vector3(0.0, 0.0, 1.0).slide(ax)
		if az.length_squared() < 1e-6:
			az = Vector3.BACK
		az = az.normalized()
		var v_half := _coverage_v_half(rid, rd)
		var alt_lo := float(rd.get("alt_min", 5.0))
		var alt_hi := float(rd.get("alt_max", 18.0))
		var arena := {
			"id": rid, "center": Vector3(cp.x, 0.0, cp.z), "axis_u": ax, "axis_v": az,
			"u_half": u_half, "v_half": v_half, "alt_min": alt_lo, "alt_max": alt_hi,
			"scale": 1.0, "perches": [],
			# 轨道曲线坐标：横向带 [near, far] 米整体偏在轨道一侧，任何 v 处离轨道中心线都不小于 near。
			"curvilinear": true, "center_s": center_s, "base_lateral": base_lateral,
			"side": side, "lateral_near": near, "lateral_far": far,
		}
		var ids: Array = BirdCatalog.region_species_ids(rid)
		var has_perch := false
		# 每区按真实丰度（区域生境 × 栖息地匹配 × 季节 λ）抽样，重掷种子后组成会变。
		var crng := RandomNumberGenerator.new()
		crng.seed = int(hash("jhrail-bird-count-%d-%s-%d" % [seed_value, rid, season]) & 0x7fffffff) + 1
		var counts: Dictionary = BirdCatalog.region_counts(rid, season, crng)
		planned_counts[rid] = counts.duplicate(true)
		for sid in ids:
			var spec := BirdCatalog.species(sid)
			if int(counts.get(sid, 0)) > 0 and bool(spec.get("perch", false)):
				has_perch = true
		if has_perch:
			var prng := RandomNumberGenerator.new()
			prng.seed = int(hash("jhrail-bird-perch-%d-%s-%d" % [seed_value, rid, season]) & 0x7fffffff) + 1
			var tree_perches: Array = _collect_tree_perches(arena, tree_candidates, prng, 4)
			if not tree_perches.is_empty():
				arena["perches"] = tree_perches
			else:
				# 景物尚未生成（或没有合适树）时先放枯枝占位，_generate_scenery 后会替换成真实树栖锚点。
				var cpos: Vector3 = arena["center"]
				arena["perches"] = _build_perches(prng, cpos, ax, az, u_half, v_half, 3, 2.5, 3.8, true)
		region_arenas[rid] = arena
		_spawn_agents(rid, arena, counts, _enable_ui, true)
		_arrange_flocks(rid, counts)
	_refresh_tree_perch_stats()
	_stats_printed = true
	print("[birds] 飞鸟系统就绪 | %s | 种子 %d | 区域 %d | 物种 %d | 个体 %d | 树栖点 %d | 随机状态机(季节/晨昏权重×随机时长×随机目标)" % [BirdCatalog.season_name(season), seed_value, BirdCatalog.REGION_ORDER.size(), by_species.size(), agents.size(), _tree_perch_count])
	if _enable_ui:
		_ensure_guide_ui()
		if _guide != null:
			_guide.refresh_all()

## 独立展台 / 测试用：传入区域定义列表，坐标全部由调用方给定（地面为固定平面 floor_y）。
func generate_custom(p_defs: Array, p_seed_value: int, p_floor_y: float = 0.0, p_enable_ui: bool = false) -> void:
	_custom_mode = true
	_custom_defs = p_defs
	seed_value = int(p_seed_value) & 0x7fffffff
	_use_floor_override = true
	_floor_override = p_floor_y
	_enable_ui = p_enable_ui and DisplayServer.get_name() != "headless"
	if _enable_ui and _guide == null:
		_ensure_guide_ui()
	force_active = true
	_ensure_prototypes()
	_clear_generated()
	_next_bird_id = 1
	_events_seq = 0
	_active_time = 0.0
	for def in p_defs:
		var d: Dictionary = def
		var rid := String(d.get("id", "stage"))
		var arena: Dictionary = (d.get("arena", {}) as Dictionary).duplicate(true)
		arena["id"] = rid
		region_arenas[rid] = arena
		_spawn_agents(rid, arena, d.get("counts", {}), _enable_ui, false)
		var anchors: Array = arena.get("perches", [])
		if not anchors.is_empty():
			var c: Vector3 = arena.get("center", Vector3.ZERO)
			var au: Vector3 = arena.get("axis_u", Vector3.RIGHT)
			var av: Vector3 = arena.get("axis_v", Vector3.BACK)
			for pi in anchors.size():
				var an: Dictionary = anchors[pi]
				var wxz: Vector3 = c + au * float(an.get("u", 0.0)) + av * float(an.get("v", 0.0))
				var node := _make_perch_node(pi, float(an.get("alt", 1.0)))
				node.position = Vector3(wxz.x, ground_height(wxz.x, wxz.z), wxz.z)
				node.rotation.y = float(pi) * 1.7 + float(seed_value % 17) * 0.31
				_perch_root.add_child(node)
				an["variant"] = pi
	print("[birds] 自定义展台就绪 | 种子 %d | 区域 %d | 个体 %d" % [seed_value, p_defs.size(), agents.size()])

## 让 7 个区域的巡飞带沿整条环线首尾相接：每个区段至少覆盖到相邻区中心的中点，
## 避免列车跑过半程却一段无鸟；目录里的 span_half 作为最小半长保留。
func _coverage_v_half(rid: String, rd: Dictionary) -> float:
	var base := float(rd.get("span_half", 44.0))
	if track == null or track.length <= 1.0:
		return base
	var n := BirdCatalog.REGION_ORDER.size()
	var idx := BirdCatalog.REGION_ORDER.find(rid)
	if n < 2 or idx < 0:
		return base
	var cf := float(rd.get("center_frac", 0.0))
	var prev_cf := float(BirdCatalog.region(BirdCatalog.REGION_ORDER[(idx - 1 + n) % n]).get("center_frac", cf))
	var next_cf := float(BirdCatalog.region(BirdCatalog.REGION_ORDER[(idx + 1) % n]).get("center_frac", cf))
	var g_prev := fposmod(cf - prev_cf, 1.0)
	var g_next := fposmod(next_cf - cf, 1.0)
	var cover := maxf(g_prev, g_next) * 0.5 * track.length + 4.0
	return maxf(base, cover)

func _clear_generated() -> void:
	agents.clear()
	by_species.clear()
	by_region.clear()
	planned_counts.clear()
	by_flock.clear()
	region_arenas.clear()
	events.clear()
	if _agents_root != null and is_instance_valid(_agents_root):
		_agents_root.queue_free()
	if _perch_root != null and is_instance_valid(_perch_root):
		_perch_root.queue_free()
	_agents_root = Node3D.new()
	_agents_root.name = "Agents"
	add_child(_agents_root)
	_perch_root = Node3D.new()
	_perch_root.name = "Perches"
	add_child(_perch_root)
	_tree_perch_count = 0
	_tree_perch_regions = 0

func _ensure_prototypes() -> void:
	for sid in BirdCatalog.SPECIES_ORDER:
		if not prototypes.has(sid) or prototypes[sid] == null or not is_instance_valid(prototypes[sid]):
			prototypes[sid] = BirdModelFactory.build_prototype(sid)

func _total_prototype_triangles() -> int:
	var total := 0
	for sid in prototypes.keys():
		var p = prototypes[sid]
		if p != null and is_instance_valid(p):
			total += int(p.get_meta("triangles", 0))
	return total

func _spawn_agents(rid: String, arena: Dictionary, counts: Dictionary, per_region_ui: bool, log_initial: bool) -> void:
	by_region[rid] = []
	for sid_key in counts.keys():
		var sid := String(sid_key)
		var count := int(counts[sid_key])
		var spec := BirdCatalog.species(sid)
		if spec.is_empty() or count <= 0:
			continue
		if not by_species.has(sid):
			by_species[sid] = []
		for c in count:
			var a := BirdAgent.new()
			var seed_i := int(hash("jhrail-bird-%d-%d-%s-%s-%d" % [seed_value, season, rid, sid, c]) & 0x7fffffff) + 1
			a.action_changed.connect(_on_agent_action_changed)
			_agents_root.add_child(a)
			var smul := float((arena.get("species_scale_mul", {}) as Dictionary).get(sid, 1.0))
			arena["season"] = season
			arena["hour"] = _hour
			a.setup(spec, BirdCatalog.region(rid) if not BirdCatalog.region(rid).is_empty() else {"id": rid}, arena, self, seed_i, _next_bird_id, smul, prototypes.get(sid))
			a.set_environment(season, _hour)
			agents.append(a)
			(by_species[sid] as Array).append(a)
			(by_region[rid] as Array).append(a)
			_next_bird_id += 1
	_last_active_count = agents.size()

## 秋季候鸟编队：同区同种个体合成一支“人”字雁阵，第 1 只当领队，其余左右交替列队。
func _arrange_flocks(rid: String, counts: Dictionary) -> void:
	for sid_key in counts.keys():
		var sid := String(sid_key)
		var spec := BirdCatalog.species(sid)
		if not BirdCatalog.is_flocking(spec, season):
			continue
		# 只编配本区域的同种个体，不能把别区的同种鸟拉进同一支队伍。
		var list: Array = []
		for a in by_region.get(rid, []):
			if String((a as BirdAgent).species_id) == sid:
				list.append(a)
		if list.size() < 2:
			continue
		var style: Dictionary = BirdCatalog.flock_style(spec)
		var arm := float(style.get("arm_m", 3.4))
		var back := float(style.get("back_m", 3.0))
		var leader: BirdAgent = list[0]
		var flock_id := leader.bird_id
		leader.make_flock_leader(flock_id, style)
		for i in range(1, list.size()):
			var f: BirdAgent = list[i]
			var rank := int((i + 1) / 2)
			var side := 1.0 if i % 2 == 1 else -1.0
			f.join_flock(leader, flock_id, side * arm * float(rank), back * float(rank))
		by_flock[flock_id] = list.size()

func _flock_bird_count() -> int:
	var n := 0
	for k in by_flock.keys():
		n += int(by_flock[k])
	return n

## 图鉴用：某区域某季计划投放的个体数（按当前种子抽样结果）。
func planned_count(region_id: String, species_id: String) -> int:
	var row = planned_counts.get(region_id, {})
	if row is Dictionary:
		return int((row as Dictionary).get(species_id, 0))
	return 0

func _build_perches(rng: RandomNumberGenerator, center: Vector3, axis_u: Vector3, axis_v: Vector3, u_half: float, v_half: float, count: int, alt_lo: float, alt_hi: float, make_nodes: bool) -> Array:
	var out: Array = []
	for i in count:
		var du := rng.randf_range(-0.62, 0.62) * u_half
		var dv := rng.randf_range(-0.62, 0.62) * v_half
		var alt := rng.randf_range(alt_lo, alt_hi)
		var anchor := {"u": du, "v": dv, "alt": alt, "tree": false}
		if make_nodes:
			var wxz := center + axis_u * du + axis_v * dv
			var gy := ground_height(wxz.x, wxz.z)
			var node := _make_perch_node(i, alt)
			node.position = Vector3(wxz.x, gy, wxz.z)
			node.rotation.y = rng.randf() * TAU
			_perch_root.add_child(node)
			anchor["variant"] = i
		out.append(anchor)
	return out

func _clear_perch_root_nodes() -> void:
	if _perch_root == null or not is_instance_valid(_perch_root):
		return
	for ch in _perch_root.get_children():
		_perch_root.remove_child(ch)
		ch.queue_free()

func _refresh_tree_perch_stats() -> void:
	var n := 0
	var regions := 0
	for rid in region_arenas.keys():
		var arena: Dictionary = region_arenas[rid]
		var here := 0
		for an in (arena.get("perches", []) as Array):
			if an is Dictionary and bool((an as Dictionary).get("tree", false)):
				here += 1
		if here > 0:
			n += here
			regions += 1
	_tree_perch_count = n
	_tree_perch_regions = regions

## 把真实景物里的树登记成鸟的停歇锚点；_generate_scenery 后在主世界调用。
func bind_scenery(p_scenery) -> void:
	_scenery = p_scenery
	if _custom_mode or track == null or field == null or region_arenas.is_empty():
		return
	var candidates: Array = _scan_tree_candidates()
	if candidates.is_empty():
		return
	var replaced_any := false
	for rid in region_arenas.keys():
		var arena: Dictionary = region_arenas[rid]
		if not bool(arena.get("curvilinear", false)):
			continue
		# 没有停栖鸟种的区域不需要树栖点（generate_world 不会给它们建占位枝）。
		if (arena.get("perches", []) as Array).is_empty():
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = int(hash("jhrail-tree-perch-%d-%s-%d" % [seed_value, rid, season]) & 0x7fffffff) + 1
		var fresh: Array = _collect_tree_perches(arena, candidates, rng, 4)
		if fresh.is_empty():
			continue
		if not replaced_any:
			# 树栖锚点已由真实树木承担，移除先前占位的枯枝实体（包括其它区域尚未替换的占位枝）。
			_clear_perch_root_nodes()
			replaced_any = true
		arena["perches"] = fresh
		var list: Array = by_region.get(rid, [])
		for a in list:
			(a as BirdAgent).rebind_perches(fresh)
	_refresh_tree_perch_stats()

## 读取 SceneryGenerator.chunks[*].layout 中的 category=tree 实例，换算成沿轨里程 s、横向距离 lateral 与树高。
func _scan_tree_candidates() -> Array:
	var out: Array = []
	if _scenery == null or not is_instance_valid(_scenery) or track == null:
		return out
	var sc_chunks = _scenery.get("chunks")
	var sc_catalog = _scenery.get("catalog")
	if not (sc_chunks is Array) or not (sc_catalog is Dictionary):
		return out
	var n: int = int(track._n)
	var samples: PackedVector3Array = track._samples
	if n <= 0 or samples.is_empty():
		return out
	for c in (sc_chunks as Array):
		if not (c is Dictionary):
			continue
		var layout = (c as Dictionary).get("layout", [])
		if not (layout is Array):
			continue
		for entry in (layout as Array):
			if not (entry is Dictionary):
				continue
			var ed: Dictionary = entry
			var tid := String(ed.get("type", ""))
			var ce = (sc_catalog as Dictionary).get(tid, {})
			if not (ce is Dictionary) or String((ce as Dictionary).get("category", "")) != "tree":
				continue
			var xf = ed.get("transform", null)
			if not (xf is Transform3D):
				continue
			var tf: Transform3D = xf
			var o := tf.origin
			var best_i := 0
			var best_d2 := INF
			for i in n:
				var sp := samples[i]
				var dx := sp.x - o.x
				var dz := sp.z - o.z
				var d2 := dx * dx + dz * dz
				if d2 < best_d2:
					best_d2 = d2
					best_i = i
			var s := track.length * float(best_i) / float(n)
			for _refine in 2:
				var fr := track.sample_transform(s)
				var d := o - fr.origin
				var lat_axis := Vector3(fr.basis.x.x, 0.0, fr.basis.x.z)
				var fwd := Vector3(-fr.basis.z.x, 0.0, -fr.basis.z.z)
				if lat_axis.length_squared() > 1e-6:
					lat_axis = lat_axis.normalized()
				if fwd.length_squared() > 1e-6:
					fwd = fwd.normalized()
				s = fposmod(s + d.dot(fwd), track.length)
			var fr2 := track.sample_transform(s)
			var rel := o - fr2.origin
			var la := Vector3(fr2.basis.x.x, 0.0, fr2.basis.x.z)
			if la.length_squared() < 1e-6:
				continue
			var lateral := rel.dot(la.normalized())
			var mesh = (ce as Dictionary).get("_mesh", null)
			var tree_h := 4.5
			if mesh is Mesh:
				tree_h = float((mesh as Mesh).get_aabb().end.y) * maxf(0.3, tf.basis.get_scale().y)
			tree_h = clampf(tree_h, 2.5, 18.0)
			out.append({
				"s": s, "lateral": lateral, "alt": clampf(tree_h * 0.42, 2.4, 8.0),
				"type": tid, "height": tree_h,
			})
	return out

## 从树候选中为某区域挑选沿 v 方向均匀分布的停歇树。只接受完全位于外移巡飞带内的树。
func _collect_tree_perches(arena: Dictionary, candidates: Array, rng: RandomNumberGenerator, want: int) -> Array:
	var out: Array = []
	if candidates.is_empty() or track == null:
		return out
	var center_s := float(arena.get("center_s", 0.0))
	var base_lateral := float(arena.get("base_lateral", 0.0))
	var side := float(arena.get("side", 1.0))
	var near := float(arena.get("lateral_near", 12.0))
	var far := float(arena.get("lateral_far", 58.0))
	var u_half := float(arena.get("u_half", 20.0))
	var v_half := float(arena.get("v_half", 40.0))
	var v_span := v_half * 0.84
	var half_len := track.length * 0.5
	var pool: Array = []
	for raw in candidates:
		if not (raw is Dictionary):
			continue
		var rec: Dictionary = raw
		var lat := float(rec.get("lateral", 0.0))
		if lat * side <= 0.0:
			continue
		var abs_lat := absf(lat)
		if abs_lat < near + 0.6 or abs_lat > far - 0.6:
			continue
		var v := wrapf(float(rec.get("s", 0.0)) - center_s, -half_len, half_len)
		if absf(v) > v_span:
			continue
		var u := lat - base_lateral
		if absf(u) > u_half * 0.94:
			continue
		# 巡飞带边界是椭圆（u/u_half)^2+(v/v_half)^2<=0.985；树锚点留 10% 余量，避免鸟被边界夹住落不到树。
		var e2 := (u / maxf(u_half, 0.01)) * (u / maxf(u_half, 0.01)) + (v / maxf(v_half, 0.01)) * (v / maxf(v_half, 0.01))
		if e2 > 0.81:
			continue
		pool.append({"u": u, "v": v, "alt": float(rec.get("alt", 3.0)), "type": String(rec.get("type", "")), "height": float(rec.get("height", 4.5))})
	if pool.is_empty():
		return out
	pool.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["v"]) < float(b["v"]))
	var used: Dictionary = {}
	var picks := mini(want, pool.size())
	for bi in picks:
		var lo := -v_span + (2.0 * v_span) * float(bi) / float(picks)
		var hi := -v_span + (2.0 * v_span) * float(bi + 1) / float(picks)
		var bucket: Array = []
		for pi in pool.size():
			if used.has(pi):
				continue
			var pv := float((pool[pi] as Dictionary)["v"])
			if pv >= lo and (pv < hi or (bi == picks - 1 and pv <= hi + 0.01)):
				bucket.append(pi)
		var pick_i := -1
		if not bucket.is_empty():
			pick_i = int(bucket[rng.randi() % bucket.size()])
		else:
			var best_d := INF
			for pi in pool.size():
				if used.has(pi):
					continue
				var dd := absf(float((pool[pi] as Dictionary)["v"]) - (lo + hi) * 0.5)
				if dd < best_d:
					best_d = dd
					pick_i = pi
		if pick_i < 0:
			continue
		used[pick_i] = true
		var p: Dictionary = pool[pick_i]
		var u_tree := float(p["u"])
		# 锚点从树干轴线向巡飞带中心偏 0.45–0.8m，让鸟落在树冠枝侧而不是嵌进树干。
		var u_shift := minf(rng.randf_range(0.45, 0.80), absf(u_tree) * 0.45)
		var u_anchor := u_tree - signf(u_tree) * u_shift
		out.append({
			"u": u_anchor, "tree_u": u_tree, "v": float(p["v"]), "alt": clampf(float(p["alt"]), 2.0, 8.0),
			"tree": true, "tree_type": String(p["type"]), "tree_height": float(p["height"]), "variant": bi,
		})
	return out

func _make_perch_node(index: int, height: float) -> Node3D:
	var node := Node3D.new()
	node.name = "Perch_%02d" % index
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bark_a := Color(0.25, 0.20, 0.15)
	var bark_b := Color(0.35, 0.29, 0.22)
	var top := Vector3(0.08 * sin(float(index) * 2.1 + 0.5), height, 0.05 * cos(float(index) * 1.3))
	# 一根略弯的枯枝主干，顶端就是落鸟点
	var p0 := Vector3.ZERO
	var p1 := top * 0.48 + Vector3(0.09, 0.0, 0.06)
	var p2 := top
	BirdModelFactory._segment(st, p0, p1, 0.075, 0.052, bark_a, bark_b, 6, true)
	BirdModelFactory._segment(st, p1, p2, 0.052, 0.032, bark_b, bark_b, 6, true)
	# 两条侧枝，让“鸟为什么会落在这里”在画面上有实体依据
	var fork := p1 + (p2 - p1) * 0.25
	var side_a := Vector3(-0.68, 0.18, 0.24)
	var side_b := Vector3(0.58, 0.26, -0.34)
	BirdModelFactory._segment(st, fork, fork + side_a, 0.034, 0.012, bark_b, bark_b, 5, true)
	BirdModelFactory._segment(st, fork, fork + side_b, 0.032, 0.011, bark_b, bark_b, 5, true)
	BirdModelFactory._cone(st, fork + side_b * 0.72, Vector3(0.37, 0.12, 0.9).normalized(), 0.38, 0.014, bark_b, bark_b, 5)
	# 顶部小分叉
	BirdModelFactory._cone(st, p2 + Vector3(0.0, -0.08, 0.0), Vector3(-0.55, 0.42, 0.25).normalized(), 0.26, 0.022, bark_b, bark_b, 5)
	BirdModelFactory._cone(st, p2 + Vector3(0.0, -0.07, 0.0), Vector3(0.42, 0.38, -0.36).normalized(), 0.24, 0.020, bark_b, bark_b, 5)
	var mesh: ArrayMesh = st.commit()
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, BirdModelFactory.bird_material())
	var mi := MeshInstance3D.new()
	mi.name = "BranchMesh"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	node.add_child(mi)
	return node

func _ensure_guide_ui() -> void:
	if _guide != null and is_instance_valid(_guide):
		return
	_guide = _guide_ui_script.new()
	add_child(_guide)
	_guide.setup(self)
	_guide.set_capture_hidden(_capture_ui_hidden)

func set_capture_ui_hidden(hidden: bool) -> void:
	_capture_ui_hidden = hidden
	if _guide != null and is_instance_valid(_guide):
		_guide.set_capture_hidden(hidden)

func toggle_guide() -> void:
	if _guide == null or not is_instance_valid(_guide):
		return
	_guide.toggle()

func close_guide() -> void:
	if _guide != null and is_instance_valid(_guide) and _guide.is_open():
		_guide.close()

func is_guide_open() -> bool:
	return _guide != null and is_instance_valid(_guide) and _guide.is_open()

func reseed_random() -> int:
	var new_seed := int((Time.get_ticks_usec() ^ (seed_value * 2654435761)) & 0x7fffffff)
	seed_value = new_seed
	if _custom_mode:
		generate_custom(_custom_defs, seed_value, _floor_override, _enable_ui)
	else:
		generate_world(_enable_ui)
	return seed_value

func update_system(dt: float, camera_pos: Vector3, daylight: float = 1.0, wind01: float = 0.0, wind_dir: Vector3 = Vector3.ZERO, time_hours: float = 10.0, precip01: float = 0.0) -> void:
	if agents.is_empty():
		return
	_last_daylight = daylight
	_last_precip = precip01
	_hour = fposmod(time_hours, 24.0)
	_active_time += dt
	if paused:
		_last_visible_count = 0
		return
	# 雨/雷雨/雷暴/雪（含手动雨量雪量覆盖）期间全群撤场：与夜间同样处理，雨停后自动恢复。
	if not force_active and precip01 > PRECIP_BLOCK:
		for a in agents:
			var ag0: BirdAgent = a
			if ag0.visible:
				ag0.visible = false
		_last_visible_count = 0
		return
	var day_ok := force_active or daylight > 0.18
	var visible_list: Array = []
	for a in agents:
		var ag: BirdAgent = a
		if not day_ok:
			if ag.visible:
				ag.visible = false
			continue
		var dist := ag.position.distance_to(camera_pos)
		var spec := ag.species
		# 视距按体型分档，但大型鸟不再给到 310 m：那样远处只剩几只白色涉禽，
		# 会把“偶见”看成“到处都是”。小体型 150 m、中型 210 m、长身大型 235 m。
		var far := 150.0
		if not bool(spec.get("small", false)):
			far = 210.0
		if String(spec.get("build", "")) == "longbird":
			far = 235.0
		var vis := force_active or dist <= far
		if ag.visible != vis:
			ag.visible = vis
		if vis:
			ag.set_environment(season, _hour)
			visible_list.append(ag)
			ag.avoid = Vector3.ZERO
	# 邻鸟避让：只对当前可见个体计算，54 只鸟的 O(n²) 很轻。
	var n := visible_list.size()
	for i in n:
		var a: BirdAgent = visible_list[i]
		for j in range(i + 1, n):
			var b: BirdAgent = visible_list[j]
			# 同一雁阵内部维持编队间距，不做邻鸟互推，否则队形会被推散。
			if a.flock_id != 0 and a.flock_id == b.flock_id:
				continue
			var dv := a.position - b.position
			var min_d := (a._collision_radius + b._collision_radius) * 0.82
			var d2 := dv.length_squared()
			if d2 < min_d * min_d and d2 > 1e-6:
				var d := sqrt(d2)
				var push := dv / d * ((1.0 - d / min_d) * 4.2)
				a.avoid += push
				b.avoid -= push
	# 风的侧向漂移只影响正在滑翔的个体，幅度很小，不破坏区域约束。
	if wind01 > 0.05 and wind_dir.length_squared() > 0.01:
		var wd := Vector3(wind_dir.x, 0.0, wind_dir.z).normalized()
		for a2 in visible_list:
			var ag2: BirdAgent = a2
			if ag2.state == BirdAgent.State.GLIDE:
				ag2.avoid += wd * wind01 * 0.9
	for a3 in visible_list:
		(a3 as BirdAgent).tick(dt)
	_last_visible_count = visible_list.size()

func _on_agent_action_changed(agent: BirdAgent, old_state: int, new_state: int) -> void:
	var action := agent.state_label
	if old_state == new_state and new_state == BirdAgent.State.PERCH:
		action = "落枝停歇"
	elif old_state == BirdAgent.State.PERCH and new_state == BirdAgent.State.PERCH:
		action = "离枝起飞"
	_push_event({
		"t": _active_time, "species_id": agent.species_id, "name": String(agent.species.get("name", agent.species_id)),
		"region_id": agent.region_id, "bird_id": agent.bird_id, "action": action, "state": new_state,
		"forced": false,
	})

func _push_event(e: Dictionary) -> void:
	_events_seq += 1
	var ev := e.duplicate(true)
	ev["seq"] = _events_seq
	events.append(ev)
	while events.size() > 10:
		events.pop_front()
	action_logged.emit(ev)

func _record_forced(agent: BirdAgent, action: String) -> void:
	_push_event({
		"t": _active_time, "species_id": agent.species_id, "name": String(agent.species.get("name", agent.species_id)),
		"region_id": agent.region_id, "bird_id": agent.bird_id, "action": action, "state": agent.state, "forced": true,
	})

func trigger_random_species(species_id: String) -> String:
	var list: Array = by_species.get(species_id, [])
	if list.is_empty():
		return ""
	var last := ""
	for a in list:
		var ag: BirdAgent = a
		last = ag.force_random_action(maxf(3.0, ag.state_duration))
		_record_forced(ag, last)
	return last

func trigger_random_region(region_id: String) -> int:
	var list: Array = by_region.get(region_id, [])
	var n := 0
	for a in list:
		var ag: BirdAgent = a
		var act := ag.force_random_action(maxf(3.0, ag.state_duration))
		_record_forced(ag, act)
		n += 1
	return n

func trigger_random_burst(count: int = 8) -> int:
	if agents.is_empty():
		return 0
	var n := mini(count, agents.size())
	for i in n:
		var ag: BirdAgent = agents[(Time.get_ticks_usec() + i * 7 + rng_pick_seed()) % agents.size()]
		var act := ag.force_random_action(maxf(3.0, ag.state_duration))
		_record_forced(ag, act)
	return n

func rng_pick_seed() -> int:
	return int(randi()) & 0x7fffffff

func get_live_rows() -> Dictionary:
	var out: Dictionary = {}
	for sid in BirdCatalog.SPECIES_ORDER:
		var spec := BirdCatalog.species(sid)
		var counts: Dictionary = {}
		var list: Array = by_species.get(sid, [])
		var active := 0
		for a in list:
			var ag: BirdAgent = a
			active += 1
			var k := ag.state_label if not ag._perched else "停歇跳跃"
			counts[k] = int(counts.get(k, 0)) + 1
		var parts: Array = []
		for k in counts.keys():
			parts.append("%s×%d" % [String(k), int(counts[k])])
		var summary := " · ".join(PackedStringArray(parts))
		if active == 0:
			var note := BirdCatalog.season_note(spec, season)
			summary = ("本季未在本区出现" if note == "" else ("本季未在本区出现 · " + note))
		var planned := 0
		for rid in planned_counts.keys():
			planned += int((planned_counts[rid] as Dictionary).get(sid, 0))
		out[sid] = {
			"active": active, "counts": counts, "summary": summary,
			"planned": planned,
			"season_note": BirdCatalog.season_note(spec, season),
		}
	return out

func get_stats() -> Dictionary:
	var states: Dictionary = {}
	for a in agents:
		var ag: BirdAgent = a
		var k: String = String(BirdAgent.STATE_KEYS[ag.state])
		states[k] = int(states.get(k, 0)) + 1
	return {
		"seed": seed_value, "agents": agents.size(), "visible": _last_visible_count, "daylight": _last_daylight,
		"regions": region_arenas.size(), "species": by_species.size(), "states": states,
		"season": season, "season_name": BirdCatalog.season_name(season), "hour": _hour,
		"tree_perches": _tree_perch_count, "tree_perch_regions": _tree_perch_regions,
		"perch_nodes": _perch_root.get_child_count() if _perch_root != null and is_instance_valid(_perch_root) else 0,
		"prototype_triangles": _total_prototype_triangles(), "paused": paused, "force_active": force_active,
		"flocks": by_flock.size(), "flock_birds": _flock_bird_count(),
		"precip": _last_precip,
	}
