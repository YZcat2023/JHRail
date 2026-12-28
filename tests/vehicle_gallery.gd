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

func _run() -> void:
	var home := JHRailHome.new()
	root.add_child(home)
	home.setup()
	home.open_home()
	await process_frame
	home.tiles.vehicles.activated.emit()
	for i in 4:
		await process_frame
	var page := home.vehicle_gallery
	var view := page.view
	check(home.current_page() == "vehicles" and not home.home_margin.visible, "车辆卡片独占首页")
	var overlay = home.garage_transition
	check(overlay != null and overlay.mode == "garage" and overlay.car_count() > 0, "进入车库先播扁平过场，并按图鉴车辆铺轨")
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
	for hour in [5, 6, 12, 17, 18, 23]:
		view.hall.set_hour(hour)
		var day: bool = hour >= 6 and hour < 18
		check(view.hall._sun.visible == day and view.hall._lamps.visible != day and view.hall._bulbs.emission_enabled != day, "昼夜切换 %02d" % hour)
	view._sync_lighting()
	check(view.hall._hour == Time.get_time_dict_from_system().hour, "使用系统本地时间")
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
