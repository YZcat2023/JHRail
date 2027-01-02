extends SceneTree
## Run headless. Exercise the actual manager list, not just manifest parsing.
const PACK = preload("res://tools/rail_island/pack.gd")

func _initialize() -> void:
	call_deferred("run")

func verify_nose(scene:Node3D) -> void:
	# Count coincident corners across materials; a smooth triangle count
	# alone cannot detect a discontinuity at a paint or windscreen edge.
	var field := {}
	var pairs := 0
	for mi:MeshInstance3D in scene.find_children("*","MeshInstance3D",true,false):
		var mat := mi.mesh.surface_get_material(0)
		if mat.resource_name not in ["body","blue","teal","screenGlass","surround","lampLens","grille","seam"]: continue
		var arrays := mi.mesh.surface_get_arrays(0)
		var pos:PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var ns:PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in pos.size():
			var p := pos[i]
			if p.x<6.181 or p.y<.62: continue
			if field.has(p):
				assert(ns[i].dot(field[p])>.99999,str(p))
				pairs += 1
			field[p] = ns[i]
	assert(pairs>200)
	print("China Star matching nose normals=",pairs)

func verify_star_end(scene: Node3D) -> void:
	# Test the packed model in body coordinates. An oblique photo shifts
	# protruding parts sideways, so compare mounting planes and axes instead.
	var frame := (scene.find_child("RearGangwayRubber",true,false) as MeshInstance3D).get_aabb()
	var opening := (scene.find_child("RearEndEquipmentFace",true,false) as MeshInstance3D).get_aabb()
	assert(absf(frame.get_center().z)<.001 and absf(opening.get_center().z)<.001)
	assert(absf(frame.position.y-opening.end.y)<.001 and frame.end.y>3.2)
	var fittings := scene.find_child("RearEndRing",true,false) as MeshInstance3D
	var tip := AABB()
	var found := false
	for p in fittings.mesh.get_faces():
		if p.x > frame.position.x: continue
		tip = tip.expand(p) if found else AABB(p,Vector3.ZERO)
		found = true
	assert(found and absf(tip.get_center().z)<.001)
	assert(tip.end.y<frame.position.y and tip.position.y>opening.position.y)
	var plugs := scene.find_child("RearEndSocket",true,false) as MeshInstance3D
	var seats := {}
	for p in plugs.mesh.get_faces():
		assert(p.y>1.38)
		var side := "left" if p.z<0 else ("inner" if p.z<1.04 else "outer")
		seats[side] = seats[side].expand(p) if seats.has(side) else AABB(p,Vector3.ZERO)
	assert(seats.size()==3 and absf(seats.left.end.y-seats.outer.end.y)<.001)
	assert(seats.outer.end.y>seats.inner.end.y+.1)
	print("China Star rear: centred coupler, clear sill and staggered plugs")

func verify_shading(scene:Node3D) -> int:
	var smooth := 0
	for mi:MeshInstance3D in scene.find_children("*","MeshInstance3D",true,false):
		var mesh := mi.mesh
		for s in mesh.get_surface_count():
			var arrays := mesh.surface_get_arrays(s)
			var normals:PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var idx:PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if idx.is_empty(): idx = PackedInt32Array(range(normals.size()))
			for i in range(0,idx.size(),3):
				var a := normals[idx[i]]
				var b := normals[idx[i+1]]
				var c := normals[idx[i+2]]
				assert(a.is_normalized() and b.is_normalized() and c.is_normalized())
				if a.distance_to(b)>.001 or a.distance_to(c)>.001: smooth += 1
	return smooth

func run() -> void:
	var ui := JHRailPluginManagerWindow.new()
	ui.visible = false
	root.add_child(ui)
	ui.setup(null,null)
	var route := TrackPath.new()
	route.from_control_points([Vector2.ZERO,Vector2(400,0),Vector2(810,170),Vector2(1020,450)],TrackPath.BASE_Y,true)
	var checked := 0
	for key:String in PACK.CARS:
		var id := key.replace("-","_").trim_suffix("_wagon")
		var rows := ui.filtered_entries.filter(func(e): return e.get("vehicle_id","")==id)
		assert(rows.size()==1,id)
		var row:Dictionary = rows[0]
		assert(row.enabled and row.vehicle_items.size()==1 and row.vehicle_items[0].id==id)
		assert(ui._vehicle_thumb(row,row.vehicle_items[0])!=null)
		assert(row.name==PACK.CARS[key][0])
		var spec := VehicleRegistry.build(id)
		assert(spec and not spec.used_fallback and spec.model_path==PACK.DIR+id+"/lod0.scn")
		var train := Consist.new().add(spec)
		var view := TrailerVisual.new()
		root.add_child(view)
		view.setup(route,train,true)
		var item:Dictionary = view._items[0]
		var trucks := 4 if id=="hxd2" else 2
		var expected := trucks*(3 if id in PACK.THREE_AXLE else 2)
		assert(item.bogies.size()==trucks and item.wheels.size()==expected)
		view.sync_to_track(500.)
		view.sync_to_track(501.)
		assert(absf(item.bogies[0].node.rotation.y)>.00001)
		for w in item.wheels:
			assert(absf(w.node.rotation.y+1./w.radius)<.0001)
		view.sync_to_track(501.)
		assert(absf(item.wheels[0].node.rotation.y+1./item.wheels[0].radius)<.0001)
		view.sync_to_track(500.)
		assert(absf(item.wheels[0].node.rotation.y)<.0001)
		var scene:Node3D = item.node
		if spec.kind=="powered":
			var lead := item.node as TrainNode
			assert(lead.model_loaded and lead.model_info.dropped==0)
			assert(lead._bogie_pivots.size()==trucks and lead._wheel_rolls.size()==expected)
			lead._render_s = 1.
			lead._update_wheel_roll()
			for w in lead._wheel_rolls:
				assert(absf(w.radius-item.wheels[0].radius)<.005)
				assert(absf(w.node.rotation.z+1./w.radius)<.0001)
			scene = lead.loco_model
			if id=="china_star":
				verify_nose(scene)
				verify_star_end(scene)
				assert(scene.find_children("light_l_*","Node3D",true,false).size()==2)
				assert(scene.find_children("light_m_*","Node3D",true,false).size()==2)
				var lens := scene.find_child("lampLens",true,false) as MeshInstance3D
				var glass := lens.mesh.surface_get_material(0) as StandardMaterial3D
				print("Cover mode=",glass.transparency," alpha=",glass.albedo_color.a)
				assert(glass.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA,BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS])
				assert(glass.albedo_color.a>0.0 and glass.albedo_color.a<.5)
			# A remote TrainNode does not parent its driving-only cab lamp.
			if not lead.cab_lamp.get_parent(): lead.cab_lamp.free()
		for player:AnimationPlayer in scene.find_children("*","AnimationPlayer",true,false):
			for clip in player.get_animation_list():
				var anim := player.get_animation(clip)
				for i in anim.get_track_count():
					assert(player.get_node(player.root_node).has_node(NodePath(anim.track_get_path(i).get_concatenated_names())))
		var smooth := verify_shading(scene)
		assert(smooth>1000)
		print("LIST OK ",id," ",row.name," axles=",expected," smooth=",smooth)
		view.free()
		checked += 1
	ui.free()
	print("PASS ",checked)
	quit()
