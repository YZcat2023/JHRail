extends SceneTree
## Offline C70 asset bake. Produces the rebuilt three-level base scene and a
## separate blue paint variant; the game never runs this builder.

const SOURCE := "res://plugins/vehicles/c70/c70_source.scn"
const BASE_OUTPUT := "res://plugins/vehicles/c70/lod0.scn"
const BLUE_OUTPUT := "res://plugins/vehicles/c70/blue.scn"
const CONTROLLER := preload("res://plugins/vehicles/c70/c70_wagon.gd")
var _marks: ImageTexture
var _decal_shader: Shader
func _initialize() -> void:
	var source := load(SOURCE) as PackedScene
	if source == null:
		push_error("C70 source scene missing")
		quit(1)
		return
	var model := source.instantiate() as Node3D
	if model == null:
		push_error("C70 source root is not Node3D")
		quit(1)
		return
	var svg := Image.new()
	var svg_error := svg.load_svg_from_string(FileAccess.get_file_as_string("res://plugins/vehicles/c70/paint_marks.svg"))
	if svg_error != OK:
		push_error("C70 paint stencil SVG failed to rasterize")
		model.free()
		quit(1)
		return
	_marks = ImageTexture.create_from_image(svg)
	_decal_shader = load("res://plugins/vehicles/c70/paint_overspray.gdshader") as Shader
	model.free()
	var base := _make_vehicle(source, false)
	var blue := _make_vehicle(source, true)
	var err := _save(base, BASE_OUTPUT)
	if err == OK:
		err = _save(blue, BLUE_OUTPUT)
	base.free()
	blue.free()
	if err != OK:
		push_error("C70 scene bake failed: " + error_string(err))
		quit(1)
		return
	print("C70 rebuilt: LOD0, LOD1, LOD2, blue variant")
	quit()

func _make_vehicle(source: PackedScene, blue_variant: bool) -> Node3D:
	var vehicle := Node3D.new()
	vehicle.name = "C70Blue" if blue_variant else "C70"
	vehicle.set_script(CONTROLLER)
	vehicle.set_meta("blue_variant", blue_variant)
	var full_model := source.instantiate() as Node3D
	var medium := source.instantiate() as Node3D
	var far := source.instantiate() as Node3D
	full_model.name = "LOD0"
	medium.name = "LOD1"
	far.name = "LOD2"
	for model in [full_model, medium, far]:
		_add_bogie_details(model)
		_add_stencils(model)
	vehicle.add_child(full_model)
	vehicle.add_child(medium)
	vehicle.add_child(far)
	_set_lod(full_model, 0)
	_set_lod(medium, 1)
	_set_lod(far, 2)
	_remove_meshes(medium, ["spring", "spring2", "Part_steel", "C70BrakeHanger", "C70BrakeShoe"])
	_remove_meshes(far, ["brake", "knuckle", "rail", "steel", "wgDark", "wgEdge", "wgShade", "wgWorn",
		"k6Edge", "k6Edge2", "spring", "spring2", "Part_steel", "C70BrakeBeam", "C70BrakeHanger",
		"C70BrakeShoe", "coupler", "C70StencilMark"])
	far.visible = false
	medium.visible = false
	full_model.visible = true
	var triangles := [_triangles(full_model), _triangles(medium), _triangles(far)]
	print("C70 ", "blue" if blue_variant else "freight", " LOD triangles=", triangles)
	return vehicle

func _triangles(root: Node3D) -> int:
	var total := 0
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh:
			total += int(mesh.mesh.get_faces().size() / 3)
	return total

func _set_lod(root: Node3D, level: int) -> void:
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mesh.set_meta("lod_level", level)

func _remove_meshes(root: Node3D, names: Array) -> void:
	for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mesh.name in names or (mesh.name.begins_with("C70StencilMark") and "C70StencilMark" in names):
			mesh.get_parent().remove_child(mesh)
			mesh.free()

func _add_stencils(root: Node3D) -> void:
	var body: MeshInstance3D
	for candidate: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if candidate.name == "wgBody":
			body = candidate
			break
	if body == null:
		push_error("C70 side shell node wgBody missing")
		return
	for side in [-1.0, 1.0]:
		var decal := MeshInstance3D.new()
		decal.name = "C70StencilMark_Pos" if side > 0.0 else "C70StencilMark_Neg"
		var quad := QuadMesh.new()
		quad.size = Vector2(1.55, 0.62)
		decal.mesh = quad
		# Place the stencil just beyond the outermost blue side skin. The source
		# mesh is rotated +90 degrees around Y, so the car's length is world Z.
		decal.position = Vector3(side * 1.63, 2.48, 5.35)
		decal.rotation.y = PI * 0.5 * side
		var material := ShaderMaterial.new()
		material.shader = _decal_shader
		material.set_shader_parameter("paint_mask", _marks)
		decal.material_override = material
		decal.set_meta("lod_level", 0)
		root.add_child(decal)

func _add_bogie_details(root: Node3D) -> void:
	var steel := _material(Color("484641"), 0.76, 0.25)
	var bright := _material(Color("77736b"), 0.58, 0.35)
	for bogie_name in ["bogey_A", "bogey_B"]:
		var bogie := root.get_node_or_null(bogie_name) as Node3D
		if bogie == null:
			continue
		for side in [-1.0, 1.0]:
			_add_box(bogie, "C70BrakeBeam", Vector3(1.14, 0.105, 0.09),
				Vector3(0.0, -0.12, side * 1.04), steel)
			_add_box(bogie, "C70BrakeShoe", Vector3(0.19, 0.25, 0.13),
				Vector3(-0.88, -0.10, side * 0.80), bright)
			_add_box(bogie, "C70BrakeShoe", Vector3(0.19, 0.25, 0.13),
				Vector3(0.88, -0.10, side * 0.80), bright)
			_add_rod(bogie, "C70BrakeHanger", Vector3(-0.78, 0.22, side * 0.95),
				Vector3(-0.88, 0.01, side * 0.80), 0.028, bright)
			_add_rod(bogie, "C70BrakeHanger", Vector3(0.78, 0.22, side * 0.95),
				Vector3(0.88, 0.01, side * 0.80), 0.028, bright)
			for x in [-0.35, 0.35]:
				var coil := _coil()
				var spring := MeshInstance3D.new()
				spring.name = "C70Spring"
				spring.mesh = coil
				spring.material_override = bright
				spring.position = Vector3(x, 0.25, side * 0.85)
				bogie.add_child(spring)

func _material(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material

func _add_box(parent: Node3D, title: String, size: Vector3, position: Vector3, material: Material) -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = title
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = material
	mesh.position = position
	parent.add_child(mesh)

func _add_rod(parent: Node3D, title: String, start: Vector3, finish: Vector3, radius: float, material: Material) -> void:
	var axis := finish - start
	var mesh := MeshInstance3D.new()
	mesh.name = title
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = axis.length()
	cylinder.radial_segments = 10
	mesh.mesh = cylinder
	mesh.material_override = material
	mesh.position = (start + finish) * 0.5
	mesh.quaternion = Quaternion(Vector3.UP, axis.normalized())
	parent.add_child(mesh)

func _coil() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var turns := 5
	var steps := turns * 18
	var sides := 7
	for i in steps:
		for j in sides:
			var p00 := _coil_point(i, j, steps, sides)
			var p10 := _coil_point(i + 1, j, steps, sides)
			var p11 := _coil_point(i + 1, j + 1, steps, sides)
			var p01 := _coil_point(i, j + 1, steps, sides)
			for point in [p00, p10, p11, p00, p11, p01]:
				st.add_vertex(point)
	st.generate_normals()
	return st.commit()

func _coil_point(step: int, side: int, steps: int, sides: int) -> Vector3:
	var a := TAU * float(step) / steps
	var b := TAU * float(side) / sides
	var center := Vector3(cos(a) * 0.078, 0.34 * float(step) / steps, sin(a) * 0.078)
	return center + Vector3(cos(a) * cos(b), sin(b), sin(a) * cos(b)) * 0.018

func _save(node: Node3D, path: String) -> Error:
	_set_owners(node, node)
	var packed := PackedScene.new()
	var err := packed.pack(node)
	if err != OK:
		return err
	return ResourceSaver.save(packed, path, ResourceSaver.FLAG_COMPRESS)

func _set_owners(node: Node, owner: Node) -> void:
	for child in node.get_children():
		child.owner = owner
		_set_owners(child, owner)
