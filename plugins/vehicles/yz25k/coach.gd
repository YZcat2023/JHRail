extends Node3D

# Window edges in pixels on the 512-wide side elevation of the original atlas.
const WINDOWS := [[8,16],[29,43],[53,67],[79,102],[111,134],[143,166],[176,199],[208,231],[240,263],[273,296],[306,329],[339,362],[372,395],[405,428],[438,461],[469,483],[496,504]]
const BLUE := "194b8b"
const WHITE := "f4f4ef"
const STEEL := "343942"
const GLASS := "142e45db"
const RIM := "bec6cd"
const PROFILE := preload("res://plugins/vehicles/yz25k/window_normal.tres")
const LAMP := "fff2cf"
static var cache := {}
var batches := {}
var hoses := {}

func part(parent: Node3D, title: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = title
	n.position = pos
	parent.add_child(n)
	return n

func surface(color: String, group := "") -> SurfaceTool:
	var key := color+group
	if not batches.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(color)
		mat.roughness = .38
		if color == RIM:
			mat.normal_enabled = true
			mat.normal_texture = PROFILE
			mat.texture_repeat = false
			mat.vertex_color_use_as_albedo = true
			mat.metallic = .32
			mat.roughness = .31
		if color in [ALLOY,IRON,PISTON]:
			mat.metallic = .58
			mat.roughness = .27 if color==PISTON else .55
		if color in [RUBBER,STEEL]:
			mat.roughness = .84
		if color == GLASS:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = .12
		if color == LAMP:
			mat.emission_enabled = true
			mat.emission = Color(color)
		st.set_material(mat)
		batches[key] = st
	return batches[key]

func box(c: String,x: float,y: float,z: float,w: float,h: float,l: float) -> void:
	var m := BoxMesh.new()
	m.size = Vector3(w,h,l)
	surface(c).append_from(m,0,Transform3D(Basis.IDENTITY,Vector3(x,y,z)))

# U crosses the frame from exterior lip to glazing gasket. V follows the rim.
# The same tangent-space profile works on both sides and on the divider.
func rim_quad(st: SurfaceTool, side: int, outer: Vector2, next: Vector2,
		inner: Vector2, next_inner: Vector2, u0: float, u1: float) -> void:
	var n := Vector3(side,0,0)
	var points := [outer,next,inner,next_inner]
	var colors := [Color.WHITE,Color.WHITE,Color.WHITE,Color.WHITE]
	if u0 > .5:
		colors.fill(Color("343b43"))
	var order := [0,1,2,2,1,3] if side > 0 else [0,2,1,2,3,1]
	for i in order:
		var q: Vector2 = points[i]
		var dir: Vector2 = (points[2+i%2]-points[i%2]).normalized()
		st.set_normal(n)
		st.set_tangent(Plane(Vector3(0,dir.y,dir.x),1.0))
		st.set_uv(Vector2(u0 if i<2 else u1,0.0 if i%2==0 else 1.0))
		st.set_color(colors[i])
		st.add_vertex(Vector3(side*1.558,q.y,q.x))

func window_trim(side: int, z: float, width: float, split: bool, lod: int) -> void:
	var st := surface(RIM)
	var depth := minf(.058,width*.14)
	var radius := depth*1.47
	var center := Vector2(z,2.635)
	var half := Vector2(width,.99)*.5
	var arc_steps := 4 if lod==0 else 1
	var outer := PackedVector2Array()
	var inside := PackedVector2Array()
	for corner in 4:
		var sign_xy := Vector2(1 if corner in [0,3] else -1,1 if corner<2 else -1)
		var origin := center + sign_xy*(half-Vector2.ONE*radius)
		for j in arc_steps+1:
			var axis := Vector2.from_angle((corner+float(j)/arc_steps)*PI*.5)
			outer.append(origin+axis*radius)
			inside.append(origin+axis*(radius-depth))
	for i in outer.size():
		var j := (i+1)%outer.size()
		var a := outer[i].lerp(inside[i],.72)
		var b := outer[j].lerp(inside[j],.72)
		rim_quad(st,side,outer[i],outer[j],a,b,0,.72)
		rim_quad(st,side,a,b,inside[i],inside[j],.72,1)
	if split:
		var left := z-width*.5+depth
		var right := z+width*.5-depth
		rim_quad(st,side,Vector2(left,2.631),Vector2(right,2.631),
				Vector2(left,2.669),Vector2(right,2.669),0,1)

const ALLOY := "a1a8b0"
const IRON := "504d49"
const RUBBER := "26262a"
const PISTON := "93948e"

# Cylinder axis follows the two mount points; retain right-handed bases.
func rod(c: String, a: Vector3, b: Vector3, radius: float, sides := 10) -> void:
	var y := (b-a).normalized()
	var x := y.cross(Vector3.RIGHT if absf(y.x)<.9 else Vector3.UP).normalized()
	var m := CylinderMesh.new()
	m.height = a.distance_to(b)
	m.top_radius = radius
	m.bottom_radius = radius
	m.radial_segments = sides
	m.rings = 0
	surface(c).append_from(m,0,Transform3D(Basis(x,y,x.cross(y)),(a+b)*.5))

# Smooth swept tube for helical springs and flexible hoses.
func tube(c: String, path: PackedVector3Array, r: float) -> void:
	var st := surface(c,"sweep")
	var old := PackedVector3Array()
	var old_norm := PackedVector3Array()
	var axis := Vector3.RIGHT
	for i in path.size():
		var tangent := (path[mini(i+1,path.size()-1)]-path[maxi(0,i-1)]).normalized()
		axis = axis.slide(tangent).normalized()
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		for k in 6:
			var n := axis.rotated(tangent,TAU*k/6)
			ring.append(path[i]+r*n)
			normals.append(n)
		if i:
			for k in 6:
				for j in [0,2,1,1,2,3]:
					var q: int = (k+j%2)%6
					st.set_normal(old_norm[q] if j<2 else normals[q])
					st.add_vertex(old[q] if j<2 else ring[q])
		old = ring
		old_norm = normals

func suspension(side: int, lod: int) -> void:
	var x := side*1.22
	box(IRON,x,.285,0,.27,.14,3.55)
	box(IRON,x,-.255,0,.36,.085,.94)
	for j in 3:
		var y := -.20+j*.14
		rod(IRON if j!=1 else RUBBER,Vector3(x,y,0),Vector3(x,y+.135,0),.319 if j!=1 else .362,16)
	if lod==0:
		for y in [-.076,.064,.184]:
			rod(PISTON,Vector3(x,y,0),Vector3(x,y+.021,0),.369,20)
	for end in [-1,1]:
		var z: float = end*1.25
		box(IRON,x,-.19,z,.28,.087,.79)
		rod(IRON,Vector3(x,0,z),Vector3(side*1.44,0,z),.154,12)
		for f in [-1,1]:
			var p := Vector3(x,-.153,z+f*.253)
			if lod==0:
				var path := PackedVector3Array()
				for j in 61:
					var t := TAU*j/12
					path.append(p+Vector3(.098*cos(t),j*.006,.098*sin(t)))
				tube("3e3b38",path,.024)
			else:
				rod(IRON,p,p+Vector3.UP*.36,.12,8)
		if lod==0:
			var foot := Vector3(side*1.425,-.146,z)
			rod(PISTON,foot,foot+Vector3.UP*.425,.034)
			rod(IRON,foot,foot+Vector3.UP*.25,.058)
			for j in 6:
				var a := Vector3(side*1.44,.108*sin(TAU*j/6),z+.108*cos(TAU*j/6))
				rod(PISTON,a,a+Vector3.RIGHT*side*.02,.016,6)
	if lod==0:
		rod(IRON,Vector3(side*1.53,.202,-.59),Vector3(side*1.53,.202,.59),.043)
		for e in [-1,1]:
			var joint := Vector3(side*1.53,.202,e*.47)
			rod(IRON,joint-Vector3.BACK*.047,joint+Vector3.BACK*.047,.085)
			var base := Vector3(side*1.42,-.278,e*.417)
			rod(IRON,base,base+Vector3.UP*.191,.039)
			rod(PISTON,base,base+Vector3.UP*.036,.063,6)
		var path := PackedVector3Array()
		for j in 17:
			var t := j/16.0
			path.append(Vector3(side*1.54,.04+.25*t-.29*sin(PI*t),.15+.61*t))
		tube("383637",path,.019)

# Negative-space slashes, traced from the supplied side photograph.
func stripes(side: int) -> void:
	var st := surface(WHITE,"stripe")
	for e in [-1,1]:
		for u in [167,197,233,276,327,385]:
			var z: float = e*(10.49-(u-167)*.0048)
			for i in ([0,1,2,2,1,3] if side*e>0 else [0,2,1,2,3,1]):
				st.set_normal(Vector3(side,0,0))
				st.add_vertex(Vector3(side*1.557,1.99-.176*(i/2),z-e*(.065*(i%2)+.106*(i/2))))

func end_details(s: int, level: int) -> void:
	var z := s*12.71
	box(BLUE,0,2.296,z,3.10,2.628,.081)
	box(RUBBER,0,2.31,s*12.77,1.24,2.18,.04)
	box("152a40",0,2.28,s*12.803,.89,1.94,.03)
	box(GLASS,0,2.67,s*12.827,.65,.86,.014)
	box(STEEL,0,.88,s*13.033,.21,.24,.68)
	box(IRON,0,.88,s*13.36,.35,.23,.13)
	for j in (6 if level==0 else 2):
		var p: float = s*(12.8+j*(.061 if level==0 else .28))
		var w := .062 if level==0 else .28
		for sign_x in [-1,1]:
			box(RUBBER,sign_x*.578,2.35,p,.142,2.1,w)
		box(RUBBER,0,3.4,p,1.29,.12,w)
	for sign_x in [-1,1]:
		box(ALLOY,sign_x*.58,2.34,s*13.16,.084,2.22,.065)
		if level<2:
			for y in [1.52,2.82]:
				rod(IRON,Vector3(sign_x*.77,y,z),Vector3(sign_x*.61,y+.24,s*13.16),.026)
			var p := Vector3(sign_x*1.15,1.27,z)
			rod(STEEL,p,p+Vector3.BACK*s*.125,.104)
			rod("872632",p+Vector3.BACK*s*.125,p+Vector3.BACK*s*.142,.072)
			rod(ALLOY,Vector3(sign_x*.87,1.42,s*12.86),Vector3(sign_x*.87,2.4,s*12.86),.018)
			for y in [1.42,2.4]:
				rod(ALLOY,Vector3(sign_x*.87,y,z),Vector3(sign_x*.87,y,s*12.86),.022)
			box(IRON,sign_x*.93,1.03,s*12.84,.19,.18,.18)
	box(ALLOY,0,3.44,s*13.16,1.24,.084,.065)
	box(ALLOY,0,1.27,s*13.04,1.21,.056,.4)
	var ac := s*10.48
	box("93989b",0,4.34,ac,1.86,.54,2.43)
	box("bec1c2",0,4.625,ac,1.85,.05,2.42)
	if level<2:
		for e in [-1,1]:
			var f := Vector3(0,4.65,ac+e*.42)
			rod(STEEL,f,f+Vector3.UP*.018,.337,20)
			for j in 13:
				box(STEEL,e*.934,4.478,ac+s*(.11+j*.083),.027,.174,.049)
			if level==0:
				for j in range(-4,5):
					var length := 2*sqrt(.337*.337-j*j*.0049)
					box(ALLOY,j*.07,4.675,f.z,.015,.012,length)
				for j in 16:
					box(STEEL,e*.704,4.655,ac+(j-7.5)*.13,.32,.018,.05)

func body(level: int) -> void:
	box(STEEL,0,1.18,0,3.03,.21,25.5)
	box("52545b",0,1.3,0,2.99,.055,25.4)
	box(STEEL,0,.93,0,.08,.08,25.5)
	for z in [-4.65,-2.1,1.32,4.53]:
		box(IRON,0,.794,z,1.91,.45,1.73)
		if level<2:
			for j in [-1,1]:
				box(STEEL,0,.794,z+j*.67,1.96,.49,.061)
	for s in [-1,1]:
		end_details(s,level)
		stripes(s)
		rod(STEEL,Vector3(.88*s,.78,-.94),Vector3(.88*s,.78,.26),.206,12)
		box("adb3bb",s*1.564,3.605,0,.052,.05,25.51)
		var x: float = 1.51*s
		for band in [[BLUE,.98,1.155],[WHITE,1.155,1.814],["c62737",1.814,1.99],[WHITE,1.99,2.055],[BLUE,2.055,2.14],[BLUE,3.13,3.29],[WHITE,3.29,3.61]]:
			box(band[0],x,(band[1]+band[2])/2,0,.09,band[2]-band[1],25.5)
		var last := -12.75
		for win in WINDOWS:
			var a: float = (win[0]-256)*25.5/512
			var b: float = (win[1]-256)*25.5/512
			var z := (a+b)/2
			var inset := minf(.058,(b-a)*.14)*.80
			box(BLUE,x,2.635,(last+a+inset)/2,.09,.99,a+inset-last)
			last = b-inset
			var clear_width := b-a-2*inset
			for y in [2.14+inset*.5,3.13-inset*.5]:
				box(BLUE,x,y,z,.09,inset,clear_width)
			box(GLASS if level<2 else "233a49",x,2.635,z,.016,.99-2*inset,clear_width)
			if level<2:
				window_trim(s,z,b-a,win[0] in [29,53,79,240,438,469],level)
		box(BLUE,x,2.635,(last+12.75)/2,.09,.99,12.75-last)
		for e in [-1,1]:
			box(BLUE,s*1.561,1.555,e*12.15,.02,1.16,.94)
			box(BLUE,s*1.559,2.16,e*12.69,.01,2.34,.12)
			for z in [11.68,12.62]:
				box(STEEL,s*1.57,2.21,e*z,.025,2.4,.027)
			if level==0:
				box("ced0d4",s*1.59,1.96,e*11.79,.034,.23,.038)
				for j in 3:
					box(STEEL,s*1.38,.93-.18*j,e*12.15,.36,.055,.85)
			box(BLUE,s*1.561,3.28,e*12.15,.019,.296,.94)
			if level<2:
				rod(ALLOY,Vector3(s*1.619,1.31,e*11.64),Vector3(s*1.619,2.37,e*11.64),.019)
				for y in [1.31,2.37]:
					rod(ALLOY,Vector3(x,y,e*11.64),Vector3(s*1.619,y,e*11.64),.018)
		for z in [-10.95,-9.77,10.95]:
			box("9aadb5",s*1.439,2.572,z,.023,.828,.48)
		if level==0:
			for j in 20:
				var z := (j-9.5)*1.04
				box("276875",s*.91,1.74,z,1.01,.15,.56)
				box("276875",s*.91,2.05,z+signf(z)*.26,1.01,.68,.12)
				box("e6dfca",s*.91,2.39,z+signf(z)*.26,.89,.1,.125)
				box(LAMP,s*.55,3.56,z,.16,.04,.84)
	# Elliptic crown, analytic normals. Clockwise triangles viewed from outside.
	var steps: int = [40,20,8][level]
	var st := surface("a7adb6")
	var cap := surface(BLUE,"end")
	for j in steps:
		for k in [0,2,1,2,3,1]:
			var t: float = PI*(j+k%2)/steps
			st.set_normal(Vector3(cos(t)/1.555,sin(t)/.725,0).normalized())
			st.add_vertex(Vector3(1.555*cos(t),3.61+.725*sin(t),12.75 if k>=2 else -12.75))
		for s in [-1,1]:
			for q in ([-1,j,j+1] if s<0 else [-1,j+1,j]):
				var t: float = PI*q/steps
				cap.set_normal(Vector3(0,0,s))
				cap.add_vertex(Vector3(0,3.61,s*12.75) if q<0 else Vector3(1.555*cos(t),3.61+.725*sin(t),s*12.75))
	box("ded9ca",0,3.635,0,3.01,.05,25.38)

func gear(kind: int, level: int, original: Array) -> void:
	if kind==1 and level<2:
		for side in [-1,1]:
			suspension(side,level)
		for e in [-1,1]:
			box(STEEL,0,.213,e*.57,2.35,.21,.22)
	elif kind==1:
		for side in [-1,1]:
			box(STEEL,side*1.04,0,0,.29,.38,3.52)
	elif level==0:
		var st := surface(STEEL,"wheel")
		var coords: Array = original[kind-1]
		# Retain the original hub and wheel web; exclude legacy flat sprite quads.
		for j in range(0,coords.size(),9):
			var tri := PackedVector3Array()
			for offset in [0,3,6]:
				var k: int = j+offset
				tri.append(Vector3(coords[k],coords[k+1],coords[k+2]))
			if tri[0].distance_to(tri[1])>.82 or tri[1].distance_to(tri[2])>.82 or tri[2].distance_to(tri[0])>.82:
				continue
			for point in tri:
				st.add_vertex(point)
		st.generate_normals()
		rod(IRON,Vector3(-1.21,0,0),Vector3(1.21,0,0),.089,12)
		for side in [-1,1]:
			rod(IRON,Vector3(side*.67,0,0),Vector3(side*.79,0,0),.441,36)
			rod(PISTON,Vector3(side*.689,0,0),Vector3(side*.764,0,0),.476,36)
	else:
		var st := surface(STEEL)
		for s in [-1,1]:
			var m := CylinderMesh.new()
			m.radial_segments = 16 if level==1 else 8
			m.rings = 0
			m.top_radius = .475
			m.bottom_radius = .475
			m.height = .13
			st.append_from(m,0,Transform3D(Basis(Vector3.BACK,PI/2),Vector3(.72*s,0,0)))

func add_lods(parent: Node3D,kind: int) -> void:
	if not cache.has(kind):
		cache[kind] = []
		var original: Array = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/vehicles/yz25k/running_gear.json"))
		for level in 3:
			batches.clear()
			if kind==0:
				body(level)
			else:
				gear(kind,level,original)
			var mesh := ArrayMesh.new()
			for st in batches.values():
				st.commit(mesh)
			cache[kind].append(mesh)
	for level in 3:
		var mi := MeshInstance3D.new()
		mi.name = "LOD%d"%level
		mi.mesh = cache[kind][level]
		mi.visibility_range_begin = [0,55,160][level]
		mi.visibility_range_end = [55,160,0][level]
		parent.add_child(mi)

func _init() -> void:
	add_lods(part(self,"Exterior",Vector3.ZERO),0)
	for s in [-1,1]:
		var bog := part(self,"bogey_A" if s<0 else "bogey_B",Vector3(0,.523,s*9))
		add_lods(bog,1)
		for e in [-1,1]:
			var pivot := part(bog,"Axle%d"%(e+1),Vector3(0,-.048,e*1.25))
			pivot.rotation.z = -PI/2
			var wheel := part(pivot,"wheel_%d"%(e+1),Vector3.ZERO)
			wheel.set_meta("roll_radius",.475)
			var hub := part(wheel,"Hub",Vector3.ZERO)
			hub.rotation.z = PI/2
			add_lods(hub,2)
		for j in [2,6,10]:
			var lamp := OmniLight3D.new()
			lamp.position = Vector3(0,3.26,j*s)
			lamp.omni_range = 2.65
			lamp.light_color = Color(LAMP)
			lamp.light_energy = .48
			lamp.distance_fade_enabled = true
			lamp.distance_fade_begin = 40
			add_child(lamp)
		var hose := part(self,"Hose%d"%(s+1),Vector3(.47*s,.938,12.75*s))
		hoses[s] = hose
		for j in 8:
			var rod := MeshInstance3D.new()
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = .028 if j<7 else .05
			cylinder.bottom_radius = cylinder.top_radius
			cylinder.height = 1
			cylinder.radial_segments = 8
			cylinder.rings = 0
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color("232122" if j<7 else "887763")
			cylinder.material = mat
			rod.mesh = cylinder
			hose.add_child(rod)
	_process(0)

func link_end(end: int,other: Node3D,half := 12.75) -> void:
	hoses[end].set_meta("peer",weakref(other) if other else null)
	hoses[end].set_meta("half",half)

func _process(_delta: float) -> void:
	for s in hoses:
		var hose: Node3D = hoses[s]
		var peer: WeakRef = hose.get_meta("peer",null) if hose.has_meta("peer") else null
		var target: Node3D = peer.get_ref() if peer else null
		var tip := Vector3(-.14*s,-.65,.27*s)
		if target and target.is_inside_tree():
			tip = hose.to_local(target.to_global(Vector3(-.47*s,.938,-s*hose.get_meta("half"))))*.5-Vector3.UP*.419
		var a := Vector3.ZERO
		for j in 8:
			var t := (j+1)/8.0
			var b := tip*t-Vector3.UP*.09*sin(PI*t)
			var y := (b-a).normalized()
			var x := y.cross(Vector3.RIGHT).normalized()
			hose.get_child(j).transform = Transform3D(Basis(x,b-a,x.cross(y)),(a+b)*.5)
			a = b
