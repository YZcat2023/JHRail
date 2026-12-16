extends SceneTree
## GUI / 触屏 / 界面修改器集成测试：
## godot --headless --path . --script res://tests/ui_tests.gd

const USER_TEST_SRC := "user://_jhrail_test_gui_mods_src"
const TEST_STATE := "user://test_gui_mods_state.json"
const BACKUP_FILES := ["user://ui_preferences.json", "user://plugins.json"]

var passed := 0
var failed := 0
var _backup: Dictionary = {}

func ok(cond: bool, label: String) -> void:
	if cond:
		passed += 1
		print("  PASS | " + label)
	else:
		failed += 1
		print("  FAIL | " + label)

func approx(a: float, b: float, eps: float = 0.001) -> bool:
	return absf(a - b) <= eps

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	print("==== JHRail UI / touch / GUI-mod tests ====")
	_backup_user_files()
	_test_theme()
	await _test_hud_and_mods()
	await _test_main_integration()
	_restore_user_files()
	_cleanup_temp_artifacts()
	print("==== RESULT passed=%d failed=%d ====" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _backup_user_files() -> void:
	for path in BACKUP_FILES:
		if FileAccess.file_exists(path):
			_backup[path] = FileAccess.get_file_as_string(path)
		else:
			_backup[path] = null

func _restore_user_files() -> void:
	for path in BACKUP_FILES:
		var v = _backup.get(path, null)
		if v == null:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		else:
			var f := FileAccess.open(path, FileAccess.WRITE)
			if f != null:
				f.store_string(String(v))
				f.close()

func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var da := DirAccess.open(path)
	if da == null:
		return
	da.list_dir_begin()
	var name := da.get_next()
	while name != "":
		if name != "." and name != "..":
			var child := path.path_join(name)
			if da.current_is_dir():
				_remove_tree(child)
			else:
				DirAccess.remove_absolute(child)
		name = da.get_next()
	da.list_dir_end()
	DirAccess.remove_absolute(path)

func _cleanup_temp_artifacts() -> void:
	for path in [TEST_STATE, "user://test_gui_mods_builtin_state.json"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var abs_src := ProjectSettings.globalize_path(USER_TEST_SRC)
	var abs_user := ProjectSettings.globalize_path("user://")
	if abs_src.begins_with(abs_user) and abs_src.get_file().begins_with("_jhrail_test_"):
		_remove_tree(abs_src)

func _test_theme() -> void:
	print("\n[theme] 写实操作台视觉令牌与字体")
	var th := JHRailMillenniumTheme.new()
	ok(th.PRESET_ORDER.size() == 3 and th.PRESET_ORDER.has("vermilion") and th.PRESET_ORDER.has("celadon") and th.PRESET_ORDER.has("blueprint"), "提供三套官方基调")
	ok(th.display_font.font_names[0] == "Noto Sans SC", "标题字体优先 Noto Sans SC Heavy（工业黑体）")
	ok(th.body_font.font_names[0] == "Noto Sans SC", "正文字体优先 Noto Sans SC")
	ok(th.mono_font.font_names[0] == "Bahnschrift", "仪表数字优先 Bahnschrift")
	var v := th.color("vermillion")
	th.set_preset("blueprint")
	ok(not th.color("vermillion").is_equal_approx(v) and th.preset_id == "blueprint", "切换基调即时改变令牌")
	th.set_preset("bad_name")
	ok(th.preset_id == "vermilion", "未知基调回退到胡桃木·老机车台")
	th.set_colors({"ink": Color("010203")})
	ok(th.color("ink").is_equal_approx(Color("010203")), "可覆盖单个令牌")
	th.reset_colors()
	ok(th.color("ink").is_equal_approx(th.PRESETS["vermilion"]["ink"]), "reset_colors 还原官方值")
	var wood_tex := th.material_texture("wood")
	ok(wood_tex.get_width() == 256 and wood_tex.get_height() == 192 and th.color("brass").is_equal_approx(th.PRESETS["vermilion"]["brass"]), "程序化木纹材质与工业材质令牌可用")
	ok(th.panel_style("shell").draw_center == false and th.panel_style("shell").content_margin_left >= 14.0, "写实面板保留木框边距并由自绘材质填充")
	var grabbed := th.slider_grabber_texture(false)
	ok(grabbed.get_width() == 36 and grabbed.get_height() == 36, "触屏滑杆抓柄 36×36 px")
	var made := th.make_theme()
	ok(made.default_font == th.body_font and made.has_stylebox("normal", "Button"), "主题工厂输出完整 Button/Label 主题")

func _find_warning_label(page: Node) -> Label:
	for child in page.get_children():
		if child is PanelContainer:
			for sub in child.find_children("*", "Label", true, false):
				var lab := sub as Label
				if lab.text.begins_with("界面修改器运行完整 GDScript"):
					return lab
	return null

func _test_hud_and_mods() -> void:
	print("\n[hud] 设置中心各页、触屏与布局")
	var win := get_root()
	win.size = Vector2i(1600, 900)
	var hud := JHRailHUD.new()
	win.add_child(hud)
	hud.setup(null)
	await process_frame
	await process_frame
	ok(hud.pages.has("routes") and hud.pages.has("vehicles") and hud.pages.has("plugins"), "设置中心包含 线路 / 车辆 / 插件管理 三页")
	ok(hud.nav_buttons.has("routes") and hud.nav_buttons.has("vehicles") and hud.nav_buttons.has("plugins"), "侧栏三个导航入口就绪")
	ok(hud.route_cards.size() == 3, "线路页提供 3 张预设线卡")

	var routed: Array = []
	hud.route_requested.connect(func(rid: String, sd: int) -> void:
		routed.append({"id": rid, "seed": sd})
	)
	var cyl_btn: Button = hud.route_cards["chengyu_1999"]["button"]
	cyl_btn.pressed.emit()
	ok(routed.size() == 1 and String(routed[0]["id"]) == "chengyu_1999" and int(routed[0]["seed"]) == 19991220, "点按线路卡发出正确 route_requested")

	hud.set_scenery_info(123456, 1.0, 1000, 500)
	ok(hud.scenery_seed_label.text.contains("123456") and hud.scenery_total_label.text.contains("500"), "set_scenery_info 写入种子/实例数")
	var live_density: Array = []
	hud.scenery_density_changed.connect(func(v: float) -> void: live_density.append(v))
	hud._step_density(0.1)
	await create_timer(0.08).timeout
	ok(live_density.size() == 1 and approx(float(live_density[0]), 1.1, 0.001), "密度 + 按钮步进 0.1 并防抖发出信号")
	hud.density_slider.value = 0.85
	await create_timer(0.28).timeout
	ok(live_density.size() == 2 and approx(float(live_density[1]), 0.85, 0.001), "滑杆拖动后防抖发出 0.85")
	hud.update_hud({"speed_kmh": 42.0, "seed": 999, "total_instances": 777, "active_instances": 321, "track_len": 1000.0})
	ok(hud.scenery_seed_label.text.contains("999") and hud.scenery_total_label.text.contains("777") and hud.scenery_total_label.text.contains("321"), "运行中 update_hud 持续刷新景物统计")

	print("\n[signal_ui] 信号页、常驻卡片与事件转发")
	ok(hud.pages.has("signals") and hud.nav_buttons.has("signals") and hud.signal_widget != null and hud.signal_panel != null, "设置中心包含信号页、侧栏入口、HUD 信号卡与信号面板")
	ok(hud.get_ui_control("signal_widget") == hud.signal_widget and hud.get_ui_control("signal_panel") == hud.signal_panel, "信号卡与信号面板注册为可查询控件")
	var sig_occ: Array = []
	var sig_fault: Array = []
	var sig_quick: Array = []
	var sig_ack: Array = []
	hud.signal_manual_occupancy_toggled.connect(func(b: int, o: bool) -> void: sig_occ.append([b, o]))
	hud.signal_lamp_fault_toggled.connect(func(si: int, li: int, f: bool) -> void: sig_fault.append([si, li, f]))
	hud.signal_quick_test_requested.connect(func(kind: String) -> void: sig_quick.append(kind))
	hud.signal_trip_ack_requested.connect(func() -> void: sig_ack.append(true))
	hud.set_overlay_visible(true, "signals")
	await process_frame
	ok(hud.current_page == "signals" and hud.pages["signals"].visible and hud.content_title.text == "信号", "信号页可打开并显示专属标题")
	hud.signal_panel._occ_buttons[1].button_pressed = true
	hud.signal_panel._fault_buttons[2][1].button_pressed = true
	hud.signal_panel.quick_test_requested.emit("yellow")
	hud.signal_panel._ack_btn.pressed.emit()
	ok(sig_occ.size() == 1 and int(sig_occ[0][0]) == 1 and bool(sig_occ[0][1]), "轨道电路占用按钮转发 manual_occupancy_toggled")
	ok(sig_fault.size() == 1 and int(sig_fault[0][0]) == 2 and int(sig_fault[0][1]) == 1 and bool(sig_fault[0][2]), "断丝按钮转发 lamp_fault_toggled")
	ok(sig_quick.size() == 1 and String(sig_quick[0]) == "yellow", "快捷试验转发 quick_test_requested")
	ok(sig_ack.size() == 1, "面板解锁按钮转发 trip_ack_requested")
	var fake_sig := {
		"current_block": 0, "current_block_id": "B1", "trip_active": false, "trip_count": 2, "speed_kmh": 0.0,
		"next": {"index": 1, "signal_id": "T2", "aspect": 1, "aspect_name": "黄灯", "distance": 123.0, "block_id": "B2"},
		"blocks": [{"index": 0, "block_id": "B1", "signal_id": "T1", "range_text": "70–270 m", "reason": "空闲", "aspect": 2, "aspect_name": "绿灯", "train_occupied": false, "manual_occupied": false}],
		"signals": [{"index": 0, "signal_id": "T1", "faults": [false, false, false]}],
	}
	hud.update_hud({"speed_kmh": 0.0, "track_len": 1200.0, "signal": fake_sig})
	ok(String(hud.signal_widget.snapshot.get("next", {}).get("signal_id", "")) == "T2" and hud.signal_panel._cur_block_label.text == "B1" and hud.signal_panel._next_title.text.contains("T2") and hud.signal_panel._next_title.text.contains("黄灯"), "update_hud 同时驱动 HUD 信号卡与信号页实时读数")
	hud.set_overlay_visible(false)

	print("\n[train_diagram] 黑底蓝图、多节编组、559次车次与缩放")
	ok(hud.pages.has("diagram") and hud.nav_buttons.has("diagram") and hud.train_diagram is JHRailTrainDiagram, "设置中心包含运行图页、侧栏入口与自绘控件")
	var diagram := hud.train_diagram
	var di := diagram.get_render_info()
	var bg_col: Color = di["background"]
	var rail_col: Color = di["rail_color"]
	var fill_col: Color = di["train_fill"]
	var active_fill_col: Color = di["active_fill"]
	var viewport_draw: Dictionary = di["viewport_draw"]
	ok(maxf(bg_col.r, maxf(bg_col.g, bg_col.b)) < 0.06, "运行图画布使用近纯黑底色")
	ok(rail_col.b > 0.85 and rail_col.b > rail_col.r * 2.0 and rail_col.b > rail_col.g, "铁路线路使用高饱和纯蓝色令牌")
	ok(int(di["rail_layer_count"]) == 1 and not bool(di["rail_glow"]) and not bool(di["rail_core"]) and int(viewport_draw.get("rail_layers", 0)) == 1, "铁路线路只绘制单层纯蓝线，不带发光、亮芯或包边")
	ok(absf(fill_col.r - fill_col.g) < 0.08 and absf(fill_col.g - fill_col.b) < 0.08 and absf(active_fill_col.r - active_fill_col.g) < 0.08 and absf(active_fill_col.g - active_fill_col.b) < 0.08, "列车填充与当前编组填充均为中性纯灰")
	ok(int(di["train_border_width"]) == 0 and int(di["active_border_width"]) == 0 and int(di["train_shadow_size"]) == 0 and int(di["active_shadow_size"]) == 0 and int(di["car_inner_details"]) == 0 and int(viewport_draw.get("car_border_width", -1)) == 0 and int(viewport_draw.get("car_shadow_size", -1)) == 0 and int(viewport_draw.get("car_inner_details", -1)) == 0, "每节车厢只使用纯灰填充，无描边、阴影或内部装饰")
	ok(int(di["train_corner_radius"]) >= 2 and int(di["train_corner_radius"]) <= 10 and int(di["active_corner_radius"]) >= 2 and int(di["active_corner_radius"]) <= 10 and bool(di["viewport_clipped"]), "每节车厢是独立小圆角矩形，地图子层按图框裁剪")
	ok(float(di["active_car_gap_px"]) > 0.0 and float(di["active_car_gap_px"]) <= float(di["active_car_length_px"]) * JHRailTrainDiagram.CAR_GAP_RATIO + 0.01 and float(di["planned_car_gap_px"]) > 0.0 and float(di["planned_car_gap_px"]) <= float(di["planned_car_length_px"]) * JHRailTrainDiagram.CAR_GAP_RATIO + 0.01, "编组内车间隙收紧至车长的 %.0f%%，相靠但不重叠" % (JHRailTrainDiagram.CAR_GAP_RATIO * 100.0))
	ok(int(di["world_points"]) == JHRailTrainDiagram.SAMPLE_COUNT and int(di["train_count"]) == JHRailTrainDiagram.PLANNED_TRAIN_COUNT + 1, "图定编组 + 当前驾驶编组均已生成（共 %d 列）" % int(di["train_count"]))
	ok(String(di["train_number"]) == "559" and String(di["train_number_label"]) == "559次", "当前驾驶编组暴露正式车次属性 559次")
	var train_rows: Array = di["trains"]
	var planned_rows := 0
	var unique_numbers := {}
	var all_planned_multi_car := true
	var active_row: Dictionary = {}
	for item in train_rows:
		var row: Dictionary = item
		if bool(row.get("active", false)):
			active_row = row
		else:
			planned_rows += 1
			unique_numbers[String(row.get("train_number", ""))] = true
			if String(row.get("train_number_label", "")) == "" or int(row.get("car_count", 0)) <= 1:
				all_planned_multi_car = false
	ok(planned_rows == JHRailTrainDiagram.PLANNED_TRAIN_COUNT and unique_numbers.size() == JHRailTrainDiagram.PLANNED_TRAIN_COUNT and all_planned_multi_car, "图定 %d 列均为带独立车次的多节真实编组" % planned_rows)
	ok(not active_row.is_empty() and String(active_row.get("train_number", "")) == "559" and int(active_row.get("car_count", 0)) == 4, "当前驾驶编组为 559次，由 4 节独立车厢组成")
	ok(approx(float(di["zoom"]), 1.0, 0.001) and int(di["zoom_percent"]) == 100 and diagram.zoom_label.text == "100%" and diagram.mouse_filter == Control.MOUSE_FILTER_STOP, "运行图默认 100% 适应全图，并可接收缩放输入")
	ok(diagram.zoom_out_button.custom_minimum_size.y >= 52.0 and diagram.zoom_in_button.custom_minimum_size.y >= 52.0 and diagram.zoom_reset_button.custom_minimum_size.y >= 52.0, "缩小 / 放大 / 适应三个缩放按钮达到 52px 触控高度")
	diagram.zoom_in_button.pressed.emit()
	var z_in := diagram.get_render_info()
	ok(approx(float(z_in["zoom"]), 1.5, 0.001) and diagram.zoom_label.text == "150%" and float(z_in["geometry_scale"]) > float(di["geometry_scale"]) * 1.49 and float(z_in["active_car_length_px"]) > float(di["active_car_length_px"]) * 1.49, "放大按钮同步放大轨道几何和每节车厢尺寸，而非只改文字")
	diagram.zoom_reset_button.pressed.emit()
	var z_reset := diagram.get_render_info()
	var reset_pan: Vector2 = z_reset["pan"]
	ok(approx(float(z_reset["zoom"]), 1.0, 0.001) and reset_pan.length() < 0.001 and approx(float(z_reset["geometry_scale"]), float(di["geometry_scale"]), 0.01), "适应按钮复位 100% 与平移偏移")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	wheel.position = diagram.get_plot_rect().get_center()
	diagram._gui_input(wheel)
	var z_wheel := diagram.get_render_info()
	ok(float(z_wheel["zoom"]) > 1.1 and diagram.zoom_label.text == "%d%%" % int(round(float(z_wheel["zoom"]) * 100.0)), "滚轮向上可放大画布并刷新百分比 (%s)" % diagram.zoom_label.text)
	diagram.set_zoom(99.0)
	var z_max := diagram.get_render_info()
	diagram.set_zoom(0.01)
	var z_min := diagram.get_render_info()
	ok(approx(float(z_max["zoom"]), JHRailTrainDiagram.MAX_ZOOM, 0.001) and approx(float(z_min["zoom"]), JHRailTrainDiagram.MIN_ZOOM, 0.001), "缩放限制在 %.0f%%–%.0f%% 范围" % [JHRailTrainDiagram.MIN_ZOOM * 100.0, JHRailTrainDiagram.MAX_ZOOM * 100.0])
	diagram.set_zoom(2.0)
	var drag_origin: Vector2 = diagram.get_plot_rect().get_center()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = drag_origin
	diagram._gui_input(press)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(32.0, -24.0)
	motion.position = drag_origin + motion.relative
	diagram._gui_input(motion)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = motion.position
	diagram._gui_input(release)
	var z_pan := diagram.get_render_info()
	var panned: Vector2 = z_pan["pan"]
	ok(panned.distance_to(Vector2(32.0, -24.0)) < 0.01 and not diagram._dragging, "按住画布拖拽可平移查看局部并正确结束拖动 (pan=%s)" % str(panned))
	diagram.reset_view()
	diagram.set_route_info({"route_id": "chengyu_1999", "code": "CY-1999", "name": "成渝·山城探索线", "seed": 19991220, "length": 1200.0})
	diagram.update_state({"s": 300.0, "track_len": 1200.0, "speed_kmh": 42.0, "hour": "15:40"})
	await process_frame
	var di2 := diagram.get_render_info()
	ok(int(di2["seed"]) == 19991220 and String(di2["route_id"]) == "chengyu_1999" and String(di2["clock"]) == "15:40" and approx(float(di2["active_progress"]), 0.25, 0.002), "运行图同步线路种子、时钟与当前列车 25%% 进度")
	ok(approx(float(di2["zoom"]), 1.0, 0.001), "切换线路后运行图自动回到适应全图")
	diagram.update_state({"s": 300.0, "track_len": 1200.0, "speed_kmh": 42.0, "hour": "15:40", "train_number": "K27", "vehicle_count": 6})
	var di_named := diagram.get_render_info()
	ok(String(di_named["train_number_label"]) == "K27次" and int(di_named["active_car_count"]) == 6 and String((di_named["trains"] as Array).back().get("train_number_label", "")) == "K27次", "实时状态可把编组车次与车辆数同步到当前列车记录")
	diagram.update_state({"s": 300.0, "track_len": 1200.0, "speed_kmh": 42.0, "hour": "15:40", "train_number": "559", "vehicle_count": 4})
	var key_m := InputEventKey.new()
	key_m.keycode = KEY_M
	key_m.pressed = true
	hud._input(key_m)
	await process_frame
	await process_frame
	ok(hud.overlay.visible and hud.current_page == "diagram" and hud.pages["diagram"].visible and hud.content_title.text == "列车运行图", "M 键可直达运行图并显示专属标题")
	ok(not hud.pages["routes"].visible and not hud.pages["signals"].visible and not hud.pages["vehicles"].visible and not hud.pages["plugins"].visible, "运行图显示时其余页面全部隐藏")
	var drect := diagram.get_global_rect()
	ok(drect.size.x > 600.0 and drect.size.y > 300.0, "1600×900 下运行图画布占据主内容区 (%.0f×%.0f)" % [drect.size.x, drect.size.y])
	hud._input(key_m)
	await process_frame
	ok(not hud.overlay.visible, "再按 M 返回驾驶")
	print("\n[weather_panel] 时刻控件对外暴露")
	var wm := WeatherModel.new(5, 15.5)
	var wp := WeatherPanel.new()
	win.add_child(wp)
	wp.set_theme_ref(hud.theme)
	wp.setup(wm)
	wp.set_panel_visible(true)
	await process_frame
	ok(wp != null and wp.time_slider != null and wp.visible, "天气调节面板已创建并显示时刻滑杆")
	ok(approx(wp.time_slider.max_value, 1440.0, 0.001) and approx(wp.time_slider.step, 1.0, 0.001), "时刻滑杆范围 0–1440 分钟、步进 1 分钟")
	ok(wp._time_value_label.text == "15:30", "初始时刻按 HH:MM 显示 (%s)" % wp._time_value_label.text)
	wp.time_slider.value = 22.0 * 60.0 + 15.0
	ok(approx(wm.time_hours, 22.25, 0.001) and wp._time_value_label.text == "22:15", "拖动滑杆写入 WeatherModel 时刻 (%s)" % wp._time_value_label.text)
	var scale_before := wm.time_scale
	wp.time_slider.drag_started.emit()
	ok(approx(wm.time_scale, 0.0, 0.0001), "拖动期间暂停时间流逝")
	wp.time_slider.value = 360.0
	ok(approx(wm.time_hours, 6.0, 0.001), "拖动中松写目标时刻")
	wm.set_time(13.0)
	wp.refresh()
	ok(approx(wp.time_slider.value, 360.0, 0.5), "拖动期间 refresh 不回拽滑杆抓柄")
	wp.time_slider.drag_ended.emit(true)
	ok(approx(wm.time_scale, scale_before, 0.0001) and approx(wm.time_hours, 13.0, 0.001), "松手恢复原时间流速")
	wp.refresh()
	ok(approx(wp.time_slider.value, 780.0, 0.5) and wp._time_value_label.text == "13:00", "恢复后滑杆与 HH:MM 同步 (%s)" % wp._time_value_label.text)
	wp.queue_free()

	var cam_reqs: Array = []
	hud.camera_mode_requested.connect(func(m: int) -> void: cam_reqs.append(m))
	hud.camera_buttons[1].button_pressed = true
	ok(cam_reqs.size() == 1 and int(cam_reqs[0]) == 1, "视角分段按钮发出 camera_mode_requested")
	hud.set_camera_mode(2)
	ok(hud.camera_buttons[2].button_pressed and hud._camera_mode == 2, "set_camera_mode 同步按钮选中状态")

	hud.set_overlay_visible(true, "plugins")
	hud.gui_mod_tab_button.button_pressed = true
	ok(hud.gui_mod_page.visible and not hud.content_plugin_page.visible, "插件管理可切到界面风格修改器子页")
	var warn_l := _find_warning_label(hud.gui_mod_page)
	ok(warn_l != null and warn_l.custom_minimum_size.y >= 48.0, "GDScript 安全提示位于 warning 面板内且高度足够")
	hud.content_tab_button.button_pressed = true
	ok(hud.content_plugin_page.visible and not hud.gui_mod_page.visible, "插件管理可切回内容插件子页")

	hud.set_overlay_visible(false)
	hud.set_touch_drive_enabled(true, false)
	var touch_events: Array = []
	hud.touch_drive_toggled.connect(func(v: bool) -> void: touch_events.append(v))
	hud.touch_toggle_button.pressed.emit()
	ok(touch_events.size() == 1 and bool(touch_events[0]) == false and not hud.drive_touch_panel.visible, "车辆页按钮可关闭触屏驾驶面板")
	hud.touch_toggle_button.pressed.emit()
	ok(touch_events.size() == 2 and bool(touch_events[1]) == true and hud.drive_touch_panel.visible, "再次点按恢复触屏驾驶面板")

	var sim := TrainSim.new()
	sim.throttle = 0.0
	sim.brake = 0.0
	hud.set_overlay_visible(false)
	hud._release_touch_actions()
	hud._on_touch_hold("throttle_up", true)
	hud.apply_touch_driving(1.0, sim)
	ok(approx(sim.throttle, 0.55, 0.001), "按住牵引+ 1 秒使牵引升至 0.55")
	hud._on_touch_hold("throttle_up", false)
	hud._on_touch_hold("brake_up", true)
	hud.apply_touch_driving(1.0, sim)
	ok(approx(sim.brake, 0.85, 0.001), "按住制动+ 1 秒使制动升至 0.85")
	hud._on_touch_hold("emergency", true)
	ok(hud.is_touch_emergency_held(), "按住紧急键触发触屏紧急状态")
	var horn_events: Array = []
	hud.horn_requested.connect(func() -> void: horn_events.append(true))
	hud._on_touch_tap("horn")
	ok(horn_events.size() == 1, "点按触屏喇叭键发出 horn_requested")
	hud.set_overlay_visible(true, "routes")
	ok(not hud.is_touch_emergency_held(), "打开控制中心自动释放触屏按键")
	var thr_before := sim.throttle
	hud.apply_touch_driving(1.0, sim)
	ok(approx(sim.throttle, thr_before, 0.0001), "控制中心打开时触屏驾驶不生效")
	hud.set_overlay_visible(false)
	hud._release_touch_actions()

	# 等布局稳定后检查热区与底部提示条
	win.size = Vector2i(1600, 900)
	await process_frame
	await process_frame
	var bad_buttons: Array = []
	for node in hud.find_children("*", "Button", true, false):
		var b := node as Button
		if b.custom_minimum_size.y < 52.0:
			bad_buttons.append("%s(%.0f)" % [b.name, b.custom_minimum_size.y])
	ok(bad_buttons.is_empty(), "全部按钮触控最小高度 ≥ 52px（不合规: %s）" % str(bad_buttons))
	ok(hud.density_slider.custom_minimum_size.y >= 56.0 and hud.density_minus_btn.custom_minimum_size.x >= 54.0, "滑杆行与加减按钮达到触屏尺寸")

	var hr := hud.help_panel.get_global_rect()
	var sr := hud.speed_panel.get_global_rect()
	var tr := hud.drive_touch_panel.get_global_rect()
	ok(hud.help_panel.visible and hr.position.x >= sr.end.x - 0.5 and hr.end.x <= tr.position.x + 0.5, "1600×900 下底部提示条不压速度卡/触屏面板 help=(%.0f..%.0f) speed_end=%.0f touch=%.0f" % [hr.position.x, hr.end.x, sr.end.x, tr.position.x])
	win.size = Vector2i(1280, 720)
	await process_frame
	await process_frame
	hr = hud.help_panel.get_global_rect()
	sr = hud.speed_panel.get_global_rect()
	tr = hud.drive_touch_panel.get_global_rect()
	ok(hud.help_panel.visible and hr.position.x >= sr.end.x - 0.5 and hr.end.x <= tr.position.x + 0.5 and hud.help_label.text == hud.HELP_COMPACT, "1280×720 下提示条转紧凑模式且不重叠")
	win.size = Vector2i(1024, 768)
	await process_frame
	await process_frame
	ok(not hud.help_panel.visible, "1024 宽下隐藏底部提示条避免遮挡")
	win.size = Vector2i(1600, 900)
	await process_frame
	await process_frame

	# 主题刷新
	var refresh_calls: Array = []
	hud.theme_refreshed.connect(func() -> void: refresh_calls.append(true))
	hud.get_gui_mod_context().set_color("vermillion", Color("2468ac"))
	ok(hud.theme.color("vermillion").is_equal_approx(Color("2468ac")) and refresh_calls.size() >= 1, "context.set_color 触发整套界面主题刷新")
	hud.set_theme_preset("celadon", false)
	ok(hud.theme.preset_id == "celadon" and hud.theme.color("vermillion").is_equal_approx(hud.theme.PRESETS["celadon"]["vermillion"]), "切换官方基调后可重算主题")
	hud.set_theme_preset("vermilion", false)

	print("\n[gui_mods] 界面风格修改器生命周期与完整 GDScript")
	_cleanup_temp_artifacts()
	var user_mod_dir := USER_TEST_SRC.path_join("custom_user")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(user_mod_dir))
	var mf := FileAccess.open(user_mod_dir.path_join("plugin.json"), FileAccess.WRITE)
	mf.store_string(JSON.stringify({
		"id": "custom_user", "name": "用户目录示例", "version": "0.2.0", "api_version": 1,
		"entry": "mod.gd", "dependencies": [], "default_enabled": true,
	}))
	mf.close()
	var uf := FileAccess.open(user_mod_dir.path_join("mod.gd"), FileAccess.WRITE)
	uf.store_string("""extends JHRailGuiMod

func on_attach(context: JHRailGuiContext) -> void:
\tcontext.set_color("blue", Color("223344"))
\tvar sw := ColorRect.new()
\tsw.name = "UserSwatch"
\tsw.mouse_filter = Control.MOUSE_FILTER_IGNORE
\tvar slot := context.get_slot("hud_decor")
\tif slot != null:
\t\tslot.add_child(sw)
""")
	uf.close()

	var mgr := JHRailGuiModManager.new()
	win.add_child(mgr)
	hud.attach_gui_mods(mgr)
	mgr.setup(PackedStringArray(["res://tests/fixtures/gui_mods", USER_TEST_SRC]), hud.get_gui_mod_context(), TEST_STATE)
	mgr.save_enabled = true
	mgr.scan_and_attach()
	await process_frame
	var order: Array = mgr.load_order
	ok(order.has("alpha") and order.has("beta") and order.has("gamma") and order.has("custom_user"), "扫描到项目夹具与模拟用户目录修改器")
	ok(order.find("alpha") < order.find("beta") and order.find("beta") < order.find("gamma"), "依赖拓扑排序 alpha → beta → gamma")
	ok(bool(mgr.mods["custom_user"]["source"] == "用户目录") and bool(mgr.mods["custom_user"]["valid"]), "user:// 自定义目录修改器可被发现")
	var cycle_err := " ".join(PackedStringArray(mgr.mods["cycle_a"]["errors"] + mgr.mods["cycle_b"]["errors"]))
	ok(not bool(mgr.mods["cycle_a"]["valid"]) and not bool(mgr.mods["cycle_b"]["valid"]) and cycle_err.contains("循环依赖"), "循环依赖被诊断并标为无效")
	ok(not bool(mgr.mods["missing_dep"]["valid"]) and " ".join(PackedStringArray(mgr.mods["missing_dep"]["errors"])).contains("缺少依赖"), "缺失依赖被诊断")
	ok(not bool(mgr.mods["bad_json"]["valid"]) and " ".join(PackedStringArray(mgr.mods["bad_json"]["errors"])).contains("JSON"), "损坏 JSON 被诊断")
	ok(not bool(mgr.mods["wrong_base"]["valid"]) and " ".join(PackedStringArray(mgr.mods["wrong_base"]["errors"])).contains("JHRailGuiMod"), "未继承 JHRailGuiMod 的入口拒绝启用")
	ok(mgr.enabled_count() == 4, "默认启用 alpha/beta/gamma 与用户修改器（4 个）")

	var ctx := hud.get_gui_mod_context()
	ok(ctx.get_color("vermillion").is_equal_approx(Color("1a2b3c")), "alpha 覆盖 vermillion 令牌生效")
	ok(ctx.get_color("gold").is_equal_approx(Color("4d5e6f")), "beta 层叠覆盖 gold 令牌生效")
	ok(ctx.get_color("blue").is_equal_approx(Color("223344")), "用户修改器覆盖 blue 令牌生效")
	ok(hud.overlay_decor_slot.has_node("AlphaSwatch") and hud.sidebar_decor_slot.has_node("BetaSwatch") and hud.plugins_extra_slot.has_node("GammaSwatch") and hud.hud_decor_slot.has_node("UserSwatch"), "修改器节点挂入各语义槽位")
	var alpha_inst = mgr.mods["alpha"]["instance"]
	ok(alpha_inst != null and int(alpha_inst.attach_count) == 1, "完整 GDScript 入口 on_attach 已执行")
	mgr.notify_route_changed({"route_id": "chengyu_1999"})
	mgr.notify_vehicle_changed({"camera_mode": 1})
	mgr.notify_ui_event("page_changed", {"page": "vehicles"})
	ok(int(alpha_inst.route_count) == 1 and int(alpha_inst.vehicle_count) == 1 and (alpha_inst.events as Array).size() == 1 and String(alpha_inst.events[0]["name"]) == "page_changed", "路线、车辆与界面事件钩子全部送达")
	ok(ctx.get_color("warning").is_equal_approx(Color("fedcba")), "事件钩子内 context.set_color 归属到当前修改器并生效")

	hud.set_overlay_visible(true, "plugins")
	hud._set_plugin_subtab("mods", false)
	await process_frame
	ok(hud.gui_mod_box.get_child_count() == mgr.mods.size(), "插件页卡片数量与扫描结果一致（%d）" % mgr.mods.size())
	var bad_dyn: Array = []
	for node in hud.gui_mod_box.find_children("*", "Button", true, false):
		var b := node as Button
		if b.custom_minimum_size.y < 52.0:
			bad_dyn.append(b.name)
	ok(bad_dyn.is_empty(), "动态生成的修改器启停按钮也 ≥ 52px")
	hud.set_overlay_visible(false)

	ok(mgr.set_enabled("alpha", false), "可停用 alpha")
	ok(not bool(mgr.mods["alpha"]["enabled"]) and not bool(mgr.mods["beta"]["enabled"]) and not bool(mgr.mods["gamma"]["enabled"]), "停用 alpha 级联停用 beta/gamma")
	ok(bool(mgr.mods["custom_user"]["enabled"]) and mgr.enabled_count() == 1, "级联停用不影响独立用户修改器")
	ok(not hud.overlay_decor_slot.has_node("AlphaSwatch") and not hud.sidebar_decor_slot.has_node("BetaSwatch") and not hud.plugins_extra_slot.has_node("GammaSwatch"), "停用时自动清理槽位新增节点")
	ok(int(alpha_inst.detach_count) == 1, "on_detach 被调用一次")
	ok(ctx.get_color("vermillion").is_equal_approx(hud.theme.PRESETS[hud.theme.preset_id]["vermillion"]) and ctx.get_color("gold").is_equal_approx(hud.theme.PRESETS[hud.theme.preset_id]["gold"]) and ctx.get_color("warning").is_equal_approx(hud.theme.PRESETS[hud.theme.preset_id]["warning"]), "停用后还原被覆盖的视觉令牌（含事件钩子内覆盖）")
	ok(ctx.get_color("blue").is_equal_approx(Color("223344")), "未停用的用户修改器令牌仍保留")

	ok(mgr.set_enabled("gamma", true), "启用 gamma 自动补齐依赖")
	ok(bool(mgr.mods["alpha"]["enabled"]) and bool(mgr.mods["beta"]["enabled"]) and bool(mgr.mods["gamma"]["enabled"]), "依赖 alpha/beta 被自动启用")
	ok(ctx.get_color("vermillion").is_equal_approx(Color("1a2b3c")) and ctx.get_color("gold").is_equal_approx(Color("4d5e6f")), "重新启用后层叠令牌恢复")
	ok(hud.overlay_decor_slot.has_node("AlphaSwatch") and hud.sidebar_decor_slot.has_node("BetaSwatch") and hud.plugins_extra_slot.has_node("GammaSwatch"), "重新启用后节点重新挂入槽位")
	var alpha_re = mgr.mods["alpha"]["instance"]
	ok(alpha_re != null and alpha_re != alpha_inst and int(alpha_re.attach_count) == 1, "热启用创建新实例并重新执行 on_attach")

	ok(mgr.set_enabled("beta", false), "可单独停用中间层 beta")
	ok(bool(mgr.mods["alpha"]["enabled"]) and not bool(mgr.mods["beta"]["enabled"]) and not bool(mgr.mods["gamma"]["enabled"]), "停用 beta 只级联 gamma，保留其依赖 alpha")
	ok(ctx.get_color("vermillion").is_equal_approx(Color("1a2b3c")) and ctx.get_color("gold").is_equal_approx(hud.theme.PRESETS[hud.theme.preset_id]["gold"]), "中间层停用后重新叠加剩余令牌")

	# 持久化到独立测试状态文件，不触碰真实 user://gui_mods.json
	ok(FileAccess.file_exists(TEST_STATE), "启停状态写入独立状态文件")
	var mgr2 := JHRailGuiModManager.new()
	win.add_child(mgr2)
	mgr2.setup(PackedStringArray(["res://tests/fixtures/gui_mods", USER_TEST_SRC]), hud.get_gui_mod_context(), TEST_STATE)
	mgr2.scan_and_attach()
	ok(bool(mgr2.mods["alpha"]["enabled"]) and not bool(mgr2.mods["beta"]["enabled"]) and not bool(mgr2.mods["gamma"]["enabled"]) and bool(mgr2.mods["custom_user"]["enabled"]), "新实例从状态文件恢复启停结果")
	mgr2.queue_free()
	mgr.queue_free()

	print("\n[builtin_mods] 项目内置完整 GDScript 示例")
	hud.gui_mods = null
	var mgr3 := JHRailGuiModManager.new()
	win.add_child(mgr3)
	hud.attach_gui_mods(mgr3)
	mgr3.setup(PackedStringArray(["res://plugins/gui_mods"]), hud.get_gui_mod_context(), "user://test_gui_mods_builtin_state.json")
	mgr3.save_enabled = false
	mgr3.scan_and_attach()
	ok(mgr3.mods.size() == 2 and mgr3.valid_count() == 2 and mgr3.enabled_count() == 0, "内置目录发现 2 个有效修改器，_template 被忽略且默认全关")
	ok(mgr3.mods.has("signal_glow") and mgr3.mods.has("blue_moment"), "内置 signal_glow / blue_moment 均已加载")
	var hud_before := hud.hud_decor_slot.get_child_count()
	var ov_before := hud.overlay_decor_slot.get_child_count()
	ok(mgr3.set_enabled("signal_glow", true), "signal_glow 可热启用")
	await process_frame
	ok(hud.hud_decor_slot.get_child_count() == hud_before + 1 and hud.overlay_decor_slot.get_child_count() == ov_before + 1, "signal_glow 在两个语义槽位挂载自绘信号控件")
	ok(ctx.get_color("vermillion").is_equal_approx(Color("c24e36")) and ctx.get_color("cyan").is_equal_approx(Color("b1cec4")), "signal_glow 令牌覆盖生效")
	mgr3.notify_ui_event("page_changed", {"page": "vehicles"})
	ok(ctx.get_color("gold").is_equal_approx(Color("e7bd73")), "signal_glow 事件钩子内动态改色生效")
	ok(mgr3.set_enabled("signal_glow", false), "signal_glow 可热停用")
	await process_frame
	ok(hud.hud_decor_slot.get_child_count() == hud_before and hud.overlay_decor_slot.get_child_count() == ov_before, "signal_glow 停用后槽位节点自动清理")
	ok(ctx.get_color("vermillion").is_equal_approx(hud.theme.PRESETS[hud.theme.preset_id]["vermillion"]) and ctx.get_color("gold").is_equal_approx(hud.theme.PRESETS[hud.theme.preset_id]["gold"]), "signal_glow 停用后令牌还原")
	ok(mgr3.set_enabled("blue_moment", true), "blue_moment 可热启用")
	await process_frame
	ok(ctx.get_color("paper").is_equal_approx(Color("152334")) and ctx.get_color("jade").is_equal_approx(Color("a1c2d1")), "blue_moment 蓝钢夜班令牌覆盖生效")
	ok(hud.overlay_decor_slot.get_child_count() == ov_before + 1, "blue_moment 挂载动态夜班波形仪自绘控件")
	ok(mgr3.set_enabled("blue_moment", false), "blue_moment 可热停用")
	await process_frame
	ok(hud.overlay_decor_slot.get_child_count() == ov_before and ctx.get_color("paper").is_equal_approx(hud.theme.PRESETS[hud.theme.preset_id]["paper"]), "blue_moment 停用后节点与令牌还原")
	mgr3.queue_free()
	hud.queue_free()
	await process_frame
	await process_frame

func _test_main_integration() -> void:
	print("\n[main] 线路重建 / 车辆操作真实联动")
	var packed := load("res://main.tscn") as PackedScene
	var main = packed.instantiate()
	get_root().add_child(main)
	await process_frame
	await process_frame
	ok(main.hud != null and main.gui_mods != null and main.track != null, "主场景完成世界、HUD 与修改器管理器装配")
	ok(main.signal_system != null and main.signal_system.signal_entries.size() == 6 and main.hud.signal_widget.snapshot.has("next"), "主场景装配 6 架三维信号机并把闭塞快照送入 HUD")
	main.train_sim.set_state(0.0, 0.0)
	main._on_signal_quick_test_requested("red")
	var red_b: float = float(main.signal_system.signalling.signal_boundary(0))
	main.train_sim.throttle = 0.6
	main.train_sim.brake = 0.0
	main.train_sim.emergency = false
	main.train_sim.set_state(red_b - 0.02, 6.0)
	main._sim_accum = 0.0
	main._process(1.0 / 60.0)
	ok(main.signal_system.is_trip_active() and main.signal_system.last_trip.get("signal_id", "") == "T1" and main.train_sim.emergency and approx(main.train_sim.throttle, 0.0, 0.001), "主循环越过红灯后自动记录冒进、牵引归零并施加紧急制动")
	main.train_sim.throttle = 0.7
	main.train_sim.emergency = false
	main._sim_accum = 0.0
	main._process(1.0 / 60.0)
	ok(main.signal_system.is_trip_active() and main.train_sim.emergency and approx(main.train_sim.throttle, 0.0, 0.001), "冒进停车状态在后续帧持续强制紧急制动，不被普通牵引输入覆盖")
	ok(not main._ack_signal_trip(), "未停稳时主场景拒绝冒进解锁")
	main.train_sim.set_state(main.train_sim.s, 0.0)
	ok(main._ack_signal_trip() and not main.signal_system.is_trip_active() and not main.train_sim.emergency, "停稳后主场景解锁冒进并恢复牵引控制")
	main._on_signal_quick_test_requested("clear")
	main.train_sim.reset()
	main.signal_system.reset_runtime(0.0, main.train_sim.train_length_m)
	var tn = main.train_node
	ok(tn.engine_player != null and tn.engine_player.stream is AudioStreamWAV and tn.engine_player.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "主场景装配循环引擎音频播放器")
	ok(tn.horn_player != null and tn.horn_player.stream != null and tn.blow_horn() and tn.is_horn_playing(), "主场景可触发喇叭一次性播放")
	main._on_horn_requested()
	ok(tn.horn_player.playing, "HUD 喇叭请求可路由到列车喇叭")
	var idle_pitch: float = tn.engine_player.pitch_scale
	var idle_db: float = tn.engine_player.volume_db
	main.train_sim.throttle = 1.0
	main.train_sim.set_state(400.0, 25.0)
	tn._update_engine_audio(1.0)
	ok(tn.engine_player.pitch_scale > idle_pitch and tn.engine_player.volume_db > idle_db, "引擎音高与音量随速度/牵引提升 (%.2f→%.2f, %.1f→%.1fdB)" % [idle_pitch, tn.engine_player.pitch_scale, idle_db, tn.engine_player.volume_db])
	main.train_sim.throttle = 0.0
	main.train_sim.set_state(0.0, 0.0)
	tn._update_engine_audio(1.0)

	var cy_stats := JHCatalog.route_stats(19991220)
	main._apply_route_choice("chengyu_1999", 19991220)
	await process_frame
	var expected_sc := int(hash("jhrail-route-scenery-%d" % 19991220) & 0x7fffffff)
	ok(main.current_route_id == "chengyu_1999" and main.track_seed == 19991220, "线路切换更新 route_id 与 track_seed")
	ok(approx(main.track.length, float(cy_stats["length"]), 0.01) and is_instance_valid(main.track_nodes["root"]) and main.terrain != null, "切换后线形/地形/轨道节点真实重建")
	ok(main.signal_system != null and main.signal_system.signal_entries.size() == 6 and approx(main.signal_system.signalling.track_length, main.track.length, 0.01), "切换线路后 6 架信号机与闭塞分区同步重建")
	ok(main.current_scenery_seed == expected_sc and int(main.scenery.get_stats()["total_instances"]) > 0, "切换后景物按线路确定性种子重生成")
	ok(approx(main.train_sim.s, 0.0, 0.001) and approx(main.train_sim.v, 0.0, 0.001), "切换线路后列车回段清零")
	ok(main.hud.route_hero_name.text == "成渝·山城探索线" and main.hud.route_hero_code.text.contains("19991220"), "HUD 线路 Hero 同步更新")
	ok(main.hud.scenery_seed_label.text.contains(str(expected_sc)), "HUD 景物种子实时同步")
	ok(int(main.hud.train_diagram.get_render_info()["seed"]) == 19991220 and String(main.hud.train_diagram.get_render_info()["route_id"]) == "chengyu_1999", "线路切换后运行图蓝色线路按新种子重算")
	var main_diag: Dictionary = main.hud.train_diagram.get_render_info()
	ok(main.train_sim.consist.train_number == "559" and String(main_diag["train_number_label"]) == "559次" and int(main_diag["active_car_count"]) == main.train_sim.consist.vehicles.size() and (main_diag["trains"] as Array).size() == JHRailTrainDiagram.PLANNED_TRAIN_COUNT + 1, "主场景编组的 559次车次与 4 节车厢同步进入运行图")

	main._apply_route_choice("guangnan_2001", 20010101)
	await process_frame
	ok(main.current_route_id == "guangnan_2001" and main.track_seed == 20010101 and main.hud.route_hero_name.text == "粤海·南国晨光线", "第二次切换线路仍完整生效")
	main._on_scenery_density_changed(0.55)
	ok(approx(float(main.scenery_overrides["density"]), 0.55, 0.001) and main.hud.density_value_label.text == "0.55×", "密度变更驱动景物重生成并回写 UI")

	main._on_camera_mode_requested(1)
	ok(main.cam_rig.mode == 1 and main.hud._camera_mode == 1 and main.hud.camera_buttons[1].button_pressed, "视角控制联动 CameraRig 与设置中心按钮")
	main.hud.set_overlay_visible(false)
	main.hud.touch_toggle_button.pressed.emit()
	ok(not main.hud.drive_touch_panel.visible, "车辆页触屏开关联动 HUD 面板")
	main.hud.touch_toggle_button.pressed.emit()
	ok(main.hud.drive_touch_panel.visible, "触屏开关可再次恢复")

	main.train_sim.throttle = 0.7
	main.train_sim.brake = 0.3
	main.train_sim.set_state(180.0, 12.0)
	main._on_signal_quick_test_requested("red")
	var main_red: Dictionary = main.signal_system.build_snapshot(main.train_sim.s, main.train_sim.speed_kmh()).get("next", {})
	ok(int(main_red.get("aspect", -1)) == BlockSignalling.Aspect.RED, "主场景「前方红灯试验」把下一架通过信号机设为红灯")
	main._on_train_reset_requested()
	ok(approx(main.train_sim.s, 0.0, 0.001) and approx(main.train_sim.v, 0.0, 0.001) and approx(main.train_sim.throttle, 0.0, 0.001) and approx(main.train_sim.brake, 0.0, 0.001), "回段重置清零状态、牵引与制动")
	ok(not main.signal_system.is_trip_active() and main.signal_system.trip_count == 0 and main.signal_system.signalling.manual_occupied.count(1) == 0, "回段重置同步清除信号试验占用与冒进状态")
	await _test_camera_orbit_interior(main)
	main.queue_free()
	await process_frame
	await process_frame

func _test_camera_orbit_interior(main) -> void:
	print("\n[camera] 环绕视角 / 点击选车 / 长按入车 / 极简内饰")
	var rig: CameraRig = main.cam_rig
	var cam: Camera3D = rig.cam
	var node = main.train_node
	var n: int = node.vehicle_count()
	ok(JHCatalog.CAMERA_MODES.size() == 5 and CameraRig.MODE_NAMES.size() == 5, "视角目录包含 5 种视角")
	ok(main.hud.camera_buttons.has(3) and main.hud.camera_buttons.has(4), "车辆页视角列表生成环绕 / 车内按钮")
	ok(n == 4, "默认编组 4 辆可拾取车辆 (%d)" % n)

	# --- 车辆插件节点 / 三档车灯光效 / 转向架、轮对、雨刷、受电弓 ---
	ok(node.model_loaded and String(node.model_info.get("model_name", "")) == "SS1", "SS1 插件 GLB 已加载且型号名为 SS1")
	var parts: Dictionary = node.model_info.get("plugin_parts", {})
	ok(int(parts.get("bogey", 0)) == 2 and int(parts.get("wheel", 0)) == 6 and int(parts.get("wiper", 0)) == 4 and int(parts.get("pantograph", 0)) == 2, "插件节点齐全: bogey=2 wheel=6 wiper=4 pantograph=2 (%s)" % str(parts))
	ok(int(parts.get("light_l", 0)) == 2 and int(parts.get("light_m", 0)) == 8 and int(parts.get("light_s", 0)) == 0, "三档灯命名统计: light_l=2 light_m=8 light_s=0")
	ok(node.headlights.size() == 5 and node.tail_lights.size() == 5, "按 light_l/light_m 节点区分前照灯 5 盏与车尾尾灯 5 盏 (前 %d / 尾 %d)" % [node.headlights.size(), node.tail_lights.size()])
	var tier_counts := {}
	var light_pos_ok := true
	var light_dir_ok := true
	var light_scale_ok := true
	for l in node.headlights:
		var tier := String(l.get_meta("light_tier", ""))
		tier_counts[tier] = int(tier_counts.get(tier, 0)) + 1
		if tier == "m" and absf(float(l.get_meta("energy_scale", 0.0)) - 0.55) > 0.001:
			light_scale_ok = false
		var spot := l as SpotLight3D
		var lname := String(spot.name).trim_prefix("Headlight_")
		var ln := node.model_root.find_child(lname, true, false) as Node3D
		if ln == null:
			light_pos_ok = false
			continue
		var tr: Transform3D = node._node_transform_in_train(ln)
		if spot.position.distance_to(tr.origin) > 0.02:
			light_pos_ok = false
		# 两者都取相对列车节点的局部变换比较（spot 是 train_node 的子节点，tr 也是列车局部坐标）
		if (-spot.transform.basis.z.normalized()).dot(-tr.basis.z.normalized()) < 0.99:
			light_dir_ok = false
	ok(int(tier_counts.get("l", 0)) == 1 and int(tier_counts.get("m", 0)) == 4 and light_scale_ok, "前照灯档位倍率生效：大灯 1 盏 1.0 / 中灯 4 盏 0.55")
	ok(light_pos_ok and light_dir_ok, "每盏前照灯位置与命名灯节点重合、朝向沿节点 -Z")
	var tail_ok := true
	for tl in node.tail_lights:
		var light := tl as Light3D
		if light == null or not light.has_meta("tail_light"):
			tail_ok = false
			continue
		var tname := String(light.name).trim_prefix("TailLight_")
		var tn := node.model_root.find_child(tname, true, false) as Node3D
		if tn == null:
			tail_ok = false
			continue
		var ttr: Transform3D = node._node_transform_in_train(tn)
		# 尾灯朝向车尾（+Z），且不带体积散射、不投影
		if (-ttr.basis.z).normalized().z <= 0.99 or light.position.distance_to(ttr.origin) > 0.02:
			tail_ok = false
		if light.light_volumetric_fog_energy > 0.001 or light.light_energy > 1.0 or light.shadow_enabled:
			tail_ok = false
	ok(tail_ok, "车尾灯组只做暗红点光：朝向车尾 +Z、无体积散射、不投影、低能量")
	var panto_mesh := node.model_root.find_child("pantograph_A", true, false) as MeshInstance3D
	ok(panto_mesh != null and panto_mesh.visible and panto_mesh.mesh != null, "受电弓插件节点未被旧过滤规则误删且可见")
	var wheel_node := node.model_root.find_child("wheel_01", true, false) as Node3D
	var wheel_r0 := wheel_node.rotation.z
	var s_backup: float = float(main.train_sim.s)
	main.train_sim.s = s_backup + 10.0
	node._update_wheel_roll()
	ok(absf(wheel_node.rotation.z - wheel_r0) > 1.0, "wheel_* 绕本地 Z 轴随走行距离滚动 (Δ=%.2f rad)" % (wheel_node.rotation.z - wheel_r0))
	main.train_sim.s = s_backup
	node._update_wheel_roll()
	node.sync_to_track()
	var wiper_node := node.model_root.find_child("wiper_A1", true, false) as Node3D
	var wiper_r0 := wiper_node.rotation.z
	node.set_wiper_intensity(1.0)
	node._update_plugin_animations(0.3)
	ok(absf(wiper_node.rotation.z - wiper_r0) > 0.01, "wiper_* 按 manifest 的简单动画随雨量摆动")
	node.set_wiper_intensity(0.0)
	node._update_plugin_animations(0.0)

	# --- 进入环绕视角 ---
	main._on_camera_mode_requested(CameraRig.Mode.ORBIT)
	ok(rig.mode == CameraRig.Mode.ORBIT and main.hud._camera_mode == 3 and main.hud.camera_buttons[3].button_pressed, "环绕视角联动 CameraRig 与 HUD 按钮")
	ok(main.hud.cam_hint_panel.visible and main.hud.cam_hint_label.text.contains("环绕视角"), "环绕视角显示底部操作提示条")

	# --- 射线拾取：逐辆聚焦后点各自中心应命中自己 ---
	node.sync_to_track()
	var pick_ok := true
	var pick_desc: Array = []
	for i in n:
		rig.focus_vehicle(i, true)
		rig.update(0.0)
		await process_frame
		var tf: Transform3D = node.vehicle_world_transform(i)
		var sp: Vector2 = cam.unproject_position(tf * Vector3(0.0, 2.0, 0.0))
		var got: int = rig.pick_vehicle(sp)
		pick_desc.append("%d→%d" % [i, got])
		if got != i:
			pick_ok = false
	ok(pick_ok, "环绕默认机位逐辆射线拾取命中自己 (%s)" % ", ".join(PackedStringArray(pick_desc)))
	var sky_pos: Vector2 = cam.unproject_position(cam.global_position + Vector3.UP * 300.0)
	ok(rig.pick_vehicle(sky_pos) == -1, "点击天空返回未命中 (-1)")

	# --- 整列侧视：点哪节就切哪节 ---
	rig.focus_vehicle(1, true)
	rig.orbit_yaw = 1.45
	rig.orbit_pitch = 0.30
	rig.orbit_dist = 135.0
	rig.update(0.0)
	await process_frame
	var side_hits: Array = []
	for i in n:
		var tf2: Transform3D = node.vehicle_world_transform(i)
		var sp2: Vector2 = cam.unproject_position(tf2 * Vector3(0.0, 2.0, 0.0))
		side_hits.append(rig.pick_vehicle(sp2))
	ok(int(side_hits[0]) == 0 and int(side_hits[1]) == 1 and int(side_hits[2]) == 2 and int(side_hits[3]) == 3, "侧视全列时四节车都能点中对应车体 (%s)" % str(side_hits))
	var tf_click: Transform3D = node.vehicle_world_transform(2)
	var click_pos: Vector2 = cam.unproject_position(tf_click * Vector3(0.0, 2.0, 0.0))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = click_pos
	main._handle_camera_mouse_button(press)
	ok(rig.orbit_target == 2 and rig.hold_active and rig.hold_target == 2, "点击第 3 节车厢：环绕轴心切到该车并开始长按计时")
	ok(approx(rig.orbit_dist, node.vehicle_length(2) * 1.15 + 8.0, 0.01), "换车后重置到舒适默认包围距离 (%.1f m)" % rig.orbit_dist)

	# --- 拖动取消长按并旋转 ---
	var yaw0: float = rig.orbit_yaw
	var pitch0: float = rig.orbit_pitch
	var motion := InputEventMouseMotion.new()
	motion.position = click_pos + Vector2(30.0, 12.0)
	motion.relative = Vector2(30.0, 12.0)
	main._handle_camera_mouse_motion(motion)
	ok(not rig.hold_active and not is_equal_approx(rig.orbit_yaw, yaw0) and rig.orbit_pitch > pitch0, "按住拖动：取消长按并改变方位角/俯仰角")
	rig.update(3.0)
	ok(rig.mode == CameraRig.Mode.ORBIT, "拖动后再等待也不会误入车内")
	# 鼠标松开事件若被 HUD 控件吞掉，_input 仍要清掉拖动状态，避免松手后相机跟着指针继续转
	var release_hud := InputEventMouseButton.new()
	release_hud.button_index = MOUSE_BUTTON_LEFT
	release_hud.pressed = false
	release_hud.position = motion.position
	main._input(release_hud)
	var yaw_after_release: float = rig.orbit_yaw
	var stray := InputEventMouseMotion.new()
	stray.position = motion.position + Vector2(40.0, 0.0)
	stray.relative = Vector2(40.0, 0.0)
	main._handle_camera_mouse_motion(stray)
	ok(approx(rig.orbit_yaw, yaw_after_release, 0.0001), "松开鼠标（即使抬起事件被界面吞掉）后不再随移动旋转")
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = motion.position
	main._handle_camera_mouse_button(release)
	var dist0: float = rig.orbit_dist
	rig.orbit_zoom(3.0)
	ok(rig.orbit_dist < dist0, "滚轮向前拉近环绕半径 (%.1f → %.1f m)" % [dist0, rig.orbit_dist])
	rig.orbit_pitch = 9.0
	rig.orbit_drag(Vector2.ZERO)
	ok(rig.orbit_pitch <= CameraRig.ORBIT_PITCH_MAX, "俯仰角受上限约束 (%.2f)" % rig.orbit_pitch)
	rig.update(0.0)
	var anchor: Vector3 = node.vehicle_world_transform(rig.orbit_target) * rig._vehicle_anchor_local(rig.orbit_target)
	ok(approx(cam.global_position.distance_to(anchor), rig.orbit_dist, 0.05), "环绕相机到轴心距离等于 orbit_dist")
	var look_dir: Vector3 = (anchor - cam.global_position).normalized()
	ok((-cam.global_transform.basis.z).dot(look_dir) > 0.999, "环绕相机始终朝向所选车辆")

	# --- 自由旋转机位不随列车行驶/过弯自行旋转 ---
	var s_keep: float = main.train_sim.s
	var rel_before: Vector3 = rig._orbit_heading_basis(rig.orbit_target).inverse() * (cam.global_position - anchor)
	var off_world_before: Vector3 = cam.global_position - anchor
	main.train_sim.s = fposmod(s_keep + 400.0, main.track.length)
	node.sync_to_track()
	rig.update(0.0)
	var anchor_moved: Vector3 = node.vehicle_world_transform(rig.orbit_target) * rig._vehicle_anchor_local(rig.orbit_target)
	var off_world_after: Vector3 = cam.global_position - anchor_moved
	var rel_after: Vector3 = rig._orbit_heading_basis(rig.orbit_target).inverse() * off_world_after
	ok(off_world_before.normalized().dot(off_world_after.normalized()) < 0.98, "列车过弯后世界机位方向确实随车头改变 (dot=%.3f)" % off_world_before.normalized().dot(off_world_after.normalized()))
	ok(approx(rel_before.x, rel_after.x, 0.02) and approx(rel_before.y, rel_after.y, 0.02) and approx(rel_before.z, rel_after.z, 0.02), "列车过弯后相机保持用户拖出的相对视角，不会自行绕车旋转 (%.2f,%.2f,%.2f → %.2f,%.2f,%.2f)" % [rel_before.x, rel_before.y, rel_before.z, rel_after.x, rel_after.y, rel_after.z])
	main.train_sim.s = s_keep
	node.sync_to_track()
	rig.update(0.0)

	# --- 长按 1.2 秒进入第 2 节（客车）车内 ---
	rig.focus_vehicle(1, true)
	rig.update(0.0)
	await process_frame
	press = InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = cam.unproject_position(node.vehicle_world_transform(1) * Vector3(0.0, 2.0, 0.0))
	main._handle_camera_mouse_button(press)
	ok(rig.orbit_target == 1 and rig.hold_active, "按下客车车体：开始长按计时")
	ok(approx(CameraRig.HOLD_SECONDS, 1.2, 0.001), "进入车内的长按时间为 1.2 秒")
	rig.update(0.9)
	ok(rig.mode == CameraRig.Mode.ORBIT and approx(rig.hold_progress, 0.75, 0.02), "长按 0.9 秒：仍在环绕视角，进度约 0.75")
	main._process(0.0)
	ok(main.hud.cam_hold_panel.visible and main.hud.cam_hold_bar.progress > 0.6, "HUD 显示长按进度条")
	rig.update(0.4)
	ok(rig.mode == CameraRig.Mode.INTERIOR and rig.interior_target == 1, "长按满 1.2 秒：进入第 2 节车厢车内视角")
	main._process(0.0)
	await process_frame
	ok(not main.hud.cam_hold_panel.visible, "入车后长按进度条隐藏")
	ok(main.hud._camera_mode == 4 and main.hud.camera_buttons[4].button_pressed, "HUD 同步切换到车内视角按钮")
	ok(main.hud.cam_hint_panel.visible and main.hud.cam_hint_label.text.contains("车内视角") and main.hud.cam_hint_label.text.contains("客车"), "车内提示条显示车名与操作提示")
	var coach_node: Node3D = node.trailer_visual.get_vehicle_node(1)
	var ext1: Node3D = coach_node.get_node_or_null("Exterior")
	var interior1 = coach_node.get_node_or_null("Interior")
	ok(ext1 != null and not ext1.visible, "进入车内时隐藏该客车外侧车体")
	ok(interior1 != null and interior1.visible and interior1.get_child_count() >= 30, "客车极简内饰已生成并显示 (%d 个部件)" % (interior1.get_child_count() if interior1 != null else 0))
	ok(node.model_root.visible and node.trailer_visual.get_vehicle_node(3).get_node("Exterior").visible, "其他车辆外侧车体保持可见")
	var tf_coach: Transform3D = node.vehicle_world_transform(1)
	var eye_world: Vector3 = tf_coach * node.vehicle_eye_local(1)
	ok(cam.global_position.distance_to(eye_world) < 0.05, "车内机位落在所选车辆的本地眼位")
	var fwd_z: Vector3 = (tf_coach.basis * Vector3(0.0, 0.0, -1.0)).normalized()
	ok((-cam.global_transform.basis.z).dot(fwd_z) > 0.995, "车内默认朝向车体前方 (-z)")

	# --- 车内环顾 / 视野缩放 / 随车移动 ---
	var iyaw0: float = rig.interior_yaw
	rig.interior_look(Vector2(140.0, -40.0))
	ok(rig.interior_yaw < iyaw0 and rig.interior_pitch > -0.03, "车内拖动改变环顾方向")
	rig.update(0.0)
	ok((-cam.global_transform.basis.z).dot(fwd_z) < 0.995, "车内环顾后视线方向随之旋转")
	rig.interior_look(Vector2(99999.0, -99999.0))
	ok(rig.interior_yaw >= -CameraRig.INTERIOR_LOOK_YAW_LIMIT - 0.001 and rig.interior_pitch <= CameraRig.INTERIOR_LOOK_PITCH_LIMIT + 0.001, "环顾角度受上下限约束")
	var fov0: float = rig.interior_fov
	rig.orbit_zoom(2.0)
	ok(rig.interior_fov < fov0, "车内滚轮缩放视野 (%.1f → %.1f°)" % [fov0, rig.interior_fov])
	rig.update(0.0)
	ok(approx(cam.fov, rig.interior_fov, 0.01), "相机 FOV 与车内缩放同步")
	# 列车开动：车内机位跟着所选车厢走，仍在车内眼位
	main.train_sim.set_state(123.0, 0.0)
	node.sync_to_track()
	rig.update(0.0)
	var tf_moved: Transform3D = node.vehicle_world_transform(1)
	ok(cam.global_position.distance_to(tf_moved * node.vehicle_eye_local(1)) < 0.05, "列车移动时车内相机随所选车厢移动")
	ok(approx(cam.fov, rig.interior_fov, 0.01), "车内视角保持缩放后的 FOV")

	# --- 返回环绕 ---
	main._exit_interior_to_orbit()
	ok(rig.mode == CameraRig.Mode.ORBIT and rig.orbit_target == 1, "退出车内：回到以同一节车厢为轴心的环绕视角")
	ok(approx(cam.fov, CameraRig.BASE_FOV, 0.01) and not interior1.visible and ext1.visible, "退出车内：恢复外侧车体并还原 FOV")
	main._process(0.0)
	ok(main.hud._camera_mode == 3 and main.hud.cam_hint_label.text.contains("环绕视角"), "HUD 回到环绕视角提示")

	# --- 滚轮持续拉近：相机切入车体时自动进入该车车内 ---
	main._on_camera_mode_requested(CameraRig.Mode.ORBIT)
	rig.focus_vehicle(1, true)
	rig.orbit_yaw = 1.45
	rig.orbit_pitch = 0.30
	rig.orbit_dist = 8.0
	rig.update(0.0)
	var zoom_steps := 0
	while rig.mode == CameraRig.Mode.ORBIT and zoom_steps < 80:
		rig.orbit_zoom(1.0)
		zoom_steps += 1
	ok(rig.mode == CameraRig.Mode.INTERIOR and rig.interior_target == 1, "滚轮拉近到切入车体：自动进入第 2 节客车车内 (用了 %d 步)" % zoom_steps)
	ok(zoom_steps >= 5, "拉近若干步后才触发自动入车，不会一滚动就切 (%d 步)" % zoom_steps)
	main._process(0.0)
	await process_frame
	ok(main.hud._camera_mode == 4 and main.hud.camera_buttons[4].button_pressed, "自动入车后 HUD 同步到车内视角按钮")
	ok(ext1 != null and not ext1.visible and interior1 != null and interior1.visible, "自动入车后隐藏外侧车体并显示内饰")
	main._exit_interior_to_orbit()
	ok(rig.mode == CameraRig.Mode.ORBIT and rig.orbit_target == 1, "自动入车后可正常退出回环绕视角")

	# --- 机车 / 棚车 / 敞车 / 转向架车也能入车并有内饰 ---
	for i in n:
		var ok_enter: bool = rig.enter_interior(i)
		main._after_camera_mode_change(CameraRig.Mode.ORBIT)
		var has_interior := false
		if i == 0:
			has_interior = node._loco_interior != null and node._loco_interior.visible and not node.model_root.visible and node._loco_interior.get_child_count() >= 20
		else:
			var tn: Node3D = node.trailer_visual.get_vehicle_node(i)
			var tin = tn.get_node_or_null("Interior")
			has_interior = tin != null and tin.visible and not tn.get_node("Exterior").visible and tin.get_child_count() >= 5
		ok(ok_enter and rig.mode == CameraRig.Mode.INTERIOR and has_interior, "第 %d 节车可进入车内且生成极简内饰" % (i + 1))
	rig.exit_interior()
	main._after_camera_mode_change(CameraRig.Mode.INTERIOR)
	ok(rig.mode == CameraRig.Mode.ORBIT and node.model_root.visible, "退出内饰后恢复机车外侧模型")

	# --- C 键循环五种视角并正确收尾 ---
	main._on_camera_mode_requested(CameraRig.Mode.ORBIT)
	main._on_camera_cycle_requested()
	ok(rig.mode == CameraRig.Mode.INTERIOR and main.hud._camera_mode == 4, "视角循环：环绕 → 车内")
	main._on_camera_cycle_requested()
	ok(rig.mode == CameraRig.Mode.CHASE and main.hud._camera_mode == 0 and node.model_root.visible, "视角循环：车内 → 追尾并恢复外侧车体")
	ok(not main.hud.cam_hint_panel.visible, "非环绕/车内视角隐藏底部提示条")
	main._on_camera_mode_requested(CameraRig.Mode.CHASE)

