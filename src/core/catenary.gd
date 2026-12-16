extends RefCounted
## Single-track suspension. Local Y is vertical, even where the rails are banked.
const HEIGHT := 6.0
const RISE := 1.42
const POLE := 3.35
const CONTACT_RADIUS := 0.014
var batches := {}

func build(root: Node3D, track: TrackPath, spacing: float, concrete: Material, wire: Material) -> int:
	var count := maxi(1, int(track.length / spacing))
	var span := track.length / count
	var steps := maxi(4, ceili(span / 8.0) * 4)
	var group := Node3D.new()
	group.name = "CatenaryMasts"
	root.add_child(group)
	for i in count:
		var start := (i + 0.3) * span
		var frame := _level(track.sample_transform(start))
		var x := _offset(track.sample_transform(start), i, count)
		var next_x := _offset(track.sample_transform(start + span), (i + 1) % count, count)
		_add("Masts", frame.translated_local(Vector3(POLE, 0, 0)))
		_arm(frame, x)
		var prev := Vector3.ZERO
		var upper := Vector3.ZERO
		for j in range(steps + 1):
			var t := float(j) / steps
			var fr := _level(track.sample_transform(start + span * t))
			var p := fr * Vector3(lerpf(x, next_x, t), HEIGHT + CONTACT_RADIUS, 0)
			var q := p + Vector3.UP * (RISE - CONTACT_RADIUS - 4.0 * t * (1.0 - t) * minf(0.8, 0.46 * pow(span / 45.0, 2)))
			if j > 0:
				_rod("ContactWire", prev, p, CONTACT_RADIUS)
				_rod("MessengerWire", upper, q, 0.012)
			if j > 0 and j < steps and j % 4 == 0:
				_rod("Droppers", p, q, 0.007)
				_rod("Clips", p, p + Vector3.UP * 0.052, 0.022)
			prev = p
			upper = q
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("53616a")
	steel.metallic = 0.58
	steel.roughness = 0.46
	var ceramic := StandardMaterial3D.new()
	ceramic.albedo_color = Color("344c50")
	ceramic.roughness = 0.24
	var pipe := CylinderMesh.new()
	pipe.top_radius = 1.0
	pipe.bottom_radius = 1.0
	pipe.height = 1.0
	pipe.radial_segments = 8
	pipe.rings = 0
	var box := BoxMesh.new()
	for key in batches:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = pipe
		var node := MultiMeshInstance3D.new()
		node.name = key
		node.material_override = steel
		match key:
			"Masts":
				mm.mesh = _pole_mesh()
				node.material_override = concrete
			"Bands": mm.mesh = box
			"Insulators": node.material_override = ceramic
			"ContactWire", "MessengerWire", "Droppers": node.material_override = wire
		mm.instance_count = batches[key].size()
		for k in mm.instance_count:
			mm.set_instance_transform(k, batches[key][k])
		node.multimesh = mm
		if key in ["ContactWire", "MessengerWire"]:
			root.add_child(node)
		else:
			group.add_child(node)
	return count

func _level(fr: Transform3D) -> Transform3D:
	return Transform3D(Basis.looking_at(-fr.basis.z, Vector3.UP), fr.origin)

func _offset(fr: Transform3D, i: int, count: int) -> float:
	# Centre the stagger on the tilted pantograph axis. Close odd loops at zero.
	var stagger := 0.18 if i % 2 == 0 else -0.18
	if count % 2 == 1 and i == count - 1:
		stagger = 0.0
	return stagger + HEIGHT * fr.basis.y.dot(_level(fr).basis.x) / fr.basis.y.y

func _add(key: String, xf: Transform3D) -> void:
	if not batches.has(key):
		batches[key] = []
	batches[key].append(xf)

func _rod(key: String, a: Vector3, b: Vector3, r: float) -> void:
	var axis := b - a
	var basis := Basis(Quaternion(Vector3.UP, axis.normalized())).scaled_local(Vector3(r, axis.length(), r))
	_add(key, Transform3D(basis, (a + b) * 0.5))

func _arm(fr: Transform3D, x: float) -> void:
	var top := fr * Vector3(x, HEIGHT + RISE, 0)
	var contact := fr * Vector3(x, HEIGHT + CONTACT_RADIUS, 0)
	var right := fr.basis.x
	var lower := fr * Vector3(POLE - 0.12, 5.48, 0)
	for y in [5.48, 7.42, 8.02]:
		_add("Bands", fr * Transform3D(Basis.from_scale(Vector3(0.405, 0.057, 0.31)), Vector3(POLE, y, 0)))
	for a: Vector3 in [lower, fr * Vector3(POLE - 0.12, 7.42, 0)]:
		var d := a.direction_to(top)
		_rod("Cantilevers", a, top + d * 0.22, 0.038)
		_rod("Insulators", a + d * 0.28, a + d * 0.98, 0.052)
		for k in 12:
			var p := a + d * (0.32 + k * 0.055)
			_rod("Insulators", p, p + d * 0.024, 0.088)
	var joint := lower.lerp(top, 0.49)
	var elbow := top - Vector3.UP * (top.y - joint.y) + right * 0.86
	_rod("Braces", joint, elbow - right * 0.14, 0.026)
	_rod("Braces", joint, top.lerp(fr * Vector3(POLE - 0.12, 7.42, 0), 0.34), 0.019)
	_rod("SteadyArms", elbow, contact, 0.019)
	_rod("Clips", top - Vector3.UP * 0.07, top + Vector3.UP * 0.08, 0.064)
	_rod("Clips", contact, contact + Vector3.UP * 0.07, 0.032)

# Tapered rectangular post with eleven rounded through-openings.
func _pole_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for row in 11:
		var y := -0.42 + row * 0.51
		var inner: Array[Vector3] = []
		var outer: Array[Vector3] = []
		for corner in 4:
			var sx := 1.0 if corner in [0, 3] else -1.0
			var sy := 1.0 if corner < 2 else -1.0
			for j in 5:
				var angle := (corner + j / 4.0) * PI * 0.5
				inner.append(Vector3(sx * (0.085 - row * 0.004) + 0.086 * cos(angle), y + sy * 0.089 + 0.086 * sin(angle), 0.13))
				outer.append(_edge(sx, y + sy * 0.255))
		for i in inner.size():
			var n := (i + 1) % inner.size()
			_wall(st, inner[n], inner[i])
			_face(st, outer[i], outer[n], inner[n], inner[i])
	var base := -1.16
	var cap := 8.36
	for pair in [[base, -0.675], [4.935, cap]]:
		_face(st, _edge(-1, pair[0]), _edge(1, pair[0]), _edge(1, pair[1]), _edge(-1, pair[1]))
	_wall(st, _edge(1, base), _edge(1, cap))
	_wall(st, _edge(-1, cap), _edge(-1, base))
	_wall(st, _edge(1, cap), _edge(-1, cap))
	_wall(st, _edge(-1, base), _edge(1, base))
	st.generate_normals()
	st.index()
	return st.commit()

func _edge(side: float, y: float) -> Vector3:
	return Vector3(side * (0.266 - 0.012 * y), y, 0.13)

func _wall(st: SurfaceTool, a: Vector3, b: Vector3) -> void:
	var depth := Vector3.FORWARD * 0.26
	for v in [a, b, b + depth, a, b + depth, a + depth]:
		st.add_vertex(v)

func _face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var depth := Vector3.FORWARD * 0.26
	if not a.is_equal_approx(b):
		for v in [a, c, b, a + depth, b + depth, c + depth]:
			st.add_vertex(v)
	for v in [a, d, c, a + depth, c + depth, d + depth]:
		st.add_vertex(v)
