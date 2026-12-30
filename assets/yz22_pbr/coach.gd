extends Node3D

func _process(_delta: float) -> void:
    var camera := get_viewport().get_camera_3d()
    if camera == null:
        return
    var distance := global_position.distance_to(camera.global_position)
    $Near.visible = distance < 45.0
    $Medium.visible = distance >= 45.0 and distance < 150.0
    $Far.visible = distance >= 150.0
