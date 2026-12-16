class_name TrailerVehicle
extends VehicleSpec
## 拖车（客车/货车）：没有牵引动力，只能被可动车辆牵引；提供自重+载重、运行阻力与制动力。

var payload_kg: float = 0.0
var braked: bool = true

func _init() -> void:
	kind = "trailer"
	braked = true

static func _from_plugin(vehicle_id: String) -> TrailerVehicle:
	var built := VehicleRegistry.build(vehicle_id)
	if built is TrailerVehicle:
		return built as TrailerVehicle
	push_warning("[VehicleRegistry] 无法构造 %s，使用空白拖车" % vehicle_id)
	return TrailerVehicle.new()

static func boxcar() -> TrailerVehicle:
	return _from_plugin("boxcar")

static func flatcar() -> TrailerVehicle:
	return _from_plugin("flatcar")

static func passenger_coach() -> TrailerVehicle:
	return _from_plugin("coach_25g")
