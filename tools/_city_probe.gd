extends SceneTree
func _init() -> void:
	var mats := PavingSurfaceFactory.create_materials()
	print("paving mats: ", mats["has_paving_textures"], " curb: ", mats["has_curb_textures"], " tex: ", (mats["paving"] as StandardMaterial3D).albedo_texture.get_size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var r := CitySignFactory.build(5.4, 0.9, rng)
	print("sign cfg: ", r["config"])
	var n: Node3D = r["node"]
	print("sign children: ", n.get_child_count())
	quit()
