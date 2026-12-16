extends RefCounted
## 首页四个入口共用同尺寸的透明 SVG 画布，所有状态保持原始白色。
const ICONS := {
	"route": preload("res://assets/home_glyphs/route.svg"),
	"train": preload("res://assets/home_glyphs/train.svg"),
	"folder": preload("res://assets/home_glyphs/folder.svg"),
	"network": preload("res://assets/home_glyphs/network.svg"),
}

var canvas: CanvasItem
var bounds: Rect2

func _init(target: CanvasItem, center: Vector2, side: float) -> void:
	canvas = target
	if canvas.texture_filter != CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS:
		canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var size := Vector2.ONE * side
	bounds = Rect2(center - size * 0.5, size)

func paint(kind: String) -> void:
	canvas.draw_texture_rect(ICONS[kind], bounds, false)
