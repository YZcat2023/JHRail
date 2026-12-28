extends RefCounted
## 小蓬草 Erigeron canadensis。米制、根颈为原点。单面薄叶，茎与总苞共用一套材质。
## UV.x 分区：0–1 叶，2–3 茎，4–5 总苞，6–7 花，8–9 冠毛。
enum Stage { DORMANT, ROSETTE, SHOOT, BUD, EARLY, BLOOM, LATE, FRUIT, DRY }
const GOLDEN := 2.39996323
const SHADER := preload("res://src/scenery/horseweed.gdshader")
const UP := Vector3.UP
const HEIGHT := [0.0, 0.038, 0.42, 0.59, 0.70, 0.86, 0.91, 0.92, 0.91]

var rng := RandomNumberGenerator.new()
var verts := PackedVector3Array()
var norms := PackedVector3Array()
var colors := PackedColorArray()
var uv := PackedVector2Array()
var indices := PackedInt32Array()
var phase: int
var coarse: bool
var height: float
var lean: Vector3
var curl: Vector3
var heads := 0
var flowers := 0
var pappus := 0

## 两批植株错峰；北半球只在 5–9 月开花。秋季单独留果，不把白冠毛当白花。
static func stage_for(month: int, region: String, cohort: int = 0) -> int:
	var cold := region == "northeast" or region == "north_china"
	var warm := region == "south_china" or region == "southwest"
	match month:
		1, 2: return Stage.ROSETTE if warm else Stage.DORMANT
		3: return Stage.DORMANT if cold else (Stage.SHOOT if warm else Stage.ROSETTE)
		4: return Stage.ROSETTE if cold else (Stage.BUD if warm and cohort == 0 else Stage.SHOOT)
		5:
			if cold: return Stage.BUD if cohort == 0 else Stage.SHOOT
			return Stage.EARLY if cohort == 0 or warm else Stage.BUD
		6: return Stage.EARLY if cold or cohort == 1 else Stage.BLOOM
		7: return Stage.BLOOM
		8: return Stage.LATE if cohort == 0 else Stage.BLOOM
		9: return Stage.FRUIT if cold or cohort == 0 else Stage.LATE
		10: return Stage.DRY if cold else Stage.FRUIT
		11: return Stage.DRY
	return Stage.DORMANT

static func material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	return m

func build(stage: int, variant: int, distant: bool, mat: Material) -> ArrayMesh:
	verts.clear()
	norms.clear()
	uv.clear()
	colors.clear()
	indices.clear()
	heads = 0
	flowers = 0
	pappus = 0
	phase = stage
	if phase == Stage.DORMANT:
		return ArrayMesh.new()
	coarse = distant
	rng.seed = 78251 + 907 * variant
	height = HEIGHT[phase] * (0.86 if variant == 1 else 1.0)
	lean = _dir(rng.randf_range(0.0, TAU)) * height * (0.13 if variant == 1 else 0.055)
	curl = _dir(rng.randf_range(0.0, TAU)) * height * 0.016
	var stems := 8 if coarse else 16
	var stalk := Color("87a648") if phase < Stage.FRUIT else Color("9f894e")
	for i in stems:
		var t := float(i) / stems
		var end := float(i + 1) / stems
		_tube(_axis(t), _axis(end), _radius(t), _radius(end), stalk, 4 if coarse else 7)
	_foliage()
	if phase >= Stage.BUD:
		_panicle()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	return mesh

func _dir(a: float) -> Vector3:
	return Vector3(cos(a), 0, sin(a))

func _axis(t: float) -> Vector3:
	return UP * (height * t - 0.003) + lean * t * t + curl * sin(t * 4.5)

func _radius(t: float) -> float:
	return lerpf(0.0033, 0.00054, pow(t, 1.6)) * (0.70 if phase < Stage.BUD else 1.0)

func _point(p: Vector3, n: Vector3, color: Color, u: float, v: float) -> void:
	verts.append(p)
	norms.append(n)
	colors.append(color.srgb_to_linear())
	uv.append(Vector2(u, v))

func _join(a: int, b: int, c: int, d: int) -> void:
	indices.append(a)
	indices.append(b)
	indices.append(c)
	indices.append(c)
	indices.append(b)
	indices.append(d)

func _tube(a: Vector3, b: Vector3, ra: float, rb: float, color: Color, sides: int = 3) -> void:
	var axis := (b - a).normalized()
	var x := axis.cross(Vector3.FORWARD).normalized()
	var z := x.cross(axis)
	var start := verts.size()
	for j in sides + 1:
		var u := float(j) / sides
		var n := x * cos(TAU * u) + z * sin(TAU * u)
		_point(a + n * ra, n, color, 2 + u, 0)
		_point(b + n * rb, n, color, 2 + u, 1)
		if j > 0:
			var k := start + 2 * j
			_join(k - 2, k, k - 1, k + 1)

func _foliage() -> void:
	var rosette := phase == Stage.ROSETTE
	var count := 24 if rosette else (90 if phase <= Stage.BUD else 104)
	var tip := 0.99 if phase <= Stage.BUD else 0.8
	for i in count:
		var u := (float(i) + rng.randf_range(0.0, 0.5)) / count
		# 嫩梢节间缩短，下部老叶从近水平逐步转为下披。
		var t := 0.045 + (tip - 0.045) * (1.0 - pow(1.0 - u, 1.28))
		var a := GOLDEN * i + rng.randf_range(-0.19, 0.19)
		var blade := lerpf(0.098, 0.048, pow(t, 2.3)) * rng.randf_range(0.8, 1.12)
		var width := lerpf(0.014, 0.0052, t) * rng.randf_range(0.86, 1.14)
		var angle := lerpf(0.43, 1.39, t * t) + rng.randf_range(-0.22, 0.2)
		var drop := lerpf(1.8, 0.18, t) * rng.randf_range(0.76, 1.18)
		var twist := rng.randf_range(-0.68, 0.68)
		var col := Color("45692d").lerp(Color("84aa38"), t).lightened(rng.randf_range(0, 0.07))
		if rosette:
			blade *= 0.93
			width *= 1.38
			angle = 0.3 + t * 0.9
			drop = 0.59
		elif phase <= Stage.BUD:
			drop *= 0.63
			angle += 0.07 - 0.26 * smoothstep(0.64, 0.92, t) + 0.22 * smoothstep(0.90, 1.0, t)
			col = col.lerp(Color("b1ce36"), smoothstep(0.7, 1.0, t))
		else:
			if t < 0.11 or (t < 0.22 and i % 3 == 0):
				continue
			drop += 0.64 * (1.0 - smoothstep(0.25, 0.67, t))
			if t < 0.24 or phase >= Stage.FRUIT:
				col = col.lerp(Color("a48a49"), 0.72)
			if phase == Stage.DRY:
				if i % 4 != 0: continue
				drop = 2.6
				col = Color("91754b")
		if coarse and not rosette and i % 2 == 1:
			continue
		_leaf(_axis(t), _dir(a), blade, width, angle, drop, twist, col, 3 if coarse else 7)

func _leaf(base: Vector3, radial: Vector3, length: float, width: float, pitch: float, bend: float, twist: float, col: Color, steps: int) -> void:
	var side := radial.cross(UP)
	var p := base
	for j in steps + 1:
		var t := float(j) / steps
		var a := pitch - bend * smoothstep(0, 1, t)
		var tangent := radial * cos(a) + UP * sin(a)
		if j > 0:
			p += (tangent + side * (twist * 0.23 * t)) * (length / steps)
		var lateral := side.rotated(tangent, twist * t)
		var n := lateral.cross(tangent).normalized()
		# 倒披针形：窄基部，最宽处略靠尖端，尖端收成单点。
		var r := width * (0.14 * (1.0 - t) + 0.47 * sin(PI * pow(t, 1.22)))
		var shade := col.darkened(0.24 * (1.0 - t))
		var k := verts.size()
		if j == steps:
			_point(p, n, col, 0.5, 1.0)
			indices.append_array(PackedInt32Array([k - 2, k, k - 1]))
		else:
			_point(p - lateral * r, (n + lateral * 0.25).normalized(), shade, 0, t)
			_point(p + lateral * r, (n - lateral * 0.25).normalized(), shade, 1, t)
			if j > 0: _join(k - 2, k, k - 1, k + 1)

func _panicle() -> void:
	var compact := phase == Stage.BUD
	var scale := 0.24 if compact else (0.78 if phase == Stage.EARLY else 1.0)
	var branch_color := Color("819e46") if phase < Stage.FRUIT else Color("ae9255")
	# 从下向上一级枝渐短。每个小花梗的起点都插在真实的分枝上。
	for i in 12:
		var u := float(i) / 11.0
		var t := lerpf(0.70 if compact else 0.61, 0.987, u)
		var root := _axis(t)
		var radial := _dir(GOLDEN * i + rng.randf_range(-0.22, 0.22))
		var reach := lerpf(0.107, 0.012, u) * scale * rng.randf_range(0.67, 1.18)
		var rise := lerpf(0.179, 0.022, u) * sqrt(scale) * rng.randf_range(0.81, 1.07)
		var elbow := root + radial * reach * 0.72 + UP * rise * 0.45
		var end := root + radial * reach + UP * rise
		var count := rng.randi_range(5, 9) if not compact else 3
		_tube(root, elbow, 0.00087, 0.00056, branch_color)
		_tube(elbow, end, 0.00056, 0.00028, branch_color)
		_leaf(root, radial, lerpf(0.041, 0.012, u), 0.0037, 1.02, 0.34, 0.3, branch_color, 3)
		for j in count:
			var f := pow(float(j + 1) / count, 0.72)
			var origin := root.lerp(elbow, f * 2) if f < 0.5 else elbow.lerp(end, f * 2 - 1)
			var axis := radial.rotated(UP, GOLDEN * j + i)
			var pedicel := lerpf(0.036, 0.011, f) * scale * rng.randf_range(0.65, 1.2)
			var direction := (UP + axis * rng.randf_range(0.25, 1.2)).normalized()
			var p := origin + direction * pedicel
			var size := rng.randf_range(0.86, 1.07)
			var age := rng.randf() + 0.12 * (u - 0.5)
			if (coarse and j % 2 == 1) or (phase == Stage.DRY and j % 3 != 0): continue
			if not coarse and pedicel > 0.015:
				var joint := origin.lerp(p, 0.48) - UP * pedicel * 0.105
				_tube(origin, joint, 0.00046, 0.00035, branch_color)
				_tube(joint, p, 0.00035, 0.00027, branch_color)
			else:
				_tube(origin, p, 0.00039, 0.00024, branch_color)
			if j % 3 == 0 and not coarse:
				_leaf(origin, axis, pedicel * 0.72, 0.0019, 1.05, 0.3, 0.2, branch_color, 3)
			var open := (phase == Stage.EARLY and age > 0.72) or (phase == Stage.BLOOM and age > 0.32) or (phase == Stage.LATE and age > 0.31 and age < 0.73)
			var fruit := (phase == Stage.LATE and age >= 0.73) or (phase == Stage.FRUIT and age > 0.33)
			_head(p, (UP + direction * 1.35).normalized(), size, open, fruit)

func _head(p: Vector3, axis: Vector3, scale: float, open: bool, fruit: bool) -> void:
	heads += 1
	if open: flowers += 1
	if fruit: pappus += 1
	var x := axis.cross(Vector3.FORWARD).normalized()
	var z := x.cross(axis)
	var sides := 6
	var r := (0.00173 if open or fruit else 0.00125) * scale
	var h := 0.0035 * scale
	if coarse:
		# 数米外花头只占约一像素，保留总苞与顶端颜色，不再构造小圆筒。
		var k := verts.size()
		var c := Color("8fa652") if phase < Stage.FRUIT else Color("a08046")
		_point(p, axis, c, 4.5, 0)
		for j in 3:
			var n := x * cos(j * TAU / 3.0) + z * sin(j * TAU / 3.0)
			_point(p + n * r * (1.7 if fruit else 1.1) + axis * h, n, c.lightened(0.2), 4.5, 0.9)
		_point(p + axis * h * (1.8 if fruit else 1.3), axis, Color("fff8df") if open or fruit else c, 4.5, 1)
		for j in 3:
			var a := k + 1 + j
			var b := k + 1 + (j + 1) % 3
			indices.append_array(PackedInt32Array([k, b, a, a, b, k + 4]))
		return
	var green := Color("97ae51") if phase < Stage.FRUIT else Color("ae935e")
	var top := p + axis * h
	var base := verts.size()
	var rings := 3
	var stride := rings + (1 if open or fruit else 0)
	for j in sides + 1:
		var u := float(j) / sides
		var n := x * cos(u * TAU) + z * sin(u * TAU)
		_point(p + n * r * 0.28, n, green.darkened(0.32), 4 + u, 0)
		_point(p + axis * h * 0.4 + n * r, n, green, 4 + u, 0.4)
		var lip := top + n * r * (0.89 if open else 0.62)
		_point(lip, (n + axis * 0.36).normalized(), green.lightened(0.17), 4 + u, 1)
		if open or fruit:
			_point(lip, n, Color("fffae6"), (8 if fruit else 6) + u, 0)
		if j == 0: continue
		var k := base + j * stride
		for level in rings - 1:
			var b := k + level
			_join(b - stride, b, b - stride + 1, b + 1)
	# 短白舌花环与淡黄花心。成熟瘦果的冠毛更高、更松、污白。
	var cap := verts.size()
	if open or fruit:
		for j in sides + 1:
			var u := float(j) / sides
			var n := x * cos(u * TAU) + z * sin(u * TAU)
			var fray := 0.91 + 0.11 * cos(3.0 * j)
			var edge := top + axis * h * (0.95 if fruit else 0.27) * fray + n * r * (2.12 if fruit else 0.98)
			_point(edge, (n + axis).normalized(), Color("eee7cf") if fruit else Color("f8f4df"), (8 if fruit else 6) + u, 0.56)
			if j > 0:
				var b := base + j * stride + rings
				_join(b - stride, b, cap + j - 1, cap + j)
	else:
		cap = base + rings - 1
	var center := verts.size()
	var tip := top + axis * h * (1.48 if fruit else (0.28 if open else 0.17))
	_point(tip, axis, Color("efc661") if open else (Color("e6dec7") if fruit else green), 8.5 if fruit else (6.5 if open else 4.5), 1)
	for j in sides:
		var step := 1 if open or fruit else stride
		indices.append_array(PackedInt32Array([cap + j * step, cap + (j + 1) * step, center]))
