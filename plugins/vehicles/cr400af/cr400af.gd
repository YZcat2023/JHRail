extends Node3D
## The red wing, belt and window band already exist on the body and both doors.
## Only project the transparent legends; never repaint the shell from a side view.
const ART := "res://plugins/vehicles/cr400af/art/"
# Atlas crop (px), longitudinal centre Z, height above rail, printed width (m).
const MARKS := {
	"CR": [Rect2i(32, 34, 1322, 202), 11.84, 2.305, 2.08],
	"Fuxing": [Rect2i(32, 277, 1452, 267), 4.06, 3.02, 2.28],
	"Speed": [Rect2i(40, 831, 730, 150), 4.10, 0.88, 0.75],
	"Class": [Rect2i(48, 607, 752, 137), 9.10, 1.32, 1.19],
	"Series": [Rect2i(1054, 618, 599, 145), -5.26, 1.26, 0.91],
}
const POSITION := Rect2i(844, 611, 108, 132) # fixed coach suffix 01
const OFFSET := 0.0015
static var _legends: Image
static var _digits: Image
var _labels := {}
var _number := ""

func _ready() -> void:
	_install_front_coupler()
	_fit_details()
	if _labels.is_empty():
		set_body_info({"number": "0207"}, {})

# The garage collects meshes before _ready; driving can also change an existing number.
func set_body_info(body: Dictionary, _formation: Dictionary) -> void:
	_install_front_coupler()
	_fit_details()
	var number := str(body.get("number", "0207")).strip_edges()
	if number == _number and not _labels.is_empty():
		return
	if number.length() != 4 or not number.is_valid_int() or number[0] in ["+", "-"]:
		push_error("CR400AF 车号须为四位数字")
		return
	if _labels.is_empty():
		if _legends == null:
			_legends = _atlas("legends.svg")
		if _digits == null:
			_digits = _atlas("numbers.svg")
		if _legends == null or _digits == null:
			return
		for key in MARKS:
			var source := find_child("band" if key == "CR" else "silver", true, false) as MeshInstance3D
			var material := _project(source, key)
			if material == null:
				push_error("CR400AF 标识定位失败：" + key)
				continue
			_labels[key] = material
			if key not in ["Class", "Series"]:
				_set_ink(material, _legends.get_region(MARKS[key][0]))
	_number = number
	for key in ["Class", "Series"]:
		if _labels.has(key):
			_set_ink(_labels[key], _numbered_label(key))

func _fit_details() -> void:
	preload("optics.gd").install(self)
	preload("interior.gd").install(self)
	preload("roof.gd").install(self)
	preload("bogie.gd").install(self)

func set_exterior_lamp(index: int, enabled: bool) -> void:
	var optics := get_node("FrontLampOptics") as MeshInstance3D
	var material := optics.get_surface_override_material(0) as ShaderMaterial
	material.set_shader_parameter(preload("optics.gd").CHANNELS[index], enabled)

# The two nose leaves close over the stowed head unless another cab mates here.
func _install_front_coupler() -> void:
	if not has_node("FrontCouplerPocket"):
		preload("coupler.gd").fit(self)
		preload("fairing.gd").install(self)

func set_nose_coupled(coupled: bool) -> void:
	_install_front_coupler()
	preload("coupler.gd").pose(get_node("FrontCouplerPocket"), coupled)

func set_sun_height(height: float) -> void:
	var cabin := get_node_or_null("AFInterior")
	if cabin: cabin.set_sun_height(height)

static func _atlas(file: String) -> Image:
	var atlas := Image.new()
	if atlas.load_svg_from_string(FileAccess.get_file_as_string(ART + file)) != OK:
		push_error("CR400AF 无法读取 " + file)
		return null
	return atlas

# Each glyph is already transformed into a 96 x 176 slot in numbers.svg.
# Preserve the narrow 1 and rotated 9, and align both rows to their own cap height.
func _numbered_label(key: String) -> Image:
	var prefix: Rect2i = MARKS[key][0]
	var coach := key == "Class"
	var step := 67 if coach else 74
	var start := prefix.size.x + (34 if coach else 4)
	var end := start + 4 * step
	var label := Image.create(end + (POSITION.size.x if coach else 2), prefix.size.y, false, Image.FORMAT_RGBA8)
	label.blit_rect(_legends, prefix, Vector2i.ZERO)
	for i in 4:
		var glyph := _digits.get_region(Rect2i(int(_number[i]) * 96 + 14, 14, 68, 148))
		glyph.resize(57 if coach else 63, 124 if coach else 136, Image.INTERPOLATE_BILINEAR)
		label.blit_rect(glyph, Rect2i(Vector2i.ZERO, glyph.get_size()), Vector2i(start + i * step, 9 if coach else 4))
	if coach:
		label.blit_rect(_legends, POSITION, Vector2i(end, 4))
	return label

func _set_ink(material: StandardMaterial3D, image: Image) -> void:
	image.fix_alpha_edges()
	image.generate_mipmaps()
	material.albedo_texture = ImageTexture.create_from_image(image)

func _project(source: MeshInstance3D, key: String) -> StandardMaterial3D:
	if source == null:
		return null
	var mark: Array = MARKS[key]
	var centre := Vector2(mark[1], mark[2])
	var size := Vector2(mark[3], 0.0)
	var crop: Rect2i = mark[0]
	size.y = size.x * crop.size.y / crop.size.x
	if key == "Class":
		size.y = 0.14
	elif key == "Series":
		size.y = 0.15
	var xf := source.transform
	var parent := source.get_parent()
	while parent != self:
		xf = parent.transform * xf
		parent = parent.get_parent()
	var arrays := source.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var area := Rect2(centre - size * 0.5, size)
	# Clamp-to-edge still smears ink from smaller mip levels outside the artwork.
	# Trim only the decal copy, keeping its interpolation on the original facets.
	var limits := [
		Plane(Vector3.BACK, area.end.x), Plane(Vector3.FORWARD, -area.position.x),
		Plane(Vector3.UP, area.end.y), Plane(Vector3.DOWN, -area.position.y),
	]
	for idx in range(0, indices.size(), 3):
		var a := xf * points[indices[idx]]
		var b := xf * points[indices[idx + 1]]
		var c := xf * points[indices[idx + 2]]
		var rect := Rect2(Vector2(a.z, a.y), Vector2.ZERO).expand(Vector2(b.z, b.y)).expand(Vector2(c.z, c.y))
		if not area.intersects(rect) or absf(a.x) < 1.45:
			continue
		var side := signf(a.x)
		var normal := (c - a).cross(b - a).normalized()
		if absf(normal.x) < 0.9:
			continue
		# Godot uses clockwise front faces. Both sides must read left-to-right.
		if normal.x * side < 0:
			normal = -normal
			var swap := b
			b = c
			c = swap
		var polygon := PackedVector3Array([a, b, c])
		for plane in limits:
			polygon = Geometry3D.clip_polygon(polygon, plane)
			if polygon.size() < 3:
				break
		for i in range(1, polygon.size() - 1):
			for point: Vector3 in [polygon[0], polygon[i], polygon[i + 1]]:
				verts.append(point + Vector3.RIGHT * side * OFFSET)
				normals.append(normal)
				uvs.append(Vector2(0.5, 0.5) + Vector2((centre.x - point.z) * side, centre.y - point.y) / size)
	if verts.is_empty():
		return null
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = verts
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	var ink := StandardMaterial3D.new()
	ink.resource_name = "CR400AF SVG " + key
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ink.texture_repeat = false
	ink.roughness = 0.58
	mesh.surface_set_material(0, ink)
	var decal := MeshInstance3D.new()
	decal.name = "SVG_" + key
	decal.mesh = mesh
	decal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(decal)
	return ink
