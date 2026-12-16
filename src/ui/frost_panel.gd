class_name JHRailFrostPanel
extends PanelContainer
## 圆角灰色毛玻璃容器：保留 PanelContainer 布局，只用自绘矩形承载屏幕模糊着色器。
## theme_ref / surface_kind / set_surface_kind 与旧 IndustrialPanel 接口兼容。

const GLASS_SHADER = preload("res://src/ui/frost_glass.gdshader")

var theme_ref: JHRailMillenniumTheme
var surface_kind: String = "card"
var glass_mat: ShaderMaterial

var _glass_tint := Color(0.30, 0.32, 0.36, 1.0)
var _glass_mix := 0.48
var _glass_alpha := 0.60
var _glass_radius := 22.0
var _glass_blur := 16.0
var _glass_border := 0.28
var _glass_sheen := 0.09

func _init() -> void:
	glass_mat = ShaderMaterial.new()
	glass_mat.shader = GLASS_SHADER
	material = glass_mat
	clip_contents = false
	resized.connect(_on_resized)
	_install_layout_box(14.0, 12.0)
	_apply_preset(surface_kind)
	_push_uniforms()

func configure(kind: String, p_theme: JHRailMillenniumTheme) -> void:
	theme_ref = p_theme
	set_surface_kind(kind)

func set_theme_ref(p_theme: JHRailMillenniumTheme) -> void:
	theme_ref = p_theme

func set_glass(tint_rgb: Color, mix_amount: float, alpha: float, radius: float, blur: float, border: float = 0.28, sheen: float = 0.09) -> void:
	_glass_tint = Color(tint_rgb.r, tint_rgb.g, tint_rgb.b, 1.0)
	_glass_mix = mix_amount
	_glass_alpha = alpha
	_glass_radius = radius
	_glass_blur = blur
	_glass_border = border
	_glass_sheen = sheen
	_push_uniforms()

func set_surface_kind(kind: String) -> void:
	surface_kind = kind
	_apply_preset(kind)
	_install_layout_box(_margin_x_for(kind), _margin_y_for(kind))
	_push_uniforms()
	queue_redraw()

func _install_layout_box(mx: float, my: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	sb.draw_center = false
	sb.border_width_left = 0
	sb.border_width_top = 0
	sb.border_width_right = 0
	sb.border_width_bottom = 0
	sb.content_margin_left = mx
	sb.content_margin_right = mx
	sb.content_margin_top = my
	sb.content_margin_bottom = my
	add_theme_stylebox_override("panel", sb)

func _margin_x_for(kind: String) -> float:
	match kind:
		"home_shell":
			return 26.0
		"home_status":
			return 13.0
		"shell":
			return 14.0
		"hud_dark":
			return 16.0
		"hud_pill":
			return 16.0
		"hud_speed", "hud_control":
			return 17.0
		"help_bar":
			return 14.0
		"toast":
			return 18.0
		"segment_bg":
			return 4.0
		"route_hero", "hero", "hero_jade", "selected_card", "plug_card", "plug_card_on", "plug_card_bad":
			return 18.0
		"soft", "sidebar_card":
			return 14.0
		"warning":
			return 16.0
		_:
			return 16.0

func _margin_y_for(kind: String) -> float:
	match kind:
		"home_shell":
			return 22.0
		"home_status":
			return 10.0
		"shell":
			return 14.0
		"hud_dark":
			return 10.0
		"hud_pill":
			return 8.0
		"hud_speed", "hud_control":
			return 13.0
		"help_bar":
			return 7.0
		"toast":
			return 10.0
		"segment_bg":
			return 3.0
		"route_hero", "hero", "hero_jade", "selected_card", "plug_card", "plug_card_on", "plug_card_bad":
			return 14.0
		"soft", "sidebar_card":
			return 12.0
		"warning":
			return 10.0
		_:
			return 12.0

func _apply_preset(kind: String) -> void:
	match kind:
		"home_shell":
			set_glass(Color(0.23, 0.25, 0.29), 0.57, 0.72, 32.0, 26.0, 0.36, 0.11)
		"home_status":
			set_glass(Color(0.25, 0.27, 0.31), 0.54, 0.60, 20.0, 18.0, 0.26, 0.07)
		"toast":
			set_glass(Color(0.23, 0.25, 0.29), 0.63, 0.84, 21.0, 18.0, 0.42, 0.10)
		"hud_dark", "sidebar", "hud_speed", "hud_control", "hud_pill", "help_bar", "shell":
			set_glass(Color(0.23, 0.25, 0.29), 0.57, 0.74, 21.0, 18.0, 0.30, 0.09)
		"selected_card":
			set_glass(Color(0.35, 0.39, 0.44), 0.54, 0.68, 22.0, 15.0, 0.58, 0.13)
		"hero", "hero_jade", "route_hero":
			set_glass(Color(0.31, 0.34, 0.39), 0.50, 0.62, 22.0, 15.0, 0.34, 0.11)
		"warning":
			set_glass(Color(0.38, 0.33, 0.31), 0.52, 0.64, 20.0, 14.0, 0.36, 0.08)
		"plug_card_on":
			set_glass(Color(0.30, 0.36, 0.38), 0.52, 0.64, 22.0, 14.0, 0.38, 0.09)
		"plug_card_bad":
			set_glass(Color(0.40, 0.30, 0.30), 0.52, 0.64, 22.0, 14.0, 0.38, 0.08)
		"segment_bg":
			set_glass(Color(0.25, 0.27, 0.31), 0.48, 0.50, 18.0, 14.0, 0.22, 0.05)
		"soft", "sidebar_card":
			set_glass(Color(0.30, 0.32, 0.36), 0.46, 0.55, 18.0, 14.0, 0.24, 0.07)
		"paper":
			set_glass(Color(0.22, 0.24, 0.28), 0.52, 0.62, 26.0, 24.0, 0.24, 0.07)
		_:
			set_glass(Color(0.31, 0.33, 0.37), 0.47, 0.59, 21.0, 15.0, 0.28, 0.09)

func _push_uniforms() -> void:
	if glass_mat == null:
		return
	glass_mat.set_shader_parameter("tint", _glass_tint)
	glass_mat.set_shader_parameter("tint", Color(_glass_tint.r, _glass_tint.g, _glass_tint.b, _glass_mix))
	glass_mat.set_shader_parameter("surface_alpha", _glass_alpha)
	glass_mat.set_shader_parameter("corner_radius", _glass_radius)
	glass_mat.set_shader_parameter("blur_px", _glass_blur)
	glass_mat.set_shader_parameter("border_alpha", _glass_border)
	glass_mat.set_shader_parameter("sheen_strength", _glass_sheen)
	glass_mat.set_shader_parameter("glass_size", Vector2(maxf(size.x, 2.0), maxf(size.y, 2.0)))

func _on_resized() -> void:
	_push_uniforms()
	queue_redraw()

func _draw() -> void:
	if size.x < 1.0 or size.y < 1.0:
		return
	# material 只作用于本容器的自绘，不作用到内容子节点；着色器按 UV/glass_size 自行画圆角。
	draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE, true)
