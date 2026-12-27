class_name WaterRiver
extends WaterBody
## 河流：由起点 → 终点生成的线状流动水体。
## 起点、终点都设置成功并生成河道前，流速锁止；解锁后才接受 set_flow_speed。

const MIN_ENDPOINT_DISTANCE_M := 14.0
const RIVER_LEVEL_FREEBOARD_M := 0.35
const DEFAULT_HALF_WIDTH_M := 6.0
const DEFAULT_CENTER_DEPTH_M := 1.8

var has_start: bool = false
var has_end: bool = false
var start_xz := Vector2.ZERO
var end_xz := Vector2.ZERO
var path_points: PackedVector2Array = PackedVector2Array()
var path_length: float = 0.0
var path_ready: bool = false
var half_width_m: float = DEFAULT_HALF_WIDTH_M
var center_depth_m: float = DEFAULT_CENTER_DEPTH_M
var last_build_message := ""

func _init(p_id: StringName = &"", p_name: String = "河流") -> void:
	super(p_id, p_name)

func kind_id() -> String:
	return "river"

func kind_label() -> String:
	return "河流"

func supports_flow() -> bool:
	return true

func is_flow_unlocked() -> bool:
	return path_ready and has_start and has_end and path_points.size() >= 2

func flow_unlock_hint() -> String:
	if not has_start and not has_end:
		return "先设置起点和终点"
	if not has_start:
		return "还缺起点"
	if not has_end:
		return "还缺终点"
	if not path_ready:
		return "起点和终点尚未生成有效河道"
	return ""

func set_start_point(p: Vector2) -> void:
	has_start = true
	start_xz = p
	_lock_until_rebuilt()

func set_end_point(p: Vector2) -> void:
	has_end = true
	end_xz = p
	_lock_until_rebuilt()

func _lock_until_rebuilt() -> void:
	path_ready = false
	path_points = PackedVector2Array()
	path_length = 0.0
	_flow_speed_mps = 0.0

func clear_channel(clear_endpoints: bool = true) -> void:
	path_ready = false
	path_points = PackedVector2Array()
	path_length = 0.0
	_flow_speed_mps = 0.0
	if clear_endpoints:
		has_start = false
		has_end = false

func set_flow_speed(value: float) -> bool:
	if not is_flow_unlocked():
		return false
	_flow_speed_mps = clampf(value, FLOW_SPEED_MIN, FLOW_SPEED_MAX)
	return true

## 由地形场寻找低代价路径、自动开挖河槽并解锁流速。失败时清空已生成河道并保持锁定。
func build_channel(p_field: WaterField, p_start: Vector2, p_end: Vector2, p_half_width: float = DEFAULT_HALF_WIDTH_M, p_center_depth: float = DEFAULT_CENTER_DEPTH_M) -> Dictionary:
	has_start = true
	has_end = true
	start_xz = p_start
	end_xz = p_end
	_lock_until_rebuilt()
	if not p_field.in_bounds(p_start.x, p_start.y, 9.0) or not p_field.in_bounds(p_end.x, p_end.y, 9.0):
		last_build_message = "起点或终点太靠近地形边缘"
		return {"ok": false, "reason": last_build_message}
	var span := p_start.distance_to(p_end)
	if span < MIN_ENDPOINT_DISTANCE_M:
		last_build_message = "起点和终点至少相距 %d m" % int(MIN_ENDPOINT_DISTANCE_M)
		return {"ok": false, "reason": last_build_message}
	var raw := p_field.find_low_cost_path(p_start, p_end)
	if raw.size() < 2:
		last_build_message = "找不到可行的河道线路"
		return {"ok": false, "reason": last_build_message}
	var pts := p_field.smooth_polyline(raw, 3)
	if pts.size() < 2:
		last_build_message = "河道平滑失败"
		return {"ok": false, "reason": last_build_message}
	# 在 A* 低代价主线上叠加自然弯曲（端点不动、幅度随距离限制，不越界）。
	var meander_amp := minf(span * 0.055, 6.5)
	var limit := WaterField.WORLD_HALF - 9.0
	var curved := _apply_meander(pts, meander_amp, limit)
	pts = p_field.smooth_polyline(curved, 1, 2.5)
	if pts.size() < 2:
		last_build_message = "河道平滑失败"
		return {"ok": false, "reason": last_build_message}
	half_width_m = clampf(p_half_width, 3.0, 12.0)
	center_depth_m = clampf(p_center_depth, 0.7, 4.0)
	# 水位取两端较低地面以下 0.35 m：自动河槽保证全线都有水，较高一端形成切入岸。
	var low_end := minf(p_field.height_at(p_start.x, p_start.y), p_field.height_at(p_end.x, p_end.y))
	water_level_m = low_end - RIVER_LEVEL_FREEBOARD_M
	carve_channel_geometry(p_field, pts)
	path_points = pts
	path_length = _polyline_length(pts)
	path_ready = true
	center_xz = (p_start + p_end) * 0.5
	basin_radius_m = half_width_m
	level_min_m = water_level_m - 0.9
	level_max_m = water_level_m + 0.9
	mean_depth_m = center_depth_m * 0.62
	open_water_ratio = 1.0
	last_build_message = "河道已生成：%.0f m" % path_length
	return {"ok": true, "length_m": path_length, "points": path_points.size(), "water_level_m": water_level_m}

func carve_channel_geometry(p_field: WaterField, pts: PackedVector2Array) -> void:
	# 水位可被 UI 微调，但河槽固定按建成时的基准水位开挖，避免抬水位把河槽反复挖深。
	var design_level := water_level_m
	if p_field.has_method("carve_channel"):
		p_field.carve_channel(pts, half_width_m, center_depth_m, design_level)

## 沿法线方向叠加两次正弦弯曲：端点保持不变，弯曲幅度在中段最大。
static func _apply_meander(pts: PackedVector2Array, amplitude: float, coord_limit: float) -> PackedVector2Array:
	if pts.size() < 4 or amplitude <= 0.05:
		return pts
	var total := _polyline_length(pts)
	if total < 1.0:
		return pts
	var seed := absi(int(pts[0].x * 7.0 + pts[0].y * 13.0 + pts[pts.size() - 1].x * 3.0 + pts[pts.size() - 1].y * 5.0))
	var phase := float(seed % 628) * 0.01
	var out := PackedVector2Array()
	out.resize(pts.size())
	var acc := 0.0
	for i in pts.size():
		if i > 0:
			acc += pts[i - 1].distance_to(pts[i])
		var s := acc / total
		var prev := pts[maxi(i - 1, 0)]
		var nxt := pts[mini(i + 1, pts.size() - 1)]
		var tan := nxt - prev
		tan = tan.normalized() if tan.length_squared() > 1e-8 else Vector2(1.0, 0.0)
		var side := Vector2(-tan.y, tan.x)
		var env := pow(maxf(sin(PI * s), 0.0), 0.85)
		var off := amplitude * env * (sin(s * PI * 2.35 + phase) + 0.40 * sin(s * PI * 4.70 + phase * 1.7 + 0.6))
		var q := pts[i] + side * off
		q.x = clampf(q.x, -coord_limit, coord_limit)
		q.y = clampf(q.y, -coord_limit, coord_limit)
		out[i] = q
	out[0] = pts[0]
	out[out.size() - 1] = pts[pts.size() - 1]
	return out

static func _polyline_length(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i - 1].distance_to(pts[i])
	return total

func distance_to_centerline(p: Vector2) -> float:
	if path_points.size() < 2:
		return INF
	var best := INF
	var best_d2 := INF
	for i in range(path_points.size() - 1):
		var a := path_points[i]
		var b := path_points[i + 1]
		var ab := b - a
		var denom := ab.length_squared()
		var t := 0.0 if denom < 1e-8 else clampf((p - a).dot(ab) / denom, 0.0, 1.0)
		var q := a + ab * t
		var d2 := p.distance_squared_to(q)
		if d2 < best_d2:
			best_d2 = d2
			best = sqrt(d2)
	return best

func contains(p: Vector2, tolerance: float = 1.5) -> bool:
	return path_ready and distance_to_centerline(p) <= half_width_m + tolerance

## 风浪 + 水流共同决定河面浪高、拍岸速度/频率/幅度。流速越大，后三项严格增大。
func metrics(wind01: float, wind_dir: Vector2, fetch_m: float = -1.0, depth_m: float = -1.0) -> Dictionary:
	var river_fetch := maxf(12.0, half_width_m * 4.0) if fetch_m < 0.0 else fetch_m
	var use_depth := maxf(mean_depth_m, 0.05) if depth_m < 0.0 else depth_m
	var m := super.metrics(wind01, wind_dir, river_fetch, use_depth)
	var v := flow_speed_mps()
	if v <= 0.001:
		return m
	var d := maxf(use_depth, 0.05)
	var depth_k := 1.0 - exp(-d / 0.6)
	var width_k := clampf(14.0 / maxf(half_width_m * 2.0, 6.0), 0.65, 1.5)
	var flow_wave_h := 0.024 * pow(v, 1.35) * depth_k * width_k
	var h_wind := float(m["wave_height_m"])
	var shore_k := float(m["shore_gain"])
	var h_total := sqrt(h_wind * h_wind + flow_wave_h * flow_wave_h + 0.45 * h_wind * flow_wave_h)
	h_total = minf(h_total, 0.80)
	var flow_hz := 0.18 + 0.34 * v + 0.024 * v * v
	var flow_speed_at_bank := 0.55 * v + 0.20 * sqrt(GRAVITY * d)
	m["flow_wave_height_m"] = flow_wave_h
	m["wave_height_m"] = h_total
	m["flow_speed_mps"] = v
	m["flow_intensity"] = clampf(v / FLOW_SPEED_MAX, 0.0, 1.0)
	m["bank_impact_speed_mps"] = sqrt(flow_speed_at_bank * flow_speed_at_bank + pow(float(m["wind_bank_speed_mps"]) * 0.65, 2.0))
	m["bank_impact_hz"] = float(m["wind_bank_hz"]) + flow_hz
	m["bank_amplitude_m"] = h_total * shore_k
	m["sparkle"] = clampf(float(m["sparkle"]) + 0.10 * clampf(v / 5.0, 0.0, 1.0), 0.0, 1.0)
	return m

func to_dict() -> Dictionary:
	return {
		"id": String(id), "name": display_name, "kind": kind_id(),
		"has_start": has_start, "has_end": has_end,
		"start": [start_xz.x, start_xz.y], "end": [end_xz.x, end_xz.y],
		"half_width_m": half_width_m, "center_depth_m": center_depth_m,
		"water_level_m": water_level_m, "level_min_m": level_min_m, "level_max_m": level_max_m,
		"turbidity": turbidity, "flow_speed_mps": flow_speed_mps(),
	}

func apply_dict(d: Dictionary) -> void:
	display_name = String(d.get("name", display_name))
	has_start = bool(d.get("has_start", has_start))
	has_end = bool(d.get("has_end", has_end))
	var s: Array = d.get("start", [start_xz.x, start_xz.y])
	if s.size() >= 2:
		start_xz = Vector2(float(s[0]), float(s[1]))
	var e: Array = d.get("end", [end_xz.x, end_xz.y])
	if e.size() >= 2:
		end_xz = Vector2(float(e[0]), float(e[1]))
	half_width_m = clampf(float(d.get("half_width_m", half_width_m)), 3.0, 12.0)
	center_depth_m = clampf(float(d.get("center_depth_m", center_depth_m)), 0.7, 4.0)
	level_min_m = float(d.get("level_min_m", level_min_m))
	level_max_m = maxf(float(d.get("level_max_m", level_max_m)), level_min_m)
	water_level_m = clampf(float(d.get("water_level_m", water_level_m)), level_min_m, level_max_m)
	set_turbidity(float(d.get("turbidity", turbidity)))