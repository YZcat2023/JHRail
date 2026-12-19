extends SceneTree

func _initialize():
	var plugin = preload("res://plugins/old_station/plugin.gd").new()
	for key in plugin.ITEMS.keys() + plugin.EXTRA.keys():
		var model: Mesh = plugin._build(key)
		if not model or not model.get_surface_count() or not model.get_aabb().has_volume():
			quit(1)
			return
		print(key," ",model.get_aabb())
	quit()
