extends SceneTree
const Info = preload("res://src/train/body_info.gd")
const BodyPanel = preload("res://src/editor/body_info_panel.gd")

func _initialize(): call_deferred("_check")

func _check():
	var host := Control.new()
	root.add_child(host)
	host.size=Vector2(640,360)
	var source := Info.DEFAULT.duplicate()
	var shared := source.duplicate()
	for pair in [["yz22",3],["yz25b",3],["yz25g",1],["yz25k",0],["yz25t",0],["rz25z",0]]:
		var spec := VehicleRegistry.build(pair[0])
		var policy := str(Info.rules(spec).get("service_policy",""))
		var board := Info.Express.service_board(shared,policy)
		assert(board.band==pair[1],spec.id)
		var ui := BodyPanel.new()
		ui.open(host,spec,{"id":spec.id,"formation":shared},1,{},func(_value):pass)
		assert(ui.inputs.band.selected==pair[1],spec.id)
		assert(ui.preview.texture.get_image().get_pixel(4,167).to_html(false)==Info.Express.COLORS[pair[1]].substr(1))
		if spec.id=="yz25b": assert(ui.inputs.band.disabled and ui.inputs.band_color.disabled)
		if spec.id=="yz25k":
			assert(ui.inputs.band.is_item_disabled(3))
			ui.inputs.band.selected=1
			ui.inputs.band.item_selected.emit(1)
			assert(ui.shared.band==1 and ui.shared.band_explicit)
		if spec.id=="yz25t":
			ui._reset_color("band_color","#217957")
			ui._refresh()
			assert(ui.shared.band_color=="#217957")
			assert(ui.preview.texture.get_image().get_pixel(4,167).to_html(false)=="217957")
		if spec.id=="yz25g":
			ui.inputs.band.selected=0
			ui.inputs.band.item_selected.emit(0)
			assert(Info.Express.service_board(ui.shared,policy).band==0)
		ui.free()
		if not spec.raw.get("scene_trailer",false): continue
		var car=load(spec.model_path).instantiate()
		for choice in [0,1,3]:
			var data:=shared.duplicate()
			if choice!=0:
				data.band=choice
				data.band_explicit=true
			if choice==3:data.band_color="#2d7d46"
			var expected := Info.Express.service_board(data,policy)
			car.set_body_info({"number":"310005","order":6,"technical_proof":true},data)
			var board_mesh=car.get_node("Markings/DirectionBoard").mesh
			var image=board_mesh.material.albedo_texture.get_image()
			var actual=image.get_pixel(4,image.get_height()-4).to_html(false)
			assert(actual==str(expected.get("band_color",Info.Express.preset(expected))).substr(1))
			if spec.id=="yz25b": assert(actual=="2d7d46")
			if spec.id=="yz25k": assert(actual in ["083cae","cd2430"])
			if choice==0:print(spec.id," band ",actual)
		car.free()
	assert(shared==source)
	host.free()
	print("PASS board defaults, editor, both K grades, B lock and rendered pixels")
	quit()
