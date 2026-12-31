extends SceneTree
func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var spec := VehicleRegistry.build("rz25z")
	var gallery := preload("res://src/ui/vehicle_gallery.gd").new()
	assert(gallery._kind(spec) == "客车")
	gallery.free()
	print("PASS RZ25Z gallery passenger")
	assert(spec.id=="rz25z" and not spec.used_fallback and spec.variant_of=="yz25b")
	assert(spec.model_name=="RZ25Z" and spec.display_name.contains("一等座车") and spec.raw.cargo=="一等座车")
	assert(spec.kind=="trailer" and is_equal_approx(spec.max_speed_kmh(),140.))
	var manager := JHRailPluginManagerWindow.new()
	var hits := 0
	for entry in manager._collect_entries():
		if entry.dir==spec.manifest_path.get_base_dir():
			assert(entry.name.contains("RZ25Z") and entry.name.contains("YZ25B"))
			print(entry.name)
			hits+=1
	manager.free()
	assert(hits==1)
	var path := TrackPath.new()
	path.from_control_points([Vector2.ZERO,Vector2(120,0),Vector2(240,80),
		Vector2(310,200),Vector2(320,340)],TrackPath.BASE_Y,true)
	var tv := TrailerVisual.new()
	root.add_child(tv)
	tv.setup(path,Consist.new().add(spec).add(VehicleRegistry.build("yz25b")).add(VehicleRegistry.build("yz25k")),true)
	var car: Variant = tv.get_vehicle_node(0)
	var base_car: Variant = tv.get_vehicle_node(1)
	assert(car.has_node("Markings/DirectionBoard") and car.has_node("Markings/CarNumber"))
	assert(car.hoses.size()==2 and car.leaves.size()==4 and car.cabin_lights.size()==8)
	assert(int(car.get_node("Markings/CarNumber").mesh.size.x*100)>110)
	var decals: Array = car.get_node("Markings").find_children("CarNumber*","MeshInstance3D",false,false)
	assert(decals.size()==4)
	for decal in decals:
		var pixels: Image = decal.mesh.material.albedo_texture.get_image()
		var left := 1064 if decal.position.x*decal.position.z<0 else 8
		var roman := pixels.get_region(Rect2i(left,132,362,56)).get_used_rect()
		assert(roman.size.x>320 and roman.size.y>28,"Missing first-class pinyin on door side")
	for level in 3:
		var suffix := "/LOD%d"%level
		var shell: MeshInstance3D = car.get_node("Exterior"+suffix)
		assert(shell.mesh!=base_car.get_node("Exterior"+suffix).mesh)
		assert(car.get_node("bogey_A"+suffix).mesh!=base_car.get_node("bogey_A"+suffix).mesh)
		var vents := {}
		var treads := {}
		var palette := []
		for j in shell.mesh.get_surface_count():
			var mat := shell.mesh.surface_get_material(j) as StandardMaterial3D
			if not mat: continue
			var tint := mat.albedo_color.to_html(false)
			palette.append(tint)
			var pts: PackedVector3Array = shell.mesh.surface_get_arrays(j)[Mesh.ARRAY_VERTEX]
			for pt in pts:
				if mat.resource_name=="RoofEquipment" and pt.y>4.4: vents[signf(pt.z)]=true
				if absf(pt.y-.552)<.001 and absf(absf(pt.x)-1.566)<.001:
					treads[Vector2(signf(pt.x),signf(pt.z))]=true
				if absf(pt.z)<10.1: assert(pt.y<4.36,"unexpected fairing or cowl")
		var corners := {}
		for i in shell.mesh.get_surface_count():
			var material := shell.mesh.surface_get_material(i) as StandardMaterial3D
			if not material or material.albedo_color.to_html(false)!=car.IVORY_RIM: continue
			for pt in shell.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
				if absf(pt.x)<1.564: continue
				var centre := 10.04 if absf(pt.z)<10.53 else 11.016
				var dz := absf(pt.z)-centre
				var dy: float = pt.y-2.55
				if absf(dz)>.24 and absf(dy)>.42:
					corners[[signf(pt.x),signf(pt.z),centre,signf(dz),signf(dy)]]=true
		for side in [-1,1]:
			for end in [-1,1]:
				assert(_paint_at(shell.mesh,side,end*10.68,3.044,1.555,car.CREAM))
				assert(_paint_at(shell.mesh,side,end*10.18,2.004,1.555,car.CREAM))
				assert(_paint_at(shell.mesh,side,end*10.49,2.57,1.5564,car.CREAM))
				assert(_paint_at(shell.mesh,side,end*10.21,1.94,1.5564,car.CYAN))
				for sample in [Vector2(10.80,3.085),Vector2(11.349,3.044),Vector2(10.68,2.043)]:
					assert(_paint_at(shell.mesh,side,end*sample.x,sample.y,1.555,car.CYAN))
				var leaf: MeshInstance3D = car.leaves[Vector2i(side,end)].get_node("LOD%d"%level)
				for offset in [-.303,.013,.303]:
					assert(_paint_at(leaf.mesh,side,-end*.421+offset,3.114,.036,car.CYAN))
				assert(_paint_at(leaf.mesh,side,-end*.421+.017,3.134,.036,car.CREAM))
		assert(corners.size()==32,"Every corner of all eight narrow windows needs a continuous rim")
		assert(vents.size()==2 and treads.size()==4,str([vents,treads]))
		assert(car.CYAN in palette and car.CREAM in palette and car.GREEN not in palette,str(palette))
		assert(car.COWL not in palette)
	var proof := preload("res://src/train/body_info.gd").DEFAULT.duplicate()
	for enabled in [false,true]:
		proof.technical_proof = enabled
		car.set_body_info({"number":"110805","order":6},proof)
		var marks: Node = car.get_node("Markings")
		assert(marks.find_children("Warning*","",false,false).is_empty())
		for key in ["Proof","InspectionProof"]:
			assert(marks.find_children(key+"*","",false,false).size()==(2 if enabled else 0))
		assert(marks.find_children("Emblem*","",false,false).size()==2)
	print("PASS end markings with and without technical proof")
	tv.sync_to_track(path.length*.45)
	tv.sync_to_track(path.length*.45+.27)
	assert(tv._items[0].wheels.size()==4)
	for side: int in [-1,1]:
		car.set_doors(side,true)
		car.advance_doors(1.)
		for end: int in [-1,1]:
			assert(is_equal_approx(car.leaves[Vector2i(side,end)].rotation.y,side*end*1.558))
		car.set_doors(side,false)
		car.advance_doors(1.)
	car.set_sun_height(-.5)
	assert(car.night and not base_car.night)
	tv.free()
	print("PASS RZ25Z livery, twin AC without cowls, shared steps, doors, mixed consist and lamps")
	quit()

# Sample the actual panel skin, not a sticker above the reveal.
func _paint_at(mesh: Mesh, side: int, z: float, y: float, depth: float, tint: String) -> bool:
	var point := Vector2(z,y)
	for i in mesh.get_surface_count():
		if mesh.surface_get_material(i).albedo_color.to_html(false)!=tint: continue
		var arrays := mesh.surface_get_arrays(i)
		var pts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices = arrays[Mesh.ARRAY_INDEX]
		if indices==null: indices = range(pts.size())
		for k in range(0,indices.size(),3):
			var a := pts[indices[k]]
			var b := pts[indices[k+1]]
			var c := pts[indices[k+2]]
			if absf(a.x-side*depth)>.0001 or absf(b.x-a.x)>.0001 or absf(c.x-a.x)>.0001: continue
			if Geometry2D.point_is_inside_triangle(point,Vector2(a.z,a.y),Vector2(b.z,b.y),Vector2(c.z,c.y)): return true
	print("Missing panel sample ",[side,z,y,depth,tint])
	return false
