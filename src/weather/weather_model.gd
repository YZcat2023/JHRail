class_name WeatherModel
extends RefCounted
## 天气/时间模型（纯逻辑，可无头测试）。
## 8 种天气之间带过渡动画地演变；下雨/雷雨/雷暴会逐步把钢轨弄湿（降低黏着），
## 雪会逐步积雪；寒冷天气会结霜；雷雨/雷暴期间按各自强度的随机间隔触发闪电；
## 持续降雨还会在低洼/轨旁裸土上累积地面积水（standing_water，水洼），雨停后随光照与温度逐渐消退；
## 晴/多云/阴/雨/雷雨/雷暴/雪/雾 还会随昼夜改变光照。
## 手动调节（风/霜/雨/雪）：四个 *_manual 字段 >= 0 时覆盖自动天气预设，< 0 表示跟随自动。
## 随机雾事件：auto_weather 开启时按种子随机间隔产生一阵雾团（fog_burst），与预设无关。

enum Type { CLEAR, PARTLY_CLOUDY, OVERCAST, RAIN, THUNDER_RAIN, THUNDERSTORM, SNOW, FOG }
const TYPE_COUNT := 8
const TYPE_KEYS := ["clear", "partly_cloudy", "overcast", "rain", "thunder_rain", "thunderstorm", "snow", "fog"]
const TYPE_NAMES := ["晴", "多云", "阴", "雨", "雷雨", "雷暴", "雪", "雾"]

# 闪电触发间隔（秒，随机范围）：雷雨（中等雷电）比雷暴（强雷电）更稀疏
const LIGHTNING_INTERVAL_THUNDER_RAIN := Vector2(5.5, 13.0)
const LIGHTNING_INTERVAL_THUNDERSTORM := Vector2(2.2, 6.5)

const PROFILES := [
	{"cloud": 0.04, "rain": 0.0, "snow": 0.0, "fog": 0.0006, "vol_fog": 0.0004, "wind": 0.15, "sun": 1.00, "temp": 0.0, "wet": 0.0, "snow_cover": 0.0, "standing": 0.0},
	{"cloud": 0.34, "rain": 0.0, "snow": 0.0, "fog": 0.0009, "vol_fog": 0.0008, "wind": 0.25, "sun": 0.85, "temp": -1.0, "wet": 0.0, "snow_cover": 0.0, "standing": 0.0},
	{"cloud": 0.86, "rain": 0.0, "snow": 0.0, "fog": 0.0018, "vol_fog": 0.0025, "wind": 0.35, "sun": 0.42, "temp": -2.0, "wet": 0.0, "snow_cover": 0.0, "standing": 0.0},
	{"cloud": 0.95, "rain": 0.72, "snow": 0.0, "fog": 0.0038, "vol_fog": 0.0060, "wind": 0.55, "sun": 0.26, "temp": -4.0, "wet": 1.0, "snow_cover": 0.0, "standing": 0.62},
	{"cloud": 0.97, "rain": 0.86, "snow": 0.0, "fog": 0.0044, "vol_fog": 0.0072, "wind": 0.72, "sun": 0.21, "temp": -4.5, "wet": 1.0, "snow_cover": 0.0, "standing": 0.78},
	{"cloud": 1.00, "rain": 1.0, "snow": 0.0, "fog": 0.0052, "vol_fog": 0.0085, "wind": 0.95, "sun": 0.17, "temp": -5.0, "wet": 1.0, "snow_cover": 0.0, "standing": 0.95},
	{"cloud": 0.90, "rain": 0.0, "snow": 0.88, "fog": 0.0048, "vol_fog": 0.0070, "wind": 0.45, "sun": 0.40, "temp": -12.0, "wet": 0.3, "snow_cover": 1.0, "standing": 0.0},
	{"cloud": 0.62, "rain": 0.0, "snow": 0.0, "fog": 0.024, "vol_fog": 0.032, "wind": 0.10, "sun": 0.48, "temp": -2.0, "wet": 0.5, "snow_cover": 0.0, "standing": 0.0},
]
const PARAM_KEYS := ["cloud", "rain", "snow", "fog", "vol_fog", "wind", "sun", "temp", "wet", "snow_cover"]

# 积雪厚度档位（小 / 中 / 大）：只影响全局雪层参数，不改任何源模型。
const SNOW_THICKNESS_NAMES := ["小", "中", "大"]
const SNOW_THICKNESS_METERS := [0.05, 0.13, 0.26]

# --- 手动调节覆盖量（< 0 = 跟随自动天气）---
enum Season { SPRING, SUMMER, AUTUMN, WINTER }
var season := Season.SUMMER
const FOG_MAX := 0.040
var fog_manual := -1.0
var wind_manual: float = -1.0
var rain_manual: float = -1.0
var snow_manual: float = -1.0
var frost_manual: float = -1.0

var rng: RandomNumberGenerator
var current_type: int = Type.PARTLY_CLOUDY
var target_type: int = Type.PARTLY_CLOUDY
var blend: float = 1.0
var transition_duration: float = 10.0
var from_params: Dictionary = {}
var current: Dictionary = {}
var wetness: float = 0.0
var standing_water: float = 0.0   # 地面积水（水洼）水位 0..1：随持续降雨累积，雨停后按光照/温度消退
const PUDDLE_FILL_TIME := 16.0     # 满雨强下从 0 到饱和的大致时间（秒）
const PUDDLE_DRAIN_MIN := 55.0     # 晴天/白天蒸发最快时的排空时间（秒）
const PUDDLE_DRAIN_MAX := 190.0    # 阴天/夜间最慢时的排空时间（秒）
var snow_cover: float = 0.0
var snow_thickness_level: int = 1
var frost: float = 0.0
var flash: float = 0.0
var time_hours: float = 10.0
var time_scale: float = 0.012
var auto_weather: bool = true
var hold_timer: float = 150.0
var hold_min: float = 110.0
var hold_max: float = 210.0
var lightning_timer: float = 4.0
var lightning_count: int = 0
var transition_count: int = 0

# --- 随机雾事件（种子可复现）---
var fog_events_enabled: bool = true
var fog_event_timer: float = 90.0
var fog_event_min: float = 55.0
var fog_event_max: float = 150.0
var fog_event_count: int = 0
var fog_burst: float = 0.0

# --- 风向 ---
var wind_azimuth_deg: float = 62.0

func _init(p_seed: int = 1, start_hours: float = 10.0) -> void:
	rng = RandomNumberGenerator.new()
	rng.seed = p_seed
	fog_event_timer = rng.randf_range(fog_event_min, fog_event_max)
	set_time(start_hours)
	snap_to(Type.PARTLY_CLOUDY)

func profile(t: int) -> Dictionary:
	return PROFILES[clampi(t, 0, TYPE_COUNT - 1)]

func set_snow_thickness_level(level: int) -> void:
	snow_thickness_level = clampi(level, 0, 2)

func snow_thickness_m() -> float:
	return float(SNOW_THICKNESS_METERS[clampi(snow_thickness_level, 0, 2)])

func snow_thickness_name() -> String:
	return String(SNOW_THICKNESS_NAMES[clampi(snow_thickness_level, 0, 2)])

func wind_vector() -> Vector2:
	var a := deg_to_rad(wind_azimuth_deg)
	return Vector2(cos(a), sin(a))

func _auto_frost_target(rain_v: float, snow_v: float, temp_v: float) -> float:
	var cold := clampf(-temp_v / 10.0, 0.0, 1.0)
	var rain_bite := 1.0 - clampf(rain_v * 2.0, 0.0, 1.0)
	var snow_bite := 1.0 - clampf(snow_v, 0.0, 1.0) * 0.75
	return cold * rain_bite * snow_bite * 0.9

func snap_to(t: int) -> void:
	current_type = clampi(t, 0, TYPE_COUNT - 1)
	target_type = current_type
	blend = 1.0
	from_params = profile(current_type).duplicate()
	current = profile(current_type).duplicate()
	wetness = float(current["wet"])
	standing_water = clampf(float(current.get("standing", 0.0)), 0.0, 1.0)
	snow_cover = float(current["snow_cover"])
	frost = _auto_frost_target(float(current["rain"]), float(current["snow"]), float(current["temp"]))
	flash = 0.0
	var snap_interval := _storm_interval(current_type)
	if snap_interval != Vector2.ZERO:
		lightning_timer = rng.randf_range(snap_interval.x, snap_interval.y)

func force(t: int, immediate: bool = false) -> void:
	t = clampi(t, 0, TYPE_COUNT - 1)
	if immediate:
		snap_to(t)
		return
	if t == target_type and blend >= 1.0:
		return
	from_params = current.duplicate()
	target_type = t
	blend = 0.0
	transition_count += 1
	hold_timer = rng.randf_range(hold_min, hold_max) if auto_weather else hold_timer
	var force_interval := _storm_interval(t)
	if force_interval != Vector2.ZERO:
		lightning_timer = minf(lightning_timer, rng.randf_range(force_interval.x, force_interval.y))

func cycle(step: int) -> void:
	force(posmod(target_type + step, TYPE_COUNT), false)

func set_time(h: float) -> void:
	time_hours = fposmod(h, 24.0)

func set_manual(key: String, value: float) -> void:
	# key: wind / frost / rain / snow / fog；value < 0 表示恢复自动
	match key:
		"fog": fog_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)
		"wind": wind_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)
		"rain": rain_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)
		"snow": snow_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)
		"frost": frost_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)

func manual_value(key: String) -> float:
	match key:
		"fog": return fog_manual
		"wind": return wind_manual
		"rain": return rain_manual
		"snow": return snow_manual
		"frost": return frost_manual
	return -1.0

func clear_manual() -> void:
	fog_manual = -1.0
	wind_manual = -1.0
	rain_manual = -1.0
	snow_manual = -1.0
	frost_manual = -1.0

func manual_active() -> Array:
	var out: Array = []
	if fog_manual >= 0.0: out.append("雾")
	if wind_manual >= 0.0: out.append("风")
	if frost_manual >= 0.0: out.append("霜")
	if rain_manual >= 0.0: out.append("雨")
	if snow_manual >= 0.0: out.append("雪")
	return out

func trigger_fog_event(strength: float = 0.8) -> void:
	fog_burst = maxf(fog_burst, clampf(strength, 0.0, 1.0))
	fog_event_count += 1

func update(dt: float) -> void:
	if dt <= 0.0:
		return
	if time_scale != 0.0:
		set_time(time_hours + time_scale * dt)
	if blend < 1.0:
		blend = minf(blend + dt / maxf(transition_duration, 0.01), 1.0)
		var to := profile(target_type)
		var k := blend * blend * (3.0 - 2.0 * blend)
		for key in PARAM_KEYS:
			current[key] = lerpf(float(from_params.get(key, 0.0)), float(to[key]), k)
		if blend >= 1.0:
			current_type = target_type
	else:
		var to_full := profile(target_type)
		for key in PARAM_KEYS:
			current[key] = float(to_full[key])

	# --- 随机雾事件（与天气预设独立的一阵雾团）---
	if auto_weather and fog_events_enabled:
		fog_event_timer -= dt
		if fog_event_timer <= 0.0:
			trigger_fog_event(rng.randf_range(0.55, 1.0))
			fog_event_timer = rng.randf_range(fog_event_min, fog_event_max)
	if fog_burst > 0.0:
		fog_burst = maxf(fog_burst - dt / 28.0, 0.0)
	if fog_burst > 0.0001:
		current["fog"] = float(current["fog"]) + fog_burst * 0.016
		current["vol_fog"] = float(current["vol_fog"]) + fog_burst * 0.022

	# --- 手动覆盖风 / 雨 / 雪（拖动滑杆立即生效；恢复自动后回到预设过渡值）---
	if fog_manual >= 0.0:
		current["fog"] = fog_manual * FOG_MAX
		current["vol_fog"] = fog_manual * FOG_MAX * 4.0 / 3.0
	if wind_manual >= 0.0:
		current["wind"] = clampf(wind_manual, 0.0, 1.0)
	if rain_manual >= 0.0:
		current["rain"] = clampf(rain_manual, 0.0, 1.0)
	if snow_manual >= 0.0:
		current["snow"] = clampf(snow_manual, 0.0, 1.0)

	# --- 湿轨 / 积雪 / 霜 累积与消退 ---
	var rain_now := float(current.get("rain", 0.0))
	var snow_now := float(current.get("snow", 0.0))
	var temp_now := float(current.get("temp", 0.0))
	var wet_target: float = float(profile(target_type)["wet"])
	if rain_manual >= 0.0:
		wet_target = maxf(wet_target, clampf(rain_manual * 1.25, 0.0, 1.0))
	if wet_target > wetness:
		wetness = minf(wetness + dt / 22.0, wet_target)
	else:
		wetness = maxf(wetness - dt / 150.0, wet_target)
	# --- 地面积水（水洼）：持续降雨先在低洼/轨旁裸土汇水，雨停后按阳光与温度缓慢蒸发 ---
	var puddle_rain := clampf(rain_now * clampf(1.0 - clampf(snow_now, 0.0, 1.0) * 1.1, 0.0, 1.0), 0.0, 1.0)
	var puddle_target := clampf((puddle_rain - 0.06) / 0.78, 0.0, 1.0)
	if puddle_target > standing_water:
		standing_water = minf(standing_water + dt * (0.30 + 0.75 * puddle_target) / PUDDLE_FILL_TIME, puddle_target)
		standing_water = clampf(standing_water, 0.0, 1.0)
	else:
		var cloud_now := clampf(float(current.get("cloud", 0.0)), 0.0, 1.0)
		var sun_dry := clampf(daylight(time_hours) * (1.0 - cloud_now * 0.72), 0.0, 1.0)
		var warmth := clampf((temp_now + 20.0 + 5.0) / 30.0, 0.0, 1.0)
		var drain_time := lerpf(PUDDLE_DRAIN_MAX, PUDDLE_DRAIN_MIN, clampf(sun_dry * (0.55 + 0.45 * warmth), 0.0, 1.0))
		standing_water = maxf(standing_water - dt / drain_time, puddle_target)
		standing_water = clampf(standing_water, 0.0, 1.0)
	var snow_target: float = float(profile(target_type)["snow_cover"])
	if snow_manual >= 0.0:
		snow_target = maxf(snow_target, clampf(snow_manual * 1.15, 0.0, 1.0))
	if snow_target > snow_cover:
		snow_cover = minf(snow_cover + dt / 35.0, snow_target)
	else:
		snow_cover = maxf(snow_cover - dt / 240.0, snow_target)
	var frost_target := _auto_frost_target(rain_now, snow_now, temp_now)
	if frost_manual >= 0.0:
		frost = move_toward(frost, clampf(frost_manual, 0.0, 1.0), dt * 0.55)
	elif frost_target > frost:
		frost = minf(frost + dt / 26.0, frost_target)
	else:
		frost = maxf(frost - dt / 16.0, frost_target)

	if flash > 0.0:
		flash = maxf(flash - dt * 4.2, 0.0)
	var storm_interval := Vector2.ZERO
	if target_type == Type.THUNDER_RAIN and (blend > 0.35 or current_type == Type.THUNDER_RAIN):
		storm_interval = LIGHTNING_INTERVAL_THUNDER_RAIN
	elif target_type == Type.THUNDERSTORM and (blend > 0.35 or current_type == Type.THUNDERSTORM):
		storm_interval = LIGHTNING_INTERVAL_THUNDERSTORM
	if storm_interval != Vector2.ZERO:
		lightning_timer -= dt
		if lightning_timer <= 0.0:
			lightning_timer = rng.randf_range(storm_interval.x, storm_interval.y)
			trigger_lightning()
	else:
		lightning_timer = maxf(lightning_timer, 1.5)
	if auto_weather:
		hold_timer -= dt
		if hold_timer <= 0.0:
			var nxt := _pick_next_type()
			force(nxt, false)
			hold_timer = rng.randf_range(hold_min, hold_max)

func trigger_lightning() -> void:
	flash = 1.0
	lightning_count += 1

func _storm_interval(t: int) -> Vector2:
	if t == Type.THUNDER_RAIN:
		return LIGHTNING_INTERVAL_THUNDER_RAIN
	if t == Type.THUNDERSTORM:
		return LIGHTNING_INTERVAL_THUNDERSTORM
	return Vector2.ZERO

func _pick_next_type() -> int:
	var base := target_type
	var options: Array = []
	match base:
		Type.CLEAR: options = [Type.PARTLY_CLOUDY, Type.PARTLY_CLOUDY, Type.OVERCAST, Type.FOG, Type.RAIN]
		Type.PARTLY_CLOUDY: options = [Type.CLEAR, Type.CLEAR, Type.OVERCAST, Type.RAIN, Type.FOG]
		Type.OVERCAST: options = [Type.PARTLY_CLOUDY, Type.RAIN, Type.RAIN, Type.THUNDER_RAIN, Type.THUNDERSTORM, Type.SNOW, Type.FOG, Type.CLEAR]
		Type.RAIN: options = [Type.OVERCAST, Type.THUNDER_RAIN, Type.CLEAR, Type.PARTLY_CLOUDY, Type.FOG]
		Type.THUNDER_RAIN: options = [Type.RAIN, Type.THUNDERSTORM, Type.OVERCAST, Type.PARTLY_CLOUDY]
		Type.THUNDERSTORM: options = [Type.THUNDER_RAIN, Type.RAIN, Type.OVERCAST, Type.PARTLY_CLOUDY]
		Type.SNOW: options = [Type.OVERCAST, Type.OVERCAST, Type.PARTLY_CLOUDY, Type.FOG]
		Type.FOG: options = [Type.CLEAR, Type.PARTLY_CLOUDY, Type.OVERCAST, Type.RAIN]
		_: options = [Type.PARTLY_CLOUDY]
	var pick: int = options[rng.randi() % options.size()]
	if pick == target_type:
		pick = Type.PARTLY_CLOUDY if base != Type.PARTLY_CLOUDY else Type.CLEAR
	return pick

func sun_elevation_deg(hour: float) -> float:
	return 62.0 * sin((hour - 6.0) / 12.0 * PI)

func sun_direction(hour: float) -> Vector3:
	var elev := deg_to_rad(sun_elevation_deg(hour))
	var frac := (hour - 6.0) / 12.0
	var az := frac * PI
	var horiz := Vector3(cos(az), 0.0, sin(az) * 0.35 + 0.25).normalized()
	return (horiz * cos(elev) + Vector3.UP * sin(elev)).normalized()

func daylight(hour: float) -> float:
	return clampf(sin((hour - 6.0) / 12.0 * PI) * 1.6, 0.0, 1.0)

func type_name(t: int = -1) -> String:
	var idx := target_type if t < 0 else clampi(t, 0, TYPE_COUNT - 1)
	return TYPE_NAMES[idx]

func snapshot() -> Dictionary:
	return {
		"type": target_type, "current_type": current_type, "name": TYPE_NAMES[target_type],
		"blend": blend, "cloud": float(current.get("cloud", 0.0)), "rain": float(current.get("rain", 0.0)),
		"snow": float(current.get("snow", 0.0)), "fog": float(current.get("fog", 0.0)), "wind": float(current.get("wind", 0.0)),
		"sun": float(current.get("sun", 1.0)), "temp": float(current.get("temp", 0.0)),
		"wetness": wetness, "standing_water": standing_water, "snow_cover": snow_cover, "snow_thickness_level": snow_thickness_level, "snow_thickness_m": snow_thickness_m(), "frost": frost, "flash": flash, "time_hours": time_hours,
		"fog_burst": fog_burst, "fog_event_count": fog_event_count, "wind_azimuth_deg": wind_azimuth_deg,
		"season": season, "fog_manual": fog_manual >= 0.0,
		"wind_manual": wind_manual >= 0.0, "rain_manual": rain_manual >= 0.0,
		"snow_manual": snow_manual >= 0.0, "frost_manual": frost_manual >= 0.0,
	}