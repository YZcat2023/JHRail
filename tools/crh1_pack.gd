extends SceneTree

const CAR = preload("res://plugins/vehicles/crh1/car.gd")
const ROOT := "res://plugins/vehicles/crh1/"

func _initialize() -> void:
	call_deferred("bake")

func branch(parent: Node3D, label: String, pos := Vector3.ZERO) -> Node3D:
	var node := Node3D.new()
	node.name = label
	node.position = pos
	parent.add_child(node)
	return node

func own(node: Node, top: Node) -> void:
	for child in node.get_children():
		child.owner = top
		own(child,top)

func bake() -> void:
	var dest := OS.get_cmdline_user_args()[0]
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(dest+"/cars.json"))
	var vehicles := {}
	for row in rows:
		var n := int(row.car)
		var id := "crh1_%d"%n
		var car := CAR.new()
		car.name = "CRH1_%02d"%n
		var parents := {}
		var pivot := {}
		for k in [1,2]:
			var key := "BOGIE%d"%k
			var base := Vector3(0,.4575,row.pivots[key])
			pivot[key] = base
			parents[key] = branch(car,"bogey_A" if k==1 else "bogey_B",base)
			for j in [1,2]:
				var name_w := "WHEELS%d%d"%[k,j]
				var center := Vector3(0,.4575,row.pivots[name_w])
				pivot[name_w] = center
				var axle := branch(parents[key],"Axle%d"%j,center-base)
				axle.rotation.z = PI*.5
				var wheel := branch(axle,"wheel_%d%d"%[k,j])
				wheel.set_meta("roll_radius",.4575)
				parents[name_w] = wheel
		var materials := {}
		for level in 3:
			var doc := GLTFDocument.new()
			var state := GLTFState.new()
			var path := dest+("/重建模型/" if level==0 else "/远近细节/")+"CRH1_%d_LOD%d.glb"%[n,level]
			if doc.append_from_file(path,state)!=OK:
				push_error("Invalid GLB: "+path)
				quit(1)
				return
			var scene := doc.generate_scene(state)
			var count := 0
			for mi: MeshInstance3D in scene.find_children("*","MeshInstance3D",true,false):
				var key := String(mi.name)
				if not parents.has(key): parents[key] = branch(car,key)
				var copy := MeshInstance3D.new()
				copy.name = "LOD%d"%level
				copy.mesh = mi.mesh
				count += int(copy.mesh.get_faces().size()/3)
				if key=="DoorL": car.set_meta("slide", -signf(copy.get_aabb().get_center().z))
				for i in copy.mesh.get_surface_count():
					var mat := copy.mesh.surface_get_material(i) as StandardMaterial3D
					assert(mat and not mat.normal_texture and not mat.emission_texture)
					assert((mat.albedo_texture!=null)==(mat.resource_name=="PilotSlots"))
					var tag := mat.resource_name
					if not tag.is_empty():
						if not materials.has(tag): materials[tag]=mat
						copy.mesh.surface_set_material(i,materials[tag])
				copy.visibility_range_begin = [0.,62.,165.][level]
				copy.visibility_range_end = [62.,165.,0.][level]
				parents[key].add_child(copy)
				if pivot.has(key):
					copy.position = -pivot[key]
					if key.begins_with("WHEELS"):
						copy.transform = Transform3D(Basis(Vector3.BACK,-PI*.5),Vector3.ZERO)*copy.transform
			scene.free()
			assert(count==int(row.triangles[level]))
		assert(car.has_node("DoorL") and car.has_node("DoorR"))
		for i in 7:
			var lamp := OmniLight3D.new()
			lamp.name = "Cabin%d"%i
			lamp.position = Vector3(0,3.27,(i-3)*3.42)
			lamp.omni_range = 3.25
			lamp.light_color = Color("fff2d7")
			lamp.light_energy = .68
			lamp.distance_fade_enabled = true
			lamp.distance_fade_begin = 55.
			lamp.distance_fade_length = 12.
			lamp.visible = false
			car.add_child(lamp)
		car.set_meta("half",float(row.length)*.5)
		car.set_meta("cab_end",-1 if n==1 else 1 if n==8 else 0)
		own(car,car)
		var packed := PackedScene.new()
		var file := ROOT+id+".scn"
		if packed.pack(car)!=OK or ResourceSaver.save(packed,file,ResourceSaver.FLAG_COMPRESS)!=OK:
			push_error("Cannot save "+file)
			quit(1)
			return
		car.free()
		var spec := {"role":"base","kind":"powered" if row.powered else "trailer","vehicle_class":"passenger",
			"display_name":"和谐号 CRH1 · %02d 车"%n,"model_name":"CRH1-%02d"%n,
			"cargo":"动车" if row.powered else "拖车","model_path":file,"scene_trailer":not row.powered or n in [1,8],
			"mass_t":58 if row.powered else 57,"length_m":row.length,"max_speed_kmh":200,"bogey":["bogey_A","bogey_B"]}
		if row.powered: spec.traction = {"type":"electric","power_kw":1060,"max_traction_kn":65}
		vehicles[id] = spec
		print("PACK ",id," ",row.triangles)
	var manifest := FileAccess.open(ROOT+"manifest.json",FileAccess.WRITE)
	manifest.store_string(JSON.stringify({"schema":"jhrail.vehicle/1","id":"crh1","vehicles":vehicles},"\t")+"\n")
	manifest.close()
	var manager := JHRailPluginManagerWindow.new()
	var found := false
	for entry in manager._collect_entries():
		if entry.dir==ROOT.trim_suffix("/"):
			print("MANAGER ",entry.name)
			found = entry.enabled
	manager.free()
	assert(found)
	var train := Consist.new()
	for id in vehicles:
		var spec := VehicleRegistry.build(id)
		assert(spec.id==id and not spec.used_fallback)
		var node = load(spec.model_path).instantiate()
		root.add_child(node)
		node.set_sun_height(-.1)
		assert(node.get_node("Cabin1").visible)
		node.set_sun_height(.1)
		assert(not node.get_node("Cabin1").visible)
		node.set_doors(-1,true)
		node._process(2.)
		assert(absf(node.get_node("DoorL").position.z)>1.3)
		assert(node.get_node("DoorR").position==Vector3.ZERO)
		for side in [-1,1]:
			var leaf = node.get_node("DoorL" if side<0 else "DoorR")
			assert(leaf.get_node("LOD0").get_aabb().get_center().x*side>1.)
			node.set_doors(side,true)
			node._process(2.)
			assert(leaf.position.x*side>.14 and absf(leaf.position.z)>1.3)
			node.set_doors(side,false)
			node._process(2.)
			assert(leaf.position.is_zero_approx())
		node.free()
		train.add(spec)
	var route := TrackPath.new()
	route.from_control_points([Vector2.ZERO,Vector2(400,0),Vector2(810,170),Vector2(1020,450)],TrackPath.BASE_Y,true)
	var preview := TrailerVisual.new()
	root.add_child(preview)
	preview.setup(route,train,true)
	preview.sync_to_track(500.)
	preview.sync_to_track(501.)
	assert(preview._items.size()==8)
	for item in preview._items:
		assert(item.bogies.size()==2 and item.wheels.size()==4)
		assert(absf(item.wheels[0].node.rotation.y)>1.)
	var steering := 0.
	for item in preview._items:
		for bogie in item.bogies:
			steering = maxf(steering,absf(bogie.node.rotation.y-bogie.rest_y))
	assert(steering>.0001)
	print("TURN peak yaw ",steering)
	preview.sync_to_track(501.)
	for item in preview._items:
		assert(absf(item.wheels[0].node.rotation.y+1./.4575)<.001)
	preview.sync_to_track(500.)
	for item in preview._items:
		assert(absf(item.wheels[0].node.rotation.y)<.001)
	for i in 8:
		var unit = preview.get_vehicle_node(i)
		var body = unit.loco_model if unit is TrainNode else unit
		assert(body.hoses.size()==(1 if i in [0,7] else 2))
		for hose in body.hoses.values():
			assert(hose.rods.size()==12)
			hose._process(.05)
		for level in 3:
			var shell := body.get_node("Shell/LOD%d"%level) as MeshInstance3D
			assert(shell.visibility_range_begin==[0,62,165][level])
			assert(shell.visibility_range_end==[62,165,0][level])
	preview.free()
	print("PASS CRH1 01-08")
	quit()
