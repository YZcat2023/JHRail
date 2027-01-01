class_name JHRailPluginEditorDialog
extends Window
## 插件编辑器：新建（导入 GLB）与编辑（改参数/换贴图）共用一套表单。
## 只收集字段并做基本校验，写文件由插件管理窗口负责（只写 user://plugins）。

signal submitted(data: Dictionary)
signal canceled

const CATEGORIES := ["建筑与城市", "植被与树林", "车辆与编组", "信号与闭塞", "界面与风格", "音频", "工具"]
const MODE_CREATE := "create"
const MODE_EDIT := "edit"
const SCENERY_CATEGORIES := ["building", "tree", "near"]

var dialog_mode := MODE_CREATE
var edit_key := ""
var edit_dir := ""
var edit_is_managed := false

var root: PanelContainer
var title_label: Label
var name_edit: LineEdit
var id_edit: LineEdit
var version_edit: LineEdit
var author_edit: LineEdit
var category_option: JHRailEditorKit.Choice
var scenery_option: JHRailEditorKit.Choice
var attribute_checks := {}
var extra_attributes: Array = []
var tags_edit: LineEdit
var desc_edit: TextEdit
var scale_edit: LineEdit
var glb_value: Label
var cover_value: Label
var hint_label: Label
var ok_button: Button
var glb_path := ""
var cover_path := ""
var glb_picker: FileDialog
var cover_picker: FileDialog
var _pick_target := ""


func _init() -> void:
	title = "新建插件"
	size = Vector2i(560, 700)
	min_size = Vector2i(520, 620)
	transient = false
	exclusive = false
	transparent = false
	borderless = false
	close_requested.connect(_on_cancel)
	_build_ui()


func _build_ui() -> void:
	var theme := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans SC", "Segoe UI"])
	theme.default_font = font
	theme.default_font_size = 16
	# 输入类控件统一成圆角浅色块：不再吃默认深灰主题。
	var field := StyleBoxFlat.new()
	field.bg_color = Color(1.0, 1.0, 1.0, 0.92)
	field.set_corner_radius_all(10)
	field.set_border_width_all(0)
	field.content_margin_left = 12.0
	field.content_margin_right = 12.0
	field.content_margin_top = 8.0
	field.content_margin_bottom = 8.0
	var field_focus := field.duplicate() as StyleBoxFlat
	field_focus.bg_color = Color(0.95, 0.95, 1.0, 0.98)
	for cls in ["LineEdit", "TextEdit"]:
		theme.set_stylebox("normal", cls, field)
		theme.set_stylebox("read_only", cls, field)
		theme.set_stylebox("focus", cls, field_focus)
		theme.set_color("font_color", cls, Color(0.09, 0.15, 0.22))
		theme.set_color("font_placeholder_color", cls, Color(0.56, 0.63, 0.69))
		theme.set_color("font_readonly_color", cls, Color(0.45, 0.52, 0.58))
		theme.set_color("caret_color", cls, Color(0.36, 0.40, 0.82))
		theme.set_color("selection_color", cls, Color(0.72, 0.76, 1.0, 0.55))
		theme.set_font_size("font_size", cls, 16)
	for cls2 in ["OptionButton", "MenuButton"]:
		theme.set_stylebox("normal", cls2, field)
		theme.set_stylebox("hover", cls2, field_focus)
		theme.set_stylebox("pressed", cls2, field_focus)
		theme.set_stylebox("focus", cls2, field_focus)
		theme.set_color("font_color", cls2, Color(0.09, 0.15, 0.22))
		theme.set_color("font_hover_color", cls2, Color(0.05, 0.10, 0.18))
		theme.set_font_size("font_size", cls2, 16)
	root = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.965, 0.980, 0.988, 1.0)
	sb.border_color = Color(0.78, 0.86, 0.90, 1.0)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(0)
	sb.content_margin_left = 18.0
	sb.content_margin_right = 18.0
	sb.content_margin_top = 14.0
	sb.content_margin_bottom = 14.0
	root.add_theme_stylebox_override("panel", sb)
	root.theme = theme
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	root.add_child(v)
	title_label = _label("新建插件", 20, Color(0.08, 0.20, 0.26))
	v.add_child(title_label)
	v.add_child(_label("插件会写入 user://plugins，不会改动项目内置插件。", 14, Color(0.44, 0.56, 0.62)))
	v.add_child(_sep())

	v.add_child(_caption("名称"))
	name_edit = _edit("例如：老站房扩建")
	v.add_child(name_edit)
	v.add_child(_caption("ID（自动生成：2 位类别码 + 8 位身份码，共 10 位，建好后冻结不可改）"))
	id_edit = _edit("选好分类、填上名称后自动生成")
	v.add_child(id_edit)
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 10)
	v.add_child(row1)
	var col_a := VBoxContainer.new()
	col_a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_a.add_theme_constant_override("separation", 3)
	row1.add_child(col_a)
	col_a.add_child(_caption("版本"))
	version_edit = _edit("1.0.0")
	col_a.add_child(version_edit)
	var col_b := VBoxContainer.new()
	col_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_b.add_theme_constant_override("separation", 3)
	row1.add_child(col_b)
	col_b.add_child(_caption("作者"))
	author_edit = _edit("")
	col_b.add_child(author_edit)
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	v.add_child(row2)
	var col_c := VBoxContainer.new()
	col_c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_c.add_theme_constant_override("separation", 3)
	row2.add_child(col_c)
	col_c.add_child(_caption("插件库分类"))
	category_option = JHRailEditorKit.Choice.new()
	category_option.custom_minimum_size = Vector2(0, 32)
	for c in CATEGORIES:
		category_option.add_item(c)
	col_c.add_child(category_option)
	var col_d := VBoxContainer.new()
	col_d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_d.add_theme_constant_override("separation", 3)
	row2.add_child(col_d)
	col_d.add_child(_caption("景物类别（决定布点方式）"))
	scenery_option = JHRailEditorKit.Choice.new()
	scenery_option.custom_minimum_size = Vector2(0, 32)
	scenery_option.add_item("建筑 building")
	scenery_option.add_item("树木 tree")
	scenery_option.add_item("近景 near")
	col_d.add_child(scenery_option)
	var attributes := HFlowContainer.new()
	v.add_child(attributes)
	attributes.add_child(_caption("模型属性（多选）"))
	for key in PluginAPI.MODEL_ATTRIBUTES:
		var check := CheckBox.new()
		check.text = PluginAPI.MODEL_ATTRIBUTES[key]
		for color in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color"]:
			check.add_theme_color_override(color, Color(0.09, 0.15, 0.22))
		attributes.add_child(check)
		attribute_checks[key] = check
	v.add_child(_caption("标签（逗号分隔，可留空）"))
	tags_edit = _edit("建筑, 车站, 扩展")
	v.add_child(tags_edit)
	v.add_child(_caption("简介"))
	desc_edit = TextEdit.new()
	desc_edit.custom_minimum_size = Vector2(0, 74)
	desc_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(desc_edit)
	v.add_child(_sep())
	var glb_row := HBoxContainer.new()
	glb_row.add_theme_constant_override("separation", 8)
	v.add_child(glb_row)
	var glb_col := VBoxContainer.new()
	glb_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	glb_col.add_theme_constant_override("separation", 2)
	glb_row.add_child(glb_col)
	glb_col.add_child(_caption("GLB 模型（新建时必选；编辑时可留空表示不替换）"))
	glb_value = _label("未选择", 14, Color(0.34, 0.46, 0.52), true)
	glb_col.add_child(glb_value)
	var glb_btn := _action("选择 GLB…")
	glb_btn.pressed.connect(_pick_glb)
	glb_row.add_child(glb_btn)
	var cover_row := HBoxContainer.new()
	cover_row.add_theme_constant_override("separation", 8)
	v.add_child(cover_row)
	var cover_col := VBoxContainer.new()
	cover_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cover_col.add_theme_constant_override("separation", 2)
	cover_row.add_child(cover_col)
	cover_col.add_child(_caption("封面图片（可选；不给就用静态 3D 快照）"))
	cover_value = _label("未选择", 14, Color(0.34, 0.46, 0.52), true)
	cover_col.add_child(cover_value)
	var cover_btn := _action("选择图片…")
	cover_btn.pressed.connect(_pick_cover)
	cover_row.add_child(cover_btn)
	var scale_row := HBoxContainer.new()
	scale_row.add_theme_constant_override("separation", 8)
	v.add_child(scale_row)
	scale_row.add_child(_caption("模型缩放"))
	scale_edit = _edit("1.0")
	scale_edit.custom_minimum_size = Vector2(90, 32)
	scale_row.add_child(scale_edit)

	hint_label = _label("", 14, Color(0.72, 0.24, 0.20), true)
	hint_label.custom_minimum_size = Vector2(0, 16)
	v.add_child(hint_label)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 8)
	v.add_child(buttons)
	var cancel := _action("取消")
	cancel.pressed.connect(_on_cancel)
	buttons.add_child(cancel)
	ok_button = _action("创建插件", true)
	ok_button.pressed.connect(_on_ok)
	buttons.add_child(ok_button)

	glb_picker = FileDialog.new()
	glb_picker.access = FileDialog.ACCESS_FILESYSTEM
	glb_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	# 移动端走系统选择器（Android SAF），桌面端保留引擎自绘对话框。
	glb_picker.use_native_dialog = OS.has_feature("mobile")
	glb_picker.title = "选择 GLB 模型"
	glb_picker.filters = PackedStringArray(["*.glb ; GLB 模型", "*.gltf ; glTF 模型"])
	glb_picker.file_selected.connect(_on_glb_selected)
	add_child(glb_picker)
	cover_picker = FileDialog.new()
	cover_picker.access = FileDialog.ACCESS_FILESYSTEM
	cover_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	cover_picker.use_native_dialog = OS.has_feature("mobile")
	cover_picker.title = "选择封面图片"
	cover_picker.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; 图片"])
	cover_picker.file_selected.connect(_on_cover_selected)
	add_child(cover_picker)


func _label(text: String, size: int, color: Color, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _caption(text: String) -> Label:
	return _label(text, 17, Color(0.40, 0.53, 0.60))


func _sep() -> Control:
	var line := ColorRect.new()
	line.color = Color(0.82, 0.88, 0.91, 1.0)
	line.custom_minimum_size = Vector2(0, 1)
	return line


func _edit(placeholder: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.custom_minimum_size = Vector2(0, 40)
	return e


func _action(text: String, primary: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(104, 40)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(10)
	if primary:
		sb.bg_color = Color(0.10, 0.46, 0.58, 1.0)
		sb.border_color = Color(0.08, 0.38, 0.50, 1.0)
		b.add_theme_color_override("font_color", Color(0.96, 1.0, 1.0))
		b.add_theme_font_size_override("font_size", 16)
	else:
		sb.bg_color = Color(0.90, 0.94, 0.96, 1.0)
		sb.border_color = Color(0.76, 0.85, 0.89, 1.0)
		b.add_theme_color_override("font_color", Color(0.10, 0.22, 0.28))
		b.add_theme_font_size_override("font_size", 16)
	sb.set_border_width_all(1)
	b.add_theme_stylebox_override("normal", sb)
	var hover := sb.duplicate() as StyleBoxFlat
	hover.bg_color = sb.bg_color.lightened(0.12) if primary else sb.bg_color.darkened(0.05)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", sb)
	return b


func _on_name_changed_for_id(_text: String) -> void:
	_refresh_auto_id()


func _on_category_changed_for_id(_index: int) -> void:
	_refresh_auto_id()


## 新建时实时预览自动生成的 ID（只读展示，真正的 ID 在提交时再算一次）。
func _refresh_auto_id() -> void:
	if dialog_mode != MODE_CREATE or name_edit == null or id_edit == null:
		return
	var cat := "工具"
	if category_option != null and category_option.selected >= 0 and category_option.selected < CATEGORIES.size():
		cat = String(CATEGORIES[category_option.selected])
	var nm := name_edit.text.strip_edges()
	if nm.is_empty():
		id_edit.text = ""
		id_edit.placeholder_text = "选好分类、填上名称后自动生成"
		return
	id_edit.text = JHRailJhrPackage.compute_plugin_id(cat, nm)


func _set_attributes(values: Array) -> void:
	extra_attributes.clear()
	for key in attribute_checks:
		attribute_checks[key].button_pressed = key in values
	for key in values:
		if not attribute_checks.has(key):
			extra_attributes.append(key)


func _selected_attributes() -> Array:
	var values := extra_attributes.duplicate()
	for key in attribute_checks:
		if attribute_checks[key].button_pressed:
			values.append(key)
	return values


func setup_create() -> void:
	dialog_mode = MODE_CREATE
	edit_key = ""
	edit_dir = ""
	edit_is_managed = true
	title_label.text = "新建插件"
	title = "新建插件"
	name_edit.text = ""
	name_edit.editable = true
	id_edit.text = ""
	id_edit.editable = false
	if not name_edit.text_changed.is_connected(_on_name_changed_for_id):
		name_edit.text_changed.connect(_on_name_changed_for_id)
	if not category_option.item_selected.is_connected(_on_category_changed_for_id):
		category_option.item_selected.connect(_on_category_changed_for_id)
	version_edit.text = "1.0.0"
	author_edit.text = ""
	category_option.selected = CATEGORIES.find("工具")
	_set_attributes([])
	scenery_option.selected = 0
	tags_edit.text = ""
	desc_edit.text = ""
	scale_edit.text = "1.0"
	glb_path = ""
	cover_path = ""
	glb_value.text = "未选择"
	cover_value.text = "未选择"
	hint_label.text = ""
	ok_button.text = "创建插件"
	_refresh_auto_id()


func setup_edit(record: Dictionary) -> void:
	dialog_mode = MODE_EDIT
	edit_key = String(record.get("key", ""))
	edit_dir = String(record.get("dir", ""))
	var manifest: Dictionary = record.get("manifest", {}) if record.get("manifest", {}) is Dictionary else {}
	edit_is_managed = String(manifest.get("managed", "")) == "jhr_plugin_manager"
	title_label.text = "编辑插件"
	title = "编辑插件 · " + String(record.get("name", ""))
	name_edit.text = String(record.get("name", ""))
	id_edit.text = String(record.get("id", ""))
	id_edit.editable = false
	version_edit.text = String(record.get("version", "1.0.0"))
	author_edit.text = String(record.get("author", ""))
	var cat := String(record.get("category", ""))
	var idx := CATEGORIES.find(cat)
	category_option.selected = idx if idx >= 0 else max(CATEGORIES.find("工具"), 0)
	var scenery_cat := String(manifest.get("scenery_category", "building"))
	_set_attributes(PluginAPI.model_attributes(manifest))
	var sidx := SCENERY_CATEGORIES.find(scenery_cat)
	scenery_option.selected = sidx if sidx >= 0 else 0
	var tags = record.get("tags", [])
	var tag_list: Array = []
	if tags is Array:
		for t in tags:
			if String(t) != cat:
				tag_list.append(String(t))
	tags_edit.text = ", ".join(PackedStringArray(tag_list))
	desc_edit.text = String(record.get("description", ""))
	scale_edit.text = str(manifest.get("scale", 1.0))
	glb_path = ""
	cover_path = ""
	glb_value.text = String(manifest.get("model", "未选择"))
	cover_value.text = String(manifest.get("thumbnail", "未选择"))
	hint_label.text = "" if edit_is_managed else "该插件不是管理器创建的：可以改清单与封面，但不会重写它的 plugin.gd。"
	ok_button.text = "保存修改"


func _pick_glb() -> void:
	glb_picker.popup_centered_ratio(0.7)


func _pick_cover() -> void:
	cover_picker.popup_centered_ratio(0.7)


func _on_glb_selected(path: String) -> void:
	glb_path = path
	glb_value.text = path
	hint_label.text = ""


func _on_cover_selected(path: String) -> void:
	cover_path = path
	cover_value.text = path


func _valid_id(s: String) -> bool:
	if s.is_empty() or s.length() > 48:
		return false
	for ch in s:
		var c := String(ch)
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_" or c == "-"):
			return false
	return true


func _on_ok() -> void:
	var name := name_edit.text.strip_edges()
	var pid := id_edit.text.strip_edges().to_lower()
	if name.is_empty():
		hint_label.text = "名称不能为空。"
		return
	if dialog_mode == MODE_CREATE:
		var cat := "工具"
		if category_option.selected >= 0 and category_option.selected < CATEGORIES.size():
			cat = String(CATEGORIES[category_option.selected])
		pid = JHRailJhrPackage.compute_plugin_id(cat, name)
		if not JHRailJhrPackage.is_identity_id(pid):
			hint_label.text = "ID 生成失败：需要「2 位类别码 + 8 位身份码」共 10 位。"
			return
	elif not _valid_id(pid):
		hint_label.text = "ID 只能用 a-z、0-9、_ 和 -，且不能为空。"
		return
	if dialog_mode == MODE_CREATE:
		if glb_path.is_empty():
			hint_label.text = "新建插件必须选择一个 GLB 模型。"
			return
		if not FileAccess.file_exists(glb_path):
			hint_label.text = "GLB 文件不存在：" + glb_path
			return
	var scale_value := float(scale_edit.text.strip_edges())
	if scale_value <= 0.0:
		scale_value = 1.0
	var tags: Array = []
	for part in tags_edit.text.split(","):
		var t := String(part).strip_edges()
		if not t.is_empty():
			tags.append(t)
	var data := {
		"mode": dialog_mode, "key": edit_key, "dir": edit_dir, "managed": edit_is_managed,
		"id": pid, "name": name, "version": version_edit.text.strip_edges(),
		"author": author_edit.text.strip_edges(), "category": CATEGORIES[category_option.selected],
		"scenery_category": SCENERY_CATEGORIES[scenery_option.selected],
		"model_attributes": _selected_attributes(),
		"tags": tags, "description": desc_edit.text.strip_edges(),
		"glb_path": glb_path, "cover_path": cover_path, "scale": scale_value,
	}
	submitted.emit(data)
	hide()


func _on_cancel() -> void:
	hide()
	canceled.emit()
