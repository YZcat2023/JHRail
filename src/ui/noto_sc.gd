extends RefCounted
## 随包分发的完整可变字体。所有界面按字重共享同一套字形，不按菜单用字裁剪。
const FACE: FontFile = preload("res://assets/fonts/NotoSansSC.ttf")
static var _weights: Dictionary[int, FontVariation] = {}

static func at_weight(weight: int) -> FontVariation:
	if not _weights.has(weight):
		var font := FontVariation.new()
		font.base_font = FACE
		font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		_weights[weight] = font
	return _weights[weight]
