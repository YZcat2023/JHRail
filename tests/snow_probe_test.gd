extends SceneTree
## 无头验证：真实物理空间里的稀疏碰撞射线 + 缓存 + 厚度参数。

var passed := 0
var failed := 0

func ok(cond: bool, label: String) -> void:
	if cond:
		passed += 1
		print("  PASS | " + label)
	else:
		failed += 1
		print("  FAIL | " + label)

func _initialize() -> void:
	print("==== JHRail snow probe test ====")
	var track := TrackPath.new()
	track.generate(20261215)
	var snow = load("res://src/weather/snow_accumulation.gd").new()
	snow.name = "SnowAccumulationTest"
	get_root().add_child(snow)
	snow.setup(track)
	await process_frame
	await physics_frame
	await physics_frame
	var st0: Dictionary = snow.get_stats()
	print("  colliders: shapes=%d" % int(st0["collider_shapes"]))
	ok(int(st0["collider_shapes"]) > 100, "碰撞哨兵：地形平面 + 道砟分段盒（%d 个 shape）" % int(st0["collider_shapes"]))
	# 1) 远离轨道的草甸：应命中外层地形平面 y=0
	var r0: Dictionary = snow.probe_world(0.0, 0.0)
	ok(bool(r0["hit"]) and absf((r0["position"] as Vector3).y) < 0.05 and float(r0["catch"]) > 0.95,
		"地形射线命中 y=%.3f catch=%.2f" % [(r0["position"] as Vector3).y, float(r0["catch"])])
	# 2) 轨道中心：应命中道砟顶面代理 y≈0.40
	var p: Vector3 = track.point_at(track.length * 0.3, 0.0, 0.0)
	var r1: Dictionary = snow.probe_world(p.x, p.z)
	ok(bool(r1["hit"]) and absf((r1["position"] as Vector3).y - (TrackPath.BASE_Y + TrackBuilder.BALLAST_TOP)) < 0.12,
		"道砟射线命中 y=%.3f（期望 %.2f）" % [(r1["position"] as Vector3).y, TrackPath.BASE_Y + TrackBuilder.BALLAST_TOP])
	# 3) 稀疏预算 + 缓存：雪量 0 不探测，雪量 1 每帧预算 128，填满后不再重复探测
	snow.update_snow(1.0 / 60.0, Vector3(0, 8, 0), 0.0)
	ok(int(snow.get_stats()["queries_last_frame"]) == 0 and not bool(snow.get_stats()["overlay_visible"]), "无雪时不探测、雪层隐藏")
	var max_q := 0
	var max_ms := 0.0
	var t0 := Time.get_ticks_msec()
	for i in 45:
		snow.update_snow(1.0 / 60.0, p, 1.0, Vector2(0.8, 0.6), 0.13)
		max_q = maxi(max_q, int(snow.get_stats()["queries_last_frame"]))
		max_ms = maxf(max_ms, float(snow.get_stats()["last_update_ms"]))
	var elapsed := Time.get_ticks_msec() - t0
	var st: Dictionary = snow.get_stats()
	print("  45 frames: max_q=%d max_ms=%.2f total=%d hits=%d misses=%d cache=%d pending=%d wall=%dms" % [max_q, max_ms, int(st["queries_total"]), int(st["hits_total"]), int(st["misses_total"]), int(st["cache_cells"]), int(st["pending_cells"]), elapsed])
	ok(max_q <= 128, "每帧查询受预算限制（max=%d <= 128）" % max_q)
	ok(int(st["cache_cells"]) == 64 * 64, "窗口填满 64x64 缓存（%d）" % int(st["cache_cells"]))
	ok(int(st["hits_total"]) > 0 and int(st["pending_cells"]) == 0, "命中 > 0 且待探测清零")
	var q_before := int(snow.get_stats()["queries_total"])
	snow.update_snow(1.0 / 60.0, p, 1.0, Vector2(0.8, 0.6), 0.13)
	ok(int(snow.get_stats()["queries_total"]) == q_before and int(snow.get_stats()["queries_last_frame"]) == 0, "缓存命中后同一窗口零新查询")
	ok(max_ms < 16.0, "单帧雪探针最慢 %.2f ms（< 16ms 预算）" % max_ms)
	# 4) 厚度参数（小/中/大）
	var wm := WeatherModel.new(1, 10.0)
	ok(wm.snow_thickness_level == 1 and absf(wm.snow_thickness_m() - 0.13) < 0.001, "默认积雪厚度中档 13cm")
	wm.set_snow_thickness_level(0)
	ok(absf(wm.snow_thickness_m() - 0.05) < 0.001, "小档 5cm")
	wm.set_snow_thickness_level(2)
	ok(absf(wm.snow_thickness_m() - 0.26) < 0.001, "大档 26cm")
	snow.update_snow(1.0 / 60.0, p, 1.0, Vector2(1, 0), wm.snow_thickness_m())
	ok(absf(float(snow.get_stats()["snow_thickness_m"]) - 0.26) < 0.001, "雪层收到厚度参数 0.26m")
	# 5) 采样值来自缓存
	var c: float = snow.sample_catch(p.x, p.z)
	ok(c > 0.9, "缓存采样 catch=%.2f" % c)
	# 6) 挂真实起伏地形：探针碰撞体应换成高度图并命中同一高度
	var field := TerrainField.new()
	field.build(track, 8801)
	var snow2 = load("res://src/weather/snow_accumulation.gd").new()
	snow2.name = "SnowAccumulationFieldTest"
	get_root().add_child(snow2)
	snow2.setup(track, field)
	await process_frame
	await physics_frame
	await physics_frame
	var collider: StaticBody3D = snow2.get_node_or_null("SnowProbeColliders")
	ok(collider != null and collider.get_node_or_null("GroundHeightMap") != null and collider.get_node_or_null("GroundPlane") == null, "有地形时积雪探针改用 HeightMapShape3D（不再用 y=0 平面）")
	var ix := 0
	var iz := 0
	var best_d := -1.0
	for jz in range(0, TerrainField.ROWS, 5):
		for jx in range(0, TerrainField.COLS, 5):
			var tx := -TerrainField.HALF + float(jx) * TerrainField.CELL_SIZE
			var tz := -TerrainField.HALF + float(jz) * TerrainField.CELL_SIZE
			var dd := field.distance_to_track(tx, tz)
			if dd > best_d:
				best_d = dd
				ix = jx
				iz = jz
	var gx := -TerrainField.HALF + float(ix) * TerrainField.CELL_SIZE
	var gz := -TerrainField.HALF + float(iz) * TerrainField.CELL_SIZE
	ok(absf(field.grid_height(ix, iz)) > 0.2, "取样点远离轨道且高度非零 (%.2f m, 距轨 %.1f m)" % [field.grid_height(ix, iz), best_d])
	var expect_y := field.grid_height(ix, iz)
	var r2: Dictionary = snow2.probe_world(gx, gz)
	ok(bool(r2["hit"]) and absf((r2["position"] as Vector3).y - expect_y) < 0.05, "起伏地形射线命中真实高度 %.3f（期望 %.3f）" % [(r2["position"] as Vector3).y, expect_y])
	snow2.queue_free()
	print("==== RESULT passed=%d failed=%d ====" % [passed, failed])
	snow.queue_free()
	quit(1 if failed > 0 else 0)
