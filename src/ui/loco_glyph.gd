class_name JHRailLocoGlyph
extends Control
## 韶山1型 0809 号机车写实工程侧视图：
## 蓝晒图纸底、细网格、车体板缝/百叶窗/司机室窗、受电弓、三轴转向架与轮对、接触网与尺寸线。

var theme_ref: JHRailMillenniumTheme
var _origin: Vector2 = Vector2.ZERO
var _sc: float = 1.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(320, 168)

func set_theme_ref(t: JHRailMillenniumTheme) -> void:
	theme_ref = t
	queue_redraw()

func _pt(x: float, y: float) -> Vector2:
	return _origin + Vector2(x, y) * _sc

func _pts(arr: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for item in arr:
		out.append(_pt(float(item[0]), float(item[1])))
	return out

func _line(x1: float, y1: float, x2: float, y2: float, col: Color, width: float = 1.0) -> void:
	draw_line(_pt(x1, y1), _pt(x2, y2), col, maxf(1.0, width * _sc), true)

func _poly_fill(arr: Array, col: Color) -> void:
	draw_colored_polygon(_pts(arr), col)

func _poly_outline(arr: Array, col: Color, width: float = 1.0, closed: bool = true) -> void:
	var p := _pts(arr)
	if closed:
		p.append(p[0])
	draw_polyline(p, col, maxf(1.0, width * _sc), true)

func _box(x: float, y: float, w: float, h: float, fill: Color, outline: Color = Color.TRANSPARENT, ow: float = 1.0) -> void:
	var r := Rect2(_pt(x, y), Vector2(w, h) * _sc)
	if fill.a > 0.001:
		draw_rect(r, fill, true)
	if outline.a > 0.001 and ow > 0.0:
		draw_rect(r, outline, false, maxf(1.0, ow * _sc))

func _draw() -> void:
	if theme_ref == null or size.x < 40.0 or size.y < 30.0:
		return
	var sheet := Rect2(3.0, 3.0, size.x - 6.0, size.y - 6.0)
	draw_rect(sheet, theme_ref.color("dial_bg"), true)
	draw_texture_rect(theme_ref.material_texture("dial"), sheet.grow(-1.0), false)
	draw_rect(sheet, theme_ref.with_alpha("brass", 0.62), false, 1.2)
	draw_rect(sheet.grow(-4.0), theme_ref.with_alpha("enamel", 0.12), false, 1.0)
	_sc = minf((size.x - 10.0) / 320.0, (size.y - 10.0) / 168.0)
	_origin = Vector2((size.x - 320.0 * _sc) * 0.5, (size.y - 168.0 * _sc) * 0.5)
	var enamel: Color = theme_ref.color("enamel")
	var line_soft: Color = theme_ref.with_alpha("enamel", 0.45)
	var line_faint: Color = theme_ref.with_alpha("enamel", 0.20)
	var brass: Color = theme_ref.color("gold")
	var red: Color = theme_ref.color("danger")
	var cyan_l: Color = theme_ref.color("cyan")
	var steel_l: Color = theme_ref.color("steel_light")
	var steel_d: Color = theme_ref.color("steel_dark")
	var ink: Color = theme_ref.color("ink")
	var ink_soft: Color = theme_ref.color("ink_soft")
	var body_fill: Color = theme_ref.color("steel").lerp(theme_ref.color("paper_bright"), 0.38)
	var roof_fill: Color = ink_soft.lerp(steel_d, 0.45)
	var glass_fill: Color = ink.lerp(theme_ref.color("dial_bg"), 0.65)
	var numeral: Color = theme_ref.color("dial_digit")
	# 图纸网格与角标
	for gx in range(16, 320, 16):
		var major := gx % 64 == 0
		_line(float(gx), 4.0, float(gx), 164.0, theme_ref.with_alpha("enamel", 0.085 if major else 0.032), 1.0)
	for gy in range(16, 168, 16):
		var major_y := gy % 64 == 0
		_line(4.0, float(gy), 316.0, float(gy), theme_ref.with_alpha("enamel", 0.085 if major_y else 0.032), 1.0)
	for corner in [[7.0, 7.0, 1.0, 1.0], [313.0, 7.0, -1.0, 1.0], [7.0, 161.0, 1.0, -1.0], [313.0, 161.0, -1.0, -1.0]]:
		var cx := float(corner[0])
		var cy := float(corner[1])
		_line(cx, cy, cx + 6.0 * float(corner[2]), cy, line_soft, 1.0)
		_line(cx, cy, cx, cy + 6.0 * float(corner[3]), line_soft, 1.0)
	# 接触网与支柱
	_line(120.0, 15.5, 304.0, 15.5, line_soft, 1.0)
	_line(303.0, 10.0, 303.0, 147.0, line_soft, 1.3)
	_box(299.0, 136.0, 8.0, 11.0, steel_d, line_soft, 0.8)
	_line(303.0, 32.0, 276.0, 16.0, line_soft, 1.1)
	_line(303.0, 52.0, 288.0, 32.0, line_soft, 0.9)
	for x in [132.0, 238.0]:
		_line(x, 15.5, x, 23.0, theme_ref.with_alpha("cyan", 0.35), 0.9)
	# 轨道与轨枕
	_line(14.0, 145.0, 308.0, 145.0, theme_ref.with_alpha("enamel", 0.72), 1.4)
	var sx := 18.0
	while sx <= 306.0:
		_line(sx, 145.0, sx, 150.0, theme_ref.with_alpha("enamel", 0.34), 1.0)
		sx += 12.0
	# 尺寸线与文字
	_line(24.0, 157.0, 300.0, 157.0, line_soft, 0.9)
	for dx in [24.0, 300.0]:
		_line(dx, 153.5, dx, 160.5, line_soft, 1.0)
		_line(dx, 157.0, dx + (5.0 if dx < 100.0 else -5.0), 154.8, line_soft, 1.0)
		_line(dx, 157.0, dx + (5.0 if dx < 100.0 else -5.0), 159.2, line_soft, 1.0)
	var f := theme_ref.font("mono")
	var f_title := int(clampf(round(10.0 * _sc), 8.0, 13.0))
	var f_small := int(clampf(round(8.0 * _sc), 7.0, 11.0))
	var f_tiny := int(clampf(round(7.0 * _sc), 6.0, 10.0))
	draw_string(f, _pt(10.0, 12.0), String(JHCatalog.VEHICLE.get("code", "SS1-0809")), HORIZONTAL_ALIGNMENT_LEFT, -1, f_title, theme_ref.with_alpha("enamel", 0.88))
	draw_string(f, _pt(10.0, 22.0), "SIDE ELEVATION / 1:50", HORIZONTAL_ALIGNMENT_LEFT, -1, f_tiny, theme_ref.with_alpha("enamel", 0.55))
	var top_txt := "ENG. DWG. 2000 / 25 kV"
	var top_w := f.get_string_size(top_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, f_tiny).x
	draw_string(f, _pt(312.0 - top_w / _sc, 11.0), top_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, f_tiny, theme_ref.with_alpha("brass", 0.72))
	var dim_txt := "17.0 m / Co-Co"
	var dim_w := f.get_string_size(dim_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, f_tiny).x
	draw_string(f, _pt(162.0 - dim_w / (2.0 * _sc), 165.0), dim_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, f_tiny, theme_ref.with_alpha("enamel", 0.68))
	# 车底架与悬挂设备
	_box(29.0, 114.0, 266.0, 7.0, ink_soft, line_soft, 0.9)
	_box(80.0, 120.0, 34.0, 5.0, steel_d, theme_ref.with_alpha("steel_light", 0.55), 0.7)
	_box(206.0, 120.0, 34.0, 5.0, steel_d, theme_ref.with_alpha("steel_light", 0.55), 0.7)
	# 转向架、轮对与牵引杆
	var centers := [62.0, 92.0, 122.0, 198.0, 228.0, 258.0]
	for bogie_x in [48.0, 184.0]:
		_box(bogie_x, 120.5, 88.0, 8.0, steel_d, theme_ref.with_alpha("steel_light", 0.62), 0.9)
		_box(bogie_x + 8.0, 118.0, 13.0, 4.5, ink_soft, theme_ref.with_alpha("steel_light", 0.45), 0.6)
		_box(bogie_x + 65.0, 118.0, 13.0, 4.5, ink_soft, theme_ref.with_alpha("steel_light", 0.45), 0.6)
		for spring_x in [bogie_x + 30.0, bogie_x + 58.0]:
			for k in 3:
				_line(spring_x, 118.0 + float(k) * 1.8, spring_x + 5.0, 118.9 + float(k) * 1.8, theme_ref.with_alpha("steel_light", 0.55), 0.8)
	var r_wheel := 11.0
	for cx in centers:
		var c := _pt(float(cx), 134.0)
		var rw := r_wheel * _sc
		draw_circle(c, rw, ink_soft)
		draw_arc(c, rw, 0.0, TAU, 28, theme_ref.with_alpha("enamel", 0.62), maxf(1.0, 1.4 * _sc), true)
		draw_circle(c, rw * 0.56, steel_d)
		draw_arc(c, rw * 0.56, 0.0, TAU, 22, theme_ref.with_alpha("steel_light", 0.62), maxf(1.0, 1.0 * _sc), true)
		draw_circle(c, rw * 0.24, brass)
		for k in 6:
			var ang := float(k) * TAU / 6.0 + 0.25
			draw_line(c + Vector2(cos(ang), sin(ang)) * rw * 0.28, c + Vector2(cos(ang), sin(ang)) * rw * 0.52, theme_ref.with_alpha("steel_light", 0.36), maxf(1.0, 0.8 * _sc), true)
		# 轴箱
		var ab := _pt(float(cx), 122.0)
		draw_rect(Rect2(ab - Vector2(3.0, 2.5) * _sc, Vector2(6.0, 5.0) * _sc), theme_ref.with_alpha("steel_light", 0.62), false, maxf(1.0, 0.8 * _sc))
	for rod_pair in [[62.0, 122.0], [198.0, 258.0]]:
		var x0 := float(rod_pair[0])
		var x1 := float(rod_pair[1])
		_line(x0, 139.5, x1, 139.5, theme_ref.with_alpha("steel_light", 0.90), 2.1)
		for cx in centers:
			if float(cx) >= x0 and float(cx) <= x1:
				draw_circle(_pt(float(cx), 139.5), 2.2 * _sc, steel_l)
				draw_circle(_pt(float(cx), 139.5), 1.1 * _sc, ink_soft)
	# 主车体与车顶盖
	var body := [[30.0, 95.0], [40.0, 64.0], [58.0, 55.0], [262.0, 55.0], [280.0, 64.0], [290.0, 95.0], [290.0, 110.0], [278.0, 115.0], [42.0, 115.0], [30.0, 110.0]]
	_poly_fill(body, body_fill)
	_poly_outline(body, enamel, 1.5, true)
	_line(58.0, 57.0, 262.0, 57.0, theme_ref.with_alpha("enamel", 0.34), 1.0)
	_line(43.0, 112.0, 277.0, 112.0, theme_ref.with_alpha("ink", 0.55), 1.1)
	_poly_fill([[54.0, 50.0], [266.0, 50.0], [270.0, 55.0], [50.0, 55.0]], roof_fill)
	_poly_outline([[54.0, 50.0], [266.0, 50.0], [270.0, 55.0], [50.0, 55.0]], theme_ref.with_alpha("steel_light", 0.75), 1.0, true)
	# 车顶通风器与检修盖
	for vx in [65.0, 105.0]:
		_box(vx, 46.0, 34.0, 4.5, ink_soft, theme_ref.with_alpha("steel_light", 0.55), 0.7)
		for vl in 2:
			_line(vx + 4.0, 47.2 + float(vl) * 1.5, vx + 30.0, 47.2 + float(vl) * 1.5, theme_ref.with_alpha("enamel", 0.30), 0.7)
	_box(212.0, 46.5, 38.0, 4.0, ink_soft, theme_ref.with_alpha("steel_light", 0.55), 0.7)
	# 受电弓
	_box(151.0, 47.0, 5.0, 7.0, ink_soft, brass, 0.8)
	_box(184.0, 47.0, 5.0, 7.0, ink_soft, brass, 0.8)
	_line(156.0, 48.0, 163.5, 32.0, theme_ref.with_alpha("steel_light", 0.95), 1.3)
	_line(184.0, 48.0, 176.5, 32.0, theme_ref.with_alpha("steel_light", 0.95), 1.3)
	_line(163.5, 32.0, 169.5, 16.0, brass, 1.2)
	_line(176.5, 32.0, 170.5, 16.0, brass, 1.2)
	_line(162.0, 32.0, 178.0, 32.0, theme_ref.with_alpha("enamel", 0.58), 0.9)
	_line(148.0, 15.5, 192.0, 15.5, brass, 2.0)
	_line(148.0, 15.5, 143.0, 19.0, brass, 1.1)
	_line(192.0, 15.5, 197.0, 19.0, brass, 1.1)
	draw_circle(_pt(163.5, 32.0), 1.8 * _sc, brass)
	draw_circle(_pt(176.5, 32.0), 1.8 * _sc, brass)
	draw_circle(_pt(170.0, 16.0), 2.1 * _sc, numeral)
	# 涂装腰线
	_line(32.0, 102.0, 288.0, 102.0, brass, 1.4)
	_line(32.0, 105.5, 288.0, 105.5, red, 2.2)
	# 司机室窗与门
	_poly_fill([[43.0, 67.0], [66.0, 67.0], [69.0, 84.0], [37.0, 84.0]], glass_fill)
	_poly_outline([[43.0, 67.0], [66.0, 67.0], [69.0, 84.0], [37.0, 84.0]], enamel, 1.1, true)
	_line(54.5, 67.5, 54.0, 83.5, theme_ref.with_alpha("enamel", 0.42), 0.8)
	_line(44.0, 70.5, 62.0, 70.5, theme_ref.with_alpha("enamel", 0.22), 0.9)
	_poly_fill([[277.0, 67.0], [254.0, 67.0], [251.0, 84.0], [283.0, 84.0]], glass_fill)
	_poly_outline([[277.0, 67.0], [254.0, 67.0], [251.0, 84.0], [283.0, 84.0]], enamel, 1.1, true)
	_line(265.5, 67.5, 266.0, 83.5, theme_ref.with_alpha("enamel", 0.42), 0.8)
	_line(257.0, 70.5, 275.0, 70.5, theme_ref.with_alpha("enamel", 0.22), 0.9)
	for door_x in [78.0, 228.0]:
		_box(door_x, 59.5, 14.0, 52.0, theme_ref.with_alpha("ink", 0.12), theme_ref.with_alpha("enamel", 0.58), 0.9)
		_box(door_x + 3.0, 65.0, 8.0, 11.0, glass_fill, theme_ref.with_alpha("enamel", 0.66), 0.8)
		_line(door_x + 11.0, 86.0, door_x + 11.0, 93.0, theme_ref.with_alpha("enamel", 0.80), 1.2)
		_line(door_x + 1.5, 62.0, door_x + 1.5, 108.0, theme_ref.with_alpha("steel_light", 0.48), 0.8)
	# 车体板缝与检修百叶窗
	for seam_x in [104.0, 160.0, 214.0]:
		_line(seam_x, 58.0, seam_x, 113.0, theme_ref.with_alpha("ink", 0.35), 0.9)
		_line(seam_x + 1.0, 58.0, seam_x + 1.0, 113.0, theme_ref.with_alpha("enamel", 0.16), 0.8)
	for grille in [[108.0, 64.0, 42.0, 18.0], [170.0, 64.0, 42.0, 18.0]]:
		var gx := float(grille[0])
		var gy := float(grille[1])
		var gw := float(grille[2])
		var gh := float(grille[3])
		_box(gx, gy, gw, gh, theme_ref.with_alpha("ink", 0.30), theme_ref.with_alpha("steel_light", 0.62), 0.8)
		for l in 5:
			var ly := gy + 3.0 + float(l) * 3.0
			_line(gx + 3.0, ly, gx + gw - 3.0, ly, theme_ref.with_alpha("enamel", 0.46), 0.8)
	# 手扶与车端细节
	for hx in [72.0, 96.0, 224.0, 248.0]:
		_line(hx, 61.0, hx, 109.0, theme_ref.with_alpha("enamel", 0.46), 0.9)
	# 铭牌
	_box(135.0, 88.0, 38.0, 12.0, ink, brass, 0.9)
	var num_txt := String(JHCatalog.VEHICLE.get("code", "SS1-0809"))
	var num_w := f.get_string_size(num_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, f_small).x
	draw_string(f, _pt(154.0 - num_w / (2.0 * _sc), 97.2), num_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, f_small, brass)
	# 端部车灯、缓冲器与车钩
	for side_x in [34.0, 286.0]:
		draw_circle(_pt(side_x, 89.5), 2.5 * _sc, numeral)
		draw_arc(_pt(side_x, 89.5), 2.5 * _sc, 0.0, TAU, 14, brass, maxf(1.0, 0.9 * _sc), true)
		draw_circle(_pt(side_x, 109.0), 1.6 * _sc, red)
	_box(22.0, 108.0, 8.0, 6.0, steel_d, theme_ref.with_alpha("steel_light", 0.65), 0.8)
	_box(290.0, 108.0, 8.0, 6.0, steel_d, theme_ref.with_alpha("steel_light", 0.65), 0.8)
	draw_circle(_pt(26.0, 111.0), 2.3 * _sc, brass)
	draw_circle(_pt(294.0, 111.0), 2.3 * _sc, brass)
	# 检修小梯与踏板刻线
	for step_x in [45.0, 271.0]:
		_line(step_x, 107.0, step_x + 9.0, 107.0, theme_ref.with_alpha("enamel", 0.55), 1.0)
		_line(step_x + 1.0, 110.5, step_x + 10.0, 110.5, theme_ref.with_alpha("enamel", 0.50), 1.0)
	# 局部高光（钢蓝冷光与暖色铭牌）
	_line(58.0, 59.0, 262.0, 59.0, theme_ref.with_alpha("cyan", 0.14), 1.2)
