extends SceneTree
## 太阳 4 级联切分距离的回归测试：级联边界必须以米为单位跟着相机到车体的距离走，
## 不能像旧写法那样按 max_distance 的固定百分比（高画质 10% × 300 m = 30 m）把 26 m 车体整个塞进一个粗纹素级联。
func _initialize() -> void:
	var w := preload("res://src/weather/weather_system.gd")
	var bad := 0
	var cases := [
		[1.4, 300.0], [3.0, 300.0], [5.4, 300.0], [9.9, 300.0], [20.0, 300.0], [40.0, 300.0],
		[1.4, 230.0], [5.4, 230.0], [9.9, 180.0], [5.4, 180.0],
	]
	var prev := Vector3.ZERO
	for c in cases:
		var d: Vector3 = w.cascade_distances_m(float(c[0]), float(c[1]))
		var focus := float(c[0])
		var maxd := float(c[1])
		# 1) 由近到远严格递增，4 级级联不会被压成同一条边
		if not (d.x > 0.0 and d.y > d.x + 1.0 and d.z > d.y + 1.0 and d.z < maxd):
			push_error("级联距离未递增: focus=%s maxd=%s -> %s" % [focus, maxd, d])
			bad += 1
		# 2) 近级联必须贴着“相机到车体表面”的尺度，而不是 max_distance 的百分比
		if focus <= 10.0 and d.x > maxf(3.0, focus * 1.6) + 0.01:
			push_error("近级联过宽: focus=%s -> d1=%s" % [focus, d.x])
			bad += 1
			# 3) 高画质 300 m 与中画质 230 m 在近景应给出同样的切分（不再随画质档漂移）
		if focus <= 10.0:
			var d230: Vector3 = w.cascade_distances_m(focus, 230.0)
			if absf(d230.x - d.x) > 0.01:
				push_error("近景切分随 max_distance 漂移: focus=%s d1(300)=%s d1(230)=%s" % [focus, d.x, d230.x])
				bad += 1
		# 4) 上限保护（不让级联吃掉整张 4 分之一的阴影图集外景）
		if d.x > maxd * 0.22 + 0.01 or d.y > maxd * 0.42 + 0.01 or d.z > maxd * 0.68 + 0.01:
			push_error("级联越过比例上限: focus=%s maxd=%s -> %s" % [focus, maxd, d])
			bad += 1
		prev = d
	# 5) 旧写法的对照：高画质下近级联 0.10 × 300 = 30 m，26 m 车体全部落在同一级联
	var old_near := 0.10 * 300.0
	if not old_near > 8.0:
		bad += 1
	print("[shadow cascades] old_near_cascade=%.1f m / new_near_cascade(focus=5.4, maxd=300)=%.1f m" % [old_near, w.cascade_distances_m(5.4, 300.0).x])
	print("[shadow cascades] last=%.1f/%.1f/%.1f m" % [prev.x, prev.y, prev.z])
	print("RESULT ", "FAIL " + str(bad) if bad > 0 else "PASS")
	quit(1 if bad > 0 else 0)
