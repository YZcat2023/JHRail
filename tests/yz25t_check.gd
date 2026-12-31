extends SceneTree

func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var spec := VehicleRegistry.build("yz25t")
	assert(spec.id=="yz25t" and not spec.used_fallback and spec.variant_of=="yz25k")
	assert(is_equal_approx(spec.max_speed_kmh(),160.))
	var manager := JHRailPluginManagerWindow.new()
	var entries := manager._collect_entries()
	var matches := 0
	for entry in entries:
		if entry.dir!=spec.manifest_path.get_base_dir(): continue
		for model in ["YZ25K","YZ25G","YZ25T"]: assert(entry.name.contains(model))
		print("Plugin manager: ",entry.name)
		matches += 1
	assert(matches==1)
	manager.free()
	var track := TrackPath.new()
	track.from_control_points([Vector2.ZERO,Vector2(120,0),Vector2(240,80),
		Vector2(310,200),Vector2(320,340)],TrackPath.BASE_Y,true)
	var tv := TrailerVisual.new()
	root.add_child(tv)
	spec.raw.body = {"mode":"fixed","number":"351325","order":17}
	tv.setup(track,Consist.new().add(VehicleRegistry.build("yz25g")).add(spec).add(VehicleRegistry.build("yz25k")),true)
	var g: Variant = tv.get_vehicle_node(0)
	var car: Variant = tv.get_vehicle_node(1)
	var k: Variant = tv.get_vehicle_node(2)
	assert(car.series==car.Series.T and car.leaves.size()==4)
	assert(car.BAYS.size()==12 and car.has_node("Markings/DirectionBoard"))
	assert(car.get_node("Markings/CarNumber").position.y>1.5)
	assert(not car.has_node("TailSignal") and k.has_node("TailSignal"))
	assert(car.hoses.size()==2 and car.cabin_lights.size()==8)
	for level in 3:
		var lod := "/LOD%d"%level
		var shell: MeshInstance3D = car.get_node("Exterior"+lod)
		for other in [g,k]:
			assert(shell.mesh!=other.get_node("Exterior"+lod).mesh)
			assert(car.get_node("Door_1_1"+lod).mesh!=other.get_node("Door_1_1"+lod).mesh)
			assert(car.get_node("bogey_B"+lod).mesh==other.get_node("bogey_B"+lod).mesh)
		# Check the solid navy shoulder above every aperture, on both sides.
		for side in [-1,1]:
			var faces := shell.mesh.get_faces()
			for z in car.BAYS:
				var covered := false
				for j in range(0,faces.size(),3):
					var hit = Geometry3D.segment_intersects_triangle(Vector3(1.59*side,3.16,z),
							Vector3(1.52*side,3.16,z),faces[j],faces[j+1],faces[j+2])
					if hit!=null:
						covered=true
						break
				assert(covered,"missing painted shoulder above YZ25T window")
		var palette := []
		for i in shell.mesh.get_surface_count():
			var mat := shell.get_active_material(i) as StandardMaterial3D
			if mat: palette.append(mat.albedo_color.to_html(false))
		for paint in [car.SILL,car.NAVY,car.PORCELAIN,car.SKIRT]: assert(paint in palette)
		assert(car.CROWN_G not in palette and car.RED_G not in palette)
	var s := track.length*.45
	tv.sync_to_track(s)
	var item: Dictionary = tv._items[1]
	assert(item.bogies.size()==2 and item.wheels.size()==4)
	assert(absf(item.bogies[0].node.rotation.y-item.bogies[1].node.rotation.y)>.00001)
	for ds in [.25,.25,0.,-.25]:
		tv.sync_to_track(s+ds)
		for wheel in item.wheels: assert(absf(wheel.node.rotation.y-wheel.rest_y+ds/wheel.radius)<.001)
	car.set_doors(1,true)
	car.advance_doors(2.)
	assert(car.leaves[Vector2i(1,1)].position.z<-.9)
	assert(car.leaves[Vector2i(1,1)].has_node("Order"))
	car.set_body_info(spec.raw.body,preload("res://src/train/body_info.gd").DEFAULT)
	for leaf in car.leaves.values(): assert(leaf.has_node("Order"))
	car.set_sun_height(-.1)
	assert(car.night and car.cabin_lights[0].visible and car.cabin_glow[0].emission_enabled)
	assert(not k.night and not g.night)
	car.set_sun_height(.1)
	assert(not car.cabin_lights[0].visible)
	tv.free()
	print("PASS YZ25T registry, shell, running gear, animation, doors, lights and mixed consist")
	quit()
