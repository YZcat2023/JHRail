extends Node3D

const Turnout := preload("res://src/core/turnout.gd")
var points := Turnout.new()
var camera := Camera3D.new()

func _ready() -> void:
	add_child(points)
	add_child(camera)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var label := Label.new()
	label.text = "Space: switch    1: drive    2: frog    3: lead    L: mirror"
	add_child(label)
	_view(Vector3(2.9, 1.8, 2.5), Vector3(0.65, 0, -0.3))

func _view(eye: Vector3, focus: Vector3) -> void:
	eye.x *= points.scale.x
	focus.x *= points.scale.x
	camera.position = eye
	camera.look_at(focus)

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	match event.keycode:
		KEY_SPACE: points.request_route(points.target == 0)
		KEY_1: _ready_view()
		KEY_2: _view(Vector3(3, 2.7, -18), Vector3(0.8, 0, -22))
		KEY_3: _view(Vector3(0, 2, 2), Vector3(0, 0, -9))
		KEY_L:
			points.scale.x *= -1
			_ready_view()

func _ready_view() -> void:
	_view(Vector3(2.9, 1.8, 2.5), Vector3(0.65, 0, -0.3))
