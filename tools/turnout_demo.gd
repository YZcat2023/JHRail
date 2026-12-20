extends Node3D

const Turnout := preload("res://src/core/turnout.gd")
var points := Turnout.new()
var camera := Camera3D.new()
var label := Label.new()
var view := 3

func _ready() -> void:
	add_child(points)
	add_child(camera)
	camera.fov = 51
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48,-34,0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 55
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("88949b")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("fff7ed")
	env.ambient_light_energy = 0.62
	camera.environment = env
	label.position = Vector2(24,18)
	label.add_theme_font_size_override("font_size",29)
	label.add_theme_constant_override("outline_size",7)
	add_child(label)
	_view()

func _process(_delta: float) -> void:
	var state := "Moving" if points.travel != points.target else ("Branch" if points.travel else "Main")
	label.text = "1:%d   %s   %s    |    [ ] size    L mirror    Space switch    1-4 views" % [
		points.number, "LH" if points.left_hand else "RH", state]

func _view() -> void:
	var s := points.crossing
	var eye: Vector3
	var focus: Vector3
	match view:
		1:
			eye = Vector3(2.55,1.51,1.58)
			focus = Vector3(1.02,-0.14,0)
		2:
			eye = Vector3(1.55,2.75,2.1-s)
			focus = Vector3(0.76,0,-s)
		3:
			eye = Vector3(0,1.12,2.26)
			focus = Vector3(0,-0.12,-1.1)
		4:
			eye = Vector3(0.72,0.58,0.88)
			focus = Vector3(0.61,-0.07,-0.21)
	if points.left_hand:
		eye.x *= -1
		focus.x *= -1
	camera.position = eye
	camera.look_at(focus)

func select_model(number: int, left: bool) -> void:
	var previous := points
	points = Turnout.new()
	points.number = number
	points.left_hand = left
	points.target = previous.target
	points.travel = previous.travel
	remove_child(previous)
	previous.queue_free()
	add_child(points)
	_view()

func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	match event.keycode:
		KEY_SPACE: points.request_route(points.target == 0)
		KEY_1, KEY_2, KEY_3, KEY_4:
			view = event.keycode - KEY_0
			_view()
		KEY_L: select_model(points.number, not points.left_hand)
		KEY_BRACKETLEFT, KEY_BRACKETRIGHT:
			var i := Turnout.NUMBERS.find(points.number)
			i += 1 if event.keycode == KEY_BRACKETRIGHT else -1
			select_model(Turnout.NUMBERS[i % Turnout.NUMBERS.size()], points.left_hand)
