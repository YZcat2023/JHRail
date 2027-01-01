class_name JHRailRouteSketch
extends Control
## 写实制图台风格的环线平面图：暗蓝晒板底、细网格、双钢轨、轨枕刻线、里程站标与尺寸注记。
## 根据固定线路种子实时生成，不依赖外部图片资源。

var seed_value: int = TrackPath.DEFAULT
var theme_ref: JHRailMillenniumTheme
var active: bool = false
var line_color: Color = Color("c9a15f")
var accent_color: Color = Color("cf644d")
var grid_color: Color = Color(1.0, 1.0, 1.0, 0.07)
var grid_major: Color = Color(1.0, 1.0, 1.0, 0.13)
var bg_color: Color = Color("0d0f10")
var muted_color: Color = Color(0.9, 0.9, 0.85, 0.6)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(120, 72)

func configure(p_seed: int, t: JHRailMillenniumTheme, p_active: bool = false) -> void:
	seed_value = p_seed
	theme_ref = t
	active = p_active
	if t != null:
		bg_color = t.color("dial_bg")
		line_color = t.color("gold") if active else t.color("cyan")
		accent_color = t.color("danger") if active else t.color("gold")
		grid_color = Color(t.color("enamel"), 0.075 if active else 0.06)
		grid_major = Color(t.color("enamel"), 0.14 if active else 0.11)
		muted_color = t.with_alpha("enamel", 0.70 if active else 0.58)
	queue_redraw()

func _draw() -> void:
	if size.x <= 16.0 or size.y <= 12.0:
		return
	var w := size.x
	var h := size.y
	var rect := Rect2(1.0, 1.0, w - 2.0, h - 2.0)
	draw_rect(Rect2(Vector2.ZERO, size), bg_color, true)
	if theme_ref != null:
		draw_texture_rect(theme_ref.material_texture("dial"), rect, false)
		draw_rect(rect, theme_ref.with_alpha("brass" if active else "line_soft", 0.80 if active else 0.72), false, 1.2)
	else:
		draw_rect(rect, line_color, false, 1.0)
	# 蓝图坐标网
	var nx := 32.0
	var i := 1
	var x := nx
	while x < w - 8.0:
		var major_x := i % 4 == 0
		draw_line(Vector2(x, 6.0), Vector2(x, h - 6.0), grid_major if major_x else grid_color, 1.0, true)
		x += nx
		i += 1
	var ny := maxf(22.0, h / 4.0)
	var j := 1
	var y := ny
	while y < h - 8.0:
		draw_line(Vector2(7.0, y), Vector2(w - 7.0, y), grid_major if j % 2 == 0 else grid_color, 1.0, true)
		y += ny
		j += 1
	# 制图角标
	_draw_reg_mark(Vector2(8.0, 8.0), 1.0, 1.0)
	_draw_reg_mark(Vector2(w - 8.0, 8.0), -1.0, 1.0)
	_draw_reg_mark(Vector2(8.0, h - 8.0), 1.0, -1.0)
	_draw_reg_mark(Vector2(w - 8.0, h - 8.0), -1.0, -1.0)
	var path := TrackPath.new()
	path.generate(seed_value)
	var cps := path.control_points
	if cps.size() < 3:
		return
	var min_x := 1e9
	var max_x := -1e9
	var min_z := 1e9
	var max_z := -1e9
	for p in cps:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_z = minf(min_z, p.z)
		max_z = maxf(max_z, p.z)
	var pad_x := 22.0 if w >= 180.0 else 16.0
	var pad_top := 19.0 if h >= 96.0 else 13.0
	var pad_bot := 18.0 if h >= 96.0 else 10.0
	var avail_w := maxf(w - pad_x * 2.0, 12.0)
	var avail_h := maxf(h - pad_top - pad_bot, 10.0)
	var sc := minf(avail_w / maxf(max_x - min_x, 0.01), avail_h / maxf(max_z - min_z, 0.01))
	var mid_x := (min_x + max_x) * 0.5
	var mid_z := (min_z + max_z) * 0.5
	var center := Vector2(w * 0.5, pad_top + avail_h * 0.5)
	# 工程基准圆与十字轴线
	var r_guide := minf(avail_w, avail_h) * 0.42
	draw_arc(center, r_guide, 0.0, TAU, 56, Color(grid_major, 0.55), 1.0, true)
	draw_arc(center, r_guide * 0.55, 0.0, TAU, 40, Color(grid_color, 0.55), 1.0, true)
	draw_line(center - Vector2(r_guide + 8.0, 0.0), center + Vector2(r_guide + 8.0, 0.0), grid_major, 1.0, true)
	draw_line(center - Vector2(0.0, r_guide + 4.0), center + Vector2(0.0, r_guide + 4.0), grid_major, 1.0, true)
	var base := PackedVector2Array()
	for p in cps:
		base.append(center + Vector2((p.x - mid_x) * sc, (p.z - mid_z) * sc))
	var n := base.size()
	var rail_a := PackedVector2Array()
	var rail_b := PackedVector2Array()
	var normals: Array = []
	for k in n:
		var prev := base[(k - 1 + n) % n]
		var next := base[(k + 1) % n]
		if not path.curve.closed:
			if k==0: prev = base[k]
			if k==n-1: next = base[k]
		var dir := (next - prev)
		if dir.length_squared() < 0.0001:
			dir = Vector2.RIGHT
		dir = dir.normalized()
		var nrm := Vector2(-dir.y, dir.x)
		normals.append(nrm)
		rail_a.append(base[k] + nrm * 2.1)
		rail_b.append(base[k] - nrm * 2.1)
	var closed := PackedVector2Array(base)
	if path.curve.closed: closed.append(base[0])
	if path.curve.closed: rail_a.append(rail_a[0])
	if path.curve.closed: rail_b.append(rail_b[0])
	# 道床底影 + 双轨 + 轨枕
	draw_polyline(closed, Color(bg_color.lightened(0.26), 0.55), 5.2, true)
	draw_polyline(rail_a, line_color, 1.25, true)
	draw_polyline(rail_b, line_color, 1.25, true)
	var tie_step := maxi(1, int(round(float(n) / 22.0)))
	for k in range(0, n, tie_step):
		var pnt := base[k]
		var nrm: Vector2 = normals[k]
		draw_line(pnt - nrm * 4.3, pnt + nrm * 4.3, Color(line_color, 0.55), 1.0, true)
	# 站标/里程点
	var station_indices := [0, int(n / 4), int(n / 2), int(3 * n / 4)]
	if not path.curve.closed:
		station_indices.clear()
		for u in JHCatalog.station_progress(JHCatalog.route_for_seed(path.seed_value)):
			station_indices.append(roundi(u*(n-1)))
	for idx in station_indices:
		var si := int(idx) % n
		var pnt := base[si]
		draw_rect(Rect2(pnt - Vector2(2.8, 2.8), Vector2(5.6, 5.6)), Color(bg_color, 0.95), true)
		draw_rect(Rect2(pnt - Vector2(2.8, 2.8), Vector2(5.6, 5.6)), line_color, false, 1.2)
		if si != 0:
			draw_circle(pnt, 1.1, line_color)
	# 起点准星
	draw_circle(base[0], 6.0, Color(accent_color, 0.18))
	draw_arc(base[0], 5.5, 0.0, TAU, 20, accent_color, 1.4, true)
	draw_line(base[0] - Vector2(9.0, 0.0), base[0] + Vector2(9.0, 0.0), accent_color, 1.0, true)
	draw_line(base[0] - Vector2(0.0, 9.0), base[0] + Vector2(0.0, 9.0), accent_color, 1.0, true)
	draw_circle(base[0], 2.0, accent_color)
	# 制图文字与比例尺
	if theme_ref != null:
		var f := theme_ref.font("mono")
		var fs := 9 if h >= 96.0 else 8
		var title := "TRACK PLAN / %s" % ("ACTIVE" if active else "PRESET")
		draw_string(f, Vector2(pad_x - 8.0, 13.0 if h >= 96.0 else 10.5), title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, muted_color)
		if h >= 96.0:
			var bottom_y := h - 7.0
			var len_txt := "L %.0f m  /  Rmin %.0f m" % [path.length, path.min_radius]
			draw_string(f, Vector2(pad_x - 8.0, bottom_y), len_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, muted_color)
			var bar_w := 34.0
			var bar_x := w - bar_w - 14.0
			draw_line(Vector2(bar_x, bottom_y - 3.0), Vector2(bar_x + bar_w, bottom_y - 3.0), muted_color, 1.4, true)
			draw_line(Vector2(bar_x, bottom_y - 7.0), Vector2(bar_x, bottom_y + 1.0), muted_color, 1.2, true)
			draw_line(Vector2(bar_x + bar_w * 0.5, bottom_y - 5.5), Vector2(bar_x + bar_w * 0.5, bottom_y - 0.5), muted_color, 1.0, true)
			draw_line(Vector2(bar_x + bar_w, bottom_y - 7.0), Vector2(bar_x + bar_w, bottom_y + 1.0), muted_color, 1.2, true)

func _draw_reg_mark(p: Vector2, dx: float, dy: float) -> void:
	draw_line(p, p + Vector2(6.0 * dx, 0.0), Color(muted_color, 0.45), 1.0, true)
	draw_line(p, p + Vector2(0.0, 6.0 * dy), Color(muted_color, 0.45), 1.0, true)

