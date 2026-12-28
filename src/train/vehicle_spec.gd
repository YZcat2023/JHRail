class_name VehicleSpec
extends RefCounted
## 车辆基类：可动车辆与拖车共用的物理、外观、相机与插件动画属性。

var id: String = "vehicle"
var display_name: String = "车辆"
var kind: String = "trailer"   # "powered" 可动车辆 | "trailer" 拖车
var model_name: String = ""    # 型号名，例如 SS1
var variant_of: String = ""    # 变体所属基型 id；基型自身为空
var manifest_id: String = ""
var manifest_path: String = ""
var used_fallback: bool = false
var fallback_id: String = ""
var mass_kg: float = 20000.0
var length_m: float = 12.0
var max_speed_mps: float = 27.78
var region: String = "CN"
var speed_unit: String = "km/h"  # 显示单位；美国为 mph，其余为 km/h
var brake_force_n: float = 0.0
var emergency_brake_n: float = 0.0
var davis_a: float = 0.0
var davis_b: float = 0.0
var davis_c: float = 0.0
var cargo: String = ""
var summary: String = ""
var model_path: String = ""
var side_view_path: String = ""  # 透明侧视图，车头朝左，轮缘贴底。
var horn_sound_path: String = ""
var engine_sound_path: String = ""
# 车辆本地坐标（原点=车体中心轨面，+y 向上，车头朝 -z）
var eye_local: Vector3 = Vector3(0.0, 2.4, 2.0)
var eye_local_overridden: bool = false
var orbit_anchor: Vector3 = Vector3(0.0, 2.0, 0.0)
var orbit_anchor_overridden: bool = false
var pick_bounds: AABB = AABB(Vector3(-1.6, 0.05, -6.0), Vector3(3.2, 4.2, 12.0))
var pick_bounds_overridden: bool = false
var interior_file: String = ""
var interior_scene: String = ""
var bogey_nodes: PackedStringArray = PackedStringArray()
var bogey_specified: bool = false
var lights: Dictionary = {}
var animations: Array = []
var raw: Dictionary = {}

func kind_name() -> String:
	return "可动车辆" if kind == "powered" else "拖车"

func resistance_n(v: float) -> float:
	return davis_a + davis_b * v + davis_c * v * v

func max_speed_kmh() -> float:
	return max_speed_mps * 3.6

func max_speed_display_value() -> float:
	if speed_unit == "mph":
		return max_speed_mps * 2.236936292
	return max_speed_mps * 3.6

func to_dict() -> Dictionary:
	return {"id": id, "name": display_name, "model_name": model_name, "kind": kind, "kind_name": kind_name(), "mass_t": mass_kg / 1000.0, "length_m": length_m, "max_speed": max_speed_display_value(), "speed_unit": speed_unit}
