extends Control
const Views := preload("res://src/train/vehicle_side_views.gd")
var keys: Array[String] = []
var lengths: Array[float] = []

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	custom_minimum_size.y = 176
	resized.connect(queue_redraw)

func set_consist(c: Consist) -> void:
	keys.clear()
	lengths.clear()
	if c != null:
		for v in c.vehicles:
			keys.append(Views.key_for(v))
			lengths.append(maxf(0.1, v.length_m))
	visible = not keys.is_empty()
	queue_redraw()

func on_rendered(key: String) -> void:
	if key in keys:
		queue_redraw()

func _draw() -> void:
	if keys.is_empty():
		return
	var total := 0.0
	var height := 0.1
	for i in keys.size():
		total += lengths[i]
		var tex: Texture2D = Views.textures.get(keys[i])
		if tex != null:
			height = maxf(height, lengths[i] * tex.get_height() / tex.get_width())
	var gap := minf(4, size.x * 0.1 / keys.size())
	var spacing := gap * (keys.size() - 1)
	var scale_m := minf((size.x - 24 - spacing) / total, (size.y - 18) / height)
	var left := (size.x - total * scale_m - spacing) * 0.5
	var rail := (size.y + height * scale_m) * 0.5
	draw_line(Vector2(0, rail), Vector2(size.x, rail), Color(0.82, 0.91, 1, 0.62), 2)
	for i in keys.size():
		var width := lengths[i] * scale_m
		var tex: Texture2D = Views.textures.get(keys[i])
		if tex != null:
			var h := width * tex.get_height() / tex.get_width()
			draw_texture_rect(tex, Rect2(left, rail - h, width, h), false)
		left += width + gap
