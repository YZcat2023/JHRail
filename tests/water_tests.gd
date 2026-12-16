extends SceneTree
## 水系无头测试：godot_console --headless --path . --script res://tests/water_tests.gd

var passed := 0
var failed := 0

func ok(cond: bool, label: String) -> void:
	if cond:
		passed += 1
		print("  PASS | " + label)
	else:
		failed += 1
		print("  FAIL | " + label)

func approx(a: float, b: float, eps: float) -> bool:
	return absf(a - b) <= eps

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	print("==== JHRail Water tests ====")
	_test_shader_and_hierarchy()
	_test_field_and_lake()
	_test_river_gating_and_flow_metrics()
	await _test_system_runtime()
	print("==== WATER RESULT passed=%d failed=%d ====" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _test_shader_and_hierarchy() -> void:
	print("\n[water] 着色器 / 类层级 / 公共参数")
	var sh := load("res://src/water/water_surface.gdshader") as Shader
	ok(sh != null, "水面着色器可加载")
	if sh != null:
		var c := sh.code
		ok(c.contains("uniform sampler2D terrain_height_tex") and c.contains("uniform sampler2D lake_mask_tex") and c.contains("uniform float turbidity") and c.contains("uniform float flow_speed") and c.contains("uniform float bank_speed") and c.contains("uniform float bank_frequency") and c.contains("uniform float bank_amplitude") and c.contains("uniform float sparkle"), "着色器暴露地形深度/湖掩码/浑浊度/流速/拍岸速度/频率/幅度/波光参数")
	var lake := WaterLake.new(&"lake_t", "测试湖")
	var river := WaterRiver.new(&"river_t", "测试河")
	ok(lake is WaterBody and river is WaterBody, "湖泊与河流都继承 WaterBody（统一水系）")
	ok(lake is RefCounted and lake.kind_label() == "湖泊" and river.kind_label() == "河流", "类层级：WaterLake / WaterRiver → WaterBody，类型标签正确")
	ok(not lake.supports_flow() and river.supports_flow(), "湖泊为静水不支持流速；河流支持流速")
	ok(not lake.is_flow_unlocked() and not river.is_flow_unlocked(), "初始状态流速均锁定")
	ok(not lake.set_flow_speed(3.0) and approx(lake.flow_speed_mps(), 0.0, 1e-6), "湖泊调用 set_flow_speed 被拒绝，流速保持 0")
	lake.set_turbidity(2.4)
	ok(approx(lake.turbidity, 1.0, 1e-6), "浑浊度上限钳制为 100%")
	lake.set_turbidity(-0.4)
	ok(approx(lake.turbidity, 0.0, 1e-6) and lake.turbidity_label() == "0%", "浑浊度下限钳制为 0%")
	lake.set_turbidity(0.63)
	ok(lake.turbidity_label() == "63%", "浑浊度显示 63%")
	lake.level_min_m = -3.0
	lake.level_max_m = 0.5
	lake.set_water_level(4.0)
	ok(approx(lake.water_level_m, 0.5, 1e-6), "水位上限钳制到最高水位 0.50 m")
	lake.set_water_level(-8.0)
	ok(approx(lake.water_level_m, -3.0, 1e-6), "水位下限钳制到最低水位 -3.00 m")

	# 风级增大 → 风浪高、拍岸速度、拍岸幅度、波光单调增强
	lake.water_level_m = -1.0
	lake.mean_depth_m = 1.5
	lake.basin_radius_m = 20.0
	lake.open_water_ratio = 0.8
	var prev_wave := -1.0
	var prev_bank := -1.0
	var prev_amp := -1.0
	var prev_sparkle := -1.0
	var mono_wave := true
	var mono_bank := true
	var mono_amp := true
	var mono_sparkle := true
	for w in [0.08, 0.30, 0.55, 0.80, 1.0]:
		var m := lake.metrics(w, Vector2(0.47, 0.88))
		if float(m["wave_height_m"]) <= prev_wave + 0.00001: mono_wave = false
		if float(m["bank_impact_speed_mps"]) <= prev_bank + 0.00001: mono_bank = false
		if float(m["bank_amplitude_m"]) <= prev_amp + 0.00001: mono_amp = false
		if float(m["sparkle"]) < prev_sparkle - 0.00001: mono_sparkle = false
		prev_wave = float(m["wave_height_m"])
		prev_bank = float(m["bank_impact_speed_mps"])
		prev_amp = float(m["bank_amplitude_m"])
		prev_sparkle = float(m["sparkle"])
	ok(mono_wave and mono_bank and mono_amp and mono_sparkle, "湖泊：风级 0.08→1.0 时浪高/拍岸速度/拍岸幅度/波光单调增强")
	var calm := lake.metrics(0.10, Vector2(1, 0))
	var windy := lake.metrics(0.95, Vector2(1, 0))
	ok(float(windy["wave_height_m"]) > float(calm["wave_height_m"]) * 3.0 and float(windy["bank_impact_speed_mps"]) > float(calm["bank_impact_speed_mps"]) * 2.0 and float(windy["sparkle"]) > float(calm["sparkle"]) + 0.5, "湖泊：强风 vs 微风，浪高>3倍、拍岸速度>2倍、波光显著增强")

func _test_field_and_lake() -> void:
	print("\n[water/field] 地形挖坑 → 判断洼地 → 加湖 → 水位与连通域")
	var fresh := WaterField.new()
	ok(fresh.heights.size() == WaterField.N and fresh.height_texture != null and fresh.height_texture.get_width() == WaterField.COLS and fresh.height_texture.get_height() == WaterField.ROWS, "高度场 109×109 与 R32F 高度贴图已创建")
	var hill_info := fresh.depression_info(Vector2(48.0, -31.0), 24.0)
	ok(not bool(hill_info["ok"]) and String(hill_info["reason"]).length() > 0, "未挖坑的山坡添加湖泊被拒绝并给出原因：%s" % String(hill_info["reason"]))

	var field := WaterField.new()
	var center := Vector2(0.0, 0.0)
	var h0 := field.height_at(center.x, center.y)
	var h_far0 := field.height_at(70.0, 70.0)
	var ver0 := field.version
	var changed := field.dig_at(center, 18.0, -2.8)
	ok(changed > 50 and field.version > ver0, "挖坑笔刷修改 %d 个栅格并递增高度场版本" % changed)
	ok(field.height_at(center.x, center.y) < h0 - 2.65, "坑心实际下降 %.2f m" % (h0 - field.height_at(center.x, center.y)))
	ok(approx(field.height_at(70.0, 70.0), h_far0, 1e-5), "笔刷半径外高度不变")
	var info := field.depression_info(center, 24.0)
	ok(bool(info["ok"]) and float(info["depth"]) > 1.9 and float(info["level_max"]) > float(info["level_min"]) + 0.3, "挖出洼地后 depression_info 通过：坑深 %.2f m，溢流口 %.2f m，水位范围 %.2f..%.2f m" % [float(info["basin_depth"]), float(info["spill"]), float(info["level_min"]), float(info["level_max"])])
	var level_lo := lerpf(float(info["level_min"]), float(info["level_max"]), 0.30)
	var level_hi := lerpf(float(info["level_min"]), float(info["level_max"]), 0.92)
	var mask_lo := field.flood_lake_mask(center, level_lo, float(info["basin_radius"]))
	var mask_hi := field.flood_lake_mask(center, level_hi, float(info["basin_radius"]))
	var count_lo := 0
	for b in mask_lo["bytes"]:
		if int(b) > 127: count_lo += 1
	ok(int(mask_lo["area_cells"]) == count_lo and count_lo > 50 and float(mask_lo["mean_depth"]) > 0.35, "湖面 R8 掩码四连通计数一致：%d 格，平均水深 %.2f m" % [count_lo, float(mask_lo["mean_depth"])])
	ok(int(mask_hi["area_cells"]) > int(mask_lo["area_cells"]), "抬高水位后湖面面积增大：%d → %d 格" % [int(mask_lo["area_cells"]), int(mask_hi["area_cells"])])
	ok(mask_hi["texture"] is ImageTexture and (mask_hi["texture"] as ImageTexture).get_width() == WaterField.COLS, "湖面掩码生成可用 ImageTexture")
	var stats := field.height_range()
	ok(stats.x >= WaterField.HEIGHT_MIN - 0.001 and stats.y <= WaterField.HEIGHT_MAX + 0.001, "高度始终钳制在可编辑范围 %.1f..%.1f m 内" % [WaterField.HEIGHT_MIN, WaterField.HEIGHT_MAX])

func _test_river_gating_and_flow_metrics() -> void:
	print("\n[water/river] 起点终点 → 解锁流速 → 浪高/拍岸指标随流速递增")
	var field := WaterField.new()
	var river := WaterRiver.new(&"river_t", "测试河")
	river.set_start_point(Vector2(-58.0, 48.0))
	ok(not river.is_flow_unlocked() and not river.set_flow_speed(4.0) and approx(river.flow_speed_mps(), 0.0, 1e-6), "仅设置起点：流速仍锁定，set_flow_speed(4) 被拒绝")
	ok(river.flow_unlock_hint().contains("终点"), "锁定提示明确指向缺少终点：%s" % river.flow_unlock_hint())
	var p_start := Vector2(-58.0, 48.0)
	var p_end := Vector2(56.0, -46.0)
	var res := river.build_channel(field, p_start, p_end)
	ok(bool(res["ok"]) and river.is_flow_unlocked() and river.flow_unlock_hint().is_empty(), "设置终点并生成河道后流速解锁：线路 %.1f m / %d 个采样点" % [float(res.get("length_m", 0.0)), int(res.get("points", 0))])
	ok(river.path_length > p_start.distance_to(p_end) * 0.98 and river.path_points.size() >= 12, "A* + 平滑重采样得到连续河道折线")
	var mid := river.path_points[river.path_points.size() / 2]
	ok(field.height_at(mid.x, mid.y) < river.water_level_m - 0.6, "河道中心被真实开挖到水面以下：河床 %.2f m，水位 %.2f m" % [field.height_at(mid.x, mid.y), river.water_level_m])
	ok(river.set_flow_speed(2.5) and approx(river.flow_speed_mps(), 2.5, 1e-6), "解锁后 set_flow_speed(2.5) 生效")
	ok(river.set_flow_speed(99.0) and approx(river.flow_speed_mps(), WaterBody.FLOW_SPEED_MAX, 1e-6), "流速上限钳制为 %.1f m/s" % WaterBody.FLOW_SPEED_MAX)

	var wdir := Vector2(0.47, 0.88)
	var prev_wave := -1.0
	var prev_speed := -1.0
	var prev_hz := -1.0
	var prev_amp := -1.0
	var mono_wave := true
	var mono_speed := true
	var mono_hz := true
	var mono_amp := true
	var snapshots: Array = []
	for v in [0.0, 1.5, 3.0, 5.0, 8.0]:
		river.set_flow_speed(v)
		var m := river.metrics(0.35, wdir)
		snapshots.append([v, float(m["wave_height_m"]), float(m["bank_impact_speed_mps"]), float(m["bank_impact_hz"]), float(m["bank_amplitude_m"])])
		if v > 0.0 and float(m["wave_height_m"]) <= prev_wave + 0.00001: mono_wave = false
		if v > 0.0 and float(m["bank_impact_speed_mps"]) <= prev_speed + 0.00001: mono_speed = false
		if v > 0.0 and float(m["bank_impact_hz"]) <= prev_hz + 0.00001: mono_hz = false
		if v > 0.0 and float(m["bank_amplitude_m"]) <= prev_amp + 0.00001: mono_amp = false
		prev_wave = float(m["wave_height_m"])
		prev_speed = float(m["bank_impact_speed_mps"])
		prev_hz = float(m["bank_impact_hz"])
		prev_amp = float(m["bank_amplitude_m"])
	ok(mono_wave and mono_speed and mono_amp and mono_hz, "河流：流速 0→1.5→3→5→8 m/s 时浪高/拍岸速度/拍岸频率/拍岸幅度严格递增")
	for s in snapshots:
		print("    flow=%.1f m/s | 浪高 %.3f m | 拍岸速度 %.2f m/s | 拍岸频率 %.2f Hz | 拍岸幅度 %.3f m" % [float(s[0]), float(s[1]), float(s[2]), float(s[3]), float(s[4])])

	river.set_start_point(Vector2(-40.0, -10.0))
	ok(not river.is_flow_unlocked() and approx(river.flow_speed_mps(), 0.0, 1e-6) and not river.set_flow_speed(5.0), "重设起点后河道作废、流速重新锁定并归零")
	var bad := river.build_channel(field, Vector2(0.0, 0.0), Vector2(4.0, 0.0))
	ok(not bool(bad["ok"]) and String(bad["reason"]).contains("至少相距") and not river.is_flow_unlocked(), "起终点过近生成河道被拒绝并保持锁定：%s" % String(bad.get("reason", "")))
	var ok_res := river.build_channel(field, p_start, p_end)
	ok(bool(ok_res["ok"]) and river.is_flow_unlocked() and approx(river.flow_speed_mps(), 0.0, 1e-6), "重新生成有效河道后再次解锁，流速从 0 重新开始")
	river.set_turbidity(0.67)
	var d := river.to_dict()
	var river2 := WaterRiver.new()
	river2.apply_dict(d)
	ok(river2.display_name == river.display_name and approx(river2.turbidity, 0.67, 1e-6) and river2.start_xz.is_equal_approx(river.start_xz) and river2.end_xz.is_equal_approx(river.end_xz) and approx(river2.water_level_m, river.water_level_m, 1e-5), "河流 to_dict/apply_dict 存档往返保留名称/浑浊度/起终点/水位")
	var lake := WaterLake.new(&"lake_t", "测试湖")
	lake.basin_radius_m = 21.0
	lake.level_min_m = -3.0
	lake.level_max_m = 0.2
	lake.water_level_m = -1.25
	lake.set_turbidity(0.42)
	var lake2 := WaterLake.new()
	lake2.apply_dict(lake.to_dict())
	ok(lake2.display_name == "测试湖" and lake2.center_xz.is_equal_approx(lake.center_xz) and approx(lake2.water_level_m, -1.25, 1e-5) and approx(lake2.turbidity, 0.42, 1e-6), "湖泊 to_dict/apply_dict 存档往返保留名称/湖心/水位/浑浊度")

func _test_system_runtime() -> void:
	print("\n[water/system] 运行时节点：创建/编辑/风场/拾取/删除")
	var field := WaterField.new()
	field.dig_at(Vector2(-20.0, 12.0), 20.0, -2.6)
	var system := WaterSystem.new()
	system.name = "WaterSystemTest"
	get_root().add_child(system)
	system.setup(field)
	system.update(0.016, 0.4, 62.0)
	var lake := system.create_lake_from_basin(Vector2(-20.0, 12.0), 0.68)
	ok(lake != null and system.lakes.size() == 1 and lake.mask_cells > 40 and lake.mean_depth_m > 0.3, "create_lake_from_basin 在挖好的坑里建湖并生成连通域掩码")
	ok(system.create_lake_from_basin(Vector2(48.0, -31.0)) == null and system.last_error.length() > 0, "山坡上创建湖泊被 WaterSystem 拒绝并记录 last_error")
	var lm := system.get_metrics(lake.id)
	ok(not lm.is_empty() and float(lm.get("wave_height_m", 0.0)) > 0.01 and float(lm.get("bank_amplitude_m", 0.0)) > 0.0, "湖泊指标已写入 _last_metrics 并可查询")
	ok(system.set_turbidity(lake.id, 0.81) and approx(lake.turbidity, 0.81, 1e-6), "WaterSystem.set_turbidity 改变湖体浑浊度")
	ok(not system.set_flow_speed(lake.id, 4.0), "对湖泊设置流速被拒绝")
	ok(system.set_water_level(lake.id, lake.level_min_m + 0.2) and lake.mask_cells > 0, "WaterSystem.set_water_level 改变湖面水位并刷新掩码")
	ok(system.pick_body(Vector2(-20.0, 12.0)) == lake, "pick_body 点湖心命中湖泊")

	var river := system.add_river("测试河")
	ok(river != null and system.rivers.size() == 1 and system.find_body(river.id) == river, "add_river 创建可选中的河流对象")
	var lock_ok := not river.is_flow_unlocked() and not system.set_flow_speed(river.id, 5.0)
	system.set_river_start(river, Vector2(-58.0, 48.0))
	lock_ok = lock_ok and not river.is_flow_unlocked()
	system.set_river_end(river, Vector2(56.0, -46.0))
	var build := system.build_river_channel(river)
	ok(bool(build.get("ok", false)) and river.is_flow_unlocked(), "通过 WaterSystem 设置起点/终点并 build_river_channel 后解锁流速")
	ok(lock_ok, "解锁前河流起点/终点不完整时 set_flow_speed 全程被拒绝")
	ok(system.set_flow_speed(river.id, 4.5) and approx(river.flow_speed_mps(), 4.5, 1e-6), "解锁后 system.set_flow_speed(4.5) 生效")
	system.update(0.016, 0.4)
	var m4 := system.get_metrics(river.id)
	ok(float(m4.get("flow_speed_mps", 0.0)) > 4.4 and float(m4.get("wave_height_m", 0.0)) > 0.0, "外部 update(delta, wind01, az_deg) 写入风场并计算河流指标：浪高 %.3f m / 拍岸 %.2f m/s" % [float(m4.get("wave_height_m", 0.0)), float(m4.get("bank_impact_speed_mps", 0.0))])

	# 手动抬高/降低风，再次更新，湖面指标随风变化
	system.update(0.016, 0.15, 62.0)
	var low_m := float(system.get_metrics(lake.id).get("wave_height_m", 0.0))
	system.update(0.016, 0.95, 62.0)
	var high_m := float(system.get_metrics(lake.id).get("wave_height_m", 0.0))
	ok(high_m > low_m * 2.0, "外部风级 0.15→0.95 后湖泊浪高显著增大 %.3f→%.3f m" % [low_m, high_m])

	# 编辑后刷新 & 拾取 & 删除
	field.dig_at(Vector2(-27.0, 12.0), 7.0, -1.2)
	system.refresh_after_terrain_edit()
	ok(lake.mask_cells > 0 and not system.get_metrics(lake.id).is_empty(), "refresh_after_terrain_edit 后湖面掩码和指标仍有效")
	var river_mid := river.path_points[river.path_points.size() / 2]
	ok(system.pick_body(river_mid) == river, "pick_body 点河道中心线命中河流")
	ok(system.remove_body(river.id) and system.rivers.is_empty(), "remove_body 删除河流")
	ok(system.remove_body(lake.id) and system.lakes.is_empty(), "remove_body 删除湖泊")
	system.queue_free()
	await process_frame