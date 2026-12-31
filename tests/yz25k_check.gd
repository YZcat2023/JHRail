extends SceneTree
func _initialize():
	call_deferred("_check")

func _check():
	var spec := VehicleRegistry.build("yz25k")
	assert(spec != null and spec.id=="yz25k")
	assert(is_equal_approx(spec.max_speed_kmh(),140.0))
	var tv := TrailerVisual.new()
	var car := tv._build_car(spec)
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var sky := WeatherSystem.new()
	sky.name = "Weather"
	sky.model = WeatherModel.new(1,12.)
	world.add_child(sky)
	var train := TrainNode.new()
	train.name = "Train"
	train.sim = TrainSim.new()
	train.trailer_visual = tv
	world.add_child(train)
	train.add_child(tv)
	tv.add_child(car)
	tv._items.append({"node":car})
	var coach: Variant = car
	assert(coach.leaves.size()==4)
	var fans = car.get_node("ACRotors")
	assert(fans.get_child_count()==4 and fans.running)
	for season in [0,1,2,3]:
		sky.model.set_season(season)
		var before: float = fans.get_child(0).rotation.y
		fans._process(.025)
		assert(fans.running==(season in [1,3]))
		for rotor in fans.get_children():
			assert((rotor.rotation.y!=before)==fans.running)
			for level in 3:
				assert(rotor.get_child(level).mesh.get_faces().size()==(3-level)*36)
	print("PASS four seasonal rotors, three levels")
	var input := InputEventKey.new()
	input.keycode = KEY_COMMA
	input.pressed = true
	tv._unhandled_key_input(input)
	coach.advance_doors(.35)
	assert(coach.leaves[Vector2i(-1,1)].position.x<-.1)
	assert(is_zero_approx(coach.leaves[Vector2i(-1,1)].position.z))
	coach.advance_doors(2.)
	assert(coach.leaves[Vector2i(-1,1)].position.z<-.9)
	assert(coach.leaves[Vector2i(-1,-1)].position.z>.9)
	assert(coach.leaves[Vector2i(1,1)].position==Vector3.ZERO)
	train.sim.v = -2.
	tv._process(.016)
	coach.advance_doors(2.)
	assert(coach.leaves[Vector2i(-1,1)].position==Vector3.ZERO)
	input.keycode = KEY_PERIOD
	tv._unhandled_key_input(input)
	assert(not coach.opening[1])
	train.sim.v = 0.
	tv._unhandled_key_input(input)
	assert(coach.opening[1])
	for hour in [12.,23.,0.,10.]:
		sky.model.set_time(hour)
		var lit: bool = hour==23. or hour==0.
		assert(coach.night==lit,"clock changes must take effect before the next process tick")
		tv._process(.016)
		assert(coach.night==lit and (coach.cabin_lights[0].light_energy>0)==lit)
		assert(coach.cabin_glow[0].emission_enabled==lit)
	var outer: MeshInstance3D = car.get_node("Exterior/LOD0")
	var target := SurfaceNormalManager.describe_style({"surface_group":"vehicle"})
	var paints := 0
	for j in outer.mesh.get_surface_count():
		var mat := outer.get_active_material(j)
		if not mat.has_meta("jhrail_vehicle_paint"): continue
		paints += 1
		assert(mat.next_pass.get_shader_parameter("local_mask")!=null)
		assert(is_equal_approx(mat.next_pass.get_shader_parameter("grime_strength"),.31))
		if not target.is_empty():
			assert(is_equal_approx(mat.get_meta("jhrail_surface_normal").strength,.70*target.strength))
	assert(paints>0)
	var coat := outer.get_active_material(0).next_pass as ShaderMaterial
	assert(coat!=null and coat.shader==PropMeshFactory.GRIME)
	PropMeshFactory.attach_grime(outer.get_active_material(0),true)
	assert(outer.get_active_material(0).next_pass==coat)
	for level in 3:
		var shell: MeshInstance3D = car.get_node("Exterior/LOD%d"%level)
		_check_round_cowls(coach,shell.mesh)
		# Both mirrored gangways need a continuous side return. Ray from the
		# aisle to the outside: check on either side of the former exposed struts.
		var faces := shell.mesh.get_faces()
		for end in [-1,1]:
			var jamb: Node3D = coach.pads[end]
			var pad: MeshInstance3D = jamb.get_child(level)
			faces.append_array(jamb.transform*pad.mesh.get_faces())
		for end in [-1,1]:
			for side in [-1,1]:
				for point in [Vector2(12.84,1.42),Vector2(12.94,2.47),Vector2(13.06,3.14),Vector2(13.19,2.58),Vector2(13.39,2.58)]:
					var origin := Vector3(0,point.y,end*point.x)
					var hit := _first_wall(faces,origin,Vector3.RIGHT*side)
					assert(hit>.44 and hit<.53,"gangway side return missing")
		var checked := 0
		var contacts := {}
		for i in shell.mesh.get_surface_count():
			var alloy := shell.get_active_material(i) as StandardMaterial3D
			if not alloy or alloy.resource_name!="RoofEquipment": continue
			for p in shell.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
				if absf(absf(p.x)-1.)>.0011 or absf(p.y-coach.DECK)>.00001: continue
				for end in [-1,1]:
					var dist := absf(p.z-coach.AC_CENTERS[0 if end<0 else 1])
					if absf(dist-1.217)<.001: contacts[Vector2i(signi(int(round(p.x))),end)] = true
		assert(contacts.size()==4,"both sides of both AC casings must meet the bare deck")
		for i in shell.mesh.get_surface_count():
			var mat := shell.get_active_material(i) as StandardMaterial3D
			if mat==null or mat.resource_name!="RecessedRoof" or mat.albedo_color.to_html(false)!="a7adb6": continue
			var vertices: PackedVector3Array = shell.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
			for j in range(0,vertices.size(),3):
				var center := (vertices[j]+vertices[j+1]+vertices[j+2])/3.
				if absf(center.x)>=coach.POCKET_HALF: continue
				for end in [-1,1]:
					var u: float = end*(center.z-coach.AC_CENTERS[0 if end<0 else 1])
					assert(u<=-coach.INBOARD or u>=coach.OUTBOARD)
				checked+=1
		assert(checked>0)
	coach.link_end(1,null)
	assert(car.find_children("EndGuard*","",true,false).is_empty())
	for end in [-1,1]:
		coach.set_tail_end(end)
		assert(car.get_node("TailSignal").position.z*end>12.)
		assert(car.find_children("EndGuard*","",true,false).is_empty())
	for mi in car.get_node("TailSignal").find_children("LOD*","MeshInstance3D",false,false):
		var vertices: PackedVector3Array = mi.mesh.get_faces()
		for j in range(0,vertices.size(),3):
			assert((vertices[j+1]-vertices[j]).cross(vertices[j+2]-vertices[j]).length()>=1e-8)
	coach.set_tail_end(0)
	assert(car.find_children("EndGuard*","",true,false).is_empty())
	print("PASS door controls, speed lock, daylight cycle and grime")
	assert(car.name=="YZ25K")
	assert(tv._collect_bogies(car).size()==2 and tv._collect_wheels(car).size()==4)
	for i in 3:
		var count := 0
		for m in car.find_children("LOD%d"%i,"MeshInstance3D",true,false):
			count += m.mesh.get_faces().size()/3
		print("yz25k ",i," ",count)
	current_scene = null
	world.free()
	print("FINISHED")
	quit()

func _first_wall(faces: PackedVector3Array, origin: Vector3, direction: Vector3) -> float:
	var nearest := INF
	for k in range(0,faces.size(),3):
		var a := faces[k]
		var b := faces[k+1]
		var c := faces[k+2]
		if origin.z<minf(a.z,minf(b.z,c.z)) or origin.z>maxf(a.z,maxf(b.z,c.z)): continue
		var hit = Geometry3D.ray_intersects_triangle(origin,direction,a,b,c)
		if hit!=null:
			nearest = minf(nearest,origin.distance_to(hit))
	return nearest

func _check_round_cowls(car, mesh: Mesh) -> void:
	var peaks := {}
	var count := 0
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as StandardMaterial3D
		if not mat: continue
		var tint := mat.albedo_color.to_html(false)
		if tint not in [car.VENT_SHELL,car.VENT_WELL,car.VENT_LID]: continue
		var arrays := mesh.surface_get_arrays(i)
		var pts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for j in range(0,pts.size(),3):
			var n := (pts[j+2]-pts[j]).cross(pts[j+1]-pts[j])
			assert(n.dot(normals[j]+normals[j+1]+normals[j+2])>1e-8,"round vent face winding")
			count+=1
		for pt in pts:
			var end := signf(pt.z)
			var center := Vector3(-end*1.119,car.DECK,car.roof_centers()[0 if end<0 else 1]-end*.814)
			var delta := pt-center
			var radius := Vector2(delta.x,delta.z).length()
			assert(radius<=.1101 and delta.y>=-.0001 and delta.y<=.1071)
			if tint==car.VENT_SHELL: assert(radius>=.1009 and delta.y>=.0229)
			if tint==car.VENT_LID: assert(radius<=.0781)
			var key := [end,tint]
			peaks[key]=maxf(peaks.get(key,0.),delta.y)
	for end: float in [-1.,1.]:
		assert(absf(peaks[[end,car.VENT_SHELL]]-.107)<.0001)
		assert(absf(peaks[[end,car.VENT_LID]]-.103)<.0001)
		assert(peaks.has([end,car.VENT_WELL]))
	print("PASS round vent pair: ",count," triangles")
