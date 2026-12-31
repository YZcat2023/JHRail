extends SceneTree
const Yard = preload("res://src/editor/vehicle_placement.gd")
const PanelUI = preload("res://src/editor/body_info_panel.gd")
const Info = Yard.Info
const Views = preload("res://src/train/vehicle_side_views.gd")

func _initialize():
	call_deferred("run")

func run():
	assert(load("res://src/main.gd").can_instantiate())
	var track := TrackPath.new()
	track.from_control_points([Vector2.ZERO,Vector2(500,0),Vector2(1000,0)],TrackPath.BASE_Y,true)
	var request := {"id":"yz25k","reverse":false}
	var cars: Array = Yard.place(track,[],[request,request],track.length*.5).cars
	var first: String = cars[0].body.number
	assert(first != cars[1].body.number)
	var host := Control.new()
	root.add_child(host)
	host.size = Vector2(640,360)
	var chosen := VehicleRegistry.build("yz25k")
	var ui := PanelUI.new()
	ui.open(host,chosen,cars[1],2,Yard.numbers(cars,1),func(data):
		cars[1] = data
		Info.propagate(cars,[0,1],data.formation))
	assert(ui.preview.texture!=null)
	ui.inputs.mode.selected = 1
	ui.inputs.bureau.selected = 2
	ui.inputs.mount.selected = 1
	ui.inputs.number.text = "03-211"
	ui._save()
	assert(not ui.message.text.is_empty() and cars[0].formation.bureau=="京局京段")
	ui.inputs.number.text = "030211"
	ui.inputs.origin.text = "杭州"
	ui.inputs.origin.text_changed.emit("杭州")
	ui._save()
	assert(cars[0].formation.bureau=="上局浦段" and cars[1].formation==cars[0].formation)
	assert(cars[0].body.number==first and cars[1].body.number=="030211")
	assert(cars[0].formation.origin_en=="HANGZHOU")
	await process_frame
	var doc := JHRailRouteDoc.new()
	doc.scenery.vehicles = cars
	var saved := JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
	var reloaded: Array = saved.scenery.vehicles
	Yard.reconcile(track,reloaded)
	assert(reloaded[0].body.number==first and reloaded[1].body.number=="030211")
	var packed := Yard.pack(reloaded,Yard.groups(track,reloaded)[0])
	var copy: Array = Yard.place(track,cars,packed,track.length*.8).cars
	assert(copy[0].body.number!=first and copy[1].body.number=="030211")
	for end in [1,-1]:
		var at: float = cars[0 if end==1 else 1].rail_s + end*26
		var added := Yard.place(track,cars,[request],at)
		assert(added.joined and added.cars[0].formation==cars[0].formation)
	var app = load("res://src/main.gd").new()
	app.track = track
	app.sync_static_vehicles(saved)
	assert(app._static_cars.size()==2 and app._yard_sets[0].collectable)
	for instance in app._static_cars.values():
		assert(not instance.get_child(0).get_child(0).has_node("Markings/BoardFrame"))
	Info.propagate(reloaded,[0,1],Info.DEFAULT)
	app.sync_static_vehicles(saved)
	for instance in app._static_cars.values():
		assert(instance.get_child(0).get_child(0).has_node("Markings/BoardFrame"))
	Info.propagate(reloaded,[0,1],cars[0].formation)
	app.free()
	var runtime := Consist.new()
	for item in reloaded:
		var spec := VehicleRegistry.build(item.id)
		Info.bind_spec(spec,item)
		runtime.add(spec)
	var other := VehicleRegistry.build("yz25k")
	other.raw.formation = Info.DEFAULT.duplicate()
	runtime.add(other)
	assert(other.raw.formation==runtime.formation and runtime.formation.mount=="flat")
	var split := Consist.new().add(other)
	assert(split.formation==runtime.formation)
	var stage := Node3D.new()
	var bounds := Views.build_meshes(other,stage,true)
	assert(bounds.has_surface())
	var car := stage.get_child(0)
	assert(car.get_node("Markings").find_children("CarNumber*","",false,false).size()==4)
	assert(not car.has_node("Markings/BoardFrame"))
	var flat: float = car.get_node("Markings/DirectionBoard").position.x
	car.set_body_info(other.raw.body,Info.DEFAULT)
	assert(car.has_node("Markings/BoardFrame"))
	assert(absf(car.get_node("Markings/DirectionBoard").position.x)>absf(flat)+.03)
	for bureau in Info.BUREAUS:
		var cfg := Info.DEFAULT.duplicate()
		cfg.bureau = bureau
		other.raw.body.technical_proof = true
		car.set_body_info(other.raw.body,cfg)
		assert(car.has_node("Markings/InspectionProof"))
	stage.free()
	var count := 0
	for spec in VehicleRegistry.catalog():
		var panel := PanelUI.new()
		panel.open(host,spec,{"id":spec.id},1,{},func(_data):pass)
		assert(panel.inputs.has("number") and panel.inputs.has("bureau"))
		assert(panel.inputs.has("order")==bool(Info.rules(spec).get("order",false)))
		panel.free()
		count += 1
	print("PASS body info panels=",count," serial persistence, both couplers, propagation, SVG, mounts")
	host.free()
	quit()
