extends SceneTree
const Info = preload("res://src/train/body_info.gd")
const BodyPanel = preload("res://src/editor/body_info_panel.gd")

func _initialize(): call_deferred("_check")

func _check_levels(host: Control) -> void:
	var ui := BodyPanel.new()
	var spec := VehicleRegistry.build("yz25t")
	var saved := []
	ui.board_store = "user://editor/levels_%d.json"%Time.get_ticks_usec()
	ui.open(host,spec,{"id":spec.id,"formation":{"left":"直","right":"普客","service_level":"普客"}},1,{},func(v):saved.append(v))
	assert([ui.inputs.left.text,ui.inputs.right.text]==["普","客"])
	var band: OptionButton = ui.inputs.band
	assert(band.item_count==4)
	for i in 4: assert(band.get_item_text(i)==["蓝色","红色","湖蓝","绿色"][i])
	var marks := {"特快":["特","快"],"快速":["快","速"],"临时旅客列车":["临","客"],
		"普快":["普","快"],"普客":["普","客"],"通勤列车":["通","勤"],"直达特快":["直达","特快"]}
	var menu: OptionButton = ui.inputs.service_level
	assert(menu.item_count==marks.size())
	for level in marks:
		var index := Info.Express.SERVICE_LEVELS.find(level)
		menu.select(index)
		menu.item_selected.emit(index)
		assert(ui.message.text.is_empty(),ui.message.text)
		assert([ui.inputs.left.text,ui.inputs.right.text]==marks[level])
		assert([ui.rendered_board.left,ui.rendered_board.right]==marks[level])
		assert(band.selected==Info.Express.SERVICE_TO_BAND[level])
		assert(ui.inputs.band_color.color.to_html(false)==Info.Express.COLORS[band.selected].substr(1))
		assert(ui.preview.texture.get_image().get_pixel(4,167).to_html(false)==Info.Express.COLORS[band.selected].substr(1))
	band.select(2)
	band.item_selected.emit(2)
	assert([ui.rendered_board.left,ui.rendered_board.right]==["直达","特快"])
	ui._save()
	assert(saved.size()==1 and saved[0].formation.service_level=="直达特快")
	var recent := Info.last_board(ui.board_store)
	assert(recent.service_level=="直达特快" and recent.band==2)
	assert([recent.left,recent.right]==["直达","特快"])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ui.board_store))
	print("PASS seven service marks, four independent band labels, saved level and colour")

func _check_stacked(host: Control) -> void:
	var spec := VehicleRegistry.build("yz25g")
	var ui := BodyPanel.new()
	var saved := []
	ui.board_store = "user://editor/stack_test_%d.json"%Time.get_ticks_usec()
	ui.open(host,spec,{"id":"yz25g"},3,{},func(v):saved.append(v))
	ui.tabs.current_tab = 1
	await process_frame
	await process_frame
	ui.inputs.layout_id.selected = Info.Express.STACKED
	ui._layout_changed(Info.Express.STACKED)
	assert(ui.inputs.relay.button_pressed)
	for slot in [[100,25,"东胜西"],[100,95,"呼和浩特东"],[640,51,"北京西"],[640,132,"BEI JING XI"],[360,138,"K573/4"],[440,138,"K617/8"],[340,20,"快"],[460,20,"速"]]:
		ui.preview.start_edit(ui.preview._rect(Rect2(slot[0],slot[1],1,1)).get_center())
		assert(not ui.preview.active.is_empty(),str([slot,ui.preview.size,ui.shared.layout_id]))
		ui.preview.edit.text_changed.emit(slot[2])
		ui.preview.finish()
		ui._refresh()
	assert(ui.shared.origin=="东胜西;呼和浩特东" and ui.shared.origin_en=="DONGSHENGXI;HUHEHAOTEDONG")
	assert(ui.shared.dest_en=="BEI JING XI" and ui.shared.next=="K617/8")
	assert(ui.message.text.is_empty(),ui.message.text)
	ui._swap()
	assert(ui.shared.dest=="东胜西;呼和浩特东" and ui.message.text.is_empty())
	ui._swap()
	ui.inputs.order.value = 5
	ui.inputs.weathering.value = 22
	ui.inputs.lighting.button_pressed = false
	ui.inputs.bureau.text = "呼局包段"
	ui.inputs.bureau.text_changed.emit("呼局包段")
	ui.inputs.date0.text = "26.13"
	ui._save()
	assert(saved.is_empty() and not ui.message.text.is_empty())
	ui.inputs.date0.text = "26.08"
	ui.inputs.site0.text = "包头"
	ui.inputs.site1.text = "唐厂"
	ui._save()
	assert(saved.size()==1)
	var f: Dictionary = saved[0].formation
	assert(f.bureau=="呼局包段" and f.inspection.places==["包头","唐厂"] and f.inspection.dates[0]=="26.08")
	assert(f.first_order==5 and f.technical_proof and not f.has("weathering"))
	assert(is_equal_approx(saved[0].body.weathering,.22) and not saved[0].body.lighting)
	assert(not saved[0].body.has("technical_proof"))
	var reloaded := Info.last_board(ui.board_store)
	assert(reloaded.layout_id==4 and reloaded.origin==f.origin and not reloaded.has("inspection"))
	assert(reloaded.mark_explicit and [reloaded.left,reloaded.right]==["快","速"])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ui.board_store))
	var car=load(spec.model_path).instantiate()
	car.set_body_info(saved[0].body,f)
	var image: Image=car.get_node("Markings/DirectionBoard").mesh.material.albedo_texture.get_image()
	assert(image.get_pixel(4,110).to_html(false)=="cd2430" and image.get_pixel(4,260).to_html(false)=="cd2430")
	assert(image.get_pixel(1596,110).to_html(false)=="fffcf3")
	assert(car.get_node("Markings/InspectionProof").mesh.material.albedo_texture.get_image().get_used_rect().size.y>500)
	car.set_sun_height(-1.)
	assert(not car.night)
	car.free()
	print("PASS stacked sign, direct editing, custom bureau and maintenance, independent light and weathering")

func _check():
	var host := Control.new()
	root.add_child(host)
	host.size=Vector2(640,360)
	_check_levels(host)
	await _check_stacked(host)
	var source := Info.DEFAULT.duplicate()
	var shared := source.duplicate()
	# Unrestricted coaches use the green 普客 band, not the blue 特快 preset.
	for pair in [["yz22",3],["yz25b",3],["yz25g",1],["yz25k",0],["yz25t",3],["rz25z",3]]:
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
		var sills := {"yz25k":2.03,"yz25g":2.03,"yz25t":2.0785,"yz25b":1.9975,"rz25z":2.0415}
		for mount in ["flat","raised"]:
			var cfg := shared.duplicate()
			cfg.mount = mount
			car.set_body_info({"number":"310005","order":6},cfg)
			var marks: Node = car.get_node("Markings")
			var signs := marks.find_children("DirectionBoard*","MeshInstance3D",false,false)
			var frames := marks.find_children("BoardFrame*","MeshInstance3D",false,false)
			assert(signs.size()==2 and frames.size()==(2 if mount=="raised" else 0))
			for i in signs.size():
				var sign_node := signs[i] as MeshInstance3D
				var pos := sign_node.position
				assert(sign_node.basis.z.x*signf(pos.x)>.99)
				assert(pos.y+sign_node.mesh.size.y*.5<=float(sills[spec.id])-.0399)
				if mount=="flat":
					assert(is_equal_approx(absf(pos.x),1.557))
					continue
				var frame := frames[i] as MeshInstance3D
				var half: float = frame.mesh.size.z*.5
				assert(half<=.005 and is_equal_approx(absf(frame.position.x)-half,1.555))
				assert(is_equal_approx(absf(pos.x-frame.position.x)-half,.001))
				assert(is_equal_approx(frame.position.y,pos.y))
				assert(pos.y+frame.mesh.size.y*.5<=float(sills[spec.id])-.0359)
		for choice in [0,1,3]:
			var data:=shared.duplicate()
			if choice!=0:
				data.band=choice
				data.band_explicit=true
			if choice==3:data.band_color="#2d7d46"
			var expected := Info.Express.service_board(data,policy)
			car.set_body_info({"number":"310005","order":6},data)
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
