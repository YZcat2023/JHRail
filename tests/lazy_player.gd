extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	root.size = Vector2i(640, 360)
	var world := preload("res://src/main.gd").new()
	root.add_child(world)
	await process_frame
	assert(world.train_node.vehicle_count() == 0 and world.train_node.model_root == null)
	print("LAZY startup parked=", world._static_cars.size())
	assert(not world.signal_system.signalling.train_occupied.has(1))
	var parked := world._static_cars.size()
	if parked > 0 and world.prepare_driving():
		await process_frame
		assert(world.train_node.vehicle_count() + world._static_cars.size() == parked)
		print("LAZY saved route driving=", world.train_node.vehicle_count(), " parked=", world._static_cars.size())
	world.current_route_doc = JHRailRouteDoc.new()
	var pos := world.track.sample_transform(150.0).origin
	var engine := {"id":" SS1_0809 ","rail_s":150.0,"x":pos.x,"z":pos.z,"reverse":false}
	var station := 150.0 + (VehicleRegistry.build("ss1_0809").length_m + VehicleRegistry.build("yz25k").length_m)*.5 + Consist.VEHICLE_GAP_M
	var front := world.track.sample_transform(station).origin
	var coach := {"id":"yz25k","rail_s":station,"x":front.x,"z":front.z,"reverse":false}
	world.current_route_doc.scenery.vehicles = [coach]
	world._enter_editor_mode()
	world._on_editor_closed()
	world.home.enter_driving()
	assert(world.home.is_open() and world.home.dock_meta.text.contains("只有拖车"))
	assert(world._static_cars.size()==1 and world.train_node.vehicle_count()==0)
	world.current_route_doc.scenery.vehicles = [engine,coach]
	world.home.enter_driving()
	assert(world.home.is_open() and world.home.dock_meta.text.contains("不在编组首位"))
	assert(world._static_cars.size()==2 and world.train_node.vehicle_count()==0)
	world.current_route_doc.scenery.vehicles = [dict_with_edge(engine)]
	assert(not world.prepare_driving() and world.driving_notice.contains("轨道不可用"))
	print("LAZY trailer only, engine behind, missing edge OK")
	world.current_route_doc.scenery.vehicles = [engine]
	world._enter_editor_mode()
	assert(world._static_cars.size() == 1 and world._static_cars.values()[0].visible)
	world._on_editor_closed()
	world.home.enter_driving()
	await process_frame
	assert(world.train_node.vehicle_count() == 1 and world._static_cars.is_empty())
	assert(world.driving_notice.is_empty())
	assert(is_equal_approx(world.train_sim.s, 150.0))
	print("LAZY takeover OK")
	world._enter_editor_mode()
	assert(world._static_cars.size() == 1 and world._static_cars.values()[0].visible)
	world.current_route_doc.scenery.vehicles.clear()
	world.sync_static_vehicles(world.current_route_doc)
	world._on_editor_closed()
	assert(world.train_node.vehicle_count() == 0)
	world.home.enter_driving()
	await process_frame
	assert(world.train_node.vehicle_count() == 1 and world._static_cars.is_empty())
	var player := world.train_node
	assert(world.prepare_driving() and world.train_node == player)
	print("LAZY empty and repeat OK")
	quit()

func dict_with_edge(engine: Dictionary) -> Dictionary:
	var parked := engine.duplicate(true)
	parked.rail_edge = "absent"
	return parked
