class_name JHRailRouteEditor
extends CanvasLayer
## 线路编辑器：顶部更重磨砂 liquid_glass 书签 + 分类弹出面板。
## 直接编辑铁路、地表（具体类型）、景物（带搜索）、绿植、信号、水系、环境基线；不暴露 seed/随机，也不含车辆。

signal closed
signal route_applied(doc)

const TABS := [
	{"id": "railway", "name": "铁路", "icon": "railway"},
	{"id": "ground", "name": "地表", "icon": "ground"},
	{"id": "scenery", "name": "景物", "icon": "scenery"},
	{"id": "vegetation", "name": "绿植", "icon": "vegetation"},
	{"id": "signal", "name": "信号", "icon": "signal"},
	{"id": "water", "name": "水系", "icon": "water"},
	{"id": "city", "name": "城市", "icon": "city"},
	{"id": "environment", "name": "环境", "icon": "environment"},
]
const TAB_SUBTITLES := {
	"railway": "绿色三角为线路端点。右键操作，左键移动或环顾。",
	"ground": "选择具体地表类型，并调整地形起伏与轨道整平带。",
	"scenery": "按名称、别名或标签检索景物，设置每类景物的布置权重。",
	"vegetation": "草丛质量、林木密度与树种权重。",
	"signal": "自动闭塞分区数量与首架信号机偏移。",
	"water": "在三维场景中右键拖动画水，选择已有水体可调整参数。",
	"city": "在平面图上按住左键拖出矩形区域：只在框内随机生成 1990s–2000s 旧城商铺街 / 建筑工地（参数化招牌、虚构店名与 000 号段）；框外不生成。",
	"environment": "线路地区与月份决定季节，时刻、气温、天气和风可独立设置。",
}
const CATEGORY_NAMES := {
	"": "全部", "building": "建筑", "rock": "岩石", "near": "近轨杂物", "prop": "近轨杂物",
	"tree": "树木", "bush": "灌木", "custom": "自定义",
}
## 景物检索的分类控件不显示树木：树木归入「绿植」书签（2026-12-19 用户要求）。
const SCENERY_FILTER_HIDDEN_CATEGORIES := ["tree"]
## 侧栏宽度恒定：切书签时不随内容变宽（2026-12-29 用户要求）。
const COLUMN_MIN_WIDTH := 392.0
const COLUMN_MAX_WIDTH := 468.0
const PROP_NAME_MAP := {
	"rock": "山岩", "house": "民居", "tree_pine": "松树", "tree_oak": "阔叶树", "tree": "乔木",
	"bush": "灌木", "grass": "草丛", "pole": "电线杆", "fence": "围栏", "sign": "路牌",
}

var main_ref = null
var fonts: JHRailHomeWidgets.Fonts
var doc: JHRailRouteDoc
var open_state := false
var active_tab := "railway"
var selected_point := 0

var root: Control
var backdrop: ColorRect
var tab_buttons: Dictionary = {}
var panel_title: Label
var panel_subtitle: Label
var panel_scroll: ScrollContainer
var panel_content: VBoxContainer
var panel_glass: JHRailHomeWidgets.GlassPanel
var column: MarginContainer
var status_label: Label
var year_edit: LineEdit
var _coordinate_error := false

var plan: JHRailRoutePlanCanvas
var stat_labels: Dictionary = {}
var point_label: Label
var _plan_temp: TrackPath

var scenery_search := ""
var scenery_category := ""
var _scenery_results_host: VBoxContainer
var _scenery_search_edit: LineEdit

var _ground_dirty := false
var _ground_last_ms := 0
var _ground_change_ms := 0
var _scenery_dirty := false
var _scenery_last_ms := 0
var _scenery_change_ms := 0
var _city_dirty := false
var _city_last_ms := 0
var _city_change_ms := 0
var _train_preview_change_ms := 0
var _active_slider_drags := 0
var city_canvas: JHRailCityAreaCanvas
var _city_side_host: VBoxContainer
var selected_city := -1
var _train_preview_dirty := false
var _train_preview_last := 0

var water_tool := "lake"
var water_radius := 18.0
var water_depth := 2.6
var water_selected := -1

func setup(p_main) -> void:
	main_ref = p_main
	layer = 34
	fonts = JHRailHomeWidgets.Fonts.new()
	_plan_temp = TrackPath.new()
	_build_shell()
	root.visible = false
	open_state = false
	set_process(false)

func is_open() -> bool:
	return open_state

func open(tab_id: String = "", from_doc: JHRailRouteDoc = null) -> void:
	_scatter_density = -1.0
	_scatter_weights.clear()
	if not root.visible:
		water_selected = -1
		_prepare_doc(from_doc)
	active_tab = tab_id if tab_id != "" else "railway"
	root.visible = true
	open_state = true
	set_process(true)
	_update_tabs()
	_rebuild_panel()

func close_editor() -> void:
	_drag_point = -1
	_close_tree_picker()
	if not open_state:
		return
	if doc != null:
		if main_ref != null and main_ref.has_method("_finish_brush_stroke"):
			main_ref._finish_brush_stroke()
		doc.save_to_disk()
	if main_ref != null and main_ref.has_method("set_current_route_doc"):
		main_ref.set_current_route_doc(doc)
	root.visible = false
	open_state = false
	set_process(false)
	closed.emit()

func _prepare_doc(from_doc: JHRailRouteDoc) -> void:
	if from_doc != null:
		doc = from_doc
		return
	if main_ref != null and main_ref.has_method("get_or_create_route_doc"):
		doc = main_ref.get_or_create_route_doc()
		return
	var rid := "jinghu_2000"
	var track: TrackPath = main_ref.track if main_ref != null else null
	if main_ref != null:
		rid = String(main_ref.current_route_id)
		var saved := JHRailRouteDoc.load_saved(rid)
		if saved != null:
			doc = saved
			return
	doc = JHRailRouteDoc.from_catalog(JHCatalog.route_by_id(rid), track)
	if doc.control_points.size() < 6:
		doc.reset_default_loop()

# ---------------------------------------------------------------- 外壳与文档条
func _build_shell() -> void:
	root = Control.new()
	root.name = "RouteEditorRoot"
	markers = Control.new()
	var glow := CanvasItemMaterial.new()
	glow.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	glow.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	markers.material = glow
	markers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	markers.draw.connect(_draw_endpoints)
	root.add_child(markers)
	markers.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# 左侧 1/4 侧栏：只占画面左边 25%，右侧留出三维场景。
	backdrop = ColorRect.new()
	backdrop.name = "RouteEditorColumnTint"
	backdrop.color = Color(0.012, 0.020, 0.034, 0.34)
	backdrop.anchor_left = 0.0
	backdrop.anchor_right = 0.25
	backdrop.anchor_top = 0.0
	backdrop.anchor_bottom = 1.0
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(backdrop)

	var margin := MarginContainer.new()
	column = margin
	margin.name = "RouteEditorColumn"
	margin.anchor_left = 0.0
	margin.anchor_right = 0.25
	margin.anchor_top = 0.0
	margin.anchor_bottom = 1.0
	margin.offset_left = 0.0
	margin.offset_top = 0.0
	margin.offset_right = 0.0
	margin.offset_bottom = 0.0
	margin.grow_horizontal = Control.GROW_DIRECTION_END
	margin.custom_minimum_size = Vector2(392, 0)
	margin.mouse_filter = Control.MOUSE_FILTER_STOP
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	root.add_child(margin)
	var history := HBoxContainer.new()
	root.add_child(history)
	history.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	history.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	history.offset_left = -158
	history.offset_right = -14
	history.offset_top = 14
	history.offset_bottom = 50
	history.name = "StrokeHistory"
	history.add_theme_constant_override("separation", 8)
	for redo in [false, true]:
		var btn := JHRailEditorKit.GlassIconButton.new()
		btn.configure("重做" if redo else "撤销","",68,36,JHRailEditorKit.LOOK_BTN_PRIMARY,fonts,14)
		btn.tooltip_text = "Ctrl+Y" if redo else "Ctrl+Z"
		btn.pressed.connect(_restore_stroke.bind(redo))
		history.add_child(btn)
		_history_buttons.append(btn)
	var main_v := JHRailEditorKit.make_vbox(margin, 8)
	main_v.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var top := JHRailEditorKit.make_hbox(main_v, 8)
	top.custom_minimum_size = Vector2(0, 40)
	var brand := JHRailEditorKit.make_hbox(top, 7)
	brand.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand.add_child(JHRailEditorKit.make_icon("route", 22))
	var brand_v := JHRailEditorKit.make_vbox(brand, 0)
	brand_v.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	brand_v.add_child(JHRailEditorKit.make_label(fonts, "线路编辑", 16, JHRailEditorKit.COL_TEXT, true))
	brand_v.add_child(JHRailEditorKit.make_label(fonts, "JHRail · LINE WORKSHOP", 9, JHRailEditorKit.COL_FAINT, false, false, true))
	top.add_child(JHRailEditorKit.make_spacer())
	var actions := JHRailEditorKit.make_hbox(top, 6)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var save_btn: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	save_btn.configure("保存", "save", 78, 34, JHRailEditorKit.LOOK_BTN_PRIMARY, fonts, 12, 16)
	save_btn.pressed.connect(_on_save_pressed)
	actions.add_child(save_btn)
	var back_btn: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	back_btn.configure("返回", "back", 70, 34, JHRailEditorKit.LOOK_BTN, fonts, 12, 16)
	back_btn.pressed.connect(close_editor)
	actions.add_child(back_btn)

	# 书签栏：窄栏里排成 4×2 网格，不再横向铺开。
	var tabbar := JHRailEditorKit.make_glass_panel(main_v, JHRailEditorKit.LOOK_TABBAR, 4.0, 4.0)
	var tab_grid := GridContainer.new()
	tab_grid.columns = 4
	tab_grid.add_theme_constant_override("h_separation", 4)
	tab_grid.add_theme_constant_override("v_separation", 4)
	tab_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tabbar.add_child(tab_grid)
	for td in TABS:
		var tab: JHRailEditorKit.EditorTab = JHRailEditorKit.EditorTab.new()
		tab.configure(String(td["name"]), String(td["icon"]), fonts)
		tab.custom_minimum_size = Vector2(0, 36)
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.pressed.connect(_on_tab_pressed.bind(String(td["id"])))
		tab_grid.add_child(tab)
		tab_buttons[String(td["id"])] = tab

	panel_glass = JHRailEditorKit.make_glass_panel(main_v, JHRailEditorKit.LOOK_PANEL, 14, 10)
	panel_glass.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var panel_v := JHRailEditorKit.make_vbox(panel_glass, 8)
	panel_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var ph := JHRailEditorKit.make_vbox(panel_v, 2)
	panel_title = JHRailEditorKit.make_label(fonts, "", 19, JHRailEditorKit.COL_TEXT, true)
	panel_subtitle = JHRailEditorKit.make_label(fonts, "", 11, JHRailEditorKit.COL_MUTED, false, true)
	status_label = JHRailEditorKit.make_label(fonts, "线路草稿已载入", 11, JHRailEditorKit.COL_ACCENT, false, true)
	ph.add_child(panel_title)
	ph.add_child(panel_subtitle)
	ph.add_child(status_label)
	JHRailEditorKit.make_divider(panel_v)
	panel_scroll = ScrollContainer.new()
	panel_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_scroll.custom_minimum_size = Vector2(0, 300)
	JHRailEditorKit.style_scroll(panel_scroll)
	# 横向滚动打开：超宽内容自己滚动，不再把侧栏撑宽（宽度恒定）。
	panel_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	panel_v.add_child(panel_scroll)
	panel_content = JHRailEditorKit.make_vbox(panel_scroll, 10)
	panel_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.resized.connect(_apply_column_width)
	_apply_column_width()

func _apply_column_width() -> void:
	if column == null or root == null:
		return
	var total := root.size.x
	if total <= 0.0:
		total = get_viewport().get_visible_rect().size.x
	var w := clampf(total * 0.25, COLUMN_MIN_WIDTH, COLUMN_MAX_WIDTH)
	for c in [column, backdrop]:
		if c == null:
			continue
		var ctrl: Control = c
		ctrl.anchor_left = 0.0
		ctrl.anchor_right = 0.0
		ctrl.offset_left = 0.0
		ctrl.offset_right = w
	column.custom_minimum_size = Vector2(0, 0)

func _set_status(text: String) -> void:
	if status_label != null:
		status_label.text = text

func _update_tabs() -> void:
	for tid in tab_buttons.keys():
		var tb: JHRailEditorKit.EditorTab = tab_buttons[tid]
		tb.set_active(String(tid) == active_tab)

func _on_tab_pressed(tab_id: String) -> void:
	_drag_point = -1
	if main_ref != null and main_ref.has_method("_finish_brush_stroke"):
		main_ref._finish_brush_stroke()
	if active_tab == tab_id and panel_content != null:
		return
	active_tab = tab_id
	_update_tabs()
	_rebuild_panel()

func _on_save_pressed() -> void:
	if _coordinate_error:
		_set_status("经纬度未成对或超出范围，请修正或同时留空。")
		return
	if main_ref != null and main_ref.has_method("_finish_brush_stroke"):
		main_ref._finish_brush_stroke()
	var path := doc.save_to_disk()
	_set_status("已保存：%s" % path.get_file())
	if main_ref != null and main_ref.has_method("set_current_route_doc"):
		main_ref.set_current_route_doc(doc)
	route_applied.emit(doc)

func _preview_route(rebuild_track: bool) -> void:
	if main_ref != null and main_ref.has_method("apply_editor_route"):
		main_ref.apply_editor_route(doc, rebuild_track)

func _queue_ground_preview() -> void:
	_ground_dirty = true
	_ground_change_ms = Time.get_ticks_msec()

func _queue_scenery_preview() -> void:
	_scenery_dirty = true
	_scenery_change_ms = Time.get_ticks_msec()

func _queue_train_preview() -> void:
	_train_preview_dirty = true
	_train_preview_change_ms = Time.get_ticks_msec()

func _bind_preview_slider(sl: JHRailEditorKit.GlassSlider) -> void:
	if sl == null:
		return
	sl.drag_started.connect(_on_preview_slider_drag_started)
	sl.drag_ended.connect(_on_preview_slider_drag_ended)

func _on_preview_slider_drag_started() -> void:
	_active_slider_drags += 1

func _on_preview_slider_drag_ended() -> void:
	_active_slider_drags = maxi(_active_slider_drags - 1, 0)
	var now := Time.get_ticks_msec()
	if _ground_dirty:
		_ground_change_ms = now
	if _scenery_dirty:
		_scenery_change_ms = now
	if _train_preview_dirty:
		_train_preview_change_ms = now
	if _city_dirty:
		_city_change_ms = now

var _history_buttons: Array[Button] = []

func _restore_stroke(redo: bool) -> void:
	if main_ref == null:
		return
	var brush: VegetationBrush = main_ref.vegetation_brush
	if brush != null and brush.doc == doc and brush.restore(redo):
		main_ref._apply_vegetation_doc(doc, false)
		main_ref.refresh_route_water()
		water_selected = -1
		if active_tab == "water":
			_rebuild_panel()
		_refresh_vegetation_stats()
		_set_status("已重做一笔" if redo else "已撤销一笔")

func _input(event: InputEvent) -> void:
	if not open_state or not event is InputEventKey or not event.pressed or event.echo or not event.ctrl_pressed:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	if event.keycode in [KEY_Z, KEY_Y]:
		_restore_stroke(event.keycode == KEY_Y)
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	markers.visible = active_tab == "railway"
	if markers.visible:
		markers.queue_redraw()
	for i in _history_buttons.size():
		var brush: VegetationBrush = main_ref.vegetation_brush if main_ref != null else null
		_history_buttons[i].disabled = brush == null or brush.doc != doc or not brush.can_restore(i == 1)
	if not open_state:
		return
	var now_ms := Time.get_ticks_msec()
	if _active_slider_drags == 0:
		if _ground_dirty and now_ms - _ground_change_ms >= 360 and now_ms - _ground_last_ms >= 180:
			_ground_dirty = false
			_ground_last_ms = now_ms
			_preview_route(false)
		if _train_preview_dirty and now_ms - _train_preview_change_ms >= 360 and now_ms - _train_preview_last >= 220:
			_train_preview_dirty = false
			_train_preview_last = now_ms
			_preview_route(false)
		if _scenery_dirty and now_ms - _scenery_change_ms >= 480 and now_ms - _scenery_last_ms >= 260:
			_scenery_dirty = false
			_scenery_last_ms = now_ms
			if main_ref != null and main_ref.has_method("apply_editor_scenery"):
				main_ref.apply_editor_scenery(doc)
		if _city_dirty and now_ms - _city_change_ms >= 420 and now_ms - _city_last_ms >= 220:
			_city_dirty = false
			_city_last_ms = now_ms
			_preview_city()

func _rebuild_panel() -> void:
	_close_tree_picker()
	_coordinate_error = false
	if doc == null:
		return
	for c in panel_content.get_children():
		panel_content.remove_child(c)
		c.queue_free()
	plan = null
	city_canvas = null
	_city_side_host = null
	stat_labels.clear()
	point_label = null
	_scenery_results_host = null
	_scenery_search_edit = null
	var tname := ""
	for td in TABS:
		if String(td["id"]) == active_tab:
			tname = String(td["name"])
	panel_title.text = tname
	panel_subtitle.text = String(TAB_SUBTITLES.get(active_tab, ""))
	match active_tab:
		"railway": _build_railway_panel(panel_content)
		"ground": _build_ground_panel(panel_content)
		"scenery": _build_scenery_panel(panel_content)
		"vegetation": _build_vegetation_panel(panel_content)
		"signal": _build_signal_panel(panel_content)
		"water": _build_water_panel(panel_content)
		"city": _build_city_panel(panel_content)
		"environment": _build_environment_panel(panel_content)
	panel_scroll.set_deferred("scroll_vertical", 0)

func _make_dropdown(parent: Node, options: Array, selected_id: String, cb: Callable, width: float = 168.0) -> JHRailEditorKit.Choice:
	var ob := JHRailEditorKit.Choice.new()
	ob.custom_minimum_size = Vector2(width, 32)
	ob.add_theme_font_override("font", fonts.ui)
	ob.add_theme_font_size_override("font_size", 13)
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
	if options.size() == 1 and ob.text == "按单种":
		ob.text = "暂无树组 · 按单种种植"
		ob.tooltip_text = "可在组编辑中新建树组"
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

func _slider_row(parent: Node, label_text: String, sl: JHRailEditorKit.GlassSlider, value_label: Label) -> VBoxContainer:
	var v := JHRailEditorKit.make_vbox(parent, 4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head := JHRailEditorKit.make_hbox(v, 8)
	var l := JHRailEditorKit.make_label(fonts, label_text, 12, JHRailEditorKit.COL_MUTED, false, active_tab == "vegetation")
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(l)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.custom_minimum_size = Vector2(84, 0)
	head.add_child(value_label)
	sl.custom_minimum_size = Vector2(0, 26)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(sl)
	return v

func _add_slider(parent: Node, label_text: String, min_v: float, max_v: float, step_v: float, value: float, fmt: String, cb: Callable) -> Dictionary:
	var sl: JHRailEditorKit.GlassSlider = JHRailEditorKit.GlassSlider.new(min_v, max_v, step_v, value)
	var vl := JHRailEditorKit.make_label(fonts, fmt % value, 13, JHRailEditorKit.COL_TEXT, true, false, true)
	var row := _slider_row(parent, label_text, sl, vl)
	_bind_preview_slider(sl)
	sl.value_changed.connect(func(v: float):
		vl.text = fmt % v
		cb.call(v)
	)
	return {"slider": sl, "value_label": vl, "row": row}

# ---------------------------------------------------------------- 1. 铁路
func _build_railway_panel(parent: VBoxContainer) -> void:
	var stack := JHRailEditorKit.make_vbox(parent, 12)
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tools := _make_section(stack,"端点编辑","新增：在轨道旁点地插入端点。移动：拖动三角。删除：点选三角。")
	var flow := HFlowContainer.new()
	tools.add_child(flow)
	for pair in [["add","新增端点"],["move","移动端点"],["delete","删除端点"]]:
		var key := String(pair[0])
		_make_pill(flow,pair[1],rail_tool==key,func():
			rail_tool = key
			_rebuild_panel()
		)
	plan = JHRailRoutePlanCanvas.new()
	plan.fonts = fonts
	plan.custom_minimum_size = Vector2(0, 240)
	plan.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	plan.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	plan.set_points(doc.control_points, selected_point)
	plan.point_selected.connect(_on_plan_point_selected)
	plan.points_preview_changed.connect(_on_plan_preview)
	plan.edit_committed.connect(_on_plan_committed)
	stack.add_child(plan)
	var right := JHRailEditorKit.make_vbox(stack, 10)

	var st := _make_section(right, "线形统计", "由当前控制点实时计算，不使用随机线形。")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 8)
	st.add_child(grid)
	for item in [["length", "线路全长"], ["radius", "最小曲线半径"], ["cant", "最大超高"], ["points", "控制点数"], ["grade", "限制坡度"]]:
		var k := String(item[0])
		var cap := JHRailEditorKit.make_label(fonts, String(item[1]), 12, JHRailEditorKit.COL_MUTED)
		grid.add_child(cap)
		var val := JHRailEditorKit.make_label(fonts, "—", 16, JHRailEditorKit.COL_TEXT, true, false, true)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(val)
		stat_labels[k] = val
	JHRailEditorKit.make_divider(st)
	point_label = JHRailEditorKit.make_label(fonts, "当前控制点：P1", 12, JHRailEditorKit.COL_ACCENT, true, false, true)
	st.add_child(point_label)

	right.add_child(JHRailEditorKit.make_label(fonts, "操作：拖拽白色手柄移动控制点；松手后立即按 Catmull-Rom 样条重建线路并重铺地形。", 11, JHRailEditorKit.COL_FAINT, false, true))

	var tr := _make_section(right, "轨道与限速", "轨道结构间距直接影响轨枕与接触网支柱数量。")
	_add_slider(tr, "线路限速", 40, 160, 5, doc.speed_limit_kmh, "%.0f km/h", func(v: float): doc.speed_limit_kmh = v)
	var bed_row := JHRailEditorKit.make_hbox(tr, 10, true)
	bed_row.add_child(JHRailEditorKit.make_label(fonts, "路基风格", 12, JHRailEditorKit.COL_MUTED))
	_make_dropdown(bed_row, TrackBuilder.Finish.BEDS, doc.bed_style, func(value: String):
		doc.bed_style = value
		_queue_train_preview())
	var tie_row := JHRailEditorKit.make_hbox(tr, 10, true)
	tie_row.add_child(JHRailEditorKit.make_label(fonts, "枕木风格", 12, JHRailEditorKit.COL_MUTED))
	_make_dropdown(tie_row, TrackBuilder.Finish.TIES, doc.sleeper_style, func(value: String):
		doc.sleeper_style = value
		_queue_train_preview())
	_add_slider(tr, "轨枕间距", 0.45, 1.0, 0.05, doc.sleeper_spacing_m, "%.2f m", func(v: float): doc.sleeper_spacing_m = v; _queue_train_preview())
	_add_slider(tr, "支柱间距", 25, 90, 1, doc.mast_spacing_m, "%.0f m", func(v: float): doc.mast_spacing_m = v; _queue_train_preview())

	var acc_sec := _make_section(right, "线路附属", "点击把接触网 / 围栏应用到整段铁道；用控制点圈出的区间不铺设。")
	for spec in JHRailRouteDoc.ACCESSORY_SPECS:
		var aid := String(spec["id"])
		var enabled := doc.accessory_enabled(aid)
		var acard := JHRailEditorKit.make_card(acc_sec, 12.0, 8.0)
		var av := JHRailEditorKit.make_vbox(acard, 6)
		var ah := JHRailEditorKit.make_hbox(av, 8)
		ah.add_child(JHRailEditorKit.make_label(fonts, String(spec["name"]), 14, JHRailEditorKit.COL_TEXT, true))
		var acc_lbl := JHRailEditorKit.make_label(fonts, "整段铺设中" if enabled else "未铺设", 11, JHRailEditorKit.COL_GOOD if enabled else JHRailEditorKit.COL_MUTED)
		acc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ah.add_child(acc_lbl)
		var toggle_btn := _make_pill(ah, "取消铺设" if enabled else "应用到整段", enabled, func(): _on_accessory_toggle(aid))
		toggle_btn.custom_minimum_size = Vector2(98, 28)
		av.add_child(JHRailEditorKit.make_label(fonts, String(spec["hint"]), 11, JHRailEditorKit.COL_FAINT, false, true))
		if aid == "fence":
			var choices := []
			for label in ["自动 · 按房屋密度和地形", "1 · 矮墙钢网", "2 · 水泥柱钢网", "3 · 水泥透空栅栏", "4 · 白墙钢网", "5 · 山地阶梯栅栏"]:
				choices.append({"id": str(choices.size()), "name": label})
			_make_dropdown(av, choices, str(doc.accessories.fence.get("style", 0)), func(value: String):
				doc.accessories.fence.style = int(value)
				if doc.accessory_enabled("fence"):
					_apply_accessories()
			)
		var exs: Array = doc.accessory_exclusions(aid)
		for ei in exs.size():
			var pair: Array = exs[ei]
			var ex_row := JHRailEditorKit.make_hbox(av, 6)
			var ex_lbl := JHRailEditorKit.make_label(fonts, "不铺设：P%d → P%d" % [int(pair[0]) + 1, int(pair[1]) + 1], 12, JHRailEditorKit.COL_WARN)
			ex_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ex_row.add_child(ex_lbl)
			var ex_del_btn := _make_pill(ex_row, "删除", false, func(): _on_accessory_exclusion_remove(aid, ei))
			ex_del_btn.custom_minimum_size = Vector2(54, 26)
		var n_pts := doc.control_points.size()
		if n_pts >= 3:
			var opts: Array = []
			for pi in n_pts:
				opts.append({"id": str(pi), "name": "P%d" % (pi + 1)})
			var start_sel := clampi(selected_point, 0, n_pts - 1)
			var end_sel := (start_sel + 1) % n_pts
			var ex_add := HFlowContainer.new()
			ex_add.add_theme_constant_override("h_separation", 6)
			ex_add.add_theme_constant_override("v_separation", 6)
			av.add_child(ex_add)
			var start_dd := _make_dropdown(ex_add, opts, str(start_sel), func(_v): pass, 84)
			ex_add.add_child(JHRailEditorKit.make_label(fonts, "→", 12, JHRailEditorKit.COL_MUTED))
			var end_dd := _make_dropdown(ex_add, opts, str(end_sel), func(_v): pass, 84)
			var add_ex_btn := _make_pill(ex_add, "圈出区间", false, func():
				var sa := int(String(start_dd.get_item_metadata(start_dd.selected)))
				var sb := int(String(end_dd.get_item_metadata(end_dd.selected)))
				_on_accessory_exclusion_add(aid, sa, sb)
			)
			add_ex_btn.custom_minimum_size = Vector2(86, 30)
	_update_plan_stats()

func _apply_accessories() -> void:
	if main_ref != null and main_ref.has_method("apply_editor_accessories"):
		main_ref.apply_editor_accessories(doc)

func _on_accessory_toggle(id: String) -> void:
	var next_state := not doc.accessory_enabled(id)
	doc.set_accessory_enabled(id, next_state)
	_apply_accessories()
	_set_status("%s → %s" % [JHRailRouteDoc.accessory_name(id), "已应用到整段铁道" if next_state else "已取消铺设"])
	_rebuild_panel()

func _on_accessory_exclusion_add(id: String, a: int, b: int) -> void:
	if a == b:
		_set_status("排除区间需要两个不同的控制点")
		return
	if not doc.add_accessory_exclusion(id, a, b):
		_set_status("该排除区间已存在")
		return
	_apply_accessories()
	var n := maxi(doc.control_points.size(), 1)
	_set_status("%s：P%d → P%d 不铺设" % [JHRailRouteDoc.accessory_name(id), posmod(a, n) + 1, posmod(b, n) + 1])
	_rebuild_panel()

func _on_accessory_exclusion_remove(id: String, idx: int) -> void:
	if not doc.remove_accessory_exclusion(id, idx):
		return
	_apply_accessories()
	_set_status("%s：已恢复该区间铺设" % JHRailRouteDoc.accessory_name(id))
	_rebuild_panel()

func _on_plan_point_selected(idx: int) -> void:
	selected_point = idx
	if point_label != null:
		point_label.text = "当前控制点：P%d（%d 点）" % [selected_point + 1, plan.points.size()]

func _on_plan_preview() -> void:
	doc.control_points = plan.points.duplicate()
	_update_plan_stats()

func _on_plan_committed() -> void:
	doc.control_points = plan.points.duplicate()
	_update_plan_stats()
	_preview_route(true)
	_set_status("已更新线形：%d 个控制点" % doc.control_points.size())

func _update_plan_stats() -> void:
	if stat_labels.is_empty():
		return
	doc.build_track(_plan_temp)
	if stat_labels.has("length"):
		(stat_labels["length"] as Label).text = "%.2f km" % (_plan_temp.length / 1000.0)
	if stat_labels.has("radius"):
		(stat_labels["radius"] as Label).text = "%.0f m" % _plan_temp.min_radius
	if stat_labels.has("cant"):
		(stat_labels["cant"] as Label).text = "%.2f°" % rad_to_deg(_plan_temp.max_cant)
	if stat_labels.has("points"):
		(stat_labels["points"] as Label).text = "%d" % doc.control_points.size()
	if stat_labels.has("grade"):
		(stat_labels["grade"] as Label).text = "平坡 0‰"
	if point_label != null:
		var p := doc.control_points[clampi(selected_point, 0, doc.control_points.size() - 1)]
		point_label.text = "P%d · X %.0f m · Z %.0f m" % [selected_point + 1, p.x, p.y]

func _on_add_point() -> void:
	selected_point = doc.add_point_after(selected_point)
	doc.control_points = doc.control_points.duplicate()
	if plan != null:
		plan.set_points(doc.control_points, selected_point)
	_update_plan_stats()
	_preview_route(true)
	_set_status("已新增控制点 P%d" % (selected_point + 1))

func _on_remove_point() -> void:
	if doc.control_points.size() <= 8:
		_set_status("至少保留 8 个控制点")
		return
	selected_point = doc.remove_point(selected_point)
	if plan != null:
		plan.set_points(doc.control_points, selected_point)
	_update_plan_stats()
	_preview_route(true)
	_set_status("已删除控制点，当前 %d 点" % doc.control_points.size())

# ---------------------------------------------------------------- 2. 地表
func _build_ground_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent, "地表类型", "选择具体地表类型：不同地表拥有独立贴图类别、色板与提示，并立即应用到三维地形。")
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	sec.add_child(flow)
	var cur := String(doc.ground.get("surface_type", "meadow"))
	for spec in TerrainField.SURFACE_TYPES:
		var sid := String(spec["id"])
		var spec2: Dictionary = spec
		var pb := _make_pill(flow, "%s · %s" % [String(spec2["name"]), String(spec2["texture"])], sid == cur, func(): _on_ground_type_selected(sid))
		pb.custom_minimum_size = Vector2(126, 34)
		pb.tooltip_text = String(spec2.get("hint", ""))
	var active_spec := TerrainField.surface_spec(cur)
	var card := JHRailEditorKit.make_card(sec, 14.0, 10.0)
	var ch := JHRailEditorKit.make_hbox(card, 12)
	var sw := ColorRect.new()
	sw.color = Color(float(active_spec["color"][0]), float(active_spec["color"][1]), float(active_spec["color"][2]))
	sw.custom_minimum_size = Vector2(46, 46)
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ch.add_child(sw)
	var cv := JHRailEditorKit.make_vbox(ch, 2)
	cv.add_child(JHRailEditorKit.make_label(fonts, "%s  ·  %s" % [String(active_spec["name"]), String(active_spec["hint"])], 14, JHRailEditorKit.COL_TEXT, true, true))
	cv.add_child(JHRailEditorKit.make_label(fonts, "贴图类别：%s；季节只改变冷暖明暗，不改变地表类型。" % String(active_spec["texture"]), 12, JHRailEditorKit.COL_MUTED, false, true))

	var sec2 := _make_section(parent, "地形起伏与轨道整平", "调整后重建高度层与轨道走廊；自然山体高出轨顶达到「隧道触发高差」且持续成段时自动生成隧道（石砌/混凝土洞门交替）。")
	_add_slider(sec2, "起伏强度", 0.0, 10.0, 0.05, float(doc.ground.get("relief_strength", 1.0)), "%.2f ×", func(v: float): doc.ground["relief_strength"] = v; _queue_ground_preview())
	_add_slider(sec2, "起伏尺度", 0.35, 2.5, 0.05, float(doc.ground.get("relief_scale", 1.0)), "%.2f ×", func(v: float): doc.ground["relief_scale"] = v; _queue_ground_preview())
	_add_slider(sec2, "整平带宽度", 6, 80, 1, float(doc.ground.get("leveling_width", 22.0)), "%.0f m", func(v: float): doc.ground["leveling_width"] = v; _queue_ground_preview())
	_add_slider(sec2, "隧道触发高差", 7.5, 14.0, 0.25, float(doc.ground.get("tunnel_trigger_m", 7.5)), "%.2f m", func(v: float): doc.ground["tunnel_trigger_m"] = v; _queue_ground_preview())
	_make_section(parent, "与其它类别的边界", "地表类型只属于线路本体；挖坑蓄水请切到「水系」书签。湖泊与河流是独立水体，可并列保存在线路文档里。")

func _on_ground_type_selected(id: String) -> void:
	doc.ground["surface_type"] = id
	if main_ref != null and main_ref.has_method("apply_editor_ground_type"):
		main_ref.apply_editor_ground_type(doc)
	else:
		_preview_route(false)
	_set_status("地表类型 → %s" % TerrainField.surface_name(id))
	_rebuild_panel()

# ---------------------------------------------------------------- 3. 景物（含搜索）
func _catalog_entries() -> Array:
	var out: Array = []
	if main_ref == null or main_ref.scenery == null:
		return out
	var cat: Dictionary = main_ref.scenery.catalog
	for id in cat.keys():
		var def: Dictionary = cat[id]
		var category := String(def.get("category", "prop"))
		var display := String(def.get("display_name", PROP_NAME_MAP.get(String(id), String(def.get("name", id)))))
		var alias := " ".join(PackedStringArray(def.get("aliases", def.get("tags", []))))
		var search_text := (String(id) + " " + display + " " + category + " " + alias + " " + String(CATEGORY_NAMES.get(category, category))).to_lower()
		out.append({"id": String(id), "category": category, "display": display, "def": def, "search": search_text})
	out.sort_custom(func(a, b): return String(a["display"]) < String(b["display"]))
	return out

func _build_scenery_panel(parent: VBoxContainer) -> void:
	var prop_density := _make_section(parent, "沿线景物密度")
	_add_slider(prop_density, "近轨杂物密度", 0.0, 2.0, 0.05, float(doc.scenery.get("near_density", 1.0)), "%.2f ×", func(v: float): doc.scenery["near_density"] = v; _queue_scenery_preview())
	_add_slider(prop_density, "民居/建筑密度", 0.0, 2.0, 0.05, float(doc.scenery.get("house_density", 1.0)), "%.2f ×", func(v: float): doc.scenery["house_density"] = v; _queue_scenery_preview())
	var sec := _make_section(parent, "景物库检索", "输入名称、别名或标签筛选景物；每条可单独设置布置权重。")
	var srow := JHRailEditorKit.make_hbox(sec, 8)
	srow.add_child(JHRailEditorKit.make_icon("search", 18))
	_scenery_search_edit = JHRailEditorKit.make_line_edit(fonts, scenery_search, 150, 14)
	_scenery_search_edit.placeholder_text = "搜索景物名称、别名或标签…"
	_scenery_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scenery_search_edit.text_changed.connect(_on_scenery_search_changed)
	srow.add_child(_scenery_search_edit)
	var clear_btn: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	clear_btn.configure("清除", "close", 92, 34, JHRailEditorKit.LOOK_BTN, fonts, 12, 16)
	clear_btn.pressed.connect(_on_scenery_clear_search)
	srow.add_child(clear_btn)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	sec.add_child(flow)
	if SCENERY_FILTER_HIDDEN_CATEGORIES.has(scenery_category):
		scenery_category = ""
	for c in _scenery_filter_categories():
		var cid := String(c)
		_make_pill(flow, String(CATEGORY_NAMES.get(cid, cid)), scenery_category == cid, func(): _on_scenery_category(cid))
	var stats := _make_section(parent, "布置概览", "")
	var total_text := "尚未载入三维景物"
	if main_ref != null and main_ref.scenery != null:
		var st: Dictionary = main_ref.scenery.get_stats()
		total_text = "实例总数 %d · 当前加载 %d · 分块 %d/%d" % [int(st.get("total_instances", 0)), int(st.get("active_instances", 0)), int(st.get("active_chunks", 0)), int(st.get("chunks", 0))]
	var st_l := JHRailEditorKit.make_label(fonts, total_text, 12, JHRailEditorKit.COL_MUTED, false, false, true)
	stats.add_child(st_l)
	_add_slider(stats, "景物总密度", 0.4, 1.6, 0.05, float(doc.scenery.get("density", 1.0)), "%.2f ×", func(v: float): doc.scenery["density"] = v; _queue_scenery_preview())
	_scenery_results_host = JHRailEditorKit.make_vbox(parent, 8)
	_fill_scenery_results()

func _scenery_filter_categories() -> Array:
	var cats: Array = [""]
	for e in _catalog_entries():
		var c := String(e["category"])
		if SCENERY_FILTER_HIDDEN_CATEGORIES.has(c):
			continue
		if not cats.has(c):
			cats.append(c)
	return cats

func _on_scenery_search_changed(text_value: String) -> void:
	scenery_search = text_value
	_fill_scenery_results()

func _on_scenery_clear_search() -> void:
	scenery_search = ""
	if _scenery_search_edit != null and is_instance_valid(_scenery_search_edit):
		_scenery_search_edit.text = ""
		_scenery_search_edit.grab_focus()
	_fill_scenery_results()

func _on_scenery_category(cat_id: String) -> void:
	scenery_category = cat_id
	_rebuild_panel()

func _on_prop_weight_changed(id: String, v: float) -> void:
	doc.scenery["weights"][id] = v
	_queue_scenery_preview()
	_set_status("景物权重：%s = %.2f×" % [id, v])

func _fill_scenery_results() -> void:
	if _scenery_results_host == null or not is_instance_valid(_scenery_results_host):
		return
	for c in _scenery_results_host.get_children():
		_scenery_results_host.remove_child(c)
		c.queue_free()
	var entries := _catalog_entries()
	var q := scenery_search.strip_edges().to_lower()
	var matched: Array = []
	for e in entries:
		if scenery_category != "" and String(e["category"]) != scenery_category:
			continue
		if q != "" and not String(e["search"]).contains(q):
			continue
		matched.append(e)
	if matched.is_empty():
		var empty := JHRailEditorKit.make_card(_scenery_results_host, 18.0, 20.0)
		var ev := JHRailEditorKit.make_vbox(empty, 8)
		var eh := JHRailEditorKit.make_hbox(ev, 8)
		eh.add_child(JHRailEditorKit.make_icon("search", 20))
		var txt := "未找到匹配「%s」的景物" % scenery_search.strip_edges() if q != "" else "当前分类下没有可用景物"
		eh.add_child(JHRailEditorKit.make_label(fonts, txt, 14, JHRailEditorKit.COL_MUTED, true))
		var eb: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
		eb.configure("清除检索", "close", 112, 34, JHRailEditorKit.LOOK_BTN, fonts, 12, 16)
		eb.pressed.connect(_on_scenery_clear_search)
		ev.add_child(eb)
		return
	for e in matched:
		var id := String(e["id"])
		var def: Dictionary = e["def"]
		var card := JHRailEditorKit.make_card(_scenery_results_host, 14.0, 10.0)
		var row := JHRailEditorKit.make_vbox(card, 6)
		var lv := JHRailEditorKit.make_vbox(row, 1)
		lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cn := String(CATEGORY_NAMES.get(String(e["category"]), String(e["category"])))
		lv.add_child(JHRailEditorKit.make_label(fonts, "%s  ·  %s" % [String(e["display"]), cn], 14, JHRailEditorKit.COL_TEXT, true))
		lv.add_child(JHRailEditorKit.make_label(fonts, "ID %s · 原始权重 %.2f" % [id, float(def.get("weight", 1.0))], 11, JHRailEditorKit.COL_FAINT, false, false, true))
		var weights: Dictionary = doc.scenery.get("weights", {})
		var w := float(weights.get(id, 1.0))
		var sl: JHRailEditorKit.GlassSlider = JHRailEditorKit.GlassSlider.new(0.0, 3.0, 0.05, w)
		_bind_preview_slider(sl)
		var srow := JHRailEditorKit.make_hbox(row, 8)
		sl.custom_minimum_size = Vector2(0, 26)
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var wl := JHRailEditorKit.make_label(fonts, "%.2f ×" % w, 13, JHRailEditorKit.COL_TEXT, true, false, true)
		wl.custom_minimum_size = Vector2(64, 0)
		wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		srow.add_child(sl)
		srow.add_child(wl)
		sl.value_changed.connect(func(v: float):
			wl.text = "%.2f ×" % v
			_on_prop_weight_changed(id, v)
		)

# ---------------------------------------------------------------- 4. 绿植
const VEG_GRASS_NAMES := {
	"steppe": "草原针茅", "feather_grass": "羽茅", "prairie": "北美高草", "meadow": "草甸",
	"wildflowers": "野花", "lawn": "草坪", "fescue_tussock": "羊茅丛", "rye": "黑麦",
	"reeds": "芦苇", "winter_stubble": "冬枯茬",
}
var _scatter_density := -1.0
var _scatter_weights := {}

func _apply_auto_scatter() -> void:
	if _scatter_density >= 0.0:
		doc.scenery["tree_density"] = _scatter_density
	doc.scenery["weights"].merge(_scatter_weights, true)
	doc.scenery["rail_scatter"] = true
	_scatter_weights.clear()
	_scatter_density = -1.0
	_queue_scenery_preview()
	_set_status("已请求沿铁路重新散布")

const VEG_TOOLS := [["tree_brush", "树刷"], ["grass_brush", "草刷"], ["auto_scatter", "自动散布"], ["keep_clear", "禁植"], ["erase", "橡皮"]]
const VEG_GROUP_KIND_NAMES := {"tree": "树组", "grass": "草组"}

func _veg_kind_for_mode(mode: String) -> String:
	if mode == "tree_brush":
		return "tree"
	if mode == "grass_brush":
		return "grass"
	return ""


func _veg_group_scope_text(kind: String) -> String:
	match kind:
		"tree":
			return "当前是树刷，这里只列树组；草组请切到草刷。"
		"grass":
			return "当前是草刷，这里只列草组；树组请切到树刷。"
		_:
			return "当前刷子不分树种/草种，这里列出全部组。"


func _build_vegetation_panel(parent: VBoxContainer) -> void:
	var tool := doc.vegetation_tool()
	var mode := String(tool.get("mode", "tree_brush"))
	if mode == "tree_single":
		mode = "tree_brush"
		tool["mode"] = mode
	var kind := _veg_kind_for_mode(mode)
	var radius := float(tool.get("radius", 10.0))

	var tip := _make_section(parent, "画刷工具", "" if mode == "auto_scatter" else "右键作画。左键拖动环顾，点地面移动，滚轮缩放，↑ ↓ 升降。点车或 Esc 回到环绕，空白处连点四下进入自由视角。")
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	tip.add_child(flow)
	for pair in VEG_TOOLS:
		var key := String(pair[0])
		_make_pill(flow, String(pair[1]), mode == key, _on_veg_tool.bind(key))
	tip.add_child(JHRailEditorKit.make_label(fonts, _veg_tool_hint(mode), 12, JHRailEditorKit.COL_MUTED, false, true))

	# 只给当前刷子显示用得上的卡片：树刷只有树木，草刷只有草。
	if kind == "tree":
		var tree_sec := _make_section(parent, "树刷", "选择树种，或按树组成员的丰度随机种植。")
		var species_row := JHRailEditorKit.make_hbox(tree_sec, 10, true)
		species_row.add_child(JHRailEditorKit.make_label(fonts, "树种", 12, JHRailEditorKit.COL_MUTED))
		_tree_picker_button(species_row, String(tool.get("tree_species", "")), "")
		var tree_groups: Array = [{"id": "", "name": "按单种"}]
		for g in doc.vegetation_groups("tree"):
			tree_groups.append({"id": String(g.get("id", "")), "name": "%s · %d 种" % [String(g.get("name", "")), int((g.get("members", []) as Array).size())]})
		var group_row := JHRailEditorKit.make_hbox(tree_sec, 10, true)
		group_row.add_child(JHRailEditorKit.make_label(fonts, "树组", 12, JHRailEditorKit.COL_MUTED))
		_make_dropdown(group_row, tree_groups, String(tool.get("tree_group", "")), _on_veg_tree_group, 170)
		_add_slider(tree_sec, "画刷半径", 1.5, 40.0, 0.5, radius, "%.1f m", _on_veg_radius)
		_add_slider(tree_sec, "丰度（密度）", 0.0, 1.0, 0.02, float(tool.get("density", 0.3)), "%.2f", _on_veg_density)

	elif mode == "auto_scatter":
		var den := _make_section(parent, "自动散布", "沿铁路两侧散布乔木，避开轨道和禁植区。近处密集，向外逐渐变稀，50 米外不生成。")
		var amount := _scatter_density if _scatter_density >= 0.0 else float(doc.scenery.get("tree_density", 1.0))
		_add_slider(den, "乔木密度", 0.0, 2.0, 0.05, amount, "%.2f ×", func(v: float): _scatter_density = v)
		var scatter := JHRailEditorKit.GlassIconButton.new()
		scatter.configure("散布", "vegetation", 118, 36, JHRailEditorKit.LOOK_BTN_PRIMARY, fonts, 13, 16)
		scatter.pressed.connect(_apply_auto_scatter)
		den.add_child(scatter)
		var trees := _make_section(parent, "自动散布树种权重", "仅列出目录中归类为树木/灌木的景物；只影响自动随机部分，不影响画刷选种。")
		var tree_entries: Array = _veg_tree_entries()
		if tree_entries.is_empty():
			trees.add_child(JHRailEditorKit.make_label(fonts, "当前景物目录没有独立树种条目；可通过「景物」书签查看全部条目。", 12, JHRailEditorKit.COL_MUTED, false, true))
		else:
			for e in tree_entries:
				var id := String(e["id"])
				_add_slider(trees, String(e["display"]), 0.0, 3.0, 0.05, float(_scatter_weights.get(id, doc.scenery.get("weights", {}).get(id, 1.0))), "%.2f ×", func(v: float): _scatter_weights[id] = v)
		return
	elif kind == "grass":
		var grass_sec := _make_section(parent, "草刷", "草按 OpenGrass 类型画成草区；也可以把几种草组成一个草组，组内丰度决定各层密度。")
		var grass_opts: Array = [{"id": "", "name": "不指定草种"}]
		for g in doc.vegetation_groups("grass"):
			grass_opts.append({"id": String(g.get("id", "")), "name": "组 · %s" % String(g.get("name", ""))})
		for pid in OpenGrassPresets.GRASSES.keys():
			var key2 := String(pid)
			grass_opts.append({"id": "gs_" + key2, "name": "单种 · %s" % String(VEG_GRASS_NAMES.get(key2, key2))})
		var grass_sel := String(tool.get("grass_group", ""))
		if grass_sel.begins_with("grass_single_"):
			grass_sel = "gs_" + grass_sel.substr("grass_single_".length())
		var grass_row := JHRailEditorKit.make_hbox(grass_sec, 10, true)
		grass_row.add_child(JHRailEditorKit.make_label(fonts, "草种 / 草组", 12, JHRailEditorKit.COL_MUTED))
		_make_dropdown(grass_row, grass_opts, grass_sel, _on_veg_grass_group, 170)
		_add_slider(grass_sec, "画刷半径", 1.5, 40.0, 0.5, radius, "%.1f m", _on_veg_radius)
		_add_slider(grass_sec, "丰度（密度）", 0.0, 1.0, 0.02, float(tool.get("density", 0.3)), "%.2f", _on_veg_density)

		var qsec := _make_section(parent, "草丛质量", "控制 OpenGrass 质量档位；关闭后仅保留地表贴图（手绘草区一并关闭）。")
		var qflow := HFlowContainer.new()
		qflow.add_theme_constant_override("h_separation", 8)
		qflow.add_theme_constant_override("v_separation", 8)
		qsec.add_child(qflow)
		for qid in ["off", "low", "medium", "high", "ultra"]:
			var key3 := String(qid)
			_make_pill(qflow, String(JHRailRouteDoc.GRASS_QUALITY_NAMES.get(key3, key3)), doc.grass_quality == key3, func(): _on_grass_quality(key3))
		var gstats := ""
		if main_ref != null and main_ref.grass != null:
			var gs: Dictionary = main_ref.grass.get_stats()
			gstats = "当前：%s · 密度 %.0f 根/m² ×%.2f · 半径 %.0f m · 手绘草层 %d" % [String(gs.get("quality", "-")), float(gs.get("density", 0.0)), float(gs.get("density_scale", 1.0)), float(gs.get("radius", 0.0)), int(gs.get("painted_layers", 0))]
		qsec.add_child(JHRailEditorKit.make_label(fonts, gstats, 12, JHRailEditorKit.COL_MUTED, false, true, true))
	elif mode == "keep_clear":
		var kc := _make_section(parent, "禁植刷", "右键拖动清除范围内的树木、灌木和草，淡粉色区域内禁止种植。")
		_add_slider(kc, "画刷半径", 1.5, 40.0, 0.5, radius, "%.1f m", _on_veg_radius)
		kc.add_child(JHRailEditorKit.make_label(fonts, "禁植区记录世界坐标，随线路文档保存；需要恢复时到「橡皮」下选择「解除全部禁植区」。", 11, JHRailEditorKit.COL_FAINT, false, true))
	else:
		var er := _make_section(parent, "橡皮", "右键拖动擦除手植树木和草，擦完可重新种植，不改变禁植区。")
		_add_slider(er, "画刷半径", 1.5, 40.0, 0.5, radius, "%.1f m", _on_veg_radius)

		_build_veg_stats(parent)

	var groups_sec := _make_section(parent, "组编辑", _veg_group_scope_text(kind))
	var new_row := JHRailEditorKit.make_hbox(groups_sec, 8)
	if kind != "grass":
		var btn_tree: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
		btn_tree.configure("新建树组", "add", 118, 34, JHRailEditorKit.LOOK_BTN, fonts, 12, 16)
		btn_tree.pressed.connect(_on_veg_new_group.bind("tree"))
		new_row.add_child(btn_tree)
	if kind != "tree":
		var btn_grass: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
		btn_grass.configure("新建草组", "add", 118, 34, JHRailEditorKit.LOOK_BTN, fonts, 12, 16)
		btn_grass.pressed.connect(_on_veg_new_group.bind("grass"))
		new_row.add_child(btn_grass)
	var listed_groups: Array = doc.vegetation_groups(kind) if kind != "" else doc.vegetation_groups("")
	if listed_groups.is_empty():
		var empty_text := "还没有组：点上面的按钮开始。"
		if kind == "tree":
			empty_text = "还没有树组：点「新建树组」开始。"
		elif kind == "grass":
			empty_text = "还没有草组：点「新建草组」开始。"
		groups_sec.add_child(JHRailEditorKit.make_label(fonts, empty_text, 12, JHRailEditorKit.COL_MUTED, false, true))
	for g in listed_groups:
		_veg_group_row(groups_sec, g)


func _build_veg_stats(parent: VBoxContainer) -> void:
	var stats := _make_section(parent, "已画内容", "禁植过的区域永远不再自动长树。")
	var stat_lbl := JHRailEditorKit.make_label(fonts, _veg_stats_text(), 13, JHRailEditorKit.COL_ACCENT, true, true, true)
	stat_lbl.name = "VegStats"
	stats.add_child(stat_lbl)
	var clr_row := JHRailEditorKit.make_vbox(stats, 8)
	var btn_clear_paint: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	btn_clear_paint.configure("清空手植树木/草区", "delete", 164, 32, JHRailEditorKit.LOOK_BTN, fonts, 11, 14)
	btn_clear_paint.pressed.connect(_on_veg_clear_painted)
	clr_row.add_child(btn_clear_paint)
	var btn_clear_clear: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	btn_clear_clear.configure("解除全部禁植区", "back", 144, 32, JHRailEditorKit.LOOK_BTN, fonts, 11, 14)
	btn_clear_clear.pressed.connect(_on_veg_clear_keep_clear)
	clr_row.add_child(btn_clear_clear)

func _veg_tree_entries() -> Array:
	var out: Array = []
	for e in _catalog_entries():
		var c := String(e["category"])
		if c in ["tree","bush","vegetation"] and e.id != "rock":
			out.append(e)
	return out

func _veg_tool_hint(mode: String) -> String:
	match mode:
		"auto_scatter":
			return "自动散布：调好密度和树种权重后点「散布」。重新散布不叠加，也不改变手植树木。"
		"grass_brush":
			return "草刷：右键拖动画草区；草种/草组决定草型，丰度换算成该组草层密度。"
		"keep_clear":
			return "禁植：右键拖动把半径范围记成禁植区；已有植株自动清除。"
		"erase":
			return "橡皮：右键拖动擦除手植树木和草，擦完可重新种植，不改变禁植区。"
		_:
			return "树刷：右键拖动按树种/组随机撒树与灌木；组内丰度是加权概率。"


func _veg_stats_text() -> String:
	var n_trees := doc.painted_trees().size()
	var n_grass := doc.grass_zones().size()
	var n_clear := doc.keep_clear_areas().size()
	var n_groups := doc.vegetation_groups("").size()
	return "手植树木 %d 株 · 草区 %d 个 · 禁植区 %d 处 · 自建组 %d 个" % [n_trees, n_grass, n_clear, n_groups]

func _refresh_vegetation_stats() -> void:
	if panel_content == null:
		return
	var lbl := panel_content.find_child("VegStats", true, false) as Label
	if lbl != null:
		lbl.text = _veg_stats_text()

func _veg_ensure_tool() -> Dictionary:
	return doc.vegetation_tool()

func _on_veg_tool(mode: String) -> void:
	_veg_ensure_tool()["mode"] = mode
	_set_status("画刷 → %s" % _veg_tool_hint(mode).get_slice("：", 0))
	if main_ref != null and main_ref.vegetation_brush != null:
		main_ref.vegetation_brush.set_active_on(mode != "auto_scatter")
	_rebuild_panel()

func _on_veg_tree_species(id: String) -> void:
	var t := _veg_ensure_tool()
	t["tree_species"] = id
	if id != "":
		t["tree_group"] = ""
	_set_status("树刷树种 → %s" % (id if id != "" else "未指定"))
	_rebuild_panel()

func _on_veg_tree_group(id: String) -> void:
	var t := _veg_ensure_tool()
	t["tree_group"] = id
	if id != "":
		t["tree_species"] = ""
	_set_status("树刷组 → %s" % (String(doc.vegetation_group(id).get("name", id)) if id != "" else "不用组"))
	_rebuild_panel()

func _on_veg_grass_group(id: String) -> void:
	var t := _veg_ensure_tool()
	t["grass_group"] = id
	if id.begins_with("gs_"):
		var pid := id.substr(3)
		var gid := "grass_single_" + pid
		doc.upsert_vegetation_group({"id": gid, "name": "单种草：%s" % String(VEG_GRASS_NAMES.get(pid, pid)), "kind": "grass", "members": [{"id": pid, "abundance": 1.0}]})
		t["grass_group"] = gid
	_set_status("草刷组 → %s" % (String(doc.vegetation_group(t.get("grass_group", "")).get("name", "")) if String(t.get("grass_group", "")) != "" else "未指定"))
	_rebuild_panel()

func _on_veg_radius(v: float) -> void:
	_veg_ensure_tool()["radius"] = clampf(v, 1.5, 40.0)

func _on_veg_density(v: float) -> void:
	_veg_ensure_tool()["density"] = clampf(v, 0.0, 1.0)

func _on_veg_scale(v: float) -> void:
	_veg_ensure_tool()["scale"] = clampf(v, 0.3, 3.0)

func _on_veg_new_group(kind: String) -> void:
	var n := 0
	for g in doc.vegetation_groups(kind):
		n += 1
	var gid := "%s_%d" % ["tg" if kind == "tree" else "gg", Time.get_ticks_msec()]
	var name := "%s %d" % [String(VEG_GROUP_KIND_NAMES.get(kind, "组")), n + 1]
	doc.upsert_vegetation_group({"id": gid, "name": name, "kind": kind, "members": []})
	_set_status("已新建 %s（%s）：请添加成员并调丰度" % [name, gid])
	_rebuild_panel()

func _on_veg_delete_group(id: String) -> void:
	doc.remove_vegetation_group(id)
	var t := _veg_ensure_tool()
	if String(t.get("tree_group", "")) == id:
		t["tree_group"] = ""
	if String(t.get("grass_group", "")) == id:
		t["grass_group"] = ""
	_veg_refresh_world()
	_set_status("已删除组 %s" % id)
	_rebuild_panel()

func _on_veg_member_abundance(gid: String, member_id: String, v: float) -> void:
	var g: Dictionary = doc.vegetation_group(gid)
	if g.is_empty():
		return
	var members: Array = g.get("members", [])
	for m in members:
		if m is Dictionary and String((m as Dictionary).get("id", "")) == member_id:
			(m as Dictionary)["abundance"] = clampf(v, 0.0, 10.0)
	doc.upsert_vegetation_group(g)
	_veg_refresh_world()

func _on_veg_member_add(gid: String, member_id: String) -> void:
	if member_id == "":
		return
	var g: Dictionary = doc.vegetation_group(gid)
	if g.is_empty():
		return
	var members: Array = g.get("members", [])
	for m in members:
		if m is Dictionary and String((m as Dictionary).get("id", "")) == member_id:
			return
	members.append({"id": member_id, "abundance": 1.0})
	g["members"] = members
	doc.upsert_vegetation_group(g)
	_veg_refresh_world()
	_rebuild_panel()

func _on_veg_member_remove(gid: String, member_id: String) -> void:
	var g: Dictionary = doc.vegetation_group(gid)
	if g.is_empty():
		return
	var kept: Array = []
	for m in g.get("members", []):
		if m is Dictionary and String((m as Dictionary).get("id", "")) != member_id:
			kept.append(m)
	g["members"] = kept
	doc.upsert_vegetation_group(g)
	_veg_refresh_world()
	_rebuild_panel()

func _veg_group_row(parent: Node, g: Dictionary) -> void:
	var gid := String(g.get("id", ""))
	var kind := String(g.get("kind", "tree"))
	var card := JHRailEditorKit.make_card(parent, 12.0, 8.0)
	var v := JHRailEditorKit.make_vbox(card, 5)
	var head := JHRailEditorKit.make_hbox(v, 8)
	v.add_child(JHRailEditorKit.make_label(fonts, "%s · %s" % [String(g.get("name", gid)), String(VEG_GROUP_KIND_NAMES.get(kind, kind))], 13, JHRailEditorKit.COL_TEXT, true, true))
	var cnt := JHRailEditorKit.make_label(fonts, "%d 个成员" % (g.get("members", []) as Array).size(), 11, JHRailEditorKit.COL_MUTED)
	cnt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(cnt)
	var del: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	del.configure("删除组", "delete", 92, 28, JHRailEditorKit.LOOK_BTN, fonts, 11, 14)
	del.pressed.connect(_on_veg_delete_group.bind(gid))
	head.add_child(del)
	for m in g.get("members", []):
		if not (m is Dictionary):
			continue
		var md: Dictionary = m
		var mid := String(md.get("id", ""))
		var row := JHRailEditorKit.make_hbox(v, 8)
		var nm := mid
		if kind == "grass":
			nm = String(VEG_GRASS_NAMES.get(mid, mid))
		else:
			for e in _veg_tree_entries():
				if String(e["id"]) == mid:
					nm = String(e["display"])
					break
		var nl := JHRailEditorKit.make_label(fonts, nm, 12, JHRailEditorKit.COL_TEXT, false, true)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nl)
		var sl: JHRailEditorKit.GlassSlider = JHRailEditorKit.GlassSlider.new(0.0, 5.0, 0.05, float(md.get("abundance", 1.0)))
		sl.custom_minimum_size = Vector2(150, 28)
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_bind_preview_slider(sl)
		var vl := JHRailEditorKit.make_label(fonts, "%.2f" % float(md.get("abundance", 1.0)), 12, JHRailEditorKit.COL_ACCENT, true, false, true)
		vl.custom_minimum_size = Vector2(56, 0)
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(vl)
		sl.value_changed.connect(func(val: float):
			vl.text = "%.2f" % val
			_on_veg_member_abundance(gid, mid, val)
		)
		var rm: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
		rm.configure("移除", "close", 72, 28, JHRailEditorKit.LOOK_BTN, fonts, 11, 14)
		rm.pressed.connect(_on_veg_member_remove.bind(gid, mid))
		row.add_child(rm)
		v.add_child(sl)
	var add_row := JHRailEditorKit.make_hbox(v, 8)
	add_row.add_child(JHRailEditorKit.make_label(fonts, "加入成员", 11, JHRailEditorKit.COL_MUTED))
	var opts: Array = [{"id": "", "name": "选择成员"}]
	if kind == "grass":
		for pid2 in OpenGrassPresets.GRASSES.keys():
			opts.append({"id": String(pid2), "name": String(VEG_GRASS_NAMES.get(String(pid2), String(pid2)))})
		_make_dropdown(add_row, opts, "", func(mid: String): _on_veg_member_add(gid, mid), 210)
	else:
		_tree_picker_button(add_row, "", gid)

func _on_veg_clear_painted() -> void:
	doc.vegetation["trees"] = []
	doc.vegetation["grass"] = []
	if main_ref != null and main_ref.has_method("_apply_vegetation_doc"):
		main_ref._apply_vegetation_doc(doc, false)
	_set_status("已清空手植树木与草区")
	_rebuild_panel()

func _on_veg_clear_keep_clear() -> void:
	doc.vegetation["keep_clear"] = []
	if main_ref != null and main_ref.has_method("_schedule_vegetation_refresh"):
		main_ref._veg_clear_dirty = true
		main_ref._schedule_vegetation_refresh()
	_set_status("已解除全部禁植区：自动散布随之恢复")
	_rebuild_panel()

func _veg_refresh_world() -> void:
	if main_ref != null and main_ref.has_method("_schedule_vegetation_refresh"):
		main_ref._schedule_vegetation_refresh()

func _on_grass_quality(q: String) -> void:
	doc.grass_quality = q
	if main_ref != null and main_ref.has_method("_set_grass_preset"):
		main_ref._set_grass_preset(q)
	_set_status("草丛质量 → %s" % String(JHRailRouteDoc.GRASS_QUALITY_NAMES.get(q, q)))
	_rebuild_panel()

# ---------------------------------------------------------------- 5. 信号
func _build_signal_panel(parent: VBoxContainer) -> void:
	var info := _make_section(parent, "闭塞与布置方式", "自动闭塞 · 三显示色灯信号机；按线路周长均分闭塞分区。")
	var row := JHRailEditorKit.make_hbox(info, 10, true)
	row.add_child(JHRailEditorKit.make_label(fonts, "信号制式", 12, JHRailEditorKit.COL_MUTED))
	_make_dropdown(row, [{"id": "auto_block", "name": "自动闭塞 · 三显示"}], "auto_block", func(_id): pass, 200)
	info.add_child(JHRailEditorKit.make_label(fonts, "信号机按反向行车方向布置在分区入口前，首架位置可按线路比例偏移。", 12, JHRailEditorKit.COL_MUTED, false, true))

	var sec := _make_section(parent, "分区参数", "分区数量与偏移改动后立即重新布置信号机。")
	_add_slider(sec, "闭塞分区数", 3, 12, 1, float(doc.signal_layout.get("block_count", 6)), "%.0f 区", func(v: float): doc.signal_layout["block_count"] = int(round(v)); _apply_signal_layout(); _refresh_signal_formula())
	_add_slider(sec, "首架位置偏移", 0.0, 95.0, 5.0, float(doc.signal_layout.get("offset_ratio", 0.35)) * 100.0, "%.0f%%", func(v: float): doc.signal_layout["offset_ratio"] = clampf(v / 100.0, 0.0, 0.95); _apply_signal_layout(); _refresh_signal_formula())
	var formula := _make_section(parent, "分区计算", "")
	formula.name = "SignalFormula"
	var fl := JHRailEditorKit.make_label(fonts, _signal_formula_text(), 13, JHRailEditorKit.COL_ACCENT, true, true, true)
	fl.name = "SignalFormulaLabel"
	formula.add_child(fl)
	var cur_count := 0
	if main_ref != null and main_ref.signal_system != null:
		var entries_value = main_ref.signal_system.get("entries")
		if entries_value != null:
			cur_count = entries_value.size()
	formula.add_child(JHRailEditorKit.make_label(fonts, "当前已布置信号机：%d 架" % cur_count, 12, JHRailEditorKit.COL_MUTED))

func _signal_formula_text() -> String:
	var length := 1400.0
	if main_ref != null and main_ref.track != null:
		length = main_ref.track.length
	var n := maxi(int(round(float(doc.signal_layout.get("block_count", 6)))), 3)
	var off := float(doc.signal_layout.get("offset_ratio", 0.35))
	return "分区长度 %.1f m · 首架偏移 %.1f m · 预计 %d 架" % [length / float(n), length * off, n]

func _refresh_signal_formula() -> void:
	var lbl := panel_content.find_child("SignalFormulaLabel", true, false) as Label
	if lbl != null:
		lbl.text = _signal_formula_text()

func _apply_signal_layout() -> void:
	if main_ref != null and main_ref.has_method("apply_editor_signal"):
		main_ref.apply_editor_signal(doc)
	_set_status("信号布局已更新：%d 区 / 偏移 %.0f%%" % [int(round(float(doc.signal_layout.get("block_count", 6)))), float(doc.signal_layout.get("offset_ratio", 0.35)) * 100.0])

# ---------------------------------------------------------------- 6. 水系
func _build_water_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent,"水系画刷","相接水面合为一体，河流沿笔画方向流动。风浪跟随线路天气。")
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation",6)
	flow.add_theme_constant_override("v_separation",6)
	sec.add_child(flow)
	for pair in [["lake","湖泊"],["river","河流"],["dig","挖坑"],["raise","抬升"],["select","选取"]]:
		var key := String(pair[0])
		_make_pill(flow,pair[1],water_tool==key,func():
			water_tool = key
			water_selected = -1
			_rebuild_panel()
		)
	if water_tool != "select":
		_add_slider(sec,"画刷半径",8,40,0.5,water_radius,"%.1f 米",func(v: float): water_radius = v)
		_add_slider(sec,"抬升量" if water_tool=="raise" else "开挖深度",0.5,8,0.1,water_depth,"%.1f 米",func(v: float): water_depth = v)
	var strokes: Array = doc.water.get("strokes",[])
	if water_selected < 0 or water_selected >= strokes.size():
		return
	var body: Dictionary = strokes[water_selected]
	var props := _make_section(parent, "当前水体" if body.kind in ["lake","river"] else "当前地形", "调整和删除作用于整个选中对象。")
	if body.kind in ["lake","river"]:
		var base := float(body.base)
		_add_slider(props,"水位",base-float(body.depth)+0.1,base+2,0.05,body.level,"%.2f 米",func(v: float):
			body.level = v
			main_ref.update_water_params(water_selected,body)
		)
		_add_slider(props,"浑浊度",0,100,1,body.mud*100,"%.0f%%",func(v: float):
			body.mud = v/100
			main_ref.update_water_params(water_selected,body)
		)
		if body.kind == "river":
			_add_slider(props,"流速",0,8,0.1,body.speed,"%.1f 米/秒",func(v: float):
				body.speed = v
				main_ref.update_water_params(water_selected,body)
			)
	_make_pill(props,"删除整片水体" if body.kind in ["lake","river"] else "删除地形笔画",false,func():
		var brush: VegetationBrush = main_ref.vegetation_brush
		brush._begin_stroke()
		brush.stroke_active = true
		strokes.remove_at(water_selected)
		brush.release()
		water_selected = -1
		main_ref.refresh_route_water()
		_rebuild_panel()
	)

func finish_water_path(path: Array) -> void:
	if path.is_empty():
		return
	if not doc.water.has("strokes"):
		doc.water.strokes = []
	var strokes: Array = doc.water.strokes
	var first: Array = path[0]
	if water_tool == "select":
		water_selected = -1
		var order := range(strokes.size()-1,-1,-1)
		order.sort_custom(func(a,b): return strokes[a].kind in ["lake","river"] and strokes[b].kind not in ["lake","river"])
		for i in order:
			for point in strokes[i].path:
				if Vector2(point[0]-first[0],point[1]-first[1]).length() <= JHRailRouteDoc.water_radius_at(strokes[i],point):
					water_selected = i
					_rebuild_panel()
					return
		_set_status("此处没有水系笔画")
	else:
		var base := float(first[2])
		strokes.append({"kind":water_tool,"path":path.duplicate(true),"radius":water_radius,"depth":water_depth,"base":base,"level":base-0.15,"mud":0.18,"speed":1.2 if water_tool=="river" else 0.0})
		water_selected = doc.merge_water_bodies()
		if main_ref != null and main_ref.has_method("refresh_route_water"):
			main_ref.refresh_route_water()
	_rebuild_panel()

func _build_coordinates(parent: VBoxContainer, season_label: Label) -> void:
	var line := HFlowContainer.new()
	line.add_theme_constant_override("h_separation", 8)
	parent.add_child(line)
	var lat := JHRailEditorKit.make_line_edit(fonts, "" if doc.latitude == null else str(doc.latitude), 125, 13)
	var lon := JHRailEditorKit.make_line_edit(fonts, "" if doc.longitude == null else str(doc.longitude), 125, 13)
	lat.name = "Latitude"
	lon.name = "Longitude"
	lat.placeholder_text = "−90 … 90"
	lon.placeholder_text = "−180 … 180"
	line.add_child(JHRailEditorKit.make_label(fonts, "纬度 °", 12, JHRailEditorKit.COL_MUTED))
	line.add_child(lat)
	line.add_child(JHRailEditorKit.make_label(fonts, "经度 °", 12, JHRailEditorKit.COL_MUTED))
	line.add_child(lon)
	var hint := JHRailEditorKit.make_label(fonts, doc.calendar().detail, 12, JHRailEditorKit.COL_MUTED, false, true)
	parent.add_child(hint)
	var update := func(_text: String):
		var a := lat.text.strip_edges()
		var b := lon.text.strip_edges()
		var empty := a.is_empty() and b.is_empty()
		_coordinate_error = not empty and not (a.is_valid_float() and b.is_valid_float() and JHRailRouteDoc.Calendar.valid_pair(a.to_float(), b.to_float()))
		if _coordinate_error:
			hint.text = "请填写完整坐标：纬度 −90 至 90，经度 −180 至 180；或同时留空。未修改原坐标。"
			return
		doc.read_coordinates({} if empty else {"latitude": a.to_float(), "longitude": b.to_float()})
		hint.text = doc.calendar().detail
		season_label.text = WeatherModel.SEASON_NAMES[doc.env["season"]]
		_preview_env()
	lat.text_changed.connect(update)
	lon.text_changed.connect(update)

func _build_environment_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent, "默认环境基线", "坐标优先于地区。使用十进制度，南纬、西经填负数；两项留空则使用线路地区。")
	var places := HFlowContainer.new()
	places.add_theme_constant_override("h_separation", 8)
	sec.add_child(places)
	places.add_child(JHRailEditorKit.make_label(fonts, "线路地区", 12, JHRailEditorKit.COL_MUTED))
	for id in JHRailRouteDoc.Calendar.NAMES:
		var region := String(id)
		_make_pill(places, JHRailRouteDoc.Calendar.NAMES[id], doc.climate_region == region, func(): _on_env_region(region))
	var season_label := JHRailEditorKit.make_label(fonts, WeatherModel.SEASON_NAMES[doc.env["season"]], 13, JHRailEditorKit.COL_ACCENT, true)
	places.add_child(season_label)
	_build_coordinates(sec, season_label)
	_add_slider(sec, "默认月份", 1, 12, 1, doc.env["month"], "%.0f 月", func(v: float):
		doc.set_month(roundi(v))
		season_label.text = WeatherModel.SEASON_NAMES[doc.env["season"]]
		_preview_env()
	)
	var sh := HFlowContainer.new()
	sh.add_theme_constant_override("h_separation", 8)
	sh.add_theme_constant_override("v_separation", 8)
	sec.add_child(sh)
	sh.add_child(JHRailEditorKit.make_label(fonts, "天气现象", 12, JHRailEditorKit.COL_MUTED))
	for w in JHRailRouteDoc.WEATHER_OPTIONS:
		var wid := int(w["id"])
		_make_pill(sh, String(w["name"]), int(doc.env.get("weather", 0)) == wid, func(): _on_env_weather(wid))

	var sec2 := _make_section(parent, "时间、气温、积雪与风", "拖动任意滑杆只改对应字段，立即应用到当前世界预览。")
	_add_slider(sec2, "默认时刻", 0.0, 24.0, 0.25, float(doc.env.get("time_hours", 6.5)), "%05.2f 时", func(v: float): doc.env["time_hours"] = fposmod(v, 24.0); _preview_env())
	_add_slider(sec2, "气温", -20.0, 40.0, 0.5, float(doc.env.get("temp_c", -3.0)), "%.1f °C", func(v: float): doc.env["temp_c"] = v; _preview_env())
	_add_slider(sec2, "积雪厚度", 5.0, 26.0, 1.0, float(doc.env.get("snow_cm", 8.0)), "%.0f cm", func(v: float): doc.env["snow_cm"] = v; _preview_env())
	_add_slider(sec2, "风速", 0.0, 100.0, 1.0, float(doc.env.get("wind_pct", 20.0)), "%.0f%%", func(v: float): doc.env["wind_pct"] = v; _preview_env())
	_add_slider(sec2, "时间流速", 0.0, 10.0, 0.1, float(doc.env.get("time_flow_x", 1.0)), "%.1f ×", func(v: float): doc.env["time_flow_x"] = v; _preview_env())
	var sec3 := _make_section(parent, "解耦说明", "天气只决定云、雨、雪粒子与雾；积雪厚度单独驱动地表雪层覆盖，不会在下雪停止或切换到晴天时被清空。")
	var chip_row := HFlowContainer.new()
	chip_row.add_theme_constant_override("h_separation", 8)
	chip_row.add_theme_constant_override("v_separation", 8)
	sec3.add_child(chip_row)
	chip_row.add_child(JHRailEditorKit.make_chip_label(fonts, "积雪覆盖 = 厚度单独映射", JHRailEditorKit.COL_ACCENT))
	chip_row.add_child(JHRailEditorKit.make_chip_label(fonts, "雪天 ≠ 必须有积雪", JHRailEditorKit.COL_GOOD))
	chip_row.add_child(JHRailEditorKit.make_chip_label(fonts, "晴天 / 暖天可保留积雪", JHRailEditorKit.COL_GOOD))

func _on_env_region(region: String) -> void:
	doc.climate_region = region
	doc.set_month(doc.env["month"])
	_preview_env()
	_rebuild_panel()

func _on_env_weather(idx: int) -> void:
	doc.env["weather"] = idx
	_preview_env()
	_rebuild_panel()

func _preview_env() -> void:
	if main_ref != null and main_ref.has_method("apply_editor_environment"):
		main_ref.apply_editor_environment(doc.env, doc.calendar())
	_set_status("环境基线已应用：%s · %d°C · 积雪 %.0f cm" % [String(JHRailRouteDoc.SEASON_NAMES[clampi(int(doc.env.get("season", 0)), 0, 3)]), int(round(float(doc.env.get("temp_c", 0.0)))), float(doc.env.get("snow_cm", 0.0))])

# ---------------------------------------------------------------- 8. 随机城市
func _city_area_list() -> Array:
	if doc == null:
		return []
	var raw = doc.city.get("areas", [])
	if not (raw is Array):
		raw = []
		doc.city["areas"] = raw
	return raw

func _build_city_panel(parent: VBoxContainer) -> void:
	var stack := JHRailEditorKit.make_vbox(parent, 12)
	var areas := _city_area_list()
	selected_city = clampi(selected_city, -1, areas.size() - 1)
	city_canvas = JHRailCityAreaCanvas.new()
	city_canvas.fonts = fonts
	city_canvas.custom_minimum_size = Vector2(0, 240)
	city_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	city_canvas.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	city_canvas.set_data(areas, doc.control_points, selected_city)
	city_canvas.selection_changed.connect(_on_city_select)
	city_canvas.areas_changed.connect(_on_city_areas_changed)
	stack.add_child(city_canvas)
	_city_side_host = JHRailEditorKit.make_vbox(stack, 10)
	_fill_city_side()

func _fill_city_side() -> void:
	if _city_side_host == null or not is_instance_valid(_city_side_host):
		return
	for c in _city_side_host.get_children():
		_city_side_host.remove_child(c)
		c.queue_free()
	var right := _city_side_host
	var areas := _city_area_list()
	var intro := _make_section(right, "只在框内生成", "按住左键在左侧平面图上拖出矩形，就只在这个矩形里随机生成 1990s–2000s 旧城商铺街或建筑工地：逐块压模方砖人行道（含破损/翘砖/缺砖）、临街商铺、运行时参数化随机招牌（虚构店名 + 000-xxxx 虚构号段）。不会越出矩形。")
	intro.add_child(JHRailEditorKit.make_label(fonts, "矩形最小 18 m × 18 m；亮线是铁路线路，城市会自动避开铁路与公路。", 11, JHRailEditorKit.COL_FAINT, false, true))

	var list_sec := _make_section(right, "已划定的城市区域（%d）" % areas.size(), "点「选中」或直接在画布上点矩形，可调整风格和密度。")
	if areas.is_empty():
		list_sec.add_child(JHRailEditorKit.make_label(fonts, "还没有区域：在左侧画布上拖一个矩形试试。", 12, JHRailEditorKit.COL_MUTED, false, true))
	for i in areas.size():
		var a: Dictionary = areas[i] as Dictionary
		var row := JHRailEditorKit.make_hbox(list_sec, 8)
		var w := float(a.get("x1", 0.0)) - float(a.get("x0", 0.0))
		var d := float(a.get("z1", 0.0)) - float(a.get("z0", 0.0))
		var st_name := String(CitySystem.AREA_STYLE_NAMES.get(String(a.get("style", "auto")), "自动"))
		var lbl := JHRailEditorKit.make_label(fonts, "区域 %d · %.0f×%.0f m · %s" % [i + 1, w, d, st_name], 12, JHRailEditorKit.COL_TEXT, i == selected_city, true, true)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		var idx := i
		var sel_btn := _make_pill(row, "已选中" if i == selected_city else "选中", i == selected_city, func(): _on_city_select(idx))
		sel_btn.custom_minimum_size = Vector2(74, 28)

	var sel_sec := _make_section(right, "选中区域设置", "风格决定这片街区是旧城商铺街还是整片建筑工地；密度控制店铺之间留空。")
	if selected_city >= 0 and selected_city < areas.size():
		var cur: Dictionary = areas[selected_city] as Dictionary
		var style_opts: Array = []
		for sid in CitySystem.AREA_STYLES:
			style_opts.append({"id": String(sid), "name": String(CitySystem.AREA_STYLE_NAMES.get(String(sid), String(sid)))})
		var row2 := JHRailEditorKit.make_hbox(sel_sec, 8)
		row2.add_child(JHRailEditorKit.make_label(fonts, "区域风格", 12, JHRailEditorKit.COL_MUTED))
		_make_dropdown(row2, style_opts, String(cur.get("style", "auto")), func(value: String): _on_city_style(value), 200)
		_add_slider(sel_sec, "建筑密度", 0.4, 1.6, 0.05, float(cur.get("density", 1.0)), "%.2f ×", func(v: float): _on_city_density(v))
		var btn_row := JHRailEditorKit.make_hbox(sel_sec, 8)
		var del_btn := _make_pill(btn_row, "删除区域", false, func(): _on_city_delete())
		del_btn.custom_minimum_size = Vector2(108, 30)
	else:
		sel_sec.add_child(JHRailEditorKit.make_label(fonts, "先在画布上点一个矩形，或拖出一个新矩形。", 12, JHRailEditorKit.COL_MUTED, false, true))

	var act_sec := _make_section(right, "生成", "改完风格 / 密度后会自动重建；也可以手动立即生成。")
	var apply_btn := _make_pill(act_sec, "立即生成 / 应用", true, func(): _preview_city())
	apply_btn.custom_minimum_size = Vector2(150, 32)

func _sync_city_to_doc() -> void:
	if doc == null:
		return
	doc.set_city_areas(_city_area_list())
	if city_canvas != null and is_instance_valid(city_canvas):
		city_canvas.set_data(_city_area_list(), doc.control_points, selected_city)

func _on_city_select(idx: int) -> void:
	selected_city = clampi(idx, -1, _city_area_list().size() - 1)
	if city_canvas != null and is_instance_valid(city_canvas):
		city_canvas.select(selected_city)
	_fill_city_side()

func _on_city_areas_changed() -> void:
	_sync_city_to_doc()
	selected_city = clampi(selected_city, -1, _city_area_list().size() - 1)
	if city_canvas != null and is_instance_valid(city_canvas):
		city_canvas.set_data(_city_area_list(), doc.control_points, selected_city)
	_fill_city_side()
	_preview_city()

func _on_city_style(style_id: String) -> void:
	var areas := _city_area_list()
	if selected_city < 0 or selected_city >= areas.size():
		return
	(areas[selected_city] as Dictionary)["style"] = style_id if CitySystem.AREA_STYLES.has(style_id) else "auto"
	_sync_city_to_doc()
	_fill_city_side()
	_preview_city()

func _on_city_density(v: float) -> void:
	var areas := _city_area_list()
	if selected_city < 0 or selected_city >= areas.size():
		return
	(areas[selected_city] as Dictionary)["density"] = clampf(v, 0.4, 1.6)
	_city_dirty = true
	_city_change_ms = Time.get_ticks_msec()


func _on_city_delete() -> void:
	var areas := _city_area_list()
	if selected_city < 0 or selected_city >= areas.size():
		return
	areas.remove_at(selected_city)
	selected_city = clampi(selected_city, -1, areas.size() - 1)
	_sync_city_to_doc()
	_fill_city_side()
	_preview_city()

func _preview_city() -> void:
	if main_ref != null and main_ref.has_method("apply_editor_city"):
		main_ref.apply_editor_city(doc)
	_set_status("随机城市已应用：%d 个区域（只在框内生成）" % _city_area_list().size())

var tree_picker: PanelContainer

func _close_tree_picker() -> void:
	if is_instance_valid(tree_picker):
		tree_picker.hide()
		tree_picker.queue_free()
		tree_picker = null

func _tree_picker_button(row: Control, current: String, group_id: String) -> void:
	var button := Button.new()
	button.text = "选择树种" if group_id.is_empty() else "选择成员"
	for entry in _veg_tree_entries():
		if entry.id == current:
			button.text = entry.display
			break
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.add_theme_font_override("font", fonts.ui)
	button.add_theme_font_size_override("font_size", 13)
	button.add_theme_stylebox_override("normal", JHRailEditorKit.flat_style(Color(1,1,1,0.07),Color(1,1,1,0.22),10,12,6))
	button.custom_minimum_size.y = 36
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(_open_tree_picker.bind(current, group_id))
	row.add_child(button)

func _open_tree_picker(current: String, group_id: String) -> void:
	_close_tree_picker()
	var adding := not group_id.is_empty()
	var excluded := {}
	if adding:
		for member in doc.vegetation_group(group_id).get("members", []):
			excluded[member.id] = true
	var entries := _veg_tree_entries()
	tree_picker = JHRailEditorKit.make_glass_panel(root,JHRailEditorKit.LOOK_PANEL,12,10)
	tree_picker.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	tree_picker.offset_top = 58
	tree_picker.offset_bottom = -10
	tree_picker.offset_right = -10
	tree_picker.offset_left = -clampf(root.size.x-column.size.x-6,210,326)
	var stack := JHRailEditorKit.make_vbox(tree_picker,6)
	var header := JHRailEditorKit.make_hbox(stack,6)
	var title := JHRailEditorKit.make_label(fonts,"加入树组" if adding else "选择树种",15,JHRailEditorKit.COL_TEXT,true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := JHRailEditorKit.GlassIconButton.new()
	close.configure("关闭","close",70,30,JHRailEditorKit.LOOK_BTN,fonts,12,14)
	close.pressed.connect(_close_tree_picker)
	header.add_child(close)
	var side := clampf(minf(root.size.y-260,-tree_picker.offset_left-38),80,288)
	var image := TextureRect.new()
	image.custom_minimum_size = Vector2(side,side)
	image.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stack.add_child(image)
	var view := SubViewport.new()
	view.size = Vector2i(320,320)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	image.add_child(view)
	image.texture = view.get_texture()
	view.transparent_bg = true
	var backdrop_card := JHRailEditorKit.make_card(image,0,0)
	backdrop_card.show_behind_parent = true
	backdrop_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var camera := Camera3D.new()
	view.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color("#33444b")
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color(0.85,0.92,1)
	camera.environment.ambient_light_energy = 0.7
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-42,-32,0)
	view.add_child(light)
	var model := MeshInstance3D.new()
	view.add_child(model)
	var caption := JHRailEditorKit.make_label(fonts,"",13,JHRailEditorKit.COL_ACCENT,true)
	caption.clip_text = true
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(caption)
	var search := JHRailEditorKit.make_line_edit(fonts,"",100,13)
	search.placeholder_text = "搜索树名、别名或标签"
	stack.add_child(search)
	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size.y = 44
	list.add_theme_stylebox_override("panel",JHRailEditorKit.flat_style(Color(0,0,0,0.12),Color(1,1,1,0.13),12,8,7))
	for state in ["selected","selected_focus","hovered","hovered_selected","hovered_selected_focus"]:
		list.add_theme_stylebox_override(state,JHRailEditorKit.flat_style(Color(0.75,0.87,1,0.18),Color(0.76,0.9,1,0.38),8,6,4))
	list.add_theme_color_override("font_color",JHRailEditorKit.COL_TEXT)
	list.add_theme_font_override("font",fonts.ui)
	list.add_theme_font_size_override("font_size",14)
	list.add_theme_constant_override("v_separation",10)
	stack.add_child(list)
	var confirm := JHRailEditorKit.GlassIconButton.new()
	confirm.configure("加入树组" if adding else "使用此树种","",0,34,JHRailEditorKit.LOOK_BTN_PRIMARY,fonts,13)
	confirm.custom_minimum_size.y = 32
	stack.add_child(confirm)
	var preview := func(index: int):
		var item: Dictionary = list.get_item_metadata(index)
		model.mesh = item.def.get("_mesh") as Mesh
		if model.mesh == null and item.def.get("builder") is Callable:
			var build: Callable = item.def.builder
			if build.is_valid():
				model.mesh = build.call() as Mesh
				if model.mesh != null:
					item.def["_mesh"] = model.mesh
		caption.text = item.display
		confirm.disabled = model.mesh == null
		if model.mesh != null:
			var box := model.mesh.get_aabb()
			var center := box.get_center()
			camera.size = maxf(0.2,box.size.length()*1.08)
			camera.position = center + Vector3(0.38,0.13,1)*camera.size*1.5
			camera.look_at(center)
		else:
			caption.text = "暂无可用模型"
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var populate := func(query: String):
		list.clear()
		var term := query.strip_edges().to_lower()
		var selected := 0
		for entry in entries:
			if excluded.has(entry.id) or (not term.is_empty() and not String(entry.search).contains(term)):
				continue
			var index := list.add_item(entry.display)
			list.set_item_metadata(index,entry)
			if entry.id == current:
				selected = index
		if list.item_count == 0:
			confirm.disabled = true
			model.mesh = null
			view.render_target_update_mode = SubViewport.UPDATE_ONCE
			caption.text = "没有匹配的树种" if not term.is_empty() else ("没有可添加的树种" if adding else "树种目录为空")
			return
		list.select(selected)
		list.ensure_current_is_visible()
		preview.call(selected)
	list.item_selected.connect(preview)
	search.text_changed.connect(populate)
	confirm.pressed.connect(func():
		var selected := list.get_selected_items()
		if selected.is_empty():
			return
		var id := String(list.get_item_metadata(selected[0]).id)
		if adding:
			_on_veg_member_add(group_id,id)
		else:
			_on_veg_tree_species(id)
	)
	populate.call("")

var markers: Control
var rail_tool := "move"
var _drag_point := -1
var _drag_world := Vector2.ZERO
var _drag_origin := Vector2.ZERO

func _marker_position(cam: Camera3D, p: Vector2) -> Vector2:
	var world := Vector3(p.x,TrackPath.BASE_Y+0.45,p.y)
	if cam.is_position_behind(world):
		return Vector2(-999,-999)
	return cam.unproject_position(world)

func _draw_endpoints() -> void:
	if not open_state or active_tab != "railway" or main_ref == null or main_ref.get("cam_rig")==null:
		return
	var cam: Camera3D = main_ref.cam_rig.cam
	if cam == null:
		return
	var points := doc.control_points.duplicate()
	if _drag_point >= 0 and _drag_point < points.size():
		points[_drag_point] = _drag_world
		for i in range(_drag_point-2,_drag_point+2):
			if doc.route_id=="qingling" and (i<0 or i>=points.size()-1):
				continue
			var spline := Curve3D.new()
			for j in [i,i+1]:
				var p: Vector2 = points[posmod(j,points.size())]
				var prev: Vector2 = points[posmod(j-1,points.size())]
				var nxt: Vector2 = points[posmod(j+1,points.size())]
				if doc.route_id=="qingling":
					if j==0: prev = 2*p-nxt
					if j==points.size()-1: nxt = 2*p-prev
				var tan2 := (nxt-prev)/6.0
				var handle := Vector3(tan2.x,0,tan2.y)
				spline.add_point(Vector3(p.x,TrackPath.BASE_Y+0.15,p.y),-handle,handle)
			for n in 20:
				var a := spline.sample(0,n/20.0)
				var b := spline.sample(0,(n+1)/20.0)
				if not cam.is_position_behind(a) and not cam.is_position_behind(b):
					markers.draw_line(cam.unproject_position(a),cam.unproject_position(b),Color(0.2,1,0.52,0.82),3,true)
	for i in points.size():
		var tip := _marker_position(cam,points[i])
		if not root.get_rect().has_point(tip) or tip.x < column.size.x:
			continue
		var scale_factor := 1.25 if i==selected_point else 1.0
		for k in [1.55,1.25,1.0]:
			var w := float(k)*scale_factor
			var poly := PackedVector2Array([tip+Vector2(-11,-19)*w,tip+Vector2(11,-19)*w,tip])
			markers.draw_colored_polygon(poly,Color(0.12,1.0,0.38,0.69 if k==1.0 else 0.10))
			if k==1.0:
				poly.append(tip)
				markers.draw_polyline(poly,Color(0.72,1.0,0.8,0.96),1.4,true)

func rail_input(event: InputEventMouse,cam: Camera3D) -> bool:
	if event is InputEventMouseMotion and _drag_point<0:
		return false
	if event is InputEventMouseButton and event.button_index!=MOUSE_BUTTON_RIGHT:
		return false
	var pos := event.position
	var ray_pos := pos+_drag_origin if _drag_point>=0 else pos
	var hit = Plane(Vector3.UP,TrackPath.BASE_Y+0.45).intersects_ray(cam.project_ray_origin(ray_pos),cam.project_ray_normal(ray_pos))
	if event is InputEventMouseButton and event.pressed:
		var nearest := -1
		var best := 21.0
		for i in doc.control_points.size():
			var dist := pos.distance_to(_marker_position(cam,doc.control_points[i])+Vector2(0,-10))
			if dist<best:
				best = dist
				nearest = i
		if rail_tool=="add":
			if hit==null or doc.control_points.size()>=72:
				_set_status("请在地面落点，线路最多 72 个端点")
				return true
			var point := Vector2(hit.x,hit.z)
			var segment := -1
			best = INF
			var count := doc.control_points.size()
			for i in range(count-1 if doc.route_id=="qingling" else count):
				var a := doc.control_points[i]
				var b := doc.control_points[(i+1)%count]
				var dist := point.distance_to(Geometry2D.get_closest_point_to_segment(point,a,b))
				if dist < best:
					best = dist
					segment = i
			if segment<0 or maxf(absf(point.x),absf(point.y))>440:
				return true
			for p in doc.control_points:
				if p.distance_to(point)<1.0:
					return true
			selected_point = doc.add_point_after(segment)
			doc.move_point(selected_point,point.x,point.y)
			_commit_endpoint()
		elif nearest>=0:
			selected_point = nearest
			if rail_tool=="delete":
				if doc.control_points.size()<=8:
					_set_status("线路至少保留 8 个端点")
					return true
				selected_point = doc.remove_point(nearest)
				_commit_endpoint()
			else:
				_drag_origin = _marker_position(cam,doc.control_points[nearest])-pos
				_drag_point = nearest
				_drag_world = doc.control_points[nearest]
		return true
	if _drag_point>=0:
		if hit!=null:
			_drag_world = (Vector2(hit.x,hit.z)).clamp(Vector2(-440,-440),Vector2(440,440))
		if event is InputEventMouseButton and not event.pressed:
			var idx := _drag_point
			_drag_point = -1
			if doc.control_points[idx].is_equal_approx(_drag_world):
				return true
			for p in doc.control_points:
				if p != doc.control_points[idx] and p.distance_to(_drag_world)<1.0:
					return true
			doc.move_point(idx,_drag_world.x,_drag_world.y)
			_commit_endpoint()
	return true

func _commit_endpoint() -> void:
	plan.set_points(doc.control_points,selected_point)
	_update_plan_stats()
	_preview_route(true)
	_set_status("已更新端点 P%d" % (selected_point+1))
