class_name JHRailTaskEditor
extends CanvasLayer
## 任务编辑器：与驾驶模式无关的任务配置界面。顶部更重磨砂 liquid_glass 书签 + 分类面板。
## 任务 / 线路 / 车辆（玩家 + AI 列车）/ 时刻表 / 环境（季节·气温·天气·积雪独立）/ 目标 / 规则评分。

signal closed

const TABS := [
	{"id": "mission", "name": "任务", "icon": "mission"},
	{"id": "route", "name": "线路", "icon": "route"},
	{"id": "fleet", "name": "车辆", "icon": "fleet"},
	{"id": "timetable", "name": "时刻表", "icon": "timetable"},
	{"id": "environment", "name": "环境", "icon": "environment"},
	{"id": "objective", "name": "目标", "icon": "objective"},
	{"id": "rules", "name": "规则", "icon": "rules"},
]
const TAB_SUBTITLES := {
	"mission": "任务名称、编号、类型、难度与简报。任务只描述运营目标，不直接启动驾驶。",
	"route": "选择任务引用的线路，并维护沿线检查点与里程。",
	"fleet": "本务（玩家）列车与 AI 列车编组；AI 车遵循信号与时刻表，可设置策略、速度裕度与停放占轨。",
	"timetable": "运营开始 / 结束时间、检查点与逐车次时刻表（始发、通过、停靠、终到）。",
	"environment": "季节、气温、天气、积雪厚度、风速与时间流速。所有项独立保存，积雪不受天气限制。",
	"objective": "启用/停用任务目标并追加目标模板（准点、对标、信号、AI 运营、里程、限时、平稳）。",
	"rules": "失败条件、辅助权限、评分权重与金/银/铜评级线；底部给出当前校验结果。",
}
const RULE_ITEMS := [
	["fail_timeout", "超时失败", "超过运营结束时间仍未完成"],
	["fail_overspeed", "超速失败", "超过线路限速或目标阈值"],
	["fail_signal", "信号违章失败", "冒进信号或触发紧急制动"],
	["fail_collision", "冲突/脱轨失败", "列车冲突、挤岔或脱轨"],
	["manual_exit_fails", "手动退出视为失败", "任务进行中退出按失败结算"],
	["allow_pause", "允许暂停", "允许在运营中暂停时间"],
	["allow_reset", "允许重置", "允许重新开始本任务"],
]
const WEIGHT_NAMES := {"stop": "定点停车", "punctual": "时刻准点", "smooth": "平稳操纵", "compliance": "规章遵守"}
const SCORE_ICONS := {"stop": "objective", "punctual": "timetable", "smooth": "mission", "compliance": "rules"}

var main_ref = null
var fonts: JHRailHomeWidgets.Fonts
var doc: JHRailTaskDoc
var open_state := false
var active_tab := "mission"

var root: Control
var tab_buttons: Dictionary = {}
var panel_title: Label
var panel_subtitle: Label
var status_label: Label
var validation_label: Label
var panel_scroll: ScrollContainer
var panel_content: VBoxContainer
var doc_title_label: Label
var name_edit: LineEdit
var id_edit: LineEdit
var route_edit: Label

func setup(p_main) -> void:
	main_ref = p_main
	layer = 35
	fonts = JHRailHomeWidgets.Fonts.new()
	_build_shell()
	root.visible = false
	open_state = false
	set_process(false)

func is_open() -> bool:
	return open_state

func _track_length() -> float:
	if main_ref != null and main_ref.track != null:
		return main_ref.track.length
	return 1400.0

func open(tab_id: String = "", from_doc: JHRailTaskDoc = null) -> void:
	if not root.visible:
		_prepare_doc(from_doc)
	active_tab = tab_id if tab_id != "" else "mission"
	root.visible = true
	open_state = true
	set_process(true)
	_refresh_doc_bar()
	_update_tabs()
	_rebuild_panel()

func close_editor() -> void:
	if not open_state:
		return
	if doc != null:
		doc.save_to_disk()
	if main_ref != null and main_ref.has_method("set_current_task_doc"):
		main_ref.set_current_task_doc(doc)
	root.visible = false
	open_state = false
	set_process(false)
	closed.emit()

func _prepare_doc(from_doc: JHRailTaskDoc) -> void:
	if from_doc != null:
		doc = from_doc
		return
	if main_ref != null and main_ref.has_method("get_or_create_task_doc"):
		doc = main_ref.get_or_create_task_doc()
		return
	var rid := "jinghu_2000"
	if main_ref != null:
		rid = String(main_ref.current_route_id)
	doc = JHRailTaskDoc.create_for_route(rid, _track_length())

func _build_shell() -> void:
	root = Control.new()
	root.name = "TaskEditorRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.012, 0.020, 0.034, 0.34)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(backdrop)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 26)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	root.add_child(margin)
	var main_v := JHRailEditorKit.make_vbox(margin, 10)
	main_v.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var top := JHRailEditorKit.make_hbox(main_v, 12)
	top.custom_minimum_size = Vector2(0, 52)
	var brand := JHRailEditorKit.make_hbox(top, 9)
	brand.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand.add_child(JHRailEditorKit.make_icon("mission", 26))
	var brand_v := JHRailEditorKit.make_vbox(brand, 0)
	brand_v.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	brand_v.add_child(JHRailEditorKit.make_label(fonts, "任务编辑", 18, JHRailEditorKit.COL_TEXT, true))
	brand_v.add_child(JHRailEditorKit.make_label(fonts, "JHRail · SERVICE WORKSHOP", 10, JHRailEditorKit.COL_FAINT, false, false, true))
	top.add_child(JHRailEditorKit.make_spacer())
	var tabbar := JHRailEditorKit.make_tabbar(top)
	for td in TABS:
		var tab: JHRailEditorKit.EditorTab = JHRailEditorKit.EditorTab.new()
		tab.configure(String(td["name"]), String(td["icon"]), fonts)
		tab.pressed.connect(_on_tab_pressed.bind(String(td["id"])))
		tabbar["host"].add_child(tab)
		tab_buttons[String(td["id"])] = tab
	top.add_child(JHRailEditorKit.make_spacer())
	var actions := JHRailEditorKit.make_hbox(top, 8)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var save_btn: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	save_btn.configure("保存任务", "save", 122, 42, JHRailEditorKit.LOOK_BTN_PRIMARY, fonts, 13, 18)
	save_btn.pressed.connect(_on_save_pressed)
	actions.add_child(save_btn)
	var back_btn: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	back_btn.configure("返回", "back", 96, 42, JHRailEditorKit.LOOK_BTN, fonts, 13, 18)
	back_btn.pressed.connect(close_editor)
	actions.add_child(back_btn)

	var doc_panel := JHRailEditorKit.make_glass_panel(main_v, JHRailEditorKit.LOOK_DOC, 18, 10)
	doc_panel.custom_minimum_size = Vector2(0, 62)
	var doc_row := JHRailEditorKit.make_hbox(doc_panel, 12)
	doc_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	doc_title_label = JHRailEditorKit.make_label(fonts, "未命名任务", 15, JHRailEditorKit.COL_TEXT, true)
	doc_title_label.custom_minimum_size = Vector2(190, 0)
	doc_row.add_child(doc_title_label)
	doc_row.add_child(JHRailEditorKit.make_label(fonts, "任务编号", 11, JHRailEditorKit.COL_FAINT))
	id_edit = JHRailEditorKit.make_line_edit(fonts, "", 150, 13, true)
	id_edit.placeholder_text = "英文短编号"
	id_edit.text_changed.connect(_on_id_changed)
	doc_row.add_child(id_edit)
	doc_row.add_child(JHRailEditorKit.make_label(fonts, "任务名称", 11, JHRailEditorKit.COL_FAINT))
	name_edit = JHRailEditorKit.make_line_edit(fonts, "", 240, 14)
	name_edit.text_changed.connect(_on_name_changed)
	doc_row.add_child(name_edit)
	doc_row.add_child(JHRailEditorKit.make_spacer())
	doc_row.add_child(JHRailEditorKit.make_label(fonts, "引用线路", 11, JHRailEditorKit.COL_FAINT))
	route_edit = JHRailEditorKit.make_label(fonts, "—", 14, JHRailEditorKit.COL_ACCENT, true)
	doc_row.add_child(route_edit)

	panel_glass_add(main_v)

func panel_glass_add(main_v: VBoxContainer) -> void:
	var g := JHRailEditorKit.make_glass_panel(main_v, JHRailEditorKit.LOOK_PANEL, 22, 16)
	g.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var panel_v := JHRailEditorKit.make_vbox(g, 10)
	panel_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var ph := JHRailEditorKit.make_hbox(panel_v, 12)
	var ptv := JHRailEditorKit.make_vbox(ph, 1)
	panel_title = JHRailEditorKit.make_label(fonts, "", 23, JHRailEditorKit.COL_TEXT, true)
	panel_subtitle = JHRailEditorKit.make_label(fonts, "", 12, JHRailEditorKit.COL_MUTED, false, true)
	ptv.add_child(panel_title)
	ptv.add_child(panel_subtitle)
	status_label = JHRailEditorKit.make_label(fonts, "任务草稿已载入", 12, JHRailEditorKit.COL_ACCENT)
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_label.custom_minimum_size = Vector2(360, 0)
	ph.add_child(status_label)
	JHRailEditorKit.make_divider(panel_v)
	panel_scroll = ScrollContainer.new()
	panel_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_scroll.custom_minimum_size = Vector2(0, 520)
	JHRailEditorKit.style_scroll(panel_scroll)
	panel_v.add_child(panel_scroll)
	panel_content = JHRailEditorKit.make_vbox(panel_scroll, 12)
	panel_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var val_card := JHRailEditorKit.make_card(panel_v, 14.0, 8.0)
	validation_label = JHRailEditorKit.make_label(fonts, "校验：—", 12, JHRailEditorKit.COL_MUTED, false, true)
	val_card.add_child(validation_label)

func _refresh_doc_bar() -> void:
	if doc == null:
		return
	var rid := String(doc.route_id)
	var rinfo := JHCatalog.route_by_id(rid)
	var rname := String(rinfo.get("name", rid))
	doc_title_label.text = "%s · %s" % [doc.name if doc.name != "" else "未命名任务", doc.task_id]
	route_edit.text = "%s · %s" % [rname, String(rinfo.get("code", rid))]
	if id_edit.text != doc.task_id:
		id_edit.text = doc.task_id
	if name_edit.text != doc.name:
		name_edit.text = doc.name

func _set_status(text: String) -> void:
	if status_label != null:
		status_label.text = text

func _update_tabs() -> void:
	for tid in tab_buttons.keys():
		var tb: JHRailEditorKit.EditorTab = tab_buttons[tid]
		tb.set_active(String(tid) == active_tab)

func _on_tab_pressed(tab_id: String) -> void:
	if active_tab == tab_id:
		return
	active_tab = tab_id
	_update_tabs()
	_rebuild_panel()

func _on_id_changed(v: String) -> void:
	doc.task_id = v.strip_edges().to_lower().replace(" ", "_")
	doc_title_label.text = "%s · %s" % [doc.name, doc.task_id]

func _on_name_changed(v: String) -> void:
	doc.name = v.strip_edges().substr(0, 40)
	doc_title_label.text = "%s · %s" % [doc.name if doc.name != "" else "未命名任务", doc.task_id]

func _on_save_pressed() -> void:
	var issues := doc.validate(_track_length())
	var path := doc.save_to_disk()
	if main_ref != null and main_ref.has_method("set_current_task_doc"):
		main_ref.set_current_task_doc(doc)
	_validate_now()
	if JHRailTaskDoc.issues_have_error(issues):
		_set_status("已保存草稿（存在校验错误）：%s" % path.get_file())
	else:
		_set_status("已保存：%s" % path.get_file())

func _validate_now() -> void:
	if doc == null or validation_label == null:
		return
	var issues := doc.validate(_track_length())
	var errs := 0
	var warns := 0
	var first := ""
	for it in issues:
		var lvl := String(it.get("level", ""))
		if lvl == "error":
			errs += 1
			if first == "":
				first = String(it.get("text", ""))
		elif lvl == "warn":
			warns += 1
			if first == "":
				first = String(it.get("text", ""))
	var head := ""
	var col := JHRailEditorKit.COL_GOOD
	if errs > 0:
		head = "校验未通过 · %d 项错误" % errs
		col = JHRailEditorKit.COL_WARN
	elif warns > 0:
		head = "校验通过 · %d 项提醒" % warns
		col = JHRailEditorKit.COL_ACCENT
	else:
		head = "校验通过"
		col = JHRailEditorKit.COL_GOOD
	var tail := ""
	if first != "":
		tail = "　·　" + first
	validation_label.text = "校验：%s%s" % [head, tail]
	validation_label.add_theme_color_override("font_color", col)
	if errs > 0:
		_set_status("校验未通过：%d 项错误" % errs)
	elif warns > 0:
		_set_status("校验通过：%d 项提醒" % warns)
	else:
		_set_status("校验通过，可保存")

func _rebuild_panel() -> void:
	if doc == null:
		return
	for c in panel_content.get_children():
		panel_content.remove_child(c)
		c.queue_free()
	var tname := ""
	for td in TABS:
		if String(td["id"]) == active_tab:
			tname = String(td["name"])
	panel_title.text = tname
	panel_subtitle.text = String(TAB_SUBTITLES.get(active_tab, ""))
	match active_tab:
		"mission": _build_mission_panel(panel_content)
		"route": _build_route_panel(panel_content)
		"fleet": _build_fleet_panel(panel_content)
		"timetable": _build_timetable_panel(panel_content)
		"environment": _build_environment_panel(panel_content)
		"objective": _build_objective_panel(panel_content)
		"rules": _build_rules_panel(panel_content)
	panel_scroll.set_deferred("scroll_vertical", 0)
	_refresh_doc_bar()
	_validate_now()

func _make_dropdown(parent: Node, options: Array, selected_id: String, cb: Callable, width: float = 180.0) -> OptionButton:
	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(width, 32)
	ob.focus_mode = Control.FOCUS_NONE
	ob.add_theme_font_override("font", fonts.ui)
	ob.add_theme_font_size_override("font_size", 13)
	ob.add_theme_color_override("font_color", JHRailEditorKit.COL_TEXT)
	ob.add_theme_color_override("font_hover_color", Color.WHITE)
	ob.add_theme_stylebox_override("normal", JHRailEditorKit.flat_style(Color(1,1,1,0.065), Color(1,1,1,0.20), 10, 10.0, 5.0))
	ob.add_theme_stylebox_override("hover", JHRailEditorKit.flat_style(Color(1,1,1,0.10), Color(0.80,0.91,1.0,0.52), 10, 10.0, 5.0))
	ob.add_theme_stylebox_override("pressed", JHRailEditorKit.flat_style(Color(1,1,1,0.12), Color(0.80,0.91,1.0,0.72), 10, 10.0, 5.0))
	var pop := ob.get_popup()
	pop.add_theme_font_override("font", fonts.ui)
	pop.add_theme_font_size_override("font_size", 13)
	pop.add_theme_color_override("font_color", JHRailEditorKit.COL_TEXT)
	pop.add_theme_stylebox_override("panel", JHRailEditorKit.flat_style(Color(0.035,0.05,0.078,0.97), Color(1,1,1,0.22), 12, 8.0, 8.0))
	var sel_idx := 0
	for i in options.size():
		var o: Dictionary = options[i]
		ob.add_item(String(o["name"]), i)
		ob.set_item_metadata(i, String(o["id"]))
		if String(o["id"]) == selected_id:
			sel_idx = i
	if options.size() > 0:
		ob.select(sel_idx)
	ob.item_selected.connect(func(idx: int): cb.call(String(ob.get_item_metadata(idx))))
	if parent != null:
		parent.add_child(ob)
	return ob

func _make_pill(parent: Node, text_value: String, active: bool, cb: Callable) -> JHRailEditorKit.PillButton:
	var pb: JHRailEditorKit.PillButton = JHRailEditorKit.PillButton.new(fonts)
	pb.configure(text_value, active)
	pb.pressed.connect(cb)
	if parent != null:
		parent.add_child(pb)
	return pb

func _make_section(parent: Node, title: String, subtitle: String = "") -> VBoxContainer:
	var card := JHRailEditorKit.make_card(parent, 16.0, 12.0)
	var v := JHRailEditorKit.make_vbox(card, 8)
	v.add_child(JHRailEditorKit.make_label(fonts, title, 15, JHRailEditorKit.COL_TEXT, true))
	if subtitle != "":
		v.add_child(JHRailEditorKit.make_label(fonts, subtitle, 12, JHRailEditorKit.COL_MUTED, false, true))
	return v

func _add_slider(parent: Node, label_text: String, min_v: float, max_v: float, step_v: float, value: float, fmt: String, cb: Callable) -> Dictionary:
	var row := JHRailEditorKit.make_hbox(parent, 10)
	var l := JHRailEditorKit.make_label(fonts, label_text, 12, JHRailEditorKit.COL_MUTED)
	l.custom_minimum_size = Vector2(132, 0)
	row.add_child(l)
	var sl: JHRailEditorKit.GlassSlider = JHRailEditorKit.GlassSlider.new(min_v, max_v, step_v, value)
	sl.custom_minimum_size = Vector2(220, 30)
	row.add_child(sl)
	var vl := JHRailEditorKit.make_label(fonts, fmt % value, 13, JHRailEditorKit.COL_TEXT, true, false, true)
	vl.custom_minimum_size = Vector2(108, 0)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(vl)
	sl.value_changed.connect(func(v: float):
		vl.text = fmt % v
		cb.call(v)
		_validate_now()
	)
	return {"slider": sl, "value_label": vl, "row": row}

func _add_line_field(parent: Node, label_text: String, value: String, width: float, cb: Callable, placeholder: String = "", mono: bool = false) -> LineEdit:
	var vbox := JHRailEditorKit.make_vbox(parent, 2)
	vbox.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	vbox.add_child(JHRailEditorKit.make_label(fonts, label_text, 11, JHRailEditorKit.COL_FAINT))
	var le := JHRailEditorKit.make_line_edit(fonts, value, width, 13, mono)
	le.placeholder_text = placeholder
	le.text_changed.connect(cb)
	vbox.add_child(le)
	return le

func _route_options() -> Array:
	var out: Array = []
	for r in JHCatalog.ROUTES:
		out.append({"id": String(r["id"]), "name": "%s · %s" % [String(r.get("name", r["id"])), String(r.get("code", ""))]})
	if out.is_empty():
		out.append({"id": String(doc.route_id), "name": String(doc.route_id)})
	return out

func _train_options(include_empty: bool = false) -> Array:
	var out: Array = []
	if include_empty:
		out.append({"id": "", "name": "（未指定）"})
	for tr in doc.fleet:
		var role := "玩家" if String(tr.get("role", "")) == "player" else "AI"
		out.append({"id": String(tr.get("id", "")), "name": "%s · %s" % [String(tr.get("code", tr.get("id", ""))), role]})
	return out

func _cp_options(include_empty: bool = false) -> Array:
	var out: Array = []
	if include_empty:
		out.append({"id": "-1", "name": "（无）"})
	for i in doc.checkpoints.size():
		var cp: Dictionary = doc.checkpoints[i]
		out.append({"id": str(i), "name": "%d · %s (%.0f m)" % [i + 1, String(cp.get("name", "")), float(cp.get("s_m", 0.0))]})
	return out

# ---------------------------------------------------------------- 1. 任务
func _build_mission_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent, "任务信息", "任务编号用于存档文件名；名称与简报显示在任务列表。")
	var row := JHRailEditorKit.make_hbox(sec, 12)
	_add_line_field(row, "任务名称", doc.name, 260, _on_name_changed, "例如：清晨首班")
	var type_ids := ""
	for t in JHRailTaskDoc.TASK_TYPES:
		if String(t["id"]) == doc.task_type:
			type_ids = String(t["name"])
	var type_box := JHRailEditorKit.make_vbox(row, 2)
	type_box.add_child(JHRailEditorKit.make_label(fonts, "任务类型", 11, JHRailEditorKit.COL_FAINT))
	_make_dropdown(type_box, JHRailTaskDoc.TASK_TYPES, doc.task_type, func(id: String): doc.task_type = id; _set_status("任务类型 → " + id), 190)
	var diff_box := JHRailEditorKit.make_vbox(row, 2)
	diff_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diff_box.add_child(JHRailEditorKit.make_label(fonts, "难度 1–5", 11, JHRailEditorKit.COL_FAINT))
	var dh := JHRailEditorKit.make_hbox(diff_box, 6)
	for d in range(1, 6):
		var dv := d
		_make_pill(dh, "%d 星" % d, doc.difficulty == d, func(): doc.difficulty = dv; _rebuild_panel())

	var brief := _make_section(parent, "任务描述", JHRailTaskDoc.Conditions.HELP)
	var be := _add_line_field(brief, "描述", doc.description_source(), 780, doc.set_description, "填写行车说明和任务条件")
	be.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var syntax := JHRailEditorKit.make_label(fonts, JHRailTaskDoc.Conditions.help_text(), 13, JHRailEditorKit.COL_MUTED, false, true)
	syntax.hide()
	var show_syntax := func():
		syntax.visible = not syntax.visible
	_make_pill(brief, "条件语法", false, show_syntax)
	brief.add_child(syntax)

	var sum := _make_section(parent, "当前任务摘要", "由各书签配置实时汇总。")
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	sum.add_child(flow)
	var pcode := String(doc.player_train().get("code", "—"))
	var span := JHRailTaskDoc.window_span(doc.start_sec, doc.end_sec)
	var chips := [
		"玩家列车：%s" % pcode,
		"AI 列车：%d / %d" % [doc.ai_trains().size(), JHRailTaskDoc.MAX_AI_TRAINS],
		"运营时段：%s → %s（%.0f 分钟）" % [JHRailTaskDoc.format_sec(doc.start_sec), JHRailTaskDoc.format_sec(doc.end_sec), span / 60.0],
		"检查点：%d 个" % doc.checkpoints.size(),
		"时刻表：%d 条" % doc.timetable.size(),
		"启用目标：%d 个" % doc.objective_enabled_count(),
		"环境：%s / %d°C / %s / 积雪 %d cm" % [JHRailRouteDoc.SEASON_NAMES[doc.season], int(round(doc.temp_c)), doc.weather_name(), int(round(doc.snow_cm))],
	]
	for c in chips:
		flow.add_child(JHRailEditorKit.make_chip_label(fonts, String(c), JHRailEditorKit.COL_ACCENT))
	# 快捷跳转
	var nav := HFlowContainer.new()
	nav.add_theme_constant_override("h_separation", 8)
	sum.add_child(nav)
	for item in [["route", "线路与检查点"], ["fleet", "列车编组与 AI"], ["timetable", "时刻表"], ["environment", "环境"], ["objective", "目标"], ["rules", "规则与评分"]]:
		var tid := String(item[0])
		var b := _make_pill(nav, String(item[1]), false, func(): _on_tab_pressed(tid))
		b.custom_minimum_size = Vector2(124, 32)

# ---------------------------------------------------------------- 2. 线路与检查点
func _build_route_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent, "引用线路", "选择任务使用的线路；切换只改变引用，不覆盖已编辑的检查点与时刻表。")
	var row := JHRailEditorKit.make_hbox(sec, 12)
	row.add_child(JHRailEditorKit.make_label(fonts, "线路", 12, JHRailEditorKit.COL_MUTED))
	_make_dropdown(row, _route_options(), doc.route_id, _on_route_selected, 330)
	var rinfo := JHCatalog.route_by_id(doc.route_id)
	var info_text := "线路全长 %.0f m · 最小曲线半径 %.0f m · 控制点 %d 个" % [_track_length(), main_ref.track.min_radius if main_ref != null and main_ref.track != null else 0.0, int(rinfo.get("points", 0))]
	row.add_child(JHRailEditorKit.make_label(fonts, info_text, 12, JHRailEditorKit.COL_ACCENT, true, false, true))
	sec.add_child(JHRailEditorKit.make_label(fonts, "说明：%s" % String(rinfo.get("tagline", rinfo.get("description", "自定义线路"))), 12, JHRailEditorKit.COL_MUTED, false, true))

	var cps := _make_section(parent, "检查点与里程", "至少 2 个检查点；里程 s 从 0（起点）到线路全长（一圈回到起点），按运行方向建议递增。")
	var L := _track_length()
	for i in doc.checkpoints.size():
		var idx := i
		var cp: Dictionary = doc.checkpoints[i]
		var card := JHRailEditorKit.make_card(cps, 12.0, 8.0)
		var ch := JHRailEditorKit.make_hbox(card, 10)
		ch.add_child(JHRailEditorKit.make_chip_label(fonts, "CP %d" % (i + 1), JHRailEditorKit.COL_ACCENT))
		ch.add_child(JHRailEditorKit.make_label(fonts, "名称", 12, JHRailEditorKit.COL_MUTED))
		var ne := JHRailEditorKit.make_line_edit(fonts, String(cp.get("name", "")), 190, 13)
		ne.text_changed.connect(func(v: String): cp["name"] = v.strip_edges().substr(0, 24); _validate_now())
		ch.add_child(ne)
		ch.add_child(JHRailEditorKit.make_label(fonts, "里程 s (m)", 12, JHRailEditorKit.COL_MUTED))
		var se := JHRailEditorKit.make_line_edit(fonts, "%.0f" % float(cp.get("s_m", 0.0)), 100, 13, true)
		se.text_changed.connect(func(v: String):
			if v.strip_edges().is_valid_float():
				cp["s_m"] = clampf(float(v), 0.0, L)
				_validate_now()
		)
		ch.add_child(se)
		ch.add_child(JHRailEditorKit.make_spacer())
		var sl := JHRailEditorKit.make_label(fonts, "%.1f%%" % (clampf(float(cp.get("s_m", 0.0)) / maxf(L, 1.0), 0.0, 1.0) * 100.0), 12, JHRailEditorKit.COL_FAINT, false, false, true)
		ch.add_child(sl)
		if doc.checkpoints.size() > 2:
			_make_pill(ch, "删除", false, func(): doc.remove_checkpoint(idx); _rebuild_panel())
	var add_row := JHRailEditorKit.make_hbox(cps, 8)
	var add_btn: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	add_btn.configure("新增检查点", "add", 136, 36, JHRailEditorKit.LOOK_BTN, fonts, 12, 16)
	add_btn.pressed.connect(_on_add_checkpoint)
	add_row.add_child(add_btn)
	JHRailEditorKit.make_label(fonts, "满线设站或新增会让站，可随后拖动/修改里程。", 11, JHRailEditorKit.COL_FAINT)

func _on_route_selected(route_id: String) -> void:
	doc.route_id = route_id
	_set_status("任务引用线路 → %s" % route_id)
	_rebuild_panel()

func _on_add_checkpoint() -> void:
	var L := _track_length()
	doc.add_checkpoint("新检查点 %d" % (doc.checkpoints.size() + 1), round(L * 0.5))
	_rebuild_panel()

# ---------------------------------------------------------------- 3. 车辆与 AI 列车
func _build_fleet_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent, "编组总览", "玩家列车唯一；AI 列车最多 8 列，按时刻表与自动闭塞运行。AI 车与玩家车共享同一套信号与限速规则。")
	var top := JHRailEditorKit.make_hbox(sec, 10)
	top.add_child(JHRailEditorKit.make_label(fonts, "玩家 1 列 · AI %d / %d 列" % [doc.ai_trains().size(), JHRailTaskDoc.MAX_AI_TRAINS], 13, JHRailEditorKit.COL_ACCENT, true))
	top.add_child(JHRailEditorKit.make_spacer())
	var add_ai: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	add_ai.configure("添加 AI 列车", "add", 154, 36, JHRailEditorKit.LOOK_BTN_PRIMARY, fonts, 12, 16)
	add_ai.pressed.connect(_on_add_ai_train)
	top.add_child(add_ai)
	if doc.ai_trains().size() >= JHRailTaskDoc.MAX_AI_TRAINS:
		add_ai.disabled = true

	var L := _track_length()
	for tr in doc.fleet:
		var t: Dictionary = tr
		var tid := String(t.get("id", ""))
		var is_player := String(t.get("role", "")) == "player"
		var card := JHRailEditorKit.make_card(parent, 16.0, 12.0)
		var v := JHRailEditorKit.make_vbox(card, 8)
		var head := JHRailEditorKit.make_hbox(v, 10)
		head.add_child(JHRailEditorKit.make_chip_label(fonts, "本务 · 玩家列车" if is_player else "AI 列车", JHRailEditorKit.COL_GOOD if is_player else JHRailEditorKit.COL_ACCENT))
		head.add_child(JHRailEditorKit.make_label(fonts, "车次", 12, JHRailEditorKit.COL_MUTED))
		var ce := JHRailEditorKit.make_line_edit(fonts, String(t.get("code", "")), 120, 14, true)
		ce.text_changed.connect(func(val: String): t["code"] = val.strip_edges().to_upper().substr(0, 10); _validate_now())
		head.add_child(ce)
		head.add_child(JHRailEditorKit.make_spacer())
		if not is_player:
			_make_pill(head, "设为玩家列车", false, func(): doc.set_player_train(tid); _rebuild_panel()).custom_minimum_size = Vector2(124, 30)
			_make_pill(head, "删除 AI 列车", false, func(): doc.remove_train(tid); _rebuild_panel()).custom_minimum_size = Vector2(112, 30)
		var row1 := HFlowContainer.new()
		row1.add_theme_constant_override("h_separation", 12)
		row1.add_theme_constant_override("v_separation", 6)
		v.add_child(row1)
		var consist_box := JHRailEditorKit.make_hbox(row1, 6)
		consist_box.add_child(JHRailEditorKit.make_label(fonts, "编组", 12, JHRailEditorKit.COL_MUTED))
		_make_dropdown(consist_box, JHRailTaskDoc.CONSIST_PRESETS, String(t.get("consist", "passenger")), func(val: String): t["consist"] = val; _set_status("编组已更新"), 150)
		var dir_box := JHRailEditorKit.make_hbox(row1, 6)
		dir_box.add_child(JHRailEditorKit.make_label(fonts, "方向", 12, JHRailEditorKit.COL_MUTED))
		_make_dropdown(dir_box, [{"id": "1", "name": "正向（顺时针）"}, {"id": "-1", "name": "反向"}], str(int(t.get("direction", 1))), func(val: String): t["direction"] = int(val); _validate_now(), 150)
		if not is_player:
			var parked := bool(t.get("parked", false))
			_make_pill(row1, "停放占轨：%s" % ("是" if parked else "否"), parked, func(): doc.set_train_parked(tid, not parked); _rebuild_panel())
		var srow := HFlowContainer.new()
		srow.add_theme_constant_override("h_separation", 12)
		v.add_child(srow)
		_add_slider(srow, "初始里程 s", 0, maxf(L, 400.0), 10, float(t.get("start_s", 0.0)), "%.0f m", func(val: float): t["start_s"] = val; _validate_now())
		_add_slider(srow, "初始速度", 0, 80, 5, float(t.get("start_speed_kmh", 0.0)), "%.0f km/h", func(val: float): t["start_speed_kmh"] = val)
		if not is_player:
			JHRailEditorKit.make_label(fonts, "AI 驾驶策略", 12, JHRailEditorKit.COL_ACCENT, true)
			var arow := HFlowContainer.new()
			arow.add_theme_constant_override("h_separation", 8)
			v.add_child(arow)
			for st in JHRailTaskDoc.AI_STYLES:
				var sid := String(st["id"])
				_make_pill(arow, String(st["name"]), String(t.get("ai_style", "standard")) == sid, func(): t["ai_style"] = sid; _rebuild_panel())
			var bm_box := JHRailEditorKit.make_hbox(arow, 6)
			bm_box.add_child(JHRailEditorKit.make_label(fonts, "制动提前量", 12, JHRailEditorKit.COL_MUTED))
			_make_dropdown(bm_box, JHRailTaskDoc.BRAKE_MARGINS, String(t.get("brake_margin", "medium")), func(val: String): t["brake_margin"] = val; _set_status("制动提前量已更新"), 110)
			_add_slider(v, "AI 速度裕度", 0.5, 1.05, 0.01, float(t.get("speed_margin", 0.92)), "%.2f ×", func(val: float): t["speed_margin"] = val; _validate_now())
			JHRailEditorKit.make_label(fonts, "AI 车行为：按时刻表发车/通过/停靠，遵守前方信号与限速，遇前车自动追踪减速；停放占轨时保持静止并占用所在闭塞分区。", 11, JHRailEditorKit.COL_FAINT, false, true)

func _on_add_ai_train() -> void:
	var tr := doc.add_ai_train(_track_length())
	if tr.is_empty():
		_set_status("已达 AI 列车上限（%d 列）" % JHRailTaskDoc.MAX_AI_TRAINS)
	else:
		_set_status("已添加 AI 列车 %s" % String(tr.get("code", "")))
	_rebuild_panel()

# ---------------------------------------------------------------- 4. 时刻表
func _build_timetable_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent, "运营时段", "时间格式 HH:MM:SS（可加 +1 表示次日）。不限时开启后结束时间不参与超时校验。")
	var row := JHRailEditorKit.make_hbox(sec, 12)
	var s_edit := _add_line_field(row, "开始时间", JHRailTaskDoc.format_sec(doc.start_sec), 130, func(v: String):
		var t := JHRailTaskDoc.parse_time(v)
		if t >= 0.0:
			doc.start_sec = t
			_validate_now()
	, "06:00:00", true)
	var e_edit := _add_line_field(row, "结束时间", JHRailTaskDoc.format_sec(doc.end_sec), 130, func(v: String):
		var t := JHRailTaskDoc.parse_time(v)
		if t >= 0.0:
			doc.end_sec = t
			_validate_now()
	, "06:10:00", true)
	_make_pill(row, "不限时" if doc.unlimited else "限时运营", doc.unlimited, func():
		doc.unlimited = not doc.unlimited
		_rebuild_panel()
	)
	var span := JHRailTaskDoc.window_span(doc.start_sec, doc.end_sec)
	row.add_child(JHRailEditorKit.make_label(fonts, "时间窗 %.0f 分钟 · %d 条时刻表 · %d 列车" % [span / 60.0, doc.timetable.size(), doc.fleet.size()], 12, JHRailEditorKit.COL_ACCENT, true, false, true))
	sec.add_child(JHRailEditorKit.make_label(fonts, "最早发车 %s · 最晚到达 %s" % [JHRailTaskDoc.format_sec(doc.start_sec), JHRailTaskDoc.format_sec(doc.end_sec)], 11, JHRailEditorKit.COL_FAINT, false, false, true))

	var tt := _make_section(parent, "逐车次时刻表", "每行对应一列车在一个检查点的始发 / 通过 / 停靠 / 终到；容差用于准点目标判定。")
	for i in doc.timetable.size():
		var idx := i
		var e: Dictionary = doc.timetable[i]
		var card := JHRailEditorKit.make_card(tt, 12.0, 8.0)
		var h := HFlowContainer.new()
		h.add_theme_constant_override("h_separation", 8)
		h.add_theme_constant_override("v_separation", 6)
		card.add_child(h)
		_make_dropdown(h, _train_options(), String(e.get("train_id", "player")), func(val: String): e["train_id"] = val; _validate_now(), 126)
		_make_dropdown(h, JHRailTaskDoc.EVENT_KINDS, String(e.get("kind", "pass")), func(val: String): e["kind"] = val; _validate_now(), 88)
		_make_dropdown(h, _cp_options(true), str(int(e.get("cp", 0))), func(val: String): e["cp"] = int(val); _validate_now(), 190)
		var abox := JHRailEditorKit.make_hbox(h, 4)
		abox.add_child(JHRailEditorKit.make_label(fonts, "到", 11, JHRailEditorKit.COL_FAINT))
		var ae := JHRailEditorKit.make_line_edit(fonts, JHRailTaskDoc.format_sec(float(e.get("arr", doc.start_sec))), 104, 12, true)
		ae.text_changed.connect(func(v: String):
			var t := JHRailTaskDoc.parse_time(v)
			if t >= 0.0:
				e["arr"] = t
				_validate_now()
		)
		abox.add_child(ae)
		var dbox := JHRailEditorKit.make_hbox(h, 4)
		dbox.add_child(JHRailEditorKit.make_label(fonts, "发", 11, JHRailEditorKit.COL_FAINT))
		var de := JHRailEditorKit.make_line_edit(fonts, JHRailTaskDoc.format_sec(float(e.get("dep", e.get("arr", doc.start_sec)))), 104, 12, true)
		de.text_changed.connect(func(v: String):
			var t := JHRailTaskDoc.parse_time(v)
			if t >= 0.0:
				e["dep"] = t
				_validate_now()
		)
		dbox.add_child(de)
		var tolbox := JHRailEditorKit.make_hbox(h, 4)
		tolbox.add_child(JHRailEditorKit.make_label(fonts, "容差±s", 11, JHRailEditorKit.COL_FAINT))
		var te := JHRailEditorKit.make_line_edit(fonts, "%.0f" % float(e.get("tol", 30.0)), 62, 12, true)
		te.text_changed.connect(func(v: String):
			if v.strip_edges().is_valid_float():
				e["tol"] = clampf(float(v), 0.0, 600.0)
				_validate_now()
		)
		tolbox.add_child(te)
		_make_pill(h, "删除", false, func(): doc.remove_timetable_row(idx); _rebuild_panel())
	var add := JHRailEditorKit.make_hbox(tt, 8)
	var ab: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	ab.configure("新增时刻表行", "add", 154, 36, JHRailEditorKit.LOOK_BTN_PRIMARY, fonts, 12, 16)
	ab.pressed.connect(func(): doc.add_timetable_row(); _rebuild_panel())
	add.add_child(ab)
	JHRailEditorKit.make_label(fonts, "新增行默认类型为通过，请按需改成始发 / 停靠 / 终到并填写时间。", 11, JHRailEditorKit.COL_FAINT)

# ---------------------------------------------------------------- 5. 环境（严格解耦）
func _build_environment_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent, "基础环境面板", "每个控件只修改自己的字段；切换天气不会改写季节、气温或积雪；调积雪也不会切换天气。")
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	sec.add_child(flow)
	flow.add_child(JHRailEditorKit.make_label(fonts, "季节", 12, JHRailEditorKit.COL_MUTED))
	for i in 4:
		var idx := i
		_make_pill(flow, ["春季", "夏季", "秋季", "冬季"][i], doc.season == i, func():
			doc.set_season(idx)
			_preview_task_env()
			_rebuild_panel()
		)
	flow.add_child(JHRailEditorKit.make_label(fonts, "天气", 12, JHRailEditorKit.COL_MUTED))
	for w in JHRailTaskDoc.WEATHER_OPTIONS:
		var wid := int(w["id"])
		_make_pill(flow, String(w["name"]), doc.weather_type == wid, func():
			doc.set_weather(wid)
			_preview_task_env()
			_rebuild_panel()
		)

	var sec2 := _make_section(parent, "独立参数", "所有数值独立保存，并实时应用到当前世界预览。雪天可以没有积雪，晴天暖天也可以有厚积雪。")
	_add_slider(sec2, "气温", -20.0, 40.0, 0.5, doc.temp_c, "%.1f °C", func(v: float): doc.set_temperature(v); _preview_task_env())
	_add_slider(sec2, "积雪厚度", 5.0, 26.0, 1.0, doc.snow_cm, "%.0f cm", func(v: float): doc.set_snow_cm(v); _preview_task_env())
	_add_slider(sec2, "风速", 0.0, 100.0, 1.0, doc.wind_pct, "%.0f%%", func(v: float): doc.set_wind_pct(v); _preview_task_env())
	_add_slider(sec2, "时间流速", 0.5, 10.0, 0.1, doc.time_flow_x, "%.1f ×", func(v: float): doc.time_flow_x = v; _preview_task_env())
	var summary := _make_section(parent, "环境组合（互不强制）", "")
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 8)
	summary.add_child(chips)
	chips.add_child(JHRailEditorKit.make_chip_label(fonts, "季节：%s" % JHRailRouteDoc.SEASON_NAMES[doc.season], JHRailEditorKit.COL_ACCENT))
	chips.add_child(JHRailEditorKit.make_chip_label(fonts, "气温：%d°C" % int(round(doc.temp_c)), JHRailEditorKit.COL_ACCENT))
	chips.add_child(JHRailEditorKit.make_chip_label(fonts, "天气：%s" % doc.weather_name(), JHRailEditorKit.COL_ACCENT))
	chips.add_child(JHRailEditorKit.make_chip_label(fonts, "积雪：%d cm（独立保持）" % int(round(doc.snow_cm)), JHRailEditorKit.COL_GOOD))
	var apply_row := JHRailEditorKit.make_hbox(summary, 8)
	var apply_btn: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	apply_btn.configure("应用到环境预览", "environment", 176, 38, JHRailEditorKit.LOOK_BTN_PRIMARY, fonts, 13, 18)
	apply_btn.pressed.connect(func():
		_preview_task_env()
		_set_status("环境已应用：%s · %d°C · %s · 积雪 %.0f cm" % [JHRailRouteDoc.SEASON_NAMES[doc.season], int(round(doc.temp_c)), doc.weather_name(), doc.snow_cm])
	)
	apply_row.add_child(apply_btn)
	JHRailEditorKit.make_label(fonts, "只把环境组合交给世界预览，不会启动驾驶或试跑。", 11, JHRailEditorKit.COL_FAINT)

func _preview_task_env() -> void:
	if main_ref != null and main_ref.has_method("apply_editor_task_environment"):
		main_ref.apply_editor_task_environment(doc)
	_validate_now()

# ---------------------------------------------------------------- 6. 目标
func _build_objective_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent, "任务目标（%d 个启用 / 共 %d 个）" % [doc.objective_enabled_count(), doc.objectives.size()], "目标可单独启停或删除；数值参数直接写入目标配置。")
	if doc.objectives.is_empty():
		sec.add_child(JHRailEditorKit.make_label(fonts, "尚未添加目标。请从下方模板添加至少一个目标。", 12, JHRailEditorKit.COL_WARN))
	for i in doc.objectives.size():
		var idx := i
		var o: Dictionary = doc.objectives[i]
		var params: Dictionary = o.get("params", {})
		var enabled := bool(o.get("enabled", true))
		var card := JHRailEditorKit.make_card(sec, 14.0, 10.0)
		var v := JHRailEditorKit.make_vbox(card, 6)
		var head := JHRailEditorKit.make_hbox(v, 8)
		head.add_child(JHRailEditorKit.make_chip_label(fonts, doc.objective_title(String(o.get("type", ""))), JHRailEditorKit.COL_ACCENT))
		var rows := doc.objective_lines(o)
		var tint := JHRailTaskDoc.Conditions.BAN if not rows.is_empty() and rows[0].ban else JHRailTaskDoc.Conditions.MUST
		var summary := JHRailEditorKit.make_label(fonts, doc.objective_summary(o), 12, tint, false, true)
		summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(summary)
		_make_pill(head, "启用" if enabled else "停用", enabled, func():
			o["enabled"] = not enabled
			_rebuild_panel()
		).custom_minimum_size = Vector2(66, 28)
		_make_pill(head, "删除", false, func():
			doc.remove_objective(idx)
			_rebuild_panel()
		).custom_minimum_size = Vector2(56, 28)
		var otype := String(o.get("type", ""))
		if otype == "punctual":
			_obj_slider(v, o, summary, "tolerance_s", "允许偏差", 5, 120, 1, "±%.0f s")
		elif otype == "stop_accuracy":
			_obj_slider(v, o, summary, "tolerance_m", "对标容差", 0.3, 10.0, 0.1, "±%.1f m")
		elif otype == "signal":
			_obj_slider(v, o, summary, "max_trips", "允许冒进次数", 0, 3, 1, "%.0f 次")
			_obj_slider(v, o, summary, "max_overspeed_kmh", "超速阈值", 1, 30, 1, "+%.0f km/h")
		elif otype == "ai_ops":
			_obj_slider(v, o, summary, "completion_pct", "AI 完成率", 50, 100, 1, "%.0f%%")
			_obj_slider(v, o, summary, "punctual_pct", "AI 准点率", 50, 100, 1, "%.0f%%")
		elif otype == "distance":
			_obj_slider(v, o, summary, "distance_m", "行驶里程", 100, maxf(_track_length(), 400.0), 50, "%.0f m")
		elif otype == "smoothness":
			_obj_slider(v, o, summary, "limit", "冲动指数上限", 0.5, 5.0, 0.1, "%.1f")
		elif otype == "deadline":
			_obj_slider(v, o, summary, "checkpoint", "目标检查点", 0, maxi(doc.checkpoints.size() - 1, 0), 1, "CP %.0f")
		elif otype == "steepness":
			pass
	var tpl := _make_section(parent, "添加目标模板", "点击模板追加一个启用中的目标，可随后修改参数。")
	var tflow := HFlowContainer.new()
	tflow.add_theme_constant_override("h_separation", 8)
	tflow.add_theme_constant_override("v_separation", 8)
	tpl.add_child(tflow)
	for ot in JHRailTaskDoc.OBJECTIVE_TYPES:
		var oid := String(ot["id"])
		var pb := _make_pill(tflow, String(ot["name"]), false, func():
			doc.add_objective(oid)
			_set_status("已添加目标：%s" % String(ot["name"]))
			_rebuild_panel()
		)
		pb.custom_minimum_size = Vector2(132, 34)
	# 列出可用列车便于配置 AI 运营目标
	var tr_note := "AI 运营目标默认绑定 %s；可在车辆书签添加更多 AI 车。" % String(doc.ai_trains()[0].get("code", "（无 AI 车）") if doc.ai_trains().size() > 0 else "（无 AI 车）")
	tpl.add_child(JHRailEditorKit.make_label(fonts, tr_note, 11, JHRailEditorKit.COL_FAINT))

func _obj_slider(parent: Node, o: Dictionary, summary: Label, key: String, label_text: String, min_v: float, max_v: float, step_v: float, fmt: String) -> void:
	var params: Dictionary = o.get("params", {})
	var cur := float(params.get(key, min_v))
	var res := _add_slider(parent, label_text, min_v, max_v, step_v, cur, fmt, func(val: float):
		params[key] = val
		summary.text = doc.objective_summary(o)
	)

# ---------------------------------------------------------------- 7. 规则、评分、校验
func _build_rules_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent, "失败条件与辅助权限", "开关立即写入任务规则。")
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 10)
	flow.add_theme_constant_override("v_separation", 8)
	sec.add_child(flow)
	for item in RULE_ITEMS:
		var key := String(item[0])
		var on := bool(doc.rules.get(key, false))
		var pb := _make_pill(flow, "%s：%s" % [String(item[1]), "开" if on else "关"], on, func():
			doc.rules[key] = not on
			_rebuild_panel()
		)
		pb.custom_minimum_size = Vector2(168, 34)
		pb.tooltip_text = String(item[2])

	var ws := _make_section(parent, "评分权重", "四项权重会按比例归一化到 100%；总和不能为 0。")
	var norm_label := JHRailEditorKit.make_label(fonts, _weight_norm_text(), 12, JHRailEditorKit.COL_ACCENT, true, false, true)
	ws.add_child(norm_label)
	for key in ["stop", "punctual", "smooth", "compliance"]:
		var k := String(key)
		var res := _add_slider(ws, String(WEIGHT_NAMES[k]), 0, 100, 1, float(doc.score_weights.get(k, 0.0)), "%.0f", func(v: float):
			doc.score_weights[k] = v
			norm_label.text = _weight_norm_text()
		)
		res["value_label"].custom_minimum_size = Vector2(84, 0)

	var gs := _make_section(parent, "评级线", "需满足 金 > 银 > 铜；满分 100。")
	_add_slider(gs, "金牌 ≥", 0, 100, 1, float(doc.grades.get("gold", 90.0)), "%.0f 分", func(v: float): doc.grades["gold"] = v; _validate_now())
	_add_slider(gs, "银牌 ≥", 0, 100, 1, float(doc.grades.get("silver", 80.0)), "%.0f 分", func(v: float): doc.grades["silver"] = v; _validate_now())
	_add_slider(gs, "铜牌 ≥", 0, 100, 1, float(doc.grades.get("bronze", 70.0)), "%.0f 分", func(v: float): doc.grades["bronze"] = v; _validate_now())

	var vs := _make_section(parent, "实时校验明细", "来自当前任务文档；错误项会在保存时阻止发布（仍可保存草稿）。")
	var issues := doc.validate(_track_length())
	for it in issues:
		var lvl := String(it.get("level", "warn"))
		var col := JHRailEditorKit.COL_GOOD
		var tag := "通过"
		if lvl == "error":
			col = JHRailEditorKit.COL_WARN
			tag = "错误"
		elif lvl == "warn":
			col = JHRailEditorKit.COL_ACCENT
			tag = "提醒"
		var ih := JHRailEditorKit.make_hbox(vs, 8)
		ih.add_child(JHRailEditorKit.make_chip_label(fonts, tag, col))
		ih.add_child(JHRailEditorKit.make_label(fonts, String(it.get("text", "")), 12, col, false, true))

func _weight_norm_text() -> String:
	var nw := doc.normalized_score_weights()
	var parts: Array = []
	for k in ["stop", "punctual", "smooth", "compliance"]:
		parts.append("%s %.0f%%" % [String(WEIGHT_NAMES[k]), float(nw.get(k, 0.0))])
	return "归一化：" + " · ".join(PackedStringArray(parts))
