class_name JHRailTrainDiagramViewport
extends Control
## 运行图地图绘制层：独立裁剪到图框内部。轨道、车站、多节编组都随画布缩放/平移重绘，
## 顶栏、图例、缩放工具栏不参与缩放，保证始终可读、可操作。

const PLOT_BG := Color("060a11")
const RAIL_BLUE := Color("2788ff")
const TEXT_COLOR := Color("eef4fb")
const TEXT_MUTED := Color("93a6bc")
const TRAIN_GRAY := Color("858e99")
const ACTIVE_GRAY := Color("b0bac6")

var _state: Dictionary = {}
var _last_label := ""
var _last_label_rect := Rect2()
var _train_style: StyleBoxFlat
var _active_style: StyleBoxFlat
var _tag_style: StyleBoxFlat
var _station_tag_style: StyleBoxFlat
var _body_font: SystemFont
var _display_font: SystemFont
var _mono_font: SystemFont
var _drawn_cars := 0
var _drawn_active_cars := 0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	set_process(false)
	_make_styles()

func _make_styles() -> void:
	_train_style = _rounded_box(TRAIN_GRAY, 3, Color.TRANSPARENT, 0)
	_active_style = _rounded_box(ACTIVE_GRAY, 3, Color.TRANSPARENT, 0)
	_tag_style = _rounded_box(Color("0b131e"), 6, Color("40536b"), 1)
	_station_tag_style = _rounded_box(Color(0.035, 0.06, 0.095, 0.94), 5, Color(0.18, 0.42, 0.72, 0.72), 1)

func _rounded_box(bg: Color, radius: int, border: Color, border_width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(border_width)
	sb.border_color = border
	sb.anti_aliasing = true
	return sb

func _ensure_fonts() -> void:
	if _body_font != null:
		return
	_body_font = SystemFont.new()
	_body_font.font_names = PackedStringArray(["Noto Sans SC", "Source Han Sans SC", "Microsoft YaHei UI", "PingFang SC", "DengXian", "sans-serif"])
	_body_font.font_weight = 500
	_display_font = SystemFont.new()
	_display_font.font_names = PackedStringArray(["Noto Sans SC", "Source Han Sans SC", "Microsoft YaHei UI", "PingFang SC", "sans-serif"])
	_display_font.font_weight = 800
	_mono_font = SystemFont.new()
	_mono_font.font_names = PackedStringArray(["Bahnschrift", "DIN Alternate", "Consolas", "monospace"])
	_mono_font.font_weight = 600

func _body() -> Font:
	_ensure_fonts()
	return _body_font

func _display() -> Font:
	_ensure_fonts()
	return _display_font

func _mono() -> Font:
	_ensure_fonts()
	return _mono_font

func set_state(state: Dictionary) -> void:
	_state = state
	queue_redraw()

func last_draw_info() -> Dictionary:
	return {
		"drawn_cars": _drawn_cars,
		"drawn_active_cars": _drawn_active_cars,
		"active_label": _last_label,
		"active_label_rect": _last_label_rect,
		"rail_layers": 1,
		"car_border_width": 0,
		"car_shadow_size": 0,
		"car_inner_details": 0,
	}

func _draw() -> void:
	_last_label = ""
	_last_label_rect = Rect2()
	_drawn_cars = 0
	_drawn_active_cars = 0
	if _state.is_empty():
		return
	var world_points: PackedVector2Array = _state.get("world_points", PackedVector2Array())
	if world_points.size() < 8:
		return
	_ensure_fonts()
	var zoom := float(_state.get("zoom", 1.0))
	var line_scale := clampf(sqrt(zoom), 1.0, 2.2)
	var points := _map_points(world_points)
	var center: Vector2 = _state.get("map_center", size * 0.5)
	var polyline := PackedVector2Array(points)
	if _state.closed:
		polyline.append(points[0])
	# 线路只画一层纯蓝色，不加发光、亮芯或描边。
	draw_polyline(polyline, RAIL_BLUE, 5.2 * line_scale, true)
	_draw_stations(points, center, zoom)

	for item in _state.other_trains:
		var rec: Dictionary = item
		var p_info := _draw_consist(
			points,
			float(rec.get("progress", 0.0)),
			int(rec.get("car_count", 1)),
			float(_state.get("other_car_w", 20.0)),
			float(_state.get("other_car_h", 9.0)),
			float(_state.get("other_step", 0.01)),
			false, rec.cars
		)
		_drawn_cars += int(p_info.get("drawn", 0))

	var active: Dictionary = _state.get("active_train", {})
	if not active.is_empty():
		var active_info := _draw_consist(
			points,
			float(active.get("progress", 0.0)),
			int(active.get("car_count", 1)),
			float(_state.get("active_car_w", 26.0)),
			float(_state.get("active_car_h", 12.0)),
			float(_state.get("active_step", 0.01)),
			true, active.cars
		)
		_drawn_cars += int(active_info.get("drawn", 0))
		_drawn_active_cars = int(active_info.get("drawn", 0))
		_draw_active_label(
			active_info,
			float(_state.get("active_car_w", 26.0)),
			float(_state.get("active_car_h", 12.0)),
			String(active.label)
		)

func _map_points(world_points: PackedVector2Array) -> PackedVector2Array:
	var bounds: Rect2 = _state.get("world_bounds", Rect2())
	var scale := float(_state.get("scale", 1.0))
	var center: Vector2 = _state.get("map_center", size * 0.5)
	var pan: Vector2 = _state.get("pan", Vector2.ZERO)
	var world_center := bounds.get_center()
	var pts := PackedVector2Array()
	pts.resize(world_points.size())
	for i in world_points.size():
		pts[i] = center + (world_points[i] - world_center) * scale + pan
	return pts

static func sample_track(points: PackedVector2Array, progress: float, closed: bool) -> Dictionary:
	var n := points.size()
	if n < 2:
		return {"pos": Vector2.ZERO, "tangent": Vector2.RIGHT}
	var f := fposmod(progress, 1.0) * n if closed else clampf(progress, 0, 1) * (n - 1)
	var i := mini(floori(f), n - 1 if closed else n - 2)
	var a := points[i]
	var b := points[(i + 1) % n]
	return {"pos": a.lerp(b, f - i), "tangent": (b - a).normalized()}

func _draw_stations(points: PackedVector2Array, center: Vector2, zoom: float) -> void:
	var track_length := float(_state.get("track_length", 1.0))
	var marker_scale := clampf(sqrt(zoom), 1.0, 2.1)
	for station in _state.stations:
		var p := float(station.progress)
		var s := sample_track(points, p, _state.closed)
		var pos: Vector2 = s["pos"]
		if not Rect2(Vector2.ZERO, size).grow(10.0).has_point(pos):
			continue
		var radial := pos - center
		if radial.length_squared() < 0.01:
			radial = Vector2.UP
		radial = radial.normalized()
		var label_radial := radial
		# 顶部站名若继续向外会被图框或列车压住，改为向环内让位。
		if radial.y < -0.45:
			label_radial = -radial
		draw_circle(pos, 9.5 * marker_scale, Color(PLOT_BG, 0.98))
		draw_circle(pos, 4.8 * minf(marker_scale, 1.8), RAIL_BLUE)
		var station_name := String(station.name)
		var distance_txt := "K%.2f" % (p * track_length / 1000.0)
		var name_w := _display().get_string_size(station_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var dist_w := _mono().get_string_size(distance_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		var bw := maxf(name_w, dist_w) + 18.0
		var bh := 37.0
		var target := pos + label_radial * (36.0 + 16.0 * marker_scale)
		var max_x := maxf(8.0, size.x - bw - 8.0)
		var max_y := maxf(34.0, size.y - bh - 8.0)
		var box_pos := Vector2(clampf(target.x - bw * 0.5, 8.0, max_x), clampf(target.y - bh * 0.5, 34.0, max_y))
		var box := Rect2(box_pos, Vector2(bw, bh))
		var edge := Vector2(clampf(pos.x, box.position.x, box.end.x), clampf(pos.y, box.position.y, box.end.y))
		draw_line(pos + label_radial * 9.0 * marker_scale, edge, Color(RAIL_BLUE, 0.58), 1.2, true)
		draw_style_box(_station_tag_style, box)
		draw_string(_display(), Vector2(box.position.x, box.position.y + 17.0), station_name, HORIZONTAL_ALIGNMENT_CENTER, bw, 12, TEXT_COLOR)
		draw_string(_mono(), Vector2(box.position.x, box.position.y + 31.0), distance_txt, HORIZONTAL_ALIGNMENT_CENTER, bw, 9, TEXT_MUTED)

func _sync_car_styles(car_h: float, active: bool) -> void:
	var radius := clampi(roundi(car_h * 0.16), 2, 10)
	var style := _active_style if active else _train_style
	style.set_corner_radius_all(radius)
	style.set_border_width_all(0)
	style.shadow_size = 0

func _draw_consist(points: PackedVector2Array, progress: float, car_count: int, car_w: float, car_h: float, step_progress: float, active: bool, cars: Array) -> Dictionary:
	var n := car_count
	_sync_car_styles(car_h, active)
	var view := Rect2(-car_w, -car_h, size.x + car_w * 2.0, size.y + car_h * 2.0)
	var drawn := 0
	for i in n:
		# 车头（i=0）朝线路前进方向，其余车厢依次挂在后方，每节独立取切线旋转。
		var car_progress := float(cars[i].progress) if not cars.is_empty() else progress - i * step_progress
		var sample := sample_track(points, car_progress, _state.closed)
		var pos: Vector2 = sample["pos"]
		if not view.has_point(pos):
			continue
		var tangent: Vector2 = sample["tangent"]
		var angle := atan2(tangent.y, tangent.x)
		draw_set_transform(pos, angle, Vector2.ONE)
		var width := car_w
		if not cars.is_empty() and n > 1:
			width = float(cars[i].length) * float(_state.scale)
		var height := minf(car_h, width * 0.62)
		_draw_car(Rect2(-width * 0.5, -height * 0.5, width, height), active)
		drawn += 1
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var center_sample := sample_track(points, progress, _state.closed)
	return {"center": center_sample["pos"], "tangent": center_sample["tangent"], "car_count": n, "drawn": drawn}

func _draw_car(rect: Rect2, active: bool) -> void:
	# 每节车厢只画纯灰小圆角矩形，无描边、阴影或内部装饰。
	draw_style_box(_active_style if active else _train_style, rect)


func _draw_active_label(active_info: Dictionary, active_w: float, active_h: float, label: String) -> void:
	if label.is_empty():
		return
	var pos: Vector2 = active_info.center
	var face := _display()
	var px := 18
	var width := ceilf(face.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x) + 26.0
	var extent := Vector2(width, 38)
	var bounds := Rect2(Vector2(10, 10), size - extent - Vector2(20, 20))
	var toolbar: Rect2 = _state.toolbar
	var anchor := pos.clamp(Vector2(3, 3), size - Vector2(3, 3))
	var margin := 12.0 + maxf(active_w, active_h) * 0.5
	var box := Rect2(Vector2.ZERO, extent)
	# 优先向上标注；靠近图框时换边，避开缩放工具栏和机车本身。
	for axis in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var target: Vector2 = anchor + axis * (extent * 0.5 + Vector2.ONE * margin) - extent * 0.5
		box.position = target.clamp(bounds.position, bounds.end)
		if not toolbar.intersects(box) and not box.grow(margin - 3).has_point(anchor):
			break
	if toolbar.intersects(box):
		box.position.y = toolbar.end.y + 8.0
	var edge := anchor.clamp(box.position, box.end)
	draw_line(anchor, edge, Color("9acaf2"), 1.6, true)
	draw_style_box(_tag_style, box)
	var baseline := (extent.y - face.get_height(px)) * 0.5 + face.get_ascent(px)
	draw_string(face, box.position + Vector2(0, baseline), label, HORIZONTAL_ALIGNMENT_CENTER, width, px, TEXT_COLOR)
	_last_label = label
	_last_label_rect = box
