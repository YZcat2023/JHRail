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
	ui.board_store = "user://editor/body_info_test_%d.json"%Time.get_ticks_usec()
	assert(Info.last_board(ui.board_store).origin=="北京")
	ui.open(host,chosen,cars[1],2,Yard.numbers(cars,1),func(data):
		cars[1] = data
		Info.propagate(cars,[0,1],data.formation))
	assert(ui.preview.texture!=null)
	var original_texture := ui.preview.texture
	ui._refresh()
	assert(ui.preview.texture==original_texture)
	ui.inputs.mode.selected = 1
	assert(ui.inputs.bureau is LineEdit)
	ui.inputs.bureau.text = " 呼局包段 "
	ui.inputs.mount.selected = 1
	ui.inputs.number.text = "03-211"
	ui._save()
	assert(not ui.message.text.is_empty() and cars[0].formation.bureau=="京局京段")
	ui.inputs.number.text = "030211"
	ui.tabs.current_tab = 1
	await process_frame
	await process_frame
	assert(ui.inputs.paper_color is ColorPickerButton and ui.inputs.band_color is ColorPickerButton)
	assert(ui.inputs.paper_color.get_global_rect().end.y<=ui.tabs.get_global_rect().end.y)
	ui._reset_color("paper_color","#fff1ce")
	ui.inputs.band.selected = 1
	ui.inputs.band.item_selected.emit(1)
	assert(not ui.shared.has("band_color") and ui.shared.paper_color=="#fff1ce")
	assert(Info.Express.svg(ui.shared).contains(Info.Express.COLORS[1]))
	var invalid := ui.shared.duplicate()
	invalid.band_color = "#abcdef\"/>"
	assert(Info.Express.svg(invalid).is_empty())
	ui.inputs.layout_id.selected = 2
	ui._layout_changed(2)
	ui.preview.start_edit(ui.preview._rect(Rect2(469,0,140,105)).get_center())
	assert(ui.preview.active=="origin" and ui.preview.piece==1)
	ui.preview.edit.text_changed.emit("广州")
	ui.preview.finish()
	assert(ui.inputs.origin.text=="北京;广州" and ui.inputs.origin_en.text=="BEIJING;GUANGZHOU")
	ui.preview.start_edit(ui.preview._rect(Rect2(659,0,140,105)).get_center())
	ui.preview.edit.text_changed.emit("南京")
	ui.preview.finish()
	ui._refresh()
	assert(ui.message.text=="" and ui.inputs.dest.text=="上海;南京")
	ui.inputs.layout_id.selected = 0
	ui.inputs.dest.text = "上海"
	ui.inputs.dest.text_changed.emit("上海")
	ui._layout_changed(0)
	ui.preview.start_edit(ui.preview._rect(Rect2(0,0,300,105)).get_center())
	assert(ui.preview.active=="origin" and ui.preview.edit.visible)
	ui.preview.edit.text = "杭州"
	ui.preview.edit.text_changed.emit("杭州")
	ui.preview.finish()
	ui._save()
	assert(cars[0].formation.bureau=="呼局包段" and cars[1].formation==cars[0].formation)
	assert(cars[0].body.number==first and cars[1].body.number=="030211")
	assert(cars[0].formation.origin_en=="HANGZHOU")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var a := Info.garage_identity(chosen,rng,ui.board_store)
	var b := Info.garage_identity(chosen,rng,ui.board_store)
	assert(a.body.number!=b.body.number and b.formation.origin=="杭州" and b.formation.mount=="flat")
	assert(b.formation.bureau==Info.DEFAULT.bureau)
	for config in [b.formation,cars[0].formation,cars[1].formation]:
		assert(Info.Express.service_board(config,"red_blue").band==1 and config.paper_color=="#fff1ce")
		var art := Info.Express.svg(config)
		assert(art.contains("#fff1ce") and art.contains("#cd2430"))
	print("PASS direct typing, multi-stop, custom colors, saved garage and consist")
	var gallery := preload("res://src/ui/garage_view.gd").new()
	gallery.board_store = ui.board_store
	gallery._serial_rng.seed = 42
	var seen := gallery._preview_spec(chosen)
	assert(seen.raw.formation.origin=="杭州" and seen==gallery._preview_spec(chosen))
	assert(not chosen.raw.has("body"))
	gallery._visit.clear()
	assert(gallery._preview_spec(chosen).raw.body.number!=seen.raw.body.number)
	gallery.hall.free()
	gallery.camera.free()
	gallery.viewport.free()
	gallery.rig.free()
	gallery.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ui.board_store))
	await process_frame
	var doc := JHRailRouteDoc.new()
	doc.scenery.vehicles = cars
	var saved := JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
	var reloaded: Array = saved.scenery.vehicles
	Yard.reconcile(track,reloaded)
	assert(reloaded[1].formation.paper_color=="#fff1ce" and reloaded[0].formation.band==1)
	assert(reloaded[0].formation.bureau=="呼局包段")
	assert(reloaded[0].body.order==1 and reloaded[1].body.order==2)
	assert(reloaded[0].body.number==first and reloaded[1].body.number=="030211")
	var packed := Yard.pack(reloaded,Yard.groups(track,reloaded)[0])
	var copy: Array = Yard.place(track,cars,packed,track.length*.8).cars
	assert(copy[0].body.number!=first and copy[1].body.number=="030211")
	for end in [1,-1]:
		var at: float = cars[0 if end==1 else 1].rail_s + end*26
		var added := Yard.place(track,cars,[request],at)
		assert(added.joined and added.cars[0].formation==cars[0].formation)
		var linked := cars.duplicate(true)
		linked.append_array(added.cars)
		Yard.reconcile(track,linked)
		var positions := []
		for item in Yard.groups(track,linked)[0]: positions.append(linked[item.i].body.order)
		assert(positions==[1,2,3])
		assert(linked[0].body.number==first and linked[1].body.number=="030211")
	var app = load("res://src/main.gd").new()
	app.track = track
	app.sync_static_vehicles(saved)
	assert(app._static_cars.size()==2 and app._yard_sets[0].collectable)
	var tail: Node3D = app._static_cars.values()[1].get_child(0).get_child(0)
	assert(tail.has_node("TailSignal") and not tail.has_node("TailSignal/EndGuard"))
	assert(not app._static_cars.values()[0].get_child(0).get_child(0).has_node("TailSignal"))
	reloaded[1].reverse = true
	app.sync_static_vehicles(saved)
	tail = app._static_cars.values()[1].get_child(0).get_child(0)
	var signal_node: Node3D = tail.get_node("TailSignal")
	assert(signal_node.position.z<0 and signal_node.basis.z.z<0)
	assert((app._static_cars.values()[1].basis * signal_node.basis.z).dot(track.sample_transform(reloaded[1].rail_s).basis.z)>.99)
	for instance in app._static_cars.values():
		assert(not instance.get_child(0).get_child(0).has_node("Markings/BoardFrame"))
	Info.propagate(reloaded,[0,1],Info.DEFAULT)
	app.sync_static_vehicles(saved)
	assert(is_instance_valid(tail) and tail==app._static_cars.values()[1].get_child(0).get_child(0))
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
	assert(runtime.vehicles[0].raw.body.order==1 and runtime.vehicles[1].raw.body.order==2 and other.raw.body.order==3)
	var split := Consist.new().add(other)
	assert(split.formation==runtime.formation)
	var stage := Node3D.new()
	var bounds := Views.build_meshes(other,stage,true)
	assert(bounds.has_surface())
	var car := stage.get_child(0)
	assert(car.get_node("Markings").find_children("CarNumber*","",false,false).size()==4)
	var texture: Texture2D = car.get_node("Markings/DirectionBoard").mesh.material.albedo_texture
	var pixels := texture.get_image()
	assert(pixels.get_pixel(4,4).to_html(false)=="fff1ce")
	assert(pixels.get_pixel(4,pixels.get_height()-4).to_html(false)=="cd2430")
	assert(not car.has_node("Markings/BoardFrame"))
	var flat: float = car.get_node("Markings/DirectionBoard").position.x
	var original_number := car.get_node("Markings/CarNumber")
	var changed := other.raw.formation.duplicate(true) as Dictionary
	changed.mount = "raised"
	car.set_body_info(other.raw.body,changed)
	assert(car.get_node("Markings/CarNumber")==original_number)
	var original_board := car.get_node("Markings/DirectionBoard")
	var renumbered: Dictionary = other.raw.body.duplicate(true)
	renumbered.number = "030212" if renumbered.number!="030212" else "030213"
	car.set_body_info(renumbered,changed)
	assert(car.get_node("Markings/DirectionBoard")==original_board)
	assert(not is_instance_valid(original_number))
	print("PASS independent direction board and number updates")
	car.set_body_info(other.raw.body,Info.DEFAULT)
	assert(car.has_node("Markings/BoardFrame"))
	assert(is_equal_approx(absf(car.get_node("Markings/DirectionBoard").position.x)-absf(flat),.008))
	var plate := car.get_node("Markings/DirectionBoard") as MeshInstance3D
	assert(is_equal_approx(plate.position.y+plate.mesh.size.y*.5,2.03-.040))
	assert(is_equal_approx(car.get_node("Markings/Speed").position.y,1.065))
	assert(absf(car.get_node("Markings/Emblem").position.z)>12.75)
	for bureau in Info.BUREAUS:
		var cfg := Info.DEFAULT.duplicate()
		cfg.bureau = bureau
		cfg.technical_proof = true
		car.set_body_info(other.raw.body,cfg)
		assert(car.has_node("Markings/InspectionProof"))
		var warnings := car.get_node("Markings").find_children("Warning*","",false,false)
		assert(warnings.size()==2)
		for stencil in warnings:
			assert(absf(stencil.position.z)>12.75 and stencil.position.y<1.7)
		assert(not car.has_node("Markings/HighVoltage"))
		assert(car.get_node("Markings").find_children("EndIndex*","",false,false).size()==4)
	for mark in car.get_node("Markings").find_children("Speed*","",false,false):
		assert(is_equal_approx(absf(mark.position.z),absf(car.get_node("bogey_A").position.z)))
	stage.free()
	var tv := TrailerVisual.new()
	root.add_child(tv)
	tv.setup(track,runtime,true)
	assert(not tv.get_vehicle_node(0).has_node("TailSignal"))
	assert(not tv.get_vehicle_node(1).has_node("TailSignal"))
	assert(tv.get_vehicle_node(2).has_node("TailSignal"))
	tv.retain_prefix(Consist.new().add(runtime.vehicles[0]).add(runtime.vehicles[1]))
	assert(tv.get_vehicle_node(1).has_node("TailSignal"))
	tv.setup(track,runtime,true)
	assert(not tv.get_vehicle_node(1).has_node("TailSignal") and tv.get_vehicle_node(2).has_node("TailSignal"))
	tv.free()
	print("PASS tail signal, reversed yard, cut, rejoin and speed alignment")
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
