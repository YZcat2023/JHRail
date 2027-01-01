class_name JHRailRoutePlanCanvas
extends Control
## 线路平面线形小图：显示闭合控制点、Catmull-Rom 预览曲线；拖拽手柄即时预览，松开鼠标提交重铺。

signal point_selected(index: int)
signal points_preview_changed()
signal edit_committed()

const WORLD_EXTENT := 450.0

var points: Array[Vector2] = []
var selected := 0
var fonts: JHRailHomeWidgets.Fonts
var _dragging := false
var _hover_idx := -1

func _init() -> void:
	custom_minimum_size = Vector2(260, 300)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	clip_contents = true

func set_points(p: Array[Vector2], sel: int = 0) -> void:
	# The blank template has no base track. Only its user rail graph is editable.
	_dragging = false
	_hover_idx = -1
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	if route_doc != null and route_doc.route_id == "blank":
		points.clear()
	else:
		points = p.duplicate()
	selected = clampi(sel, 0, maxi(points.size() - 1, 0))
	queue_redraw()

func select(idx: int) -> void:
	selected = clampi(idx, 0, maxi(points.size() - 1, 0))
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

func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t * t * t)

var route_doc: JHRailRouteDoc

func _draw_rail_links() -> void:
	if route_doc != null:
		for edge in route_doc.rail_links:
			draw_line(world_to_local(route_doc.rail_pos(edge[0])),world_to_local(route_doc.rail_pos(edge[1])),Color(0.3,1,0.65),2,true)
		for pt in route_doc.rail_nodes.values():
			draw_circle(world_to_local(pt),4,Color(0.35,1,0.56))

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
	# 同心圆刻度与十字轴
	for ring in [112.5, 225.0, 337.5, 450.0]:
		var rr: float = ring * sc
		draw_arc(center, rr, 0.0, TAU, 64, Color(1, 1, 1, 0.075), 1.0, true)
	draw_line(center + Vector2(-450.0 * sc, 0), center + Vector2(450.0 * sc, 0), Color(1, 1, 1, 0.07), 1.0, true)
	draw_line(center + Vector2(0, -450.0 * sc), center + Vector2(0, 450.0 * sc), Color(1, 1, 1, 0.07), 1.0, true)
	draw_arc(center, 3.0, 0.0, TAU, 16, Color(1, 1, 1, 0.25), 1.0, true)
	if points.size() < 2:
		_draw_rail_links()
		return
	# 控制多边形细虚线
	var n := points.size()
	var closed := route_doc==null or not JHCatalog.is_open_line(route_doc.route_id)
	for i in range(n if closed else n-1):
		var a := world_to_local(points[i])
		var b := world_to_local(points[(i + 1) % n])
		draw_dashed_line(a, b, Color(0.80, 0.90, 1.0, 0.22), 1.0, 4.0, true, true)
	# 平滑预览曲线
	var poly := PackedVector2Array()
	for i in range(n if closed else n-1):
		var p0 := points[(i - 1 + n) % n]
		var p1 := points[i]
		var p2 := points[(i + 1) % n]
		var p3 := points[(i + 2) % n]
		if not closed:
			if i==0: p0 = p1*2-p2
			if i==n-2: p3 = p2*2-p1
		for k in 10:
			var t := float(k) / 10.0
			poly.append(world_to_local(_catmull(p0, p1, p2, p3, t)))
	poly.append(world_to_local(points[0 if closed else -1]))
	draw_polyline(poly, Color(0.03, 0.06, 0.10, 0.55), 5.0, true)
	draw_polyline(poly, Color(0.93, 0.97, 1.0, 0.92), 2.2, true)
	_draw_rail_links()
	# 手柄
	for i in n:
		var lp := world_to_local(points[i])
		var is_sel := i == selected
		var is_hov := i == _hover_idx
		if is_sel:
			draw_circle(lp, 10.0, Color(0.76, 0.89, 1.0, 0.22))
			draw_arc(lp, 10.0, 0.0, TAU, 24, Color(0.86, 0.94, 1.0, 0.92), 1.6, true)
		draw_circle(lp, 6.4 if (is_sel or is_hov) else 4.8, Color(0.025, 0.045, 0.07, 0.92))
		draw_circle(lp, 4.4 if (is_sel or is_hov) else 3.2, Color(0.96, 0.985, 1.0, 0.96))
	if fonts != null and selected >= 0 and selected < n:
		var sp := world_to_local(points[selected])
		var label := "P%d  %.0f, %.0f m" % [selected + 1, points[selected].x, points[selected].y]
		var fs := 12
		var tw := fonts.mono.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var tx := clampf(sp.x + 12.0, 12.0, size.x - tw - 20.0)
		var ty := clampf(sp.y - 12.0, 24.0, size.y - 12.0)
		var tb := StyleBoxFlat.new()
		tb.bg_color = Color(0.02, 0.035, 0.055, 0.82)
		tb.border_color = Color(1, 1, 1, 0.18)
		tb.set_border_width_all(1)
		tb.set_corner_radius_all(8)
		draw_style_box(tb, Rect2(tx - 7.0, ty - 15.0, tw + 14.0, 22.0))
		draw_string(fonts.mono, Vector2(tx, ty), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.93, 0.97, 1.0, 0.95))

func _nearest_index(lp: Vector2, max_dist: float = 16.0) -> int:
	var best := -1
	var best_d := max_dist
	for i in points.size():
		var d := world_to_local(points[i]).distance_to(lp)
		if d < best_d:
			best_d = d
			best = i
	return best

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var idx := _nearest_index(mb.position)
				if idx >= 0:
					_dragging = true
					selected = idx
					point_selected.emit(selected)
					mouse_default_cursor_shape = Control.CURSOR_DRAG
					queue_redraw()
					accept_event()
			elif _dragging:
				_dragging = false
				mouse_default_cursor_shape = Control.CURSOR_ARROW
				queue_redraw()
				edit_committed.emit()
				accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging and selected >= 0 and selected < points.size():
			var wp := local_to_world(mm.position)
			points[selected] = Vector2(clampf(wp.x, -440.0, 440.0), clampf(wp.y, -440.0, 440.0))
			points_preview_changed.emit()
			queue_redraw()
			accept_event()
		else:
			var h := _nearest_index(mm.position)
			if h != _hover_idx:
				_hover_idx = h
				mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if h >= 0 else Control.CURSOR_ARROW
				queue_redraw()
