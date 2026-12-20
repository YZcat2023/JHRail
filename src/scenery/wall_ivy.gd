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

# 根颈和木质主藤用收细的五棱管，绕过外凸的水泥台基。
static func _wood(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float) -> void:
	var tangent := (b - a).normalized()
	var u := tangent.cross(Vector3.RIGHT).normalized()
	var v := tangent.cross(u)
	for i in 5:
		for corner in [0, 1, 2, 2, 1, 3]:
			var angle := TAU * float(i + (corner & 1)) / 5.0
			var n := u * cos(angle) + v * sin(angle)
			st.set_normal(n)
			st.add_vertex(a + n * r0 if corner < 2 else b + n * r1)

# 从同一个分叉点延伸连续木质枝段，端点也是下一级枝条的起点。
static func _limb(st: SurfaceTool, start: Vector3, end: Vector3, r0: float, r1: float, noise: FastNoiseLite, phase: float) -> void:
	var count := maxi(3, ceili(start.distance_to(end) / 0.065))
	var last := start
	var radius := r0
	var curve := noise.get_noise_2d(phase, 1.8)
	var curl := noise.get_noise_2d(phase, 3.2)
	for i in range(1, count + 1):
		var t := float(i) / count
		var point := start.lerp(end, t)
		var bow := sin(PI * t) * minf(0.18, 0.27 * start.distance_to(end))
		point.x += bow * (curve + 0.52 * curl * cos(PI * t))
		point.z += absf(bow) * 0.13
		var next := lerpf(r0, r1, t)
		var overlap := (point - last).normalized() * radius * 0.18
		_wood(st, last - overlap, point + overlap, radius, next)
		last = point
		radius = next

static func grow(parent: Node3D, frame: Transform3D, width: float, height: float, floors: int, key: int, ground_y := 0.0, plinth := 0.0, terrain: TerrainField = null, roof := Vector2.ZERO) -> void:
	if floors < 0 or floors > MAX_FLOORS or height > 20.0 or width < 1.0 or height < 0.8:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = key
	if rng.randf() > (0.44 if floors == 0 else 0.26):
		return
	var stems := SurfaceTool.new()
	stems.begin(Mesh.PRIMITIVE_TRIANGLES)
	var poses: Array[Transform3D] = []
	var shades := PackedColorArray()
	var limit := width * 0.5 - 0.22
	var wall := floors == 0
	var mature := rng.randf() < (0.24 if wall else 0.84)
	var hang := wall and rng.randf() < 0.64
	var carpet := mature and roof.x > 0.0 and rng.randf() < 0.42
	var reach := limit if mature else minf(limit, rng.randf_range(0.48, 2.1))
	var root := rng.randf_range(-limit + reach, limit - reach)
	var peak := height - 0.12 if mature else (height - 0.18) * rng.randf_range(0.42, 0.94)
	var shoots := maxi(7, ceili(reach * 2.0 / (0.155 if mature else 0.19)))
	var drift := FastNoiseLite.new()
	drift.seed = key & 0x7fffffff
	drift.frequency = 0.79
	drift.fractal_octaves = 3
	var forks := PackedVector3Array()
	# 院墙垂藤从内侧起根，越过墙帽后回到外侧。
	var mount := frame
	if hang:
		mount = frame * Transform3D(Basis(Vector3.UP, PI), Vector3(0,0,-0.19))
	var trunk_x := root + 0.16 * reach * drift.get_noise_2d(1.7, 4.9)
	for i in (1 if mature else 3):
		var x := clampf(root + (i - 1) * reach * 0.54 + rng.randf_range(-0.19,0.19) * reach, -limit, limit)
		if mature:
			x = trunk_x
		var y := ground_y
		if terrain != null:
			var world := frame * Vector3(x, 0, 0.09)
			y = terrain.mesh_height_at(world.x, world.z) - frame.origin.y
		var bend := 0.13 * sin(float(key % 113) + i * 4.1)
		var toe := Vector3(x + bend * 1.6, minf(y, 0.0) - 0.18, plinth + 0.16)
		var neck := Vector3(x + bend, minf(y + 0.10, 0.02), plinth + 0.032)
		var lip := Vector3(x - bend * 0.45, 0.034, plinth + 0.024)
		var fork := Vector3(x, 0.095, 0.018)
		if mature:
			var scale := minf(1.0, height / 3.2)
			var radius := 0.042 + 0.037 * scale
			toe.x = neck.x + bend * 0.35
			lip.x = neck.x - bend * 0.5
			neck.z = plinth + radius
			lip.z = plinth + radius * 0.85
			var crown := Vector3(x + bend, minf(height * 0.16, 0.72), radius * 0.83)
			_limb(stems, toe, neck, radius * 1.4, radius, drift, 3.0)
			_limb(stems, neck, lip, radius, radius * 0.88, drift, 7.0)
			_limb(stems, lip, crown, radius * 0.88, radius * 0.70, drift, 11.0)
			for arm in 3:
				var spread := (arm - 1) * reach
				var joint := Vector3(x + spread * 0.21 + rng.randf_range(-0.09,0.09), crown.y + minf(height * rng.randf_range(0.09,0.19), 1.1), 0.046)
				_limb(stems, crown, joint, radius * 0.57, radius * 0.39, drift, 20.0 + arm)
				for twig in 3:
					var target := (arm * 3 + twig - 4) * reach / 4.0
					var end := Vector3(lerpf(x, target, rng.randf_range(0.43,0.63)), joint.y + minf(height * rng.randf_range(0.08,0.16), 0.94), 0.029)
					_limb(stems, joint, end, radius * 0.32, 0.013, drift, 31.0 + arm * 3 + twig)
					forks.append(end)
			continue
		_wood(stems, toe, neck, 0.035, 0.024)
		_wood(stems, toe + Vector3(0.19 + bend, 0, -0.035), neck, 0.014, 0.009)
		var knee := neck.lerp(lip, 0.55) + Vector3(rng.randf_range(-0.075,0.075),0,0.005)
		_wood(stems, neck, knee, 0.024, 0.022)
		_wood(stems, knee, lip, 0.022, 0.021)
		_wood(stems, lip, fork, 0.021, 0.018)
		forks.append(fork)
	for branch in shoots:
		var span := reach * rng.randf_range(-1.0, 1.0)
		var crosses := (hang or carpet) and rng.randf() < 0.88
		var high := peak * rng.randf_range(0.88 if mature else 0.55, 1.0)
		if crosses:
			high = height - 0.20
		var phase := rng.randf() * TAU
		var foot := clampf(root + span * 0.96 + rng.randf_range(-0.13, 0.13), -limit, limit)
		var base := forks[clampi(roundi((foot - root) / (reach * 0.54)) + 1, 0, 2)]
		if mature:
			base = forks[clampi(roundi(foot / reach * 4.0) + 4, 0, 8)]
		var last := base
		var steps := ceili((high - base.y + absf(foot - base.x)) / 0.105)
		var spread := rng.randf_range(0.42, 1.35)
		for j in range(1, steps + 1):
			var t := float(j) / steps
			var y := lerpf(base.y, high, t)
			var progress := smoothstep(0.0, spread, y - base.y)
			if mature:
				progress = smoothstep(0.0, 0.74 * spread, t)
			var x := lerpf(base.x, foot, progress)
			x += smoothstep(0.0, 0.56, y - base.y) * (0.82 * drift.get_noise_2d(phase * 13.0, y) + 0.48 * drift.get_noise_2d(foot, y * 0.7))
			var tip := Vector3(clampf(x, -limit, limit), y, 0.018)
			if y - base.y < 0.68:
				var radius := 0.013 - (y - base.y) * 0.008
				_wood(stems, last, tip, radius, radius - 0.001)
			var strip := Vector3(0.009, 0, 0)
			for v: Vector3 in [last-strip, tip-strip, tip+strip, last-strip, tip+strip, last+strip]:
				stems.set_normal(Vector3.BACK)
				stems.add_vertex(v)
			last = tip
			if tip.y < 0.18 or rng.randf() < 0.06:
				continue
			var layer := rng.randf()
			var size := rng.randf_range(0.11, 0.17) * (1.0 - 0.16 * t * t)
			var rot := Basis(Vector3.BACK, rng.randf_range(-0.94, 0.94))
			var origin := tip + Vector3(rng.randf_range(-0.075, 0.075), 0, 0.045 + layer * 0.089)
			if rng.randf() < 0.28:
				var end := tip + Vector3(rng.randf_range(-0.31,0.31), 0.10, 0.012)
				end.x = clampf(end.x, -limit, limit)
				var twig := Vector3(0, 0.004, 0)
				for v: Vector3 in [tip-twig, end-twig, end+twig, tip-twig, end+twig, tip+twig]:
					stems.set_normal(Vector3.BACK)
					stems.add_vertex(v)
				for k in 3:
					var bud := tip.lerp(end, float(k+1) / 3.0) + Vector3.BACK * rng.randf_range(0.046,0.116)
					var turn := Basis(Vector3.BACK, rng.randf_range(-1.2,1.2))
					poses.append(Transform3D(turn.scaled(Vector3.ONE * size * 0.85), bud))
					shades.append(Color(0.028,0.104,0.009).lerp(Color(0.22,0.40,0.032), rng.randf() * t))
			poses.append(Transform3D(rot.scaled(Vector3.ONE * size), origin))
			var young := clampf(0.55 * layer + 0.34 * t + rng.randf_range(-0.32, 0.18), 0.0, 1.0)
			shades.append(Color(0.014,0.055,0.006).lerp(Color(0.24,0.48,0.035), young * young))
		if crosses:
			# 连续绕过挑檐或墙帽，再贴着坡面或沿外侧重力下垂。
			var path := PackedVector3Array([last])
			if hang:
				path.append(Vector3(last.x, height + 0.11, 0.06))
				path.append(Vector3(last.x, height + 0.11, -0.26))
				path.append(Vector3(last.x, height - rng.randf_range(0.12, height * 0.83), -0.25))
			else:
				path.append(Vector3(last.x, height - 0.20, 0.62))
				path.append(Vector3(last.x, height + 0.16, 0.62))
				path.append(Vector3(last.x, height + 0.17, 0.56))
				path.append(Vector3(last.x, height + roof.y + 0.21, 0.56 - roof.x))
				path.append(Vector3(last.x, height + 0.17, 0.56 - roof.x * 2.0))
			for seg in range(1, path.size()):
				var a := path[seg-1]
				var b := path[seg]
				var n := ceili(a.distance_to(b) / rng.randf_range(0.075,0.115))
				var prev := path[seg-1]
				var tilt := atan2(a.z - b.z, b.y - a.y)
				for j in range(1, n + 1):
					var t := float(j) / n
					var p := a.lerp(b, t)
					# 每一枝沿屋面独立游走，穿过屋脊时继承上一段的横向位移。
					var d := 0.56 - p.z if carpet else height - p.y
					var wander := drift.get_noise_2d(phase * 21.0, d * 1.18)
					if carpet and seg >= 4:
						p.x = clampf(last.x + smoothstep(0.0, 0.55, d) * (1.24 * wander + 0.36 * drift.get_noise_2d(last.x, d)), -limit, limit)
					elif hang and seg == 3:
						p.x += 0.38 * wander * t
					if j == n:
						path[seg] = p
					var strip := Vector3(0.007,0,0)
					for v: Vector3 in [prev-strip,p-strip,p+strip,prev-strip,p+strip,prev+strip]:
						stems.set_normal(Vector3.BACK)
						stems.add_vertex(v)
					prev = p
					var face := Basis(Vector3.RIGHT, -tilt)
					var turn := Basis(Vector3.BACK, rng.randf_range(-1.2, 1.2) + (PI if hang and seg == 3 else 0.0))
					var size := rng.randf_range(0.13, 0.21)
					var pos := p + face.z * rng.randf_range(0.035, 0.098)
					pos.x += rng.randf_range(-0.055, 0.055)
					poses.append(Transform3D((face * turn).scaled(Vector3.ONE * size), pos))
					shades.append(Color(0.024,0.085,0.006).lerp(Color(0.21,0.42,0.028), rng.randf()))
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color("59452b")
	bark.cull_mode = BaseMaterial3D.CULL_DISABLED
	stems.set_material(bark)
	var vines := MeshInstance3D.new()
	vines.name = "WallIvy"
	vines.transform = mount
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
