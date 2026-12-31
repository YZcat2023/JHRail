extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var field := TerrainField.new()
	var brush := {"kind":"flatten","base":4.0,"depth":0.0,"radius":10.0,"path":[[0,0,4.0]]}
	var up := {"kind":"raise","depth":2.0,"radius":10.0,"path":[[0,0,4.0]]}
	field.set_sculpt([up,brush])
	assert(is_equal_approx(field.sculpt_height(Vector2.ZERO,7.0),-3.0))
	assert(is_equal_approx(field.sculpt_height(Vector2.ONE,1.0),3.0))
	assert(is_zero_approx(field.sculpt_height(Vector2(11,0),1.0)))
	brush.box = true
	brush.path = [[-5,-5,0],[5,5,0]]
	field.set_sculpt([brush,up])
	assert(is_equal_approx(field.sculpt_height(Vector2.ZERO,7.0),-1.0))
	field.set_sculpt([])
	assert(is_zero_approx(field.sculpt_height(Vector2.ZERO,7.0)))
	print("PASS flatten")
	var visual := TrailerVisual.new()
	root.add_child(visual)
	var line := TrackPath.new()
	line.from_control_points([Vector2.ZERO,Vector2(120,0),Vector2(240,80),Vector2(310,200)],TrackPath.BASE_Y,true)
	visual.setup(line,Consist.single_ss1().add(PoweredVehicle.ss1_0809()))
	visual.sync_to_track(100.0)
	var second := visual.get_vehicle_node(1) as TrainNode
	assert(second != null and second.model_loaded and second.loco_model != null)
	print("PASS second locomotive")
	visual.free()
	quit()
