extends RefCounted
## CR400AF-B 1st class head car, side elevation. Both imported bogeys and the
## wheel_roll/Parts frames use X along the car, Y above axle, Z across the car.
## Build in this frame so the whole suspension follows the bogey on curves.
const FRAME := Color("969995")
const CAST := Color("afb4b4")
const PALE := Color("c6cccf")
const STEEL := Color("85898a")
const POLISHED := Color("ced5d5")
const RUBBER := Color("28282a")
const BLACK := Color("343437")
const DETAIL := "CR400AF_BogieDetail"
static var _meshes := {}

# One indexed surface per finish, shared by both bogeys. Mirroring the drawing
# must also reverse winding. Keep hard edges on the forgings and smooth rings.
class Batch:
	var pos := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var side := 1.0

	func vertex(p: Vector3, n: Vector3, color: Color) -> int:
		var turn := Vector3(side, 1, side)
		pos.append(p * turn)
		normals.append(n * turn)
		colors.append(color)
		return pos.size() - 1

	func tri(a: int, b: int, c: int) -> void:
		var face := (pos[c] - pos[a]).cross(pos[b] - pos[a])
		if face.dot(normals[a] + normals[b] + normals[c]) < 0:
			indices.append_array(PackedInt32Array([a, c, b]))
		else:
			indices.append_array(PackedInt32Array([a, b, c]))

	func mesh(label: String, roughness: float, metallic: float) -> ArrayMesh:
		var data := []
		data.resize(Mesh.ARRAY_MAX)
		data[Mesh.ARRAY_VERTEX] = pos
		data[Mesh.ARRAY_NORMAL] = normals
		data[Mesh.ARRAY_COLOR] = colors
		data[Mesh.ARRAY_INDEX] = indices
		var finish := StandardMaterial3D.new()
		finish.resource_name = label
		finish.vertex_color_use_as_albedo = true
		finish.vertex_color_is_srgb = true
		finish.roughness = roughness
		finish.metallic = metallic
		var result := ArrayMesh.new()
		result.resource_name = label
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
		result.surface_set_material(0, finish)
		return result

	# A radial section given as alternating axial station and radius. The end
	# face can turn back inwards (e.g. the bearing recess and dished wheel).
	func turn(p: Vector3, axis: Vector3, profile: Array, color: Color, count := 12) -> void:
		var u := Vector3.RIGHT if axis.x == 0 else Vector3.UP
		var v := axis.cross(u)
		for k in range(2, profile.size(), 2):
			var near: float = profile[k-2]
			var far: float = profile[k]
			var r: float = profile[k-1]
			var s: float = profile[k+1]
			var base := pos.size()
			for j in count:
				var phase := TAU * j / count
				var spoke := u * cos(phase) + v * sin(phase)
				var n := (spoke * (far-near) + axis * (r-s)).normalized()
				vertex(p + axis * near + spoke * r, n, color)
				vertex(p + axis * far + spoke * s, n, color)
			for j in count:
				var a := base + 2 * j
				var b := base + 2 * ((j+1) % count)
				if r > 0: tri(a, b, a+1)
				if s > 0: tri(b, b+1, a+1)

	func plate(path: Array, z0: float, z1: float, color: Color, end := 1.0) -> void:
		var points := PackedVector2Array()
		for xy: Vector2 in path:
			points.append(Vector2(xy.x * end, xy.y))
		var ids := Geometry2D.triangulate_polygon(points)
		var winding := -1.0 if Geometry2D.is_polygon_clockwise(points) else 1.0
		for z: float in [z0, z1]:
			var start := pos.size()
			for p in points:
				vertex(Vector3(p.x, p.y, z), Vector3.BACK if z == z1 else Vector3.FORWARD, color)
			for i in range(0, ids.size(), 3):
				tri(start + ids[i], start + ids[i+1], start + ids[i+2])
		for j in points.size():
			var a := points[j-1]
			var b := points[j]
			var n := Vector3(b.y-a.y, a.x-b.x, 0).normalized() * winding
			var first := vertex(Vector3(a.x, a.y, z0), n, color)
			vertex(Vector3(a.x, a.y, z1), n, color)
			vertex(Vector3(b.x, b.y, z0), n, color)
			vertex(Vector3(b.x, b.y, z1), n, color)
			tri(first, first+1, first+2)
			tri(first+2, first+1, first+3)

	# Constant diameter hose in a side plane with parallel end ferrules.
	func hose(p: Vector3, a: Vector3, b: Vector3, q: Vector3, radius: float, steps := 9) -> void:
		for j in range(steps+1):
			var t := float(j)/steps
			var c := p.bezier_interpolate(a, b, q, t)
			var tangent := p.bezier_derivative(a, b, q, t).normalized()
			var u := tangent.cross(Vector3.BACK).normalized()
			var v := tangent.cross(u)
			var start := pos.size()
			for i in 6:
				var n := u*cos(TAU*i/6) + v*sin(TAU*i/6)
				vertex(c + n * radius, n, RUBBER)
			if j == 0: continue
			for i in 6:
				var x := start+i
				var y := start+((i+1)%6)
				tri(x-6, y-6, x)
				tri(x, y-6, y)

static func _wheels() -> void:
	var rim := Batch.new()
	var disc := Batch.new()
	var hub := Batch.new()
	for side: float in [-1.0, 1.0]:
		rim.side = side
		disc.side = side
		hub.side = side
		# 920 mm tread and the existing 1.60 m outside width. The inner face
		# closes on the axle; the outer face meets the brake disc at r=.386.
		rim.turn(Vector3.ZERO, Vector3.BACK, [.665,.088, .665,.454, .674,.46, .79,.46], STEEL, 36)
		rim.turn(Vector3.ZERO, Vector3.BACK, [.79,.46, .8,.45, .8,.428], Color("a6937d"), 36)
		rim.turn(Vector3.ZERO, Vector3.BACK, [.8,.428, .795,.416, .795,.382], Color("68635e"), 36)
		disc.turn(Vector3.ZERO, Vector3.BACK, [.794,.386, .818,.386, .825,.377, .825,.194, .817,.156], Color("858280"), 28)
		hub.turn(Vector3.ZERO, Vector3.BACK, [.817,.158, .847,.158, .86,.133, .86,.088], Color("7b7b78"), 16)
	_meshes["Part_tread"] = rim.mesh("AF wheel tread and rim", .46, .53)
	_meshes["Part_brakeDisc"] = disc.mesh("AF wheel disc", .61, .34)
	_meshes["Part_wheel"] = hub.mesh("AF wheel boss", .58, .29)

static func _boot(rubber: Batch, origin: Vector3, axis: Vector3, pitch: float, folds: int) -> void:
	var profile := [0.0, .058]
	for i in folds:
		profile.append_array([(i+.5)*pitch, .076, (i+1)*pitch, .058])
	rubber.turn(origin, axis, profile, RUBBER, 10)

static func _bearing(frame: Batch, rubber: Batch, end: float) -> void:
	# Axlebox, tapered trailing arm, pivot and the flared lower damper bracket.
	frame.plate([Vector2(1.082,-.093), Vector2(1.128,-.146), Vector2(1.365,-.146),
		Vector2(1.403,-.09), Vector2(1.403,.133), Vector2(1.375,.16),
		Vector2(1.105,.16), Vector2(1.082,.133)], .88, 1.119, CAST, end)
	frame.plate([Vector2(.725,-.016), Vector2(.81,-.036), Vector2(1.12,-.079),
		Vector2(1.12,.122), Vector2(.815,.072), Vector2(.725,.064)], .934, 1.084, FRAME, end)
	frame.plate([Vector2(1.09,-.15), Vector2(1.152,-.212), Vector2(1.634,-.205),
		Vector2(1.634,-.154), Vector2(1.394,-.12), Vector2(1.374,-.097),
		Vector2(1.345,-.097), Vector2(1.313,-.122), Vector2(1.176,-.122),
		Vector2(1.137,-.099), Vector2(1.09,-.099)], 1.012, 1.145, PALE, end)
	var axle := Vector3(1.25*end, 0, 0)
	frame.turn(axle, Vector3.BACK, [1.118,.122, 1.142,.11, 1.146,.094, 1.14,.084], STEEL, 16)
	rubber.turn(axle, Vector3.BACK, [1.117,.085, 1.145,.085, 1.15,.075, 1.15,0], BLACK, 16)
	frame.turn(axle, Vector3.BACK, [1.149,.012, 1.157,.012, 1.157,0], POLISHED, 6)
	for dx: float in [-.121, .121]:
		for y: float in [-.119, .126]:
			var z := 1.145 if y < 0 else 1.119
			frame.turn(axle + Vector3(dx,y,z), Vector3.BACK, [0,.021, .01,.021, .016,.016, .016,0], POLISHED, 6)
	# The stepped gaiter reaches the top of the trailing arm support.
	var strut := Vector3(1.475*end, 0, 1.068)
	frame.turn(strut, Vector3.UP, [-.15,.032, -.014,.032, -.014,.066, .018,.066], STEEL, 10)
	_boot(rubber, strut + Vector3.UP*.018, Vector3.UP, .022, 7)
	frame.turn(strut, Vector3.UP, [.172,.066, .204,.066, .204,.042, .304,.042, .304,0], CAST, 10)
	frame.turn(strut + Vector3.UP*.284, Vector3.FORWARD, [0,.042,.11,.042,.11,0], STEEL, 8)
	# Rotation sensor and its lead are fixed to the bearing, not wheel_roll.
	var lead := Vector3(1.334*end,-.029,1.15)
	frame.turn(lead, Vector3.RIGHT*end, [-.022,.021, .045,.021, .045,0], STEEL, 8)
	frame.plate([Vector2(1.57,-.169), Vector2(1.61,-.169), Vector2(1.61,-.114),
		Vector2(1.57,-.114)], 1.105, 1.162, CAST, end)
	rubber.hose(lead, Vector3(1.505*end,-.046,1.16), Vector3(1.79*end,-.363,1.139),
		Vector3(1.634*end,.301,.983), .011, 12)

static func _linkage(frame: Batch, rubber: Batch) -> void:
	# Main casting and pin, then the two mounting clevises. Both horizontal
	# dampers span the same pair of brackets at the reference car's right.
	frame.plate([Vector2(-.717,.14), Vector2(-.678,.008), Vector2(-.43,-.055),
		Vector2(-.292,-.071), Vector2(-.055,-.075), Vector2(.04,.159),
		Vector2(.012,.233), Vector2(-.582,.204)], 1.025, 1.132, FRAME)
	var pivot := Vector3(-.33,.113,0)
	frame.turn(pivot, Vector3.BACK, [1.13,.123, 1.153,.114, 1.153,.097, 1.147,.093, 1.147,0], CAST, 16)
	for end: float in [-1.0, 1.0]:
		var pin := Vector3(.747*end,.024,0)
		frame.plate([Vector2(.658,.223), Vector2(.658,-.026), Vector2(.705,-.065),
			Vector2(.793,-.065), Vector2(.826,-.026), Vector2(.826,.24)], 1.022, 1.105, FRAME, end)
		frame.turn(pin, Vector3.BACK, [1.102,.077, 1.128,.068, 1.128,0], CAST, 12)
		frame.turn(pin, Vector3.BACK, [1.126,.029, 1.145,.029, 1.145,0], STEEL, 6)
	frame.plate([Vector2(-.083,-.13), Vector2(-.038,-.13), Vector2(-.038,.202),
		Vector2(-.104,.21), Vector2(-.104,-.078)], 1.04, 1.265, CAST)
	frame.plate([Vector2(.846,-.131), Vector2(.904,-.131), Vector2(.932,.156),
		Vector2(.89,.19), Vector2(.787,.19), Vector2(.846,.121)], 1.017, 1.265, CAST)
	for y: float in [-.072,.09]:
		var c := Vector3(0,y,1.206)
		frame.turn(c, Vector3.RIGHT, [.059,.049, .154,.049, .154,.062, .17,.062], PALE)
		_boot(rubber, c + Vector3.RIGHT*.17, Vector3.RIGHT, .03, 8)
		frame.turn(c, Vector3.RIGHT, [.41,.061, .433,.061, .433,.056, .727,.056, .738,.047, .738,0], PALE)
		for x: float in [.049, .767]:
			var p := c + Vector3.RIGHT*x
			frame.turn(p, Vector3.UP, [-.027,0, -.027,.051, .027,.051, .027,0], CAST, 8)
			frame.turn(p, Vector3.UP, [-.079,0, -.079,.023, .077,.023, .077,0], POLISHED, 6)
	for y: float in [-.132,.008,.15]:
		for x: float in [.006,.808]:
			frame.plate([Vector2(x-.067,y-.012),Vector2(x+.067,y-.012),
				Vector2(x+.067,y+.012),Vector2(x-.067,y+.012)], 1.149, 1.263, PALE)
	# Flexible brake lines loop below the actuator and back to the frame.
	for offset: float in [0.0,.042]:
		for x: float in [-.362, .354]:
			var p := Vector3(x-.139-offset,.066,1.006+offset)
			var q := Vector3(x+.132+offset,.036,1.03+offset)
			rubber.hose(p, p+Vector3(0,-.411,0), q+Vector3(0,-.345,0), q, .016)
			frame.turn(p, Vector3.DOWN, [.092,.022,.134,.022,.134,.014], STEEL, 6)

# Preserve the actual motors, transverse members, air springs and their seats
# from this AF, excluding the old boxy outboard fittings replaced above.
static func _inner_mesh(node: MeshInstance3D, key: String) -> ArrayMesh:
	var a := node.mesh.surface_get_arrays(0)
	var xyz: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var kept := PackedInt32Array()
	for i in range(0, ids.size(), 3):
		var center := (xyz[ids[i]] + xyz[ids[i+1]] + xyz[ids[i+2]])/3
		if key == "axleBox" and absf(center.z) > .6: continue
		if key == "rubberSpring" and center.y < .21: continue
		if key == "bogieFrame" and absf(center.z) > 1.061: continue
		kept.append_array(ids.slice(i,i+3))
	a[Mesh.ARRAY_INDEX] = kept
	var mesh := ArrayMesh.new()
	mesh.resource_name = "AF inner " + key
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	mesh.surface_set_material(0, node.get_active_material(0))
	return mesh

static func _build() -> void:
	var frame := Batch.new()
	var rubber := Batch.new()
	for side: float in [-1.0, 1.0]:
		frame.side = side
		rubber.side = side
		_bearing(frame, rubber, -1.0)
		_bearing(frame, rubber, 1.0)
		_linkage(frame, rubber)
	_meshes["AFLinkage"] = frame.mesh("AF bearing, brackets and dampers", .48, .24)
	_meshes["AFGaiters"] = rubber.mesh("AF boots and pipework", .78, .04)
	_wheels()

static func install(car: Node3D) -> void:
	for name in ["bogey_A","bogey_B"]:
		var bogey := car.find_child(name, true, false) as Node3D
		if bogey == null:
			push_error("CR400AF missing bogey " + name)
			return
		if bogey.has_node("AFLinkage"): continue
		if _meshes.is_empty(): _build()
		for node in bogey.get_children():
			if node.name == DETAIL:
				# This imported body-space overlay has its beam along the car.
				node.free()
			elif node is MeshInstance3D:
				var key := String(node.name).trim_suffix("2")
				if key in ["bogieFrame", "rubberSpring", "axleBox"]:
					if not _meshes.has(key): _meshes[key] = _inner_mesh(node, key)
					node.mesh = _meshes[key]
				elif key in ["damper", "slot", "slot3", "Part_steel"]:
					node.free()
			elif String(node.name).begins_with("wheel_"):
				for part in node.get_node("Axle/wheel_roll/Parts").get_children():
					if _meshes.has(part.name):
						part.mesh = _meshes[part.name]
		for key in ["AFLinkage", "AFGaiters"]:
			var detail := MeshInstance3D.new()
			detail.name = key
			detail.mesh = _meshes[key]
			bogey.add_child(detail)
