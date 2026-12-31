extends SceneTree

func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var g := VehicleRegistry.build("yz25g")
	var k := VehicleRegistry.build("yz25k")
	assert(g.variant_of=="yz25k" and is_equal_approx(g.max_speed_kmh(),120.))
	var manager := JHRailPluginManagerWindow.new()
	var found := 0
	manager.entries = manager._collect_entries()
	for entry in manager.entries:
		if entry.dir!=g.manifest_path.get_base_dir(): continue
		assert(entry.category=="车辆与编组" and entry.enabled and entry.registry_only)
		assert(entry.name.contains("YZ25K") and entry.name.contains("YZ25G"))
		print("Plugin manager: ",entry.name)
		found += 1
	assert(found==1)
	manager.free()

	var path := TrackPath.new()
	path.from_control_points([Vector2.ZERO,Vector2(120,0),Vector2(240,80),
		Vector2(310,200),Vector2(320,340)],TrackPath.BASE_Y,true)
	var tv := TrailerVisual.new()
	root.add_child(tv)
	tv.setup(path,Consist.new().add(g).add(k),true)
	var a: Variant = tv.get_vehicle_node(0)
	var b: Variant = tv.get_vehicle_node(1)
	assert(a.is_g and not b.is_g)
	assert(b.has_node("TailSignal") and not a.has_node("TailSignal"))
	assert(not b.has_node("TailSignal/EndGuard"))
	for level in 3:
		var lod := "/LOD%d"%level
		var shell: MeshInstance3D = a.get_node("Exterior"+lod)
		var other: MeshInstance3D = b.get_node("Exterior"+lod)
		assert(shell.mesh!=other.mesh)
		assert(a.get_node("bogey_A"+lod).mesh!=b.get_node("bogey_A"+lod).mesh)
		assert(a.get_node("bogey_B/Axle0/wheel_0/Hub"+lod).mesh==b.get_node("bogey_B/Axle0/wheel_0/Hub"+lod).mesh)
		var corners := {}
		for i in shell.mesh.get_surface_count():
			var mat := shell.get_active_material(i) as StandardMaterial3D
			if mat.albedo_color.to_html(false)!=a.CROWN_G: continue
			for pt in shell.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
				assert(pt.y<=a.eave_y+a.CROWN_RISE_G+.0001)
				if is_equal_approx(pt.y,a.eave_y+a.CROWN_RISE_G):
					corners[Vector2(signf(pt.x),signf(pt.z))] = true
		assert(corners.size()==4)
		var roof := false
		for i in other.mesh.get_surface_count():
			var mat := other.get_active_material(i) as StandardMaterial3D
			assert(mat.albedo_color.to_html(false)!=a.CROWN_G)
			if mat.resource_name=="RecessedRoof" and mat.albedo_color.to_html(false)=="a7adb6":
				roof = true
				assert(mat.roughness>.75 and mat.metallic_specular<.2)
		assert(roof)
	var b_spec := VehicleRegistry.build("yz25b")
	var bg=load(b_spec.model_path).instantiate()
	for level in 3:
		var frame: Mesh = a.get_node("bogey_A/LOD%d"%level).mesh
		assert(frame==bg.get_node("bogey_B/LOD%d"%level).mesh)
		var seen := {}
		for i in frame.get_surface_count():
			var mat := frame.surface_get_material(i) as StandardMaterial3D
			if mat.albedo_color.to_html(false)==a.BG_STEEL:
				assert(mat.roughness>.8 and mat.albedo_color.r>=mat.albedo_color.b)
			if mat.albedo_color.to_html(false) in ["9b978f","857e73"]:
				for pt in frame.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
					# Only the slim end neck overlaps the eye in elevation.
					# Collars have a larger radius but must end before the eye.
					if mat.albedo_color.to_html(false)=="857e73":
						assert(absf(pt.z)<.39,"collar overlaps the eye")
					else:
						assert(absf(pt.x)<1.409 and absf(pt.z)<.422,"damper crosses the pin cap")
			if mat.albedo_color.to_html(false)=="37342f":
				for pt in frame.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
					seen[Vector2(signf(pt.x),signf(pt.z))]=true
		if level<2:
			assert(seen.size()==2 and seen.has(Vector2(1,1)) and seen.has(Vector2(-1,-1)))
		else:
			assert(seen.is_empty())
	assert(not bg.has_node("ACRotors"))
	bg.free()
	var s := path.length*.45
	tv.sync_to_track(s)
	for item in tv._items:
		assert(item.bogies.size()==2 and item.wheels.size()==4)
		assert(absf(item.bogies[0].node.rotation.y-item.bogies[1].node.rotation.y)>.00001)
	for ds in [.25,.25,0.,-.25]:
		tv.sync_to_track(s+ds)
		for item in tv._items:
			for wheel in item.wheels:
				assert(absf(wheel.node.rotation.y-wheel.rest_y+ds/wheel.radius)<.001)
	print("PASS curved track, stop and reverse, dedicated frame, shared wheelsets and roof paint on three LODs")

	var garage := preload("res://src/ui/garage_view.gd").new()
	garage.display_car = a
	garage._parked[k] = {"car":b}
	for hour in [23.,5.99,6.,17.99,18.,12.]:
		garage._seconds = hour*3600.
		garage._sync_cabins()
		var night: bool = hour<6. or hour>=18.
		for car in [a,b]:
			assert(car.night==night and car.cabin_lights[0].visible==night)
			assert(car.cabin_glow[0].emission_enabled==night)
	garage.hall.free()
	garage.camera.free()
	garage.viewport.free()
	garage.rig.free()
	garage.free()
	for car in [a,b]:
		for level in 2:
			var cabin: Mesh = car.get_node("Interior/LOD%d"%level).mesh
			var found_shelf := false
			for i in cabin.get_surface_count():
				if cabin.surface_get_material(i).albedo_color.to_html(false) not in ["c3b199","b9a189","d0c5ae"]: continue
				for pt in cabin.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
					assert(pt.y>3.1785 and pt.y<3.611)
					found_shelf=true
			assert(found_shelf)
	tv.free()
	print("PASS garage display and neighbour, dusk and dawn")
	quit()
