extends SceneTree
func _initialize() -> void:
	print("[num] code=", JHCatalog.VEHICLE["code"], " number=", JHCatalog.VEHICLE["number"])
	print("[num] summary=", String(JHCatalog.VEHICLE["summary"]).left(30))
	quit()
