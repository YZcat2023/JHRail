class_name JHRailPluginEditorDialog
extends CenterContainer
## 内联插件编辑器：支持无模型新建，选用 GLB 时预览并显示三轴范围。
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

const Modal := preload("app_modal.gd")
var card: JHRailHomeWidgets.GlassPanel
var title_label: Label
var name_edit: LineEdit
var id_edit: Label
var plugin_id := ""
var version_edit: LineEdit
var author_edit: LineEdit
var category_option: JHRailEditorKit.Choice
var scenery_option: JHRailEditorKit.Choice
var attribute_checks := {}
var extra_attributes: Array = []
var desc_edit: TextEdit
var scale_edit: LineEdit
var glb_value: Label
var cover_value: Label
var hint_label: Label
var ok_button: JHRailHomeWidgets.GlassButton
var glb_path := ""
var cover_path := ""
var model_preview := preload("model_preview_3d.gd").new()
var model_size := Modal.label("", 12, Modal.COL_TEXT, false, false, true)
var wish := preload("plugin_wish.gd").new(_wish_context)
var scroll := ScrollContainer.new()
var columns := BoxContainer.new()
var fields := VBoxContainer.new()
var media := VBoxContainer.new()
var model_button := Modal.button("选择 GLB", "", 108, 36)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	card = Modal.card_panel(Modal.LOOK_CARD, 20, 16)
	add_child(card)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	card.add_child(body)
	title_label = Modal.label("", 18, Modal.COL_TEXT, true)
	body.add_child(title_label)
	body.add_child(wish)
	body.add_child(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	columns.size_flags_horizontal = SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 18)
	scroll.add_child(columns)
	for col in [media, fields]:
		col.size_flags_horizontal = SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 6)
		columns.add_child(col)
	_build_media()
	_build_fields()
	hint_label = Modal.label("", 12, Color("#ffd7ac"), false, false, true)
	body.add_child(hint_label)
	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", 10)
	body.add_child(footer)
	var cancel := Modal.button("取消", "", 106, 40)
	cancel.pressed.connect(_on_cancel)
	footer.add_child(cancel)
	ok_button = Modal.button("创建插件", "", 122, 40, Modal.LOOK_BTN_PRIMARY)
	ok_button.pressed.connect(_on_ok)
	footer.add_child(ok_button)
	resized.connect(_fit)
	wish.answer.visibility_changed.connect(_fit)
	hint_label.resized.connect(_fit)
	hint_label.visibility_changed.connect(_fit)
	hint_label.hide()


func _build_media() -> void:
	var row := HBoxContainer.new()
	media.add_child(row)
	glb_value = _caption("3D 模型（可选）")
	glb_value.size_flags_horizontal = SIZE_EXPAND_FILL
	glb_value.clip_text = true
	row.add_child(glb_value)
	model_button.pressed.connect(_pick_glb)
	row.add_child(model_button)
	media.add_child(model_preview)
	model_preview.tooltip_text = "拖动旋转，滚轮缩放，双击重置缩放"
	model_size.name = "ModelBounds"
	media.add_child(model_size)
	var scale_row := HBoxContainer.new()
	media.add_child(scale_row)
	scale_row.add_child(_caption("模型缩放"))
	scale_edit = _edit("1.0")
	scale_edit.text_changed.connect(_update_bounds)
	scale_row.add_child(scale_edit)
	var cover_row := HBoxContainer.new()
	media.add_child(cover_row)
	cover_value = _caption("封面（可选）")
	cover_value.size_flags_horizontal = SIZE_EXPAND_FILL
	cover_value.clip_text = true
	cover_row.add_child(cover_value)
	var cover := Modal.button("选择图片", "", 108, 36)
	cover.pressed.connect(_pick_cover)
	cover_row.add_child(cover)


func _build_fields() -> void:
	fields.add_child(_caption("名称"))
	name_edit = _edit("输入插件名称")
	fields.add_child(name_edit)
	id_edit = _caption("")
	fields.add_child(id_edit)
	for names in [["版本", "作者"], ["插件分类", "景物类别"]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		fields.add_child(row)
		for caption in names:
			var col := VBoxContainer.new()
			col.size_flags_horizontal = SIZE_EXPAND_FILL
			row.add_child(col)
			col.add_child(_caption(caption))
			match caption:
				"版本":
					version_edit = _edit("1.0.0")
					col.add_child(version_edit)
				"作者":
					author_edit = _edit("")
					col.add_child(author_edit)
				"插件分类":
					category_option = JHRailEditorKit.Choice.new()
					for c in CATEGORIES:
						category_option.add_item(c)
					col.add_child(category_option)
				"景物类别":
					scenery_option = JHRailEditorKit.Choice.new()
					for c in ["建筑", "树木", "近景"]:
						scenery_option.add_item(c)
					col.add_child(scenery_option)
	for choice in [category_option, scenery_option]:
		choice.custom_minimum_size.y = 36
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			choice.add_theme_color_override(state, Modal.COL_TEXT)
	fields.add_child(_caption("模型属性（多选）"))
	var attributes := HFlowContainer.new()
	fields.add_child(attributes)
	for key in PluginAPI.MODEL_ATTRIBUTES:
		var check := CheckBox.new()
		check.text = PluginAPI.MODEL_ATTRIBUTES[key]
		for color in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
			check.add_theme_color_override(color, Modal.COL_TEXT)
		attributes.add_child(check)
		attribute_checks[key] = check
	fields.add_child(_caption("简介"))
	desc_edit = TextEdit.new()
	desc_edit.custom_minimum_size.y = 84
	desc_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	for state in ["normal", "focus"]:
		desc_edit.add_theme_stylebox_override(state, name_edit.get_theme_stylebox(state))
	desc_edit.add_theme_color_override("font_color", Modal.COL_TEXT)
	desc_edit.add_theme_color_override("caret_color", Modal.COL_TEXT)
	fields.add_child(desc_edit)


func _caption(value: String) -> Label:
	return Modal.label(value, 13, Modal.COL_TEXT)


func _edit(placeholder: String) -> LineEdit:
	var edit := Modal.line_edit(placeholder, "", 0, 0)
	edit.size_flags_horizontal = SIZE_EXPAND_FILL
	return edit


func _wish_context() -> Dictionary:
	return {"名称":name_edit.text, "简介":desc_edit.text, "范围":model_size.text}


func _fit() -> void:
	if not is_inside_tree():
		return
	columns.vertical = size.x < 760
	card.custom_minimum_size.x = clampf(size.x - 24, 280, 990)
	var extra := 86.0 if wish.answer.visible else 0.0
	if not hint_label.text.is_empty():
		extra += hint_label.size.y
	scroll.custom_minimum_size.y = clampf(size.y - 196 - extra, 66, 536)
	model_preview.custom_minimum_size.y = clampf(scroll.custom_minimum_size.y - 48, 88, 240)


func open_inline() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	move_to_front()
	show()
	_fit()
	scroll.scroll_vertical = 0
	if not model_preview.visible:
		name_edit.grab_focus()


func _reset_form() -> void:
	wish.clear()
	hint_label.hide()
	hint_label.text = ""
	glb_path = ""
	cover_path = ""
	model_preview.clear_model()
	model_size.text = ""
	model_size.hide()
	glb_value.text = "3D 模型（可选）"
	cover_value.text = "封面（可选）"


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
		id_edit.text = "ID 将在创建时自动生成"
		return
	id_edit.text = "ID  " + JHRailJhrPackage.compute_plugin_id(cat, nm)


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
	_reset_form()
	dialog_mode = MODE_CREATE
	edit_key = ""
	edit_dir = ""
	edit_is_managed = true
	title_label.text = "新建插件"
	name_edit.text = ""
	if not name_edit.text_changed.is_connected(_on_name_changed_for_id):
		name_edit.text_changed.connect(_on_name_changed_for_id)
	if not category_option.item_selected.is_connected(_on_category_changed_for_id):
		category_option.item_selected.connect(_on_category_changed_for_id)
	version_edit.text = "1.0.0"
	author_edit.text = ""
	category_option.selected = CATEGORIES.find("工具")
	_set_attributes([])
	scenery_option.selected = 0
	desc_edit.text = ""
	scale_edit.text = "1.0"
	ok_button.label.text = "创建插件"
	_refresh_auto_id()


func setup_edit(record: Dictionary) -> void:
	_reset_form()
	dialog_mode = MODE_EDIT
	edit_key = String(record.get("key", ""))
	edit_dir = String(record.get("dir", ""))
	var manifest: Dictionary = record.get("manifest", {}) if record.get("manifest", {}) is Dictionary else {}
	edit_is_managed = String(manifest.get("managed", "")) == "jhr_plugin_manager"
	title_label.text = "编辑插件"
	name_edit.text = String(record.get("name", ""))
	plugin_id = String(record.get("id", ""))
	id_edit.text = "ID  " + plugin_id
	version_edit.text = String(record.get("version", "1.0.0"))
	author_edit.text = String(record.get("author", ""))
	var cat := String(record.get("category", ""))
	var idx := CATEGORIES.find(cat)
	category_option.selected = idx if idx >= 0 else max(CATEGORIES.find("工具"), 0)
	var scenery_cat := String(manifest.get("scenery_category", "building"))
	_set_attributes(PluginAPI.model_attributes(manifest))
	var sidx := SCENERY_CATEGORIES.find(scenery_cat)
	scenery_option.selected = sidx if sidx >= 0 else 0
	desc_edit.text = String(record.get("description", ""))
	scale_edit.text = str(manifest.get("scale", 1.0))
	cover_value.text = String(manifest.get("thumbnail", "封面（可选）"))
	ok_button.label.text = "保存修改"
	var model := String(manifest.get("model", manifest.get("model_path", "")))
	if not model.is_empty() and model.get_extension().to_lower() in ["glb", "gltf"]:
		_show_model(edit_dir.path_join(model) if model.is_relative_path() else model)


func _pick_glb() -> void:
	Modal.pick_path(get_parent(), "选择 3D 模型", "file", ["glb", "gltf"], _on_glb_selected)


func _pick_cover() -> void:
	Modal.pick_path(get_parent(), "选择封面图片", "file", ["png", "jpg", "jpeg", "webp"], _on_cover_selected)


func _on_cover_selected(path: String) -> void:
	cover_path = path
	cover_value.text = path.get_file()


func _on_glb_selected(path: String) -> void:
	if _show_model(path):
		glb_path = path
		scroll.scroll_vertical = 0


func _show_model(path: String) -> bool:
	var mesh := JHRailGlbPropFactory.build(path)
	if mesh == null or not mesh.get_aabb().has_surface() or not mesh.get_aabb().is_finite():
		hint_label.show()
		hint_label.text = "模型无法读取或没有有效网格，未选用该文件。"
		return false
	hint_label.hide()
	hint_label.text = ""
	glb_value.text = path.get_file()
	model_preview.set_mesh(mesh)
	_update_bounds(scale_edit.text)
	model_size.show()
	return true


func _update_bounds(value: String) -> void:
	var factor := value.to_float()
	model_size.text = model_preview.dimensions(factor) if value.is_valid_float() and factor > 0 and is_finite(factor) else "请输入有效缩放比例。"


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
	var pid := plugin_id
	if name.is_empty():
		hint_label.show()
		hint_label.text = "名称不能为空。"
		return
	if dialog_mode == MODE_CREATE:
		var cat := "工具"
		if category_option.selected >= 0 and category_option.selected < CATEGORIES.size():
			cat = String(CATEGORIES[category_option.selected])
		pid = JHRailJhrPackage.compute_plugin_id(cat, name)
		if not JHRailJhrPackage.is_identity_id(pid):
			hint_label.show()
			hint_label.text = "ID 生成失败：需要「2 位类别码 + 8 位身份码」共 10 位。"
			return
	elif not _valid_id(pid):
		hint_label.show()
		hint_label.text = "ID 只能用 a-z、0-9、_ 和 -，且不能为空。"
		return
	if not glb_path.is_empty() and not FileAccess.file_exists(glb_path):
		hint_label.show()
		hint_label.text = "模型文件已移走，请重新选择。"
		return
	var scale_value := scale_edit.text.to_float()
	if not scale_edit.text.is_valid_float() or scale_value <= 0 or not is_finite(scale_value):
		hint_label.show()
		hint_label.text = "请输入大于零的模型缩放比例。"
		return
	var data := {
		"mode": dialog_mode, "key": edit_key, "dir": edit_dir, "managed": edit_is_managed,
		"id": pid, "name": name, "version": version_edit.text.strip_edges(),
		"author": author_edit.text.strip_edges(), "category": CATEGORIES[category_option.selected],
		"scenery_category": SCENERY_CATEGORIES[scenery_option.selected],
		"model_attributes": _selected_attributes(),
		"description": desc_edit.text.strip_edges(),
		"glb_path": glb_path, "cover_path": cover_path, "scale": scale_value,
	}
	submitted.emit(data)


func _on_cancel() -> void:
	wish.clear()
	hide()
	canceled.emit()
