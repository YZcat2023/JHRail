extends Node3D
## Cab fairings and cooling deck in vehicle coordinates, in metres above rail.
## The roof replaces the donor cap; the frame, number boards and glass are independent.
const EDGE := 3.555
const TIP := 10.1450
const OUTLINE := [Vector2(0, 10.145), Vector2(1.3, 10.145), Vector2(1.41, 10.123), Vector2(1.5, 10.075), Vector2(1.565, 10), Vector2(1.6, 9.915)]
const PAINT := {
	"enamel":"a0a7ad", "shoulder":"929ba3", "deck":"797f85", "edge":"545c65",
	"recess":"232931", "seal":"343c45", "slat":"858e95", "steel":"6a737a",
	"bronze":"b39764", "lamp":"eee4cf", "reflector":"b4b7ae", "bolt":"92989c",
	"blue_rim":"304b78", "lens":"c6d3d8"
}
static var _levels: Array[ArrayMesh] = []
static var _cut := {}
var _tools := {}
var _lod := 0
var _skin: MeshInstance3D

func _ready() -> void:
	var car := get_parent() as Node3D
	var local := car.global_transform.affine_inverse()
	for part: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if part.mesh == null or is_ancestor_of(part): continue
		var xf := local * part.global_transform
		if (xf * part.mesh.get_aabb()).end.y <= EDGE + .0005: continue
		_replace_cap(part, xf)
	if _levels.is_empty():
		for lod in 3: _levels.append(_make(lod))
	_skin = MeshInstance3D.new()
	_skin.name = "DF8B_Roof"
	_skin.mesh = _levels[0]
	add_child(_skin)

func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera: return
	var distance := camera.global_position.distance_to(global_position)
	var next := int(distance >= 48.) + int(distance >= 145.)
	if next != _lod:
		_lod = next
		_skin.mesh = _levels[_lod]

# Several material batches contain both lower lamps and roof fittings. Cut only
# upper triangles. Remove empty instances so TrainNode cannot re-enable them.
func _replace_cap(part: MeshInstance3D, xf: Transform3D) -> void:
	var original := part.mesh
	var key := [original, xf]
	if not _cut.has(key):
		var lower := ArrayMesh.new()
		for s in original.get_surface_count():
			var arrays := original.surface_get_arrays(s)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices := PackedInt32Array()
			if arrays[Mesh.ARRAY_INDEX] != null: indices = arrays[Mesh.ARRAY_INDEX]
			if indices.is_empty(): indices = PackedInt32Array(range(vertices.size()))
			var kept := PackedInt32Array()
			for i in range(0,indices.size(),3):
				var high := -INF
				var low := INF
				for j in 3:
					var y := (xf * vertices[indices[i+j]]).y
					high = maxf(y, high)
					low = minf(y, low)
				if high > EDGE+.0005 and low >= 3.49: continue
				kept.append_array(indices.slice(i,i+3))
			if kept.is_empty(): continue
			arrays[Mesh.ARRAY_INDEX] = kept
			lower.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			lower.surface_set_material(lower.get_surface_count()-1,original.surface_get_material(s))
		_cut[key] = lower
	var result: ArrayMesh = _cut[key]
	if result.get_surface_count():
		part.mesh = result
	else:
		part.mesh = null
		part.get_parent().remove_child(part)
		part.queue_free()

func _surface(key: String) -> SurfaceTool:
	if not _tools.has(key):
		var mat := StandardMaterial3D.new()
		mat.resource_name = "DF8B_Roof_"+key
		mat.albedo_color = Color(PAINT[key])
		mat.roughness = .76
		if key in ["bronze","steel","bolt","reflector"]:
			mat.metallic = .62
			mat.roughness = .32 if key=="reflector" else .53
		if key=="blue_rim":
			mat.metallic = .46
			mat.roughness = .26
		if key=="lamp": mat.roughness = .18
		if key=="lens":
			mat.roughness = .1
			mat.albedo_color.a = .18
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.cull_mode = BaseMaterial3D.CULL_BACK
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(mat)
		_tools[key] = st
	return _tools[key]

# Godot uses clockwise front faces. Choose winding from the physical normal,
# independently on each end, including the concave horn interiors.
func _face(key: String,a: Vector3,b: Vector3,c: Vector3,d: Vector3,n: Vector3, ns: Array=[]) -> void:
	var st := _surface(key)
	var points := [a,b,c,d]
	var order := [0,1,2,0,2,3] if (b-a).cross(c-a).dot(n)<0. else [0,2,1,0,3,2]
	for k: int in order:
		st.set_normal(n.normalized() if ns.is_empty() else ns[k])
		st.add_vertex(points[k])

func _box(key: String,at: Vector3,size: Vector3,rot:=Basis.IDENTITY) -> void:
	var box := BoxMesh.new()
	box.size = size
	_surface(key).append_from(box,0,Transform3D(rot,at))

func _tube(key: String,a: Vector3,b: Vector3,r: float,sides: int) -> void:
	var y := (b-a).normalized()
	var x := y.cross(Vector3.UP if absf(y.y)<.9 else Vector3.RIGHT).normalized()
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = a.distance_to(b)
	m.radial_segments = sides
	m.rings = 0
	_surface(key).append_from(m,0,Transform3D(Basis(x,y,x.cross(y)),(a+b)*.5))

func _outline(x: float) -> float:
	for i in range(1,OUTLINE.size()):
		var a: Vector2 = OUTLINE[i-1]
		var b: Vector2 = OUTLINE[i]
		if x<=b.x: return lerpf(a.y,b.y,inverse_lerp(a.x,b.x,x))
	return OUTLINE[-1].y

# Two parameters: transverse shoulder angle and longitudinal turn down the brow.
func _shell(x: float,theta: float,phi: float,side: int,end: int) -> Vector3:
	var width := x + .62*sin(theta)
	var peak := .785-.121*sin(phi)*sin(phi)
	var z := 9.31+(_outline(width)-9.31)*(1.-cos(phi))
	return Vector3(side*width,EDGE+peak*cos(theta)*cos(phi),end*z)

func _normal(u: float,v: float,side: int,end: int) -> Vector3:
	var a := maxf(0.,u-.98)/.62
	var n := Vector3(side*sin(a)*cos(v),cos(a)*cos(v),end*sin(v))
	return n.normalized()

func _arch(lod: int) -> void:
	var steps: int = [16,8,4][lod]
	var turns: int = [12,6,3][lod]
	for side: int in [-1,1]:
		for j in range(-1,steps):
			var a := maxf(0.,float(j)/steps*PI*.5)
			var b := float(j+1)/steps*PI*.5
			var xa := .98 if j>=0 else 0.
			var va := _shell(xa,a,0,side,1)
			var vb := _shell(.98,b,0,side,1)
			var na := _normal(xa+a*.62,0,side,1)
			var nb := _normal(.98+b*.62,0,side,1)
			_face("shoulder",va,vb,vb*Vector3(1,1,-1),va*Vector3(1,1,-1),na+nb,[na,nb,nb,na])
			for end: int in [-1,1]:
				for k in turns:
					var c := float(k)/turns*PI*.5
					var d := float(k+1)/turns*PI*.5
					var normals := [_normal(xa+a*.62,c,side,end),_normal(.98+b*.62,c,side,end),_normal(.98+b*.62,d,side,end),_normal(xa+a*.62,d,side,end)]
					_face("enamel",_shell(xa,a,c,side,end),_shell(.98,b,c,side,end),_shell(.98,b,d,side,end),_shell(xa,a,d,side,end),normals[0]+normals[2],normals)
					var pa := _shell(xa,a,PI*.5,side,end)
					var pb := _shell(.98,b,PI*.5,side,end)
					_tube("seal",pa,pb,.017,8)
		_tube("seal",Vector3(side*1.603,EDGE,-9.31),Vector3(side*1.603,EDGE,9.31),.019,8)

func _shoulder_point(side: int,t: float,z: float,depth: float) -> Vector3:
	return Vector3(side*(.98+(.62+depth)*sin(t)),EDGE+(.785+depth)*cos(t),z)

func _intake(side: int,z: float,w: float,lod: int) -> void:
	var slats: int = [16,10,5][lod]
	var pitch := 1.24/slats
	for i in slats:
		var a := .135+i*pitch
		var b := a+pitch
		var normal := Vector3(side*sin(a),cos(a),0.)
		var l := z-w/2.
		var r := z+w/2.
		_face("recess",_shoulder_point(side,a,l,.014),_shoulder_point(side,a,r,.014),_shoulder_point(side,b,r,.014),_shoulder_point(side,b,l,.014),normal)
		var p := _shoulder_point(side,a,l,.022)
		var q := _shoulder_point(side,a+pitch*.82,l,.064)
		var h := Vector3.BACK*w
		var n := h.cross(q-p).normalized()*side
		_face("slat",p,q,q+h,p+h,n)
		var under := q-normal*.012
		_face("edge",q,under,under+h,q+h,(q-p).normalized())
		for x in [l,r]:
			_tube("edge",_shoulder_point(side,a,x,.039),_shoulder_point(side,b,x,.039),.026,6)

# Radial profiles in a vertical plane. An inward-facing flare is separate from
# the painted barrel; the end cap is a triangle fan, not a zero-radius quad.
func _lathe(key: String,center: Vector3,end: int,profile: Array,sides: int,inside:=false) -> void:
	var st := _surface(key)
	for j in range(1,profile.size()):
		var a: Vector2 = profile[j-1]
		var b: Vector2 = profile[j]
		for i in sides:
			var u := TAU*i/sides
			var v := TAU*(i+1)/sides
			var r := Vector3(cos(u),sin(u),0)
			var s := Vector3(cos(v),sin(v),0)
			var axis := Vector3.BACK*end
			var p := center+axis*a.x+r*a.y
			var q := center+axis*a.x+s*a.y
			var h := center+axis*b.x+s*b.y
			var k := center+axis*b.x+r*b.y
			var sign_n := -1. if inside else 1.
			var n1 := (r*(b.x-a.x)-axis*(b.y-a.y)).normalized()*sign_n
			var n2 := (s*(b.x-a.x)-axis*(b.y-a.y)).normalized()*sign_n
			if b.y==0.:
				st.set_normal(n1)
				for point in ([p,h,q] if end>0 else [p,q,h]): st.add_vertex(point)
			else:
				_face(key,p,q,h,k,n1+n2,[n1,n2,n2,n1])

func _cab(end: int,lod: int) -> void:
	var n: int = [36,20,12][lod]
	var head := Vector3(0,3.924,end*(TIP-.26))
	_lathe("blue_rim",head,end,[Vector2(-.22,.228),Vector2(.159,.216),Vector2(.17,.184)],n)
	_lathe("seal",head,end,[Vector2(.15,.19),Vector2(.183,.186),Vector2(.183,.164)],n)
	_lathe("reflector",head,end,[Vector2(.118,.139),Vector2(.142,.128),Vector2(.164,.096),Vector2(.175,.045),Vector2(.178,0)],n,true)
	_lathe("lamp",head,end,[Vector2(.144,.048),Vector2(.155,.044),Vector2(.164,.026),Vector2(.168,0)],n)
	_lathe("lens",head,end,[Vector2(-.228,0),Vector2(-.224,.052),Vector2(-.213,.105),Vector2(-.195,.145)],n)
	_box("seal",Vector3(0,4.349,end*9.066),Vector3(1.18,.064,.624))
	_box("deck",Vector3(0,4.536,end*9.066),Vector3(1.10,.324,.57))
	_box("enamel",Vector3(0,4.7,end*9.066),Vector3(1.132,.028,.602))
	for side: int in [-1,1]:
		var horn := Vector3(.608*side,4.506,9.19*end)
		_box("edge",horn+Vector3(0,-.102,0),Vector3(.087,.151,.132))
		_lathe("steel",horn,end,[Vector2(-.19,.046),Vector2(-.08,.057),Vector2(.025,.034),Vector2(.15,.05),Vector2(.232,.097),Vector2(.244,.099),Vector2(.244,.085)],n/2)
		_lathe("bronze",horn,end,[Vector2(.07,.022),Vector2(.153,.038),Vector2(.244,.086)],n/2,true)
		_tube("recess",horn+Vector3.BACK*end*.055,horn+Vector3.BACK*end*.079,.026,n/2)
		_tube("edge",horn-Vector3.BACK*end*.202,horn-Vector3.BACK*end*.18,.05,n/2)
		if lod<2:
			_box("recess",Vector3(side*.554,4.54,9.07*end),Vector3(.014,.24,.44))
			for j in (7 if lod==0 else 4):
				_box("steel",Vector3(.564*side,4.435+j*(.033 if lod==0 else .058),end*9.07),Vector3(.041,.013,.443),Basis(Vector3.BACK,.43*side))
			_tube("edge",Vector3(.82*side,4.346,8.98*end),Vector3(.82*side,4.553,8.98*end),.018,8)
		_intake(side,6.97*end,1.02,lod)

func _hatch(z: float,length: float,lod: int) -> void:
	_box("seal",Vector3(0,4.354,z),Vector3(1.93,.042,length))
	_box("deck",Vector3(0,4.389,z),Vector3(1.86,.052,length-.052))
	if lod==2: return
	for side: int in [-1,1]:
		_box("edge",Vector3(.892*side,4.42,z),Vector3(.029,.025,length-.09))
		if lod==0:
			for e: int in [-1,1]:
				var center := Vector3(.71*side,4.412,z+e*(length*.5-.133))
				_tube("bolt",center,center+Vector3.UP*.022,.022,6)
				var prev := center+Vector3(-.082,0,0)
				for j in range(1,9):
					var point := center+Vector3(-.082*cos(j*PI/8.),.058*sin(j*PI/8.),0)
					_tube("edge",prev,point,.009,6)
					prev = point

func _cooler(z: float,lod: int) -> void:
	_box("recess",Vector3(0,4.371,z),Vector3(1.98,.087,2.16))
	var count: int = [15,10,6][lod]
	var pitch := 2.08/count
	for i in count:
		var x := (i+.5)*pitch-1.04
		var slope := .38 if z>0. else -.38
		_box("slat",Vector3(0,4.505-.054*x*x,z+x),Vector3(1.86,.017,pitch*.92),Basis(Vector3.RIGHT,slope))
	for side: int in [-1,1]:
		_box("edge",Vector3(side*.954,4.443,z),Vector3(.065,.158,2.17))
		_box("steel",Vector3(0,4.446,z+side*1.054),Vector3(1.92,.127,.051))
	for x in [-.48,0.,.48]:
		_box("seal",Vector3(x,4.543,z),Vector3(.018,.023,2.13))

func _make(lod: int) -> ArrayMesh:
	_tools.clear()
	_arch(lod)
	for end: int in [-1,1]:
		_cab(end,lod)
		_hatch(8.106*end,1.16,lod)
		_hatch(6.947*end,1.11,lod)
		_hatch(5.69*end,1.346,lod)
		_cooler(3.89*end,lod)
		_cooler(1.668*end,lod)
		for side: int in [-1,1]:
			for z in [8.68,7.515,6.38,5.,2.78,.56]:
				var steps: int = [12,7,4][lod]
				for j in steps:
					var a := PI*.5*j/steps
					var b := PI*.5*(j+1)/steps
					_tube("edge",_shoulder_point(side,a,z*end,.004),_shoulder_point(side,b,z*end,.004),.007,5)
	_hatch(0,1.078,lod)
	var mesh := ArrayMesh.new()
	for key in _tools:
		var st: SurfaceTool = _tools[key]
		st.index()
		st.commit(mesh)
	_tools.clear()
	return mesh
