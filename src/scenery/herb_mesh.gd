extends RefCounted
## 轨旁草本的共用薄叶、茎管与单材质网格。长度单位为米，根颈贴地。
## UV.x 分区：0–1 叶，2–3 茎，4–5 总苞，6–7 花，8–9 冠毛。
enum Stage { DORMANT, ROSETTE, SHOOT, BUD, EARLY, BLOOM, LATE, FRUIT, DRY }
const GOLDEN := 2.39996323
const SHADER := preload("res://src/scenery/herb_mesh.gdshader")
const UP := Vector3.UP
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
	height = _height_at(phase) * (0.86 if variant == 1 else 1.0)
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


func _height_at(_stage: int) -> float:
	return 0.0

func _foliage() -> void:
	pass

func _panicle() -> void:
	pass
