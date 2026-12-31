extends SceneTree
## Run with a real renderer. Check that entering the cab never replaces the route.
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var app = load("res://main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	assert(not app.has_method("_generate_scenery"))
	assert(not app.scenery.has_method("generate"))
	assert(not app.has_method("_rebuild_world_from_route_doc"))
	assert(not app.has_method("_build_quick_world"))
	for id in ["xihe","blank","xihe"]:
		if id != app.current_route_id:
			app._apply_route_choice(id,JHCatalog.route_by_id(id).seed)
		var base = app.terrain
		var rail = app.track_nodes.root
		app.home.open_home()
		app.home.enter_driving()
		for n in 6: await RenderingServer.frame_post_draw
		assert(app.current_route_id == id and not app.home.is_open())
		assert(app.terrain == base and app.track_nodes.root == rail and base.tiles.frozen)
		assert(app.grass._baked_maps and app.field.version == app.field._baked_version)
		print("PASS ",id," ",app.field.footprint.bounds," far=",app.cam_rig.cam.far," fog=",app.weather.env.fog_depth_begin,"..",app.weather.env.fog_depth_end)
	var route = preload("res://src/core/mobile_route.gd").new()
	assert(not route.read_route(-9999))
	print("PASS unprepared route refused")
	quit()
