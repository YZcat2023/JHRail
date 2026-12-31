extends SceneTree

const Info = preload("res://src/train/body_info.gd")

func _initialize() -> void:
	call_deferred("check")

func check() -> void:
	var spec := VehicleRegistry.build("syz25b")
	assert(spec.id=="syz25b" and spec.variant_of=="yz25g" and not spec.used_fallback)
	assert(is_equal_approx(spec.max_speed_kmh(),140.) and is_equal_approx(spec.length_m,25.5))
	var cfg := Info.rules(spec)
	assert(cfg.order and cfg.board and cfg.lighting and cfg.weathering and cfg.digits==5)
	assert(Info.check_number("46781",cfg)=="" and Info.draw(cfg).length()==5)
	var manager := JHRailPluginManagerWindow.new()
	var found := false
	for item in manager._collect_entries():
		if item.dir==spec.manifest_path.get_base_dir():
			print("Plugin manager: ",item.name)
			found=item.enabled and item.name.contains("SYZ25B") and item.name.contains("YZ25G")
	manager.free()
	assert(found)
	var route := TrackPath.new()
	route.from_control_points([Vector2.ZERO,Vector2(120,0),Vector2(240,80),
			Vector2(310,200),Vector2(320,340)],TrackPath.BASE_Y,true)
	var tv := TrailerVisual.new()
	root.add_child(tv)
	tv.setup(route,Consist.new().add(spec).add(VehicleRegistry.build("yz25g")),true)
	var car = tv.get_vehicle_node(0)
	var other = tv.get_vehicle_node(1)
	assert(car.name=="SYZ25B" and car.cabin_lights.size()==12)
	assert(car.get_node("ACRotors").get_child_count()==4)
	for season in 4:
		car.get_node("ACRotors").set_ac_season(season)
		assert(car.get_node("ACRotors").running==(season in [1,3]))
	for h in [1.,-.1,.15]:
		car.set_sun_height(h)
		for light in car.cabin_lights: assert(light.visible==(h<0.))
		for glow in car.cabin_glow: assert(glow.emission_enabled==(h<0.))
	assert(car.leaves.size()==4)
	car.set_doors(-1,true)
	car.advance_doors(2.)
	assert(car.leaves[Vector2i(-1,1)].position.z<-.9)
	assert(car.leaves[Vector2i(1,1)].position==Vector3.ZERO)
	car.set_doors(-1,false)
	car.advance_doors(2.)
	for bog in [car.get_node("bogey_A"),car.get_node("bogey_B")]:
		assert(is_equal_approx(absf(bog.position.z),9.25))
		assert(is_equal_approx(bog.get_node("Axle2").position.z-bog.get_node("Axle0").position.z,2.4))
	for ds in [0.,.5,.5,-.5]:
		tv.sync_to_track(route.length*.45+ds)
		var item: Dictionary=tv._items[0]
		assert(item.bogies.size()==2 and item.wheels.size()==4)
		assert(absf(item.bogies[0].node.rotation.y-item.bogies[1].node.rotation.y)>.00001)
		for wheel in item.wheels: assert(absf(wheel.node.rotation.y-wheel.rest_y+ds/wheel.radius)<.001)
	var previous := 1000000
	for level in 3:
		var suffix := "/LOD%d"%level
		assert(car.get_node("Interior"+suffix).mesh!=other.get_node("Interior"+suffix).mesh)
		assert(car.get_node("bogey_A"+suffix).mesh==other.get_node("bogey_A"+suffix).mesh)
		var total := 0
		var seen := {}
		for mi: MeshInstance3D in car.find_children("LOD%d"%level,"MeshInstance3D",true,false):
			if mi.mesh==null: continue
			assert(mi.visibility_range_begin==[0,55,160][level] and mi.visibility_range_end==[55,160,0][level])
			total+=mi.mesh.get_faces().size()/3
			if seen.has(mi.mesh): continue
			seen[mi.mesh]=true
			for idx in mi.mesh.get_surface_count():
				var mat=mi.mesh.surface_get_material(idx)
				var arr=mi.mesh.surface_get_arrays(idx)
				var vertices: PackedVector3Array=arr[Mesh.ARRAY_VERTEX]
				var norms: PackedVector3Array=arr[Mesh.ARRAY_NORMAL]
				var indices=arr[Mesh.ARRAY_INDEX]
				if indices==null: indices=range(vertices.size())
				var bad:=0
				var flat:=0
				for j in range(0,indices.size(),3):
					var a:int=indices[j]
					var b:int=indices[j+1]
					var c:int=indices[j+2]
					var n:Vector3=(vertices[c]-vertices[a]).cross(vertices[b]-vertices[a])
					if n.length()<1e-8: flat+=1
					elif norms.size() and n.dot(norms[a]+norms[b]+norms[c])<=0: bad+=1
				if bad or flat: print("CHECK ",mi.get_parent().name," ",idx," ",mat.albedo_color.to_html()," bad=",bad," flat=",flat)
		print("LOD",level," total ",total)
		assert(total<previous)
		previous=total
	tv.free()
	print("PASS syz25b")
	quit()
