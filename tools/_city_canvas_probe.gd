extends SceneTree
func _init() -> void:
	var c := JHRailCityAreaCanvas.new()
	get_root().add_child(c)
	await process_frame
	c.size = Vector2(600, 520)
	var arr: Array = []
	c.set_data(arr, [], -1)
	var wa: Vector2 = c.world_to_local(Vector2(-60.0, -40.0))
	var wb: Vector2 = c.world_to_local(Vector2(40.0, 50.0))
	print("wa=", wa, " wb=", wb, " size=", c.size)
	var press := InputEventMouseButton.new(); press.button_index = MOUSE_BUTTON_LEFT; press.pressed = true; press.position = wa
	c._gui_input(press)
	print("after press drag_new=", c._drag_new, " start=", c._drag_start)
	var move := InputEventMouseMotion.new(); move.position = wb
	c._gui_input(move)
	print("after move cur=", c._drag_cur)
	var rel := InputEventMouseButton.new(); rel.button_index = MOUSE_BUTTON_LEFT; rel.pressed = false; rel.position = wb
	c._gui_input(rel)
	print("arr size=", arr.size(), " areas=", c.areas.size())
	quit()
