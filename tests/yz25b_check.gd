extends SceneTree

func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var spec := VehicleRegistry.build("yz25b")
	assert(spec.id=="yz25b" and not spec.used_fallback and spec.variant_of=="yz25k")
	var manager := JHRailPluginManagerWindow.new()
	var matches := 0
	for entry in manager._collect_entries():
		if entry.dir!=spec.manifest_path.get_base_dir(): continue
		for model in ["YZ25K","YZ25G","YZ25T","YZ25B"]: assert(entry.name.contains(model))
		print("Plugin manager: ",entry.name)
		matches += 1
	manager.free()
	assert(matches==1)
	var track := TrackPath.new()
	track.from_control_points([Vector2.ZERO,Vector2(120,0),Vector2(240,80),
		Vector2(310,200),Vector2(320,340)],TrackPath.BASE_Y,true)
	var tv := TrailerVisual.new()
	root.add_child(tv)
	tv.setup(track,Consist.new().add(spec).add(VehicleRegistry.build("yz25k")),true)
	var car: Variant = tv.get_vehicle_node(0)
	var k: Variant = tv.get_vehicle_node(1)
	assert(car.series==car.Series.B and car.leaves.size()==4)
	assert(car.has_node("Markings/DirectionBoard") and car.has_node("Markings/CarNumber"))
	assert(not car.has_node("TailSignal") and k.has_node("TailSignal"))
	assert(car.hoses.size()==2 and car.cabin_lights.size()==8)
	for level in 3:
		var lod := "/LOD%d"%level
		var shell: MeshInstance3D = car.get_node("Exterior"+lod)
		assert(shell.mesh!=k.get_node("Exterior"+lod).mesh)
		assert(car.get_node("bogey_A"+lod).mesh==k.get_node("bogey_A"+lod).mesh)
		_check_end(shell.mesh)
		var palette := []
		var roofs := 0
		for i in shell.mesh.get_surface_count():
			var mat := shell.mesh.surface_get_material(i) as StandardMaterial3D
			if not mat: continue
			var tint := mat.albedo_color.to_html(false)
			palette.append(tint)
			if tint==car.ROOF:
				var pts: PackedVector3Array = shell.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
				# Inspect the apex of each dome instead of counting its rim vertices.
				for z in car.VENT_Z:
					for side in [-1,1]:
						var x: float = side*.795
						var y: float = car.crown_y(x)
						var axis := Vector3(x/(1.555*1.555),(y-3.61)/(.725*.725),0).normalized()
						var tip := Vector3(x,y,z)+axis*.155
						for pt in pts:
							if pt.distance_to(tip)<.001:
								roofs+=1
								break
		assert(roofs==16,"two rows of eight cowls")
		assert(shell.mesh.get_aabb().end.y<4.5)
		for paint in [car.GREEN,car.STRAW,car.ROOF]: assert(paint in palette)
		assert(car.BLUE not in palette and car.RED_G not in palette)
	var s := track.length*.45
	tv.sync_to_track(s)
	var item: Dictionary = tv._items[0]
	assert(item.bogies.size()==2 and item.wheels.size()==4)
	assert(absf(item.bogies[0].node.rotation.y-item.bogies[1].node.rotation.y)>.00001)
	for ds in [.25,.25,0.,-.25]:
		tv.sync_to_track(s+ds)
		for wheel in item.wheels: assert(absf(wheel.node.rotation.y-wheel.rest_y+ds/wheel.radius)<.001)
	# YZ22-style inward sweep: the post must not move and the latch cannot
	# slide along the side sheet. Check both hands, reversal and return to rest.
	for side: int in [-1,1]:
		car.set_doors(side,true)
		car.advance_doors(.5/1.15)
		for end: int in [-1,1]:
			var leaf: Node3D = car.leaves[Vector2i(side,end)]
			assert(leaf.position.is_equal_approx(Vector3(1.493*side,0,12.571*end)))
			assert(is_equal_approx(leaf.rotation.y,side*end*.779))
			assert(is_zero_approx(car.leaves[Vector2i(-side,end)].rotation.y))
			for level in 3:
				var bounds: AABB = leaf.get_node("LOD%d"%level).mesh.get_aabb()
				assert(bounds.position.y>1.31 and bounds.end.y<3.36)
				assert(is_equal_approx(bounds.size.z,.842))
		car.advance_doors(1.)
		for end: int in [-1,1]:
			var leaf: Node3D = car.leaves[Vector2i(side,end)]
			var latch: Vector3 = leaf.transform*Vector3(0,2.104,-end*.794)
			assert(absf(latch.x)<.71 and absf(latch.z-end*12.571)<.012)
			assert(is_equal_approx(leaf.rotation.y,side*end*1.558))
		car.set_doors(side,false)
		car.advance_doors(.2)
		car.set_doors(side,true)
		car.advance_doors(.1)
		car.set_doors(side,false)
		car.advance_doors(1.)
		for end: int in [-1,1]:
			var leaf: Node3D = car.leaves[Vector2i(side,end)]
			assert(leaf.basis.is_equal_approx(Basis.IDENTITY))
			assert(leaf.position.is_equal_approx(Vector3(1.493*side,0,12.571*end)))
	print("PASS all four YZ22-style hinges, fixed steps, partial and full swings")
	car.set_sun_height(-.1)
	assert(car.night and car.cabin_lights[0].visible and car.cabin_glow[0].emission_enabled)
	assert(not k.night)
	car.set_sun_height(.1)
	assert(not car.cabin_lights[0].visible)
	tv.free()
	print("PASS YZ25B registry, roof, rolling gear, doors, lights and mixed consist")
	quit()

func _check_end(mesh: Mesh) -> void:
	var apertures := {}
	var flares := {}
	var brackets := {}
	var wells := {}
	var drops := {}
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var pts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var mat := mesh.surface_get_material(i) as StandardMaterial3D
		if not mat: continue
		var glass := mat.transparency==BaseMaterial3D.TRANSPARENCY_ALPHA
		var ids = arrays[Mesh.ARRAY_INDEX]
		if ids==null or ids.is_empty(): ids = range(pts.size())
		for idx in ids:
			var v := pts[idx]
			if absf(v.z)>12.73 and absf(v.z)<12.78 and absf(v.x)<.015 and v.y>2.49 and v.y<2.72 and glass:
				apertures[signf(v.z)]=true
			if absf(absf(v.z)-12.7505)<.0001 and v.y<.98 and mat.albedo_color.to_html(false)=="28513c":
				var key := Vector2(signf(v.x),signf(v.z))
				if not drops.has(key): drops[key] = []
				if not drops[key].has(v): drops[key].append(v)
			var dz := absf(v.z)-12.15
			if absf(dz)>.445: continue
			var corner := Vector2(signf(v.x),signf(v.z))
			if absf(absf(v.x)-1.461)<.001 and absf(v.y-.917)<.001:
				brackets[Vector3(corner.x,corner.y,signf(dz))]=true
			if absf(absf(v.x)-1.615)<.001 and absf(v.y-.552)<.001:
				flares[corner]=true
			if absf(absf(v.x)-1.137)<.001 and absf(v.y-1.268)<.001:
				wells[corner]=true
	assert(drops.size()==4,"both ends need mirrored lower corners")
	for points in drops.values():
		points.sort_custom(func(a: Vector3,b: Vector3):return absf(a.x)>absf(b.x))
		assert(points.size()>=5)
		var y_min := 1.
		for point in points: y_min=minf(y_min,point.y)
		assert(is_equal_approx(points.front().y,.976))
		assert(y_min>.81 and y_min<.833 and points.back().y>y_min+.045)
	assert(brackets.size()==8 and flares.size()==4 and wells.size()==4)
	assert(apertures.size()==2,"both end doors need centre glazing")
	# The former flush green panel and projecting second rung hid the well.
	for side: int in [-1,1]:
		for end: int in [-1,1]:
			for height in [1.135,.755]:
				var origin := Vector3(side*1.8,height,end*12.15)
				var nearest := INF
				for j in range(0,mesh.get_surface_count()):
					var arrays := mesh.surface_get_arrays(j)
					var pts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					var ids = arrays[Mesh.ARRAY_INDEX]
					if ids==null or ids.is_empty(): ids = range(pts.size())
					for k in range(0,ids.size(),3):
						var a := pts[ids[k]]
						if absf(a.z)<11.5 or a.y>1.5: continue
						var hit = Geometry3D.segment_intersects_triangle(origin,
								Vector3(side*.9,height,end*12.15),a,pts[ids[k+1]],pts[ids[k+2]])
						if hit!=null: nearest=minf(nearest,origin.distance_to(hit))
				assert(nearest>.54 and nearest<.72,"expected a deep, backed step well")
