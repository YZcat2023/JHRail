extends RefCounted
## CR400AF nose in the vehicle's own coordinates. Positive Z leads into the car.
## Sections sampled from the disconnected silver cap, from keel to crown.
## First pair is the shell split (x,y); remaining samples are Z relative to
## -13 m along the ray from the tip, at the six nonzero RADII below.
const SECTIONS := [
	[0, 0.5515, -0.7498, -0.7105, -0.6424, -0.5313, -0.3926, -0.3176],
	[0.0946, 0.5548, -0.7495, -0.7104, -0.6429, -0.5303, -0.3918, -0.317],
	[0.1918, 0.5564, -0.7487, -0.7067, -0.6318, -0.5133, -0.387, -0.3119],
	[0.2887, 0.5677, -0.7481, -0.7029, -0.6148, -0.4909, -0.3685, -0.292],
	[0.3822, 0.5888, -0.7481, -0.6985, -0.5969, -0.4612, -0.3432, -0.2689],
	[0.4669, 0.6209, -0.7487, -0.6956, -0.5855, -0.4396, -0.3186, -0.241],
	[0.5487, 0.6568, -0.7489, -0.6919, -0.573, -0.4185, -0.2891, -0.1968],
	[0.6154, 0.7027, -0.7491, -0.6904, -0.5678, -0.4122, -0.275, -0.1707],
	[0.6676, 0.7547, -0.7486, -0.6893, -0.5688, -0.4141, -0.2633, -0.1522],
	[0.7053, 0.8107, -0.7485, -0.6898, -0.5694, -0.4116, -0.2551, -0.1406],
	[0.7293, 0.8687, -0.748, -0.6894, -0.5725, -0.4185, -0.2597, -0.137],
	[0.7446, 0.9272, -0.7475, -0.6889, -0.5747, -0.4205, -0.2588, -0.1354],
	[0.7561, 0.986, -0.7457, -0.6824, -0.5614, -0.4106, -0.2532, -0.1347],
	[0.7436, 1.0447, -0.7438, -0.6767, -0.5512, -0.4061, -0.2524, -0.1314],
	[0.7174, 1.1013, -0.7428, -0.6729, -0.5423, -0.395, -0.2469, -0.1315],
	[0.6829, 1.1557, -0.7419, -0.6692, -0.5388, -0.3913, -0.2461, -0.135],
	[0.6431, 1.2088, -0.7408, -0.6656, -0.5377, -0.3913, -0.2481, -0.1428],
	[0.593, 1.259, -0.7398, -0.6648, -0.5398, -0.3954, -0.2554, -0.156],
	[0.539, 1.3094, -0.738, -0.664, -0.543, -0.403, -0.2688, -0.1749],
	[0.4762, 1.3584, -0.7359, -0.662, -0.5462, -0.4106, -0.2854, -0.1995],
	[0.388, 1.3892, -0.736, -0.6649, -0.5553, -0.4247, -0.3076, -0.2293],
	[0.2879, 1.403, -0.7373, -0.6721, -0.5705, -0.4506, -0.3425, -0.2653],
	[0.1917, 1.4153, -0.7381, -0.6755, -0.5796, -0.4692, -0.3705, -0.292],
	[0.0971, 1.4285, -0.7384, -0.6766, -0.5836, -0.4779, -0.3849, -0.3036],
	[0, 1.4385, -0.7382, -0.6762, -0.5835, -0.4788, -0.3859, -0.3023],
]
# Shared station correspondence: displace the surrounding shell, its inset
# seal and BOTH moving leaves together. Distances refer to the closed pose.
const FAIRED_RIM := [
	Vector3(0.000000, 0.551500, -13.317600),
	Vector3(0.095616, 0.555817, -13.313122),
	Vector3(0.191422, 0.561889, -13.304303),
	Vector3(0.286118, 0.574491, -13.288034),
	Vector3(0.377278, 0.595591, -13.264602),
	Vector3(0.462576, 0.625263, -13.235278),
	Vector3(0.539565, 0.662660, -13.203950),
	Vector3(0.605259, 0.707129, -13.176792),
	Vector3(0.657518, 0.757586, -13.157358),
	Vector3(0.696179, 0.812226, -13.145351),
	Vector3(0.722748, 0.869255, -13.138992),
	Vector3(0.738707, 0.927381, -13.135938),
	Vector3(0.743074, 0.985724, -13.134134),
	Vector3(0.733632, 1.043480, -13.133109),
	Vector3(0.710959, 1.099882, -13.133950),
	Vector3(0.678079, 1.154507, -13.138075),
	Vector3(0.637106, 1.207302, -13.146772),
	Vector3(0.588554, 1.258188, -13.161523),
	Vector3(0.531377, 1.306198, -13.188802),
	Vector3(0.462481, 1.344172, -13.221123),
	Vector3(0.380113, 1.375315, -13.252586),
	Vector3(0.288004, 1.402303, -13.274045),
	Vector3(0.192341, 1.421732, -13.289187),
	Vector3(0.096246, 1.433167, -13.298097),
	Vector3(0.000000, 1.438500, -13.302300),
]

static func _rim_original(i: int) -> Vector3:
	var row: Array = SECTIONS[i]
	return Vector3(row[0],row[1],row[7]-13.0)

static func _rim_delta(p: Vector3) -> Vector3:
	# Blend adjacent station corrections continuously instead of switching
	# closest segments in the corners of the nearly collinear seal triangles.
	var q := Vector3(absf(p.x),p.y,p.z)
	var best := 1.0
	var total := 0.0
	var displacement := Vector3.ZERO
	for i in 25:
		var source := _rim_original(i)
		var d2 := q.distance_squared_to(source)
		best = minf(best,d2)
		if d2 > .052: continue
		var weight := exp(-d2/.0058)
		var change: Vector3 = FAIRED_RIM[i]-source
		change.x *= signf(p.x)
		displacement += weight*change
		total += weight
	if total == 0.0: return Vector3.ZERO
	return displacement/total*(1.0-smoothstep(.065,.198,sqrt(best)))

# A common even crown eliminates the V notch at the centreline. Use
# tangent distance here: a Y-only correction would lift the cap off the shell.
static func _crown(p: Vector3, leaf: bool) -> Vector3:
	var x := absf(p.x)
	if x>.59 or p.y<1.2: return p
	var r := x*x
	var y := 1.4385-r*(.385+.35*r)
	var z := -13.3023+r*(.275+.36*r)
	var along := (p.y-y)+(p.z-z)
	if absf(along)>.068: return p
	var w := 1.0-smoothstep(.52,.59,x)
	if leaf: return p.lerp(Vector3(p.x,y,z),w)
	# Preserve the two edges of the gasket and the intermediate strip.
	var outer := .017 + .011*smoothstep(0,.077,x) - .004*smoothstep(.13,.21,x) + .017*smoothstep(.21,.457,x)
	var delta := (.027-outer)*w*(1.0-smoothstep(.043,.068,along))
	return p+Vector3(0,.32,.68)*delta

const RADII := [0.0, .21, .42, .62, .79, .92, 1.0]
const LEVELS := [[0,1,2,3,4,5,6], [0,2,4,5,6], [0,3,5,6]]
const H := Consist.COUPLER_Y
const FACE_Z := -13.767 - .185 # Short nose reach, matching the vehicle manifest.
const HOME_Z := -13.20
const SOCKET_Z := -12.48
const PAINT := Color('c3c7cb')
const SEAL := Color('21282d')
const STEEL := Color('596369')
const MACHINED := Color('939a99')
const VOID := Color('080c10')
static var _shell: ArrayMesh
static var _border: ArrayMesh
static var _parts := {}

# Explicit per-surface index buffers survive GarageView's flattened mesh copies.
# Mirrored faces are wound against the specified visible side, never two-sided.
class Batch:
	var xyz := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var ix: Array[PackedInt32Array] = [PackedInt32Array(),PackedInt32Array(),PackedInt32Array()]

	func vertex(p: Vector3, n: Vector3, c: Color) -> int:
		xyz.append(p)
		normals.append(n.normalized())
		colors.append(c)
		return xyz.size()-1

	func tri(level: int, a: int, b: int, c: int) -> void:
		var normal := (xyz[c]-xyz[a]).cross(xyz[b]-xyz[a])
		if normal.length_squared() < 1.0e-16: return
		if normal.dot(normals[a]+normals[b]+normals[c]) < 0.0:
			ix[level].append_array(PackedInt32Array([a,c,b]))
		else:
			ix[level].append_array(PackedInt32Array([a,b,c]))

	func strip(level: int, a: int, b: int, c: int, d: int) -> void:
		tri(level,a,b,c)
		tri(level,c,b,d)

	func mesh(label: String, rough := .39, metal := .45) -> ArrayMesh:
		var m := ArrayMesh.new()
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = xyz
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_COLOR] = colors
		a[Mesh.ARRAY_INDEX] = ix[0]
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a,[],{.022:ix[1],.085:ix[2]})
		var mat := StandardMaterial3D.new()
		mat.resource_name = label
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = rough
		mat.metallic = metal
		m.surface_set_material(0,mat)
		m.resource_name = label
		return m

# The imported silver material also carries doors, side walls and lettering
# support. Flood only the welded component at the nose. Preserve every other
# triangle and its original attributes for the number / livery projection.
static func _split_skin(n: MeshInstance3D, seam: bool) -> ArrayMesh:
	var a := n.mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var xf: Transform3D = n.get_parent().transform*n.transform
	var welds := {}
	var candidates := {}
	var stack := []
	for i in range(0,ids.size(),3):
		var p := xf*vs[ids[i]]
		if p.z > -13.10: continue
		var links := []
		for j in range(i,i+3):
			var q := xf*vs[ids[j]]
			var key := Vector3i((q*10000.0).round())
			links.append(key)
			if not welds.has(key): welds[key] = []
			welds[key].append(i)
			if q.z < -13.74: stack.append(i)
		candidates[i] = links
	var cap := {}
	while not stack.is_empty():
		var face: int = stack.pop_back()
		if cap.has(face): continue
		cap[face] = true
		for key in candidates[face]:
			if welds.has(key):
				stack.append_array(welds[key])
				welds.erase(key)
	var expected := 24 if seam else 618
	if cap.size() != expected:
		push_error('CR400AF nose: expected %d cap triangles in %s, found %d' % [expected,n.name,cap.size()])
		return null
	var keep := PackedInt32Array()
	for i in range(0,ids.size(),3):
		if not cap.has(i): keep.append_array(ids.slice(i,i+3))
	a[Mesh.ARRAY_INDEX] = keep
	var inv := xf.affine_inverse()
	for j in vs.size():
		var p := xf*vs[j]
		if p.z < -12.88 and absf(p.x) < .96 and p.y < 1.64:
			vs[j] = inv*_crown(p+_rim_delta(p),false)
	a[Mesh.ARRAY_VERTEX] = vs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
	m.surface_set_material(0,n.get_active_material(0))
	return m

static func _skin(i: int, j: int, side: float) -> Vector3:
	if j == 0: return Vector3(.0035*side,.940,-13.763)
	var row: Array = SECTIONS[i]
	var r: float = RADII[j]
	var p := Vector3(row[0]*r,lerpf(.940,row[1],r),row[j+1]-13.0)
	var change := _rim_delta(_rim_original(i))
	var anchor := _rim_original(i)+change
	change += _crown(anchor,true)-anchor
	p += change*r*r
	p.x = side*maxf(.0035,p.x)
	return p

static func _leaf(side: float) -> ArrayMesh:
	var m := Batch.new()
	var tip := m.vertex(_skin(0,0,side),Vector3.FORWARD,PAINT)
	var rings := [[tip]]
	for j in range(1,RADII.size()):
		var ring := []
		for i in range(0,25,1 if j == 6 else 2):
			var p := _skin(i,j,side)
			var across := _skin(mini(i+1,24),j,side)-_skin(maxi(i-1,0),j,side)
			var radial := _skin(i,mini(j+1,6),side)-_skin(i,j-1,side)
			var norm := across.cross(radial).normalized()*side
			if i == 0 or i == 24: norm.x = 0
			ring.append(m.vertex(p,norm,PAINT))
		rings.append(ring)
	# A returned edge on the moving leaf makes the centre gap a real seal,
	# rather than a stripe floating at the old tip when the doors retract.
	var edge: Array = rings[6].duplicate()
	for j in range(5,0,-1): edge.append(rings[j][-1])
	edge.append(tip)
	for j in range(1,6): edge.append(rings[j][0])
	var skirt := []
	for k in edge.size():
		var p := m.xyz[edge[k]]
		var n := Vector3(-side,0,0) if k>=25 else Vector3(p.x,p.y-.96,0).normalized()
		var q := p - m.normals[edge[k]]*.019
		if k>=25 or k==0 or k==24: q.x = side*.001
		skirt.append(m.vertex(p,n,SEAL))
		m.vertex(q,n,SEAL)
	for level in 3:
		var profile: Array = LEVELS[level]
		var stride := level+1
		for l in range(1,profile.size()):
			var a: Array = rings[profile[l-1]]
			var b: Array = rings[profile[l]]
			for k in range(0,12,stride):
				var left: int = a[k] if a.size()>1 else tip
				var right: int = a[k+stride] if a.size()>1 else tip
				if b.size()==25:
					# The shared aperture stays exact even at long range.
					for t in range(2*k,2*(k+stride)): m.tri(level,left,b[t],b[t+1])
					m.tri(level,left,right,b[2*(k+stride)])
				else: m.strip(level,left,right,b[k],b[k+stride])
		var boundary := range(25)
		for j in range(profile.size()-2,0,-1): boundary.append(30-profile[j])
		boundary.append(30)
		for j in range(1,profile.size()-1): boundary.append(30+profile[j])
		for k in boundary.size():
			var a: int = skirt[boundary[k]]
			var b: int = skirt[boundary[(k+1)%boundary.size()]]
			m.strip(level,a,b,a+1,b+1)
	return m.mesh('AF nose leaf '+('L' if side<0 else 'R'),.32,.35)

static func _well() -> ArrayMesh:
	var m := Batch.new()
	var centre := m.vertex(Vector3(0,.97,SOCKET_Z),Vector3.FORWARD,VOID)
	for side in [-1.0,1.0]:
		var rows := []
		for i in 25:
			var p := _skin(i,6,side)
			if i == 0 or i == 24: p.x=0
			var inward := Vector3(-p.x,.983-p.y,0).normalized()
			var lip := p + inward*.024 + Vector3.BACK*.040
			var rear := Vector3(.81*p.x,lerpf(.973,p.y,.78),SOCKET_Z)
			rows.append(m.vertex(p-inward*.008+Vector3.BACK*.027,inward+Vector3.FORWARD,SEAL))
			m.vertex(lip,inward+Vector3.FORWARD,Color('495154'))
			m.vertex(lip,inward,Color('30383e'))
			m.vertex(rear,inward,Color('0b1013'))
			m.vertex(rear,Vector3.FORWARD,VOID)
		for level in 3:
			var step := level+1
			for i in range(24):
				var a: int = rows[i]
				var b: int = rows[i+1]
				var base: int = rows[i-i%step]
				m.tri(level,a,b,base+1)
				if (i+1)%step==0:
					m.tri(level,base+1,b,b+1)
					m.strip(level,base+2,b+2,base+3,b+3)
					m.tri(level,base+4,b+4,centre)
	return m.mesh('AF recessed coupler bay',.66,.13)

# Positive depth points into the body from the mating plane. A lathed profile
# may be concave (receiving socket) or convex (alignment cone).
static func _turn(m: Batch, origin: Vector3, profile: Array, c: Color, last := 2) -> void:
	var rings := []
	for j in profile.size():
		var q: Vector2 = profile[j]
		var d: Vector2 = profile[mini(j+1,profile.size()-1)]-profile[maxi(0,j-1)]
		var ids := []
		for k in (12 if q.x>0 else 1):
			var v := Vector2.from_angle(TAU*k/12.0)
			var ray := Vector3(v.x,v.y,0)
			var n := -d.y*ray+Vector3.BACK*d.x if q.x>0 else Vector3.FORWARD
			ids.append(m.vertex(origin+ray*q.x+Vector3.BACK*q.y,n,c))
		rings.append(ids)
	for level in range(last+1):
		var step := level+1
		var sections: Array = range(rings.size())
		if rings.size()==9 and level==1: sections = [0,1,3,4,6,8]
		if rings.size()==9 and level==2: sections = [0,1,4,8]
		for j in range(1,sections.size()):
			var a: Array = rings[sections[j-1]]
			var b: Array = rings[sections[j]]
			for k in range(0,12,step):
				var next := (k+step)%12
				m.strip(level,a[k],a[next],b[k%b.size()],b[next%b.size()])

# Pressed chamfered rectangular sections. No hidden end caps on buried ends.
static func _casting(m: Batch, centre: Vector3, x: float, y: float, length: float, c: Color, last := 2) -> void:
	var ring := []
	var tip := m.vertex(centre,Vector3.FORWARD,c)
	for k in 8:
		var a := Vector2.from_angle(PI*(.125+.25*k))
		var axis := Vector3(a.x,a.y,0)
		var p := centre + Vector3(x*clampf(a.x*1.85,-1,1),y*clampf(a.y*1.85,-1,1),0)
		ring.append(m.vertex(p,Vector3.FORWARD,c))
		m.vertex(p,axis+Vector3.FORWARD*.35,c)
		m.vertex(p+Vector3.BACK*length,axis,c.darkened(.36))
	for level in range(last+1):
		var step := 2 if level==2 else 1
		for k in range(0,8,step):
			var a: int = ring[k]
			var b: int = ring[(k+step)%8]
			m.tri(level,tip,a,b)
			m.strip(level,a+1,b+1,a+2,b+2)

# A matching male guide and female receiver: a second head rotated by PI
# puts each truncated cone in a real 152 mm socket, not through a solid face.
static func _plate(m: Batch) -> void:
	for side in [-1.0,1.0]:
		var rows := []
		var center := Vector3(side*.114,0,0)
		var wall := [Vector2(.262,0),Vector2(.262,.082),Vector2(.218,.117),
			Vector2(.114,.117),Vector2(.041,.117),Vector2(0,.117),
			Vector2(0,0),Vector2(0,-.117),Vector2(.041,-.117),
			Vector2(.114,-.117),Vector2(.218,-.117),Vector2(.262,-.082)]
		var back := m.vertex(center+Vector3.BACK*.268,Vector3.BACK,SEAL)
		for k in 12:
			var a := Vector2.from_angle(TAU*k/12.0)
			var axis := Vector3(side*a.x,a.y,0)
			var p := Vector3(side*wall[k].x,wall[k].y,.026)
			var n := Vector3(side if k in [0,1,11] else 0,signf(a.y) if k!=0 else 0,0)
			if k==6: n = Vector3.UP
			rows.append(m.vertex(center+axis*.104+Vector3.BACK*.026,Vector3.FORWARD,STEEL))
			m.vertex(p,Vector3.FORWARD,STEEL)
			m.vertex(p,n+Vector3.FORWARD*.28,STEEL)
			m.vertex(p+Vector3.BACK*.242,n,Color('393e40'))
			m.vertex(p+Vector3.BACK*.242,Vector3.BACK,SEAL)
		for level in 3:
			var step := level+1
			for k in range(0,12,step):
				var a: int = rows[k]
				var b: int = rows[(k+step)%12]
				m.strip(level,a,b,a+1,b+1)
				m.tri(level,back,a+4,b+4)
			var perimeter := [0,1,2,5,7,10,11,12] if level<2 else [0,3,5,7,9,12]
			for i in range(1,perimeter.size()):
				var a: int = rows[perimeter[i-1]]
				var b: int = rows[perimeter[i]%12]
				if perimeter[i] != 7: m.strip(level,a+2,b+2,a+3,b+3)

static func _head() -> ArrayMesh:
	var m := Batch.new()
	_plate(m)
	_casting(m,Vector3(0,.153,.068),.183,.052,.199,Color('333b3e'))
	_casting(m,Vector3(0,.155,.053),.155,.035,.019,STEEL,1)
	for side in [-1.0,1.0]:
		_casting(m,Vector3(side*.205,-.108,.069),.051,.063,.140,STEEL,1)
		_turn(m,Vector3(side*.114,0,0),[Vector2(.104,.026),Vector2(.103,0),Vector2(.081,0)],MACHINED)
		_turn(m,Vector3(side*.209,.060,.016),[Vector2(.014,.011),Vector2(.011,0),Vector2(0,0)],MACHINED,0)
		_turn(m,Vector3(side*.198,-.106,.042),[Vector2(.026,.030),Vector2(.024,0),Vector2(.014,0)],MACHINED,1)
		_turn(m,Vector3(side*.198,-.106,.042),[Vector2(.014,0),Vector2(0,.020)],VOID,1)
	_turn(m,Vector3(.114,0,0),[Vector2(.081,0),Vector2(.060,-.046),Vector2(.028,-.121),Vector2(0,-.127)],STEEL)
	_turn(m,Vector3(-.114,0,0),[Vector2(.081,0),Vector2(.070,.054),Vector2(.042,.141),Vector2(0,.152)],VOID)
	_turn(m,Vector3.ZERO,[Vector2(.028,.028),Vector2(.022,.003),Vector2(0,.024)],SEAL,1)
	return m.mesh('AF automatic coupler')

static func _drawbar() -> ArrayMesh:
	var m := Batch.new()
	# Slider, cast front collar and the wider protective sleeve; omit the
	# hidden cylindrical sections instead of stacking several solid rods.
	_turn(m,Vector3.ZERO,[Vector2(.145,1),Vector2(.145,.69),Vector2(.130,.67),
		Vector2(.112,.67),Vector2(.112,.19),Vector2(.134,.18),Vector2(.134,.09),
		Vector2(.152,.08),Vector2(.152,0)],STEEL)
	for side in [-1.0,1.0]:
		_casting(m,Vector3(side*.125,-.066,.062),.028,.043,.49,Color('303a3b'),1)
	_turn(m,Vector3.ZERO,[Vector2(.155,.70),Vector2(.156,.68),Vector2(.130,.662)],MACHINED,1)
	return m.mesh('AF telescopic drawbar')

static func fit(car: Node3D) -> void:
	var skin := car.find_child('silver',true,false) as MeshInstance3D
	var border := car.find_child('seam',true,false) as MeshInstance3D
	if _shell == null:
		_shell = _split_skin(skin,false)
		_border = _split_skin(border,true)
		if _shell == null or _border == null: return
		_parts = {'FrontCouplerCavity':_well(), 'FrontCouplerHead':_head(), 'FrontCouplerShank':_drawbar(),
			'FrontCouplerFlapMesh_L':_leaf(-1.0), 'FrontCouplerFlapMesh_R':_leaf(1.0)}
	skin.mesh = _shell
	border.mesh = _border
	var pocket := Node3D.new()
	pocket.name = 'FrontCouplerPocket'
	car.add_child(pocket)
	for key in _parts:
		var node := MeshInstance3D.new()
		node.name = key
		node.mesh = _parts[key]
		pocket.add_child(node)
	pose(pocket,false)

static func pose(pocket: Node3D, coupled: bool) -> void:
	# Split the actual nose, rotate in opposite directions and translate aft
	# into two side pockets behind the bulkhead. Both leaves remain visible.
	for s in [-1.0,1.0]:
		var leaf := pocket.get_node('FrontCouplerFlapMesh_L' if s<0 else 'FrontCouplerFlapMesh_R') as Node3D
		leaf.transform = Transform3D.IDENTITY
		if coupled:
			var slide := Basis(Vector3.UP,-s*deg_to_rad(50.0))
			var pivot := Vector3(0,.94,-13.14)
			leaf.transform = Transform3D(slide,pivot+Vector3(.27*s,0,1.20)-slide*pivot)
	var z := FACE_Z if coupled else HOME_Z
	var head := pocket.get_node('FrontCouplerHead') as Node3D
	head.position = Vector3(0,H,z)
	var bar := pocket.get_node('FrontCouplerShank') as Node3D
	bar.position = Vector3(0,H,z+.224)
	bar.scale.z = SOCKET_Z-bar.position.z+.015
