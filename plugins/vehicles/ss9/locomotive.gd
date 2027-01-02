extends Node3D
## 两套源网格共享枢轴。先换走行部，再换车体，不叠放三个完整场景。
const TRUCK_DISTANCE := 65.0
const BODY_DISTANCE := 180.0
var _level := 0
var _parts: Array[MeshInstance3D] = []
var _near: Array[Mesh] = []

func _ready() -> void:
	for part: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		if part.has_meta("distant_mesh"):
			_parts.append(part)
			_near.append(part.mesh)

func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var distance := global_position.distance_to(camera.global_position)
	var level := int(distance >= TRUCK_DISTANCE) + int(distance >= BODY_DISTANCE)
	if level == _level:
		return
	for i in _parts.size():
		var part := _parts[i]
		var threshold := int(part.get_meta("switch_level"))
		if (level >= threshold) != (_level >= threshold):
			part.mesh = part.get_meta("distant_mesh") if level >= threshold else _near[i]
	_level = level
