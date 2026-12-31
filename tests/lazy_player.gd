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
	world.current_route_doc.scenery.vehicles = [{"id":"ss1_0809","rail_s":150.0,"x":pos.x,"z":pos.z,"reverse":false}]
	world._enter_editor_mode()
	assert(world._static_cars.size() == 1 and world._static_cars.values()[0].visible)
	world._on_editor_closed()
	world.home.enter_driving()
	await process_frame
	assert(world.train_node.vehicle_count() == 1 and world._static_cars.is_empty())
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
