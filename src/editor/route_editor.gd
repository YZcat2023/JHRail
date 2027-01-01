class_name JHRailRouteEditor
extends CanvasLayer
## 线路编辑器：顶部更重磨砂 liquid_glass 书签 + 分类弹出面板。
## 直接编辑铁路、地表（具体类型）、景物（带搜索）、绿植、信号、水系、环境基线；不暴露 seed/随机，支持静态车辆。

signal closed
signal route_applied(doc)

const TABS := [
	{"id": "railway", "name": "铁路", "icon": "railway"},
	{"id": "ground", "name": "地表", "icon": "ground"},
	{"id": "scenery", "name": "景物", "icon": "scenery"},
	{"id": "vegetation", "name": "绿植", "icon": "vegetation"},
	{"id": "signal", "name": "信号", "icon": "signal"},
	{"id": "water", "name": "水系", "icon": "water"},
	{"id": "vehicles", "name": "车辆", "icon": "fleet"},
	{"id": "environment", "name": "环境", "icon": "environment"},
]
const TAB_SUBTITLES := {
	"railway": "绿色三角为线路端点。右键单击空地新建端头（触屏双击等同右键单击），左键移动或环顾。",
	"ground": "选择具体地表类型，并调整地形起伏与轨道整平带。",
	"scenery": "按名称、别名或标签检索景物，设置每类景物的布置权重。",
	"vegetation": "草丛质量、林木密度与树种权重。",
	"signal": "设置铁路信号机",
	"water": "在三维场景中右键拖动画水，选择已有水体可调整参数。",
	"vehicles": "右键点击轨道放车（触屏双击），靠近车端自动吸附。移动模式先点车再点目标。反向与删除按「作用对象」作用于单辆或整编组。",

	"environment": "线路地区与月份决定季节，时刻、气温、天气和风可独立设置。",
}
const CATEGORY_NAMES := {
	"": "全部", "building": "建筑", "rock": "岩石", "near": "近轨杂物", "prop": "近轨杂物",
	"tree": "乔木", "shrub": "灌木", "grass":"草本", "bush": "灌木", "custom": "自定义",
}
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


var _ground_dirty := false
var _ground_last_ms := 0
var _ground_change_ms := 0
var _scenery_dirty := false
var _scenery_last_ms := 0
var _scenery_change_ms := 0
var _train_preview_change_ms := 0
var _active_slider_drags := 0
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
	_build_shell()
	root.visible = false
	if is_instance_valid(_marker_root): _marker_root.hide()
	if is_instance_valid(_vehicle_marker): _vehicle_marker.hide()
	_reset_rail_selection()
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
		_saved_state = doc.to_dict().duplicate(true)
		_save_as.visible = doc.route_id == "blank"
		_coordinate_error = false
		selected_point = 0
		_picked_car = -1
		if main_ref!=null and main_ref.has_method("_ensure_vegetation_systems") and main_ref._ensure_vegetation_systems():
			main_ref.vegetation_brush.watch_document(doc)
	active_tab = tab_id if tab_id != "" else "railway"
	root.visible = true
	open_state = true
	set_process(true)
	_update_tabs()
	_rebuild_panel()

func close_editor() -> void:
	cancel_vehicle_drag()
	_drag_point = -1
	_close_tree_picker()
	if not open_state:
		return
	if doc != null:
		if main_ref != null and main_ref.has_method("_finish_brush_stroke"):
			main_ref._finish_brush_stroke()
		if _coordinate_error or (doc.route_id == "blank" and doc.storage_id.is_empty()) or doc.to_dict() != _saved_state:
			_confirm_exit()
			return
	_finish_close()

var _saved_state: Dictionary
var _exit_modal: JHRailAppModal

func _confirm_exit() -> void:
	if _exit_modal != null and is_instance_valid(_exit_modal) and _exit_modal.is_open():
		return
	var modal := JHRailAppModal.open(root, "返回线路列表", 560.0)
	_exit_modal = modal
	if modal == null:
		return
	modal.add_text("是否保存「%s」？" % doc.name)
	modal.add_buttons([
		{"text": "继续编辑", "callback": modal.close},
		{"text": "不保存", "callback": func():
			modal.close()
			var restored := JHRailRouteDoc.from_dict(_saved_state.duplicate(true))
			restored.storage_id = doc.storage_id
			if main_ref != null and main_ref.has_method("restore_editor_state"):
				if not main_ref.restore_editor_state(restored):
					_set_status("未能恢复线路，已保留当前编辑。")
					return
			doc = restored
			_finish_close()},
		{"text": "保存", "primary": true, "callback": func():
			modal.close()
			if _coordinate_error:
				_set_status("请修正经纬度后再保存。")
			elif doc.route_id == "blank" and doc.storage_id.is_empty():
				_prompt_save_as.call_deferred(true)
			elif doc.save_to_disk().is_empty():
				_set_status("保存失败，未退出编辑。")
			else:
				_finish_close()},
	])

func _finish_close() -> void:
	if main_ref != null and main_ref.has_method("set_current_route_doc"):
		main_ref.set_current_route_doc(doc)
	root.visible = false
	if is_instance_valid(_marker_root): _marker_root.hide()
	_reset_rail_selection()
	open_state = false
	if is_instance_valid(_flow_root):
		_flow_root.hide()
	if is_instance_valid(_vehicle_marker):
		_vehicle_marker.hide()
	set_process(false)
	closed.emit()

func _prepare_doc(from_doc: JHRailRouteDoc) -> void:
	if from_doc != null:
		doc = from_doc
		return
	if main_ref != null and main_ref.has_method("get_or_create_route_doc"):
		doc = main_ref.get_or_create_route_doc()
		return
	var rid := JHCatalog.DEFAULT_ROUTE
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

	# 底色和侧栏共用同一宽度；切换书签时不能由内容反向撑宽。
	backdrop = ColorRect.new()
	backdrop.name = "RouteEditorColumnTint"
	backdrop.color = Color(0.012, 0.020, 0.034, 0.34)
	backdrop.anchor_left = 0.0
	backdrop.anchor_right = 0.0
	backdrop.anchor_top = 0.0
	backdrop.anchor_bottom = 1.0
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(backdrop)

	var margin := MarginContainer.new()
	column = margin
	margin.name = "RouteEditorColumn"
	margin.anchor_left = 0.0
	margin.anchor_right = 0.0
	margin.anchor_top = 0.0
	margin.anchor_bottom = 1.0
	margin.offset_left = 0.0
	margin.offset_top = 0.0
	margin.offset_right = 0.0
	margin.offset_bottom = 0.0
	margin.grow_horizontal = Control.GROW_DIRECTION_END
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
	history.offset_left = -262
	history.offset_right = -14
	history.offset_top = 14
	history.offset_bottom = 50
	history.name = "StrokeHistory"
	history.add_theme_constant_override("separation", 8)
	preload("res://src/editor/ai_studio.gd").install(self, history, true)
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
	var brand := JHRailEditorKit.make_hbox(top, 7, true)
	brand.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand.add_child(JHRailEditorKit.make_icon("route", 22))
	var brand_v := JHRailEditorKit.make_vbox(brand, 0)
	brand_v.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	brand_v.add_child(JHRailEditorKit.make_label(fonts, "线路编辑", 16, JHRailEditorKit.COL_TEXT, true))
	brand_v.add_child(JHRailEditorKit.make_label(fonts, "JHRail · LINE WORKSHOP", 9, JHRailEditorKit.COL_FAINT, false, false, true))
	var actions := JHRailEditorKit.make_hbox(top, 6)
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var save_btn: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	save_btn.configure("保存", "save", 66, 34, JHRailEditorKit.LOOK_BTN_PRIMARY, fonts, 12, 16)
	save_btn.pressed.connect(_on_save_pressed)
	actions.add_child(save_btn)
	_save_as.configure("另存为", "save", 78, 34, JHRailEditorKit.LOOK_BTN, fonts, 12, 16)
	_save_as.pressed.connect(_prompt_save_as.bind(false))
	actions.add_child(_save_as)
	var back_btn: JHRailEditorKit.GlassIconButton = JHRailEditorKit.GlassIconButton.new()
	back_btn.configure("返回", "back", 66, 34, JHRailEditorKit.LOOK_BTN, fonts, 12, 16)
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
	status_label.visible = false
	ph.add_child(status_label)
	JHRailEditorKit.make_divider(panel_v)
	panel_scroll = ScrollContainer.new()
	panel_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_scroll.custom_minimum_size = Vector2(0, 300)
	JHRailEditorKit.style_scroll(panel_scroll)
	# DISABLED 会把内容最小宽度传给整列。AUTO 隔离尺寸，八页正常布局都应无需横滚。
	panel_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	panel_v.add_child(panel_scroll)
	# 玻璃滚动条宽 6，滚动容器只按轨道样式预留 4；卡片右侧再留出间隔。
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_right", 8)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_scroll.add_child(inset)
	panel_content = JHRailEditorKit.make_vbox(inset, 10)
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
	column.offset_right = w
	backdrop.offset_right = w

func _set_status(text: String) -> void:
	if status_label != null:
		status_label.text = text

func _update_tabs() -> void:
	for tid in tab_buttons.keys():
		var tb: JHRailEditorKit.EditorTab = tab_buttons[tid]
		tb.set_active(String(tid) == active_tab)

func _on_tab_pressed(tab_id: String) -> void:
	if not tab_buttons.has(tab_id):
		return
	cancel_vehicle_drag()
	_reset_rail_selection()
	_drag_point = -1
	if main_ref != null and main_ref.has_method("_finish_brush_stroke"):
		main_ref._finish_brush_stroke()
	if active_tab == tab_id and panel_content != null:
		return
	active_tab = tab_id
	_update_tabs()
	_rebuild_panel()

var _save_as := JHRailEditorKit.GlassIconButton.new()

func _prompt_save_as(exit_after: bool) -> void:
	if _coordinate_error:
		_set_status("请先修正经纬度。")
		return
	var modal := JHRailAppModal.open(root, "线路另存为", 560.0)
	if modal == null:
		return
	modal.add_text("给这条线路起个名字，保存后可从首页线路列表继续编辑。")
	var title := JHRailAppModal.line_edit("请输入线路名称", doc.name + " 副本" if not doc.storage_id.is_empty() else "", 400.0, 48)
	modal.body.add_child(title)
	modal.add_buttons([
		{"text": "继续编辑", "callback": modal.close},
		{"text": "保存", "primary": true, "callback": func():
			var name := title.text.strip_edges()
			if name == "":
				_set_status("线路名称不能为空。")
				return
			modal.close()
			if main_ref != null: main_ref._finish_brush_stroke()
			if doc.save_blank_as(name).is_empty():
				_set_status("另存失败，请检查名称和存储空间。")
				return
			if exit_after:
				_finish_close()
			else:
				_saved()},
	])
	title.text_submitted.connect(func(value: String):
		var name := value.strip_edges()
		if name == "":
			return
		modal.close()
		if main_ref != null: main_ref._finish_brush_stroke()
		if doc.save_blank_as(name).is_empty():
			_set_status("另存失败，请检查名称和存储空间。")
			return
		if exit_after:
			_finish_close()
		else:
			_saved())
	title.grab_focus.call_deferred()

func _on_save_pressed() -> void:
	if doc.route_id == "blank" and doc.storage_id.is_empty():
		_prompt_save_as(false)
		return
	if _coordinate_error:
		_set_status("经纬度未成对或超出范围，请修正或同时留空。")
		return
	if main_ref != null and main_ref.has_method("_finish_brush_stroke"):
		main_ref._finish_brush_stroke()
	if doc.save_to_disk().is_empty():
		_set_status("保存失败，请检查存储空间。")
		return
	_saved()

func _saved() -> void:
	_saved_state = doc.to_dict().duplicate(true)
	_set_status("已保存：%s" % doc.name)
	if main_ref != null and main_ref.has_method("set_current_route_doc"):
		main_ref.set_current_route_doc(doc)
	route_applied.emit(doc)

func _preview_route(rebuild_track: bool) -> void:
	if main_ref != null and main_ref.has_method("apply_editor_route"):
		main_ref.apply_editor_route(doc, rebuild_track)

func _queue_ground_preview() -> void:
	_ground_dirty = true
	_ground_change_ms = Time.get_ticks_msec()

## 线路信息改完立刻回写主场景（HUD 与首页读同一份线路信息），存档仍由保存按钮决定。
func _apply_route_identity(reason: String) -> void:
	if main_ref != null and main_ref.has_method("set_current_route_doc"):
		main_ref.set_current_route_doc(doc)
	_set_status("%s：%s（记得保存）" % [reason, doc.name])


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
	_checkpoint.call_deferred()
	_active_slider_drags = maxi(_active_slider_drags - 1, 0)
	var now := Time.get_ticks_msec()
	if _ground_dirty:
		_ground_change_ms = now
	if _scenery_dirty:
		_scenery_change_ms = now
	if _train_preview_dirty:
		_train_preview_change_ms = now

var _history_buttons: Array[Button] = []

func _restore_stroke(redo: bool) -> void:
	if main_ref == null:
		return
	var brush: VegetationBrush = main_ref.vegetation_brush
	if brush != null and brush.doc == doc and brush.restore(redo):
		var keys := brush.restored_fields
		if "control_points" in keys:
			selected_point = clampi(selected_point,0,doc.control_points.size()-1)
			_preview_route(true)
		if "ground" in keys and main_ref.field.footprint.strokes != doc.ground.coverage:
			main_ref.refresh_ground_coverage(doc)
		elif "ground" in keys or "bed_style" in keys or "sleeper_style" in keys or "mast_spacing_m" in keys or "sleeper_spacing_m" in keys:
			_preview_route(false)
			main_ref.refresh_ground_paint()
		if "rail_nodes" in keys or "rail_links" in keys or "rail_heights" in keys or "rail_datum" in keys:
			_reset_rail_selection()
			main_ref.sync_rail_links(doc)
		if "vegetation" in keys: main_ref._apply_vegetation_doc(doc,false)
		if "grass_quality" in keys: main_ref._set_grass_preset(doc.grass_quality)
		if "water" in keys: main_ref.refresh_route_water()
		if "scenery" in keys:
			var changes := brush.restored_scenery
			if "placed" in changes: main_ref.sync_props(doc)
			if "vehicles" in changes: main_ref.sync_static_vehicles(doc)
			if "prop_clear" in changes: main_ref.scenery.set_prop_clear(doc.scenery.get("prop_clear",[]))
			if changes.any(func(k): return k not in ["placed","vehicles","prop_clear"]):
				_scenery_dirty = false
				main_ref.apply_editor_scenery(doc)
		if "signal_layout" in keys: _apply_signal_layout()
		if "env" in keys or "latitude" in keys or "longitude" in keys or "climate_region" in keys: _preview_env()
		if "accessories" in keys or "rail_paint" in keys: _apply_accessories()
		if active_tab in ["railway","vegetation"]: _close_tree_picker()
		prop_index = -1
		water_selected = -1
		_rebuild_panel()

func _checkpoint() -> void:
	if not open_state or main_ref==null or _active_slider_drags>0 or not main_ref is Node: return
	var brush: VegetationBrush = main_ref.vegetation_brush
	if brush!=null and brush.doc==doc: brush.checkpoint()

func _input(event: InputEvent) -> void:
	if is_instance_valid(root) and root.has_node("BodyInfoPanel"): return
	if open_state and ((event is InputEventMouseButton and not event.pressed) or (event is InputEventScreenTouch and not event.pressed) or (event is InputEventKey and event.pressed and event.keycode==KEY_ENTER)):
		_checkpoint.call_deferred()
	if not open_state or not event is InputEventKey or not event.pressed or event.echo or not event.ctrl_pressed:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		return
	if event.keycode in [KEY_Z, KEY_Y]:
		_restore_stroke(event.keycode == KEY_Y)
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	markers.visible = active_tab == "railway" and rail_tool in ["move","delete","add"]
	if markers.visible:
		markers.queue_redraw()
	_sync_rail_markers()
	for i in _history_buttons.size():
		var brush: VegetationBrush = main_ref.get("vegetation_brush") if main_ref != null else null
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

func _rebuild_panel() -> void:
	if active_tab == "signal" or not is_instance_valid(tree_picker) or tree_picker.get_meta("owner_tab","") != active_tab:
		_close_tree_picker()
	_coordinate_error = false
	if doc == null:
		return
	for c in panel_content.get_children():
		panel_content.remove_child(c)
		c.queue_free()
	plan = null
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
		"vehicles": _build_vehicle_panel(panel_content)
		"environment": _build_environment_panel(panel_content)
	panel_scroll.set_deferred("scroll_vertical", 0)
	_sync_water_flow_markers()
	_sync_vehicle_heading_marker()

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
	var info := _make_section(stack, "线路信息", "名称、代号和标语写进线路存档，改完点右上角保存；驾驶界面与首页读同一份。")
	var name_row := JHRailEditorKit.make_hbox(info, 6)
	name_row.add_child(JHRailEditorKit.make_label(fonts, "名称", 12, JHRailEditorKit.COL_MUTED))
	var name_edit := JHRailEditorKit.make_line_edit(fonts, doc.name, 0, 13)
	name_edit.name = "RouteNameEdit"
	name_edit.max_length = 40
	name_edit.placeholder_text = "线路名称"
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(name_edit)
	var code_row := JHRailEditorKit.make_hbox(info, 6)
	code_row.add_child(JHRailEditorKit.make_label(fonts, "代号", 12, JHRailEditorKit.COL_MUTED))
	var code_edit := JHRailEditorKit.make_line_edit(fonts, doc.code, 0, 13)
	code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_edit.name = "RouteCodeEdit"
	code_edit.max_length = 16
	code_edit.placeholder_text = "留空即自建线路"
	code_row.add_child(code_edit)
	code_row.add_child(JHRailEditorKit.make_label(fonts, "年份", 12, JHRailEditorKit.COL_MUTED))
	var year_input := JHRailEditorKit.make_line_edit(fonts, doc.year, 96, 13)
	year_input.name = "RouteYearEdit"
	year_input.max_length = 12
	year_input.placeholder_text = "2000.12"
	code_row.add_child(year_input)
	var tag_row := JHRailEditorKit.make_hbox(info, 6)
	tag_row.add_child(JHRailEditorKit.make_label(fonts, "标语", 12, JHRailEditorKit.COL_MUTED))
	var tag_edit := JHRailEditorKit.make_line_edit(fonts, doc.tagline, 0, 13)
	tag_edit.name = "RouteTaglineEdit"
	tag_edit.max_length = 60
	tag_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tag_row.add_child(tag_edit)
	for field in [name_edit, code_edit, tag_edit, year_input]:
		var edit: LineEdit = field
		edit.text_submitted.connect(func(_t): edit.release_focus())
	name_edit.focus_exited.connect(func():
		var v := name_edit.text.strip_edges().substr(0, 40)
		if v == "":
			name_edit.text = doc.name
			return
		if v != doc.name:
			doc.name = v
			_apply_route_identity("线路名称已更新")
	)
	code_edit.focus_exited.connect(func():
		var before := doc.code
		doc.set_code(code_edit.text)
		code_edit.text = doc.code
		if doc.code != before:
			_apply_route_identity("线路代号已更新")
	)
	tag_edit.focus_exited.connect(func():
		var v := tag_edit.text.strip_edges().substr(0, 60)
		if v == doc.tagline:
			return
		doc.tagline = v
		_apply_route_identity("标语已更新")
	)
	year_input.focus_exited.connect(func():
		var v := year_input.text.strip_edges().substr(0, 12)
		if v == doc.year:
			return
		doc.year = v
		_apply_route_identity("年份已更新")
	)
	var tools := _make_section(stack,"端点编辑","移动模式下直接拖动绿色端点。右键单击空地创建独立端点，再单击空地自动连接一次；触屏双击等同右键单击。先点端点，再点另一个端点或空地铺轨。已有两条轨段的端点会生成道岔。")
	var flow := HFlowContainer.new()
	tools.add_child(flow)
	for pair in [["add","新增端点"],["move","移动端点"],["delete","删除端点"]]:
		var key := String(pair[0])
		_make_pill(flow,pair[1],rail_tool==key,func():
			rail_tool = key
			_reset_rail_selection()
			_rebuild_panel()
		)
	var grade := JHRailEditorKit.make_hbox(tools,6)
	grade.add_child(JHRailEditorKit.make_label(fonts,"新线轨顶标高",12,JHRailEditorKit.COL_TEXT))
	var elevation := JHRailEditorKit.make_line_edit(fonts,"" if doc.rail_datum==null else str(doc.rail_datum),105,13)
	elevation.name = "RailElevation"
	elevation.placeholder_text = "首段自动"
	grade.add_child(elevation)
	grade.add_child(JHRailEditorKit.make_label(fonts,"米",12,JHRailEditorKit.COL_MUTED))
	elevation.text_submitted.connect(func(_text): elevation.release_focus())
	elevation.focus_exited.connect(func():
		var raw := elevation.text.strip_edges()
		if raw.is_valid_float() and is_finite(raw.to_float()) and doc.rail_datum!=raw.to_float():
			doc.rail_datum = raw.to_float()
			_refresh_branches()
		elevation.text = "" if doc.rail_datum==null else str(doc.rail_datum)
	)
	tools.add_child(JHRailEditorKit.make_label(fonts,"默认以首段起点为准。修改后调整新线，接入既有线的端点保持原标高。",11,JHRailEditorKit.COL_MUTED,false,true))
	var works := _make_section(stack,"桥梁与隧道","按沿线地形与轨顶高差自动生成。点选类型在右侧查看。")
	var works_row := JHRailEditorKit.make_hbox(works,6)
	_make_pill(works_row,"桥梁",false,func(): _track_picker("bridge",[{"id":"beam","name":"混凝土梁桥"}]))
	_make_pill(works_row,"隧道",false,func(): _track_picker("tunnel",[{"id":"auto","name":"自动交替"},{"id":"masonry","name":"石砌洞门"},{"id":"concrete","name":"混凝土洞门"}]))
	_add_slider(works,"桥梁触发落差",3,25,0.5,float(doc.ground.get("bridge_drop_m",5.0)),"%.1f 米",func(v: float):
		doc.ground.bridge_drop_m = v
		_queue_ground_preview()
	)
	_add_slider(works,"隧道触发高差",7.5,14,0.25,float(doc.ground.get("tunnel_trigger_m",7.5)),"%.2f 米",func(v: float):
		doc.ground.tunnel_trigger_m = v
		_queue_ground_preview()
	)
	plan = JHRailRoutePlanCanvas.new()
	plan.fonts = fonts
	plan.route_doc = doc
	plan.custom_minimum_size = Vector2(0, 240)
	plan.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	plan.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	plan.set_points(doc.control_points, selected_point)
	plan.point_selected.connect(_on_plan_point_selected)
	plan.points_preview_changed.connect(_on_plan_preview)
	plan.edit_committed.connect(_on_plan_committed)
	stack.add_child(plan)
	var right := JHRailEditorKit.make_vbox(stack, 10)

	var tr := _make_section(right, "轨道与限速", "轨道结构间距直接影响轨枕与接触网支柱数量。")
	var speed_row := JHRailEditorKit.make_hbox(tr,6)
	_make_pill(speed_row,"全线限速",rail_tool!="speed",func():
		rail_tool = "move"
		_rebuild_panel()
	)
	_make_pill(speed_row,"限速画刷",rail_tool=="speed",func():
		rail_tool = "speed"
		_rebuild_panel()
	)
	if rail_tool=="speed":
		_add_slider(tr,"区段限速",10,160,5,paint_speed,"%.0f 千米/时",func(v: float): paint_speed = v)
		_brush_size(tr)
	else:
		_add_slider(tr,"全线限速",10,160,5,doc.speed_limit_kmh,"%.0f 千米/时",func(v: float):
			doc.speed_limit_kmh = v
			doc.rail_paint.erase("speed")
		)
	for pair in [["路基风格","bed_style",TrackBuilder.Finish.BEDS],["枕木风格","sleeper_style",TrackBuilder.Finish.TIES]]:
		var key := String(pair[1])
		var choices: Array = pair[2]
		var row := JHRailEditorKit.make_hbox(tr,6)
		row.add_child(JHRailEditorKit.make_label(fonts,pair[0],12,JHRailEditorKit.COL_MUTED))
		var title := String(pair[0])
		for option in choices:
			if option.id==doc.get(key): title = option.name
		_make_pill(row,title,false,func(): _track_picker(key,choices))
	_add_slider(tr, "轨枕间距", 0.45, 1.0, 0.05, doc.sleeper_spacing_m, "%.2f m", func(v: float): doc.sleeper_spacing_m = v; _queue_train_preview())
	_add_slider(tr, "支柱间距", 25, 90, 1, doc.mast_spacing_m, "%.0f m", func(v: float): doc.mast_spacing_m = v; _queue_train_preview())

	var acc_sec := _make_section(right, "线路附属", "沿轨道补刷或擦除。切换自动铺设不会丢失手动画过的区段。")
	for spec in JHRailRouteDoc.ACCESSORY_SPECS:
		var aid := String(spec["id"])
		var enabled := doc.accessory_enabled(aid)
		var acard := JHRailEditorKit.make_card(acc_sec, 12.0, 8.0)
		var av := JHRailEditorKit.make_vbox(acard, 6)
		var ah := JHRailEditorKit.make_hbox(av, 8)
		ah.add_child(JHRailEditorKit.make_label(fonts, String(spec["name"]), 14, JHRailEditorKit.COL_TEXT, true))
		_make_pill(ah,"自动铺设：开" if enabled else "自动铺设：关",enabled,func():
			doc.set_accessory_enabled(aid,not doc.accessory_enabled(aid))
			_apply_accessories()
			_rebuild_panel()
		)
		var mode_row := JHRailEditorKit.make_hbox(av,6)
		for erase in [false,true]:
			_make_pill(mode_row,"擦除" if erase else "补刷",rail_tool==aid and remove_span==erase,func():
				rail_tool = aid
				remove_span = erase
				_rebuild_panel()
			)
		if rail_tool==aid:
			_brush_size(av)
		var choices := _accessory_choices(aid)
		var title := String(choices[0].name)
		for option in choices:
			if option.id == _style_id(aid): title = option.name
		_make_pill(av,title,false,func(): _track_picker(aid,choices))

func _accessory_choices(aid: String) -> Array:
	var choices := []
	var names := ["自动 · 按地形与房屋密度","矮墙钢网","水泥柱钢网","水泥透空栅栏","白墙钢网","山地阶梯栅栏"] if aid=="fence" else ["单线悬挂接触网"]
	for label in names:
		choices.append({"id":str(choices.size()),"name":label})
	for entry in _catalog_entries():
		if SceneryGenerator.supports_prop(entry.def,aid):
			choices.append({"id":"prop:"+entry.id,"name":entry.display})
	return choices

func _style_id(key: String) -> String:
	if key=="bridge": return "beam"
	if key=="tunnel": return doc.ground.get("portal_kind","auto")
	if key not in ["fence","catenary"]: return str(doc.get(key))
	var state: Dictionary = doc.accessories[key]
	var id := String(state.get("model_id",""))
	return "prop:"+id if id!="" else str(state.get("style",0))

func _set_accessory_style(key: String,id: String) -> void:
	doc.accessories[key].model_id = id.trim_prefix("prop:") if id.begins_with("prop:") else ""
	doc.accessories[key].style = int(id) if id.is_valid_int() else 0

func _apply_accessories() -> void:
	_checkpoint.call_deferred()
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

func _on_plan_preview() -> void:
	doc.control_points = plan.points.duplicate()

func _on_plan_committed() -> void:
	_checkpoint.call_deferred()
	doc.control_points = plan.points.duplicate()
	_refresh_branches()
	_preview_route(true)
	_set_status("已更新线形：%d 个控制点" % doc.control_points.size())

func _on_add_point() -> void:
	selected_point = doc.add_point_after(selected_point)
	doc.control_points = doc.control_points.duplicate()
	if plan != null:
		plan.set_points(doc.control_points, selected_point)
	_preview_route(true)
	_set_status("已新增控制点 P%d" % (selected_point + 1))

func _on_remove_point() -> void:
	if doc.control_points.size() <= 8:
		_set_status("至少保留 8 个控制点")
		return
	selected_point = doc.remove_point(selected_point)
	if plan != null:
		plan.set_points(doc.control_points, selected_point)
	_preview_route(true)
	_set_status("已删除控制点，当前 %d 点" % doc.control_points.size())

# ---------------------------------------------------------------- 2. 地表
var box_mode := false
var earth_amount := {"dig":2.6,"raise":2.6}
var last_paint := "meadow"

func _area_mode(parent: Control) -> void:
	var row := JHRailEditorKit.make_hbox(parent,6)
	for box in [false,true]:
		_make_pill(row,"框选" if box else "画刷",box_mode==box,func():
			box_mode = box
			_rebuild_panel()
		)

func uses_box() -> bool:
	return box_mode and (active_tab=="ground" or (active_tab=="vegetation" and doc.vegetation_tool().mode=="keep_clear"))

func _build_ground_panel(parent: VBoxContainer) -> void:
	var row := HFlowContainer.new()
	parent.add_child(row)
	for pair in [["extend","铺地面"],["cut","擦地面"],["dig","挖坑"],["raise","抬高"],["flatten","平整"],[last_paint,"地表涂色"]]:
		var key := String(pair[0])
		_make_pill(row,pair[1],surface_tool==key,_on_ground_type_selected.bind(key))
	var sculpt: bool = surface_tool in ["dig","raise","flatten"]
	if drawing_ground():
		var brush := _make_section(parent,"铺地面" if surface_tool=="extend" else "擦地面","每格 10 × 10 米。右键拖动铺设或擦除整格，松开后生效，Ctrl+Z 撤销。")
		_area_mode(brush)
		if not box_mode:
			_add_slider(brush,"画刷直径",10,250,10,ground_radius*2,"%.0f 米",func(v: float): ground_radius = v*0.5)
		return
	if surface_tool == "flatten":
		var panel := _make_section(parent,"平整","以落笔点的地面高度为准，削高填低。框选以起始角为准。")
		_area_mode(panel)
		if not box_mode: _brush_size(panel)
		return
	var sec := _make_section(parent,("挖坑" if surface_tool=="dig" else "抬高") if sculpt else "地表涂色")
	_area_mode(sec)
	if not box_mode: _brush_size(sec)
	if sculpt:
		var key := surface_tool
		var controls := JHRailEditorKit.make_hbox(sec,8)
		controls.add_child(JHRailEditorKit.make_label(fonts,"挖坑深度" if key=="dig" else "抬高高度",13,JHRailEditorKit.COL_TEXT))
		var number := JHRailEditorKit.make_line_edit(fonts,str(earth_amount[key]),112,14)
		number.name = "EarthMetres"
		number.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
		number.select_all_on_focus = true
		controls.add_child(number)
		controls.add_child(JHRailEditorKit.make_label(fonts,"米",13,JHRailEditorKit.COL_MUTED))
		var warning := JHRailEditorKit.make_label(fonts,"请输入大于零的米数",12,JHRailEditorKit.COL_WARN)
		sec.add_child(warning)
		warning.hide()
		number.text_submitted.connect(func(_v): number.release_focus())
		number.focus_exited.connect(func():
			var value := number.text.strip_edges()
			var n := value.to_float()
			warning.visible = not value.is_valid_float() or not is_finite(n) or n<=0
			if not warning.visible: earth_amount[key] = n
			number.text = str(earth_amount[key])
		)
	else:
		var grid := GridContainer.new()
		grid.columns = 2
		sec.add_child(grid)
		for spec in TerrainField.SURFACE_TYPES:
			var sid := String(spec.id)
			var btn := Button.new()
			btn.text = spec.name
			btn.add_theme_font_override("font",fonts.ui)
			btn.custom_minimum_size = Vector2(0,66)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.expand_icon = true
			btn.add_theme_stylebox_override("normal",JHRailEditorKit.flat_style(Color(1,1,1,0.1),Color(0.85,1,1,1 if surface_tool==sid else 0.15),10,8,6))
			if main_ref!=null and main_ref.get("terrain") is Terrain:
				btn.icon = main_ref.terrain._base_texture_for(sid,main_ref.terrain.season)
			btn.pressed.connect(_on_ground_type_selected.bind(sid))
			grid.add_child(btn)
	var sec2 := _make_section(parent, "地形起伏与轨道整平")
	_add_slider(sec2, "起伏强度", 0.0, 10.0, 0.05, float(doc.ground.get("relief_strength", 1.0)), "%.2f ×", func(v: float): doc.ground["relief_strength"] = v; _queue_ground_preview())
	_add_slider(sec2, "起伏尺度", 0.35, 2.5, 0.05, float(doc.ground.get("relief_scale", 1.0)), "%.2f ×", func(v: float): doc.ground["relief_scale"] = v; _queue_ground_preview())
	_add_slider(sec2, "整平带宽度", 6, 80, 1, float(doc.ground.get("leveling_width", 22.0)), "%.0f m", func(v: float): doc.ground["leveling_width"] = v; _queue_ground_preview())

func _on_ground_type_selected(id: String) -> void:
	surface_tool = id
	if id not in ["dig","raise","flatten","extend","cut"]: last_paint = id
	_rebuild_panel()

func _brush_size(parent: Control) -> void:
	var minimum := 1.5 if active_tab=="ground" and surface_tool in ["dig","raise","flatten"] else 8.0
	_add_slider(parent,"画刷半径",minimum,40,0.5,water_radius,"%.1f 米",func(v: float): water_radius = v)

func _paint_rail(path: Array) -> void:
	var line: TrackPath = main_ref.track
	var value := paint_speed if rail_tool=="speed" else (0.0 if remove_span else 1.0)
	for v in path:
		var pos := Vector3(v[0],TrackPath.BASE_Y,v[1])
		var u := line.closest_s(pos)
		var dist := pos.distance_to(line.sample_transform(u).origin)
		if dist >= water_radius: continue
		var r := sqrt(water_radius*water_radius-dist*dist)
		doc.paint_span(rail_tool,maxf(0,u-r),minf(line.length,u+r),value)
		if line.curve.closed:
			if u-r<0: doc.paint_span(rail_tool,line.length+u-r,line.length,value)
			if u+r>line.length: doc.paint_span(rail_tool,0,u+r-line.length,value)
	if rail_tool!="speed": _apply_accessories()

func _track_picker(key: String,choices: Array) -> void:
	_close_tree_picker()
	tree_picker = JHRailEditorKit.make_glass_panel(root,JHRailEditorKit.LOOK_PANEL,12,10)
	tree_picker.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	tree_picker.offset_top = 58
	tree_picker.offset_bottom = -10
	tree_picker.offset_right = -10
	tree_picker.offset_left = -clampf(root.size.x-column.size.x-6,210,326)
	tree_picker.set_meta("owner_tab",active_tab)
	var stack := JHRailEditorKit.make_vbox(tree_picker,6)
	var header := JHRailEditorKit.make_hbox(stack,6)
	header.add_child(JHRailEditorKit.make_label(fonts,{"bed_style":"路基风格","sleeper_style":"枕木风格","fence":"围栏类型","catenary":"接触网类型","bridge":"铁路桥梁","tunnel":"铁路隧道"}[key],15,JHRailEditorKit.COL_TEXT,true))
	_make_pill(header,"关闭",false,_close_tree_picker)
	var image := TextureRect.new()
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var side := clampf(minf(root.size.y-238,-tree_picker.offset_left-38),72,288)
	image.custom_minimum_size = Vector2(side,side)
	image.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(image)
	var view := SubViewport.new()
	view.size = Vector2i(320,320)
	view.own_world_3d = true
	view.transparent_bg = true
	image.add_child(view)
	image.texture = view.get_texture()
	var cam := Camera3D.new()
	view.add_child(cam)
	cam.look_at_from_position(Vector3(3,4,3),Vector3(0,0.3,0))
	var light := DirectionalLight3D.new()
	view.add_child(light)
	light.rotation_degrees = Vector3(-50,-25,0)
	var list := ItemList.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_font_override("font",fonts.ui)
	list.add_theme_constant_override("v_separation",10)
	list.add_theme_stylebox_override("panel",JHRailEditorKit.flat_style(Color(0,0,0,0.12),Color(1,1,1,0.15),10,8,6))
	stack.add_child(list)
	var sample := TrackPath.new()
	var reach := 19 if key in ["bridge","tunnel"] else 6
	sample.from_control_points([Vector2(0,reach),Vector2.ZERO,Vector2(0,-reach)],TrackPath.BASE_Y,true)
	sample.seed_value = 0
	var preview := func(i: int):
		for child in view.get_children():
			if child is Node3D and child!=cam and child!=light:
				view.remove_child(child)
				child.queue_free()
		var opts := {"bed_style":doc.bed_style,"sleeper_style":doc.sleeper_style,"accessories":{"catenary":{"enabled":false}}}
		if key=="bridge":
			var works := preload("res://src/core/branch_works.gd").new()
			works.bridges = [{"s0":0.0,"s1":sample.length,"length":sample.length}]
			var field := TerrainField.new()
			works.build(view,sample,field,true)
			cam.look_at_from_position(Vector3(21,6,18),Vector3(0,-3,0))
		elif key=="tunnel":
			var field := TerrainField.new()
			field.tunnel_spans = [{"s0":9.0,"s1":30.0,"length":21.0}]
			var bore := TunnelGenerator.build(sample,field,{"portal_kind":choices[i].id,"plaque_text":"铁路隧道"})
			view.add_child(bore.root)
			cam.look_at_from_position(Vector3(5,6,27),Vector3(0,4,10))
		elif key in ["fence","catenary"]:
			var old: Dictionary = doc.accessories[key].duplicate()
			_set_accessory_style(key,choices[i].id)
			var catalog: Dictionary = main_ref.scenery.catalog if main_ref!=null and main_ref.scenery!=null else {}
			opts.accessories[key] = doc.accessory_options(key,catalog,[Vector2(0,sample.length)])
			doc.accessories[key] = old
			if key=="fence":
				cam.look_at_from_position(Vector3(9,2.6,3),Vector3(4.8,1,0))
			else:
				cam.look_at_from_position(Vector3(9,5,12),Vector3(1.5,3.5,0))
		else:
			opts[key] = choices[i].id
		view.add_child(TrackBuilder.build(sample,opts).root)
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var initial := 0
	for i in choices.size():
		list.add_item(choices[i].name)
		if choices[i].id==_style_id(key): initial = i
	list.select(initial)
	list.item_selected.connect(preview)
	preview.call(initial)
	if key=="bridge": return
	list.item_selected.connect(func(index: int):
		var id := String(choices[index].id)
		if id == _style_id(key): return
		if key=="tunnel":
			doc.ground.portal_kind = id
			_queue_ground_preview()
		elif key in ["fence","catenary"]:
			_set_accessory_style(key,id)
			_apply_accessories()
		else:
			doc.set(key,id)
			_queue_train_preview()
		_rebuild_panel()
	)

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

var prop_tool := "place"
var prop_id := ""
var prop_rotation := 0.0
var prop_height := 0.0
var prop_index := -1
var prop_first := Vector2.INF
var prop_snap := true

func _add_prop_control(box: VBoxContainer, key: String, title: String, low: float, high: float, increment: float, fmt: String, apply_value: Callable) -> void:
	var row := JHRailEditorKit.make_hbox(box,4)
	var label := JHRailEditorKit.make_label(fonts,title,13,JHRailEditorKit.COL_TEXT)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var edit := JHRailEditorKit.make_line_edit(fonts,"",72,13)
	edit.select_all_on_focus = true
	edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	row.add_child(edit)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = increment
	box.add_child(slider)
	box.set_meta(key, [slider,edit,fmt])
	slider.value_changed.connect(func(v: float):
		edit.text = fmt % v
		apply_value.call(v)
		_update_prop()
	)
	edit.text_submitted.connect(func(_text): edit.release_focus())
	edit.focus_exited.connect(func():
		var raw := edit.text.strip_edges()
		if raw.is_valid_float() and is_finite(raw.to_float()):
			slider.value = raw.to_float()
		edit.text = fmt % slider.value
	)

func _sync_prop_control(box: VBoxContainer, key: String, value: float) -> void:
	var fields: Array = box.get_meta(key)
	fields[0].set_value_no_signal(value)
	fields[1].text = fields[2] % value

func _build_scenery_panel(parent: VBoxContainer) -> void:
	var sec_prop := _make_section(parent,"景物放置","右键点地放置。围墙可拖出一段，或依次点起点和终点。")
	var bar := HFlowContainer.new()
	sec_prop.add_child(bar)
	if not is_instance_valid(tree_picker):
		_open_tree_picker(prop_id,"",true)
	else:
		var items: ItemList = tree_picker.get_meta("prop_list")
		var selected := items.get_selected_items()
		if not selected.is_empty() and items.get_item_metadata(selected[0]).id != prop_id:
			var query: LineEdit = tree_picker.get_meta("prop_search")
			query.text = ""
			query.text_changed.emit("")
	for pair in [["place","放置"],["pick","选取"],["erase","橡皮"],["auto","自动布置"]]:
		var key := String(pair[0])
		_make_pill(bar,pair[1],prop_tool==key,func():
			prop_tool = key
			prop_index = -1
			prop_first = Vector2.INF
			_rebuild_panel()
		)
	if prop_tool == "erase":
		_brush_size(sec_prop)
	elif prop_tool != "auto":
		var def: Dictionary = main_ref.scenery.catalog.get(prop_id,{}) if main_ref!=null and main_ref.scenery!=null else {}
		if not def.is_empty():
			sec_prop.add_child(JHRailEditorKit.make_label(fonts,def.get("display_name",prop_id),13,JHRailEditorKit.COL_TEXT,true))
		if SceneryGenerator.supports_prop(def,"rail_snap"):
			_make_pill(sec_prop,"吸附钢轨",prop_snap,func():
				prop_snap = not prop_snap
				_update_prop()
				_rebuild_panel()
			)
		if SceneryGenerator.supports_prop(def,"endpoints") and prop_index>=0:
			var ends := JHRailEditorKit.make_hbox(sec_prop,5)
			for pair in [["start","移动起点"],["end","移动终点"]]:
				var key := String(pair[0])
				_make_pill(ends,pair[1],prop_tool==key,func():
					prop_tool = key
					_rebuild_panel()
				)
	var controls: VBoxContainer = tree_picker.get_meta("prop_controls")
	controls.visible = prop_tool not in ["erase","auto"]
	_sync_prop_control(controls,"Rotation",prop_rotation)
	_sync_prop_control(controls,"Height",prop_height)
	var auto_sec := _make_section(parent, "自动布置", "沿线自动散布的杂物、民居与树林；参数随线路保存，由离线烘焙生成。")
	var total_text := "尚未载入三维景物"
	if main_ref != null and main_ref.scenery != null:
		var st: Dictionary = main_ref.scenery.get_stats()
		total_text = "实例总数 %d · 当前加载 %d · 分块 %d/%d" % [int(st.get("total_instances", 0)), int(st.get("active_instances", 0)), int(st.get("active_chunks", 0)), int(st.get("chunks", 0))]
	auto_sec.add_child(JHRailEditorKit.make_label(fonts, total_text, 12, JHRailEditorKit.COL_MUTED, false, false, true))
	_add_slider(auto_sec, "近轨杂物密度", 0.0, 2.0, 0.05, float(doc.scenery.get("near_density", 1.0)), "%.2f ×", func(v: float): doc.scenery["near_density"] = v; _queue_scenery_preview())
	_add_slider(auto_sec, "民居/建筑密度", 0.0, 2.0, 0.05, float(doc.scenery.get("house_density", 1.0)), "%.2f ×", func(v: float): doc.scenery["house_density"] = v; _queue_scenery_preview())
	_add_slider(auto_sec, "景物总密度", 0.4, 1.6, 0.05, float(doc.scenery.get("total_density", doc.scenery.get("density", 1.0))), "%.2f ×", func(v: float): doc.scenery["density"] = v; _queue_scenery_preview())
	if prop_tool == "auto":
		auto_sec.add_child(JHRailEditorKit.make_label(fonts, "当前处在「自动布置」：这里只调自动散布的参数，不动手动放置的景物。", 12, JHRailEditorKit.COL_MUTED, false, false, true))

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
		var tree_sec := _make_section(parent, "树刷", "乔灌木和草丛均可按株种植。搜「东亚」查看新增品种。每株随机朝向，大小限制在 0.3–3 倍。")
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
		_add_slider(tree_sec, "基础大小", 0.3, 3.0, 0.05, float(tool.get("scale",1.0)), "%.2f ×", _on_veg_scale)
		_add_slider(tree_sec, "随机大小 ±%", 0, 80, 5, 100.0*float(tool.get("size_jitter",0.2)), "%.0f", func(v: float): _veg_ensure_tool()["size_jitter"] = v/100.0)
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
		var tree_entries: Array = _veg_tree_entries().filter(func(e): return not e.def.get("brush_only",false) and e.category!="grass")
		if tree_entries.is_empty():
			trees.add_child(JHRailEditorKit.make_label(fonts, "当前景物目录没有独立树种条目；可通过「景物」书签查看全部条目。", 12, JHRailEditorKit.COL_MUTED, false, true))
		else:
			for e in tree_entries:
				var id := String(e["id"])
				_add_slider(trees, String(e["display"]), 0.0, 3.0, 0.05, float(_scatter_weights.get(id, doc.scenery.get("weights", {}).get(id, 1.0))), "%.2f ×", func(v: float): _scatter_weights[id] = v)
		return
	elif kind == "grass":
		var grass_sec := _make_section(parent, "草刷", "草按 OpenGrass 类型画成草区；也可以把几种草组成一个草组，组内丰度决定各层密度。")
		var grass_opts: Array = [{"id": "", "name": "随机草种"}]
		for g in doc.vegetation_groups("grass"):
			if String(g.id).begins_with("grass_single_"): continue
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
		var kc := _make_section(parent, "禁植刷", "右键拖动清除范围内的树木、灌木和草，淡粉色区域内禁止种植（连自动散布一起压住）。")
		_area_mode(kc)
		if not box_mode: _brush_size(kc)
		kc.add_child(JHRailEditorKit.make_label(fonts, "禁植区记录世界坐标，随线路文档保存；需要恢复时到「橡皮」下选择「解除全部禁植区」。", 11, JHRailEditorKit.COL_FAINT, false, true))
	else:
		var er := _make_section(parent, "橡皮", "右键拖动擦除手植树木和草；自动散草也一并让开，擦过的地方以后不再自己长草，只压草不封树种。")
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
	listed_groups = listed_groups.filter(func(g): return not String(g.id).begins_with("grass_single_"))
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

func _prop_entries() -> Array:
	return _catalog_entries().filter(func(item): return not SceneryGenerator.is_plant(item.id,item.category))

func _veg_tree_entries() -> Array:
	var out: Array = []
	for e in _catalog_entries():
		var c := String(e["category"])
		if SceneryGenerator.is_plant(e.id,c):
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
	var n_erase := doc.grass_clear_areas().size()
	var n_groups := doc.vegetation_groups("").size()
	return "手植树木 %d 株 · 草区 %d 个 · 禁植区 %d 处 · 橡皮除草地 %d 处 · 自建组 %d 个" % [n_trees, n_grass, n_clear, n_erase, n_groups]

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
	_set_status("草刷组 → %s" % (String(doc.vegetation_group(t.get("grass_group", "")).get("name", "")) if String(t.get("grass_group", "")) != "" else "随机草种（每笔画一种）"))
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
var _signal_index := 0

func _build_signal_panel(parent: VBoxContainer) -> void:
	var layout := doc.signal_layout
	var line := TrackPath.new()
	doc.build_track(line)
	var length := line.length
	var manual := bool(layout.get("manual",false))
	var points := SignalSystem.layout_points(layout,length)
	var row := JHRailEditorKit.make_hbox(parent,8)
	for option in [false,true]:
		_make_pill(row,"手动布置" if option else "自动布置",manual==option,func():
			if option and not layout.has("positions"):
				layout.positions = points.duplicate()
			layout.manual = option
			_apply_signal_layout()
			_rebuild_panel()
		)
	if not manual:
		var sec := _make_section(parent,"自动布置")
		_add_slider(sec,"信号机间距",10,floorf(length/3),1,points[1]-points[0],"%.0f 米",func(v: float):
			layout.spacing_m = v
			layout.offset_m = minf(float(layout.get("offset_m",points[0])),length-2*v-0.01)
			_apply_signal_layout()
		)
		_add_slider(sec,"首架偏移",0,floorf(length/3)-1,1,points[0],"%.0f 米",func(v: float):
			layout.offset_m = v
			_apply_signal_layout()
		)
		return
	layout.positions = points
	_signal_index = clampi(_signal_index,0,points.size()-1)
	var sec := _make_section(parent,"手动布置","在左侧选择位置，在右侧选择型号。")
	var models: Array = layout.get_or_add("models",[])
	while models.size()<points.size(): models.append("dwarf")
	var choices := []
	for i in points.size():
		choices.append({"id":str(i),"name":"第 %d 架" % (i+1)})
	_make_dropdown(sec,choices,str(_signal_index),func(id: String):
		_signal_index = int(id)
		_rebuild_panel.call_deferred()
	)
	var lo := 0.0 if _signal_index==0 else float(points[_signal_index-1])+0.1
	var hi := length-0.1 if _signal_index==points.size()-1 else float(points[_signal_index+1])-0.1
	var list := ItemList.new()
	_add_slider(sec,"信号机里程",lo,hi,0.1,points[_signal_index],"%.1f 米",func(v: float):
		points[_signal_index] = v
		_apply_signal_layout()
	)
	var actions := JHRailEditorKit.make_hbox(sec,8)
	_make_pill(actions,"新增",false,func():
		var next := float(points[_signal_index+1]) if _signal_index+1<points.size() else length
		if next-points[_signal_index]<1: return
		models.insert(_signal_index+1,models[_signal_index])
		points.insert(_signal_index+1,(points[_signal_index]+next)/2.0)
		_signal_index += 1
		_apply_signal_layout()
		_rebuild_panel()
	)
	if points.size()>3:
		_make_pill(actions,"删除",false,func():
			points.remove_at(_signal_index)
			models.remove_at(_signal_index)
			_apply_signal_layout()
			_rebuild_panel()
		)
	tree_picker = JHRailEditorKit.make_glass_panel(root,JHRailEditorKit.LOOK_PANEL,12,10)
	tree_picker.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	tree_picker.offset_top = 58
	tree_picker.offset_bottom = -10
	tree_picker.offset_right = -10
	tree_picker.offset_left = -clampf(root.size.x-column.size.x-6,210,326)
	tree_picker.set_meta("owner_tab",active_tab)
	var stack := JHRailEditorKit.make_vbox(tree_picker,6)
	stack.add_child(JHRailEditorKit.make_label(fonts,"信号机型号",15,JHRailEditorKit.COL_TEXT,true))
	var image := TextureRect.new()
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var side := clampf(minf(root.size.y-224,-tree_picker.offset_left-38),80,288)
	image.custom_minimum_size = Vector2(side,side)
	image.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(image)
	var view := SubViewport.new()
	view.size = Vector2i(320,320)
	view.own_world_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	image.add_child(view)
	image.texture = view.get_texture()
	var cam := Camera3D.new()
	view.add_child(cam)
	if models[_signal_index]=="mast":
		cam.look_at_from_position(Vector3(2.1,2.4,5.5),Vector3(0,1.7,0))
	else:
		cam.look_at_from_position(Vector3(1.1,0.85,2.25),Vector3(0,0.05,0))
	var light := DirectionalLight3D.new()
	view.add_child(light)
	light.rotation_degrees = Vector3(-28,25,0)
	if main_ref != null and main_ref.signal_system != null:
		var entries: Array = main_ref.signal_system.signal_entries
		if _signal_index < entries.size():
			var model: Node3D = entries[_signal_index].node.duplicate()
			model.transform = Transform3D.IDENTITY
			view.add_child(model)
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_font_override("font",fonts.ui)
	list.add_theme_stylebox_override("panel",JHRailEditorKit.flat_style(Color(0,0,0,0.15),Color(1,1,1,0.14),12,8,6))
	list.add_theme_constant_override("v_separation",12)
	stack.add_child(list)
	list.add_item("矮型三显示信号机")
	list.add_item("高柱三显示信号机")
	list.select(1 if models[_signal_index]=="mast" else 0)
	list.item_selected.connect(func(idx: int):
		models[_signal_index] = "mast" if idx==1 else "dwarf"
		_apply_signal_layout()
		_rebuild_panel.call_deferred()
	)

func _apply_signal_layout() -> void:
	_checkpoint.call_deferred()
	if main_ref != null and main_ref.has_method("apply_editor_signal"):
		main_ref.apply_editor_signal(doc)

func _build_water_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent,"水系画刷","相接水面合为一体，画出来的水本身就沿笔画方向流动。想改流向就从起点走到终点：选中一片水，把起点和终点设在它身上。风浪跟随线路天气。")
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation",6)
	flow.add_theme_constant_override("v_separation",6)
	sec.add_child(flow)
	for pair in [["lake","绘制"],["select","选取"]]:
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
		var level_head := JHRailEditorKit.make_hbox(props,8)
		var level_name := JHRailEditorKit.make_label(fonts,"水位",12,JHRailEditorKit.COL_MUTED)
		level_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		level_head.add_child(level_name)
		var level_edit := JHRailEditorKit.make_line_edit(fonts,"%.2f" % float(body.level),88,13,true)
		level_edit.name = "WaterLevelMetres"
		level_edit.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		level_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
		level_edit.select_all_on_focus = true
		level_head.add_child(level_edit)
		level_head.add_child(JHRailEditorKit.make_label(fonts,"米",12,JHRailEditorKit.COL_MUTED))
		var apply_level := func(v: float):
			body.level = v
			level_edit.text = "%.2f" % float(body.level)
			if main_ref != null:
				main_ref.update_water_params(water_selected,body)
		# 拖动条只管基准高度上下 5 米；要更大的值直接在右边数字里敲，数字不设上限。
		var level_bar := JHRailEditorKit.GlassSlider.new(base-5.0, base+5.0, 0.05, float(body.level))
		level_bar.name = "WaterLevelSlider"
		props.add_child(level_bar)
		_bind_preview_slider(level_bar)
		level_bar.value_changed.connect(apply_level)
		var commit_level := func():
			var raw := level_edit.text.strip_edges()
			var typed := raw.to_float()
			if raw.is_valid_float() and is_finite(typed):
				apply_level.call(typed)
			else:
				level_edit.text = "%.2f" % float(body.level)
			level_bar.set_value_silent(float(body.level))
		level_edit.text_submitted.connect(func(_text):
			if level_edit.has_focus():
				level_edit.release_focus()
			else:
				commit_level.call()
		)
		level_edit.focus_exited.connect(func(): commit_level.call())
		_add_slider(props,"浑浊度",0,100,1,body.mud*100,"%.0f%%",func(v: float):
			body.mud = v/100
			main_ref.update_water_params(water_selected,body)
		)
		var flowing: bool = JHRailRouteDoc.is_flowing(body)
		props.add_child(JHRailEditorKit.make_label(fonts,
			"水流：不设起止点时沿笔画方向流动。把光标停在这片水面上再点下面两个按钮，就能把流向定成起点 → 终点。"
			+ "绿色箭头是起点，红色箭头是终点。",
			11, JHRailEditorKit.COL_FAINT, false, true, true))
		var flow_row := JHRailEditorKit.make_hbox(props, 6)
		_make_pill(flow_row, "设置起点", flowing, func(): _set_water_flow("start"))
		_make_pill(flow_row, "设置终点", flowing, func(): _set_water_flow("end"))
		if flowing:
			_make_pill(flow_row, "取消起止点", false, func(): _set_water_flow("clear"))
			_add_slider(props,"流速",0,8,0.1,float(body.get("speed", 1.2)),"%.1f 米/秒",func(v: float):
				body.speed = v
				main_ref.update_water_params(water_selected,body)
			)
		if flowing and body.get("start") is Array and body.get("end") is Array:
			props.add_child(JHRailEditorKit.make_label(fonts,
				"起点 (%.0f, %.0f) → 终点 (%.0f, %.0f)" % [float(body.start[0]), float(body.start[1]), float(body.end[0]), float(body.end[1])],
				11, JHRailEditorKit.COL_FAINT, false, true, true))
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

var _flow_root: Node3D
var _flow_start: Node3D
var _flow_end: Node3D

## 水流方向标记：绿色立体箭头 = 起点，红色立体箭头 = 终点，两个都指向水流方向。
func _sync_water_flow_markers() -> void:
	var body := {}
	if active_tab == "water" and open_state and doc != null and water_selected >= 0:
		var strokes: Array = doc.water.get("strokes", [])
		if water_selected < strokes.size() and strokes[water_selected] is Dictionary:
			var candidate: Dictionary = strokes[water_selected]
			if String(candidate.get("kind", "")) in ["lake", "river"]:
				body = candidate
	var anchors: Array = JHRailRouteDoc.flow_anchors(body) if not body.is_empty() else []
	if anchors.is_empty():
		if is_instance_valid(_flow_root):
			_flow_root.hide()
		return
	var start: Vector2 = anchors[0]
	var end: Vector2 = anchors[1]
	var dir := end - start
	if dir.length_squared() < 0.04:
		if is_instance_valid(_flow_root):
			_flow_root.hide()
		return
	if not is_instance_valid(_flow_root):
		_flow_root = Node3D.new()
		_flow_root.name = "WaterFlowArrows"
		add_child(_flow_root)
		_flow_start = _build_flow_arrow(Color(0.18, 0.95, 0.38))
		_flow_end = _build_flow_arrow(Color(0.95, 0.22, 0.18))
		_flow_root.add_child(_flow_start)
		_flow_root.add_child(_flow_end)
	_flow_root.show()
	var level := float(body.get("level", 0.0)) + 0.6
	var ground := 0.0
	if main_ref != null and main_ref.get("field") != null:
		ground = maxf(main_ref.field.height_at(start.x, start.y), main_ref.field.height_at(end.x, end.y))
	var y := maxf(level, ground + 0.6)
	_place_flow_arrow(_flow_start, Vector3(start.x, y, start.y), dir)
	_place_flow_arrow(_flow_end, Vector3(end.x, y, end.y), dir)

## 箭头沿 -Z 建模（细杆 + 圆锥头），用 look_at 转到水流方向。
func _build_flow_arrow(color: Color) -> Node3D:
	var holder := Node3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 0.85
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var shaft := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.16
	sm.bottom_radius = 0.16
	sm.height = 2.4
	sm.radial_segments = 10
	shaft.mesh = sm
	shaft.material_override = mat
	shaft.rotation.x = -PI * 0.5
	shaft.position = Vector3(0.0, 0.0, -1.2)
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(shaft)
	var head := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.0
	hm.bottom_radius = 0.46
	hm.height = 1.3
	hm.radial_segments = 12
	head.mesh = hm
	head.material_override = mat
	head.rotation.x = -PI * 0.5
	head.position = Vector3(0.0, 0.0, -3.0)
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(head)
	return holder

func _place_flow_arrow(node: Node3D, at: Vector3, dir: Vector2) -> void:
	if node == null or not is_instance_valid(node):
		return
	node.global_position = at
	node.look_at(at + Vector3(dir.x, 0.0, dir.y).normalized(), Vector3.UP)

## 用光标位置给选中水体取起点/终点。光标必须在海面上（画刷悬停有效）。
func _set_water_flow(which: String) -> void:
	if water_selected < 0:
		return
	if which == "clear":
		doc.clear_water_flow(water_selected)
	else:
		var brush: VegetationBrush = main_ref.vegetation_brush if main_ref != null else null
		if brush == null or not brush.hover_valid:
			_set_status("把光标停在这片水面上再取点。")
			return
		var at := Vector2(brush.hover_pos.x, brush.hover_pos.z)
		if not doc.set_water_flow(water_selected, which, at):
			_set_status("取点失败：这片水体没有可用的笔迹。")
			return
	_checkpoint.call_deferred()
	if main_ref != null and main_ref.has_method("refresh_route_water"):
		main_ref.refresh_route_water()
	_rebuild_panel()
	_sync_water_flow_markers()

func finish_water_path(path: Array, box := false) -> void:
	if path.is_empty(): return
	if active_tab=="vehicles":
		return
	if active_tab=="scenery":
		_prop_stroke(path)
		return
	if active_tab=="railway":
		_paint_rail(path)
		return
	if drawing_ground():
		var aligned := []
		for point in path:
			var center := TerrainField.Footprint.snap_center(Vector2(point[0],point[1]),ground_radius if not box else 5.0)
			var sample := [center.x,center.y,0.0]
			if aligned.is_empty() or aligned.back()!=sample: aligned.append(sample)
		path = aligned
		doc.ground.coverage.append({"erase":surface_tool=="cut","box":box,"radius":ground_radius,"path":JHRailRouteDoc.compact_path(path,ground_radius)})
		if main_ref!=null: main_ref.refresh_ground_coverage(doc)
		return
	path = JHRailRouteDoc.compact_path(path,water_radius)
	if active_tab=="ground" and surface_tool not in ["dig","raise","flatten"]:
		if not doc.ground.has("paint"): doc.ground.paint = []
		doc.ground.paint.append({"box":box,"id":surface_tool,"path":path,"radius":water_radius})
		if main_ref!=null and main_ref.has_method("refresh_ground_paint"): main_ref.refresh_ground_paint()
		return
	var kind := surface_tool if active_tab=="ground" else water_tool
	if not doc.water.has("strokes"):
		doc.water.strokes = []
	var strokes: Array = doc.water.strokes
	var first: Array = path[0]
	if kind == "select":
		water_selected = -1
		var order := range(strokes.size()-1,-1,-1)
		order.sort_custom(func(a,b): return strokes[a].kind in ["lake","river"] and strokes[b].kind not in ["lake","river"])
		for i in order:
			if strokes[i].kind not in ["lake","river"]: continue
			for point in JHRailRouteDoc.sample_path(strokes[i]):
				if Vector2(point[0]-first[0],point[1]-first[1]).length() <= JHRailRouteDoc.water_radius_at(strokes[i],point):
					water_selected = i
					_rebuild_panel()
					return
		_set_status("此处没有水系笔画")
	else:
		var base := float(first[2])
		if kind == "flatten" and box and main_ref != null:
			base = main_ref.field.height_at(first[0],first[1])
		# 画出来的水默认就沿笔画流动（河流）；湖泊只是没有明显流向的那一种，属于同一类水体。
		strokes.append({"box":box,"kind":"river" if kind in ["lake","river"] else kind,"path":path.duplicate(true),"radius":water_radius,"depth":earth_amount.get(kind,water_depth),"base":base,"level":base-0.15,"mud":0.18,"speed":1.2 if kind in ["lake","river"] else 0.0})
		water_selected = doc.merge_water_bodies()
		if main_ref != null and main_ref.has_method("refresh_route_water"):
			main_ref.refresh_route_water()
	_rebuild_panel()

func _build_coordinates(parent: VBoxContainer, panel: WeatherPanel) -> void:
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
		panel.model.set_calendar(doc.calendar())
		panel.refresh()
		_preview_env()
	lat.text_changed.connect(update)
	lon.text_changed.connect(update)

func _build_environment_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent, "线路地理", "坐标优先于地区。使用十进制度，南纬、西经填负数；两项留空则使用线路地区。")
	var places := HFlowContainer.new()
	places.add_theme_constant_override("h_separation", 8)
	sec.add_child(places)
	places.add_child(JHRailEditorKit.make_label(fonts, "线路地区", 12, JHRailEditorKit.COL_MUTED))
	for id in JHRailRouteDoc.Calendar.NAMES:
		var region := String(id)
		_make_pill(places, JHRailRouteDoc.Calendar.NAMES[id], doc.climate_region == region, func(): _on_env_region(region))
	var climate := _make_section(parent, "季节与天气", "月份和所在地决定季节。天气现象与积雪厚度分别保存。")
	var panel := WeatherPanel.new()
	var model := WeatherModel.new(1, doc.env.time_hours)
	model.set_calendar(doc.calendar())
	model.set_month(doc.env.month)
	model.force(doc.env.weather, true)
	WeatherPanel.sync_overrides(model,WeatherPanel.editor_values(doc.env))
	model.set_snow_thickness_m(doc.env.snow_cm / 100.0)
	panel.embed_editor(climate,model,false,func(values: Dictionary):
		doc.env.manual_weather = values
		if values.has("temp"): doc.env.temp_c = values.temp
		if values.has("wind"): doc.env.wind_pct = values.wind*100.
		if main_ref != null and main_ref.get("weather_model") != null:
			WeatherPanel.sync_overrides(main_ref.weather_model,values)
		_checkpoint.call_deferred()
	)
	_build_coordinates(sec, panel)
	panel.month_slider.scrollable = false
	panel.month_slider.value_changed.connect(func(value: float):
		doc.set_month(roundi(value))
		_preview_env()
	)
	_bind_env_value(panel.time_slider, "time_hours")
	_bind_env_value(panel.thickness_slider, "snow_cm")

	var presets := HFlowContainer.new()
	presets.add_theme_constant_override("h_separation", 8)
	climate.add_child(presets)
	var group := ButtonGroup.new()
	for option in JHRailRouteDoc.WEATHER_OPTIONS:
		var id := int(option.id)
		var button := panel._glass_btn(option.name, 64, 36)
		button.toggle_mode = true
		button.button_group = group
		button.toggled.connect(func(active: bool):
			panel._style_btn(button, active)
			if active:
				doc.env.weather = id
				model.force(id, true)
				panel.refresh()
				_preview_env("weather")
		)
		button.set_pressed_no_signal(id == int(doc.env.weather))
		panel._style_btn(button, button.button_pressed)
		presets.add_child(button)
	_add_slider(climate, "时间流速", 0.0, 10.0, 0.1, doc.env.time_flow_x, "%.1f ×", func(v: float):
		doc.env.time_flow_x = v
		_preview_env("time_flow_x")
	)

func _bind_env_value(slider: HSlider, field: String) -> void:
	slider.scrollable = false
	slider.value_changed.connect(func(value: float):
		doc.env[field] = fposmod(value / 60.0, 24.0) if field == "time_hours" else value
		_preview_env(field)
	)

func _on_env_region(region: String) -> void:
	doc.climate_region = region
	doc.set_month(doc.env["month"])
	_preview_env()
	_rebuild_panel()

func _preview_env(field: String = "") -> void:
	_checkpoint.call_deferred()
	# 非日历编辑不能重放整份基线，否则会把当前预览强制切回默认月份。
	if main_ref != null and field.is_empty() and main_ref.has_method("apply_editor_environment"):
		main_ref.apply_editor_environment(doc.environment_params(), doc.calendar())
	elif main_ref != null and main_ref.get("weather_model") != null:
		var live: WeatherModel = main_ref.weather_model
		match field:
			"time_hours": live.set_time(doc.env.time_hours)
			"time_flow_x": live.time_scale = doc.env.time_flow_x / 3600.0
			"temp_c": live.set_manual("temp", doc.env.temp_c)
			"wind_pct": live.set_manual("wind", doc.env.wind_pct / 100.0)
			"snow_cm":
				doc.env.snow_depth_set = true
				live.set_snow_thickness_m(doc.env.snow_cm / 100.0)
				live.set_snow_cover(doc.env.snow_cm / 26.0)
			"weather": live.force(doc.env.weather, true)
	_set_status("环境基线已应用：%s · %d°C · 积雪 %.0f cm" % [String(JHRailRouteDoc.SEASON_NAMES[clampi(int(doc.env.get("season", 0)), 0, 3)]), int(round(float(doc.env.get("temp_c", 0.0)))), float(doc.env.get("snow_cm", 0.0))])

# ---------------------------------------------------------------- 车辆
const VehicleMeshes := preload("res://src/train/vehicle_side_views.gd")
var _vehicle_id := ""
var _vehicle_reverse := false
var _vehicle_mode := "place"   # place=放置 / move=移动 / erase=移除
var _vehicle_scope := "car"    # car=单辆 / group=整编组（反向与移除都按它执行）
var _body_templates := {}
const BodyPanel = preload("res://src/editor/body_info_panel.gd")

func _edit_body(index: int) -> void:
	if root.has_node("BodyInfoPanel"): return
	var cars: Array = doc.scenery.get("vehicles",[])
	var key: String = cars[index].id if index>=0 else _vehicle_id
	var spec := VehicleRegistry.build(key)
	if spec==null or spec.used_fallback:
		_set_status("车辆插件未安装："+key)
		return
	var members := Yard.group_indices(main_ref.vehicle_rail(cars[index]),cars,index) if index>=0 else [0]
	var row: Dictionary = cars[index] if index>=0 else _body_templates.get(key,{"id":key})
	if index>=0:
		var fixed := Yard.Info.fixed_bureau(cars,members)
		if not fixed.is_empty():
			row = row.duplicate()
			row["_fixed_bureau"] = fixed
	BodyPanel.new().open(root,spec,row,members.size(),Yard.numbers(cars,index),func(data: Dictionary):
		if index<0:
			_body_templates[key] = data
		else:
			cars[index] = data
			Yard.Info.propagate(cars,members,data.formation)
			main_ref.sync_static_vehicles(doc)
			_checkpoint()
			_set_status("已保存本车，配属和方向牌同步至 %d 辆"%members.size())
		_rebuild_panel()
	)

func _vehicle_label(id: String) -> String:
	return "SS1" if id == "ss1_0809" else id.to_upper()

func _build_vehicle_panel(parent: VBoxContainer) -> void:
	var sec := _make_section(parent,"车辆与编组",_vehicle_hint())
	var row := JHRailEditorKit.make_hbox(sec,5)
	_make_pill(row,"放置",_vehicle_mode=="place",func():
		_vehicle_mode = "place"
		_rebuild_panel()
	)
	_make_pill(row,"移动",_vehicle_mode=="move",func():
		_vehicle_mode = "move"
		_rebuild_panel()
	)
	_make_pill(row,"移除",_vehicle_mode=="erase",func():
		_vehicle_mode = "erase"
		_rebuild_panel()
	)
	var cars_now: Array = doc.scenery.get("vehicles",[])
	var picked := _picked_car if _picked_car >= 0 and _picked_car < cars_now.size() else -1
	var flipped := bool(cars_now[picked].get("reverse",false)) if picked >= 0 else _vehicle_reverse
	_make_pill(row,"反向 · " + ("已反向" if flipped else "正向"),flipped,_press_reverse)
	var scope := JHRailEditorKit.make_hbox(sec,5)
	scope.add_child(JHRailEditorKit.make_label(fonts,"作用对象",12,JHRailEditorKit.COL_MUTED))
	_make_pill(scope,"单辆",_vehicle_scope=="car",func():
		_vehicle_scope = "car"
		_rebuild_panel()
	)
	_make_pill(scope,"整编组",_vehicle_scope=="group",func():
		_vehicle_scope = "group"
		_rebuild_panel()
	)
	if picked >= 0:
		_make_pill(scope,"删除选中",false,_delete_vehicle_selection)
	sec.add_child(JHRailEditorKit.make_label(fonts,_vehicle_heading_text(cars_now,picked),12,JHRailEditorKit.COL_ACCENT if picked >= 0 else JHRailEditorKit.COL_MUTED,false,true))
	sec.add_child(JHRailEditorKit.make_label(fonts,"已放置 %d 辆" % cars_now.size(),13,JHRailEditorKit.COL_TEXT))
	var chosen:=_selected_set(doc.scenery.get("vehicles",[]))
	var sets:=_make_section(parent,"编组库","当前选中 %d 辆 · 保存后可跨线路复用" % chosen.size())
	var form:=JHRailEditorKit.make_hbox(sets,5)
	var name_edit:=JHRailEditorKit.make_line_edit(fonts,_set_name,112,13,true)
	name_edit.placeholder_text="编组名称"
	name_edit.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	name_edit.text_changed.connect(func(value:String):_set_name=value)
	form.add_child(name_edit)
	_make_pill(form,"保存编组",false,_save_vehicle_set)
	var catalog:=Yard.library()
	var opts:=[{"id":"","name":"单辆放置"}]
	var current:=""
	for key in catalog:
		opts.append({"id":key,"name":"%s · %d 辆" % [key,catalog[key].size()]})
		if catalog[key]==_saved_set:current=key
	_make_dropdown(sets,opts,current,func(key:String):
		_saved_set=catalog.get(key,[]).duplicate(true)
		_vehicle_mode="place"
		_rebuild_panel()
	)
	if not _vehicle_id.is_empty() and _saved_set.is_empty():
		_make_pill(sec,"车体信息 · 新放置 "+_vehicle_label(_vehicle_id),false,_edit_body.bind(-1))
	var cars: Array = doc.scenery.get("vehicles",[])
	for i in cars.size():
		var label := "车体信息 · %d  %s  %s" % [i+1,_vehicle_label(str(cars[i].id)),cars[i].get("body",{}).get("number","")]
		_make_pill(sec,label,i==_picked_car,_edit_body.bind(i))
	if not is_instance_valid(tree_picker):
		_open_tree_picker(_vehicle_id,"",false,true)

var _saved_set:Array=[]
var _picked_car:=-1
var _set_name:=""
const Yard=preload("res://src/editor/vehicle_placement.gd")

func _selected_set(cars:Array)->Array:
	if cars.is_empty() or main_ref.track==null:return []
	var selected:=_picked_car if _picked_car>=0 and _picked_car<cars.size() else cars.size()-1
	for group in Yard.groups(main_ref.vehicle_rail(cars[selected]),cars):
		for row in group:
			if row.i==selected:return Yard.pack(cars,group)
	return []

func _save_vehicle_set()->void:
	var title:=_set_name.strip_edges()
	var reason:=Yard.save_set(title,_selected_set(doc.scenery.get("vehicles",[])))
	if reason!="":
		_set_status(reason)
		return
	_set_name=""
	_rebuild_panel()
	_set_status("已保存编组："+title)

static func pick_car(nodes:Array,origin:Vector3,ray:Vector3)->int:
	var best := INF
	var hit := -1
	for car:Node3D in nodes:
		var inv := car.global_transform.affine_inverse()
		var distance := CameraRig.ray_aabb(inv * origin,inv.basis * ray,car.get_meta("pick_bounds"))
		if distance >= 0 and distance < best:
			best = distance
			hit = car.get_meta("record_index")
	return hit

func vehicle_click(pixel:Vector2,cam:Camera3D)->void:
	var rail:TrackPath=main_ref.track
	if rail==null or cam==null:return
	var ray:=cam.project_ray_normal(pixel)
	var origin:=cam.project_ray_origin(pixel)
	if _vehicle_mode=="erase":
		var hit:=pick_car(main_ref._static_cars.values(),origin,ray)
		var cars:Array=doc.scenery.get("vehicles",[])
		if hit<0 or hit>=cars.size():
			_set_status("请点击要移除的车体")
			return
		var members := _vehicle_scope_indices(cars,hit)
		Yard.erase(cars,members)
		_picked_car=mini(hit,cars.size()-1)
		doc.scenery.vehicles=cars
		main_ref.sync_static_vehicles(doc)
		_checkpoint()
		_rebuild_panel()
		_set_status("已删除 %d 辆%s" % [members.size(),"" if members.size()==1 else "（整编组）"])
		return
	var guess=Plane(Vector3.UP,TrackPath.BASE_Y).intersects_ray(origin,ray)
	if guess==null:return
	for i in 4:
		rail = main_ref.closest_vehicle_rail(guess)
		if rail == null:
			_set_status("请先铺设轨道")
			return
		var elevation:=rail.sample_transform(rail.closest_s(guess)).origin.y
		var point=Plane(Vector3.UP,elevation).intersects_ray(origin,ray)
		if point==null:return
		guess=point
	place_vehicle(guess)

var _drag_cars := {}
var _drag_members := []
var _drag_shift := 0.0
var _drag_pixel := Vector2.ZERO
var _drag_level := 0.0

func cancel_vehicle_drag() -> void:
	for node in _drag_cars:
		if is_instance_valid(node): node.transform = _drag_cars[node]
	_drag_cars.clear()
	_drag_members.clear()

func vehicle_drag_start(pixel: Vector2, cam: Camera3D) -> bool:
	cancel_vehicle_drag()
	if _vehicle_mode != "move" or cam == null or main_ref == null or main_ref.track == null:
		return false
	var ray := cam.project_ray_normal(pixel)
	var origin := cam.project_ray_origin(pixel)
	var hit := pick_car(main_ref._static_cars.values(), origin, ray)
	if hit < 0:
		return false
	_picked_car = hit
	var cars: Array = doc.scenery.vehicles
	var rail: TrackPath = main_ref.vehicle_rail(cars[hit])
	if rail == null: return false
	_drag_members = _vehicle_group(cars)
	for node in main_ref._static_cars.values():
		var index: int = node.get_meta("record_index")
		if not _drag_members.has(index): continue
		_drag_cars[node] = node.transform
		if index == hit:
			var inv: Transform3D = node.global_transform.affine_inverse()
			_drag_level = (origin + ray * CameraRig.ray_aabb(inv*origin,inv.basis*ray,node.get_meta("pick_bounds"))).y
	var point = Plane(Vector3.UP,_drag_level).intersects_ray(origin,ray)
	if point == null or _drag_cars.size()!=_drag_members.size():
		cancel_vehicle_drag()
		return false
	_drag_shift = Yard.delta(rail,Yard.group_center(rail,cars,_drag_members),Yard.station(rail,{"x":point.x,"z":point.z}))
	_drag_pixel = pixel
	_set_status("拖动整组车辆到目标位置，松开右键确认")
	return true

func vehicle_drag_end(pixel: Vector2, cam: Camera3D) -> void:
	var result := vehicle_drag_preview(pixel,cam)
	if result.is_empty():
		cancel_vehicle_drag()
		return
	_drag_cars.clear()
	_drag_members.clear()
	doc.scenery.vehicles = result.cars
	_set_status("已吸附并连挂" if result.joined else "已移动编组")
	main_ref.sync_static_vehicles(doc,true)
	_checkpoint()
	_rebuild_panel()

func vehicle_drag_preview(pixel: Vector2, cam: Camera3D) -> Dictionary:
	if _vehicle_mode != "move" or cam == null or _drag_cars.is_empty() or pixel.distance_to(_drag_pixel)<3:
		return {}
	var ray := cam.project_ray_normal(pixel)
	var origin := cam.project_ray_origin(pixel)
	var point: Variant = Plane(Vector3.UP, _drag_level).intersects_ray(origin, ray)
	if point == null: return {}
	var rail: TrackPath = main_ref.vehicle_rail(doc.scenery.vehicles[_picked_car])
	if rail == null: return {}
	var at := Yard.station(rail, {"x": point.x, "z": point.z})
	var cars: Array = doc.scenery.get("vehicles", [])
	var moved := Yard.move_set(rail,cars,_drag_members,at+_drag_shift)
	if moved.has("error"):
		_set_status(moved.error)
		return {}
	_set_status("已吸附，松开连挂" if moved.joined else "松开右键确认位置")
	for node in _drag_cars:
		if not is_instance_valid(node): return {}
		var row: Dictionary = moved.cars[node.get_meta("record_index")]
		node.transform = rail.sample_transform(row.rail_s)
		if row.reverse: node.rotate_object_local(Vector3.UP,PI)
	return moved

func _vehicle_hint()->String:
	match _vehicle_mode:
		"move":return "右键拖动车体，松开落位。触屏双击后拖动。"
		"erase":return "点击车辆即可删除；按「作用对象」整编组时整列一起移除。"
	return "右键放置（触屏双击），点车身中心选组，点车端加挂；反向与删除按「作用对象」执行。"

## 移动和加挂按车长取最近的一辆，
## 避免车宽、相机俯角或旧存档里 id 大小写不同导致点不中。
func _vehicle_hit(rail:TrackPath,cars:Array,at:float,scale:=.5,pad:=.6)->int:
	var hit:=-1
	var best:=INF
	for i in cars.size():
		if not Yard.on_rail(rail,cars[i]): continue
		var span:=Yard.size_of(cars[i])
		var limit:=span*scale+pad if span>0. else 2.0
		var d:=absf(Yard.delta(rail,at,Yard.station(rail,cars[i])))
		if d<limit and d-span*.5<best:
			best=d-span*.5
			hit=i
	return hit

func _vehicle_group(cars:Array)->Array:
	if main_ref == null or _picked_car < 0 or _picked_car >= cars.size(): return []
	return Yard.group_indices(main_ref.vehicle_rail(cars[_picked_car]),cars,_picked_car)

## 反向/删除的作用范围：单辆就是选中的那辆，整编组取同一车列里全部连挂车辆。
func _vehicle_scope_indices(cars:Array,picked:int)->Array:
	if picked < 0 or picked >= cars.size(): return []
	if _vehicle_scope == "car": return [picked]
	var rail: TrackPath = main_ref.vehicle_rail(cars[picked]) if main_ref != null else null
	if rail == null: return [picked]
	var members := Yard.group_indices(rail,cars,picked)
	return members if not members.is_empty() else [picked]

func _press_reverse() -> void:
	var cars: Array = doc.scenery.get("vehicles",[])
	if _picked_car < 0 or _picked_car >= cars.size():
		_vehicle_reverse = not _vehicle_reverse
		_rebuild_panel()
		_set_status("新放车辆朝向：" + ("反向" if _vehicle_reverse else "正向"))
		return
	var members := _vehicle_scope_indices(cars,_picked_car)
	var count := Yard.reverse(cars,members)
	doc.scenery.vehicles = cars
	if main_ref != null: main_ref.sync_static_vehicles(doc)
	_checkpoint()
	_rebuild_panel()
	_set_status("已掉头 %d 辆%s · 现朝向：" % [count,"（单辆）" if members.size()==1 else "（整编组）"] +
		("反向" if bool(cars[_picked_car].get("reverse",false)) else "正向"))

func _delete_vehicle_selection() -> void:
	var cars: Array = doc.scenery.get("vehicles",[])
	if _picked_car < 0 or _picked_car >= cars.size():
		_set_status("请先点击要删除的车体")
		return
	var members := _vehicle_scope_indices(cars,_picked_car)
	Yard.erase(cars,members)
	doc.scenery.vehicles = cars
	_picked_car = mini(_picked_car,cars.size()-1)
	if main_ref != null: main_ref.sync_static_vehicles(doc)
	_checkpoint()
	_rebuild_panel()
	_set_status("已删除 %d 辆%s" % [members.size(),"" if members.size()==1 else "（整编组）"])

## 选中车辆上方的朝向标识：箭头指向车头，正向绿色、反向琥珀色。
func _sync_vehicle_heading_marker() -> void:
	var cars: Array = doc.scenery.get("vehicles",[]) if doc != null else []
	var picked := _picked_car
	var car: Node3D = null
	if active_tab == "vehicles" and open_state and main_ref != null and picked >= 0 and picked < cars.size():
		for node in main_ref._static_cars.values():
			if is_instance_valid(node) and int(node.get_meta("record_index",-1)) == picked:
				car = node
				break
	if car == null:
		if is_instance_valid(_vehicle_marker): _vehicle_marker.hide()
		return
	if not is_instance_valid(_vehicle_marker):
		_build_vehicle_marker()
	_vehicle_marker.show()
	var box: AABB = car.get_meta("pick_bounds",AABB())
	var top := box.end.y if box.has_surface() else 3.2
	var spot: Vector3 = car.global_transform * Vector3(0.,top+0.75,0.)
	_vehicle_marker.global_transform = Transform3D(car.global_transform.basis.orthonormalized(),spot)
	var flipped := bool(cars[picked].get("reverse",false))
	var tint := Color(1.,0.45,0.26) if flipped else Color(0.22,0.95,0.46)
	_vehicle_marker_label.text = "反向" if flipped else "正向"
	_vehicle_marker_label.modulate = tint
	_vehicle_marker_label.global_position = spot + Vector3.UP * 0.9
	if _vehicle_marker_mat != null:
		_vehicle_marker_mat.albedo_color = tint
		_vehicle_marker_mat.emission = tint

## 箭头沿 -Z 建模（车头方向就是车辆本地 -Z），整块挂在车体坐标系上。
func _build_vehicle_marker() -> void:
	_vehicle_marker = Node3D.new()
	_vehicle_marker.name = "VehicleHeadingMarker"
	add_child(_vehicle_marker)
	_vehicle_marker_mat = StandardMaterial3D.new()
	_vehicle_marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_vehicle_marker_mat.emission_enabled = true
	_vehicle_marker_mat.emission_energy_multiplier = 0.85
	_vehicle_marker_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var shaft := MeshInstance3D.new()
	var sm := CylinderMesh.new()
	sm.top_radius = 0.10
	sm.bottom_radius = 0.10
	sm.height = 1.5
	sm.radial_segments = 8
	shaft.mesh = sm
	shaft.material_override = _vehicle_marker_mat
	shaft.rotation.x = -PI * 0.5
	shaft.position = Vector3(0.,0.,-0.75)
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vehicle_marker.add_child(shaft)
	var head := MeshInstance3D.new()
	var hm := CylinderMesh.new()
	hm.top_radius = 0.0
	hm.bottom_radius = 0.30
	hm.height = 0.8
	hm.radial_segments = 10
	head.mesh = hm
	head.material_override = _vehicle_marker_mat
	head.rotation.x = -PI * 0.5
	head.position = Vector3(0.,0.,-1.9)
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vehicle_marker.add_child(head)
	_vehicle_marker_label = Label3D.new()
	_vehicle_marker_label.font_size = 48
	_vehicle_marker_label.pixel_size = 0.0045
	_vehicle_marker_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_vehicle_marker_label.no_depth_test = true
	_vehicle_marker_label.outline_size = 10
	_vehicle_marker_label.outline_modulate = Color(0.,0.,0.,0.85)
	_vehicle_marker.add_child(_vehicle_marker_label)

func _vehicle_heading_text(cars:Array,picked:int)->String:
	if picked < 0:
		return "未选中车辆 · 新放朝向：" + ("反向" if _vehicle_reverse else "正向") + "（点车身选中后可掉头）"
	var members := _vehicle_scope_indices(cars,picked)
	if _vehicle_scope == "group" and members.size() > 1:
		var turned := 0
		for index in members:
			if bool(cars[index].get("reverse",false)): turned += 1
		return "选中 %d 号车 · 整编组 %d 辆 · 整体朝向：%s" % [picked+1,members.size(),"反向" if turned*2 > members.size() else "正向"]
	return "选中 %d 号车 · 朝向：%s" % [picked+1,"反向" if bool(cars[picked].get("reverse",false)) else "正向"]

var _vehicle_marker: Node3D
var _vehicle_marker_label: Label3D
var _vehicle_marker_mat: StandardMaterial3D

func place_vehicle(point:Vector3)->void:
	var rail:TrackPath=main_ref.closest_vehicle_rail(point)
	if rail==null:
		_set_status("请先铺设轨道")
		return
	var at:=Yard.station(rail,{"x":point.x,"z":point.z})
	var p:=rail.sample_transform(at).origin
	var reach:=1.85 if _vehicle_mode=="place" else 3.2
	if Vector2(p.x-point.x,p.z-point.z).length()>reach:
		_set_status("请点击轨道" if _vehicle_mode=="place" else "请点击车辆或轨道")
		return
	var cars:Array=doc.scenery.get("vehicles",[])
	if _vehicle_mode=="move":
		var group:=_vehicle_group(cars)
		var hit_group:=_vehicle_hit(rail,cars,at)
		# 点到别的车组：改选它；点到空轨道：把当前选中的整组移过去。
		if hit_group>=0 and not group.has(hit_group):
			_picked_car=hit_group
			_rebuild_panel()
			_set_status("已选中 %d 辆，点击轨道目标位置移动"%Yard.group_indices(rail,cars,hit_group).size())
			return
		if group.is_empty():
			_set_status("先点击要移动的车")
			return
		if not Yard.on_rail(rail,cars[group[0]]):
			_set_status("请选择同一轨段上的位置")
			return
		var moved:=Yard.move_set(rail,cars,group,at)
		if moved.has("error"):
			_set_status(moved.error)
			return
		doc.scenery.vehicles=moved.cars
		main_ref.sync_static_vehicles(doc)
		_checkpoint()
		_rebuild_panel()
		_set_status("已吸附并连挂" if moved.joined else "已移动 %d 辆"%group.size())
		return
	var hit:=_vehicle_hit(rail,cars,at,.3,0.)
	if hit>=0:
		_picked_car=hit
		_rebuild_panel()
		_set_status("已选中该车所在编组")
		return
	var batch:=_saved_set.duplicate(true)
	if batch.is_empty():
		if _vehicle_id.is_empty():return
		var rec: Dictionary = _body_templates.get(_vehicle_id,{"id":_vehicle_id}).duplicate(true)
		rec.reverse = _vehicle_reverse
		batch.append(rec)
	elif _vehicle_reverse:
		batch.reverse()
		for car in batch:car.reverse=not car.reverse
	var result:=Yard.place(rail,cars,batch,at)
	if result.has("error"):
		_set_status(result.error)
		return
	cars.append_array(result.cars)
	_picked_car=cars.size()-1
	doc.scenery.vehicles=cars
	main_ref.sync_static_vehicles(doc)
	_checkpoint()
	_rebuild_panel()
	_set_status(("已吸附 · " if result.joined else "已放置 · ")+str(batch.size())+" 辆")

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

func _open_tree_picker(current: String, group_id: String, props := false, vehicles := false) -> void:
	_close_tree_picker()
	var adding := not group_id.is_empty()
	var excluded := {}
	if adding:
		for member in doc.vegetation_group(group_id).get("members", []):
			excluded[member.id] = true
	var entries: Array = []
	if vehicles:
		for spec in VehicleRegistry.catalog():
			entries.append({"id":spec.id,"display":spec.display_name,"search":(spec.display_name+" "+spec.id+" "+spec.model_name).to_lower(),"spec":spec})
	else:
		entries = _prop_entries() if props else _veg_tree_entries()
	tree_picker = JHRailEditorKit.make_glass_panel(root,JHRailEditorKit.LOOK_PANEL,12,10)
	tree_picker.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	tree_picker.offset_top = 58
	tree_picker.offset_bottom = -10
	tree_picker.offset_right = -10
	tree_picker.offset_left = -clampf(root.size.x-column.size.x-6,210,326)
	tree_picker.set_meta("owner_tab",active_tab)
	var stack := JHRailEditorKit.make_vbox(tree_picker,6)
	var header := JHRailEditorKit.make_hbox(stack,6)
	var title := JHRailEditorKit.make_label(fonts,"选择车辆" if vehicles else "选择景物" if props else ("加入树组" if adding else "选择树种"),15,JHRailEditorKit.COL_TEXT,true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := JHRailEditorKit.GlassIconButton.new()
	close.configure("关闭","close",70,30,JHRailEditorKit.LOOK_BTN,fonts,12,14)
	close.pressed.connect(_close_tree_picker)
	header.add_child(close)
	close.visible = not props and not vehicles
	if props:
		tree_picker.offset_left = -clampf((root.size.x-column.size.x)*0.36,174,300)
	var side := clampf(minf(root.size.y-(396 if props else 260),-tree_picker.offset_left-38),80,288)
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
	if props:
		var controls := JHRailEditorKit.make_vbox(stack,3)
		tree_picker.set_meta("prop_controls",controls)
		_add_prop_control(controls,"Rotation","旋转 (°)",-180,180,1,"%.0f",func(v: float): prop_rotation = v)
		_add_prop_control(controls,"Height","Z 高度 (米)",-20,50,0.05,"%.2f",func(v: float): prop_height = v)
	var search := JHRailEditorKit.make_line_edit(fonts,"",100,13)
	search.placeholder_text = "搜索名称、别名或标签"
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
	if adding:
		stack.add_child(JHRailEditorKit.make_label(fonts,"点选预览，再点同一项加入",11,JHRailEditorKit.COL_MUTED))
	stack.add_child(list)
	if props:
		tree_picker.set_meta("prop_list",list)
		tree_picker.set_meta("prop_search",search)
	var preview := func(index: int):
		var item: Dictionary = list.get_item_metadata(index)
		if vehicles:
			if model.get_meta("spec_id","") != item.id:
				for child in model.get_children():
					model.remove_child(child)
					child.queue_free()
				var stage := Node3D.new()
				model.add_child(stage)
				var bounds := VehicleMeshes.build_meshes(item.spec,stage,true)
				model.set_meta("spec_id",item.id)
				model.set_meta("available",bounds.has_surface())
				if bounds.has_surface():
					camera.size = bounds.size.length()*1.08
					camera.look_at_from_position(bounds.get_center()+Vector3(1,0.28,0.52)*camera.size,bounds.get_center())
			model.visible = true
			caption.text = item.display if model.get_meta("available") else "暂无可用模型"
			view.render_target_update_mode = SubViewport.UPDATE_ONCE
			return
		model.mesh = item.def.get("_mesh") as Mesh
		if model.mesh == null and item.def.get("builder") is Callable:
			var build: Callable = item.def.builder
			if build.is_valid():
				model.mesh = build.call() as Mesh
				if model.mesh != null:
					item.def["_mesh"] = model.mesh
		caption.text = item.display
		if model.mesh != null:
			var box := model.mesh.get_aabb()
			var center := box.get_center()
			camera.size = maxf(0.2,box.size.length()*1.08)
			camera.position = center + Vector3(0.38,0.13,1)*camera.size*1.5
			camera.look_at(center)
		else:
			caption.text = "暂无可用模型"
		view.render_target_update_mode = SubViewport.UPDATE_ONCE
	# Automatic previews (initial layout, search, member removal) never confirm a choice.
	var choice := {"armed": ""}
	var populate := func(query: String):
		choice.armed = ""
		list.clear()
		var term := query.strip_edges().to_lower()
		var selected := 0
		var wanted := _vehicle_id if vehicles else prop_id if props else String(doc.vegetation_tool().get("tree_species","")) if not adding else current
		for entry in entries:
			if excluded.has(entry.id) or (not term.is_empty() and not String(entry.search).contains(term)):
				continue
			var index := list.add_item(entry.display)
			list.set_item_metadata(index,entry)
			if entry.id == wanted:
				selected = index
		if list.item_count == 0:
			model.mesh = null
			view.render_target_update_mode = SubViewport.UPDATE_ONCE
			model.visible = not vehicles
			caption.text = "没有匹配的车辆" if vehicles else "没有匹配的景物" if props else "没有匹配的树种" if not term.is_empty() else ("没有可添加的树种" if adding else "树种目录为空")
			return
		if vehicles and wanted.is_empty() and term.is_empty():
			preview.call(selected)
			if model.get_meta("available",false):
				_vehicle_id = list.get_item_metadata(selected).id
				wanted = _vehicle_id
		if list.get_item_metadata(selected).id == wanted:
			list.select(selected)
			list.ensure_current_is_visible()
		preview.call(selected)
		if props and prop_id.is_empty() and term.is_empty() and model.mesh != null:
			prop_id = String(list.get_item_metadata(selected).id)
	if adding:
		list.item_clicked.connect(func(index: int, _pos: Vector2, button: int):
			if button != MOUSE_BUTTON_LEFT: return
			var id := String(list.get_item_metadata(index).id)
			if choice.armed == id and model.mesh != null:
				excluded[id] = true
				_on_veg_member_add(group_id,id)
				populate.call(search.text)
				return
			list.select(index)
			preview.call(index)
			choice.armed = id if model.mesh != null else ""
		)
	list.item_selected.connect(func(index: int):
		if adding: return
		preview.call(index)
		if vehicles:
			if model.get_meta("available",false):
				_vehicle_id = list.get_item_metadata(index).id
				_saved_set.clear()
				_vehicle_mode = "place"
				_rebuild_panel()
			return
		if model.mesh == null: return
		var id := String(list.get_item_metadata(index).id)
		if props:
			_select_catalog_prop(id)
		else:
			_on_veg_tree_species(id)
	)
	search.text_changed.connect(populate)
	populate.call("")
	# The newly inserted preview can miss UPDATE_ONCE before the panel
	# has a size. Draw the live selection after layout, not a stale index.
	_refresh_picker_after_layout(view,list,preview)

func _select_catalog_prop(id: String) -> void:
	prop_id = id
	prop_index = -1
	prop_tool = "place"
	prop_first = Vector2.INF
	prop_snap = true
	_rebuild_panel()

func _refresh_picker_after_layout(view: SubViewport, list: ItemList, preview: Callable) -> void:
	await RenderingServer.frame_post_draw
	if not is_instance_valid(view) or not view.is_inside_tree() or not is_instance_valid(list):
		return
	var selected := list.get_selected_items()
	if selected.is_empty() and list.item_count > 0:
		preview.call(0)
	elif not selected.is_empty():
		list.ensure_current_is_visible()
		preview.call(selected[0])

var markers: Control
## 首次打开端点编辑默认就是「新增端点」：新线路从铺第一个端点开始，不该先落在移动模式。
var rail_tool := "add"
var paint_speed := 90.0
var remove_span := false
var surface_tool := "extend"
var ground_radius := 5.0

func drawing_ground() -> bool:
	return active_tab=="ground" and surface_tool in ["extend","cut"]
var _drag_point := -1
var _drag_world := Vector2.ZERO
var _drag_origin := Vector2.ZERO
var _drag_height := TrackPath.BASE_Y
var _drag_button := MOUSE_BUTTON_RIGHT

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
			if JHCatalog.is_open_line(doc.route_id) and (i<0 or i>=points.size()-1):
				continue
			var spline := Curve3D.new()
			for j in [i,i+1]:
				var p: Vector2 = points[posmod(j,points.size())]
				var prev: Vector2 = points[posmod(j-1,points.size())]
				var nxt: Vector2 = points[posmod(j+1,points.size())]
				if JHCatalog.is_open_line(doc.route_id):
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

var _origin_id := -1
var _pending_isolated := -1
var _marker_root: Node3D
var _handles := {}

# Match the billboard and the hit test in viewport pixels, even at long range.
func _marker_pixels(cam:Camera3D,id:int)->float:
	var touch:=OS.has_feature("mobile")
	var height:=cam.get_viewport().get_visible_rect().size.y
	var px:=clampf(height*.034,32.,48.) if touch else clampf(height*.024,22.,34.)
	return px*(1.22 if id==_origin_id or id==_drag_point else 1.)

func _marker_world(id: int) -> Vector3:
	var pt := _drag_world if id==_drag_point else doc.rail_pos(id)
	var y := doc.rail_height(id)
	if main_ref != null and main_ref.get("field") != null:
		y = maxf(y,main_ref.field.height_at(pt.x,pt.y))
	return Vector3(pt.x,y+0.18,pt.y)

func _sync_rail_markers() -> void:
	if not markers.visible or not open_state or main_ref == null or main_ref.get("cam_rig")==null:
		if is_instance_valid(_marker_root): _marker_root.hide()
		return
	if not is_instance_valid(_marker_root):
		_marker_root = Node3D.new()
		add_child(_marker_root)
	_marker_root.show()
	var cam:Camera3D=main_ref.cam_rig.cam
	if cam==null:return
	var ids := doc.rail_ids()
	for id in _handles.keys():
		if not ids.has(id):
			_handles[id].queue_free()
			_handles.erase(id)
	for id in ids:
		if not _handles.has(id):
			var handle := MeshInstance3D.new()
			var mesh := ImmediateMesh.new()
			mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			for v in [Vector3.ZERO,Vector3(-0.48,0.88,0),Vector3(0.48,0.88,0)]:
				mesh.surface_add_vertex(v)
			mesh.surface_end()
			var mat := StandardMaterial3D.new()
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			mat.billboard_keep_scale = true
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mat.emission_enabled = true
			mat.emission = Color(0.07,1,0.22)
			handle.mesh = mesh
			handle.material_override = mat
			handle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_marker_root.add_child(handle)
			_handles[id] = handle
		var h: MeshInstance3D = _handles[id]
		h.global_position = _marker_world(id)
		var selected: bool = id==_origin_id or id==_drag_point
		h.material_override.albedo_color = Color(0.82,1,0.22,1) if selected else Color(0.06,1,0.25,0.88)
		var tip:=h.global_position
		h.visible=not cam.is_position_behind(tip)
		if not h.visible:continue
		var px:=cam.unproject_position(tip).distance_to(cam.unproject_position(tip+cam.global_basis.y*.88))
		h.scale=Vector3.ONE*_marker_pixels(cam,id)/maxf(px,.001)

func _reset_rail_selection() -> void:
	_origin_id = -1
	_pending_isolated = -1

func rail_input(event: InputEventMouse,cam: Camera3D) -> bool:
	if event is InputEventMouseMotion and _drag_point==-1:
		return false
	# A marker owns the drag, not the half of the screen it sits in.
	if event is InputEventMouseButton:
		if _drag_point != -1 and event.button_index != _drag_button:
			return false
		if event.button_index != MOUSE_BUTTON_RIGHT:
			if rail_tool != "move" or event.button_index != MOUSE_BUTTON_LEFT:
				return false
			if not event.pressed and _drag_point == -1:
				return false
	var pos := event.position
	var pixel := pos+_drag_origin if _drag_point!=-1 else pos
	var hit = Plane(Vector3.UP,_drag_height if _drag_point != -1 else TrackPath.BASE_Y).intersects_ray(cam.project_ray_origin(pixel),cam.project_ray_normal(pixel))
	if event is InputEventMouseButton and event.pressed:
		var nearest := -1
		var best := INF
		var radius := 28.0 if OS.has_feature("mobile") else 17.0
		for id in doc.rail_ids():
			var tip := _marker_world(id)
			if cam.is_position_behind(tip): continue
			var height := _marker_pixels(cam,id)
			var distance := pos.distance_to(cam.unproject_position(tip)+Vector2.UP*height*.56)
			if distance < maxf(radius,height*.79) and distance < best:
				best = distance
				nearest = id
		if nearest == -1 and event.button_index == MOUSE_BUTTON_LEFT:
			return false
		if rail_tool=="add":
			if nearest!=-1:
				_pending_isolated = -1
				if _origin_id==-1:
					_origin_id = nearest
				elif _origin_id==nearest:
					_origin_id = -1
				elif doc.connect_rail(_origin_id,nearest):
					doc.begin_grade(_origin_id,main_ref.field if main_ref!=null else null)
					_origin_id = -1
					_refresh_branches()
				else:
					_origin_id = -1
					if main_ref!=null and main_ref.hud!=null:
						main_ref.hud.show_toast("端点已连接、道岔已满或铺轨距离不足","error")
				return true
			if hit==null: return true
			var target := Vector2(hit.x,hit.z)

			for id in doc.rail_ids():
				if target.distance_to(doc.rail_pos(id))<1.0: return true
			# 只有真正落地的右键单击才能消费掉刚建好的孤立端头。
			var source := _origin_id
			if source == -1 and doc.rail_nodes.has(_pending_isolated) and doc.rail_neighbors(_pending_isolated).is_empty():
				source = _pending_isolated
			var degree := doc.rail_neighbors(source).size() if source != -1 else -1
			if degree>=3:
				_set_status("该端点已有道岔，请另选端点")
				return true
			if degree==2 and target.distance_to(doc.rail_pos(source))<22:
				_set_status("道岔需预留至少 22 米，请选更远的位置")
				return true
			if source!=-1:
				doc.begin_grade(source,main_ref.field if main_ref!=null else null)
			var created := doc.add_rail_node(target,source)
			_pending_isolated = created if source == -1 else -1
			_origin_id = -1
			var again := "再双击空地可连接" if OS.has_feature("mobile") else "再点空地可连接"
			_set_status("已创建独立端点，" + again if degree<0 else ("已创建道岔支线" if degree==2 else "已延伸铁路"))
			_refresh_branches()
		elif nearest!=-1:
			if rail_tool=="delete":
				if nearest<0:
					doc.detach_rail_node(nearest)
					_refresh_branches()
				elif doc.control_points.size()>8:
					selected_point = doc.remove_point(nearest)
					_commit_endpoint()
			else:
				_drag_point = nearest
				_drag_world = doc.rail_pos(nearest)
				_drag_button = event.button_index
				_drag_height = _marker_world(nearest).y
				_drag_origin = cam.unproject_position(Vector3(_drag_world.x,_drag_height,_drag_world.y))-pos
		return true
	if _drag_point!=-1:
		if hit!=null:
			_drag_world = Vector2(hit.x,hit.z)
		if event is InputEventMouseButton and not event.pressed:
			var idx := _drag_point
			_drag_point = -1
			for id in doc.rail_ids():
				if id!=idx and doc.rail_pos(id).distance_to(_drag_world)<1: return true
			if idx<0:
				doc.rail_nodes[idx] = _drag_world
				_refresh_branches()
			else:
				selected_point = idx
				doc.move_point(idx,_drag_world.x,_drag_world.y)
				_commit_endpoint()
	return true

func _refresh_branches() -> void:
	_checkpoint.call_deferred()
	var edit := panel_content.find_child("RailElevation",true,false) as LineEdit
	if edit!=null and doc.rail_datum!=null: edit.text = str(doc.rail_datum)
	if plan != null: plan.queue_redraw()
	if main_ref != null and main_ref.has_method("sync_rail_links"):
		main_ref.sync_rail_links(doc)

func _commit_endpoint() -> void:
	plan.set_points(doc.control_points,selected_point)
	_preview_route(true)
	_set_status("已更新端点 P%d" % (selected_point+1))

func _update_prop() -> void:
	var records: Array = doc.scenery.get("placed",[])
	if prop_index<0 or prop_index>=records.size(): return
	var rec: Dictionary = records[prop_index]
	rec.rot = prop_rotation
	rec.height = prop_height
	rec.snap = prop_snap
	main_ref.sync_props(doc)

func _prop_stroke(path: Array) -> void:
	if prop_tool == "erase":
		var areas: Array = doc.scenery.get_or_add("prop_clear", [])
		for p in path:
			areas.append({"x":p[0],"z":p[1],"r":water_radius})
		main_ref.scenery.set_prop_clear(areas)
	var items: Array = doc.scenery.get_or_add("placed",[])
	var a := Vector2(path[0][0],path[0][1])
	var b := Vector2(path.back()[0],path.back()[1])
	if prop_tool in ["pick","erase"]:
		var best := 12.0
		prop_index = -1
		for i in range(items.size()-1,-1,-1):
			var rec: Dictionary = items[i]
			var pos := Vector2(rec.x,rec.z)
			var end := Vector2(rec.get("bx",pos.x),rec.get("bz",pos.y))
			for p in path:
				var pt := Vector2(p[0],p[1])
				var dist := pt.distance_to(Geometry2D.get_closest_point_to_segment(pt,pos,end))
				if prop_tool=="erase" and dist<=water_radius:
					items.remove_at(i)
					break
				if prop_tool=="pick" and dist<best:
					prop_index = i
					best = dist
		if prop_index>=0:
			var rec: Dictionary = items[prop_index]
			prop_id = rec.id
			prop_rotation = rec.rot
			prop_height = rec.height
			prop_snap = rec.snap
	elif prop_tool in ["start","end"] and prop_index>=0:
		var rec: Dictionary = items[prop_index]
		if prop_tool=="start":
			rec.x = b.x
			rec.z = b.y
		else:
			rec.bx = b.x
			rec.bz = b.y
		rec.rot = 0
		prop_rotation = 0
		prop_tool = "pick"
	else:
		if prop_id=="": return
		var def: Dictionary = main_ref.scenery.catalog.get(prop_id,{})
		if SceneryGenerator.supports_prop(def,"endpoints"):
			if prop_first!=Vector2.INF:
				a = prop_first
			if a.distance_to(b)<0.5:
				prop_first = a
				return
			prop_first = Vector2.INF
		else:
			b = a
		items.append({"id":prop_id,"x":a.x,"z":a.y,"bx":b.x,"bz":b.y,"rot":prop_rotation,"height":prop_height,"snap":prop_snap})
		prop_index = items.size()-1
	main_ref.sync_props(doc)
	_rebuild_panel()
