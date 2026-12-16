extends Control
## 两个车钩间隙的悬停提示：深色圆形底、黄铜描边、两只解开的车钩与斜杠，并附“解挂”标签。
## 只负责绘制与淡入淡出，不处理输入（mouse_filter = IGNORE），悬停拾取由 CameraRig / main 驱动。

const BADGE_RADIUS := 23.0
const COL_BG := Color(0.055, 0.07, 0.08, 0.92)
const COL_AMBER := Color(0.93, 0.77, 0.45, 0.96)
const COL_ICON := Color(0.97, 0.98, 0.96, 0.97)
const COL_SLASH := Color(1.0, 0.66, 0.28, 0.98)
const COL_TEXT := Color(0.98, 0.95, 0.88, 0.98)
const LABEL_FONT_SIZE := 12

var gap_index := -1
var anchor := Vector2.ZERO
var _alpha := 0.0
var _pulse := 0.0
var _shown_anchor := Vector2.ZERO
var _pill: StyleBoxFlat

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pill = StyleBoxFlat.new()
	_pill.bg_color = COL_BG
	_pill.border_color = Color(COL_AMBER, 0.62)
	_pill.border_width_left = 1
	_pill.border_width_top = 1
	_pill.border_width_right = 1
	_pill.border_width_bottom = 1
	_pill.corner_radius_top_left = 6
	_pill.corner_radius_top_right = 6
	_pill.corner_radius_bottom_right = 6
	_pill.corner_radius_bottom_left = 6
	modulate = Color(1.0, 1.0, 1.0, 0.0)
	visible = false
	set_process(false)

func show_gap(index: int, screen_pos: Vector2) -> void:
	if index < 0:
		clear_gap()
		return
	var fresh := gap_index < 0 or not visible
	gap_index = index
	anchor = screen_pos
	if fresh:
		_shown_anchor = screen_pos
		_pulse = 0.0
		visible = true
	set_process(true)
	queue_redraw()

func clear_gap() -> void:
	if gap_index < 0 and not visible:
		return
	gap_index = -1
	set_process(true)

func _process(delta: float) -> void:
	if gap_index >= 0:
		_alpha = minf(1.0, _alpha + delta / 0.09)
		_pulse += delta
		_shown_anchor = _shown_anchor.lerp(anchor, 1.0 - exp(-delta * 22.0)) if _alpha > 0.2 else anchor
		modulate = Color(1.0, 1.0, 1.0, _alpha)
		queue_redraw()
		return
	_alpha = maxf(0.0, _alpha - delta / 0.07)
	modulate = Color(1.0, 1.0, 1.0, _alpha)
	if _alpha <= 0.0:
		visible = false
		set_process(false)
	queue_redraw()

func _draw() -> void:
	if _alpha <= 0.001:
		return
	var c := _shown_anchor
	var pop := 0.90 + 0.10 * _alpha
	var breathe := 1.0 + sin(_pulse * 4.2) * 0.022
	var s := pop * breathe
	var r := BADGE_RADIUS * s
	draw_circle(c + Vector2(0.0, 2.2), r + 3.0, Color(0.0, 0.0, 0.0, 0.30), true, -1.0, true)
	draw_circle(c, r, COL_BG, true, -1.0, true)
	draw_arc(c, r, 0.0, TAU, 48, COL_AMBER, 2.0, true)
	draw_arc(c, maxf(r - 3.4, 1.0), PI * 1.08, PI * 1.92, 24, Color(1.0, 0.93, 0.78, 0.26), 1.0, true)
	# 两只车钩钩头相对、中间留缝；琥珀色斜线表示解除连挂。
	var left := PackedVector2Array([
		c + Vector2(-4.5, -7.0) * s, c + Vector2(-12.0, -7.0) * s,
		c + Vector2(-15.5, -3.5) * s, c + Vector2(-15.5, 3.5) * s,
		c + Vector2(-12.0, 7.0) * s, c + Vector2(-4.5, 7.0) * s,
	])
	var right := PackedVector2Array([
		c + Vector2(4.5, -7.0) * s, c + Vector2(12.0, -7.0) * s,
		c + Vector2(15.5, -3.5) * s, c + Vector2(15.5, 3.5) * s,
		c + Vector2(12.0, 7.0) * s, c + Vector2(4.5, 7.0) * s,
	])
	draw_polyline(left, COL_ICON, 2.6 * s, true)
	draw_polyline(right, COL_ICON, 2.6 * s, true)
	draw_line(c + Vector2(-9.0, 9.0) * s, c + Vector2(9.0, -9.0) * s, COL_SLASH, 2.4 * s, true)
	# 下方“解挂”标签。
	var font := get_theme_font("font", "Label")
	if font == null:
		font = ThemeDB.fallback_font
	var tw := font.get_string_size("解挂", HORIZONTAL_ALIGNMENT_LEFT, -1.0, LABEL_FONT_SIZE).x
	var pill_pos := Vector2(c.x - tw * 0.5 - 9.0, c.y + r + 5.0)
	var pill_size := Vector2(tw + 18.0, 21.0)
	draw_style_box(_pill, Rect2(pill_pos, pill_size))
	var baseline := pill_pos.y + (pill_size.y + font.get_ascent(LABEL_FONT_SIZE) - font.get_descent(LABEL_FONT_SIZE)) * 0.5
	draw_string(font, Vector2(pill_pos.x + 9.0, baseline), "解挂", HORIZONTAL_ALIGNMENT_LEFT, -1.0, LABEL_FONT_SIZE, COL_TEXT)