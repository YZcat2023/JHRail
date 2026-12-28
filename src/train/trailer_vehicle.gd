class_name TrailerVehicle
extends VehicleSpec
## 拖车（客车/货车）：没有牵引动力，只能被可动车辆牵引；提供自重+载重、运行阻力与制动力。

var payload_kg: float = 0.0
var braked: bool = true

func _init() -> void:
	kind = "trailer"
	braked = true

## 2026-12-29：P64 棚车 / C64 敞车 / 25G 客车三个车型已整体移除，不再有内置拖车工厂。
## 拖车仍走 plugins/vehicles/<id>/manifest.json，用户装车辆插件后由 VehicleRegistry 构造。
