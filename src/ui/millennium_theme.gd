class_name JHRailMillenniumTheme
extends RefCounted
## JHRail 写实操作台视觉令牌：
## 老胡桃木、枪灰拉丝钢板、黄铜刻字、搪瓷表盘与工业黑体；保留千禧铁路记忆点，不做卡通圆章或纸面贴纸。
## 所有颜色都通过键名访问，界面风格修改器可用 context.set_color 覆盖并即时刷新。

const PRESET_ORDER := ["vermilion", "celadon", "blueprint"]
const PRESET_META := {
	"vermilion": {"name": "胡桃木·老机车台", "subtitle": "胡桃木 · 枪灰钢 · 黄铜刻度", "year": "2000.12"},
	"celadon": {"name": "松绿涂装·电务台", "subtitle": "工业搪瓷绿 · 旧铜 · 暖白表盘", "year": "2001.04"},
	"blueprint": {"name": "钢蓝电务·拉丝台", "subtitle": "钢蓝烤漆 · 拉丝银钢 · 图纸白", "year": "2000.01"},
}

const PRESETS := {
	"vermilion": {
		"ink": Color("0d0c0b"), "ink_soft": Color("171411"), "ink_muted": Color("302a23"),
		"paper": Color("151513"), "paper_alt": Color("1f1d1a"), "paper_bright": Color("2d2a26"),
		"line": Color("9a7a4d"), "line_soft": Color("4a443d"),
		"vermillion": Color("973727"), "vermillion_dark": Color("672219"),
		"jade": Color("91aa96"), "jade_deep": Color("1b1714"), "jade_bright": Color("c6d4c1"),
		"gold": Color("c9a15f"), "blue": Color("7199ae"), "cyan": Color("9ab9b4"),
		"text": Color("ece2d0"), "text_muted": Color("ab9f8c"),
		"text_on_dark": Color("f5ecdc"), "text_on_dark_muted": Color("b2a692"),
		"success": Color("94af83"), "warning": Color("d6a155"), "danger": Color("cf644d"),
		"scrim": Color(0.015, 0.014, 0.012, 0.88), "shadow": Color(0.0, 0.0, 0.0, 0.72),
		"card_rose": Color("30241f"), "card_jade": Color("212a24"), "card_blue": Color("1d2832"),
		"wood": Color("3b271c"), "wood_dark": Color("1a110d"), "wood_light": Color("69482f"),
		"steel": Color("2a2c2d"), "steel_dark": Color("151719"), "steel_light": Color("5c6264"),
		"brass": Color("b78f54"), "brass_dark": Color("6b4f2c"),
		"enamel": Color("dbd1bb"), "dial_bg": Color("0d0f10"), "dial_digit": Color("f2d9a4"),
		"hazard": Color("c39850"),
	},
	"celadon": {
		"ink": Color("0b100e"), "ink_soft": Color("131c18"), "ink_muted": Color("28372f"),
		"paper": Color("131b17"), "paper_alt": Color("1b2721"), "paper_bright": Color("28382f"),
		"line": Color("a18c62"), "line_soft": Color("42544a"),
		"vermillion": Color("a13d2c"), "vermillion_dark": Color("6d271d"),
		"jade": Color("9ab4a3"), "jade_deep": Color("101a15"), "jade_bright": Color("cbd9cb"),
		"gold": Color("c8a468"), "blue": Color("6e98a7"), "cyan": Color("a3c0b8"),
		"text": Color("e7e6d8"), "text_muted": Color("a4b0a5"),
		"text_on_dark": Color("f1efe2"), "text_on_dark_muted": Color("aeb9ad"),
		"success": Color("96b18d"), "warning": Color("d5a059"), "danger": Color("cd634b"),
		"scrim": Color(0.012, 0.018, 0.014, 0.88), "shadow": Color(0.0, 0.0, 0.0, 0.72),
		"card_rose": Color("2c2521"), "card_jade": Color("1d2d25"), "card_blue": Color("1c2b31"),
		"wood": Color("38271d"), "wood_dark": Color("17110d"), "wood_light": Color("65472f"),
		"steel": Color("27332e"), "steel_dark": Color("111b17"), "steel_light": Color("566e61"),
		"brass": Color("b8955c"), "brass_dark": Color("69502f"),
		"enamel": Color("d9d8c5"), "dial_bg": Color("0b1110"), "dial_digit": Color("edd6a3"),
		"hazard": Color("c29a56"),
	},
	"blueprint": {
		"ink": Color("090e14"), "ink_soft": Color("111b25"), "ink_muted": Color("263544"),
		"paper": Color("131c26"), "paper_alt": Color("1b2938"), "paper_bright": Color("293b4d"),
		"line": Color("a09170"), "line_soft": Color("40586c"),
		"vermillion": Color("a03d2c"), "vermillion_dark": Color("6d281e"),
		"jade": Color("94b2c2"), "jade_deep": Color("0f1822"), "jade_bright": Color("c3d6df"),
		"gold": Color("c8aa70"), "blue": Color("72a0ba"), "cyan": Color("a4c6cc"),
		"text": Color("e2e8e9"), "text_muted": Color("a0b0bc"),
		"text_on_dark": Color("edf1f1"), "text_on_dark_muted": Color("aabac5"),
		"success": Color("91ae92"), "warning": Color("d4a35d"), "danger": Color("cf664e"),
		"scrim": Color(0.010, 0.016, 0.024, 0.88), "shadow": Color(0.0, 0.01, 0.02, 0.72),
		"card_rose": Color("2a2729"), "card_jade": Color("1d2b32"), "card_blue": Color("1d3144"),
		"wood": Color("2b2623"), "wood_dark": Color("141211"), "wood_light": Color("443a33"),
		"steel": Color("1e2d3c"), "steel_dark": Color("0e1721"), "steel_light": Color("496176"),
		"brass": Color("b89d6c"), "brass_dark": Color("69583c"),
		"enamel": Color("d7e0e2"), "dial_bg": Color("091019"), "dial_digit": Color("ebd7ad"),
		"hazard": Color("c29f64"),
	},
}

var colors: Dictionary = {}
var body_font: SystemFont
var display_font: SystemFont
var mono_font: SystemFont
var preset_id: String = "vermilion"
var _textures: Dictionary = {}

func _init(p_preset: String = "vermilion") -> void:
	_make_fonts()
	set_preset(p_preset)

func _make_fonts() -> void:
	body_font = SystemFont.new()
	body_font.font_names = PackedStringArray(["Noto Sans SC", "Source Han Sans SC", "Microsoft YaHei UI", "PingFang SC", "DengXian", "sans-serif"])
	body_font.font_weight = 500
	display_font = SystemFont.new()
	display_font.font_names = PackedStringArray(["Noto Sans SC", "Source Han Sans SC", "Microsoft YaHei UI", "PingFang SC", "sans-serif"])
	display_font.font_weight = 900
	mono_font = SystemFont.new()
	mono_font.font_names = PackedStringArray(["Bahnschrift", "DIN Alternate", "Consolas", "monospace"])
	mono_font.font_weight = 600

func set_preset(id: String) -> void:
	preset_id = id if PRESETS.has(id) else "vermilion"
	colors = (PRESETS[preset_id] as Dictionary).duplicate(true)
	_textures.clear()

func reset_colors() -> void:
	colors = (PRESETS[preset_id] as Dictionary).duplicate(true)
	_textures.clear()

func set_colors(overrides: Dictionary) -> void:
	var changed := false
	for key in overrides.keys():
		var value = overrides[key]
		if value is Color:
			var k := String(key)
			if not colors.has(k) or not (colors[k] as Color).is_equal_approx(value):
				colors[k] = value
				changed = true
	if changed:
		_textures.clear()

func color(key: String) -> Color:
	if colors.has(key):
		return colors[key]
	return Color.MAGENTA

func with_alpha(key: String, alpha: float) -> Color:
	var c := color(key)
	c.a = alpha
	return c

func mix(a: String, b: String, t: float) -> Color:
	return color(a).lerp(color(b), t)

func font(kind: String = "body") -> Font:
	if kind == "display":
		return display_font
	if kind == "mono":
		return mono_font
	return body_font

func _box(bg: Color, radius: int, border: Color = Color.TRANSPARENT, bw: int = 0, pad_x: int = 16, pad_y: int = 12) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	if bw > 0:
		sb.set_border_width_all(bw)
		sb.border_color = border
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb

func _surface_box(bg: Color, radius: int = 2, border: Color = Color.TRANSPARENT, bw: int = 1, pad_x: int = 16, pad_y: int = 12) -> StyleBoxFlat:
	var sb := _box(bg, radius, border, bw, pad_x, pad_y)
	sb.draw_center = false
	return sb

func pill_style(bg_key: String, active: bool = false) -> StyleBoxFlat:
	var border_col := color("gold") if active else with_alpha("line", 0.42)
	return _box(color(bg_key), 2, border_col, 1, 11, 4)

func panel_style(kind: String) -> StyleBoxFlat:
	var sb: StyleBoxFlat
	match kind:
		"sidebar":
			sb = _surface_box(color("wood_dark"), 0, with_alpha("brass", 0.50), 1, 0, 0)
			sb.border_width_right = 2
			sb.shadow_color = with_alpha("shadow", 0.55)
			sb.shadow_size = 12
		"paper":
			sb = _surface_box(color("steel_dark"), 0, Color.TRANSPARENT, 0, 0, 0)
		"card", "plug_card":
			sb = _surface_box(color("paper_bright"), 3, with_alpha("line_soft", 0.95), 1, 18, 15)
			sb.shadow_color = with_alpha("shadow", 0.46)
			sb.shadow_size = 6
			sb.shadow_offset = Vector2(0, 3)
		"soft":
			sb = _surface_box(color("paper_alt"), 2, with_alpha("line_soft", 0.85), 1, 14, 12)
		"hero":
			sb = _surface_box(color("paper_bright"), 3, color("gold"), 1, 20, 15)
			sb.border_width_left = 5
			sb.shadow_color = with_alpha("shadow", 0.46)
			sb.shadow_size = 7
			sb.shadow_offset = Vector2(0, 3)
		"hero_jade":
			sb = _surface_box(color("paper_bright"), 3, color("jade"), 1, 20, 15)
			sb.border_width_left = 5
			sb.shadow_color = with_alpha("shadow", 0.46)
			sb.shadow_size = 7
			sb.shadow_offset = Vector2(0, 3)
		"selected_card":
			sb = _surface_box(mix("paper_bright", "gold", 0.10), 3, color("gold"), 1, 16, 13)
			sb.border_width_left = 5
			sb.shadow_color = with_alpha("shadow", 0.55)
			sb.shadow_size = 8
			sb.shadow_offset = Vector2(0, 3)
		"warning":
			sb = _surface_box(mix("paper_alt", "warning", 0.15), 2, with_alpha("warning", 0.70), 1, 16, 10)
			sb.border_width_left = 5
		"plug_card_on":
			sb = _surface_box(mix("paper_bright", "jade_deep", 0.28), 3, with_alpha("jade", 0.72), 1, 16, 13)
			sb.border_width_left = 5
			sb.shadow_color = with_alpha("shadow", 0.40)
			sb.shadow_size = 5
			sb.shadow_offset = Vector2(0, 2)
		"plug_card_bad":
			sb = _surface_box(mix("paper_bright", "danger", 0.10), 3, with_alpha("danger", 0.65), 1, 16, 13)
			sb.border_width_left = 5
			sb.shadow_color = with_alpha("shadow", 0.40)
			sb.shadow_size = 5
			sb.shadow_offset = Vector2(0, 2)
		"segment_bg":
			sb = _surface_box(color("steel_dark"), 2, with_alpha("line_soft", 0.85), 1, 4, 3)
		"hud_dark":
			sb = _surface_box(color("wood_dark"), 3, with_alpha("brass", 0.70), 1, 16, 10)
			sb.shadow_color = with_alpha("shadow", 0.62)
			sb.shadow_size = 12
			sb.shadow_offset = Vector2(0, 5)
		"hud_paper", "hud_speed", "hud_control":
			sb = _surface_box(color("steel_dark"), 3, with_alpha("gold", 0.62), 1, 16, 12)
			sb.shadow_color = with_alpha("shadow", 0.68)
			sb.shadow_size = 13
			sb.shadow_offset = Vector2(0, 5)
		"hud_pill":
			sb = _surface_box(color("steel_dark"), 2, with_alpha("gold", 0.42), 1, 16, 8)
			sb.shadow_color = with_alpha("shadow", 0.55)
			sb.shadow_size = 7
			sb.shadow_offset = Vector2(0, 3)
		"weather":
			sb = _surface_box(color("steel_dark"), 3, with_alpha("gold", 0.72), 1, 0, 0)
			sb.shadow_color = with_alpha("shadow", 0.70)
			sb.shadow_size = 18
			sb.shadow_offset = Vector2(0, 7)
		"weather_row":
			sb = _box(color("paper_alt"), 2, with_alpha("brass", 0.46), 1, 12, 8)
			sb.border_width_left = 3
			sb.shadow_color = with_alpha("shadow", 0.34)
			sb.shadow_size = 3
			sb.shadow_offset = Vector2(0, 1)
		"help_bar":
			sb = _surface_box(color("ink"), 2, with_alpha("line_soft", 0.90), 1, 14, 7)
			sb.shadow_color = with_alpha("shadow", 0.45)
			sb.shadow_size = 5
		"toast":
			sb = _surface_box(color("paper_alt"), 3, with_alpha("gold", 0.75), 1, 18, 10)
			sb.shadow_color = with_alpha("shadow", 0.60)
			sb.shadow_size = 10
		"shell":
			sb = _surface_box(color("wood_dark"), 4, with_alpha("brass", 0.85), 2, 14, 14)
			sb.shadow_color = with_alpha("shadow", 0.78)
			sb.shadow_size = 28
			sb.shadow_offset = Vector2(0, 12)
		"sidebar_card":
			sb = _surface_box(color("paper_alt"), 2, with_alpha("gold", 0.38), 1, 14, 11)
		_:
			sb = _surface_box(color("paper_bright"), 3, with_alpha("line_soft", 0.90), 1, 14, 12)
	return sb

func button_style(variant: String, state: String) -> StyleBoxFlat:
	var sb: StyleBoxFlat
	if state == "focus":
		sb = _box(Color.TRANSPARENT, 3, color("gold"), 2, 0, 0)
		sb.draw_center = false
		sb.expand_margin_left = 2.0
		sb.expand_margin_right = 2.0
		sb.expand_margin_top = 2.0
		sb.expand_margin_bottom = 2.0
		return sb
	match variant:
		"nav":
			if state == "pressed":
				sb = _box(color("paper_alt"), 2, color("gold"), 1, 18, 10)
				sb.border_width_left = 5
				sb.shadow_color = with_alpha("shadow", 0.35)
				sb.shadow_size = 4
				sb.shadow_offset = Vector2(0, 2)
			elif state == "hover":
				sb = _box(with_alpha("paper_bright", 0.42), 2, with_alpha("gold", 0.38), 1, 18, 10)
			elif state == "disabled":
				sb = _box(Color.TRANSPARENT, 2, Color.TRANSPARENT, 0, 18, 10)
			else:
				sb = _box(Color.TRANSPARENT, 2, Color.TRANSPARENT, 0, 18, 10)
		"primary":
			if state == "hover":
				sb = _box(color("brass").lightened(0.08), 2, color("brass_dark"), 1, 18, 14)
				sb.border_width_bottom = 3
			elif state == "pressed":
				sb = _box(color("brass_dark"), 2, color("brass_dark"), 1, 18, 14)
				sb.border_width_top = 2
			elif state == "disabled":
				sb = _box(color("paper_alt"), 2, color("line_soft"), 1, 18, 14)
			else:
				sb = _box(color("brass"), 2, color("brass_dark"), 1, 18, 14)
				sb.border_width_bottom = 3
				sb.shadow_color = with_alpha("shadow", 0.50)
				sb.shadow_size = 4
				sb.shadow_offset = Vector2(0, 2)
		"danger":
			if state == "hover":
				sb = _box(color("vermillion").lightened(0.08), 2, color("vermillion_dark"), 1, 18, 14)
				sb.border_width_bottom = 3
			elif state == "pressed":
				sb = _box(color("vermillion_dark"), 2, color("vermillion_dark"), 1, 18, 14)
				sb.border_width_top = 2
			elif state == "disabled":
				sb = _box(color("paper_alt"), 2, color("line_soft"), 1, 18, 14)
			else:
				sb = _box(color("vermillion"), 2, color("vermillion_dark"), 1, 18, 14)
				sb.border_width_bottom = 3
				sb.shadow_color = with_alpha("shadow", 0.50)
				sb.shadow_size = 4
				sb.shadow_offset = Vector2(0, 2)
		"touch", "touch_primary", "touch_danger":
			var border_key := "steel_light"
			var bg := mix("paper_bright", "steel_light", 0.18)
			var pressed_bg := color("paper_alt")
			if variant == "touch_primary":
				bg = color("jade_deep").lerp(color("jade"), 0.42).darkened(0.18)
				pressed_bg = color("jade_deep")
				border_key = "jade"
			elif variant == "touch_danger":
				bg = color("vermillion")
				pressed_bg = color("vermillion_dark")
				border_key = "danger"
			if state == "hover":
				sb = _box(bg.lightened(0.08), 3, color("gold") if variant == "touch" else color(border_key), 1, 12, 11)
				sb.border_width_bottom = 3
				sb.shadow_color = with_alpha("shadow", 0.42)
				sb.shadow_size = 4
				sb.shadow_offset = Vector2(0, 2)
			elif state == "pressed":
				sb = _box(pressed_bg, 3, color("gold") if variant != "touch_danger" else color("danger"), 1, 12, 11)
				sb.border_width_top = 2
			elif state == "disabled":
				sb = _box(color("paper_alt"), 3, color("line_soft"), 1, 12, 11)
			else:
				sb = _box(bg, 3, color(border_key) if variant != "touch" else with_alpha("steel_light", 0.95), 1, 12, 11)
				sb.border_width_bottom = 3
				sb.shadow_color = with_alpha("shadow", 0.48)
				sb.shadow_size = 4
				sb.shadow_offset = Vector2(0, 2)
		"segment":
			if state == "pressed":
				sb = _box(color("paper_bright"), 2, color("gold"), 1, 16, 11)
				sb.shadow_color = with_alpha("shadow", 0.36)
				sb.shadow_size = 3
				sb.shadow_offset = Vector2(0, 1)
			elif state == "hover":
				sb = _box(with_alpha("paper_bright", 0.45), 2, with_alpha("line", 0.35), 1, 16, 11)
			elif state == "disabled":
				sb = _box(Color.TRANSPARENT, 2, Color.TRANSPARENT, 0, 16, 11)
			else:
				sb = _box(Color.TRANSPARENT, 2, Color.TRANSPARENT, 0, 16, 11)
		"chip":
			if state == "pressed":
				sb = _box(color("jade_deep").lerp(color("jade"), 0.30), 3, color("gold"), 1, 14, 9)
				sb.shadow_color = with_alpha("shadow", 0.40)
				sb.shadow_size = 3
				sb.shadow_offset = Vector2(0, 1)
			elif state == "hover":
				sb = _box(color("paper_bright"), 3, with_alpha("gold", 0.62), 1, 14, 9)
			elif state == "disabled":
				sb = _box(color("paper_alt"), 3, color("line_soft"), 1, 14, 9)
			else:
				sb = _box(color("paper_alt"), 3, with_alpha("line_soft", 0.95), 1, 14, 9)
		"ghost":
			if state == "pressed":
				sb = _box(color("paper_alt"), 2, with_alpha("gold", 0.55), 1, 16, 12)
			elif state == "hover":
				sb = _box(with_alpha("paper_alt", 0.70), 2, with_alpha("line_soft", 0.65), 1, 16, 12)
			else:
				sb = _box(Color.TRANSPARENT, 2, Color.TRANSPARENT, 0, 16, 12)
		_:
			if state == "hover":
				sb = _box(color("paper_bright").lightened(0.05), 2, with_alpha("gold", 0.55), 1, 18, 13)
				sb.border_width_bottom = 2
			elif state == "pressed":
				sb = _box(color("paper_alt"), 2, color("gold"), 1, 18, 13)
				sb.border_width_top = 2
			elif state == "disabled":
				sb = _box(color("paper_alt"), 2, color("line_soft"), 1, 18, 13)
			else:
				sb = _box(color("paper_bright"), 2, with_alpha("line_soft", 0.95), 1, 18, 13)
				sb.border_width_bottom = 2
				sb.shadow_color = with_alpha("shadow", 0.34)
				sb.shadow_size = 3
				sb.shadow_offset = Vector2(0, 1)
	return sb

func button_font_color(variant: String, state: String) -> Color:
	if state == "disabled":
		if variant == "nav":
			return with_alpha("text_on_dark_muted", 0.50)
		return color("text_muted")
	match variant:
		"primary":
			return color("ink")
		"danger", "touch_primary", "touch_danger":
			return color("text_on_dark")
		"nav":
			return color("text_on_dark")
		"segment":
			if state == "pressed":
				return color("gold")
			return color("text_on_dark") if state == "hover" else color("text_muted")
		"chip":
			return color("text_on_dark") if (state == "pressed" or state == "hover") else color("text")
		"touch":
			return color("gold") if state == "pressed" else color("text_on_dark")
		"ghost":
			return color("gold") if state == "pressed" else color("text_muted")
		_:
			return color("gold") if state == "pressed" else color("text_on_dark")

func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = body_font
	t.default_font_size = 15
	t.set_font("font", "Label", body_font)
	t.set_color("font_color", "Label", color("text"))
	t.set_font("font", "Button", body_font)
	t.set_font_size("font_size", "Button", 15)
	t.set_color("font_color", "Button", color("text_on_dark"))
	t.set_color("font_hover_color", "Button", color("text_on_dark"))
	t.set_color("font_pressed_color", "Button", color("gold"))
	t.set_color("font_focus_color", "Button", color("text_on_dark"))
	t.set_color("font_disabled_color", "Button", color("text_muted"))
	t.set_stylebox("normal", "Button", button_style("secondary", "normal"))
	t.set_stylebox("hover", "Button", button_style("secondary", "hover"))
	t.set_stylebox("pressed", "Button", button_style("secondary", "pressed"))
	t.set_stylebox("disabled", "Button", button_style("secondary", "disabled"))
	t.set_stylebox("focus", "Button", button_style("secondary", "focus"))
	t.set_font("font", "LineEdit", body_font)
	t.set_color("font_color", "LineEdit", color("text"))
	t.set_stylebox("normal", "LineEdit", _box(color("ink"), 2, color("line_soft"), 1, 12, 8))
	t.set_stylebox("focus", "LineEdit", _box(color("ink"), 2, color("gold"), 2, 12, 8))
	return t

func scrollbar_style(kind: String) -> StyleBoxFlat:
	var sb := _box(Color.TRANSPARENT, 2, Color.TRANSPARENT, 0, 0, 0)
	match kind:
		"scroll":
			sb.bg_color = with_alpha("steel_dark", 0.80)
		"grabber":
			sb.bg_color = with_alpha("brass_dark", 0.85)
		"grabber_highlight":
			sb.bg_color = with_alpha("brass", 0.82)
		"grabber_pressed":
			sb.bg_color = color("gold")
	return sb

func slider_grabber_texture(disabled: bool = false) -> ImageTexture:
	var d := 36
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	img.fill(Color.TRANSPARENT)
	var center := Vector2((d - 1) * 0.5, (d - 1) * 0.5)
	var dark := color("ink")
	var brass_d := color("brass_dark")
	var brass := color("brass")
	var face_d := color("steel_dark")
	var face_l := color("steel_light")
	var mark := color("dial_digit")
	for y in d:
		for x in d:
			var dv := Vector2(x, y) - center
			var dist := dv.length()
			if dist > 17.0:
				continue
			var light := clampf(0.5 - dv.normalized().dot(Vector2(-0.62, -0.78)) * 0.5, 0.0, 1.0)
			var col := dark
			if dist > 14.8:
				col = dark
			elif dist > 12.0:
				col = brass_d.lerp(brass, 0.25 + light * 0.75)
			elif dist > 9.8:
				col = dark.lerp(color("steel_dark"), 0.55)
			else:
				col = face_d.lerp(face_l, 0.18 + light * 0.72)
			if absf(dv.x) <= 6.0 and absf(dv.y) <= 1.15:
				col = col.darkened(0.62)
			if absf(dv.x) <= 0.8 and dv.y <= -4.2 and dv.y >= -8.8:
				col = mark
			if disabled:
				col = Color(0.34, 0.34, 0.34).lerp(col, 0.42)
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)

func material_texture(kind: String) -> ImageTexture:
	if _textures.has(kind):
		return _textures[kind]
	var w := 256
	var h := 192
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	if kind == "dial":
		var c_dark := color("dial_bg")
		var c_mid := color("dial_bg").lerp(color("blue"), 0.22)
		var c_light := color("dial_bg").lerp(color("steel_light"), 0.42)
		for y in h:
			var yf := float(y) / float(h - 1)
			for x in w:
				var xf := float(x) / float(w - 1)
				var dx := xf - 0.5
				var dy := yf - 0.48
				var rr := sqrt(dx * dx * 1.4 + dy * dy)
				var n := float(((x * 374761393 + y * 668265263) & 0xff)) / 255.0 - 0.5
				var v := clampf(1.0 - rr * 1.55 + n * 0.035, 0.0, 1.0)
				var col := c_dark.lerp(c_mid, clampf(v * 1.35, 0.0, 1.0)).lerp(c_light, maxf(v - 0.60, 0.0) * 0.9)
				img.set_pixel(x, y, col)
	else:
		for y in h:
			var yf := float(y) / float(h - 1)
			for x in w:
				var xf := float(x) / float(w - 1)
				var n := float(((x * 374761393 + y * 668265263) & 0xff)) / 255.0 - 0.5
				var col: Color
				if kind == "wood":
					var grain := sin(yf * 188.0 + sin(xf * 13.0 + yf * 7.4) * 3.1 + sin(xf * 27.0 - yf * 3.0) * 0.8)
					var fine := sin(yf * 610.0 + sin(xf * 31.0) * 1.8)
					var broad := 0.5 + 0.5 * sin(yf * 22.0 + sin(xf * 8.0) * 2.5 + 0.6)
					var v := 0.46 + grain * 0.14 + fine * 0.035 + (broad - 0.5) * 0.26 + n * 0.035
					var d := color("wood_dark")
					var m := color("wood")
					var l := color("wood_light")
					col = d.lerp(m, clampf(v * 1.42, 0.0, 1.0)).lerp(l, clampf((v - 0.60) * 1.5, 0.0, 1.0) * 0.62)
				else:
					var d := color("steel_dark")
					var m := color("steel")
					var l := color("steel_light")
					var contrast := 1.0
					if kind == "steel_plate":
						d = color("steel").darkened(0.18)
						m = color("paper_bright")
						l = color("steel_light")
					elif kind == "steel_hud":
						d = color("ink").lerp(color("steel_dark"), 0.55)
						m = color("paper_alt")
						l = color("steel_light")
						contrast = 0.78
					var streak := sin(yf * 410.0 + sin(xf * 7.0) * 1.35) * 0.10 + sin(yf * 96.0 + xf * 2.2) * 0.055
					var long_band := sin(yf * 15.0 + sin(xf * 4.0) * 0.8) * 0.10
					var v2 := 0.42 + (streak + long_band + n * 0.11 + (0.5 - yf) * 0.14 + (xf - 0.5) * 0.04) * contrast
					col = d.lerp(m, clampf(v2 * 1.55, 0.0, 1.0)).lerp(l, clampf((v2 - 0.58) * 1.45, 0.0, 1.0) * 0.66)
				img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_textures[kind] = tex
	return tex

func draw_panel_surface(ci: CanvasItem, rect: Rect2, kind: String) -> void:
	if rect.size.x < 6.0 or rect.size.y < 6.0:
		return
	var r := rect.grow(-1.5)
	match kind:
		"sidebar":
			_fill_surface(ci, r, "wood", color("wood_dark"))
			_draw_wood_planks(ci, r)
			_draw_bevel(ci, r, with_alpha("enamel", 0.11), with_alpha("ink", 0.65))
			ci.draw_line(Vector2(r.end.x - 6.0, r.position.y + 8.0), Vector2(r.end.x - 6.0, r.end.y - 8.0), with_alpha("brass", 0.50), 1.2, true)
			_draw_screw(ci, Vector2(r.position.x + 12.0, r.position.y + 12.0), 2.6)
			_draw_screw(ci, Vector2(r.end.x - 14.0, r.position.y + 12.0), 2.6)
			_draw_screw(ci, Vector2(r.position.x + 12.0, r.end.y - 12.0), 2.6)
			_draw_screw(ci, Vector2(r.end.x - 14.0, r.end.y - 12.0), 2.6)
		"shell":
			_fill_surface(ci, r, "wood", color("wood_dark"))
			_draw_wood_planks(ci, r)
			_draw_bevel(ci, r, with_alpha("enamel", 0.14), with_alpha("ink", 0.75))
			ci.draw_rect(rect.grow(-11.0), with_alpha("brass", 0.58), false, 1.2)
			_draw_screw(ci, Vector2(rect.position.x + 8.0, rect.position.y + 8.0), 2.5)
			_draw_screw(ci, Vector2(rect.end.x - 8.0, rect.position.y + 8.0), 2.5)
			_draw_screw(ci, Vector2(rect.position.x + 8.0, rect.end.y - 8.0), 2.5)
			_draw_screw(ci, Vector2(rect.end.x - 8.0, rect.end.y - 8.0), 2.5)
		"paper":
			_fill_surface(ci, r, "steel_wall", color("steel_dark"))
			_draw_plate_seams(ci, r)
			ci.draw_rect(Rect2(r.position.x + 1.0, r.position.y + 1.0, r.size.x - 2.0, 2.0), with_alpha("steel_light", 0.25), true)
		"card":
			_fill_surface(ci, r, "steel_plate", color("paper_bright"))
			_draw_bevel(ci, r, with_alpha("enamel", 0.12), with_alpha("ink", 0.60))
			_draw_corner_rivets(ci, r, 9.0, 1.7)
		"selected_card":
			_fill_surface(ci, r, "steel_plate", color("paper_bright"))
			ci.draw_rect(r, Color(color("gold"), 0.055), true)
			_draw_bevel(ci, r, with_alpha("enamel", 0.16), with_alpha("ink", 0.65))
			ci.draw_rect(r.grow(-1.0), color("gold"), false, 1.4)
			ci.draw_rect(Rect2(r.position.x + 1.5, r.position.y + 5.0, 4.0, r.size.y - 10.0), color("gold"), true)
			_draw_corner_rivets(ci, r, 12.0, 2.0)
		"hero":
			_fill_surface(ci, r, "steel_plate", color("paper_bright"))
			ci.draw_rect(r, Color(color("gold"), 0.035), true)
			_draw_bevel(ci, r, with_alpha("enamel", 0.15), with_alpha("ink", 0.68))
			ci.draw_rect(Rect2(r.position.x + 1.5, r.position.y + 5.0, 4.0, r.size.y - 10.0), color("gold"), true)
			_draw_corner_rivets(ci, r, 12.0, 2.0)
		"hero_jade":
			_fill_surface(ci, r, "steel_plate", color("paper_bright"))
			ci.draw_rect(r, Color(color("jade"), 0.045), true)
			_draw_bevel(ci, r, with_alpha("enamel", 0.15), with_alpha("ink", 0.68))
			ci.draw_rect(Rect2(r.position.x + 1.5, r.position.y + 5.0, 4.0, r.size.y - 10.0), color("jade"), true)
			_draw_corner_rivets(ci, r, 12.0, 2.0)
		"warning":
			_fill_surface(ci, r, "steel_wall", color("paper_alt"))
			ci.draw_rect(r, Color(color("warning"), 0.08), true)
			_draw_bevel(ci, r, with_alpha("warning", 0.40), with_alpha("ink", 0.60))
			_draw_hazard_strip(ci, Rect2(r.position.x + 1.5, r.position.y + 4.0, 4.0, r.size.y - 8.0))
		"plug_card":
			_fill_surface(ci, r, "steel_plate", color("paper_bright"))
			_draw_bevel(ci, r, with_alpha("enamel", 0.11), with_alpha("ink", 0.60))
			_draw_corner_rivets(ci, r, 9.0, 1.6)
		"plug_card_on":
			_fill_surface(ci, r, "steel_plate", color("paper_bright"))
			ci.draw_rect(r, Color(color("jade"), 0.055), true)
			_draw_bevel(ci, r, with_alpha("jade_bright", 0.25), with_alpha("ink", 0.62))
			ci.draw_rect(Rect2(r.position.x + 1.5, r.position.y + 5.0, 4.0, r.size.y - 10.0), color("jade"), true)
		"plug_card_bad":
			_fill_surface(ci, r, "steel_plate", color("paper_bright"))
			ci.draw_rect(r, Color(color("danger"), 0.06), true)
			_draw_bevel(ci, r, with_alpha("danger", 0.30), with_alpha("ink", 0.62))
			ci.draw_rect(Rect2(r.position.x + 1.5, r.position.y + 5.0, 4.0, r.size.y - 10.0), color("danger"), true)
		"sidebar_card":
			_fill_surface(ci, r, "steel_plate", color("paper_alt"))
			_draw_bevel(ci, r, with_alpha("enamel", 0.12), with_alpha("ink", 0.65))
			_draw_corner_rivets(ci, r, 8.0, 1.5)
		"segment_bg":
			_fill_surface(ci, r, "steel_hud", color("steel_dark"))
			_draw_bevel(ci, r, with_alpha("ink", 0.72), with_alpha("steel_light", 0.22))
		"hud_dark":
			_fill_surface(ci, r, "wood", color("wood_dark"))
			_draw_bevel(ci, r, with_alpha("enamel", 0.15), with_alpha("ink", 0.72))
			ci.draw_rect(Rect2(r.position.x + 6.0, r.end.y - 5.0, r.size.x - 12.0, 1.5), with_alpha("brass", 0.50), true)
			_draw_screw(ci, Vector2(r.position.x + 10.0, r.position.y + 10.0), 2.2)
			_draw_screw(ci, Vector2(r.end.x - 10.0, r.position.y + 10.0), 2.2)
			_draw_screw(ci, Vector2(r.position.x + 10.0, r.end.y - 11.0), 2.2)
			_draw_screw(ci, Vector2(r.end.x - 10.0, r.end.y - 11.0), 2.2)
		"hud_pill":
			_fill_surface(ci, r, "steel_hud", color("steel_dark"))
			_draw_bevel(ci, r, with_alpha("enamel", 0.14), with_alpha("ink", 0.75))
			ci.draw_rect(r.grow(-1.0), with_alpha("brass", 0.25), false, 1.0)
		"hud_paper", "hud_speed":
			_fill_surface(ci, r, "steel_hud", color("steel_dark"))
			_draw_bevel(ci, r, with_alpha("enamel", 0.16), with_alpha("ink", 0.78))
			ci.draw_rect(r.grow(-5.0), with_alpha("brass", 0.30), false, 1.0)
			_draw_speed_gauge(ci, r)
			_draw_corner_rivets(ci, r, 11.0, 2.1)
		"hud_control":
			_fill_surface(ci, r, "steel_hud", color("steel_dark"))
			_draw_bevel(ci, r, with_alpha("enamel", 0.16), with_alpha("ink", 0.78))
			ci.draw_rect(r.grow(-5.0), with_alpha("brass", 0.30), false, 1.0)
			ci.draw_rect(Rect2(r.position.x + 14.0, r.position.y + 3.0, r.size.x - 28.0, 1.5), with_alpha("brass", 0.55), true)
			_draw_corner_rivets(ci, r, 11.0, 2.1)
		"weather":
			_fill_surface(ci, r, "steel_hud", color("steel_dark"))
			_draw_bevel(ci, r, with_alpha("enamel", 0.16), with_alpha("ink", 0.78))
			ci.draw_rect(r.grow(-5.0), with_alpha("brass", 0.42), false, 1.2)
			ci.draw_rect(Rect2(r.position.x + 16.0, r.position.y + 3.0, r.size.x - 32.0, 1.5), with_alpha("brass", 0.55), true)
			_draw_corner_rivets(ci, r, 11.0, 2.1)
		"help_bar":
			_fill_surface(ci, r, "steel_hud", color("ink"))
			_draw_bevel(ci, r, with_alpha("steel_light", 0.25), with_alpha("ink", 0.80))
			_draw_rivet(ci, Vector2(r.position.x + 10.0, r.position.y + r.size.y * 0.5), 1.9)
			_draw_rivet(ci, Vector2(r.end.x - 10.0, r.position.y + r.size.y * 0.5), 1.9)
		"toast":
			_fill_surface(ci, r, "steel_plate", color("paper_alt"))
			_draw_bevel(ci, r, with_alpha("enamel", 0.16), with_alpha("ink", 0.72))
			ci.draw_rect(r.grow(-1.0), with_alpha("gold", 0.72), false, 1.0)
			_draw_corner_rivets(ci, r, 9.0, 1.8)
		_:
			_fill_surface(ci, r, "steel_plate", color("paper_bright"))
			_draw_bevel(ci, r, with_alpha("enamel", 0.12), with_alpha("ink", 0.60))

func _fill_surface(ci: CanvasItem, r: Rect2, tex_kind: String, base: Color) -> void:
	ci.draw_rect(r, base, true)
	if r.size.x >= 8.0 and r.size.y >= 8.0:
		ci.draw_texture_rect(material_texture(tex_kind), r, false)

func _draw_bevel(ci: CanvasItem, r: Rect2, top_col: Color, bottom_col: Color) -> void:
	var a := r.position + Vector2(2.0, 2.0)
	var b := r.end - Vector2(2.0, 2.0)
	ci.draw_line(a, Vector2(b.x, a.y), top_col, 1.0, true)
	ci.draw_line(a, Vector2(a.x, b.y), top_col, 1.0, true)
	ci.draw_line(Vector2(a.x, b.y), b, bottom_col, 1.0, true)
	ci.draw_line(Vector2(b.x, a.y), b, bottom_col, 1.0, true)

func _draw_wood_planks(ci: CanvasItem, r: Rect2) -> void:
	if r.size.y < 240.0:
		return
	var planks := 3
	for i in range(1, planks):
		var y := r.position.y + r.size.y * float(i) / float(planks)
		ci.draw_line(Vector2(r.position.x + 2.0, y), Vector2(r.end.x - 2.0, y), with_alpha("ink", 0.58), 2.0, true)
		ci.draw_line(Vector2(r.position.x + 2.0, y + 2.0), Vector2(r.end.x - 2.0, y + 2.0), with_alpha("wood_light", 0.28), 1.0, true)

func _draw_plate_seams(ci: CanvasItem, r: Rect2) -> void:
	if r.size.x < 360.0 or r.size.y < 260.0:
		return
	var seam_y := r.position.y + 176.0
	while seam_y < r.end.y - 48.0:
		ci.draw_line(Vector2(r.position.x + 6.0, seam_y), Vector2(r.end.x - 6.0, seam_y), with_alpha("ink", 0.42), 1.4, true)
		ci.draw_line(Vector2(r.position.x + 6.0, seam_y + 2.0), Vector2(r.end.x - 6.0, seam_y + 2.0), with_alpha("steel_light", 0.16), 1.0, true)
		seam_y += 176.0
	var sx := r.position.x + r.size.x * 0.73
	ci.draw_line(Vector2(sx, r.position.y + 8.0), Vector2(sx, r.end.y - 8.0), with_alpha("ink", 0.28), 1.2, true)
	ci.draw_line(Vector2(sx + 2.0, r.position.y + 8.0), Vector2(sx + 2.0, r.end.y - 8.0), with_alpha("steel_light", 0.12), 1.0, true)

func _draw_corner_rivets(ci: CanvasItem, r: Rect2, inset: float, radius: float) -> void:
	if r.size.x < inset * 2.0 + 24.0 or r.size.y < inset * 2.0 + 18.0:
		return
	_draw_rivet(ci, r.position + Vector2(inset, inset), radius)
	_draw_rivet(ci, Vector2(r.end.x - inset, r.position.y + inset), radius)
	_draw_rivet(ci, Vector2(r.position.x + inset, r.end.y - inset), radius)
	_draw_rivet(ci, Vector2(r.end.x - inset, r.end.y - inset), radius)

func _draw_rivet(ci: CanvasItem, pos: Vector2, radius: float) -> void:
	ci.draw_circle(pos + Vector2(0.5, 0.8), radius + 0.5, with_alpha("ink", 0.62))
	ci.draw_circle(pos, radius, color("steel_dark").lerp(color("brass_dark"), 0.45))
	ci.draw_circle(pos + Vector2(-radius * 0.26, -radius * 0.28), radius * 0.56, color("brass").lerp(color("steel_light"), 0.35))

func _draw_screw(ci: CanvasItem, pos: Vector2, radius: float) -> void:
	ci.draw_circle(pos + Vector2(0.6, 1.0), radius + 0.7, with_alpha("ink", 0.72))
	ci.draw_circle(pos, radius, color("brass_dark"))
	ci.draw_circle(pos + Vector2(-radius * 0.24, -radius * 0.26), radius * 0.68, color("brass"))
	var ang := 0.55
	var slot := Vector2(cos(ang), sin(ang)) * radius * 0.72
	ci.draw_line(pos - slot, pos + slot, color("ink"), maxf(1.0, radius * 0.46), true)

func _draw_speed_gauge(ci: CanvasItem, r: Rect2) -> void:
	var c := r.position + Vector2(112.0, 132.0)
	var radius := 90.0
	var a0 := deg_to_rad(-166.0)
	var a1 := deg_to_rad(-14.0)
	ci.draw_arc(c, radius, a0, a1, 40, with_alpha("brass", 0.28), 1.7, true)
	ci.draw_arc(c, radius - 9.0, a0 + 0.10, a1 - 0.10, 40, with_alpha("enamel", 0.14), 1.0, true)
	for i in 21:
		var t := float(i) / 20.0
		var ang := lerpf(a0, a1, t)
		var dir := Vector2(cos(ang), sin(ang))
		var major := i % 5 == 0
		var inner := radius - (11.0 if major else 6.0)
		var outer := radius + (3.0 if major else 0.0)
		ci.draw_line(c + dir * inner, c + dir * outer, with_alpha("enamel", 0.32 if major else 0.17), 1.6 if major else 1.0, true)
	var sheen := PackedVector2Array([
		r.position + Vector2(18.0, 30.0),
		r.position + Vector2(106.0, 30.0),
		r.position + Vector2(74.0, 126.0),
		r.position + Vector2(18.0, 126.0),
	])
	ci.draw_colored_polygon(sheen, Color(1.0, 1.0, 1.0, 0.018))

func _draw_hazard_strip(ci: CanvasItem, strip: Rect2) -> void:
	var step := 11.0
	var y := strip.position.y
	while y < strip.end.y - 1.0:
		var h := minf(5.0, strip.end.y - y)
		ci.draw_rect(Rect2(strip.position.x, y, strip.size.x, h), with_alpha("warning", 0.85), true)
		y += step
