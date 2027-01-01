class_name JHCatalog
extends RefCounted
## 线路与车辆资料。线路种子同时用作存档重建的线形标识。
const DEFAULT_ROUTE := "xihe"
static func is_open_line(id: String) -> bool:
	return id in ["xihe","qingling","blank"]

const ROUTES := [
	{
		"id":"xihe", "climate_region":"central_china", "code":"XH-01", "year":"2001.04",
		"name":"溪河线", "seed":TrackPath.XIHE, "accent":"jade",
		"tagline":"西埠站 · 柳塘站 · 石岙站",
		"description":"3 公里单线试车。西埠站发车，沿白蜡树列、柳塘浅沟和东段杉林到石岙站停车。",
	},
	{
		"id": "chengyu_1999", "climate_region": "southwest",
		"code": "CY-1999",
		"name": "成渝·山城探索线",
		"year": "1999.12",
		"seed": 19991220,
		"accent": "gold",
		"tagline": "弯多、景密、节奏明快",
		"description": "更紧凑的连续曲线与密集景物，适合检验小半径通过、黏着与潮湿轨面。",
	},
	{
		"id": "guangnan_2001", "climate_region": "south_china",
		"code": "GH-2001",
		"name": "粤海·南国晨光线",
		"year": "2001.01",
		"seed": 20010101,
		"accent": "jade",
		"tagline": "海风蓝与银白车身的南方晨光线",
		"description": "轻快舒缓的南方晨光线路，适合晴天、阵雨与黄昏长时间巡航。",
	},
	{
		"id": "qingling", "climate_region": "central_china", "code": "QL-01", "year": "2000.10",
		"name": "青岭线", "seed": 20001021, "accent": "jade",
		"tagline": "禾川站 · 青岭站",
		"description": "本务回送 · 驾驶 SS1 单机驶离禾川，过桁架桥、穿北岭隧道，在青岭站停车。",
	},
	{
		"id":"blank","climate_region":"central_china","code":"EDIT","year":"2001.04",
		"name":"空白线路","seed":TrackPath.BLANK,"accent":"gold",
		"tagline":"100 × 100 米起步平地","description":"从起步平地向任意方向绘制地面，右键拖动画刷。",
	},
]

## 机车全名统一写作「韶山一型电力机车 SS1 1101」：中文车型名 + 型号 + 空格 + 四位车号，
## 不用连字符，也不用阿拉伯数字型别（2026-12-28 用户命名规范）。
const LOCO_NAME := "韶山一型电力机车"
const LOCO_MODEL := "SS1"

static var VEHICLE := {
	"id": "ss1_0809",
	"code": "SS1 0809",
	"name": "韶山一型电力机车",
	"era": "千禧干线 · 电力机车",
	"summary": "本作垂直切片使用韶山一型电力机车 0809 号车体。牵引、黏着与制动由 TrainSim 实时解算，模型来自项目内 GLB 资源。",
	"file": "res://assets/models/ss1/ss1_r24.glb",
	"specs": [
		{"label": "整备质量", "value": "138", "unit": "t"},
		{"label": "恒功率", "value": "3780", "unit": "kW"},
		{"label": "最大牵引力", "value": "430", "unit": "kN"},
		{"label": "构造限速", "value": "100", "unit": "km/h"},
	],
}

## 车号运行时随机：避免与真实运用过的车号撞车（用户 2026-12-28 要求）。
## 只影响显示与文案；模型上已经烤进贴图的号码不在这个范围内。
static func _static_init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var num := "%04d" % rng.randi_range(1, 3999)
	VEHICLE["number"] = num
	VEHICLE["code"] = LOCO_MODEL + " " + num
	VEHICLE["label"] = "%s %s" % [LOCO_NAME, VEHICLE["code"]]
	VEHICLE["summary"] = String(VEHICLE["summary"]).replace("0809 号车体", num + " 号车体")

## 机车全名与车号：界面文案一律从这里取，不在别处拼字符串。
static func vehicle_name() -> String:
	return String(VEHICLE.get("name", LOCO_NAME))

static func vehicle_number() -> String:
	return String(VEHICLE.get("number", "0000"))

static func vehicle_code() -> String:
	return String(VEHICLE.get("code", LOCO_MODEL + " 0000"))

## 韶山一型电力机车的完整全名，例如「韶山一型电力机车 SS1 1101」。
static func vehicle_label() -> String:
	return "%s %s" % [vehicle_name(), vehicle_code()]

## 传 VehicleSpec：韶山一型用统一全名，其余车辆照旧用自己的显示名。
static func vehicle_label_for(spec) -> String:
	if spec == null:
		return ""
	if String(spec.id) == String(VEHICLE.get("id", "")):
		return vehicle_label()
	return String(spec.display_name)

const CAMERA_MODES := [
	{"id": 0, "name": "追尾视角", "hint": "全车与线路"},
	{"id": 1, "name": "司机室视角", "hint": "第一人称"},
	{"id": 2, "name": "线路旁视角", "hint": "轨旁定格"},
	{"id": 3, "name": "环绕视角", "hint": "默认 · 绕车自由旋转"},
	{"id": 4, "name": "车内视角", "hint": "极简内饰"},
	{"id": 5, "name": "自由视角", "hint": "空白处连点 4 下"},
]

const STATION_PROGRESS := [0.005, 0.255, 0.505, 0.755]
const STATION_SETS := {
	"xihe":["西埠站","柳塘站","石岙站"],
	"blank":["起点","终点"],
	"qingling": ["禾川站", "青岭站"],
	"chengyu_1999": ["渝州站", "山城站", "嘉陵站", "朝天站"],
	"guangnan_2001": ["晨光站", "海风站", "银湾站", "南国站"],
}

static func station_names(route_id: String) -> Array:
	if route_id == "xihe" and OS.has_feature("jh_shared_xihe"): return []
	if STATION_SETS.has(route_id):
		return (STATION_SETS[route_id] as Array).duplicate()
	return ["起点站", "东环站", "南环站", "西环站"]

## 沿线坐标文本：最近站名 + 行别 + K 里程（如「千禧站上行K0+120m」）。
static func coordinate_label(route_id: String, track_len: float, s_m: float, direction_label: String = "上行") -> String:
	var names := station_names(route_id)
	var ss := clampf(s_m,0,track_len) if is_open_line(route_id) else fposmod(s_m, maxf(track_len, 1.0))
	var best_i := 0
	var best_d := INF
	var stops := station_progress(route_id)
	for i in stops.size():
		var st_s := float(stops[i]) * track_len
		var d := absf(wrapf(ss - st_s, -track_len * 0.5, track_len * 0.5))
		if is_open_line(route_id): d = absf(ss-st_s)
		if d < best_d:
			best_d = d
			best_i = i
	var km := int(floor(ss / 1000.0))
	var m := int(floor(fposmod(ss, 1000.0)))
	if names.is_empty(): return "%sK%d+%03dm" % [direction_label,km,m]
	return "%s%sK%d+%03dm" % [String(names[best_i % names.size()]), direction_label, km, m]

static func route_by_id(route_id: String) -> Dictionary:
	for route in ROUTES:
		if String(route["id"]) == route_id:
			var info := (route as Dictionary).duplicate(true)
			if route_id == "xihe" and OS.has_feature("jh_shared_xihe"):
				info.tagline = "3 公里单线试车"
				info.description = "沿白蜡树列、浅沟和东段杉林自由驾驶。"
			return info
	return {}

static func route_for_seed(seed_value: int) -> String:
	for route in ROUTES:
		if int(route["seed"]) == seed_value:
			return String(route["id"])
	return "custom"

static func route_stats(seed_value: int) -> Dictionary:
	var path := TrackPath.new()
	path.generate(seed_value)
	return {
		"seed": seed_value,
		"length": path.length,
		"min_radius": path.min_radius,
		"max_radius": path.max_radius,
		"max_cant_deg": rad_to_deg(path.max_cant),
		"control_points": path.control_points.duplicate(),
	}

static func station_progress(route_id: String) -> Array:
	if route_id == "xihe": return [] if OS.has_feature("jh_shared_xihe") else [0.06,0.5,0.94]
	if route_id == "blank": return [0.0,1.0]
	return [0.03, 0.97] if route_id == "qingling" else STATION_PROGRESS
