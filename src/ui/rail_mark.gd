class_name JHRailMark
extends Control
## 写实铁路操作台铭牌徽记：黄铜压边钢板底、双轨与“人”字形受电弓/路徽骨架，底部铆接年份牌。
## 不使用圆章、卡通星标或扁平贴纸图形。

var theme_ref: JHRailMillenniumTheme

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(52, 52)

func set_theme_ref(t: JHRailMillenniumTheme) -> void:
	theme_ref = t
	queue_redraw()

func _draw() -> void:
	if theme_ref == null or size.x < 20.0 or size.y < 20.0:
		return
	var plate := Rect2(2.0, 2.0, size.x - 4.0, size.y - 4.0)
	draw_rect(plate, theme_ref.color("steel_dark"), true)
	draw_texture_rect(theme_ref.material_texture("steel_hud"), plate, false)
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color.TRANSPARENT
	frame.set_corner_radius_all(3)
	frame.set_border_width_all(1)
	frame.border_color = theme_ref.with_alpha("brass", 0.86)
	draw_style_box(frame, plate)
	# 钢板倒角与黄铜内线
	draw_line(plate.position + Vector2(3, 3), Vector2(plate.end.x - 3, plate.position.y + 3), theme_ref.with_alpha("enamel", 0.22), 1.0, true)
	draw_line(plate.position + Vector2(3, 3), Vector2(plate.position.x + 3, plate.end.y - 3), theme_ref.with_alpha("enamel", 0.16), 1.0, true)
	draw_line(Vector2(plate.position.x + 3, plate.end.y - 3), plate.end - Vector2(3, 3), theme_ref.with_alpha("ink", 0.72), 1.0, true)
	draw_line(Vector2(plate.end.x - 3, plate.position.y + 3), plate.end - Vector2(3, 3), theme_ref.with_alpha("ink", 0.72), 1.0, true)
	# 四角螺钉
	for p in [plate.position + Vector2(6.0, 6.0), Vector2(plate.end.x - 6.0, plate.position.y + 6.0), Vector2(plate.position.x + 6.0, plate.end.y - 6.0), plate.end - Vector2(6.0, 6.0)]:
		draw_circle(p + Vector2(0.4, 0.6), 2.1, theme_ref.with_alpha("ink", 0.65))
		draw_circle(p, 1.5, theme_ref.color("brass_dark"))
		draw_circle(p + Vector2(-0.4, -0.4), 0.7, theme_ref.color("brass"))
	# 路徽主体：顶部横梁 + 人字骨架 + 双轨与轨枕
	var cx := size.x * 0.5
	var cy := size.y * 0.42
	var span := minf(size.x, size.y) * 0.24
	var enamel := theme_ref.color("enamel")
	var brass := theme_ref.color("brass")
	var top_y := cy - span * 0.78
	draw_line(Vector2(cx - span * 0.86, top_y), Vector2(cx + span * 0.86, top_y), brass, maxf(2.0, size.x * 0.045), true)
	draw_line(Vector2(cx, top_y + 1.0), Vector2(cx - span * 0.88, cy + span * 0.96), brass, maxf(2.2, size.x * 0.052), true)
	draw_line(Vector2(cx, top_y + 1.0), Vector2(cx + span * 0.88, cy + span * 0.96), brass, maxf(2.2, size.x * 0.052), true)
	draw_circle(Vector2(cx, top_y + 1.5), maxf(1.8, size.x * 0.04), theme_ref.color("brass_dark"))
	draw_circle(Vector2(cx, top_y + 1.5), maxf(1.1, size.x * 0.024), theme_ref.color("dial_digit"))
	var rail_off := span * 0.32
	var rail_top := cy - span * 0.10
	var rail_bot := cy + span * 1.04
	for side in [-1.0, 1.0]:
		var x := cx + float(side) * rail_off
		draw_line(Vector2(x, rail_top), Vector2(x, rail_bot), enamel, maxf(1.4, size.x * 0.030), true)
	for i in 3:
		var y := lerpf(rail_top + 1.0, rail_bot - 1.0, float(i) / 2.0)
		draw_line(Vector2(cx - rail_off * 1.75, y), Vector2(cx + rail_off * 1.75, y), theme_ref.with_alpha("enamel", 0.86), maxf(1.0, size.x * 0.024), true)
	# 底部年份压字
	var fs := int(clampf(round(size.y * 0.17), 7.0, 11.0))
	var year_text := "2000"
	var f := theme_ref.font("mono")
	var tw := f.get_string_size(year_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(f, Vector2(cx - tw * 0.5, size.y - 6.0), year_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, theme_ref.with_alpha("brass", 0.86))
