class_name RoadNetwork
extends RefCounted
## 公路网络 / 车道图：节点、边、双向右侧通行车道、交叉口选择、断头路与草地避让遮罩。
## 坐标系与 JHRail 一致：XZ 平面为地面，+Y 向上，单位米。

const MAX_GRADE := 0.04
const RAMP_GRADE := 0.08
const LEVEL_END := 6.0
const SAMPLE_STEP := 3.2
const GRID_CELL := 24.0
const GRID_EXTENT := 512.0
const MASK_SIZE := 512
const GRASS_BLOCK_RADIUS := 5.2
const GRASS_FEATHER := 5.5
const SCENERY_BASE_CLEARANCE := 4.2

var nodes: Dictionary = {}
var edges: Array = []
var lanes: Array = []
var underpasses: Array = []
var _edge_by_id: Dictionary = {}
var _lane_by_id: Dictionary = {}
var _grid: Dictionary = {}
var _field: TerrainField
var _mask_bytes := PackedByteArray()
var _mask_size := 0
var _built := false

func clear() -> void:
	nodes.clear()
	edges.clear()
	lanes.clear()
	underpasses.clear()
	_edge_by_id.clear()
	_lane_by_id.clear()
	_grid.clear()
	_mask_bytes = PackedByteArray()
	_mask_size = 0
	_built = false
	_field = null

func add_node(id: String, p: Vector2) -> int:
	assert(not nodes.has(id), "duplicate road node: " + id)
	var idx := nodes.size()
	nodes[id] = {"id": id, "pos": p, "edges": [], "idx": idx}
	return idx

func add_edge(id: String, a: String, b: String, via: Array = [], surface: String = "asphalt", width: float = 7.0, speed: float = 12.0, label: String = "") -> int:
	assert(nodes.has(a) and nodes.has(b), "missing road node for edge " + id)
	assert(not _edge_by_id.has(id), "duplicate road edge: " + id)
	var ctrl: Array = [nodes[a]["pos"]]
	ctrl.append_array(via)
	ctrl.append(nodes[b]["pos"])
	var idx := edges.size()
	var edge := {
		"id": id, "a": a, "b": b, "control": ctrl, "surface": surface,
		"width": maxf(width, 2.4), "half_width": maxf(width, 2.4) * 0.5,
		"speed_limit": maxf(speed, 4.0), "label": label,
		"center2d": PackedVector2Array(), "center": PackedVector3Array(),
		"cum": PackedFloat32Array(), "length": 0.0, "lanes": [],
		"idx": idx,
	}
	edges.append(edge)
	_edge_by_id[id] = idx
	(nodes[a]["edges"] as Array).append(idx)
	(nodes[b]["edges"] as Array).append(idx)
	return idx

func node_pos(id: String) -> Vector2:
	return nodes[id]["pos"] as Vector2

func edge_by_id(id: String) -> Dictionary:
	return edges[int(_edge_by_id[id])]

func lane_by_id(id: String) -> Dictionary:
	return lanes[int(_lane_by_id[id])]

func build_demo(track: TrackPath = null) -> void:
	## JHRail 1 km 地形上的默认公路网：内环（位于铁路环线内侧）+ 外环 + 4 条与铁路正交的穿心干道
	## + 12 条断头支路。穿心干道沿铁路法线方向笔直穿过铁路，交叉角严格为 90°。
	clear()
	if track != null and track.seed_value in [TrackPath.DEFAULT, TrackPath.DEFAULT, TrackPath.BLANK]: return
	if track != null and not track.curve.closed:
		for side in [-1,1]:
			var id := "station_%d_" % side
			var corners := [Vector2(-298,side*329),Vector2(-56,side*329),Vector2(-56,side*242),Vector2(-298,side*242)]
			for i in 4:
				add_node(id+str(i), corners[i])
			for i in 4:
				add_edge(id+"street"+str(i), id+str(i), id+str((i+1)%4))
		return
	const INNER_R := 120.0
	const OUTER := 320.0
	var inner_bounds: Array = []
	var outer_bounds: Array = []
	for i in 16:
		var ang := -TAU * float(i) / 16.0
		var p := Vector2(cos(ang), sin(ang)) * INNER_R
		add_node("inner_%02d" % i, p)
		inner_bounds.append({"id": "inner_%02d" % i, "pos": p})
	var outer_names := ["E", "NE", "N", "NW", "W", "SW", "S", "SE"]
	for j in 8:
		var p := Vector2.ZERO
		if j % 2 == 0:
			var ang := -TAU * float(j) / 8.0
			p = Vector2(cos(ang), sin(ang)) * OUTER
		else:
			match j:
				1: p = Vector2(OUTER, -OUTER)
				3: p = Vector2(-OUTER, -OUTER)
				5: p = Vector2(-OUTER, OUTER)
				_: p = Vector2(OUTER, OUTER)
		add_node("outer_%s" % outer_names[j], p)
		outer_bounds.append({"id": "outer_%s" % outer_names[j], "pos": p})
	# 正交穿心干道：沿铁路法线穿过铁路，两端分别在内环、外环上新增路口节点。
	var connectors: Array = []
	if track != null and track.length > 1.0:
		connectors = _plan_perpendicular_crossings(track, INNER_R, OUTER)
		for ci in connectors.size():
			var c: Dictionary = connectors[ci]
			var in_id := "xing_in_%d" % ci
			var out_id := "xing_out_%d" % ci
			c["in_id"] = in_id
			c["out_id"] = out_id
			add_node(in_id, c["in_pos"] as Vector2)
			add_node(out_id, c["out_pos"] as Vector2)
			inner_bounds.append({"id": in_id, "pos": c["in_pos"]})
			outer_bounds.append({"id": out_id, "pos": c["out_pos"]})
	# 内环：按极角排序后逐段连成沥青弧线。
	inner_bounds.sort_custom(_sort_bounds_by_angle)
	for k in inner_bounds.size():
		var a: Dictionary = inner_bounds[k]
		var b: Dictionary = inner_bounds[(k + 1) % inner_bounds.size()]
		var pa: Vector2 = a["pos"]
		var pb: Vector2 = b["pos"]
		var mid := (pa.normalized() + pb.normalized()).normalized() * INNER_R
		add_edge("ring_%02d" % k, String(a["id"]), String(b["id"]), [mid], "asphalt", 7.0, 11.5, "内环公路")
	# 外环：按极角排序后逐段连成沥青干线，中段略向外鼓。
	outer_bounds.sort_custom(_sort_bounds_by_angle)
	for k in outer_bounds.size():
		var a: Dictionary = outer_bounds[k]
		var b: Dictionary = outer_bounds[(k + 1) % outer_bounds.size()]
		var pa: Vector2 = a["pos"]
		var pb: Vector2 = b["pos"]
		var mid := (pa + pb) * 0.5
		var ang_gap := acos(clampf(pa.normalized().dot(pb.normalized()), -1.0, 1.0))
		var bulge := 4.2 * sin(ang_gap) / sin(PI * 0.25)
		add_edge("outer_%02d" % k, String(a["id"]), String(b["id"]), [mid + mid.normalized() * bulge], "asphalt", 7.6, 14.0, "外环干线")
	# 4 条正交穿心干道：内环路口 → 铁路法线交叉点 → 外环路口，控制点共线保证严格直线。
	for idx in connectors.size():
		var c: Dictionary = connectors[idx]
		var pin: Vector2 = c["in_pos"]
		var pout: Vector2 = c["out_pos"]
		var p: Vector2 = c["point"]
		add_edge("arterial_%02d" % idx, String(c["in_id"]), String(c["out_id"]), [
			pin.lerp(pout, 0.33), p, pin.lerp(pout, 0.66),
		], "asphalt", 7.2, 12.0, "穿心干道")
	# 四个正向出口：伸出世界边缘，均以断头路结束。
	for j in [0, 2, 4, 6]:
		var a := node_pos("outer_%s" % outer_names[j])
		var out := (Vector2(a.x, 0.0) if absf(a.x) > 1.0 else Vector2(0.0, a.y)).normalized()
		var end_p := a + out * 146.0
		var end_id := "exit_end_%s" % outer_names[j]
		add_node(end_id, end_p)
		add_edge("exit_%s" % outer_names[j], "outer_%s" % outer_names[j], end_id, [a + out * 68.0 + Vector2(-out.y, out.x) * 1.8], "asphalt", 6.4, 12.5, "环外出口")
	# 四个外环角部的碎石支路：折回内侧，形成断头路。
	for j in [1, 3, 5, 7]:
		var a := node_pos("outer_%s" % outer_names[j])
		var end_p := a * 0.78
		var end_id := "corner_end_%s" % outer_names[j]
		add_node(end_id, end_p)
		add_edge("corner_spur_%s" % outer_names[j], "outer_%s" % outer_names[j], end_id, [(a + end_p) * 0.5 + Vector2(-a.y, a.x).normalized() * 4.5], "gravel", 4.4, 8.5, "田埂碎石路")
	# 四条内环碎石支路：向外伸入田间，末端无连接（仍位于铁路环线内侧）。
	for i in [1, 5, 9, 13]:
		var a := node_pos("inner_%02d" % i)
		var out := a.normalized()
		var end_p := a + out * 54.0
		var end_id := "field_end_%02d" % i
		add_node(end_id, end_p)
		add_edge("field_spur_%02d" % i, "inner_%02d" % i, end_id, [a + out * 27.0 + Vector2(-out.y, out.x) * 2.5], "gravel", 4.2, 8.0, "田间碎石路")

static func _sort_bounds_by_angle(a: Dictionary, b: Dictionary) -> bool:
	var pa: Vector2 = a["pos"]
	var pb: Vector2 = b["pos"]
	return atan2(pa.y, pa.x) < atan2(pb.y, pb.x)

func _plan_perpendicular_crossings(track: TrackPath, inner_r: float, outer_r: float) -> Array:
	## 在铁路环线上均匀选 4 个交叉站位；每个站位取铁路法线（与铁路切线成 90°），
	## 并与内环/外环圆求交，得到沿法线方向的直线穿心干道。站位的选择兼顾两端坡道长度。
	var out: Array = []
	var fracs := [0.125, 0.375, 0.625, 0.875]
	var total := track.length
	for k in fracs.size():
		var target: float = float(fracs[k]) * total
		var span := 0.06 * total
		var steps := 60
		var best_score := -1e9
		var best: Dictionary = {}
		for si in steps + 1:
			var s := fposmod(target - span + 2.0 * span * float(si) / float(steps), total)
			var st := _crossing_line_at(track, s, inner_r, outer_r)
			if st.is_empty():
				continue
			# Avoid near-coincident junctions and parallel overlap with field spurs.
			var spacing := INF
			for node in nodes.values():
				var pos: Vector2 = node.pos
				spacing = minf(spacing, pos.distance_to(st.in_pos))
				spacing = minf(spacing, pos.distance_to(st.out_pos))
			if spacing < 16.0:
				continue
			var score := minf(float(st["t_in"]), float(st["t_out"]))
			# 期望两端坡道都尽量长：下限封顶后优先保证较短一侧。
			score = minf(score, 92.0) + 0.02 * float(st["t_in"])
			if score > best_score:
				best_score = score
				best = st
		if not best.is_empty():
			out.append(best)
	return out

func _crossing_line_at(track: TrackPath, s: float, inner_r: float, outer_r: float) -> Dictionary:
	var p3 := track.curve.sample_baked(fposmod(s, track.length), true)
	var p0 := track.curve.sample_baked(fposmod(s - 2.0, track.length), true)
	var p1 := track.curve.sample_baked(fposmod(s + 2.0, track.length), true)
	var p := Vector2(p3.x, p3.z)
	var t2 := Vector2(p1.x - p0.x, p1.z - p0.z)
	if t2.length_squared() < 1e-8:
		return {}
	t2 = t2.normalized()
	var n := Vector2(t2.y, -t2.x)
	if n.dot(p) < 0.0:
		n = -n
	var pn := p.dot(n)
	var r2 := p.length_squared()
	# 交叉点在圆外/内：向内沿 -n 先到达内环近侧交点，向外沿 +n 到达外环交点。
	var disc_in := inner_r * inner_r - (r2 - pn * pn)
	var disc_out := pn * pn + outer_r * outer_r - r2
	if disc_in <= 0.0 or disc_out <= 0.0:
		return {}
	var t_in := pn - sqrt(disc_in)
	var t_out := -pn + sqrt(disc_out)
	if t_in < 20.0 or t_out < 20.0:
		return {}
	return {"track_s": s, "point": p, "normal": n, "in_pos": p - n * t_in, "out_pos": p + n * t_out, "t_in": t_in, "t_out": t_out}

func finalize(field: TerrainField, track: TrackPath = null) -> void:
	_field = field
	lanes.clear()
	_lane_by_id.clear()
	_grid.clear()
	underpasses.clear()
	# 第一阶段：平面线形与水平弧长。
	for ei in edges.size():
		var edge: Dictionary = edges[ei]
		var c2 := _catmull_rom(edge["control"] as Array, SAMPLE_STEP)
		var n := c2.size()
		var cum2 := PackedFloat32Array()
		cum2.resize(n)
		var acc2 := 0.0
		for i in n:
			if i > 0:
				acc2 += c2[i].distance_to(c2[i - 1])
			cum2[i] = acc2
		edge["center2d"] = c2
		edge["cum2d"] = cum2
		edge["length2d"] = acc2
	# 第二阶段：识别与铁路的平面交叉并登记路堑剖面（必须在采样高程前完成）。
	var ptrack: TrackPath = track
	if ptrack == null and field != null:
		ptrack = field.track
	if ptrack != null and ptrack.length > 0.5:
		underpasses = RoadUnderpass.build_underpasses(edges, ptrack)
	if field != null:
		field.set_road_carves(underpasses)
	# 先定共享路口标高，再按弧长生成纵断面。路床只能跟随路面，不能反过来。
	_design_nodes(field)
	for ei in edges.size():
		var edge: Dictionary = edges[ei]
		var c2: PackedVector2Array = edge["center2d"] as PackedVector2Array
		var n := c2.size()
		var c3 := PackedVector3Array()
		var cum := PackedFloat32Array()
		c3.resize(n)
		cum.resize(n)
		var acc := 0.0
		for i in n:
			if i > 0:
				acc += c2[i].distance_to(c2[i - 1])
			cum[i] = acc
			var y := _profile_height(edge, acc)
			c3[i] = Vector3(c2[i].x, y, c2[i].y)
		edge["center"] = c3
		edge["cum"] = cum
		edge["length"] = acc
		var weight := float(edge["width"])
		edge["lane_offset"] = weight * 0.25
		var lane_list: Array = []
		for rev in 2:
			var lane := _make_lane(edge, ei, rev == 1)
			var li := lanes.size()
			lanes.append(lane)
			_lane_by_id[lane["id"]] = li
			lane_list.append(li)
		edge["lanes"] = lane_list
	field.set_road_beds(edges)
	_build_grid()
	_rebuild_grass_mask()
	_built = true

func _design_nodes(field: TerrainField) -> void:
	for node in nodes.values():
		var p: Vector2 = node.pos
		node.y = field.corridor_height_at(p.x, p.y)
	# ramp_weight 的最大导数为 1.25。先给桥下两端留足缓坡长度。
	for c in underpasses:
		var e: Dictionary = edges[c.edge]
		for id in [e.a, e.b]:
			var run := _ramp_run(e, c, id == e.a)
			nodes[id].y = minf(nodes[id].y, RoadUnderpass.ROAD_SURFACE_BOTTOM_Y + run * RAMP_GRADE / 1.25)
	# 只下调过高端点，沿相邻路段传播；短边两端共用同一平台。
	for pass_index in nodes.size():
		var changed := false
		for e in edges:
			var a: Dictionary = nodes[e.a]
			var b: Dictionary = nodes[e.b]
			var limit := maxf(0.0, e.length2d - 2.0 * LEVEL_END) * MAX_GRADE / 1.25
			if absf(a.y - b.y) > limit + 0.000001:
				a.y = minf(a.y, b.y + limit)
				b.y = minf(b.y, a.y + limit)
				changed = true
		if not changed:
			break

func _ramp_run(e: Dictionary, c: Dictionary, start: bool) -> float:
	var distance: float = c.s2d if start else e.length2d - c.s2d
	return maxf(0.001, distance - c.flat_s - LEVEL_END)

func _profile_height(e: Dictionary, s: float) -> float:
	var a: float = nodes[e.a].y
	var b: float = nodes[e.b].y
	var crossings: Array = e.get("underpasses", [])
	if not crossings.is_empty():
		var c: Dictionary = crossings[0]
		var start: bool = s < c.s2d
		var t := (absf(s - c.s2d) - float(c.flat_s)) / _ramp_run(e, c, start)
		return lerpf(a if start else b, RoadUnderpass.ROAD_SURFACE_BOTTOM_Y, RoadUnderpass.ramp_weight(t))
	var x := (s - LEVEL_END) / maxf(0.001, e.length2d - 2.0 * LEVEL_END)
	return lerpf(b, a, RoadUnderpass.ramp_weight(x))

func _make_lane(edge: Dictionary, ei: int, reverse: bool) -> Dictionary:
	var c2: PackedVector2Array = edge["center2d"]
	var n := c2.size()
	var pts := PackedVector3Array()
	var cum := PackedFloat32Array()
	pts.resize(n)
	cum.resize(n)
	var off := float(edge["lane_offset"])
	var acc := 0.0
	for k in n:
		var i := (n - 1 - k) if reverse else k
		var ip := mini(i + 1, n - 1)
		var im := maxi(i - 1, 0)
		var tan2 := (c2[ip] - c2[im]).normalized()
		if reverse:
			tan2 = -tan2
		var right2 := Vector2(-tan2.y, tan2.x)
		var p2 := c2[i] + right2 * off
		var y: float = edge.center[i].y + 0.026
		pts[k] = Vector3(p2.x, y, p2.y)
		if k > 0:
			acc += pts[k].distance_to(pts[k - 1])
		cum[k] = acc
	return {
		"id": "%s:%s" % [String(edge["id"]), "ba" if reverse else "ab"],
		"edge": ei, "from_node": edge["b"] if reverse else edge["a"],
		"to_node": edge["a"] if reverse else edge["b"],
		"surface": edge["surface"], "speed_limit": edge["speed_limit"],
		"width": edge["width"], "lane_width": float(edge["width"]) * 0.5,
		"reverse": reverse, "points": pts, "cum": cum, "length": acc,
	}

func _catmull_rom(ctrl: Array, step: float) -> PackedVector2Array:
	var n := ctrl.size()
	var out := PackedVector2Array()
	if n < 2:
		return out
	for i in range(n - 1):
		var p1: Vector2 = ctrl[i]
		var p2: Vector2 = ctrl[i + 1]
		var p0: Vector2 = (p1 * 2.0 - p2) if i == 0 else (ctrl[i - 1] as Vector2)
		var p3: Vector2 = (p2 * 2.0 - p1) if i + 2 >= n else (ctrl[i + 2] as Vector2)
		var seg_len := p1.distance_to(p2)
		var sub := maxi(2, int(ceil(seg_len / maxf(step, 0.5))))
		for j in sub:
			var t := float(j) / float(sub)
			var t2 := t * t
			var t3 := t2 * t
			var q := 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
			if out.is_empty() or out[out.size() - 1].distance_to(q) > 0.04:
				out.append(q)
	var last: Vector2 = ctrl[n - 1]
	if out.is_empty() or out[out.size() - 1].distance_to(last) > 0.04:
		out.append(last)
	else:
		out[out.size() - 1] = last
	return out

func _build_grid() -> void:
	_grid.clear()
	for ei in edges.size():
		var c2: PackedVector2Array = edges[ei]["center2d"]
		for i in c2.size() - 1:
			var a := c2[i]
			var b := c2[i + 1]
			var x0 := int(floor((minf(a.x, b.x) + GRID_EXTENT) / GRID_CELL))
			var x1 := int(floor((maxf(a.x, b.x) + GRID_EXTENT) / GRID_CELL))
			var z0 := int(floor((minf(a.y, b.y) + GRID_EXTENT) / GRID_CELL))
			var z1 := int(floor((maxf(a.y, b.y) + GRID_EXTENT) / GRID_CELL))
			for z in range(z0, z1 + 1):
				for x in range(x0, x1 + 1):
					var key := Vector2i(x, z)
					if not _grid.has(key):
						_grid[key] = []
					(_grid[key] as Array).append(Vector2i(ei, i))

func distance_to_center(x: float, z: float) -> float:
	var cx := int(floor((x + GRID_EXTENT) / GRID_CELL))
	var cz := int(floor((z + GRID_EXTENT) / GRID_CELL))
	var p := Vector2(x, z)
	var best := 1e9
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var arr = _grid.get(Vector2i(cx + dx, cz + dz))
			if arr == null:
				continue
			for pack in (arr as Array):
				var vi: Vector2i = pack
				var c2: PackedVector2Array = edges[vi.x]["center2d"]
				var a := c2[vi.y]
				var b := c2[vi.y + 1]
				var ab := b - a
				var l2 := ab.length_squared()
				var t := 0.0 if l2 < 1e-8 else clampf((p - a).dot(ab) / l2, 0.0, 1.0)
				var d := p.distance_to(a + ab * t)
				if d < best:
					best = d
	return best

func blocks_scenery(x: float, z: float, clearance: float = 0.0) -> bool:
	if not _built:
		return false
	if distance_to_center(x, z) < SCENERY_BASE_CLEARANCE + clearance:
		return true
	for c in underpasses:
		if RoadUnderpass.in_trench_envelope(c, x, z, clearance + 1.0):
			return true
	return false

func underpass_structure_at(x: float, z: float, margin: float = 0.0) -> bool:
	for c in underpasses:
		if RoadUnderpass.in_structure_zone(c, x, z, margin):
			return true
	return false

func underpass_count() -> int:
	return underpasses.size()

func _rebuild_grass_mask() -> void:
	_mask_size = MASK_SIZE
	_mask_bytes.resize(_mask_size * _mask_size)
	var inv := 1.0 / float(_mask_size)
	for iz in _mask_size:
		var z := -TerrainField.HALF + (float(iz) + 0.5) * TerrainField.WORLD_SIZE * inv
		var row := iz * _mask_size
		for ix in _mask_size:
			var x := -TerrainField.HALF + (float(ix) + 0.5) * TerrainField.WORLD_SIZE * inv
			var d := distance_to_center(x, z)
			var v := smoothstep(GRASS_BLOCK_RADIUS, GRASS_BLOCK_RADIUS + GRASS_FEATHER, d)
			_mask_bytes[row + ix] = int(round(clampf(v, 0.0, 1.0) * 255.0))

func grass_mask_at(x: float, z: float) -> float:
	if _mask_size <= 0:
		return 1.0
	var fx := clampf((x + TerrainField.HALF) / TerrainField.WORLD_SIZE * float(_mask_size) - 0.5, 0.0, float(_mask_size - 1))
	var fz := clampf((z + TerrainField.HALF) / TerrainField.WORLD_SIZE * float(_mask_size) - 0.5, 0.0, float(_mask_size - 1))
	var ix := mini(int(floor(fx)), _mask_size - 2)
	var iz := mini(int(floor(fz)), _mask_size - 2)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var i00 := iz * _mask_size + ix
	var v00 := float(_mask_bytes[i00])
	var v10 := float(_mask_bytes[i00 + 1])
	var v01 := float(_mask_bytes[i00 + _mask_size])
	var v11 := float(_mask_bytes[i00 + _mask_size + 1])
	return lerpf(lerpf(v00, v10, tx), lerpf(v01, v11, tx), tz) / 255.0

func sample_polyline(points: PackedVector3Array, cum: PackedFloat32Array, s: float) -> Dictionary:
	var total := cum[cum.size() - 1] if cum.size() > 0 else 0.0
	var u := clampf(s, 0.0, total)
	var lo := 0
	var hi := cum.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if cum[mid] <= u:
			lo = mid
		else:
			hi = mid
	var span := maxf(cum[hi] - cum[lo], 1e-6)
	var t := clampf((u - cum[lo]) / span, 0.0, 1.0)
	var pos := points[lo].lerp(points[hi], t)
	var tan := (points[hi] - points[lo])
	if tan.length_squared() < 1e-8:
		tan = Vector3.FORWARD
	tan = tan.normalized()
	# 端部切线使用相邻线段平滑，避免最后一帧方向跳变。
	if lo == 0 and points.size() > 2:
		tan = (points[hi] - points[0] + (points[hi] - points[lo])).normalized()
	elif hi == points.size() - 1 and points.size() > 2:
		tan = ((points[hi] - points[lo]) + (points[hi] - points[lo])).normalized()
	return {"pos": pos, "tangent": tan}

func sample_edge_center(ei: int, s: float) -> Dictionary:
	var e: Dictionary = edges[ei]
	return sample_polyline(e["center"] as PackedVector3Array, e["cum"] as PackedFloat32Array, s)

func sample_lane(lane_idx: int, s: float) -> Dictionary:
	var l: Dictionary = lanes[lane_idx]
	return sample_polyline(l["points"] as PackedVector3Array, l["cum"] as PackedFloat32Array, s)

func outgoing_lanes(node_id: String, exclude_lane: int = -1) -> Array:
	var out: Array = []
	for ei in (nodes[node_id]["edges"] as Array):
		var edge: Dictionary = edges[int(ei)]
		for li in (edge["lanes"] as Array):
			var lane: Dictionary = lanes[int(li)]
			if String(lane["from_node"]) == node_id and int(li) != exclude_lane:
				out.append(int(li))
	return out

func is_dead_end_node(node_id: String) -> bool:
	return (nodes[node_id]["edges"] as Array).size() == 1

func choose_next_lane(current_lane: int, rng: RandomNumberGenerator, dead_end_bias: float = 0.30) -> int:
	var node_id := String(lanes[current_lane]["to_node"])
	if is_dead_end_node(node_id):
		return -1
	var cands := outgoing_lanes(node_id, current_lane)
	if cands.is_empty():
		return -1
	var terminal: Array = []
	for li in cands:
		if is_dead_end_node(String(lanes[li]["to_node"])):
			terminal.append(li)
	if not terminal.is_empty() and rng.randf() < clampf(dead_end_bias, 0.0, 1.0):
		return int(terminal[rng.randi() % terminal.size()])
	return int(cands[rng.randi() % cands.size()])

func random_walk(start_lane: int, rng: RandomNumberGenerator, max_steps: int = 24, dead_end_bias: float = 0.30) -> Array:
	var route: Array = [start_lane]
	var cur := start_lane
	for _i in max_steps:
		var nxt := choose_next_lane(cur, rng, dead_end_bias)
		if nxt < 0:
			break
		route.append(nxt)
		cur = nxt
	return route

func dead_end_count() -> int:
	var c := 0
	for id in nodes.keys():
		if is_dead_end_node(String(id)):
			c += 1
	return c

func get_stats() -> Dictionary:
	var asphalt_m := 0.0
	var gravel_m := 0.0
	for e in edges:
		if String(e["surface"]) == "gravel":
			gravel_m += float(e["length"])
		else:
			asphalt_m += float(e["length"])
	return {
		"nodes": nodes.size(), "edges": edges.size(), "lanes": lanes.size(),
		"dead_ends": dead_end_count(), "underpasses": underpasses.size(),
		"asphalt_m": asphalt_m, "gravel_m": gravel_m,
		"total_m": asphalt_m + gravel_m,
	}

func connectivity_report() -> Dictionary:
	if nodes.is_empty():
		return {"connected": false, "visited": 0, "total": 0}
	var start := String(nodes.keys()[0])
	var seen := {start: true}
	var stack: Array = [start]
	while not stack.is_empty():
		var cur := String(stack.pop_back())
		for ei in (nodes[cur]["edges"] as Array):
			var e: Dictionary = edges[int(ei)]
			for nid in [String(e["a"]), String(e["b"])]:
				if not seen.has(nid):
					seen[nid] = true
					stack.append(nid)
	var lanes_ok := true
	var lane_seen := {}
	if not lanes.is_empty():
		var stk: Array = [0]
		lane_seen[0] = true
		while not stk.is_empty():
			var cur := int(stk.pop_back())
			for nxt in outgoing_lanes(String(lanes[cur]["to_node"]), cur):
				if not lane_seen.has(nxt):
					lane_seen[nxt] = true
					stk.append(nxt)
		lanes_ok = lane_seen.size() == lanes.size()
	return {"connected": seen.size() == nodes.size(), "visited": seen.size(), "total": nodes.size(), "directed_lanes_reachable": lane_seen.size(), "lanes_total": lanes.size(), "lanes_connected": lanes_ok}


