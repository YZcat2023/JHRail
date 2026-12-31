extends SceneTree
func _initialize():
	call_deferred("_check")

func _check():
	var spec := VehicleRegistry.build("yz25k")
	assert(spec != null and spec.id=="yz25k")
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
		tv._process(.016)
		var lit: bool = hour==23. or hour==0.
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
	coach.set_tail_end(1)
	for mi in car.get_node("TailSignal").get_children():
		var vertices: PackedVector3Array = mi.mesh.get_faces()
		for j in range(0,vertices.size(),3):
			assert((vertices[j+1]-vertices[j]).cross(vertices[j+2]-vertices[j]).length()>=1e-8)
	coach.set_tail_end(0)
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
