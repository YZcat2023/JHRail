class_name PoweredVehicle
extends VehicleSpec
## 可动车辆（机车/动车）：自带牵引动力，可独立运行；牵引力受自身功率与黏着限制。

var traction_type: String = "electric"   # electric / diesel / steam / emu
var power_w: float = 3780.0e3
var max_traction_n: float = 430.0e3
var adhesion_dry: float = 0.32
# 排气/蒸汽烟：由插件清单的 smoke 段解析。位置为车辆本地坐标（原点=车体中心轨面，
# +y 向上，车头朝 -z），大小 0.1..1.0 控制烟团尺度与浓度。
var smoke_configured := false
var smoke_type := ""        # diesel | steam
var smoke_position := Vector3(0.0, 4.0, 0.0)
var smoke_size: float = 0.5

func has_smoke() -> bool:
	return smoke_configured and (smoke_type == "diesel" or smoke_type == "steam")

func _init() -> void:
	kind = "powered"

func traction_name() -> String:
	match traction_type:
		"electric": return "电力"
		"diesel": return "内燃"
		"steam": return "蒸汽"
		"emu": return "动车组"
	return traction_type

static func ss1_0809() -> PoweredVehicle:
	var built := VehicleRegistry.build("ss1_0809")
	if built is PoweredVehicle:
		return built as PoweredVehicle
	push_warning("[VehicleRegistry] 无法构造 ss1_0809，使用空白可动车辆")
	return PoweredVehicle.new()
