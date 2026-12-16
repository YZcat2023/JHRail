class_name JHCatalog
extends RefCounted
## 千禧控制台的线路与车辆资料。线路均为程序化演示环线，对应固定种子，便于复现与截图。

const ROUTES := [
	{
		"id": "jinghu_2000",
		"code": "JH-2000",
		"name": "京沪·千禧试验线",
		"year": "2000.12",
		"seed": 20261215,
		"accent": "vermillion",
		"tagline": "新世纪的第一班电力客车",
		"description": "开阔、流畅的世纪首班试验环线。老胡桃木台面、枪灰拉丝钢与黄铜刻度，是整套操作台的主基调。",
	},
	{
		"id": "chengyu_1999",
		"code": "CY-1999",
		"name": "成渝·山城探索线",
		"year": "1999.12",
		"seed": 19991220,
		"accent": "gold",
		"tagline": "弯多、景密、节奏明快",
		"description": "更紧凑的连续曲线与密集景物，适合检验小半径通过、黏着与潮湿轨面。",
	},
	{
		"id": "guangnan_2001",
		"code": "GH-2001",
		"name": "粤海·南国晨光线",
		"year": "2001.01",
		"seed": 20010101,
		"accent": "jade",
		"tagline": "海风蓝与银白车身的南方晨光线",
		"description": "轻快舒缓的南方晨光线路，适合晴天、阵雨与黄昏长时间巡航。",
	},
]

const VEHICLE := {
	"id": "ss1_0809",
	"code": "SS1-0809",
	"name": "韶山1型电力机车",
	"era": "千禧干线 · 电力机车",
	"summary": "本作垂直切片使用韶山1型 0809 号车体。牵引、黏着与制动由 TrainSim 实时解算，模型来自项目内 GLB 资源。",
	"file": "res://assets/models/ss1/ss1_r24.glb",
	"specs": [
		{"label": "整备质量", "value": "138", "unit": "t"},
		{"label": "恒功率", "value": "3780", "unit": "kW"},
		{"label": "最大牵引力", "value": "430", "unit": "kN"},
		{"label": "构造限速", "value": "100", "unit": "km/h"},
	],
}

const CAMERA_MODES := [
	{"id": 0, "name": "追尾视角", "hint": "全车与线路"},
	{"id": 1, "name": "司机室视角", "hint": "第一人称"},
	{"id": 2, "name": "线路旁视角", "hint": "轨旁定格"},
	{"id": 3, "name": "环绕视角", "hint": "点车环绕"},
	{"id": 4, "name": "车内视角", "hint": "极简内饰"},
]

static func route_by_id(route_id: String) -> Dictionary:
	for route in ROUTES:
		if String(route["id"]) == route_id:
			return (route as Dictionary).duplicate(true)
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
