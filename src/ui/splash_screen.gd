class_name JHRailSplash
extends CanvasLayer
## 开屏：白底 + JHRail 品牌标志。停留一小会儿后整层淡出，露出下方已经打开的毛玻璃首页。
##
## 白底和标志必须“同一层”淡出。以前是白底 ColorRect 和标志贴图各淡一次：
## 标志贴图自带一块不透明白底板，两层叠加后那块底板的不透明度是 2a-a²，
## 屏幕白底已经淡到看得见首页时，标志还顶着一块发白的方框，看起来就是背景先淡、logo 后淡。
## 现在白底和标志由同一张全屏贴图一次合成，整层只有一个 alpha，两者永远同步。

signal finished

const LOGO_TEXTURE := "res://assets/branding/jhrail_logo.svg"
const LOGO_ASPECT := 460.0 / 1100.0
const LOGO_WIDTH_RATIO := 0.38
const HOLD_SECONDS := 0.65
const FADE_OUT_SECONDS := 0.55

## 一次绘制里同时铺白底和标志，保证整层只有一个 alpha 参与混色。
const SPLASH_SHADER := "
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D logo_tex : source_color;
uniform vec2 screen_px = vec2(1600.0, 900.0);
uniform vec2 logo_px = vec2(608.0, 254.2);
// 整层淡出只有这一个 alpha，白底和标志不可能淡到不同步。
uniform float fade = 1.0;

void fragment() {
	vec2 px = SCREEN_UV * screen_px;
	vec2 uv = (px - (screen_px - logo_px) * 0.5) / logo_px;
	vec4 mark = vec4(1.0);
	if (uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0) {
		mark = texture(logo_tex, uv);
	}
	COLOR = vec4(mix(vec3(1.0), mark.rgb, mark.a), fade);
}
"

var root: Control
var surface: ColorRect
var _material: ShaderMaterial
var _tween: Tween
## 当前整层不透明度，仅供淡出补间与调试读取。
var _fade := 1.0

func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.name = "SplashRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)

	surface = ColorRect.new()
	surface.name = "SplashSurface"
	surface.color = Color(1.0, 1.0, 1.0, 1.0)
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_material = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = SPLASH_SHADER
	_material.shader = shader
	_material.set_shader_parameter("logo_tex", load(LOGO_TEXTURE) as Texture2D)
	surface.material = _material
	root.add_child(surface)

	_update_layout()
	if not get_viewport().size_changed.is_connected(_update_layout):
		get_viewport().size_changed.connect(_update_layout)
	_play()

func _update_layout() -> void:
	if _material == null:
		return
	var view_size := get_viewport().get_visible_rect().size
	_material.set_shader_parameter("screen_px", view_size)
	_material.set_shader_parameter("logo_px", _logo_size(view_size))

func _logo_size(view_size: Vector2) -> Vector2:
	var width := view_size.x * LOGO_WIDTH_RATIO
	width = minf(width, view_size.y * 0.6 / LOGO_ASPECT)
	return Vector2(width, width * LOGO_ASPECT)

func _play() -> void:
	_apply_fade(1.0)
	_tween = create_tween()
	_tween.tween_interval(HOLD_SECONDS)
	_tween.tween_method(_apply_fade, 1.0, 0.0, FADE_OUT_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_callback(_finish)

func _apply_fade(value: float) -> void:
	_fade = value
	if _material != null:
		_material.set_shader_parameter("fade", value)

func _finish() -> void:
	finished.emit()
	queue_free()
