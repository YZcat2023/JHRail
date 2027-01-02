extends Node3D
## Cab and identity detail for the DF8B powered vehicle.

const WINDOW_SHADER := preload("res://plugins/vehicles/df8b/df8b_window.gdshader")
const DETAIL_LOD := preload("res://plugins/vehicles/df8b/pilot_lod.gd")
const WARNING_SVG := "res://plugins/vehicles/df8b/electrical_warning.svg"

const FRONT_Z := -10.4537
const PLATE_Y := 2.17
const PLATE_W := 0.84
const PLATE_H := PLATE_W * 75.0 / 336.0
const WARNING_CENTER := Vector2(0.80, 1.90)
const WARNING_WIDTH := 0.36

var _serial := "0001"
var _plate: MeshInstance3D
var _plate_material: StandardMaterial3D
var _front_triangles: Dictionary = {}

func _ready() -> void:
	_apply_25g_glass()
	_cache_front_surfaces()
	_build_cab()
	_plate = get_node_or_null("EditableDF8BNumberPlate") as MeshInstance3D
	if _plate != null:
		_plate_material = _plate.material_override as StandardMaterial3D
		_serial = str(_plate.get_meta("body_number", _serial))
	if _plate == null:
		_build_number_plate(_serial)
	_build_front_optics()
	_build_warning_mark()

func _cache_front_surfaces() -> void:
	_front_triangles.clear()
	for surface_name: String in ["blue", "cream"]:
		var triangles: Array = []
		var part := find_child(surface_name, true, false) as MeshInstance3D
		if part == null or part.mesh == null:
			push_error("DF8B: front %s body mesh is missing" % surface_name)
			continue
		var xf := part.transform
		var cursor: Node = part.get_parent()
		while cursor != null and cursor != self:
			if cursor is Node3D:
				xf = (cursor as Node3D).transform * xf
			cursor = cursor.get_parent()
		var arrays := part.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if indices.is_empty():
			indices = PackedInt32Array(range(vertices.size()))
		for i in range(0, indices.size(), 3):
			var p: Vector3 = xf * vertices[indices[i]]
			var q: Vector3 = xf * vertices[indices[i + 1]]
			var r: Vector3 = xf * vertices[indices[i + 2]]
			if (p.z + q.z + r.z) / 3.0 < -9.0:
				triangles.append([p, q, r])
		_front_triangles[surface_name] = triangles

func _front_surface_z(x: float, y: float, surface_name := "blue") -> float:
	var best := INF
	var triangles: Array = _front_triangles.get(surface_name, [])
	for tri: Array in triangles:
		var p: Vector3 = tri[0]
		var q: Vector3 = tri[1]
		var r: Vector3 = tri[2]
		var den := (q.y - r.y) * (p.x - r.x) + (r.x - q.x) * (p.y - r.y)
		if absf(den) < 0.0000001:
			continue
		var u := ((q.y - r.y) * (x - r.x) + (r.x - q.x) * (y - r.y)) / den
		var v := ((r.y - p.y) * (x - r.x) + (p.x - r.x) * (y - r.y)) / den
		var w := 1.0 - u - v
		if minf(u, minf(v, w)) >= -0.00002:
			best = minf(best, u * p.z + v * q.z + w * r.z)
	return best

func _front_point(x: float, y: float, end: int, depth: float, surface_name := "blue") -> Vector3:
	var z := _front_surface_z(x, y, surface_name)
	if not is_finite(z):
		return Vector3(INF, INF, INF)
	return Vector3(x, y, end * (absf(z) + depth))

func _build_warning_mark() -> void:
	if has_node("DF8B_ElectricalWarning"):
		return
	var image := Image.new()
	var source := FileAccess.get_file_as_string(WARNING_SVG)
	if image.load_svg_from_string(source, 1.5) != OK:
		push_error("DF8B: unable to load electrical warning SVG")
		return
	image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.resource_name = "DF8B electrical warning vector decal"
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.texture_repeat = false
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	material.alpha_scissor_threshold = 0.12
	material.cull_mode = BaseMaterial3D.CULL_BACK
	var height := WARNING_WIDTH * 1036.0 / 1882.0
	var columns := 16
	var rows := 8
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	var valid := 0
	for end: int in [-1, 1]:
		for row in rows:
			for column in columns:
				var center_x := WARNING_CENTER.x * end
				var x0 := center_x + WARNING_WIDTH * (float(column) / columns - 0.5)
				var x1 := center_x + WARNING_WIDTH * (float(column + 1) / columns - 0.5)
				var y0 := WARNING_CENTER.y + height * (0.5 - float(row) / rows)
				var y1 := WARNING_CENTER.y + height * (0.5 - float(row + 1) / rows)
				var points: Array[Vector3] = [
					_front_point(x0, y0, end, 0.009, "cream"),
					_front_point(x1, y0, end, 0.009, "cream"),
					_front_point(x1, y1, end, 0.009, "cream"),
					_front_point(x0, y1, end, 0.009, "cream"),
				]
				var okay := true
				for point: Vector3 in points:
					if not is_finite(point.z):
						okay = false
						break
				if not okay:
					continue
				var u0 := float(column) / columns if end > 0 else 1.0 - float(column) / columns
				var u1 := float(column + 1) / columns if end > 0 else 1.0 - float(column + 1) / columns
				var v0 := float(row) / rows
				var v1 := float(row + 1) / rows
				var uvs: Array[Vector2] = [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)]
				var order := [0, 2, 1, 0, 3, 2] if end < 0 else [0, 1, 2, 0, 2, 3]
				for index: int in order:
					st.set_normal(Vector3(0, 0, end))
					st.set_uv(uvs[index])
					st.add_vertex(points[index])
				valid += 1
	var mesh := st.commit()
	if mesh == null or valid == 0:
		push_error("DF8B: electrical warning decal missed the cream front band")
		return
	mesh.resource_name = "DF8B electrical warning decal"
	var decal := MeshInstance3D.new()
	decal.name = "DF8B_ElectricalWarning"
	decal.mesh = mesh
	add_child(decal)
	decal.owner = self

func _build_front_optics() -> void:
	var body := find_child("proc-vehicle-cr-df8b", true, false) as Node3D
	if body == null:
		push_error("DF8B: vehicle body is missing for optical assemblies")
		return
	for old_name in ["bezel", "lampHead", "lampRed"]:
		var old_part := body.get_node_or_null(old_name)
		if old_part != null:
			old_part.free()
	if has_node("DF8B_OpticalAssemblies"):
		return
	var materials := {
		"housing": _optical_material("111923", 1.0, 0.68, 0.16),
		"blue_rim": _optical_material("304b78", 1.0, 0.28, 0.44),
		"steel": _optical_material("a9b1b4", 1.0, 0.27, 0.66),
		"seal": _optical_material("10151b", 1.0, 0.78, 0.04),
		"reflector": _optical_material("c0c5c3", 1.0, 0.22, 0.72),
		"bulb": _optical_material("f1e7cf", 1.0, 0.24, 0.08),
	}
	var clear_lens := _optical_material("dce5e5", 0.52, 0.16, 0.08, true)
	clear_lens.resource_name = "DF8B clear headlamp glass"
	materials["clear_lens"] = clear_lens
	var ruby_lens := _optical_material("8c1720", 0.92, 0.18, 0.04, true)
	ruby_lens.resource_name = "DF8B ruby marker glass"
	materials["ruby_lens"] = ruby_lens
	var levels: Array[ArrayMesh] = []
	for lod in 3:
		levels.append(_make_optics_lod(lod, materials))
	var optics := DETAIL_LOD.new() as MeshInstance3D
	optics.name = "DF8B_OpticalAssemblies"
	optics.mesh = levels[0]
	optics.set("levels", levels)
	optics.set_meta("reference", "DF4 layered optics adapted to DF8B paired lamps")
	add_child(optics)
	optics.owner = self

func _optical_material(color_hex: String, alpha: float, roughness: float, metallic: float, transparent := false) -> StandardMaterial3D:
	var color := Color(color_hex)
	color.a = alpha
	var material := _material(color, roughness, metallic)
	material.cull_mode = BaseMaterial3D.CULL_BACK
	if transparent:
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.resource_name = "DF8B optic " + color_hex
	return material

func _make_optics_lod(lod: int, materials: Dictionary) -> ArrayMesh:
	var batches := {}
	var segments: int = [20, 12, 8][lod]
	var corners: int = [5, 4, 3][lod]
	for end: int in [-1, 1]:
		for center_x: float in [-0.89, 0.89]:
			var outer := _rounded_loop(center_x, 2.17, 0.276, 0.151, 0.052, corners)
			var inner := _rounded_loop(center_x, 2.17, 0.250, 0.125, 0.035, corners)
			_add_optic_fill(batches, "housing", outer, end, 0.003, materials)
			_add_optic_ring(batches, "blue_rim", outer, inner, end, 0.014, 0.006, materials)
			var cavity := _rounded_loop(center_x, 2.17, 0.238, 0.112, 0.028, corners)
			_add_optic_ring(batches, "seal", inner, cavity, end, 0.006, 0.004, materials)
			_add_optic_fill(batches, "housing", cavity, end, 0.004, materials)
		for center_x: float in [-1.012, -0.765, 0.765, 1.012]:
			var base_z := absf(_front_surface_z(center_x, 2.17))
			if not is_finite(base_z):
				continue
			var red_marker := absf(center_x) < 0.9
			_add_optic_profile(batches, "blue_rim", center_x, 2.17, base_z, end, [
				Vector2(0.088, 0.004), Vector2(0.090, 0.011), Vector2(0.082, 0.018),
				Vector2(0.072, 0.018), Vector2(0.068, 0.011),
			], segments, materials)
			_add_optic_profile(batches, "steel", center_x, 2.17, base_z, end, [
				Vector2(0.069, 0.008), Vector2(0.067, 0.014), Vector2(0.059, 0.014),
				Vector2(0.056, 0.008),
			], segments, materials)
			_add_optic_profile(batches, "seal", center_x, 2.17, base_z, end, [
				Vector2(0.057, 0.008), Vector2(0.053, 0.010), Vector2(0.051, 0.006),
			], segments, materials)
			if red_marker:
				_add_optic_disk(batches, "ruby_lens", center_x, 2.17, base_z, end, 0.049, 0.007, segments, materials)
			else:
				_add_optic_profile(batches, "reflector", center_x, 2.17, base_z, end, [
					Vector2(0.051, 0.006), Vector2(0.044, 0.004), Vector2(0.030, 0.014),
					Vector2(0.017, 0.018),
				], segments, materials)
				_add_optic_disk(batches, "bulb", center_x, 2.17, base_z, end, 0.017, 0.018, segments, materials)
			var lens_key := "ruby_lens" if red_marker else "clear_lens"
			_add_optic_profile(batches, lens_key, center_x, 2.17, base_z, end, [
				Vector2(0.056, 0.009), Vector2(0.050, 0.023), Vector2(0.039, 0.037),
				Vector2(0.024, 0.047), Vector2(0.010, 0.052),
			], segments, materials)
			_add_optic_disk(batches, lens_key, center_x, 2.17, base_z, end, 0.010, 0.052, segments, materials)
	var mesh := ArrayMesh.new()
	mesh.resource_name = "DF8B optical assemblies LOD%d" % lod
	for key: String in batches:
		var st: SurfaceTool = batches[key]
		st.index()
		st.commit(mesh)
	return mesh

func _rounded_loop(cx: float, cy: float, hx: float, hy: float, radius: float, steps: int) -> Array[Vector2]:
	var centers: Array[Vector2] = [
		Vector2(cx + hx - radius, cy - hy + radius),
		Vector2(cx + hx - radius, cy + hy - radius),
		Vector2(cx - hx + radius, cy + hy - radius),
		Vector2(cx - hx + radius, cy - hy + radius),
	]
	var points: Array[Vector2] = []
	for corner in 4:
		for step in steps:
			var angle := -PI * 0.5 + corner * PI * 0.5 + float(step) * PI * 0.5 / steps
			points.append(centers[corner] + Vector2(cos(angle), sin(angle)) * radius)
	return points

func _optic_point(point: Vector2, end: int, depth: float) -> Vector3:
	var z := _front_surface_z(point.x, point.y)
	return Vector3(point.x, point.y, end * (absf(z) + depth)) if is_finite(z) else Vector3(INF, INF, INF)

func _optic_batch(batches: Dictionary, key: String, materials: Dictionary) -> SurfaceTool:
	if not batches.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(materials[key])
		batches[key] = st
	return batches[key] as SurfaceTool

func _optic_face(batches: Dictionary, key: String, points: Array, outward: Vector3, materials: Dictionary) -> void:
	if points.size() < 3:
		return
	var st := _optic_batch(batches, key, materials)
	var normal: Vector3 = (points[2] - points[0]).cross(points[1] - points[0]).normalized()
	var flip := normal.dot(outward) < 0.0
	if flip:
		normal = -normal
	for i in range(1, points.size() - 1):
		var order := [0, i + 1, i] if flip else [0, i, i + 1]
		for index: int in order:
			st.set_normal(normal)
			st.add_vertex(points[index])

func _add_optic_fill(batches: Dictionary, key: String, loop: Array[Vector2], end: int, depth: float, materials: Dictionary) -> void:
	var points: Array[Vector3] = []
	for p: Vector2 in loop:
		points.append(_optic_point(p, end, depth))
	_optic_face(batches, key, points, Vector3(0, 0, end), materials)

func _add_optic_ring(batches: Dictionary, key: String, outer: Array[Vector2], inner: Array[Vector2], end: int, outer_depth: float, inner_depth: float, materials: Dictionary) -> void:
	for i in outer.size():
		var j := (i + 1) % outer.size()
		var points: Array[Vector3] = [
			_optic_point(outer[i], end, outer_depth),
			_optic_point(outer[j], end, outer_depth),
			_optic_point(inner[j], end, inner_depth),
			_optic_point(inner[i], end, inner_depth),
		]
		_optic_face(batches, key, points, Vector3(0, 0, end), materials)

func _add_optic_profile(batches: Dictionary, key: String, cx: float, cy: float, base_z: float, end: int, rows: Array[Vector2], segments: int, materials: Dictionary) -> void:
	var rings: Array = []
	for row: Vector2 in rows:
		var ring: Array[Vector3] = []
		for i in segments:
			var angle := TAU * float(i) / segments
			ring.append(Vector3(cx + row.x * cos(angle), cy + row.x * sin(angle), end * (base_z + row.y)))
		rings.append(ring)
	for row in range(1, rings.size()):
		for i in segments:
			var j := (i + 1) % segments
			var angle := TAU * (float(i) + 0.5) / segments
			_optic_face(batches, key, [rings[row - 1][i], rings[row - 1][j], rings[row][j], rings[row][i]], Vector3(cos(angle), sin(angle), 0), materials)

func _add_optic_disk(batches: Dictionary, key: String, cx: float, cy: float, base_z: float, end: int, radius: float, depth: float, segments: int, materials: Dictionary) -> void:
	var center := Vector3(cx, cy, end * (base_z + depth))
	for i in segments:
		var a := TAU * float(i) / segments
		var b := TAU * float(i + 1) / segments
		var p := Vector3(cx + radius * cos(a), cy + radius * sin(a), end * (base_z + depth))
		var q := Vector3(cx + radius * cos(b), cy + radius * sin(b), end * (base_z + depth))
		_optic_face(batches, key, [center, p, q], Vector3(0, 0, end), materials)

func _apply_25g_glass() -> void:
	var glass := find_child("glass", true, false) as MeshInstance3D
	if glass == null:
		push_error("DF8B: cab glass mesh is missing")
		return
	var mat := ShaderMaterial.new()
	mat.shader = WINDOW_SHADER
	mat.set_shader_parameter("saloon_lit", false)
	glass.material_override = mat
	glass.name = "CabGlass_25GTransmission"
	glass.set_meta("glass_reference", "yz25k/window_transmission.gdshader adapted for DF8B front cab")

func _material(color: Color, roughness := 0.72, metallic := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat

func _box(parent: Node3D, title: String, size: Vector3, pos: Vector3,
		mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.name = title
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

func _cylinder(parent: Node3D, title: String, radius: float, height: float,
		pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 24
	var mi := MeshInstance3D.new()
	mi.name = title
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi

func _torus(parent: Node3D, title: String, inner: float, outer: float,
		pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 32
	mesh.ring_segments = 12
	var mi := MeshInstance3D.new()
	mi.name = title
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation.x = PI * 0.5
	parent.add_child(mi)
	return mi

func _build_cab() -> void:
	if get_node_or_null("CabInterior"):
		return
	var cab := Node3D.new()
	cab.name = "CabInterior"
	add_child(cab)
	cab.set_meta("detail_scope", "driver cab only; roof equipment is untouched")

	var charcoal := _material(Color("20262b"), .84)
	var dashboard := _material(Color("303638"), .78)
	var rubber := _material(Color("171b1e"), .88)
	var steel := _material(Color("555b5e"), .38, .48)
	var dial := _material(Color("171b1e"), .3, .12)
	var ivory := _material(Color("e5dfcb"), .35)
	var red := _material(Color("a92c25"), .48)
	var green := _material(Color("315b42"), .56)

	# Driver console sits behind the two front windows and below the sight line.
	_box(cab, "DeskLowerCabinet", Vector3(1.94,.39,.53), Vector3(0,1.42,-9.05), charcoal)
	_box(cab, "DeskInstrumentSlope", Vector3(1.92,.09,.50), Vector3(0,1.67,-9.20), dashboard,
		Vector3(deg_to_rad(-13),0,0))
	_box(cab, "DeskFrontLip", Vector3(1.98,.09,.10), Vector3(0,1.64,-9.48), rubber)
	_box(cab, "DeskTop", Vector3(1.89,.06,.67), Vector3(0,1.76,-9.03), rubber)

	# Instrument cluster: metal bezels, dark faces, fine pointers, and two colored telltales.
	for i in 5:
		var x := -0.72 + float(i)*.36
		var y := 1.70 if i in [0,4] else 1.73
		_cylinder(cab, "GaugeBezel_%02d"%i, .095,.032,Vector3(x,y,-9.455),steel,Vector3(PI*.5,0,0))
		_cylinder(cab, "GaugeFace_%02d"%i, .074,.034,Vector3(x,y,-9.478),dial,Vector3(PI*.5,0,0))
		_box(cab, "GaugeNeedle_%02d"%i, Vector3(.008,.052,.009),
			Vector3(x + (i-2)*.009,y+.008,-9.503),ivory,Vector3(0,0,deg_to_rad(-18+i*9)))
	for i in 4:
		var x := -.62 + float(i)*.41
		_cylinder(cab, "ControlKnob_%02d"%i,.042,.07,Vector3(x,1.80,-8.85),red if i==0 else green if i==3 else steel)
		_box(cab, "ControlLabel_%02d"%i,Vector3(.17,.018,.08),Vector3(x,1.80,-8.94),ivory)

	# Throttle/brake handles and a handwheel are distinct silhouettes behind the glazing.
	_box(cab,"BrakeStand",Vector3(.20,.12,.25),Vector3(.70,1.84,-8.93),charcoal)
	_cylinder(cab,"BrakeLeverBase",.064,.07,Vector3(.70,1.92,-8.91),steel)
	_box(cab,"BrakeLever",Vector3(.035,.30,.04),Vector3(.70,2.08,-8.91),steel,Vector3(0,0,deg_to_rad(-12)))
	_torus(cab,"DriverHandwheel",.205,.031,Vector3(-.52,1.91,-8.89),steel)
	_box(cab,"HandwheelSpokeV",Vector3(.026,.35,.028),Vector3(-.52,1.91,-8.89),steel)
	_box(cab,"HandwheelSpokeH",Vector3(.35,.026,.028),Vector3(-.52,1.91,-8.89),steel)

	# Seat is offset from the center sight line; low enough to retain both windshield panes.
	_box(cab,"DriverSeatPedestal",Vector3(.10,.42,.12),Vector3(.48,1.16,-8.11),steel)
	_box(cab,"DriverSeatCushion",Vector3(.58,.14,.55),Vector3(.48,1.39,-8.11),rubber)
	_box(cab,"DriverSeatBack",Vector3(.58,.60,.14),Vector3(.48,1.72,-7.88),rubber,Vector3(deg_to_rad(-7),0,0))
	_box(cab,"DriverSeatHeadrest",Vector3(.32,.13,.13),Vector3(.48,2.08,-7.84),rubber)

# DF8B-5450 reference, rectified 336 x 75 plate. All outlines are local,
# so neither OS font metrics nor a minus sign can shift the serial.
const DIGITS := [
	"M20 0Q40 0 40 18V42Q40 60 20 60Q0 60 0 42V18Q0 0 20 0Z M20 9Q10 9 10 18V42Q10 51 20 51Q30 51 30 42V18Q30 9 20 9Z",
	"M6 10L19 1H27V50H37V59H5V50H17V13L6 20Z",
	"M1 18Q1 0 20 0Q39 0 39 17Q39 26 30 33L12 50H39V59H1V51Q1 46 8 40L24 26Q29 22 29 17Q29 9 20 9Q11 9 11 18Z",
	"M1 16Q2 0 20 0Q39 0 39 16Q39 25 31 29Q40 32 40 43Q40 60 20 60Q1 60 0 43H10Q11 51 20 51Q30 51 30 42Q30 33 20 33H14V25H20Q29 25 29 17Q29 9 20 9Q12 9 11 16Z",
	"M23 1H34V39H40V48H34V59H24V48H0V39Z M24 15L10 39H24Z",
	"M3 1H38V10H12L11 24Q15 20 23 20Q40 20 40 39Q40 60 20 60Q2 60 0 44H10Q12 51 20 51Q30 51 30 40Q30 29 21 29Q14 29 11 34L2 33Z",
	"M39 15H29Q28 9 20 9Q10 9 10 22V26Q15 21 23 21Q40 21 40 40Q40 60 20 60Q0 60 0 38V22Q0 0 20 0Q37 0 39 15Z M20 30Q10 30 10 40Q10 51 20 51Q30 51 30 40Q30 30 20 30Z",
	"M1 1H39V10Q21 35 20 59H9Q12 32 28 10H1Z",
	"M20 0Q39 0 39 16Q39 25 31 29Q40 33 40 43Q40 60 20 60Q0 60 0 43Q0 33 9 29Q1 25 1 16Q1 0 20 0Z M20 9Q11 9 11 17Q11 25 20 25Q29 25 29 17Q29 9 20 9Z M20 33Q10 33 10 42Q10 51 20 51Q30 51 30 42Q30 33 20 33Z",
	"M1 45H11Q12 51 20 51Q30 51 30 38V34Q25 39 17 39Q0 39 0 20Q0 0 20 0Q40 0 40 22V38Q40 60 20 60Q3 60 1 45Z M20 9Q10 9 10 20Q10 30 20 30Q30 30 30 20Q30 9 20 9Z"
]

func _number_svg(number: String) -> String:
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="672" height="150" viewBox="0 0 336 75">'
	svg += '<rect width="336" height="75" fill="#c92d2c"/><g fill="#fff7e9" fill-rule="evenodd">'
	svg += '<path d="M7 8H26Q46 8 46 26V49Q46 67 26 67H7Z M17 17V58H26Q36 58 36 49V26Q36 17 26 17Z M53 8H92V17H63V32H87V41H63V67H53Z"/>'
	svg += '<path transform="translate(95 28) scale(.65)" d="%s"/>' % DIGITS[8]
	svg += '<path d="M125 28H138Q150 28 150 38Q150 44 145 47Q151 49 151 56Q151 67 138 67H125Z M132 34V44H138Q143 44 143 39Q143 34 138 34Z M132 50V61H138Q144 61 144 55Q144 50 138 50Z"/>'
	for i in 4:
		svg += '<path transform="translate(%d 7.5)" d="%s"/>' % [155+45*i,DIGITS[int(number[i])]]
	return svg + '</g></svg>'

func _build_number_plate(number: String) -> void:
	_serial = number
	var svg := _number_svg(number)
	var image := Image.new()
	if image.load_svg_from_string(svg,2.0)!=OK:
		push_error("DF8B: unable to rasterize number plate SVG")
		return
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	var mesh := QuadMesh.new()
	mesh.size=Vector2(PLATE_W,PLATE_H)
	_plate_material=StandardMaterial3D.new()
	_plate_material.albedo_texture=texture
	_plate_material.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	_plate_material.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_plate_material.cull_mode=BaseMaterial3D.CULL_BACK
	if _plate==null:
		_plate=MeshInstance3D.new()
		_plate.name="EditableDF8BNumberPlate"
		_plate.position=Vector3(0,PLATE_Y,FRONT_Z)
		_plate.rotation.y=PI
		_plate.set_meta("number_format","DF8B{body.number:04d}")
		add_child(_plate)
	_plate.mesh=mesh
	_plate.material_override=_plate_material
	_plate.set_meta("body_number",number)
	_plate.set_meta("svg_source",svg)

func set_body_info(body_data: Dictionary, _shared: Dictionary) -> void:
	var number := str(body_data.get("number","0001")).strip_edges()
	if number.length()!=4 or not number.is_valid_int() or number.begins_with("-") or number.begins_with("+"):
		number="0001"
	_build_number_plate(number)
