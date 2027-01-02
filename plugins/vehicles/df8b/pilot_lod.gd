extends MeshInstance3D
## Baked DF8B end fittings. Mesh zero is also available to the scriptless garage copy.
@export var levels: Array[ArrayMesh]
var level := 0

func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var distance := camera.global_position.distance_to(global_position)
	var next := int(distance >= 48.0) + int(distance >= 145.0)
	if next != level:
		level = next
		mesh = levels[level]
