extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var doc := JHRailRouteDoc.from_dict({})
	assert(doc.bed_style == "standard" and doc.sleeper_style == "concrete")
	doc.reset_default_loop(55,12)
	var editor := JHRailRouteEditor.new()
	root.add_child(editor)
	editor.setup(null)
	editor.open("railway",doc)
	var bed: OptionButton
	var tie: OptionButton
	for picker: OptionButton in editor.find_children("*","OptionButton",true,false):
		if picker.item_count == 2:
			match picker.get_item_metadata(1):
				"aged": bed = picker
				"wood": tie = picker
	assert(bed != null and tie != null)
	var track := TrackPath.new()
	doc.build_track(track)
	for pair: Vector2i in [Vector2i(0,0),Vector2i(0,1),Vector2i(1,1),Vector2i(1,0)]:
		bed.item_selected.emit(pair.x)
		tie.item_selected.emit(pair.y)
		assert(editor._train_preview_dirty)
		var saved := JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
		assert(saved.bed_style == bed.get_item_metadata(pair.x))
		assert(saved.sleeper_style == tie.get_item_metadata(pair.y))
		var built := TrackBuilder.build(track,{"bed_style":saved.bed_style,
			"sleeper_style":saved.sleeper_style,"accessories":{"catenary":{"enabled":false}}})
		var mats: Dictionary = built.materials
		assert((mats.sleeper.albedo_texture != null) == (pair.y == 1))
		assert((mats.ballast.normal_scale > 1.0) == (pair.x == 1))
		var turnout := preload("res://src/core/turnout.gd").new()
		turnout.track_materials = mats
		root.add_child(turnout)
		var frame := turnout.get_child(0)
		assert(frame.get_node("RunningFaces").material_override == built.root.get_node("RailTop_L").material_override)
		assert(frame.get_node("Sleepers").material_override == built.root.get_node("Sleepers").material_override)
		print("OK ",saved.bed_style," + ",saved.sleeper_style)
		turnout.free()
		built.root.free()
	editor.free()
	quit()
