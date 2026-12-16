extends JHPlugin
func on_enable() -> void:
	api.register_prop("test_gamma", {"builder": func() -> Mesh: return BoxMesh.new(), "weight": 1.0, "category": "tree", "scale": Vector2(1, 1)})
