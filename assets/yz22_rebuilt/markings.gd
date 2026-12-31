extends RefCounted

## YZ22-only vector markings.  This file intentionally does not depend on the
## YZ25K/YZ25G marking library: the 22 series has its own glyph layout and its
## default service grade is green 普快.
const SIGN_DIR := "res://assets/yz22_rebuilt/signs/"
const INK := "#f6d765"
const DEFAULT_GREEN := "#2d7d46"
static var cache: Dictionary = {}

static func _body(svg: String) -> String:
	var start := svg.find(">")
	if start < 0:
		return ""
	return svg.substr(start + 1).replace("</svg>", "")

static func _sign(name: String, color := INK) -> String:
	var path := SIGN_DIR + name + ".svg"
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_file_as_string(path).replace(INK, color)

static func _digits(value: String, color := INK) -> String:
	var body := ""
	var advance := 15.0
	for i in value.length():
		var digit := value[i]
		var path := SIGN_DIR + digit + ".svg"
		if not FileAccess.file_exists(path):
			continue
		var glyph := _body(FileAccess.get_file_as_string(path)).replace(INK, color)
		body += '<g transform="translate(%s 0) scale(.86)">%s</g>' % [8.0 + i * advance, glyph]
	var width: float = 16.0 + max(1, value.length()) * advance
	return '<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="96" viewBox="0 0 %s 12">%s</svg>' % [width * 8.0, width, body]

static func _label(value: String, color: String, size := 12.0, weight := "600") -> String:
	var width: float = max(24.0, value.length() * size * .92 + 8.0)
	return '<svg xmlns="http://www.w3.org/2000/svg" width="%s" height="96" viewBox="0 0 %s 12"><text x="%s" y="9" text-anchor="middle" font-family="Source Han Serif SC, Noto Serif CJK SC, SimSun, serif" font-size="%s" font-weight="%s" fill="%s">%s</text></svg>' % [width * 8.0, width, width * .5, size, weight, color, value]

static func _grade(value: String, color := DEFAULT_GREEN) -> String:
	var width := 38.0
	return '<svg xmlns="http://www.w3.org/2000/svg" width="304" height="96" viewBox="0 0 38 12"><rect x="1" y="1" width="36" height="10" rx="1.4" fill="none" stroke="%s" stroke-width=".8"/><text x="19" y="8.8" text-anchor="middle" font-family="Source Han Serif SC, Noto Serif CJK SC, SimSun, serif" font-size="7.2" font-weight="700" fill="%s">%s</text></svg>' % [color, color, value]

static func _sheet(svg: String, width: float) -> QuadMesh:
	var key := [svg, width]
	if cache.has(key):
		return cache[key]
	var image := Image.new()
	if svg.is_empty() or image.load_svg_from_string(svg, 2.0) != OK:
		push_error("无法绘制 YZ22 SVG 标记")
		return null
	image.fix_alpha_edges()
	image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = .52
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var mesh := QuadMesh.new()
	mesh.size = Vector2(width, width * image.get_height() / image.get_width())
	mesh.material = material
	cache[key] = mesh
	return mesh

static func _side(root: Node3D, title: String, svg: String, width: float, side: int, z: float, y: float) -> void:
	var mesh := _sheet(svg, width)
	if mesh == null:
		return
	var item := MeshInstance3D.new()
	item.name = title
	item.mesh = mesh
	item.rotation.y = side * PI / 2.0
	item.position = Vector3(side * 1.568, y, z)
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	item.visibility_range_end = 85.0
	root.add_child(item, true)

static func _end(root: Node3D, title: String, svg: String, width: float, end: int, x: float, y: float) -> void:
	var mesh := _sheet(svg, width)
	if mesh == null:
		return
	var item := MeshInstance3D.new()
	item.name = title
	item.mesh = mesh
	item.rotation.y = 0.0 if end > 0 else PI
	item.position = Vector3(end * x, y, end * 12.754)
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	item.visibility_range_end = 75.0
	root.add_child(item, true)

static func install(root: Node3D, body: Dictionary, shared: Dictionary) -> void:
	var number := str(body.get("number", "471025"))
	var order := str(body.get("order", 1))
	var bureau := str(shared.get("bureau", "京局京段"))
	var grade := str(shared.get("service_level", "普快"))
	var grade_color := str(shared.get("service_color", DEFAULT_GREEN))
	for side in [-1, 1]:
		# Side sheet: model, class, editable number and the 120 km/h stencil.
		_side(root, "Model", _sign("YZ22B"), .82, side, -.72, 2.63)
		_side(root, "Class", _sign("硬座车"), .78, side, .40, 2.63)
		_side(root, "CarNumber", _digits(number), .88, side, 1.55, 2.63)
		_side(root, "Speed", _sign("120km_h"), .62, side, -1.72, 2.63)
		_side(root, "Service", _grade(grade, grade_color), .52, side, .40, 2.37)
		# The small order number is kept separate so body_info can change it.
		_side(root, "Order", _digits(order), .26, side, 2.06, 2.63)
		# End wall: bureau and technical marks are vector text, not a YZ25K decal.
		_end(root, "EndModel", _sign("YZ22B"), .47, side, -.98, 2.72)
		_end(root, "Bureau", _label(bureau, INK, 7.0, "700"), .56, side, -.97, 2.46)
		_end(root, "EndSpeed", _sign("120km_h"), .53, side, -.98, 2.19)
		_end(root, "EndNumber", _digits(number), .62, side, .78, 1.57)
		_end(root, "EndOrder", _digits(order), .22, side, 1.19, 1.10)
		_end(root, "Service", _grade(grade, grade_color), .47, side, .72, 2.74)
