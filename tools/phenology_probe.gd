extends SceneTree
## 物候权重自检：纬度 × 月份 -> 秋/冬权重，以及草地实际取色。
## 用法：godot_console.exe --headless --path . --script res://tools/phenology_probe.gd

const Phen = preload("res://src/weather/phenology.gd")

func _initialize() -> void:
	var cal = WeatherModel.Calendar.new()          # 华中 30.6N
	print("== 华中 30.6N 逐月 ==")
	for m in range(1, 13):
		var wt: Vector2 = Phen.weights(float(m), cal)
		print("  %2d 月  秋=%.2f  冬=%.2f" % [m, wt.x, wt.y])
	print("== 纬度对比（同一个月）==")
	for lat in [23.0, 30.6, 39.9, 45.8, 50.0]:
		var c2 = load("res://src/weather/route_calendar.gd").new("central_china", lat, 116.0)
		var line := "  %5.1fN：" % lat
		for m in [7, 8, 9, 10]:
			var wt: Vector2 = Phen.weights(float(m), c2)
			line += " %d月=%.2f" % [m, wt.x]
		print(line)
	print("== 草地实测（华中，单层草甸 + 三区草层同参数）==")
	var gf := GrassField.new()
	gf.open_grass = OpenGrass3D.new()
	gf._capture_base_look()
	for m in [7, 8, 9, 10, 11]:
		gf.set_calendar(m, cal)
		var tip: Color = gf.open_grass.tip_color
		var dry: float = gf.open_grass.dryness
		var seed: float = gf.open_grass.seed_heads
		print("  %2d 月  秋=%.2f 冬=%.2f  tip=(%.2f,%.2f,%.2f)  枯=%.2f  穗=%.2f" % [
			m, gf._autumn_weight, gf._winter_weight, tip.r, tip.g, tip.b, dry, seed])
	print("== 每层错峰（同一 8 月，不同草层）==")
	gf.free()
	var gf2 := GrassField.new()
	gf2.open_grass = OpenGrass3D.new()
	gf2._layer_meta = [
		{"role": "matrix", "label": "禾草垫层", "preset": "steppe"},
		{"role": "accent", "label": "高草穗层", "preset": "feather_grass"},
		{"role": "accent", "label": "杂类草层", "preset": "wildflowers"},
	]
	gf2._capture_base_look()
	gf2.set_calendar(8, cal)
	print("  8 月基层权重=%.2f" % gf2._autumn_weight)
	for i in gf2._layer_meta.size():
		print("    第 %d 层 秋=%.2f" % [i + 1, gf2._layer_autumn(gf2._layer_meta[i])])
	gf2.free()
	quit()
