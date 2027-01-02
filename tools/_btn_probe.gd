extends SceneTree
const OUT_DIR := "D:/TempFiles/20261228-0500-proc-clouds/btn"
func _initialize() -> void:
	_run.call_deferred()
func _frames(n: int) -> void:
	for i in n:
		await process_frame
func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	DisplayServer.window_set_size(Vector2i(1280, 800))
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(40)
	main.home.show_page("settings")
	await _frames(30)
	# 滚到画质那一块
	var home = main.home
	if home.has_method("show_page"):
		pass
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OUT_DIR.path_join("settings.png"))
	print("[probe] shot settings")
	quit()
