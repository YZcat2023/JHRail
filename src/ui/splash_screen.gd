class_name JHRailSplash
extends CanvasLayer
## 开屏：白底 + JHRail 品牌标志。短暂停留后整层淡出，露出下方已经打开的毛玻璃首页。

signal finished

const LOGO_TEXTURE := "res://assets/branding/jhrail_logo.svg"
const LOGO_ASPECT := 460.0 / 1100.0
const LOGO_WIDTH_RATIO := 0.38
const HOLD_SECONDS := 0.65
const FADE_OUT_SECONDS := 0.55

var root: Control
var backdrop: ColorRect
var logo: TextureRect
var _tween: Tween

func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.name = "SplashRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)

	backdrop = ColorRect.new()
	backdrop.name = "SplashBackdrop"
	backdrop.color = Color(1.0, 1.0, 1.0, 1.0)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(backdrop)

	var center := CenterContainer.new()
	center.name = "SplashCenter"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)

	logo = TextureRect.new()
	logo.name = "SplashLogo"
	logo.texture = load(LOGO_TEXTURE) as Texture2D
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(logo)

	_layout()
	if not get_viewport().size_changed.is_connected(_layout):
		get_viewport().size_changed.connect(_layout)
	_play()

func _layout() -> void:
	if logo == null:
		return
	var view_size := get_viewport().get_visible_rect().size
	var width := view_size.x * LOGO_WIDTH_RATIO
	width = minf(width, view_size.y * 0.6 / LOGO_ASPECT)
	logo.custom_minimum_size = Vector2(width, width * LOGO_ASPECT)

func _play() -> void:
	logo.modulate.a = 1.0
	root.modulate.a = 1.0
	_tween = create_tween()
	_tween.tween_interval(HOLD_SECONDS)
	_tween.tween_property(root, "modulate:a", 0.0, FADE_OUT_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_callback(_finish)

func _finish() -> void:
	finished.emit()
	queue_free()
