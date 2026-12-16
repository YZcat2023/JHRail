extends SceneTree
func _init() -> void:
	var fams := ["SimHei", "Microsoft YaHei", "KaiTi", "SimSun", "FangSong"]
	for fam in fams:
		for sub in CitySignFactory.SUBLINES:
			var txt := "门牌012 ｜ %s ｜ 电话 000-1234" % String(sub)
			print("TRY ", fam, " | ", txt)
			var tm := CitySignFactory._text_mesh(txt, fam, 0.01, 0.02)
			tm.get_aabb()
	# also test all main names
	for fam in fams:
		for p in CitySignFactory.PREFIXES:
			for t in CitySignFactory.TRADES:
				var nm := String(p) + String(t)
				print("NAME ", fam, " | ", nm)
				var tm2 := CitySignFactory._text_mesh(nm, fam, 0.01, 0.05)
				tm2.get_aabb()
	quit()
