class_name JHRailSignalWidget
extends Control
## 驾驶 HUD 右上角的常驻闭塞信号卡：三灯位色灯信号机、前方信号距离、闭塞分区条与冒进停车提示。

const COL_RED := Color("ff5b4a")
const COL_YELLOW := Color("ffd15c")
const COL_GREEN := Color("69f59a")
const COL_DARK := Color("7b807b")

var theme_ref: JHRailMillenniumTheme
var snapshot: Dictionary = {}

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(388.0, 248.0)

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
	draw_string(display, Vector2(18.0, 25.0), "三显示自动闭塞", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, gold)
	draw_string(mono, Vector2(w - 210.0, 24.0), "1986 · 继电器逻辑", HORIZONTAL_ALIGNMENT_RIGHT, 192.0, 11, muted)

	var next: Dictionary = snapshot.get("next", {}) if snapshot.get("next", {}) is Dictionary else {}
	var asp := int(next.get("aspect", BlockSignalling.Aspect.DARK)) if not next.is_empty() else BlockSignalling.Aspect.DARK
	var col := _aspect_color(asp)

	# 三灯位信号机图示：上绿、中黄、下红，符合本模型采用的三显示通过信号机示意。
	draw_rect(Rect2(20.0, 40.0, 42.0, 108.0), Color(0.025, 0.027, 0.028, 0.96), true)
	draw_rect(Rect2(20.0, 40.0, 42.0, 108.0), theme_ref.with_alpha("line_soft", 0.95), false, 1.2)
	for lamp in 3:
		var center := Vector2(41.0, 60.0 + float(lamp) * 32.0)
		var lamp_aspect := BlockSignalling.Aspect.GREEN if lamp == 2 else (BlockSignalling.Aspect.YELLOW if lamp == 1 else BlockSignalling.Aspect.RED)
		var lamp_col := _aspect_color(lamp_aspect)
		if asp == lamp_aspect:
			draw_circle(center, 15.0, Color(lamp_col, 0.24))
			draw_circle(center, 10.0, lamp_col)
			draw_circle(center - Vector2(2.5, 2.5), 3.0, Color(1.0, 1.0, 1.0, 0.55))
		else:
			draw_circle(center, 9.0, Color(0.085, 0.088, 0.085, 1.0))
			draw_arc(center, 9.0, 0.0, TAU, 20, theme_ref.with_alpha("line_soft", 0.85), 1.0, true)

	var x_text := 78.0
	var right_w := w - x_text - 16.0
	if next.is_empty():
		draw_string(body, Vector2(x_text, 70.0), "前方通过信号机", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		draw_string(display, Vector2(x_text, 102.0), "等待信号系统", HORIZONTAL_ALIGNMENT_LEFT, -1, 26, text_col)
		draw_string(body, Vector2(x_text, 126.0), "正在初始化闭塞分区与轨道电路…", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, muted)
	else:
		draw_string(body, Vector2(x_text, 59.0), "前方通过信号机  %s" % String(next.get("signal_id", "T?")), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, muted)
		draw_string(display, Vector2(x_text, 96.0), "%s · %s" % [String(next.get("signal_id", "T?")), String(next.get("aspect_name", "未知"))], HORIZONTAL_ALIGNMENT_LEFT, right_w, 29, col)
		draw_string(mono, Vector2(x_text, 121.0), "距离 %d m  ·  当前 %s  ·  保护 %s" % [int(round(float(next.get("distance", 0.0)))), String(snapshot.get("current_block_id", "B?")), String(next.get("block_id", "B?"))], HORIZONTAL_ALIGNMENT_LEFT, right_w, 12, text_col)
		var hint := _hint_for(asp)
		draw_string(body, Vector2(x_text, 143.0), hint, HORIZONTAL_ALIGNMENT_LEFT, right_w, 12, muted)

	draw_line(Vector2(16.0, 155.0), Vector2(w - 16.0, 155.0), theme_ref.with_alpha("line", 0.45), 1.0, true)
	draw_string(body, Vector2(18.0, 174.0), "闭塞分区 / 轨道电路", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, gold)
	draw_string(body, Vector2(w - 222.0, 174.0), "● 信号灯位   ▮ 占用   ▢ 当前分区", HORIZONTAL_ALIGNMENT_RIGHT, 204.0, 10, muted)

	var blocks: Array = snapshot.get("blocks", []) if snapshot.get("blocks", []) is Array else []
	var n := blocks.size()
	if n > 0:
		var x0 := 16.0
		var gap := 3.0
		var total_w := w - 32.0
		var cw := (total_w - gap * float(n - 1)) / float(n)
		var y0 := 183.0
		var ch := 32.0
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
			draw_rect(Rect2(bx, y0, cw, ch), fill, true)
			var border := gold if i == cur_block else theme_ref.with_alpha("line_soft", 0.95)
			draw_rect(Rect2(bx, y0, cw, ch), border, false, 2.0 if i == cur_block else 1.0)
			var s_asp := int(b.get("aspect", BlockSignalling.Aspect.DARK))
			var sc := _aspect_color(s_asp)
			draw_circle(Vector2(bx + 10.0, y0 + 10.0), 3.8, sc)
			if s_asp == BlockSignalling.Aspect.DARK:
				draw_arc(Vector2(bx + 10.0, y0 + 10.0), 4.2, 0.0, TAU, 12, muted, 1.0, true)
			draw_string(mono, Vector2(bx + 13.0, y0 + 24.0), String(b.get("block_id", "B%d" % (i + 1))), HORIZONTAL_ALIGNMENT_CENTER, cw - 16.0, 11, text_col)

	if bool(snapshot.get("trip_active", false)):
		draw_rect(Rect2(14.0, 221.0, w - 28.0, 21.0), Color(0.44, 0.08, 0.055, 0.97), true)
		draw_rect(Rect2(14.0, 221.0, w - 28.0, 21.0), COL_RED, false, 1.2)
		draw_string(body, Vector2(18.0, 236.0), "冒进信号 · 自动停车动作中 · 停稳后按 R 解锁", HORIZONTAL_ALIGNMENT_CENTER, w - 36.0, 11, Color("fff0e6"))
	else:
		draw_string(body, Vector2(18.0, 236.0), "轨道继电器 ↑空闲/↓占用 · 绿=两分区空闲 · 黄=一分区空闲 · 红=占用", HORIZONTAL_ALIGNMENT_LEFT, w - 36.0, 10, muted)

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
