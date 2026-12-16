extends Control
## 修改器自带的复杂自绘控件：铆接钢板底座 + 四联黄铜信号灯，由 _draw + _process 逐帧驱动。

var accent: Color = Color("c24e36")
var cyan: Color = Color("b1cec4")
var gold: Color = Color("e0b76d")
var mode: String = "overlay"
var phase: float = 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func configure(p_mode: String, p_accent: Color, p_cyan: Color, p_gold: Color) -> void:
	mode = p_mode
	accent = p_accent
	cyan = p_cyan
	gold = p_gold
	queue_redraw()

func _process(delta: float) -> void:
	phase += delta
	queue_redraw()

func _draw() -> void:
	if size.x < 40.0 or size.y < 24.0:
		return
	var housing: Rect2
	if mode == "overlay":
		housing = Rect2(size.x - 180.0, size.y - 54.0, 146.0, 30.0)
	else:
		housing = Rect2(34.0, 122.0, 154.0, 28.0)
	# 铆接钢板底座 + 黄铜边框
	draw_rect(housing, Color("111415"), true)
	draw_rect(Rect2(housing.position + Vector2(0.0, 0.0), housing.size), Color(gold, 0.30), false, 1.0)
	draw_line(housing.position + Vector2(3.0, 3.0), Vector2(housing.end.x - 3.0, housing.position.y + 3.0), Color(1.0, 0.95, 0.85, 0.12), 1.0, true)
	_draw_rivet(housing.position + Vector2(7.0, 7.0))
	_draw_rivet(Vector2(housing.end.x - 7.0, housing.position.y + 7.0))
	_draw_rivet(Vector2(housing.position.x + 7.0, housing.end.y - 7.0))
	_draw_rivet(housing.end - Vector2(7.0, 7.0))
	# 四联信号灯：红、琥珀、绿、暖白
	var lamp_cols := [accent, gold, cyan, Color("f0e5cf")]
	for i in 4:
		var pulse := pow(0.5 + 0.5 * sin(phase * 2.3 - float(i) * 1.05), 3.0)
		var c := housing.position + Vector2(31.0 + float(i) * 28.0, housing.size.y * 0.5)
		var base_col: Color = lamp_cols[i]
		var lit := base_col.lerp(Color(1.0, 0.95, 0.82), 0.20 + pulse * 0.45)
		draw_circle(c, 11.5 + pulse * 2.5, Color(base_col, 0.06 + pulse * 0.10))
		draw_circle(c, 9.3, Color("090b0b"))
		draw_arc(c, 8.0, 0.0, TAU, 28, gold.lerp(Color("6e522e"), 0.30 + pulse * 0.35), 2.2, true)
		draw_circle(c, 5.6, Color(base_col.darkened(0.58), 1.0).lerp(lit, 0.35 + pulse * 0.65))
		draw_circle(c + Vector2(-1.8, -1.9), 1.7, Color(1.0, 0.96, 0.88, 0.32 + pulse * 0.28))
		# 灯下刻度
		draw_line(c + Vector2(-4.5, 15.0), c + Vector2(4.5, 15.0), Color(gold, 0.28 + pulse * 0.25), 1.0, true)
	# 右端诊断刻线
	for k in 4:
		var yy := housing.position.y + 7.0 + float(k) * 5.0
		draw_line(Vector2(housing.end.x - 18.0, yy), Vector2(housing.end.x - 12.0 - float(k % 2) * 2.0, yy), Color(cyan, 0.38), 1.0, true)

func _draw_rivet(pos: Vector2) -> void:
	draw_circle(pos + Vector2(0.4, 0.6), 2.1, Color(0.0, 0.0, 0.0, 0.65))
	draw_circle(pos, 1.5, gold.darkened(0.38))
	draw_circle(pos + Vector2(-0.4, -0.4), 0.7, gold)
