extends Node3D

# Visible (+X) elevation: centers from the 1770 px body span, in screen order.
# The other flank retains the original atlas until separately documented.
const SIDE_CENTERS := [44,110,179,274,386,498,610,722,834,946,1058,1170,1282,1394,1506,1653,1728]
const DRAPES := [0,0,0,0,0,1,2,0,3,0,2,1,1,3,3,0,0]
const WINDOWS := [[8,16],[29,43],[53,67],[79,102],[111,134],[143,166],[176,199],[208,231],[240,263],[273,296],[306,329],[339,362],[372,395],[405,428],[438,461],[469,483],[496,504]]
const BLUE := "194b8b"
const WHITE := "f4f4ef"
const STEEL := "343942"
const GLASS := "173342aa"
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
		if color in [ALLOY,IRON,PISTON,AC_ALLOY]:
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

const AC_ALLOY := "666c72"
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
	# Recessed pair of vestibule doors, with a separate glass inset.
	for leaf in [-1,1]:
		var x: float = leaf*.219
		box("676964",x,2.28,s*12.803,.425,1.94,.03)
		box(RUBBER,x,2.584,s*12.829,.337,.927,.025)
		box("202935",x,2.584,s*12.849,.289,.875,.014)
		box(ALLOY,x,2.081,s*12.85,.175,.024,.041)
	box(RUBBER,0,3.717,s*12.842,1.52,.255,.202)
	rod(RUBBER,Vector3(-.744,3.455,s*13.14),Vector3(.744,3.455,s*13.14),.136,16)
	for edge in [-1,1]:
		box("383638",edge*.539,2.352,s*13.179,.143,2.09,.134)
		if level<2:
			box(ALLOY,edge*.704,2.443,s*12.966,.032,2.531,.083)
			rod(IRON,Vector3(edge*.767,1.097,s*12.862),Vector3(edge*.767,2.748,s*12.862),.034)
			box(BLUE,edge*.765,2.746,s*12.866,.138,.168,.18)
			end_socket(s,edge,false,level)
	if level<2:
		box(BLUE,-s*1.267,2.974,s*12.81,.334,.496,.14)
		for y in [1.16,1.83,2.276,3.476]:
			rod(ALLOY,Vector3(-s*1.38,y,s*12.884),Vector3(-s*1.162,y,s*12.884),.013,8)
		var tail := Vector3(-s*1.56,2.74,s*12.638)
		rod(ALLOY,tail,tail-Vector3.RIGHT*s*.101,.066)
		rod("b42b1d",tail-Vector3.RIGHT*s*.101,tail-Vector3.RIGHT*s*.123,.048)
	box(STEEL,0,.88,s*13.033,.21,.24,.68)
	box(IRON,0,.88,s*13.36,.35,.23,.13)
	for j in (6 if level==0 else 2):
		var p: float = s*(12.8+j*(.061 if level==0 else .28))
		var w := .062 if level==0 else .28
		for sign_x in [-1,1]:
			box(RUBBER,sign_x*.578,2.35,p,.142,2.1,w)
		box(RUBBER,0,3.4,p,1.29,.12,w)
	for sign_x in [-1,1]:
		box(ALLOY,sign_x*.646,2.34,s*13.09,.037,2.22,.065)
		if level<2:
			for y in [1.52,2.82]:
				rod(IRON,Vector3(sign_x*.77,y,z),Vector3(sign_x*.61,y+.24,s*13.16),.026)
			rod(ALLOY,Vector3(sign_x*.87,1.42,s*12.86),Vector3(sign_x*.87,2.4,s*12.86),.018)
			for y in [1.42,2.4]:
				rod(ALLOY,Vector3(sign_x*.87,y,z),Vector3(sign_x*.87,y,s*12.86),.022)
	box(ALLOY,0,3.44,s*13.16,1.24,.084,.065)
	# Gangway landing: folded front apron with a central coupler relief.
	box(IRON,0,1.274,s*13.04,1.21,.08,.498)
	box(IRON,0,1.206,s*13.265,1.21,.061,.048)
	for side in [-1,1]:
		box(IRON,side*.489,1.136,s*13.265,.232,.081,.048)
		var cheek := surface(IRON,"apron")
		var verts := [Vector3(side*.373,1.095,s*13.289),Vector3(side*.373,1.176,s*13.289),
				Vector3(side*.303,1.176,s*13.289)]
		for idx in ([0,2,1] if side==s else [0,1,2]):
			cheek.set_normal(Vector3.BACK*s)
			cheek.add_vertex(verts[idx])
	if level==0:
		# Staggered raised tread and fasteners batched into the platform.
		var tread := surface("77736c","tread")
		for row in 6:
			for k in 15:
				var x := (k-7)*.076+.016*(row%2)
				var pos := Vector3(x,1.318,s*(12.85+row*.077))
				var dx := Vector3.RIGHT*.012
				var dz := Vector3.BACK*.024
				var corners := [pos+dx,pos+dz,pos-dx,pos-dz]
				for h in 4:
					var a: Vector3 = corners[h]-Vector3.UP*.005
					var b: Vector3 = corners[(h+1)%4]-Vector3.UP*.005
					tread.set_normal((b-pos).cross(a-pos).normalized())
					for point in [pos,a,b]:
						tread.add_vertex(point)
		for row in 2:
			for k in 15:
				var stud := Vector3((k-7)*.08,1.203+row*.064,s*13.286)
				rod("77736c",stud,stud+Vector3.BACK*s*.009,.009,6)
	roof_unit(s,level)
	if level<2:
		end_fittings(s,level)

# Electrical insertion is independent of the train pipe and the coupling.
# Only the selected lower fitting swaps meshes; the coach cache stays shared.
static var socket_meshes := {}
var sockets := {}

func set_lower_plug(end: int, side: int, inserted: bool) -> void:
	var key := Vector2i(end,side)
	var node: Node3D = sockets[key]
	for lod in 2:
		var variant := Vector4i(end,side,lod,int(inserted))
		if not socket_meshes.has(variant):
			batches.clear()
			end_socket(end,side,true,lod,inserted)
			var mesh := ArrayMesh.new()
			for st in batches.values():
				st.commit(mesh)
			socket_meshes[variant] = mesh
		node.get_child(lod).mesh = socket_meshes[variant]

func add_lower_socket(end: int, side: int) -> void:
	var node := part(self,"Socket_%d_%d"%[end,side],Vector3.ZERO)
	sockets[Vector2i(end,side)] = node
	for lod in 2:
		var mi := MeshInstance3D.new()
		mi.name = "LOD%d"%lod
		mi.visibility_range_begin = 0 if lod==0 else 55
		mi.visibility_range_end = 55 if lod==0 else 160
		node.add_child(mi)
	set_lower_plug(end,side,false)


func end_socket(s: int, side: int, lower: bool, level: int, inserted := false) -> void:
	var out := Vector3.BACK*s
	var up := Vector3.UP
	var across := Vector3.RIGHT
	var wall := Vector3(side*(.985 if lower else 1.208),1.085 if lower else 1.52,s*12.747)
	var nose := wall+out*(.157 if inserted else .114)
	var count := 18 if level==0 else 10
	var casting := "726b61"
	var trim := "918778"
	rod(IRON,wall,wall+out*.027,.115,count)
	rod(RUBBER,wall+out*.027,wall+out*.042,.098,count)
	rod(casting,wall+out*.042,nose-out*(.037 if inserted else 0.),.094 if inserted else .087,count)
	var pivot := nose+up*.001
	if inserted:
		var stem := nose-out*.052
		var axis := (up+out*.408).normalized()
		var cap := stem+axis*.102
		# The inserted plug casting has a tapered neck, two raised cheeks and
		# a narrow recessed slot. Keep the top ring distinct from the upper lid.
		rod(casting,stem-up*.048,cap,.077,count)
		var boot := CylinderMesh.new()
		boot.top_radius = .077
		boot.bottom_radius = .048
		boot.height = .109
		boot.rings = 0
		boot.radial_segments = count
		surface(casting).append_from(boot,0,Transform3D(Basis.IDENTITY,stem-up*.067+out*.016))
		rod("38332f",nose+out*.022-up*.046,nose+out*.057+up*.049,.009,8)
		rod(IRON,cap,cap+axis*.012,.086,count)
		rod(trim,cap+axis*.012,cap+axis*.023,.084,count)
		rod(RUBBER,cap+axis*.023,cap+axis*.024,.061,count)
		var lip := TorusMesh.new()
		lip.inner_radius = .057
		lip.outer_radius = .078
		lip.rings = count
		lip.ring_segments = 6
		surface(trim).append_from(lip,0,Transform3D(Basis(Quaternion(up,axis)),cap+axis*.026))
		var neck := stem+out*.012
		rod(casting,neck-up*.035,neck-up*.13,.060,count)
		rod(IRON,neck-up*.119,neck-up*.158,.048,count)
		rod(trim,neck-up*.151,neck-up*.166,.043,count)
		var lead := PackedVector3Array()
		for j in 9:
			var t := j/8.0
			lead.append(neck-up*(.161+.245*t)+out*(.059*t*t))
		tube(RUBBER,lead,.029)
		for flank in [-1,1]:
			var rib: Vector3 = nose+across*flank*.038
			rod(casting,rib-up*.084-out*.002,rib+up*.062+out*.046,.032,count)
			rod(IRON,rib+across*flank*.014,pivot+across*flank*.088,.023,8)
		if level==0:
			var bridge := cap+axis*.024
			for sign_x in [-1,1]:
				var stud: Vector3 = bridge+across*sign_x*.052
				rod(IRON,stud,stud+axis*.034,.009,8)
				rod(trim,stud,stud+axis*.012,.014,8)
			rod(IRON,bridge+axis*.034-across*.052,bridge+axis*.034+across*.052,.008,8)
	else:
		rod(IRON,nose,nose+out*.009,.093,count)
		rod(trim,nose+out*.009,nose+out*.022,.091,count)
		rod(casting,nose+out*.022,nose+out*.029,.076,count)
		pivot+=up*.014
		if level==0:
			var hinge := nose+up*.091
			rod(IRON,hinge-across*.039,hinge+across*.039,.014,10)
			box(casting,hinge.x,hinge.y-.014,hinge.z,.035,.049,.052)
			rod(IRON,nose+out*.058-across*.079+up*.012,nose+out*.058+across*.079+up*.012,.009,8)
	# Folded wire latch, both ends seated on the side trunnions.
	var offset := out*.123-up*.167
	var spread := .089
	for u in [-1,1]:
		var lug: Vector3 = pivot+across*spread*u
		var knee := lug+out*.073-up*.017
		rod(IRON,lug-across*.024,lug+across*.024,.018,8)
		rod(trim,lug,knee,.009,8)
		rod(trim,knee,lug+offset,.009,8)
		if level==0:
			rod(PISTON,lug+across*.022*u,lug+across*.031*u,.011,6)
	rod(trim,pivot+offset-across*.095,pivot+offset+across*.095,.009,8)

func end_fittings(s: int, level: int) -> void:
	var x := -s*.976
	var out := Vector3.BACK*s
	var base := Vector3(x,1.52,12.815*s)
	rod(IRON,base,base+Vector3.UP*2.125,.023)
	var bend := base+Vector3(-s*.114,-.174,0)
	rod(IRON,base,bend,.023)
	rod(IRON,bend,bend-Vector3.UP*.43,.023)
	for h in [1.62,2.16,2.89,3.49]:
		var anchor := Vector3(x,h,12.741*s)
		rod(STEEL,anchor,anchor+out*.076,.03)
		rod(ALLOY,anchor+out*.074,anchor+out*.074+Vector3.UP*.026,.032)
	box("183867",-s*1.267,2.974,s*12.884,.342,.503,.015)
	for h in [2.813,3.142]:
		rod(PISTON,Vector3(-s*1.428,h-.036,s*12.896),Vector3(-s*1.428,h+.036,s*12.896),.012,8)
	for h in [1.16,1.83,2.276,3.476]:
		for pos in [1.38,1.162]:
			var foot := Vector3(-s*pos,h,s*12.75)
			rod(ALLOY,foot,foot+out*.134,.013,8)
	for edge in [-1,1]:
		var hook := Vector3(edge*.776,3.262,s*12.931)
		box(IRON,hook.x,hook.y,s*12.846,.076,.069,.21)
		var spring_end := hook+Vector3(0,-.209,s*.052)
		if level==0:
			var coil := PackedVector3Array()
			for j in 65:
				var t := j/64.0
				coil.append(hook.lerp(spring_end,t)+Vector3(.022*cos(8*TAU*t),0,.022*sin(8*TAU*t)))
			tube(PISTON,coil,.005)
		else:
			rod(IRON,hook,spring_end,.022,6)
		rod(IRON,spring_end,Vector3(edge*.64,2.581,s*13.122),.009,6)

# Single shared RGBA tile per grille style; opaque border and punched openings.
static var vent_maps := {}
func vent_surface(style: String) -> SurfaceTool:
	if batches.has(style):
		return batches[style]
	if not vent_maps.has(style):
		# Match the 654 x 1230 mm aperture; equal texel pitch on both axes.
		var fine := style=="perforated"
		var size := Vector2i(384,720) if fine else Vector2i(256,256)
		var img := Image.create(size.x,size.y,false,Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		for y in range(6,size.y-6):
			for x in range(6,size.x-6):
				var hole := false
				if fine:
					var dx := (x+4*((y/8)%2))%8-4
					var dy := y%8-4
					hole = dx*dx+dy*dy<=8 and abs(y-360)>5
				else:
					hole = y%12<7 and abs(x-128)>5 and y%85>4
				if hole:
					img.set_pixel(x,y,Color(1,1,1,0))
		img.generate_mipmaps()
		vent_maps[style] = ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = vent_maps[style]
	mat.albedo_color = Color(AC_ALLOY)
	## Preserve area coverage when subpixel holes merge in the mip chain.
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if style=="perforated" else BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = .5
	mat.metallic = .38
	mat.roughness = .48
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	batches[style] = st
	return st

func ac_y(x: float) -> float:
	return 4.683-.208*x*x

# Sweep along longitudinal Z. Leave actual slots in the casing under the masks.
func ac_patch(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float,
		lift: float, steps: int) -> void:
	for j in steps:
		for k in [0,1,2,2,1,3]:
			var u: float = float(j+k%2)/steps
			var v: float = 1 if k>=2 else 0
			var x := lerpf(x0,x1,u)
			st.set_uv(Vector2(u,v))
			st.set_normal(Vector3(.416*x,1,0).normalized())
			st.add_vertex(Vector3(x,ac_y(x)+lift,lerpf(z0,z1,v)))

# Six swept blades below the curved mesh. Span stations set radius,
# angular sweep, half-chord and pitch (in metres and radians).
func condenser(center: Vector3, level: int) -> void:
	var segments: int = [32,18,10][level]
	# Close the four corners of each half-bay with sheet metal up to
	# the circular inlet. Sample the rectangle corners explicitly.
	var plate := surface("80878b","fan_deck")
	var corners := [Vector3(.327,0,.304),Vector3(-.327,0,.304),
			Vector3(-.327,0,-.304),Vector3(.327,0,-.304)]
	var divisions: int = [10,6,3][level]
	for face in 4:
		for j in divisions:
			for k in [0,2,1,1,2,3]:
				var along: float = float(j+k%2)/divisions
				var edge: Vector3 = corners[face].lerp(corners[(face+1)%4],along)
				plate.set_normal(Vector3.UP)
				plate.add_vertex(center+Vector3.UP*.014+(edge.normalized()*.271 if k<2 else edge))
	var ring := TorusMesh.new()
	ring.inner_radius = .264
	ring.outer_radius = .287
	ring.rings = segments
	ring.ring_segments = 6
	surface("6d767c").append_from(ring,0,Transform3D(Basis.IDENTITY,center+Vector3.UP*.014))
	rod("939da1",center-Vector3.UP*.074,center+Vector3.UP*.035,.092,segments)
	if level==0:
		rod("b3babc",center+Vector3.UP*.035,center+Vector3.UP*.041,.078,20)
		for bolt in 4:
			var p := center+Vector3.UP*.04+Vector3.RIGHT.rotated(Vector3.UP,bolt*PI/2)*.058
			rod(STEEL,p,p+Vector3.UP*.006,.009,6)
	var stations := [[.078,0.,.028,.017],[.142,.045,.048,.015],[.219,.19,.063,.012],[.245,.28,.053,.01]]
	var st := surface("acb7bb","rotor")
	var spans: Array = [[0,1,2,3],[0,2,3],[0,3]][level]
	for i in 6:
		var previous := PackedVector3Array()
		for idx in spans:
			var section: Array = stations[idx]
			var radial := Vector3.RIGHT.rotated(Vector3.UP,i*TAU/6+section[1])
			var tangent := Vector3.UP.cross(radial)
			var mid := center+radial*float(section[0])
			var chord := tangent*float(section[2])+Vector3.UP*float(section[3])
			var edge := PackedVector3Array([mid-chord,mid+chord])
			if not previous.is_empty():
				for tri in [[previous[0],previous[1],edge[0]],[edge[0],previous[1],edge[1]]]:
					var normal: Vector3 = (tri[2]-tri[0]).cross(tri[1]-tri[0]).normalized()
					for point in tri:
						st.set_normal(normal)
						st.add_vertex(point)
			previous = edge

func roof_unit(s: int, level: int) -> void:
	var ac := -10.07 if s<0 else 8.98
	var shell := surface(AC_ALLOY,"arched")
	var back := surface("262b30","cavity")
	var caps := surface(AC_ALLOY,"caps")
	var steps: int = [28,14,7][level]
	var z0 := ac-1.217
	var z1 := ac+1.217
	var grille := ac+s*.535
	var a := grille-.615
	var b := grille+.615
	ac_patch(shell,-1,1,z0,a,0,steps)
	ac_patch(shell,-1,1,b,z1,0,steps)
	ac_patch(back,-1,1,a-.015,b+.015,-.163,steps)
	for sign_z in [-1,1]:
		condenser(Vector3(0,4.587,grille+sign_z*.304),level)
	box(STEEL,0,4.578,grille,.636,.153,.019)
	var cuts := [-1.,-.947,-.405,-.327,.327,.405,.947,1.]
	for i in 7:
		var st := shell
		if i%2==1:
			st = vent_surface("perforated" if i==3 else "louvres")
		ac_patch(st,cuts[i],cuts[i+1],a,b,0,maxi(1,roundi(steps*(cuts[i+1]-cuts[i])*.5)))
	for e in [-1,1]:
		var z: float = ac+e*1.217
		var cover: float = ac-s*.62
		# End closure, viewed from outside.
		for j in steps:
			for k in ([0,1,2,2,1,3] if e>0 else [0,2,1,1,2,3]):
				var x: float = -1.+2.*(j+k%2)/steps
				caps.set_normal(Vector3(0,0,e))
				caps.add_vertex(Vector3(x,ac_y(x) if k<2 else 4.11,z))
		box(AC_ALLOY,e*.967,4.29,ac,.035,.37,2.434)
		box(STEEL,e*.96,4.099,ac,.08,.098,2.434)
		box(AC_ALLOY,e*.992,4.291,cover,.016,.366,1.194)
		box("282c2f",e*.99,4.287,grille,.01,.217,1.108)
		var vent := vent_surface("louvres")
		for k in ([0,1,2,2,1,3] if e>0 else [0,2,1,1,2,3]):
			var u: float = k%2
			var v: float = 1 if k>=2 else 0
			vent.set_normal(Vector3(e,0,0))
			vent.set_uv(Vector2(u,v))
			vent.add_vertex(Vector3(e,4.173+.224*v,lerpf(a,b,u)))
		if level<2:
			ac_patch(shell,-.997,.997,z-.015,z+.015,.009,steps)
			box(AC_ALLOY,e*.991,4.467,ac,.026,.023,2.433)
			box(AC_ALLOY,e*.991,4.141,ac,.026,.064,2.433)
	if level<2:
		ac_patch(shell,-.923,.923,ac-s*.625-.499,ac-s*.625+.499,.014,steps)
		ac_patch(shell,-1,1,a-.016,a+.016,.012,steps)
		ac_patch(shell,-1,1,b-.016,b+.016,.012,steps)

func curtain(side: int,z: float,width: float,style: int,level: int) -> void:
	if style==0 or level==2:
		return
	for edge in [-1,1]:
		var span := .145 if style==1 else .222
		var folds := 5 if level==0 else 1
		var c := "305792" if style==1 or (style==3 and edge<0) else "e1e1d5"
		for j in folds:
			var offset := width*.5-.046-span*(j+.5)/folds
			box(c,side*(1.435+.012*(j%2)),2.63,z+edge*offset,.019,.969,span/folds+.002)

func underframe(level: int) -> void:
	# Camera +X looks along -X: positive longitudinal Z is screen left.
	box(STEEL,0,.93,0,.08,.08,25.5)
	for side in [-1,1]:
		box(STEEL,side*1.31,.965,0,.108,.11,22.6)
		for e in [-1,1]:
			box(IRON,side*1.026,.515,e*11.243,.52,.646,.66)
			if level<2:
				box("68747a",side*1.3,.515,e*11.243,.04,.538,.569)
				rod(IRON,Vector3(side*1.326,.605,e*11.31),Vector3(side*1.373,.605,e*11.31),.094)
	box("525d65",0,.629,5.0,2.20,.583,1.12)
	for side in [-1,1]:
		if level<2:
			box("71818a",side*1.112,.63,5.0,.025,.473,1.012)
			for e in [-1,1]:
				box(IRON,side*1.14,.79,5.0+e*.418,.05,.134,.034)
			rod(IRON,Vector3(side*.85,.79,-6.38),Vector3(side*.85,.79,4.42),.039)
			rod(STEEL,Vector3(side*.68,.68,-6.38),Vector3(side*.68,.68,.71),.032)
		for tank in [[-3.12,.248,1.18],[-5.37,.203,1.01]]:
			var z: float = tank[0]
			var radius: float = tank[1]
			var half: float = tank[2]*.5
			var base := Vector3(side*.95,.595,z)
			var seg := 16 if level==0 else 8
			rod("64717a",base-Vector3.BACK*half,base+Vector3.BACK*half,radius,seg)
			if level<2:
				for e in [-1,1]:
					var collar: Vector3 = base+Vector3.BACK*e*half*.62
					rod(STEEL,collar-Vector3.BACK*.024,collar+Vector3.BACK*.024,radius+.014,seg)
					box(STEEL,collar.x,.862,collar.z,.078,.196,.055)
					var end: Vector3 = base+Vector3.BACK*e*half
					rod("586269",end,end+Vector3.BACK*e*.069,radius*.81,seg)
					rod(IRON,end,end+Vector3.BACK*e*.224,.04)
				rod(IRON,base-Vector3.UP*radius,base-Vector3.UP*(radius+.109),.038)
		box(IRON,side*.77,.754,-.666,.545,.31,1.086)
		if level<2:
			rod(STEEL,Vector3(side*1.054,.708,-1.47),Vector3(side*1.054,.708,-.38),.105)
			for j in 4:
				box(STEEL,side*1.07,.783,-.232-j*.189,.16,.102,.064)

# Closed, flush vestibule: the waist stripe continues across the leaf.
func vestibule_door(side: int, end: int, level: int) -> void:
	var z := end*12.15
	var bottom := .574
	for band in [[BLUE,bottom,1.155],[WHITE,1.155,1.814],["c62737",1.814,1.99],
			[WHITE,1.99,2.055],[BLUE,2.055,2.14],[BLUE,3.13,3.294]]:
		box(band[0],side*1.548,(band[1]+band[2])*.5,z,.024,band[2]-band[1],.889)
	box(BLUE,side*1.48,.778,end*12.667,.15,.406,.166)
	box(BLUE,side*1.483,.778,end*11.638,.144,.406,.137)
	box(RUBBER,side*1.504,.561,z,.145,.067,.963)
	box(STEEL,side*1.507,.522,z,.134,.023,.892)
	for edge in [11.698,12.602]:
		box(RUBBER,side*1.562,1.943,end*edge,.019,2.738,.023)
	box(STEEL,side*1.563,3.306,z,.018,.022,.925)
	# Diagonal fairing and inner return below the main side rail.
	var skin := surface(BLUE,"skirt")
	var tri := [Vector3(side*1.555,.981,end*11.354),Vector3(side*1.555,.981,end*11.57),
		Vector3(side*1.555,bottom,end*11.57)]
	var normal := Vector3.RIGHT*side
	for k in ([0,2,1] if side==end else [0,1,2]):
		skin.set_normal(normal)
		skin.add_vertex(tri[k])
	if level==2:
		return
	var brace := surface(IRON,"sill")
	for k in ([0,1,2] if side==end else [0,2,1]):
		brace.set_normal(normal)
		brace.add_vertex([Vector3(side*1.448,.973,end*11.354),Vector3(side*1.448,.478,end*11.354),
			Vector3(side*1.448,.478,end*11.627)][k])
	var bolt := Vector3(side*1.435,.62,end*11.43)
	rod(PISTON,bolt,bolt+normal*.032,.031,8)
	for edge in [11.646,12.654]:
		var grip := Vector3(side*1.617,1.371,end*edge)
		rod(ALLOY,grip,grip+Vector3.UP*.993,.016,8)
		for dy in [0.,.993]:
			var tip: Vector3 = grip+Vector3.UP*dy
			rod(WHITE,tip-normal*.079,tip,.022,8)
	for h in [1.279,1.574]:
		box(RUBBER,side*1.564,h,end*11.876,.01,.123,.047)
		if level==0:
			box(STEEL,side*1.571,h,end*11.886,.009,.105,.012)
	if level==0:
		box(IRON,side*1.582,.56,z,.019,.026,.878)

func body(level: int) -> void:
	box(STEEL,0,1.18,0,3.03,.21,25.5)
	box("52545b",0,1.3,0,2.99,.055,25.4)
	underframe(level)
	if level<2:
		# Separate roof hoops, not flat painted lines.
		for j in range(-8,9):
			var z := j*1.208
			if absf(z-8.98)<1.29 or absf(z+10.07)<1.29:
				continue
			var arc := PackedVector3Array()
			for k in 25:
				var t := PI*k/24
				arc.append(Vector3(1.556*cos(t),3.61+.727*sin(t),z))
			tube("858d99",arc,.008)
	for s in [-1,1]:
		end_details(s,level)
		stripes(s)
		box("adb3bb",s*1.564,3.605,0,.052,.05,25.51)
		var x: float = 1.51*s
		for band in [[BLUE,.98,1.155],[WHITE,1.155,1.814],["c62737",1.814,1.99],[WHITE,1.99,2.055],[BLUE,2.055,2.14],[BLUE,3.13,3.29],[WHITE,3.29,3.61]]:
			box(band[0],x,(band[1]+band[2])/2,0,.09,band[2]-band[1],25.5)
		var last := -12.75
		for index in WINDOWS.size():
			var win: Array = WINDOWS[index]
			var a: float = (win[0]-256)*25.5/512
			var b: float = (win[1]-256)*25.5/512
			var slot := SIDE_CENTERS.size()-1-index
			var split: bool = win[0] in [29,53,79,240,438,469]
			if s>0:
				var center: float = (885-SIDE_CENTERS[slot])*25.5/1770
				var half := .263 if slot in [0,16] else (.318 if slot in [1,2,15] else .527)
				a = center-half
				b = center+half
				split = slot in [1,2,3,9,15]
			var z := (a+b)/2
			curtain(s,z,b-a,DRAPES[slot] if s>0 else 0,level)
			if (s>0 and slot in [1,2,15]) or (s<0 and index in [1,2,15]):
				box("98acaf",s*1.423,2.635,z,.021,.97,b-a-.04)
			var inset := minf(.058,(b-a)*.14)*.80
			box(BLUE,x,2.635,(last+a+inset)/2,.09,.99,a+inset-last)
			last = b-inset
			var clear_width := b-a-2*inset
			for y in [2.14+inset*.5,3.13-inset*.5]:
				box(BLUE,x,y,z,.09,inset,clear_width)
			box(GLASS if level<2 else "233a49",x,2.635,z,.016,.99-2*inset,clear_width)
			if level<2:
				window_trim(s,z,b-a,split,level)
		box(BLUE,x,2.635,(last+12.75)/2,.09,.99,12.75-last)
		for e in [-1,1]:
			vestibule_door(s,e,level)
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
		for side in [-1,1]:
			add_lower_socket(s,side)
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
		_add_end_rails(s)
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

func _add_end_rails(s: int) -> void:
	var guard := part(self,"EndGuard%d"%(s+1),Vector3(0,0,s*13.102))
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(ALLOY)
	material.metallic = .58
	for y in [1.47,2.16]:
		var bar := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.height = .954
		mesh.top_radius = .018
		mesh.bottom_radius = .018
		mesh.radial_segments = 8
		mesh.rings = 0
		mesh.material = material
		bar.mesh = mesh
		bar.rotation.z = PI/2
		bar.position.y = y
		guard.add_child(bar)

func link_end(end: int,other: Node3D,half := 12.75) -> void:
	get_node("EndGuard%d"%(end+1)).visible = other==null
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
