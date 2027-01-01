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
		var models := []
		for item in manager._vehicle_items_of(entry): models.append(item.model_name)
		for model in ["YZ25K","YZ25G","YZ25T","YZ25B"]: assert(model in models)
		print("Plugin manager: ",entry.name," ",models)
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
		assert(car.get_node("bogey_A"+lod).mesh!=k.get_node("bogey_A"+lod).mesh)
		_check_end(shell.mesh)
		_check_eaves(shell.mesh,car)
		_check_sashes(shell.mesh,car,level)
		var palette := []
		var roofs := 0
		var crowns := 0
		for i in shell.mesh.get_surface_count():
			var mat := shell.mesh.surface_get_material(i) as StandardMaterial3D
			if not mat: continue
			var tint := mat.albedo_color.to_html(false)
			palette.append(tint)
			if tint==car.ROOF and mat.resource_name=="RecessedRoof":
				assert(mat.normal_enabled and mat.normal_texture!=null)
				crowns+=1
			elif tint==car.ROOF:
				var pts: PackedVector3Array = shell.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
				# All sixteen tips must be vertical above the neck. Check the
				# complete perimeter, not just the centre point or flange.
				for z in car.VENT_Z:
					for side: int in [-1,1]:
						var x := side*.795
						var rim := Vector3(x,car.crown_y(x)+.112,z)
						var peak := false
						var edges := {}
						for pt in pts:
							var diff: Vector3 = pt-rim
							if diff.length()>.214: continue
							if diff.distance_to(Vector3.UP*.088)<.0001: peak = true
							if absf(Vector2(diff.x,diff.z).length()-.212)<.0001:
								assert(absf(diff.y)<.0001,"rim must stay level on both roof slopes")
								edges[Vector2i(roundi(diff.x*1000),roundi(diff.z*1000))] = true
						assert(edges.size()==[20,12,8][level])
						if peak: roofs+=1
		assert(crowns==1,"one recessed roof skin distinct from the cowl caps")
		assert(roofs==16,"two rows of eight cowls")
		assert(shell.mesh.get_aabb().end.y<4.5)
		for paint in [car.GREEN,car.STRAW,car.ROOF]: assert(paint in palette)
		assert(car.BLUE not in palette and car.RED_G not in palette)
	var proof := preload("res://src/train/body_info.gd").DEFAULT.duplicate()
	for enabled in [false,true]:
		proof.technical_proof = enabled
		car.set_body_info({"number":"348600","order":6},proof)
		var marks: Node = car.get_node("Markings")
		assert(marks.find_children("Warning*","",false,false).is_empty())
		assert(marks.find_children("InspectionProof*","",false,false).size()==(2 if enabled else 0))
		assert(marks.find_children("Emblem*","",false,false).size()==2)
	print("PASS end markings with and without technical proof")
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
				assert(bounds.position.y>1.31 and is_equal_approx(bounds.end.y,3.275))
				assert(is_equal_approx(bounds.size.z,.842))
		car.advance_doors(1.)
		for end: int in [-1,1]:
			var leaf: Node3D = car.leaves[Vector2i(side,end)]
			var latch: Vector3 = leaf.transform*Vector3(0,2.024,-end*.794)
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
			if absf(absf(v.z)-12.7505)<.0001 and v.y<1.22 and absf(v.x)>.8:
				var key := Vector2(signf(v.x),signf(v.z))
				if not drops.has(key): drops[key] = {}
				drops[key][roundi(absf(v.x)*1000.)] = v.y
			var dz := absf(v.z)-12.15
			if absf(dz)>.445: continue
			var corner := Vector2(signf(v.x),signf(v.z))
			if absf(absf(v.x)-1.351)<.001 and absf(v.y-1.098)<.001:
				brackets[Vector3(corner.x,corner.y,signf(dz))]=true
			if absf(absf(v.x)-1.566)<.001 and absf(v.y-.552)<.001:
				flares[corner]=true
			if absf(absf(v.x)-1.137)<.001 and absf(v.y-1.268)<.001:
				wells[corner]=true
	assert(drops.size()==4)
	for heights in drops.values():
		assert(is_equal_approx(heights[1555],1.209))
		assert(is_equal_approx(heights[1075],.982))
		for h in heights.values(): assert(h>=.9819,"no sag below the centre sill")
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

func _check_eaves(mesh: Mesh, car: Variant) -> void:
	# The cap and wall must share the same five edges, with opposite winding.
	var edges := {}
	for i in mesh.get_surface_count():
		var data := mesh.surface_get_arrays(i)
		var pts: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var ids = data[Mesh.ARRAY_INDEX]
		if ids==null or ids.is_empty(): ids = range(pts.size())
		for j in range(0,ids.size(),3):
			var a := pts[ids[j]]
			if absf(a.z)<12.74 or a.y<.98: continue
			var b := pts[ids[j+1]]
			var c := pts[ids[j+2]]
			if absf(a.x)>1.5 and a.y>=car.eave_y:
				assert(absf(a.z)<12.751,"projecting corner strip above the end sheet")
			if a.z!=b.z or a.z!=c.z or not is_equal_approx(absf(a.z),12.7505): continue
			var n := (c-a).cross(b-a)
			if n.z*a.z<=0: continue
			for edge in [[a,b],[b,c],[c,a]]:
				if edge[0].y!=car.eave_y or edge[1].y!=car.eave_y: continue
				assert(mesh.surface_get_material(i).has_meta("jhrail_vehicle_paint"))
				edges[edge]=true
	assert(edges.size()==20)
	for edge in edges:
		assert(edges.has([edge[1],edge[0]]),"unmatched cap / end wall edge: "+str(edge))

func _check_sashes(mesh: Mesh, car: Variant, level: int) -> void:
	var rims := PackedVector3Array()
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as StandardMaterial3D
		if mat and mat.albedo_color.to_html(false)==car.RIM:
			rims.append_array(mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX])
	for side: int in [-1,1]:
		for j in car.BAYS.size():
			var z: float = car.BAYS[j]
			var half: float = .3065 if j>=13 else .5585
			var widths := {}
			var corners := {}
			for point in rims:
				if absf(point.x*side-1.564)>.0001 or absf(point.z-z)>half+.001: continue
				var delta := absf(point.y-car.BELT_Y)
				if delta>.572: continue
				if absf(delta-.4505)<.0002:
					widths[roundi(absf(point.z-z)*10000.)]=true
				if point.y>car.BELT_Y+.45 and point.z>z+half-.122:
					corners[Vector2i(roundi(point.z*10000.),roundi(point.y*10000.))]=true
			assert(widths.has(roundi(half*10000.)))
			assert(widths.has(roundi((half-.065)*10000.)))
			assert(corners.size()==[27,15,9][level])
	print("PASS B silver frames: 13 wide + 2 narrow per side, LOD ",level)
