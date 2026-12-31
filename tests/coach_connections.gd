extends SceneTree

func _initialize() -> void:
	call_deferred("check")

func check() -> void:
	var a = preload("res://plugins/vehicles/yz25k/coach.tscn").instantiate()
	var b = preload("res://plugins/vehicles/yz25k/yz25g.tscn").instantiate()
	root.add_child(a)
	root.add_child(b)
	b.position.z = 26.85
	var loose: Transform3D = a.rolls[1].transform
	for level in 3:
		var m: Mesh = a.get_node("bogey_A/LOD%d"%level).mesh
		var count := 0
		for i in m.get_surface_count():
			if m.surface_get_material(i).albedo_color.to_html(false)!="332e2b": continue
			var arrays := m.surface_get_arrays(i)
			check_winding(arrays)
			var normals := {}
			for j in arrays[Mesh.ARRAY_VERTEX].size():
				var pos: Vector3 = arrays[Mesh.ARRAY_VERTEX][j]
				var n: Vector3 = arrays[Mesh.ARRAY_NORMAL][j]
				assert(n.dot(Vector3(pos.x-signf(pos.x)*.979,0,pos.z))>0)
				assert(not normals.has(pos))
				normals[pos] = n
			count+=1
		assert(count==2)
		var pad: Mesh = a.pads[1].get_child(level).mesh
		check_winding(pad.surface_get_arrays(0))
		var roll: Mesh = a.rolls[1].get_child(level).mesh
		check_winding(roll.surface_get_arrays(0))
		for vertex in roll.get_faces(): assert(Vector2(vertex.y,vertex.z).length()>.117)
		var pipe: Mesh = a.hoses[1].get_child(0).get_child(level).mesh
		check_winding(pipe.surface_get_arrays(0))
		print("LOD",level," roll/flex triangles ",roll.get_faces().size()/3," / ",pipe.get_faces().size()/3)
	a.link_end(1,b)
	b.link_end(-1,a)
	a._process(0.)
	b._process(0.)
	assert(a.rolls[1].scale.z<loose.basis.z.length() and a.rolls[1].scale.y>1.)
	assert(a.rolls[1].to_global(Vector3.BACK*a.ROLL_HEIGHT).distance_to(b.rolls[-1].to_global(Vector3.FORWARD*b.ROLL_HEIGHT))<.0001)
	for x in [-.567,.567]:
		for y in [1.31,2.58,3.345]:
			var point := Vector3(x,y,0)
			assert(a.pads[1].to_global(point).distance_to(b.pads[-1].to_global(Vector3(-x,y,0)))<.0001)
	assert(a.hoses[1].get_node("Ferrule").global_position.distance_to(b.hoses[-1].get_node("Ferrule").global_position)<.0001)
	a.link_end(1,null)
	a._process(0.)
	assert(a.rolls[1].transform.is_equal_approx(loose))
	assert(a.hoses[1].get_node("Ferrule").global_position.is_equal_approx(Vector3(.33,.288,13.02)))
	b.rotation.y=PI
	a.link_gangway(1,b,1)
	assert(a.rolls[1].scale.y>1.)
	b.free()
	a._process(0.)
	assert(a.rolls[1].transform.is_equal_approx(loose))
	a.free()
	print("PASS suspension, open bores, compression, release, reversed neighbour, brake line")
	quit()

func check_winding(arrays: Array) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var ids = arrays[Mesh.ARRAY_INDEX]
	if ids==null: ids=range(points.size())
	for j in range(0,ids.size(),3):
		var a: int=ids[j]
		var b: int=ids[j+1]
		var c: int=ids[j+2]
		var n := (points[c]-points[a]).cross(points[b]-points[a])
		assert(n.dot(normals[a]+normals[b]+normals[c])>1e-8)
