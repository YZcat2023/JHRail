extends RefCounted
## Unit-length snow caps instanced in the same frames as the supporting fence.
## UV.x = crown profile / wire retention, UV.y = wire flag.
const TWISTS := 5
const STEPS := 100
const RADIUS := 0.195

static func _join(st: SurfaceTool, a: int, b: int, count: int, closed: bool) -> void:
	for j in (count if closed else count - 1):
		var k := (j + 1) % count
		for idx in [a+j, b+j, b+k, a+j, b+k, a+k]:
			st.add_index(idx)

static func shelf(steps: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Round the shoulders down into the support. Both ends taper inside the post.
	const Z := [-0.50,-0.49,-0.44,-0.32,-0.12,0.12,0.32,0.44,0.49,0.50]
	const CREST := [0.0,0.27,0.56,0.83,1.0,1.0,0.83,0.56,0.27,0.0]
	for i in steps + 1:
		var t := float(i) / steps
		var end_factor := sqrt(clampf(mini(i, steps-i) / 1.5, 0.0, 1.0))
		for j in Z.size():
			st.set_uv(Vector2(CREST[j] * end_factor, 0.0))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(t-0.5, -0.0015, Z[j]))
		if i > 0:
			_join(st, (i-1)*Z.size(), i*Z.size(), Z.size(), false)
	return st.commit()

static func wire(coiled: bool, level := 0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var SIDES: int = [8,5,3][level]
	var steps: int = [STEPS,50,25][level] if coiled else [24,8,3][level]
	for i in steps + 1:
		var t := float(i) / steps
		var a := TAU * TWISTS * t
		var radial := Vector3(0, sin(a), cos(a)) if coiled else Vector3.UP
		var tangent := Vector3(2.5, TAU*TWISTS*RADIUS*cos(a), -TAU*TWISTS*RADIUS*sin(a)).normalized() if coiled else Vector3.RIGHT
		var cross_axis := tangent.cross(radial)
		var p := Vector3(t-0.5,0,0)
		if coiled:
			p += radial * RADIUS
		for j in SIDES:
			var angle := TAU * j / SIDES
			var n := radial*cos(angle) + cross_axis*sin(angle)
			n.x /= 2.5
			st.set_normal(n.normalized())
			st.set_uv(Vector2(1.0 - 0.31*absf(tangent.y), 1.0))
			st.add_vertex(p)
		if i > 0:
			_join(st, (i-1)*SIDES, i*SIDES, SIDES, true)
	for j in range(1, SIDES-1):
		for idx in [0, j+1, j, steps*SIDES, steps*SIDES+j, steps*SIDES+j+1]:
			st.add_index(idx)
	return st.commit()
