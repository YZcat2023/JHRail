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
const DESIGN_WIDTH := 1240
const DESIGN_HEIGHT := 820
const VIEW_GRID := "grid"
const VIEW_LIST := "list"
const TYPE_CONTENT := "content"
const TYPE_MOD := "mod"
const TYPE_TABS := ["全部类型", "内容插件", "自定义界面"]
const STATUS_TABS := ["全部状态", "已启用", "未启用", "不可用"]
const SOURCE_TABS := ["全部来源", "项目内置", "用户安装"]
const DEP_TABS := ["全部依赖", "有依赖", "被依赖", "无依赖"]
const SORT_TABS := ["名称", "版本", "状态", "作者", "错误数"]
const AUTO_GROUPS := [
	{"id": "all", "label": "全部插件", "section": "状态"},
	{"id": "enabled", "label": "已启用", "section": "状态"},
	{"id": "disabled", "label": "未启用", "section": "状态"},
	{"id": "invalid", "label": "不可用", "section": "状态"},
	{"id": "favorites", "label": "收藏", "section": "状态"},
	{"id": "builtin_source", "label": "项目内置", "section": "来源"},
	{"id": "user_source", "label": "用户安装", "section": "来源"},
	{"id": "has_deps", "label": "有依赖", "section": "依赖"},
	{"id": "depended", "label": "被其它插件依赖", "section": "依赖"},
]
const CATEGORY_ORDER := ["景物与扩展", "建筑与城市", "植被与树林", "车辆与编组", "信号与闭塞", "界面与风格", "音频", "工具"]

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
var favorite_only := false
var _syncing_filters := false
var _group_buttons: Dictionary = {}
var nav_group: ButtonGroup
var _custom_group_rows: Array = []
var _import_kind := TYPE_CONTENT
var _pending_remove_key := ""
var _pending_export_name := ""
var _status_clear_timer := 0.0
var _window_ready := false
var _dbg_header: Control
var _dbg_buttons: Control
var _scene_layer: CanvasLayer
var _embedded_open := false

var root: Control
var backdrop_rect: ColorRect
var ui_theme: Theme
var font_ui: SystemFont
var title_label: Label
var subtitle_label: Label
var stats_label: Label
var search_edit: LineEdit
var type_option: Button
var status_option: Button
var source_option: Button
var category_option: Button
var dep_option: Button
var sort_option: Button
var favorite_check: CheckBox
var group_scroll_box: VBoxContainer
var list_summary: Label
var list_box: VBoxContainer
var detail_box: VBoxContainer
var detail_title: Label
var status_label: Label
var new_group_edit: LineEdit
var context_menu: InlineMenu

class InlineMenu extends Control:
	signal id_pressed(id: int)
	var panel := PanelContainer.new()
	var rows := VBoxContainer.new()
	var item_count: int:
		get: return rows.get_child_count()

	func _init(styles: Theme) -> void:
		hide()
		theme = styles
		mouse_force_pass_scroll_events = false
		add_child(panel)
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		panel.add_theme_stylebox_override("panel", styles.get_stylebox("panel", "PopupMenu"))
		panel.add_child(rows)
		rows.add_theme_constant_override("separation", 2)
		resized.connect(hide)

	func clear() -> void:
		for child in rows.get_children():
			rows.remove_child(child)
			child.queue_free()

	func add_separator() -> void:
		rows.add_child(HSeparator.new())

	func add_item(caption: String, id: int) -> void:
		var b := Button.new()
		b.text = caption
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(268, 32)
		b.add_theme_font_size_override("font_size", 18)
		b.add_theme_color_override("font_color", Color("192938"))
		b.add_theme_color_override("font_disabled_color", Color("888e96"))
		var blank := StyleBoxEmpty.new()
		blank.content_margin_left = 12
		blank.content_margin_right = 12
		for state in ["normal", "disabled", "focus"]:
			b.add_theme_stylebox_override(state, blank)
		var highlight := theme.get_stylebox("hover", "PopupMenu").duplicate() as StyleBoxFlat
		highlight.content_margin_left = 12
		highlight.content_margin_right = 12
		for state in ["hover", "pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(state, highlight)
		for state in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(state, Color("102032"))
		b.pressed.connect(func():
			hide()
			id_pressed.emit(id)
		)
		rows.add_child(b)

	func set_item_disabled(index: int, value: bool) -> void:
		(rows.get_child(index) as Button).disabled = value

	func get_item_text(index: int) -> String:
		var b := rows.get_child(index) as Button
		return b.text if b else ""

	func open_at(point: Vector2) -> void:
		move_to_front()
		show()
		panel.reset_size()
		panel.position = point.clamp(Vector2.ZERO, (size - panel.size).max(Vector2.ZERO))
		for child in rows.get_children():
			if child is Button and not child.disabled:
				child.grab_focus()
				break

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			accept_event()
			hide()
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
var grid_box: Acrylic.CardGrid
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
var _chip_gradient_cache: Dictionary = {}
var _empty_state: Control
var _drop_layer: Control
var _drop_panel: PanelContainer
var _drop_box: VBoxContainer
var _drop_src = null
var scroll_fade: ColorRect
var scroll_fade_mat: ShaderMaterial
var _size_cache := -1.0
var _thumb_viewport: SubViewport
var _thumb_world: Node3D
var _thumb_camera: Camera3D
var _thumb_mesh_instance: MeshInstance3D
var _detail_preview_rect: TextureRect
var _prop_view: Dictionary = {}
var _prop_textures: Dictionary = {}
## 车型缩略图缓存（res://plugins/vehicles/<包>/jhr_item_<id>.png）。
var _vehicle_textures: Dictionary = {}
var _prop_metrics: Dictionary = {}
var _prop_rendering: Dictionary = {}
var editor_dialog: JHRailPluginEditorDialog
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
	# 字号与间距统一按窗口比例缩放：设计稿 1240x820 为 100%，缩放窗口时整屏等比放大/缩小。
	content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	content_scale_size = Vector2i(DESIGN_WIDTH, DESIGN_HEIGHT)
	# 按高度定标、宽度自适应：窗口比例变化时不留黑边。
	content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP_HEIGHT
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
		await _capture_route_backdrop()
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
	if not _embedded_open:
		await _capture_route_backdrop()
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


## 把遮罩在窗口里的位置换算成 0..1 的取样坐标，让背景取样与真实背景对齐。
func _sync_scroll_fade() -> void:
	if scroll_fade == null or not is_instance_valid(scroll_fade) or scroll_fade_mat == null:
		return
	if root == null or root.size.x <= 0.0 or root.size.y <= 0.0:
		return
	var base: Vector2 = root.get_global_rect().position
	var r: Rect2 = scroll_fade.get_global_rect()
	scroll_fade_mat.set_shader_parameter("rect_origin", (r.position - base) / root.size)
	scroll_fade_mat.set_shader_parameter("rect_size", r.size / root.size)


func _capture_route_backdrop() -> void:
	if backdrop_rect == null or not is_instance_valid(backdrop_rect):
		return
	if main_ref == null or not is_instance_valid(main_ref):
		Acrylic.set_route_frame(backdrop_rect, null)
		return
	var source_viewport := main_ref.get_viewport() as Viewport
	if source_viewport == null or source_viewport.get_texture() == null:
		Acrylic.set_route_frame(backdrop_rect, null)
		return
	var hidden_layers: Array[CanvasLayer] = []
	for child in main_ref.get_children():
		if child is CanvasLayer and child.visible:
			var layer := child as CanvasLayer
			layer.visible = false
			hidden_layers.append(layer)
	if not hidden_layers.is_empty():
		await RenderingServer.frame_post_draw
	var frame := source_viewport.get_texture().get_image()
	for layer in hidden_layers:
		layer.visible = true
	if frame == null or frame.is_empty():
		Acrylic.set_route_frame(backdrop_rect, null)
		return

	# Capture only the live game viewport, crop it to the plugin window's aspect,
	# and keep the in-memory background at or below the project's 640x360 limit.
	var target_aspect := float(size.x) / maxf(float(size.y), 1.0)
	var frame_width := frame.get_width()
	var frame_height := frame.get_height()
	var frame_aspect := float(frame_width) / maxf(float(frame_height), 1.0)
	var crop := Rect2i(0, 0, frame_width, frame_height)
	if frame_aspect > target_aspect:
		crop.size.x = maxi(1, roundi(float(frame_height) * target_aspect))
		crop.position.x = floori(float(frame_width - crop.size.x) * 0.5)
	elif frame_aspect < target_aspect:
		crop.size.y = maxi(1, roundi(float(frame_width) / target_aspect))
		crop.position.y = floori(float(frame_height - crop.size.y) * 0.5)
	if crop.size != Vector2i(frame_width, frame_height):
		var cropped := Image.create(crop.size.x, crop.size.y, false, frame.get_format())
		cropped.blit_rect(frame, crop, Vector2i.ZERO)
		frame = cropped
	var scale := minf(1.0, minf(480.0 / float(frame.get_width()), 270.0 / float(frame.get_height())))
	if scale < 1.0:
		frame.resize(maxi(1, roundi(frame.get_width() * scale)), maxi(1, roundi(frame.get_height() * scale)), Image.INTERPOLATE_LANCZOS)
	frame.convert(Image.FORMAT_RGBA8)
	# 真高斯模糊：三次盒式卷积逼近（横向+纵向各三轮），比着色器里十几个采样点更平滑。
	_gaussian_blur_image(frame, 3, 8)
	var frame_tex := ImageTexture.create_from_image(frame)
	Acrylic.set_route_frame(backdrop_rect, frame_tex)
	if scroll_fade_mat != null:
		scroll_fade_mat.set_shader_parameter("route_frame", frame_tex)
		scroll_fade_mat.set_shader_parameter("has_route_frame", true)
	_sync_scroll_fade()


func _gaussian_blur_image(img: Image, passes: int, radius: int) -> void:
	var w := img.get_width()
	var h := img.get_height()
	if w < 2 or h < 2:
		return
	var buf := PackedFloat32Array()
	buf.resize(w * h * 3)
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			var i := (y * w + x) * 3
			buf[i] = c.r
			buf[i + 1] = c.g
			buf[i + 2] = c.b
	for _p in maxi(1, passes):
		buf = _box_blur_rgb(buf, w, h, maxi(1, radius))
	for y in h:
		for x in w:
			var i := (y * w + x) * 3
			img.set_pixel(x, y, Color(buf[i], buf[i + 1], buf[i + 2], 1.0))


func _box_blur_rgb(src: PackedFloat32Array, w: int, h: int, r: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(src.size())
	var pass_c := PackedFloat32Array()
	pass_c.resize(src.size())
	var inv := 1.0 / float(2 * r + 1)
	for y in h:
		var base := y * w * 3
		var acc := Vector3.ZERO
		for k in range(-r, r + 1):
			var x0 := clampi(k, 0, w - 1)
			var i0 := base + x0 * 3
			acc += Vector3(src[i0], src[i0 + 1], src[i0 + 2])
		for x in w:
			var o := base + x * 3
			tmp[o] = acc.x * inv
			tmp[o + 1] = acc.y * inv
			tmp[o + 2] = acc.z * inv
			var xo := clampi(x - r, 0, w - 1)
			var xi := clampi(x + r + 1, 0, w - 1)
			acc += Vector3(src[base + xi * 3], src[base + xi * 3 + 1], src[base + xi * 3 + 2])
			acc -= Vector3(src[base + xo * 3], src[base + xo * 3 + 1], src[base + xo * 3 + 2])
	for x in w:
		var acc_v := Vector3.ZERO
		for k in range(-r, r + 1):
			var y0 := clampi(k, 0, h - 1)
			var i1 := (y0 * w + x) * 3
			acc_v += Vector3(tmp[i1], tmp[i1 + 1], tmp[i1 + 2])
		for y in h:
			var o2 := (y * w + x) * 3
			pass_c[o2] = acc_v.x * inv
			pass_c[o2 + 1] = acc_v.y * inv
			pass_c[o2 + 2] = acc_v.z * inv
			var yo := clampi(y - r, 0, h - 1)
			var yi := clampi(y + r + 1, 0, h - 1)
			var io2 := (yo * w + x) * 3
			var ii2 := (yi * w + x) * 3
			acc_v += Vector3(tmp[ii2], tmp[ii2 + 1], tmp[ii2 + 2])
			acc_v -= Vector3(tmp[io2], tmp[io2 + 1], tmp[io2 + 2])
	return pass_c

func close_window() -> void:
	if editor_dialog != null:
		editor_dialog.hide()
	if root != null:
		for modal in root.get_children():
			if modal is JHRailAppModal:
				modal.close()
	if context_menu != null:
		context_menu.hide()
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


func _input(event: InputEvent) -> void:
	if root != null and root.has_node("AppModal"):
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			var modal := root.get_node("AppModal") as JHRailAppModal
			while modal.has_node("AppModal"):
				modal = modal.get_node("AppModal")
			modal.close()
			get_viewport().set_input_as_handled()
		return
	if editor_dialog != null and editor_dialog.visible:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			if get_tree().get_first_node_in_group("choice_overlay") == null:
				editor_dialog._on_cancel()
				root.get_viewport().set_input_as_handled()
		return
	if context_menu != null and context_menu.is_visible_in_tree():
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			context_menu.hide()
			get_viewport().set_input_as_handled()
		return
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
	ui_theme.default_font_size = 15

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
		ui_theme.set_font_size("font_size", cls, 15)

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
	ui_theme.set_font_size("font_size", "LineEdit", 15)
	ui_theme.set_color("font_color", "Label", Color(0.08, 0.18, 0.22))
	ui_theme.set_color("font_color", "CheckBox", Color(0.08, 0.18, 0.22))
	ui_theme.set_color("font_color", "CheckButton", Color(0.08, 0.18, 0.22))
	ui_theme.set_color("font_color", "RichTextLabel", Color(0.08, 0.18, 0.22))
	ui_theme.set_color("default_color", "RichTextLabel", Color(0.08, 0.18, 0.22))
	ui_theme.set_font_size("font_size", "Label", 15)
	ui_theme.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	ui_theme.set_stylebox("panel", "HSplitContainer", StyleBoxEmpty.new())
	ui_theme.set_stylebox("panel", "PanelContainer", StyleBoxEmpty.new())

	# 下拉菜单不再是系统深灰方块：圆角浅色玻璃面板 + 圆角高亮行。
	var menu_panel := StyleBoxFlat.new()
	menu_panel.bg_color = Color(0.985, 0.985, 1.0, 0.99)
	menu_panel.set_corner_radius_all(14)
	menu_panel.set_border_width_all(0)
	menu_panel.shadow_color = Color(0.10, 0.14, 0.22, 0.20)
	menu_panel.shadow_size = 12
	menu_panel.content_margin_left = 6.0
	menu_panel.content_margin_right = 6.0
	menu_panel.content_margin_top = 8.0
	menu_panel.content_margin_bottom = 8.0
	ui_theme.set_stylebox("panel", "PopupMenu", menu_panel)
	var menu_hover := StyleBoxFlat.new()
	menu_hover.bg_color = Color(0.80, 0.85, 1.0, 0.90)
	menu_hover.set_corner_radius_all(9)
	ui_theme.set_stylebox("hover", "PopupMenu", menu_hover)
	ui_theme.set_color("font_color", "PopupMenu", Color(0.10, 0.16, 0.22))
	ui_theme.set_color("font_hover_color", "PopupMenu", Color(0.05, 0.10, 0.18))
	ui_theme.set_color("font_separator_color", "PopupMenu", Color(0.35, 0.42, 0.50))
	ui_theme.set_font_size("font_size", "PopupMenu", 18)
	ui_theme.set_constant("v_separation", "PopupMenu", 6)
	ui_theme.set_constant("item_start_padding", "PopupMenu", 12)
	ui_theme.set_constant("item_end_padding", "PopupMenu", 12)
	ui_theme.set_constant("outline_size", "PopupMenu", 0)

	# 引擎内文件对话框（非原生）统一成浅色圆角面板，避免冒出深灰系统外观。
	# 弹窗已全部改成应用内自绘（JHRailAppModal），这里不再需要给原生对话框刷样式。
	var list_panel := StyleBoxFlat.new()
	list_panel.bg_color = Color(1.0, 1.0, 1.0, 0.92)
	list_panel.set_corner_radius_all(12)
	list_panel.set_border_width_all(0)
	for cls_l in ["ItemList", "Tree"]:
		ui_theme.set_stylebox("panel", cls_l, list_panel)
		ui_theme.set_stylebox("focus", cls_l, StyleBoxEmpty.new())
		ui_theme.set_color("font_color", cls_l, Color(0.10, 0.16, 0.22))
		ui_theme.set_color("font_selected_color", cls_l, Color(1.0, 1.0, 1.0))
		ui_theme.set_font_size("font_size", cls_l, 15)
	var item_sel := StyleBoxFlat.new()
	item_sel.bg_color = Color(0.45, 0.52, 0.95, 0.90)
	item_sel.set_corner_radius_all(8)
	ui_theme.set_stylebox("selected", "ItemList", item_sel)
	ui_theme.set_stylebox("selected_focus", "ItemList", item_sel)
	ui_theme.set_stylebox("selected", "Tree", item_sel)
	ui_theme.set_stylebox("selected_focus", "Tree", item_sel)
	ui_theme.set_color("guide_color", "Tree", Color(0.10, 0.16, 0.22, 0.10))
	ui_theme.set_color("relationship_line_color", "Tree", Color(0.10, 0.16, 0.22, 0.18))


func _build_ui() -> void:
	root = Control.new()
	root.name = "PluginManagerRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.theme = ui_theme
	add_child(root)

	Acrylic.style(ui_theme)
	backdrop_rect = Acrylic.backdrop()
	backdrop_rect.name = "PluginLibraryBackdrop"
	backdrop_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop_rect)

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
	var brand_pill := _label("PLUGINS", 12, Color(0.43, 0.91, 0.89))
	brand_pill.add_theme_stylebox_override("normal", _chip_style(Color(0.43, 0.91, 0.89)))
	brand_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand_row.add_child(brand_pill)
	left_v.add_child(_label("插件库 · 扩展与界面", 15, Color(0.66, 0.82, 0.86)))
	left_v.add_child(_hrule(Color(1, 1, 1, 0.12)))
	left_v.add_child(_label("浏览", 15, Color(0.55, 0.74, 0.78)))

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
	nav_caption = _label("正在读取插件…", 15, Color(0.55, 0.74, 0.78), true)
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
	# 标题区只放 JHRail 徽标（透明底，无白框），徽标放大后独占第一行。
	var logo_tex := load("res://assets/branding/jhrail_logo_alpha.png") as Texture2D
	if logo_tex == null:
		logo_tex = load("res://assets/branding/jhrail_logo.svg") as Texture2D
	if logo_tex != null:
		var logo := TextureRect.new()
		logo.texture = logo_tex
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.custom_minimum_size = Vector2(198, 31)
		logo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		logo.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_box.add_child(logo)
	title_label = null
	subtitle_label = null
	stats_label = _label("正在读取插件目录…", 16, Color(0.35, 0.43, 0.49))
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
	create_plugin.tooltip_text = "创建插件，模型可选"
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
	search_edit.placeholder_text = ""
	search_edit.clear_button_enabled = true
	search_edit.custom_minimum_size = Vector2(0, 34)
	search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_edit.text_changed.connect(_on_search_changed)
	search_row.add_child(search_edit)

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
	list_summary = _label("显示 0 / 共 0", 16, Color(0.36, 0.44, 0.50))
	list_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_head.add_child(list_summary)
	var view_label := _label("展示", 15, Color(0.33, 0.41, 0.47))
	view_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	center_head.add_child(view_label)
	view_grid_button = _view_mode_button("▦", VIEW_GRID)
	center_head.add_child(view_grid_button)
	view_list_button = _view_mode_button("☰", VIEW_LIST)
	center_head.add_child(view_list_button)

	var list_wrap := Control.new()
	list_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_v.add_child(list_wrap)
	var list_scroll := ScrollContainer.new()
	list_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# 展开后才出现滚动条时也不改变母卡宽度。
	list_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	list_wrap.add_child(list_scroll)
	# 底部渐隐：遮罩自身复现窗口背景色，淡出后与背景一致。
	scroll_fade = ColorRect.new()
	scroll_fade.name = "ScrollBottomFade"
	scroll_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll_fade.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	scroll_fade.offset_top = -80.0
	scroll_fade.offset_bottom = 0.0
	scroll_fade_mat = ShaderMaterial.new()
	scroll_fade_mat.shader = preload("res://src/ui/scroll_fade.gdshader")
	scroll_fade_mat.set_shader_parameter("has_route_frame", false)
	scroll_fade.material = scroll_fade_mat
	list_wrap.add_child(scroll_fade)
	scroll_fade.resized.connect(_sync_scroll_fade)
	list_box = VBoxContainer.new()
	list_box.name = "PluginEntryList"
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 8)
	# 卡片阴影向上延伸 6px、向下 12px。留白随列表一起滚动。
	var inset := MarginContainer.new()
	inset.name = "CardShadowInsets"
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_top", 12)
	inset.add_theme_constant_override("margin_bottom", 16)
	list_scroll.add_child(inset)
	inset.add_child(list_box)
	grid_box = Acrylic.CardGrid.new()
	grid_box.name = "PluginGrid"
	grid_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_child(grid_box)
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
	detail_drawer.set_glass(Color("#f1f7fa"), 0.97, 1.0, 22.0, 14.0)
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
	detail_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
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
	status_label = _label("就绪：启停、分组和筛选改动即时保存。", 15, Color(0.35, 0.43, 0.49))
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
		p.set_glass(Color(0.24, 0.26, 0.36), 0.86, 0.93, radius, 20.0, 0.16, 0.10)
	else:
		p.set_glass(Color(0.975, 0.975, 0.995), 0.66, 0.84, radius, 22.0, 0.30, 0.06)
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
	# 无描边的软填充输入框：聚焦靠底色变化提示，不画硬边。
	sb.bg_color = Color(0.43, 0.90, 0.89, 0.20) if focus else Color(1, 1, 1, 0.10)
	sb.border_color = Color(0, 0, 0, 0)
	sb.set_border_width_all(0)
	sb.set_corner_radius_all(10)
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
	normal.bg_color = Color(1, 1, 1, 0.10)
	normal.border_color = Color(0, 0, 0, 0)
	normal.set_border_width_all(0)
	normal.set_corner_radius_all(10)
	normal.content_margin_left = 8.0
	normal.content_margin_right = 8.0
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1, 1, 1, 0.17)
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
	b.add_theme_font_size_override("font_size", 14)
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
	batch_summary = _label("已选 0 个", 15, Color(0.08, 0.18, 0.22))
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


func _label(text: String, font_size: int = 15, color: Color = Color(0.12, 0.15, 0.19), wrap: bool = false) -> Label:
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


func _filter_option(items: Array, width: float) -> Button:
	var o := GlassSelect.new()
	o.host = self
	o.custom_minimum_size = Vector2(width, 38)
	o.focus_mode = Control.FOCUS_ALL
	for item in items:
		o.add_item(String(item))
	return o


## 窗口内下拉浮层：圆角浅色面板 + 高亮行，避免系统弹窗的方块黑角。
func _ensure_dropdown() -> void:
	if _drop_layer != null and is_instance_valid(_drop_layer):
		return
	_drop_layer = Control.new()
	_drop_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_drop_layer.z_index = 300
	_drop_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_drop_layer)
	var catcher := Control.new()
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	catcher.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
			_hide_dropdown())
	_drop_layer.add_child(catcher)
	_drop_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.985, 0.985, 1.0, 0.97)
	sb.set_corner_radius_all(14)
	sb.set_border_width_all(1)
	sb.border_color = Color(1.0, 1.0, 1.0, 0.85)
	sb.shadow_color = Color(0.10, 0.13, 0.20, 0.26)
	sb.shadow_size = 16
	sb.shadow_offset = Vector2(0, 6)
	sb.content_margin_left = 6.0
	sb.content_margin_right = 6.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	_drop_panel.add_theme_stylebox_override("panel", sb)
	_drop_panel.visible = false
	_drop_layer.add_child(_drop_panel)
	_drop_box = VBoxContainer.new()
	_drop_box.add_theme_constant_override("separation", 2)
	_drop_panel.add_child(_drop_box)


func _show_dropdown(src) -> void:
	_ensure_dropdown()
	_drop_src = src
	for c in _drop_box.get_children():
		_drop_box.remove_child(c)
		c.queue_free()
	var widest := 150.0
	for i in src.item_count:
		var b := Button.new()
		b.text = src.get_item_text(i)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(maxf(src.size.x, 150.0), 34)
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.add_theme_font_size_override("font_size", 15)
		var normal := StyleBoxFlat.new()
		normal.set_corner_radius_all(9)
		normal.bg_color = Color(1, 1, 1, 0)
		var hl := normal.duplicate() as StyleBoxFlat
		hl.bg_color = Color(0.80, 0.85, 1.0, 0.95)
		b.add_theme_stylebox_override("normal", normal)
		b.add_theme_stylebox_override("hover", hl)
		b.add_theme_stylebox_override("focus", hl)
		b.add_theme_stylebox_override("pressed", hl)
		b.add_theme_color_override("font_color", Color(0.10, 0.16, 0.22))
		b.add_theme_color_override("font_hover_color", Color(0.05, 0.10, 0.18))
		b.pressed.connect(_on_dropdown_pick.bind(i))
		_drop_box.add_child(b)
		widest = maxf(widest, b.get_combined_minimum_size().x)
	var rect: Rect2 = (src as Control).get_global_rect()
	var base: Vector2 = root.get_global_rect().position
	_drop_panel.custom_minimum_size.x = widest + 12.0
	_drop_panel.reset_size()
	_drop_panel.position = Vector2(rect.position.x - base.x, rect.position.y - base.y + rect.size.y + 4.0)
	_drop_panel.visible = true


func _on_dropdown_pick(index: int) -> void:
	var src = _drop_src
	_hide_dropdown()
	if src != null and is_instance_valid(src):
		src.selected = index
		src.item_selected.emit(index)


func _hide_dropdown() -> void:
	_drop_src = null
	if _drop_panel != null and is_instance_valid(_drop_panel):
		_drop_panel.visible = false


func _panel_card() -> JHRailFrostPanel:
	return _glass_panel(false, 12.0, 10.0, 16.0)


func _flow_chip(text: String, color: Color = Color(0.32, 0.38, 0.46)) -> Label:
	var text_color := color.darkened(0.52)
	var l := _label(text, 12, text_color)
	l.add_theme_stylebox_override("normal", _gradient_chip_style(color))
	l.custom_minimum_size = Vector2(0, 22)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return l


## 标签底色：左浅右深的柔和渐变，无描边，圆角由贴图自身烘焙。
func _gradient_chip_style(color: Color) -> StyleBoxTexture:
	var ck := color.to_html(true)
	if not _chip_gradient_cache.has(ck):
		_chip_gradient_cache[ck] = _make_chip_texture(color)
	var sb := StyleBoxTexture.new()
	sb.texture = _chip_gradient_cache[ck]
	sb.texture_margin_left = 8.0
	sb.texture_margin_right = 8.0
	sb.texture_margin_top = 8.0
	sb.texture_margin_bottom = 8.0
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 2.0
	sb.content_margin_bottom = 2.0
	return sb


func _make_chip_texture(color: Color) -> ImageTexture:
	var w := 64
	var h := 22
	var r := 7.0
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var from := color.lightened(0.46)
	var to := color.darkened(0.10)
	for y in h:
		for x in w:
			var dx := maxf(maxf(r - float(x), 0.0), maxf(float(x) - float(w - 1) + r, 0.0))
			var dy := maxf(maxf(r - float(y), 0.0), maxf(float(y) - float(h - 1) + r, 0.0))
			var alpha := 1.0
			if dx > 0.0 and dy > 0.0:
				alpha = clampf(r - Vector2(dx, dy).length() + 0.5, 0.0, 1.0)
			var t := clampf(float(y) / float(h - 1), 0.0, 1.0)
			var c := from.lerp(to, t)
			img.set_pixel(x, y, Color(c.r, c.g, c.b, alpha * 0.92))
	return ImageTexture.create_from_image(img)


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
	var vehicles := _vehicle_items_of(e)
	if vehicles.size() == 1:
		var thumb := _vehicle_thumb(e, vehicles[0])
		if thumb != null:
			e["thumb_texture"] = thumb
			e["thumb_source"] = "file"
			return
	var dir := String(e.get("dir", ""))
	var declared := String(e.get("thumbnail", "")).strip_edges()
	var candidates: Array = []
	if declared != "":
		candidates.append(declared)
	for n in ["preview.png", "preview.jpg", "thumbnail.png", "thumbnail.jpg", "cover.png", "cover.jpg", "icon.png", "icon.jpg", "jhr_preview.png"]:
		candidates.append(n)
	for n in candidates:
		var raw := String(n)
		var p := raw if raw.begins_with("res://") or raw.begins_with("user://") or raw.is_absolute_path() else dir.path_join(raw)
		var tex := _load_texture_path(p)
		if tex != null:
			e["thumb_texture"] = tex
			e["thumb_source"] = "file"
			return


func _load_texture_path(path: String) -> Texture2D:
	if path == "":
		return null
	if path.begins_with("res://"):
		if ResourceLoader.exists(path):
			var res = load(path)
			if res is Texture2D:
				return res
		# 未经编辑器导入的 PNG（例如刚烘焙出来的车辆封面）直接读文件。
		if path.get_extension().to_lower() == "png" and FileAccess.file_exists(path):
			var raw := FileAccess.get_file_as_bytes(path)
			var direct := Image.new()
			if direct.load_png_from_buffer(raw) == OK and not direct.is_empty():
				return ImageTexture.create_from_image(direct)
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


# 只由创建或内容变更后的保存调用。共享视口串行使用，防止连续保存串图。
var _saving_preview := false


func _save_previews(dir: String, manifest: Dictionary) -> void:
	if DisplayServer.get_name() == "headless" or manager == null:
		return
	while _saving_preview:
		await get_tree().process_frame
	_saving_preview = true
	var plugin_id := String(manifest.get("id", ""))
	var managed := String(manifest.get("managed", "")) == "jhr_plugin_manager"
	var primary := String(manifest.get("preview_prop", ""))
	var ids: Array = manager.get_preview_prop_ids(plugin_id)
	if managed:
		ids = [primary if primary != "" else plugin_id + "_model"]
	if not ids.has(primary) and not ids.is_empty():
		primary = String(ids[0])
	for prop in ids:
		var mesh: Mesh
		if managed:
			mesh = JHRailGlbPropFactory.build(dir.path_join("model.glb"))
		else:
			var def: Dictionary = manager.get_preview_prop_def(plugin_id, prop)
			var builder = def.get("builder")
			if builder is Callable:
				mesh = builder.call() as Mesh
		if mesh == null:
			continue
		var img := await _snapshot_mesh(mesh)
		if img == null or img.is_empty():
			continue
		var e := {"dir": dir}
		var path := _prop_cache_path(e, prop)
		if img.save_png(path) != OK:
			_set_status("单件缩略图保存失败：" + path, 5.0)
			continue
		if prop == primary and img.save_png(dir.path_join("jhr_preview.png")) != OK:
			_set_status("插件缩略图保存失败：" + dir, 5.0)
		var ck := TYPE_CONTENT + ":" + plugin_id + "|" + String(prop)
		_prop_metrics[ck] = {"tris": _mesh_triangle_count(mesh), "size": mesh.get_aabb().size}
		_prop_textures[ck] = ImageTexture.create_from_image(img)
	_saving_preview = false
	refresh_all(true)


# ---------------- 数据归一化 ----------------

func _disk_usage_text() -> String:
	if _size_cache < 0.0:
		var total := 0
		var seen := {}
		for e in entries:
			var d := String((e as Dictionary).get("dir", ""))
			if d == "" or seen.has(d):
				continue
			seen[d] = true
			total += _dir_bytes(d)
		_size_cache = float(total) / (1024.0 * 1024.0)
	if _size_cache >= 1024.0:
		return "%.1f GB" % (_size_cache / 1024.0)
	return "%.1f MB" % _size_cache


func _dir_bytes(path: String) -> int:
	var dir := DirAccess.open(path)
	if dir == null:
		return 0
	var total := 0
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name != "." and name != "..":
			var child := path.path_join(name)
			if dir.current_is_dir():
				total += _dir_bytes(child)
			else:
				var f := FileAccess.open(child, FileAccess.READ)
				if f != null:
					total += f.get_length()
					f.close()
		name = dir.get_next()
	dir.list_dir_end()
	return total


func refresh_all(keep_selection: bool = true) -> void:
	_vehicle_textures.clear()
	entries = _collect_entries()
	for entry in entries:
		_resolve_declared_thumbnail(entry)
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
	stats_label.text = "%d 个插件已启用 · 共 %d 个 · 占用 %s" % [_count_enabled(), entries.size(), _disk_usage_text()]
	if nav_caption != null:
		nav_caption.text = "%d 个插件 · %d 个分类" % [entries.size(), _category_count()]


func _collect_entries() -> Array:
	var out: Array = []
	if manager != null:
		for rec in manager.get_plugin_list():
			out.append(_normalize(rec, TYPE_CONTENT))
	if gui_mods != null:
		for rec in gui_mods.get_mod_list():
			out.append(_normalize(rec, TYPE_MOD))
	_append_vehicle_packs(out)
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


# Vehicle manifests are read by the registry, not enabled by the scenery plugin loader.
# One manifest is one expandable group: the card names the series, the rows inside
# list every vehicle the pack declares, nothing is repeated in the title.
func _append_vehicle_packs(out: Array) -> void:
	var entries_by_dir := {}
	for entry in out:
		if entry.type == TYPE_CONTENT:
			entries_by_dir[entry.dir.trim_suffix("/")] = entry
	var packs := {}
	var manifests := {}
	for spec in VehicleRegistry.catalog():
		var folder := spec.manifest_path.get_base_dir()
		if not packs.has(folder):
			packs[folder] = []
		(packs[folder] as Array).append(spec)
		manifests[folder] = spec.manifest_path.get_file()
	for folder in packs:
		var items := _vehicle_pack_items(packs[folder])
		var built_in: bool = String(folder).begins_with("res://")
		var manifest = JSON.parse_string(FileAccess.get_file_as_string(String(folder).path_join(manifests[folder])))
		var pack_id := String(manifest.get("id", String(folder).get_file()))
		var intro := String(manifest.get("description", manifest.get("summary", "")))
		if built_in:
			intro = String(PACK_INTROS.get(pack_id, intro))
		if entries_by_dir.has(folder):
			# 目录里已经有真正的插件清单：只挂上车型名册，不改它的名字。
			var entry: Dictionary = entries_by_dir[folder]
			entry["vehicle_group"] = true
			entry["vehicle_id"] = pack_id
			entry["vehicle_items"] = items
			if items.size() == 1:
				entry.name = items[0].model_name
			continue
		out.append(_normalize({
			"id": pack_id, "dir": folder,
			"name": items[0].model_name if items.size() == 1 else manifest.get("name", _vehicle_pack_name(String(folder), items)),
			"category": "车辆与编组",
			"description": intro,
			"entry": manifests[folder], "version": "",
			"source": "项目内置" if built_in else "用户安装",
			"enabled": true, "registry_only": true,
			"vehicle_group": true, "vehicle_id": pack_id, "vehicle_items": items,
			"tags": _vehicle_pack_tags(items)
		}, TYPE_CONTENT))


func _vehicle_pack_items(specs: Array) -> Array:
	var out: Array = []
	for spec in specs:
		out.append({
			"id": String(spec.id), "model_name": String(spec.model_name),
			"display_name": String(spec.display_name), "kind": String(spec.kind),
			"cargo": String(spec.cargo), "length_m": float(spec.length_m),
			"max_speed_kmh": float(spec.max_speed_mps) * 3.6,
			"model_path": String(spec.model_path), "spec": spec,
			"summary": String(spec.summary) if spec.raw.has("summary") else "",
			"custom": preload("res://src/train/vehicle_edits.gd").replaced(spec),
		})
	out.sort_custom(func(a, b) -> bool:
		return String((a as Dictionary)["model_name"]).naturalnocasecmp_to(String((b as Dictionary)["model_name"])) < 0
	)
	return out


func _vehicle_pack_tags(items: Array) -> Array:
	var tags: Array = []
	for it in items:
		var model := String((it as Dictionary).get("model_name", ""))
		if model != "" and not tags.has(model):
			tags.append(model)
	return tags


const PACK_INTROS := {
	"crh1": "和谐号 CRH1 动车组，适合在既有提速线路上开行最高时速 200 公里的城际列车。",
	"crh2a": "和谐号 CRH2A 动车组，采用流线型车头和动力分散布局，适合高速客运。",
	"ss1": "韶山一型电力机车，适合在电气化干线上牵引客货列车。",
	"yz22": "22 型硬座客车，以经典绿皮涂装和硬座客室重现普速旅客列车的风貌。",
	"yz25k": "以 25 型铁路客车为主题，可按线路速度和客运需求搭配座席与卧铺，编成昼间快车或夜行列车。",
}


func _vehicle_series_code(model_name: String) -> String:
	var rx := RegEx.new()
	if rx.compile("^[A-Z]+([0-9]+[A-Z]?)") != OK:
		return ""
	var found := rx.search(model_name.to_upper())
	if found == null:
		return ""
	return found.get_string(1)


## 组名只写系号，不写全部车型：25B / 25G / 25K / 25T / 25Z 客车包。
func _vehicle_pack_name(folder: String, items: Array) -> String:
	var codes: Array = []
	var all_coach := not items.is_empty()
	for it in items:
		var d: Dictionary = it
		var code := _vehicle_series_code(String(d.get("model_name", "")))
		if code != "" and not codes.has(code):
			codes.append(code)
		var hay := String(d.get("cargo", "")) + String(d.get("display_name", ""))
		if String(d.get("kind", "")) == "powered" or hay.contains("机车") or hay.contains("货车"):
			all_coach = false
	var suffix := "客车包" if all_coach else "车辆包"
	if codes.size() >= 2:
		codes.sort()
		return "%s %s" % [" / ".join(PackedStringArray(codes)), suffix]
	return "%s %s" % [folder.get_file().to_upper(), suffix]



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


## 不可用 = 校验不通过（valid = false）或有诊断错误，二者合并为同一类。
func _count_invalid() -> int:
	var n := 0
	for e in entries:
		var entry: Dictionary = e
		if _is_unusable(entry):
			n += 1
	return n


func _is_unusable(e: Dictionary) -> bool:
	return not bool(e.get("valid", true)) or not (e.get("errors", []) as Array).is_empty()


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
			return _is_unusable(e)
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
		group_scroll_box.add_child(_label(section, 13, Color(0.47, 0.68, 0.72)))
		for g in AUTO_GROUPS:
			var gd: Dictionary = g
			if String(gd.get("section", "")) != section:
				continue
			_add_group_button(String(gd["id"]), String(gd["label"]), _group_count(String(gd["id"])))
	var cat_rows: Array = []
	for cat in CATEGORY_ORDER:
		var gid: String = "category:" + String(cat)
		var n := _group_count(gid)
		if n > 0:
			cat_rows.append({"id": gid, "label": String(cat), "count": n})
	if not cat_rows.is_empty():
		group_scroll_box.add_child(_label("分类", 15, Color(0.55, 0.74, 0.78)))
		for row_data in cat_rows:
			var cd2: Dictionary = row_data
			_add_group_button(String(cd2["id"]), String(cd2["label"]), int(cd2["count"]))
	group_scroll_box.add_child(_label("我的分组", 15, Color(0.55, 0.74, 0.78)))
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
	sb.border_color = Color(0, 0, 0, 0)
	sb.set_border_width_all(0)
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
	status_filter = clampi(int(filters.get("status", 0)), 0, STATUS_TABS.size() - 1)
	source_filter = int(filters.get("source", 0))
	category_filter = int(filters.get("category", 0))
	dep_filter = int(filters.get("dep", 0))
	filter_toggle.button_pressed = status_filter != 0 or source_filter != 0 or dep_filter != 0
	sort_mode = int(filters.get("sort", 0))
	search_text = String(filters.get("search", ""))
	view_mode = VIEW_LIST if String(filters.get("view_mode", VIEW_GRID)) == VIEW_LIST else VIEW_GRID
	show_thumbnails = true
	favorite_only = bool(filters.get("favorite_only", false))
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
		"search": search_text, "favorite_only": favorite_only,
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
	if status_filter == 3 and not _is_unusable(e):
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
	if favorite_only and not bool(e.get("favorite", false)):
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
	if _empty_state != null and is_instance_valid(_empty_state):
		if _empty_state.get_parent() != null:
			_empty_state.get_parent().remove_child(_empty_state)
		_empty_state.queue_free()
		_empty_state = null
	list_summary.text = "显示 %d / 共 %d · 已选 %d" % [filtered_entries.size(), entries.size(), selected_keys.size()]
	_refresh_batch_bar()
	if filtered_entries.is_empty():
		# 空状态只做轻提示，不占版面：一行小字 + 一个窄按钮。
		var empty_box := VBoxContainer.new()
		empty_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
		empty_box.add_theme_constant_override("separation", 8)
		var empty := _label("这里没有插件。", 13, Color(0.42, 0.50, 0.56))
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_box.add_child(empty)
		var back := _button("回到全部插件", 120, 30)
		back.add_theme_font_size_override("font_size", 12)
		back.pressed.connect(_select_group.bind("all"))
		back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		empty_box.add_child(back)
		# 放进外层 VBox 并撑满，提示就落在内容区正中。
		list_box.add_child(empty_box)
		_empty_state = empty_box
		return
	if view_mode == VIEW_GRID:
		for i in range(filtered_entries.size() - 1, -1, -1):
			var entry: Dictionary = filtered_entries[i]
			if _pack_expanded(entry):
				_add_vehicle_cards(grid_box, entry)
			grid_box.add_child(_make_grid_card(entry))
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
	border.shadow_color = Color(0.015, 0.05, 0.10, 0.35)
	border.shadow_size = 9
	border.shadow_offset = Vector2(4, 3)
	border.content_margin_left = 0.0
	border.content_margin_right = 0.0
	border.content_margin_top = 0.0
	border.content_margin_bottom = 0.0
	outer.add_theme_stylebox_override("panel", border)
	var glass := _glass_panel(false, 8.0, 8.0, 22.0)
	if selected:
		glass.set_glass(Color(0.975, 0.975, 0.995), 0.68, 0.86, 22.0, 18.0, 0.30, 0.06)
	glass.clip_contents = true
	outer.add_child(glass)
	outer.set_meta("glass", glass)
	return outer


func _make_preview(e: Dictionary, height: float) -> Control:
	var wrap := Acrylic.mask()
	var shape := wrap.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	shape.corner_radius_top_left = 16
	shape.corner_radius_top_right = 16
	shape.corner_radius_bottom_left = 0
	shape.corner_radius_bottom_right = 0
	wrap.add_theme_stylebox_override("panel", shape)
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
		var cat := String(e.get("category", "工具"))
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


## 收藏标记：没有外罩方块，直接画一颗爱心；收藏后由浅粉渐变到粉色填充，未收藏只画描边。
class HeartStar extends Control:
	var filled := false
	var hover := false

	func _init() -> void:
		custom_minimum_size = Vector2(20, 18)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		focus_mode = Control.FOCUS_ALL
		mouse_entered.connect(func() -> void:
			hover = true
			queue_redraw())
		mouse_exited.connect(func() -> void:
			hover = false
			queue_redraw())

	func _heart_points(center: Vector2, radius: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		var steps := 64
		for i in steps:
			var t := TAU * float(i) / float(steps)
			var x := 16.0 * pow(sin(t), 3.0)
			var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
			pts.append(center + Vector2(x / 17.0, -y / 17.0) * radius)
		return pts

	func _draw() -> void:
		var r := minf(size.x, size.y) * (0.52 if hover else 0.48)
		var center := size * 0.5
		var pts := _heart_points(center, r)
		if filled:
			var colors := PackedColorArray()
			for p in pts:
				var t := clampf((p.y - (center.y - r)) / (2.0 * r), 0.0, 1.0)
				colors.append(Color(1.0, 0.83, 0.90).lerp(Color(0.96, 0.33, 0.56), t))
			draw_polygon(pts, colors)
		else:
			var loop := pts.duplicate()
			loop.append(pts[0])
			var line := Color(0.90, 0.55, 0.68, 0.95 if hover else 0.72)
			draw_polyline(loop, line, 1.5, true)


## 窗口内自绘下拉：外观与卡片同一套圆角浅色玻璃，点开弹出浮层列表。
class GlassSelect extends Button:
	signal item_selected(index: int)
	var items: PackedStringArray = PackedStringArray()
	var item_count: int = 0
	var host = null
	var selected: int:
		get:
			return _sel
		set(value):
			_sel = clampi(value, 0, maxi(item_count - 1, 0))
			_refresh_text()
	var _sel := 0

	func _init() -> void:
		alignment = HORIZONTAL_ALIGNMENT_LEFT
		clip_text = true
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		add_theme_font_size_override("font_size", 15)

	func clear() -> void:
		items = PackedStringArray()
		item_count = 0
		_sel = 0
		text = ""

	func add_item(label: String) -> void:
		items.append(label)
		item_count = items.size()
		if item_count == 1:
			_sel = 0
		_refresh_text()

	func get_item_text(idx: int) -> String:
		if idx < 0 or idx >= item_count:
			return ""
		return items[idx]

	func _refresh_text() -> void:
		text = ("%s   ▾" % items[_sel]) if item_count > 0 else ""

	func _pressed() -> void:
		if host != null and item_count > 0:
			host._show_dropdown(self)


func _make_star_button(e: Dictionary, on_dark: bool = true) -> Control:
	var heart := HeartStar.new()
	heart.filled = bool(e.get("favorite", false))
	heart.tooltip_text = "取消收藏" if heart.filled else "收藏"
	heart.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heart.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				_toggle_favorite(String(e.get("key", ""))))
	return heart


## 缩略图右上角的状态徽标：已启用打绿钩，不可用打橙红叹号，未启用不显示。
func _make_state_badge(e: Dictionary) -> Control:
	var enabled := bool(e.get("enabled", false))
	var valid := bool(e.get("valid", true))
	if not enabled and valid:
		return null
	var dot := Panel.new()
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.custom_minimum_size = Vector2(24, 24)
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(12)
	sb.set_border_width_all(1)
	sb.shadow_color = Color(0.05, 0.12, 0.18, 0.28)
	sb.shadow_size = 3
	sb.shadow_offset = Vector2(0, 1)
	if enabled:
		sb.bg_color = Color(0.11, 0.66, 0.46, 0.96)
		sb.border_color = Color(1, 1, 1, 0.92)
	else:
		sb.bg_color = Color(0.82, 0.40, 0.28, 0.96)
		sb.border_color = Color(1, 1, 1, 0.92)
	dot.add_theme_stylebox_override("panel", sb)
	var glyph := _label("✓" if enabled else "!", 16, Color(1, 1, 1))
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glyph.offset_top = -1.0
	dot.add_child(glyph)
	dot.tooltip_text = "已启用" if enabled else "不可用"
	return dot


## 卡片底部的启停开关：44x26 的整块热区，鼠标/触屏/触控板都能直接点。
class EnableSwitch extends Control:
	var on := false
	var interactive := true
	var hover := false

	func _init() -> void:
		custom_minimum_size = Vector2(46, 26)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		focus_mode = Control.FOCUS_ALL
		mouse_entered.connect(func() -> void:
			hover = true
			queue_redraw())
		mouse_exited.connect(func() -> void:
			hover = false
			queue_redraw())

	func _draw() -> void:
		var h := size.y
		var r := h * 0.5
		var cy := size.y * 0.5
		var track := Color(0.11, 0.66, 0.47, 0.96) if on else Color(0.60, 0.64, 0.68, 0.60)
		if on:
			track.a = 1.0
		if interactive and hover:
			track = track.lightened(0.10)
		draw_circle(Vector2(r, cy), r, track)
		draw_circle(Vector2(size.x - r, cy), r, track)
		draw_rect(Rect2(Vector2(r, 0.0), Vector2(size.x - 2.0 * r, h)), track)
		var knob_x := size.x - r if on else r
		draw_circle(Vector2(knob_x, cy), r - 3.0, Color(1.0, 1.0, 1.0, 0.97))


func _make_enable_switch(e: Dictionary) -> Control:
	var sw := EnableSwitch.new()
	sw.on = bool(e.get("enabled", false))
	sw.interactive = bool(e.get("valid", true)) and not e.get("registry_only",false)
	sw.tooltip_text = ("停用" if sw.on else "启用") + String(e.get("name", ""))
	if e.get("registry_only",false): sw.tooltip_text = "车辆注册表已加载"
	if not sw.interactive:
		sw.mouse_default_cursor_shape = Control.CURSOR_FORBIDDEN
	sw.gui_input.connect(func(ev: InputEvent) -> void:
		if not sw.interactive:
			return
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				_toggle_entry(String(e.get("key", ""))))
	return sw


## 车辆包的车型名册：有就是可展开组，没有就是普通插件。
func _vehicle_items_of(e: Dictionary) -> Array:
	if not bool(e.get("vehicle_group", false)):
		return []
	var items = e.get("vehicle_items", [])
	return items if items is Array else []


func _pack_can_expand(e: Dictionary) -> bool:
	return _vehicle_items_of(e).size() > 1


func _pack_expanded(e: Dictionary) -> bool:
	if not _pack_can_expand(e):
		return false
	var m: Dictionary = ui_state.get("expanded", {})
	return bool(m.get(e.key, false))


func _toggle_pack(key: String) -> void:
	var m: Dictionary = ui_state.get("expanded", {})
	m[key] = not bool(m.get(key, false))
	ui_state["expanded"] = m
	_save_ui_state()
	refresh_list()


func _make_pack_toggle(e: Dictionary) -> Button:
	var b := Button.new()
	b.flat = true
	b.text = "▾" if _pack_expanded(e) else "▸"
	b.tooltip_text = "收起车型" if _pack_expanded(e) else "展开车型"
	b.pressed.connect(_toggle_pack.bind(String(e.key)))
	return b


func _vehicle_item_meta(d: Dictionary, compact: bool = false) -> String:
	var parts: Array = []
	var cargo := String(d.get("cargo", ""))
	if cargo == "":
		cargo = "动车/机车" if String(d.get("kind", "")) == "powered" else "拖车"
	parts.append(cargo)
	if compact:
		return cargo
	var length := float(d.get("length_m", 0.0))
	if length > 0.1:
		parts.append("%.1f m" % length)
	var speed := float(d.get("max_speed_kmh", 0.0))
	if speed > 1.0:
		parts.append("%d km/h" % int(round(speed)))
	return " · ".join(PackedStringArray(parts))


func _vehicle_thumb(e: Dictionary, item: Dictionary) -> Texture2D:
	var vid := String(item.get("id", ""))
	var ck := String(e.get("dir", "")) + "|" + vid
	if _vehicle_textures.has(ck):
		return _vehicle_textures[ck]
	var path := String(e.get("dir", "")).path_join("jhr_item_%s.png" % vid)
	if item.get("custom", false):
		path = String(item.model_path).get_basename() + ".png"
	var tex := _load_texture_path(path)
	if tex != null:
		_vehicle_textures[ck] = tex
	return tex


# A standalone triangle, not a second badge or a popup.
class PackArrow extends Button:
	func _init() -> void:
		flat = true
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			add_theme_stylebox_override(state, StyleBoxEmpty.new())
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)

	func _draw() -> void:
		var p := size * 0.5
		var line := PackedVector2Array([p + Vector2(7, -21), p + Vector2(-10, 0),
				p + Vector2(7, 21), p + Vector2(7, -21)])
		draw_polyline(line, Color(0, 0, 0, 0.48), 4.5, true)
		draw_polyline(line, Color.WHITE if is_hovered() or has_focus() else Color(1, 1, 1, 0.85), 2.0, true)


func _add_vehicle_cards(grid: Acrylic.CardGrid, e: Dictionary) -> void:
	var items := _vehicle_items_of(e)
	for i in range(items.size() - 1, -1, -1):
		grid.add_child(_make_vehicle_card(e, items[i]))


func _make_vehicle_card(e: Dictionary, item: Dictionary) -> PanelContainer:
	var card := _make_card_shell(false)
	card.set_meta("vehicle_item", item.id)
	card.custom_minimum_size.y = 280 if show_thumbnails else 132
	var glass: Control = card.get_meta("glass")
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	glass.add_child(body)
	var tex := _vehicle_thumb(e, item)
	if show_thumbnails:
		if tex != null:
			body.add_child(_make_preview({"thumb_texture": tex}, 206))
		else:
			var missing := _label("暂无车型预览", 14)
			missing.custom_minimum_size.y = 206
			missing.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			body.add_child(missing)
	# Keep the entire caption in the exposed part of the card.
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", int(Acrylic.CardGrid.OVERLAP))
	margin.add_theme_constant_override("margin_right", 8)
	body.add_child(margin)
	var captions := VBoxContainer.new()
	captions.add_theme_constant_override("separation", 3)
	margin.add_child(captions)
	var model := _label(item.model_name, 16, Color("#102c37"))
	model.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	captions.add_child(model)
	var cargo := _label(_vehicle_item_meta(item, true), 13, Color("#415f6e"))
	cargo.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	captions.add_child(cargo)
	var hit := Button.new()
	hit.flat = true
	hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	hit.tooltip_text = "%s · %s" % [item.display_name, _vehicle_item_meta(item)]
	for state in ["normal", "hover", "pressed"]:
		hit.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	hit.pressed.connect(_open_detail.bind(String(e.key), String(item.id)))
	card.add_child(hit)
	return card


func _make_status_button(e: Dictionary) -> Button:
	var enabled := bool(e.get("enabled", false))
	var b := _button("停用" if enabled else "启用", 68, 28)
	b.disabled = not bool(e.get("valid", true)) or e.get("registry_only",false)
	if e.get("registry_only",false): b.text = "已加载"
	b.add_theme_font_size_override("font_size", 14)
	b.pressed.connect(_toggle_entry.bind(String(e.get("key", ""))))
	return b


# Only the text moves. Padding keeps the first/last character out of the
# transparent edges while pausing; no opaque overlay on the glass.
class ScrollingTitle extends Control:
	const FADE := preload("res://src/ui/plugin_title_fade.gdshader")
	const SPEED := 32.0
	var label: Label
	var motion: Tween

	func _init(text_label: Label) -> void:
		name = "ScrollingTitle"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label = text_label
		label.max_lines_visible = 1
		add_child(label)
		resized.connect(_fit)
		visibility_changed.connect(_fit)
		label.minimum_size_changed.connect(_fit)
		_fit()

	func _fit() -> void:
		if motion:
			motion.kill()
			motion = null
		var natural := label.get_combined_minimum_size()
		custom_minimum_size.y = natural.y
		label.size = natural
		label.position = Vector2.ZERO
		label.material = null
		if not is_visible_in_tree() or size.x < 1.0 or natural.x <= size.x:
			return
		var edge := minf(16.0, size.x * 0.15)
		var fade := ShaderMaterial.new()
		fade.shader = FADE
		fade.set_shader_parameter("width_px", size.x)
		fade.set_shader_parameter("fade_px", edge)
		label.material = fade
		var finish := natural.x - size.x + edge
		var duration := (finish + edge) / SPEED
		_scroll(-edge)
		motion = create_tween().set_loops()
		motion.tween_interval(1.3)
		motion.tween_method(_scroll, -edge, finish, duration)
		motion.tween_interval(1.3)
		motion.tween_method(_scroll, finish, -edge, duration)

	func _scroll(offset: float) -> void:
		label.position.x = -roundf(offset)
		label.material.set_shader_parameter("start_px", -label.position.x)


func _make_grid_card(e: Dictionary) -> Control:
	var key := String(e.get("key", ""))
	var selected := selected_keys.has(key)
	var outer := _make_card_shell(selected or active_key == key)
	outer.custom_minimum_size.y = 280 if show_thumbnails else 132
	outer.set_meta("plugin_key", key)
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glass = outer.get_meta("glass")
	if bool(e.get("favorite", false)):
		# 收藏改为整张卡片的金色玻璃底。
		glass.set_glass(Color(1.0, 0.86, 0.55), 0.62, 0.88, 15.0, 18.0, 0.55, 0.12)
	glass.gui_input.connect(_on_card_gui_input.bind(key))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	glass.add_child(v)
	var pack_items := _vehicle_items_of(e)
	var preview_wrap := Control.new()
	preview_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_wrap.custom_minimum_size = Vector2(0, 206 if show_thumbnails else 0)
	v.add_child(preview_wrap)
	var preview := _make_preview(e, 206)
	preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	preview.visible = show_thumbnails
	preview_wrap.add_child(preview)
	if show_thumbnails:
		# 启用状态直接做成右上角的开关，省掉卡片底部一整行。
		var sw := _make_enable_switch(e)
		sw.anchor_left = 1.0
		sw.anchor_right = 1.0
		sw.offset_left = -62.0
		sw.offset_right = -12.0
		sw.offset_top = 10.0
		sw.offset_bottom = 36.0
		preview_wrap.add_child(sw)
		if _pack_can_expand(e):
			var arrow := PackArrow.new()
			arrow.name = "ExpandVehicles"
			arrow.tooltip_text = "收起车型" if _pack_expanded(e) else "展开 %d 型" % pack_items.size()
			arrow.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
			arrow.offset_left = -44
			arrow.offset_right = 0
			arrow.offset_top = -91
			arrow.offset_bottom = -31
			arrow.pressed.connect(_toggle_pack.bind(key))
			preview_wrap.add_child(arrow)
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
	title_row.add_theme_constant_override("separation", 5)
	bv.add_child(title_row)
	var name_l := _label(String(e.get("name", "未命名")), 16, Color(0.06, 0.15, 0.18))
	title_row.add_child(ScrollingTitle.new(name_l))
	var card_version := String(e.get("version", "")).strip_edges()
	if card_version != "":
		var ver_l := _label("v%s" % card_version, 15, Color(0.45, 0.53, 0.59))
		ver_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		title_row.add_child(ver_l)
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 4)
	chips.add_theme_constant_override("v_separation", 2)
	bv.add_child(chips)
	# 内容插件是默认类型，不必标注；只有自定义界面插件才加类型标签。
	if String(e.get("type", "")) == TYPE_MOD:
		chips.add_child(_flow_chip(String(e.get("type_label", "")), Color(0.30, 0.67, 0.71)))
	if String(e.get("source", "")) == "项目内置":
		chips.add_child(_flow_chip("内置", Color(0.44, 0.50, 0.62)))
	chips.add_child(_flow_chip(String(e.get("category", "")), _category_accent(String(e.get("category", "")))))
	if not show_thumbnails and _pack_can_expand(e):
		title_row.add_child(_make_pack_toggle(e))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bv.add_child(spacer)
	if not show_thumbnails:
		var bottom := HBoxContainer.new()
		bottom.add_theme_constant_override("separation", 6)
		bv.add_child(bottom)
		var state_text := "已启用" if bool(e.get("enabled", false)) else ("未启用" if bool(e.get("valid", true)) else "不可用")
		var state_color := Color(0.07, 0.52, 0.38) if bool(e.get("enabled", false)) else (Color(0.20, 0.33, 0.38) if bool(e.get("valid", true)) else Color(0.72, 0.22, 0.19))
		var state := _label(state_text, 12, state_color)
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
	var block := Panel.new()
	block.custom_minimum_size = Vector2(14, 0)
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var block_sb := StyleBoxFlat.new()
	block_sb.bg_color = _category_accent(String(e.get("category", "")))
	block_sb.set_corner_radius_all(7)
	block.add_theme_stylebox_override("panel", block_sb)
	h.add_child(block)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 1)
	h.add_child(v)
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	v.add_child(title_row)
	var name_l := _label(String(e.get("name", "未命名")), 16, Color(0.06, 0.15, 0.18))
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(name_l)
	title_row.add_child(_flow_chip(String(e.get("type_label", "")), Color(0.30, 0.67, 0.71)))
	if _pack_can_expand(e):
		title_row.add_child(_make_pack_toggle(e))
	var row_version := String(e.get("version", "")).strip_edges()
	var row_meta_parts: Array = []
	if row_version != "":
		row_meta_parts.append("v" + row_version)
	if String(e.get("author", "")).strip_edges() != "":
		row_meta_parts.append(String(e.get("author", "")))
	row_meta_parts.append(String(e.get("source", "")))
	row_meta_parts.append(String(e.get("category", "")))
	var meta := " · ".join(PackedStringArray(row_meta_parts))
	v.add_child(_label(meta, 15, Color(0.43, 0.56, 0.61)))
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 86
	right.add_theme_constant_override("separation", 3)
	h.add_child(right)
	var state_text2 := "已启用" if bool(e.get("enabled", false)) else ("未启用" if bool(e.get("valid", true)) else "不可用")
	var state2 := _label(state_text2, 15, Color(0.07, 0.52, 0.38) if bool(e.get("enabled", false)) else (Color(0.20, 0.33, 0.38) if bool(e.get("valid", true)) else Color(0.72, 0.22, 0.19)))
	state2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(state2)
	right.add_child(_make_status_button(e))
	if _pack_expanded(e):
		var deck := Acrylic.CardGrid.new()
		v.add_child(deck)
		_add_vehicle_cards(deck, e)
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
	if not e.get("registry_only",false): context_menu.add_item("停用" if bool(e.get("enabled", false)) else "启用", 2)
	context_menu.add_item("取消收藏" if bool(e.get("favorite", false)) else "收藏", 3)
	context_menu.add_item("打开插件目录", 4)
	if e.get("registry_only",false):
		context_menu.add_item("编辑车辆", 7)
		context_menu.open_at(root.get_local_mouse_position())
		return
	context_menu.add_separator()
	var edit_item := context_menu.item_count
	context_menu.add_item("编辑插件（参数 / 贴图）", 7)
	context_menu.add_item("导出为 .JHR 插件包", 6)
	context_menu.set_item_disabled(edit_item, String(e.get("source", "")) != "用户安装")
	if String(e.get("source", "")) == "用户安装":
		context_menu.add_separator()
		context_menu.add_item("移除（移入暂存）", 5)
	context_menu.open_at(root.get_local_mouse_position())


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

var _detail_vehicle := ""

func _open_detail(key: String, vehicle_id := "") -> void:
	_detail_vehicle = vehicle_id
	(detail_box.get_parent() as ScrollContainer).scroll_vertical = 0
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
	var vehicle: Dictionary = {}
	for item in _vehicle_items_of(e):
		if item.id == _detail_vehicle or _vehicle_items_of(e).size() == 1:
			vehicle = item
			break
	if vehicle.is_empty():
		detail_box.add_child(_make_detail_preview(e, 196))
	else:
		detail_title.text = vehicle.model_name
		var tex := _vehicle_thumb(e, vehicle)
		if tex != null:
			detail_box.add_child(_make_preview({"thumb_texture": tex}, 196))
		detail_box.add_child(_label(vehicle.display_name, 17, Color("#102c37"), true))
		detail_box.add_child(_label(_vehicle_item_meta(vehicle), 14, Color("#415f6e"), true))
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 6)
	actions.add_theme_constant_override("v_separation", 6)
	detail_box.add_child(actions)
	var fav := _button("取消收藏" if bool(e.get("favorite", false)) else "收藏", 92, 30)
	fav.pressed.connect(_toggle_favorite.bind(key))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		fav.add_theme_color_override(state, Color("#173640"))
	actions.add_child(fav)
	if e.get("vehicle_group", false) or e.source == "用户安装":
		var edit := _button("编辑", 92, 30)
		edit.name = "EditPlugin"
		edit.pressed.connect(_open_edit_dialog.bind(key, String(vehicle.get("id", ""))))
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			edit.add_theme_color_override(state, Color("#173640"))
		actions.add_child(edit)

	var ink := Color("#183642")
	detail_box.add_child(_label("ID：" + String(vehicle.get("id", e.id)), 15, ink, true))
	detail_box.add_child(_label("分类：" + String(e.get("category", "")), 15, ink, true))
	var desc := String(vehicle.get("summary", "")).strip_edges()
	if desc.is_empty() or (e.get("registry_only", false) and e.source == "项目内置" and not vehicle.is_empty() and not vehicle.spec.raw.get("_edited_summary", false)):
		desc = String(e.get("description", "")).strip_edges()
	if not desc.is_empty():
		detail_box.add_child(_label("简介", 16, ink))
		detail_box.add_child(_label(desc, 15, ink, true))

	var props := [] if e.get("vehicle_group", false) else _entry_props(e)
	if not props.is_empty():
		detail_box.add_child(_label("包内内容 · %d 项（点任一项切换单件 3D）" % props.size(), 16, ink))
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
			detail_box.add_child(_label("…另有 %d 项" % (props.size() - shown), 14, ink))

	var deps: Array = e.get("dependencies", [])
	var dependents: Array = e.get("dependents", [])
	detail_box.add_child(_label("依赖：无" if deps.is_empty() else "依赖", 15, ink))
	if not deps.is_empty():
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
	detail_box.add_child(_label("被依赖：无" if dependents.is_empty() else "被依赖", 15, ink))
	if not dependents.is_empty():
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
		detail_box.add_child(_label("诊断错误", 15, Color(0.72, 0.22, 0.19)))
		for err in errors:
			var err_l := _label("• " + String(err), 14, Color(0.65, 0.20, 0.18), true)
			err_l.add_theme_stylebox_override("normal", _error_style())
			detail_box.add_child(err_l)

	detail_box.add_child(_label("自定义分组", 16, ink))
	var groups: Array = e.get("groups", [])
	if _custom_groups().is_empty():
		detail_box.add_child(_label("还没有自定义分组，可在左侧新建。", 15, ink))
	else:
		for g in _custom_groups():
			var gd: Dictionary = g
			var gid := String(gd.get("id", ""))
			var cb := CheckBox.new()
			cb.add_theme_color_override("font_color", ink)
			cb.add_theme_font_size_override("font_size", 15)
			cb.text = String(gd.get("name", "未命名"))
			cb.button_pressed = groups.has(gid)
			cb.toggled.connect(_set_membership.bind(key, gid))
			detail_box.add_child(cb)
	detail_box.add_child(_label("分组只改变管理视图，不会移动或改写插件文件。", 14, ink, true))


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


func _select_entry(key: String) -> void:
	_open_detail(key)


# ---------------- 操作 ----------------

func _toggle_entry(key: String) -> void:
	var e := _entry_by_key(key)
	if e.is_empty() or e.get("registry_only",false):
		return
	var want := not bool(e.get("enabled", false))
	var ok := false
	if String(e.get("type", "")) == TYPE_CONTENT and manager != null:
		ok = manager.stage_enabled(String(e.get("id", "")), want)
	elif String(e.get("type", "")) == TYPE_MOD and gui_mods != null:
		ok = gui_mods.stage_enabled(String(e.get("id", "")), want)
	if ok:
		active_key = key
		e["enabled"] = want
		_set_status("%s：已登记%s，重启 JHRail 后生效。" % [String(e.get("name", key)), "启用" if want else "停用"])
	else:
		_set_status("切换失败：%s（检查依赖、入口脚本或诊断错误）" % String(e.get("name", key)))
	refresh_all(true)


func _batch_set_enabled(want: bool) -> void:
	var changed := 0
	var failed := 0
	for e in _selected_entries():
		var entry: Dictionary = e
		if entry.get("registry_only",false): continue
		var ok := false
		if String(entry.get("type", "")) == TYPE_CONTENT and manager != null:
			ok = manager.stage_enabled(String(entry.get("id", "")), want)
		elif String(entry.get("type", "")) == TYPE_MOD and gui_mods != null:
			ok = gui_mods.stage_enabled(String(entry.get("id", "")), want)
		if ok:
			changed += 1
		else:
			failed += 1
	_set_status("批量%s：成功 %d，失败 %d（重启 JHRail 后生效）" % ["启用" if want else "停用", changed, failed])
	for e2 in _selected_entries():
		if not e2.get("registry_only",false): (e2 as Dictionary)["enabled"] = want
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
	# 导入/导出/移除确认全部走应用内自绘弹窗（JHRailAppModal），不再用 FileDialog / ConfirmationDialog。
	context_menu = InlineMenu.new(ui_theme)
	context_menu.name = "PluginContextMenu"
	context_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	context_menu.id_pressed.connect(_on_context_menu_id)
	root.add_child(context_menu)
	context_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _open_import(kind: String) -> void:
	_import_kind = kind
	var title := "选择%s：目录、.JHR 包或 GLB 模型" % ("内容插件" if kind == TYPE_CONTENT else "自定义界面")
	JHRailAppModal.pick_path(_dialog_host(), title, "any", ["jhr", "glb", "json"], _on_import_pick)


## 应用内选路回调：选到目录就按目录导入，选到文件再按扩展名分流。
func _on_import_pick(path: String) -> void:
	if DirAccess.dir_exists_absolute(path):
		_on_import_dir_selected(path)
		return
	_on_import_file_selected(path)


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
	JHRailAppModal.confirm(_dialog_host(), "移除插件",
		"确定永久删除「%s」吗？会直接删掉 user:// 下的插件目录，不可恢复；项目内置插件不受影响。" % String(e.get("name", key)),
		"移入暂存", _on_remove_confirmed, true)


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
	ui_state = {"favorites": {}, "groups": [], "membership": {}, "filters": {}, "window": {}, "expanded": {}}
	if not FileAccess.file_exists(ui_state_path):
		return
	var text := FileAccess.get_file_as_string(ui_state_path)
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		var d: Dictionary = parsed
		for key in ["favorites", "groups", "membership", "filters", "window", "expanded"]:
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
	if not _prop_textures.has(ck):
		var tex := _load_texture_path(_prop_cache_path(e, prop_id))
		if tex != null:
			_prop_textures[ck] = tex
	refresh_detail()


func _prop_cache_path(e: Dictionary, prop_id: String) -> String:
	return String(e["dir"]).path_join("jhr_prop_%s.png" % prop_id.sha256_text())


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
	if tex == null:
		tex = _load_texture_path(_prop_cache_path(e, prop_id))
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
		cover.configure(abs(int(hash(ck))), _category_accent(String(e.get("category", "工具"))))
		cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		wrap.add_child(cover)
		var tip := _label("正在生成单件 3D 快照…" if _prop_rendering.has(ck) else "该内容项暂时没有 3D 快照", 15, Color(0.86, 0.98, 1.0, 0.92))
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
	var bar_label := _label(_prop_metrics_text(ck), 13, Color(0.10, 0.24, 0.30))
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
	editor_dialog.hide()
	root.add_child(editor_dialog)
	editor_dialog.submitted.connect(_on_editor_submitted)
	editor_dialog.canceled.connect(func() -> void: _set_status("已取消，插件文件没有改动。", 2.0))


func _open_create_dialog() -> void:
	_ensure_editor_dialog()
	editor_dialog.setup_create()
	editor_dialog.open_inline()
	_set_status("填写插件名称即可创建，模型和封面可以稍后添加。", 0.0)


func _open_edit_dialog(key: String, vehicle_id := "") -> void:
	var e := _entry_by_key(key)
	if e.is_empty():
		return
	var vehicles := _vehicle_items_of(e)
	if not vehicles.is_empty():
		if vehicle_id.is_empty() and vehicles.size() > 1:
			_open_vehicle_picker(e)
			return
		for item in vehicles:
			if vehicle_id.is_empty() or item.id == vehicle_id:
				_edit_vehicle(e, item)
				return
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
	editor_dialog.open_inline()
	_set_status("编辑插件：保存只写 user:// 目录，内置插件不受影响。", 0.0)


func _open_vehicle_picker(e: Dictionary) -> void:
	var modal := JHRailAppModal.open(root, "选择要编辑的车型", minf(640, root.size.x - 20))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = minf(420, root.size.y - 120)
	modal.body.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 6)
	scroll.add_child(rows)
	for item in _vehicle_items_of(e):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		rows.add_child(row)
		var tex := _vehicle_thumb(e, item)
		if tex != null:
			var thumb := TextureRect.new()
			thumb.texture = tex
			thumb.custom_minimum_size = Vector2(96, 60)
			thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			row.add_child(thumb)
		var pick := JHRailAppModal.button("%s · %s" % [item.model_name, item.display_name], "", 0, 60)
		pick.name = "PickVehicle"
		pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pick.label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		pick.pressed.connect(_edit_vehicle.bind(e, item))
		row.add_child(pick)


func _edit_vehicle(e: Dictionary, item: Dictionary) -> void:
	preload("vehicle_editor.gd").open(root, item.spec, _vehicle_thumb(e, item), _vehicle_saved.bind(e.key, item.id))


func _vehicle_saved(key: String, id: String) -> void:
	if active_key == key:
		_detail_vehicle = id
	refresh_all(true)
	_set_status("已保存车辆信息，重新装载该车时生效。", 3.0)


func _on_editor_submitted(data: Dictionary) -> void:
	if String(data.get("mode", "")) == "create":
		if _create_plugin_from_glb(data).is_empty():
			editor_dialog.hint_label.show()
			editor_dialog.hint_label.text = status_label.text
			return
	elif not _save_plugin_edit(data):
		editor_dialog.hint_label.show()
		editor_dialog.hint_label.text = status_label.text
		return
	editor_dialog.hide()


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
	var has_model := not String(data.get("glb_path", "")).is_empty()
	if has_model and not _copy_file(String(data.get("glb_path", "")), dir_abs.path_join("model.glb")):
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
		"category": String(data.get("category", "工具")),
		"tags": data.get("tags", []),
		"managed": "jhr_plugin_manager",
		"default_enabled": true,
		"scale": scale,
		"scenery_category": scenery_cat,
		"model_attributes": PluginAPI.model_attributes(data),
	}
	if has_model:
		manifest["preview_prop"] = prop_id
		manifest["model"] = "model.glb"
	if thumbnail != "":
		manifest["thumbnail"] = thumbnail
	if not _write_manifest(dir_abs, manifest):
		_set_status("创建失败：写 plugin.json 出错。", 4.0)
		return ""
	if not _write_managed_scripts(dir_abs, pid, String(data.get("name", pid)), prop_id, scenery_cat, scale, has_model):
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
		_set_status("已创建插件「%s」（%s）。" % [String(data.get("name", pid)), pid], 6.0)
		_open_detail(TYPE_CONTENT + ":" + pid)
		if has_model:
			_save_previews(root_user.path_join(pid), manifest)
	return dir_abs


func _save_plugin_edit(data: Dictionary) -> bool:
	var dir := String(data.get("dir", ""))
	if not dir.begins_with("user://"):
		_set_status("拒绝保存：只能编辑 user:// 下的插件。", 3.0)
		return false
	var dir_abs := ProjectSettings.globalize_path(dir)
	var manifest_path := dir_abs.path_join("plugin.json")
	if not FileAccess.file_exists(manifest_path):
		_set_status("保存失败：找不到 plugin.json。", 3.0)
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if not (parsed is Dictionary):
		_set_status("保存失败：plugin.json 不是合法 JSON 对象。", 3.0)
		return false
	var manifest: Dictionary = parsed
	var changed := not is_equal_approx(float(manifest.get("scale", 1.0)), float(data.get("scale", 1.0)))
	changed = changed or String(manifest.get("scenery_category", "building")) != String(data.get("scenery_category", "building"))
	manifest["name"] = String(data.get("name", ""))
	manifest["version"] = String(data.get("version", ""))
	manifest["author"] = String(data.get("author", ""))
	manifest["description"] = String(data.get("description", ""))
	manifest["category"] = String(data.get("category", ""))
	if data.has("tags"):
		manifest["tags"] = data.get("tags", [])
	manifest["scale"] = float(data.get("scale", 1.0))
	manifest["scenery_category"] = String(data.get("scenery_category", "building"))
	if data.has("model_attributes"):
		var attributes := PluginAPI.model_attributes(data)
		changed = changed or attributes != PluginAPI.model_attributes(manifest)
		manifest["model_attributes"] = attributes
	var new_glb := String(data.get("glb_path", ""))
	if new_glb != "":
		if not FileAccess.file_exists(new_glb):
			_set_status("保存失败：GLB 文件不存在：" + new_glb, 4.0)
			return false
		var target := dir_abs.path_join("model.glb")
		var replace_model := not FileAccess.file_exists(target) or FileAccess.get_sha256(new_glb) != FileAccess.get_sha256(target)
		changed = changed or replace_model or String(manifest.get("model", "")) != "model.glb"
		if replace_model and not _copy_file(new_glb, target):
			_set_status("保存失败：替换 GLB 时出错。", 4.0)
			return false
		manifest["model"] = "model.glb"
		if manifest.get("managed") == "jhr_plugin_manager":
			manifest["preview_prop"] = String(manifest.id) + "_model"
	var cover := String(data.get("cover_path", ""))
	if cover != "" and FileAccess.file_exists(cover):
		var name_c := "cover." + _image_ext(cover)
		if FileAccess.file_exists(dir_abs.path_join(name_c)) and FileAccess.get_sha256(cover) == FileAccess.get_sha256(dir_abs.path_join(name_c)):
			manifest["thumbnail"] = name_c
		elif _copy_file(cover, dir_abs.path_join(name_c)):
			manifest["thumbnail"] = name_c
	if not _write_manifest(dir_abs, manifest):
		_set_status("保存失败：写 plugin.json 出错。", 4.0)
		return false
	if String(manifest.get("managed", "")) == "jhr_plugin_manager":
		var pid := String(manifest.get("id", ""))
		var prop_id := String(manifest.get("preview_prop", pid + "_model"))
		var name_txt := String(data.get("name", pid))
		if not _write_managed_scripts(dir_abs, pid, name_txt, prop_id, String(manifest.get("scenery_category", "building")), float(manifest.get("scale", 1.0)), manifest.has("model")):
			_set_status("保存失败：写 plugin.gd 出错。", 4.0)
			return false
	_prepare_vehicle_views("user://plugins".path_join(dir_abs.get_file()))
	_prop_textures.clear()
	_prop_metrics.clear()
	if manager != null:
		manager.reload()
	refresh_all(true)
	_set_status("已保存插件「%s」；下次启动会按新参数生效。" % String(data.get("name", "")), 6.0)
	if changed and manifest.has("model"):
		_save_previews(dir, manifest)
	return true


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


func _write_managed_scripts(dir_abs: String, pid: String, display_name: String, prop_id: String, scenery_cat: String, scale: float, has_model := true) -> bool:
	var script := _managed_script_text(pid, display_name, prop_id, scenery_cat, scale, has_model)
	var f := FileAccess.open(dir_abs.path_join("plugin.gd"), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(script)
	f.close()
	return true


func _managed_script_text(pid: String, display_name: String, prop_id: String, scenery_cat: String, scale: float, has_model := true) -> String:
	if not has_model:
		return "extends JHPlugin\n\nfunc on_enable() -> void:\n\tpass\n"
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
		"\t\t\"model_attributes\": PluginAPI.model_attributes(manifest),",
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
		editor_dialog.open_inline()
		editor_dialog._on_glb_selected(path)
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
func _dialog_host() -> Control:
	return root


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
	var modal := JHRailAppModal.open(host, "插件已存在", 620.0)
	if modal == null:
		return
	modal.add_text("已经装过同名插件：\n\n%s\n\n覆盖安装 = 删掉旧目录重新解包；跳过冲突项 = 保留现在这一份。" % "\n".join(conflicts))
	modal.add_buttons([
		{"text": "取消", "callback": func() -> void:
			modal.close()
			_import_plan.clear()
			_set_status("已取消导入，插件没有改动。", 3.0)},
		{"text": "跳过冲突项", "callback": func() -> void:
			modal.close()
			_run_import(false, true)},
		{"text": "覆盖安装", "primary": true, "callback": func() -> void:
			modal.close()
			_run_import(true, false)},
	])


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
	_pending_export_name = String(e.get("id", "plugin")) + JHRailJhrPackage.EXTENSION
	JHRailAppModal.pick_path(_dialog_host(), "导出为 .JHR 插件包", "save", ["jhr"], _on_export_selected, base, _pending_export_name)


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
