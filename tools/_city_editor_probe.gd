extends SceneTree
class Host extends RefCounted:
	var track: TrackPath
	var scenery: SceneryGenerator
	var grass = null
	var signal_system = null
	var current_route_id := "jinghu_2000"
func _init() -> void:
	_run.call_deferred()
func _run() -> void:
	var host := Host.new()
	host.track = TrackPath.new()
	host.track.generate(20261215)
	host.scenery = SceneryGenerator.new()
	var ed := JHRailRouteEditor.new()
	get_root().add_child(ed)
	ed.setup(host)
	ed.open("railway")
	ed._on_tab_pressed("city")
	await process_frame
	print("canvas=", ed.city_canvas, " size=", ed.city_canvas.size, " areas=", ed.doc.city["areas"].size(), " c.areas=", ed.city_canvas.areas.size())
	var wa: Vector2 = ed.city_canvas.world_to_local(Vector2(-60.0, -40.0))
	var wb: Vector2 = ed.city_canvas.world_to_local(Vector2(40.0, 50.0))
	var press := InputEventMouseButton.new(); press.button_index = MOUSE_BUTTON_LEFT; press.pressed = true; press.position = wa
	ed.city_canvas._gui_input(press)
	print("drag_new=", ed.city_canvas._drag_new, " selected_city=", ed.selected_city)
	var move := InputEventMouseMotion.new(); move.position = wb
	ed.city_canvas._gui_input(move)
	print("cur=", ed.city_canvas._drag_cur)
	var rel := InputEventMouseButton.new(); rel.button_index = MOUSE_BUTTON_LEFT; rel.pressed = false; rel.position = wb
	ed.city_canvas._gui_input(rel)
	await process_frame
	print("doc areas=", ed.doc.city["areas"].size(), " selected_city=", ed.selected_city)
	ed.queue_free()
	quit()

