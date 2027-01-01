extends SceneTree
## Run headless. Exercise the actual manager list, not just manifest parsing.
const PACK = preload("res://tools/rail_island/pack.gd")

func _initialize() -> void:
	call_deferred("run")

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
		var expected := 6 if id=="df4" else 4
		assert(item.bogies.size()==2 and item.wheels.size()==expected)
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
			assert(lead._bogie_pivots.size()==2 and lead._wheel_rolls.size()==expected)
			lead._render_s = 1.
			lead._update_wheel_roll()
			for w in lead._wheel_rolls:
				assert(absf(w.radius-item.wheels[0].radius)<.005)
				assert(absf(w.node.rotation.z+1./w.radius)<.0001)
			scene = lead.loco_model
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
