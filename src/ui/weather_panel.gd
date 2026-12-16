class_name WeatherPanel
extends PanelContainer
## 环境手动调节面板（可改键开关）：时刻滑杆 + 季节 + 云量 / 温度 / 雾 / 风 / 霜 / 雨 / 雪 / 地面积水 + 积雪厚度拖动条。
## 外观与首页一致：圆角液态玻璃（JHRailHomeWidgets.GlassPanel / GlassButton / GlassLayer + home_glass.gdshader）。
## 时刻滑杆直接写入 WeatherModel.time_hours（0–24 时），拖动期间暂缓时间流逝、松手恢复。
## 拖动环境滑杆即覆盖 WeatherModel 的对应 *_manual 值（<0 表示跟随自动天气预设）；「恢复自动」立刻交还预设。

signal changed

const NAME_W := 56.0
const VALUE_W := 90.0
const AUTO_W := 70.0
const ROW_H := 34.0

const ROWS := [
	{"key": "fog", "name": "雾", "hint": "0% 无雾 · 60% 雾天 · 100% 浓雾，可与雨共存"},
	{"key": "cloud", "name": "云量", "hint": "天空云量覆盖；自动跟随天气，可手动覆盖"},
	{"key": "wind", "name": "风", "hint": "影响雨丝斜度、雪飘、云速与落叶刮起"},
	{"key": "frost", "name": "霜", "hint": "结霜程度；低于 0°C 时降水转为结霜"},
	{"key": "temp", "name": "温度", "hint": "-20–40°C；低于 0°C 不积水而结霜"},
	{"key": "rain", "name": "雨", "hint": "雨强：驱动雨丝、水花涟漪与车窗雨滴"},
	{"key": "snow", "name": "雪", "hint": "雪量：驱动雪花与积雪，大雪压制水花"},
	{"key": "standing_water", "name": "积水", "hint": "地面积水水位；低于 0°C 自动归零并结霜"},
]

var _seasons: Array[Button] = []
var model: WeatherModel
var theme_ref: JHRailMillenniumTheme
var _bound := false
var _fonts: JHRailHomeWidgets.Fonts
var _glass_bg: JHRailHomeWidgets.GlassLayer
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
var _toggle_key_name := "K"
var _thickness_card: JHRailHomeWidgets.GlassPanel
var _thickness_label: Label
var _thickness_value_label: Label
var _thickness_hint: Label
var thickness_slider: HSlider
var _thickness_marks: Array[Label] = []
var _grabber_tex: ImageTexture
var _grabber_hi_tex: ImageTexture
var _grabber_dis_tex: ImageTexture

func _init() -> void:
	theme_ref = JHRailMillenniumTheme.new()

func setup(p_model: WeatherModel) -> void:
	model = p_model
	_build()
	refresh()

func set_toggle_key_name(key_text: String) -> void:
	_toggle_key_name = key_text if key_text != "" else "K"
	if _sub != null:
		_sub.text = "四季正午日光浅黄，夏秋更强。拖动滑杆预览，按 %s 收起。" % _toggle_key_name
	if _close_btn != null:
		_sync_btn_text(_close_btn, "关闭 (%s)" % _toggle_key_name)

func set_theme_ref(t: JHRailMillenniumTheme) -> void:
	if t == null:
		return
	theme_ref = t
	if _bound:
		_apply_theme()
	if visible:
		refresh()

func _build() -> void:
	_bound = false
	name = "WeatherPanel"
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	set_anchors_preset(Control.PRESET_LEFT_WIDE)
	offset_left = 12
	offset_right = 772
	offset_top = 12
	offset_bottom = -12
	mouse_filter = Control.MOUSE_FILTER_STOP
	_cards.clear()
	_name_labels.clear()
	_hint_labels.clear()
	_sliders.clear()
	_value_labels.clear()
	_auto_buttons.clear()
	_seasons.clear()
	_thickness_marks.clear()
	for ch in get_children():
		ch.queue_free()

	_fonts = JHRailHomeWidgets.Fonts.new()
	# 与首页页面面板同款液态玻璃：优先使用 JHRailHome.LOOK_PANEL（若首页已加载）。
	_glass_bg = JHRailHomeWidgets.GlassLayer.new()
	_glass_bg.name = "PanelGlass"
	_glass_bg.apply_look(JHRailHome.LOOK_PANEL)
	add_child(_glass_bg)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	m.add_child(scroll)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)

	_kicker = _lbl("ENVIRONMENT CONSOLE / 04", 11, JHRailHome.COL_ACCENT, false, true)
	v.add_child(_kicker)
	_title = _lbl("环境调节 · 季节与天气", 24, JHRailHome.COL_TEXT, true)
	v.add_child(_title)
	_sub = _lbl("四季正午日光浅黄，夏秋更强。拖动滑杆预览，按 %s 收起。" % _toggle_key_name, 13, JHRailHome.COL_MUTED, false, false, true)
	v.add_child(_sub)

	var seasons := HBoxContainer.new()
	seasons.add_theme_constant_override("separation", 8)
	v.add_child(seasons)
	var group := ButtonGroup.new()
	for i in 4:
		var b := _glass_btn(["春季", "夏季", "秋季", "冬季"][i], 0.0, 38.0, JHRailHome.LOOK_BTN, 13)
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: _on_season(i))
		seasons.add_child(b)
		_seasons.append(b)

	# 时刻：0–24 时（按分钟步进），直接驱动昼夜光照与太阳高度。
	var time_card := _glass_card(JHRailHome.LOOK_BLOCK, 14.0, 9.0)
	var time_cv := VBoxContainer.new()
	time_cv.add_theme_constant_override("separation", 2)
	time_card.add_child(time_cv)
	var time_top := HBoxContainer.new()
	time_top.add_theme_constant_override("separation", 10)
	time_cv.add_child(time_top)
	var time_name := _lbl("时刻", 14, JHRailHome.COL_TEXT, true)
	time_name.custom_minimum_size = Vector2(NAME_W, 0.0)
	time_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	time_top.add_child(time_name)
	time_slider = HSlider.new()
	time_slider.min_value = 0.0
	time_slider.max_value = 1440.0
	time_slider.step = 1.0
	time_slider.value = round(fposmod(model.time_hours if model != null else 10.0, 24.0) * 60.0)
	time_slider.custom_minimum_size = Vector2(0.0, ROW_H)
	time_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	time_top.add_child(time_slider)
	_time_value_label = _lbl("10:30", 14, JHRailHome.COL_TEXT, true, true)
	_time_value_label.custom_minimum_size = Vector2(VALUE_W, 0.0)
	_time_value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_time_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	time_top.add_child(_time_value_label)
	var time_spacer := Control.new()
	time_spacer.custom_minimum_size = Vector2(AUTO_W, 0.0)
	time_top.add_child(time_spacer)
	var time_hint := _lbl("拖动改变 00:00–24:00；光照、天空与明暗立即变化", 12, Color(0.95, 0.97, 1.0, 0.90), false, false, true)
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

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(grid)
	for row in ROWS:
		var rd: Dictionary = row
		var key := String(rd["key"])
		var card := _glass_card(JHRailHome.LOOK_BLOCK, 12.0, 8.0)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 2)
		card.add_child(cv)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 6)
		cv.add_child(top)
		var name_label := _lbl(String(rd["name"]), 13, JHRailHome.COL_TEXT, true)
		name_label.custom_minimum_size = Vector2(NAME_W, 0.0)
		name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(name_label)
		var slider := HSlider.new()
		if key == "temp":
			slider.min_value = WeatherModel.TEMP_MIN
			slider.max_value = WeatherModel.TEMP_MAX
			slider.step = 0.5
		else:
			slider.min_value = 0.0
			slider.max_value = 100.0
			slider.step = 1.0
		slider.value = 0.0
		slider.custom_minimum_size = Vector2(0.0, ROW_H)
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(slider)
		var vl := _lbl("0%", 12, JHRailHome.COL_MUTED, false, true)
		vl.custom_minimum_size = Vector2(VALUE_W, 0.0)
		vl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		top.add_child(vl)
		var btn := _glass_btn("自动中", AUTO_W, ROW_H, JHRailHome.LOOK_SMALL, 11)
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(btn)
		var hint := _lbl(String(rd["hint"]), 12, Color(0.95, 0.97, 1.0, 0.90), false, false, true)
		cv.add_child(hint)
		slider.value_changed.connect(func(val: float) -> void: _on_slider(key, val))
		btn.pressed.connect(func() -> void: _on_auto(key))
		_sliders[key] = slider
		_value_labels[key] = vl
		_auto_buttons[key] = btn
		_cards.append(card)
		_name_labels.append(name_label)
		_hint_labels.append(hint)
		grid.add_child(card)

	# 积雪厚度：小 / 中 / 大三档合并成一根连续拖动条（5–26 cm）。
	_thickness_card = _glass_card(JHRailHome.LOOK_BLOCK, 12.0, 8.0)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 2)
	_thickness_card.add_child(tv)
	var tt := HBoxContainer.new()
	tt.add_theme_constant_override("separation", 10)
	tv.add_child(tt)
	_thickness_label = _lbl("积雪厚度", 13, JHRailHome.COL_TEXT, true)
	_thickness_label.custom_minimum_size = Vector2(NAME_W, 0.0)
	_thickness_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tt.add_child(_thickness_label)
	thickness_slider = HSlider.new()
	thickness_slider.min_value = WeatherModel.SNOW_THICKNESS_MIN_M * 100.0
	thickness_slider.max_value = WeatherModel.SNOW_THICKNESS_MAX_M * 100.0
	thickness_slider.step = 0.5
	thickness_slider.value = 13.0
	thickness_slider.custom_minimum_size = Vector2(0.0, ROW_H)
	thickness_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	thickness_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tt.add_child(thickness_slider)
	_thickness_value_label = _lbl("13.0 cm · 中", 12, JHRailHome.COL_TEXT, false, true)
	_thickness_value_label.custom_minimum_size = Vector2(VALUE_W, 0.0)
	_thickness_value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_thickness_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tt.add_child(_thickness_value_label)
	var thickness_spacer := Control.new()
	thickness_spacer.custom_minimum_size = Vector2(AUTO_W, 0.0)
	tt.add_child(thickness_spacer)
	var marks := HBoxContainer.new()
	marks.add_theme_constant_override("separation", 0)
	tv.add_child(marks)
	var mark_specs := [["小 5cm", HORIZONTAL_ALIGNMENT_LEFT], ["中 13cm", HORIZONTAL_ALIGNMENT_CENTER], ["大 26cm", HORIZONTAL_ALIGNMENT_RIGHT]]
	for spec in mark_specs:
		var ml := _lbl(String(spec[0]), 12, Color(0.95, 0.97, 1.0, 0.90), false, true)
		ml.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ml.horizontal_alignment = int(spec[1])
		marks.add_child(ml)
		_thickness_marks.append(ml)
	_thickness_hint = _lbl("连续 5–26 cm：薄雪只在低洼/漂移带连片，厚雪填平浅沟并抬高雪面", 12, Color(0.95, 0.97, 1.0, 0.90), false, false, true)
	tv.add_child(_thickness_hint)
	thickness_slider.value_changed.connect(_on_thickness_slider)
	_cards.append(_thickness_card)
	_name_labels.append(_thickness_label)
	_hint_labels.append(_thickness_hint)
	v.add_child(_thickness_card)

	var row_b := HBoxContainer.new()
	row_b.add_theme_constant_override("separation", 10)
	v.add_child(row_b)
	_reset_btn = _glass_btn("全部恢复自动", 156.0, 42.0, JHRailHome.LOOK_BTN_PRIMARY, 13)
	_reset_btn.pressed.connect(reset_all)
	row_b.add_child(_reset_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row_b.add_child(spacer)
	_close_btn = _glass_btn("关闭 (%s)" % _toggle_key_name, 112.0, 42.0, JHRailHome.LOOK_BTN, 13)
	_close_btn.pressed.connect(func() -> void: set_panel_visible(false))
	row_b.add_child(_close_btn)

	_bound = true
	_apply_theme()

func _lbl(text: String, font_size: int, color: Color, bold: bool = false, mono: bool = false, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	var f: Font = _fonts.ui
	if mono:
		f = _fonts.mono
	elif bold:
		f = _fonts.bold
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.05, 0.46))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

func _glass_card(look: Dictionary, mx: float = 14.0, my: float = 9.0) -> JHRailHomeWidgets.GlassPanel:
	var p := JHRailHomeWidgets.GlassPanel.new()
	p.apply_look(look)
	p.set_margins(mx, my)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return p

func _glass_btn(text: String, w: float, h: float, look: Dictionary = JHRailHome.LOOK_BTN, font_size: int = 13) -> JHRailHomeWidgets.GlassButton:
	var b := JHRailHomeWidgets.GlassButton.new(_fonts)
	b.configure(text, "", w, h, look, font_size, 18, 10.0)
	_sync_btn_text(b, text)
	return b

func _sync_btn_text(btn: Button, text: String) -> void:
	btn.text = text
	if btn is JHRailHomeWidgets.GlassButton:
		(btn as JHRailHomeWidgets.GlassButton).set_label_text(text)
	# Button.text 仅用于兼容既有测试与读屏；实际可见文字由 GlassButton.label 绘制，避免双描。
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color", "font_hover_pressed_color"]:
		btn.add_theme_color_override(k, Color(0.0, 0.0, 0.0, 0.0))

func _style_btn(btn: Button, active: bool, enabled: bool = true) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	if btn is JHRailHomeWidgets.GlassButton:
		var gb := btn as JHRailHomeWidgets.GlassButton
		gb.set_active(active)
		gb.glass.apply_look(JHRailHome.LOOK_BTN_PRIMARY if active else JHRailHome.LOOK_BTN)
		gb.modulate = Color(1.0, 1.0, 1.0, 1.0 if enabled else 0.48)
		if gb.label != null:
			gb.label.add_theme_color_override("font_color", Color(0.975, 0.985, 1.0, 0.96) if enabled else Color(0.87, 0.91, 0.95, 0.62))

func _apply_theme() -> void:
	if not _bound:
		return
	if _glass_bg != null and _glass_bg.mat != null:
		_glass_bg.apply_look(JHRailHome.LOOK_PANEL)
	for key in _sliders.keys():
		var slider: HSlider = _sliders[key]
		if is_instance_valid(slider):
			_style_slider(slider)
	if thickness_slider != null:
		_style_slider(thickness_slider)

func _style_slider(slider: HSlider) -> void:
	if slider == null or not is_instance_valid(slider):
		return
	# 首页液态玻璃观感：玻璃球抓柄（程序化生成，无黄铜工业件）+ 半透明胶囊滑轨。
	slider.add_theme_icon_override("grabber", _glass_grabber(false, false))
	slider.add_theme_icon_override("grabber_highlight", _glass_grabber(true, false))
	slider.add_theme_icon_override("grabber_disabled", _glass_grabber(false, true))
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.07, 0.09, 0.13, 0.48)
	track.set_corner_radius_all(8)
	track.set_border_width_all(1)
	track.border_color = Color(1.0, 1.0, 1.0, 0.26)
	track.content_margin_top = 6.0
	track.content_margin_bottom = 6.0
	var fill: StyleBoxFlat = track.duplicate()
	fill.bg_color = Color(0.56, 0.75, 1.0, 0.50)
	fill.border_color = Color(0.92, 0.97, 1.0, 0.60)
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	slider.add_theme_stylebox_override("grabber_area_disabled", track)

func _glass_grabber(highlight: bool, disabled: bool) -> ImageTexture:
	if disabled and _grabber_dis_tex != null:
		return _grabber_dis_tex
	if highlight and _grabber_hi_tex != null:
		return _grabber_hi_tex
	if not highlight and not disabled and _grabber_tex != null:
		return _grabber_tex
	var ss := 144
	var out_px := 36
	var img := Image.create(ss, ss, false, Image.FORMAT_RGBA8)
	var light := Vector3(-0.45, -0.62, 0.64).normalized()
	var half_v := (light + Vector3(0.0, 0.0, 1.0)).normalized()
	var ball_r := 0.66
	for y in ss:
		for x in ss:
			var p := Vector2((float(x) + 0.5) / float(ss) * 2.0 - 1.0, (float(y) + 0.5) / float(ss) * 2.0 - 1.0)
			var r := p.length()
			# 底部柔和投影，让白球从玻璃滑轨上“浮”起来
			var shadow_r := Vector2(p.x / 0.94, (p.y - 0.14) / 0.84).length()
			var sh := (1.0 - smoothstep(0.52, 1.0, shadow_r)) * 0.34
			var body_a := 1.0 - smoothstep(ball_r - 0.035, ball_r + 0.015, r)
			var ball_rgb := Color(0.70, 0.74, 0.80)
			if body_a > 0.001:
				var rn := clampf(r / ball_r, 0.0, 1.0)
				var z := sqrt(maxf(0.0, 1.0 - rn * rn))
				var n := Vector3(p.x / ball_r, p.y / ball_r, z)
				var diff := clampf(n.dot(light), 0.0, 1.0)
				# 白色球体：受光面近纯白，背光面冷灰蓝，保留圆润体积感
				ball_rgb = Color(0.60, 0.65, 0.73).lerp(Color(1.0, 1.0, 1.0), 0.24 + 0.76 * diff)
				var rim_bounce := pow(1.0 - z, 2.2) * clampf(n.dot(Vector3(-0.35, -0.55, 0.35).normalized()), 0.0, 1.0)
				ball_rgb = ball_rgb.lerp(Color(0.94, 0.975, 1.0), rim_bounce * 0.45)
				# 背光下缘压暗 + 右下接触阴影
				var bottom_shade := smoothstep(0.18, 0.90, rn) * clampf(n.y, 0.0, 1.0)
				ball_rgb = ball_rgb.lerp(Color(0.43, 0.48, 0.56), bottom_shade * 0.42)
				var dir2 := Vector2(p.x, p.y).normalized() if r > 0.0001 else Vector2.DOWN
				var dark_rim := smoothstep(ball_r - 0.18, ball_r, r) * clampf(dir2.dot(Vector2(0.60, 0.80)), 0.0, 1.0)
				ball_rgb = ball_rgb.lerp(Color(0.40, 0.45, 0.53), dark_rim * 0.38)
				# 高光：左上方锐利白斑 + 大范围柔光
				var spec := pow(clampf(n.dot(half_v), 0.0, 1.0), 34.0)
				var soft := pow(clampf(n.dot(half_v), 0.0, 1.0), 8.0) * 0.16
				var hi_boost := 1.24 if highlight else 1.0
				if disabled:
					ball_rgb = ball_rgb.lerp(Color(0.72, 0.75, 0.80), 0.45)
					spec *= 0.25
					soft *= 0.4
				else:
					spec = minf(1.0, spec * 1.18 * hi_boost)
				ball_rgb = ball_rgb.lerp(Color(1.0, 1.0, 1.0), clampf(spec + soft, 0.0, 1.0))
			var a := sh + body_a * (0.64 if disabled else 1.0) * (1.0 - sh)
			var out_rgb := Color(0.015, 0.02, 0.035).lerp(ball_rgb, clampf(body_a / maxf(a, 0.001), 0.0, 1.0))
			img.set_pixel(x, y, Color(out_rgb.r, out_rgb.g, out_rgb.b, clampf(a, 0.0, 1.0)))
	img.resize(out_px, out_px, Image.INTERPOLATE_LANCZOS)
	var tex := ImageTexture.create_from_image(img)
	if disabled:
		_grabber_dis_tex = tex
	elif highlight:
		_grabber_hi_tex = tex
	else:
		_grabber_tex = tex
	return tex

func refresh() -> void:
	if model == null or not _bound or not visible:
		return
	_building = true
	var snap := model.snapshot()
	for i in _seasons.size():
		var active := i == int(model.season)
		_seasons[i].set_pressed_no_signal(active)
		_style_btn(_seasons[i], active, true)
	# 拖动期间不回写滑杆，避免自动流逝的模型时间把抓柄从指针下拽走。
	if time_slider != null and not _time_dragging:
		var minute_of_day := int(round(fposmod(model.time_hours, 24.0) * 60.0)) % 1440
		time_slider.set_value_no_signal(float(minute_of_day))
		_time_value_label.text = "%02d:%02d" % [minute_of_day / 60, minute_of_day % 60]
		_time_value_label.add_theme_color_override("font_color", JHRailHome.COL_TEXT)
	for row in ROWS:
		var key := String((row as Dictionary)["key"])
		var slider: HSlider = _sliders.get(key)
		var vl: Label = _value_labels.get(key)
		var btn: Button = _auto_buttons.get(key)
		if slider == null:
			continue
		if key == "temp":
			var tman := model.is_manual("temp")
			var tc := float(model.manual_value("temp")) if tman else float(snap.get("temp", 0.0))
			slider.set_value_no_signal(clampf(tc, WeatherModel.TEMP_MIN, WeatherModel.TEMP_MAX))
			vl.text = "%.1f°C  %s" % [tc, "手动" if tman else "自动"]
			vl.add_theme_color_override("font_color", JHRailHome.COL_TEXT if tman else JHRailHome.COL_MUTED)
			_sync_btn_text(btn, "恢复自动" if tman else "自动中")
			btn.disabled = not tman
			_style_btn(btn, tman, not btn.disabled)
			continue
		var manual := model.manual_value(key) >= 0.0
		# 手动覆盖立即用 manual 值回显，不等下一帧 model.update() 写入 current/snapshot。
		var cur: float = float(model.manual_value(key)) if manual else float(snap.get(key, 0.0))
		if key == "fog" and not manual:
			cur /= WeatherModel.FOG_MAX
		var pct := int(round(clampf(cur, 0.0, 1.0) * 100.0))
		slider.set_value_no_signal(float(pct))
		vl.text = ("%d%%  手动" % pct) if manual else ("%d%%  自动" % pct)
		vl.add_theme_color_override("font_color", JHRailHome.COL_TEXT if manual else JHRailHome.COL_MUTED)
		_sync_btn_text(btn, "恢复自动" if manual else "自动中")
		btn.disabled = not manual
		_style_btn(btn, manual, not btn.disabled)
	if thickness_slider != null:
		var cm := clampf(model.snow_thickness_m() * 100.0, WeatherModel.SNOW_THICKNESS_MIN_M * 100.0, WeatherModel.SNOW_THICKNESS_MAX_M * 100.0)
		thickness_slider.set_value_no_signal(cm)
		_update_thickness_label()
	_building = false

func _update_thickness_label() -> void:
	if model == null or _thickness_value_label == null:
		return
	var cm := model.snow_thickness_m() * 100.0
	_thickness_value_label.text = "%.1f cm · %s" % [cm, model.snow_thickness_name()]

func _on_season(i: int) -> void:
	if _building or model == null:
		return
	model.set_season(i)
	refresh()
	changed.emit()

func _on_slider(key: String, val: float) -> void:
	if _building or model == null:
		return
	if key == "temp":
		model.set_manual("temp", val)
	else:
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

func _on_thickness_slider(val_cm: float) -> void:
	if _building or model == null:
		return
	model.set_snow_thickness_m(val_cm / 100.0)
	_update_thickness_label()
	changed.emit()

func _on_auto(key: String) -> void:
	if model == null:
		return
	if key == "temp":
		model.clear_manual_key("temp")
	else:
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
