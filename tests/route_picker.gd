extends SceneTree

class FlatField extends TerrainField:
	func height_at(_x: float, _z: float) -> float:
		return 0.0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var host := preload("res://src/main.gd").new()
	host.track = TrackPath.new()
	host.track.from_control_points([Vector2(0,60),Vector2.ZERO,Vector2(0,-60)],TrackPath.BASE_Y,true)
	host.vegetation_brush = VegetationBrush.new()
	var ui := JHRailRouteEditor.new()
	root.add_child(ui)
	ui.setup(host)
	ui.doc = JHRailRouteDoc.new()
	host.vegetation_brush.watch_document(ui.doc)
	ui.active_tab = "vehicles"
	ui._rebuild_panel()
	var list := ui.tree_picker.find_children("*","ItemList",true,false)[0] as ItemList
	print("catalog=",list.item_count," first=",ui._vehicle_id)
	assert(list.item_count > 0)
	list.select(0)
	list.item_selected.emit(0)
	assert(ui._vehicle_id == list.get_item_metadata(0).id)
	ui.finish_water_path([[0.0,0.0,0.0]])
	assert(host._static_cars.size() == 1)
	host.vegetation_brush.checkpoint()
	var start := Time.get_ticks_usec()
	ui._restore_stroke(false)
	assert(host._static_cars.is_empty())
	print("undo_us=",Time.get_ticks_usec()-start)
	ui._restore_stroke(true)
	assert(host._static_cars.size() == 1)
	ui._close_tree_picker()
	ui.active_tab = "railway"
	ui._track_picker("tunnel",[{"id":"auto","name":"auto"},{"id":"masonry","name":"stone"}])
	list = ui.tree_picker.find_children("*","ItemList",true,false)[0]
	list.select(1)
	list.item_selected.emit(1)
	assert(ui.doc.ground.portal_kind == "masonry")
	host.scenery = SceneryGenerator.new()
	host.add_child(host.scenery)
	host.field = FlatField.new()
	host.scenery.catalog["sample"] = {"_mesh":BoxMesh.new()}
	var rows := []
	for i in 100:
		rows.append({"id":"sample","x":float(i),"z":0.0,"bx":float(i),"bz":0.0,"rot":0.0,"height":0.0,"snap":false})
	ui.doc.scenery.placed = rows
	host.sync_props(ui.doc)
	host.vegetation_brush.checkpoint()
	var kept: Node3D = host._prop_groups[rows[42]][0]
	rows.remove_at(90)
	rows.remove_at(1)
	host.sync_props(ui.doc)
	host.vegetation_brush.checkpoint()
	assert(host.vegetation_brush._undo.back().scenery.size()==2)
	start = Time.get_ticks_usec()
	ui._restore_stroke(false)
	assert(rows.size()==100 and rows[42].x==42.0 and host._prop_groups[rows[42]][0]==kept)
	print("undo_us_100_props=",Time.get_ticks_usec()-start)
	ui._restore_stroke(true)
	assert(rows.size()==98 and host._prop_groups[rows[41]][0]==kept)
	rows[2].height = 1.5
	host.vegetation_brush.checkpoint()
	ui._restore_stroke(false)
	assert(rows[2].height==0.0 and host._prop_groups[rows[41]][0]==kept)
	print("picker_test_pass")
	host.vegetation_brush.free()
	host.free()
	ui.free()
	quit()
