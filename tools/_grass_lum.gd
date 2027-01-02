extends SceneTree
const OUT := "D:/TempFiles/20261229-0145-build/"
func _initialize() -> void:
	_run.call_deferred()
func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(OUT + name + ".png")
func _run() -> void:
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 40:
		await process_frame
	main.home.close_home()
	main.set_hud_visible(false)
	main.weather_model.set_month(7)
	main.weather_model.set_manual("snow", 0.0)
	main.weather_model.set_manual("rain", 0.0)
	main.weather_model.set_time(10.0)
	for i in 60:
		await process_frame
	await _shot("grass_after")
	quit()