class_name WeatherModel
extends RefCounted
## 天气/时间模型（纯逻辑，可无头测试）。
## 8 种天气之间带过渡动画地演变；下雨/雷雨/雷暴会逐步把钢轨弄湿（降低黏着），
## 雪会逐步积雪；寒冷天气会结霜；雷雨/雷暴期间按各自强度的随机间隔触发闪电；
## 持续降雨还会在低洼/轨旁露土上累积地面积水（standing_water，水洼），雨停后随光照与温度逐渐消退；
## 晴/多云/阴/雨/雷雨/雷暴/雪/雾 还会随昼夜改变光照。
## 手动调节（风/霜/雨/雪）：四个 *_manual 字段 >= 0 时覆盖自动天气预设，< 0 表示跟随自动。
## 随机雾事件：auto_weather 开启时按种子随机间隔产生一阵雾团（fog_burst），与预设无关。

## 只让渲染层重抽云场，不推进天气模型或改变手动覆盖。
signal cloud_shuffle_requested
signal horizon_crossed(sun_height: float)
var _above_horizon := true

enum Type { CLEAR, PARTLY_CLOUDY, OVERCAST, RAIN, THUNDER_RAIN, THUNDERSTORM, SNOW, FOG }
const TYPE_COUNT := 8
const TYPE_KEYS := ["clear", "partly_cloudy", "overcast", "rain", "thunder_rain", "thunderstorm", "snow", "fog"]
const TYPE_NAMES := ["晴", "多云", "阴", "雨", "雷雨", "雷暴", "雪", "雾"]

# 闪电触发间隔（秒，随机范围）：雷雨（中等雷电）比雷暴（强雷电）更稀疏
const LIGHTNING_INTERVAL_THUNDER_RAIN := Vector2(5.5, 13.0)
const LIGHTNING_INTERVAL_THUNDERSTORM := Vector2(2.2, 6.5)

const PROFILES := [
	{"cloud": 0.04, "rain": 0.0, "snow": 0.0, "fog": 0.0006, "vol_fog": 0.0004, "wind": 0.15, "sun": 1.00, "temp": 18.0, "wet": 0.0, "snow_cover": 0.0, "standing": 0.0},
	{"cloud": 0.34, "rain": 0.0, "snow": 0.0, "fog": 0.0009, "vol_fog": 0.0008, "wind": 0.25, "sun": 0.85, "temp": 15.0, "wet": 0.0, "snow_cover": 0.0, "standing": 0.0},
	{"cloud": 0.86, "rain": 0.0, "snow": 0.0, "fog": 0.0018, "vol_fog": 0.0025, "wind": 0.35, "sun": 0.42, "temp": 12.0, "wet": 0.0, "snow_cover": 0.0, "standing": 0.0},
	{"cloud": 0.95, "rain": 0.72, "snow": 0.0, "fog": 0.0038, "vol_fog": 0.0060, "wind": 0.55, "sun": 0.26, "temp": 8.0, "wet": 1.0, "snow_cover": 0.0, "standing": 0.62},
	{"cloud": 0.97, "rain": 0.86, "snow": 0.0, "fog": 0.0044, "vol_fog": 0.0072, "wind": 0.72, "sun": 0.21, "temp": 7.0, "wet": 1.0, "snow_cover": 0.0, "standing": 0.78},
	{"cloud": 1.00, "rain": 1.0, "snow": 0.0, "fog": 0.0052, "vol_fog": 0.0085, "wind": 0.95, "sun": 0.17, "temp": 6.0, "wet": 1.0, "snow_cover": 0.0, "standing": 0.95},
	{"cloud": 0.90, "rain": 0.0, "snow": 0.88, "fog": 0.0048, "vol_fog": 0.0070, "wind": 0.45, "sun": 0.40, "temp": -5.0, "wet": 0.3, "snow_cover": 1.0, "standing": 0.0},
	# 雾天不再禁用降雪：冬季的雾可与雪叠加（雾 0.024 + 中雪 + 积雪 0.85）；非冬季在 update 中自动禁雪。
	{"cloud": 0.66, "rain": 0.0, "snow": 0.60, "fog": 0.024, "vol_fog": 0.032, "wind": 0.25, "sun": 0.42, "temp": 4.0, "wet": 0.3, "snow_cover": 0.85, "standing": 0.0},
]
const PARAM_KEYS := ["cloud", "rain", "snow", "fog", "vol_fog", "wind", "sun", "temp", "wet", "snow_cover"]

# 积雪厚度档位（小 / 中 / 大）：只影响全局雪层参数，不改任何源模型。
const SNOW_THICKNESS_NAMES := ["小", "中", "大"]
const SNOW_THICKNESS_METERS := [0.05, 0.13, 0.26]
const SNOW_THICKNESS_MIN_M := 0.05
const SNOW_THICKNESS_MAX_M := 0.26

# --- 手动调节覆盖量（< 0 = 跟随自动天气；温度用 NAN 表示自动）---
enum Season { SPRING, SUMMER, AUTUMN, WINTER }
const SEASON_NAMES := ["春季", "夏季", "秋季", "冬季"]
const Calendar := preload("res://src/weather/route_calendar.gd")
const Phenology := preload("res://src/weather/phenology.gd")
var calendar := Calendar.new()
var month := 7
var season := Season.SUMMER
const FOG_MAX := 0.040
const TEMP_MIN := -20.0
const TEMP_MAX := 40.0
var fog_manual := -1.0
var wind_manual: float = -1.0
var rain_manual: float = -1.0
var snow_manual: float = -1.0
var frost_manual: float = -1.0
var cloud_manual: float = -1.0
var temp_manual: float = NAN
var standing_water_manual: float = -1.0
var snow_cover_manual: float = -1.0

var rng: RandomNumberGenerator
var current_type: int = Type.PARTLY_CLOUDY
var target_type: int = Type.PARTLY_CLOUDY
var blend: float = 1.0
var transition_duration: float = 10.0
## 用户主动切换天气（数字键 1–8 / 方括号循环 / 面板预设）的过渡时长，
## 以及湿轨 / 水洼 / 积雪 / 霜等二次状态的快进收尾：保留平滑动画，但全部在几秒内落定。
const USER_TRANSITION_SECONDS := 4.5
const USER_SETTLE_SECONDS := 9.0
const USER_SETTLE_RATE := 0.30
const MANUAL_SETTLE_SECONDS := 12.0
var fast_settle_time: float = 0.0
var fast_settle_rate: float = 0.0
var _user_transition: bool = false
var from_params: Dictionary = {}
var current: Dictionary = {}
var wetness: float = 0.0
var standing_water: float = 0.0   # 地面积水（水洼）水位 0..1：随持续降雨累积，雨停后按光照/温度消退
const PUDDLE_FILL_TIME := 16.0     # 满雨强下从 0 到饱和的大致时间（秒）
const PUDDLE_DRAIN_MIN := 55.0     # 晴天/白天蒸发最快时的排空时间（秒）
const PUDDLE_DRAIN_MAX := 190.0    # 阴天/夜间最慢时的排空时间（秒）
var snow_cover: float = 0.0
var snow_thickness_level: int = 1
var snow_thickness_meters: float = 0.13
var frost: float = 0.0
var flash: float = 0.0
var time_hours: float = 10.0
var day_index := 0 # 只在模拟时钟跨日时递增；面板拖动时刻不重抽朝晚霞。
var time_scale: float = 1.0 / 3600.0
var auto_weather: bool = false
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

# 负值为正常天气；片尾停在中雪，等下一次 G 重播或手动接管。
const DEMO_END := 40.0
var _demo_time := -1.0

func toggle_season_demo() -> void:
	if _demo_time >= 0.0 and _demo_time < DEMO_END:
		_release_demo()
		return
	clear_manual()
	set_season(Season.SPRING)
	force(Type.PARTLY_CLOUDY, true)
	fog_burst = 0.0
	_demo_time = 0.0
	_sample_season_demo()

func _release_demo() -> void:
	if _demo_time < 0.0:
		return
	_demo_time = -1.0
	# 从当前画面回到该档预设，不硬切降水，也不残留手动覆盖。
	from_params = current.duplicate()
	blend = 0.0
	_user_transition = true

func _sample_season_demo() -> void:
	var t := _demo_time
	# 夏雨先增强、保持峰值两秒，再在秋季开始前收干。积水退得稍慢。
	var rain := (0.12 * smoothstep(8.0, 8.5, t) + 0.88 * smoothstep(8.5, 16.0, t)) * (1.0 - smoothstep(18.0, 20.0, t))
	var freeze := smoothstep(24.0, 28.0, t)
	var snow := 0.12 * smoothstep(28.0, 28.5, t) + 0.38 * smoothstep(28.5, 35.0, t)
	var winter := smoothstep(25.0, 31.0, t)
	if t < 8.0:
		season = Season.SPRING
		target_type = Type.PARTLY_CLOUDY
	elif t < 20.0:
		season = Season.SUMMER
		target_type = Type.RAIN
	elif t < 28.0:
		season = Season.AUTUMN
		target_type = Type.PARTLY_CLOUDY
	else:
		season = Season.WINTER
		target_type = Type.SNOW
	month = calendar.month_for(season)
	current_type = target_type
	var base := profile(Type.PARTLY_CLOUDY)
	var target := profile(Type.SNOW if t >= 20.0 else Type.RAIN)
	var mix_k := maxf(rain, winter)
	for key in PARAM_KEYS:
		current[key] = lerpf(float(base[key]), float(target[key]), mix_k)
	current["rain"] = rain
	current["snow"] = snow
	current["cloud"] = maxf(rain, float(current["cloud"]))
	if season == Season.AUTUMN:
		current["temp"] = lerpf(15.0, 2.0, smoothstep(21.0, 27.0, t))
	wetness = smoothstep(8.0, 15.0, t) * (1.0 - smoothstep(18.0, 23.0, t))
	standing_water = smoothstep(10.0, 18.0, t) * (1.0 - smoothstep(18.0, 23.0, t))
	frost = 0.16 * freeze * (1.0 - smoothstep(30.0, 36.0, t))
	# 雪量与厚度分开：先铺开薄雪，再由小档 5 cm 增至中档 13 cm。
	snow_cover = smoothstep(28.5, 35.0, t)
	current["wet"] = wetness
	current["standing"] = standing_water
	current["snow_cover"] = snow_cover
	if is_winter():
		snow_thickness_meters = lerpf(SNOW_THICKNESS_METERS[0], SNOW_THICKNESS_METERS[1], smoothstep(32.0, DEMO_END, t))
		snow_thickness_level = snow_thickness_level_from_m(snow_thickness_meters)

func _init(p_seed: int = 1, start_hours: float = 10.0) -> void:
	rng = RandomNumberGenerator.new()
	rng.seed = p_seed
	fog_event_timer = rng.randf_range(fog_event_min, fog_event_max)
	set_time(start_hours)
	snap_to(Type.PARTLY_CLOUDY)

func profile(t: int) -> Dictionary:
	return PROFILES[clampi(t, 0, TYPE_COUNT - 1)]

func set_snow_thickness_level(level: int) -> void:
	_release_demo()
	snow_thickness_level = clampi(level, 0, 2)
	snow_thickness_meters = float(SNOW_THICKNESS_METERS[snow_thickness_level])

func set_snow_thickness_m(m: float) -> void:
	_release_demo()
	snow_thickness_meters = clampf(m, SNOW_THICKNESS_MIN_M, SNOW_THICKNESS_MAX_M)
	snow_thickness_level = snow_thickness_level_from_m(snow_thickness_meters)

## 独立设置地表积雪覆盖 0..1；<0 恢复随天气自动。与降雪天气(snow_manual/weather_type)解耦。
func set_snow_cover(v: float) -> void:
	_release_demo()
	if v < 0.0:
		snow_cover_manual = -1.0
		return
	snow_cover_manual = clampf(v, 0.0, 1.0)
	snow_cover = snow_cover_manual

func snow_thickness_m() -> float:
	return snow_thickness_meters

func snow_thickness_level_from_m(m: float) -> int:
	if m < 0.09:
		return 0
	if m < 0.195:
		return 1
	return 2

func snow_thickness_name() -> String:
	return String(SNOW_THICKNESS_NAMES[snow_thickness_level_from_m(snow_thickness_meters)])

func set_season(s: int) -> void:
	set_month(calendar.month_for(s))

func set_calendar(location: Calendar) -> void:
	calendar = location
	set_month(month)

func set_month(value: int) -> void:
	_release_demo()
	month = clampi(value, 1, 12)
	season = calendar.season_at(month)
	_sync_horizon()
	if not is_winter():
		# 非冬季禁止降雪与积雪：清掉手动积雪覆盖，避免切到夏季后屋顶仍白。
		snow_cover_manual = -1.0
		snow_cover = 0.0
		if current.has("snow"):
			current["snow"] = 0.0
		if target_type == Type.SNOW or current_type == Type.SNOW:
			force(Type.OVERCAST, false, false)

func is_winter() -> bool:
	return season == Season.WINTER

## 当前月份的物候权重（x=秋，y=冬，0..1）：草地、树、地表都按它取色，
## 不再用「季节枚举」二值切换 —— 8 月先零星见黄，9 月黄绿夹杂。
func phenology() -> Vector2:
	return Phenology.weights(float(month), calendar)

## 非冬季不降雪：选中「雪」预设时退回阴天，避免 HUD 显示雪却不下雪。
func _season_adjusted_type(t: int) -> int:
	if t == Type.SNOW and not is_winter():
		return Type.OVERCAST
	return t

## 季节自动温度（°C）：春季基准，夏季 +5，秋季 -4，冬季压到 0°C 以下（保证冬季自动温度 < 0）。
func season_temp_c(raw_temp: float) -> float:
	match season:
		Season.SPRING:
			return raw_temp
		Season.SUMMER:
			return raw_temp + 5.0
		Season.AUTUMN:
			return raw_temp - 4.0
		Season.WINTER:
			return minf(raw_temp - 10.0, -3.0)
	return raw_temp

func effective_temp() -> float:
	if not is_nan(temp_manual):
		return temp_manual
	return season_temp_c(float(current.get("temp", 0.0)))

func wind_vector() -> Vector2:
	var a := deg_to_rad(wind_azimuth_deg)
	return Vector2(cos(a), sin(a))

func _auto_frost_target(rain_v: float, snow_v: float, temp_v: float) -> float:
	var cold := clampf(-temp_v / 10.0, 0.0, 1.0)
	var rain_bite := 1.0 - clampf(rain_v * 2.0, 0.0, 1.0)
	var snow_bite := 1.0 - clampf(snow_v, 0.0, 1.0) * 0.75
	return cold * rain_bite * snow_bite * 0.9

## 自动结霜：0°C 以下降水不再形成积水，而是直接结霜（温度越低结霜越重）。
func _auto_frost(rain_v: float, snow_v: float, temp_v: float) -> float:
	var f := _auto_frost_target(rain_v, snow_v, temp_v)
	if temp_v < 0.0:
		f = maxf(f, clampf(-temp_v / 8.0, 0.0, 1.0) * (1.0 - clampf(snow_v, 0.0, 1.0) * 0.75))
	return f

func snap_to(t: int) -> void:
	_release_demo()
	current_type = _season_adjusted_type(clampi(t, 0, TYPE_COUNT - 1))
	target_type = current_type
	blend = 1.0
	from_params = profile(current_type).duplicate()
	current = profile(current_type).duplicate()
	wetness = float(current["wet"])
	standing_water = clampf(float(current.get("standing", 0.0)), 0.0, 1.0)
	snow_cover = float(current["snow_cover"])
	if not is_winter():
		current["snow"] = 0.0
		if snow_cover_manual < 0.0:
			snow_cover = 0.0
	frost = _auto_frost(float(current["rain"]), float(current["snow"]), effective_temp())
	flash = 0.0
	var snap_interval := _storm_interval(current_type)
	if snap_interval != Vector2.ZERO:
		lightning_timer = rng.randf_range(snap_interval.x, snap_interval.y)

func _start_fast_settle(seconds: float, rate: float) -> void:
	fast_settle_time = maxf(seconds, 0.0)
	fast_settle_rate = maxf(rate, 0.0)

func _has_weather_override() -> bool:
	return fog_manual >= 0.0 or rain_manual >= 0.0 or snow_manual >= 0.0 or frost_manual >= 0.0 or cloud_manual >= 0.0 or standing_water_manual >= 0.0

func _clear_weather_overrides() -> void:
	# 保留手动温度与风速（与“晴/雨/雪”预设不冲突），只清掉会压住目标天气的降水/云/雾/霜/积水覆盖。
	fog_manual = -1.0
	rain_manual = -1.0
	snow_manual = -1.0
	frost_manual = -1.0
	cloud_manual = -1.0
	standing_water_manual = -1.0

func force(t: int, immediate: bool = false, user_switch: bool = false) -> void:
	_release_demo()
	t = _season_adjusted_type(clampi(t, 0, TYPE_COUNT - 1))
	if immediate:
		if user_switch:
			_clear_weather_overrides()
		snap_to(t)
		_user_transition = false
		fast_settle_time = 0.0
		fast_settle_rate = 0.0
		return
	var had_override := false
	if user_switch:
		had_override = _has_weather_override()
		_clear_weather_overrides()
	if t == target_type and blend >= 1.0 and not had_override:
		return
	from_params = current.duplicate()
	target_type = t
	blend = 0.0
	_user_transition = user_switch
	if user_switch:
		_start_fast_settle(USER_SETTLE_SECONDS, USER_SETTLE_RATE)
	transition_count += 1
	hold_timer = rng.randf_range(hold_min, hold_max) if auto_weather else hold_timer
	var force_interval := _storm_interval(t)
	if force_interval != Vector2.ZERO:
		lightning_timer = minf(lightning_timer, rng.randf_range(force_interval.x, force_interval.y))

func cycle(step: int) -> void:
	force(posmod(target_type + step, TYPE_COUNT), false, true)

func set_time(h: float) -> void:
	time_hours = fposmod(h, 24.0)
	_sync_horizon()

func _sync_horizon() -> void:
	var height := sun_direction(time_hours).y
	if _above_horizon != (height>=0.):
		_above_horizon = height>=0.
		horizon_crossed.emit(height)

func set_manual(key: String, value: float) -> void:
	_release_demo()
	# key: cloud / temp / fog / wind / frost / rain / snow / standing_water
	# 除温度外 value < 0 表示恢复自动；温度直接传摄氏度（NAN 或 < -900 表示恢复自动）。
	# 手动调整后让湿轨/水洼/积雪/霜等二次状态也进入“限时收尾”，避免调晴后还阴着/湿着很久。
	# 降雪量滑杆不触发快速收尾：雪停后已有积雪按原来的慢速融化，期间可继续独立调整积雪厚度。
	if key != "snow":
		_start_fast_settle(MANUAL_SETTLE_SECONDS, 1.0 / MANUAL_SETTLE_SECONDS)
	match key:
		"fog": fog_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)
		"wind": wind_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)
		"rain":
			rain_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)
			if cloud_manual >= 0.0 and rain_manual >= 0.0:
				cloud_manual = maxf(cloud_manual, rain_manual)
		"snow":
			snow_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)
			if cloud_manual >= 0.0 and snow_manual >= 0.0 and is_winter():
				cloud_manual = maxf(cloud_manual, snow_manual)
		"frost": frost_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)
		"cloud": cloud_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)
		"standing_water": standing_water_manual = -1.0 if value < 0.0 else clampf(value, 0.0, 1.0)
		"temp":
			temp_manual = NAN if is_nan(value) or value < -900.0 else clampf(value, TEMP_MIN, TEMP_MAX)

func manual_value(key: String) -> float:
	match key:
		"fog": return fog_manual
		"wind": return wind_manual
		"rain": return rain_manual
		"snow": return snow_manual
		"frost": return frost_manual
		"cloud": return cloud_manual
		"standing_water": return standing_water_manual
		"temp": return temp_manual if not is_nan(temp_manual) else -999.0
	return -1.0

func is_manual(key: String) -> bool:
	if key == "temp":
		return not is_nan(temp_manual)
	return manual_value(key) >= 0.0

func clear_manual_key(key: String) -> void:
	_release_demo()
	_start_fast_settle(MANUAL_SETTLE_SECONDS, 1.0 / MANUAL_SETTLE_SECONDS)
	match key:
		"fog": fog_manual = -1.0
		"wind": wind_manual = -1.0
		"rain": rain_manual = -1.0
		"snow": snow_manual = -1.0
		"frost": frost_manual = -1.0
		"cloud": cloud_manual = -1.0
		"temp": temp_manual = NAN
		"standing_water": standing_water_manual = -1.0

func clear_manual() -> void:
	_release_demo()
	_start_fast_settle(MANUAL_SETTLE_SECONDS, 1.0 / MANUAL_SETTLE_SECONDS)
	fog_manual = -1.0
	wind_manual = -1.0
	rain_manual = -1.0
	snow_manual = -1.0
	frost_manual = -1.0
	cloud_manual = -1.0
	temp_manual = NAN
	standing_water_manual = -1.0
	snow_cover_manual = -1.0

func manual_active() -> Array:
	var out: Array = []
	if fog_manual >= 0.0: out.append("雾")
	if wind_manual >= 0.0: out.append("风")
	if frost_manual >= 0.0: out.append("霜")
	if cloud_manual >= 0.0: out.append("云")
	if not is_nan(temp_manual): out.append("温")
	if rain_manual >= 0.0: out.append("雨")
	if snow_manual >= 0.0: out.append("雪")
	if standing_water_manual >= 0.0: out.append("积水")
	if snow_cover_manual >= 0.0: out.append("积雪")
	return out

func trigger_fog_event(strength: float = 0.8) -> void:
	fog_burst = maxf(fog_burst, clampf(strength, 0.0, 1.0))
	fog_event_count += 1

func blend_seconds() -> float:
	return USER_TRANSITION_SECONDS if _user_transition else transition_duration

func update(dt: float) -> void:
	if dt <= 0.0:
		return
	if time_scale != 0.0:
		var clock := time_hours + time_scale * dt
		day_index += floori(clock / 24.0)
		set_time(clock)
	if _demo_time >= 0.0:
		if _demo_time < DEMO_END:
			_demo_time = minf(_demo_time + dt, DEMO_END)
			_sample_season_demo()
		return
	var fast_settle := fast_settle_time > 0.0
	var settle_rate := fast_settle_rate if fast_settle else 0.0
	if blend < 1.0:
		var blend_dur := blend_seconds()
		blend = minf(blend + dt / maxf(blend_dur, 0.01), 1.0)
		var to := profile(target_type)
		var k := blend * blend * (3.0 - 2.0 * blend)
		for key in PARAM_KEYS:
			current[key] = lerpf(float(from_params.get(key, 0.0)), float(to[key]), k)
		if blend >= 1.0:
			current_type = target_type
			_user_transition = false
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
		fog_burst = maxf(fog_burst - dt / (2.5 if fast_settle else 28.0), 0.0)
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
	if cloud_manual >= 0.0:
		current["cloud"] = cloud_manual
	# 非冬季禁止降雪：无论自动/预设/手动雪量多高，都不下雪也不新增积雪（手动积雪覆盖 snow_cover_manual 除外）。
	if not is_winter():
		current["snow"] = 0.0

	# --- 湿轨 / 积雪 / 霜 累积与消退 ---
	var rain_now := float(current.get("rain", 0.0))
	var snow_now := float(current.get("snow", 0.0))
	# 云量耦合（自动云量）：下雨/下雪时等量把云量拉起（至少等于当前雨量、雪量中的较大者）；
	# 原本更高的云量不被压低，雨雪减弱后自动云量自然回落。手动云量由 set_manual("rain"/"snow") 上行联动。
	if cloud_manual < 0.0:
		var cloud_floor := clampf(maxf(rain_now, snow_now), 0.0, 1.0)
		if cloud_floor > float(current.get("cloud", 0.0)):
			current["cloud"] = cloud_floor
	var temp_now := effective_temp()
	# 手动雨量是“替换”而不是“取最大值”：自动天气还是雨时把雨滑杆拉到 0，湿轨必须能降下来。
	var wet_target: float
	if rain_manual >= 0.0:
		wet_target = clampf(rain_manual * 1.25, 0.0, 1.0)
	else:
		wet_target = float(profile(target_type)["wet"])
	if fast_settle:
		wetness = clampf(move_toward(wetness, wet_target, dt * settle_rate), 0.0, 1.0)
	elif wet_target > wetness:
		wetness = minf(wetness + dt / 22.0, wet_target)
	else:
		wetness = maxf(wetness - dt / 150.0, wet_target)
	# --- 地面积水（水洼）：持续降雨先在低洼/轨旁露土汇水，雨停后按阳光与温度缓慢蒸发 ---
	var puddle_rain := clampf(rain_now, 0.0, 1.0)
	var puddle_target := clampf((puddle_rain - 0.06) / 0.78, 0.0, 1.0)
	# 气温低于 0°C：降水不能形成液态积水（转而结霜，见下方 frost_target）。
	if temp_now < 0.0:
		puddle_target = 0.0
	if standing_water_manual >= 0.0:
		standing_water = standing_water_manual
	elif fast_settle:
		standing_water = clampf(move_toward(standing_water, puddle_target, dt * settle_rate), 0.0, 1.0)
	elif puddle_target > standing_water:
		standing_water = minf(standing_water + dt * (0.30 + 0.75 * puddle_target) / PUDDLE_FILL_TIME, puddle_target)
		standing_water = clampf(standing_water, 0.0, 1.0)
	else:
		var cloud_now := clampf(float(current.get("cloud", 0.0)), 0.0, 1.0)
		var sun_dry := clampf(daylight(time_hours) * (1.0 - cloud_now * 0.72), 0.0, 1.0)
		var warmth := clampf((temp_now + 6.0) / 36.0, 0.0, 1.0)
		var drain_time := lerpf(PUDDLE_DRAIN_MAX, PUDDLE_DRAIN_MIN, clampf(sun_dry * (0.55 + 0.45 * warmth), 0.0, 1.0))
		standing_water = maxf(standing_water - dt / drain_time, puddle_target)
		standing_water = clampf(standing_water, 0.0, 1.0)
	if snow_cover_manual >= 0.0:
		# 独立积雪覆盖：晴天/暖天/非降雪天气下也保持，不受 weather_type 或 snow_manual 影响。
		snow_cover = snow_cover_manual
	else:
		var snow_target: float
		if not is_winter():
			snow_target = 0.0
		else:
			# 与旧版一致：降雪量只把积雪目标向上拉（max），不会因雪停把已有积雪目标瞬间抹成 0。
			snow_target = float(profile(target_type)["snow_cover"])
			if snow_manual >= 0.0:
				snow_target = maxf(snow_target, clampf(snow_manual * 1.15, 0.0, 1.0))
		if fast_settle and _user_transition:
			snow_cover = clampf(move_toward(snow_cover, snow_target, dt * settle_rate), 0.0, 1.0)
		elif snow_target > snow_cover:
			snow_cover = minf(snow_cover + dt / 35.0, snow_target)
		else:
			snow_cover = maxf(snow_cover - dt / 240.0, snow_target)
	var frost_target := _auto_frost(rain_now, snow_now, temp_now)
	if frost_manual >= 0.0:
		frost = move_toward(frost, clampf(frost_manual, 0.0, 1.0), dt * maxf(0.55, settle_rate))
	elif fast_settle:
		frost = move_toward(frost, frost_target, dt * maxf(settle_rate, 1.0 / 16.0))
	elif frost_target > frost:
		frost = minf(frost + dt / 26.0, frost_target)
	else:
		frost = maxf(frost - dt / 16.0, frost_target)

	if flash > 0.0:
		flash = maxf(flash - dt * 4.2, 0.0)
	var storm_interval := Vector2.ZERO
	if rain_now >= 0.995:
		# 雨强拉满即雷暴雨：即使当前天气类型不是雷暴档，也真实产生雷电与爆闪。
		storm_interval = LIGHTNING_INTERVAL_THUNDERSTORM
	elif target_type == Type.THUNDER_RAIN and (blend > 0.35 or current_type == Type.THUNDER_RAIN):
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
	if fast_settle_time > 0.0:
		fast_settle_time = maxf(fast_settle_time - dt, 0.0)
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
		Type.FOG: options = [Type.CLEAR, Type.PARTLY_CLOUDY, Type.OVERCAST, Type.RAIN, Type.SNOW]
		_: options = [Type.PARTLY_CLOUDY]
	if not is_winter():
		options = options.filter(func(o: int) -> bool: return o != Type.SNOW)
	var pick: int = options[rng.randi() % options.size()]
	if pick == target_type:
		pick = Type.PARTLY_CLOUDY if base != Type.PARTLY_CLOUDY else Type.CLEAR
	return pick

func sun_elevation_deg(hour: float) -> float:
	return rad_to_deg(asin(clampf(sun_direction(hour).y, -1.0, 1.0)))

# 每月 15 日的年积日；线路时钟为当地太阳时。东 +X，南 +Z，高度 +Y。
# 使用原始月份和带符号纬度，不能再套物候表的南半球半年偏移。
const MID_MONTH := [15, 46, 74, 105, 135, 166, 196, 227, 258, 288, 319, 349]
func sun_direction(hour: float) -> Vector3:
	var lat := deg_to_rad(calendar.latitude)
	var dec := deg_to_rad(23.44) * sin(TAU * (float(MID_MONTH[month - 1]) - 81.0) / 365.0)
	var ha := (hour - 12.0) * PI / 12.0
	var meridian := cos(dec) * cos(ha)
	return Vector3(-cos(dec) * sin(ha), sin(lat) * sin(dec) + cos(lat) * meridian,
			sin(lat) * meridian - cos(lat) * sin(dec))

func daylight(hour: float) -> float:
	return daylight_at(sun_direction(hour).y)

static func daylight_at(elevation_sine: float) -> float:
	return clampf(elevation_sine * 1.48, 0.0, 1.0)

func is_thunderstorm_now() -> bool:
	return _demo_time < 0.0 and float(current.get("rain", 0.0)) >= 0.995

func type_name(t: int = -1) -> String:
	if t < 0 and is_thunderstorm_now():
		return "雷暴雨"
	var idx := target_type if t < 0 else clampi(t, 0, TYPE_COUNT - 1)
	return TYPE_NAMES[idx]

func snapshot() -> Dictionary:
	return {
		"type": target_type, "current_type": current_type, "name": type_name(),
		"blend": blend, "cloud": float(current.get("cloud", 0.0)), "rain": float(current.get("rain", 0.0)),
		"snow": float(current.get("snow", 0.0)), "fog": float(current.get("fog", 0.0)), "wind": float(current.get("wind", 0.0)),
		"sun": float(current.get("sun", 1.0)), "temp": effective_temp(),
		"wetness": wetness, "standing_water": standing_water, "snow_cover": snow_cover,
		"snow_thickness_level": snow_thickness_level_from_m(snow_thickness_meters),
		"snow_thickness_m": snow_thickness_m(), "snow_thickness_name": snow_thickness_name(),
		"frost": frost, "flash": flash, "time_hours": time_hours,
		"fog_burst": fog_burst, "fog_event_count": fog_event_count, "wind_azimuth_deg": wind_azimuth_deg,
		"season": season, "month": month, "climate_region": calendar.region, "southern": calendar.southern,
		"fog_manual": fog_manual >= 0.0,
		"wind_manual": wind_manual >= 0.0, "rain_manual": rain_manual >= 0.0,
		"snow_manual": snow_manual >= 0.0, "frost_manual": frost_manual >= 0.0,
		"cloud_manual": cloud_manual >= 0.0, "temp_manual": not is_nan(temp_manual),
		"standing_water_manual": standing_water_manual >= 0.0,
		"snow_cover_manual": snow_cover_manual >= 0.0,
	}
