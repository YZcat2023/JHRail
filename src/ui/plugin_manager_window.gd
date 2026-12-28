class_name JHRailPluginManagerWindow
extends Window
## 独立白底插件管理窗口：
## - 不嵌入控制中心侧栏，点击首页/设置入口直接弹出系统窗口；
## - 统一内容插件与自定义界面，支持搜索、分类、来源/状态/依赖筛选；
## - 自定义分组、收藏、多选批量启停、详情诊断、重新扫描、导入与移入暂存。

signal window_state_changed

const UI_STATE_PATH := "user://plugin_manager_ui.json"
const TRASH_DIR := "user://_plugin_manager_trash"
const WINDOW_MIN := Vector2i(960, 640)
const THUMB_CACHE_DIR := "user://plugin_manager_thumbs"
const VIEW_GRID := "grid"
const VIEW_LIST := "list"
const TYPE_CONTENT := "content"
const TYPE_MOD := "mod"
const TYPE_TABS := ["全部类型", "内容插件", "自定义界面"]
const STATUS_TABS := ["全部状态", "已启用", "未启用", "不可用", "有错误"]
const SOURCE_TABS := ["全部来源", "项目内置", "用户安装"]
const DEP_TABS := ["全部依赖", "有依赖", "被依赖", "无依赖"]
const SORT_TABS := ["名称", "版本", "状态", "作者", "错误数"]
const AUTO_GROUPS := [
	{"id": "all", "label": "全部插件", "section": "状态"},
	{"id": "enabled", "label": "已启用", "section": "状态"},
	{"id": "disabled", "label": "未启用", "section": "状态"},
	{"id": "invalid", "label": "不可用", "section": "状态"},
	{"id": "errors", "label": "有错误", "section": "状态"},
	{"id": "favorites", "label": "收藏", "section": "状态"},
	{"id": "builtin_source", "label": "项目内置", "section": "来源"},
	{"id": "user_source", "label": "用户安装", "section": "来源"},
	{"id": "has_deps", "label": "有依赖", "section": "依赖"},
	{"id": "depended", "label": "被其它插件依赖", "section": "依赖"},
]
const CATEGORY_ORDER := ["景物与扩展", "建筑与城市", "植被与树林", "车辆与编组", "信号与闭塞", "界面与风格", "音频", "工具", "其他"]

var manager: PluginManager
var gui_mods: JHRailGuiModManager
var main_ref = null

var ui_state: Dictionary = {}
var ui_state_path := UI_STATE_PATH
var entries: Array = []
var filtered_entries: Array = []
var selected_keys: Dictionary = {}
var active_key := ""
var active_group := "all"
var search_text := ""
var type_filter := 0
var status_filter := 0
var source_filter := 0
var category_filter := 0
var dep_filter := 0
var sort_mode := 0
var view_mode := VIEW_GRID
var show_thumbnails := true
var _syncing_filters := false
var _group_buttons: Dictionary = {}
var nav_group: ButtonGroup
var _custom_group_rows: Array = []
var _import_kind := TYPE_CONTENT
var _pending_remove_key := ""
var _status_clear_timer := 0.0
var _window_ready := false
var _dbg_header: Control
var _dbg_buttons: Control
var _scene_layer: CanvasLayer
var _embedded_open := false

var root: Control
var ui_theme: Theme
var font_ui: SystemFont
var title_label: Label
var subtitle_label: Label
var stats_label: Label
var search_edit: LineEdit
var type_option: OptionButton
var status_option: OptionButton
var source_option: OptionButton
var category_option: OptionButton
var dep_option: OptionButton
var sort_option: OptionButton
var favorite_check: CheckBox
var group_scroll_box: VBoxContainer
var list_summary: Label
var list_box: VBoxContainer
var detail_box: VBoxContainer
var detail_title: Label
var status_label: Label
var new_group_edit: LineEdit
var import_dialog: FileDialog
var confirm_dialog: ConfirmationDialog
var context_menu: PopupMenu
var _context_key := ""
var type_list: Array = []
var nav_caption: Label
var status_list: Array = []
var source_list: Array = []
var category_list: Array = []
var dep_list: Array = []
var sort_list: Array = []
var type_buttons: Array = []
var status_buttons: Array = []
var filter_toggle: Button
var view_grid_button: Button
var view_list_button: Button
var thumbnail_check: CheckBox
var grid_box: HFlowContainer
var list_rows: VBoxContainer
var content_host: Control
var detail_drawer: JHRailFrostPanel
var detail_scrim: ColorRect
var detail_close_button: Button
var batch_bar: JHRailFrostPanel
var batch_summary: Label
var type_group: ButtonGroup
var status_group: ButtonGroup
var _detail_open := false
var _thumb_textures: Dictionary = {}
var _preview_queue: Array = []
var _preview_busy := false
var _thumb_viewport: SubViewport
var _thumb_world: Node3D
var _thumb_camera: Camera3D
var _thumb_mesh_instance: MeshInstance3D
var _detail_preview_rect: TextureRect
var _prop_view: Dictionary = {}
var _prop_textures: Dictionary = {}
var _prop_metrics: Dictionary = {}
var _prop_rendering: Dictionary = {}
var editor_dialog: JHRailPluginEditorDialog
var export_dialog: FileDialog
var _export_key := ""


const Acrylic = preload("res://src/ui/plugin_acrylic.gd")

class LibraryCover extends Control:
	var gradient: GradientTexture2D
	var accent := Color("#6fd7d2")
	var seed_value := 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		gradient = GradientTexture2D.new()
		gradient.width = 256
		gradient.height = 144
		gradient.fill_from = Vector2(0.0, 0.0)
		gradient.fill_to = Vector2(1.0, 1.0)

	func configure(p_seed: int, p_accent: Color) -> void:
		seed_value = p_seed
		accent = p_accent
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		g.colors = PackedColorArray([
			accent.darkened(0.74), accent.darkened(0.42), Color("#0b2029")
		])
		gradient.gradient = g
		queue_redraw()

	func _draw() -> void:
		draw_texture_rect(gradient, Rect2(Vector2.ZERO, size), false)
		Acrylic.landscape(self, seed_value, accent)


func set_ui_state_path(path: String) -> void:
	ui_state_path = path


func setup(p_manager: PluginManager, p_gui_mods: JHRailGuiModManager, p_main = null) -> void:
	manager = p_manager
	gui_mods = p_gui_mods
	main_ref = p_main
	title = "JHRail · 插件管理"
	# 主程序开了 canvas_items 拉伸；子窗口必须关掉内容缩放，否则布局会按 1.5 倍画而窗口只有 0.68 倍大，右下角被裁掉。
	content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	content_scale_factor = 1.0
	size = Vector2i(1240, 820)
	min_size = WINDOW_MIN
	unresizable = false
	borderless = false
	transparent = false
	# 作为主窗口的附属窗口：始终在主窗口之上，避免被驾驶画面盖住。
	transient = true
	exclusive = false
	unresizable = false
	always_on_top = false
	close_requested.connect(close_window)
	if not size_changed.is_connected(_on_window_size_changed):
		size_changed.connect(_on_window_size_changed)
	_load_ui_state()
	_build_theme()
	_build_ui()
	_build_import_dialogs()
	_connect_managers()
	_apply_saved_filters()
	refresh_all(false)
	_restore_window_state()
	_window_ready = true
	visible = false


func _connect_managers() -> void:
	if manager != null and not manager.changed.is_connected(_on_plugins_changed):
		manager.changed.connect(_on_plugins_changed)
	if gui_mods != null and not gui_mods.changed.is_connected(_on_mods_changed):
		gui_mods.changed.connect(_on_mods_changed)


func _on_plugins_changed() -> void:
	if visible:
		refresh_all(true)


func _on_mods_changed() -> void:
	if visible:
		refresh_all(true)


func open_window() -> void:
	if root == null:
		return
	if not visible:
		_restore_window_state()
		refresh_all(false)
		visible = true
		print("[plugins] 插件管理窗口 visible=%s pos=%s size=%s 可视=%s 屏幕=%s 缩放=%s dswin=%s embed=%s" % [visible, position, size, get_visible_rect().size, DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen()), DisplayServer.screen_get_scale(DisplayServer.window_get_current_screen()), DisplayServer.window_get_size(get_window_id()), get_tree().root.gui_embed_subwindows])
	await get_tree().process_frame
	if _dbg_header != null and _dbg_buttons != null:
		print("[plugins] header=%s buttons=%s n=%d vis=%s" % [_dbg_header.get_global_rect(), _dbg_buttons.get_global_rect(), _dbg_buttons.get_child_count(), _dbg_buttons.visible])
	grab_focus()
	search_edit.grab_focus()
	status_label.text = "就绪：启停、分组和筛选改动即时保存。"


## 手机端没有子窗口（Android 上 create_sub_window 直接报错，窗口根本不会出现）：
## 把同一份内容搬进主视口的 CanvasLayer，画在当前窗口里，其余逻辑完全复用。
func embed_into(host: Node) -> void:
	if root == null:
		return
	if _scene_layer == null:
		_scene_layer = CanvasLayer.new()
		_scene_layer.name = "PluginManagerEmbedded"
		_scene_layer.layer = 60
		host.add_child(_scene_layer)
		var parent := root.get_parent()
		if parent != null:
			parent.remove_child(root)
		_scene_layer.add_child(root)
		print("[插件] 手机端改为内嵌绘制（无子窗口）")
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.visible = true
	for c in get_children():
		if c is Window:
			remove_child(c)
			root.add_child(c)
	if not _embedded_open:
		_embedded_open = true
		_restore_window_state()
		refresh_all(false)
		if status_label != null:
			status_label.text = "就绪：启停、分组和筛选改动即时保存。"
	window_state_changed.emit()

func close_window() -> void:
	_save_window_state()
	_save_ui_state()
	_close_detail_drawer()
	visible = false
	if _scene_layer != null and root != null:
		root.visible = false
	_embedded_open = false
	window_state_changed.emit()


func is_open() -> bool:
	if _scene_layer != null and root != null:
		return root.visible
	return visible


func _on_window_size_changed() -> void:
	if _window_ready and visible:
		_save_window_state()


func _process(delta: float) -> void:
	if _status_clear_timer > 0.0:
		_status_clear_timer -= delta
		if _status_clear_timer <= 0.0 and status_label != null:
			status_label.text = "就绪：启停、分组和筛选改动即时保存。"
	_pump_preview_queue()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		if ke.keycode == KEY_ESCAPE:
			if search_edit != null and search_edit.has_focus():
				list_box.grab_focus()
				get_viewport().set_input_as_handled()
			elif _detail_open:
				_close_detail_drawer()
				get_viewport().set_input_as_handled()
			else:
				close_window()
				get_viewport().set_input_as_handled()
			return
		if ke.keycode == KEY_F5:
			_rescan_all()
			get_viewport().set_input_as_handled()
			return
		if ke.keycode == KEY_F and (ke.ctrl_pressed or ke.meta_pressed):
			search_edit.grab_focus()
			search_edit.select_all()
			get_viewport().set_input_as_handled()


func _build_theme() -> void:
	font_ui = SystemFont.new()
	font_ui.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans SC", "Segoe UI"])
	font_ui.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	ui_theme = Theme.new()
	ui_theme.default_font = font_ui
	ui_theme.default_font_size = 14

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(1, 1, 1, 0.84)
	normal.border_color = Color(0.69, 0.80, 0.85, 0.52)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(10)
	normal.content_margin_left = 12.0
	normal.content_margin_right = 12.0
	normal.content_margin_top = 7.0
	normal.content_margin_bottom = 7.0
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.91, 0.97, 0.99, 0.94)
	hover.border_color = Color(0.35, 0.78, 0.80, 0.80)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.80, 0.93, 0.95, 0.95)
	pressed.border_color = Color(0.30, 0.72, 0.75, 0.95)
	var focus := normal.duplicate() as StyleBoxFlat
	focus.border_color = Color(0.29, 0.77, 0.82)
	focus.set_border_width_all(2)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.90, 0.93, 0.94, 0.58)
	disabled.border_color = Color(0.78, 0.84, 0.86, 0.42)
	for cls in ["Button", "OptionButton", "MenuButton"]:
		ui_theme.set_stylebox("normal", cls, normal)
		ui_theme.set_stylebox("hover", cls, hover)
		ui_theme.set_stylebox("pressed", cls, pressed)
		ui_theme.set_stylebox("focus", cls, focus)
		ui_theme.set_stylebox("disabled", cls, disabled)
		ui_theme.set_color("font_color", cls, Color(0.08, 0.18, 0.22))
		ui_theme.set_color("font_hover_color", cls, Color(0.04, 0.12, 0.15))
		ui_theme.set_color("font_pressed_color", cls, Color(0.02, 0.08, 0.10))
		ui_theme.set_color("font_disabled_color", cls, Color(0.49, 0.57, 0.60))
		ui_theme.set_font_size("font_size", cls, 13)

	var edit := normal.duplicate() as StyleBoxFlat
	edit.bg_color = Color(0.98, 0.995, 1, 0.88)
	edit.content_margin_left = 12.0
	edit.content_margin_right = 12.0
	ui_theme.set_stylebox("normal", "LineEdit", edit)
	ui_theme.set_stylebox("focus", "LineEdit", focus)
	ui_theme.set_stylebox("normal", "SpinBox", edit)
	ui_theme.set_color("font_color", "LineEdit", Color(0.05, 0.14, 0.18))
	ui_theme.set_color("font_placeholder_color", "LineEdit", Color(0.42, 0.53, 0.58))
	ui_theme.set_color("caret_color", "LineEdit", Color(0.12, 0.55, 0.60))
	ui_theme.set_font_size("font_size", "LineEdit", 14)
	ui_theme.set_color("font_color", "Label", Color(0.08, 0.18, 0.22))
	ui_theme.set_color("font_color", "CheckBox", Color(0.08, 0.18, 0.22))
	ui_theme.set_color("font_color", "CheckButton", Color(0.08, 0.18, 0.22))
	ui_theme.set_color("font_color", "RichTextLabel", Color(0.08, 0.18, 0.22))
	ui_theme.set_color("default_color", "RichTextLabel", Color(0.08, 0.18, 0.22))
	ui_theme.set_font_size("font_size", "Label", 14)
	ui_theme.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	ui_theme.set_stylebox("panel", "HSplitContainer", StyleBoxEmpty.new())
	ui_theme.set_stylebox("panel", "PanelContainer", StyleBoxEmpty.new())


func _build_ui() -> void:
	root = Control.new()
	root.name = "PluginManagerRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = ui_theme
	add_child(root)

	Acrylic.style(ui_theme)
	var backdrop := Acrylic.backdrop()
	backdrop.name = "PluginLibraryBackdrop"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 12)
	root.add_child(margin)

	var shell := HBoxContainer.new()
	shell.add_theme_constant_override("separation", 12)
	margin.add_child(shell)

	# ---------- 左侧深色玻璃导航 ----------
	var left := _glass_panel(true, 16.0, 14.0, 24.0)
	left.custom_minimum_size.x = 236
	shell.add_child(left)
	var left_v := VBoxContainer.new()
	left_v.add_theme_constant_override("separation", 9)
	left_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(left_v)

	var brand_row := HBoxContainer.new()
	brand_row.add_theme_constant_override("separation", 8)
	left_v.add_child(brand_row)
	var brand := _label("JHRail", 24, Color(0.84, 0.97, 1.0))
	brand_row.add_child(brand)
	var brand_pill := _label("PLUGINS", 9, Color(0.43, 0.91, 0.89))
	brand_pill.add_theme_stylebox_override("normal", _chip_style(Color(0.43, 0.91, 0.89)))
	brand_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_row.add_child(brand_pill)
	left_v.add_child(_label("插件库 · 扩展与界面", 11, Color(0.61, 0.78, 0.82)))
	left_v.add_child(_hrule(Color(1, 1, 1, 0.12)))
	left_v.add_child(_label("浏览", 10, Color(0.48, 0.67, 0.71)))

	group_scroll_box = VBoxContainer.new()
	group_scroll_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group_scroll_box.add_theme_constant_override("separation", 3)
	var group_scroll := ScrollContainer.new()
	group_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	group_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	group_scroll.add_child(group_scroll_box)
	left_v.add_child(group_scroll)

	var new_row := HBoxContainer.new()
	new_row.add_theme_constant_override("separation", 5)
	left_v.add_child(new_row)
	new_group_edit = LineEdit.new()
	new_group_edit.placeholder_text = "新分组名称"
	new_group_edit.custom_minimum_size.y = 32
	new_group_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	new_group_edit.add_theme_stylebox_override("normal", _dark_edit_style())
	new_group_edit.add_theme_stylebox_override("focus", _dark_edit_style(true))
	new_group_edit.add_theme_color_override("font_color", Color(0.84, 0.94, 0.96))
	new_group_edit.add_theme_color_override("font_placeholder_color", Color(0.44, 0.62, 0.66))
	new_group_edit.text_submitted.connect(func(_t: String) -> void: _create_group(new_group_edit.text))
	new_row.add_child(new_group_edit)
	var add_group := _dark_button("新建", 50, 32)
	add_group.pressed.connect(func() -> void: _create_group(new_group_edit.text))
	new_row.add_child(add_group)
	left_v.add_child(_hrule(Color(1, 1, 1, 0.10)))
	nav_caption = _label("正在读取插件…", 10, Color(0.48, 0.67, 0.71), true)
	left_v.add_child(nav_caption)

	# ---------- 右侧内容 ----------
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 9)
	shell.add_child(right)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	right.add_child(header)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 1)
	header.add_child(title_box)
	title_label = _label("插件库", 26, Color(0.90, 0.98, 1.0))
	title_box.add_child(title_label)
	subtitle_label = _label("已安装的内容插件与界面修改器", 12, Color(0.64, 0.78, 0.82))
	title_box.add_child(subtitle_label)
	stats_label = _label("正在读取插件目录…", 11, Color(0.52, 0.70, 0.75))
	title_box.add_child(stats_label)
	var header_buttons := HBoxContainer.new()
	header_buttons.alignment = BoxContainer.ALIGNMENT_END
	header_buttons.add_theme_constant_override("separation", 7)
	header_buttons.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(header_buttons)
	_dbg_header = header
	_dbg_buttons = header_buttons
	var rescan := _button("重新扫描", 88, 32)
	rescan.pressed.connect(_rescan_all)
	header_buttons.add_child(rescan)
	var create_plugin := _button("新建插件", 92, 32)
	create_plugin.tooltip_text = "用自己的 GLB 模型新建插件"
	create_plugin.pressed.connect(_open_create_dialog)
	header_buttons.add_child(create_plugin)
	var import_content := _button("导入插件包", 108, 32)
	import_content.tooltip_text = "支持插件目录、.JHR 包，或直接选 GLB 走新建向导"
	import_content.pressed.connect(_open_import.bind(TYPE_CONTENT))
	header_buttons.add_child(import_content)
	var import_mod := _button("导入界面修改器", 124, 32)
	import_mod.pressed.connect(_open_import.bind(TYPE_MOD))
	header_buttons.add_child(import_mod)

	var filter_card := _glass_panel(false, 14.0, 12.0, 22.0)
	right.add_child(filter_card)
	var filter_v := VBoxContainer.new()
	filter_v.add_theme_constant_override("separation", 7)
	filter_card.add_child(filter_v)
	var search_row := HBoxContainer.new()
	search_row.add_theme_constant_override("separation", 8)
	filter_v.add_child(search_row)
	search_edit = LineEdit.new()
	search_edit.placeholder_text = "搜索名称、ID、作者、描述或标签"
	search_edit.clear_button_enabled = true
	search_edit.custom_minimum_size = Vector2(0, 34)
	search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_edit.text_changed.connect(_on_search_changed)
	search_row.add_child(search_edit)
	favorite_check = CheckBox.new()
	favorite_check.text = "只看收藏"
	favorite_check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	favorite_check.toggled.connect(_on_favorite_filter)
	search_row.add_child(favorite_check)

	filter_toggle = _button("更多筛选", 92, 32)
	filter_toggle.toggle_mode = true
	search_row.add_child(filter_toggle)
	var filter_row := HFlowContainer.new()
	filter_row.add_theme_constant_override("h_separation", 6)
	filter_row.add_theme_constant_override("v_separation", 6)
	filter_v.add_child(filter_row)
	type_group = ButtonGroup.new()
	status_group = ButtonGroup.new()
	type_buttons.clear()
	for i in TYPE_TABS.size():
		var b := _filter_pill(TYPE_TABS[i], "type", i)
		type_buttons.append(b)
		filter_row.add_child(b)
	var advanced := HFlowContainer.new()
	advanced.add_theme_constant_override("h_separation", 6)
	advanced.add_theme_constant_override("v_separation", 6)
	filter_v.add_child(advanced)
	advanced.visible = status_filter != 0 or source_filter != 0 or dep_filter != 0
	filter_toggle.button_pressed = advanced.visible
	filter_toggle.toggled.connect(func(on: bool): advanced.visible = on)
	status_buttons.clear()
	for i in STATUS_TABS.size():
		var b2 := _filter_pill(STATUS_TABS[i], "status", i)
		status_buttons.append(b2)
		advanced.add_child(b2)
	source_option = _filter_option(SOURCE_TABS, 118)
	source_option.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	source_option.item_selected.connect(_on_source_filter)
	advanced.add_child(source_option)
	category_option = _filter_option(["全部分类"], 130)
	category_option.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	category_option.item_selected.connect(_on_category_filter)
	filter_row.add_child(category_option)
	dep_option = _filter_option(DEP_TABS, 116)
	dep_option.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dep_option.item_selected.connect(_on_dep_filter)
	advanced.add_child(dep_option)
	sort_option = _filter_option(SORT_TABS, 104)
	sort_option.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sort_option.item_selected.connect(_on_sort_filter)
	filter_row.add_child(sort_option)

	content_host = Control.new()
	content_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(content_host)

	var content_v := VBoxContainer.new()
	content_v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content_v.add_theme_constant_override("separation", 7)
	content_host.add_child(content_v)
	var center_head := HBoxContainer.new()
	center_head.add_theme_constant_override("separation", 8)
	content_v.add_child(center_head)
	list_summary = _label("显示 0 / 共 0", 12, Color(0.63, 0.77, 0.81))
	list_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_head.add_child(list_summary)
	var view_label := _label("展示", 10, Color(0.56, 0.71, 0.75))
	view_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	center_head.add_child(view_label)
	view_grid_button = _view_mode_button("▦", VIEW_GRID)
	center_head.add_child(view_grid_button)
	view_list_button = _view_mode_button("☰", VIEW_LIST)
	center_head.add_child(view_list_button)
	thumbnail_check = CheckBox.new()
	thumbnail_check.text = "显示缩略图"
	thumbnail_check.button_pressed = show_thumbnails
	thumbnail_check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	thumbnail_check.toggled.connect(_on_thumbnail_toggle)
	center_head.add_child(thumbnail_check)

	var list_scroll := ScrollContainer.new()
	list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content_v.add_child(list_scroll)
	list_box = VBoxContainer.new()
	list_box.name = "PluginEntryList"
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 8)
	list_scroll.add_child(list_box)
	grid_box = HFlowContainer.new()
	grid_box.name = "PluginGrid"
	grid_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_box.add_theme_constant_override("h_separation", 10)
	grid_box.add_theme_constant_override("v_separation", 10)
	list_box.add_child(grid_box)
	grid_box.resized.connect(Acrylic.fit_cards.bind(grid_box))
	list_rows = VBoxContainer.new()
	list_rows.name = "PluginRows"
	list_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_rows.add_theme_constant_override("separation", 7)
	list_rows.visible = false
	list_box.add_child(list_rows)

	batch_bar = _glass_panel(false, 12.0, 8.0, 18.0)
	batch_bar.anchor_left = 0.5
	batch_bar.anchor_right = 0.5
	batch_bar.anchor_top = 1.0
	batch_bar.anchor_bottom = 1.0
	batch_bar.offset_left = -330
	batch_bar.offset_right = 330
	batch_bar.offset_top = -58
	batch_bar.offset_bottom = -10
	batch_bar.visible = false
	content_host.add_child(batch_bar)
	var batch_h := HBoxContainer.new()
	batch_h.add_theme_constant_override("separation", 7)
	batch_bar.add_child(batch_h)
	_build_batch_bar(batch_h)

	detail_scrim = ColorRect.new()
	detail_scrim.color = Color(0.02, 0.08, 0.10, 0.34)
	detail_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	detail_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	detail_scrim.visible = false
	detail_scrim.gui_input.connect(_on_detail_scrim_input)
	content_host.add_child(detail_scrim)

	detail_drawer = _glass_panel(false, 16.0, 14.0, 22.0)
	detail_drawer.name = "PluginDetailDrawer"
	detail_drawer.anchor_left = 1.0
	detail_drawer.anchor_top = 0.0
	detail_drawer.anchor_right = 1.0
	detail_drawer.anchor_bottom = 1.0
	detail_drawer.offset_left = 0
	detail_drawer.offset_right = 420
	detail_drawer.offset_top = 0
	detail_drawer.offset_bottom = 0
	detail_drawer.visible = false
	content_host.add_child(detail_drawer)
	var drawer_v := VBoxContainer.new()
	drawer_v.add_theme_constant_override("separation", 8)
	drawer_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drawer_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_drawer.add_child(drawer_v)
	var drawer_head := HBoxContainer.new()
	drawer_head.add_theme_constant_override("separation", 6)
	drawer_v.add_child(drawer_head)
	detail_title = _label("插件详情", 18, Color(0.08, 0.18, 0.22))
	detail_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drawer_head.add_child(detail_title)
	detail_close_button = _button("×", 32, 30)
	detail_close_button.tooltip_text = "关闭详情"
	detail_close_button.pressed.connect(_close_detail_drawer)
	drawer_head.add_child(detail_close_button)
	drawer_v.add_child(_hrule(Color(0.10, 0.24, 0.28, 0.18)))
	var detail_scroll := ScrollContainer.new()
	detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	drawer_v.add_child(detail_scroll)
	detail_box = VBoxContainer.new()
	detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_box.add_theme_constant_override("separation", 9)
	detail_scroll.add_child(detail_box)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	right.add_child(footer)
	status_label = _label("就绪：启停、分组和筛选改动即时保存。", 11, Color(0.55, 0.70, 0.74))
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(status_label)
	var close_btn := _button("关闭窗口", 92, 30)
	close_btn.pressed.connect(close_window)
	footer.add_child(close_btn)

	rebuild_group_nav()
	rebuild_category_filter()
	_update_view_buttons()


func _glass_panel(dark: bool, mx: float, my: float, radius: float) -> JHRailFrostPanel:
	var p := JHRailFrostPanel.new()
	if dark:
		p.set_glass(Color(0.02, 0.075, 0.10), 0.84, 0.74, radius, 18.0, 0.38, 0.14)
	else:
		p.set_glass(Color(0.89, 0.96, 0.99), 0.79, 0.88, radius, 22.0, 0.54, 0.12)
	p._install_layout_box(mx, my)
	return p


func _hrule(color: Color) -> Control:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _dark_edit_style(focus: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.08)
	sb.border_color = Color(0.43, 0.90, 0.89, 0.55) if focus else Color(1, 1, 1, 0.14)
	sb.set_border_width_all(1 if not focus else 2)
	sb.set_corner_radius_all(9)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	return sb


func _dark_button(text: String, width: float, height: float) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, height)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(1, 1, 1, 0.09)
	normal.border_color = Color(1, 1, 1, 0.16)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 8.0
	normal.content_margin_right = 8.0
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.44, 0.92, 0.91, 0.18)
	hover.border_color = Color(0.50, 0.93, 0.91, 0.48)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.44, 0.92, 0.91, 0.28)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, hover if state == "hover" else (pressed if state == "pressed" else normal))
	b.add_theme_color_override("font_color", Color(0.82, 0.95, 0.97))
	b.add_theme_color_override("font_hover_color", Color(0.95, 1.0, 1.0))
	b.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
	return b


func _filter_pill(text: String, kind: String, index: int) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(0, 28)
	b.focus_mode = Control.FOCUS_ALL
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var group := type_group if kind == "type" else status_group
	b.button_group = group
	b.button_pressed = (type_filter if kind == "type" else status_filter) == index
	b.pressed.connect(_on_filter_pill.bind(kind, index))
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_stylebox_override("normal", _pill_style(false))
	b.add_theme_stylebox_override("hover", _pill_style(false, true))
	b.add_theme_stylebox_override("pressed", _pill_style(true))
	b.add_theme_stylebox_override("focus", _pill_style(true))
	b.add_theme_color_override("font_color", Color(0.24, 0.37, 0.41))
	b.add_theme_color_override("font_hover_color", Color(0.06, 0.20, 0.24))
	b.add_theme_color_override("font_pressed_color", Color(0.03, 0.16, 0.18))
	return b


func _pill_style(active: bool, hover: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.42, 0.91, 0.89, 0.24) if active else (Color(1, 1, 1, 0.50) if hover else Color(1, 1, 1, 0.30))
	sb.border_color = Color(0.39, 0.86, 0.85, 0.72) if active else Color(1, 1, 1, 0.30)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	return sb


func _view_mode_button(glyph: String, mode: String) -> Button:
	var b := Button.new()
	b.text = glyph
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(34, 30)
	b.tooltip_text = "网格（缩略图）" if mode == VIEW_GRID else "列表（无缩略图）"
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(_on_view_mode.bind(mode))
	b.add_theme_font_size_override("font_size", 15)
	return b


func _on_filter_pill(kind: String, index: int) -> void:
	if kind == "type":
		type_filter = index
	else:
		status_filter = index
	_save_filters()
	refresh_list()


func _on_view_mode(mode: String) -> void:
	view_mode = VIEW_LIST if mode == VIEW_LIST else VIEW_GRID
	_save_filters()
	_update_view_buttons()
	refresh_list()


func _on_thumbnail_toggle(pressed: bool) -> void:
	show_thumbnails = pressed
	_save_filters()
	refresh_list()


func _update_view_buttons() -> void:
	if view_grid_button != null:
		view_grid_button.set_pressed_no_signal(view_mode == VIEW_GRID)
	if view_list_button != null:
		view_list_button.set_pressed_no_signal(view_mode == VIEW_LIST)
	if thumbnail_check != null:
		thumbnail_check.button_pressed = show_thumbnails
		thumbnail_check.disabled = view_mode != VIEW_GRID
	if grid_box != null:
		grid_box.visible = view_mode == VIEW_GRID
	if list_rows != null:
		list_rows.visible = view_mode == VIEW_LIST


func _build_batch_bar(parent: HBoxContainer) -> void:
	batch_summary = _label("已选 0 个", 12, Color(0.08, 0.18, 0.22))
	batch_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(batch_summary)
	var enable := _button("启用", 58, 30)
	enable.pressed.connect(_batch_set_enabled.bind(true))
	parent.add_child(enable)
	var disable := _button("停用", 58, 30)
	disable.pressed.connect(_batch_set_enabled.bind(false))
	parent.add_child(disable)
	var clear := _button("清空", 58, 30)
	clear.pressed.connect(_clear_selection)
	parent.add_child(clear)


func _close_detail_drawer() -> void:
	_detail_open = false
	if detail_scrim != null:
		detail_scrim.visible = false
	if detail_drawer == null or not detail_drawer.visible:
		return
	var tween := create_tween().set_parallel(true)
	tween.tween_property(detail_drawer, "offset_left", 0, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_property(detail_drawer, "offset_right", 420, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tween.tween_property(detail_drawer, "modulate:a", 0.0, 0.14)
	tween.chain().tween_callback(func() -> void: detail_drawer.visible = false)


func _on_detail_scrim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		_close_detail_drawer()


func _label(text: String, font_size: int = 14, color: Color = Color(0.12, 0.15, 0.19), wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font_ui)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.custom_minimum_size = Vector2(0, 0)
	return l


func _button(text: String, width: float = 0.0, height: float = 32.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, height)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


func _filter_option(items: Array, width: float) -> OptionButton:
	var o := OptionButton.new()
	o.custom_minimum_size = Vector2(width, 34)
	o.focus_mode = Control.FOCUS_ALL
	for item in items:
		o.add_item(String(item))
	return o


func _panel_card() -> JHRailFrostPanel:
	return _glass_panel(false, 12.0, 10.0, 16.0)


func _flow_chip(text: String, color: Color = Color(0.32, 0.38, 0.46)) -> Label:
	var text_color := color.darkened(0.48)
	var l := _label(text, 10, text_color)
	l.add_theme_stylebox_override("normal", _chip_style(color))
	l.custom_minimum_size = Vector2(0, 19)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


func _chip_style(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(color.r, color.g, color.b, 0.10)
	s.border_color = Color(color.r, color.g, color.b, 0.32)
	s.set_border_width_all(1)
	s.set_corner_radius_all(5)
	s.content_margin_left = 7.0
	s.content_margin_right = 7.0
	s.content_margin_top = 2.0
	s.content_margin_bottom = 2.0
	return s


func _row_style(selected: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.91, 0.95, 1.0) if selected else Color(1, 1, 1)
	s.border_color = Color(0.25, 0.49, 0.79) if selected else Color(0.87, 0.89, 0.92)
	s.set_border_width_all(2 if selected else 1)
	s.set_corner_radius_all(7)
	s.content_margin_left = 10.0
	s.content_margin_right = 10.0
	s.content_margin_top = 8.0
	s.content_margin_bottom = 8.0
	return s


func _set_status(text: String, auto_clear: float = 5.0) -> void:
	if status_label == null:
		return
	status_label.text = text
	_status_clear_timer = auto_clear


# ---------------- 缩略图与静态 3D 快照 ----------------

func _resolve_declared_thumbnail(e: Dictionary) -> void:
	var dir := String(e.get("dir", ""))
	var declared := String(e.get("thumbnail", "")).strip_edges()
	var candidates: Array = []
	if declared != "":
		candidates.append(declared)
	for n in ["preview.png", "preview.jpg", "thumbnail.png", "thumbnail.jpg", "cover.png", "cover.jpg", "icon.png", "icon.jpg"]:
		candidates.append(n)
	for n in candidates:
		var p := dir.path_join(String(n))
		var tex := _load_texture_path(p)
		if tex != null:
			e["thumb_texture"] = tex
			e["thumb_source"] = "file"
			return
	var cached := _thumb_cache_path(e)
	if cached != "" and FileAccess.file_exists(cached):
		var cached_tex := _load_texture_path(cached)
		if cached_tex != null:
			e["thumb_texture"] = cached_tex
			e["thumb_source"] = "3d"
			return


func _load_texture_path(path: String) -> Texture2D:
	if path == "":
		return null
	if path.begins_with("res://"):
		if ResourceLoader.exists(path):
			var res = load(path)
			if res is Texture2D:
				return res
		return null
	var abs := path
	if path.begins_with("user://"):
		abs = ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs):
		return null
	var img := Image.load_from_file(abs)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)


func _pick_preview_prop(e: Dictionary) -> String:
	if manager == null or String(e.get("type", "")) != TYPE_CONTENT:
		return ""
	var preferred := String(e.get("preview_prop", "")).strip_edges()
	if preferred != "" and not manager.get_preview_prop_def(String(e.get("id", "")), preferred).is_empty():
		return preferred
	var ids: Array = manager.get_preview_prop_ids(String(e.get("id", "")))
	return String(ids[0]) if not ids.is_empty() else ""


func _thumb_cache_path(e: Dictionary) -> String:
	var prop := _pick_preview_prop(e)
	if prop == "":
		return ""
	var entry_path := ProjectSettings.globalize_path(String(e.get("dir", "")).path_join(String(e.get("entry", ""))))
	var mtime := 0
	if FileAccess.file_exists(entry_path):
		mtime = FileAccess.get_modified_time(entry_path)
	var sig := "v2|%s|%s|%s|%s|%d" % [String(e.get("id", "")), String(e.get("version", "")), prop, entry_path, mtime]
	var hashed := sig.sha256_text().substr(0, 12)
	var safe := String(e.get("id", "plugin")).replace(":", "_").replace("/", "_")
	return THUMB_CACHE_DIR.path_join("%s_%s.png" % [safe, hashed])


func _queue_missing_previews() -> void:
	if DisplayServer.get_name() == "headless":
		return
	for e in entries:
		var entry: Dictionary = e
		if entry.get("thumb_texture") == null:
			_resolve_declared_thumbnail(entry)
		if entry.get("thumb_texture") != null:
			continue
		if String(entry.get("type", "")) != TYPE_CONTENT:
			continue
		if not bool(entry.get("valid", true)):
			continue
		var cache := _thumb_cache_path(entry)
		if cache == "":
			continue
		if FileAccess.file_exists(cache):
			var tex := _load_texture_path(cache)
			if tex != null:
				entry["thumb_texture"] = tex
				entry["thumb_source"] = "3d"
				continue
		var key := String(entry.get("key", ""))
		if not _preview_queue.has(key):
			_preview_queue.append(key)


func _pump_preview_queue() -> void:
	if _preview_busy or _preview_queue.is_empty() or not visible:
		return
	if DisplayServer.get_name() == "headless":
		_preview_queue.clear()
		return
	_preview_busy = true
	var key := String(_preview_queue.pop_front())
	var e := _entry_by_key(key)
	if e.is_empty():
		_preview_busy = false
		return
	_render_preview_entry(e)


func _ensure_thumb_viewport() -> void:
	if _thumb_viewport != null and is_instance_valid(_thumb_viewport):
		return
	_thumb_viewport = SubViewport.new()
	_thumb_viewport.name = "PluginThumbViewport"
	_thumb_viewport.size = Vector2i(512, 288)
	_thumb_viewport.transparent_bg = false
	_thumb_viewport.own_world_3d = true
	_thumb_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_thumb_viewport)
	_thumb_world = Node3D.new()
	_thumb_world.name = "PluginThumbWorld"
	_thumb_viewport.add_child(_thumb_world)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.035, 0.115, 0.145)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.60, 0.76, 0.86)
	env.ambient_light_energy = 0.75
	we.environment = env
	_thumb_world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-34, -38, 0)
	sun.light_color = Color(0.93, 0.98, 1.0)
	sun.light_energy = 1.25
	_thumb_world.add_child(sun)
	_thumb_camera = Camera3D.new()
	_thumb_camera.current = true
	_thumb_camera.fov = 32.0
	_thumb_world.add_child(_thumb_camera)
	_thumb_mesh_instance = MeshInstance3D.new()
	_thumb_mesh_instance.name = "PreviewMesh"
	_thumb_world.add_child(_thumb_mesh_instance)


## 把一个 Mesh 放进离屏视口渲染成静态图片；相机按 AABB 自动取景。
func _snapshot_mesh(mesh: Mesh) -> Image:
	_ensure_thumb_viewport()
	_thumb_mesh_instance.mesh = mesh
	_thumb_mesh_instance.transform = Transform3D.IDENTITY
	var aabb: AABB = mesh.get_aabb()
	var center := aabb.get_center()
	var radius := maxf(aabb.size.length() * 0.5, 0.2)
	_thumb_camera.position = center + Vector3(1.15, 0.72, 1.62).normalized() * radius * 2.55
	_thumb_camera.look_at(center, Vector3.UP)
	_thumb_camera.near = maxf(radius * 0.015, 0.01)
	_thumb_camera.far = radius * 24.0 + 20.0
	_thumb_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := _thumb_viewport.get_texture().get_image()
	_thumb_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	return img


func _render_preview_entry(e: Dictionary) -> void:
	var cache := _thumb_cache_path(e)
	if cache == "" or manager == null:
		_preview_busy = false
		return
	var prop := _pick_preview_prop(e)
	var def: Dictionary = manager.get_preview_prop_def(String(e.get("id", "")), prop)
	var builder = def.get("builder", null)
	if not (builder is Callable):
		_preview_busy = false
		return
	_ensure_thumb_viewport()
	var mesh = (builder as Callable).call()
	if not (mesh is Mesh):
		_preview_busy = false
		return
	var img := await _snapshot_mesh(mesh as Mesh)
	if img == null or img.is_empty():
		_preview_busy = false
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(THUMB_CACHE_DIR))
	var abs_cache := ProjectSettings.globalize_path(cache)
	img.save_png(abs_cache)
	e["thumb_texture"] = ImageTexture.create_from_image(img)
	e["thumb_source"] = "3d"
	_preview_busy = false
	refresh_list()
	if _detail_open:
		refresh_detail()


# ---------------- 数据归一化 ----------------

func refresh_all(keep_selection: bool = true) -> void:
	entries = _collect_entries()
	if not keep_selection:
		selected_keys.clear()
	for key in selected_keys.keys():
		if not _entry_by_key(String(key)).is_empty():
			pass
		else:
			selected_keys.erase(key)
	rebuild_category_filter()
	rebuild_group_nav()
	refresh_list()
	refresh_detail()
	var stats := "共 %d 个插件：内容 %d · 界面 %d · 已启用 %d · 不可用 %d · 有错误 %d" % [
		entries.size(), _count_type(TYPE_CONTENT), _count_type(TYPE_MOD),
		_count_enabled(), _count_invalid(), _count_errors()
	]
	stats_label.text = stats
	subtitle_label.text = "%d 个内容插件 · %d 个界面修改器 · 冷色插件库" % [_count_type(TYPE_CONTENT), _count_type(TYPE_MOD)]
	if nav_caption != null:
		nav_caption.text = "%d 个插件 · %d 个分类" % [entries.size(), _category_count()]
	_queue_missing_previews()


func _collect_entries() -> Array:
	var out: Array = []
	if manager != null:
		for rec in manager.get_plugin_list():
			out.append(_normalize(rec, TYPE_CONTENT))
	if gui_mods != null:
		for rec in gui_mods.get_mod_list():
			out.append(_normalize(rec, TYPE_MOD))
	# 计算反向依赖
	for e in out:
		var entry: Dictionary = e
		entry["dependents"] = []
	for e in out:
		var entry2: Dictionary = e
		for dep in entry2.get("dependencies", []):
			var dep_key := String(entry2.get("type", "")) + ":" + String(dep)
			var dep_entry := _entry_by_key(dep_key)
			if not dep_entry.is_empty():
				var deps: Array = dep_entry.get("dependents", [])
				deps.append(entry2.get("key", ""))
				dep_entry["dependents"] = deps
	# 收藏、分组附加
	for e in out:
		var entry3: Dictionary = e
		var key := String(entry3["key"])
		var tags: Array = entry3.get("tags", [])
		entry3["favorite"] = bool(ui_state.get("favorites", {}).get(key, false))
		entry3["groups"] = _membership_for(key)
		entry3["category"] = _infer_category(entry3)
		if not tags.has(entry3["category"]):
			tags.append(entry3["category"])
		entry3["tags"] = tags
	return out


func _normalize(rec: Dictionary, kind: String) -> Dictionary:
	var e := rec.duplicate(true)
	e["type"] = kind
	e["type_label"] = "内容插件" if kind == TYPE_CONTENT else "自定义界面"
	e["key"] = kind + ":" + String(e.get("id", ""))
	e["errors"] = (e.get("errors", []) as Array).duplicate()
	e["dependencies"] = (e.get("dependencies", []) as Array).duplicate()
	e["valid"] = bool(e.get("valid", true))
	e["enabled"] = bool(e.get("enabled", false))
	e["description"] = String(e.get("description", ""))
	e["name"] = String(e.get("name", e.get("id", "未命名")))
	e["author"] = String(e.get("author", ""))
	e["version"] = String(e.get("version", "0"))
	e["source"] = String(e.get("source", "项目内置"))
	e["dir"] = String(e.get("dir", ""))
	e["entry"] = String(e.get("entry", ""))
	e["tags"] = (e.get("tags", []) as Array).duplicate() if e.get("tags", []) is Array else []
	e["category"] = String(e.get("category", ""))
	e["favorite"] = false
	e["groups"] = []
	e["dependents"] = []
	e["thumb_texture"] = null
	e["thumb_source"] = "procedural"
	return e


func _infer_category(e: Dictionary) -> String:
	var explicit := String(e.get("category", "")).strip_edges()
	if explicit != "":
		return explicit
	if String(e.get("type", "")) == TYPE_MOD:
		return "界面与风格"
	var eid := String(e.get("id", ""))
	if JHRailJhrPackage.is_identity_id(eid):
		# 新格式 ID 自带类别码，前两位说了算，不再靠关键词猜
		var by_code := JHRailJhrPackage.library_category_of_id(eid)
		if by_code != "":
			return by_code
	var hay := (String(e.get("id", "")) + " " + String(e.get("name", "")) + " " + String(e.get("description", ""))).to_lower()
	if _contains_any(hay, ["树", "树林", "植被", "草", "花", "flora", "tree", "grass", "plant", "bush", "spruce", "pine", "植被"]):
		return "植被与树林"
	if _contains_any(hay, ["建筑", "楼", "站房", "站台", "房", "city", "building", "station", "flat", "hut", "house", "塔"]):
		return "建筑与城市"
	if _contains_any(hay, ["车辆", "机车", "编组", "train", "vehicle", "loco", "车厢"]):
		return "车辆与编组"
	if _contains_any(hay, ["信号", "闭塞", "signal", "block", "lamp"]):
		return "信号与闭塞"
	if _contains_any(hay, ["音", "声", "audio", "sound", "horn", "whistle", "engine"]):
		return "音频"
	if _contains_any(hay, ["界面", "风格", "主题", "gui", "theme", "ui", "hud"]):
		return "界面与风格"
	return "景物与扩展"


func _contains_any(text: String, needles: Array) -> bool:
	for n in needles:
		if text.contains(String(n)):
			return true
	return false


func _entry_by_key(key: String) -> Dictionary:
	for e in entries:
		if String((e as Dictionary).get("key", "")) == key:
			return e
	return {}


func _count_type(kind: String) -> int:
	var n := 0
	for e in entries:
		if String((e as Dictionary).get("type", "")) == kind:
			n += 1
	return n


func _count_enabled() -> int:
	var n := 0
	for e in entries:
		if bool((e as Dictionary).get("enabled", false)):
			n += 1
	return n


func _count_invalid() -> int:
	var n := 0
	for e in entries:
		if not bool((e as Dictionary).get("valid", true)):
			n += 1
	return n


func _count_errors() -> int:
	var n := 0
	for e in entries:
		if not (e as Dictionary).get("errors", []).is_empty():
			n += 1
	return n


# ---------------- 分组与筛选 ----------------

func _category_count() -> int:
	var cats := {}
	for e in entries:
		cats[String((e as Dictionary).get("category", ""))] = true
	return cats.size()


func _custom_groups() -> Array:
	return ui_state.get("groups", []) if ui_state.get("groups", []) is Array else []


func _group_definition(group_id: String) -> Dictionary:
	for g in AUTO_GROUPS:
		if String((g as Dictionary).get("id", "")) == group_id:
			return g
	if group_id.begins_with("category:"):
		return {"id": group_id, "label": group_id.trim_prefix("category:"), "section": "分类"}
	if group_id.begins_with("group:"):
		var gid := group_id.trim_prefix("group:")
		for g in _custom_groups():
			if String((g as Dictionary).get("id", "")) == gid:
				return {"id": group_id, "label": String((g as Dictionary).get("name", "未命名分组")), "section": "我的分组"}
	return {}


func _group_count(group_id: String) -> int:
	var n := 0
	for e in entries:
		var entry: Dictionary = e
		if _matches_group(entry, group_id):
			n += 1
	return n


func _matches_group(e: Dictionary, group_id: String) -> bool:
	var key := String(e.get("key", ""))
	match group_id:
		"all":
			return true
		"enabled":
			return bool(e.get("enabled", false))
		"disabled":
			return not bool(e.get("enabled", false))
		"invalid":
			return not bool(e.get("valid", true))
		"errors":
			return not (e.get("errors", []) as Array).is_empty()
		"favorites":
			return bool(ui_state.get("favorites", {}).get(key, false))
		"builtin_source":
			return String(e.get("source", "")) == "项目内置"
		"user_source":
			return String(e.get("source", "")) == "用户安装"
		"has_deps":
			return not (e.get("dependencies", []) as Array).is_empty()
		"depended":
			return not (e.get("dependents", []) as Array).is_empty()
	if group_id.begins_with("category:"):
		return String(e.get("category", "")) == group_id.trim_prefix("category:")
	if group_id.begins_with("group:"):
		var gid := group_id.trim_prefix("group:")
		return _membership_for(key).has(gid)
	return false


func rebuild_group_nav() -> void:
	if group_scroll_box == null:
		return
	for c in group_scroll_box.get_children():
		group_scroll_box.remove_child(c)
		c.queue_free()
	_group_buttons.clear()
	_custom_group_rows.clear()
	nav_group = ButtonGroup.new()
	var sections := ["状态", "来源", "依赖"]
	for section in sections:
		group_scroll_box.add_child(_label(section, 10, Color(0.47, 0.68, 0.72)))
		for g in AUTO_GROUPS:
			var gd: Dictionary = g
			if String(gd.get("section", "")) != section:
				continue
			_add_group_button(String(gd["id"]), String(gd["label"]), _group_count(String(gd["id"])))
	group_scroll_box.add_child(_label("分类", 10, Color(0.47, 0.68, 0.72)))
	for cat in CATEGORY_ORDER:
		var gid: String = "category:" + String(cat)
		var n := _group_count(gid)
		if n > 0 or cat == "其他":
			_add_group_button(gid, cat, n)
	group_scroll_box.add_child(_label("我的分组", 10, Color(0.47, 0.68, 0.72)))
	for g in _custom_groups():
		var cd: Dictionary = g
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 3)
		group_scroll_box.add_child(row)
		var gid2 := "group:" + String(cd.get("id", ""))
		var btn := _group_button(gid2, String(cd.get("name", "未命名")), _group_count(gid2))
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(btn)
		var del := _dark_button("×", 26, 28)
		del.tooltip_text = "删除分组（不会删除插件）"
		del.pressed.connect(_delete_group.bind(String(cd.get("id", ""))))
		row.add_child(del)
		_custom_group_rows.append(row)


func _add_group_button(group_id: String, label_text: String, count: int) -> void:
	var b := _group_button(group_id, label_text, count)
	group_scroll_box.add_child(b)


func _group_button(group_id: String, label_text: String, count: int) -> Button:
	var b := _button("%s  (%d)" % [label_text, count], 0, 29)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.toggle_mode = true
	b.button_group = nav_group
	b.set_pressed_no_signal(active_group == group_id)
	b.add_theme_font_size_override("font_size", 12)
	b.add_theme_stylebox_override("normal", _nav_style(false, false))
	b.add_theme_stylebox_override("hover", _nav_style(false, true))
	b.add_theme_stylebox_override("pressed", _nav_style(true, false))
	b.add_theme_stylebox_override("focus", _nav_style(true, false))
	b.add_theme_color_override("font_color", Color(0.72, 0.87, 0.90))
	b.add_theme_color_override("font_hover_color", Color(0.92, 1.0, 1.0))
	b.add_theme_color_override("font_pressed_color", Color(0.96, 1.0, 1.0))
	b.pressed.connect(_select_group.bind(group_id))
	_group_buttons[group_id] = b
	return b


func _nav_style(active: bool, hover: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.42, 0.91, 0.89, 0.19) if active else (Color(1, 1, 1, 0.09) if hover else Color(1, 1, 1, 0.035))
	sb.border_color = Color(0.42, 0.91, 0.89, 0.58) if active else Color(1, 1, 1, 0.00)
	sb.set_border_width_all(1 if active else 0)
	sb.set_corner_radius_all(9)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	return sb


func _select_group(group_id: String) -> void:
	active_group = group_id
	for id in _group_buttons.keys():
		var b = _group_buttons[id]
		if is_instance_valid(b):
			(b as Button).set_pressed_no_signal(String(id) == active_group)
	refresh_list()
	refresh_detail()


func rebuild_category_filter() -> void:
	if category_option == null:
		return
	_syncing_filters = true
	category_option.clear()
	category_option.add_item("全部分类")
	var cats: Array = []
	for e in entries:
		var c := String((e as Dictionary).get("category", ""))
		if c != "" and not cats.has(c):
			cats.append(c)
	cats.sort()
	for c in cats:
		category_option.add_item(String(c))
	category_option.selected = clampi(category_filter, 0, category_option.item_count - 1)
	_syncing_filters = false


func _apply_saved_filters() -> void:
	var filters: Dictionary = ui_state.get("filters", {})
	type_filter = int(filters.get("type", 0))
	status_filter = int(filters.get("status", 0))
	source_filter = int(filters.get("source", 0))
	category_filter = int(filters.get("category", 0))
	dep_filter = int(filters.get("dep", 0))
	filter_toggle.button_pressed = status_filter != 0 or source_filter != 0 or dep_filter != 0
	sort_mode = int(filters.get("sort", 0))
	search_text = String(filters.get("search", ""))
	view_mode = VIEW_LIST if String(filters.get("view_mode", VIEW_GRID)) == VIEW_LIST else VIEW_GRID
	show_thumbnails = bool(filters.get("show_thumbnails", true))
	favorite_check.button_pressed = bool(filters.get("favorite_only", false))
	_sync_filter_controls()


func _sync_filter_controls() -> void:
	_syncing_filters = true
	for i in type_buttons.size():
		(type_buttons[i] as Button).set_pressed_no_signal(i == type_filter)
	for i in status_buttons.size():
		(status_buttons[i] as Button).set_pressed_no_signal(i == status_filter)
	source_option.selected = clampi(source_filter, 0, SOURCE_TABS.size() - 1)
	dep_option.selected = clampi(dep_filter, 0, DEP_TABS.size() - 1)
	sort_option.selected = clampi(sort_mode, 0, SORT_TABS.size() - 1)
	search_edit.text = search_text
	_update_view_buttons()
	_syncing_filters = false


func _save_filters() -> void:
	ui_state["filters"] = {
		"type": type_filter, "status": status_filter, "source": source_filter,
		"category": category_filter, "dep": dep_filter, "sort": sort_mode,
		"search": search_text, "favorite_only": favorite_check.button_pressed if favorite_check != null else false,
		"view_mode": view_mode, "show_thumbnails": show_thumbnails,
	}
	_save_ui_state()


func _on_search_changed(text: String) -> void:
	if _syncing_filters:
		return
	search_text = text.strip_edges()
	_save_filters()
	refresh_list()


func _on_type_filter(index: int) -> void:
	if _syncing_filters:
		return
	type_filter = index
	_save_filters()
	refresh_list()


func _on_status_filter(index: int) -> void:
	if _syncing_filters:
		return
	status_filter = index
	_save_filters()
	refresh_list()


func _on_source_filter(index: int) -> void:
	if _syncing_filters:
		return
	source_filter = index
	_save_filters()
	refresh_list()


func _on_category_filter(index: int) -> void:
	if _syncing_filters:
		return
	category_filter = index
	_save_filters()
	refresh_list()


func _on_dep_filter(index: int) -> void:
	if _syncing_filters:
		return
	dep_filter = index
	_save_filters()
	refresh_list()


func _on_sort_filter(index: int) -> void:
	if _syncing_filters:
		return
	sort_mode = index
	_save_filters()
	refresh_list()


func _on_favorite_filter(pressed: bool) -> void:
	if _syncing_filters:
		return
	_save_filters()
	refresh_list()


func _passes_filters(e: Dictionary) -> bool:
	if !_matches_group(e, active_group):
		return false
	if String(e.get("type", "")) == TYPE_CONTENT and type_filter == 2:
		return false
	if String(e.get("type", "")) == TYPE_MOD and type_filter == 1:
		return false
	if status_filter == 1 and not bool(e.get("enabled", false)):
		return false
	if status_filter == 2 and bool(e.get("enabled", false)):
		return false
	if status_filter == 3 and bool(e.get("valid", true)):
		return false
	if status_filter == 4 and (e.get("errors", []) as Array).is_empty():
		return false
	if source_filter == 1 and String(e.get("source", "")) != "项目内置":
		return false
	if source_filter == 2 and String(e.get("source", "")) != "用户安装":
		return false
	var selected_cat := ""
	if category_option != null and category_option.selected > 0:
		selected_cat = category_option.get_item_text(category_option.selected)
	if selected_cat != "" and String(e.get("category", "")) != selected_cat:
		return false
	var deps: Array = e.get("dependencies", [])
	var dependents: Array = e.get("dependents", [])
	if dep_filter == 1 and deps.is_empty():
		return false
	if dep_filter == 2 and dependents.is_empty():
		return false
	if dep_filter == 3 and (not deps.is_empty() or not dependents.is_empty()):
		return false
	if favorite_check != null and favorite_check.button_pressed and not bool(e.get("favorite", false)):
		return false
	if search_text != "":
		var hay := " ".join([
			String(e.get("name", "")), String(e.get("id", "")), String(e.get("author", "")),
			String(e.get("description", "")), String(e.get("version", "")),
			String(e.get("category", "")), " ".join(PackedStringArray(e.get("tags", [])))
		]).to_lower()
		for token in search_text.to_lower().split(" ", false):
			if not hay.contains(String(token)):
				return false
	return true


# ---------------- 列表 ----------------

func refresh_list() -> void:
	if list_box == null:
		return
	filtered_entries.clear()
	for e in entries:
		if _passes_filters(e as Dictionary):
			filtered_entries.append(e)
	_sort_entries()
	_update_view_buttons()
	if active_key != "":
		var active_visible := false
		for e in filtered_entries:
			if String((e as Dictionary).get("key", "")) == active_key:
				active_visible = true
				break
		if not active_visible:
			active_key = ""
			_close_detail_drawer()
	if grid_box != null:
		for c in grid_box.get_children():
			grid_box.remove_child(c)
			c.queue_free()
	if list_rows != null:
		for c in list_rows.get_children():
			list_rows.remove_child(c)
			c.queue_free()
	list_summary.text = "显示 %d / 共 %d · 已选 %d" % [filtered_entries.size(), entries.size(), selected_keys.size()]
	_refresh_batch_bar()
	if filtered_entries.is_empty():
		var empty_box := VBoxContainer.new()
		empty_box.custom_minimum_size = Vector2(0, 100)
		empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
		var empty := _label("这个分组暂时没有插件。", 14, Color(0.72, 0.86, 0.89), true)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_box.add_child(empty)
		var tip := _label("可以切换左侧分组，或清空搜索与筛选。", 11, Color(0.55, 0.70, 0.75))
		tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_box.add_child(tip)
		var back := _button("回到全部插件", 118, 30)
		back.pressed.connect(_select_group.bind("all"))
		back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		empty_box.add_child(back)
		if view_mode == VIEW_GRID:
			grid_box.add_child(empty_box)
		else:
			list_rows.add_child(empty_box)
		return
	if view_mode == VIEW_GRID:
		for e in filtered_entries:
			grid_box.add_child(_make_grid_card(e as Dictionary))
		Acrylic.fit_cards(grid_box)
	else:
		for e in filtered_entries:
			list_rows.add_child(_make_list_row(e as Dictionary))


func _sort_entries() -> void:
	filtered_entries.sort_custom(func(a, b) -> bool:
		var ea: Dictionary = a
		var eb: Dictionary = b
		match sort_mode:
			1:
				var va := _version_key(String(ea.get("version", "")))
				var vb := _version_key(String(eb.get("version", "")))
				if va != vb:
					return va > vb
			2:
				var sa := 0 if bool(ea.get("enabled", false)) else (1 if bool(ea.get("valid", true)) else 2)
				var sb := 0 if bool(eb.get("enabled", false)) else (1 if bool(eb.get("valid", true)) else 2)
				if sa != sb:
					return sa < sb
			3:
				var aa := String(ea.get("author", "")).to_lower()
				var ab := String(eb.get("author", "")).to_lower()
				if aa != ab:
					return aa < ab
			4:
				var na := (ea.get("errors", []) as Array).size()
				var nb := (eb.get("errors", []) as Array).size()
				if na != nb:
					return na > nb
		var name_a := String(ea.get("name", "")).to_lower()
		var name_b := String(eb.get("name", "")).to_lower()
		if name_a == name_b:
			return String(ea.get("key", "")) < String(eb.get("key", ""))
		return name_a < name_b
	)


func _version_key(v: String) -> String:
	var parts := v.split(".")
	var out := ""
	for p in parts:
		out += String(p).pad_zeros(8)
	return out


func _make_card_shell(selected: bool) -> PanelContainer:
	var outer := PanelContainer.new()
	var border := StyleBoxFlat.new()
	border.bg_color = Color(0, 0, 0, 0)
	border.draw_center = false
	border.border_color = Color(0.42, 0.91, 0.89, 0.95) if selected else Color(0.66, 0.82, 0.85, 0.30)
	border.set_border_width_all(2 if selected else 1)
	border.set_corner_radius_all(22)
	border.content_margin_left = 0.0
	border.content_margin_right = 0.0
	border.content_margin_top = 0.0
	border.content_margin_bottom = 0.0
	outer.add_theme_stylebox_override("panel", border)
	var glass := _glass_panel(false, 8.0, 8.0, 22.0)
	if selected:
		glass.set_glass(Color(0.82, 0.95, 0.97), 0.68, 0.86, 22.0, 15.0, 0.55, 0.15)
	glass.clip_contents = true
	outer.add_child(glass)
	outer.set_meta("glass", glass)
	return outer


func _make_preview(e: Dictionary, height: float) -> Control:
	var wrap := Acrylic.mask()
	wrap.custom_minimum_size = Vector2(0, height)
	wrap.clip_contents = true
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex = e.get("thumb_texture", null)
	if tex is Texture2D:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrap.add_child(tr)
	else:
		var cover := LibraryCover.new()
		var cat := String(e.get("category", "其他"))
		cover.configure(abs(int(hash(String(e.get("key", "")) + cat))), _category_accent(cat))
		cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		wrap.add_child(cover)
	return wrap


func _category_accent(cat: String) -> Color:
	match cat:
		"植被与树林":
			return Color("#48c7a2")
		"建筑与城市":
			return Color("#5da7e8")
		"界面与风格":
			return Color("#8f8cf0")
		"信号与闭塞":
			return Color("#e4b05c")
		"车辆与编组":
			return Color("#e67b7b")
		"音频":
			return Color("#70c9ea")
		_:
			return Color("#6fd7d2")


func _make_select_button(key: String, selected: bool, on_dark: bool = true) -> Button:
	var b := Button.new()
	b.text = "✓" if selected else ""
	b.toggle_mode = true
	b.button_pressed = selected
	b.custom_minimum_size = Vector2(22, 21)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.tooltip_text = "选择用于批量启停或分组"
	b.add_theme_font_size_override("font_size", 11)
	var fg := Color(0.70, 1.0, 0.98) if on_dark else Color(0.03, 0.25, 0.28)
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_pressed_color", Color(0.02, 0.20, 0.22) if on_dark else Color(1, 1, 1))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.13, 0.16, 0.55) if on_dark else Color(0.80, 0.92, 0.94, 0.72)
	sb.border_color = Color(1, 1, 1, 0.35) if on_dark else Color(0.40, 0.66, 0.70, 0.52)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	var pressed := sb.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.45, 0.91, 0.89, 0.90) if on_dark else Color(0.50, 0.88, 0.87, 0.88)
	pressed.border_color = Color(0.78, 1.0, 0.98, 0.90) if on_dark else Color(0.22, 0.66, 0.68, 0.86)
	for state in ["normal", "hover", "focus"]:
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_stylebox_override("pressed", pressed)
	b.toggled.connect(_on_row_check_toggled.bind(key))
	return b


func _make_star_button(e: Dictionary, on_dark: bool = true) -> Button:
	var key := String(e.get("key", ""))
	var b := Button.new()
	b.text = "★" if bool(e.get("favorite", false)) else "☆"
	b.custom_minimum_size = Vector2(23, 21)
	b.tooltip_text = "收藏 / 取消收藏"
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", Color(1.0, 0.86, 0.36) if on_dark else Color(0.66, 0.45, 0.06))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.13, 0.16, 0.55) if on_dark else Color(0.80, 0.92, 0.94, 0.55)
	sb.border_color = Color(1, 1, 1, 0.24) if on_dark else Color(0.55, 0.73, 0.76, 0.40)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	for state in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(state, sb)
	b.pressed.connect(_toggle_favorite.bind(key))
	return b


func _make_status_button(e: Dictionary) -> Button:
	var enabled := bool(e.get("enabled", false))
	var b := _button("停用" if enabled else "启用", 68, 28)
	b.disabled = not bool(e.get("valid", true))
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(_toggle_entry.bind(String(e.get("key", ""))))
	return b


func _make_grid_card(e: Dictionary) -> Control:
	var key := String(e.get("key", ""))
	var selected := selected_keys.has(key)
	var outer := _make_card_shell(selected or active_key == key)
	outer.custom_minimum_size = Vector2(222, 216 if show_thumbnails else 124)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glass = outer.get_meta("glass")
	glass.gui_input.connect(_on_card_gui_input.bind(key))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	glass.add_child(v)
	var preview := _make_preview(e, 104)
	preview.visible = show_thumbnails
	v.add_child(preview)
	var body_panel := PanelContainer.new()
	var body_style := StyleBoxFlat.new()
	body_style.bg_color = Color(0.925, 0.965, 0.975, 0.12)
	body_style.border_color = Color(1, 1, 1, 0.55)
	body_style.border_width_top = 0
	body_style.corner_radius_bottom_left = 17
	body_style.corner_radius_bottom_right = 17
	body_style.content_margin_left = 0.0
	body_style.content_margin_right = 0.0
	body_style.content_margin_top = 0.0
	body_style.content_margin_bottom = 0.0
	body_panel.add_theme_stylebox_override("panel", body_style)
	v.add_child(body_panel)
	var body := MarginContainer.new()
	body.add_theme_constant_override("margin_left", 10)
	body.add_theme_constant_override("margin_right", 10)
	body.add_theme_constant_override("margin_top", 6)
	body.add_theme_constant_override("margin_bottom", 7)
	body_panel.add_child(body)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 2)
	body.add_child(bv)
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 4)
	bv.add_child(title_row)
	title_row.add_child(_make_select_button(key, selected, false))
	var name_l := _label(String(e.get("name", "未命名")), 13, Color(0.06, 0.15, 0.18))
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(name_l)
	title_row.add_child(_make_star_button(e, false))
	bv.add_child(_label("v%s · %s" % [String(e.get("version", "0")), String(e.get("source", ""))], 11, Color(0.18, 0.31, 0.37)))
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 4)
	chips.add_theme_constant_override("v_separation", 2)
	bv.add_child(chips)
	chips.add_child(_flow_chip(String(e.get("type_label", "")), Color(0.30, 0.67, 0.71)))
	chips.add_child(_flow_chip(String(e.get("category", "")), _category_accent(String(e.get("category", "")))))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bv.add_child(spacer)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 6)
	bv.add_child(bottom)
	var state_text := "已启用" if bool(e.get("enabled", false)) else ("未启用" if bool(e.get("valid", true)) else "不可用")
	var state_color := Color(0.07, 0.52, 0.38) if bool(e.get("enabled", false)) else (Color(0.20, 0.33, 0.38) if bool(e.get("valid", true)) else Color(0.72, 0.22, 0.19))
	var state := _label(state_text, 10, state_color)
	state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	state.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bottom.add_child(state)
	bottom.add_child(_make_status_button(e))
	return outer


func _make_list_row(e: Dictionary) -> Control:
	var key := String(e.get("key", ""))
	var selected := selected_keys.has(key)
	var outer := _make_card_shell(selected or active_key == key)
	outer.custom_minimum_size = Vector2(0, 62)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glass = outer.get_meta("glass")
	glass.gui_input.connect(_on_card_gui_input.bind(key))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	glass.add_child(h)
	h.add_child(_make_select_button(key, selected, false))
	var stripe := ColorRect.new()
	stripe.color = _category_accent(String(e.get("category", "")))
	stripe.custom_minimum_size = Vector2(3, 0)
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(stripe)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 1)
	h.add_child(v)
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	v.add_child(title_row)
	var name_l := _label(String(e.get("name", "未命名")), 14, Color(0.06, 0.15, 0.18))
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(name_l)
	title_row.add_child(_flow_chip(String(e.get("type_label", "")), Color(0.30, 0.67, 0.71)))
	title_row.add_child(_make_star_button(e, false))
	var meta := "v%s · %s · %s · %s" % [String(e.get("version", "0")), String(e.get("author", "—")), String(e.get("source", "")), String(e.get("category", ""))]
	v.add_child(_label(meta, 10, Color(0.43, 0.56, 0.61)))
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 86
	right.add_theme_constant_override("separation", 3)
	h.add_child(right)
	var state_text2 := "已启用" if bool(e.get("enabled", false)) else ("未启用" if bool(e.get("valid", true)) else "不可用")
	var state2 := _label(state_text2, 11, Color(0.07, 0.52, 0.38) if bool(e.get("enabled", false)) else (Color(0.20, 0.33, 0.38) if bool(e.get("valid", true)) else Color(0.72, 0.22, 0.19)))
	state2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(state2)
	right.add_child(_make_status_button(e))
	return outer


func _on_card_gui_input(event: InputEvent, key: String) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_open_detail(key)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_open_context_menu(key)
			get_viewport().set_input_as_handled()


func _on_row_gui_input(event: InputEvent, key: String) -> void:
	_on_card_gui_input(event, key)


func _on_row_check_toggled(pressed: bool, key: String) -> void:
	if _syncing_filters:
		return
	if pressed:
		selected_keys[key] = true
	else:
		selected_keys.erase(key)
	refresh_list()


func _select_all_filtered() -> void:
	for e in filtered_entries:
		selected_keys[String((e as Dictionary).get("key", ""))] = true
	refresh_list()


func _clear_selection() -> void:
	selected_keys.clear()
	refresh_list()


func _selected_entries() -> Array:
	var out: Array = []
	for key in selected_keys.keys():
		var e := _entry_by_key(String(key))
		if not e.is_empty():
			out.append(e)
	return out


func _refresh_batch_bar() -> void:
	if batch_bar == null:
		return
	var n := selected_keys.size()
	batch_bar.visible = n > 1
	if n > 1 and batch_summary != null:
		batch_summary.text = "已选 %d 个插件；启停会按依赖规则自动补齐或级联停用" % n


# ---------------- 右键菜单 ----------------

func _entry_props(e: Dictionary) -> Array:
	var out: Array = []
	if manager == null or String(e.get("type", "")) != TYPE_CONTENT:
		return out
	var ids: Array = manager.get_preview_prop_ids(String(e.get("id", "")))
	for pid in ids:
		var def: Dictionary = manager.get_preview_prop_def(String(e.get("id", "")), String(pid))
		var label := String(def.get("display_name", pid))
		var category := String(def.get("category", ""))
		out.append({"id": String(pid), "label": label, "category": category})
	return out


func _open_context_menu(key: String) -> void:
	if context_menu == null:
		return
	var e := _entry_by_key(key)
	if e.is_empty():
		return
	_context_key = key
	context_menu.clear()
	var props := _entry_props(e)
	if props.size() > 1:
		context_menu.add_item("包内内容 %d 项，详见详细信息" % props.size(), 100)
		context_menu.set_item_disabled(0, true)
		context_menu.add_separator()
	context_menu.add_item("查看详细信息", 1)
	context_menu.add_item("停用" if bool(e.get("enabled", false)) else "启用", 2)
	context_menu.add_item("取消收藏" if bool(e.get("favorite", false)) else "收藏", 3)
	context_menu.add_item("打开插件目录", 4)
	context_menu.add_separator()
	var edit_item := context_menu.item_count
	context_menu.add_item("编辑插件（参数 / 贴图）", 7)
	context_menu.add_item("导出为 .JHR 插件包", 6)
	context_menu.set_item_disabled(edit_item, String(e.get("source", "")) != "用户安装")
	if String(e.get("source", "")) == "用户安装":
		context_menu.add_separator()
		context_menu.add_item("移除（移入暂存）", 5)
	context_menu.position = DisplayServer.mouse_get_position()
	context_menu.popup()


func _on_context_menu_id(id: int) -> void:
	if _context_key == "":
		return
	var key := _context_key
	match id:
		1:
			_open_detail(key)
		2:
			_toggle_entry(key)
		3:
			_toggle_favorite(key)
		4:
			_open_entry_dir(key)
		5:
			_confirm_remove(key)
		6:
			_open_export(key)
		7:
			_open_edit_dialog(key)


# ---------------- 详情抽屉 ----------------

func _open_detail(key: String) -> void:
	active_key = key
	_detail_open = true
	_show_detail_drawer()
	refresh_list()
	refresh_detail()


func _show_detail_drawer() -> void:
	if detail_drawer == null:
		return
	if detail_scrim != null:
		detail_scrim.visible = true
	if detail_drawer.visible:
		return
	detail_drawer.visible = true
	detail_drawer.offset_left = 0
	detail_drawer.offset_right = 420
	detail_drawer.modulate = Color(1, 1, 1, 0.0)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(detail_drawer, "offset_left", -420, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(detail_drawer, "offset_right", 0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(detail_drawer, "modulate:a", 1.0, 0.18)


func refresh_detail() -> void:
	if detail_box == null:
		return
	for c in detail_box.get_children():
		detail_box.remove_child(c)
		c.queue_free()
	if not _detail_open or active_key == "":
		return
	var e := _entry_by_key(active_key)
	if e.is_empty():
		active_key = ""
		_close_detail_drawer()
		return
	detail_title.text = String(e.get("name", "插件详情"))
	_build_detail_content(e)


func _build_detail_content(e: Dictionary) -> void:
	var key := String(e.get("key", ""))
	var preview := _make_detail_preview(e, 196)
	detail_box.add_child(preview)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	detail_box.add_child(head)
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_theme_constant_override("separation", 1)
	head.add_child(hv)
	hv.add_child(_label("%s  v%s" % [String(e.get("name", "未命名")), String(e.get("version", "0"))], 16, Color(0.06, 0.15, 0.18)))
	hv.add_child(_label("%s · %s · %s" % [String(e.get("type_label", "")), String(e.get("source", "")), String(e.get("category", ""))], 11, Color(0.42, 0.55, 0.60)))
	var state_text := "已启用" if bool(e.get("enabled", false)) else ("未启用" if bool(e.get("valid", true)) else "不可用")
	var state_color := Color(0.07, 0.52, 0.38) if bool(e.get("enabled", false)) else (Color(0.20, 0.33, 0.38) if bool(e.get("valid", true)) else Color(0.72, 0.22, 0.19))
	var state := _label(state_text, 13, state_color)
	state.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(state)

	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 6)
	actions.add_theme_constant_override("v_separation", 6)
	detail_box.add_child(actions)
	var toggle := _button("停用" if bool(e.get("enabled", false)) else "启用", 82, 30)
	toggle.disabled = not bool(e.get("valid", true))
	toggle.pressed.connect(_toggle_entry.bind(key))
	actions.add_child(toggle)
	var fav := _button("取消收藏" if bool(e.get("favorite", false)) else "收藏", 92, 30)
	fav.pressed.connect(_toggle_favorite.bind(key))
	actions.add_child(fav)
	var folder := _button("打开目录", 92, 30)
	folder.pressed.connect(_open_entry_dir.bind(key))
	actions.add_child(folder)
	if String(e.get("source", "")) == "用户安装":
		var remove := _button("移除", 72, 30)
		remove.pressed.connect(_confirm_remove.bind(key))
		actions.add_child(remove)

	var info := PanelContainer.new()
	info.add_theme_stylebox_override("panel", _info_style())
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 4)
	info.add_child(iv)
	detail_box.add_child(info)
	_info_row(iv, "ID", String(e.get("id", "")))
	_info_row(iv, "分类", String(e.get("category", "")))
	_info_row(iv, "作者", String(e.get("author", "")))
	_info_row(iv, "入口", String(e.get("entry", "")))
	_info_row(iv, "目录", String(e.get("dir", "")))
	_info_row(iv, "版本", String(e.get("version", "")))

	var desc := String(e.get("description", ""))
	if desc != "":
		detail_box.add_child(_label("简介", 12, Color(0.35, 0.51, 0.56)))
		detail_box.add_child(_label(desc, 12, Color(0.12, 0.24, 0.28), true))

	var props := _entry_props(e)
	if not props.is_empty():
		detail_box.add_child(_label("包内内容 · %d 项（点任一项切换单件 3D）" % props.size(), 12, Color(0.35, 0.51, 0.56)))
		var current_prop := String(_prop_view.get(key, ""))
		var shown := 0
		for p in props:
			if shown >= 60:
				break
			var pd: Dictionary = p
			var prop_id := String(pd.get("id", ""))
			var prop_text := "%s %s" % ["▶" if prop_id == current_prop else "•", String(pd.get("label", prop_id))]
			if String(pd.get("category", "")) != "":
				prop_text += "  · %s" % String(pd.get("category", ""))
			var item_btn := _button(prop_text, 0, 27)
			item_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			item_btn.add_theme_font_size_override("font_size", 11)
			if prop_id == current_prop:
				item_btn.add_theme_color_override("font_color", Color(0.05, 0.42, 0.50))
			item_btn.pressed.connect(_select_prop_view.bind(key, prop_id))
			detail_box.add_child(item_btn)
			shown += 1
		if props.size() > shown:
			detail_box.add_child(_label("…另有 %d 项" % (props.size() - shown), 10, Color(0.48, 0.61, 0.66)))

	var deps: Array = e.get("dependencies", [])
	var dependents: Array = e.get("dependents", [])
	detail_box.add_child(_label("依赖", 12, Color(0.35, 0.51, 0.56)))
	if deps.is_empty():
		detail_box.add_child(_label("无依赖。", 11, Color(0.47, 0.60, 0.65)))
	else:
		for dep in deps:
			var dep_key := String(e.get("type", "")) + ":" + String(dep)
			var dep_entry := _entry_by_key(dep_key)
			var dep_text := String(dep)
			if not dep_entry.is_empty():
				dep_text += " · " + String(dep_entry.get("name", ""))
			var dep_btn := _button("→ " + dep_text, 0, 28)
			dep_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			dep_btn.pressed.connect(_open_detail.bind(dep_key))
			detail_box.add_child(dep_btn)
	detail_box.add_child(_label("被依赖", 12, Color(0.35, 0.51, 0.56)))
	if dependents.is_empty():
		detail_box.add_child(_label("没有其它插件依赖它。", 11, Color(0.47, 0.60, 0.65)))
	else:
		for dk in dependents:
			var dkey := String(dk)
			var dent := _entry_by_key(dkey)
			var dname := String(dent.get("name", dkey)) if not dent.is_empty() else dkey
			var dbtn := _button("← " + dname, 0, 28)
			dbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			dbtn.pressed.connect(_open_detail.bind(dkey))
			detail_box.add_child(dbtn)

	var errors: Array = e.get("errors", [])
	if not errors.is_empty():
		detail_box.add_child(_label("诊断错误", 12, Color(0.72, 0.22, 0.19)))
		for err in errors:
			var err_l := _label("• " + String(err), 11, Color(0.65, 0.20, 0.18), true)
			err_l.add_theme_stylebox_override("normal", _error_style())
			detail_box.add_child(err_l)

	detail_box.add_child(_label("自定义分组", 12, Color(0.35, 0.51, 0.56)))
	var groups: Array = e.get("groups", [])
	if _custom_groups().is_empty():
		detail_box.add_child(_label("还没有自定义分组，可在左侧新建。", 11, Color(0.47, 0.60, 0.65)))
	else:
		for g in _custom_groups():
			var gd: Dictionary = g
			var gid := String(gd.get("id", ""))
			var cb := CheckBox.new()
			cb.text = String(gd.get("name", "未命名"))
			cb.button_pressed = groups.has(gid)
			cb.toggled.connect(_set_membership.bind(key, gid))
			detail_box.add_child(cb)
	detail_box.add_child(_label("分组只改变管理视图，不会移动或改写插件文件。", 10, Color(0.50, 0.63, 0.68), true))


func _info_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(1, 1, 1, 0.52)
	s.border_color = Color(1, 1, 1, 0.42)
	s.set_border_width_all(1)
	s.set_corner_radius_all(9)
	s.content_margin_left = 9.0
	s.content_margin_right = 9.0
	s.content_margin_top = 7.0
	s.content_margin_bottom = 7.0
	return s


func _error_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(1.0, 0.90, 0.89, 0.70)
	s.border_color = Color(0.84, 0.44, 0.40, 0.72)
	s.set_border_width_all(1)
	s.set_corner_radius_all(7)
	s.content_margin_left = 7.0
	s.content_margin_right = 7.0
	s.content_margin_top = 4.0
	s.content_margin_bottom = 4.0
	return s


func _info_row(parent: VBoxContainer, key: String, value: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var k := _label(key, 10, Color(0.48, 0.61, 0.66))
	k.custom_minimum_size.x = 40
	row.add_child(k)
	var v := _label(value if value != "" else "—", 11, Color(0.12, 0.24, 0.28), true)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(v)


func _select_entry(key: String) -> void:
	_open_detail(key)


# ---------------- 操作 ----------------

func _toggle_entry(key: String) -> void:
	var e := _entry_by_key(key)
	if e.is_empty():
		return
	var want := not bool(e.get("enabled", false))
	var ok := false
	if String(e.get("type", "")) == TYPE_CONTENT and manager != null:
		ok = manager.set_enabled(String(e.get("id", "")), want)
	elif String(e.get("type", "")) == TYPE_MOD and gui_mods != null:
		ok = gui_mods.set_enabled(String(e.get("id", "")), want)
	if ok:
		active_key = key
		_set_status("%s：%s" % [String(e.get("name", key)), "已启用" if want else "已停用"])
	else:
		_set_status("切换失败：%s（检查依赖、入口脚本或诊断错误）" % String(e.get("name", key)))
	refresh_all(true)


func _batch_set_enabled(want: bool) -> void:
	var changed := 0
	var failed := 0
	for e in _selected_entries():
		var entry: Dictionary = e
		var ok := false
		if String(entry.get("type", "")) == TYPE_CONTENT and manager != null:
			ok = manager.set_enabled(String(entry.get("id", "")), want)
		elif String(entry.get("type", "")) == TYPE_MOD and gui_mods != null:
			ok = gui_mods.set_enabled(String(entry.get("id", "")), want)
		if ok:
			changed += 1
		else:
			failed += 1
	_set_status("批量%s：成功 %d，失败 %d" % ["启用" if want else "停用", changed, failed])
	refresh_all(true)


func _toggle_favorite(key: String) -> void:
	var e := _entry_by_key(key)
	if e.is_empty():
		return
	var favs: Dictionary = ui_state.get("favorites", {})
	favs[key] = not bool(favs.get(key, false))
	ui_state["favorites"] = favs
	_save_ui_state()
	_set_status("收藏状态已更新。")
	refresh_all(true)


func _membership_for(key: String) -> Array:
	var m: Dictionary = ui_state.get("membership", {})
	return (m.get(key, []) as Array).duplicate()


func _set_membership(pressed: bool, key: String, group_id: String) -> void:
	var m: Dictionary = ui_state.get("membership", {})
	var arr: Array = m.get(key, [])
	if pressed:
		if not arr.has(group_id):
			arr.append(group_id)
	else:
		arr.erase(group_id)
	m[key] = arr
	ui_state["membership"] = m
	_save_ui_state()
	refresh_all(true)


func _batch_group_assign(pressed: bool, group_id: String) -> void:
	var m: Dictionary = ui_state.get("membership", {})
	for e in _selected_entries():
		var key := String((e as Dictionary).get("key", ""))
		var arr: Array = m.get(key, [])
		if pressed:
			if not arr.has(group_id):
				arr.append(group_id)
		else:
			arr.erase(group_id)
		m[key] = arr
	ui_state["membership"] = m
	_save_ui_state()
	_set_status("已将%s分组应用到选中的插件。" % ("新" if pressed else "取消"))
	refresh_all(true)


func _create_group(raw_name: String) -> void:
	var name := raw_name.strip_edges()
	if name == "":
		_set_status("分组名称不能为空。", 2.0)
		return
	var groups := _custom_groups()
	for g in groups:
		if String((g as Dictionary).get("name", "")) == name:
			_set_status("已存在同名分组。", 2.0)
			return
	var gid: String = "g%d_%d" % [int(Time.get_unix_time_from_system()), randi() % 1000]
	groups.append({"id": gid, "name": name})
	ui_state["groups"] = groups
	_save_ui_state()
	new_group_edit.text = ""
	_set_status("已新建分组：" + name)
	rebuild_group_nav()
	refresh_detail()


func _delete_group(group_id: String) -> void:
	var groups := _custom_groups()
	var kept: Array = []
	for g in groups:
		if String((g as Dictionary).get("id", "")) != group_id:
			kept.append(g)
	ui_state["groups"] = kept
	var m: Dictionary = ui_state.get("membership", {})
	for key in m.keys():
		var arr: Array = m[key]
		arr.erase(group_id)
		m[key] = arr
	ui_state["membership"] = m
	if active_group == "group:" + group_id:
		active_group = "all"
	_save_ui_state()
	_set_status("已删除分组；插件本身未改动。")
	rebuild_group_nav()
	refresh_list()
	refresh_detail()


func _rescan_all() -> void:
	if manager != null:
		manager.reload()
	if gui_mods != null:
		gui_mods.reload()
	_set_status("已重新扫描内容插件与自定义界面。")
	refresh_all(true)


func _open_entry_dir(key: String) -> void:
	var e := _entry_by_key(key)
	if e.is_empty():
		return
	var dir := String(e.get("dir", ""))
	if dir == "":
		_set_status("该插件没有可用目录。", 2.0)
		return
	var abs_dir := ProjectSettings.globalize_path(dir)
	var err := OS.shell_open(abs_dir)
	if err != OK:
		_set_status("打开目录失败：" + abs_dir, 3.0)
	else:
		_set_status("已打开目录：" + abs_dir)


# ---------------- 导入 ----------------

func _build_import_dialogs() -> void:
	import_dialog = FileDialog.new()
	import_dialog.access = FileDialog.ACCESS_FILESYSTEM
	import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_ANY
	import_dialog.use_native_dialog = false
	import_dialog.title = "选择插件目录或 .JHR 插件包"
	import_dialog.filters = PackedStringArray([
		"*.jhr ; JHRail 插件包",
		"*.glb ; GLB 模型（走新建向导）",
		"plugin.json ; 插件清单（导入所在目录）",
	])
	import_dialog.file_selected.connect(_on_import_file_selected)
	import_dialog.dir_selected.connect(_on_import_dir_selected)
	add_child(import_dialog)
	export_dialog = FileDialog.new()
	export_dialog.access = FileDialog.ACCESS_FILESYSTEM
	export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	export_dialog.use_native_dialog = false
	export_dialog.title = "导出为 .JHR 插件包"
	export_dialog.filters = PackedStringArray(["*.jhr ; JHRail 插件包"])
	export_dialog.file_selected.connect(_on_export_selected)
	add_child(export_dialog)
	confirm_dialog = ConfirmationDialog.new()
	confirm_dialog.title = "移除插件"
	confirm_dialog.ok_button_text = "移入暂存"
	confirm_dialog.cancel_button_text = "取消"
	confirm_dialog.confirmed.connect(_on_remove_confirmed)
	add_child(confirm_dialog)
	context_menu = PopupMenu.new()
	context_menu.name = "PluginContextMenu"
	context_menu.id_pressed.connect(_on_context_menu_id)
	add_child(context_menu)


func _open_import(kind: String) -> void:
	_import_kind = kind
	import_dialog.title = "选择%s：目录、.JHR 包或 GLB 模型" % ("内容插件" if kind == TYPE_CONTENT else "自定义界面")
	import_dialog.popup_centered_ratio(0.65)


func _on_import_dir_selected(path: String) -> void:
	var src_abs := path
	var manifest_path := src_abs.path_join("plugin.json")
	if not FileAccess.file_exists(manifest_path):
		_set_status("导入失败：所选目录没有 plugin.json。", 4.0)
		return
	var manifest_text := FileAccess.get_file_as_string(manifest_path)
	var parsed = JSON.parse_string(manifest_text)
	if not (parsed is Dictionary):
		_set_status("导入失败：plugin.json 不是合法 JSON 对象。", 4.0)
		return
	_import_plan.clear()
	_import_plan.append(_make_plan_item("dir", src_abs, "", parsed))
	_review_import_plan()


func _safe_dir_name(raw: String) -> String:
	var n := raw.strip_edges()
	if n == "":
		n = "imported_plugin"
	for bad in ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"]:
		n = n.replace(bad, "_")
	return n


func _copy_dir_recursive(src: String, dst: String) -> bool:
	DirAccess.make_dir_recursive_absolute(dst)
	var da := DirAccess.open(src)
	if da == null:
		return false
	da.list_dir_begin()
	var item := da.get_next()
	while item != "":
		if item != "." and item != "..":
			var from := src.path_join(item)
			var to := dst.path_join(item)
			if da.current_is_dir():
				if not _copy_dir_recursive(from, to):
					da.list_dir_end()
					return false
			else:
				var err := DirAccess.copy_absolute(from, to)
				if err != OK:
					da.list_dir_end()
					return false
		item = da.get_next()
	da.list_dir_end()
	return true


# ---------------- 移除（只移入暂存） ----------------

func _confirm_remove(key: String) -> void:
	var e := _entry_by_key(key)
	if e.is_empty() or String(e.get("source", "")) != "用户安装":
		_set_status("只有用户安装的插件可以移除；内置插件只能启停。", 3.0)
		return
	_pending_remove_key = key
	confirm_dialog.dialog_text = "确定永久删除「%s」吗？会直接删掉 user:// 下的插件目录，不可恢复；项目内置插件不受影响。" % String(e.get("name", key))
	confirm_dialog.popup_centered(Vector2i(430, 180))


func _on_remove_confirmed() -> void:
	if _pending_remove_key == "":
		return
	var key := _pending_remove_key
	_pending_remove_key = ""
	var e := _entry_by_key(key)
	if e.is_empty():
		return
	var dir := String(e.get("dir", ""))
	if not dir.begins_with("user://"):
		_set_status("拒绝移除：不是用户目录插件。", 3.0)
		return
	if String(e.get("type", "")) == TYPE_CONTENT and manager != null:
		manager.set_enabled(String(e.get("id", "")), false)
	elif String(e.get("type", "")) == TYPE_MOD and gui_mods != null:
		gui_mods.set_enabled(String(e.get("id", "")), false)
	var src_abs := ProjectSettings.globalize_path(dir)
	var err := JHRailJhrPackage.purge_dir(src_abs)
	if err != OK:
		_set_status("删除失败：%s（目录仍在：%s）" % [error_string(err), src_abs], 5.0)
		return
	selected_keys.erase(key)
	active_key = ""
	if String(e.get("type", "")) == TYPE_CONTENT and manager != null:
		manager.reload()
	else:
		if gui_mods != null:
			gui_mods.reload()
	_set_status("已删除：" + src_abs)
	refresh_all(false)


# ---------------- 状态持久化与窗口位置 ----------------

func _load_ui_state() -> void:
	ui_state = {"favorites": {}, "groups": [], "membership": {}, "filters": {}, "window": {}}
	if not FileAccess.file_exists(ui_state_path):
		return
	var text := FileAccess.get_file_as_string(ui_state_path)
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		var d: Dictionary = parsed
		for key in ["favorites", "groups", "membership", "filters", "window"]:
			if d.has(key):
				ui_state[key] = d[key]


func _save_ui_state() -> void:
	var f := FileAccess.open(ui_state_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(ui_state, "\t"))
		f.close()


func _restore_window_state() -> void:
	var w: Dictionary = ui_state.get("window", {})
	if w.has("width") and w.has("height"):
		var restored := Vector2i(int(w.get("width", 1280)), int(w.get("height", 800)))
		size = Vector2i(maxi(restored.x, WINDOW_MIN.x), maxi(restored.y, WINDOW_MIN.y))
	if w.has("x") and w.has("y"):
		position = Vector2i(int(w.get("x", 120)), int(w.get("y", 80)))
	else:
		position = Vector2i(40, 34)
	var screen := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	if screen.size.x > 0 and screen.size.y > 0:
		var max_x: int = maxi(screen.position.x, screen.position.x + screen.size.x - size.x)
		var max_y: int = maxi(screen.position.y, screen.position.y + screen.size.y - size.y)
		position = Vector2i(
			clampi(position.x, screen.position.x, max_x),
			# 留出标题栏高度，避免窗口被顶到屏幕外抓不住。
			clampi(position.y, screen.position.y + 30, maxi(screen.position.y + 30, max_y))
		)
	else:
		position = Vector2i(120, 80)


func _save_window_state() -> void:
	if ui_state.is_empty() or not _window_ready:
		return
	ui_state["window"] = {"x": position.x, "y": position.y, "width": size.x, "height": size.y}
	_save_ui_state()

# ---------------- 单件 3D 查看 ----------------

func _select_prop_view(key: String, prop_id: String) -> void:
	var e := _entry_by_key(key)
	if e.is_empty():
		return
	_prop_view[key] = prop_id
	var ck := key + "|" + prop_id
	var tex = _prop_textures.get(ck, null)
	if not (tex is Texture2D):
		_render_prop_snapshot(e, prop_id)
	refresh_detail()


func _prop_cache_path(e: Dictionary, prop_id: String) -> String:
	var entry_path := ProjectSettings.globalize_path(String(e.get("dir", "")).path_join(String(e.get("entry", ""))))
	var mtime := 0
	if FileAccess.file_exists(entry_path):
		mtime = FileAccess.get_modified_time(entry_path)
	var model_abs := ProjectSettings.globalize_path(String(e.get("dir", "")).path_join("model.glb"))
	if FileAccess.file_exists(model_abs):
		mtime += FileAccess.get_modified_time(model_abs)
	var sig := "p1|%s|%s|%s|%d" % [String(e.get("id", "")), prop_id, entry_path, mtime]
	var hashed := sig.sha256_text().substr(0, 12)
	var safe := String(e.get("id", "plugin")).replace(":", "_").replace("/", "_")
	return THUMB_CACHE_DIR.path_join("%s_prop_%s.png" % [safe, hashed])


func _mesh_triangle_count(mesh: Mesh) -> int:
	var total := 0
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var idx = arrays[Mesh.ARRAY_INDEX]
		if idx is PackedInt32Array and idx.size() > 0:
			total += int(idx.size() / 3.0)
		else:
			var verts = arrays[Mesh.ARRAY_VERTEX]
			if verts is PackedVector3Array:
				total += int(verts.size() / 3.0)
	return total


func _render_prop_snapshot(e: Dictionary, prop_id: String) -> void:
	var key := String(e.get("key", ""))
	var ck := key + "|" + prop_id
	if _prop_rendering.has(ck):
		return
	_prop_rendering[ck] = true
	var cache := _prop_cache_path(e, prop_id)
	if cache != "" and FileAccess.file_exists(cache):
		var cached_tex := _load_texture_path(cache)
		if cached_tex != null:
			_prop_textures[ck] = cached_tex
			_prop_rendering.erase(ck)
			refresh_detail()
			return
	if DisplayServer.get_name() == "headless" or manager == null:
		_prop_rendering.erase(ck)
		return
	var def: Dictionary = manager.get_preview_prop_def(String(e.get("id", "")), prop_id)
	var builder = def.get("builder", null)
	if not (builder is Callable):
		_prop_rendering.erase(ck)
		refresh_detail()
		return
	var mesh = (builder as Callable).call()
	if not (mesh is Mesh):
		_prop_rendering.erase(ck)
		refresh_detail()
		return
	var img := await _snapshot_mesh(mesh as Mesh)
	_prop_rendering.erase(ck)
	if img == null or img.is_empty():
		refresh_detail()
		return
	var aabb: AABB = (mesh as Mesh).get_aabb()
	_prop_metrics[ck] = {"tris": _mesh_triangle_count(mesh as Mesh), "size": aabb.size}
	_prop_textures[ck] = ImageTexture.create_from_image(img)
	if cache != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(THUMB_CACHE_DIR))
		img.save_png(ProjectSettings.globalize_path(cache))
	refresh_detail()


func _make_detail_preview(e: Dictionary, height: float) -> Control:
	var key := String(e.get("key", ""))
	var prop_id := String(_prop_view.get(key, ""))
	if prop_id == "":
		return _make_preview(e, height)
	var ck := key + "|" + prop_id
	var wrap := Acrylic.mask()
	wrap.custom_minimum_size = Vector2(0, height)
	wrap.clip_contents = true
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex = _prop_textures.get(ck, null)
	if tex is Texture2D:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wrap.add_child(tr)
	else:
		var cover := LibraryCover.new()
		cover.configure(abs(int(hash(ck))), _category_accent(String(e.get("category", "其他"))))
		cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		wrap.add_child(cover)
		var tip := _label("正在生成单件 3D 快照…" if _prop_rendering.has(ck) else "该内容项暂时没有 3D 快照", 12, Color(0.86, 0.98, 1.0, 0.92))
		tip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		wrap.add_child(tip)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _info_style())
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -26.0
	bar.offset_bottom = -6.0
	bar.offset_left = 6.0
	bar.offset_right = -6.0
	var bar_label := _label(_prop_metrics_text(ck), 10, Color(0.10, 0.24, 0.30))
	bar_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bar_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(bar_label)
	wrap.add_child(bar)
	return wrap


func _prop_metrics_text(ck: String) -> String:
	if not _prop_metrics.has(ck):
		if _prop_rendering.has(ck):
			return "渲染中…"
		return "尚未生成快照"
	var m: Dictionary = _prop_metrics[ck]
	var sz: Vector3 = m.get("size", Vector3.ZERO)
	return "尺寸 %.2f × %.2f × %.2f m · %d 面" % [sz.x, sz.y, sz.z, int(m.get("tris", 0))]


# ---------------- 新建 / 编辑插件 ----------------

func _ensure_editor_dialog() -> void:
	if editor_dialog != null and is_instance_valid(editor_dialog):
		return
	editor_dialog = JHRailPluginEditorDialog.new()
	editor_dialog.name = "PluginEditorDialog"
	_dialog_host().add_child(editor_dialog)
	editor_dialog.submitted.connect(_on_editor_submitted)
	editor_dialog.canceled.connect(func() -> void: _set_status("已取消，插件文件没有改动。", 2.0))


func _open_create_dialog() -> void:
	_ensure_editor_dialog()
	editor_dialog.setup_create()
	editor_dialog.popup_centered()
	_set_status("新建插件：填表并选一个 GLB 模型。", 0.0)


func _open_edit_dialog(key: String) -> void:
	var e := _entry_by_key(key)
	if e.is_empty():
		return
	if String(e.get("source", "")) != "用户安装":
		_set_status("内置插件只读：只能启停，不能改参数或贴图。", 3.0)
		return
	_ensure_editor_dialog()
	var rec := e.duplicate(true)
	var manifest_path := ProjectSettings.globalize_path(String(e.get("dir", "")).path_join("plugin.json"))
	if FileAccess.file_exists(manifest_path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
		if parsed is Dictionary:
			rec["manifest"] = parsed
	editor_dialog.setup_edit(rec)
	editor_dialog.popup_centered()
	_set_status("编辑插件：保存只写 user:// 目录，内置插件不受影响。", 0.0)


func _on_editor_submitted(data: Dictionary) -> void:
	if String(data.get("mode", "")) == "create":
		_create_plugin_from_glb(data)
	else:
		_save_plugin_edit(data)


func _sanitize_id(raw: String) -> String:
	var out := ""
	for ch in raw.strip_edges().to_lower():
		var c := String(ch)
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_" or c == "-":
			out += c
		elif c == " " or c == ".":
			out += "_"
	if out.is_empty():
		out = "glb_plugin"
	return out.substr(0, 40)


## 返回创建的插件绝对目录；失败返回空字符串。
func _create_plugin_from_glb(data: Dictionary, root_user: String = "user://plugins") -> String:
	var pid := String(data.get("id", "")).strip_edges().to_lower()
	if not JHRailJhrPackage.is_identity_id(pid):
		_set_status("创建失败：插件 ID 必须是「2 位类别码 + 8 位身份码」共 10 位（当前：%s）。" % pid, 5.0)
		return ""
	var dir := root_user.path_join(pid)
	var dir_abs := ProjectSettings.globalize_path(dir)
	if DirAccess.dir_exists_absolute(dir_abs):
		_set_status("创建失败：%s 里已经有 %s 了。" % [root_user, pid], 4.0)
		return ""
	DirAccess.make_dir_recursive_absolute(dir_abs)
	if not _copy_file(String(data.get("glb_path", "")), dir_abs.path_join("model.glb")):
		_set_status("创建失败：复制 GLB 时出错。", 4.0)
		return ""
	var thumbnail := ""
	var cover := String(data.get("cover_path", ""))
	if cover != "" and FileAccess.file_exists(cover):
		var ext := _image_ext(cover)
		thumbnail = "cover." + ext
		if not _copy_file(cover, dir_abs.path_join(thumbnail)):
			thumbnail = ""
	var prop_id := pid + "_model"
	var scale := float(data.get("scale", 1.0))
	var scenery_cat := String(data.get("scenery_category", "building"))
	var manifest := {
		"id": pid,
		"name": String(data.get("name", pid)),
		"version": String(data.get("version", "1.0.0")),
		"author": String(data.get("author", "")),
		"description": String(data.get("description", "")),
		"api_version": PluginManager.API_VERSION,
		"entry": "plugin.gd",
		"category": String(data.get("category", "其他")),
		"tags": data.get("tags", []),
		"preview_prop": prop_id,
		"model": "model.glb",
		"scale": scale,
		"scenery_category": scenery_cat,
		"managed": "jhr_plugin_manager",
		"default_enabled": true,
	}
	if thumbnail != "":
		manifest["thumbnail"] = thumbnail
	if not _write_manifest(dir_abs, manifest):
		_set_status("创建失败：写 plugin.json 出错。", 4.0)
		return ""
	if not _write_managed_scripts(dir_abs, pid, String(data.get("name", pid)), prop_id, scenery_cat, scale):
		_set_status("创建失败：写 plugin.gd 出错。", 4.0)
		return ""
	if root_user == "user://plugins":
		_prepare_vehicle_views("user://plugins".path_join(pid))
		_prop_textures.clear()
		_prop_metrics.clear()
		_prop_view.clear()
		if manager != null:
			manager.reload()
		refresh_all(false)
		_set_status("已创建插件「%s」（%s）；在详情里可逐项看 3D。" % [String(data.get("name", pid)), pid], 6.0)
		_open_detail(TYPE_CONTENT + ":" + pid)
	return dir_abs


func _save_plugin_edit(data: Dictionary) -> void:
	var dir := String(data.get("dir", ""))
	if not dir.begins_with("user://"):
		_set_status("拒绝保存：只能编辑 user:// 下的插件。", 3.0)
		return
	var dir_abs := ProjectSettings.globalize_path(dir)
	var manifest_path := dir_abs.path_join("plugin.json")
	if not FileAccess.file_exists(manifest_path):
		_set_status("保存失败：找不到 plugin.json。", 3.0)
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if not (parsed is Dictionary):
		_set_status("保存失败：plugin.json 不是合法 JSON 对象。", 3.0)
		return
	var manifest: Dictionary = parsed
	manifest["name"] = String(data.get("name", ""))
	manifest["version"] = String(data.get("version", ""))
	manifest["author"] = String(data.get("author", ""))
	manifest["description"] = String(data.get("description", ""))
	manifest["category"] = String(data.get("category", ""))
	manifest["tags"] = data.get("tags", [])
	manifest["scale"] = float(data.get("scale", 1.0))
	manifest["scenery_category"] = String(data.get("scenery_category", "building"))
	var new_glb := String(data.get("glb_path", ""))
	if new_glb != "":
		if not FileAccess.file_exists(new_glb):
			_set_status("保存失败：GLB 文件不存在：" + new_glb, 4.0)
			return
		if not _copy_file(new_glb, dir_abs.path_join("model.glb")):
			_set_status("保存失败：替换 GLB 时出错。", 4.0)
			return
		manifest["model"] = "model.glb"
	var cover := String(data.get("cover_path", ""))
	if cover != "" and FileAccess.file_exists(cover):
		var name_c := "cover." + _image_ext(cover)
		if _copy_file(cover, dir_abs.path_join(name_c)):
			manifest["thumbnail"] = name_c
	if not _write_manifest(dir_abs, manifest):
		_set_status("保存失败：写 plugin.json 出错。", 4.0)
		return
	if String(manifest.get("managed", "")) == "jhr_plugin_manager":
		var pid := String(manifest.get("id", ""))
		var prop_id := String(manifest.get("preview_prop", pid + "_model"))
		var name_txt := String(data.get("name", pid))
		_write_managed_scripts(dir_abs, pid, name_txt, prop_id, String(manifest.get("scenery_category", "building")), float(manifest.get("scale", 1.0)))
	_prepare_vehicle_views("user://plugins".path_join(dir_abs.get_file()))
	_prop_textures.clear()
	_prop_metrics.clear()
	if manager != null:
		manager.reload()
	refresh_all(true)
	_set_status("已保存插件「%s」；下次启动会按新参数生效。" % String(data.get("name", "")), 6.0)


func _image_ext(path: String) -> String:
	var ext := path.get_extension().to_lower()
	if ext == "jpeg":
		ext = "jpg"
	if not (ext in ["png", "jpg", "webp", "bmp", "tga"]):
		ext = "png"
	return ext


func _write_manifest(dir_abs: String, manifest: Dictionary) -> bool:
	var f := FileAccess.open(dir_abs.path_join("plugin.json"), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(manifest, "  "))
	f.close()
	return true


func _write_managed_scripts(dir_abs: String, pid: String, display_name: String, prop_id: String, scenery_cat: String, scale: float) -> bool:
	var script := _managed_script_text(pid, display_name, prop_id, scenery_cat, scale)
	var f := FileAccess.open(dir_abs.path_join("plugin.gd"), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(script)
	f.close()
	return true


func _managed_script_text(pid: String, display_name: String, prop_id: String, scenery_cat: String, scale: float) -> String:
	var safe_name := display_name.replace("\\", " ").replace("\"", "'")
	var safe_cat := scenery_cat if scenery_cat in ["building", "tree", "near"] else "building"
	var lines: Array = [
		"extends JHPlugin",
		"## 由 JHRail 插件管理器生成：运行时读取 GLB 并注册为景物。",
		"",
		"const PLUGIN_ID := \"%s\"" % pid,
		"const PROP_ID := \"%s\"" % prop_id,
		"const DISPLAY_NAME := \"%s\"" % safe_name,
		"const MODEL_FILE := \"model.glb\"",
		"const SCALE := %s" % str(scale),
		"const SCENERY_CATEGORY := \"%s\"" % safe_cat,
		"",
		"",
		"func on_enable() -> void:",
		"\tvar dir := \"user://plugins\".path_join(PLUGIN_ID)",
		"\tapi.register_prop(PROP_ID, {",
		"\t\t\"builder\": func() -> Mesh:",
		"\t\t\treturn JHRailGlbPropFactory.build(dir.path_join(MODEL_FILE)),",
		"\t\t\"display_name\": DISPLAY_NAME,",
		"\t\t\"weight\": 1.0,",
		"\t\t\"category\": SCENERY_CATEGORY,",
		"\t\t\"scale\": Vector2(SCALE, SCALE * 1.08),",
		"\t\t\"shadow\": true,",
		"\t})",
	]
	return "\n".join(PackedStringArray(lines)) + "\n"


func _copy_file(src: String, dst: String) -> bool:
	if src == "" or not FileAccess.file_exists(src):
		return false
	var bytes := FileAccess.get_file_as_bytes(src)
	var f := FileAccess.open(dst, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.close()
	return true


# ---------------- .JHR 导入 / 导出 ----------------

func _on_import_file_selected(path: String) -> void:
	if JHRailJhrPackage.is_package(path):
		_import_package(path)
		return
	if path.get_file().to_lower() == "plugin.json":
		_on_import_dir_selected(path.get_base_dir())
		return
	var ext := path.get_extension().to_lower()
	if ext == "glb" or ext == "gltf":
		_ensure_editor_dialog()
		var base := path.get_file().get_basename()
		editor_dialog.setup_create()
		editor_dialog.name_edit.text = base
		editor_dialog.call("_refresh_auto_id")
		editor_dialog.glb_path = path
		editor_dialog.glb_value.text = path
		editor_dialog.popup_centered()
		_set_status("已把 GLB 放进新建向导，填好名称即可创建。", 5.0)
		return
	_set_status("无法识别这个文件：请选 .jhr、plugin.json 或 .glb。", 3.0)


var _import_plan: Array = []


func _plugin_root_abs() -> String:
	var root_user := "user://plugins" if _import_kind == TYPE_CONTENT else "user://gui_mods"
	var root_abs := ProjectSettings.globalize_path(root_user)
	DirAccess.make_dir_recursive_absolute(root_abs)
	return root_abs


## 手机端窗口本身不画，只有 root 被搬进主视口的 CanvasLayer；
## 弹窗必须挂在当前真正可见的那层下面，否则 Android 上永远看不见。
func _dialog_host() -> Node:
	if _scene_layer != null and root != null:
		return root
	return self


## 登记一条待安装项。dest 由 plugin.json 的 id 决定；目录已存在即视为同名冲突。
func _make_plan_item(src_kind: String, src_path: String, prefix: String, manifest: Dictionary) -> Dictionary:
	var root_abs := _plugin_root_abs()
	var raw_id := String(manifest.get("id", "")).strip_edges()
	if raw_id.is_empty():
		raw_id = String(src_path.get_file()).get_basename() if src_kind == "zip" else String(src_path.get_file())
	var dest := root_abs.path_join(_safe_dir_name(raw_id))
	return {
		"src_kind": src_kind, "src_path": src_path, "prefix": prefix,
		"manifest": manifest, "id": raw_id, "dest": dest,
		"exclude": PackedStringArray(), "conflict": DirAccess.dir_exists_absolute(dest),
	}


## 导入 .JHR：包内可以有多个 plugin.json，各自拆成独立插件安装（互不重复落地）。
## 同名插件由用户拍板：覆盖安装 / 跳过冲突项 / 取消。
func _import_package(path: String) -> void:
	var manifests: Array = JHRailJhrPackage.list_manifests(path)
	if manifests.is_empty():
		_set_status("导入失败：包里没有可读的 plugin.json。", 4.0)
		return
	var nested := PackedStringArray()
	for item in manifests:
		var pre := String(item["prefix"])
		if not pre.is_empty():
			nested.append(pre)
	_import_plan.clear()
	for item in manifests:
		var prefix := String(item["prefix"])
		var plan := _make_plan_item("zip", path, prefix, item["manifest"])
		if prefix.is_empty() and not nested.is_empty():
			# 根目录的插件顺手把子目录里别的插件也装进来 —— 那就不叫彼此独立了
			plan["exclude"] = nested
		_import_plan.append(plan)
	_review_import_plan()


## 有同名冲突就弹 UI 让用户选；没有冲突直接装。
func _review_import_plan() -> void:
	if _import_plan.is_empty():
		_set_status("导入失败：没有可安装的插件。", 4.0)
		return
	var conflicts: Array = []
	for item in _import_plan:
		if bool(item["conflict"]):
			conflicts.append("· %s（版本 %s）" % [String(item["id"]), String(item["manifest"].get("version", "?"))])
	if conflicts.is_empty():
		_run_import(true, false)
		return
	var host := _dialog_host()
	var stale := host.get_node_or_null("ImportConflictDialog")
	if stale != null:
		host.remove_child(stale)
		stale.queue_free()
	var dlg := ConfirmationDialog.new()
	dlg.name = "ImportConflictDialog"
	dlg.title = "插件已存在"
	dlg.dialog_text = "已经装过同名插件：\n\n%s\n\n覆盖安装 = 删掉旧目录重新解包；跳过冲突项 = 保留现在这一份。" % "\n".join(conflicts)
	dlg.ok_button_text = "覆盖安装"
	dlg.cancel_button_text = "取消"
	dlg.add_button("跳过冲突项", true, "skip")
	dlg.confirmed.connect(func() -> void:
		dlg.hide()
		_run_import(true, false)
	)
	dlg.canceled.connect(func() -> void:
		_import_plan.clear()
		_set_status("已取消导入，插件没有改动。", 3.0)
	)
	dlg.custom_action.connect(func(action: StringName) -> void:
		if action == &"skip":
			dlg.hide()
			_run_import(false, true)
		else:
			_import_plan.clear()
	)
	dlg.visibility_changed.connect(func() -> void:
		if not dlg.visible:
			dlg.queue_free()
	)
	host.add_child(dlg)
	dlg.popup_centered(Vector2i(520, 260))


func _prepare_vehicle_views(folder: String) -> void:
	var m := VehicleRegistry.installed_manifest(folder)
	if m.is_empty():
		return
	var baker := get_node_or_null("VehicleSideViews")
	if baker == null:
		baker = preload("res://src/train/vehicle_side_views.gd").new()
		baker.name = "VehicleSideViews"
		add_child(baker)
	var specs: Array = []
	for v in VehicleRegistry.catalog():
		if v.manifest_path == m._path:
			specs.append(v)
	baker.prepare(specs)

func _run_import(overwrite: bool, skip_conflicts: bool) -> void:
	var imported: Array = []
	var skipped := 0
	var failed := ""
	for item in _import_plan:
		var dest := String(item["dest"])
		var exists := DirAccess.dir_exists_absolute(dest)
		if exists and (skip_conflicts or not overwrite):
			skipped += 1
			continue
		if exists:
			JHRailJhrPackage.purge_dir(dest)
		var res: Dictionary
		if String(item["src_kind"]) == "dir":
			var copied := _copy_dir_recursive(String(item["src_path"]), dest)
			res = {"ok": copied, "files": 0, "error": "" if copied else ("复制目录失败：" + String(item["src_path"]))}
		else:
			res = JHRailJhrPackage.unpack_subtree(String(item["src_path"]), String(item["prefix"]), dest, item["exclude"])
		if not bool(res.get("ok", false)):
			failed = String(res.get("error", "未知错误"))
			break
		if not FileAccess.file_exists(dest.path_join("plugin.json")):
			failed = "解包后缺少 plugin.json：" + dest
			break
		if _import_kind == TYPE_CONTENT:
			_prepare_vehicle_views("user://plugins".path_join(dest.get_file()))
		imported.append(String(item["id"]))
	_import_plan.clear()
	if failed != "":
		_set_status("导入失败：" + failed, 5.0)
		return
	_prop_textures.clear()
	_prop_metrics.clear()
	if _import_kind == TYPE_CONTENT and manager != null:
		manager.reload()
	elif gui_mods != null:
		gui_mods.reload()
	refresh_all(false)
	var msg := ""
	if imported.is_empty():
		msg = "没有安装任何插件"
	elif imported.size() == 1:
		msg = "已安装：%s" % String(imported[0])
	else:
		msg = "已安装 %d 个插件：%s" % [imported.size(), ", ".join(PackedStringArray(imported))]
	if skipped > 0:
		msg += "；跳过 %d 个同名插件" % skipped
	_set_status(msg + "。", 6.0)


func _open_export(key: String) -> void:
	var e := _entry_by_key(key)
	if e.is_empty():
		return
	var dir := String(e.get("dir", ""))
	if dir == "":
		_set_status("该插件没有可打包的目录。", 2.0)
		return
	_export_key = key
	var base := ProjectSettings.globalize_path("user://plugin_exports")
	DirAccess.make_dir_recursive_absolute(base)
	export_dialog.current_dir = base
	export_dialog.current_file = String(e.get("id", "plugin")) + JHRailJhrPackage.EXTENSION
	export_dialog.popup_centered_ratio(0.6)


func _on_export_selected(path: String) -> void:
	var e := _entry_by_key(_export_key)
	if e.is_empty():
		_set_status("导出失败：找不到该插件。", 3.0)
		return
	var out_path := JHRailJhrPackage.normalize_path(path)
	var res := JHRailJhrPackage.pack_dir(String(e.get("dir", "")), out_path)
	if not bool(res.get("ok", false)):
		_set_status("导出失败：" + String(res.get("error", "")), 4.0)
		return
	_set_status("已导出 %d 个文件到 %s" % [int(res.get("files", 0)), JHRailJhrPackage.absolutize(out_path)], 6.0)
