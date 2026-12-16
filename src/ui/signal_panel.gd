class_name JHRailSignalPanel
extends VBoxContainer
## 控制中心“信号”页：闭塞分区与通过信号机一览、手动占用/断丝试验、前方黄/红灯快捷试验与冒进解锁。

signal manual_occupancy_toggled(block_index: int, occupied: bool)
signal lamp_fault_toggled(signal_index: int, lamp_index: int, failed: bool)
signal quick_test_requested(kind: String)
signal trip_ack_requested

const ASPECT_COLORS := [Color("ff5b4a"), Color("ffd15c"), Color("69f59a"), Color("8f948f")]
const LAMP_BUTTON_TEXTS := ["红断", "黄断", "绿断"]
const LAMP_NAMES := ["红灯", "黄灯", "绿灯"]

var theme_ref: JHRailMillenniumTheme
var _built := false
var _panel_bindings: Array = []
var _color_bindings: Array = []
var _button_bindings: Array = []
var _last_snapshot: Dictionary = {}

var _cur_block_label: Label
var _cur_range_label: Label
var _next_dot: Label
var _next_title: Label
var _next_detail: Label
var _next_hint: Label
var _driver_state_label: Label
var _trip_count_label: Label
var _ack_btn: Button
var _sig_dots: Array = []
var _sig_aspects: Array = []
var _sig_ranges: Array = []
var _track_labels: Array = []
var _occ_buttons: Array = []
var _fault_buttons: Array = []
var _row_cards: Array = []

func setup(p_theme: JHRailMillenniumTheme) -> void:
	theme_ref = p_theme
	name = "SignalPanel"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	if not _built:
		_build()
		_built = true

func _card_style(kind: String) -> StyleBoxFlat:
	match kind:
		"hero":
			return theme_ref._box(theme_ref.color("paper_bright"), 3, theme_ref.color("gold"), 1, 16, 12)
		"warn":
			return theme_ref._box(theme_ref.mix("paper_alt", "warning", 0.12), 2, theme_ref.with_alpha("warning", 0.70), 1, 14, 10)
		"soft":
			return theme_ref._box(theme_ref.color("paper_alt"), 2, theme_ref.with_alpha("line_soft", 0.90), 1, 12, 10)
		_:
			return theme_ref._box(theme_ref.color("paper_bright"), 3, theme_ref.with_alpha("line_soft", 0.95), 1, 16, 12)

func _card(kind: String = "card") -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _card_style(kind))
	_panel_bindings.append({"panel": p, "kind": kind})
	return p

func _label(text: String, font_size: int, color_key: String = "text", font_kind: String = "body", bind: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", theme_ref.font(font_kind))
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", theme_ref.color(color_key))
	if bind:
		_color_bindings.append({"label": l, "color_key": color_key})
	return l

func _wrap(text: String, font_size: int, color_key: String = "text_muted", bind: bool = true) -> Label:
	var l := _label(text, font_size, color_key, "body", bind)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

func _apply_button_theme(b: Button, variant: String) -> void:
	for state in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(state, theme_ref.button_style(variant, state))
	b.add_theme_stylebox_override("focus", theme_ref.button_style(variant, "focus"))
	b.add_theme_color_override("font_color", theme_ref.button_font_color(variant, "normal"))
	b.add_theme_color_override("font_hover_color", theme_ref.button_font_color(variant, "hover"))
	b.add_theme_color_override("font_pressed_color", theme_ref.button_font_color(variant, "pressed"))
	b.add_theme_color_override("font_hover_pressed_color", theme_ref.button_font_color(variant, "pressed"))
	b.add_theme_color_override("font_disabled_color", theme_ref.button_font_color(variant, "disabled"))
	b.add_theme_color_override("font_focus_color", theme_ref.button_font_color(variant, "normal"))

func _button(text: String, variant: String = "secondary", min_height: float = 52.0, font_size: int = 14) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0.0, min_height)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", theme_ref.font("body"))
	b.add_theme_font_size_override("font_size", font_size)
	_apply_button_theme(b, variant)
	_button_bindings.append({"button": b, "variant": variant})
	return b

func refresh_theme() -> void:
	if theme_ref == null or not _built:
		return
	for entry in _panel_bindings:
		var p = entry["panel"]
		if is_instance_valid(p):
			(p as PanelContainer).add_theme_stylebox_override("panel", _card_style(String(entry["kind"])))
	for entry in _color_bindings:
		var l = entry["label"]
		if is_instance_valid(l):
			(l as Label).add_theme_color_override("font_color", theme_ref.color(String(entry["color_key"])))
	for entry in _button_bindings:
		var b = entry["button"]
		if is_instance_valid(b):
			_apply_button_theme(b as Button, String(entry["variant"]))
	if not _last_snapshot.is_empty():
		update_from_snapshot(_last_snapshot)

func _build() -> void:
	_panel_bindings.clear()
	_color_bindings.clear()
	_button_bindings.clear()
	_sig_dots.clear()
	_sig_aspects.clear()
	_sig_ranges.clear()
	_track_labels.clear()
	_occ_buttons.clear()
	_fault_buttons.clear()
	_row_cards.clear()

	var summary_row := HBoxContainer.new()
	summary_row.add_theme_constant_override("separation", 10)
	summary_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(summary_row)

	# 当前分区
	var cur_card := _card("hero")
	cur_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cur_card.custom_minimum_size = Vector2(230.0, 104.0)
	summary_row.add_child(cur_card)
	var cur_v := VBoxContainer.new()
	cur_v.add_theme_constant_override("separation", 0)
	cur_card.add_child(cur_v)
	cur_v.add_child(_label("当前闭塞分区", 12, "text_muted"))
	_cur_block_label = _label("B—", 28, "dial_digit", "mono", false)
	cur_v.add_child(_cur_block_label)
	_cur_range_label = _label("等待轨道电路…", 11, "text_on_dark_muted", "body", false)
	cur_v.add_child(_cur_range_label)

	# 前方信号
	var next_card := _card("card")
	next_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next_card.custom_minimum_size = Vector2(300.0, 104.0)
	summary_row.add_child(next_card)
	var next_h := HBoxContainer.new()
	next_h.add_theme_constant_override("separation", 10)
	next_card.add_child(next_h)
	_next_dot = _label("●", 34, "text_muted", "body", false)
	_next_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	next_h.add_child(_next_dot)
	var next_v := VBoxContainer.new()
	next_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	next_v.add_theme_constant_override("separation", 0)
	next_h.add_child(next_v)
	next_v.add_child(_label("前方通过信号机", 12, "text_muted"))
	_next_title = _label("T— · 等待", 24, "text", "display", false)
	next_v.add_child(_next_title)
	_next_detail = _label("距离 — m", 12, "text_muted", "body", false)
	next_v.add_child(_next_detail)

	# 司机监督
	var drv_card := _card("soft")
	drv_card.custom_minimum_size = Vector2(270.0, 104.0)
	summary_row.add_child(drv_card)
	var drv_v := VBoxContainer.new()
	drv_v.add_theme_constant_override("separation", 3)
	drv_card.add_child(drv_v)
	drv_v.add_child(_label("司机监督 / 自动停车", 12, "text_muted"))
	_driver_state_label = _label("正常", 20, "jade", "display", false)
	drv_v.add_child(_driver_state_label)
	_trip_count_label = _label("冒进记录 0 次", 11, "text_muted", "body", false)
	drv_v.add_child(_trip_count_label)
	_ack_btn = _button("确认解锁  R", "primary", 52.0, 13)
	_ack_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ack_btn.pressed.connect(func() -> void: trip_ack_requested.emit())
	drv_v.add_child(_ack_btn)

	# 当前信号提示
	var hint_card := _card("soft")
	hint_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(hint_card)
	_next_hint = _wrap("三显示规则：红灯=前方分区占用；黄灯=仅一个分区空闲；绿灯=至少两个分区空闲。灯丝监督按主副灯丝均断模拟：绿/黄灯失效转红灯，红灯失效灭灯并按停车办理。", 13, "text", false)
	hint_card.add_child(_next_hint)

	# 分区与信号机列表标题
	var sec_row := HBoxContainer.new()
	sec_row.add_theme_constant_override("separation", 10)
	add_child(sec_row)
	sec_row.add_child(_label("闭塞分区与通过信号机", 18, "text", "display"))
	sec_row.add_child(_label("6 个轨道电路分区 · 灯丝监督", 12, "jade", "mono"))
	var sec_sp := Control.new()
	sec_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sec_row.add_child(sec_sp)
	sec_row.add_child(_label("仿真试验注入 · 非现场操作", 11, "text_muted"))

	# 快捷试验
	var quick_row := HBoxContainer.new()
	quick_row.add_theme_constant_override("separation", 8)
	quick_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(quick_row)
	var yellow_btn := _button("前方黄灯试验", "touch_primary", 52.0, 14)
	yellow_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	yellow_btn.pressed.connect(_on_quick_pressed.bind("yellow"))
	quick_row.add_child(yellow_btn)
	var red_btn := _button("前方红灯试验", "touch_danger", 52.0, 14)
	red_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	red_btn.pressed.connect(_on_quick_pressed.bind("red"))
	quick_row.add_child(red_btn)
	var clear_btn := _button("清除占用与断丝", "touch", 52.0, 14)
	clear_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clear_btn.pressed.connect(_on_quick_pressed.bind("clear"))
	quick_row.add_child(clear_btn)
	var white_btn := _button("白灯调车试验", "touch", 52.0, 13)
	white_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	white_btn.pressed.connect(_on_quick_pressed.bind("white"))
	quick_row.add_child(white_btn)
	var green_yellow_btn := _button("绿黄预告试验", "touch", 52.0, 13)
	green_yellow_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	green_yellow_btn.pressed.connect(_on_quick_pressed.bind("green_yellow"))
	quick_row.add_child(green_yellow_btn)
	var red_yellow_btn := _button("红黄引导试验", "touch_danger", 52.0, 13)
	red_yellow_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	red_yellow_btn.pressed.connect(_on_quick_pressed.bind("red_yellow"))
	quick_row.add_child(red_yellow_btn)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	add_child(grid)

	for i in BlockSignalling.DEFAULT_BLOCK_COUNT:
		var row_card := _card("soft")
		row_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		grid.add_child(row_card)
		_row_cards.append(row_card)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		row_card.add_child(row)
		var left := VBoxContainer.new()
		left.custom_minimum_size.x = 150.0
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left.add_theme_constant_override("separation", 2)
		row.add_child(left)
		var title_row := HBoxContainer.new()
		title_row.add_theme_constant_override("separation", 6)
		left.add_child(title_row)
		var dot := _label("●", 21, "text_muted", "body", false)
		title_row.add_child(dot)
		_sig_dots.append(dot)
		var asp_l := _label("T%d · 等待" % (i + 1), 16, "text", "display", false)
		asp_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		title_row.add_child(asp_l)
		_sig_aspects.append(asp_l)
		var range_l := _label("B%d · — m" % (i + 1), 11, "text_muted", "mono", false)
		left.add_child(range_l)
		_sig_ranges.append(range_l)
		var track_l := _label("轨道电路：等待", 12, "text_muted", "body", false)
		left.add_child(track_l)
		_track_labels.append(track_l)

		var btn_col := VBoxContainer.new()
		btn_col.add_theme_constant_override("separation", 4)
		btn_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(btn_col)
		var btn_row := HBoxContainer.new()
		btn_row.add_theme_constant_override("separation", 4)
		btn_col.add_child(btn_row)
		var occ := _button("占用", "touch", 52.0, 13)
		occ.toggle_mode = true
		occ.custom_minimum_size.x = 58.0
		occ.tooltip_text = "人工占用 B%d 的轨道电路（试验）" % (i + 1)
		occ.toggled.connect(_on_occ_toggled.bind(i))
		btn_row.add_child(occ)
		_occ_buttons.append(occ)
		var fault_row: Array = []
		for lamp in 3:
			var fb := _button(String(LAMP_BUTTON_TEXTS[lamp]), "touch", 52.0, 12)
			fb.toggle_mode = true
			fb.custom_minimum_size.x = 52.0
			fb.tooltip_text = "模拟 T%d 的%s灯主副灯丝均断（灯位失效）" % [i + 1, String(LAMP_NAMES[lamp])]
			fb.toggled.connect(_on_fault_toggled.bind(i, lamp))
			btn_row.add_child(fb)
			fault_row.append(fb)
		_fault_buttons.append(fault_row)

	# 说明与史实口径
	var note_card := _card("warn")
	note_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(note_card)
	var note_v := VBoxContainer.new()
	note_v.add_theme_constant_override("separation", 4)
	note_card.add_child(note_v)
	note_v.add_child(_label("史实口径与实现边界", 15, "gold", "display"))
	note_v.add_child(_wrap("1986 年前后，中国铁路干线与主要站场已是继电器逻辑的时代：区间用继电半自动/三显示自动闭塞，站内以 6502 电气集中为代表，室外依靠轨道电路、电动转辙机与透镜式色灯信号机。", 13, "text"))
	note_v.add_child(_wrap("本线是无道岔单线闭环，因此只实现能真实运行的三显示自动闭塞（6 个轨道电路分区、每区入口一架三灯位通过信号机、灯丝失效降级、越红灯自动停车监督）。没有道岔与进路锁闭/解锁，不冒充 6502 站内联锁；自动停车是仿 1980 年代机车信号 + 自动停车装置的游戏化监督。", 13, "text_muted"))
	note_v.add_child(_wrap("资料出处：维基百科《自动闭塞》《轨道电路》《闭塞 (铁路)》；人民铁道网《铁路老物件会说话丨6502 电气集中联锁控制台》（2023-10-08）；2019 年铁路信号培训《室外三大件》。整理稿见 docs/铁路信号调研_1986.md。", 11, "text_muted"))

func _on_quick_pressed(kind: String) -> void:
	quick_test_requested.emit(kind)

func _on_occ_toggled(pressed: bool, block_index: int) -> void:
	manual_occupancy_toggled.emit(block_index, pressed)

func _on_fault_toggled(pressed: bool, signal_index: int, lamp_index: int) -> void:
	lamp_fault_toggled.emit(signal_index, lamp_index, pressed)

func _aspect_color(aspect: int) -> Color:
	if aspect >= 0 and aspect < ASPECT_COLORS.size():
		return ASPECT_COLORS[aspect]
	return ASPECT_COLORS[3]

func _hint_text(aspect: int, next_block_id: String) -> String:
	match aspect:
		BlockSignalling.Aspect.RED:
			return "下一架 %s 为红灯：%s 已被占用。列车必须在该信号机前停车，越过将触发自动停车。" % [String(_last_snapshot.get("next", {}).get("signal_id", "T?")), next_block_id]
		BlockSignalling.Aspect.YELLOW:
			return "下一架 %s 为黄灯：本分区空闲，但其前方分区被占用。应减速，并准备在再下一架红灯前停车。" % String(_last_snapshot.get("next", {}).get("signal_id", "T?"))
		BlockSignalling.Aspect.GREEN:
			return "下一架 %s 为绿灯：本分区及其前方分区均空闲，可按线路允许速度运行。" % String(_last_snapshot.get("next", {}).get("signal_id", "T?"))
		_:
			return "下一架 %s 为灭灯：红灯灯丝监督失效，信号不得开放，按停车信号办理并立即制动。" % String(_last_snapshot.get("next", {}).get("signal_id", "T?"))

func update_from_snapshot(snap: Dictionary) -> void:
	_last_snapshot = snap
	if not _built:
		return
	var blocks: Array = snap.get("blocks", []) if snap.get("blocks", []) is Array else []
	var signals: Array = snap.get("signals", []) if snap.get("signals", []) is Array else []
	var cur := int(snap.get("current_block", 0))
	if cur >= 0 and cur < blocks.size():
		var cb: Dictionary = blocks[cur]
		_cur_block_label.text = String(cb.get("block_id", "B?"))
		_cur_range_label.text = "保护信号 %s · %s" % [String(cb.get("signal_id", "T?")), String(cb.get("range_text", ""))]
	var next: Dictionary = snap.get("next", {}) if snap.get("next", {}) is Dictionary else {}
	if not next.is_empty():
		var asp := int(next.get("aspect", BlockSignalling.Aspect.DARK))
		var col := _aspect_color(asp)
		_next_dot.add_theme_color_override("font_color", col)
		_next_title.text = "%s · %s" % [String(next.get("signal_id", "T?")), String(next.get("aspect_name", "未知"))]
		_next_title.add_theme_color_override("font_color", col)
		_next_detail.text = "距离 %d m  ·  保护 %s  ·  当前 %s" % [int(round(float(next.get("distance", 0.0)))), String(next.get("block_id", "B?")), String(snap.get("current_block_id", "B?"))]
		_next_hint.text = _hint_text(asp, String(next.get("block_id", "B?")))
	else:
		_next_dot.add_theme_color_override("font_color", theme_ref.color("text_muted"))
		_next_title.text = "T— · 等待"
		_next_title.add_theme_color_override("font_color", theme_ref.color("text"))

	var tripped := bool(snap.get("trip_active", false))
	var speed := float(snap.get("speed_kmh", 0.0))
	if tripped:
		_driver_state_label.text = "自动停车"
		_driver_state_label.add_theme_color_override("font_color", theme_ref.color("danger"))
		_trip_count_label.text = "冒进/自动停车记录 %d 次" % int(snap.get("trip_count", 0))
		_ack_btn.disabled = speed > 0.5
		_ack_btn.text = "停稳后解锁" if speed > 0.5 else "确认解锁  R"
	else:
		_driver_state_label.text = "正常"
		_driver_state_label.add_theme_color_override("font_color", theme_ref.color("jade"))
		_trip_count_label.text = "冒进/自动停车记录 %d 次" % int(snap.get("trip_count", 0))
		_ack_btn.disabled = true
		_ack_btn.text = "确认解锁  R"

	var n := mini(blocks.size(), _sig_aspects.size())
	for i in n:
		var b: Dictionary = blocks[i]
		var s: Dictionary = signals[i] if i < signals.size() else {}
		var asp := int(b.get("aspect", BlockSignalling.Aspect.DARK))
		var col := _aspect_color(asp)
		(_sig_dots[i] as Label).add_theme_color_override("font_color", col)
		var asp_label := _sig_aspects[i] as Label
		asp_label.text = "%s · %s" % [String(b.get("signal_id", "T%d" % (i + 1))), String(b.get("aspect_name", "未知"))]
		asp_label.add_theme_color_override("font_color", col)
		(_sig_ranges[i] as Label).text = "%s · %s" % [String(b.get("block_id", "B%d" % (i + 1))), String(b.get("range_text", ""))]
		var t_label := _track_labels[i] as Label
		t_label.text = "轨道电路：%s" % String(b.get("reason", "未知"))
		var t_col := theme_ref.color("jade")
		if bool(b.get("train_occupied", false)):
			t_col = theme_ref.color("danger")
		elif bool(b.get("manual_occupied", false)):
			t_col = theme_ref.color("warning")
		t_label.add_theme_color_override("font_color", t_col)
		(_occ_buttons[i] as Button).set_pressed_no_signal(bool(b.get("manual_occupied", false)))
		var fails: Array = s.get("faults", []) if s.get("faults", []) is Array else []
		var f_buttons: Array = _fault_buttons[i]
		for lamp in 3:
			var failed := bool(fails[lamp]) if lamp < fails.size() else false
			(f_buttons[lamp] as Button).set_pressed_no_signal(failed)
		# 故障状态由灯位颜色、显示降级和按下的故障按钮共同表达，避免把行宽撑出滚动区域。
