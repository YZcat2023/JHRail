class_name TerrainField
extends RefCounted
## 世界坐标高度场。地面范围由 footprint 笔画决定。
## - 自然高度：多尺度确定性噪声叠加（波长约 190 m 的缓丘 → 80 m → 34 m → 15 m → 7 m），坡度整体平缓；
## - 轨道走廊：道砟基底下一定宽度整平到轨面标高，向外平滑过渡回自然起伏；
## - 建筑地基（pads）：物体（建筑）坐着的位置整平到落点高度，向外平滑过渡，景物生成后由主程序登记；
## - 查询接口：height_at / slope_at / ground_normal / natural_height_at / distance_to_track；
## - 烘焙：ensure_baked() 生成网格高度/法线缓存，供 Terrain、积雪探针与雪面着色器共用。

const Footprint = preload("res://src/core/ground_footprint.gd")
const WORLD_SIZE := 1000.0
const HALF := 500.0
const TRACK_OFFSET_Y := -0.77       # 平面高度(0) - 轨顶标高(0.77)：道砟底面正好贴地
const COLS := 101
const ROWS := 101
const CELL_SIZE := Footprint.STEP
const FLAT_RADIUS := 9.0            # 轨心整平半径（覆盖道砟基底 + 10 m 网格插值误差）
const BLEND_WIDTH := 22.0           # 路堤（填方）整平 → 自然起伏的平滑过渡宽度
const CUT_RUN_PER_RISE := 3.0       # 路堑（挖方）工程切坡坡率 1:3：自整平带外缘按 1 m 高 / 3 m 水平切出坡面
const CORR_N := 501                 # 2 m 轨道距离/整平权重栅格
const CORR_STEP := 2.0
const STAMP_RADIUS := FLAT_RADIUS + BLEND_WIDTH + 1.0

# 多尺度自然起伏：[频率(周期/m), 振幅(m)]；单层 simplex 噪声，确定性可复现。
const RELIEF_LAYERS := [
	[0.0052, 1.55],
	[0.0125, 0.62],
	[0.0290, 0.38],
	[0.0650, 0.140],
	[0.1400, 0.045],
]

const TRACK_HEIGHT := TrackPath.BASE_Y + TRACK_OFFSET_Y
## 隧道：自然山体高出轨顶达到触发高差并持续一定长度时，自动在山体中生成隧道。
const TUNNEL_TRIGGER_DEFAULT := 7.5   # 轨顶以上自然地面高度（米）
const TUNNEL_MIN_LENGTH := 20.0       # 短于此长度的孤立高点不建隧道
const TUNNEL_MERGE_GAP := 16.0        # 两段高地之间的小凹口合并为同一座隧道
const TUNNEL_PORTAL_SLOPE := 16.0     # 洞口两侧山体由整平过渡回自然坡面的纵向长度
const TUNNEL_FOOT_HALF := 4.5         # 隧道净空投影半宽（含衬砌余量）
const TUNNEL_WALL_HALF := 7.6         # 洞门墙半宽（与 TunnelGenerator.WALL_HALF 对应）
const TUNNEL_PORTAL_COVER_Y := 8.45   # 洞口处山体覆盖高度（世界 y，略高于洞门压顶）
const TUNNEL_HILL_RAMP := 22.0        # 洞内山体从洞口覆盖高度抬升回自然高度所需纵向距离
const TUNNEL_COVER_LATERAL := 60.0    # 判定是否位于隧道上方的横向范围

## 可编辑地表类型：只影响外观色调/贴图与说明，不写进水系数据，不被雪厚反向改写。
const SURFACE_TYPES := [
	{"id": "meadow", "name": "草地", "texture": "meadow", "color": [0.86, 0.93, 0.78], "hint": "温带草甸与疏林地表"},
	{"id": "saline", "name": "盐碱地", "texture": "saline", "color": [0.83, 0.86, 0.83], "hint": "灰白盐霜结皮，低洼处泛白"},
	{"id": "alpine", "name": "高山", "texture": "rock", "color": [0.70, 0.72, 0.75], "hint": "露岩、碎石坡与岩屑"},
	{"id": "bare", "name": "露土", "texture": "bare", "color": [0.82, 0.70, 0.55], "hint": "干燥黄土与翻露耕地"},
	{"id": "wetland", "name": "湿地", "texture": "wetland", "color": [0.60, 0.70, 0.58], "hint": "潮润草泽，深色湿土"},
	{"id": "desert", "name": "荒漠", "texture": "desert", "color": [0.95, 0.83, 0.60], "hint": "沙砾戈壁与起伏沙丘"},
	{"id": "tundra", "name": "苔原", "texture": "tundra", "color": [0.76, 0.80, 0.74], "hint": "冷凉苔藓与地衣斑块"},
	{"id": "snowfield", "name": "雪原", "texture": "snow", "color": [0.94, 0.97, 1.00], "hint": "常年积雪与冰壳"},
]

static func surface_spec(id: String) -> Dictionary:
	for sp in SURFACE_TYPES:
		if String(sp["id"]) == id:
			return sp
	return SURFACE_TYPES[0]

static func surface_name(id: String) -> String:
	return String(surface_spec(id)["name"])

var baked_weather := {}
var footprint := Footprint.new()
# 旧的草地/积雪贴图沿用中央采样缓存。轨道整平数据按实际线路范围索引。
var _corr_origin := Vector2(-HALF,-HALF)
var _corr_size := Vector2i(CORR_N,CORR_N)
var track: TrackPath
var seed_value := 0
var cols := COLS
var rows := ROWS
var surface_type := "meadow"
var relief_strength := 1.0
var relief_scale := 1.0
var leveling_width := BLEND_WIDTH
var tunnel_trigger_m := TUNNEL_TRIGGER_DEFAULT
## 自动检测出的隧道区间：{s0, s1, length}；s1 允许超过 track.length 表示跨环缝。
var tunnel_spans: Array = []
var version := 0
var _color_noise: FastNoiseLite
var _detail_noise: FastNoiseLite
var _layers: Array = []
var _track_pts: PackedVector3Array = PackedVector3Array()
var _track_dist: PackedFloat32Array = PackedFloat32Array()
var _track_s: PackedFloat32Array = PackedFloat32Array()
var _corr_w: PackedFloat32Array = PackedFloat32Array()
var _tunnel_cover: PackedFloat32Array = PackedFloat32Array()
var _pads: Array = []:
	set(value):
		# 已烘焙线路直接写入 _pads，不经过 set_pads。
		_pads = value
		_pad_grid.clear()
		for pad in _pads:
			_index_pad(pad)
# 每个地基登记到覆盖的格，保留原登记顺序及重叠区域的混合顺序。
const PAD_GRID := 32.0
var _pad_grid: Dictionary = {}
var _road_carves: Array = []
var _road_beds: Dictionary = {}
const BED_CELL := 8.0
const BED_BLEND := 4.0
var _baked_version := -1
var _grid_h := PackedFloat32Array()
var _grid_n := PackedVector3Array()
var _grid_roof: PackedByteArray = PackedByteArray()

func build(p_track: TrackPath, p_seed: int) -> void:
	track = p_track
	footprint.reset(Footprint.for_track(track))
	seed_value = p_seed
	_color_noise = FastNoiseLite.new()
	_color_noise.seed = p_seed
	_color_noise.frequency = 0.012
	_color_noise.fractal_octaves = 3
	_detail_noise = FastNoiseLite.new()
	_detail_noise.seed = p_seed + 7
	_detail_noise.frequency = 0.05
	_detail_noise.fractal_octaves = 3
	_build_layers()
	_detect_tunnel_spans()
	_build_track_grid()
	_pads.clear()
	_pad_grid.clear()
	_road_carves.clear()
	_road_beds.clear()
	version += 1
	_baked_version = -1

func _build_layers() -> void:
	_layers.clear()
	for i in RELIEF_LAYERS.size():
		var spec: Array = RELIEF_LAYERS[i]
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.fractal_type = FastNoiseLite.FRACTAL_NONE
		n.seed = seed_value + 101 + i * 173
		n.frequency = maxf(float(spec[0]) * relief_scale, 0.0005)
		_layers.append([n, float(spec[1]) * relief_strength])

func _detect_tunnel_spans() -> void:
	tunnel_spans.clear()
	if track != null and track.seed_value == 20001021:
		var mid := track.length*0.5 + 498.5
		tunnel_spans.append({"s0":mid-80, "s1":mid+80, "length":160.0})
		return
	if track == null or not track.curve.closed or track.length <= 1.0 or _layers.is_empty():
		return
	var step := 2.0
	var n := maxi(8, int(ceil(track.length / step)))
	var cover := PackedFloat32Array()
	cover.resize(n)
	for i in n:
		var s := track.length * float(i) / float(n)
		# 取净空投影内整条横断面的最低自然高度：只要洞身任意一处山体不够厚，就不在这里修隧道。
		var min_nat := 1e9
		for lat in [-4.0, -2.5, -1.0, 0.0, 1.0, 2.5, 4.0]:
			var q := track.point_at(s, lat, 0.0)
			min_nat = minf(min_nat, natural_height_at(q.x, q.z))
		cover[i] = min_nat - TrackPath.BASE_Y
	# 线性扫描出连续高地区段，再合并小凹口（凹口内山体仍须保持足够覆盖厚度）。
	var runs: Array = []
	var i := 0
	while i < n:
		if cover[i] < tunnel_trigger_m:
			i += 1
			continue
		var j := i
		while j < n and cover[j] >= tunnel_trigger_m:
			j += 1
		runs.append([i, j])
		i = j
	if runs.is_empty():
		return
	var merged: Array = []
	for run in runs:
		if merged.is_empty():
			merged.append(run)
			continue
		var prev: Array = merged[merged.size() - 1]
		var prev_end := int(prev[1])
		var run_start := int(run[0])
		var gap_ok := float(run_start - prev_end) * (track.length / float(n)) <= TUNNEL_MERGE_GAP
		if gap_ok:
			for k in range(prev_end, run_start):
				if cover[k] < tunnel_trigger_m - 0.5:
					gap_ok = false
					break
		if gap_ok:
			prev[1] = run[1]
		else:
			merged.append(run)
	for k in merged.size():
		var rr: Array = merged[k]
		merged[k] = [track.length * float(rr[0]) / float(n), track.length * float(rr[1]) / float(n)]
	# 跨环缝合并首尾两段。
	if merged.size() >= 2 and float(merged[0][0]) <= 0.01 and float(merged[merged.size() - 1][1]) >= track.length - 0.01:
		var first: Array = merged.pop_front()
		var last: Array = merged[merged.size() - 1]
		last[1] = track.length + float(first[1])
	var out: Array = []
	for r in merged:
		var s0 := float(r[0])
		var s1 := float(r[1])
		var slen := s1 - s0
		if slen < TUNNEL_MIN_LENGTH:
			continue
		out.append({"s0": s0, "s1": s1, "length": slen})
	out.sort_custom(func(a, b): return float(a["s0"]) < float(b["s0"]))
	tunnel_spans = out

func _build_track_grid() -> void:
	# 距离栅格要同时覆盖填方平滑带与最高起伏下的路堑切坡坡长，避免坡脚/坡顶距离被截断。
	var stamp_radius := FLAT_RADIUS + maxf(leveling_width, CUT_RUN_PER_RISE * 14.0) + 1.0
	var n := maxi(8, int(ceil(track.length / 3.0)))
	_track_pts.resize(n)
	var sample_s := PackedFloat32Array()
	sample_s.resize(n)
	for i in n:
		sample_s[i] = track.length * float(i) / float(n)
		_track_pts[i] = track.sample_transform(sample_s[i]).origin
	var bounds := Rect2(Vector2(_track_pts[0].x,_track_pts[0].z),Vector2.ZERO)
	for p in _track_pts: bounds = bounds.expand(Vector2(p.x,p.z))
	bounds = bounds.grow(stamp_radius+CORR_STEP*2)
	_corr_origin = (bounds.position/CORR_STEP).floor()*CORR_STEP
	_corr_size = Vector2i(((bounds.end-_corr_origin)/CORR_STEP).ceil())+Vector2i.ONE
	_track_dist.resize(_corr_size.x * _corr_size.y)
	_track_dist.fill(stamp_radius)
	_track_s.resize(_corr_size.x * _corr_size.y)
	_track_s.fill(-1.0)
	for k in n:
		var p := _track_pts[k]
		var ix0 := clampi(int(floor((p.x - stamp_radius - _corr_origin.x) / CORR_STEP)), 0, _corr_size.x - 1)
		var ix1 := clampi(int(ceil((p.x + stamp_radius - _corr_origin.x) / CORR_STEP)), 0, _corr_size.x - 1)
		var iz0 := clampi(int(floor((p.z - stamp_radius - _corr_origin.y) / CORR_STEP)), 0, _corr_size.y - 1)
		var iz1 := clampi(int(ceil((p.z + stamp_radius - _corr_origin.y) / CORR_STEP)), 0, _corr_size.y - 1)
		for iz in range(iz0, iz1 + 1):
			var gz := _corr_origin.y + float(iz) * CORR_STEP
			var dz := gz - p.z
			var row := iz * _corr_size.x
			for ix in range(ix0, ix1 + 1):
				var gx := _corr_origin.x + float(ix) * CORR_STEP
				var dx := gx - p.x
				var d2 := dx * dx + dz * dz
				if d2 >= stamp_radius * stamp_radius:
					continue
				var idx := row + ix
				var old_d := _track_dist[idx]
				if d2 < old_d * old_d:
					_track_dist[idx] = sqrt(d2)
					_track_s[idx] = sample_s[k]
	_corr_w.resize(_corr_size.x * _corr_size.y)
	_tunnel_cover.resize(_corr_size.x * _corr_size.y)
	_tunnel_cover.fill(0.0)
	for iz in _corr_size.y:
		var row := iz * _corr_size.x
		for ix in _corr_size.x:
			var idx := row + ix
			var base_w := 1.0 - smoothstep(FLAT_RADIUS, FLAT_RADIUS + leveling_width, _track_dist[idx])
			_corr_w[idx] = base_w
			if not tunnel_spans.is_empty() and base_w > 0.0:
				var s := _track_s[idx]
				if s >= 0.0 and _tunnel_in_span(s, 0.0):
					var gx := _corr_origin.x + float(ix) * CORR_STEP
					var gz := _corr_origin.y + float(iz) * CORR_STEP
					if _track_dist[idx] <= TUNNEL_COVER_LATERAL:
						_tunnel_cover[idx] = 1.0

func _nearest_track_s(x: float, z: float) -> float:
	if _track_s.is_empty():
		return -1.0
	var fx := clampf((x - _corr_origin.x) / CORR_STEP, 0.0, float(_corr_size.x - 1))
	var fz := clampf((z - _corr_origin.y) / CORR_STEP, 0.0, float(_corr_size.y - 1))
	var ix := clampi(int(round(fx)), 0, _corr_size.x - 1)
	var iz := clampi(int(round(fz)), 0, _corr_size.y - 1)
	return _track_s[iz * _corr_size.x + ix]

func _tunnel_in_span(s: float, margin: float) -> bool:
	if tunnel_spans.is_empty() or track == null or s < 0.0:
		return false
	for sp in tunnel_spans:
		var sl := float(sp["length"])
		var ds := fposmod(s - float(sp["s0"]), track.length)
		if margin < 0.0:
			if ds <= sl:
				return true
		elif ds <= sl + margin or ds >= track.length - margin:
			return true
	return false

## 0=正常路堑/整平；1=完全恢复自然山体（隧道上方/内部）。
func _tunnel_factor_point(x: float, z: float, d: float = -1.0, hn: float = NAN) -> float:
	if tunnel_spans.is_empty() or track == null:
		return 0.0
	var dist := distance_to_track(x, z) if d < 0.0 else d
	var s_in := _nearest_track_s(x, z)
	if s_in < 0.0:
		return 0.0
	var nat := natural_height_at(x, z) if is_nan(hn) else hn
	var inside_any := false
	var inside_edge := 0.0
	var outside_any := false
	var signed_out := -1e9
	for sp in tunnel_spans:
		var sl := float(sp["length"])
		var ds := fposmod(s_in - float(sp["s0"]), track.length)
		if ds <= sl:
			var e := minf(ds, sl - ds)
			if not inside_any or e > inside_edge:
				inside_edge = e
			inside_any = true
		else:
			var gap := minf(ds - sl, track.length - ds)
			if not outside_any or gap < -signed_out:
				outside_any = true
				signed_out = -gap
	# 洞口覆盖高度与自然山体高度的比例：保证洞口上方山体不高于洞门压顶太多，再向洞内抬回自然高度。
	var cap_ratio := 1.0
	if nat > 0.5:
		cap_ratio = clampf(minf(nat, TUNNEL_PORTAL_COVER_Y) / nat, 0.0, 1.0)
	var lat := smoothstep(TUNNEL_WALL_HALF, TUNNEL_WALL_HALF + 6.0, dist)
	if inside_any:
		var ramp := smoothstep(0.0, TUNNEL_HILL_RAMP, inside_edge)
		var t_inside := lerpf(cap_ratio, 1.0, ramp)
		if dist <= TUNNEL_WALL_HALF:
			return t_inside
		return t_inside * lerpf(1.0, lat, 1.0 - ramp)
	if dist <= TUNNEL_WALL_HALF or dist > TUNNEL_COVER_LATERAL:
		return 0.0
	# 洞门墙外侧：山体自洞门外 16 m 起沿轨道方向平滑抬升，并横向从墙边展开，自然包住洞门两翼。
	var sm := smoothstep(-TUNNEL_PORTAL_SLOPE, 0.0, signed_out)
	return cap_ratio * sm * lat

## 是否位于某座隧道区间（可带纵向余量）。
func is_in_tunnel_sector(x: float, z: float, margin_s: float = 0.0, max_lat: float = TUNNEL_COVER_LATERAL) -> bool:
	if tunnel_spans.is_empty() or track == null:
		return false
	var d := distance_to_track(x, z)
	if d > max_lat:
		return false
	var s := _nearest_track_s(x, z)
	if s < 0.0:
		return false
	for sp in tunnel_spans:
		var sl := float(sp["length"])
		var ds := fposmod(s - float(sp["s0"]), track.length)
		if ds <= sl:
			return true
		var fwd := ds - sl
		var back := track.length - ds
		if minf(fwd, back) <= margin_s:
			return true
	return false

func tunnel_span_index_at(s: float) -> int:
	if track == null:
		return -1
	var ss := fposmod(s, track.length)
	for i in tunnel_spans.size():
		var sp: Dictionary = tunnel_spans[i]
		var sl := float(sp["length"])
		var ds := fposmod(ss - float(sp["s0"]), track.length)
		if ds <= sl:
			return i
	return -1

func _bilinear(arr: PackedFloat32Array, x: float, z: float) -> float:
	var fx := clampf((x - _corr_origin.x) / CORR_STEP, 0.0, float(_corr_size.x - 1))
	var fz := clampf((z - _corr_origin.y) / CORR_STEP, 0.0, float(_corr_size.y - 1))
	var ix := mini(int(floor(fx)), _corr_size.x - 2)
	var iz := mini(int(floor(fz)), _corr_size.y - 2)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var i00 := iz * _corr_size.x + ix
	var v00 := arr[i00]
	var v10 := arr[i00 + 1]
	var v01 := arr[i00 + _corr_size.x]
	var v11 := arr[i00 + _corr_size.x + 1]
	return lerpf(lerpf(v00, v10, tx), lerpf(v01, v11, tx), tz)

## 纯自然起伏（不含轨道走廊与建筑地基约束）。
func natural_height_at(x: float, z: float) -> float:
	if footprint.flat_start.has_area() and footprint.flat_start.grow(0.01).has_point(Vector2(x,z)): return 0.0
	if track != null and track.seed_value in [TrackPath.DEFAULT, TrackPath.DEFAULT]:
		# 道床外的低路堤、浅沟和东段山侧切坡；站区留平地。
		var lateral := absf(z)
		var station := minf(absf(x),absf(absf(x)-1320))
		var rise := smoothstep(8,20,lateral)*smoothstep(160,600,x)*(1.0-smoothstep(950,1230,x))
		var bank := (1.8+0.65*_color_noise.get_noise_2d(x,z))*rise if z<0 else 0.0
		var ditch := 0.9*(1.0-smoothstep(1.0,6.0,absf(lateral-14)))
		return relief_strength*(bank-ditch+smoothstep(20,40,lateral)*(2.8+1.6*_color_noise.get_noise_2d(x,z)))*smoothstep(72,118,station)
	if seed_value == 20001021 + 17:
		# 南岸平畴，北侧山脊只在回程弧顶跨越铁路。
		var ridge := Vector2(x / 128.0, (z - 111.0) / 108.0).length()
		return 31.0 * (1.0 - smoothstep(0.0, 1.0, ridge))
	var h := 0.0
	for layer in _layers:
		h += (layer[0] as FastNoiseLite).get_noise_2d(x, z) * float(layer[1])
	return h

## 轨道走廊约束：
## - 整平半径内保持轨面基底标高；
## - 自然地面高于轨面时（山体挖方）按 1:CUT_RUN_PER_RISE 形成工程切坡，直到与自然坡面相交；
## - 自然地面低于轨面时（填方）沿用原平滑过渡带。
func _corridor_height(hn: float, x: float, z: float) -> float:
	if track != null and track.seed_value == 20001021:
		if absf(z + 117) < 106:
			return -8.0 * (1.0 - smoothstep(36, 50, absf(x))) * (1.0 - smoothstep(75, 105, absf(z+117)))
		if absf(z-111) < 110 and absf(x) < 135:
			var lateral := minf(absf(z-120), absf(z-102))
			var portal := 1.0 - smoothstep(79, 82, absf(x))
			return hn * maxf(portal, smoothstep(7.6, 26, lateral))

	var d := _main_distance(x, z)
	var base_h := hn
	if d <= FLAT_RADIUS:
		base_h = TRACK_HEIGHT
	elif hn > TRACK_HEIGHT:
		var face := TRACK_HEIGHT + (d - FLAT_RADIUS) / CUT_RUN_PER_RISE
		base_h = minf(hn, face)
	else:
		var w := _bilinear(_corr_w, x, z)
		if w > 0.0:
			base_h = lerpf(hn, TRACK_HEIGHT, w)
	if not tunnel_spans.is_empty():
		var tf := _tunnel_factor_point(x, z, d, hn)
		if tf > 0.0:
			return lerpf(base_h, hn, tf)
	return base_h

## 轨道走廊 + 建筑地基约束后的最终地表高度。
var branch_cells := {}
const BRANCH_GRID := 8.0

func branch_distance(x: float,z: float) -> float:
	var segments = branch_cells.get(Vector2i(floori(x/BRANCH_GRID),floori(z/BRANCH_GRID)))
	if segments==null: return INF
	var p := Vector2(x,z)
	var best := INF
	for seg in segments:
		best = minf(best,p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,seg[0],seg[1])))
	return sqrt(best)

var _branch_portals := {}
var _branch_changed := false

func branch_grade(x: float,z: float) -> Vector3:
	var p := Vector2(x,z)
	var best := Vector3(INF,0,0)
	var bucket = branch_cells.get(Vector2i(floori(x/BRANCH_GRID),floori(z/BRANCH_GRID)))
	if bucket==null: return best
	for seg in bucket:
		var foot := Geometry2D.get_closest_point_to_segment(p,seg[0],seg[1])
		var dist := p.distance_to(foot)
		if dist>=best.x: continue
		var t: float = foot.distance_to(seg[0])/seg[0].distance_to(seg[1])
		best = Vector3(dist,lerpf(seg[2],seg[3],t),seg[4])
	return best

func set_branch_lines(paths: Array,profiles: Array=[]) -> Rect2i:
	var dirty := Rect2()
	var previous := branch_cells
	var old_portals := _branch_portals
	_branch_portals = {}
	branch_cells = {}
	for j in paths.size():
		var path: PackedVector3Array = paths[j]
		var modes: Array = profiles[j] if j<profiles.size() else []
		for i in range(1,path.size()):
			var a := Vector2(path[i-1].x,path[i-1].z)
			var b := Vector2(path[i].x,path[i].z)
			if a.is_equal_approx(b): continue
			var mode := int(modes[i]) if i<modes.size() else 0
			if i>1 and i<modes.size() and (mode==1)!=(modes[i-1]==1):
				var center := Vector2i(((a+Vector2.ONE*HALF)/CELL_SIZE).floor())
				for dz in range(-2,3):
					for dx in range(-2,3):
						_branch_portals[center+Vector2i(dx,dz)] = true
			var bounds := Rect2(a,b-a).abs().grow(20)
			for z in range(floori(bounds.position.y/BRANCH_GRID),floori(bounds.end.y/BRANCH_GRID)+1):
				for x in range(floori(bounds.position.x/BRANCH_GRID),floori(bounds.end.x/BRANCH_GRID)+1):
					branch_cells.get_or_add(Vector2i(x,z),[]).append([a,b,path[i-1].y,path[i].y,mode])
	var keys := []
	for k in branch_cells:
		if previous.get(k)!=branch_cells[k]: keys.append(k)
	for k in previous:
		if not branch_cells.has(k): keys.append(k)
	_branch_changed = old_portals!=_branch_portals or not _branch_portals.is_empty()
	if keys.is_empty(): return Rect2i()
	dirty = Rect2(Vector2(keys[0])*BRANCH_GRID,Vector2.ZERO)
	for key in keys: dirty = dirty.expand(Vector2(key)*BRANCH_GRID)
	dirty = dirty.grow(BRANCH_GRID+CELL_SIZE)
	var lo := Vector2i(((dirty.position+Vector2.ONE*HALF)/CELL_SIZE).floor())
	var hi := Vector2i(((dirty.end+Vector2.ONE*HALF)/CELL_SIZE).ceil())
	var area := Rect2i(lo,hi-lo+Vector2i.ONE).intersection(Rect2i(0,0,COLS,ROWS))
	if _baked_version!=version: area = Rect2i(0,0,COLS,ROWS)
	version += 1
	_bake_area(area)
	if _branch_changed: return Rect2i(0,0,COLS,ROWS)
	return area

# 雕刻保留连续笔迹，按 10 m 单元索引。同一笔的采样只取最大权重。
var sculpt := {}
var sculpt_paths := []

func set_sculpt(strokes: Array) -> bool:
	var paths := strokes.filter(func(b): return b.kind in ["dig","raise","flatten"])
	if paths == sculpt_paths: return false
	sculpt_paths = paths.duplicate(true)
	sculpt.clear()
	for i in paths.size():
		var body: Dictionary = paths[i]
		var box := bool(body.get("box",false))
		var rect := JHRailRouteDoc.path_rect(body.path)
		var samples := [body.path[0]] if box else JHRailRouteDoc.sample_path(body)
		for sample in samples:
			var p := rect.get_center() if box else Vector2(sample[0],sample[1])
			var r := minf(rect.size.x,rect.size.y)*0.5 if box else float(body.radius)
			var area := rect if box else Rect2(p,Vector2.ZERO).grow(r)
			var a := Vector2i((area.position/CELL_SIZE).floor())
			var b := Vector2i((area.end/CELL_SIZE).floor())
			for x in range(a.x,b.x+1):
				for z in range(a.y,b.y+1):
					var bucket: Dictionary = sculpt.get_or_add(Vector2i(x,z),{})
					var stroke: Dictionary = bucket.get_or_add(i,{"points":[],"radius":r,"box":box,"rect":rect,"flatten":body.kind=="flatten","base":float(body.get("base",0.0)),"amount":float(body.depth)*(1 if body.kind=="raise" else -1)})
					stroke.points.append(p)
	version += 1
	return true

func sculpt_height(p: Vector2, ground := NAN) -> float:
	var offset := 0.0
	var cell := Vector2i((p/CELL_SIZE).floor())
	if not sculpt.has(cell): return offset
	for stroke in sculpt[cell].values():
		var weight := 1.0
		if stroke.box:
			if not stroke.rect.has_point(p): continue
		else:
			var distance := float(stroke.radius)
			for center in stroke.points: distance = minf(distance,p.distance_to(center))
			weight = 1.0-smoothstep(0.35,1.0,distance/stroke.radius)
		if stroke.flatten:
			if is_nan(ground): ground = natural_height_at(p.x,p.y)
			offset = lerpf(offset,stroke.base-ground,weight)
		else:
			offset += stroke.amount*weight
	return offset

var water_offsets := {}

func set_water_offsets(offsets: Dictionary) -> void:
	water_offsets = offsets
	version += 1

func _edit_offset(x: float, z: float, ground := NAN) -> float:
	var raised := 0.0 if sculpt.is_empty() else sculpt_height(Vector2(x,z),ground)
	if water_offsets.is_empty(): return raised
	var uv := Vector2(x,z) / CELL_SIZE
	var cell := Vector2i(uv.floor())
	var frac := uv - uv.floor()
	return raised+lerpf(lerpf(water_offsets.get(cell,0.0),water_offsets.get(cell+Vector2i.RIGHT,0.0),frac.x),
		lerpf(water_offsets.get(cell+Vector2i.DOWN,0.0),water_offsets.get(cell+Vector2i.ONE,0.0),frac.x),frac.y)

func edited_height_at(x: float,z: float) -> float:
	return natural_height_at(x,z) + _edit_offset(x,z)

func ungraded_height(x: float, z: float) -> float:
	var h := _corridor_height(natural_height_at(x, z), x, z)
	var offset := _edit_offset(x,z,h)
	# 填土从现有地表起算，受轨道净空与切坡约束。水体挖深仍在整平后执行。
	if offset > 0 and track.seed_value != TrackPath.BLANK:
		var d := _main_distance(x,z)
		var ceiling := TRACK_HEIGHT + maxf(0.0,d-FLAT_RADIUS)/CUT_RUN_PER_RISE
		if not tunnel_spans.is_empty() and _tunnel_factor_point(x,z,d)>0.5:
			h += offset
		else:
			h = maxf(h,minf(h+offset,ceiling))
	for pad in _pad_grid.get(Vector2i(floori(x / PAD_GRID), floori(z / PAD_GRID)), []):
		var dx := x - float(pad["x"])
		var dz := z - float(pad["z"])
		var r := float(pad["radius"])
		var rr := r + float(pad["blend"])
		var d2 := dx * dx + dz * dz
		if d2 >= rr * rr:
			continue
		var k := 1.0 - smoothstep(r, rr, sqrt(d2))
		h = lerpf(h, float(pad["y"]), k)
	if not _road_carves.is_empty():
		h = _apply_road_carves(h, x, z)
	if not _road_beds.is_empty():
		h = _grade_bed(h, Vector2(x, z))
	return h + (offset if track.seed_value == TrackPath.BLANK else minf(offset,0.0))

func height_at(x: float,z: float) -> float:
	var h := ungraded_height(x,z)
	if branch_cells.is_empty(): return h
	var grade := branch_grade(x,z)
	if grade.x>=20 or grade.z!=0: return h
	return lerpf(grade.y+TrackBuilder.CORRIDOR_Y,h,smoothstep(3.2+CELL_SIZE*sqrt(2.0),20.0,grade.x))

# 冻结中心线剖面；按空间格登记，避免地形每个顶点扫描全路网。
func set_road_beds(edges: Array) -> void:
	_road_beds.clear()
	for edge in edges:
		var pts: PackedVector3Array = edge["center"]
		var radius := float(edge["half_width"]) + 6.7
		var margin := Vector2.ONE * (radius + BED_BLEND)
		for i in pts.size() - 1:
			var a := Vector2(pts[i].x, pts[i].z)
			var b := Vector2(pts[i+1].x, pts[i+1].z)
			var lo := Vector2i(((a.min(b) - margin) / BED_CELL).floor())
			var hi := Vector2i(((a.max(b) + margin) / BED_CELL).floor())
			var seg := [a, b, pts[i].y, pts[i+1].y, radius, int(edge["idx"])]
			for iz in range(lo.y, hi.y + 1):
				for ix in range(lo.x, hi.x + 1):
					var key := Vector2i(ix, iz)
					if not _road_beds.has(key):
						_road_beds[key] = []
					_road_beds[key].append(seg)
	version += 1
	_baked_version = -1

func _grade_bed(h: float, p: Vector2) -> float:
	var bucket = _road_beds.get(Vector2i((p / BED_CELL).floor()))
	if bucket == null:
		return h
	var axis_weight := 0.0
	for c in _road_carves:
		var lc := RoadUnderpass.local_coords(c, p.x, p.y)
		if absf(lc.x) <= float(c["flat_s"]) + float(c["ramp_len"]) + 1.0:
			axis_weight = maxf(axis_weight, 1.0 - smoothstep(0.0, 1.0, absf(lc.y)))
	# 同一条路只取最近的纵断面；路口按较低路床控制。
	var current := -1
	var best := INF
	var bed := INF
	var target := INF
	var weight := 0.0
	for seg in bucket:
		if current != int(seg[5]):
			bed = minf(bed, target)
			target = INF
			best = INF
			current = int(seg[5])
		var a: Vector2 = seg[0]
		var ab: Vector2 = seg[1] - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-8), 0.0, 1.0)
		var d := p.distance_to(a + ab * t)
		var radius := float(seg[4])
		if d >= best or d >= radius + BED_BLEND:
			continue
		best = d
		var k := 1.0 - smoothstep(radius, radius + BED_BLEND, d)
		weight = maxf(weight, k)
		# 在纵坡上为粗网格的三角插值预留高差。
		var slope := absf(float(seg[3]) - float(seg[2])) / maxf(ab.length(), 0.001)
		var grade := lerpf(seg[2], seg[3], t) - 0.16 - minf(0.28, slope * 2.8)
		# 保留下穿轴线原始坡度，同时保证其他路段的路肩也有净空。
		if axis_weight > 0.0:
			var cap := lerpf(seg[2], seg[3], t) - 0.09
			grade = lerpf(grade, minf(h, cap) if d <= radius - 5.7 else h, axis_weight)
		target = lerpf(h, grade, k)
	return h if weight == 0.0 else minf(bed, target)

# ---------------------------------------------------------------- 公路下穿路堑约束
## 登记铁路框架桥下穿的路堑剖面（由 RoadNetwork.finalize 在完成平面线形后调用）。
func set_road_carves(carves: Array) -> void:
	_road_beds.clear()
	_road_carves.clear()
	for c in carves:
		if c is Dictionary:
			_road_carves.append(c)
	version += 1
	_baked_version = -1

func clear_road_carves() -> void:
	if _road_carves.is_empty() and _road_beds.is_empty():
		return
	_road_beds.clear()
	_road_carves.clear()
	version += 1
	_baked_version = -1

func road_carves_count() -> int:
	return _road_carves.size()

func _apply_road_carves(h: float, x: float, z: float) -> float:
	# 以未切削前的地表高度为基准做相对切削：坡道末端自然接回原地形（而不是硬切到 0 标高）。
	var base := h
	for c in _road_carves:
		var p: Vector2 = c["point"]
		var d: Vector2 = c["dir"]
		var r: Vector2 = c["right"]
		var dx := x - p.x
		var dz := z - p.y
		var s := dx * d.x + dz * d.y
		var abs_s := absf(s)
		var flat_s := float(c["flat_s"])
		var ramp_len := float(c["ramp_len"])
		if abs_s >= flat_s + ramp_len:
			continue
		var prof := RoadUnderpass.profile_at(c, abs_s)
		if prof <= 0.0:
			continue
		var dep := float(c["depth"]) * prof
		var u := absf(dx * r.x + dz * r.y)
		var target := 0.0
		if abs_s <= float(c["half_len"]) + RoadUnderpass.BRIDGE_ZONE_EXTRA:
			# 桥体范围（向外多留一个 4 m 地形格对角线）：地形只能挖到桥体投影内，
			# 桥台外侧保持原地表（由桥台/翼墙挡土）。
			if u > float(c["flat_outer"]):
				continue
			target = base - dep
		elif u <= float(c["flat_inner"]):
			target = base - dep
		else:
			target = base - dep + (u - float(c["flat_inner"])) * float(c["cut_slope"])
		if target < h:
			h = target
	return h

## 该点是否位于某处下穿路堑的切削区内（供地表着色区分生土坡面）。
func road_cut_factor(x: float, z: float) -> float:
	var best := 0.0
	for c in _road_carves:
		var lc := RoadUnderpass.local_coords(c, x, z)
		var abs_s := absf(lc.x)
		if abs_s > float(c["flat_s"]) + float(c["ramp_len"]):
			continue
		var prof := RoadUnderpass.profile_at(c, abs_s)
		if prof <= 0.01:
			continue
		var u := absf(lc.y)
		var in_bridge := abs_s <= float(c["half_len"]) + RoadUnderpass.BRIDGE_ZONE_EXTRA
		if in_bridge:
			if u <= float(c["flat_outer"]):
				continue
			best = maxf(best, 0.0)
		elif u > float(c["flat_inner"]):
			var reach := float(c["flat_inner"]) + float(c["depth"]) / maxf(float(c["cut_slope"]), 0.05)
			best = maxf(best, prof * clampf(1.0 - (u - float(c["flat_inner"])) / maxf(reach - float(c["flat_inner"]), 0.1), 0.0, 1.0))
	return best

## 不含建筑地基时的轨道走廊高度（供景物按落点计算）。
func corridor_height_at(x: float, z: float) -> float:
	return _corridor_height(natural_height_at(x, z), x, z)

## 该点是否位于轨道挖方形成的工程切坡面上（自然地面高于轨面且被切坡削低）。
func is_cut_face(x: float, z: float) -> bool:
	var d := distance_to_track(x, z)
	if d <= FLAT_RADIUS:
		return false
	var hn := edited_height_at(x, z)
	if hn <= TRACK_HEIGHT + 0.02:
		return false
	if not tunnel_spans.is_empty() and _tunnel_factor_point(x, z, d, hn) > 0.5:
		return false
	var face := TRACK_HEIGHT + (d - FLAT_RADIUS) / CUT_RUN_PER_RISE
	return face < hn - 0.002

func _slope_vec(x: float, z: float) -> Vector2:
	var e := 1.0
	var dx := (height_at(x + e, z) - height_at(x - e, z)) / (2.0 * e)
	var dz := (height_at(x, z + e) - height_at(x, z - e)) / (2.0 * e)
	return Vector2(dx, dz)

func slope_at(x: float, z: float) -> float:
	return _slope_vec(x, z).length()

func ground_normal(x: float, z: float) -> Vector3:
	var g := _slope_vec(x, z)
	return Vector3(-g.x, 1.0, -g.y).normalized()

func in_bounds(x: float, z: float, margin: float = 0.0) -> bool:
	if not footprint.contains(x,z): return false
	if margin <= 0: return true
	return footprint.contains(x-margin,z) and footprint.contains(x+margin,z) and footprint.contains(x,z-margin) and footprint.contains(x,z+margin)

func distance_to_track(x: float, z: float) -> float:
	var d := _main_distance(x,z)
	return d if branch_cells.is_empty() else minf(d,branch_distance(x,z))

func _main_distance(x: float,z: float) -> float:
	var d := _bilinear(_track_dist,x,z)
	if track != null and not track.curve.closed and d < 25:
		var u := _nearest_track_s(x,z)
		var p := track.point_at(u, -track.line_offset(u))
		return minf(d, Vector2(p.x-x,p.z-z).length())
	return d

# ---------------------------------------------------------------- 建筑地基约束
func _register_pad(pad: Dictionary) -> void:
	_pads.append(pad)
	_index_pad(pad)

func _index_pad(pad: Dictionary) -> void:
	var r := float(pad.radius) + float(pad.blend)
	var center := Vector2(pad.x, pad.z)
	var lo := Vector2i(((center - Vector2.ONE * r) / PAD_GRID).floor())
	var hi := Vector2i(((center + Vector2.ONE * r) / PAD_GRID).floor())
	for z in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			_pad_grid.get_or_add(Vector2i(x, z), []).append(pad)

func add_pad(x: float, z: float, y: float, radius: float, blend: float = 7.0) -> void:
	_register_pad({"x": x, "z": z, "y": y, "radius": maxf(radius, 0.5), "blend": maxf(blend, 0.1)})
	version += 1

func clear_pads() -> void:
	if _pads.is_empty():
		return
	_pads.clear()
	_pad_grid.clear()
	version += 1

func set_pads(pads: Array) -> void:
	_pads.clear()
	_pad_grid.clear()
	for pad in pads:
		if pad is Dictionary:
			var d: Dictionary = pad
			_register_pad({
				"x": float(d.get("x", 0.0)), "z": float(d.get("z", 0.0)),
				"y": float(d.get("y", 0.0)),
				"radius": maxf(float(d.get("radius", 3.0)), 0.5),
				"blend": maxf(float(d.get("blend", 7.0)), 0.1),
			})
	version += 1

func pads_count() -> int:
	return _pads.size()

# ---------------------------------------------------------------- 可编辑地形参数
## 由线路编辑器的「地表」面板调用：起伏强度/尺度/整平带/地表类型；默认值与历史行为一致。
func apply_terrain_params(params: Dictionary) -> void:
	var geom_changed := false
	if params.has("coverage") and footprint.strokes != params.coverage:
		footprint.reset(params.coverage)
	if params.has("surface_type"):
		surface_type = String(surface_spec(String(params["surface_type"]))["id"])
	if params.has("relief_strength"):
		var rs := clampf(float(params["relief_strength"]), 0.0, 10.0)
		if not is_equal_approx(rs, relief_strength):
			relief_strength = rs
			geom_changed = true
	if params.has("relief_scale"):
		var sc := clampf(float(params["relief_scale"]), 0.35, 2.5)
		if not is_equal_approx(sc, relief_scale):
			relief_scale = sc
			geom_changed = true
	if params.has("leveling_width"):
		var lw := clampf(float(params["leveling_width"]), 6.0, 80.0)
		if not is_equal_approx(lw, leveling_width):
			leveling_width = lw
			geom_changed = true
	if params.has("tunnel_trigger_m"):
		var tt := clampf(float(params["tunnel_trigger_m"]), 7.5, 14.0)
		if not is_equal_approx(tt, tunnel_trigger_m):
			tunnel_trigger_m = tt
			geom_changed = true
	if geom_changed and track != null:
		_build_layers()
		_detect_tunnel_spans()
		_build_track_grid()
	version += 1
	_baked_version = -1

# ---------------------------------------------------------------- 烘焙缓存
func edit_corridor(bounds: Rect2) -> Rect2i:
	var old_roofs := _grid_roof.duplicate()
	var old_tunnels := tunnel_spans.duplicate(true)
	_detect_tunnel_spans()
	_build_track_grid()
	var margin := FLAT_RADIUS + maxf(leveling_width, CUT_RUN_PER_RISE*14.0)+CELL_SIZE*3.0
	var region := bounds.grow(margin)
	var low := Vector2i(((region.position+Vector2.ONE*HALF)/CELL_SIZE).floor())
	var high := Vector2i(((region.end+Vector2.ONE*HALF)/CELL_SIZE).ceil())
	var patch := Rect2i(low,high-low+Vector2i.ONE).intersection(Rect2i(0,0,COLS,ROWS))
	if old_tunnels != tunnel_spans or _baked_version != version:
		patch = Rect2i(0,0,COLS,ROWS)
	version += 1
	_bake_area(patch)
	if old_roofs != _grid_roof:
		return Rect2i(0,0,COLS,ROWS)
	return patch

func ensure_baked() -> void:
	if _baked_version == version and _grid_h.size() == COLS * ROWS:
		return
	_bake_area(Rect2i(0,0,COLS,ROWS))

func _bake_area(area: Rect2i) -> void:
	_grid_h.resize(COLS * ROWS)
	_grid_n.resize(COLS * ROWS)
	_grid_roof.resize(COLS * ROWS)
	for iz in range(area.position.y,area.end.y):
		var z := -HALF + float(iz) * CELL_SIZE
		var row := iz * COLS
		for ix in range(area.position.x,area.end.x):
			var x := -HALF + float(ix) * CELL_SIZE
			_grid_roof[row+ix] = 0
			var ground := height_at(x, z)
			# 粗格内插时，以周围道路横截面限制地形格角点，避免坡折处穿过路肩。
			_grid_h[row + ix] = _bed_grid_limit(Vector2(x, z), ground)
			if not tunnel_spans.is_empty():
				var d := distance_to_track(x, z)
				if d <= TUNNEL_WALL_HALF - 0.4:
					var s := _nearest_track_s(x, z)
					if s >= 0.0 and _tunnel_in_span(s, -1.0):
						_grid_roof[row + ix] = 1
	for iz in range(area.position.y,area.end.y):
		var iz0 := maxi(iz - 1, 0)
		var iz1 := mini(iz + 1, ROWS - 1)
		var dz := float(iz1 - iz0) * CELL_SIZE
		for ix in range(area.position.x,area.end.x):
			var ix0 := maxi(ix - 1, 0)
			var ix1 := mini(ix + 1, COLS - 1)
			var dx := float(ix1 - ix0) * CELL_SIZE
			var dhx := (_grid_h[iz * COLS + ix1] - _grid_h[iz * COLS + ix0]) / dx
			var dhz := (_grid_h[iz1 * COLS + ix] - _grid_h[iz0 * COLS + ix]) / dz
			_grid_n[iz * COLS + ix] = Vector3(-dhx, 1.0, -dhz).normalized()
	_baked_version = version

func grid_height(ix: int, iz: int) -> float:
	return _grid_h[clampi(iz, 0, ROWS - 1) * COLS + clampi(ix, 0, COLS - 1)]

func grid_normal(ix: int, iz: int) -> Vector3:
	return _grid_n[clampi(iz, 0, ROWS - 1) * COLS + clampi(ix, 0, COLS - 1)]

func grid_roof(ix: int, iz: int) -> bool:
	ensure_baked()
	return _grid_roof[clampi(iz, 0, ROWS - 1) * COLS + clampi(ix, 0, COLS - 1)] != 0

## 地形网格在隧道洞口处需要断开的单元：位于净空投影内、同时跨过“低路堑/高山体”边界。
func should_skip_terrain_cell(ix: int, iz: int) -> bool:
	if _branch_portals.has(Vector2i(ix,iz)):
		var x := -HALF+ix*CELL_SIZE
		var z := -HALF+iz*CELL_SIZE
		var roof := 0
		for offset in [Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN,Vector2.ONE]:
			if branch_grade(x+offset.x*CELL_SIZE,z+offset.y*CELL_SIZE).z==1: roof+=1
		if roof>0 and roof<4 and branch_distance(x+CELL_SIZE*0.5,z+CELL_SIZE*0.5)<4.5: return true
	if tunnel_spans.is_empty():
		return false
	ensure_baked()
	var r00 := grid_roof(ix, iz)
	var r10 := grid_roof(ix + 1, iz)
	var r01 := grid_roof(ix, iz + 1)
	var r11 := grid_roof(ix + 1, iz + 1)
	var n_roof := int(r00) + int(r10) + int(r01) + int(r11)
	if n_roof == 0 or n_roof == 4:
		return false
	var cx := -HALF + (float(ix) + 0.5) * CELL_SIZE
	var cz := -HALF + (float(iz) + 0.5) * CELL_SIZE
	if distance_to_track(cx, cz) > TUNNEL_WALL_HALF - 0.1:
		return false
	# 只在洞口附近断开：洞身深处的横向过渡已平滑，不需要整段挖槽。
	var s_cell := _nearest_track_s(cx, cz)
	if s_cell < 0.0 or track == null:
		return false
	for sp in tunnel_spans:
		var sl := float(sp["length"])
		var ds := fposmod(s_cell - float(sp["s0"]), track.length)
		var edge := 0.0
		if ds <= sl:
			edge = minf(ds, sl - ds)
		else:
			edge = -minf(ds - sl, track.length - ds)
		if absf(edge) <= CELL_SIZE * 0.9:
			return true
	return false

func grid_heights() -> PackedFloat32Array:
	ensure_baked()
	return _grid_h

func grid_normals() -> PackedVector3Array:
	ensure_baked()
	return _grid_n

## 渲染地形网格（10 m 栅格双线性）在该点的实际高度：护坡贴地、草层避让都按渲染面取值。
func _bed_grid_limit(p: Vector2, ground: float) -> float:
	var bucket = _road_beds.get(Vector2i((p / BED_CELL).floor()))
	if bucket == null:
		return ground
	for seg in bucket:
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		var radius := float(seg[4]) - 6.7 + 0.95 + CELL_SIZE * sqrt(2.0)
		if p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, a, b)) <= radius * radius:
			ground = minf(ground, minf(seg[2], seg[3]) - 0.1)
	return ground

func mesh_height_at(x: float, z: float) -> float:
	if maxf(absf(x),absf(z)) >= HALF: return height_at(x,z)
	ensure_baked()
	var fx := clampf((x + HALF) / CELL_SIZE, 0.0, float(COLS - 1))
	var fz := clampf((z + HALF) / CELL_SIZE, 0.0, float(ROWS - 1))
	var ix := mini(int(floor(fx)), COLS - 2)
	var iz := mini(int(floor(fz)), ROWS - 2)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var i00 := iz * COLS + ix
	return lerpf(lerpf(_grid_h[i00], _grid_h[i00 + 1], tx), lerpf(_grid_h[i00 + COLS], _grid_h[i00 + COLS + 1], tx), tz)

## 渲染地形网格在该点的插值法线。
func mesh_normal_at(x: float, z: float) -> Vector3:
	if maxf(absf(x),absf(z)) >= HALF: return ground_normal(x,z)
	ensure_baked()
	var fx := clampf((x + HALF) / CELL_SIZE, 0.0, float(COLS - 1))
	var fz := clampf((z + HALF) / CELL_SIZE, 0.0, float(ROWS - 1))
	var ix := mini(int(floor(fx)), COLS - 2)
	var iz := mini(int(floor(fz)), ROWS - 2)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var i00 := iz * COLS + ix
	var n0 := _grid_n[i00].lerp(_grid_n[i00 + 1], tx)
	var n1 := _grid_n[i00 + COLS].lerp(_grid_n[i00 + COLS + 1], tx)
	var n := n0.lerp(n1, tz)
	return n.normalized() if n.length_squared() > 1e-8 else Vector3.UP

func height_range() -> Vector2:
	ensure_baked()
	var lo := 1e9
	var hi := -1e9
	for h in _grid_h:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return Vector2(lo, hi)

## 旧调用：季节档位换算成物候权重（秋 2 / 冬 3），供测试与编辑器直取。
func ground_color(x: float, z: float, season: int = 1) -> Color:
	return ground_color_w(x, z, 1.0 if season == 2 else 0.0, 1.0 if season == 3 else 0.0)

## 顶点色按「秋 / 冬」两个 0..1 连续权重混色：8 月绿里带黄、9 月黄绿夹杂，
## 不再按季节枚举把整块地表一次换色。
func ground_color_w(x: float, z: float, autumn: float = 0.0, winter: float = 0.0) -> Color:
	var a := clampf(autumn, 0.0, 1.0)
	var w := clampf(winter, 0.0, 1.0)
	# 写实林地贴图自带绿苔/枯枝/土壤色：顶点色乘上去，只做宏观冷暖明暗与近轨土色过渡。
	# 草地类型按物候权重在草甸绿/枯黄/冷灰之间插值；其余地表类型有各自色板，只做轻微冷暖偏移。
	var n1 := _color_noise.get_noise_2d(x, z)
	var n2 := _detail_noise.get_noise_2d(x, z)
	var t := clampf(n1 * 0.5 + 0.5, 0.0, 1.0)
	var d2 := clampf(n2 * 0.5 + 0.5, 0.0, 1.0)
	var c := Color(0.82, 0.94, 0.80).lerp(Color(1.0, 1.0, 0.92), t)
	if surface_type == "meadow":
		c = c.lerp(Color(0.90, 0.98, 0.86), d2 * 0.35)
		var dry_c := Color(1.00, 0.86, 0.62).lerp(Color(1.14, 1.00, 0.78), t)
		dry_c = dry_c.lerp(Color(1.06, 0.90, 0.66), d2 * 0.35)
		var cold_c := Color(0.88, 0.86, 0.80).lerp(Color(1.04, 1.01, 0.94), t)
		cold_c = cold_c.lerp(Color(0.95, 0.93, 0.88), d2 * 0.35)
		c = c.lerp(dry_c, a).lerp(cold_c, w)
	else:
		var spec: Dictionary = surface_spec(surface_type)
		var arr: Array = spec["color"]
		var base := Color(float(arr[0]), float(arr[1]), float(arr[2]))
		c = base.darkened(0.18).lerp(base.lightened(0.14), t)
		c = c.lerp(base.lightened(0.08), d2 * 0.30)
		match surface_type:
			"saline":
				c = c.lerp(Color(0.96, 0.97, 0.95), smoothstep(0.42, 0.78, d2) * 0.72)
				c = c.lerp(Color(0.55, 0.58, 0.54), (1.0 - smoothstep(0.20, 0.48, t)) * 0.32)
			"alpine":
				c = c.lerp(Color(0.46, 0.48, 0.52), smoothstep(0.55, 0.90, t) * 0.55)
				c = c.lerp(Color(0.86, 0.88, 0.90), smoothstep(0.75, 0.95, d2) * 0.25)
			"desert":
				var dune := 0.5 + 0.5 * sin(x * 0.020 + z * 0.012 + n1 * 2.0)
				c = c.lerp(Color(0.82, 0.68, 0.45), dune * 0.30)
			"wetland":
				c = c.lerp(Color(0.38, 0.48, 0.40), smoothstep(0.45, 0.80, 1.0 - t) * 0.45)
			"snowfield":
				c = c.lerp(Color(0.98, 0.99, 1.0), d2 * 0.35)
			"tundra":
				c = c.lerp(Color(0.66, 0.62, 0.54), smoothstep(0.35, 0.75, d2) * 0.40)
			"bare":
				c = c.lerp(Color(0.62, 0.52, 0.40), smoothstep(0.40, 0.80, d2) * 0.35)
		c = c.lerp(Color(1.0, 0.88, 0.70), 0.10 * a)
		c = c.lerp(Color(0.86, 0.90, 0.95), 0.12 * w)
	var d := distance_to_track(x, z)
	var tunnel_cover := (not _tunnel_cover.is_empty()) and _bilinear(_tunnel_cover, x, z) > 0.5
	var cut_face := (not tunnel_cover) and is_cut_face(x, z)
	if tunnel_cover:
		return c
	if d < 18.0 and not cut_face:
		var k := clampf(1.0 - (d - 5.2) / 12.8, 0.0, 1.0)
		c = c.lerp(Color(0.84, 0.72, 0.56), k * 0.9)
	elif cut_face and surface_type == "meadow":
		# 切坡护坡内是植草格：压掉近轨土色，保持并略提草皮的青绿；黄绿程度跟随物候权重。
		c = c.lerp(Color(0.66, 0.86, 0.52), 0.34 * (1.0 - maxf(a, w)))
		c = c.lerp(Color(0.86, 0.78, 0.50), 0.28 * a)
		c = c.lerp(Color(0.80, 0.80, 0.74), 0.22 * w)
	return c


# 草地、积雪共用实际地面范围；空白像素不采高度，分离笔画不生成连接面。
var _surface_cache := {}
var _surface_revision := -1
func surface_samples() -> Dictionary:
	if _surface_revision == version: return _surface_cache
	var rect: Rect2 = footprint.bounds
	if not rect.has_area(): rect = Rect2(0,0,CELL_SIZE,CELL_SIZE)
	var size := Vector2i((rect.size/CELL_SIZE).ceil()).clamp(Vector2i.ONE,Vector2i(2048,2048))+Vector2i.ONE
	var step := rect.size/Vector2(size-Vector2i.ONE)
	var data := PackedFloat32Array()
	data.resize(size.x*size.y)
	var holes := PackedFloat32Array()
	holes.resize(data.size())
	holes.fill(NAN)
	for y in size.y:
		for x in size.x:
			var p := rect.position+Vector2(x,y)*step
			var k := y*size.x+x
			if not (footprint.contains(p.x,p.y) or footprint.contains(p.x-0.01,p.y) or footprint.contains(p.x,p.y-0.01) or footprint.contains(p.x-0.01,p.y-0.01)): continue
			data[k] = _bed_grid_limit(p,height_at(p.x,p.y))
			holes[k] = data[k]
	_surface_cache = {"data":data,"collision":holes,"size":size,"step":step,"bounds":rect,"tex":Rect2(rect.position-step*0.5,rect.size+step)}
	_surface_revision = version
	return _surface_cache


