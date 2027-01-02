extends Control
## 首页车辆图鉴：侧栏只操作展车，不修改当前任务/编组。
const Garage := preload("res://src/ui/garage_view.gd")
const INK := Color("f5f9fc")
const SOFT := Color("edf4fb")
const ACCENT := Color("fff0c6")
const GAP := 32.0

var view := Garage.new()
var sidebar: JHRailHomeWidgets.GlassPanel
var details: JHRailHomeWidgets.GlassPanel
var search := LineEdit.new()
var selected: VehicleSpec
var _home
var _glass: Dictionary
var _active: Dictionary
var _catalog: Array[VehicleSpec]
var _rows := {}
var _filters := {}
var _category := "全部"
var _count: Label
var _empty: Label
var _list_scroll := ScrollContainer.new()
var _toggle: JHRailHomeWidgets.GlassButton
var _filter_row: HBoxContainer
var _list: VBoxContainer
var _notice_serial := 0
var _coach_settings: JHRailHomeWidgets.GlassButton
var _specs := HBoxContainer.new()
var _caption: Label
var _notice: Label
var _clock: JHRailHomeWidgets.GlassButton
var banner_path := "user://garage_banners.cfg"
const BANNER_EXAMPLE := "人民至上  生命至上  安全第一    敬畏规章  执行标准  夯实基础"
var _banners := ConfigFile.new()
var _editor := ColorRect.new()
var _banner_input := LineEdit.new()
var _banner_status: Label
var _editing := -1
var _read_error := OK

func setup(home, catalog: Array[VehicleSpec]) -> void:
	_home = home
	_glass = home.LOOK_BTN.duplicate()
	_glass.tint = Color(0.08, 0.11, 0.13, 0.30)
	_active = home.LOOK_BTN_PRIMARY.duplicate()
	_active.tint = Color(0.84, 0.91, 0.98, 0.59)
	_active.border = 0.96
	_catalog = catalog
	name = "VehicleGallery"
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(view)
	_build_sidebar()
	_build_controls()
	_build_details()
	_build_banner_editor()
	view.clock_changed.connect(func(value: String): _clock.set_label_text(value))
	view.crane_clicked.connect(_edit_banner)
	view.parked_selected.connect(_select)
	view.setup(catalog)
	if home.main_ref != null and home.main_ref.mobile_render and OS.has_feature("jh_arm_asr"):
		var driving := get_viewport()
		view.apply_mobile_quality(driving, home.main_ref.shadow_quality != "off", home.main_ref.quality_post_glow)
		if home.main_ref.shadow_quality == "high":
			view.hall.apply_mobile_high_shadows()
		view.present_on_main(driving)
	_read_banners()
	resized.connect(_layout)
	_layout()
	_filter()

func _text(value: String, points: int, color := INK, bold := false) -> Label:
	return _home._make_label(value, points, color, bold)

func _button(title: String, w: float, height: float, callback: Callable) -> JHRailHomeWidgets.GlassButton:
	var b: JHRailHomeWidgets.GlassButton = _home._make_glass_button(title, "", w, height, _glass, 15, 18, 10)
	b.pressed.connect(callback)
	return b

func _build_sidebar() -> void:
	# Keep the registry order intact for other vehicle pickers.
	_catalog = _catalog.duplicate()
	_catalog.sort_custom(_gallery_before)
	sidebar = _home._make_card(_home.LOOK_PANEL, 22, 22)
	sidebar.name = "VehicleListPanel"
	sidebar.mouse_filter = MOUSE_FILTER_STOP
	add_child(sidebar)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	sidebar.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var title := _text("车辆", 25, INK, true)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)
	_count = _text("", 14, SOFT)
	header.add_child(_count)

	search.name = "VehicleSearch"
	search.placeholder_text = "搜索车型、车号或用途"
	search.clear_button_enabled = true
	search.custom_minimum_size.y = 50
	search.add_theme_font_override("font", _home.fonts.ui)
	search.add_theme_font_size_override("font_size", 18)
	search.add_theme_color_override("font_color", INK)
	search.add_theme_color_override("font_placeholder_color", SOFT)
	for state in ["normal", "focus"]:
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(14)
		style.set_border_width_all(1)
		style.bg_color = Color("10203242") if state == "normal" else Color.TRANSPARENT
		style.border_color = Color("a5bdd260") if state == "normal" else ACCENT
		style.content_margin_left = 16
		style.content_margin_right = 14
		search.add_theme_stylebox_override(state, style)
	search.text_changed.connect(func(_value: String): _filter())
	search.text_submitted.connect(func(_value: String): search.release_focus())
	column.add_child(search)

	_filter_row = HBoxContainer.new()
	_filter_row.add_theme_constant_override("separation", 8)
	column.add_child(_filter_row)
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	column.add_child(_list_scroll)
	_list = VBoxContainer.new()
	_list.name = "VehicleList"
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 10)
	_list_scroll.add_child(_list)
	_empty = _text("暂无匹配车辆", 15, SOFT)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.custom_minimum_size.y = 74
	_list.add_child(_empty)
	# 分类页签按图鉴里真实存在的车种生成，避免留下点了永远空白的「客车 / 货车」页签。
	_rebuild_catalog_rows()
	var clear := _button("清除筛选", 120, 44, _clear_filters)
	clear.name = "ClearFilters"
	column.add_child(clear)

## 重建分类页签与车辆行；热刷新重扫插件后按新清单重建，旧按钮全部释放。
func _rebuild_catalog_rows() -> void:
	_catalog.sort_custom(_gallery_before)
	for child in _filter_row.get_children():
		_filter_row.remove_child(child)
		child.queue_free()
	_filters.clear()
	var kinds := ["全部"]
	for spec in _catalog:
		var kind := _kind(spec)
		if kind not in kinds:
			kinds.append(kind)
	if _category not in kinds:
		_category = "全部"
	for category in kinds:
		var b := _button(category, 0, 44, _on_category.bind(category))
		b.name = "Filter_" + category
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		_filter_row.add_child(b)
		_filters[category] = b
	_rows.clear()
	for child in _list.get_children():
		if child == _empty:
			continue
		_list.remove_child(child)
		child.queue_free()
	for spec in _catalog:
		var row := _button(_title(spec), 0, 76, _select.bind(spec))
		row.name = "VehicleRow_" + spec.id.validate_node_name()
		row.icon_view.visible = true
		row.icon_view.set_icon("train", 24, INK)
		row.label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.label.size_flags_horizontal = SIZE_EXPAND_FILL
		row.label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.label.add_theme_font_size_override("font_size", 18)
		row.row.add_theme_constant_override("separation", 12)
		# 行尾显示国家/地区代码（manifest 的 units.region，例如 CN / US），不再显示车长。
		# 右侧留出明显内边距，短代码不至于贴到玻璃边框上。
		row.row.add_child(_text(spec.region, 12, SOFT))
		row.content.add_theme_constant_override("margin_right", 26)
		row.tooltip_text = _title(spec) + "  ·  " + spec.cargo
		_list.add_child(row)
		_rows[spec] = row
	# 空状态提示永远排在最后一行。
	_list.move_child(_empty, _list.get_child_count() - 1)

func _build_controls() -> void:
	var bar := HBoxContainer.new()
	bar.set_anchors_preset(PRESET_TOP_RIGHT)
	bar.grow_horizontal = GROW_DIRECTION_BEGIN
	bar.offset_right = -GAP
	bar.offset_left = -GAP
	bar.offset_top = GAP
	bar.add_theme_constant_override("separation", 10)
	add_child(bar)
	_clock = _button("", 170, 48, view.toggle_time)
	_clock.name = "GarageClock"
	_clock.tooltip_text = "G  切换正常时间 / 1200 倍快进"
	bar.add_child(_clock)
	_coach_settings = _button("单车配置", 116, 48, _edit_coach)
	_coach_settings.name = "YZ22Options"
	_coach_settings.visible = false
	bar.add_child(_coach_settings)
	_toggle = _button("收起面板", 116, 48, _toggle_panel)
	_toggle.name = "TogglePanel"
	bar.add_child(_toggle)
	var reset := _button("视角复位", 116, 48, view.reset_view)
	reset.name = "ResetView"
	bar.add_child(reset)
	var back := _button("返回首页", 116, 48, _home._on_back_home_pressed)
	back.name = "PageBackHome"
	bar.add_child(back)
	_notice = _text("", 18, INK, true)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_notice)

func _edit_coach() -> void:
	if selected == null or selected.id != "yz22" or has_node("CoachOptions"): return
	var settings := preload("res://assets/yz22_rebuilt/settings.gd")
	var current := selected
	settings.show_on(self, current.raw.get("coach_options",settings.saved()), func(data:Dictionary):
		var cfg := ConfigFile.new()
		cfg.set_value("garage","car",data)
		if cfg.save("user://yz22.cfg") != OK:
			_notice.text = "车辆配置保存失败"
			return
		current.raw["coach_options"] = data.duplicate(true)
		current.display_name = "22型客车 %s %d" % ["YZ22B" if data.ac else "YZ22",data.serial]
		_rows[current].set_label_text(current.display_name)
		selected = null
		_select(current)
	)

func _input(event: InputEvent) -> void:
	if has_node("CoachOptions"):
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			get_node("CoachOptions").queue_free()
			get_viewport().set_input_as_handled()
		return
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		if _editor.visible:
			_close_editor()
		elif view.free_view:
			view.exit_free()
		else:
			return
	elif event.keycode == KEY_G and not _editor.visible and not search.has_focus() and not event.is_command_or_control_pressed():
		view.toggle_time()
	elif event.keycode == KEY_Q and not _editor.visible and not has_node("CoachOptions") \
			and not search.has_focus() and not event.is_command_or_control_pressed():
		_reload_all()
	else:
		return
	get_viewport().set_input_as_handled()

## 开发者热刷新（Q）：重扫 plugins/vehicles 与 user://plugins，重建展车和两侧工位。
## 保留当前选中的车型、镜头角度与缩放；工作区里已保存的插件改动会一并读入。
func _reload_all() -> void:
	if _editor.visible or has_node("CoachOptions"):
		return
	search.release_focus()
	var keep_id := String(selected.id) if selected != null else ""
	_catalog = VehicleRegistry.catalog()
	view.refresh_catalog(_catalog)
	selected = null
	_rebuild_catalog_rows()
	var keep: VehicleSpec = null
	for spec in _catalog:
		if String(spec.id) == keep_id:
			keep = spec
			break
	_filter()
	if keep != null and keep != selected:
		_select(keep)
	if _notice.text == "":
		_notice_flash("已重新加载 %d 款车辆" % _catalog.size())

## 提示短暂显示后自动清空，不盖住后续的加载失败提示。
func _notice_flash(text: String) -> void:
	_notice_serial += 1
	var serial := _notice_serial
	_notice.text = text
	await get_tree().create_timer(1.8).timeout
	if is_instance_valid(self) and serial == _notice_serial:
		_notice.text = ""

func _read_banners() -> void:
	_banners.clear()
	_read_error = OK
	if not FileAccess.file_exists(banner_path):
		return
	_read_error = _banners.load(banner_path)
	if _read_error != OK:
		return
	for i in Garage.Hall.CRANE_Z.size():
		view.hall.set_banner(i, _saved_banner(i), _home.fonts.bold)

func _saved_banner(index: int) -> String:
	return str(_banners.get_value("cranes", str(index), ""))

func _build_banner_editor() -> void:
	_editor.name = "BannerEditor"
	_editor.color = Color("07111fa8")
	_editor.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_editor.hide()
	add_child(_editor)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_editor.add_child(center)
	var panel = _home._make_card(_home.LOOK_PANEL, 30, 26)
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 660
	column.add_theme_constant_override("separation", 18)
	panel.add_child(column)
	column.add_child(_text("横幅", 23, INK, true))
	_banner_input.name = "BannerText"
	_banner_input.max_length = 48
	_banner_input.clear_button_enabled = true
	_banner_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_input.custom_minimum_size.y = 68
	_banner_input.add_theme_font_override("font", _home.fonts.bold)
	_banner_input.add_theme_font_size_override("font_size", 20)
	_banner_input.add_theme_color_override("font_color", Color("fff5db"))
	_banner_input.add_theme_color_override("caret_color", Color.WHITE)
	_banner_input.placeholder_text = "输入横幅文字"
	var fabric := StyleBoxFlat.new()
	fabric.bg_color = Color("ad1627")
	fabric.set_corner_radius_all(6)
	fabric.content_margin_left = 14
	fabric.content_margin_right = 14
	_banner_input.add_theme_stylebox_override("normal", fabric)
	_banner_input.text_submitted.connect(func(_value: String): _save_banner())
	column.add_child(_banner_input)
	_banner_status = _text("", 14, SOFT)
	_banner_status.hide()
	column.add_child(_banner_status)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	column.add_child(actions)
	actions.add_child(_button("清空文字", 122, 46, _banner_input.clear))
	actions.add_spacer(false)
	actions.add_child(_button("取消", 104, 46, _close_editor))
	var save := _button("保存横幅", 132, 46, _save_banner)
	save.name = "SaveBanner"
	_highlight(save, true)
	actions.add_child(save)

func _edit_banner(index: int) -> void:
	_editing = index
	view.input_blocked = true
	view.rig.free_glide_active = false
	_banner_status.hide()
	_banner_input.text = _saved_banner(index)
	if _banner_input.text.is_empty():
		_banner_input.text = BANNER_EXAMPLE
	_editor.show()
	_banner_input.grab_focus()
	_banner_input.select_all()

func _close_editor() -> void:
	_banner_input.release_focus()
	_editor.hide()
	view.input_blocked = false
	_editing = -1

func _save_banner() -> void:
	if _editing < 0:
		return
	if _read_error != OK:
		_banner_status.show()
		_banner_status.text = "无法读取横幅配置，未覆盖原文件。"
		return
	var message := _banner_input.text.strip_edges()
	var old := _saved_banner(_editing)
	_banners.set_value("cranes", str(_editing), message)
	var error := _banners.save(banner_path)
	if error != OK:
		_banners.set_value("cranes", str(_editing), old)
		_banner_status.show()
		_banner_status.text = "横幅未保存：" + error_string(error)
		return
	view.hall.set_banner(_editing, message, _home.fonts.bold)
	view._redraw()
	_close_editor()

func _build_details() -> void:
	details = _home._make_card(_home.LOOK_PANEL, 24, 16)
	details.name = "VehicleInfo"
	add_child(details)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	details.add_child(v)
	_caption = _text("", 18, INK, true)
	_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(_caption)
	_specs.add_theme_constant_override("separation", 18)
	v.add_child(_specs)

func _layout() -> void:
	var w := clampf(size.x * 0.265, 392, 470)
	sidebar.position = Vector2(GAP, GAP)
	sidebar.size = Vector2(w, size.y - GAP * 2)
	var left := w + GAP * 2 if sidebar.visible else GAP
	var width := size.x - left - GAP
	details.position = Vector2(left, size.y - GAP - 138)
	details.size = Vector2(width, 138)
	_notice.position = Vector2(left, size.y * 0.41)
	_notice.size.x = width
	view.set_inset(left - GAP, 112 if sidebar.visible else 0)

func _toggle_panel() -> void:
	search.release_focus()
	sidebar.visible = not sidebar.visible
	details.visible = sidebar.visible and selected != null
	_toggle.set_label_text("收起面板" if sidebar.visible else "展开面板")
	_layout()

func _on_category(category: String) -> void:
	_category = category
	_filter()

func _clear_filters() -> void:
	search.text = ""
	_on_category("全部")

func _title(spec: VehicleSpec) -> String:
	# 韶山一型按「韶山一型电力机车 SS1 车号」书写，其余车辆用自己的显示名。
	return JHCatalog.vehicle_label_for(spec)

func _kind(spec: VehicleSpec) -> String:
	if spec is PoweredVehicle:
		return "机车"
	match spec.raw.get("vehicle_class", ""):
		"passenger": return "客车"
		"freight": return "货车"
	if spec.manifest_id == "passenger" or "客车" in spec.cargo or "客车" in spec.display_name:
		return "客车"
	return "货车"

func _highlight(button: JHRailHomeWidgets.GlassButton, active: bool) -> void:
	button.glass.apply_look(_active if active else _glass)
	button.set_active(active)
	var ink := Color("132b3a") if active else INK
	button.label.add_theme_color_override("font_color", ink)
	button.label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT if active else Color("08111bcd"))
	if button.icon_view.visible:
		button.icon_view.set_icon("train", 24, ink)
		var length_label := button.row.get_child(-1) as Label
		length_label.add_theme_color_override("font_color", ink)
		length_label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT if active else Color("08111bcd"))

func _filter() -> void:
	for key in _filters:
		_highlight(_filters[key], key == _category)
	var query := search.text.strip_edges().to_lower()
	var matches: Array[VehicleSpec] = []
	for spec in _catalog:
		var kind := _kind(spec)
		var terms := " ".join([_title(spec), spec.model_name, spec.id, kind, spec.cargo]).to_lower()
		var hit := (_category == "全部" or _category == kind) and (query.is_empty() or terms.contains(query))
		_rows[spec].visible = hit
		if hit:
			matches.append(spec)
	_count.text = "%d / %d 款" % [matches.size(), _catalog.size()]
	_empty.visible = matches.is_empty()
	_list_scroll.scroll_vertical = 0
	if selected not in matches:
		_select(null if matches.is_empty() else matches[0])

func _select(spec: VehicleSpec) -> void:
	if spec == selected and spec != null:
		return
	selected = spec
	_coach_settings.visible = spec != null and spec.id == "yz22"
	for key in _rows:
		_highlight(_rows[key], spec == key)
	var loaded := view.present(spec)
	_notice.text = "该车辆的模型不可用" if not loaded and spec != null else ""
	details.visible = sidebar.visible and spec != null
	for child in _specs.get_children():
		_specs.remove_child(child)
		child.queue_free()
	if spec == null:
		return
	_caption.text = _title(spec) + ("    ·    " + spec.cargo if spec.cargo != "" and spec.cargo not in _title(spec) else "")
	_caption.tooltip_text = JHCatalog.VEHICLE.summary if spec.id == JHCatalog.VEHICLE.id else spec.summary
	_stat("整备质量" if spec is PoweredVehicle else "自重", "%s t" % (spec.mass_kg / 1000.0))
	_stat("车长", "%.1f m" % spec.length_m)
	_stat("构造限速", "%.0f %s" % [spec.max_speed_display_value(), spec.speed_unit])
	if spec is PoweredVehicle:
		_stat("恒功率", "%.0f kW" % (spec.power_w / 1000.0))
		_stat("最大牵引力", "%.0f kN" % (spec.max_traction_n / 1000.0))
	elif spec is TrailerVehicle and spec.payload_kg > 0.0:
		_stat("载重", "%.0f t" % (spec.payload_kg / 1000.0))

func _stat(label: String, value: String) -> void:
	var block := VBoxContainer.new()
	block.size_flags_horizontal = SIZE_EXPAND_FILL
	block.add_child(_text(label, 12, SOFT))
	block.add_child(_text(value, 18, INK, true))
	_specs.add_child(block)

static func _gallery_before(a: VehicleSpec, b: VehicleSpec) -> bool:
	var order := a.model_name.naturalnocasecmp_to(b.model_name)
	return order < 0 if order != 0 else a.id < b.id
