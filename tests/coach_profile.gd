extends SceneTree

func _initialize() -> void:
	call_deferred("_check")

func _profile(mesh: Mesh, car, model: String) -> void:
	var roof := Vector2(INF,-INF)
	var sash := Vector2(INF,-INF)
	var stripe := Vector2(INF,-INF)
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as StandardMaterial3D
		var paint := mat.albedo_color.to_html(false)
		var crown := mat.resource_name=="RecessedRoof"
		if not crown and paint not in [car.GLASS.left(6),"233a49","bd2637"]: continue
		var arr := mesh.surface_get_arrays(i)
		var points: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for v in points:
			if crown:
				roof.x=minf(roof.x,v.y)
				roof.y=maxf(roof.y,v.y)
				assert(absf(v.y-car.crown_y(v.x))<.001)
			elif absf(v.x)>1.45:
				if paint=="bd2637":
					stripe.x=minf(stripe.x,v.y)
					stripe.y=maxf(stripe.y,v.y)
				else:
					sash.x=minf(sash.x,v.y)
					sash.y=maxf(sash.y,v.y)
		if crown:
			var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			for j in range(0,points.size(),3):
				assert((points[j+2]-points[j]).cross(points[j+1]-points[j]).dot(n[j])>0.)
	assert(absf((roof.y-roof.x)/(roof.x-.98)-59./179.)<.005)
	assert(car.crown_y(car.POCKET_HALF)>car.DECK)
	if model=="yz25k":
		assert(stripe.is_equal_approx(Vector2(1.70,1.88)),str(stripe))
		assert(sash.is_equal_approx(Vector2(2.0764,3.0236)),str(sash))

func _check_reveals(mesh: Mesh, model: String) -> void:
	var count := 0
	var directions := {}
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as StandardMaterial3D
		if mat.resource_name!="WindowRevealAluminium": continue
		assert(mat.metallic>.3 and mat.roughness>.3 and mat.albedo_color.a==1.)
		var data := mesh.surface_get_arrays(i)
		var v: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var n: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
		for j in range(0,v.size(),3):
			var a := v[j]
			var b := v[j+1]
			var c := v[j+2]
			assert((c-a).cross(b-a).dot(n[j])>0.)
			assert(maxf(absf(a.x-b.x),absf(a.x-c.x))>.085)
			# BJ has an inboard door and a window beyond it at each end.
			assert(absf(a.x)>1.45 and absf(a.z)<(12.36 if model=="syz25b_bj" else 11.7))
			if absf(n[j].y)>.999 or absf(n[j].z)>.999:
				var key := Vector3i(roundi(signf(a.x)),roundi(n[j].y),roundi(n[j].z))
				directions[key]=directions.get(key,0)+1
		count+=1
	assert(count==1 and directions.size()==8,model)
	var per_side := {"yz25k":15,"yz25g":15,"yz25g_zy":15,"yz25t":13,"yz25b":15,"rz25z":14,"syz25b":24,"syz25b_bj":25}
	for total in directions.values(): assert(total==2*per_side[model],str([model,total]))

func _check() -> void:
	for model in ["yz25k","yz25g","yz25g_zy","yz25t","yz25b","rz25z","syz25b","syz25b_bj"]:
		var scene: PackedScene = load(VehicleRegistry.build(model).model_path)
		var car = scene.instantiate()
		var other = scene.instantiate()
		assert(car.window_spill.size()==other.window_spill.size() and not car.window_spill.is_empty())
		var previous := 10000000
		for level in 3:
			var shell: MeshInstance3D = car.get_node("Exterior/LOD%d"%level)
			var liner: MeshInstance3D = car.get_node("Interior/LOD%d"%level)
			assert((shell.layers & car.CABIN_LAYER)==0 and (liner.layers & car.CABIN_LAYER)!=0)
			_check_reveals(shell.mesh,model)
			if not model.begins_with("s"): _profile(shell.mesh,car,model)
			if model in ["yz25b","rz25z"]:
				var openings: Array = car.get_node("Exterior/LOD0").mesh.get_meta("saloon_openings")
				assert(openings.size()==(30 if model=="yz25b" else 28))
				var faces := liner.mesh.get_faces()
				for bay in openings:
					assert(is_equal_approx(bay.y,2.55))
					var start := Vector3(1.42*bay.x,bay.y,bay.z)
					var stop := Vector3(1.47*bay.x,bay.y,bay.z)
					for j in range(0,faces.size(),3):
						assert(Geometry3D.segment_intersects_triangle(start,stop,faces[j],faces[j+1],faces[j+2])==null,"Blocked glazing")
			var lined := false
			for i in liner.mesh.get_surface_count():
				if liner.mesh.surface_get_material(i).albedo_color.to_html(false) in ["ded9ca","d9d2c3"]:
					lined=true
			assert(lined)
			var count := 0
			for part in car.find_children("LOD%d"%level,"MeshInstance3D",true,false):
				var mesh: Mesh = part.mesh
				for i in mesh.get_surface_count():
					count+=maxi(mesh.surface_get_array_len(i),mesh.surface_get_array_index_len(i))/3
			assert(count<previous)
			previous=count
			print(model," LOD",level,": ",count)
		for h in [0.,-.01,.03,-.2]:
			car.set_sun_height(h)
			for spot in car.window_spill:
				assert(spot.visible==(h<0.) and spot.distance_fade_enabled)
				assert((-spot.basis.z).x*signf(spot.position.x)>sin(deg_to_rad(spot.spot_angle)))
				assert(spot.basis.z.y>0. and absf(spot.position.x)>1.555)
			for light in car.cabin_lights: assert(light.visible==(h<0.) and light.light_cull_mask==car.CABIN_LAYER)
			for mat in other.cabin_glow: assert(not mat.emission_enabled)
		car.set_body_info({"number":"310005","order":3,"lighting":false},preload("res://src/train/body_info.gd").formation({}))
		for light in car.cabin_lights: assert(not light.visible)
		for spot in car.window_spill: assert(not spot.visible)
		for mat in car.cabin_glow: assert(not mat.emission_enabled)
		car.free()
		other.free()
	print("PASS roof and waist registration, lining, lighting masks, cutoff and per-car switches")
	quit()
