extends Node3D

# Window edges in pixels on the 512-wide side elevation of the original atlas.
const WINDOWS := [[8,16],[29,43],[53,67],[79,102],[111,134],[143,166],[176,199],[208,231],[240,263],[273,296],[306,329],[339,362],[372,395],[405,428],[438,461],[469,483],[496,504]]
const BLUE := "07558e"
const WHITE := "e9e7ed"
const STEEL := "343942"
const GLASS := "294c60ac"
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

func surface(color: String) -> SurfaceTool:
	if not batches.has(color):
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
		if color == GLASS:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = .12
		if color == LAMP:
			mat.emission_enabled = true
			mat.emission = Color(color)
		st.set_material(mat)
		batches[color] = st
	return batches[color]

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
	var depth := minf(.068,width*.14)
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

func body(level: int) -> void:
	box(STEEL,0,1.18,0,3.03,.21,25.5)
	box("52545b",0,1.3,0,2.99,.055,25.4)
	box(STEEL,0,.93,0,.08,.08,25.5)
	for z in [-4,0,4]:
		box("444951",0,.78,z,2.35,.55,3.12)
	for s in [-1,1]:
		var x: float = 1.51*s
		for band in [[BLUE,.98,1.24],[WHITE,1.24,1.84],["cc1732",1.84,1.93],[BLUE,1.93,2.14],[BLUE,3.13,3.29],[WHITE,3.29,3.61]]:
			box(band[0],x,(band[1]+band[2])/2,0,.09,band[2]-band[1],25.5)
		var last := -12.75
		for win in WINDOWS:
			var a: float = (win[0]-256)*25.5/512
			var b: float = (win[1]-256)*25.5/512
			var z := (a+b)/2
			var inset := minf(.068,(b-a)*.14)*.80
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
			box(BLUE,s*1.561,1.58,e*12.15,.02,1.1,.94)
			for z in [11.68,12.62]:
				box(STEEL,s*1.57,2.21,e*z,.025,2.4,.027)
			if level==0:
				box("ced0d4",s*1.59,1.96,e*11.79,.034,.23,.038)
				for j in 3:
					box(STEEL,s*1.38,.93-.18*j,e*12.15,.36,.055,.85)
		box(WHITE,0,2.44,s*12.69,2.94,2.34,.11)
		box(STEEL,0,2.35,s*12.93,1.42,2.29,.42)
		box("848585",0,2.35,s*13.15,1.07,2.04,.05)
		box(STEEL,0,.87,s*13.06,.26,.26,.73)
		box("787e85",0,4.23,s*8.42,1.82,.46,3.45)
		if level<2:
			for j in 12:
				box(STEEL,0,4.47,s*8.42+(j-5.5)*.2,1.44,.035,.086)
			for j in 5:
				box("21242b",0,2.36,s*(12.78+j*.08),1.49,2.35,.045)
		if level==0:
			for j in 20:
				var z := (j-9.5)*1.04
				box("276875",s*.91,1.74,z,1.01,.15,.56)
				box("276875",s*.91,2.05,z+signf(z)*.26,1.01,.68,.12)
				box("e6dfca",s*.91,2.39,z+signf(z)*.26,.89,.1,.125)
				box(LAMP,s*.55,3.56,z,.16,.04,.84)
	# Elliptic crown, analytic normals. Clockwise triangles viewed from outside.
	var steps: int = [40,20,8][level]
	var st := surface("93999e")
	for j in steps:
		for k in [0,2,1,2,3,1]:
			var t: float = PI*(j+k%2)/steps
			st.set_normal(Vector3(cos(t)/1.555,sin(t)/.56,0).normalized())
			st.add_vertex(Vector3(1.555*cos(t),3.61+.56*sin(t),12.75 if k>=2 else -12.75))
		for s in [-1,1]:
			for q in ([-1,j,j+1] if s<0 else [-1,j+1,j]):
				var t: float = PI*q/steps
				st.set_normal(Vector3(0,0,s))
				st.add_vertex(Vector3(0,3.61,s*12.75) if q<0 else Vector3(1.555*cos(t),3.61+.56*sin(t),s*12.75))
	box("ded9ca",0,3.635,0,3.01,.05,25.38)

func gear(kind: int, level: int, original: Array) -> void:
	var st := surface(STEEL)
	if level==0:
		var coords: Array = original[kind-1]
		for j in range(0,coords.size(),3):
			st.add_vertex(Vector3(coords[j],coords[j+1],coords[j+2]))
		st.generate_normals()
	elif kind==1:
		for s in [-1,1]:
			box(STEEL,s*1.04,0,0,.29,.38,3.52)
			if level==1:
				for e in [-1,1]:
					box("50515a",s*1.1,0,e*1.25,.33,.52,.48)
	else:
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
		var label := Label3D.new()
		label.text = "YZ25K"
		label.font_size = 64
		label.pixel_size = .002
		label.outline_size = 0
		label.modulate = Color(BLUE)
		label.rotation.y = s*PI/2
		label.position = Vector3(s*1.564,1.58,s*9.2)
		add_child(label)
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
