class_name JHRailHomeWidgets
extends RefCounted
## 毛玻璃首页的自绘控件：GlassPanel / GlassButton / HomeTile / IconView。
## 所有玻璃表面都由 home_glass.gdshader 实测屏幕模糊 + 圆角 SDF 生成。

const GLASS_SHADER_PATH := "res://src/ui/home_glass.gdshader"
const HomeGlyph := preload("res://src/ui/home_glyph.gd")
const CONTENT_SHADER_PATH := "res://src/ui/home_content.gdshader"

class Fonts extends RefCounted:
	var ui: FontVariation
	var bold: FontVariation
	var mono: SystemFont

	func _init() -> void:
		ui = preload("res://src/ui/noto_sc.gd").at_weight(500)
		bold = preload("res://src/ui/noto_sc.gd").at_weight(700)
		mono = SystemFont.new()
		mono.font_names = PackedStringArray(["Bahnschrift", "DIN Alternate", "Consolas", "monospace"])
		mono.font_weight = 600


class GlassLayer extends Control:
	var mat: ShaderMaterial
	var base_tint := Color(1.0, 1.0, 1.0, 0.0)
	var base_alpha := 1.0
	var base_radius := 22.0
	var base_blur := 0.0
	var base_border := 0.85
	var base_sheen := 0.25
	var base_desat := 0.0
	var base_bright := 1.0
	var base_refraction := 60.0
	var base_dispersion := 0.03
	var base_zoom := 0.16
	var base_clarity := 1.0
	var fit := 1.0
	var emphasis := 0.0
	var yaw := 0.0
	var pitch := 0.0
	var perspective_dist := 460.0
	var group_warp := false
	var group_center := Vector2.ZERO
	var tile_origin := Vector2.ZERO
	var group_yaw := 0.0
	var group_pitch := 0.0
	var group_dist := 1000.0
	var group_fit := 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		mat = ShaderMaterial.new()
		mat.shader = load(GLASS_SHADER_PATH)
		material = mat
		resized.connect(_push)

	func _draw() -> void:
		if size.x >= 1.0 and size.y >= 1.0:
			draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE, true)

	func apply_look(look: Dictionary) -> void:
		if look.has("tint"):
			base_tint = look["tint"]
		if look.has("alpha"):
			base_alpha = float(look["alpha"])
		if look.has("radius"):
			base_radius = float(look["radius"])
		if look.has("blur"):
			base_blur = float(look["blur"])
		if look.has("border"):
			base_border = float(look["border"])
		if look.has("sheen"):
			base_sheen = float(look["sheen"])
		if look.has("desat"):
			base_desat = float(look["desat"])
		if look.has("bright"):
			base_bright = float(look["bright"])
		if look.has("refraction"):
			base_refraction = float(look["refraction"])
		if look.has("dispersion"):
			base_dispersion = float(look["dispersion"])
		if look.has("zoom"):
			base_zoom = float(look["zoom"])
		if look.has("clarity"):
			base_clarity = float(look["clarity"])
		_push()

	func set_radius(v: float) -> void:
		base_radius = v
		_push()

	func set_blur(v: float) -> void:
		base_blur = v
		_push()

	func set_refraction(v: float) -> void:
		base_refraction = v
		_push()

	func set_fit(v: float) -> void:
		fit = clampf(v, 0.3, 1.0)
		_push()

	func set_emphasis(v: float) -> void:
		emphasis = clampf(v, 0.0, 1.0)
		_push()

	func set_tilt(p_yaw: float, p_pitch: float) -> void:
		if is_equal_approx(yaw, p_yaw) and is_equal_approx(pitch, p_pitch):
			return
		yaw = p_yaw
		pitch = p_pitch
		_push()

	func set_group_warp(origin: Vector2, center: Vector2, gyaw: float, gpitch: float, gdist: float, gfit: float, on: bool) -> void:
		group_warp = on
		tile_origin = origin
		group_center = center
		group_yaw = gyaw
		group_pitch = gpitch
		group_dist = gdist
		group_fit = gfit
		_push()

	func _push() -> void:
		if mat == null:
			return
		mat.set_shader_parameter("rect_size", Vector2(maxf(size.x, 2.0), maxf(size.y, 2.0)))
		mat.set_shader_parameter("tint", base_tint)
		mat.set_shader_parameter("surface_alpha", base_alpha)
		mat.set_shader_parameter("corner_radius", base_radius)
		mat.set_shader_parameter("blur_px", base_blur)
		mat.set_shader_parameter("border_alpha", base_border)
		mat.set_shader_parameter("sheen_strength", base_sheen)
		mat.set_shader_parameter("desaturate", base_desat)
		mat.set_shader_parameter("brightness", base_bright)
		mat.set_shader_parameter("emphasis", emphasis)
		mat.set_shader_parameter("yaw", yaw)
		mat.set_shader_parameter("pitch", pitch)
		mat.set_shader_parameter("perspective_dist", perspective_dist)
		mat.set_shader_parameter("refraction_px", base_refraction)
		mat.set_shader_parameter("dispersion", base_dispersion)
		mat.set_shader_parameter("lens_zoom", base_zoom)
		mat.set_shader_parameter("rim_clarity", base_clarity)
		mat.set_shader_parameter("fit", fit)
		mat.set_shader_parameter("group_warp", 1.0 if group_warp else 0.0)
		mat.set_shader_parameter("group_center", group_center)
		mat.set_shader_parameter("tile_origin", tile_origin)
		mat.set_shader_parameter("group_yaw", group_yaw)
		mat.set_shader_parameter("group_pitch", group_pitch)
		mat.set_shader_parameter("group_dist", group_dist)
		mat.set_shader_parameter("group_fit", group_fit)


class GlassPanel extends PanelContainer:
	var mat: ShaderMaterial
	var base_tint := Color(0.03, 0.04, 0.06, 0.30)
	var base_alpha := 1.0
	var base_radius := 26.0
	var base_blur := 10.0
	var base_border := 0.60
	var base_sheen := 0.25
	var base_desat := 0.0
	var base_bright := 1.0
	var base_refraction := 18.0
	var base_dispersion := 0.025
	var base_zoom := 0.025
	var base_clarity := 1.0
	var emphasis := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		mat = ShaderMaterial.new()
		mat.shader = load(GLASS_SHADER_PATH)
		material = mat
		set_margins(18.0, 14.0)
		resized.connect(_push)
		_push()

	func set_margins(mx: float, my: float) -> void:
		var sb := StyleBoxEmpty.new()
		sb.content_margin_left = mx
		sb.content_margin_right = mx
		sb.content_margin_top = my
		sb.content_margin_bottom = my
		add_theme_stylebox_override("panel", sb)

	func apply_look(look: Dictionary) -> void:
		if look.has("tint"):
			base_tint = look["tint"]
		if look.has("alpha"):
			base_alpha = float(look["alpha"])
		if look.has("radius"):
			base_radius = float(look["radius"])
		if look.has("blur"):
			base_blur = float(look["blur"])
		if look.has("border"):
			base_border = float(look["border"])
		if look.has("sheen"):
			base_sheen = float(look["sheen"])
		if look.has("desat"):
			base_desat = float(look["desat"])
		if look.has("bright"):
			base_bright = float(look["bright"])
		if look.has("refraction"):
			base_refraction = float(look["refraction"])
		if look.has("dispersion"):
			base_dispersion = float(look["dispersion"])
		if look.has("zoom"):
			base_zoom = float(look["zoom"])
		if look.has("clarity"):
			base_clarity = float(look["clarity"])
		if look.has("emph"):
			emphasis = float(look["emph"])
		_push()

	func _draw() -> void:
		if size.x >= 1.0 and size.y >= 1.0:
			draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE, true)

	func _push() -> void:
		if mat == null:
			return
		mat.set_shader_parameter("rect_size", Vector2(maxf(size.x, 2.0), maxf(size.y, 2.0)))
		mat.set_shader_parameter("tint", base_tint)
		mat.set_shader_parameter("surface_alpha", base_alpha)
		mat.set_shader_parameter("corner_radius", base_radius)
		mat.set_shader_parameter("blur_px", base_blur)
		mat.set_shader_parameter("border_alpha", base_border)
		mat.set_shader_parameter("sheen_strength", base_sheen)
		mat.set_shader_parameter("desaturate", base_desat)
		mat.set_shader_parameter("brightness", base_bright)
		mat.set_shader_parameter("emphasis", emphasis)
		mat.set_shader_parameter("refraction_px", base_refraction)
		mat.set_shader_parameter("dispersion", base_dispersion)
		mat.set_shader_parameter("lens_zoom", base_zoom)
		mat.set_shader_parameter("rim_clarity", base_clarity)


class IconView extends Control:
	var kind := "gear"
	var tint := Color(0.95, 0.97, 1.0, 0.95)
	var line_width := 2.2

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_icon(p_kind: String, p_size: float, p_color: Color, p_width: float = 2.2) -> void:
		kind = p_kind
		tint = p_color
		line_width = p_width
		custom_minimum_size = Vector2(p_size, p_size)
		queue_redraw()

	func _draw() -> void:
		if size.x < 2.0 or size.y < 2.0:
			return
		paint(self, kind, size * 0.5, minf(size.x, size.y) * 0.5, tint, line_width)

	static func paint_round_rect(ci: CanvasItem, rect: Rect2, radius: float, col: Color, w: float) -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		sb.draw_center = false
		sb.border_color = col
		var bw := maxi(1, roundi(w))
		sb.border_width_left = bw
		sb.border_width_right = bw
		sb.border_width_top = bw
		sb.border_width_bottom = bw
		sb.set_corner_radius_all(maxi(1, roundi(radius)))
		ci.draw_style_box(sb, rect)

	static func paint(ci: CanvasItem, kind_name: String, c: Vector2, half: float, col: Color, w: float = 2.2) -> void:
		var u := half * 0.88
		match kind_name:
			"route":
				var x0 := c.x - u * 0.62
				var x1 := c.x - u * 0.26
				var x2 := c.x + u * 0.26
				var x3 := c.x + u * 0.62
				ci.draw_line(Vector2(x0, c.y + u), Vector2(x1, c.y - u), col, w, true)
				ci.draw_line(Vector2(x3, c.y + u), Vector2(x2, c.y - u), col, w, true)
				for i in 4:
					var t := 0.12 + 0.25 * float(i)
					var y := lerpf(c.y - u, c.y + u, t)
					var xl := lerpf(x1, x0, t)
					var xr := lerpf(x2, x3, t)
					ci.draw_line(Vector2(xl, y), Vector2(xr, y), col, w * 0.82, true)
			"train":
				paint_round_rect(ci, Rect2(c.x - u * 0.66, c.y - u * 0.36, u * 1.32, u * 1.02), u * 0.22, col, w)
				paint_round_rect(ci, Rect2(c.x - u * 0.42, c.y - u * 0.20, u * 0.84, u * 0.28), u * 0.09, col, w * 0.8)
				ci.draw_circle(Vector2(c.x - u * 0.40, c.y + u * 0.28), u * 0.09, col, true, -1.0, true)
				ci.draw_circle(Vector2(c.x + u * 0.40, c.y + u * 0.28), u * 0.09, col, true, -1.0, true)
				ci.draw_circle(Vector2(c.x - u * 0.38, c.y + u * 0.66), u * 0.13, col, true, -1.0, true)
				ci.draw_circle(Vector2(c.x + u * 0.38, c.y + u * 0.66), u * 0.13, col, true, -1.0, true)
				ci.draw_line(Vector2(c.x - u * 0.18, c.y - u * 0.36), Vector2(c.x, c.y - u * 0.68), col, w * 0.8, true)
				ci.draw_line(Vector2(c.x + u * 0.18, c.y - u * 0.36), Vector2(c.x, c.y - u * 0.68), col, w * 0.8, true)
				ci.draw_line(Vector2(c.x - u * 0.28, c.y - u * 0.68), Vector2(c.x + u * 0.28, c.y - u * 0.68), col, w * 0.8, true)
			"plug":
				ci.draw_line(Vector2(c.x - u * 0.28, c.y - u * 0.82), Vector2(c.x - u * 0.28, c.y - u * 0.42), col, w, true)
				ci.draw_line(Vector2(c.x + u * 0.28, c.y - u * 0.82), Vector2(c.x + u * 0.28, c.y - u * 0.42), col, w, true)
				paint_round_rect(ci, Rect2(c.x - u * 0.52, c.y - u * 0.42, u * 1.04, u * 0.82), u * 0.24, col, w)
				var pts := PackedVector2Array([
					Vector2(c.x, c.y + u * 0.40),
					Vector2(c.x, c.y + u * 0.66),
					Vector2(c.x + u * 0.28, c.y + u * 0.66),
					Vector2(c.x + u * 0.44, c.y + u * 0.50),
				])
				ci.draw_polyline(pts, col, w * 0.9, true)
			"network":
				var p_top := Vector2(c.x, c.y - u * 0.66)
				var p_l := Vector2(c.x - u * 0.68, c.y + u * 0.48)
				var p_r := Vector2(c.x + u * 0.68, c.y + u * 0.48)
				ci.draw_line(p_top, p_l, col, w * 0.9, true)
				ci.draw_line(p_top, p_r, col, w * 0.9, true)
				ci.draw_line(p_l, p_r, col, w * 0.9, true)
				ci.draw_circle(p_top, u * 0.19, col, true, -1.0, true)
				ci.draw_circle(p_l, u * 0.19, col, true, -1.0, true)
				ci.draw_circle(p_r, u * 0.19, col, true, -1.0, true)
			"gear":
				var r_mid := u * 0.62
				for i in 8:
					var a := TAU * float(i) / 8.0
					var d := Vector2(cos(a), sin(a))
					ci.draw_line(c + d * (u * 0.76), c + d * (u * 0.98), col, w * 1.45, true)
				ci.draw_arc(c, r_mid, 0.0, TAU, 32, col, w * 1.15, true)
				ci.draw_arc(c, u * 0.26, 0.0, TAU, 20, col, w, true)
			"menu":
				for i in 3:
					var y := c.y + (float(i) - 1.0) * u * 0.46
					ci.draw_line(Vector2(c.x - u * 0.68, y), Vector2(c.x + u * 0.68, y), col, w * 1.05, true)
			"env":
				var knob_x := [-0.34, 0.30, -0.06]
				for i in 3:
					var y := c.y + (float(i) - 1.0) * u * 0.46
					ci.draw_line(Vector2(c.x - u * 0.72, y), Vector2(c.x + u * 0.72, y), col, w * 0.95, true)
					var kx := c.x + float(knob_x[i]) * u
					ci.draw_circle(Vector2(kx, y), u * 0.19, col, true, -1.0, true)
			"pause":
				paint_round_rect(ci, Rect2(c.x - u * 0.46, c.y - u * 0.60, u * 0.32, u * 1.20), u * 0.08, col, w)
				paint_round_rect(ci, Rect2(c.x + u * 0.14, c.y - u * 0.60, u * 0.32, u * 1.20), u * 0.08, col, w)
			"play":
				ci.draw_colored_polygon(PackedVector2Array([
					Vector2(c.x - u * 0.42, c.y - u * 0.62),
					Vector2(c.x - u * 0.42, c.y + u * 0.62),
					Vector2(c.x + u * 0.62, c.y),
				]), col)
			"mic":
				paint_round_rect(ci, Rect2(c.x - u * 0.26, c.y - u * 0.88, u * 0.52, u * 1.02), u * 0.26, col, w * 0.95)
				ci.draw_arc(Vector2(c.x, c.y - u * 0.02), u * 0.56, 0.15, PI - 0.15, 16, col, w * 0.9, true)
				ci.draw_line(Vector2(c.x, c.y + u * 0.54), Vector2(c.x, c.y + u * 0.90), col, w * 0.9, true)
				ci.draw_line(Vector2(c.x - u * 0.30, c.y + u * 0.90), Vector2(c.x + u * 0.30, c.y + u * 0.90), col, w * 0.9, true)
			"sound":
				ci.draw_colored_polygon(PackedVector2Array([
					Vector2(c.x - u * 0.80, c.y - u * 0.24),
					Vector2(c.x - u * 0.34, c.y - u * 0.24),
					Vector2(c.x + u * 0.12, c.y - u * 0.72),
					Vector2(c.x + u * 0.12, c.y + u * 0.72),
					Vector2(c.x - u * 0.34, c.y + u * 0.24),
					Vector2(c.x - u * 0.80, c.y + u * 0.24),
				]), col)
				for i in 2:
					var r := u * (0.36 + 0.30 * float(i))
					ci.draw_arc(Vector2(c.x + u * 0.10, c.y), r, -0.85, 0.85, 18, col, w * 0.85, true)
			"refresh":
				# 顺时针回转箭头，弧线和箭头使用同一圆心，旋转时不会偏摆。
				var r := u * 0.78
				var end := -0.42
				var tip := c + Vector2.from_angle(end) * r
				ci.draw_arc(c, r, 0.56 - TAU, end, 40, col, w, true)
				ci.draw_polyline(PackedVector2Array([
					tip + Vector2(-0.56, -0.08) * u, tip,
					tip + Vector2(0.02, -0.55) * u,
				]), col, w, true)
			"book":
				# 打开的书：左右两页与中间书脊。
				ci.draw_polyline(PackedVector2Array([
					Vector2(c.x, c.y - u * 0.56),
					Vector2(c.x - u * 0.70, c.y - u * 0.70),
					Vector2(c.x - u * 0.70, c.y + u * 0.46),
					Vector2(c.x, c.y + u * 0.62),
					Vector2(c.x + u * 0.70, c.y + u * 0.46),
					Vector2(c.x + u * 0.70, c.y - u * 0.70),
					Vector2(c.x, c.y - u * 0.56),
				]), col, w, true)
				ci.draw_line(Vector2(c.x, c.y - u * 0.56), Vector2(c.x, c.y + u * 0.62), col, w, true)
			"home":
				ci.draw_polyline(PackedVector2Array([
					Vector2(c.x - u * 0.74, c.y - u * 0.04),
					Vector2(c.x, c.y - u * 0.74),
					Vector2(c.x + u * 0.74, c.y - u * 0.04),
				]), col, w, true)
				paint_round_rect(ci, Rect2(c.x - u * 0.50, c.y - u * 0.04, u * 1.00, u * 0.74), u * 0.12, col, w)
			"trash":
				# 垃圾桶：桶盖、提手与桶身，桶身内两条竖肋。
				ci.draw_line(Vector2(c.x - u * 0.52, c.y - u * 0.56), Vector2(c.x + u * 0.52, c.y - u * 0.56), col, w, true)
				ci.draw_line(Vector2(c.x - u * 0.22, c.y - u * 0.56), Vector2(c.x - u * 0.22, c.y - u * 0.78), col, w * 0.9, true)
				ci.draw_line(Vector2(c.x + u * 0.22, c.y - u * 0.56), Vector2(c.x + u * 0.22, c.y - u * 0.78), col, w * 0.9, true)
				ci.draw_line(Vector2(c.x - u * 0.22, c.y - u * 0.78), Vector2(c.x + u * 0.22, c.y - u * 0.78), col, w * 0.9, true)
				ci.draw_polyline(PackedVector2Array([
					Vector2(c.x - u * 0.40, c.y - u * 0.42),
					Vector2(c.x - u * 0.30, c.y + u * 0.74),
					Vector2(c.x + u * 0.30, c.y + u * 0.74),
					Vector2(c.x + u * 0.40, c.y - u * 0.42),
				]), col, w, true)
				ci.draw_line(Vector2(c.x - u * 0.14, c.y - u * 0.26), Vector2(c.x - u * 0.10, c.y + u * 0.56), col, w * 0.75, true)
				ci.draw_line(Vector2(c.x + u * 0.14, c.y - u * 0.26), Vector2(c.x + u * 0.10, c.y + u * 0.56), col, w * 0.75, true)
			_:
				ci.draw_arc(c, u * 0.80, 0.0, TAU, 28, col, w, true)


class GlassButton extends Button:
	var glass: GlassLayer
	var label: Label
	var icon_view: IconView
	var fonts: Fonts
	var content: MarginContainer
	var row: HBoxContainer
	var _hovered := false
	var _active := false
	var _hover_tween: Tween
	var _scale_tween: Tween
	var base_look: Dictionary = {}
	var _icon_size := 18.0
	var _icon_color := Color(0.94, 0.96, 0.99, 0.94)

	func _init(p_fonts: Fonts = null) -> void:
		fonts = p_fonts
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		text = ""
		for st in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())
		glass = GlassLayer.new()
		glass.show_behind_parent = true
		add_child(glass)
		glass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content = MarginContainer.new()
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(content)
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row = HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 7)
		content.add_child(row)
		icon_view = IconView.new()
		icon_view.visible = false
		icon_view.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(icon_view)
		label = Label.new()
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(label)
		mouse_entered.connect(_on_hover.bind(true))
		mouse_exited.connect(_on_hover.bind(false))
		button_down.connect(_on_button_down)
		button_up.connect(_on_button_up)
		resized.connect(_on_resized)

	func configure(p_text: String, p_icon: String, p_width: float, p_height: float, p_look: Dictionary, p_font_size: int = 14, p_rule_size: int = 18, p_pad: float = 12.0) -> void:
		base_look = p_look.duplicate(true)
		_icon_size = float(p_rule_size)
		custom_minimum_size = Vector2(p_width, p_height)
		glass.apply_look(p_look)
		glass.set_emphasis(0.0)
		label.text = p_text
		if fonts != null:
			label.add_theme_font_override("font", fonts.ui)
			label.add_theme_font_size_override("font_size", p_font_size + 2)
			label.add_theme_color_override("font_color", _icon_color)
		label.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.05, 0.46))
		label.add_theme_constant_override("shadow_offset_x", 0)
		label.add_theme_constant_override("shadow_offset_y", 1)
		label.add_theme_constant_override("shadow_outline_size", 2)
		content.add_theme_constant_override("margin_left", int(p_pad))
		content.add_theme_constant_override("margin_right", int(p_pad))
		content.add_theme_constant_override("margin_top", 0)
		content.add_theme_constant_override("margin_bottom", 0)
		if p_icon != "":
			icon_view.visible = true
			icon_view.set_icon(p_icon, _icon_size, _icon_color, 2.0)
		_apply_emphasis()

	func set_label_text(p_text: String) -> void:
		label.text = p_text

	func set_active(v: bool) -> void:
		_active = v
		_apply_emphasis()

	func _apply_emphasis() -> void:
		var e := 0.42 if _active else 0.0
		if _hovered:
			e = maxf(e, 0.22) + (0.08 if _active else 0.11)
		glass.set_emphasis(clampf(e, 0.0, 0.72))

	func _on_hover(on: bool) -> void:
		_hovered = on
		_apply_emphasis()
		if _scale_tween != null and _scale_tween.is_valid() and _scale_tween.is_running():
			return
		if _hover_tween != null and _hover_tween.is_valid():
			_hover_tween.kill()
		if size.x >= 1.0:
			pivot_offset = size * 0.5
		_hover_tween = create_tween()
		var target := Vector2.ONE * (1.022 if on else 1.0)
		_hover_tween.tween_property(self, "scale", target, 0.13).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	func _on_button_down() -> void:
		if size.x >= 1.0:
			pivot_offset = size * 0.5
		if _scale_tween != null and _scale_tween.is_valid():
			_scale_tween.kill()
		_scale_tween = create_tween()
		_scale_tween.tween_property(self, "scale", Vector2(0.972, 0.972), 0.06).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	func _on_button_up() -> void:
		if _scale_tween != null and _scale_tween.is_valid():
			_scale_tween.kill()
		_scale_tween = create_tween()
		var target := Vector2.ONE * (1.022 if _hovered else 1.0)
		_scale_tween.tween_property(self, "scale", target, 0.12).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	func _on_resized() -> void:
		if _scale_tween == null or not _scale_tween.is_valid() or not _scale_tween.is_running():
			pivot_offset = size * 0.5


class TileContent extends Control:
	var tile

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if tile != null:
			tile.call("_paint_content", self)


class HomeTile extends Control:
	signal activated

	var glass: GlassLayer
	var content: TileContent
	var content_mat: ShaderMaterial
	var fonts: Fonts
	var icon_kind := "route"
	var label_text := ""
	var circular := false
	var active := false
	var hovered := false
	var yaw := 0.0
	var pitch := 0.0
	var base_yaw := 0.0
	var base_pitch := 0.0
	var perspective_dist := 520.0
	var group_warp := false
	var tile_origin := Vector2.ZERO
	var group_center := Vector2.ZERO
	var group_yaw := 0.0
	var group_pitch := 0.0
	var group_dist := 1000.0
	var group_fit := 1.0
	var swing_sign := -1.0
	var _hover_tween: Tween
	var _hover_scale := 1.0
	var _click_tween: Tween
	var _pressed := false
	var _tilt_animating := false

	func _init(p_fonts: Fonts = null) -> void:
		fonts = p_fonts
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		glass = GlassLayer.new()
		add_child(glass)
		glass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content = TileContent.new()
		content.tile = self
		content_mat = ShaderMaterial.new()
		content_mat.shader = load(CONTENT_SHADER_PATH)
		content.material = content_mat
		add_child(content)
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_entered.connect(_on_hover.bind(true))
		mouse_exited.connect(_on_hover.bind(false))
		resized.connect(_on_resized)

	func configure(p_icon: String, p_label: String, p_swing: float, p_look: Dictionary) -> void:
		icon_kind = p_icon
		label_text = p_label
		swing_sign = p_swing
		glass.apply_look(p_look)
		_apply_visual()

	func set_active(v: bool) -> void:
		active = v
		_apply_visual()

	## 首页四块的整体静态透视：统一朝向同一方向（正 yaw = 右侧远去，消失点在右）。
	func set_base_tilt(p_yaw: float, p_pitch: float) -> void:
		base_yaw = p_yaw
		base_pitch = p_pitch
		_push_tilt()

	func total_yaw() -> float:
		return base_yaw + yaw

	func total_pitch() -> float:
		return base_pitch + pitch

	## 四块作为同一平面整体参与透视：共享分组中心/角度与投影参数，由顶点阶段统一投影。
	func set_group_projection(origin: Vector2, center: Vector2, gyaw: float, gpitch: float, gdist: float, gfit: float) -> void:
		group_warp = true
		tile_origin = origin
		group_center = center
		group_yaw = gyaw
		group_pitch = gpitch
		group_dist = gdist
		group_fit = gfit
		glass.set_group_warp(origin, center, gyaw, gpitch, gdist, gfit, true)
		_push_tilt()

	func _apply_visual() -> void:
		var e := 0.0
		if active:
			e = 0.50
		if hovered:
			e = maxf(e, 0.24) + (0.10 if active else 0.14)
		glass.set_emphasis(clampf(e, 0.0, 0.82))
		if content != null:
			content.queue_redraw()

	func _on_resized() -> void:
		if size.x < 1.0 or size.y < 1.0:
			return
		pivot_offset = size * 0.5
		glass.set_radius(size.x * 0.5 if circular else clampf(size.x * 0.19, 20.0, 58.0))
		content_mat.set_shader_parameter("rect_size", size)
		_push_tilt()
		content.queue_redraw()

	func _fit_for_angles(ty: float, tp: float) -> float:
		# 投影后四角的最大外扩量 → 反推收缩系数，确保旋转中的方块不会超出控件矩形被裁切。
		if abs(ty) < 0.0001 and abs(tp) < 0.0001:
			return 1.0
		var half := size * 0.5
		if half.x < 1.0 or half.y < 1.0:
			return 1.0
		var cy := cos(ty)
		var sy := sin(ty)
		var cp := cos(tp)
		var sp := sin(tp)
		var mx := 0.001
		var my := 0.001
		for sx in [-1.0, 1.0]:
			for syv in [-1.0, 1.0]:
				var p := Vector2(half.x * sx, half.y * syv)
				var v := Vector3(p.x * cy, p.y, -p.x * sy)
				var v2 := Vector3(v.x, v.y * cp - v.z * sp, v.y * sp + v.z * cp)
				var w := perspective_dist / maxf(perspective_dist - v2.z, 1.0)
				mx = maxf(mx, absf(v2.x * w))
				my = maxf(my, absf(v2.y * w))
		return clampf(minf(half.x / mx, half.y / my), 0.30, 1.0)

	func _fit_for_tilt() -> float:
		return _fit_for_angles(total_yaw(), total_pitch())

	func _push_tilt() -> void:
		if group_warp:
			# 整组透视下点击单块的 3D 摆动：先按本块中心做局部倾斜（带 fit 收缩防越出格子），再交给整组投影。
			var local_fit := _fit_for_angles(yaw, pitch)
			glass.set_fit(local_fit)
			glass.set_tilt(yaw, pitch)
			content_mat.set_shader_parameter("yaw", yaw)
			content_mat.set_shader_parameter("pitch", pitch)
			content_mat.set_shader_parameter("perspective_dist", perspective_dist)
			content_mat.set_shader_parameter("rect_size", size)
			content_mat.set_shader_parameter("fit", local_fit)
			content_mat.set_shader_parameter("group_warp", 1.0)
			content_mat.set_shader_parameter("group_center", group_center)
			content_mat.set_shader_parameter("tile_origin", tile_origin)
			content_mat.set_shader_parameter("group_yaw", group_yaw)
			content_mat.set_shader_parameter("group_pitch", group_pitch)
			content_mat.set_shader_parameter("group_dist", group_dist)
			content_mat.set_shader_parameter("group_fit", group_fit)
			if size.x >= 1.0:
				var half := size * 0.5
				var rel_center := tile_origin + half - group_center
				var cy := cos(group_yaw)
				var sy := sin(group_yaw)
				var cp := cos(group_pitch)
				var sp := sin(group_pitch)
				var v := Vector3(rel_center.x * cy, rel_center.y, -rel_center.x * sy)
				var v2 := Vector3(v.x, v.y * cp - v.z * sp, v.y * sp + v.z * cp)
				var w := group_dist / maxf(group_dist - v2.z, 1.0)
				pivot_offset = group_center + Vector2(v2.x, v2.y) * w * group_fit - tile_origin
			return
		var f := _fit_for_tilt()
		var ty := total_yaw()
		var tp := total_pitch()
		glass.set_fit(f)
		glass.set_tilt(ty, tp)
		content_mat.set_shader_parameter("yaw", ty)
		content_mat.set_shader_parameter("pitch", tp)
		content_mat.set_shader_parameter("perspective_dist", perspective_dist)
		content_mat.set_shader_parameter("rect_size", size)
		content_mat.set_shader_parameter("fit", f)
		if _tilt_animating and not group_warp:
			# 抵消 fit 的收缩：以静态基础透视的 fit 为基准，视觉大小保持不变且不超出控件矩形。
			# 整组透视下不做 scale 补偿：scale 会连整组投影一起放大，反而把方块推出自己的格子。
			var base_f := _fit_for_angles(base_yaw, base_pitch)
			scale = Vector2.ONE * (0.985 * base_f / maxf(f, 0.30)) * _hover_scale

	func _click_running() -> bool:
		return _click_tween != null and _click_tween.is_valid() and _click_tween.is_running()

	func _on_hover(on: bool) -> void:
		hovered = on
		_apply_visual()
		if _click_running():
			return
		if _hover_tween != null and _hover_tween.is_valid():
			_hover_tween.kill()
		if size.x >= 1.0 and not group_warp:
			pivot_offset = size * 0.5
		_hover_scale = 1.028 if on else 1.0
		_hover_tween = create_tween()
		_hover_tween.tween_property(self, "scale", Vector2.ONE * _hover_scale, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_pressed = true
				grab_focus()
			elif _pressed:
				_pressed = false
				if Rect2(Vector2.ZERO, size).has_point(event.position):
					activate()
			accept_event()
		elif event is InputEventKey and event.pressed and not event.echo:
			var ke := event as InputEventKey
			if ke.keycode == KEY_ENTER or ke.keycode == KEY_KP_ENTER or ke.keycode == KEY_SPACE:
				activate()
				accept_event()

	func activate() -> void:
		play_perspective()
		activated.emit()

	func play_perspective() -> void:
		if _hover_tween != null and _hover_tween.is_valid():
			_hover_tween.kill()
		if _click_tween != null and _click_tween.is_valid():
			_click_tween.kill()
		yaw = 0.0
		pitch = 0.0
		_tilt_animating = true
		scale = Vector2.ONE * _hover_scale
		if size.x >= 1.0 and not group_warp:
			# 整组透视下 pivot 由 _push_tilt 按投影中心设置，这里不能覆盖成控件几何中心。
			pivot_offset = size * 0.5
		# 方向与整组消失点相反：点击的方块朝观者这边翻出来，而不是顺着整组透视再往里倒。
		var target_yaw := swing_sign * deg_to_rad(32.0)
		var target_pitch := deg_to_rad(10.0)
		if group_warp:
			# 点击时把本块从整组透视图里扶正 90%（几乎正对观者），再平滑回到整组平面。
			target_yaw = -group_yaw * 0.9
			target_pitch = -group_pitch * 0.9
		# 去程 0.11s 摆出透视，回程 0.30s 用 SINE 平滑收回（不做过冲，避免回弹瞬间越出矩形）。
		# 独立排版时 _push_tilt 每帧按当前倾角算出 fit，并令 scale=0.985/fit，投影后的梯形贴着原方块大小；
		# 整组透视时不做 scale 补偿，只靠 fit 收缩，方块在整组平面里轻轻往里转一下再回到原位。
		_click_tween = create_tween()
		_click_tween.tween_method(_set_yaw, 0.0, target_yaw, 0.11).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_click_tween.parallel().tween_method(_set_pitch, 0.0, target_pitch, 0.11).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_click_tween.tween_method(_set_yaw, target_yaw, 0.0, 0.30).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_click_tween.parallel().tween_method(_set_pitch, target_pitch, 0.0, 0.30).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_click_tween.finished.connect(_on_click_finished)

	func _set_yaw(v: float) -> void:
		yaw = v
		_push_tilt()

	func _set_pitch(v: float) -> void:
		pitch = v
		_push_tilt()

	func _on_click_finished() -> void:
		_click_tween = null
		_tilt_animating = false
		yaw = 0.0
		pitch = 0.0
		scale = Vector2.ONE * _hover_scale
		_push_tilt()

	func _paint_content(ci: Control) -> void:
		if fonts == null or size.x < 2.0 or size.y < 2.0:
			return
		var s := minf(size.x, size.y)
		var col := Color(0.985, 0.992, 1.0, 0.99) if active else Color(0.955, 0.972, 0.992, 0.95)
		if label_text != "":
			HomeGlyph.new(ci, Vector2(size.x * 0.5, size.y * 0.41), s * 0.46).paint(icon_kind)
			var lsize := int(clampf(s * 0.102, 16.0, 34.0))
			var font: Font = fonts.bold if s >= 210.0 else fonts.ui
			var lw := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, lsize).x
			var cy := size.y - clampf(s * 0.118, 26.0, 42.0)
			var ybase := cy + (font.get_ascent(lsize) - font.get_descent(lsize)) * 0.5
			var pos := Vector2((size.x - lw) * 0.5, ybase)
			ci.draw_string_outline(font, pos, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, lsize, 4, Color(0.02, 0.03, 0.05, 0.48))
			ci.draw_string(font, pos, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, lsize, col)
		else:
			IconView.paint(ci, icon_kind, size * 0.5, size.x * 0.235, col, clampf(size.x * 0.034, 2.4, 3.0))
