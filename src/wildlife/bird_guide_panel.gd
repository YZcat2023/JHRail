class_name BirdGuidePanel
extends CanvasLayer
## B 键飞鸟图鉴面板：按 7 个区域展示 10 种鸟、当季出现数量、当前随机动作统计与最近事件。
## 面板不依赖主 HUD，独立挂在 BirdSystem 下，layer=20（高于 HUD=10，低于毛玻璃首页=30）。

const COL_BG := Color(0.050, 0.066, 0.066, 0.965)
const COL_CARD := Color(0.095, 0.118, 0.112, 0.92)
const COL_CARD_HOVER := Color(0.14, 0.17, 0.16, 0.96)
const COL_TEXT := Color(0.95, 0.93, 0.87, 1.0)
const COL_MUTED := Color(0.73, 0.77, 0.73, 0.92)
const COL_GOLD := Color(0.88, 0.70, 0.42, 1.0)
const COL_LINE := Color(0.72, 0.61, 0.42, 0.42)

var system = null
var _root: Control
var _overlay: Control
var _panel: PanelContainer
var _title_label: Label
var _subtitle_label: Label
var _seed_label: Label
var _pause_btn: Button
var _reseed_btn: Button
var _close_btn: Button
var _event_label: Label
var _live_labels: Dictionary = {}
var _species_btns: Dictionary = {}
var _rows_boxes: Dictionary = {}
var _region_btns: Dictionary = {}
var _all_btn: Button
var _cards: Dictionary = {}
var _open := false
var _capture_hidden := false
var _ui_timer := 0.0
var _first_live_timer := 0.0

func setup(p_system) -> void:
	system = p_system
	layer = 20
	_build_ui()
	_apply_fonts()
	set_process(true)

func _apply_fonts() -> void:
	var names := PackedStringArray(["Noto Sans SC", "Source Han Sans SC", "Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC", "sans-serif"])
	var f := SystemFont.new()
	f.font_names = names
	f.font_weight = 500
	var th := Theme.new()
	th.default_font = f
	th.default_font_size = 14
	if _panel != null:
		_panel.theme = th

func is_open() -> bool:
	return _open

func set_capture_hidden(hidden: bool) -> void:
	_capture_hidden = hidden
	if hidden:
		_open = false
		if _overlay != null:
			_overlay.visible = false

func _style(bg: Color, border: Color, radius: int = 14, border_px: int = 1, left_accent: Color = Color(-1, -1, -1, -1)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_px
	sb.border_width_right = border_px
	sb.border_width_top = border_px
	sb.border_width_bottom = border_px
	if left_accent.a >= 0.0:
		sb.border_color = border
		sb.border_width_left = 3
		# StyleBoxFlat 只有一个边框颜色，因此用独立内嵌色条呈现区域强调色。
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.content_margin_left = 16.0
	sb.content_margin_right = 16.0
	sb.content_margin_top = 12.0
	sb.content_margin_bottom = 12.0
	return sb

func _label(text: String, size: int, color: Color, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func _make_button(text: String, size: int = 14, primary: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", COL_TEXT if not primary else Color(0.10, 0.08, 0.05))
	b.add_theme_color_override("font_hover_color", Color(1, 0.98, 0.92) if not primary else Color(0.05, 0.04, 0.02))
	b.add_theme_color_override("font_pressed_color", COL_GOLD)
	var bg := Color(0.16, 0.19, 0.18, 0.92) if not primary else Color(0.86, 0.69, 0.42, 0.97)
	var hov := Color(0.23, 0.27, 0.25, 0.98) if not primary else Color(0.94, 0.78, 0.50, 1.0)
	var prs := Color(0.12, 0.14, 0.14, 0.98) if not primary else Color(0.78, 0.61, 0.36, 1.0)
	var normal_sb := _style(bg, Color(0.62, 0.56, 0.43, 0.45), 10)
	normal_sb.content_margin_left = 14.0
	normal_sb.content_margin_right = 14.0
	normal_sb.content_margin_top = 7.0
	normal_sb.content_margin_bottom = 7.0
	var hover_sb := normal_sb.duplicate() as StyleBoxFlat
	hover_sb.bg_color = hov
	hover_sb.border_color = Color(0.86, 0.72, 0.48, 0.8)
	var pressed_sb := normal_sb.duplicate() as StyleBoxFlat
	pressed_sb.bg_color = prs
	b.add_theme_stylebox_override("normal", normal_sb)
	b.add_theme_stylebox_override("hover", hover_sb)
	b.add_theme_stylebox_override("pressed", pressed_sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b

func _build_ui() -> void:
	_root = Control.new()
	_root.name = "BirdGuideRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	# 全屏遮罩
	_overlay = Control.new()
	_overlay.name = "BirdGuideOverlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.visible = false
	_root.add_child(_overlay)
	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.015, 0.022, 0.028, 0.66)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(scrim)
	_panel = PanelContainer.new()
	_panel.name = "BirdGuidePanel"
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.offset_left = 56.0
	_panel.offset_right = -56.0
	_panel.offset_top = 40.0
	_panel.offset_bottom = -40.0
	_panel.add_theme_stylebox_override("panel", _style(COL_BG, COL_LINE, 20))
	_overlay.add_child(_panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 16)
	_panel.add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)
	# 标题行
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	vbox.add_child(header)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 1)
	header.add_child(title_box)
	var kicker := _label("JHRail · 沿线飞鸟生态", 11, COL_GOLD)
	title_box.add_child(kicker)
	_title_label = _label("飞羽图鉴  /  中国常见飞鸟", 27, COL_TEXT)
	title_box.add_child(_title_label)
	_subtitle_label = _label("7 个地理区域 · 10 个常见物种 · 丰度按生境/季节抽样 · 每只鸟按权重随机选择动作", 12, COL_MUTED)
	title_box.add_child(_subtitle_label)
	_seed_label = _label("种子 —", 12, COL_GOLD)
	_seed_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_seed_label)
	_pause_btn = _make_button("暂停飞鸟", 13)
	_pause_btn.custom_minimum_size = Vector2(104, 38)
	_pause_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_pause_btn.pressed.connect(_on_pause_pressed)
	header.add_child(_pause_btn)
	_reseed_btn = _make_button("重掷随机", 13)
	_reseed_btn.custom_minimum_size = Vector2(104, 38)
	_reseed_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_reseed_btn.tooltip_text = "换一套随机种子重新抽样：个体数、位置与动作都会跟着变"
	_reseed_btn.pressed.connect(_on_reseed_pressed)
	header.add_child(_reseed_btn)
	_close_btn = _make_button("✕  返回驾驶", 13, true)
	_close_btn.custom_minimum_size = Vector2(134, 38)
	_close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_close_btn.pressed.connect(close)
	header.add_child(_close_btn)
	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 1)
	rule.color = Color(0.72, 0.61, 0.42, 0.34)
	vbox.add_child(rule)
	# 区域卡片
	var grid := GridContainer.new()
	grid.name = "RegionGrid"
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 物种行按实际抽样动态增减，区域多时内容会高于面板：整块放进纵向滚动区，避免溢出。
	var scroll := ScrollContainer.new()
	scroll.name = "RegionScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_child(grid)
	vbox.add_child(scroll)
	for rid in BirdCatalog.REGION_ORDER:
		var card := _build_region_card(rid)
		grid.add_child(card)
	# 底部事件条
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	vbox.add_child(footer)
	var ev_title := _label("最近动作", 12, COL_GOLD)
	ev_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_child(ev_title)
	_event_label = _label("等待第一段随机动作…", 13, COL_TEXT)
	_event_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_event_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_event_label.clip_text = true
	footer.add_child(_event_label)
	var burst_btn := _make_button("随机触发 8 只", 13)
	burst_btn.tooltip_text = "随机挑 8 只鸟，立刻换成一个与当前不同的飞行动作"
	burst_btn.pressed.connect(_on_burst_pressed)
	footer.add_child(burst_btn)
	_all_btn = _make_button("全员随机换动作", 13, true)
	_all_btn.tooltip_text = "让当前季节全部飞鸟同时随机换动作"
	_all_btn.pressed.connect(_on_all_pressed)
	footer.add_child(_all_btn)

func _build_region_card(rid: String) -> PanelContainer:
	var rd: Dictionary = BirdCatalog.region(rid)
	var tone: Color = rd.get("tone", COL_GOLD)
	var card := PanelContainer.new()
	card.name = "RegionCard_" + rid
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _style(COL_CARD, Color(0.50, 0.55, 0.50, 0.28), 12))
	card.tooltip_text = "%s\n%s\n%s" % [String(rd.get("name", rid)), String(rd.get("habitat", "")), String(rd.get("range", ""))]
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)
	var accent := ColorRect.new()
	accent.custom_minimum_size = Vector2(5, 20)
	accent.color = tone
	accent.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(accent)
	var name_btn := Button.new()
	name_btn.text = "%s  %d 种" % [String(rd.get("name", rid)), BirdCatalog.region_species_ids(rid).size()]
	name_btn.flat = true
	name_btn.focus_mode = Control.FOCUS_NONE
	name_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	name_btn.add_theme_font_size_override("font_size", 17)
	name_btn.add_theme_color_override("font_color", COL_TEXT)
	name_btn.add_theme_color_override("font_hover_color", tone.lightened(0.35))
	name_btn.add_theme_color_override("font_pressed_color", tone)
	name_btn.tooltip_text = "点击：让该区域全部飞鸟随机换一个动作"
	name_btn.pressed.connect(_on_region_pressed.bind(rid))
	head.add_child(name_btn)
	_region_btns[rid] = name_btn
	var habitat := _label(String(rd.get("habitat", "")), 12, COL_MUTED)
	habitat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	habitat.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	habitat.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(habitat)
	# 物种行按当前种子的实际抽样结果动态重建（丰度随区域生境/季节变化，重掷后组成会变）。
	var rows := VBoxContainer.new()
	rows.name = "Rows_" + rid
	rows.add_theme_constant_override("separation", 5)
	v.add_child(rows)
	_rows_boxes[rid] = rows
	_cards[rid] = card
	return card

func open() -> void:
	if _capture_hidden or system == null or system.agents.is_empty():
		return
	_open = true
	_overlay.visible = true
	refresh_now()

func close() -> void:
	_open = false
	if _overlay != null:
		_overlay.visible = false

func toggle() -> void:
	if _open:
		close()
	else:
		open()

func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and (ke.keycode == KEY_B or ke.keycode == KEY_ESCAPE):
			close()
			get_viewport().set_input_as_handled()
			return
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton or event is InputEventMouseMotion:
		# 面板打开时吞掉鼠标事件，避免穿透到主 HUD 或轨道相机。
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if not _open:
		return
	_first_live_timer -= delta
	_ui_timer -= delta
	if _first_live_timer <= 0.0:
		_first_live_timer = 0.25
		refresh_live()
	if _ui_timer <= 0.0:
		_ui_timer = 0.15
		refresh_header()

## 按当前区域/季节/种子的实际抽样结果重建所有物种行，避免换季或重掷后残留旧行。
func _rebuild_rows() -> void:
	if system == null:
		return
	_live_labels.clear()
	_species_btns.clear()
	for rid in _rows_boxes.keys():
		var box: VBoxContainer = _rows_boxes[rid]
		if box == null or not is_instance_valid(box):
			continue
		for ch in box.get_children():
			box.remove_child(ch)
			ch.queue_free()
		var rn := 0
		var absent: Array = []
		for sid in BirdCatalog.region_species_ids(String(rid)):
			var sp: Dictionary = BirdCatalog.species(sid)
			var cnt := int(system.planned_count(String(rid), sid))
			if cnt <= 0:
				absent.append(String(sp.get("name", sid)))
				continue
			rn += 1
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			box.add_child(row)
			var sb := _make_button("%s · %d只" % [String(sp.get("name", sid)), cnt], 14)
			sb.custom_minimum_size = Vector2(142, 30)
			sb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sb.add_theme_color_override("font_color", COL_TEXT if cnt > 0 else COL_MUTED)
			sb.tooltip_text = "%s  %s\n%s\n%s\n分布：%s\n点击：让这一种鸟全部随机换动作" % [
				String(sp.get("name", sid)), String(sp.get("latin", "")), String(sp.get("summary", "")),
				"辨识：" + _join_marks(sp.get("marks", [])), String(sp.get("range", "")),
			]
			sb.pressed.connect(_on_species_pressed.bind(sid))
			row.add_child(sb)
			if not _species_btns.has(sid):
				_species_btns[sid] = []
			(_species_btns[sid] as Array).append(sb)
			var live := _label("等待数据…", 12, COL_MUTED)
			live.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			live.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			live.clip_text = true
			live.tooltip_text = "该物种当前随机动作分布，每 0.25 秒刷新"
			row.add_child(live)
			if not _live_labels.has(sid):
				_live_labels[sid] = []
			(_live_labels[sid] as Array).append(live)
		if not absent.is_empty():
			var note := _label("本季不在此生境：%s" % "、".join(PackedStringArray(absent)), 11, COL_MUTED)
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(note)
		var rb: Button = _region_btns.get(rid)
		if rb != null and is_instance_valid(rb):
			rb.text = "%s  %d 种" % [String(BirdCatalog.region(rid).get("name", rid)), rn]

func refresh_all() -> void:
	_rebuild_rows()
	refresh_live()
	refresh_header()
	refresh_now()

func refresh_now() -> void:
	refresh_live()
	refresh_header()

func refresh_live() -> void:
	if system == null:
		return
	var rows: Dictionary = system.get_live_rows()
	for sid in _live_labels.keys():
		var row: Dictionary = rows.get(sid, {})
		var summary := String(row.get("summary", ""))
		if summary == "":
			summary = "等待数据…"
		for l in (_live_labels[sid] as Array):
			if l == null or not is_instance_valid(l):
				continue
			if l.text != summary:
				l.text = summary
			l.add_theme_color_override("font_color", COL_TEXT if int(row.get("active", 0)) > 0 else COL_MUTED)

func _refresh_season_labels() -> void:
	if system == null:
		return
	var s := clampi(int(system.season), 0, 3)
	var rows: Dictionary = system.get_live_rows()
	var total_n := int(system.agents.size())
	var species_n := 0
	var flocks := 0
	for sid in BirdCatalog.SPECIES_ORDER:
		var row: Dictionary = rows.get(sid, {})
		if int(row.get("planned", 0)) > 0:
			species_n += 1
		flocks += 1 if int(row.get("planned", 0)) >= 2 and BirdCatalog.is_flocking(BirdCatalog.species(sid), s) else 0
	if _subtitle_label != null and is_instance_valid(_subtitle_label):
		_subtitle_label.text = "7 个地理区域 · %s %d 个物种 / %d 只 · 秋季候鸟编队 %d 支 · 按季节与晨昏活动规律随机选择动作" % [BirdCatalog.season_name(s), species_n, total_n, flocks]
	if _all_btn != null and is_instance_valid(_all_btn):
		_all_btn.tooltip_text = "让%s全部 %d 只鸟同时随机换动作" % [BirdCatalog.season_name(s), total_n]

func refresh_header() -> void:
	if system == null:
		return
	_refresh_season_labels()
	var seed_txt := "种子 %d" % int(system.seed_value)
	_seed_label.text = seed_txt + ("  ·  已暂停" if system.paused else "")
	_pause_btn.text = "继续飞行" if system.paused else "暂停飞鸟"
	if system.events.is_empty():
		_event_label.text = "等待第一段随机动作…"
	else:
		var ev: Dictionary = system.events[system.events.size() - 1]
		var forced := "  ·  手动触发" if bool(ev.get("forced", false)) else ""
		_event_label.text = "刚刚  [%s]  %s%s    #%d" % [String(ev.get("name", "")), String(ev.get("action", "")), forced, int(ev.get("seq", 0))]

func _on_species_pressed(sid: String) -> void:
	if system == null:
		return
	system.trigger_random_species(sid)
	refresh_now()

func _on_region_pressed(rid: String) -> void:
	if system == null:
		return
	system.trigger_random_region(rid)
	refresh_now()

func _on_burst_pressed() -> void:
	if system == null:
		return
	system.trigger_random_burst(8)
	refresh_now()

func _on_all_pressed() -> void:
	if system == null:
		return
	for sid in BirdCatalog.SPECIES_ORDER:
		system.trigger_random_species(sid)
	refresh_now()

func _on_pause_pressed() -> void:
	if system == null:
		return
	system.paused = not system.paused
	refresh_header()

func _on_reseed_pressed() -> void:
	if system == null:
		return
	system.reseed_random()
	refresh_now()

func _join_marks(raw) -> String:
	var out := ""
	if raw is Array:
		for item in raw:
			if out != "":
				out += "；"
			out += String(item)
	return out
