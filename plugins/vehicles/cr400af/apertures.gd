extends RefCounted
## The flat part of the original window band and the door leaves are solid,
## even underneath their glass. Rebuild just those panels with open reveals.
## Positions are in car space. The door meshes keep their own moving pivot.
const WINDOWS := [[2.502, .665], [4.542, .675], [6.587, .680], [8.632, .685]]
const SLOPE := .04689
static var _frames := {}

class SidePanel:
	var pos := PackedVector3Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	var xf: Transform3D
	var side := 1.0
	var depth := 0.0

	func point(z: float, y: float) -> Vector3:
		return Vector3(side*(1.590-SLOPE*(y-1.990)+depth),y,z)

	func quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,front: Vector3) -> void:
		var p := pos.size()
		var n := (c-a).cross(b-a).normalized()
		if n.dot(front)<0:
			var tmp := b
			b = d
			d = tmp
			n = -n
		for v: Vector3 in [a,b,c,d]:
			pos.append(xf*v)
			normals.append(xf.basis*n)
		idx.append_array(PackedInt32Array([p,p+1,p+2,p,p+2,p+3]))

	func strip(z1: float,z2: float,y1: float,y2: float,front: Vector3) -> void:
		quad(point(z1,y1),point(z2,y1),point(z2,y2),point(z1,y2),front)

	# Three tangent points per quarter, matching the actual glass, not an
	# alpha disc. The narrower inner lip seats the glass by 3 mm all round.
	func corner_loop(z: float,w: float,h: float,r: float) -> Array[Vector3]:
		var ring: Array[Vector3] = []
		for i in 4:
			var angle := i*PI*.5
			var centre := Vector2(z,2.3305)+Vector2.from_angle(angle+PI*.25).sign()*Vector2(w-r,h-r)
			for j in 3:
				var q := centre+Vector2.from_angle(angle+j*PI*.25)*r
				ring.append(point(q.x,q.y))
		return ring

	func belt() -> void:
		var last := .13736
		for window in WINDOWS:
			var z: float = window[0]
			var w: float = window[1]+.002
			strip(last,z-w,1.98999,2.669996,Vector3.RIGHT*side)
			# Small lands under the rubber surround keep its round corners closed.
			strip(z-w,z+w,1.98999,2.031,Vector3.RIGHT*side)
			strip(z-w,z+w,2.630,2.669996,Vector3.RIGHT*side)
			last = z+w
		strip(last,10.13702,1.98999,2.669996,Vector3.RIGHT*side)

	func surrounds() -> void:
		for window in WINDOWS:
			var z: float = window[0]
			var w: float = window[1]
			depth = .006
			var outer := corner_loop(z,w+.040,.340,.09)
			var lip := corner_loop(z,w-.003,.297,.057)
			for i in 12:
				var j := (i+1)%12
				quad(outer[i],outer[j],lip[j],lip[i],Vector3.RIGHT*side)
				var a := lip[i]
				var b := lip[j]
				a.x = 1.441*side
				b.x = a.x
				quad(lip[i],lip[j],b,a,Vector3(0,2.3305,z)-a)

	func door(upper: bool) -> void:
		var rows := [[2.78035,.224],[2.8773,.183],[2.9500,.009]] if upper else [
			[2.181,.009],[2.2538,.183],[2.4306,.259],[2.7006,.259],[2.78035,.224]]
		for face: float in [-1.0,1.0]:
			depth = .008 if face>0 else .005
			var n := Vector3.RIGHT*side*face
			if upper: strip(-1.353,-.393,2.950,3.2503,n)
			else: strip(-1.353,-.393,1.8303,2.181,n)
			for i in range(1,rows.size()):
				var a: Array = rows[i-1]
				var b: Array = rows[i]
				for sign_z: float in [-1.0,1.0]:
					var edge := -.873+sign_z*.48
					quad(point(edge,a[0]),point(-.873+sign_z*a[1],a[0]),
						point(-.873+sign_z*b[1],b[0]),point(edge,b[0]),n)

	func rebuild(node: MeshInstance3D, key: String) -> ArrayMesh:
		var world: Transform3D = node.get_parent().transform*node.transform
		if key not in ["band","paneRim"]:
			world = node.get_parent().get_parent().transform*world
		xf = world.affine_inverse()
		var a := node.mesh.surface_get_arrays(0)
		pos = a[Mesh.ARRAY_VERTEX]
		normals = a[Mesh.ARRAY_NORMAL]
		var ids: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for i in range(0,ids.size(),3):
			var p := world*((pos[ids[i]]+pos[ids[i+1]]+pos[ids[i+2]])/3.0)
			if key=="band":
				if p.z>.137 and p.z<10.137 and p.y>2 and p.y<2.66: continue
			elif key=="paneRim":
				if p.z>0: continue
			elif p.y>1.8:
				var normal := world.basis*normals[ids[i]]
				if absf(normal.x)>.90 or absf(p.y-2.78)<.001: continue
			idx.append_array(ids.slice(i,i+3))
		if key in ["band","paneRim"]:
			for s in [-1.0,1.0]:
				side = s
				if key=="band": belt()
				else: surrounds()
		else:
			side = signf(world.origin.x)
			door(key.begins_with("silver"))
		var mesh := ArrayMesh.new()
		a[Mesh.ARRAY_VERTEX] = pos
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_TANGENT] = null
		a[Mesh.ARRAY_INDEX] = idx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
		mesh.surface_set_material(0,node.get_active_material(0))
		return mesh

static func install(car: Node3D) -> void:
	for key in ["band","paneRim","band2","band3","silver2","silver3"]:
		var node := car.find_child(key,true,false) as MeshInstance3D
		if not _frames.has(key):
			_frames[key] = SidePanel.new().rebuild(node,key)
		node.mesh = _frames[key]
