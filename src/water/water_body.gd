class_name WaterBody
extends RefCounted
## 水系基类：湖泊和河流共同拥有水位、浑浊度与风浪/拍岸指标。
## 风浪指标是纯逻辑，可无头测试，也供着色器和水系面板读取。

const GRAVITY := 9.81
const TURBIDITY_MIN := 0.0
const TURBIDITY_MAX := 1.0
const FLOW_SPEED_MIN := 0.0
const FLOW_SPEED_MAX := 8.0
const CALM_WAVE_FLOOR_M := 0.010

var id: StringName = &""
var display_name := ""
var water_level_m := 0.0
var turbidity: float = 0.18
var center_xz := Vector2.ZERO
var basin_radius_m: float = 20.0
var level_min_m: float = -3.0
var level_max_m: float = 0.0
var mean_depth_m: float = 1.0
var open_water_ratio: float = 0.6
var _flow_speed_mps: float = 0.0

func _init(p_id: StringName = &"", p_name: String = "") -> void:
	id = p_id
	display_name = p_name

func kind_id() -> String:
	return "water"

func kind_label() -> String:
	return "水体"

func supports_flow() -> bool:
	return false

func is_flow_unlocked() -> bool:
	return false

func flow_speed_mps() -> float:
	return _flow_speed_mps if is_flow_unlocked() else 0.0

func set_flow_speed(_value: float) -> bool:
	return false

func set_turbidity(value: float) -> void:
	turbidity = clampf(value, TURBIDITY_MIN, TURBIDITY_MAX)

func turbidity_label() -> String:
	return "%d%%" % int(round(turbidity * 100.0))

func set_water_level(value: float) -> void:
	level_min_m = minf(level_min_m, level_max_m)
	water_level_m = clampf(value, level_min_m, level_max_m)

func water_level_normalized() -> float:
	var span := maxf(level_max_m - level_min_m, 0.001)
	return clampf((water_level_m - level_min_m) / span, 0.0, 1.0)

func fetch_length_m() -> float:
	return maxf(basin_radius_m * 2.0 * clampf(open_water_ratio, 0.15, 1.0), 4.0)

## 风级(0..1) → 风速(m/s)。与 WeatherModel 的 wind 0..1 直接兼容。
static func wind_to_speed_mps(wind01: float) -> float:
	var w := clampf(wind01, 0.0, 1.0)
	return 0.6 + 17.2 * pow(w, 1.35)

func _wind_shore_gain() -> float:
	# 基准岸坡 0.12：岸越缓，拍岸带宽、爬高越低；越陡，拍岸幅度越大。
	return 1.0

func _apply_common_wind_metrics(wind01: float, wind_dir: Vector2, fetch_m: float, depth_m: float) -> Dictionary:
	var w := clampf(wind01, 0.0, 1.0)
	var u := wind_to_speed_mps(w)
	var dir := wind_dir.normalized() if wind_dir.length_squared() > 1e-8 else Vector2(1.0, 0.0)
	var d := maxf(depth_m, 0.05)
	var fetch_k := clampf(sqrt(maxf(fetch_m, 4.0) / 40.0), 0.35, 1.8)
	var depth_k := 1.0 - exp(-d / 0.45)
	var h_wind := clampf(0.0048 * pow(maxf(u, 0.1), 1.25) * fetch_k * depth_k, CALM_WAVE_FLOOR_M, 0.70)
	var wavelength := clampf(1.1 + 0.72 * pow(maxf(u, 0.1), 1.2) * fetch_k, 1.1, 24.0)
	var celerity := sqrt(GRAVITY * wavelength / TAU)
	celerity = minf(celerity, sqrt(GRAVITY * d))
	var wind_hz := celerity / wavelength
	var shore_k := _wind_shore_gain()
	var bank_amp := h_wind * shore_k
	var bank_speed := 0.42 * celerity + 0.10 * u * fetch_k
	var sparkle_v := clampf(0.12 + 0.86 * w * (0.55 + 0.45 * clampf(u / 12.0, 0.0, 1.0)), 0.0, 1.0)
	return {
		"kind": kind_id(), "wind01": w, "wind_mps": u, "wind_dir": dir,
		"wave_height_m": h_wind, "wavelength_m": wavelength,
		"wind_bank_speed_mps": bank_speed, "wind_bank_hz": wind_hz,
		"shore_gain": shore_k, "sparkle": sparkle_v,
		"flow_speed_mps": 0.0, "flow_intensity": 0.0, "flow_wave_height_m": 0.0,
		"bank_impact_speed_mps": bank_speed, "bank_impact_hz": wind_hz,
		"bank_amplitude_m": bank_amp, "fetch_m": fetch_m, "mean_depth_m": d,
	}

func metrics(wind01: float, wind_dir: Vector2, fetch_m: float = -1.0, depth_m: float = -1.0) -> Dictionary:
	var f := fetch_length_m() if fetch_m < 0.0 else fetch_m
	var d := maxf(mean_depth_m, 0.05) if depth_m < 0.0 else depth_m
	return _apply_common_wind_metrics(wind01, wind_dir, f, d)