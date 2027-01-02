extends Node3D
## UV-project the editable SVG art onto the original side skins.
const ART := "res://plugins/vehicles/cr400af/art/"
const SIDE_HALF := 13.767
const HEIGHT := 4.15
const SVG_NUMBER_X := 16500.0
const SVG_NUMBER_Y := 3020.0
const SVG_NUMBER_SCALE := 3.0
const SVG_NUMBER_STEP := 72.0
const NUMBER_SOURCE_X := [7.0, 115.0, 199.0, 293.0, 392.0, 485.0, 592.0, 684.0, 773.0, 880.0]
const NUMBER_SOURCE_Y := [17.0, 14.0, 17.0, 20.0, 18.0, 20.0, 0.0, 18.0, 20.0, 0.0]

var _body_number := "0207"
var _svg_meshes: Array[MeshInstance3D] = []
var _svg_materials: Array[StandardMaterial3D] = []

func _ready() -> void:
	_install_svg_surfaces()
	_refresh_svg()

func set_body_info(body_data: Dictionary, _formation: Dictionary) -> void:
	var requested := str(body_data.get("number", _body_number)).strip_edges()
	if requested.length() == 4 and requested.is_valid_int():
		_body_number = requested
	if _svg_meshes.is_empty():
		_install_svg_surfaces()
	_refresh_svg()

func _read_svg(name: String) -> String:
	var file := FileAccess.open(ART + name, FileAccess.READ)
	return file.get_as_text() if file else ""

func _paths(source: String) -> Array[String]:
	var result: Array[String] = []
	for line in source.split("\n"):
		var clean := line.strip_edges()
		if clean.begins_with("<path "):
			result.append(clean)
	return result

func _compose_svg() -> String:
	var legend := _read_svg("legends.svg")
	var shell := _read_svg("shell.svg")
	var numbers := _read_svg("numbers.svg")
	if legend.is_empty() or shell.is_empty() or numbers.is_empty():
		push_error("CR400AF SVG 源稿缺失")
		return ""
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="4096" height="640" viewBox="0 0 27534 4200">\n'
	for line in _paths(shell):
		svg += line + "\n"
	for line in _paths(legend):
		svg += line + "\n"
	var number_paths := {}
	for line in _paths(numbers):
		var id_pos := line.find('id="n')
		if id_pos < 0:
			continue
		var digit := line.substr(id_pos + 6, 1)
		number_paths[digit] = line
	for i in _body_number.length():
		var digit := _body_number.substr(i, 1)
		if not number_paths.has(digit):
			continue
		var sy := float(NUMBER_SOURCE_Y[int(digit)])
		var dx := SVG_NUMBER_X + float(i) * SVG_NUMBER_STEP
		var dy := SVG_NUMBER_Y
		var path_data: String = number_paths[digit]
		var transform := ' transform="translate(%f %f) scale(%f) translate(-%f -%f)"' % [dx, dy, SVG_NUMBER_SCALE, float(NUMBER_SOURCE_X[int(digit)]), sy]
		path_data = path_data.insert(path_data.find(" d="), transform)
		svg += path_data + "\n"
	svg += "</svg>"
	return svg

func _install_svg_surfaces() -> void:
	if not _svg_meshes.is_empty():
		return
	for source: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		var has_silver := false
		if source.mesh == null:
			continue
		for surface in source.mesh.get_surface_count():
			var source_material := source.get_active_material(surface)
			if source_material:
				has_silver = has_silver or source_material.resource_name == "silver"
		if not has_silver:
			continue
		var projected := _project_mesh(source)
		if projected == null:
			continue
		var overlay := MeshInstance3D.new()
		overlay.name = "SVG_" + source.name
		overlay.mesh = projected
		overlay.transform = source.transform
		overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var parent := source.get_parent()
		parent.add_child(overlay)
		_svg_meshes.append(overlay)
		var paint := StandardMaterial3D.new()
		paint.resource_name = "CR400AF SVG livery"
		paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		paint.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		paint.cull_mode = BaseMaterial3D.CULL_DISABLED
		paint.roughness = 0.67
		paint.metallic = 0.10
		paint.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
		for surface in projected.get_surface_count():
			projected.surface_set_material(surface, paint)
		_svg_materials.append(paint)

func _project_mesh(source_instance: MeshInstance3D) -> ArrayMesh:
	var source := source_instance.mesh
	var projected := ArrayMesh.new()
	var root_transform := Transform3D.IDENTITY
	var cursor: Node = source_instance
	while cursor != self and cursor is Node3D:
		root_transform = (cursor as Node3D).transform * root_transform
		cursor = cursor.get_parent()
	for surface in source.get_surface_count():
		var source_material := source_instance.get_active_material(surface)
		if source_material == null or source_material.resource_name != "silver":
			continue
		var arrays := source.surface_get_arrays(surface)
		var source_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if source_vertices.is_empty():
			continue
		var source_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var source_indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if source_indices.is_empty():
			source_indices = PackedInt32Array(range(source_vertices.size()))
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var uv := PackedVector2Array()
		var indices := PackedInt32Array()
		for tri in range(0, source_indices.size(), 3):
			var ia := source_indices[tri]
			var ib := source_indices[tri + 1]
			var ic := source_indices[tri + 2]
			var world_a: Vector3 = root_transform * source_vertices[ia]
			var world_b: Vector3 = root_transform * source_vertices[ib]
			var world_c: Vector3 = root_transform * source_vertices[ic]
			var face := (world_b - world_a).cross(world_c - world_a).normalized()
			if absf(face.x) < 0.55:
				continue
			for vi in [ia, ib, ic]:
				var point: Vector3 = source_vertices[vi]
				var root_point: Vector3 = root_transform * point
				var normal: Vector3 = source_normals[vi] if source_normals.size() == source_vertices.size() else face
				var root_normal := root_transform.basis * normal
				point += source_instance.transform.basis.inverse().transposed() * root_normal.normalized() * 0.008
				vertices.append(point)
				normals.append(normal)
				uv.append(Vector2((root_point.z + SIDE_HALF) / (SIDE_HALF * 2.0), (HEIGHT - root_point.y) / HEIGHT))
			indices.append(vertices.size() - 3)
			indices.append(vertices.size() - 2)
			indices.append(vertices.size() - 1)
		if vertices.is_empty():
			continue
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = vertices
		out[Mesh.ARRAY_NORMAL] = normals
		out[Mesh.ARRAY_TEX_UV] = uv
		out[Mesh.ARRAY_INDEX] = indices
		projected.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return projected if projected.get_surface_count() > 0 else null

func _refresh_svg() -> void:
	if _svg_materials.is_empty():
		return
	var image := Image.new()
	var err := image.load_svg_from_string(_compose_svg(), 1.0)
	if err != OK or image.is_empty():
		push_error("CR400AF SVG 贴图解析失败")
		return
	var texture := ImageTexture.create_from_image(image)
	for material in _svg_materials:
		material.albedo_texture = texture
