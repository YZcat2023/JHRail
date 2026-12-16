class_name JHRailCityAreaCanvas
extends Control
## 随机城市区域画布：在 1000 m × 1000 m 平面图上按住左键拖出矩形选区；随机城市只在框内生成。
## 左键点已有矩形可选中；空白处拖动 = 新划一块区域。坐标 x→东、y→南（与世界 XZ 一致，单位 m）。

signal areas_changed()
signal selection_changed(index: int)

const WORLD_EXTENT := 450.0
const MIN_SIDE := CitySystem.MIN_AREA_SIDE

var areas: Array = []
var selected := -1
var fonts: JHRailHomeWidgets.Fonts
var route_points: Array[Vector2] = []
var _drag_new := false
var _drag_start := Vector2.ZERO
var _drag_cur := Vector2.ZERO
var _hover := -1

func _init() -> void:
	custom_minimum_size = Vector2(260, 300)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	clip_contents = true

func set_data(p_areas: Array, p_points: Array[Vector2], p_selected: int = -1) -> void:
	areas = p_areas
	route_points = p_points
	selected = clampi(p_selected, -1, areas.size() - 1)
	queue_redraw()

func select(idx: int) -> void:
	selected = clampi(idx, -1, areas.size() - 1)
	queue_redraw()

func _side_metrics() -> Dictionary:
	var side := minf(size.x, size.y)
	var center := size * 0.5
	var sc := maxf((side * 0.5 - 22.0) / WORLD_EXTENT, 0.05)
	return {"center": center, "scale": sc}

func world_to_local(p: Vector2) -> Vector2:
	var m := _side_metrics()
	return (m["center"] as Vector2) + p * float(m["scale"])

func local_to_world(lp: Vector2) -> Vector2:
	var m := _side_metrics()
	return (lp - (m["center"] as Vector2)) / float(m["scale"])

func _clamp_world(p: Vector2) -> Vector2:
	return Vector2(clampf(p.x, -WORLD_EXTENT, WORLD_EXTENT), clampf(p.y, -WORLD_EXTENT, WORLD_EXTENT))

func _rect_of(a: Dictionary) -> Rect2:
	return Rect2(float(a.get("x0", 0.0)), float(a.get("z0", 0.0)), float(a.get("x1", 0.0)) - float(a.get("x0", 0.0)), float(a.get("z1", 0.0)) - float(a.get("z0", 0.0)))

func _hit_index(w: Vector2) -> int:
	for i in range(areas.size() - 1, -1, -1):
		var r := _rect_of(areas[i] as Dictionary)
		if r.has_point(w):
			return i
	return -1

static func _style_color(st: String) -> Color:
	match st:
		"construction":
			return Color(0.86, 0.62, 0.30)
		"old_town":
			return Color(0.58, 0.82, 0.98)
		_:
			return Color(0.72, 0.88, 0.66)

func _draw() -> void:
	var m := _side_metrics()
	var center: Vector2 = m["center"]
	var sc: float = m["scale"]
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.018, 0.028, 0.048, 0.62)
	bg.border_color = Color(1, 1, 1, 0.16)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(16)
	draw_style_box(bg, Rect2(Vector2.ZERO, size))
	for ring in [112.5, 225.0, 337.5, 450.0]:
		var rr: float = ring * sc
		draw_arc(center, rr, 0.0, TAU, 64, Color(1, 1, 1, 0.075), 1.0, true)
	draw_line(center + Vector2(-450.0 * sc, 0), center + Vector2(450.0 * sc, 0), Color(1, 1, 1, 0.07), 1.0, true)
	draw_line(center + Vector2(0, -450.0 * sc), center + Vector2(0, 450.0 * sc), Color(1, 1, 1, 0.07), 1.0, true)
	draw_arc(center, 3.0, 0.0, TAU, 16, Color(1, 1, 1, 0.25), 1.0, true)
	# 铁路线路参考线
	if route_points.size() >= 2:
		var poly := PackedVector2Array()
		for p in route_points:
			poly.append(world_to_local(p))
		draw_polyline(poly, Color(0.03, 0.06, 0.10, 0.55), 5.0, true)
		draw_polyline(poly, Color(0.93, 0.97, 1.0, 0.72), 1.8, true)
	# 已划定的城市区域
	for i in areas.size():
		var a: Dictionary = areas[i] as Dictionary
		var r := _rect_of(a)
		var tl := world_to_local(r.position)
		var br := world_to_local(r.end)
		var rect := Rect2(tl, br - tl)
		var col := _style_color(String(a.get("style", "auto")))
		var is_sel := i == selected
		var is_hov := i == _hover
		draw_rect(rect, Color(col.r, col.g, col.b, 0.16 if is_sel else (0.10 if is_hov else 0.07)), true)
		draw_rect(rect, Color(col.r, col.g, col.b, 0.96 if is_sel else 0.62), false, 2.4 if is_sel else 1.4)
		if is_sel:
			draw_rect(rect.grow(3.0), Color(col.r, col.g, col.b, 0.28), false, 1.2)
		if fonts != null:
			var label := "区域 %d · %.0f×%.0f m · %s" % [i + 1, r.size.x, r.size.y, String(CitySystem.AREA_STYLE_NAMES.get(String(a.get("style", "auto")), "自动"))]
			var fs := 11
			var tw := fonts.mono.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var lx := clampf(rect.position.x + 4.0, 8.0, maxf(8.0, size.x - tw - 18.0))
			var ly := clampf(rect.position.y - 5.0, 16.0, size.y - 8.0)
			var tb := StyleBoxFlat.new()
			tb.bg_color = Color(0.02, 0.035, 0.055, 0.86)
			tb.border_color = Color(col.r, col.g, col.b, 0.55)
			tb.set_border_width_all(1)
			tb.set_corner_radius_all(6)
			draw_style_box(tb, Rect2(lx - 5.0, ly - 13.0, tw + 10.0, 18.0))
			draw_string(fonts.mono, Vector2(lx, ly), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.93, 0.97, 1.0, 0.95))
	# 正在拖出的新矩形
	if _drag_new:
		var a0 := _clamp_world(Vector2(minf(_drag_start.x, _drag_cur.x), minf(_drag_start.y, _drag_cur.y)))
		var a1 := _clamp_world(Vector2(maxf(_drag_start.x, _drag_cur.x), maxf(_drag_start.y, _drag_cur.y)))
		var p0 := world_to_local(a0)
		var p1 := world_to_local(a1)
		var dr := Rect2(p0, p1 - p0)
		draw_rect(dr, Color(0.74, 0.89, 1.0, 0.14), true)
		draw_rect(dr, Color(0.82, 0.93, 1.0, 0.92), false, 1.8)
		if fonts != null:
			var lab := "%.0f × %.0f m" % [a1.x - a0.x, a1.y - a0.y]
			draw_string(fonts.mono, Vector2(p0.x + 4.0, maxf(p0.y - 6.0, 14.0)), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.90, 0.96, 1.0, 0.95))
	if areas.is_empty() and fonts != null and not _drag_new:
		var hint := "在图上按住左键拖出矩形 → 只在框内生成随机城市"
		var hw := fonts.ui.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(fonts.ui, Vector2((size.x - hw) * 0.5, size.y - 22.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.80, 0.89, 1.0, 0.72))

func _new_variant() -> int:
	var v := int(Time.get_ticks_usec() ^ (randi() & 0x7fffffff)) & 0x7fffffff
	return v if v != 0 else 1

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var w := _clamp_world(local_to_world(mb.position))
				var idx := _hit_index(w)
				if idx >= 0:
					selected = idx
					selection_changed.emit(selected)
					queue_redraw()
				else:
					selected = -1
					selection_changed.emit(-1)
					_drag_new = true
					_drag_start = w
					_drag_cur = w
					queue_redraw()
				accept_event()
			elif _drag_new:
				_drag_new = false
				var a0 := _clamp_world(Vector2(minf(_drag_start.x, _drag_cur.x), minf(_drag_start.y, _drag_cur.y)))
				var a1 := _clamp_world(Vector2(maxf(_drag_start.x, _drag_cur.x), maxf(_drag_start.y, _drag_cur.y)))
				if a1.x - a0.x >= MIN_SIDE and a1.y - a0.y >= MIN_SIDE:
					var nid := "city_%d" % (areas.size() + 1)
					areas.append({
						"id": nid, "x0": a0.x, "z0": a0.y, "x1": a1.x, "z1": a1.y,
						"style": "auto", "density": 1.0, "variant": _new_variant(),
					})
					selected = areas.size() - 1
					selection_changed.emit(selected)
					areas_changed.emit()
				queue_redraw()
				accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _drag_new:
			_drag_cur = _clamp_world(local_to_world(mm.position))
			queue_redraw()
			accept_event()
		else:
			var h := _hit_index(_clamp_world(local_to_world(mm.position)))
			if h != _hover:
				_hover = h
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if h >= 0 else Control.CURSOR_CROSS
				queue_redraw()
