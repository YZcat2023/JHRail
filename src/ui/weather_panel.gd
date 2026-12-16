class_name WeatherPanel
extends PanelContainer
## 环境手动调节面板（K 键开关）：时刻滑杆 + 季节 + 雾 / 风 / 霜 / 雨 / 雪 + 积雪厚度档位（小 / 中 / 大）。
## 时刻滑杆直接写入 WeatherModel.time_hours（0–24 时），拖动期间暂缓时间流逝、松手恢复。
## 拖动环境滑杆即覆盖 WeatherModel 的对应 *_manual 值（<0 表示跟随自动天气预设）；「恢复自动」立刻交还预设。
## 外观沿用写实操作台：枪灰拉丝钢面板、黄铜压边/铆钉、工业黑体与触屏热区。

signal changed

var _seasons: Array[Button] = []
const ROWS := [
	{"key": "fog", "name": "雾", "hint": "0% 无雾 · 60% 对应雾天预设 · 100% 浓雾，恢复自动后跟随天气"},
	{"key": "wind", "name": "风", "hint": "风速强度：影响雨丝斜度、雪花漂移与云层流速"},
	{"key": "frost", "name": "霜", "hint": "结霜程度：地表与轨面泛白，钢轨黏着下降"},
	{"key": "rain", "name": "雨", "hint": "雨强：驱动雨丝、落地水花与反弹、涟漪、车顶溅水、檐口滴水、挡风玻璃雨滴"},
	{"key": "snow", "name": "雪", "hint": "雪量：驱动雪花与积雪；大雪会压制液态水花"},
]

var model: WeatherModel
var theme_ref: JHRailMillenniumTheme
var _building := false
var time_slider: HSlider
var _time_value_label: Label
var _time_dragging := false
var _time_scale_before_drag := 0.0
var _sliders: Dictionary = {}
var _value_labels: Dictionary = {}
var _auto_buttons: Dictionary = {}
var _sub: Label
var _kicker: Label
var _title: Label
var _cards: Array = []
var _name_labels: Array = []
var _hint_labels: Array = []
var _reset_btn: Button
var _close_btn: Button
var _thickness_card: PanelContainer
var _thickness_label: Label
var _thickness_hint: Label
var _thickness_buttons: Array[Button] = []
var _thickness_group: ButtonGroup

func _init() -> void:
	theme_ref = JHRailMillenniumTheme.new()

func setup(p_model: WeatherModel) -> void:
	model = p_model
	_build()
	refresh()

func set_theme_ref(t: JHRailMillenniumTheme) -> void:
	if t == null:
		return
	theme_ref = t
	_apply_theme()
	queue_redraw()
	if visible:
		refresh()

func _draw() -> void:
	if theme_ref != null:
		theme_ref.draw_panel_surface(self, Rect2(Vector2.ZERO, size), "weather")

func _build() -> void:
	name = "WeatherPanel"
	add_theme_stylebox_override("panel", theme_ref.panel_style("weather"))
	set_anchors_preset(Control.PRESET_LEFT_WIDE)
	offset_left = 12
	offset_right = 554
	offset_top = 12
	offset_bottom = -12
	mouse_filter = Control.MOUSE_FILTER_STOP
	_cards.clear()
	_name_labels.clear()
	_hint_labels.clear()
	_sliders.clear()
	_value_labels.clear()
	_auto_buttons.clear()

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 22)
	m.add_theme_constant_override("margin_right", 22)
	m.add_theme_constant_override("margin_top", 18)
	m.add_theme_constant_override("margin_bottom", 18)
	add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 9)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m.add_child(scroll)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)

	_kicker = Label.new()
	_kicker.text = "ENVIRONMENT CONSOLE / 04"
	v.add_child(_kicker)
	_title = Label.new()
	_title.text = "环境调节 · 季节与天气"
	v.add_child(_title)
	_sub = Label.new()
	_sub.text = "四季正午日光浅黄，夏秋更强。拖动滑杆预览，按 K 收起。"
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_sub)
	var seasons := HBoxContainer.new()
	v.add_child(seasons)
	var group := ButtonGroup.new()
	for i in 4:
		var b := Button.new()
		b.text = ["春季", "夏季", "秋季", "冬季"][i]
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 40
		b.pressed.connect(func() -> void:
			model.season = i as WeatherModel.Season
			changed.emit())
		seasons.add_child(b)
		_seasons.append(b)

	# 时刻：0–24 时（按分钟步进），直接驱动昼夜光照与太阳高度。
	var time_card := PanelContainer.new()
	time_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_card.add_theme_stylebox_override("panel", theme_ref.panel_style("weather_row"))
	var time_cv := VBoxContainer.new()
	time_cv.add_theme_constant_override("separation", 4)
	time_card.add_child(time_cv)
	var time_top := HBoxContainer.new()
	time_top.add_theme_constant_override("separation", 10)
	time_cv.add_child(time_top)
	var time_name := Label.new()
	time_name.text = "时刻"
	time_name.custom_minimum_size = Vector2(32, 0)
	time_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	time_top.add_child(time_name)
	time_slider = HSlider.new()
	time_slider.min_value = 0.0
	time_slider.max_value = 1440.0
	time_slider.step = 1.0
	time_slider.value = round(fposmod(model.time_hours if model != null else 10.0, 24.0) * 60.0)
	time_slider.custom_minimum_size = Vector2(0.0, 52.0)
	time_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	time_top.add_child(time_slider)
	_time_value_label = Label.new()
	_time_value_label.text = "10:30"
	_time_value_label.custom_minimum_size = Vector2(96, 0)
	_time_value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_time_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_top.add_child(_time_value_label)
	# 与下方各行的「自动」按钮列对齐，保持右侧数值列齐整。
	var time_spacer := Control.new()
	time_spacer.custom_minimum_size = Vector2(104, 0)
	time_top.add_child(time_spacer)
	var time_hint := Label.new()
	time_hint.text = "当前时刻：拖动改变 00:00–24:00；阳光、天空、环境明暗与夜间观感立即随之变化"
	time_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	time_cv.add_child(time_hint)
	time_slider.value_changed.connect(_on_time_slider)
	time_slider.drag_started.connect(_on_time_drag_started)
	time_slider.drag_ended.connect(_on_time_drag_ended)
	_sliders["time"] = time_slider
	_value_labels["time"] = _time_value_label
	_cards.append(time_card)
	_name_labels.append(time_name)
	_hint_labels.append(time_hint)
	v.add_child(time_card)

	for row in ROWS:
		var rd: Dictionary = row
		var key := String(rd["key"])
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", theme_ref.panel_style("weather_row"))
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 4)
		card.add_child(cv)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 10)
		cv.add_child(top)
		var name_label := Label.new()
		name_label.text = String(rd["name"])
		name_label.custom_minimum_size = Vector2(32, 0)
		name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(name_label)
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 100.0
		slider.step = 1.0
		slider.value = 0.0
		slider.custom_minimum_size = Vector2(0.0, 52.0)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(slider)
		var vl := Label.new()
		vl.text = "0%"
		vl.custom_minimum_size = Vector2(96, 0)
		vl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		top.add_child(vl)
		var btn := Button.new()
		btn.text = "自动中"
		btn.custom_minimum_size = Vector2(104, 52)
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		top.add_child(btn)
		var hint := Label.new()
		hint.text = String(rd["hint"])
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cv.add_child(hint)
		slider.value_changed.connect(func(val: float) -> void: _on_slider(key, val))
		btn.pressed.connect(func() -> void: _on_auto(key))
		_sliders[key] = slider
		_value_labels[key] = vl
		_auto_buttons[key] = btn
		_cards.append(card)
		_name_labels.append(name_label)
		_hint_labels.append(hint)
		v.add_child(card)

	# 积雪厚度：小 / 中 / 大。只驱动全局雪层参数，不改任何源模型。
	_thickness_buttons.clear()
	_thickness_group = ButtonGroup.new()
	_thickness_card = PanelContainer.new()
	_thickness_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_thickness_card.add_theme_stylebox_override("panel", theme_ref.panel_style("weather_row"))
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 4)
	_thickness_card.add_child(tv)
	var tt := HBoxContainer.new()
	tt.add_theme_constant_override("separation", 10)
	tv.add_child(tt)
	_thickness_label = Label.new()
	_thickness_label.text = "积雪厚度"
	_thickness_label.custom_minimum_size = Vector2(84, 0)
	_thickness_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tt.add_child(_thickness_label)
	var tnames := ["小 5cm", "中 13cm", "大 26cm"]
	for i in tnames.size():
		var tb := Button.new()
		tb.text = String(tnames[i])
		tb.toggle_mode = true
		tb.button_group = _thickness_group
		tb.custom_minimum_size = Vector2(0, 52)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tb.pressed.connect(func() -> void: _on_thickness(i))
		tt.add_child(tb)
		_thickness_buttons.append(tb)
	_thickness_hint = Label.new()
	_thickness_hint.text = "薄雪只在低洼/漂移带连片，厚雪填平浅沟并抬高雪面；不修改地形或建筑模型本身。"
	_thickness_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tv.add_child(_thickness_hint)
	_cards.append(_thickness_card)
	_name_labels.append(_thickness_label)
	_hint_labels.append(_thickness_hint)
	v.add_child(_thickness_card)

	var row_b := HBoxContainer.new()
	row_b.add_theme_constant_override("separation", 10)
	v.add_child(row_b)
	_reset_btn = Button.new()
	_reset_btn.text = "全部恢复自动"
	_reset_btn.custom_minimum_size = Vector2(164, 52)
	_reset_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_reset_btn.pressed.connect(reset_all)
	row_b.add_child(_reset_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_b.add_child(spacer)
	_close_btn = Button.new()
	_close_btn.text = "关闭 (K)"
	_close_btn.custom_minimum_size = Vector2(124, 52)
	_close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_close_btn.pressed.connect(func() -> void: set_panel_visible(false))
	row_b.add_child(_close_btn)
	_apply_theme()

func _apply_theme() -> void:
	if theme_ref == null:
		return
	var t := theme_ref
	add_theme_stylebox_override("panel", t.panel_style("weather"))
	if _kicker != null:
		_kicker.add_theme_font_override("font", t.font("mono"))
		_kicker.add_theme_font_size_override("font_size", 10)
		_kicker.add_theme_color_override("font_color", t.with_alpha("cyan", 0.86))
	if _title != null:
		_title.add_theme_font_override("font", t.font("display"))
		_title.add_theme_font_size_override("font_size", 23)
		_title.add_theme_color_override("font_color", t.color("text_on_dark"))
	if _sub != null:
		_sub.add_theme_font_override("font", t.font("body"))
		_sub.add_theme_font_size_override("font_size", 12)
		_sub.add_theme_color_override("font_color", t.color("text_on_dark_muted"))
	for card in _cards:
		if is_instance_valid(card):
			(card as Control).add_theme_stylebox_override("panel", t.panel_style("weather_row"))
	for nl in _name_labels:
		if is_instance_valid(nl):
			(nl as Label).add_theme_font_override("font", t.font("display"))
			(nl as Label).add_theme_font_size_override("font_size", 17)
			(nl as Label).add_theme_color_override("font_color", t.color("gold"))
	for hl in _hint_labels:
		if is_instance_valid(hl):
			(hl as Label).add_theme_font_override("font", t.font("body"))
			(hl as Label).add_theme_font_size_override("font_size", 11)
			(hl as Label).add_theme_color_override("font_color", t.color("text_on_dark_muted"))
	for key in _sliders.keys():
		var slider: HSlider = _sliders[key]
		if not is_instance_valid(slider):
			continue
		slider.add_theme_icon_override("grabber", t.slider_grabber_texture(false))
		slider.add_theme_icon_override("grabber_highlight", t.slider_grabber_texture(false))
		slider.add_theme_icon_override("grabber_disabled", t.slider_grabber_texture(true))
		var track := StyleBoxFlat.new()
		track.bg_color = t.color("steel_dark")
		track.set_corner_radius_all(2)
		track.set_border_width_all(1)
		track.border_color = t.color("line_soft")
		track.content_margin_top = 6.0
		track.content_margin_bottom = 6.0
		var fill: StyleBoxFlat = track.duplicate()
		fill.bg_color = t.color("brass_dark")
		fill.border_color = t.color("brass")
		slider.add_theme_stylebox_override("slider", track)
		slider.add_theme_stylebox_override("grabber_area", fill)
		slider.add_theme_stylebox_override("grabber_area_highlight", fill)
		slider.add_theme_stylebox_override("grabber_area_disabled", track)
		var vl: Label = _value_labels.get(key)
		if is_instance_valid(vl):
			vl.add_theme_font_override("font", t.font("mono"))
			vl.add_theme_font_size_override("font_size", 14)
		var btn: Button = _auto_buttons.get(key)
		if is_instance_valid(btn):
			_apply_button_theme(btn, t, 13)
	for b in _seasons:
		_apply_button_theme(b, t, 15)
	for tb in _thickness_buttons:
		if is_instance_valid(tb):
			_apply_button_theme(tb, t, 13)
	if _reset_btn != null:
		_apply_button_theme(_reset_btn, t, 14)
	if _close_btn != null:
		_apply_button_theme(_close_btn, t, 14)

func _apply_button_theme(btn: Button, t: JHRailMillenniumTheme, font_size: int) -> void:
	btn.add_theme_font_override("font", t.font("body"))
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_stylebox_override("normal", t.button_style("touch", "normal"))
	btn.add_theme_stylebox_override("hover", t.button_style("touch", "hover"))
	btn.add_theme_stylebox_override("pressed", t.button_style("touch", "pressed"))
	btn.add_theme_stylebox_override("disabled", t.button_style("touch", "disabled"))
	btn.add_theme_stylebox_override("focus", t.button_style("touch", "focus"))
	btn.add_theme_color_override("font_color", t.button_font_color("touch", "normal"))
	btn.add_theme_color_override("font_hover_color", t.button_font_color("touch", "hover"))
	btn.add_theme_color_override("font_pressed_color", t.button_font_color("touch", "pressed"))
	btn.add_theme_color_override("font_focus_color", t.button_font_color("touch", "normal"))
	btn.add_theme_color_override("font_disabled_color", t.button_font_color("touch", "disabled"))

func refresh() -> void:
	if model == null or not visible:
		return
	_building = true
	var snap := model.snapshot()
	for i in _seasons.size():
		_seasons[i].set_pressed_no_signal(i == model.season)
	# 拖动期间不回写滑杆，避免自动流逝的模型时间把抓柄从指针下拽走。
	if time_slider != null and not _time_dragging:
		var minute_of_day := int(round(fposmod(model.time_hours, 24.0) * 60.0)) % 1440
		time_slider.set_value_no_signal(float(minute_of_day))
		_time_value_label.text = "%02d:%02d" % [minute_of_day / 60, minute_of_day % 60]
		if theme_ref != null:
			_time_value_label.add_theme_color_override("font_color", theme_ref.color("dial_digit"))
		else:
			_time_value_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.45))
	for row in ROWS:
		var key := String((row as Dictionary)["key"])
		var slider: HSlider = _sliders.get(key)
		var vl: Label = _value_labels.get(key)
		var btn: Button = _auto_buttons.get(key)
		if slider == null:
			continue
		var manual := model.manual_value(key) >= 0.0
		var cur: float = float(snap.get(key, 0.0))
		if key == "fog":
			cur = model.fog_manual if manual else cur / WeatherModel.FOG_MAX
		var pct := int(round(clampf(cur, 0.0, 1.0) * 100.0))
		slider.set_value_no_signal(float(pct))
		vl.text = ("%d%%  手动" % pct) if manual else ("%d%%  自动" % pct)
		if theme_ref != null:
			vl.add_theme_color_override("font_color", theme_ref.color("dial_digit") if manual else theme_ref.color("text_on_dark_muted"))
		else:
			vl.add_theme_color_override("font_color", Color(1.0, 0.82, 0.45) if manual else Color(0.78, 0.84, 0.92))
		btn.text = "恢复自动" if manual else "自动中"
		btn.disabled = not manual
	var level := clampi(int(snap.get("snow_thickness_level", 1)), 0, 2)
	for i in _thickness_buttons.size():
		if is_instance_valid(_thickness_buttons[i]):
			_thickness_buttons[i].set_pressed_no_signal(i == level)
	_building = false

func _on_slider(key: String, val: float) -> void:
	if _building or model == null:
		return
	model.set_manual(key, val / 100.0)
	refresh()
	changed.emit()

func _on_time_slider(val: float) -> void:
	if _building or model == null:
		return
	model.set_time(val / 60.0)
	var minute_of_day := int(round(val)) % 1440
	_time_value_label.text = "%02d:%02d" % [minute_of_day / 60, minute_of_day % 60]
	changed.emit()

func _on_time_drag_started() -> void:
	if model == null:
		return
	_time_dragging = true
	_time_scale_before_drag = model.time_scale
	model.time_scale = 0.0

func _on_time_drag_ended(_value_changed: bool) -> void:
	if not _time_dragging or model == null:
		return
	_time_dragging = false
	model.time_scale = _time_scale_before_drag

func _on_thickness(level: int) -> void:
	if _building or model == null:
		return
	model.set_snow_thickness_level(level)
	refresh()
	changed.emit()

func _on_auto(key: String) -> void:
	if model == null:
		return
	model.set_manual(key, -1.0)
	refresh()
	changed.emit()

func reset_all() -> void:
	if model == null:
		return
	model.clear_manual()
	refresh()
	changed.emit()

func set_panel_visible(v: bool) -> void:
	visible = v
	if not v and _time_dragging and model != null:
		_time_dragging = false
		model.time_scale = _time_scale_before_drag
	if v:
		refresh()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
