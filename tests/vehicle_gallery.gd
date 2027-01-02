extends SceneTree
## godot --headless --path . --script res://tests/vehicle_gallery.gd
var failed := 0
var passed := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failed += 1
		push_error(message)
	else:
		passed += 1

func mouse(position: Vector2, index: MouseButton, down: bool, double := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = index
	event.pressed = down
	event.double_click = double
	event.position = position
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down and index == MOUSE_BUTTON_LEFT else 0
	root.push_input(event, true)

func click(button: Control) -> void:
	var p := button.get_global_rect().get_center()
	mouse(p, MOUSE_BUTTON_LEFT, true)
	mouse(p, MOUSE_BUTTON_LEFT, false)

func type_query(text: String) -> void:
	for c in text:
		var event := InputEventKey.new()
		event.pressed = true
		event.unicode = c.unicode_at(0)
		root.push_input(event, true)

func tap(pos: Vector2) -> void:
	mouse(pos, MOUSE_BUTTON_LEFT, true)
	mouse(pos, MOUSE_BUTTON_LEFT, false)

func key(code: Key, echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	event.echo = echo
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)

func _test_time(page) -> void:
	var v = page.view
	var hall = v.hall
	var lamp: SpotLight3D = hall._lamps.get_child(0)
	for hour in [0, 5, 7, 12, 17, 19, 23]:
		hall.set_hour(hour)
		var day: bool = hour >= 7 and hour <= 17
		check(hall._sun.visible == day and hall._lamps.visible != day and hall._bulbs.emission_enabled != day, "稳定昼夜光源 %02d" % hour)
	var glass_found := false
	for batch in hall.get_children():
		if batch is MultiMeshInstance3D and batch.material_override == hall._skyglass:
			glass_found = batch.multimesh.instance_count == 4 and batch.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	check(glass_found, "四条天窗使用受控透光材质且不投影")
	for h in [6.0, 18.0]:
		hall.set_hour(h)
		check(hall._sun.visible and hall._lamps.visible and is_equal_approx(lamp.light_energy, 3.0), "晨昏灯光渐变 %s" % h)
		check(is_equal_approx(hall._skyglass.get_shader_parameter("glow_energy"), 0.26) and is_equal_approx(hall._windows.get_shader_parameter("daylight"), 0.5), "侧窗与天窗同步 %s" % h)
		var color: Color = hall._env.background_color
		hall.set_hour(h + 0.001)
		check(absf(lamp.light_energy - 3.0) < 0.005 and absf(color.r - hall._env.background_color.r) < 0.005, "跨整点无跳变 %s" % h)
	hall.set_hour(6.0)
	var dawn: Color = hall._sun.light_color
	hall.set_hour(18.0)
	check(dawn.g > hall._sun.light_color.g, "黎明与黄昏的光色有区别")
	v._sync_lighting()
	var local := Time.get_time_dict_from_system()
	check(absf(wrapf(hall._hour * 3600.0 - local.hour * 3600 - local.minute * 60 - local.second, -43200.0, 43200.0)) <= 1, "入库使用系统本地时分秒")
	key(KEY_G)
	key(KEY_G, true)
	var before: float = v._seconds
	v._process(1.0)
	check(v.fast_time and is_equal_approx(v._seconds, fposmod(before + 1200, 86400)), "G 切换 1200 倍，忽略按键连发")
	v._process(71.0)
	check(is_equal_approx(v._seconds, before), "72 秒完成整昼夜，平滑跨日")
	key(KEY_G)
	v._process(1.0)
	check(not v.fast_time and is_equal_approx(v._seconds, fposmod(before + 1, 86400)), "再按 G 在当前时刻恢复 1 倍")
	page.search.grab_focus()
	key(KEY_G)
	check(not v.fast_time, "搜索输入不触发 G")
	page.search.release_focus()

func _test_motion(page) -> void:
	var v = page.view
	var rig: CameraRig = v.rig
	var cam: Camera3D = v.camera
	var logical: Vector2 = v.size / Vector2(v.viewport.size)
	var body := cam.unproject_position(v.bounds.get_center()) * logical
	for i in 4:
		tap(body)
	check(not v.free_view, "点车体不累计空白敲击")
	var blank := Vector2(1480, v.size.y * 0.70)
	var pose := cam.global_transform
	for i in 4:
		tap(blank)
	check(v.free_view and pose.is_equal_approx(cam.global_transform), "空白四击进入并保留原始姿态和高度")
	if not v.free_view:
		return
	var old_fov := cam.fov
	mouse(blank, MOUSE_BUTTON_WHEEL_UP, true)
	mouse(blank, MOUSE_BUTTON_WHEEL_UP, false)
	check(is_equal_approx(cam.fov, clampf(old_fov * 0.9, 28, 75)), "与线路相同的滚轮步长")
	var up := InputEventKey.new()
	up.keycode = KEY_UP
	up.pressed = true
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	v._process(0.2)
	var release := up.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)
	Input.flush_buffered_events()
	check(rig.free_pos.distance_to(pose.origin + Vector3.UP * 2.0) < 0.001, "上键按线路速度升高 2 米，水平位置不变")
	var from := rig.free_pos
	var ground := Vector2(1540, 688)
	var ray := cam.project_ray_normal(ground / logical)
	var floor_pos := from - ray * (from.y / ray.y)
	tap(ground)
	check(rig.free_glide_active and rig.free_pos == from, "点击地面并非瞬移，落点 %s" % ground)
	rig.update(rig.free_glide_dur * 0.5)
	check(rig.free_pos.distance_to(from.lerp(floor_pos + Vector3.UP * from.y, 0.5)) < 0.02, "按实际像素反投影，飞行中点正确")
	rig.update(rig.free_glide_dur)
	check(not rig.free_glide_active and rig.free_pos.distance_to(floor_pos + Vector3.UP * from.y) < 0.02, "落地后保持原高度")
	var turn := InputEventMouseMotion.new()
	turn.position = blank + Vector2(16, -15)
	turn.relative = Vector2(16, -15)
	turn.button_mask = MOUSE_BUTTON_MASK_LEFT
	var heading := rig.free_yaw
	mouse(blank, MOUSE_BUTTON_LEFT, true)
	root.push_input(turn, true)
	mouse(turn.position, MOUSE_BUTTON_LEFT, false)
	check(is_equal_approx(rig.free_yaw, heading - 16 * 0.0045) and not rig.free_glide_active, "自由视角拖动不误触飞行")
	key(KEY_ESCAPE)
	check(not v.free_view and page.is_inside_tree(), "Esc 只退出自由视角，不退出车库")
	for i in 4:
		tap(blank)
	tap(body)
	check(v.free_view, "自由视角下单击展车不再回环绕")
	tap(body)
	check(not v.free_view and page.is_inside_tree(), "自由视角下双击展车才回到环绕")

func _test_banners(page) -> void:
	var view = page.view
	# 测试只写临时文件，不碰实际用户的横幅。
	var scratch := FileAccess.create_temp(FileAccess.READ_WRITE, "garage-banner", "cfg")
	check(scratch != null, "独立的横幅测试文件")
	if scratch == null:
		return
	page.banner_path = scratch.get_path_absolute()
	page._read_banners()
	view.reset_view()
	var beam := Vector3(0.0, 9.16, 7.95)
	var pixel: Vector2 = view.camera.unproject_position(beam)
	var pos: Vector2 = pixel * view.size / Vector2(view.viewport.size)
	tap(pos)
	await process_frame
	check(page._editing == 1 and page._editor.visible, "点击行车横梁打开文字编辑器 %s" % pos)
	if not page._editor.visible:
		return
	key(KEY_G)
	check(not view.fast_time, "横幅输入不触发快进")
	check(not page._banner_status.visible, "编辑器不显示额外的说明行")
	page._banner_input.text = "不应保存"
	key(KEY_ESCAPE)
	check(not page._editor.visible and page._saved_banner(1).is_empty(), "Esc 只取消横幅编辑")
	tap(pos)
	await process_frame
	var message := "安全第一   Test G  2026"
	page._banner_input.text = message
	click(page.find_child("SaveBanner", true, false))
	check(not page._editor.visible and view.hall._banners.has(1), "确认保存后生成实体横幅")
	view.hall.set_banner(1, "", page._home.fonts.bold)
	page._read_banners()
	check(page._saved_banner(1) == message and view.hall._banners.has(1), "重新读取配置恢复原文字及横幅")
	if view.hall._banners.has(1):
		var group: Node3D = view.hall._banners[1]
		check(group.get_child_count() == 2 and group.get_child(1).get_child(0).text == message, "双面横幅内容一致")
	page._edit_banner(0)
	page._banner_input.text = "另一条"
	page._save_banner()
	page._read_banners()
	check(page._saved_banner(0) == "另一条" and page._saved_banner(1) == message, "不同横梁独立保存")
	tap(pos)
	check(page._banner_input.text == message, "点已有横幅读回保存字段")
	page._banner_input.clear()
	page._save_banner()
	page._read_banners()
	check(not view.hall._banners.has(1) and page._saved_banner(1).is_empty(), "清空并保存后移除横幅")

func _run() -> void:
	root.size = Vector2i(640, 360)
	var home := JHRailHome.new()
	root.add_child(home)
	home.setup()
	home.open_home()
	await process_frame
	var tutorial_btn = home.find_child("HomeTutorial", true, false)
	check(tutorial_btn != null and tutorial_btn.is_visible_in_tree(), "首页顶栏提供教程入口")
	click(tutorial_btn)
	await process_frame
	check(home.current_page() == "tutorial" and home.page_panel.visible, "点教程入口打开教程页")
	await process_frame
	var gear = home.gear_tile
	# 取静止尺寸（点击后的悬停缩放动画中 scale=1.022，不参与对齐比较）。
	check(is_equal_approx(tutorial_btn.size.y, gear.size.y) and is_equal_approx(tutorial_btn.position.y, gear.position.y) and tutorial_btn.position.x + tutorial_btn.size.x < gear.position.x, "教程入口与设置齿轮同高对齐，高度 %.0f/%.0f" % [tutorial_btn.size.y, gear.size.y])
	var tg = tutorial_btn.glass
	check(tg.base_tint == gear.glass.base_tint and is_equal_approx(tg.base_border, gear.glass.base_border) and is_equal_approx(tg.base_sheen, gear.glass.base_sheen) and is_equal_approx(tg.base_refraction, gear.glass.base_refraction) and is_equal_approx(tg.base_radius, gear.glass.base_radius) and tg.mat.shader == gear.glass.mat.shader, "教程入口与设置齿轮同一玻璃颜色、折光与圆角（半径 %.1f/%.1f）" % [tg.base_radius, gear.glass.base_radius])
	var tutorial_texts: Array[String] = []
	for label in home.page_panel.find_children("*", "Label", true, false):
		tutorial_texts.append((label as Label).text)
	var tutorial_joined := "\n".join(PackedStringArray(tutorial_texts))
	check(tutorial_joined.contains("空白处连点 4 下进入自由视角") and tutorial_joined.contains("G 快进") and tutorial_joined.contains("点黄色横梁编辑横幅") and tutorial_joined.contains("拖动环绕") and tutorial_joined.contains("滚轮缩放") and tutorial_joined.contains("↑ / ↓ 升降"), "教程收录检修库全部操作提示")
	key(KEY_ESCAPE)
	await process_frame
	check(home.current_page() == "" and home.home_dock.visible, "Esc 从教程页返回首页")
	home.tiles.vehicles.activated.emit()
	for i in 4:
		await process_frame
	var page := home.vehicle_gallery
	var view := page.view
	check(home.current_page() == "vehicles" and not home.home_margin.visible, "车辆卡片独占首页")
	var garage_texts: Array[String] = []
	for label in page.find_children("*", "Label", true, false):
		garage_texts.append((label as Label).text)
	check(not "\n".join(PackedStringArray(garage_texts)).contains("点黄色横梁编辑横幅"), "检修库底部不再常驻操作提示")
	var overlay = home.garage_transition
	check(overlay != null and overlay.mode == "garage" and overlay.car_count() == 1, "车库开场只展示一辆随机车辆的缩略图")
	check(overlay == null or overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE, "车库过场不拦截车库交互")
	check(is_equal_approx(JHRailLoadTransition.edge_alpha(0.0), 0.0) and is_equal_approx(JHRailLoadTransition.edge_alpha(0.5), 1.0) and is_equal_approx(JHRailLoadTransition.edge_alpha(1.0), 0.0), "轨道线两端淡出、中段实线")
	overlay.simulate(1.2)
	check(overlay.landed_count() == overlay.car_count(), "过场车辆按车长比例全部落位")
	check(overlay.is_closed() and overlay.total_time() < 1.0, "过场播完自动收尾，总时长 %.2f 秒" % overlay.total_time())
	await process_frame
	var sample: Array[VehicleSpec] = []
	for i in mini(3, page._catalog.size()):
		sample.append(page._catalog[i])
	var route_preview := JHRailLoadTransition.new()
	home.add_child(route_preview)
	route_preview.play("route", sample, "正在载入线路", "测试线路")
	check(route_preview.mouse_filter == Control.MOUSE_FILTER_STOP and route_preview.car_count() == sample.size(), "线路加载过场挡住输入并列出当前编组车辆")
	route_preview.finish()
	route_preview.simulate(1.2)
	check(route_preview.is_closed(), "线路过场同样能自己收尾")
	await process_frame
	check(page.selected is PoweredVehicle and view.display_car != null, "默认展示机车")
	check(view.viewport.own_world_3d and view.viewport.find_world_3d() != root.find_world_3d(), "车库独立世界")
	check(view.viewport.find_children("*", "AudioStreamPlayer3D", true, false).is_empty(), "预览不挂声源")
	check(page.find_child("VehicleRow_Consist", true, false) == null, "移除当前编组")
	var sides := []
	for bay in ["BayLeft", "BayRight"]:
		var cars := view.hall.get_node(bay).get_children()
		check(cars.size() <= 1, "每个邻位最多一辆")
		sides.append(cars)
	_test_time(page)
	_test_motion(page)
	await _test_banners(page)
	view.reset_view()
	var broad := true
	var aimed := true
	for lamp: SpotLight3D in view.hall._lamps.get_children():
		var axis := -lamp.basis.z
		broad = broad and lamp.spot_angle >= 35.0
		if absf(lamp.position.x) < 10.0:
			aimed = aimed and axis.x * lamp.position.x < 0.0 and is_equal_approx(axis.angle_to(Vector3.DOWN), deg_to_rad(23.0))
	check(broad and view.hall._lamps.get_child_count() > 0, "各工位宽角灯锥")
	check(aimed, "主工位两侧灯光向中心交叠")
	var pos := Vector2(961, 406)
	var angle := view.yaw
	mouse(pos, MOUSE_BUTTON_LEFT, true)
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(180, 58)
	drag.position = pos + drag.relative
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(drag, true)
	mouse(drag.position, MOUSE_BUTTON_LEFT, false)
	check(view.yaw != angle and view.pitch > view.START_PITCH, "拖动环绕及俯仰")
	mouse(pos, MOUSE_BUTTON_WHEEL_UP, true)
	mouse(pos, MOUSE_BUTTON_WHEEL_UP, false)
	check(view.zoom > 1, "滚轮放大")
	var zoom := view.zoom
	mouse(page.sidebar.get_global_rect().get_center(), MOUSE_BUTTON_WHEEL_DOWN, true)
	mouse(page.sidebar.get_global_rect().get_center(), MOUSE_BUTTON_WHEEL_DOWN, false)
	check(is_equal_approx(view.zoom, zoom), "滚动列表不缩放车库")
	click(page.find_child("ResetView", true, false))
	check(view.zoom == 1.0 and is_equal_approx(view.yaw, view.START_YAW), "视角复位按钮回到初始视角")
	check(view.zoom == 1 and view.yaw == view.START_YAW, "双击复位")
	click(page._filters["机车"])
	await process_frame
	check(page.selected is PoweredVehicle and page._category == "机车", "点击机车筛选")
	click(page.search)
	type_query("ss1")
	await process_frame
	check(page.selected != null and page.selected.id == "ss1_0809", "搜索和分类取交集，大小写不敏感")
	type_query("xxx")
	await process_frame
	check(page._empty.visible and page.selected == null and not page.details.visible and view.display_car == null, "空结果不残留上一辆车")
	click(page.find_child("ClearFilters", true, false))
	await process_frame
	check(page.search.text == "" and page._category == "全部", "清除搜索及筛选")
	check(page._filters.has("机车") and not page._filters.has("客车") and not page._filters.has("货车"), "图鉴里只剩机车时不再显示客车/货车页签")
	check(page._rows[page.selected].row.get_child(-1).text == "CN", "列表行尾显示国家代码而不是车长")
	view.yaw = -1.48
	view._frame()
	var chosen := view.display_car
	click(page._toggle)
	check(not page.sidebar.visible and not page.details.visible, "收起列表和参数")
	click(page._toggle)
	check(page.sidebar.visible and page.details.visible and page._category == "全部" and view.yaw == -1.48 and view.display_car == chosen, "展开保留选择、筛选和视角")
	check(sides[0] == view.hall.get_node("BayLeft").get_children() and sides[1] == view.hall.get_node("BayRight").get_children(), "换车和收起不刷新邻位")
	for pitch in [-0.05, 0.0, 0.37]:
		var fits := true
		view.pitch = pitch
		for i in 48:
			view.yaw = TAU * i / 48.0
			view._frame()
			for corner in 8:
				var pt := view.camera.unproject_position(view.bounds.get_endpoint(corner)) / Vector2(view.viewport.size)
				fits = fits and pt.x > page.sidebar.get_rect().end.x / page.size.x and pt.x < 1.0 and pt.y > 0.0 and pt.y < page.details.position.y / page.size.y
		check(fits, "长车环绕不越过面板或画面边缘 pitch=%s" % pitch)
	click(page.find_child("PageBackHome", true, false))
	await process_frame
	check(home.current_page().is_empty() and home.home_margin.visible and not is_instance_valid(view), "返回释放独立世界")
	home.show_page("vehicles")
	home.show_page("network")
	await process_frame
	check(home.vehicle_gallery == null and home.page_panel.visible, "重开后切到其它页面")
	home.queue_free()
	await process_frame
	print("GARAGE passed=%d failed=%d" % [passed, failed])
	quit(1 if failed else 0)
