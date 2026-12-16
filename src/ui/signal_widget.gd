class_name JHRailSignalWidget
extends Control
## 驾驶 HUD 右上角的正视多灯位通过信号机与前方闭塞信息。

const COL_RED := Color("ff5b4a")
const COL_YELLOW := Color("ffd15c")
const COL_GREEN := Color("69f59a")
const COL_DARK := Color("7b807b")

var theme_ref: JHRailMillenniumTheme
var snapshot: Dictionary = {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(204.0, 388.0)

func set_snapshot(p_snap: Dictionary) -> void:
	snapshot = p_snap
	queue_redraw()

func _aspect_color(aspect: int) -> Color:
	match aspect:
		BlockSignalling.Aspect.RED:
			return COL_RED
		BlockSignalling.Aspect.YELLOW:
			return COL_YELLOW
		BlockSignalling.Aspect.GREEN:
			return COL_GREEN
		_:
			return COL_DARK

func _draw() -> void:
	if theme_ref == null:
		return
	theme_ref.draw_panel_surface(self, Rect2(Vector2.ZERO, size), "hud_control")
	var body := theme_ref.font("body")
	var display := theme_ref.font("display")
	var mono := theme_ref.font("mono")
	var text_col := theme_ref.color("text")
	var muted := theme_ref.color("text_muted")
	var gold := theme_ref.color("gold")
	var w := size.x
	# 竖直灯列置于信息卡左侧，正视展示八个独立透镜。
	draw_string(display, Vector2(15.0, 25.0), "通过信号", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, gold)
	draw_string(mono, Vector2(w - 12.0, 24.0), "1986 · 自动闭塞", HORIZONTAL_ALIGNMENT_RIGHT, w - 100.0, 10, muted)

	var next: Dictionary = snapshot.get("next", {}) if snapshot.get("next", {}) is Dictionary else {}
	var asp := int(next.get("aspect", BlockSignalling.Aspect.DARK)) if not next.is_empty() else BlockSignalling.Aspect.DARK
	var col := _aspect_color(asp)

	# 八灯位正视灯箱：黑色遮檐、圆形透镜和金属压圈；对应色灯按当前信号点亮。
	var housing := Rect2(12.0, 38.0, 62.0, 296.0)
	draw_rect(housing, Color("111719"), true)
	draw_rect(housing, theme_ref.with_alpha("steel_light", 0.50), false, 1.2)
	draw_rect(Rect2(15.0, 41.0, 56.0, 290.0), Color("202729"), false, 1.0)
	var active_slot := 3
	match asp:
		BlockSignalling.Aspect.RED: active_slot = 0
		BlockSignalling.Aspect.YELLOW: active_slot = 3
		BlockSignalling.Aspect.GREEN: active_slot = 7
	for lamp in 8:
		var cy := 57.0 + float(lamp) * 36.5
		var center := Vector2(43.0, cy)
		var bezel := Color("080b0c")
		draw_circle(center + Vector2(0.7, 1.2), 14.5, bezel)
		draw_circle(center, 13.4, Color("30383a"))
		draw_arc(center, 11.8, 0.0, TAU, 28, theme_ref.with_alpha("steel_light", 0.38), 1.0, true)
		var lens := Color("101516")
		if lamp == active_slot:
			lens = col
			draw_circle(center, 10.2, Color(col, 0.20))
		draw_circle(center, 9.2, lens)
		if lamp == active_slot:
			draw_circle(center - Vector2(2.4, 2.8), 2.2, Color(1.0, 1.0, 1.0, 0.52))
		draw_circle(center + Vector2(10.2, -7.0), 1.0, theme_ref.color("steel_light"))

	var x_text := 86.0
	var right_w := w - x_text - 12.0
	if next.is_empty():
		draw_string(body, Vector2(x_text, 70.0), "前方通过信号机", HORIZONTAL_ALIGNMENT_LEFT, right_w, 12, muted)
		draw_string(display, Vector2(x_text, 102.0), "等待信号系统", HORIZONTAL_ALIGNMENT_LEFT, right_w, 20, text_col)
		draw_string(body, Vector2(x_text, 126.0), "正在初始化闭塞分区…", HORIZONTAL_ALIGNMENT_LEFT, right_w, 11, muted)
	else:
		draw_string(body, Vector2(x_text, 59.0), "前方通过信号机", HORIZONTAL_ALIGNMENT_LEFT, right_w, 12, muted)
		draw_string(mono, Vector2(x_text, 80.0), String(next.get("signal_id", "T?")), HORIZONTAL_ALIGNMENT_LEFT, right_w, 15, gold)
		draw_string(display, Vector2(x_text, 110.0), String(next.get("aspect_name", "未知")), HORIZONTAL_ALIGNMENT_LEFT, right_w, 22, col)
		draw_string(mono, Vector2(x_text, 134.0), "距离 %d m" % int(round(float(next.get("distance", 0.0)))), HORIZONTAL_ALIGNMENT_LEFT, right_w, 11, text_col)
		draw_string(mono, Vector2(x_text, 153.0), "保护 %s" % String(next.get("block_id", "B?")), HORIZONTAL_ALIGNMENT_LEFT, right_w, 10, muted)

	draw_line(Vector2(10.0, 344.0), Vector2(w - 10.0, 344.0), theme_ref.with_alpha("line", 0.45), 1.0, true)
	draw_string(body, Vector2(14.0, 362.0), "闭塞分区 / 轨道电路", HORIZONTAL_ALIGNMENT_LEFT, w - 28.0, 11, gold)
	var blocks: Array = snapshot.get("blocks", []) if snapshot.get("blocks", []) is Array else []
	var n := blocks.size()
	if n > 0:
		var x0 := 12.0
		var gap := 3.0
		var total_w := w - 24.0
		var cw := (total_w - gap * float(n - 1)) / float(n)
		var y0 := 371.0
		var cur_block := int(snapshot.get("current_block", -1))
		for i in n:
			var b: Dictionary = blocks[i]
			var bx := x0 + float(i) * (cw + gap)
			var manual := bool(b.get("manual_occupied", false))
			var train_on := bool(b.get("train_occupied", false))
			var fill := theme_ref.color("paper_alt")
			if train_on and manual:
				fill = theme_ref.mix("paper_alt", "danger", 0.72)
			elif train_on:
				fill = theme_ref.mix("paper_alt", "danger", 0.58)
			elif manual:
				fill = theme_ref.mix("paper_alt", "warning", 0.48)
			draw_rect(Rect2(bx, y0, cw, 18.0), fill, true)
			var border := gold if i == cur_block else theme_ref.with_alpha("line_soft", 0.95)
			draw_rect(Rect2(bx, y0, cw, 18.0), border, false, 1.0)
			var sc := _aspect_color(int(b.get("aspect", BlockSignalling.Aspect.DARK)))
			draw_circle(Vector2(bx + 6.0, y0 + 6.0), 2.8, sc)
			draw_string(mono, Vector2(bx + 3.0, y0 + 15.0), String(b.get("block_id", "B%d" % (i + 1))), HORIZONTAL_ALIGNMENT_CENTER, cw - 5.0, 8, text_col)
	if bool(snapshot.get("trip_active", false)):
		draw_rect(Rect2(10.0, 394.0, w - 20.0, 19.0), Color(0.44, 0.08, 0.055, 0.97), true)
		draw_rect(Rect2(10.0, 394.0, w - 20.0, 19.0), COL_RED, false, 1.0)
		draw_string(body, Vector2(13.0, 408.0), "冒进信号 · 自动停车中", HORIZONTAL_ALIGNMENT_CENTER, w - 26.0, 10, Color("fff0e6"))

func _hint_for(aspect: int) -> String:
	match aspect:
		BlockSignalling.Aspect.RED:
			return "前方闭塞分区有车占用：立即停车，严禁越过红灯"
		BlockSignalling.Aspect.YELLOW:
			return "前方仅一个闭塞分区空闲：减速并准备在下一架红灯前停车"
		BlockSignalling.Aspect.GREEN:
			return "前方至少两个闭塞分区空闲：按规定速度运行"
		_:
			return "灯光熄灭：按停车信号办理，立即制动"
