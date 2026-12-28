extends RefCounted

# Independent child window: use a soft backdrop in its own viewport.
static func backdrop() -> ColorRect:
	var panel := ColorRect.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://src/ui/plugin_backdrop.gdshader")
	mat.set_shader_parameter("has_route_frame", false)
	panel.material = mat
	return panel


static func set_route_frame(panel: ColorRect, frame: Texture2D) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	var mat := panel.material as ShaderMaterial
	if mat == null:
		return
	if frame != null:
		mat.set_shader_parameter("route_frame", frame)
	mat.set_shader_parameter("has_route_frame", frame != null)

static func style(theme: Theme) -> void:
	for type in ["Button", "MenuButton", "OptionButton", "LineEdit"]:
		for state in ["normal", "hover", "pressed", "focus", "disabled"]:
			if not theme.has_stylebox(state, type):
				continue
			var box := theme.get_stylebox(state, type).duplicate() as StyleBoxFlat
			box.set_corner_radius_all(15)
			box.set_border_width_all(1)
			box.bg_color = Color(0.975, 0.975, 0.995, 0.66 if state == "normal" else 0.82)
			box.border_color = Color(1.0, 1.0, 1.0, 0.72)
			if state == "pressed":
				box.bg_color = Color(0.38, 0.40, 0.92, 0.88)
			if state == "focus":
				box.border_color = Color("#777bea")
				box.draw_center = type == "LineEdit"
			if state == "disabled":
				box.bg_color.a = 0.44
			theme.set_stylebox(state, type, box)

static func mask() -> Panel:
	var preview := Panel.new()
	var shape := StyleBoxFlat.new()
	shape.bg_color = Color.WHITE
	shape.set_corner_radius_all(15)
	preview.add_theme_stylebox_override("panel", shape)
	preview.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	return preview

static func fit_cards(grid: HFlowContainer) -> void:
	var gap := grid.get_theme_constant("h_separation")
	var cols := maxi(1, floori((grid.size.x + gap) / (222.0 + gap)))
	var width := floorf((grid.size.x + gap) / cols) - gap
	for card in grid.get_children():
		if card is PanelContainer:
			card.custom_minimum_size.x = maxf(210.0, width)

static func landscape(canvas: Control, seed_value: int, accent: Color) -> void:
	var size := canvas.size
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var sun := size * Vector2(rng.randf_range(0.19, 0.8), 0.34)
	canvas.draw_circle(sun, size.y * 0.16, Color(1,0.96,0.8,0.85), true, -1, true)
	for layer in 3:
		var ridge := PackedVector2Array([Vector2(0,size.y)])
		var phase := rng.randf_range(0, TAU)
		for i in 65:
			var u := i / 64.0
			var h := 0.46 + 0.17 * layer + 0.10 * sin(7*u+phase) + 0.045 * sin(17*u+phase)
			ridge.append(size * Vector2(u, h))
		ridge.append(size)
		canvas.draw_colored_polygon(ridge, accent.lerp(Color("#102739"), 0.36 + layer * 0.25))
