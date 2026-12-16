extends SceneTree
## 水系实验室交互链路验收（无头）：挖坑 → 添加湖泊 → 调浑浊度/水位 → 新建河流 → 起点 → 终点 → 解锁流速 → 风场联动。
## 运行：godot_console.exe --headless --path <JHRail> --script res://tests/water_lab_flow_test.gd

var passed := 0
var failed := 0

func ok(cond: bool, what: String) -> void:
	if cond:
		passed += 1
		print("PASS | ", what)
	else:
		failed += 1
		print("FAIL | ", what)

func screen_of(lab, p: Vector2) -> Vector2:
	var h: float = lab.field.height_at(p.x, p.y)
	return lab.camera.unproject_position(Vector3(p.x, h, p.y))

func _initialize() -> void:
	var scene: PackedScene = load("res://src/water/water_lab.tscn")
	var lab = scene.instantiate()
	root.add_child(lab)
	await process_frame
	await process_frame
	await process_frame
	var sys = lab.system
	ok(sys != null and lab.field != null and lab.camera != null, "实验室场景加载：system/field/camera 就绪")
	sys.clear_all()
	lab.selected_id = &""
	lab._rebuild_body_list()
	lab._sync_ui_from_selection()
	ok(sys.lakes.is_empty() and sys.rivers.is_empty(), "清空后无水体")

	# ---------- 1. 地形编辑器挖坑（模拟按住左键拖动挖坑）
	var dig_pt := Vector2(18.0, 16.0)
	var sp_dig := screen_of(lab, dig_pt)
	lab.active_tool = 1
	lab._mouse_pos = sp_dig
	await process_frame
	var h_before: float = lab.field.height_at(dig_pt.x, dig_pt.y)
	lab._lmb_down = true
	for i in 30:
		await process_frame
		lab._mouse_pos = sp_dig
		await create_timer(0.02).timeout
	lab._lmb_down = false
	await process_frame
	var h_after: float = lab.field.height_at(dig_pt.x, dig_pt.y)
	ok(h_after < h_before - 0.15, "挖坑工具经 _process 拖拽降低地面（%.3f → %.3f m）" % [h_before, h_after])

	# 再手动深挖到能蓄水
	for i in 14:
		lab.field.dig_at(dig_pt, 16.0, -0.42)
	sys.refresh_after_terrain_edit()
	lab._rebuild_terrain_mesh()
	var info: Dictionary = lab.field.depression_info(dig_pt, 24.0)
	ok(bool(info.get("ok", false)), "挖出的坑可蓄水：%s" % String(info.get("reason", "")))

	# ---------- 2. 添加湖泊 + 浑浊度 + 水位
	lab.active_tool = 3
	var sp_lake := screen_of(lab, dig_pt)
	lab._on_primary_pressed(sp_lake)
	ok(sys.lakes.size() == 1, "『添加湖泊』点击坑内创建 1 个 WaterLake")
	var lake = sys.lakes[0]
	ok(lab.selected_id == lake.id, "新湖泊自动选中")
	ok(lab.active_tool == 0, "添加湖泊后回到浏览工具")
	ok(lab._flow_slider.editable == false, "湖泊流速滑杆不可编辑（静水）")
	var t0: float = lake.turbidity
	lab._on_turbidity_changed(72.0)
	ok(absf(lake.turbidity - 0.72) < 0.001 and lake.turbidity != t0, "浑浊度滑杆写入 lake.turbidity（%.2f）" % lake.turbidity)
	var lv0: float = lake.water_level_m
	lab._on_level_changed(300.0)
	ok(absf(lake.water_level_m - lv0) > 0.05 and lake.water_level_m >= lake.level_min_m - 0.001 and lake.water_level_m <= lake.level_max_m + 0.001, "水位滑杆改变水位且被夹在 [%.2f, %.2f]（%.2f m）" % [lake.level_min_m, lake.level_max_m, lake.water_level_m])
	ok(absf(lake.water_level_normalized() - 0.30) < 0.02, "水位归一化值≈0.30")

	# ---------- 3. 新建空白河流 → 起点/终点 → 解锁流速
	lab._on_new_river_pressed()
	ok(sys.rivers.size() == 1, "『新建一条空白河流』创建 1 个 WaterRiver")
	var river = sys.rivers[0]
	ok(not river.is_flow_unlocked() and not river.has_start and not river.has_end, "空白河流起点/终点未设，流速锁定")
	lab._on_flow_changed(300.0)
	ok(river.flow_speed_mps() == 0.0, "未解锁时拖流速滑杆无效（保持 0）")
	ok(not lab._flow_slider.editable, "未解锁时流速滑杆不可编辑")

	var p_start := Vector2(-40.0, -52.0)
	var p_end := Vector2(40.0, 58.0)
	# 起点
	lab.active_tool = 4
	lab._on_primary_pressed(screen_of(lab, p_start))
	ok(river.has_start and not river.has_end, "起点工具点击后记录起点（%s）" % str(river.start_xz))
	ok(not river.is_flow_unlocked() and not lab._flow_slider.editable, "只有起点时流速仍锁定")
	# 终点 → 自动生成河道并解锁
	lab.active_tool = 5
	lab._on_primary_pressed(screen_of(lab, p_end))
	ok(river.has_end, "终点工具点击后记录终点（%s）" % str(river.end_xz))
	ok(river.is_flow_unlocked() and river.path_ready, "起终点齐备后河道自动生成并解锁流速（长 %.0f m）" % river.path_length)
	ok(river.path_points.size() >= 4, "河道中心线已按地形生成（%d 个采样点）" % river.path_points.size())
	ok(lab._flow_slider.editable, "解锁后流速滑杆可编辑")

	# 车速对比：低流速 vs 高流速
	lab.selected_id = river.id
	lab._on_flow_changed(80.0)
	var mLow: Dictionary = sys.get_metrics(river.id)
	lab._on_flow_changed(520.0)
	var mHigh: Dictionary = sys.get_metrics(river.id)
	ok(absf(river.flow_speed_mps() - 5.2) < 0.001, "流速滑杆写入 river.flow_speed_mps（%.2f m/s）" % river.flow_speed_mps())
	ok(float(mHigh["wave_height_m"]) > float(mLow["wave_height_m"]), "流速提高 → 浪高增大（%.3f → %.3f m）" % [float(mLow["wave_height_m"]), float(mHigh["wave_height_m"])])
	ok(float(mHigh["bank_impact_speed_mps"]) > float(mLow["bank_impact_speed_mps"]), "流速提高 → 拍岸速度增大（%.2f → %.2f m/s）" % [float(mLow["bank_impact_speed_mps"]), float(mHigh["bank_impact_speed_mps"])])
	ok(float(mHigh["bank_impact_hz"]) > float(mLow["bank_impact_hz"]), "流速提高 → 拍岸频率增大（%.2f → %.2f Hz）" % [float(mLow["bank_impact_hz"]), float(mHigh["bank_impact_hz"])])
	ok(float(mHigh["bank_amplitude_m"]) > float(mLow["bank_amplitude_m"]), "流速提高 → 拍岸幅度增大（%.3f → %.3f m）" % [float(mLow["bank_amplitude_m"]), float(mHigh["bank_amplitude_m"])])

	# 重设起点 → 河道与流速重新锁定
	sys.set_river_start(river, p_start)
	ok(not river.is_flow_unlocked() and river.flow_speed_mps() == 0.0, "重设起点后河道失效、流速重新锁定归零")
	sys.set_river_end(river, p_end)
	var res: Dictionary = sys.build_river_channel(river)
	ok(bool(res.get("ok", false)) and river.is_flow_unlocked(), "重新设置终点并可重建河道解锁")

	# ---------- 4. 风场联动（湖与河）
	lab.selected_id = lake.id
	lab._on_wind_changed(20.0)
	await process_frame
	await process_frame
	var lwLow: Dictionary = sys.get_metrics(lake.id)
	lab._on_wind_changed(85.0)
	await process_frame
	await process_frame
	var lwHigh: Dictionary = sys.get_metrics(lake.id)
	ok(float(lwHigh["wave_height_m"]) > float(lwLow["wave_height_m"]) * 3.0, "风力 20%%→85%%：湖面浪高显著增大（%.3f → %.3f m）" % [float(lwLow["wave_height_m"]), float(lwHigh["wave_height_m"])])
	ok(float(lwHigh["sparkle"]) > float(lwLow["sparkle"]), "风力增大 → 波光强度增大（%.2f → %.2f）" % [float(lwLow["sparkle"]), float(lwHigh["sparkle"])])
	ok(float(lwHigh["bank_impact_speed_mps"]) > float(lwLow["bank_impact_speed_mps"]), "风力增大 → 拍岸速度增大")
	ok(float(lwHigh["wavelength_m"]) > float(lwLow["wavelength_m"]), "风力增大 → 波长增大")

	# 阵风开关
	var g0: float = sys.get_effective_wind01()
	sys.set_gust_enabled(true)
	lab.gust_enabled = true
	await create_timer(0.4).timeout
	var g1: float = sys.get_effective_wind01()
	ok(absf(g1 - g0) > 1e-5 or g1 == 1.0, "阵风开启后有效风级随时间起伏（%.3f → %.3f）" % [g0, g1])

	# ---------- 5. 浏览工具点水面拾取
	lab.active_tool = 0
	lab._on_primary_pressed(screen_of(lab, dig_pt))
	ok(lab.selected_id == lake.id, "浏览模式下点击湖面可选中湖泊")
	ok(lab._flow_slider.editable == false, "选中湖泊时流速滑杆不可编辑")

	print("==== WATER LAB FLOW passed=%d failed=%d ====" % [passed, failed])
	quit(0 if failed == 0 else 1)