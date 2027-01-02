extends RefCounted
## CR400AF swept combination lights. Coordinates in car space, nose towards -Z.
## Pairs of (x,y) from the lower and upper silver / paneRim seams, not the
## interior cut-outs in lampLens. Keep the knuckle in the upper contour at 1.08 m.
const SECTIONS := [
	[-11.24306, .76520, 2.07183, .76520, 2.07183],
	[-11.2075, .77952, 2.07306, .7665, 2.0873],
	[-11.0130, .83431, 2.10237, .79111, 2.15660],
	[-10.9023, .86699, 2.11292, .804, 2.1921],
	[-10.8329, .88516, 2.12249, .8121, 2.2142],
	[-10.7637, .90250, 2.13303, .8201, 2.2363],
	[-10.6900, .91921, 2.14654, .82725, 2.26158],
	[-10.5628, .94897, 2.16862, .83446, 2.31113],
	[-10.4130, .99081, 2.19112, .8370, 2.3661],
	[-10.2784, 1.0262, 2.2114, .83923, 2.41541],
	[-10.2190, 1.0417, 2.2204, .84050, 2.43609],
	[-10.1630, 1.05602, 2.22948, .84439, 2.45099],
	[-10.1128, 1.06713, 2.23915, .85409, 2.45831],
	[-10.0398, 1.08072, 2.25758, .8785, 2.4624],
	[-9.8405, 1.11116, 2.31456, .9510, 2.4705],
	[-9.8128, 1.11428, 2.32290, .96095, 2.47167],
	[-9.6629, 1.13108, 2.36812, 1.01584, 2.47758],
	[-9.5629, 1.14048, 2.39728, 1.0545, 2.4789],
	[-9.4985, 1.14457, 2.41797, 1.0802, 2.4791],
	[-9.4177, 1.14959, 2.44394, 1.1132, 2.4786],
	[-9.3772, 1.15100, 2.45802, 1.1302, 2.4778],
	[-9.34509, 1.14706, 2.47407, 1.14706, 2.47407],
]
const LAMP_BOUNDS := AABB(Vector3(.74,2.06,-11.26), Vector3(.42,.43,1.94))
const LENGTH := 1.89797
const MEDIUM := [0, 1, 2, 3, 5, 6, 7, 8, 9, 11, 12, 13, 15, 16, 17, 19, 20, 21]
const FAR := [0, 2, 4, 6, 8, 10, 12, 13, 15, 17, 19, 21]
const CHANNELS := [&"main_on", &"aux_on", &"marker_on"]
const RIGHT := Vector3(.708, .650, -.275)
static var _shared_mesh: ArrayMesh
static var _other_trim: ArrayMesh

# Each surface carries three index buffers; the garage copies Mesh, not node
# visibility ranges. Only the two active surfaces are submitted for both lamps.
class Batch:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var coords := PackedVector2Array()
	var tags := PackedColorArray()
	var indices: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
	var side := 1.0

	func vertex(p: Vector3, n: Vector3, uv: Vector2, kind := 0) -> int:
		var mirror := Vector3(side,1,1)
		points.append(p * mirror)
		normals.append(n.normalized() * mirror)
		coords.append(uv)
		tags.append(Color(kind / 255.0, 0, 0, 1))
		return points.size() - 1

	func triangle(level: int, a: int, b: int, c: int) -> void:
		# The left lamp reverses the right lamp's winding. Godot faces clockwise.
		if a == b or b == c or a == c: return
		indices[level].append(a)
		indices[level].append(b if side > 0 else c)
		indices[level].append(c if side > 0 else b)

	func strip(level: int, a: int, b: int, c: int, d: int) -> void:
		triangle(level, a, b, c)
		triangle(level, c, b, d)

	# Use the actual mirrored geometry. Unit faces prevent the broad barrel
	# from swallowing the rolled lip, and split edges preserve hard steps.
	func fit_normals() -> void:
		normals.fill(Vector3.ZERO)
		var idx := indices[0]
		for k in range(0,idx.size(),3):
			var a := idx[k]
			var b := idx[k+1]
			var c := idx[k+2]
			var n := (points[c]-points[a]).cross(points[b]-points[a]).normalized()
			normals[a] += n
			normals[b] += n
			normals[c] += n
		for k in normals.size(): normals[k] = normals[k].normalized()

	func commit(mesh: ArrayMesh, glass: bool) -> void:
		if not glass: fit_normals()
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = points
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_TEX_UV] = coords
		if not glass: a[Mesh.ARRAY_COLOR] = tags
		a[Mesh.ARRAY_INDEX] = indices[0]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {0.021: indices[1], 0.085: indices[2]})

# u runs from the sharp nose tip towards the cab. w and recess are metres,
# respectively along the tilted transverse chord and behind it, not X offsets.
static func _section(u: float) -> Vector4:
	var z: float = -11.24306 + LENGTH * u
	var i := 1
	while i < SECTIONS.size() - 1 and SECTIONS[i][0] < z: i += 1
	var a: Array = SECTIONS[i-1]
	var b: Array = SECTIONS[i]
	return Vector4(a[1],a[2],a[3],a[4]).lerp(Vector4(b[1],b[2],b[3],b[4]), (z-a[0]) / (b[0]-a[0]))

static func _span(s: Vector4) -> float:
	return Vector2(s.z-s.x, s.w-s.y).length()

static func _point(u: float, w: float, recess: float) -> Vector3:
	var s := _section(u)
	var axis := Vector2(s.z-s.x, s.w-s.y).normalized()
	var p := Vector2(s.x,s.y) + axis*w + Vector2(-axis.y,axis.x)*recess
	return Vector3(p.x,p.y,-11.24306+LENGTH*u)

static func _housing(m: Batch, glass: Batch) -> void:
	var rim := []
	var panes := []
	for i in SECTIONS.size():
		var row: Array = SECTIONS[i]
		var u: float = (row[0]+11.24306)/LENGTH
		var low := Vector3(row[1],row[2],row[0])
		var high := Vector3(row[3],row[4],row[0])
		var width := low.distance_to(high)
		if width < .0001:
			var tip := m.vertex(low, RIGHT, Vector2.ZERO)
			var cap := glass.vertex(low, RIGHT, Vector2.ZERO)
			rim.append([tip,tip,tip,tip,tip,tip])
			panes.append([cap,cap,cap])
			continue
		var up := (high-low)/width
		var n := (up.cross(Vector3.BACK) + Vector3.FORWARD * lerpf(.42,.33,u)).normalized()
		var bevel := minf(.023, width * .22)
		var depth := minf(.090,width * .54)
		var l := _point(u, bevel, depth)
		var h := _point(u, width-bevel, depth)
		var nl := (n*bevel+up*depth).normalized()
		var nh := (n*bevel-up*depth).normalized()
		var a := Vector2(0,width)
		var b := Vector2(bevel,width-bevel)
		rim.append([m.vertex(low,nl,a), m.vertex(l,nl,b), m.vertex(l,n,b),
			m.vertex(h,n,Vector2(b.y,b.x)), m.vertex(h,nh,Vector2(b.y,b.x)), m.vertex(high,nh,Vector2(a.y,a.x))])
		# Follow the skin's arc between its two seam points. A single extra
		# longitudinal rail gives the wide part a real crown; the tips taper to zero.
		var crown := width*width*.092
		var centre := (low+high)*.5 + up.cross(Vector3.BACK)*crown
		var slope := 4.0*crown/width
		panes.append([glass.vertex(low,n-up*slope,a),
			glass.vertex(centre,n,Vector2.ONE*width*.5),
			glass.vertex(high,n+up*slope,Vector2(a.y,a.x))])
	for level in 3:
		var steps: Array = [range(SECTIONS.size()), MEDIUM, FAR][level]
		for j in range(1,steps.size()):
			var a: Array = rim[steps[j-1]]
			var b: Array = rim[steps[j]]
			var c: Array = panes[steps[j-1]]
			var d: Array = panes[steps[j]]
			if level == 0:
				glass.strip(level,c[0],d[0],c[1],d[1])
				glass.strip(level,c[1],d[1],c[2],d[2])
			else:
				glass.strip(level,c[0],d[0],c[2],d[2])
			for k in [0,2,4]: m.strip(level,a[k],b[k],a[k+1],b[k+1])

# The deep skirt, rolled flange, reflector and projector seat need distinct
# normals at their shared edges. The inner lip is biased towards the nose.
# Ring data: normalised width, normalised height, recess in metres.
const BOWL := [Vector3(1.07,1.08,.089), Vector3(1,1,.028),
	Vector3(.86,.85,.024), Vector3(.57,.60,.052), Vector3(.24,.34,.068),
	Vector3(.18,.29,.041), Vector3(0,0,.030)]
const SECTORS := [[0,1,2,3,4,5,6,7,8,9,10,11],[0,1,3,5,6,7,9,11],[0,2,4,6,8,10]]
const PROFILES := [[0,1,2,3,4,5,6],[0,1,3,5,6],[0,2,6]]

static func _reflector(m: Batch, u: float, w: float, half_length: float, height: float, group: int) -> void:
	var rings := []
	for j in BOWL.size():
		var r: Vector3 = BOWL[j]
		var ids := []
		for k in (1 if j == BOWL.size()-1 else 12):
			var dir := Vector2.from_angle(TAU*k/12.0)
			var flat := dir / maxf(absf(dir.x),absf(dir.y))
			var xy := dir.lerp(flat, r.x*.72)
			var dz := (xy.x*r.x - .22*(1.0-r.x))*half_length
			var lift := xy.y*r.y*height*(1.0 - .17*xy.x*r.x)
			var depth := r.z - .073*dz
			var p := _point(u+dz/LENGTH, w + lift + dz*.034, depth)
			# Optical UV is independent of the trapezoidal press-tool contour.
			var uv: Vector2 = dir * [1.12,1.0,.87,.60,.33,.237,0.0][j]
			ids.append(m.vertex(p,RIGHT,uv,group))
		rings.append(ids)
	# Split the socket wall from the concave bowl at the crease and from
	# the convex lens at the other end. No triangles on hidden back faces.
	var seat := []
	for j in [4,5]:
		var copy := []
		for index in rings[j]:
			var q: Vector3 = m.points[index]
			q.x *= m.side
			copy.append(m.vertex(q,RIGHT,m.coords[index],group))
		seat.append(copy)
	for level in 3:
		var steps: Array = SECTORS[level]
		var profile: Array = PROFILES[level]
		for j in range(1,profile.size()):
			var a: Array = rings[profile[j-1]]
			var b: Array = rings[profile[j]]
			if profile[j] == 5 and level == 0:
				a = seat[0]
				b = seat[1]
			for k in steps.size():
				var i: int = steps[k]
				var next: int = steps[(k+1)%steps.size()]
				m.strip(level,a[i],a[next],b[i%b.size()],b[next%b.size()])

# One low-profile prismatic rail per run. UV.x is cell phase; the ribs, lens
# borders and individual diodes live in the optical material, not box meshes.
static func _rail(m: Batch, path: Array, half_width: float, kind: int) -> void:
	var rows := []
	for point: Vector3 in path:
		var u := point.x
		var w := point.y if point.y > 0 else _span(_section(u))+point.y
		var lo := _point(u,w-half_width,.013)
		var hi := _point(u,w+half_width,.013)
		var root_depth := minf(.091,_span(_section(u))*.54)
		var base := m.vertex(_point(u,w-half_width,root_depth),RIGHT,Vector2.ZERO)
		m.vertex(lo,RIGHT,Vector2(.009,.009))
		m.vertex(lo,RIGHT,Vector2(point.z,0),kind)
		m.vertex(hi,RIGHT,Vector2(point.z,1),kind)
		m.vertex(hi,RIGHT,Vector2(.009,.009))
		m.vertex(_point(u,w+half_width,root_depth),RIGHT,Vector2.ZERO)
		rows.append(base)
	for level in 3:
		var a: int = rows[0]
		for j in range(1, rows.size()):
			if level == 2 and j % 2 and j != rows.size()-1: continue
			var b: int = rows[j]
			m.strip(level,a+2,b+2,a+3,b+3)
			if level == 0:
				m.strip(level,a,b,a+1,b+1)
				m.strip(level,a+4,b+4,a+5,b+5)
			a = b

static func _build() -> ArrayMesh:
	var m := Batch.new()
	var glass := Batch.new()
	for side in [-1.0,1.0]:
		m.side = side
		glass.side = side
		_housing(m,glass)
		_reflector(m,.349,.078,.125,.037,1)
		_reflector(m,.639,.133,.150,.072,2)
		_rail(m,[Vector3(.105,.024,0),Vector3(.18,.025,.26),Vector3(.253,.026,.51),
			Vector3(.31,.027,.70),Vector3(.398,.029,1)],.010,3)
		_rail(m,[Vector3(.398,.029,0),Vector3(.455,.031,1),Vector3(.51,.032,2),
			Vector3(.559,.033,3),Vector3(.643,.033,4),Vector3(.705,.032,5),
			Vector3(.768,.031,6),Vector3(.83,.029,7),Vector3(.891,.025,8)],.012,4)
		_rail(m,[Vector3(.318,.136,0),Vector3(.368,.130,1),Vector3(.425,.110,2),
			Vector3(.483,.088,3),Vector3(.544,.061,4)],.013,4)
		_rail(m,[Vector3(.588,-.034,0),Vector3(.648,-.034,1),Vector3(.711,-.035,2),
			Vector3(.773,-.035,3),Vector3(.834,-.034,4),Vector3(.896,-.033,5)],.013,4)
	var mesh := ArrayMesh.new()
	mesh.resource_name = "AF recessed optics"
	m.commit(mesh,false)
	glass.commit(mesh,true)
	var cover := ShaderMaterial.new()
	cover.resource_name = "AF optical polycarbonate"
	cover.shader = preload("cover.gdshader")
	mesh.surface_set_material(1,cover)
	return mesh

# paneRim contains both the window seals and pieces of the obsolete flat
# lamp mask. Exclude only the lamp triangles. Do not edit the shared scene.
static func _window_trim(rim: MeshInstance3D) -> ArrayMesh:
	var a := rim.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var xf: Transform3D = rim.get_parent().transform * rim.transform
	var keep := PackedInt32Array()
	for i in range(0,ids.size(),3):
		var lamp_face := true
		for k in range(i,i+3):
			var p := xf*verts[ids[k]]
			p.x = absf(p.x)
			if not LAMP_BOUNDS.has_point(p):
				lamp_face = false
				break
		if not lamp_face: keep.append_array(ids.slice(i,i+3))
	a[Mesh.ARRAY_INDEX] = keep
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
	result.surface_set_material(0,rim.mesh.surface_get_material(0))
	return result

static func install(car: Node3D) -> void:
	if car.has_node("FrontLampOptics"): return
	var rim := car.find_child("paneRim",true,false) as MeshInstance3D
	if _other_trim == null: _other_trim = _window_trim(rim)
	rim.mesh = _other_trim
	# TrainNode re-enables hidden mesh instances when it fits a powered vehicle.
	for key in ["lampLens","lampHead","lampBed","lampTail"]:
		car.find_child(key,true,false).free()
	if _shared_mesh == null: _shared_mesh = _build()
	var mi := MeshInstance3D.new()
	mi.name = "FrontLampOptics"
	mi.mesh = _shared_mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var optics := ShaderMaterial.new()
	optics.resource_name = "AF reflector and light guides"
	optics.shader = preload("reflector.gdshader")
	mi.set_surface_override_material(0,optics)
	car.add_child(mi)
	for side in [-1.0,1.0]:
		var mirror := Vector3(side,1,1)
		var suffix := "L" if side < 0 else "R"
		var aux := car.find_child("light_m_0" if side < 0 else "light_m_2",true,false) as Node3D
		aux.position = aux.get_parent().transform.affine_inverse() * (_point(.334,.077,-.006)*mirror)
		var main := Node3D.new()
		main.name = "light_l_" + suffix
		main.position = _point(.622,.132,-.006)*mirror
		car.add_child(main)
		var marker := Node3D.new()
		marker.name = "light_s_" + suffix
		marker.position = _point(.56,.044,-.002)*mirror
		marker.rotation.y = PI # +Z selects the plugin's red local marker instead of a beam.
		car.add_child(marker)
