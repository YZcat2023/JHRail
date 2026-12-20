extends Node3D
## Local forward = -Z, running surface y=0. Visual model, not a shop drawing.
## Left/right layout: https://www.mlzp.cc/portal.php?mod=view&aid=220
const Ballast := preload("res://src/core/ballast.gd")
const NUMBERS := [6, 9, 12, 18]
const G := TrackBuilder.RAIL_HALF_GAUGE
const THROW := 0.15
const TIP := 0.041
const GAP := 0.12 # rail centre separation at check rails and wings
const STEEL := Color("724f3e")
const HEAD := Color("c1c0b9")
const IRON := Color("383735")
const CASE := Color("48534e")
const PIN := Color("969285")
@export_enum("6:6", "9:9", "12:12", "18:18") var number: int = 9
@export var left_hand := false
# Supply TrackBuilder.build(...).materials before entering the tree to share
# route textures and live weather changes. Demo defaults to aged timber.
var track_materials: Dictionary = {}
var travel := 0.0
var target := 0.0
var heel: float
var crossing: float
var finish: float
var _moving := Node3D.new()
var _blades: Array[Node3D] = []
var _bars: Array[Node3D] = []
var _batches := {}
var _unit := BoxMesh.new()

func _ready() -> void:
	assert(number in NUMBERS)
	heel = 0.8 * number
	crossing = (2.0 * G + 0.675) * number
	finish = crossing + 0.7 * number
	var frame := Node3D.new()
	add_child(frame)
	if left_hand:
		frame.scale.x = -1
	_unit.size = Vector3.ONE
	if track_materials.is_empty():
		track_materials = TrackBuilder.Finish.materials("aged","wood")
	_bed(frame)
	_fixed(frame)
	_machine()
	_flush(frame, "drive")
	frame.add_child(_moving)
	_moving.name = "DriveAndStretcher"
	_link(0, _moving)
	for i in range(1, ceili(heel / 2.4)):
		var bar := Node3D.new()
		frame.add_child(bar)
		_link(1.8 * i, bar)
	for side: float in [-1.0, 1.0]:
		var blade := Node3D.new()
		frame.add_child(blade)
		_blades.append(blade)
		blade.position = Vector3(_closed(side, heel), 0, -heel)
		for i in 48:
			var a := heel * i / 48
			var b := heel * (i + 1) / 48
			_rail(Vector2(_closed(side,a),a) - Vector2(blade.position.x,heel),
				Vector2(_closed(side,b),b) - Vector2(blade.position.x,heel),
				_width(a), _width(b), side, i == 0)
		_flush(blade, "rail")
	_pose()

func request_route(branch: bool) -> bool:
	if travel != target:
		return false
	target = 1.0 if branch else 0.0
	return true

func _process(delta: float) -> void:
	if travel != target:
		travel = move_toward(travel, target, delta / 2.5)
		if is_equal_approx(travel, target):
			travel = target
		_pose()

func _pose() -> void:
	# Shear about the heel keeps every stretcher joint at its own sleeper bay.
	for blade in _blades:
		var dx := THROW * (1.0 - travel if blade.position.x < 0 else -travel)
		blade.basis = Basis(Vector3.RIGHT, Vector3.UP, Vector3(dx / heel, 0, 1))
	for bar in _bars:
		bar.position.x = THROW * (0.5 - travel) * (1.0 + bar.position.z / heel)

# Parabolic lead with initial tip angle and continuous tangent 1:N at 1.8N.
func _offset(s: float) -> float:
	var u := maxf(s, 0.0) / number
	return u * (0.25 + u / 4.8) if u < 1.8 else u - 0.675

func _closed(side: float, s: float) -> float:
	return (G if side > 0 else _offset(s) - G) - side * TIP * (1.0 - s / heel) ** 2

func _width(s: float) -> float:
	return lerpf(0.01 / 0.072, 1, smoothstep(0, heel * 0.57, s))

func _link(s: float, bar: Node3D) -> void:
	_bars.append(bar)
	bar.position.z = -s
	var half := THROW * 0.5 * (1.0 - s / heel)
	var a := _closed(-1,s) + half
	var b := _closed(1,s) - half
	_box((a+b)/2, -0.218, 0, b-a, 0.042, 0.064, IRON)
	for x: float in [a,b]:
		var inside := x + (0.067 if x == a else -0.067)
		_box(x, -0.165, 0, 0.027, 0.125, 0.072, STEEL)
		_box((x+inside)/2, -0.103, 0, 0.086, 0.04, 0.108, IRON)
		_box(inside, -0.091, 0, 0.036, 0.052, 0.044, PIN)
	if s == 0:
		_box(1.205, -0.218, 0, 1.27, 0.04, 0.04, PIN)
		_box(1.195, -0.222, 0.11, 1.22, 0.025, 0.025, PIN)
		_box(b, -0.165, 0.064, 0.03, 0.135, 0.126, IRON)
		for x in [0.98, 1.18]:
			_box(x, -0.218, 0, 0.093, 0.074, 0.074, IRON)
	_flush(bar)

func _bed(parent: Node3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := ceili((finish+3)*3)
	var noise := FastNoiseLite.new()
	noise.frequency = 1.2
	const ROWS := 19
	for i in range(steps+1):
		var s := lerpf(-3, finish, float(i)/steps)
		var left := -1.72 + noise.get_noise_2d(-2,s)*0.09
		var right := 1.72 + maxf(_offset(s),0.82*smoothstep(0,1,2-absf(s))) + noise.get_noise_2d(2,s)*0.09
		for j in ROWS:
			var x := lerpf(left,right,clampf((j-2.0)/(ROWS-5),0,1))
			var slope := maxi(2-j,j-ROWS+3)
			if slope > 0:
				x += signf(j-2)*[0.0,0.33,1.23][slope]
			var n := noise.get_noise_2d(x,s)
			var y := TrackBuilder.BALLAST_TOP + n*0.026
			if slope > 0:
				y -= 0.09 if slope == 1 else 0.39
			var shade := 0.87 + 0.12*n - maxf(slope,0)*0.08
			st.set_color(Color(shade,shade,shade))
			st.set_uv(Vector2(x+n*0.04,s)/Ballast.TILE)
			st.add_vertex(Vector3(x,y,-s))
			if i and j:
				var k := i*ROWS+j
				for idx in [k-ROWS-1,k-1,k-ROWS,k-ROWS,k-1,k]:
					st.add_index(idx)
	st.generate_normals()
	st.generate_tangents()
	var bed := MeshInstance3D.new()
	bed.mesh = st.commit()
	bed.material_override = track_materials.ballast
	parent.add_child(bed)

func _seat(x: float, s: float, width: float, slide := false) -> void:
	_box(x, -0.181, s, width, 0.012, 0.195, IRON)
	for side: float in [-1.0,1.0]:
		var bolt := x + side * (width/2 - 0.038)
		_box(bolt, -0.156, s, 0.048, 0.04, 0.064, STEEL)
		_box(bolt, -0.129, s, 0.028, 0.018, 0.032, PIN)
		if not slide:
			_box(bolt-side*0.025, -0.146, s, 0.064, 0.022, 0.045, IRON)

func _fixed(frame: Node3D) -> void:
	var ties := SurfaceTool.new()
	ties.begin(Mesh.PRIMITIVE_TRIANGLES)
	var concrete := TrackBuilder._sleeper_mesh()
	for i in range(-5, floori(finish/0.6)):
		var s := (i + 0.5) * 0.6
		var d := _offset(s)
		var extra := 1.1 if i in [-1, 0] else 0.0
		var length := 2.65+d+extra
		var xf := Transform3D(Basis.IDENTITY,Vector3((d+extra)/2,0,-s))
		# Long bearers need a flat seat across all four rails.
		if track_materials.sleeper_style == "concrete" and d+extra == 0:
			ties.append_from(concrete,0,xf)
		else:
			ties.append_from(TrackBuilder.Finish.bearer(length,i),0,xf)
		var frog := absf(s-crossing) < number*0.24 + 0.6
		for side: float in [-1,1]:
			var x := -G if side < 0 else G+d
			if s >= 0 and s < heel:
				var span := d + TIP + THROW*(1-s/heel)
				_seat(x-side*span/2,s,span+0.28,true)
			elif frog:
				_seat(x-side*0.09,s,0.47)
			else:
				_seat(x,s,0.28)
		if frog:
			_seat(d/2,s,absf(d-2*G)+0.64)
			for side: float in [-1,1]:
				var toe := d/2 + side * (absf(d-2*G)/2 + 0.187)
				_box(toe,-0.147,s,0.095,0.056,0.115,IRON)
				_box(toe,-0.107,s,0.045,0.028,0.049,PIN)
		elif s >= heel:
			_seat(G,s,0.28)
			_seat(d-G,s,0.28)
	var sleepers := MeshInstance3D.new()
	sleepers.name = "Sleepers"
	sleepers.mesh = ties.commit()
	sleepers.material_override = track_materials.sleeper
	frame.add_child(sleepers)
	# Indexed boxes and unindexed swept rails must use different surfaces.
	_flush(frame)
	_rail(Vector2(-G,-3),Vector2(-G,0))
	_rail(Vector2(-G,0),Vector2(-G,heel),1,1,1)
	_rail(Vector2(-G,heel),Vector2(-G,finish))
	_rail(Vector2(G,-3),Vector2(G,0))
	_curve(G,0,heel,-1)
	_curve(G,heel,finish)
	var throat := crossing - number*GAP
	_curve(-G,heel,throat)
	_rail(Vector2(G,heel),Vector2(G,throat))
	_frog(throat)
	_flush(frame, "rail")

func _curve(x: float, start: float, end: float, trim := 0.0) -> void:
	var steps := ceili((end-start)/0.4)
	for i in steps:
		var a := lerpf(start,end,float(i)/steps)
		var b := lerpf(start,end,float(i+1)/steps)
		_rail(Vector2(x+_offset(a),a),Vector2(x+_offset(b),b),1,1,trim)

func _frog(throat: float) -> void:
	# A single machined V nose, splitting into two exit rails at full width.
	var nose := crossing + 0.072*number
	_rail(Vector2(G+0.005,crossing+0.01*number),Vector2(G+0.036,nose),0.14,2.0,0.0,true)
	for side: float in [-1,1]:
		var slope := (1+side)/(2*number)
		var start := G - GAP*(1-side)/2
		var wing := Vector2(start+slope*0.27*number,throat+0.27*number)
		_rail(Vector2(start,throat),wing)
		_rail(wing,wing+Vector2(slope*0.48+side*0.072,0.48),1,1,0.0,false,true)
		_rail(Vector2(G+slope*(nose-crossing),nose),Vector2(G+slope*(finish-crossing),finish))
		var guard := side*(G-GAP) + slope*(crossing-0.675*number)
		for end: float in [-1,1]:
			var span := 0.175*number*end
			var p := Vector2(guard+slope*span,crossing+span)
			_rail(Vector2(guard,crossing),p)
			_rail(p,p+Vector2(slope*end*0.48-side*0.08,end*0.48),1,1,0.0,false,true)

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
	for s in [0,0.11]:
		_box(1.49,-0.218,s,0.16,0.076,0.08,STEEL)
		_box(1.41,-0.218,s,0.025,0.086,0.09,IRON)
	for s in [-0.27,0.27]:
		_box(2.27,0.131,s,0.046,0.08,0.128,PIN)
		_box(1.53,0.118,s,0.042,0.105,0.065,IRON)
	for i in 5:
		_box(1.9,0.212,0.18+i*0.035,0.42,0.018,0.016,CASE)
	_box(2.276,-0.023,0,0.09,0.135,0.16,IRON)

# Sweep a continuous flanged section. The running face alone is polished.
func _rail(a: Vector2, b: Vector2, wa := 1.0, wb := 1.0,
		trim := 0.0, cap_a := false, cap_b := false) -> void:
	# Plane the facing feet so a closed blade can actually meet its stock rail.
	var section := PackedVector2Array(TrackBuilder.RAIL_BODY)
	section.reverse()
	if trim != 0:
		for k in section.size():
			if section[k].x * trim > 0.036:
				section[k].x = 0.036 * trim
	if cap_a or cap_b:
		var cap := _surface(STEEL)
		var triangles := Geometry2D.triangulate_polygon(section)
		var at := a if cap_a else b
		cap.set_normal(Vector3.BACK if cap_a else Vector3.FORWARD)
		if cap_a:
			triangles.reverse()
		for k in triangles:
			var pt := section[k]
			cap.set_uv(pt * 0.5)
			cap.add_vertex(Vector3(at.x + pt.x * (wa if cap_a else wb), pt.y, -at.y))
	var body_u := 0.0
	for j in section.size()-1:
		body_u += section[j].distance_to(section[j+1])
	for i in section.size():
		var tint := HEAD if i == section.size()-1 else STEEL
		var mesh := _surface(tint)
		var p: Vector2 = section[i]
		var q: Vector2 = section[(i+1)%section.size()]
		var u := Vector3(a.x+p.x*wa,p.y,-a.y)
		var v := Vector3(a.x+q.x*wa,q.y,-a.y)
		var w := Vector3(b.x+p.x*wb,p.y,-b.y)
		var z := Vector3(b.x+q.x*wb,q.y,-b.y)
		mesh.set_normal((v-u).cross(w-u).normalized())
		# Match TrackBuilder sweep UVs even when a route uses textured steel.
		var scale_uv := 0.4 if tint == HEAD else 0.5
		var u0 := 0.0 if tint == HEAD else body_u
		body_u -= p.distance_to(q)
		var u1 := q.x-p.x if tint == HEAD else body_u
		for vertex: Vector3 in [u,w,v,v,w,z]:
			var across := u0 if vertex == u or vertex == w else u1
			mesh.set_uv(Vector2(across,-vertex.z)*scale_uv)
			mesh.add_vertex(vertex)

func _surface(tint: Color) -> SurfaceTool:
	if not _batches.has(tint):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batches[tint] = st
	return _batches[tint]

func _box(x: float, y: float, s: float, w: float, h: float, l: float, tint: Color) -> void:
	_surface(tint).append_from(_unit,0,Transform3D(Basis.from_scale(Vector3(w,h,l)),Vector3(x,y,-s)))

func _flush(parent: Node3D, kind := "") -> void:
	for tint in _batches:
		var node := MeshInstance3D.new()
		var mesh: SurfaceTool = _batches[tint]
		if kind == "rail" and tint == HEAD:
			node.name = "RunningFaces"
		if kind == "rail":
			mesh.generate_tangents()
		node.mesh = mesh.commit()
		if kind == "rail":
			node.material_override = track_materials.rail if tint == HEAD else track_materials.rail_rust
		elif kind == "drive":
			var paint := ShaderMaterial.new()
			paint.shader = preload("res://src/core/point_machine.gdshader")
			paint.set_shader_parameter("paint",tint)
			node.material_override = paint
		else:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = tint
			mat.roughness = 0.83
			node.material_override = mat
		parent.add_child(node)
	_batches.clear()
