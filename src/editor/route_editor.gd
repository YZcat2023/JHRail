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
	"railway": "平面线形、控制点、限速与轨道/接触网间距。拖动白色手柄调整线形，松手即重铺线路。",
	"ground": "选择具体地表类型，并调整地形起伏与轨道整平带。",
	"scenery": "按名称、别名或标签检索景物，设置每类景物的布置权重。",
	"vegetation": "草丛质量、林木密度与树种权重。",
	"signal": "自动闭塞分区数量与首架信号机偏移。",
	"water": "挖坑 / 抬升 / 湖泊 / 河流起点终点；水位、浑浊度、流速与风浪实时联动。",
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

# --- 水系三维预览（常驻，跨面板重建复用） ---
var water_view: SubViewportContainer
var water_sub: SubViewport
var water_world_env: WorldEnvironment
var water_sun: DirectionalLight3D
var water_cam: Camera3D
var water_terrain_mi: MeshInstance3D
var water_field: WaterField
var water_system: WaterSystem
var water_terrain_dirty := false
var water_tool := "dig"
var water_radius := 18.0
var water_depth := 2.6
var water_wind := 0.35
var water_selected_id: StringName = &""
var water_active_river_id: StringName = &""
var water_status := ""
var water_world_hint := "在画布上点击：先挖坑，再添加湖泊；或添加湖泊后再挖深。河流需依次点击起点与终点。"
var water_metrics_labels: Dictionary = {}
var _metrics_accum := 0.0
var _water_tool_buttons: Dictionary = {}
var _water_body_rows: Dictionary = {}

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
		_prepare_doc(from_doc)
	active_tab = tab_id if tab_id != "" else "railway"
	root.visible = true
	open_state = true
	set_process(true)
	_update_tabs()
	_rebuild_panel()
	_apply_water_visibility()
	if active_tab == "water":
		_ensure_water_preview()
		call_deferred("_resize_water_sub")

func close_editor() -> void:
	_close_tree_picker()
	if not open_state:
		return
	_sync_water_to_doc()
	if doc != null:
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
		var btn := Button.new()
		btn.text = "重做" if redo else "撤销"
		btn.tooltip_text = "Ctrl+Y" if redo else "Ctrl+Z"
		btn.custom_minimum_size = Vector2(68, 36)
		btn.add_theme_font_override("font", fonts.ui)
		btn.add_theme_stylebox_override("normal", JHRailEditorKit.flat_style(Color(0.1,0.12,0.15,0.86), Color(1,1,1,0.25), 14, 8, 6))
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
	if active_tab == tab_id and panel_content != null:
		return
	active_tab = tab_id
	_update_tabs()
	_rebuild_panel()
	if active_tab == "water":
		_ensure_water_preview()
		call_deferred("_resize_water_sub")

func _on_save_pressed() -> void:
	if _coordinate_error:
		_set_status("经纬度未成对或超出范围，请修正或同时留空。")
		return
	_sync_water_to_doc()
	var path := doc.save_to_disk()
	if main_ref != null and main_ref.has_method("apply_editor_route"):
		main_ref.apply_editor_route(doc, true)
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
	if active_tab == "water" and water_system != null and water_field != null:
		if water_cam != null:
			water_system.camera_world_pos = water_cam.global_position
		water_system.update(delta, water_wind, 62.0)
		_metrics_accum += delta
		if _metrics_accum >= 0.12:
			_metrics_accum = 0.0
			_refresh_water_metrics_labels()

func _detach_water_view() -> void:
	if water_view != null and is_instance_valid(water_view) and water_view.get_parent() != null:
		water_view.get_parent().remove_child(water_view)

func _rebuild_panel() -> void:
	_close_tree_picker()
	_coordinate_error = false
	if doc == null:
		return
	_detach_water_view()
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
	water_metrics_labels.clear()
	_water_tool_buttons.clear()
	_water_body_rows.clear()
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

func _make_dropdown(parent: Node, options: Array, selected_id: String, cb: Callable, width: float = 168.0) -> OptionButton:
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
	if active_tab == "vegetation":
		ob.fit_to_longest_item = false
		ob.clip_text = true
		ob.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ob.custom_minimum_size = Vector2(108, 36)
		ob.add_theme_constant_override("arrow_margin", 10)
		pop.transparent_bg = true
		pop.transparent = true
		pop.add_theme_stylebox_override("panel", JHRailEditorKit.flat_style(Color(0.115,0.13,0.15,0.98), Color(0.78,0.88,1,0.28), 10, 6, 6))
		pop.add_theme_stylebox_override("hover", JHRailEditorKit.flat_style(Color(0.65,0.82,1,0.18), Color.TRANSPARENT, 7, 6, 4))
		pop.add_theme_constant_override("v_separation", 14)
		pop.add_theme_constant_override("h_separation", 9)
		if options.size() <= 1:
			ob.disabled = true
			ob.add_theme_color_override("font_disabled_color", JHRailEditorKit.COL_MUTED)
			ob.add_theme_stylebox_override("disabled", JHRailEditorKit.flat_style(Color(1,1,1,0.04), Color(1,1,1,0.12), 10, 12, 6))
			ob.add_theme_icon_override("arrow", ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8)))
			if options.size() == 1 and ob.get_item_text(0) == "按单种":
				ob.set_item_text(0, "暂无树组 · 按单种种植")
				ob.tooltip_text = "可在下方「组编辑」中新建树组"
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
	var prow := JHRailEditorKit.make_hbox(st, 8)
	var add_btn: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	add_btn.configure("新增控制点", "add", 134, 36, JHRailEditorKit.LOOK_BTN, fonts, 12, 16)
	add_btn.pressed.connect(_on_add_point)
	prow.add_child(add_btn)
	var del_btn: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	del_btn.configure("删除选中点", "delete", 134, 36, JHRailEditorKit.LOOK_BTN, fonts, 12, 16)
	del_btn.pressed.connect(_on_remove_point)
	prow.add_child(del_btn)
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
	_set_status("线形已更新并重铺线路：%d 个控制点" % doc.control_points.size())

func _update_plan_stats() -> void:
	if stat_labels.is_empty():
		return
	_plan_temp.from_control_points(doc.control_points)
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
		if c == "tree" or c == "bush" or c == "vegetation":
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
	_ensure_water_preview()
	var stack := JHRailEditorKit.make_vbox(parent, 12)
	var left := JHRailEditorKit.make_vbox(stack, 8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var toolbar := HFlowContainer.new()
	toolbar.add_theme_constant_override("h_separation", 6)
	toolbar.add_theme_constant_override("v_separation", 6)
	left.add_child(toolbar)
	for tool in [["dig", "挖坑"], ["raise", "抬升"], ["lake", "添加湖泊"], ["river", "河流起点→终点"]]:
		var tid := String(tool[0])
		var pb := _make_pill(toolbar, String(tool[1]), water_tool == tid, func(): _on_water_tool(tid))
		_water_tool_buttons[tid] = pb
	left.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	left.add_child(water_view)
	water_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	water_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_add_slider(left, "工具半径", 8, 34, 1, water_radius, "%.0f m", func(v: float): water_radius = v)
	_add_slider(left, "深度/抬升量", 0.5, 4.0, 0.1, water_depth, "%.1f m", func(v: float): water_depth = v)
	var hint := "状态：%s" % (water_status if water_status != "" else water_world_hint)
	left.add_child(JHRailEditorKit.make_label(fonts, hint, 12, JHRailEditorKit.COL_ACCENT, false, true))

	var right := JHRailEditorKit.make_vbox(stack, 10)
	var wind_sec := _make_section(right, "风场（实时驱动水面）", "风越大浪越高，水面波光越明显；风场与天气的风速同一量纲。")
	_add_slider(wind_sec, "风速", 0.0, 100.0, 2.0, water_wind * 100.0, "%.0f%%", func(v: float): water_wind = clampf(v / 100.0, 0.0, 1.0))
	var bodies_sec := _make_section(right, "水体列表", "湖泊为静水；河流由起点→终点生成河道后才解锁流速。")
	if water_system == null or water_system.all_bodies().is_empty():
		bodies_sec.add_child(JHRailEditorKit.make_label(fonts, "还没有水体。请先在左侧挖坑，再点击「添加湖泊」。", 12, JHRailEditorKit.COL_MUTED, false, true))
	else:
		for body in water_system.all_bodies():
			var b: WaterBody = body
			var bcard := JHRailEditorKit.make_card(bodies_sec, 12.0, 8.0)
			var bv := JHRailEditorKit.make_vbox(bcard, 6)
			var bh := JHRailEditorKit.make_hbox(bv, 8)
			bh.add_child(JHRailEditorKit.make_label(fonts, "%s · %s" % [b.kind_label(), b.display_name], 14, JHRailEditorKit.COL_TEXT, true))
			bh.add_child(JHRailEditorKit.make_spacer())
			var sel_btn := _make_pill(bh, "已选中" if b.id == water_selected_id else "选中", b.id == water_selected_id, func(): _on_water_select(b.id))
			sel_btn.custom_minimum_size = Vector2(72, 28)
			var del_btn := _make_pill(bh, "删除", false, func(): _on_water_delete(b.id))
			del_btn.custom_minimum_size = Vector2(60, 28)
			_water_body_rows[b.id] = bcard
			var lv_min := b.level_min_m
			var lv_max := maxf(b.level_max_m, lv_min + 0.05)
			var lv_sl: JHRailEditorKit.GlassSlider = JHRailEditorKit.GlassSlider.new(lv_min, lv_max, 0.05, b.water_level_m)
			var lv_l := JHRailEditorKit.make_label(fonts, "%.2f m" % b.water_level_m, 12, JHRailEditorKit.COL_TEXT, true, false, true)
			_slider_row(bv, "水位", lv_sl, lv_l)
			lv_sl.value_changed.connect(func(v: float):
				lv_l.text = "%.2f m" % v
				_on_water_level_changed(b.id, v)
			)
			var tb_sl: JHRailEditorKit.GlassSlider = JHRailEditorKit.GlassSlider.new(0.0, 1.0, 0.02, b.turbidity)
			var tb_l := JHRailEditorKit.make_label(fonts, "%d%%" % int(round(b.turbidity * 100.0)), 12, JHRailEditorKit.COL_TEXT, true, false, true)
			_slider_row(bv, "浑浊度", tb_sl, tb_l)
			tb_sl.value_changed.connect(func(v: float):
				tb_l.text = "%d%%" % int(round(v * 100.0))
				_on_water_turbidity_changed(b.id, v)
			)
			if b is WaterRiver:
				var rv := b as WaterRiver
				var unlocked := rv.is_flow_unlocked()
				var fl_sl: JHRailEditorKit.GlassSlider = JHRailEditorKit.GlassSlider.new(0.0, 8.0, 0.1, rv.flow_speed_mps() if unlocked else 0.0)
				fl_sl.set_enabled(unlocked)
				var fl_l := JHRailEditorKit.make_label(fonts, "%.1f m/s" % rv.flow_speed_mps() if unlocked else "锁定", 12, JHRailEditorKit.COL_TEXT if unlocked else JHRailEditorKit.COL_FAINT, true, false, true)
				_slider_row(bv, "流速", fl_sl, fl_l)
				if unlocked:
					fl_sl.value_changed.connect(func(v: float):
						fl_l.text = "%.1f m/s" % v
						_on_water_flow_changed(b.id, v)
					)
				var fh := rv.flow_unlock_hint()
				if unlocked:
					fh = "起点 (%.0f, %.0f) → 终点 (%.0f, %.0f) · 河长 %.0f m · 流速已解锁" % [rv.start_xz.x, rv.start_xz.y, rv.end_xz.x, rv.end_xz.y, rv.path_length]
				else:
					fh = "流速锁定：%s；请用「河流起点→终点」在画布依次点击起点和终点。" % fh
				bv.add_child(JHRailEditorKit.make_label(fonts, fh, 11, JHRailEditorKit.COL_GOOD if unlocked else JHRailEditorKit.COL_WARN, false, true))
	var msec := _make_section(right, "实时水面指标", "随风速、流速、水位与浑浊度实时刷新；流速会同时影响浪高与拍岸速度/幅度/频率。")
	if water_selected_id == &"" or water_system == null or water_system.find_body(water_selected_id) == null:
		msec.add_child(JHRailEditorKit.make_label(fonts, "选中一个水体查看指标。", 12, JHRailEditorKit.COL_MUTED))
	else:
		for item in [["wave", "浪高"], ["bank_speed", "拍岸速度"], ["bank_hz", "拍岸频率"], ["bank_amp", "拍岸幅度"], ["sparkle", "波光强度"], ["flow", "当前流速"]]:
			var mh := JHRailEditorKit.make_hbox(msec, 8)
			var cap := JHRailEditorKit.make_label(fonts, String(item[1]), 12, JHRailEditorKit.COL_MUTED)
			cap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			mh.add_child(cap)
			var val := JHRailEditorKit.make_label(fonts, "—", 13, JHRailEditorKit.COL_TEXT, true, false, true)
			mh.add_child(val)
			water_metrics_labels[String(item[0])] = val
		_refresh_water_metrics_labels()

func _ensure_water_preview() -> void:
	if water_view != null and is_instance_valid(water_view):
		return
	water_view = SubViewportContainer.new()
	water_view.name = "WaterView"
	water_view.custom_minimum_size = Vector2(0, 220)
	water_view.stretch = true
	water_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	water_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	water_view.mouse_filter = Control.MOUSE_FILTER_STOP
	water_view.mouse_default_cursor_shape = Control.CURSOR_CROSS
	water_view.gui_input.connect(_on_water_view_input)
	water_view.resized.connect(_resize_water_sub)
	water_sub = SubViewport.new()
	water_sub.name = "WaterSubViewport"
	water_sub.own_world_3d = true
	water_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	water_sub.msaa_3d = Viewport.MSAA_2X
	water_sub.size = Vector2i(660, 430)
	water_view.add_child(water_sub)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.085, 0.12, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.70, 0.80, 0.92, 1.0)
	env.ambient_light_energy = 0.42
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	water_world_env = WorldEnvironment.new()
	water_world_env.environment = env
	water_sub.add_child(water_world_env)
	water_sun = DirectionalLight3D.new()
	water_sun.light_color = Color(1.0, 0.92, 0.80)
	water_sun.light_energy = 1.05
	water_sun.rotation_degrees = Vector3(-48.0, -32.0, 0.0)
	water_sun.shadow_enabled = true
	water_sub.add_child(water_sun)

	water_cam = Camera3D.new()
	water_cam.fov = 50.0
	water_sub.add_child(water_cam)
	water_cam.look_at_from_position(Vector3(0.0, 62.0, 92.0), Vector3(0.0, 0.0, -2.0), Vector3.UP)
	water_cam.current = true

	water_terrain_mi = MeshInstance3D.new()
	water_terrain_mi.name = "WaterTerrain"
	water_sub.add_child(water_terrain_mi)
	water_field = WaterField.new()
	water_field.build_default()
	_load_water_doc_to_preview()
	water_system = WaterSystem.new()
	water_system.name = "WaterSystemPreview"
	water_system.gust_enabled = true
	water_sub.add_child(water_system)
	water_system.setup(water_field)
	_apply_water_doc_bodies()
	_rebuild_water_terrain_mesh()
	water_system.update(0.016, water_wind, 62.0)
	water_system.set_weather_look(Vector3(-0.35, 0.55, 0.76).normalized(), Color(1.0, 0.90, 0.76), 0.95)

func _load_water_doc_to_preview() -> void:
	water_field.build_default()
	var digs: Array = doc.water.get("dig", [])
	for d in digs:
		if d is Dictionary:
			var dd: Dictionary = d
			var c := Vector2(float(dd.get("x", 0.0)), float(dd.get("z", 0.0)))
			water_field.dig_at(c, float(dd.get("r", 18.0)), float(dd.get("delta", -2.6)))

func _apply_water_doc_bodies() -> void:
	var bodies: Array = doc.water.get("bodies", [])
	for raw in bodies:
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var kind := String(d.get("kind", "lake"))
		if kind == "lake":
			var c: Array = d.get("center", [0.0, 0.0])
			if c.size() < 2:
				continue
			var lake := water_system.create_lake_from_basin(Vector2(float(c[0]), float(c[1])), 0.68, clampf(float(d.get("basin_radius_m", 18.0)) * 1.2, 12.0, 34.0))
			if lake != null:
				lake.apply_dict(d)
				water_system.set_water_level(lake.id, float(d.get("water_level_m", lake.water_level_m)))
				water_system.set_turbidity(lake.id, float(d.get("turbidity", lake.turbidity)))
		elif kind == "river":
			var river := water_system.add_river(String(d.get("name", "")))
			if river == null:
				continue
			river.apply_dict(d)
			if bool(d.get("has_start", false)) and bool(d.get("has_end", false)):
				var res := water_system.build_river_channel(river)
				var d2: Dictionary = d
				if bool(res.get("ok", false)):
					water_system.set_turbidity(river.id, float(d2.get("turbidity", river.turbidity)))
					water_system.set_water_level(river.id, float(d2.get("water_level_m", river.water_level_m)))
					var fs := float(d2.get("flow_speed_mps", 0.0))
					if fs > 0.0:
						water_system.set_flow_speed(river.id, fs)
	water_system.refresh_after_terrain_edit()

func _resize_water_sub() -> void:
	# SubViewportContainer 开启 stretch 后自动把 SubViewport 尺寸同步为容器尺寸，
	# 这里不再手动改 water_sub.size（否则 Godot 会告警且被容器覆盖）。
	if water_view == null or water_sub == null or not is_instance_valid(water_view):
		return
	if water_view.size.x >= 1.0 and water_view.size.y >= 1.0 and water_sub.size == Vector2i.ZERO:
		water_sub.size = Vector2i(int(water_view.size.x), int(water_view.size.y))

func _rebuild_water_terrain_mesh() -> void:
	if water_field == null or water_terrain_mi == null:
		return
	var n := 55
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var indices := PackedInt32Array()
	verts.resize(n * n)
	norms.resize(n * n)
	cols.resize(n * n)
	var base_spec := TerrainField.surface_spec(String(doc.ground.get("surface_type", "meadow")))
	var base_col := Color(float(base_spec["color"][0]), float(base_spec["color"][1]), float(base_spec["color"][2]))
	for iz in n:
		var tz := float(iz) / float(n - 1) * 2.0 - 1.0
		var z := tz * WaterField.WORLD_HALF
		for ix in n:
			var tx := float(ix) / float(n - 1) * 2.0 - 1.0
			var x := tx * WaterField.WORLD_HALF
			var k := iz * n + ix
			var h := water_field.height_at(x, z)
			verts[k] = Vector3(x, h, z)
			norms[k] = water_field.normal_at(x, z, 1.2)
			var c := base_col.darkened(0.36).lerp(base_col.darkened(0.18), clampf(h * 0.5 + 0.5, 0.0, 1.0))
			if h < -0.35:
				c = c.lerp(Color(0.15, 0.13, 0.11), 0.42)
			cols[k] = c
	for iz in n - 1:
		for ix in n - 1:
			var a := iz * n + ix
			var b := a + 1
			var c2 := a + n
			var d := c2 + 1
			indices.append_array(PackedInt32Array([a, b, c2, b, d, c2]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.metallic_specular = 0.12
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	water_terrain_mi.mesh = mesh
	water_terrain_mi.material_override = mat

func _apply_water_visibility() -> void:
	if water_view != null and is_instance_valid(water_view):
		water_view.visible = active_tab == "water"

func _on_water_tool(tool_id: String) -> void:
	water_tool = tool_id
	if tool_id == "river":
		var river := water_system.find_river(water_active_river_id) if water_system != null else null
		if river == null:
			river = water_system.add_river()
		water_active_river_id = river.id
		water_selected_id = river.id
		water_status = "河流工具：在画布上依次点击「起点」和「终点」（至少相距 14 m），生成河道后流速自动解锁。"
	else:
		var tnames := {"dig": "挖坑", "raise": "抬升", "lake": "添加湖泊"}
		water_status = "当前工具：%s；在画布上点击以应用（半径 %.0f m，深度 %.1f m）。" % [String(tnames.get(tool_id, tool_id)), water_radius, water_depth]
	_sync_water_to_doc()
	_rebuild_panel()

func _on_water_view_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_handle_water_click(_water_screen_to_world(mb.position))
			get_viewport().set_input_as_handled()

func _water_screen_to_world(local_pos: Vector2) -> Vector2:
	if water_cam == null:
		return Vector2.ZERO
	_resize_water_sub()
	var p := Vector2(local_pos.x * float(water_sub.size.x) / maxf(water_view.size.x, 1.0), local_pos.y * float(water_sub.size.y) / maxf(water_view.size.y, 1.0))
	var origin := water_cam.project_ray_origin(p)
	var dir := water_cam.project_ray_normal(p)
	if absf(dir.y) < 0.0001:
		return Vector2.ZERO
	var t := -origin.y / dir.y
	var hit := origin + dir * t
	return Vector2(hit.x, hit.z)

func _handle_water_click(wxz: Vector2) -> void:
	if water_field == null or water_system == null:
		return
	if not water_field.in_bounds(wxz.x, wxz.y, 5.0):
		water_status = "点击位置超出水系地形范围（180 m × 180 m）。"
		_rebuild_panel()
		return
	match water_tool:
		"dig", "raise":
			var delta := -water_depth if water_tool == "dig" else water_depth
			var changed := water_field.dig_at(wxz, water_radius, delta)
			if changed > 0:
				var digs: Array = doc.water.get("dig", [])
				digs.append({"x": wxz.x, "z": wxz.y, "r": water_radius, "delta": delta})
				doc.water["dig"] = digs
				water_field.rebuild_texture()
				water_system.refresh_after_terrain_edit()
				_rebuild_water_terrain_mesh()
				water_status = "%s完成：(%+.0f, %+.0f) m，%.0f m 半径，%+.1f m；地形已刷新。" % ["挖坑" if water_tool == "dig" else "抬升", wxz.x, wxz.y, water_radius, delta]
			else:
				water_status = "此处无法修改地形（太靠近边界或该处没有变化）。"
		"lake":
			var lake := water_system.create_lake_from_basin(wxz, 0.68, clampf(water_radius * 1.25, 12.0, 34.0))
			if lake != null:
				water_selected_id = lake.id
				water_status = "已添加 %s（水位域 %.1f m）；可调整水位与浑浊度。" % [lake.display_name, lake.level_max_m - lake.level_min_m]
			else:
				water_status = "无法在此蓄水：%s。请先用「挖坑」工具下挖后再添加湖泊。" % water_system.last_error
		"river":
			var river := water_system.find_river(water_active_river_id)
			if river == null:
				river = water_system.add_river()
				water_active_river_id = river.id
			if not river.has_start:
				water_system.set_river_start(river, wxz)
				water_status = "已设起点 (%.0f, %.0f)；请在画布上点击终点。" % [wxz.x, wxz.y]
			elif not river.has_end:
				water_system.set_river_end(river, wxz)
				var res := water_system.build_river_channel(river)
				if bool(res.get("ok", false)):
					water_selected_id = river.id
					_rebuild_water_terrain_mesh()
					water_status = "河道已生成：长 %.0f m，流速已解锁；拖动流速滑杆查看浪高与拍岸变化。" % float(res.get("length_m", 0.0))
				else:
					water_active_river_id = river.id
					var rr := water_system.find_river(river.id)
					rr.clear_channel(false)
					water_status = "河道生成失败：%s。请重新点击终点。" % String(res.get("reason", "未知原因"))
			else:
				river.clear_channel(true)
				water_system.set_river_start(river, wxz)
				water_status = "已开始新河道：起点 (%.0f, %.0f)，请点击终点。" % [wxz.x, wxz.y]
	_sync_water_to_doc()
	_rebuild_panel()

func _on_water_select(id: StringName) -> void:
	water_selected_id = id
	_rebuild_panel()

func _on_water_delete(id: StringName) -> void:
	if water_system != null:
		water_system.remove_body(id)
		if water_selected_id == id:
			water_selected_id = &""
		if water_active_river_id == id:
			water_active_river_id = &""
	water_status = "已删除水体"
	_sync_water_to_doc()
	_rebuild_panel()

func _on_water_level_changed(id: StringName, v: float) -> void:
	if water_system != null and water_system.set_water_level(id, v):
		_sync_water_to_doc()

func _on_water_turbidity_changed(id: StringName, v: float) -> void:
	if water_system != null and water_system.set_turbidity(id, v):
		_sync_water_to_doc()

func _on_water_flow_changed(id: StringName, v: float) -> void:
	if water_system != null and water_system.set_flow_speed(id, v):
		_sync_water_to_doc()
		water_status = "流速 %.1f m/s → 浪高与拍岸指标已同步更新。" % v

func _sync_water_to_doc() -> void:
	if doc == null or water_system == null:
		return
	var out: Array = []
	for b in water_system.all_bodies():
		out.append(b.to_dict())
	doc.water["bodies"] = out
	doc.water["version"] = int(doc.water.get("version", 0)) + 1

func _refresh_water_metrics_labels() -> void:
	if water_metrics_labels.is_empty() or water_system == null:
		return
	var m := water_system.get_metrics(water_selected_id)
	if m.is_empty():
		return
	if water_metrics_labels.has("wave"):
		(water_metrics_labels["wave"] as Label).text = "%.3f m" % float(m.get("wave_height_m", 0.0))
	if water_metrics_labels.has("bank_speed"):
		(water_metrics_labels["bank_speed"] as Label).text = "%.2f m/s" % float(m.get("bank_impact_speed_mps", 0.0))
	if water_metrics_labels.has("bank_hz"):
		(water_metrics_labels["bank_hz"] as Label).text = "%.2f Hz" % float(m.get("bank_impact_hz", 0.0))
	if water_metrics_labels.has("bank_amp"):
		(water_metrics_labels["bank_amp"] as Label).text = "%.3f m" % float(m.get("bank_amplitude_m", 0.0))
	if water_metrics_labels.has("sparkle"):
		(water_metrics_labels["sparkle"] as Label).text = "%.0f%%" % (float(m.get("sparkle", 0.0)) * 100.0)
	if water_metrics_labels.has("flow"):
		(water_metrics_labels["flow"] as Label).text = "%.1f m/s" % float(m.get("flow_speed_mps", 0.0))

# ---------------------------------------------------------------- 7. 环境基线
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
	tree_picker = PanelContainer.new()
	root.add_child(tree_picker)
	tree_picker.add_theme_stylebox_override("panel", JHRailEditorKit.flat_style(Color(0.071,0.09,0.105,0.97),Color(0.8,0.9,1,0.3),16,12,10))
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
	var close := Button.new()
	close.text = "关闭"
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
	list.add_theme_font_override("font",fonts.ui)
	list.add_theme_font_size_override("font_size",14)
	list.add_theme_constant_override("v_separation",10)
	stack.add_child(list)
	var confirm := Button.new()
	confirm.text = "加入树组" if adding else "使用此树种"
	confirm.custom_minimum_size.y = 32
	stack.add_child(confirm)
	var preview := func(index: int):
		var item: Dictionary = list.get_item_metadata(index)
		model.mesh = item.def.get("_mesh") as Mesh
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
		var selected := 0
		for entry in entries:
			if excluded.has(entry.id) or not String(entry.search).contains(query.strip_edges().to_lower()):
				continue
			var index := list.add_item(entry.display)
			list.set_item_metadata(index,entry)
			if entry.id == current:
				selected = index
		if list.item_count == 0:
			confirm.disabled = true
			model.mesh = null
			view.render_target_update_mode = SubViewport.UPDATE_ONCE
			caption.text = "没有匹配的树种"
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
