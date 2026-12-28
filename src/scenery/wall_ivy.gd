extends RefCounted
## 局部原点是墙脚中心，+Z 朝外。只接收明确层数的实墙，0 表示独立院墙。
const MAX_FLOORS := 6
static var blade: ArrayMesh

static func _leaf() -> ArrayMesh:
	if blade != null:
		return blade
	# 从叶柄凹口沿右半边到中央叶尖；每段加一枚小锯齿，再镜像。
	var rim := PackedVector2Array([Vector2(0,-0.09), Vector2(0.19,-0.31),
		Vector2(0.42,-0.36), Vector2(0.63,-0.28), Vector2(0.74,-0.10),
		Vector2(0.77,0.10), Vector2(0.91,0.44), Vector2(0.61,0.35),
		Vector2(0.43,0.36), Vector2(0.31,0.54), Vector2(0.22,0.76), Vector2(0,1.13)])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [-1.0, 1.0]:
		for i in rim.size() - 1:
			var a := rim[i]
			var b := rim[i+1]
			var tooth := a.lerp(b, 0.56) * 1.085
			for p: Vector2 in [Vector2.ZERO, a, tooth, Vector2.ZERO, tooth, b]:
				p.x *= side
				st.set_uv(p)
				st.set_normal(Vector3(p.x * 0.46, -p.y * 0.38, 1).normalized())
				st.add_vertex(Vector3(p.x, -p.y, 0.28 * p.y - 0.16 * p.length_squared() + 0.04 * sin(p.x * 11.0)))
	st.index()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://src/scenery/wall_ivy.gdshader")
	PropMeshFactory.register_season_material(mat)
	st.set_material(mat)
	blade = st.commit()
	return blade

# 从屋面或墙帽跨过外沿，外墙一侧只向下延伸。
static func grow(parent: Node3D, frame: Transform3D, width: float, height: float, floors: int, key: int, roof := Vector2.ZERO, overhang := 0.035) -> void:
	if floors < 0 or floors > MAX_FLOORS or height > 20.0 or width < 1.0 or height < 0.8:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = key
	var wall := floors == 0
	if rng.randf() > (0.44 if wall else 0.26):
		return
	var mature := rng.randf() < (0.24 if wall else 0.84)
	var carpet := mature and roof.y > 0.0 and rng.randf() < 0.42
	var limit := width * 0.5 - 0.22
	var reach := limit if mature else minf(limit, rng.randf_range(0.48, 2.1))
	var center := rng.randf_range(-limit + reach, limit - reach)
	var drift := FastNoiseLite.new()
	drift.seed = key & 0x7fffffff
	drift.frequency = 0.88
	var stems := SurfaceTool.new()
	stems.begin(Mesh.PRIMITIVE_TRIANGLES)
	var poses: Array[Transform3D] = []
	var blade_width := _leaf().get_aabb().size.x
	var foliage := RandomNumberGenerator.new()
	foliage.seed = key ^ 0x495659
	var shades := PackedColorArray()
	var edge := overhang + 0.045
	var top := height + (0.16 if roof.y > 0.0 else 0.035)
	var shoots := maxi(6, ceili(reach * 15.0))
	for branch in shoots:
		var x := center + rng.randf_range(-reach, reach)
		var phase := rng.randf_range(-100.0, 100.0)
		var patch := drift.get_noise_2d(x * 0.85, 5.3)
		var fraction := (0.62 if mature else 0.39) + patch * 0.78 + rng.randf_range(-0.25, 0.22)
		var drop := clampf(height * fraction, 0.28, height - 0.22)
		var path := PackedVector3Array()
		if carpet:
			var run := roof.x
			var far := run * rng.randf_range(0.2, 1.0)
			path.append(Vector3(x, top + roof.y * (1.0 - far / run), overhang - run - far))
			path.append(Vector3(x, top + roof.y + 0.065, overhang - run))
		else:
			var inset := 0.20 if wall else 0.48
			var rise := inset * roof.y / roof.x if roof.x > 0.0 else 0.0
			path.append(Vector3(x, top + rise, overhang - inset))
		path.append(Vector3(x, top, edge))
		path.append(Vector3(x, height - 0.20, edge))
		path.append(Vector3(x, height - drop, edge))
		var prev := path[0]
		for seg in range(1, path.size()):
			var a := path[seg-1]
			var b := path[seg]
			var hanging := seg >= path.size() - 2
			var steps := ceili(a.distance_to(b) / rng.randf_range(0.048,0.074))
			var face := Basis.IDENTITY if hanging else Basis(Vector3.RIGHT, atan2(b.z - a.z, b.y - a.y) - PI)
			for j in range(1, steps + 1):
				var t := float(j) / steps
				var p := a.lerp(b, t)
				var d := top - p.y if hanging else p.z - edge
				var wander := drift.get_noise_2d(phase, d * 1.4)
				p.x = clampf(x + wander * (0.34 if hanging else 0.93) * smoothstep(0.0, 0.6, absf(d)), -limit, limit)
				if hanging:
					var f := smoothstep(0.25, 1.4, d)
					p.z = maxf(0.022, p.z + f * (0.09 * drift.get_noise_2d(phase + 2.0, d) - overhang * 0.76))
				var strip := Vector3(0.004,0,0)
				for v: Vector3 in [prev-strip,p-strip,p+strip,prev-strip,p+strip,prev+strip]:
					stems.set_normal(face.z)
					stems.add_vertex(v)
				var tip := smoothstep(0.68, 1.0, d / drop) if hanging else 0.0
				var count := 2 if foliage.randf() < 0.88 - tip * 0.75 else 1
				var side := -1.0 if foliage.randf() < 0.5 else 1.0
				for k in count:
					var turn := Basis(Vector3.BACK, side * foliage.randf_range(0.18, 1.38))
					# 以米指定展开叶宽，嫩梢渐小，叶柄沿同一藤段错开。
					var span := foliage.randf_range(0.12, 0.17) if mature and foliage.randf() < 0.6 else foliage.randf_range(0.07, 0.12)
					var size := lerpf(span, foliage.randf_range(0.04, 0.07), tip) / blade_width
					var pos := p.lerp(prev, 0.45 * k + foliage.randf_range(0.0, 0.35)) + face.z * 0.008
					side = -side
					poses.append(Transform3D((face * turn).scaled(Vector3.ONE * size), pos))
					var tint := clampf(foliage.randf() * 0.8 + tip * 0.22 + patch * 0.19, 0.0, 1.0)
					shades.append(Color(0.019,0.078,0.006).lerp(Color(0.23,0.46,0.032), tint * tint))
				prev = p
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color("59452b")
	bark.cull_mode = BaseMaterial3D.CULL_DISABLED
	stems.set_material(bark)
	var vines := MeshInstance3D.new()
	vines.name = "WallIvy"
	vines.transform = frame
	vines.mesh = stems.commit()
	vines.visibility_range_end = 115.0
	parent.add_child(vines, true)
	var leaves := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _leaf()
	mm.instance_count = poses.size()
	for i in poses.size():
		mm.set_instance_transform(i, poses[i])
		mm.set_instance_color(i, shades[i])
	leaves.multimesh = mm
	leaves.visibility_range_end = 115.0
	vines.add_child(leaves)
