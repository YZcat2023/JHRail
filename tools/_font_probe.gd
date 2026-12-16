extends SceneTree
func _init() -> void:
	for i in 60:
		var rng := RandomNumberGenerator.new()
		rng.seed = 1000 + i * 37
		var w := rng.randf_range(2.4, 6.2)
		var h := rng.randf_range(0.78, 1.05)
		print("BEFORE ", i)
		var res := CitySignFactory.build(w, h, rng)
		var c: Dictionary = res["config"] as Dictionary
		print("AFTER ", i, " ", c["family"], " ", c["name"], " small=", c["has_small"], " sub=", c["subline"], " phone=", c["fake_phone"], " tag=", c["number_tag"])
	quit()
