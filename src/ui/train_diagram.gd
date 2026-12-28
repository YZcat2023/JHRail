class_name JHRailTrainDiagram
extends Control
## 控制中心“运行图”页：黑色制图底、蓝色铁路线路、由独立圆角车厢组成的灰色编组列车。
## 每个编组持车次属性（当前驾驶编组默认 559次）；地图位于可裁剪子控件内，
## 支持按钮、滚轮、拖拽缩放平移。

const BG_COLOR := Color("04060a")
const PLOT_BG := Color("060a11")
const PANEL_BG := Color("0a1019")
const GRID_MINOR := Color("0c1624")
const GRID_MAJOR := Color("122239")
const BORDER_COLOR := Color("1b2c42")
const RAIL_BLUE := Color("2788ff")
const TEXT_COLOR := Color("eef4fb")
const TEXT_WHITE := Color("ffffff")
const TEXT_MUTED := Color("8c9aab")
const TEXT_DIM := Color("5f6e80")
const TRAIN_GRAY := Color("858e99")
const ACTIVE_GRAY := Color("b0bac6")
const CAR_GAP_RATIO := 0.10
const CAR_RADIUS_RATIO := 0.16
const SAMPLE_COUNT := 192
const ZOOM_BUTTON_STEP := 0.5
const ZOOM_WHEEL_FACTOR := 1.16
const MIN_ZOOM := 1.0
const MAX_ZOOM := 5.0
const TOOLBAR_W := 258.0
const TOOLBAR_H := 64.0
var _route_id := ""
var _seed_value := 0
var _closed := false
var _stations := []
var _other_trains := []
var _track_length := 1.0
var _train_s := 0.0
var _clock_text := "10:30"
var _world_points := PackedVector2Array()
var _world_bounds := Rect2()
var _line_length := 1.0
var _last_geo_points := PackedVector2Array()
var _last_active_progress := 0.0
var _active_train_number := ""
var _active_consist: Consist
var _active_car_count := 0
var _zoom := 1.0
var _pan := Vector2.ZERO
var _dragging := false
var _drag_last := Vector2.ZERO

var _plot_style: StyleBoxFlat
var _train_style: StyleBoxFlat
var _active_style: StyleBoxFlat
var _toolbar_style: StyleBoxFlat
var _tag_style: StyleBoxFlat
var _station_tag_style: StyleBoxFlat
var _body_font: SystemFont
var _display_font: SystemFont
var _mono_font: SystemFont

var _viewport: JHRailTrainDiagramViewport
var toolbar_panel: Panel
var zoom_out_button: Button
var zoom_in_button: Button
var zoom_reset_button: Button
var zoom_label: Label

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	custom_minimum_size = Vector2(560, 420)
	set_process(false)
	_ensure_fonts()
	_make_styles()
	_build_controls()

func _make_styles() -> void:
	_plot_style = _rounded_box(PLOT_BG, 10, BORDER_COLOR, 1)
	_train_style = _rounded_box(TRAIN_GRAY, 3, Color.TRANSPARENT, 0)
	_active_style = _rounded_box(ACTIVE_GRAY, 3, Color.TRANSPARENT, 0)
	_toolbar_style = _rounded_box(Color(0.024, 0.038, 0.061, 0.96), 10, Color("283d58"), 1)
	_toolbar_style.shadow_color = Color(0.0, 0.0, 0.0, 0.48)
	_toolbar_style.shadow_size = 10
	_toolbar_style.shadow_offset = Vector2(0, 3)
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

func _toolbar_button_style(state: String) -> StyleBoxFlat:
	var bg := Color.TRANSPARENT
	var border := Color.TRANSPARENT
	if state == "hover":
		bg = Color("10243b")
		border = Color("3c78b8")
	elif state == "pressed":
		bg = Color("1a3c62")
		border = Color(RAIL_BLUE, 0.88)
	var sb := _rounded_box(bg, 7, border, 1)
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	return sb

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout_controls()

func _ready() -> void:
	_layout_controls()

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

func _make_toolbar_button(text: String, tip: String, font_size: int, width: float, font: Font) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(width, 52.0)
	b.size = Vector2(width, 52.0)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", TEXT_COLOR)
	b.add_theme_color_override("font_hover_color", TEXT_WHITE)
	b.add_theme_color_override("font_pressed_color", TEXT_WHITE)
	b.add_theme_color_override("font_disabled_color", TEXT_DIM)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		b.add_theme_stylebox_override(state, _toolbar_button_style(state))
	return b

func _build_controls() -> void:
	_viewport = JHRailTrainDiagramViewport.new()
	_viewport.name = "MapViewport"
	add_child(_viewport)
	toolbar_panel = Panel.new()
	toolbar_panel.name = "ZoomToolbar"
	toolbar_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	toolbar_panel.add_theme_stylebox_override("panel", _toolbar_style)
	add_child(toolbar_panel)
	zoom_out_button = _make_toolbar_button("−", "缩小（滚轮向下）", 20, 52.0, _mono())
	zoom_out_button.name = "ZoomOutButton"
	zoom_in_button = _make_toolbar_button("+", "放大（滚轮向上）", 20, 52.0, _mono())
	zoom_in_button.name = "ZoomInButton"
	zoom_reset_button = _make_toolbar_button("适应", "复位全图（双击画布）", 13, 60.0, _body())
	zoom_reset_button.name = "ZoomResetButton"
	zoom_label = Label.new()
	zoom_label.name = "ZoomLabel"
	zoom_label.text = "100%"
	zoom_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	zoom_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	zoom_label.custom_minimum_size = Vector2(64.0, 52.0)
	zoom_label.size = Vector2(64.0, 52.0)
	zoom_label.add_theme_font_override("font", _mono())
	zoom_label.add_theme_font_size_override("font_size", 14)
	zoom_label.add_theme_color_override("font_color", TEXT_MUTED)
	toolbar_panel.add_child(zoom_out_button)
	toolbar_panel.add_child(zoom_label)
	toolbar_panel.add_child(zoom_in_button)
	toolbar_panel.add_child(zoom_reset_button)
	zoom_out_button.pressed.connect(_on_zoom_out_pressed)
	zoom_in_button.pressed.connect(_on_zoom_in_pressed)
	zoom_reset_button.pressed.connect(reset_view)
	_layout_controls()

func _layout_controls() -> void:
	if _viewport == null:
		return
	var plot := _plot_rect()
	var map_rect := plot.grow(-1.0)
	_viewport.position = map_rect.position
	_viewport.size = map_rect.size
	var tr := _toolbar_rect()
	toolbar_panel.position = tr.position
	toolbar_panel.size = tr.size
	var pad := 6.0
	var gap := 6.0
	var button_y := pad
	zoom_out_button.position = Vector2(pad, button_y)
	zoom_out_button.size = Vector2(52.0, 52.0)
	zoom_label.position = Vector2(pad + 52.0 + gap, button_y)
	zoom_label.size = Vector2(64.0, 52.0)
	zoom_in_button.position = Vector2(pad + 52.0 + gap + 64.0 + gap, button_y)
	zoom_in_button.size = Vector2(52.0, 52.0)
	zoom_reset_button.position = Vector2(pad + 52.0 + gap + 64.0 + gap + 52.0 + gap, button_y)
	zoom_reset_button.size = Vector2(60.0, 52.0)
	_sync_viewport_state()
	_sync_view_chrome()
	queue_redraw()

func _plot_rect() -> Rect2:
	return Rect2(Vector2.ZERO, size)

func _toolbar_rect() -> Rect2:
	var plot := _plot_rect()
	return Rect2(plot.end.x - TOOLBAR_W - 10.0, plot.position.y + 10.0, TOOLBAR_W, TOOLBAR_H)

func get_plot_rect() -> Rect2:
	return _plot_rect()

func set_theme_ref(t: JHRailMillenniumTheme) -> void:
	# 运行图使用固定黑 / 蓝 / 灰令牌，不随操作台主题改写；保留接口便于统一接入。
	if t != null:
		queue_redraw()

func _active_train_label() -> String:
	return "%s次" % _active_train_number if _active_train_number != "" else ""

func set_route_info(info: Dictionary) -> void:
	_route_id = String(info.get("route_id", ""))
	_seed_value = int(info.get("seed", 0))
	var track := info.get("diagram_track") as TrackPath
	var previous := _world_points
	_world_points = PackedVector2Array()
	_stations.clear()
	_closed = false
	_world_bounds = Rect2()
	_line_length = 1.0
	if track != null and track.length > 0.0:
		_closed = track.curve.closed
		_track_length = track.length
		# 等里程采样；开线包含终点，环线的接缝只绘一次。
		var intervals := SAMPLE_COUNT if _closed else SAMPLE_COUNT - 1
		for i in SAMPLE_COUNT:
			var pos := track.curve.sample_baked(track.length * i / intervals, true)
			var point := Vector2(pos.x, pos.z)
			_world_points.append(point)
			_world_bounds = Rect2(point, Vector2.ZERO) if i == 0 else _world_bounds.expand(point)
		_line_length = track.length
		for station in info.get("stations", []):
			if station is Dictionary and station.has("s") and not String(station.get("name", "")).is_empty():
				_stations.append({"name": station.name, "progress": _progress(station.s)})
	if previous != _world_points:
		_other_trains.clear()
		_active_consist = null
		_active_car_count = 0
		_active_train_number = ""
		_zoom = 1.0
		_pan = Vector2.ZERO
	_last_active_progress = _progress(_train_s)
	_after_view_changed()

func _progress(s: float) -> float:
	return fposmod(s / _track_length, 1.0) if _closed else clampf(s / _track_length, 0.0, 1.0)

func update_state(d: Dictionary) -> void:
	_train_s = float(d.get("s", _train_s))
	_clock_text = String(d.get("hour", _clock_text))
	_active_consist = d.get("diagram_consist") as Consist
	if _active_consist != null:
		_active_train_number = _active_consist.train_number.strip_edges().trim_suffix("次")
		_active_car_count = _active_consist.vehicles.size()
	else:
		_active_train_number = String(d.get("train_number", _active_train_number)).strip_edges().trim_suffix("次")
		_active_car_count = maxi(0, int(d.get("vehicle_count", _active_car_count)))
	_last_active_progress = _progress(_train_s)
	_other_trains.clear()
	for train in d.get("diagram_trains", []):
		var consist := train.get("consist") as Consist
		var number := consist.train_number if consist != null else String(train.get("train_number", "")).trim_suffix("次")
		var count := consist.vehicles.size() if consist != null else int(train.get("car_count", 0))
		if count <= 0 or _world_points.is_empty():
			continue
		_other_trains.append({
			"train_number": number, "train_number_label": number + "次" if number != "" else "",
			"progress": _progress(train.s), "car_count": count, "active": false,
			"cars": _car_positions(consist, train.s, train.get("reverse_line", false)),
		})
	_sync_viewport_state()

func _car_positions(consist: Consist, head_s: float, reverse_line := false) -> Array:
	var cars := []
	if consist != null:
		var offsets := consist.placement_offsets()
		for i in offsets.size():
			var offset := float(offsets[i])
			var s := head_s + offset if reverse_line else head_s - offset
			cars.append({"progress": _progress(s), "length": consist.vehicles[i].length_m})
	return cars

func _active_record() -> Dictionary:
	if _active_car_count == 0 or _world_points.is_empty():
		return {}
	return {
		"train_number": _active_train_number,
		"train_number_label": _active_train_label(),
		"label": _active_train_label(),
		"cars": _car_positions(_active_consist, _train_s),
		"car_count": _active_car_count,
		"progress": _last_active_progress,
		"active": true,
	}

func get_render_info() -> Dictionary:
	var plot := _plot_rect()
	var metrics := _map_metrics(plot)
	var trains := _other_trains.duplicate(true)
	var active := _active_record()
	if not active.is_empty():
		trains.append(active)
	return {
		"background": BG_COLOR,
		"rail_color": RAIL_BLUE,
		"rail_layer_count": 1,
		"rail_glow": false,
		"rail_core": false,
		"train_fill": TRAIN_GRAY,
		"active_fill": ACTIVE_GRAY,
		"train_border_width": 0,
		"active_border_width": 0,
		"train_shadow_size": 0,
		"active_shadow_size": 0,
		"car_inner_details": 0,
		"car_gap_ratio": CAR_GAP_RATIO,
		"car_radius_ratio": CAR_RADIUS_RATIO,
		"train_corner_radius": int(metrics["other_radius"]),
		"active_corner_radius": int(metrics["active_radius"]),
		"track_points": _last_geo_points.size(),
		"world_points": _world_points.size(),
		"train_count": trains.size(),
		"station_count": _stations.size(),
		"closed": _closed,
		"active_progress": _last_active_progress,
		"route_id": _route_id,
		"seed": _seed_value,
		"clock": _clock_text,
		"train_number": _active_train_number,
		"train_number_label": _active_train_label(),
		"active_car_count": _active_car_count,
		"trains": trains,
		"zoom": _zoom,
		"zoom_percent": int(round(_zoom * 100.0)),
		"pan": _pan,
		"min_zoom": MIN_ZOOM,
		"max_zoom": MAX_ZOOM,
		"base_geometry_scale": float(metrics["base_scale"]),
		"geometry_scale": float(metrics["scale"]),
		"active_car_length_px": float(metrics["active_car_w"]),
		"active_car_height_px": float(metrics["active_car_h"]),
		"active_car_gap_px": float(metrics["active_gap"]),
		"other_car_length_px": float(metrics["other_car_w"]),
		"other_car_height_px": float(metrics["other_car_h"]),
		"other_car_gap_px": float(metrics["other_gap"]),
		"plot_rect": plot,
		"viewport_clipped": _viewport.clip_contents if _viewport != null else false,
		"viewport_draw": _viewport.last_draw_info() if _viewport != null else {},
	}

func _map_metrics(plot: Rect2) -> Dictionary:
	var map_rect := plot.grow(-1.0)
	var pad_x := 76.0 if plot.size.x >= 520.0 else 52.0
	var pad_top := 44.0
	var pad_bottom := 56.0
	var inside := Rect2(pad_x, pad_top, maxf(map_rect.size.x - pad_x * 2.0, 80.0), maxf(map_rect.size.y - pad_top - pad_bottom, 80.0))
	var base_scale := minf(inside.size.x / maxf(_world_bounds.size.x, 0.01), inside.size.y / maxf(_world_bounds.size.y, 0.01))
	var center := inside.get_center()
	var map_scale := base_scale * _zoom
	var active_base_w := clampf(plot.size.x * 0.034, 22.0, 30.0)
	var active_w := active_base_w * _zoom
	var active_h := active_w * 0.46
	var other_w := active_base_w * 0.78 * _zoom
	var other_h := other_w * 0.46
	var gap_ratio := CAR_GAP_RATIO
	var base_loop := maxf(_line_length * base_scale, 1.0)
	var active_step := (active_base_w * (1.0 + gap_ratio)) / base_loop
	var other_step := (active_base_w * 0.78 * (1.0 + gap_ratio)) / base_loop
	return {
		"plot": plot,
		"map_rect": map_rect,
		"inside": inside,
		"base_scale": base_scale,
		"scale": map_scale,
		"center": center,
		"active_car_w": active_w,
		"active_car_h": active_h,
		"active_gap": active_w * gap_ratio,
		"active_step": active_step,
		"other_car_w": other_w,
		"other_car_h": other_h,
		"other_gap": other_w * gap_ratio,
		"other_step": other_step,
		"active_radius": clampi(roundi(active_h * CAR_RADIUS_RATIO), 2, 10),
		"other_radius": clampi(roundi(other_h * CAR_RADIUS_RATIO), 2, 10),
	}

func _map_points(metrics: Dictionary) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(_world_points.size())
	var world_center := _world_bounds.get_center()
	var center: Vector2 = metrics["center"]
	var scale := float(metrics["scale"])
	for i in _world_points.size():
		pts[i] = center + (_world_points[i] - world_center) * scale + _pan
	return pts

func _clamp_pan() -> void:
	var metrics := _map_metrics(_plot_rect())
	var inside: Rect2 = metrics["inside"]
	var base_scale := float(metrics["base_scale"])
	var half_world := Vector2(_world_bounds.size.x, _world_bounds.size.y) * base_scale * _zoom * 0.5
	var max_x := maxf(half_world.x - inside.size.x * 0.5, 0.0)
	var max_y := maxf(half_world.y - inside.size.y * 0.5, 0.0)
	_pan.x = clampf(_pan.x, -max_x, max_x)
	_pan.y = clampf(_pan.y, -max_y, max_y)

func _sync_viewport_state() -> void:
	if _viewport == null:
		return
	var plot := _plot_rect()
	var metrics := _map_metrics(plot)
	_last_geo_points = _map_points(metrics)
	_viewport.set_state({
		"world_points": _world_points,
		"world_bounds": _world_bounds,
		"map_center": metrics["center"],
		"toolbar": _toolbar_rect().grow(6.0),
		"scale": metrics["scale"],
		"pan": _pan,
		"zoom": _zoom,
		"stations": _stations,
		"closed": _closed,
		"track_length": _track_length,
		"active_train": _active_record(),
		"other_trains": _other_trains,
		"active_car_w": metrics["active_car_w"],
		"active_car_h": metrics["active_car_h"],
		"active_step": metrics["active_step"],
		"other_car_w": metrics["other_car_w"],
		"other_car_h": metrics["other_car_h"],
		"other_step": metrics["other_step"],
	})

func _sync_view_chrome() -> void:
	if zoom_label == null:
		return
	zoom_label.text = "%d%%" % int(round(_zoom * 100.0))
	zoom_label.add_theme_color_override("font_color", TEXT_COLOR if _zoom > 1.001 else TEXT_MUTED)
	if zoom_out_button != null:
		zoom_out_button.disabled = _zoom <= MIN_ZOOM + 0.001
	if zoom_in_button != null:
		zoom_in_button.disabled = _zoom >= MAX_ZOOM - 0.001
	if zoom_reset_button != null:
		zoom_reset_button.disabled = _zoom <= MIN_ZOOM + 0.001 and _pan.length_squared() < 0.01

func _after_view_changed() -> void:
	_sync_view_chrome()
	_sync_viewport_state()
	queue_redraw()

func _apply_zoom(target: float, anchor: Vector2, anchored: bool) -> void:
	var next := clampf(target, MIN_ZOOM, MAX_ZOOM)
	if is_equal_approx(next, _zoom):
		return
	if anchored:
		var metrics := _map_metrics(_plot_rect())
		var map_rect: Rect2 = metrics["map_rect"]
		var center := map_rect.position + (metrics["center"] as Vector2)
		var q := (anchor - center - _pan) / _zoom
		_pan = anchor - center - q * next
	_zoom = next
	_clamp_pan()
	_after_view_changed()

func set_zoom(target: float) -> void:
	_apply_zoom(target, Vector2.ZERO, false)

func zoom_by(factor: float, anchor: Vector2 = Vector2.ZERO, anchored: bool = false) -> void:
	if factor <= 0.0:
		return
	_apply_zoom(_zoom * factor, anchor, anchored)

func pan_by(delta: Vector2) -> void:
	_pan += delta
	_clamp_pan()
	_after_view_changed()

func pan_to(offset: Vector2) -> void:
	_pan = offset
	_clamp_pan()
	_after_view_changed()

func reset_view() -> void:
	_zoom = 1.0
	_pan = Vector2.ZERO
	_dragging = false
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	_after_view_changed()

func focus_active(target_zoom: float) -> void:
	var next := clampf(target_zoom, MIN_ZOOM, MAX_ZOOM)
	var metrics := _map_metrics(_plot_rect())
	var base_scale := float(metrics["base_scale"])
	var sample := JHRailTrainDiagramViewport.sample_track(_world_points, _last_active_progress, _closed)
	var world_pos: Vector2 = sample["pos"]
	var offset := (world_pos - _world_bounds.get_center()) * base_scale
	_zoom = next
	_pan = -offset * next
	_clamp_pan()
	_after_view_changed()

func _on_zoom_in_pressed() -> void:
	set_zoom(_zoom + ZOOM_BUTTON_STEP)

func _on_zoom_out_pressed() -> void:
	set_zoom(_zoom - ZOOM_BUTTON_STEP)

func _gui_input(event: InputEvent) -> void:
	var plot := _plot_rect()
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			if plot.has_point(mb.position):
				zoom_by(ZOOM_WHEEL_FACTOR, mb.position, true)
				accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			if plot.has_point(mb.position):
				zoom_by(1.0 / ZOOM_WHEEL_FACTOR, mb.position, true)
				accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and mb.double_click and plot.has_point(mb.position):
			reset_view()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed and plot.has_point(mb.position):
				_dragging = true
				_drag_last = mb.position
				mouse_default_cursor_shape = Control.CURSOR_DRAG
				accept_event()
			elif not mb.pressed and _dragging:
				_dragging = false
				mouse_default_cursor_shape = Control.CURSOR_ARROW
				accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		pan_by(mm.relative)
		accept_event()

func _draw() -> void:
	if size.x >= 160 and size.y >= 160:
		_draw_plot_base(_plot_rect())

func _draw_plot_base(plot: Rect2) -> void:
	draw_style_box(_plot_style, plot)
	var inner := plot.grow(-1.0)
	var grid_step := 36.0
	var col := 0
	var x := inner.position.x + grid_step
	while x < inner.end.x:
		var major := col % 4 == 0
		draw_line(Vector2(x, inner.position.y), Vector2(x, inner.end.y), GRID_MAJOR if major else GRID_MINOR, 1.0)
		x += grid_step
		col += 1
	var row := 0
	var y := inner.position.y + grid_step
	while y < inner.end.y:
		var major_y := row % 4 == 0
		draw_line(Vector2(inner.position.x, y), Vector2(inner.end.x, y), GRID_MAJOR if major_y else GRID_MINOR, 1.0)
		y += grid_step
		row += 1
