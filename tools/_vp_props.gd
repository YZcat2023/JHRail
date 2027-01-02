extends SceneTree
func _initialize() -> void:
	for c in ClassDB.class_get_integer_constant_list("Viewport", true):
		var v := ClassDB.class_get_integer_constant("Viewport", c)
		if c.find("AA") >= 0 or c.find("MSAA") >= 0 or c.find("SCRE") >= 0:
			print("Viewport const: ", c, " = ", v)
	for prop in ProjectSettings.get_property_list():
		var n := String(prop["name"])
		if n.find("anti_aliasing") >= 0 or n.find("taa") >= 0:
			print("ProjectSetting: ", n, " = ", ProjectSettings.get_setting(n))
	quit()
