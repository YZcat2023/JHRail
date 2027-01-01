extends VBoxContainer

const Modal := preload("app_modal.gd")
const Edits := preload("res://src/train/vehicle_edits.gd")
const Thumbnail := preload("vehicle_thumbnail.gd")
const CAPTIONS := ["显示名称", "型号", "用途 / 车种", "简介", "车长（米）", "限速（km/h）"]
var modal: JHRailAppModal
var spec: VehicleSpec
var inputs := {}
var preview := preload("model_preview_3d.gd").new()
var bounds_label := Modal.label("", 12, Modal.COL_TEXT, false, false, true)
var thumbnail := TextureRect.new()
var status: Label
var replace: Button
var reset: Button
var save_button: Button
var draft := {}
var restore := false


static func open(host: Control, vehicle: VehicleSpec, thumb: Texture2D, on_save: Callable) -> void:
	var dialog := Modal.open(host, "编辑车辆", minf(640, host.size.x - 20))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = clampf(host.size.y - 200, 100, 426)
	dialog.body.add_child(scroll)
	var form := new()
	form.modal = dialog
	form.spec = vehicle
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 8)
	scroll.add_child(form)
	form._build(thumb, on_save)


func _build(thumb: Texture2D, on_save: Callable) -> void:
	var model_row := HBoxContainer.new()
	model_row.add_theme_constant_override("separation", 12)
	add_child(model_row)
	preview.custom_minimum_size = Vector2(180, 116)
	preview.size_flags_horizontal = SIZE_EXPAND_FILL
	model_row.add_child(preview)
	thumbnail.custom_minimum_size = Vector2(180, 116)
	thumbnail.size_flags_horizontal = SIZE_EXPAND_FILL
	thumbnail.texture = thumb
	thumbnail.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumbnail.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	model_row.add_child(thumbnail)
	add_child(bounds_label)
	bounds_label.hide()
	if spec.model_path.get_extension().to_lower() in ["glb", "gltf"]:
		var mesh := JHRailGlbPropFactory.build(spec.model_path)
		if mesh != null:
			preview.set_mesh(mesh)
			thumbnail.hide()
			bounds_label.text = preview.dimensions()
			bounds_label.show()
	var buttons := VBoxContainer.new()
	buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	model_row.add_child(buttons)
	replace = Modal.button("替换 3D 模型", "", 0, 40)
	replace.name = "ReplaceModel"
	replace.pressed.connect(_pick)
	buttons.add_child(replace)
	reset = Modal.button("恢复原模型", "", 0, 40)
	reset.name = "RestoreModel"
	reset.visible = Edits.replaced(spec)
	reset.pressed.connect(func():
		restore = true
		draft.clear()
		preview.clear_model()
		bounds_label.hide()
		reset.hide()
		status.text = "保存后恢复插件原模型。")
	buttons.add_child(reset)
	for i in Edits.FIELDS.size():
		var field: String = Edits.FIELDS[i]
		var row := HBoxContainer.new()
		add_child(row)
		var caption := Modal.label(CAPTIONS[i], 13, Modal.COL_TEXT)
		caption.custom_minimum_size.x = 112
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(caption)
		var value := str(spec.max_speed_kmh()) if field == "max_speed_kmh" else str(spec.get(field))
		var edit := Modal.line_edit("", value, 0, 0)
		edit.name = field
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(edit)
		inputs[field] = edit
	add_child(preload("plugin_wish.gd").new(func():
		return {"名称":inputs.display_name.text, "简介":inputs.summary.text, "范围":bounds_label.text}))
	status = modal.add_text("仅修改当前车辆，模型请使用内嵌贴图的 GLB。")
	var footer := modal.add_buttons([
		{"text":"取消", "callback":modal.close},
		{"text":"保存", "primary":true, "callback":_save.bind(on_save)}])
	save_button = footer.get_child(1)
	save_button.name = "SaveVehicle"


func _pick() -> void:
	Modal.pick_path(modal, "选择车辆 GLB 模型", "file", ["glb"], _load_preview)


func _load_preview(path: String) -> void:
	var bytes := FileAccess.get_file_as_bytes(path)
	var scene := Edits.decode(bytes)
	if scene == null:
		status.text = "未选用该文件。请选择含网格、资源内嵌的 GLB 2.0 模型。"
		return
	status.text = "正在生成预览…"
	for button in [replace, reset, save_button]:
		button.disabled = true
	var box := Edits.bounds(scene)
	thumbnail.hide()
	preview.set_model(scene, box)
	bounds_label.text = preview.dimensions()
	bounds_label.show()
	var image := await Thumbnail.render(modal.host_ref, scene.duplicate(), Vector2i(256, 160))
	if not is_inside_tree():
		return
	for button in [replace, reset, save_button]:
		button.disabled = false
	if image == null or image.is_empty():
		status.text = "无法生成预览，未替换模型。"
		return
	draft = {"bytes": bytes, "preview": image.save_png_to_buffer()}
	restore = false
	(get_parent() as ScrollContainer).scroll_vertical = 0
	reset.show()
	status.text = "已选：" + path.get_file()


func _save(on_save: Callable) -> void:
	var values := {}
	for key in inputs:
		var value := String(inputs[key].text).strip_edges()
		if key in ["model_name", "display_name"] and value.is_empty():
			status.text = "请填写显示名称和型号。"
			return
		if key in ["length_m", "max_speed_kmh"]:
			if not value.is_valid_float() or not is_finite(value.to_float()) or value.to_float() <= 0:
				status.text = "车长、限速必须是大于零的数字。"
				return
			var previous := spec.max_speed_kmh() if key == "max_speed_kmh" else spec.length_m
			if not is_equal_approx(previous, value.to_float()):
				values[key] = value.to_float()
		elif value != spec.get(key):
			values[key] = value
	var err := Edits.save(spec, values, draft, restore)
	if not err.is_empty():
		status.text = err
		return
	modal.close()
	on_save.call()
