extends Node3D
## Local forward = -Z. Origin at blade tips, rail running surface y=0.
## Visual approximation in TrackBuilder coordinates, not a construction drawing.
const G := 0.7175
const THROW := 0.15
const HEEL := 6.0
const CROSS := 9.0 + 9.0 * 2.0 * G
const STEEL := Color("62514a")
const HEAD := Color("b7b9b6")
const IRON := Color("35393a")
const CASE := Color("515b56")
@export var left_hand := false
var travel := 0.0
var target := 0.0
var _moving := Node3D.new()
var _blades: Array[Node3D] = []
var _batches := {}
var _unit := BoxMesh.new()

func _ready() -> void:
	var frame := Node3D.new()
	add_child(frame)
	if left_hand:
		frame.scale.x = -1
	_unit.size = Vector3.ONE
	_fixed()
	_machine()
	_flush(frame)
	frame.add_child(_moving)
	_moving.name = "DriveAndStretcher"
	_box(0, -0.212, 0, 1.39, 0.045, 0.055, IRON)
	_box(1.25, -0.212, 0, 1.25, 0.038, 0.038, HEAD)
	_box(1.24, -0.221, 0.11, 1.24, 0.025, 0.025, HEAD)
	for side: float in [-1.0, 1.0]:
		_box(side * (G - 0.116), -0.146, 0, 0.044, 0.16, 0.064, STEEL)
	_box(G - 0.116, -0.16, 0.11, 0.04, 0.15, 0.04, STEEL)
	_flush(_moving)
	for side: float in [-1.0, 1.0]:
		var blade := Node3D.new()
		frame.add_child(blade)
		_blades.append(blade)
		blade.position = Vector3(G if side > 0 else -G + _offset(HEEL), 0, -HEEL)
		for i in 30:
			var t := (i + 0.5) / 30.0
			_rail(Vector2(0, (i - 30) * 0.2), Vector2(0, (i - 29) * 0.2), 0.12 + 0.88 * t)
		_flush(blade)
	_pose()

func request_route(branch: bool) -> bool:
	if travel != target:
		return false
	target = 1.0 if branch else 0.0
	return true

func _process(delta: float) -> void:
	if travel != target:
		travel = move_toward(travel, target, delta / 2.5)
		_pose()

func _pose() -> void:
	_moving.position.x = THROW * (0.5 - travel)
	for blade in _blades:
		var tip := signf(blade.position.x) * (G - 0.116) + _moving.position.x
		var dx := tip - blade.position.x
		blade.rotation.y = atan2(dx, HEEL)
		blade.scale.z = Vector2(dx, HEEL).length() / HEEL

# Parabolic lead, tangent 1:9 after 18 m.
func _offset(s: float) -> float:
	return s * s / 324.0 if s < 18 else (s - 9) / 9

func _fixed() -> void:
	_box(0.9, -0.58, 13, 6.8, 0.42, 32, Color("71685e"))
	for i in range(-5, 48):
		var s := (i + 0.5) * 0.6
		var d := _offset(maxf(s, 0))
		var extra := 1.1 if i in [-1, 0] else 0.0
		_box((d + extra) / 2, -0.28, s, 2.65 + d + extra, 0.186, 0.24, Color("48352b") if i % 3 else Color("544036"))
		for x in [-G, G + d]:
			_box(x, -0.181, s, 0.32, 0.012, 0.19, IRON)
		if s >= 0:
			_box(d / 2, -0.181, s, 1.55 + d, 0.012, 0.14, IRON)
	_rail(Vector2(-G, -3), Vector2(-G, 28.5))
	_rail(Vector2(G, -3), Vector2(G, 0))
	for i in 57:
		var s := i * 0.5
		_rail(Vector2(G + _offset(s), s), Vector2(G + _offset(s + 0.5), s + 0.5))
		if i >= 12 and i < 41:
			_rail(Vector2(-G + _offset(s), s), Vector2(-G + _offset(s + 0.5), s + 0.5))
	# Wing rails bend away from the throat. Leave both flangeways clear.
	var throat := CROSS - 1.15
	_rail(Vector2(G, HEEL), Vector2(G, 13))
	_rail(Vector2(G, 13), Vector2(G, throat))
	_rail(Vector2(_offset(20.5) - G, 20.5), Vector2(G - 1.15/9, throat))
	for side: float in [-1.0, 1.0]:
		var slope := (1 + side) / 18
		var wing := G - (1 - side) * 1.15 / 18
		_rail(Vector2(wing, throat), Vector2(wing + slope * 2.5, throat + 2.5))
		_rail(Vector2(wing + slope * 2.5, throat + 2.5), Vector2(wing + slope * 3 + side * 0.08, throat + 3))
		for i in 10:
			var a := 0.1 + i * 0.06
			_rail(Vector2(G + slope*a, CROSS+a), Vector2(G + slope*(a+0.06), CROSS+a+0.06), a/0.7)
		_rail(Vector2(G + slope*0.7, CROSS+0.7), Vector2(G + slope*(28.5-CROSS), 28.5))
		var guard := side * (G - 0.12) + slope * (CROSS - 9)
		for end: float in [-1.0, 1.0]:
			var p := Vector2(guard + slope*end*1.6, CROSS + end*1.6)
			_rail(Vector2(guard, CROSS), p)
			_rail(p, p + Vector2(slope*end*0.45 - side*0.085, end*0.45))

func _machine() -> void:
	for s in [-0.3, 0.3]:
		_box(1.86, -0.15, s, 0.92, 0.074, 0.1, IRON)
	_box(1.9, 0.015, 0, 0.72, 0.26, 0.87, CASE)
	_box(1.9, 0.145, 0, 0.76, 0.032, 0.91, IRON)
	_box(1.9, 0.18, 0, 0.73, 0.05, 0.88, CASE)
	_box(1.64, -0.174, 0.05, 0.26, 0.15, 0.23, IRON)
	for s in [-0.34, 0.34]:
		for x in [1.61, 2.19]:
			_box(x, 0.214, s, 0.036, 0.018, 0.036, HEAD)
	_box(1.9, 0.208, 0, 0.24, 0.006, 0.105, IRON)

func _rail(a: Vector2, b: Vector2, ratio := 1.0) -> void:
	var p := (a + b) / 2
	var yaw := -atan2(b.x-a.x, b.y-a.y)
	var length := a.distance_to(b)
	_box(p.x, -0.022, p.y, 0.072*ratio, 0.044, length, HEAD, yaw)
	_box(p.x, -0.1, p.y, 0.019*ratio, 0.112, length, STEEL, yaw)
	_box(p.x, -0.1655, p.y, 0.118*ratio, 0.019, length, STEEL, yaw)

func _box(x: float, y: float, s: float, w: float, h: float, l: float, tint: Color, yaw := 0.0) -> void:
	if not _batches.has(tint):
		_batches[tint] = []
	_batches[tint].append(Transform3D(Basis(Vector3.UP, yaw) * Basis.from_scale(Vector3(w,h,l)), Vector3(x,y,-s)))

func _flush(parent: Node3D) -> void:
	for tint in _batches:
		var node := MeshInstance3D.new()
		var mesh := SurfaceTool.new()
		mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
		for transform: Transform3D in _batches[tint]:
			mesh.append_from(_unit, 0, transform)
		node.mesh = mesh.commit()
		var mat := StandardMaterial3D.new()
		mat.albedo_color = tint
		mat.metallic = 0.72 if tint == HEAD else 0.0
		mat.roughness = 0.32 if tint == HEAD else 0.83
		node.material_override = mat
		parent.add_child(node)
	_batches.clear()
