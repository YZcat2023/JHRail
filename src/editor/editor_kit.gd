class_name JHRailEditorKit
extends RefCounted
## 线路/任务编辑器共用控件：白色扁平 SVG 图标、更重磨砂的 liquid_glass 书签与面板、胶囊选项、自定义滑杆与输入框。

const ICON_DIR := "res://assets/icons/editor/"
const COL_TEXT := Color(0.975, 0.985, 1.0, 0.97)
const COL_MUTED := Color(0.86, 0.91, 0.97, 0.80)
const COL_FAINT := Color(0.78, 0.85, 0.93, 0.62)
const COL_ACCENT := Color(0.76, 0.89, 1.0, 0.98)
const COL_WARN := Color(1.0, 0.72, 0.56, 0.98)
const COL_GOOD := Color(0.62, 0.92, 0.74, 0.98)

# 与首页 LOOK_TILE(blur 0)/LOOK_PANEL(blur 8, tint a 0.24) 明确区分：编辑器书签与面板磨砂更重。
const LOOK_TABBAR := {"tint": Color(0.022, 0.032, 0.050, 0.34), "alpha": 1.0, "radius": 20.0, "blur": 20.0, "border": 0.80, "sheen": 0.36, "desat": 0.0, "bright": 1.0, "refraction": 18.0, "dispersion": 0.0, "zoom": 0.030}
const LOOK_TAB_ACTIVE := {"tint": Color(0.025, 0.038, 0.060, 0.50), "alpha": 1.0, "radius": 15.0, "blur": 24.0, "border": 0.95, "sheen": 0.50, "desat": 0.0, "bright": 1.0, "refraction": 20.0, "dispersion": 0.0, "zoom": 0.040}
const LOOK_TAB_HOVER := {"tint": Color(0.022, 0.034, 0.056, 0.28), "alpha": 1.0, "radius": 15.0, "blur": 18.0, "border": 0.55, "sheen": 0.28, "desat": 0.0, "bright": 1.0, "refraction": 12.0, "dispersion": 0.0, "zoom": 0.024}
const LOOK_PANEL := {"tint": Color(0.022, 0.034, 0.056, 0.62), "alpha": 1.0, "radius": 22.0, "blur": 24.0, "border": 0.78, "sheen": 0.30, "desat": 0.0, "bright": 1.0, "refraction": 20.0, "dispersion": 0.0, "zoom": 0.026}
const LOOK_DOC := {"tint": Color(0.022, 0.034, 0.056, 0.44), "alpha": 1.0, "radius": 16.0, "blur": 18.0, "border": 0.72, "sheen": 0.34, "desat": 0.0, "bright": 1.0, "refraction": 14.0, "dispersion": 0.0, "zoom": 0.028}
const LOOK_BTN := {"tint": Color(0.022, 0.034, 0.056, 0.38), "alpha": 1.0, "radius": 16.0, "blur": 16.0, "border": 0.68, "sheen": 0.30, "desat": 0.0, "bright": 1.0, "refraction": 12.0, "dispersion": 0.0, "zoom": 0.024}
const LOOK_BTN_PRIMARY := {"tint": Color(0.035, 0.052, 0.075, 0.58), "alpha": 1.0, "radius": 16.0, "blur": 18.0, "border": 0.95, "sheen": 0.46, "desat": 0.0, "bright": 1.0, "refraction": 14.0, "dispersion": 0.0, "zoom": 0.026}

static var _icon_cache: Dictionary = {}

static func icon_tex(icon_name: String) -> Texture2D:
	if _icon_cache.has(icon_name):
		return _icon_cache[icon_name]
	var path := ICON_DIR + icon_name + ".svg"
	if not FileAccess.file_exists(path):
		return null
	var bytes := FileAccess.get_file_as_bytes(path)
	var img := Image.new()
	var err := img.load_svg_from_buffer(bytes, 2.0)
	if err != OK:
		return null
	var tex := ImageTexture.create_from_image(img)
	_icon_cache[icon_name] = tex
	return tex

static func make_icon(icon_name: String, px: float = 20.0, tint: Color = Color(1, 1, 1, 0.96)) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = icon_tex(icon_name)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(px, px)
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.modulate = tint
	return tr

static func make_label(fonts: JHRailHomeWidgets.Fonts, text: String, font_size: int, color: Color = COL_TEXT, bold: bool = false, wrap: bool = false, mono: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	var f: Font = fonts.bold if bold else fonts.ui
	if mono:
		f = fonts.mono
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0.01, 0.02, 0.035, 0.44))
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

static func make_vbox(parent: Node, sep: int = 6) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if parent != null:
		parent.add_child(v)
	return v

static func make_hbox(parent: Node, sep: int = 8, expand: bool = false) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	if expand:
		h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if parent != null:
		parent.add_child(h)
	return h

static func make_spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

static func make_divider(parent: Node) -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(1, 1, 1, 0.075)
	r.custom_minimum_size = Vector2(0, 1)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if parent != null:
		parent.add_child(r)
	return r

static func flat_style(bg: Color = Color(1, 1, 1, 0.045), border: Color = Color(1, 1, 1, 0.10), radius: int = 12, mx: float = 12.0, my: float = 9.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = mx
	sb.content_margin_right = mx
	sb.content_margin_top = my
	sb.content_margin_bottom = my
	return sb

static func make_card(parent: Node, mx: float = 12.0, my: float = 10.0) -> PanelContainer:
	var c := PanelContainer.new()
	c.add_theme_stylebox_override("panel", flat_style(Color(1, 1, 1, 0.048), Color(1, 1, 1, 0.105), 13, mx, my))
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	if parent != null:
		parent.add_child(c)
	return c

static func make_glass_panel(parent: Node, look: Dictionary, mx: float = 22.0, my: float = 18.0) -> JHRailHomeWidgets.GlassPanel:
	var p := JHRailHomeWidgets.GlassPanel.new()
	p.apply_look(look)
	p.set_margins(mx, my)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	if parent != null:
		parent.add_child(p)
	return p

static func make_chip_label(fonts: JHRailHomeWidgets.Fonts, text: String, color: Color = COL_ACCENT) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.055)
	sb.border_color = Color(1, 1, 1, 0.17)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := make_label(fonts, text, 11, color)
	p.add_child(l)
	return p

static func make_line_edit(fonts: JHRailHomeWidgets.Fonts, text_value: String, width: float = 130.0, font_size: int = 13, mono: bool = false) -> LineEdit:
	var le := LineEdit.new()
	le.text = text_value
	le.custom_minimum_size = Vector2(width, 32)
	le.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	le.add_theme_font_override("font", fonts.mono if mono else fonts.ui)
	le.add_theme_font_size_override("font_size", font_size)
	le.add_theme_color_override("font_color", COL_TEXT)
	le.add_theme_color_override("font_placeholder_color", COL_FAINT)
	le.add_theme_color_override("caret_color", Color(0.93, 0.97, 1.0, 1.0))
	le.add_theme_color_override("selection_color", Color(0.58, 0.78, 1.0, 0.34))
	var normal := flat_style(Color(1, 1, 1, 0.065), Color(1, 1, 1, 0.20), 10, 10.0, 5.0)
	var focus := flat_style(Color(1, 1, 1, 0.095), Color(0.80, 0.91, 1.0, 0.72), 10, 10.0, 5.0)
	le.add_theme_stylebox_override("normal", normal)
	le.add_theme_stylebox_override("focus", focus)
	le.add_theme_stylebox_override("read_only", normal)
	return le

static func make_tabbar(parent: Node) -> Dictionary:
	## 返回 {"bar": GlassPanel, "host": HBoxContainer}，磨砂比首页重：blur 20 / tint 0.34。
	var bar := make_glass_panel(parent, LOOK_TABBAR, 5.0, 5.0)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	var host := HBoxContainer.new()
	host.add_theme_constant_override("separation", 4)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(host)
	return {"bar": bar, "host": host}

static func style_scroll(scroll: ScrollContainer) -> void:
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.follow_focus = true
	var bar := scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = 6.0
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.05)
	track.set_corner_radius_all(3)
	track.content_margin_left = 2
	track.content_margin_right = 2
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(0.88, 0.93, 0.98, 0.42)
	grab.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("scroll", track)
	bar.add_theme_stylebox_override("grabber", grab)
	bar.add_theme_stylebox_override("grabber_highlight", grab)
	bar.add_theme_stylebox_override("grabber_pressed", grab)


class PillButton extends Button:
	var fonts: JHRailHomeWidgets.Fonts
	var active := false

	func _init(p_fonts: JHRailHomeWidgets.Fonts = null) -> void:
		fonts = p_fonts
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		custom_minimum_size = Vector2(0, 30)
		for st in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		if fonts != null:
			add_theme_font_override("font", fonts.ui)
		add_theme_font_size_override("font_size", 13)
		_apply_style()

	func configure(text_value: String, is_active: bool) -> void:
		text = text_value
		active = is_active
		_apply_style()

	func set_active(v: bool) -> void:
		active = v
		_apply_style()

	func _make_sb(bg: Color, border: Color, bw: int) -> StyleBoxFlat:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_color = border
		sb.set_border_width_all(bw)
		sb.set_corner_radius_all(15)
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		sb.content_margin_top = 5
		sb.content_margin_bottom = 5
		return sb

	func _apply_style() -> void:
		if active:
			var sb_on := _make_sb(Color(0.93, 0.96, 1.0, 0.95), Color(1, 1, 1, 0.0), 0)
			for st in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
				add_theme_stylebox_override(st, sb_on)
			add_theme_color_override("font_color", Color(0.055, 0.09, 0.14, 1.0))
			add_theme_color_override("font_hover_color", Color(0.055, 0.09, 0.14, 1.0))
			add_theme_color_override("font_pressed_color", Color(0.055, 0.09, 0.14, 1.0))
			add_theme_color_override("font_focus_color", Color(0.055, 0.09, 0.14, 1.0))
		else:
			var sb_idle := _make_sb(Color(1, 1, 1, 0.055), Color(1, 1, 1, 0.17), 1)
			var sb_hover := _make_sb(Color(1, 1, 1, 0.11), Color(1, 1, 1, 0.34), 1)
			add_theme_stylebox_override("normal", sb_idle)
			add_theme_stylebox_override("hover", sb_hover)
			add_theme_stylebox_override("pressed", sb_hover)
			add_theme_stylebox_override("focus", sb_idle)
			add_theme_stylebox_override("hover_pressed", sb_hover)
			add_theme_color_override("font_color", Color(0.93, 0.96, 0.99, 0.82))
			add_theme_color_override("font_hover_color", Color(1, 1, 1, 1.0))
			add_theme_color_override("font_pressed_color", Color(1, 1, 1, 1.0))
			add_theme_color_override("font_focus_color", Color(0.93, 0.96, 0.99, 0.82))
		add_theme_color_override("font_disabled_color", Color(0.75, 0.82, 0.9, 0.35))


class GlassSlider extends Control:
	signal value_changed(value: float)
	signal drag_started
	signal drag_ended
	var min_v := 0.0
	var max_v := 1.0
	var step_v := 0.01
	var value := 0.5
	var enabled := true
	var _dragging := false
	var _hover := false

	func _init(p_min: float = 0.0, p_max: float = 1.0, p_step: float = 0.01, p_value: float = 0.5) -> void:
		min_v = p_min
		max_v = p_max
		step_v = p_step
		value = clampf(p_value, min_v, max_v)
		custom_minimum_size = Vector2(150, 30)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func(): _hover = true; queue_redraw())
		mouse_exited.connect(func(): _hover = false; queue_redraw())

	func set_value_silent(v: float) -> void:
		value = clampf(v, min_v, max_v)
		queue_redraw()

	func set_enabled(v: bool) -> void:
		enabled = v
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if v else Control.CURSOR_ARROW
		queue_redraw()

	func _draw() -> void:
		if size.x < 16.0 or size.y < 8.0:
			return
		var x0 := 9.0
		var x1 := size.x - 9.0
		var cy := size.y * 0.5
		var w := x1 - x0
		var t := clampf((value - min_v) / maxf(max_v - min_v, 0.00001), 0.0, 1.0)
		var track := StyleBoxFlat.new()
		track.bg_color = Color(1, 1, 1, 0.15 if enabled else 0.07)
		track.set_corner_radius_all(2)
		draw_style_box(track, Rect2(x0, cy - 2.0, w, 4.0))
		if t > 0.001:
			var fill := StyleBoxFlat.new()
			fill.bg_color = Color(0.90, 0.95, 1.0, 0.90) if enabled else Color(0.72, 0.78, 0.86, 0.35)
			fill.set_corner_radius_all(2)
			draw_style_box(fill, Rect2(x0, cy - 2.0, maxf(w * t, 3.0), 4.0))
		var kx := x0 + w * t
		var rad := 6.5 if (_hover or _dragging) and enabled else 5.8
		draw_circle(Vector2(kx, cy), rad + 1.2, Color(0.02, 0.04, 0.07, 0.55))
		draw_circle(Vector2(kx, cy), rad, Color(0.93, 0.96, 1.0, 0.96) if enabled else Color(0.62, 0.68, 0.76, 0.55))

	func _gui_input(event: InputEvent) -> void:
		if not enabled:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					if not _dragging:
						_dragging = true
						drag_started.emit()
					_update_from_x(mb.position.x)
					accept_event()
				elif _dragging:
					_dragging = false
					queue_redraw()
					drag_ended.emit()
					accept_event()
		elif event is InputEventMouseMotion and _dragging:
			_update_from_x((event as InputEventMouseMotion).position.x)
			accept_event()

	func _update_from_x(x: float) -> void:
		var x0 := 9.0
		var x1 := size.x - 9.0
		var t := clampf((x - x0) / maxf(x1 - x0, 1.0), 0.0, 1.0)
		var nv: float = min_v + round((max_v - min_v) * t / maxf(step_v, 0.00001)) * step_v
		nv = clampf(snappedf(nv, step_v), min_v, max_v)
		if not is_equal_approx(nv, value):
			value = nv
			queue_redraw()
			value_changed.emit(value)


class GlassIconButton extends Button:
	var glass: JHRailHomeWidgets.GlassLayer
	var row: HBoxContainer
	var icon_rect: TextureRect
	var label: Label
	var _hovered := false
	var _active := false
	var _hover_scale_tween: Tween

	func _init() -> void:
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for st in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		glass = JHRailHomeWidgets.GlassLayer.new()
		glass.show_behind_parent = true
		add_child(glass)
		glass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var margin := MarginContainer.new()
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(margin)
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row = HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 7)
		margin.add_child(row)
		icon_rect = TextureRect.new()
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(icon_rect)
		label = Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", Color(0.975, 0.985, 1.0, 0.97))
		label.add_theme_color_override("font_shadow_color", Color(0.01, 0.02, 0.035, 0.46))
		label.add_theme_constant_override("shadow_offset_y", 1)
		row.add_child(label)
		mouse_entered.connect(func(): _hovered = true; _apply_emphasis(); _tween_scale(true))
		mouse_exited.connect(func(): _hovered = false; _apply_emphasis(); _tween_scale(false))

	func configure(text_value: String, icon_name: String, width: float, height: float, look: Dictionary, fonts: JHRailHomeWidgets.Fonts, font_size: int = 14, icon_px: float = 20.0) -> void:
		custom_minimum_size = Vector2(width, height)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		glass.apply_look(look)
		glass.set_emphasis(0.0)
		icon_rect.texture = JHRailEditorKit.icon_tex(icon_name) if icon_name != "" else null
		icon_rect.visible = icon_name != "" and icon_rect.texture != null
		icon_rect.custom_minimum_size = Vector2(icon_px, icon_px)
		label.text = text_value
		label.visible = text_value != ""
		label.add_theme_font_override("font", fonts.ui)
		label.add_theme_font_size_override("font_size", font_size)

	func set_active(v: bool) -> void:
		_active = v
		_apply_emphasis()

	func _apply_emphasis() -> void:
		var e := 0.46 if _active else 0.0
		if _hovered:
			e = maxf(e, 0.24) + (0.08 if _active else 0.10)
		glass.set_emphasis(clampf(e, 0.0, 0.74))

	func _tween_scale(on: bool) -> void:
		if _hover_scale_tween != null and _hover_scale_tween.is_valid():
			_hover_scale_tween.kill()
		if size.x < 1.0:
			return
		pivot_offset = size * 0.5
		_hover_scale_tween = create_tween()
		_hover_scale_tween.tween_property(self, "scale", Vector2.ONE * (1.02 if on else 1.0), 0.12).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


class EditorTab extends Button:
	var glass: JHRailHomeWidgets.GlassLayer
	var accent_bar: ColorRect
	var row: HBoxContainer
	var icon_rect: TextureRect
	var label: Label
	var _active := false
	var _hovered := false

	func _init() -> void:
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for st in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		glass = JHRailHomeWidgets.GlassLayer.new()
		glass.show_behind_parent = true
		add_child(glass)
		glass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		accent_bar = ColorRect.new()
		accent_bar.color = Color(1, 1, 1, 0.93)
		accent_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(accent_bar)
		accent_bar.anchor_left = 0.16
		accent_bar.anchor_right = 0.84
		accent_bar.anchor_top = 1.0
		accent_bar.anchor_bottom = 1.0
		accent_bar.offset_top = -8.0
		accent_bar.offset_bottom = -6.0
		var margin := MarginContainer.new()
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(margin)
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		margin.add_theme_constant_override("margin_left", 15)
		margin.add_theme_constant_override("margin_right", 15)
		row = HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 8)
		margin.add_child(row)
		icon_rect = TextureRect.new()
		icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.custom_minimum_size = Vector2(21, 21)
		icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(icon_rect)
		label = Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", Color(0.975, 0.985, 1.0, 0.97))
		label.add_theme_color_override("font_shadow_color", Color(0.01, 0.02, 0.035, 0.46))
		label.add_theme_constant_override("shadow_offset_y", 1)
		row.add_child(label)
		mouse_entered.connect(func(): _hovered = true; _apply_state())
		mouse_exited.connect(func(): _hovered = false; _apply_state())

	func configure(text_value: String, icon_name: String, fonts: JHRailHomeWidgets.Fonts) -> void:
		label.text = text_value
		icon_rect.texture = JHRailEditorKit.icon_tex(icon_name)
		label.add_theme_font_override("font", fonts.bold)
		label.add_theme_font_size_override("font_size", 14)
		custom_minimum_size = Vector2(54.0 + float(text_value.length()) * 16.0, 46.0)
		_apply_state()

	func set_active(v: bool) -> void:
		_active = v
		_apply_state()

	func _apply_state() -> void:
		if _active:
			glass.visible = true
			glass.apply_look(JHRailEditorKit.LOOK_TAB_ACTIVE)
			glass.set_emphasis(0.45)
			accent_bar.visible = true
			label.modulate = Color(1, 1, 1, 1.0)
			icon_rect.modulate = Color(1, 1, 1, 1.0)
		elif _hovered:
			glass.visible = true
			glass.apply_look(JHRailEditorKit.LOOK_TAB_HOVER)
			glass.set_emphasis(0.18)
			accent_bar.visible = false
			label.modulate = Color(1, 1, 1, 0.98)
			icon_rect.modulate = Color(1, 1, 1, 0.94)
		else:
			glass.visible = false
			accent_bar.visible = false
			label.modulate = Color(1, 1, 1, 0.80)
			icon_rect.modulate = Color(1, 1, 1, 0.78)

class Choice extends Button:
	signal item_selected(index: int)
	var labels: Array[String] = []
	var metadata := []
	var overlay: CanvasLayer
	var selected := -1:
		set(value):
			selected = value
			text = labels[value] if value >= 0 and value < labels.size() else ""
			tooltip_text = text

	func _init() -> void:
		clip_text = true
		text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		alignment = HORIZONTAL_ALIGNMENT_LEFT
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for state in ["normal","hover","pressed","disabled","focus"]:
			var hot: bool = state in ["hover","focus","pressed"]
			var box := JHRailEditorKit.flat_style(Color(1,1,1,0.13) if hot else Color(1,1,1,0.065), Color(0.72,0.86,0.95,0.52 if hot else 0.18), 10,10,5)
			box.content_margin_right = 30
			add_theme_stylebox_override(state,box)
		add_theme_color_override("font_color",Color("#edf3fa"))
		add_theme_color_override("font_disabled_color",Color("#c1ccd4"))
		pressed.connect(_open)
		visibility_changed.connect(_close)
		tree_exiting.connect(_close)

	func add_item(label: String, _id := -1) -> void:
		labels.append(label)
		metadata.append(null)
		if selected < 0:
			selected = 0
		disabled = labels.size() < 2

	func set_item_metadata(i: int, value: Variant) -> void:
		metadata[i] = value

	func get_item_metadata(i: int) -> Variant:
		return metadata[i]

	func select(i: int) -> void:
		selected = i

	func _draw() -> void:
		if not disabled:
			var c := Vector2(size.x-16,size.y/2)
			var h := -2.0 if is_instance_valid(overlay) else 2.0
			draw_polyline(PackedVector2Array([c+Vector2(-4,-h),c+Vector2(0,h),c+Vector2(4,-h)]),Color("#c3d4e0"),1.7,true)

	func _close() -> void:
		if is_instance_valid(overlay):
			overlay.hide()
			overlay.queue_free()
			overlay = null
			queue_redraw()

	func _input(event: InputEvent) -> void:
		if is_instance_valid(overlay) and event.is_action_pressed("ui_cancel"):
			_close()
			get_viewport().set_input_as_handled()

	func _choose(i: int) -> void:
		selected = i
		_close()
		item_selected.emit(i)

	func _open() -> void:
		if disabled or is_instance_valid(overlay):
			return
		overlay = CanvasLayer.new()
		overlay.layer = 120
		overlay.add_to_group("choice_overlay")
		add_child(overlay)
		queue_redraw()
		var shade := Button.new()
		shade.flat = true
		shade.focus_mode = Control.FOCUS_NONE
		shade.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		shade.pressed.connect(_close)
		overlay.add_child(shade)
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var look := JHRailEditorKit.LOOK_PANEL.duplicate()
		look["radius"] = 14.0
		var panel := JHRailEditorKit.make_glass_panel(overlay,look,7,7)
		var rect := get_global_rect()
		var screen := get_viewport_rect().size
		var below := screen.y-rect.end.y-12
		var above := rect.position.y-12
		var height := minf(296,minf(14+labels.size()*38,maxf(below,above)))
		var width := minf(maxf(rect.size.x,205),screen.x-16)
		panel.position = Vector2(clampf(rect.position.x,8,screen.x-width-8),rect.end.y+5 if below >= height else rect.position.y-height-5)
		panel.size = Vector2(width,height)
		var scroll := ScrollContainer.new()
		JHRailEditorKit.style_scroll(scroll)
		panel.add_child(scroll)
		var rows := JHRailEditorKit.make_vbox(scroll,2)
		var edges := Control.new()
		edges.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(edges)
		JHRailEditorKit.add_scroll_fades(edges,scroll.get_v_scroll_bar())
		for i in labels.size():
			var row := Button.new()
			row.text = labels[i]
			row.tooltip_text = labels[i]
			row.clip_text = true
			row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.alignment = HORIZONTAL_ALIGNMENT_LEFT
			row.custom_minimum_size.y = 36
			row.add_theme_font_override("font",get_theme_font("font"))
			row.add_theme_font_size_override("font_size",get_theme_font_size("font_size"))
			row.add_theme_color_override("font_color",Color("#eef6ff"))
			row.add_theme_stylebox_override("normal",JHRailEditorKit.flat_style(Color(0.83,0.91,1,0.24) if i==selected else Color.TRANSPARENT,Color.TRANSPARENT,8,10,4))
			for state in ["hover","pressed","focus"]:
				row.add_theme_stylebox_override(state,JHRailEditorKit.flat_style(Color(0.85,0.92,1,0.17),Color(0.85,0.92,1,0.42),8,10,4))
			row.pressed.connect(_choose.bind(i))
			rows.add_child(row)
			if i == selected:
				row.grab_focus.call_deferred()
				scroll.ensure_control_visible.call_deferred(row)

static func add_scroll_fades(host: Control, bar: VScrollBar) -> void:
	for top in [true,false]:
		var edge := TextureRect.new()
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		edge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		var ramp := GradientTexture2D.new()
		ramp.width = 2
		ramp.height = 48
		ramp.fill_from = Vector2.ZERO
		ramp.fill_to = Vector2.DOWN
		ramp.gradient = Gradient.new()
		ramp.gradient.colors = PackedColorArray([Color(0.065,0.083,0.105,0), Color(0.065,0.083,0.105,0.96)])
		ramp.gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
		edge.texture = ramp
		edge.flip_v = top
		host.add_child(edge)
		edge.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		edge.offset_top = 0 if top else -28
		edge.offset_bottom = 28 if top else 0
		var sync := func():
			var remaining := bar.value-bar.min_value if top else bar.max_value-bar.page-bar.value
			edge.offset_right = -bar.size.x-2
			edge.visible = remaining>0.5 and bar.max_value>bar.page
			edge.modulate.a = smoothstep(0.0,24.0,remaining)
		bar.changed.connect(sync)
		bar.value_changed.connect(func(_v): sync.call())
		host.resized.connect(sync)
		sync.call()
