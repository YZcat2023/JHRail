class_name JHRailTrainDiagram
extends Control
## 控制中心“运行图”页：黑色制图底、蓝色铁路线路、由独立圆角车厢组成的灰色编组列车。
## 每个编组持车次属性（当前驾驶编组默认 559次）；地图位于可裁剪子控件内，
## 支持按钮、滚轮、拖拽缩放平移，顶栏和图例保持固定尺寸。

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
const PLANNED_TRAIN_COUNT := 8
const PERIOD_MINUTES := 80.0
const ZOOM_BUTTON_STEP := 0.5
const ZOOM_WHEEL_FACTOR := 1.16
const MIN_ZOOM := 1.0
const MAX_ZOOM := 5.0
const TOOLBAR_W := 258.0
const TOOLBAR_H := 64.0
const STATION_PROGRESS := [0.005, 0.255, 0.505, 0.755]
const PLANNED_CONSIST_SPECS := [
	{"number": "601", "cars": 4},
	{"number": "602", "cars": 5},
	{"number": "603", "cars": 4},
	{"number": "604", "cars": 5},
	{"number": "605", "cars": 4},
	{"number": "606", "cars": 5},
	{"number": "607", "cars": 4},
	{"number": "608", "cars": 5},
]
const STATION_SETS := {
	"jinghu_2000": ["千禧站", "春晓站", "长河站", "望江站"],
	"chengyu_1999": ["渝州站", "山城站", "嘉陵站", "朝天站"],
	"guangnan_2001": ["晨光站", "海风站", "银湾站", "南国站"],
}

var _route_id := "jinghu_2000"
var _route_code := "JH-2000"
var _route_name := "京沪·千禧试验线"
var _seed_value := 20261215
var _track_length := 1.0
var _train_s := 0.0
var _speed_kmh := 0.0
var _clock_minutes := 630.0
var _clock_text := "10:30"
var _world_points := PackedVector2Array()
var _world_bounds := Rect2()
var _world_loop_length := 1.0
var _last_geo_points := PackedVector2Array()
var _last_train_count := 0
var _last_planned_count := 0
var _opposing_s := 0.0
var _last_active_progress := 0.0
var _active_train_number: String = Consist.DEFAULT_TRAIN_NUMBER
var _active_car_count := 4
var _planned_consists: Array = []
var _zoom := 1.0
var _pan := Vector2.ZERO
var _dragging := false
var _drag_last := Vector2.ZERO

var _panel_style: StyleBoxFlat
var _plot_style: StyleBoxFlat
var _train_style: StyleBoxFlat
var _active_style: StyleBoxFlat
var _mini_train_style: StyleBoxFlat
var _mini_active_style: StyleBoxFlat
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
	_build_planned_consists()
	_rebuild_track()
	_build_controls()

func _make_styles() -> void:
	_panel_style = _rounded_box(PANEL_BG, 8, BORDER_COLOR, 1)
	_plot_style = _rounded_box(PLOT_BG, 10, BORDER_COLOR, 1)
	_train_style = _rounded_box(TRAIN_GRAY, 3, Color.TRANSPARENT, 0)
	_active_style = _rounded_box(ACTIVE_GRAY, 3, Color.TRANSPARENT, 0)
	_mini_train_style = _rounded_box(TRAIN_GRAY, 2, Color.TRANSPARENT, 0)
	_mini_active_style = _rounded_box(ACTIVE_GRAY, 2, Color.TRANSPARENT, 0)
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

func _build_planned_consists() -> void:
	_planned_consists.clear()
	for item in PLANNED_CONSIST_SPECS:
		var spec: Dictionary = item
		var consist := Consist.ss1_passenger(int(spec["cars"]) - 1, String(spec["number"]))
		_planned_consists.append({
			"consist": consist,
			"train_number": consist.train_number,
			"train_number_label": consist.train_number_label(),
			"car_count": consist.vehicles.size(),
		})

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

func _layout_snapshot() -> Dictionary:
	var margin := 16.0
	var w := size.x
	var show_side := w >= 900.0
	var side_gap := 14.0
	var side_w := 232.0 if show_side else 0.0
	var plot_y := 78.0
	var plot_w := maxf(w - margin * 2.0 - (side_w + side_gap if show_side else 0.0), 180.0)
	var plot_h := maxf(size.y - plot_y - margin, 160.0)
	var plot := Rect2(margin, plot_y, plot_w, plot_h)
	return {
		"show_side": show_side,
		"plot": plot,
		"side_rect": Rect2(plot.end.x + side_gap, plot_y, side_w, plot_h) if show_side else Rect2(),
	}

func _plot_rect() -> Rect2:
	var layout := _layout_snapshot()
	return layout["plot"]

func _toolbar_rect() -> Rect2:
	var plot := _plot_rect()
	return Rect2(plot.end.x - TOOLBAR_W - 10.0, plot.position.y + 10.0, TOOLBAR_W, TOOLBAR_H)

func get_plot_rect() -> Rect2:
	return _plot_rect()

func set_theme_ref(t: JHRailMillenniumTheme) -> void:
	# 运行图使用固定黑 / 蓝 / 灰令牌，不随操作台主题改写；保留接口便于统一接入。
	if t != null:
		queue_redraw()

func _clean_train_number(value: String) -> String:
	var cleaned := value.strip_edges().trim_suffix("次")
	return cleaned if cleaned != "" else Consist.DEFAULT_TRAIN_NUMBER

func _active_train_label() -> String:
	return "%s次" % _active_train_number

func set_route_info(info: Dictionary) -> void:
	var route_id := String(info.get("route_id", _route_id))
	var code := String(info.get("code", _route_code))
	var route_name := String(info.get("name", _route_name))
	var seed_value := int(info.get("seed", _seed_value))
	var changed := route_id != _route_id or seed_value != _seed_value
	_route_code = code
	_route_name = route_name
	_track_length = maxf(float(info.get("length", info.get("track_len", _track_length))), 1.0)
	if changed:
		_route_id = route_id
		_seed_value = seed_value
		_rebuild_track()
	else:
		_route_id = route_id
	_last_active_progress = float(fposmod(_train_s / _track_length, 1.0))
	_refresh_train_counts()
	if _viewport != null:
		_sync_viewport_state()
		_sync_view_chrome()
	queue_redraw()

func update_state(d: Dictionary) -> void:
	_opposing_s = float(d.get("opposing_s",0.0))
	_track_length = maxf(float(d.get("track_len", _track_length)), 1.0)
	_train_s = float(d.get("s", _train_s))
	_speed_kmh = float(d.get("speed_kmh", _speed_kmh))
	if d.has("train_number"):
		_active_train_number = _clean_train_number(String(d.get("train_number", _active_train_number)))
	if d.has("vehicle_count"):
		_active_car_count = clampi(int(d.get("vehicle_count", _active_car_count)), 1, 16)
	var hour_text := String(d.get("hour", _clock_text))
	if hour_text != "":
		_clock_text = hour_text
		var parts := hour_text.split(":")
		if parts.size() >= 2:
			_clock_minutes = float(int(parts[0])) * 60.0 + float(int(parts[1]))
	_last_active_progress = float(fposmod(_train_s / _track_length, 1.0))
	_refresh_train_counts()
	if _viewport != null:
		_sync_viewport_state()
	if visible:
		queue_redraw()

func _refresh_train_counts() -> void:
	_last_planned_count = 1 if _route_id == "qingling" else PLANNED_TRAIN_COUNT
	_last_train_count = _last_planned_count + 1

func get_render_info() -> Dictionary:
	var plot := _plot_rect()
	var metrics := _map_metrics(plot)
	var planned_records := _planned_records()
	var trains: Array = []
	var planned_car_counts: Array = []
	for rec in planned_records:
		var item: Dictionary = rec
		trains.append({
			"train_number": String(item["train_number"]),
			"train_number_label": String(item["label"]),
			"car_count": int(item["car_count"]),
			"progress": float(item["progress"]),
			"active": false,
		})
		planned_car_counts.append(int(item["car_count"]))
	trains.append({
		"train_number": _active_train_number,
		"train_number_label": _active_train_label(),
		"car_count": _active_car_count,
		"progress": _last_active_progress,
		"active": true,
	})
	_last_planned_count = planned_records.size()
	_last_train_count = trains.size()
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
		"train_corner_radius": int(metrics["planned_radius"]),
		"active_corner_radius": int(metrics["active_radius"]),
		"track_points": _last_geo_points.size(),
		"world_points": _world_points.size(),
		"train_count": _last_train_count,
		"planned_count": _last_planned_count,
		"active_progress": _last_active_progress,
		"route_id": _route_id,
		"seed": _seed_value,
		"clock": _clock_text,
		"train_number": _active_train_number,
		"train_number_label": _active_train_label(),
		"active_car_count": _active_car_count,
		"planned_car_counts": planned_car_counts,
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
		"planned_car_length_px": float(metrics["planned_car_w"]),
		"planned_car_height_px": float(metrics["planned_car_h"]),
		"planned_car_gap_px": float(metrics["planned_gap"]),
		"plot_rect": plot,
		"viewport_clipped": _viewport.clip_contents if _viewport != null else false,
		"viewport_draw": _viewport.last_draw_info() if _viewport != null else {},
	}

func _rebuild_track() -> void:
	var path := TrackPath.new()
	path.generate(_seed_value)
	_world_points = PackedVector2Array()
	_world_points.resize(SAMPLE_COUNT)
	for i in SAMPLE_COUNT:
		var p := path.curve.sample_baked(path.length * float(i) / float(SAMPLE_COUNT), true)
		_world_points[i] = Vector2(p.x, p.z)
	var min_p := _world_points[0]
	var max_p := _world_points[0]
	for p in _world_points:
		min_p.x = minf(min_p.x, p.x)
		min_p.y = minf(min_p.y, p.y)
		max_p.x = maxf(max_p.x, p.x)
		max_p.y = maxf(max_p.y, p.y)
	_world_bounds = Rect2(min_p, max_p - min_p)
	_world_loop_length = 0.0
	for i in _world_points.size():
		_world_loop_length += _world_points[i].distance_to(_world_points[(i + 1) % _world_points.size()])
	_world_loop_length = maxf(_world_loop_length, 1.0)
	if _track_length <= 1.0:
		_track_length = maxf(path.length, 1.0)
	_zoom = 1.0
	_pan = Vector2.ZERO
	_refresh_train_counts()
	_last_active_progress = float(fposmod(_train_s / _track_length, 1.0))

func _station_names() -> Array:
	return JHCatalog.station_names(_route_id)

func _planned_progresses() -> PackedFloat32Array:
	var result := PackedFloat32Array()
	var route_phase := float(absi(hash(_route_id)) % 997) / 997.0
	var base: float = float(fposmod(_clock_minutes / PERIOD_MINUTES + route_phase, 1.0))
	# 当前驾驶列车前后留出安全间隔，再把 8 列图定编组等距铺在其余环线上。
	var guard := 0.085
	var span := 1.0 - guard * 2.0
	for i in PLANNED_TRAIN_COUNT:
		var slot_phase: float = float(fposmod(base + (float(i) + 0.5) / float(PLANNED_TRAIN_COUNT), 1.0))
		var p: float = float(fposmod(_last_active_progress + guard + slot_phase * span, 1.0))
		result.append(p)
	return result

func _planned_records() -> Array:
	if _route_id == "qingling":
		return [{"train_number":"单5701","label":"单5701次","car_count":1,"progress":_opposing_s/_track_length,"active":false}]
	var progresses := _planned_progresses()
	var out: Array = []
	for i in mini(progresses.size(), _planned_consists.size()):
		var rec: Dictionary = _planned_consists[i]
		out.append({
			"train_number": String(rec["train_number"]),
			"label": String(rec["train_number_label"]),
			"car_count": int(rec["car_count"]),
			"progress": float(progresses[i]),
			"active": false,
		})
	return out

func _sample_track(points: PackedVector2Array, progress: float) -> Dictionary:
	var n := points.size()
	if n < 3:
		return {"pos": Vector2.ZERO, "tangent": Vector2.RIGHT}
	var f: float = float(fposmod(progress, 1.0)) * float(n)
	var i0 := int(floor(f)) % n
	var i1 := (i0 + 1) % n
	var a: float = f - floorf(f)
	var p := points[i0].lerp(points[i1], a)
	var prev := points[posmod(i0 - 1, n)]
	var nxt := points[(i1 + 1) % n]
	var tangent := (nxt - prev).normalized()
	if tangent.length_squared() < 0.01:
		tangent = Vector2.RIGHT
	return {"pos": p, "tangent": tangent}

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
	var planned_w := active_base_w * 0.78 * _zoom
	var planned_h := planned_w * 0.46
	var gap_ratio := CAR_GAP_RATIO
	var base_loop := maxf(_world_loop_length * base_scale, 1.0)
	var active_step := (active_base_w * (1.0 + gap_ratio)) / base_loop
	var planned_step := (active_base_w * 0.78 * (1.0 + gap_ratio)) / base_loop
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
		"planned_car_w": planned_w,
		"planned_car_h": planned_h,
		"planned_gap": planned_w * gap_ratio,
		"planned_step": planned_step,
		"active_radius": clampi(roundi(active_h * CAR_RADIUS_RATIO), 2, 10),
		"planned_radius": clampi(roundi(planned_h * CAR_RADIUS_RATIO), 2, 10),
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
		"scale": metrics["scale"],
		"pan": _pan,
		"zoom": _zoom,
		"station_names": _station_names(),
		"stops": JHCatalog.station_progress(_route_id),
		"track_length": _track_length,
		"active_train": {
			"progress": _last_active_progress,
			"car_count": _active_car_count,
			"label": "%s · 当前驾驶" % _active_train_label(),
			"train_number": _active_train_number,
		},
		"planned_trains": _planned_records(),
		"active_car_w": metrics["active_car_w"],
		"active_car_h": metrics["active_car_h"],
		"active_step": metrics["active_step"],
		"planned_car_w": metrics["planned_car_w"],
		"planned_car_h": metrics["planned_car_h"],
		"planned_step": metrics["planned_step"],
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
	var sample := _sample_track(_world_points, _last_active_progress)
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
	var w := size.x
	var h := size.y
	draw_rect(Rect2(Vector2.ZERO, size), BG_COLOR, true)
	if w < 160.0 or h < 160.0:
		return
	draw_rect(Rect2(0.0, 0.0, w, 66.0), Color("070b12"), true)
	draw_line(Vector2(0.0, 68.0), Vector2(w, 68.0), Color("17263a"), 1.0, true)
	var margin := 16.0
	_draw_metric_cards(Rect2(margin, 11.0, w - margin * 2.0, 46.0))
	var layout := _layout_snapshot()
	var plot: Rect2 = layout["plot"]
	_draw_plot_base(plot)
	if bool(layout["show_side"]):
		_draw_side_panel(layout["side_rect"])
	# 底部注记不压线路主体；地图裁剪在独立子控件中，放大时不会覆盖顶栏或侧栏。
	var note := "非地理比例 · 纯蓝线 = 铁路线路 · 灰色小圆角矩形 = 多节编组 · 滚轮缩放 / 拖拽平移 / 双击复位"
	draw_string(_body(), Vector2(margin + 4.0, h - 5.0), note, HORIZONTAL_ALIGNMENT_LEFT, w - margin * 2.0, 10, TEXT_DIM)

func _draw_metric_cards(area: Rect2) -> void:
	var gap := 10.0
	var cw := (area.size.x - gap * 2.0) / 3.0
	var cards := [
		["当前线路 / ROUTE", _route_name, _route_code],
		["当前列车 / LIVE", _active_train_label(), "SS1 0809 · %.1f km/h" % _speed_kmh],
		["图定运行 / TIMETABLE", _clock_text, "对向单机 · 起动后 2 分钟" if _route_id=="qingling" else "图定 %d 列 · 10 分钟班距" % PLANNED_TRAIN_COUNT],
	]
	for i in cards.size():
		var r := Rect2(area.position.x + float(i) * (cw + gap), area.position.y, cw, area.size.y)
		draw_style_box(_panel_style, r)
		var data: Array = cards[i]
		var x := r.position.x + 14.0
		var tw := r.size.x - 28.0
		draw_string(_mono(), Vector2(x, r.position.y + 15.0), String(data[0]), HORIZONTAL_ALIGNMENT_LEFT, tw, 9, TEXT_MUTED)
		draw_string(_display(), Vector2(x, r.position.y + 35.0), String(data[1]), HORIZONTAL_ALIGNMENT_LEFT, tw, 17, TEXT_COLOR)
		if r.size.x >= 238.0:
			draw_string(_body(), Vector2(x, r.position.y + 35.0), String(data[2]), HORIZONTAL_ALIGNMENT_RIGHT, tw, 11, TEXT_MUTED)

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
	for corner in [inner.position, Vector2(inner.end.x, inner.position.y), Vector2(inner.position.x, inner.end.y), inner.end]:
		var c: Vector2 = corner
		var sx := 1.0 if c.x <= inner.get_center().x else -1.0
		var sy := 1.0 if c.y <= inner.get_center().y else -1.0
		draw_line(c + Vector2(8.0 * sx, 8.0 * sy), c + Vector2(22.0 * sx, 8.0 * sy), Color(RAIL_BLUE, 0.50), 1.2, true)
		draw_line(c + Vector2(8.0 * sx, 8.0 * sy), c + Vector2(8.0 * sx, 22.0 * sy), Color(RAIL_BLUE, 0.50), 1.2, true)
	draw_string(_mono(), inner.position + Vector2(34.0, 21.0), "TRACK SCHEMATIC / %s" % _route_code, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, TEXT_DIM)

func _draw_mini_consist(x_center: float, y: float, active: bool) -> void:
	for i in 3:
		var r := Rect2(x_center - 15.6 + float(i) * 10.8, y - 3.2, 9.6, 6.4)
		draw_style_box(_mini_active_style if active else _mini_train_style, r)

func _draw_side_panel(rect: Rect2) -> void:
	draw_style_box(_panel_style, rect)
	var x := rect.position.x + 16.0
	var right := rect.end.x - 16.0
	var text_w := right - x
	var foot_y := rect.end.y - 42.0
	var y := rect.position.y + 25.0
	draw_string(_mono(), Vector2(x, y), "图例 / LEGEND", HORIZONTAL_ALIGNMENT_LEFT, text_w, 11, TEXT_MUTED)
	y += 28.0
	draw_line(Vector2(x, y), Vector2(x + 38.0, y), RAIL_BLUE, 4.6, true)
	draw_string(_body(), Vector2(x + 52.0, y + 4.0), "铁路线路", HORIZONTAL_ALIGNMENT_LEFT, text_w - 52.0, 13, TEXT_COLOR)
	y += 29.0
	_draw_mini_consist(x + 20.0, y, false)
	draw_string(_body(), Vector2(x + 52.0, y + 4.0), "图定编组 · 4–5 节", HORIZONTAL_ALIGNMENT_LEFT, text_w - 52.0, 13, TEXT_COLOR)
	y += 29.0
	_draw_mini_consist(x + 20.0, y, true)
	draw_string(_body(), Vector2(x + 52.0, y + 4.0), "当前驾驶 · %s" % _active_train_label(), HORIZONTAL_ALIGNMENT_LEFT, text_w - 52.0, 13, TEXT_COLOR)
	y += 29.0
	draw_circle(Vector2(x + 20.0, y), 7.0, PLOT_BG)
	draw_circle(Vector2(x + 20.0, y), 4.4, RAIL_BLUE)
	draw_string(_body(), Vector2(x + 52.0, y + 4.0), "车站 / 里程点", HORIZONTAL_ALIGNMENT_LEFT, text_w - 52.0, 13, TEXT_COLOR)
	y += 19.0
	draw_line(Vector2(x, y), Vector2(right, y), BORDER_COLOR, 1.0)
	y += 22.0
	draw_string(_mono(), Vector2(x, y), "实时运行 / LIVE", HORIZONTAL_ALIGNMENT_LEFT, text_w, 11, TEXT_MUTED)
	y += 25.0
	draw_string(_display(), Vector2(x, y), _active_train_label(), HORIZONTAL_ALIGNMENT_LEFT, text_w, 22, TEXT_COLOR)
	y += 21.0
	draw_string(_body(), Vector2(x, y), "SS1 0809 · %d 节 · 当前驾驶" % _active_car_count, HORIZONTAL_ALIGNMENT_LEFT, text_w, 11, TEXT_MUTED)
	y += 23.0
	draw_string(_body(), Vector2(x, y), "速度 %.1f km/h" % _speed_kmh, HORIZONTAL_ALIGNMENT_LEFT, text_w, 13, TEXT_MUTED)
	y += 23.0
	draw_string(_body(), Vector2(x, y), "线路进度 %d%%" % int(round(_last_active_progress * 100.0)), HORIZONTAL_ALIGNMENT_LEFT, text_w, 12, TEXT_MUTED)
	y += 11.0
	var bar := Rect2(x, y, right - x, 7.0)
	draw_style_box(_rounded_box(Color("13243a"), 3, Color.TRANSPARENT, 0), bar)
	var fill_w := maxf((right - x) * clampf(_last_active_progress, 0.0, 1.0), 3.0)
	draw_style_box(_rounded_box(RAIL_BLUE, 3, Color.TRANSPARENT, 0), Rect2(bar.position, Vector2(fill_w, bar.size.y)))
	y += 23.0
	draw_string(_mono(), Vector2(x, y), "%.0f m / %.2f km" % [_train_s, _track_length / 1000.0], HORIZONTAL_ALIGNMENT_LEFT, text_w, 11, TEXT_MUTED)
	y += 20.0
	draw_line(Vector2(x, y), Vector2(right, y), BORDER_COLOR, 1.0)
	y += 21.0
	var nums: Array = []
	for rec in _planned_records():
		var item: Dictionary = rec
		nums.append("%s次" % String(item["train_number"]))
	if rect.size.y >= 500.0:
		draw_string(_mono(), Vector2(x, y), "图定编组 / FORMATIONS", HORIZONTAL_ALIGNMENT_LEFT, text_w, 11, TEXT_MUTED)
		y += 21.0
		var row1: Array = []
		var row2: Array = []
		for i in nums.size():
			if i < 4:
				row1.append(String(nums[i]))
			else:
				row2.append(String(nums[i]))
		draw_string(_mono(), Vector2(x, y), " · ".join(PackedStringArray(row1)), HORIZONTAL_ALIGNMENT_LEFT, text_w, 10, TEXT_COLOR)
		y += 18.0
		draw_string(_mono(), Vector2(x, y), " · ".join(PackedStringArray(row2)), HORIZONTAL_ALIGNMENT_LEFT, text_w, 10, TEXT_COLOR)
		y += 22.0
		draw_string(_body(), Vector2(x, y), "各编组独立车次 · 10 分钟班距", HORIZONTAL_ALIGNMENT_LEFT, text_w, 11, TEXT_MUTED)
	elif rect.size.y >= 425.0:
		draw_string(_body(), Vector2(x, y), "单5701次 · 单机" if _route_id=="qingling" else "图定 %d 列 · 601–608次" % PLANNED_TRAIN_COUNT, HORIZONTAL_ALIGNMENT_LEFT, text_w, 11, TEXT_MUTED)
	draw_line(Vector2(x, foot_y - 12.0), Vector2(right, foot_y - 12.0), BORDER_COLOR, 1.0)
	draw_string(_body(), Vector2(x, foot_y), "运行图时钟  %s" % _clock_text, HORIZONTAL_ALIGNMENT_LEFT, text_w, 12, TEXT_MUTED)
	draw_string(_body(), Vector2(x, foot_y + 18.0), "滚轮缩放 · 拖拽平移 · 双击复位", HORIZONTAL_ALIGNMENT_LEFT, text_w, 10, TEXT_DIM)
