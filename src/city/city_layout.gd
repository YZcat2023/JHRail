class_name CityLayout
extends RefCounted
## 城市局部坐标 <-> 世界坐标（XZ 平面）。局部 u 沿街方向，v 垂直于街（指向 perp）。

static func make_frame(center: Vector2, along_x: bool) -> Dictionary:
	var dir := Vector2(1.0, 0.0) if along_x else Vector2(0.0, 1.0)
	var perp := Vector2(-dir.y, dir.x)
	return {"c": center, "dir": dir, "perp": perp, "along_x": along_x}

static func to_world(xf: Dictionary, u: float, v: float) -> Vector2:
	var c: Vector2 = xf["c"] as Vector2
	var dir: Vector2 = xf["dir"] as Vector2
	var perp: Vector2 = xf["perp"] as Vector2
	return c + dir * u + perp * v

static func to_world3(xf: Dictionary, u: float, v: float, y: float) -> Vector3:
	var w := to_world(xf, u, v)
	return Vector3(w.x, y, w.y)

static func dir3(xf: Dictionary) -> Vector3:
	var dir: Vector2 = xf["dir"] as Vector2
	return Vector3(dir.x, 0.0, dir.y)

static func perp3(xf: Dictionary) -> Vector3:
	var perp: Vector2 = xf["perp"] as Vector2
	return Vector3(perp.x, 0.0, perp.y)

## 绕 Y 轴旋转，使局部 +X 对准街方向 u、局部 +Z 对准 perp。
static func basis_yaw(xf: Dictionary) -> Basis:
	var dir: Vector2 = xf["dir"] as Vector2
	return Basis(Vector3.UP, atan2(-dir.y, dir.x))

static func height_at_local(field: TerrainField, xf: Dictionary, u: float, v: float) -> float:
	var w := to_world(xf, u, v)
	return field.height_at(w.x, w.y)
