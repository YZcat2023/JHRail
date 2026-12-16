class_name WaterLake
extends WaterBody
## 湖泊：静水水体。水位限制在盆底与本湖溢流口之间；范围由地形连通域掩码决定。

var mask_bytes: PackedByteArray = PackedByteArray()
var mask_cells: int = 0
var max_depth_m: float = 0.0

func _init(p_id: StringName = &"", p_name: String = "湖泊") -> void:
	super(p_id, p_name)

func kind_id() -> String:
	return "lake"

func kind_label() -> String:
	return "湖泊"

func supports_flow() -> bool:
	return false

func is_flow_unlocked() -> bool:
	return false

func set_flow_speed(_value: float) -> bool:
	return false

func to_dict() -> Dictionary:
	return {
		"id": String(id), "name": display_name, "kind": kind_id(),
		"center": [center_xz.x, center_xz.y], "basin_radius_m": basin_radius_m,
		"water_level_m": water_level_m, "level_min_m": level_min_m, "level_max_m": level_max_m,
		"turbidity": turbidity,
	}

func apply_dict(d: Dictionary) -> void:
	display_name = String(d.get("name", display_name))
	var c: Array = d.get("center", [center_xz.x, center_xz.y])
	if c.size() >= 2:
		center_xz = Vector2(float(c[0]), float(c[1]))
	basin_radius_m = maxf(float(d.get("basin_radius_m", basin_radius_m)), 2.0)
	level_min_m = float(d.get("level_min_m", level_min_m))
	level_max_m = maxf(float(d.get("level_max_m", level_max_m)), level_min_m)
	water_level_m = clampf(float(d.get("water_level_m", water_level_m)), level_min_m, level_max_m)
	set_turbidity(float(d.get("turbidity", turbidity)))