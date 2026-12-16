extends JHRailGuiMod
## 内置写实操作台示例：整套切换为蓝钢夜班质感 + 自绘铆接夜班波形仪。
## 完整 GDScript 节点，可在 on_attach/on_ui_event 里继续扩展任意交互。

class NightMeter extends Control:
	var line_col: Color = Color("b3d7df")
	var gold_col: Color = Color("d3b57d")
	var red_col: Color = Color("c24e36")
	var dark_col: Color = Color("0d1a29")
	var spin: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(160, 40)
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _process(delta: float) -> void:
		spin += delta
		queue_redraw()

	func _draw() -> void:
		if size.x < 220.0 or size.y < 80.0:
			return
		var housing := Rect2(size.x - 208.0, size.y - 62.0, 174.0, 36.0)
		draw_rect(housing, dark_col, true)
		draw_rect(housing, Color(gold_col, 0.44), false, 1.0)
		draw_line(housing.position + Vector2(3.0, 3.0), Vector2(housing.end.x - 3.0, housing.position.y + 3.0), Color(1.0, 1.0, 1.0, 0.10), 1.0, true)
		for rp in [housing.position + Vector2(7.0, 7.0), Vector2(housing.end.x - 7.0, housing.position.y + 7.0), Vector2(housing.position.x + 7.0, housing.end.y - 7.0), housing.end - Vector2(7.0, 7.0)]:
			draw_circle(rp, 1.7, Color(gold_col, 0.72))
			draw_circle(rp, 0.8, Color(0.0, 0.0, 0.0, 0.60))
		# 示波屏暗底与刻度
		var screen := Rect2(housing.position + Vector2(18.0, 6.0), Vector2(118.0, 24.0))
		draw_rect(screen, Color("071019"), true)
		draw_rect(screen, Color(line_col, 0.26), false, 1.0)
		for k in 6:
			var gx := screen.position.x + float(k) * screen.size.x / 5.0
			draw_line(Vector2(gx, screen.position.y + 2.0), Vector2(gx, screen.end.y - 2.0), Color(line_col, 0.12), 1.0, true)
		draw_line(Vector2(screen.position.x, screen.position.y + screen.size.y * 0.5), Vector2(screen.end.x, screen.position.y + screen.size.y * 0.5), Color(line_col, 0.16), 1.0, true)
		# 连续大牵引/供电波形
		var pts := PackedVector2Array()
		var segs := 30
		for i in range(segs + 1):
			var t := float(i) / float(segs)
			var amp := sin(t * 13.0 - spin * 3.2) * 4.8 + sin(t * 29.0 + spin * 1.4) * 1.8
			var px := screen.position.x + 4.0 + t * (screen.size.x - 8.0)
			var py := screen.position.y + screen.size.y * 0.5 + amp
			pts.append(Vector2(px, py))
		draw_polyline(pts, Color(line_col, 0.88), 1.6, true)
		# 右侧三联状态灯
		for i in 3:
			var pulse := 0.45 + 0.55 * pow(0.5 + 0.5 * sin(spin * 2.1 - float(i) * 1.2), 2.0)
			var lp := housing.position + Vector2(149.0, 9.0 + float(i) * 9.0)
			var col: Color = red_col.lerp(gold_col, float(i) / 2.0)
			draw_circle(lp, 4.6, Color("071019"))
			draw_arc(lp, 3.8, 0.0, TAU, 18, Color(gold_col, 0.55), 1.2, true)
			draw_circle(lp, 2.2, Color(col, 0.35 + pulse * 0.65).lerp(Color(1.0, 0.95, 0.85), pulse * 0.20))

func on_attach(context: JHRailGuiContext) -> void:
	context.set_colors({
		"ink": Color("090e14"),
		"paper": Color("152334"),
		"paper_alt": Color("1d3247"),
		"paper_bright": Color("2d4862"),
		"jade": Color("a1c2d1"),
		"jade_deep": Color("102030"),
		"cyan": Color("b3d7df"),
		"vermillion": Color("a43f2e"),
		"vermillion_dark": Color("70291f"),
		"gold": Color("d3b57d"),
		"brass": Color("c8a96f"),
		"brass_dark": Color("735e3b"),
		"wood": Color("222a33"),
		"wood_dark": Color("0f151c"),
		"wood_light": Color("394959"),
		"steel": Color("22374c"),
		"steel_dark": Color("0d1a29"),
		"steel_light": Color("5d7b93"),
		"dial_bg": Color("071019"),
		"dial_digit": Color("f0dfb7"),
		"enamel": Color("dbe5e7"),
		"text": Color("e2e9eb"),
		"text_muted": Color("a3b5c1"),
		"text_on_dark": Color("eef2f1"),
		"text_on_dark_muted": Color("b0c0ca"),
		"card_rose": Color("292a2d"),
		"card_jade": Color("1e303d"),
		"card_blue": Color("1d3449"),
	})
	var meter := NightMeter.new()
	meter.line_col = context.get_color("cyan")
	meter.gold_col = context.get_color("gold")
	meter.red_col = context.get_color("danger")
	meter.dark_col = context.get_color("wood_dark")
	var slot := context.get_slot("overlay_decor")
	if slot != null:
		slot.add_child(meter)
	context.notify("蓝钢夜班已启用：冷拉丝钢台 + 动态夜班波形仪", "success")
