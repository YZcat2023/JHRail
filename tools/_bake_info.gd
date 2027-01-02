extends SceneTree
func _initialize() -> void:
	var res := ResourceLoader.load("res://assets/mobile_routes/jinghu_2000.res", "Resource", ResourceLoader.CACHE_MODE_IGNORE)
	if res == null or not res.has_meta("route"):
		print("[bake] 读不到 route meta")
		quit()
		return
	var d: Dictionary = res.get_meta("route")
	print("[bake] id=", d.get("id"), " version=", d.get("version"), " seed=", d.track.seed_value,
		" fieldver=", d.field.version, " baked=", d.field._baked_version,
		" grid=", d.field._grid_h.size(), " chunks=", d.chunks.size())
	for s in [0, 1, 2, 3, 1220, 1337]:
		print("[bake] route_for_seed(", s, ")=", JHCatalog.route_for_seed(s))
	quit()
