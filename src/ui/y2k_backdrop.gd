class_name JHRailY2KBackdrop
extends Control
## 写实操作台底纹：拉丝钢板拼缝、制图坐标网、铆钉列、黄铜标尺与检验铭牌，低对比不抢正文。

var theme_ref: JHRailMillenniumTheme
var mode: String = "content"

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clip_contents = true

func set_theme_ref(t: JHRailMillenniumTheme, p_mode: String = "content") -> void:
	theme_ref = t
	mode = p_mode
	queue_redraw()

func _draw() -> void:
	if theme_ref == null or size.x <= 0.0 or size.y <= 0.0:
		return
	if mode == "sidebar":
		_draw_sidebar()
	else:
		_draw_content()

func _draw_content() -> void:
	var w := size.x
	var h := size.y
	var enamel := theme_ref.color("enamel")
	var brass := theme_ref.color("brass")
	var ink := theme_ref.color("ink")
	# 右侧淡制图网格
	var grid_x0 := maxf(w - 430.0, w * 0.56)
	var gx := grid_x0
	var col := 0
	while gx < w - 10.0:
		var major := col % 4 == 0
		draw_line(Vector2(gx, 78.0), Vector2(gx, h - 20.0), Color(enamel, 0.055 if major else 0.028), 1.0, true)
		gx += 32.0
		col += 1
	var gy := 86.0
	while gy < h - 16.0:
		draw_line(Vector2(grid_x0, gy), Vector2(w - 10.0, gy), Color(enamel, 0.045), 1.0, true)
		gy += 32.0
	# 右上制图圆与基准十字线（单圈细线，不做彩虹同心圆）
	var cc := Vector2(w - 126.0, 142.0)
	draw_arc(cc, 106.0, 0.0, TAU, 72, Color(brass, 0.09), 1.2, true)
	draw_arc(cc, 62.0, 0.0, TAU, 56, Color(enamel, 0.075), 1.0, true)
	draw_line(Vector2(cc.x - 124.0, cc.y), Vector2(cc.x + 124.0, cc.y), Color(enamel, 0.07), 1.0, true)
	draw_line(Vector2(cc.x, cc.y - 120.0), Vector2(cc.x, cc.y + 120.0), Color(enamel, 0.07), 1.0, true)
	for i in 8:
		var a := float(i) * TAU / 8.0
		var d := Vector2(cos(a), sin(a))
		draw_line(cc + d * 99.0, cc + d * 113.0, Color(brass, 0.18), 1.2, true)
	# 钢板拼缝与铆钉
	var seam_x := w - 404.0
	if seam_x > 300.0:
		draw_line(Vector2(seam_x, 100.0), Vector2(seam_x, h - 92.0), Color(ink, 0.45), 1.6, true)
		draw_line(Vector2(seam_x + 2.0, 100.0), Vector2(seam_x + 2.0, h - 92.0), Color(enamel, 0.07), 1.0, true)
		var ry := 126.0
		while ry < h - 110.0:
			draw_circle(Vector2(seam_x - 8.0, ry), 1.8, Color(brass, 0.18))
			draw_circle(Vector2(seam_x + 10.0, ry), 1.8, Color(brass, 0.18))
			ry += 86.0
	var seam_y := h - 104.0
	if seam_y > 240.0:
		draw_line(Vector2(grid_x0, seam_y), Vector2(w - 12.0, seam_y), Color(ink, 0.35), 1.4, true)
		draw_line(Vector2(grid_x0, seam_y + 2.0), Vector2(w - 12.0, seam_y + 2.0), Color(enamel, 0.06), 1.0, true)
	# 左缘铭刻标尺线
	draw_rect(Rect2(12.0, 236.0, 2.5, 118.0), Color(brass, 0.55), true)
	draw_rect(Rect2(12.0, 236.0, 2.5, 34.0), Color(theme_ref.color("vermillion"), 0.80), true)
	for i in 6:
		var ty := 366.0 + float(i) * 10.0
		draw_line(Vector2(12.0, ty), Vector2(22.0 if i % 2 == 0 else 17.0, ty), Color(enamel, 0.22), 1.0, true)
	# 右下检验铭牌压字
	if w > 760.0 and h > 360.0:
		var f := theme_ref.font("mono")
		var tx := w - 278.0
		var ty2 := h - 54.0
		draw_rect(Rect2(tx, ty2 - 22.0, 250.0, 38.0), Color(ink, 0.30), true)
		draw_rect(Rect2(tx, ty2 - 22.0, 250.0, 38.0), Color(brass, 0.18), false, 1.0)
		draw_string(f, Vector2(tx + 10.0, ty2 - 6.0), "JHRail / CONSOLE 2000", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(enamel, 0.35))
		draw_string(f, Vector2(tx + 10.0, ty2 + 10.0), "25 kV 50 Hz   ·   SER. JH-001", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(brass, 0.36))

func _draw_sidebar() -> void:
	var w := size.x
	var h := size.y
	var enamel := theme_ref.color("enamel")
	var brass := theme_ref.color("brass")
	var ink := theme_ref.color("ink")
	# 左缘黄铜压条与铆钉列
	draw_rect(Rect2(5.0, 18.0, 2.0, h - 36.0), Color(brass, 0.34), true)
	var ry := 112.0
	while ry < h - 150.0:
		draw_circle(Vector2(15.0, ry), 1.8, Color(ink, 0.65))
		draw_circle(Vector2(14.6, ry - 0.4), 1.0, Color(brass, 0.45))
		ry += 112.0
	# 底部淡制图网与检验牌
	var grid_y0 := maxf(h - 290.0, 420.0)
	for i in 7:
		var y := grid_y0 + float(i) * 24.0
		draw_line(Vector2(22.0, y), Vector2(w - 22.0, y), Color(enamel, 0.035), 1.0, true)
	for i in 7:
		var x := 24.0 + float(i) * 36.0
		draw_line(Vector2(x, grid_y0), Vector2(x, minf(grid_y0 + 144.0, h - 122.0)), Color(enamel, 0.032), 1.0, true)
	# 大号压印轨距标记（细线工程字风格）
	if w > 200.0 and h > 430.0:
		var f := theme_ref.font("mono")
		draw_line(Vector2(w - 52.0, h - 210.0), Vector2(w - 52.0, h - 136.0), Color(brass, 0.20), 2.0, true)
		draw_line(Vector2(w - 88.0, h - 210.0), Vector2(w - 88.0, h - 136.0), Color(brass, 0.20), 2.0, true)
		for i in 4:
			var yy := h - 198.0 + float(i) * 18.0
			draw_line(Vector2(w - 94.0, yy), Vector2(w - 46.0, yy), Color(enamel, 0.15), 2.0, true)
		# 底部检验铭牌
		var box := Rect2(22.0, h - 112.0, w - 44.0, 46.0)
		draw_rect(box, Color(ink, 0.28), true)
		draw_rect(box, Color(brass, 0.26), false, 1.0)
		draw_string(f, Vector2(box.position.x + 10.0, box.position.y + 18.0), "CONTROL DESK / 2000", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(enamel, 0.42))
		draw_string(f, Vector2(box.position.x + 10.0, box.position.y + 35.0), "中国干线电力 · 检验牌 NO. " + JHCatalog.vehicle_number(), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(brass, 0.46))
