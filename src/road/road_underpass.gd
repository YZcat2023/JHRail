class_name RoadUnderpass
extends RefCounted
## 铁路—公路立交（框架桥下穿）的几何参数、交叉点检测与路堑剖面。
## 约定：公路在交叉点附近下凹成路堑，从铁路框架桥的双孔中穿过；铁路保持原标高，
## 桥体顶面与轨下地面齐平，桥体之外的地表按放坡路堑切入地形。

const DECK_TOP_Y := 0.02
const SLAB_THICKNESS := 0.55
const CLEARANCE := 4.5                    # 桥下设计净空（m）
const UNDERSIDE_Y := DECK_TOP_Y - SLAB_THICKNESS
const ROAD_LIFT := 0.10                   # 与 RoadNetwork.ROAD_LIFT 一致
# 路堑在地表的切削深度：使最低处路面 = UNDERSIDE_Y - CLEARANCE
const CARVE_DEPTH := SLAB_THICKNESS + CLEARANCE - DECK_TOP_Y + ROAD_LIFT
const ROAD_SURFACE_BOTTOM_Y := UNDERSIDE_Y - CLEARANCE
const CLEAR_HALF := 4.70                  # 桥孔内净半宽（覆盖 7.2 m 路面 + 路肩）
const PIER_HALF := 0.30                   # 中墩半厚
const OUTER_HALF := 10.50                 # 桥体半宽（覆盖轨下走廊的实心桥台 / 桥面）
const FLAT_INNER := 5.70                  # 敞开路堑的平底半宽（路面 + 路肩 + 余量）
const FLAT_OUTER := OUTER_HALF + 0.20     # 桥体范围内地形平底半宽（防止 4 m 地形格穿入桥孔）
const BRIDGE_ZONE_EXTRA := 6.0            # 桥体区沿路向额外保留范围（覆盖 4 m 地形格对角线）
const CUT_SLOPE := 0.62                   # 路堑边坡坡率（升/水平，约 1:1.6）
const FLAT_S_EXTRA := 1.4                 # 桥体两端平底延伸
const TRACK_SUPPORT_HALF := 3.4           # 轨道结构（道砟 + 余量）半宽
const BOX_HALF_MIN := 4.2
const BOX_HALF_MAX := 8.0
const RAMP_MAX := 74.0
const RAMP_MIN := 36.0
const RAMP_END_MARGIN := 4.5              # 坡道终点与路口节点之间保留的平段
const POST_CLEAR_MARGIN := 0.7
const TRACK_SAMPLE_STEP := 1.5

# ---------------------------------------------------------------- 交叉检测
static func detect_crossings(edges: Array, track: TrackPath) -> Array:
	## 用空间哈希加速的线段求交：返回每个公路边与铁路中心线的所有平面交叉点。
	var out: Array = []
	if track == null or track.length <= 0.5 or edges.is_empty():
		return out
	var n := maxi(8, int(ceil(track.length / TRACK_SAMPLE_STEP)))
	var tp := PackedVector2Array()
	tp.resize(n)
	for i in n:
		var p3 := track.curve.sample_baked(track.length * float(i) / float(n), true)
		tp[i] = Vector2(p3.x, p3.z)
	var cell := 16.0
	var grid := {}
	for i in n:
		var a := tp[i]
		var b := tp[(i + 1) % n]
		var x0 := int(floor(minf(a.x, b.x) / cell))
		var x1 := int(floor(maxf(a.x, b.x) / cell))
		var z0 := int(floor(minf(a.y, b.y) / cell))
		var z1 := int(floor(maxf(a.y, b.y) / cell))
		for z in range(z0, z1 + 1):
			for x in range(x0, x1 + 1):
				var key := Vector2i(x, z)
				if not grid.has(key):
					grid[key] = []
				(grid[key] as Array).append(i)
	for ei in edges.size():
		var edge: Dictionary = edges[ei]
		var c2: PackedVector2Array = edge["center2d"] as PackedVector2Array
		var cum2: PackedFloat32Array = edge["cum2d"] as PackedFloat32Array
		if c2.size() < 2:
			continue
		for si in c2.size() - 1:
			var a := c2[si]
			var b := c2[si + 1]
			var seg_rm := b - a
			if seg_rm.length_squared() < 1e-8:
				continue
			var cx0 := int(floor(minf(a.x, b.x) / cell))
			var cx1 := int(floor(maxf(a.x, b.x) / cell))
			var cz0 := int(floor(minf(a.y, b.y) / cell))
			var cz1 := int(floor(maxf(a.y, b.y) / cell))
			var seen := {}
			for z in range(cz0, cz1 + 1):
				for x in range(cx0, cx1 + 1):
					var arr = grid.get(Vector2i(x, z))
					if arr == null:
						continue
					for ti in (arr as Array):
						var idx := int(ti)
						if seen.has(idx):
							continue
						seen[idx] = true
						var c := tp[idx]
						var d := tp[(idx + 1) % n]
						var seg_t := d - c
						var den := seg_rm.x * seg_t.y - seg_rm.y * seg_t.x
						if absf(den) < 1e-9:
							continue
						var t := ((c.x - a.x) * seg_t.y - (c.y - a.y) * seg_t.x) / den
						if t < -0.0001 or t > 1.0001:
							continue
						var u := ((c.x - a.x) * seg_rm.y - (c.y - a.y) * seg_rm.x) / den
						if u < 0.0 or u > 1.0:
							continue
						t = clampf(t, 0.0, 1.0)
						var hit := a.lerp(b, t)
						var s2d := cum2[si] + (cum2[si + 1] - cum2[si]) * t
						var dup := false
						for prev in out:
							if int(prev["edge"]) == ei and (prev["point"] as Vector2).distance_to(hit) < 1.5:
								dup = true
								break
						if dup:
							continue
						var road_dir := seg_rm.normalized()
						var track_dir := seg_t.normalized()
						var track_s := track.length * (float(idx) + u) / float(n)
						out.append({
							"edge": ei, "s2d": s2d, "point": hit,
							"dir": road_dir, "right": Vector2(-road_dir.y, road_dir.x),
							"track_s": track_s, "track_dir": track_dir,
							"sin_angle": absf(road_dir.x * track_dir.y - road_dir.y * track_dir.x),
						})
	return out

static func build_underpasses(network_edges: Array, track: TrackPath) -> Array:
	## 由平面交叉点生成完整下穿记录（桥体长度、坡道长度、参数），并同步回写到边。
	var crossings := detect_crossings(network_edges, track)
	var result: Array = []
	for cr in crossings:
		var ei := int(cr["edge"])
		var edge: Dictionary = network_edges[ei]
		var edge_len := float(edge.get("length2d", 0.0))
		var s2d := float(cr["s2d"])
		var end_dist := minf(s2d, edge_len - s2d)
		# 交叉点离路口太近时不做下穿（避免把路口整体拉低）。
		if end_dist < 18.0:
			continue
		var half_len := clampf(TRACK_SUPPORT_HALF / maxf(float(cr["sin_angle"]), 0.55), BOX_HALF_MIN, BOX_HALF_MAX)
		var flat_s := half_len + FLAT_S_EXTRA
		var ramp_len := clampf(end_dist - flat_s - RAMP_END_MARGIN, RAMP_MIN, RAMP_MAX)
		var rec := {
			"id": "underpass_%02d" % result.size(),
			"edge": ei,
			"s2d": s2d,
			"point": cr["point"],
			"dir": cr["dir"],
			"right": cr["right"],
			"track_s": cr["track_s"],
			"track_dir": cr["track_dir"],
			"sin_angle": cr["sin_angle"],
			"angle_deg": rad_to_deg(asin(clampf(float(cr["sin_angle"]), 0.0, 1.0))),
			"half_len": half_len,
			"flat_s": flat_s,
			"ramp_len": ramp_len,
			"depth": CARVE_DEPTH,
			"flat_inner": FLAT_INNER,
			"flat_outer": FLAT_OUTER,
			"outer_half": OUTER_HALF,
			"clear_half": CLEAR_HALF,
			"pier_half": PIER_HALF,
			"cut_slope": CUT_SLOPE,
			"road_bottom_y": ROAD_SURFACE_BOTTOM_Y,
		}
		result.append(rec)
	# 回写到边的交叉列表，供网格与统计使用。
	for ei in network_edges.size():
		(network_edges[ei] as Dictionary)["underpasses"] = []
	for rec in result:
		var e: Dictionary = network_edges[int(rec["edge"])]
		(e["underpasses"] as Array).append(rec)
	return result

# ---------------------------------------------------------------- 剖面与查询
static func ramp_weight(t: float) -> float:
	## 坡道竖向权重：两端二次缓坡 + 中段等坡，最大纵坡约为平均纵坡的 1.25 倍。
	if t <= 0.0:
		return 1.0
	if t >= 1.0:
		return 0.0
	var e := 0.2
	var k := 1.0 / (1.0 - e)
	if t < e:
		return 1.0 - 0.5 * k * t * t / e
	if t <= 1.0 - e:
		return 1.0 - 0.5 * k * e - k * (t - e)
	var q := 1.0 - t
	return 0.5 * k * q * q / e

static func profile_at(c: Dictionary, abs_s: float) -> float:
	var flat_s := float(c["flat_s"])
	if abs_s <= flat_s:
		return 1.0
	var ramp_len := maxf(float(c["ramp_len"]), 0.01)
	if abs_s >= flat_s + ramp_len:
		return 0.0
	return ramp_weight((abs_s - flat_s) / ramp_len)

static func local_coords(c: Dictionary, x: float, z: float) -> Vector2:
	## 返回 (沿路方向 s, 横向 u)。
	var p: Vector2 = c["point"]
	var d: Vector2 = c["dir"]
	var r: Vector2 = c["right"]
	var dx := x - p.x
	var dz := z - p.y
	return Vector2(dx * d.x + dz * d.y, dx * r.x + dz * r.y)

static func road_surface_offset_at(c: Dictionary, x: float, z: float) -> float:
	## 相对原地面的路面下沉量（正数），供测试与调试。
	var lc := local_coords(c, x, z)
	return float(c["depth"]) * profile_at(c, absf(lc.x))

static func in_structure_zone(c: Dictionary, x: float, z: float, margin: float = 0.0) -> bool:
	## 桥体平面范围（用于抑制桥体内立示廓桩等）。
	var lc := local_coords(c, x, z)
	return absf(lc.x) <= float(c["half_len"]) + 0.9 + margin and absf(lc.y) <= float(c["outer_half"]) + 0.3 + margin

static func in_trench_envelope(c: Dictionary, x: float, z: float, margin: float = 0.0) -> bool:
	## 路堑放坡+坡顶影响范围（用于遮挡树木/房屋与草丛避让）。
	var lc := local_coords(c, x, z)
	var s_lim := float(c["flat_s"]) + float(c["ramp_len"]) + 2.0 + margin
	if absf(lc.x) > s_lim:
		return false
	var u_lim := float(c["outer_half"]) + 0.5 + margin
	var cut_lim := float(c["flat_inner"]) + float(c["depth"]) / maxf(float(c["cut_slope"]), 0.05) + margin
	return absf(lc.y) <= maxf(u_lim, cut_lim)
