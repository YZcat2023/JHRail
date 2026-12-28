extends RefCounted
## 一个天气过程中的云属、空间分布和朝晚霞。与 WeatherModel 的降水/雷电 RNG 隔离。
enum Genus { CI, CS, CC, AC, AS, CU, SC, ST, NS, CB }
enum Dawn { EMBER, MACKEREL, BLUE }
enum Dusk { STRATA, GOLD_TO_CRIMSON }

# 云底、厚度 (m)、消光系数、细节强度；两端的高度与尺度来自同一组参数。
const LAYERS := [
	Vector4(7800, 560, 0.010, 0.035), # Ci  羽毛
	Vector4(6900, 820, 0.009, 0.026), # Cs  薄纱
	Vector4(7200, 520, 0.042, 0.050), # Cc  细小波纹
	Vector4(3650, 720, 0.047, 0.074), # Ac  透光鱼鳞
	Vector4(3150, 1250, 0.027, 0.042), # As  中层条纹
	Vector4(1500, 920, 0.11, 0.125), # Cu  低矮积云
	Vector4(1120, 1050, 0.087, 0.115), # Sc  低层云带
	Vector4(420, 410, 0.054, 0.038), # St  雾状低云
	Vector4(680, 1550, 0.074, 0.097), # Ns  降水云幕
	Vector4(860, 10100, 0.125, 0.16), # Cb  雨天深对流
]
# 丝缕、细鳞、粗鳞、横向条带。第二组控制连续云幕、积状云团、风暴锋面。
const TEXTURE := [
	Vector4(1,0,0,0), Vector4(0.7,0,0,0), Vector4(0,1,0,0), Vector4(0,0,1,0),
	Vector4(0,0,0,0.75), Vector4.ZERO, Vector4(0,0,0,0.55), Vector4(0,0,0,0.25),
	Vector4.ZERO, Vector4.ZERO,
]
const STRUCTURE := [
	Vector3.ZERO, Vector3(0.45,0,0), Vector3.ZERO, Vector3.ZERO,
	Vector3(0.6,0,0), Vector3(0,1,0), Vector3(0.15,0.7,0), Vector3(1,0,0),
	Vector3(0.65,0.25,0.28), Vector3(0,0.8,1),
]
# 无雨池不放高塔；晴天另抽 1/5。普通雨可出积雨云，雷雨和雷暴保持深对流。
const POOLS := [
	[Genus.CI, Genus.CI, Genus.CS, Genus.CC, Genus.CU],
	[Genus.CI, Genus.CS, Genus.CC, Genus.AC, Genus.AC, Genus.CU, Genus.CU, Genus.SC],
	[Genus.AS, Genus.SC, Genus.SC, Genus.ST, Genus.NS],
	[Genus.NS, Genus.NS, Genus.SC, Genus.CB],
	[Genus.CB], [Genus.CB],
	[Genus.AS, Genus.NS, Genus.ST],
	[Genus.ST, Genus.ST, Genus.SC],
]
const DAWN_CLOUDS := [Genus.SC, Genus.AC, Genus.CU]
const DUSK_CLOUDS := [Genus.AS, Genus.CU]
const TILE_M := 24000.0
# 局部天空的视觉半径，20 km 外云层下降约 143 m。只影响天空，不弯曲线路。
const DOME_RADIUS_M := 1400000.0
const BASE_M := 14500.0
const DETAIL_M := 2030.0
const TOWER_START := 10.0
const TOWER_END := 16.0
const TWILIGHT_END := 0.43

var _rng := RandomNumberGenerator.new()
var _light_rng := RandomNumberGenerator.new()
var _day := -1
var _weather := -1
var _tower_allowed := false
var _next := 0.0
var _start := 0.0
var _duration := 0.0
var _from_layer := Vector4.ZERO
var _from_texture := Vector4.ZERO
var _from_structure := Vector3.ZERO
var _target_layer := Vector4.ZERO
var _base_layer := Vector4.ZERO
var _base_texture := Vector4.ZERO
var _base_structure := Vector3.ZERO

var genus := -1
var dawn := Dawn.EMBER
var dusk := Dusk.STRATA
var afterglow := 0.0
var twilight := 0.0
var layer := Vector4.ZERO
var pattern := Vector4.ZERO
var structure := Vector3.ZERO
var origin := Vector2.ZERO
var coverage := 0.0

func _init(seed_value: int = -1) -> void:
	if seed_value == -1:
		_rng.randomize()
	else:
		_rng.seed = seed_value
	_light_rng.seed = _rng.seed ^ 0x4A48524C
	origin = Vector2(_rng.randf(), _rng.randf())

func _draw(weather: int, allow_tower: bool) -> int:
	# 先独立抽 1/5，再在普通池内避重。上次抽到高塔也不改变下一次的概率。
	if weather == WeatherModel.Type.CLEAR and allow_tower and _rng.randi_range(1, 5) == 1:
		return Genus.CB
	var options: Array = POOLS[weather]
	var chosen: int = options[_rng.randi_range(0, options.size() - 1)]
	if chosen == genus and options.size() > 1:
		var alternatives := options.filter(func(g: int) -> bool: return g != genus)
		chosen = alternatives[_rng.randi_range(0, alternatives.size() - 1)]
	return chosen

func _pick(weather: int, allow_tower: bool, seconds: float, duration: float) -> void:
	genus = _draw(weather, allow_tower)
	_weather = weather
	_tower_allowed = allow_tower
	_duration = duration
	_start = seconds
	_next = seconds + _rng.randf_range(95.0, 190.0)
	_from_layer = _base_layer
	_from_texture = _base_texture
	_from_structure = _base_structure
	_target_layer = LAYERS[genus]
	if genus == Genus.CB and weather == WeatherModel.Type.CLEAR:
		_target_layer = Vector4(1450, 7200, 0.125, 0.16)
	_target_layer.x *= _rng.randf_range(0.87, 1.13)
	_target_layer.y *= _rng.randf_range(0.84, 1.16)

func _effective_weather(model: WeatherModel) -> int:
	var weather := model.target_type
	if model.rain_manual >= 0.995:
		return WeatherModel.Type.THUNDERSTORM
	if weather >= WeatherModel.Type.RAIN and weather <= WeatherModel.Type.THUNDERSTORM:
		return WeatherModel.Type.OVERCAST if model.rain_manual == 0.0 else weather
	if model.rain_manual > 0.0:
		return WeatherModel.Type.RAIN
	if model.is_winter() and model.snow_manual > 0.0:
		return WeatherModel.Type.SNOW
	if model.cloud_manual >= 0.0 and weather < WeatherModel.Type.RAIN:
		if weather == WeatherModel.Type.CLEAR and model.cloud_manual <= 0.30:
			return weather
		return WeatherModel.Type.OVERCAST if model.cloud_manual > 0.7 else WeatherModel.Type.PARTLY_CLOUDY
	return weather

func sample(model: WeatherModel, seconds: float, elevation: float, gray: float, redraw := false) -> void:
	if _day != model.day_index:
		_day = model.day_index
		dawn = _light_rng.randi_range(0, Dawn.size() - 1) as Dawn
		dusk = _light_rng.randi_range(0, Dusk.size() - 1) as Dusk
	var weather := _effective_weather(model)
	var rainy := weather >= WeatherModel.Type.RAIN and weather <= WeatherModel.Type.THUNDERSTORM
	var allow_tower := rainy or (weather == WeatherModel.Type.CLEAR and model.current_type == WeatherModel.Type.CLEAR
			and model.time_hours >= TOWER_START and model.time_hours < TOWER_END and elevation >= TWILIGHT_END
			and model.rain_manual <= 0.0 and float(model.current["rain"]) <= 0.0
			and float(model.current["snow"]) <= 0.0 and gray < 0.1)
	if redraw:
		# 即使只有一个可用云属，换了云带采样位置也有可见变化。朝晚霞抽签独立。
		origin = Vector2(_rng.randf(), _rng.randf())
		_pick(weather, allow_tower, seconds, 0.0)
	elif weather != _weather or allow_tower != _tower_allowed:
		var duration := model.blend_seconds() if model.blend < 1.0 else 0.0
		if model.cloud_manual >= 0.0 or model.rain_manual >= 0.0 or model.snow_manual >= 0.0:
			duration = WeatherModel.USER_TRANSITION_SECONDS
		if genus < 0 or (_tower_allowed and not allow_tower and _base_layer.y > 2000.0):
			duration = 0.0
		_pick(weather, allow_tower, seconds, duration)
	elif seconds >= _next:
		_pick(weather, allow_tower, seconds, _rng.randf_range(23.0, 41.0))
	var t := smoothstep(0.0, _duration, seconds - _start) if _duration > 0.0 else 1.0
	_base_layer = _from_layer.lerp(_target_layer, t)
	_base_texture = _from_texture.lerp(TEXTURE[genus], t)
	var sunny_tower := genus == Genus.CB and weather == WeatherModel.Type.CLEAR
	_base_structure = _from_structure.lerp(Vector3(0, 1, 0) if sunny_tower else STRUCTURE[genus], t)

	# 同一日内拖回时刻、切换天气或视角都不重抽。晚霞第二条路线只改变光色。
	var evening := model.time_hours >= 12.0
	afterglow = 1.0 - smoothstep(-0.085, 0.04, elevation) if evening and dusk == Dusk.GOLD_TO_CRIMSON else 0.0
	twilight = smoothstep(-0.23, -0.09, elevation) * (1.0 - smoothstep(0.07, TWILIGHT_END, elevation))
	twilight *= 1.0 - smoothstep(0.08, 0.45, gray)
	if rainy and genus == Genus.CB:
		twilight = 0.0 # 晨昏的薄云不能盖掉有雨时的积雨云。
	var style: int = DUSK_CLOUDS[dusk] if evening else DAWN_CLOUDS[dawn]
	layer = _base_layer.lerp(LAYERS[style], twilight)
	pattern = _base_texture.lerp(TEXTURE[style], twilight)
	structure = _base_structure.lerp(STRUCTURE[style], twilight)
	var cloud := clampf(float(model.current["cloud"]), 0.0, 1.0)
	# Sunshine 在覆盖图上加 2*coverage-1。保持锋面边界，不把整张图推到饱和。
	coverage = lerpf(0.36, 0.5, smoothstep(0.0, 0.34, cloud)) + 0.086 * smoothstep(0.34, 1.0, cloud)
	if model.cloud_manual < 0.0:
		var amount: float = [0.475, 0.54, 0.47][dawn] if not evening else [0.46, 0.49][dusk]
		coverage = lerpf(coverage, amount, twilight)
	# 晴天云量小，高塔只留孤立云团，避免覆盖图把整朵云裁掉。
	if not rainy:
		coverage += 0.05 * smoothstep(2000.0, 6000.0, layer.y)
	coverage *= smoothstep(0.0, 0.035, cloud)
