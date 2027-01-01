extends TextureRect
## Fixed-resolution model viewer. Zooming changes the camera only.
var viewport := SubViewport.new()
var camera := Camera3D.new()
var pivot := Node3D.new()
var yaw := 0.65
var pitch := 0.27
var zoom := 1.0
var radius := 1.0
var bounds := AABB()


func _init() -> void:
	name = "SelectedModelPreview"
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, 190)
	viewport.size = Vector2i(480, 240)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	texture = viewport.get_texture()
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#101d29")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#b9cfe0")
	env.ambient_light_energy = 0.8
	environment.environment = env
	viewport.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -42, 0)
	sun.light_energy = 1.5
	viewport.add_child(sun)
	viewport.add_child(pivot)
	viewport.add_child(camera)
	camera.current = true
	camera.fov = 38.0
	resized.connect(_resize_viewport)
	hide()


func clear_model() -> void:
	for child in pivot.get_children():
		pivot.remove_child(child)
		child.queue_free()
	bounds = AABB()
	hide()


func set_mesh(mesh: Mesh) -> void:
	var item := MeshInstance3D.new()
	item.mesh = mesh
	set_model(item, mesh.get_aabb())


func set_model(model: Node3D, box: AABB) -> void:
	clear_model()
	bounds = box
	pivot.add_child(model)
	pivot.position = -box.get_center()
	radius = maxf(box.size.length() * 0.5, 0.0001)
	yaw = 0.65
	pitch = 0.27
	zoom = 1.0
	show()
	_resize_viewport()


func _resize_viewport() -> void:
	if not camera.is_inside_tree() or not size.x or not size.y:
		return
	var factor := minf(640.0 / size.x, 360.0 / size.y)
	viewport.size = Vector2i((size * factor).round()).max(Vector2i.ONE)
	_update_camera()


func _update_camera() -> void:
	var aspect := float(viewport.size.x) / viewport.size.y
	var angle := atan(tan(deg_to_rad(camera.fov) * 0.5) * minf(1, aspect))
	var distance := radius * 1.06 / sin(angle) * zoom
	camera.position = Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
	camera.look_at(Vector3.ZERO, Vector3.UP)
	camera.near = maxf(radius / 500.0, 0.00001)
	camera.far = distance + 3 * radius
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = maxf(0.15, zoom * 0.88)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = minf(6.0, zoom / 0.88)
		elif event.double_click:
			zoom = 1.0
		else:
			return
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		yaw -= event.relative.x * 0.008
		pitch = clampf(pitch + event.relative.y * 0.006, -1.45, 1.45)
	else:
		return
	accept_event()
	_update_camera()


func dimensions(factor := 1.0) -> String:
	if not bounds.has_surface():
		return ""
	var lines := PackedStringArray()
	for i in 3:
		lines.append("%s    %.3f ～ %.3f m    尺寸 %.3f m" % ["XYZ"[i], bounds.position[i] * factor, bounds.end[i] * factor, bounds.size[i] * factor])
	return "\n".join(lines)
