extends RefCounted
## Rolling fillets at the two discontinuities in the AF's swept outer skin.
## Values are shell stations, not texture coordinates: Z, chine X/Y, the
## lower and upper normal elevations in degrees, longitudinal normal, width.
## One field spans the paint split; only outer skins share it. No subdivision.
const WING := [
	[-12.71, .914, 1.068, -11.0, 29.0, -.33, .098],
	[-12.244,1.071,1.123, -10.3, 31.5, -.274,.125],
	[-11.863,1.173,1.170, -9.1, 34.0, -.239,.140],
	[-11.463,1.267,1.215, -8.5, 34.7, -.215,.146],
	[-11.013,1.354,1.269, -7.8, 31.3, -.190,.144],
	[-10.563,1.425,1.325, -6.9, 27.0, -.163,.142],
	[-10.118,1.481,1.382, -5.0, 20.0, -.130,.123],
	[-9.52,1.533,1.439, -4.0, 13.0, -.093,.096],
]
const SHOULDER := [
	[-8.063,1.352,2.669,-3.7,43.4,-.120,.125],
	[-7.463,1.390,2.772,-4.3,40.6,-.103,.145],
	[-6.763,1.423,2.880,-4.9,37.8,-.085,.180],
	[-5.963,1.457,2.989,-5.3,35.0,-.070,.205],
	[-5.063,1.489,3.095,-2.6,29.3,-.063,.220],
	[-4.063,1.510,3.193, .5,23.4,-.047,.212],
	[-2.963,1.521,3.226, 2.9,12.5,-.023,.183],
	[-1.863,1.531,3.250, 3.0, 7.1,-.007,.150],
]
static var _skins := {}

static func _fair(a: Array, xf: Transform3D, v: PackedVector3Array, ns: PackedVector3Array, i: int) -> void:
	var p := xf*v[i]
	var n := xf.basis*ns[i]
	var side := signf(p.x)
	if n.x*side < .50 or absf(n.z)>.51 or p.z<a[0][0] or p.z>a[-1][0]: return
	var j := 1
	while j < a.size()-1 and p.z>a[j][0]: j+=1
	var lo: Array = a[j-1]
	var hi: Array = a[j]
	var t := inverse_lerp(lo[0],hi[0],p.z)
	var centre := Vector2(lerpf(lo[1],hi[1],t),lerpf(lo[2],hi[2],t))
	var low := deg_to_rad(lerpf(lo[3],hi[3],t))
	var high := deg_to_rad(lerpf(lo[4],hi[4],t))
	var bisector := Vector2.from_angle(.5*(low+high))
	var offset := Vector2(absf(p.x),p.y)-centre
	var d := bisector.cross(offset)
	var width := lerpf(lo[6],hi[6],t)
	if absf(d)>=width*1.45 or absf(bisector.dot(offset))>.095: return
	var fade := smoothstep(a[0][0],a[1][0],p.z)*(1.0-smoothstep(a[-2][0],a[-1][0],p.z))
	var ramp := clampf(d/width,-1.0,1.0)
	var slope := tan(.5*(high-low))
	# The derivative of the parabolic blend agrees with both tangent planes.
	var loss := .5*width*slope*pow(1.0-absf(ramp),2)*fade
	var axis := Vector2.from_angle(bisector.angle()+atan(slope*ramp))
	var nz := lerpf(lo[5],hi[5],t)
	axis *= sqrt(1.0-nz*nz)
	var target := Vector3(side*axis.x,axis.y,nz)
	var weight := fade*(1.0-smoothstep(.65,1.45,absf(d)/width))
	v[i] -= xf.basis.inverse()*Vector3(side*bisector.x,bisector.y,0)*loss
	ns[i] = xf.basis.inverse()*n.lerp(target,weight).normalized()

# A paint cut can leave a T-junction: one triangle spans a straight edge
# while its neighbours already have a vertex midway. After fairing the
# red wing this opened by 10 mm. Reuse the neighbour's vertex; no new
# surface samples. Restrict the search to exposed edges on the two fillets.
static func _stitch(v: PackedVector3Array, ids: PackedInt32Array, xf: Transform3D, wing: bool) -> void:
	var points := {}
	var neighbours := {}
	var faces := []
	for i in range(0,ids.size(),3):
		var count := 0
		for j in 3:
			var ia := ids[i+j]
			var ib := ids[i+(j+1)%3]
			var p := xf*v[ia]
			if wing:
				if absf(p.z+10.563)>.001 or p.y<1.30 or p.y>1.59: continue
			elif p.z> -13.06 or p.y<.51 or p.y>1.55: continue
			points[v[ia]] = ia
			if not neighbours.has(v[ia]): neighbours[v[ia]] = {}
			if not neighbours.has(v[ib]): neighbours[v[ib]] = {}
			neighbours[v[ia]][v[ib]] = true
			neighbours[v[ib]][v[ia]] = true
			count += 1
		if count>=2: faces.append(i)
	var tol := .011 if wing else .0021
	for i: int in faces:
		for j in 3:
			var u := i+j
			var w := i+(j+1)%3
			var opposite := ids[i+(j+2)%3]
			var a := v[ids[u]]
			var b := v[ids[w]]
			if not points.has(a) or not points.has(b) or a.distance_to(b)<(.25 if wing else .045): continue
			var mid := -1
			var best := tol
			for m: Vector3 in neighbours[a]:
				if not points.has(m) or m==v[opposite] or not neighbours[b].has(m): continue
				var t := (m-a).dot(b-a)/a.distance_squared_to(b)
				if t<.025 or t>.975: continue
				var d := m.distance_to(a.lerp(b,t))
				if d<best:
					best = d
					mid = points[m]
			if mid<0: continue
			ids.append_array(PackedInt32Array([mid,ids[w],opposite]))
			ids[w] = mid
			break

static func install(car: Node3D) -> void:
	for key in ["silver","red","white","band"]:
		var node := car.find_child(key,true,false) as MeshInstance3D
		if not _skins.has(key):
			var xf: Transform3D = node.get_parent().transform*node.transform
			var a := node.mesh.surface_get_arrays(0)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var ns: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			var tangent: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
			for i in v.size():
				var p := xf*v[i]
				var original := ns[i]
				if p.z < -9.5 and p.y>.89 and p.y<1.66:
					_fair(WING,xf,v,ns,i)
				elif p.y>2.44 and p.y<3.59 and absf(p.x)>1.19:
					_fair(SHOULDER,xf,v,ns,i)
				if original == ns[i]: continue
				var t := Vector3(tangent[i*4],tangent[i*4+1],tangent[i*4+2])
				t = t.slide(ns[i]).normalized()
				for k in 3: tangent[i*4+k] = t[k]
			# Imported slivers can already face inward. Preserve the assembled
			# surface, but orient every surviving triangle to the exterior.
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			if key in ["silver","red"]: _stitch(v,idx,xf,key=="red")
			for face in range(0,idx.size(),3):
				var ia := idx[face]
				var ib := idx[face+1]
				var ic := idx[face+2]
				var geom := (v[ic]-v[ia]).cross(v[ib]-v[ia])
				if geom.dot(ns[ia]+ns[ib]+ns[ic]) < 0.0:
					idx[face+1] = ic
					idx[face+2] = ib
			a[Mesh.ARRAY_INDEX] = idx
			a[Mesh.ARRAY_VERTEX] = v
			a[Mesh.ARRAY_NORMAL] = ns
			a[Mesh.ARRAY_TANGENT] = tangent
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
			mesh.surface_set_material(0,node.get_active_material(0))
			mesh.resource_name = "AF fair " + key
			_skins[key] = mesh
		node.mesh = _skins[key]
