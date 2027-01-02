extends SceneTree
## GUI / 触屏 / 自定义界面集成测试：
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
	_test_key_bindings()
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
	for path in [TEST_STATE, "user://test_gui_mods_builtin_state.json", "user://test_plugin_manager_ui.json"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var abs_src := ProjectSettings.globalize_path(USER_TEST_SRC)
	var abs_user := ProjectSettings.globalize_path("user://")
	if abs_src.begins_with(abs_user) and abs_src.get_file().begins_with("_jhrail_test_"):
		_remove_tree(abs_src)
	var abs_jhr := ProjectSettings.globalize_path("user://_jhrail_jhr_test")
	if abs_jhr.begins_with(abs_user) and abs_jhr.get_file() == "_jhrail_jhr_test":
		_remove_tree(abs_jhr)

func _write_text(abs_path: String, text: String) -> void:
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


func _test_theme() -> void:
	print("\n[theme] 写实操作台视觉令牌与字体")
	var th := JHRailMillenniumTheme.new()
	ok(th.PRESET_ORDER.size() == 3 and th.PRESET_ORDER.has("vermilion") and th.PRESET_ORDER.has("celadon") and th.PRESET_ORDER.has("blueprint"), "提供三套官方基调")
	var weight := TextServerManager.get_primary_interface().name_to_tag("wght")
	var face := preload("res://assets/fonts/NotoSansSC.ttf")
	ok(th.display_font.base_font == face and th.display_font.variation_opentype.get(weight) == 900, "标题内置 Noto Sans SC Heavy")
	ok(th.body_font.base_font == face and th.body_font.variation_opentype.get(weight) == 500, "正文内置 Noto Sans SC")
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

func _test_key_bindings() -> void:
	print("\n[shortcuts] 统一快捷键模型、持久化、冲突交换与默认恢复")
	var b := JHRailKeyBindings.new()
	b.reset_defaults()
	ok(JHRailKeyBindings.ACTIONS.size() == 15 and b.actions_in_group(JHRailKeyBindings.GROUP_DRIVE).size() == 10 and b.actions_in_group(JHRailKeyBindings.GROUP_UI).size() == 5, "快捷键分为 10 项机车操作 + 5 项驾驶辅助")
	ok(b.keycode("throttle_up") == KEY_W and b.keycode("brake_down") == KEY_D and b.keycode("emergency") == KEY_SPACE and b.keycode("horn") == KEY_F and b.keycode("control_center") == KEY_TAB, "默认键位保持 W/S 牵引、A/D 制动、空格紧急、F 鸣笛、TAB 控制中心")
	ok(b.keycode("direction_forward") == KEY_E and b.keycode("direction_neutral") == KEY_X and b.keycode("direction_reverse") == KEY_Q, "新增向前/中立/向后换向键 E/X/Q")
	ok(b.keycode("pause") == KEY_P and JHRailKeyBindings.is_bindable_key(KEY_P), "P 为暂停/继续默认键位，可改键且不再用来打开插件管理")
	var changed_events: Array = []
	b.changed.connect(func() -> void: changed_events.append(true))
	var res := b.set_key("horn", KEY_J)
	ok(bool(res.get("ok", false)) and String(res.get("swapped", "")) == "" and b.keycode("horn") == KEY_J and b.key_name("horn") == "J", "鸣笛可改为 J 并返回键名")
	ok(changed_events.size() == 1 and b.keycode("hud_toggle") == KEY_H, "改键立即发出 changed，原键位不被误绑给其他操作")
	var reloaded := JHRailKeyBindings.new()
	ok(reloaded.keycode("horn") == KEY_J and reloaded.key_name("horn") == "J", "新绑定实例从 user://ui_preferences.json 读回改键")
	var swap_res := b.set_key("camera_cycle", KEY_H)
	ok(String(swap_res.get("swapped", "")) == "hud_toggle" and b.keycode("camera_cycle") == KEY_H and b.keycode("hud_toggle") == KEY_C, "目标键已被占用时自动交换两侧操作")
	var reloaded_swap := JHRailKeyBindings.new()
	ok(reloaded_swap.keycode("camera_cycle") == KEY_H and reloaded_swap.keycode("hud_toggle") == KEY_C, "交换后的两组键位完整持久化并唯一")
	var reject := b.set_key("brake_up", KEY_ESCAPE)
	ok(not bool(reject.get("ok", true)) and b.keycode("brake_up") == KEY_A, "Esc 等保留键被拒绝，原制动键不变")
	var reject_sys := b.set_key("horn", KEY_F8)
	ok(not bool(reject_sys.get("ok", true)) and b.keycode("horn") == KEY_J, "F8 等系统固定功能键被拒绝，不会得到表面生效但实际失效的绑定")
	var unique := {}
	for def in JHRailKeyBindings.ACTIONS:
		unique[b.keycode(String(def["id"]))] = true
	ok(unique.size() == JHRailKeyBindings.ACTIONS.size(), "任意改键与交换后所有快捷键仍一键一用")
	b.reset_defaults()
	var reloaded_defaults := JHRailKeyBindings.new()
	ok(reloaded_defaults.keycode("horn") == KEY_F and reloaded_defaults.keycode("camera_cycle") == KEY_C and reloaded_defaults.keycode("hud_toggle") == KEY_H, "恢复默认会写回全部默认键位")

func _find_warning_label(page: Node) -> Label:
	for child in page.get_children():
		if child is PanelContainer:
			for sub in child.find_children("*", "Label", true, false):
				var lab := sub as Label
				if lab.text.begins_with("自定义界面运行完整 GDScript"):
					return lab
	return null

## 测试夹具：客车 25G / 敞车 C64 / 棚车 P64 已从游戏移除，用例改用内存清单构造同尺寸拖车，
## 拖车物理、编组、解挂、外观与内饰逻辑仍然照常覆盖。
func _fixture_trailer(kind_id: String) -> VehicleSpec:
	var dims := {
		"boxcar": {"model": "P64", "name": "棚车 P64", "cargo": "棚车", "length": 15.5, "mass": 22.0, "payload": 60.0},
		"flatcar": {"model": "C64", "name": "敞车 C64", "cargo": "敞车", "length": 13.5, "mass": 21.0, "payload": 61.0},
		"coach_25g": {"model": "25G", "name": "客车 25G 硬座", "cargo": "客车", "length": 25.5, "mass": 48.0, "payload": 0.0},
	}
	var d: Dictionary = dims.get(kind_id, dims["coach_25g"])
	var manifest := {
		"schema": "jhrail.vehicle/1", "id": "fixture_" + kind_id, "model_name": String(d["model"]),
		"units": {"speed": "km/h", "length": "m", "mass": "t", "region": "CN"},
		"fallback": kind_id,
		"vehicles": {
			kind_id: {
				"role": "base", "kind": "trailer", "display_name": String(d["name"]), "model_name": String(d["model"]),
				"cargo": String(d["cargo"]), "length_m": float(d["length"]), "mass_t": float(d["mass"]),
				"payload_t": float(d["payload"]), "max_speed_kmh": 100.0,
				"brake": {"service_kn": 280.0, "emergency_kn": 320.0},
				"resistance": {"a": 1300.0, "b": 45.0, "c": 5.0}, "bogey": true,
			},
		},
	}
	return VehicleRegistry.build_from_manifest(manifest, kind_id)

func _test_hud_and_mods() -> void:
	print("\n[hud] 设置中心各页、触屏与布局")
	var win := get_root()
	win.size = Vector2i(1600, 900)
	var hud := JHRailHUD.new()
	win.add_child(hud)
	hud.setup(null)
	await process_frame
	await process_frame
	ok(hud.pages.has("routes") and hud.pages.has("vehicles") and not hud.pages.has("plugins"), "设置中心包含 任务 / 编组，插件页已移出侧栏")
	ok(hud.nav_buttons.has("routes") and hud.nav_buttons.has("vehicles") and not hud.nav_buttons.has("plugins"), "侧栏不再有插件管理导航入口")
	ok(hud.pause_button != null and hud.pause_button.label.text == "暂停", "控制中心侧栏带暂停按钮")
	hud.set_paused(true)
	ok(hud.pause_button.label.text == "继续运行" and hud._paused, "暂停后侧栏按钮切到继续运行")
	hud.set_paused(false)
	ok(hud.pause_button.label.text == "暂停", "继续后侧栏按钮恢复「暂停」")
	var pause_reqs: Array = []
	hud.pause_toggle_requested.connect(func() -> void: pause_reqs.append(true))
	hud._on_menu_item_pressed("pause")
	ok(pause_reqs.size() == 1, "驾驶菜单「暂停」项发出暂停请求")
	hud.set_paused(true)
	ok(hud._menu_buttons["pause"].label.text.begins_with("继续运行"), "暂停后菜单项文字切到继续运行")
	hud.set_paused(false)
	var plugin_window_reqs: Array = []
	hud.plugin_window_requested.connect(func() -> void: plugin_window_reqs.append(true))
	hud.open_settings_page("plugins")
	ok(plugin_window_reqs.size() == 1 and not hud.overlay.visible, "插件入口改为请求独立窗口，不再打开侧栏页")
	ok(hud.shell is JHRailHomeWidgets.GlassPanel and hud.nav_buttons.routes.label.text == "任务" and hud.nav_buttons.vehicles.label.text == "编组", "任务和编组使用玻璃控制中心")

	# 驾驶菜单：半透明液态玻璃按钮 + 首页同款弹出菜单
	ok(hud.menu_button is JHRailHomeWidgets.GlassButton and hud.menu_button.visible and hud.get("btn_center") == null and hud.get("btn_plugins") == null, "右上角改为单个半透明液态玻璃菜单按钮，旧插件/控制中心按钮已移除")
	ok(not hud.is_menu_open() and not hud.menu_panel.visible, "驾驶菜单默认收起")
	hud.menu_button.pressed.emit()
	await process_frame
	await process_frame
	var menu_shader = (hud.menu_panel.material as ShaderMaterial).shader if hud.menu_panel.material is ShaderMaterial else null
	ok(hud.is_menu_open() and hud.menu_panel.visible and hud.menu_catcher.visible, "点击菜单按钮弹出菜单并显示点击遮罩")
	ok(hud.menu_panel is JHRailHomeWidgets.GlassPanel and menu_shader == load("res://src/ui/home_glass.gdshader"), "菜单弹层引用首页同一液态玻璃面板与着色器")
	ok(hud.menu_panel.size.x >= 340.0 and hud.menu_panel.size.y >= 260.0, "菜单弹层按内容展开到可用尺寸 (%.0fx%.0f)" % [hud.menu_panel.size.x, hud.menu_panel.size.y])
	ok(hud._menu_buttons.size() == 5 and hud._menu_buttons["control_center"] is JHRailHomeWidgets.GlassButton and hud._menu_buttons["weather_panel"] is JHRailHomeWidgets.GlassButton and hud._menu_buttons.has("pause") and not hud._menu_buttons.has("plugins"), "菜单项复用首页液态玻璃按钮且包含控制中心/环境调节/暂停/画质/首页（插件管理已替换）")
	ok(hud.is_overlay_open(), "菜单展开时视为遮罩打开并暂停触屏驾驶")
	hud._menu_buttons["control_center"].pressed.emit()
	await process_frame
	ok(not hud.is_menu_open() and hud.overlay.visible and hud.current_page == "routes", "菜单“控制中心”打开当前页并收起菜单")
	hud.set_overlay_visible(false)
	ok(hud._menu_buttons["weather_panel"].label.text.contains("环境调节") and hud._menu_buttons["weather_panel"].label.text.contains(hud.key_bindings.key_name("weather_panel")), "驾驶菜单环境调节按钮显示当前天气面板快捷键 (%s)" % hud._menu_buttons["weather_panel"].label.text)
	var home_reqs: Array = []
	hud.quality_requested.connect(func(): home_reqs.append("quality"))
	hud.home_page_requested.connect(func(pid: String) -> void: home_reqs.append(pid))
	hud.toggle_menu()
	hud._menu_buttons["quality"].pressed.emit()
	hud.toggle_menu()
	hud._menu_buttons["home"].pressed.emit()
	ok(home_reqs.size() == 2 and String(home_reqs[0]) == "quality" and String(home_reqs[1]) == "", "驾驶画质与返回首页分别发出独立请求")
	hud.toggle_menu()
	var esc_menu := InputEventKey.new()
	esc_menu.keycode = KEY_ESCAPE
	esc_menu.pressed = true
	hud._input(esc_menu)
	ok(not hud.is_menu_open() and not hud.overlay.visible, "Esc 只收起驾驶菜单")
	hud.toggle_menu()
	var outside_click := InputEventMouseButton.new()
	outside_click.button_index = MOUSE_BUTTON_LEFT
	outside_click.pressed = true
	hud._on_menu_catcher_input(outside_click)
	ok(not hud.is_menu_open(), "点击菜单外部区域收起菜单")

	var fixture_consist := Consist.single_ss1("559")
	fixture_consist.add(_fixture_trailer("boxcar"))
	fixture_consist.add(_fixture_trailer("boxcar"))
	fixture_consist.add(_fixture_trailer("flatcar"))
	hud.driver_sim = TrainSim.new(fixture_consist)
	hud.set_overlay_visible(true, "vehicles")
	ok(hud.train_title.text.begins_with("559次") and hud.strip.keys.size() == 4 and hud.strip.keys[1] == hud.strip.keys[2], "车次与棚车、敞车按实车顺序拼接，重复车型复用")
	hud.driver_sim.set_consist(Consist.single_ss1("单5700"))
	hud.update_hud({"vehicle_count": 1})
	ok(hud.strip.keys.size() == 1 and hud.train_title.text.begins_with("单5700次"), "换编后立即更新编组和车次")
	hud.driver_sim = null
	hud.set_overlay_visible(false)
	hud.update_hud({"vehicle_count": 4, "train_number": "559"})
	var tasks := PluginManager.new()
	win.add_child(tasks)
	tasks.save_enabled = false
	tasks.setup(PackedStringArray(), "user://test_tasks.json", PluginAPI.new())
	var folder := "res://plugins/morning_first"
	tasks.plugins["morning_first"] = tasks._load_manifest(folder, folder.path_join("plugin.json"))
	tasks.resolve()
	tasks.activate_all()
	var task_hud := JHRailHUD.new()
	win.add_child(task_hud)
	task_hud.setup(tasks)
	task_hud.set_overlay_visible(true, "routes")
	task_hud.set_route_info({"route_id": "qingling"})
	ok(task_hud.selected_task_plugin == "morning_first" and task_hud._tasks.morning_first.route_id == "jinghu_2000" and task_hud.task_times.get_child(0).text.contains("559次"), "切线不会换任务或改写 559 次计划")
	tasks.set_enabled("morning_first", false)
	ok(task_hud.task_info.get_child(0).text == "自由驾驶" and task_hud.task_times.get_child_count() == 0, "任务插件禁用后清空时刻表")
	task_hud.queue_free()
	tasks.queue_free()

	print("\n[signal_ui] 信号页、常驻卡片与事件转发")
	ok(not hud.nav_buttons.has("signals") and hud.signal_widget != null and hud.signal_panel != null, "侧栏移除信号入口，驾驶信号与调试接口仍可用")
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
	var path := TrackPath.new()
	path.generate(19991220)
	diagram.set_route_info({"route_id":"custom", "diagram_track":path})
	diagram.update_state({"s":0, "vehicle_count":4, "train_number":"559"})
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
	ok(int(di.world_points) == JHRailTrainDiagram.SAMPLE_COUNT and di.closed and di.station_count == 0, "环线几何来自当前轨道，无站房数据时无站名")
	ok(di.train_count == 1 and di.trains[0].train_number_label == "559次" and di.trains[0].car_count == 4, "单一实车编组不生成额外图定列车")
	diagram.update_state({"diagram_trains":[{"s":path.length * 0.4, "car_count":2, "train_number":"559"}]})
	var cuts := diagram.get_render_info()
	ok(cuts.train_count == 2 and cuts.trains[0].car_count == 2 and approx(cuts.trains[0].progress, 0.4), "解挂车列使用自身里程和节数")
	diagram.update_state({"diagram_trains":[]})
	ok(diagram.get_render_info().train_count == 1, "重新连挂后移除独立车列")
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
	path.from_control_points([Vector2(0,0), Vector2(300,0), Vector2(600,80), Vector2(1200,100)], TrackPath.BASE_Y, true)
	diagram.set_route_info({"route_id":"custom", "diagram_track":path})
	diagram.update_state({"s":path.length})
	var endpoint := JHRailTrainDiagramViewport.sample_track(diagram._world_points, 1.0, false)
	ok(not diagram.get_render_info().closed and endpoint.pos.is_equal_approx(Vector2(1200,100)) and approx(diagram.get_render_info().active_progress, 1.0), "同一 ID 改为开放线后，终点不绕回起点")
	diagram.set_route_info({"route_id":"chengyu_1999","seed":19991220,"diagram_track":path,"stations":[{"name":"测试站","s":100.0}]})
	diagram.update_state({"s":path.length * 0.25, "speed_kmh":42.0, "hour":"15:40"})
	ok(diagram.get_render_info().station_count == 1, "只显示已声明的车站")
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
	ok(hud.overlay.visible and hud.current_page == "diagram" and hud.pages["diagram"].visible and not hud.content_title.visible and diagram.get_plot_rect().size == diagram.size, "M 键直达纯画布运行图")
	ok(not hud.pages["routes"].visible and not hud.pages["signals"].visible and not hud.pages["vehicles"].visible, "运行图显示时其余页面全部隐藏")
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
	wp.set_toggle_key_name("L")
	ok(wp._close_btn.text == "关闭 (L)" and wp._sub.text.contains("按 L"), "天气面板关闭按钮与顶栏提示可同步自定义开关键名")
	# 液态玻璃外观：首页同款 home_glass.gdshader + GlassLayer / GlassButton
	ok(wp._glass_bg != null and wp._glass_bg.material is ShaderMaterial and (wp._glass_bg.material as ShaderMaterial).shader.resource_path.ends_with("home_glass.gdshader") and wp._close_btn is JHRailHomeWidgets.GlassButton and wp._reset_btn is JHRailHomeWidgets.GlassButton, "天气面板改用首页液态玻璃着色器与 GlassButton")
	ok(wp._sliders.has("cloud") and wp._sliders.has("temp") and wp._sliders.has("standing_water") and wp._sliders.has("fog") and wp._sliders.has("wind") and wp._sliders.has("frost") and wp._sliders.has("rain") and wp._sliders.has("snow"), "面板暴露云量/温度/地面积水及原有雾风霜雨雪滑杆")
	# 积雪厚度：连续拖动条取代小/中/大按钮组
	ok(wp.thickness_slider != null and approx(wp.thickness_slider.min_value, 5.0, 0.001) and approx(wp.thickness_slider.max_value, 26.0, 0.001) and approx(wp.thickness_slider.step, 0.5, 0.001) and wp._thickness_marks.size() == 3 and not ("_thickness_buttons" in wp), "积雪厚度改为 5–26cm 连续拖动条（保留小/中/大刻度提示）")
	ok(approx(wp.thickness_slider.value, 13.0, 0.01) and wp._thickness_value_label.text.contains("13.0") and wp._thickness_value_label.text.contains("中"), "积雪拖动条初始显示 13.0 cm · 中")
	wp.thickness_slider.value = 20.0
	ok(approx(wm.snow_thickness_m(), 0.20, 0.0001) and wm.snow_thickness_level == 2 and wp._thickness_value_label.text.contains("20.0") and wp._thickness_value_label.text.contains("大"), "拖动积雪条到 20cm → 连续厚度 0.20m / 大档")
	wp.thickness_slider.value = 8.0
	ok(approx(wm.snow_thickness_m(), 0.08, 0.0001) and wm.snow_thickness_level == 0 and wp._thickness_value_label.text.contains("小"), "拖动积雪条到 8cm → 连续厚度 0.08m / 小档")
	# 拖动雨/风等滑杆时提示文字随量级变化
	var rain_slider: HSlider = wp._sliders["rain"]
	rain_slider.value = 10.0
	var rain_hint_low: String = (wp._hint_by_key["rain"] as Label).text
	rain_slider.value = 100.0
	var rain_hint_full: String = (wp._hint_by_key["rain"] as Label).text
	ok(rain_hint_low.contains("小雨") and rain_hint_full.contains("雷暴雨"), "拖动雨强滑杆：低值提示小雨、拉满提示雷暴雨 (%s / %s)" % [rain_hint_low, rain_hint_full])
	var wind_slider: HSlider = wp._sliders["wind"]
	wind_slider.value = 10.0
	var wind_hint_low: String = (wp._hint_by_key["wind"] as Label).text
	wind_slider.value = 100.0
	var wind_hint_full: String = (wp._hint_by_key["wind"] as Label).text
	ok(wind_hint_low.contains("微风") and wind_hint_full.contains("狂风"), "拖动风速滑杆：低值提示微风、拉满提示狂风 (%s / %s)" % [wind_hint_low, wind_hint_full])
	# 云量 / 温度 / 地面积水手动覆盖与恢复自动
	var cloud_slider: HSlider = wp._sliders["cloud"]
	cloud_slider.value = 42.0
	wm.update(0.05)
	ok(approx(float(wm.snapshot()["cloud"]), 0.42, 0.001) and wm.is_manual("cloud") and wp._value_labels["cloud"].text.contains("手动"), "云量滑杆写入手动覆盖 cloud=0.42")
	wp._auto_buttons["cloud"].pressed.emit()
	ok(not wm.is_manual("cloud") and wp._auto_buttons["cloud"].disabled, "云量恢复自动后按钮禁用")
	var temp_slider: HSlider = wp._sliders["temp"]
	temp_slider.value = -4.5
	ok(approx(wm.manual_value("temp"), -4.5, 0.001) and wm.is_manual("temp") and wp._value_labels["temp"].text.contains("-4.5") and wp._value_labels["temp"].text.contains("手动"), "温度滑杆写入手动摄氏度 -4.5°C")
	wp._auto_buttons["temp"].pressed.emit()
	ok(not wm.is_manual("temp") and wp._auto_buttons["temp"].disabled, "温度恢复自动后回到季节自动温度")
	wp.month_slider.value = 1.0
	ok(wm.season == WeatherModel.Season.WINTER and wm.effective_temp() < 0.0 and wp._value_labels["temp"].text.contains("自动") and wp._value_labels["temp"].text.contains("°C"), "拖到 1 月后冬季生效且自动温度 <0°C (%s)" % wp._value_labels["temp"].text)
	# 积雪厚度独立于降雪：冬季降雪为 0 时拖动厚度条也能立刻形成对应厚度的积雪
	(wp._sliders["snow"] as HSlider).value = 0.0
	wm.set_manual("snow", 0.0)
	wm.set_snow_cover(-1.0)
	wp.thickness_slider.value = 22.0
	wp.refresh()
	ok(approx(wm.snow_thickness_m(), 0.22, 0.0001) and wm.snow_cover > 0.99, "冬季不下雪也能独立拖动积雪厚度并显示积雪 cover=%.2f" % wm.snow_cover)
	wm.set_manual("snow", 0.8)
	for _i in 30:
		wm.update(0.1)
	wm.set_manual("snow", 0.0)
	for _i in 20:
		wm.update(0.1)
	wp.thickness_slider.value = 18.0
	ok(wm.snow_cover > 0.95 and approx(wm.snow_thickness_m(), 0.18, 0.0001), "雪量滑杆不破坏厚度条建立的积雪且厚度可继续调整 (cover %.2f thick %.2f)" % [wm.snow_cover, wm.snow_thickness_m()])
	ok(wp._top_close_btn != null and wp._top_close_btn.name == "WeatherCloseTop" and wp._top_close_btn.tooltip_text.contains("关闭"), "天气面板右上角提供关闭按钮")
	ok(wp.thickness_slider.tooltip_text.contains("调整积雪厚度") and (wp._sliders["snow"] as HSlider).tooltip_text.contains("调整降雪"), "冬季雪相关控件悬停提示正常")
	wp.month_slider.value = 7.0
	wp.refresh()
	ok(wm.snow_cover == 0.0 and (wp._sliders["snow"] as HSlider).tooltip_text.contains("当前不在冬天") and wp.thickness_slider.tooltip_text.contains("当前不在冬天") and (wp._hint_by_key["snow"] as Label).text.contains("非冬季"), "非冬季禁止降雪积雪且雪相关控件悬停提示当前不在冬天")
	wp.month_slider.value = 1.0
	var water_slider: HSlider = wp._sliders["standing_water"]
	water_slider.value = 37.0
	wm.update(0.05)
	ok(approx(wm.standing_water, 0.37, 0.001) and wm.is_manual("standing_water") and wp._value_labels["standing_water"].text.contains("手动"), "地面积水滑杆写入手动水位 37%")
	wp._reset_btn.pressed.emit()
	ok(not wm.is_manual("standing_water") and not wm.is_manual("temp") and not wm.is_manual("cloud") and wm.manual_active().is_empty(), "全部恢复自动清空云量/温度/积水等全部手动覆盖")
	wp.queue_free()
	hud.key_bindings.set_key("control_center", KEY_Y)
	var key_y := InputEventKey.new()
	key_y.keycode = KEY_Y
	key_y.pressed = true
	hud._input(key_y)
	ok(hud.overlay.visible, "HUD 控制中心实际读取改后的 Y 键而非旧 TAB 键")
	ok(hud._menu_buttons["control_center"].label.text.contains("Y"), "驾驶菜单里的控制中心键名随改键同步")
	hud._input(key_y)
	hud.key_bindings.reset_defaults()
	ok(not hud.overlay.visible and hud.key_bindings.key_name("control_center") == "TAB" and hud._menu_buttons["control_center"].label.text.contains("TAB"), "恢复默认后 HUD 读取回 TAB 控制中心、菜单键名同步并保持面板关闭")

	ok(hud.get("camera_buttons") == null and hud.get("_on_camera_button_toggled") == null, "车辆页视角选择按钮已取消")
	hud.set_camera_mode(2)
	ok(hud._camera_mode == 2, "set_camera_mode 记录当前视角状态")


	hud.set_overlay_visible(false)
	hud.set_touch_drive_enabled(true, false)
	var touch_events: Array = []
	hud.touch_drive_toggled.connect(func(v: bool) -> void: touch_events.append(v))
	hud.touch_toggle_button.pressed.emit()
	var panels := [hud.env_display, hud.speed_panel, hud.light_bank.get_parent(), hud.drive_touch_panel, hud.left_fold, hud.center_fold, hud.right_fold]
	ok(touch_events == [false] and panels.all(func(p): return not p.visible) and hud.menu_button.visible, "关闭全部触屏面板和折叠入口，保留菜单")
	hud.touch_toggle_button.pressed.emit()
	ok(touch_events == [false, true] and panels.all(func(p): return p.visible), "再次点按恢复全部触屏面板")
	hud.left_fold.button_pressed = true
	hud.set_touch_drive_enabled(false, false)
	hud.set_touch_drive_enabled(true, false)
	ok(not hud.speed_panel.visible and not hud.env_display.visible and hud.left_fold.visible and hud.drive_touch_panel.visible, "重新开启时保留分区折叠状态")
	hud.left_fold.button_pressed = false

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
	var emergency_events := [0]
	hud.emergency_pressed.connect(func() -> void: emergency_events[0] += 1)
	hud._on_touch_tap("emergency")
	ok(emergency_events[0] == 1, "点按紧急键即发出 emergency_pressed（不需要长按）")
	var horn_events: Array = []
	hud.horn_requested.connect(func() -> void: horn_events.append(true))
	hud._on_touch_tap("horn")
	ok(horn_events.size() == 1, "点按触屏喇叭键发出 horn_requested")
	hud.set_overlay_visible(true, "routes")
	hud._on_touch_tap("emergency")
	ok(emergency_events[0] == 1, "控制中心打开时点按紧急键不生效")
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
		var actual_min_h := maxf(b.custom_minimum_size.y, b.size.y)
		if actual_min_h < 52.0:
			bad_buttons.append("%s(%.0f)" % [b.name, actual_min_h])
	ok(bad_buttons.is_empty(), "全部按钮触控最小高度 ≥ 52px（不合规: %s）" % str(bad_buttons))
	ok(hud.nav_buttons.vehicles.custom_minimum_size.y >= 52.0, "编组入口满足触控尺寸")

	ok(hud.get("help_panel") == null and hud.get("help_label") == null and hud.get("cam_hint_panel") == null and hud.get("cam_hint_label") == null, "底部操作提示条与环绕视角提示条控件已移除")

	# 主题刷新
	var refresh_calls: Array = []
	hud.theme_refreshed.connect(func() -> void: refresh_calls.append(true))
	hud.get_gui_mod_context().set_color("vermillion", Color("2468ac"))
	ok(hud.theme.color("vermillion").is_equal_approx(Color("2468ac")) and refresh_calls.size() >= 1, "context.set_color 触发整套界面主题刷新")
	hud.set_theme_preset("celadon", false)
	ok(hud.theme.preset_id == "celadon" and hud.theme.color("vermillion").is_equal_approx(hud.theme.PRESETS["celadon"]["vermillion"]), "切换官方基调后可重算主题")
	hud.set_theme_preset("vermilion", false)

	# 司机台灯开关排：第 6 个开关随牵引类型切换升弓 / 起机。
	hud.driver_sim = TrainSim.new(Consist.by_preset("solo"))
	hud.light_bank.queue_redraw()
	ok(hud.light_bank._switch_count() == 6 and hud.light_bank._switch_label(5) == "升弓" and hud.light_bank._switch_on(5), "电力机车司机台增加“升弓”开关")
	hud.light_bank._toggle_switch(5)
	ok(not hud.driver_sim.pantograph_up, "点按升弓开关可落弓")
	hud.light_bank._toggle_switch(5)
	var diesel := PoweredVehicle.new()
	diesel.traction_type = "diesel"
	diesel.display_name = "内燃测试"
	hud.driver_sim = TrainSim.new([diesel])
	ok(hud.light_bank._switch_label(5) == "起机" and hud.light_bank._switch_on(5), "内燃机车同一开关显示“起机”")
	hud.light_bank._toggle_switch(5)
	ok(not hud.driver_sim.engine_running, "点按起机开关可停机")
	hud.driver_sim = null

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


	var plugin_window := JHRailPluginManagerWindow.new()
	plugin_window.set_ui_state_path("user://test_plugin_manager_ui.json")
	win.add_child(plugin_window)
	plugin_window.setup(null, mgr, null)
	await process_frame
	ok(plugin_window.entries.size() == mgr.get_mod_list().size(), "独立插件窗口汇总自定义界面目录")
	ok(plugin_window.group_scroll_box.get_child_count() > 0 and plugin_window._group_buttons.has("all") and plugin_window._group_buttons.has("user_source"), "独立插件窗口建立完整分组导航")
	ok(plugin_window.grid_box.visible and not plugin_window.list_rows.visible, "插件库默认网格展示")
	plugin_window._on_view_mode("list")
	ok(plugin_window.list_rows.visible and not plugin_window.grid_box.visible and plugin_window.thumbnail_check.disabled, "列表模式收起缩略图并禁用缩略图开关")
	plugin_window._on_view_mode("grid")
	ok(plugin_window.grid_box.visible and not plugin_window.thumbnail_check.disabled, "切回网格后恢复缩略图开关")
	var first_key := String((plugin_window.filtered_entries[0] as Dictionary).get("key", ""))
	plugin_window._open_detail(first_key)
	await process_frame
	ok(plugin_window.detail_drawer.visible and plugin_window.detail_box.get_child_count() > 0, "点击插件后右侧详情抽屉展开")
	plugin_window._open_context_menu(first_key)
	ok(plugin_window.context_menu.item_count >= 4 and plugin_window.context_menu.get_item_text(0).contains("详细"), "右键插件卡片提供详细信息菜单")
	plugin_window.context_menu.hide()
	plugin_window.search_edit.text = "Alpha"
	plugin_window._on_search_changed("Alpha")
	ok(plugin_window.filtered_entries.size() == 1, "独立插件窗口搜索即时过滤")
	plugin_window._select_group("enabled")
	ok(plugin_window.filtered_entries.size() >= 1, "独立插件窗口状态分组可筛选已启用插件")
	# ---- .JHR 插件包 / GLB 烘焙 / 新建与编辑插件 ----
	print("\n[jhr] .JHR 插件包、GLB 与新建插件")
	var jhr_root_abs := ProjectSettings.globalize_path("user://_jhrail_jhr_test")
	var pack_src_abs := jhr_root_abs.path_join("src_plugin")
	DirAccess.make_dir_recursive_absolute(pack_src_abs.path_join("models"))
	_write_text(pack_src_abs.path_join("plugin.json"), "{\"id\": \"jhr_pack_test\", \"name\": \"包测试\", \"api_version\": 1, \"entry\": \"plugin.gd\"}")
	_write_text(pack_src_abs.path_join("plugin.gd"), "extends JHPlugin\n")
	_write_text(pack_src_abs.path_join("models").path_join("note.txt"), "model placeholder")
	var pack_abs := jhr_root_abs.path_join("pack_test.jhr")
	var pack_res := JHRailJhrPackage.pack_dir(pack_src_abs, pack_abs)
	ok(bool(pack_res["ok"]) and int(pack_res["files"]) >= 3 and FileAccess.file_exists(pack_abs), ".JHR 打包成 ZIP 容器")
	ok(JHRailJhrPackage.is_package(pack_abs) and JHRailJhrPackage.normalize_path(jhr_root_abs.path_join("x")).ends_with(".jhr"), ".JHR 扩展名识别并自动补全")
	var read_back := JHRailJhrPackage.read_manifest(pack_abs)
	ok(String(read_back.get("id", "")) == "jhr_pack_test", ".JHR 可直接读清单")
	var unpack_abs := jhr_root_abs.path_join("unpacked")
	var unpack_res := JHRailJhrPackage.unpack(pack_abs, unpack_abs)
	ok(bool(unpack_res["ok"]) and FileAccess.file_exists(unpack_abs.path_join("plugin.json")) and FileAccess.file_exists(unpack_abs.path_join("models").path_join("note.txt")), ".JHR 解包还原文件结构")
	var glb_asset := "res://assets/models/pedestrians/traveler_m_student.glb"
	var glb_mesh = JHRailGlbPropFactory.build(glb_asset)
	ok(glb_mesh is Mesh and JHRailGlbPropFactory.triangle_count(glb_mesh) > 0, "GLB 运行时烘焙出可渲染 Mesh")
	var create_data := {
		"mode": "create", "id": "02abcd1234", "name": "测试 GLB 插件", "version": "1.0.0",
		"author": "测试", "category": "建筑与城市", "scenery_category": "building",
		"tags": ["测试"], "description": "测试用", "glb_path": ProjectSettings.globalize_path(glb_asset),
		"cover_path": "", "scale": 1.0,
	}
	var created_dir := plugin_window._create_plugin_from_glb(create_data, "user://_jhrail_jhr_test/plugins")
	ok(created_dir != "" and FileAccess.file_exists(created_dir.path_join("plugin.json")) and FileAccess.file_exists(created_dir.path_join("model.glb")) and FileAccess.file_exists(created_dir.path_join("plugin.gd")), "新建插件写出 plugin.json / plugin.gd / model.glb")
	var created_manifest = JSON.parse_string(FileAccess.get_file_as_string(created_dir.path_join("plugin.json")))
	ok(created_manifest is Dictionary and String(created_manifest.get("managed", "")) == "jhr_plugin_manager" and String(created_manifest.get("preview_prop", "")) == "02abcd1234_model", "新建插件清单带托管标记与预览 prop")
	var script_text := FileAccess.get_file_as_string(created_dir.path_join("plugin.gd"))
	ok(script_text.contains("JHRailGlbPropFactory.build") and script_text.contains("api.register_prop"), "生成的 plugin.gd 注册 GLB 景物 builder")
	var gen_script = load("user://_jhrail_jhr_test/plugins/02abcd1234/plugin.gd")
	ok(gen_script is GDScript, "生成的插件脚本可被 GDScript 加载")
	var edit_data := {
		"mode": "edit", "key": "content:02abcd1234", "dir": "user://_jhrail_jhr_test/plugins/02abcd1234",
		"managed": true, "id": "02abcd1234", "name": "改名后的插件", "version": "2.0.0",
		"author": "测试2", "category": "工具", "scenery_category": "near",
		"tags": ["改"], "description": "改过", "glb_path": "", "cover_path": "", "scale": 1.5,
	}
	plugin_window._save_plugin_edit(edit_data)
	var edited = JSON.parse_string(FileAccess.get_file_as_string(created_dir.path_join("plugin.json")))
	ok(edited is Dictionary and String(edited.get("name", "")) == "改名后的插件" and String(edited.get("version", "")) == "2.0.0" and approx(float(edited.get("scale", 0.0)), 1.5), "编辑插件改清单参数")
	var edited_script := FileAccess.get_file_as_string(created_dir.path_join("plugin.gd"))
	ok(edited_script.contains("const SCALE := 1.5") and edited_script.contains("near"), "编辑后重写托管插件脚本")
	plugin_window.queue_free()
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

	ok(mgr.get_mod_list().size() == mgr.mods.size(), "自定义界面管理器仍完整提供列表数据")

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
	# 暂停：列车里程与天气时钟都不再推进；继续后从原状态接着跑
	main.train_sim.set_state(120.0, 12.0)
	main.weather_model.auto_weather = false
	main.weather_model.time_scale = 1.0 / 3600.0
	main.toggle_pause()
	var s_before := float(main.train_sim.s)
	var t_before := float(main.weather_model.time_hours)
	main._sim_accum = 0.0
	main._process(1.0 / 60.0)
	ok(main._paused and approx(float(main.train_sim.s), s_before, 0.0001) and approx(float(main.weather_model.time_hours), t_before, 0.0001), "暂停时列车里程与天气时钟都不推进")
	main.toggle_pause()
	main._sim_accum = 0.0
	main._process(1.0 / 60.0)
	ok(not main._paused and float(main.train_sim.s) > s_before and float(main.weather_model.time_hours) > t_before, "继续后列车与时间恢复推进")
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
	# 紧急制动锁存：按一下施加，走过去再停稳后自动缓解
	main.train_sim.set_state(main.train_sim.s, 20.0)
	main._on_emergency_pressed()
	main._update_emergency_latch(1.0 / 60.0)
	ok(main._emergency_latched and main.train_sim.emergency and approx(main.train_sim.throttle, 0.0, 0.001), "按一下紧急键即锁存紧急制动，并收回牵引手柄")
	main.train_sim.set_state(main.train_sim.s, 0.0)
	main._update_emergency_latch(1.0 / 60.0)
	ok(not main._emergency_latched and not main.train_sim.emergency, "紧急制动锁存后列车停稳即自动缓解")
	# 风压表：管压与制动缸压力按时间常数跟随，不再一帧跳到目标
	var desk = main.hud.instruments
	main.train_sim.brake = 1.0
	main.train_sim.independent = 0.0
	main.train_sim.emergency = false
	desk.reset_air()
	desk._process(0.05)
	ok(desk.pipe_kpa < 500.0 and desk.pipe_kpa > 460.0, "施加制动 0.05 s 后列车管压已开始下降但未跳到目标 (%.1f kPa)" % desk.pipe_kpa)
	ok(desk.cyl_kpa > 0.0 and desk.cyl_kpa < 60.0, "制动缸压力逐步充气 (%.1f kPa)" % desk.cyl_kpa)
	for i in 120:
		desk._process(0.05)
	ok(absf(desk.pipe_kpa - 360.0) < 3.0 and absf(desk.cyl_kpa - 380.0) < 8.0, "6 s 后管压/缸压稳定到 360/380 kPa (%.1f / %.1f)" % [desk.pipe_kpa, desk.cyl_kpa])
	main.train_sim.emergency = true
	desk._process(0.5)
	ok(desk.pipe_kpa < 200.0 and desk.cyl_kpa > 380.0, "紧急制动时管压快速放风、制动缸升至紧急压力 (%.1f / %.1f)" % [desk.pipe_kpa, desk.cyl_kpa])
	main.train_sim.emergency = false
	main.train_sim.brake = 0.0
	desk.reset_air()
	main._on_signal_quick_test_requested("clear")
	main.train_sim.reset()
	main.signal_system.reset_runtime(0.0, main.train_sim.train_length_m)
	var tn = main.train_node
	ok(tn.engine_player != null and tn.engine_player.stream is AudioStreamWAV and tn.engine_player.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "主场景装配循环引擎音频播放器")
	ok(tn.joint_player != null and tn.joint_player.stream != null and ResourceLoader.exists("res://assets/audio/default_rail_joint.wav"), "主场景装配默认钢轨接缝音效")
	ok(tn.horn_player != null and tn.horn_player.stream != null and tn.blow_horn() and tn.is_horn_playing(), "主场景可触发喇叭一次性播放")
	main._on_horn_requested()
	ok(tn.horn_player.playing, "HUD 喇叭请求可路由到列车喇叭")
	# 统一快捷键：设置页真交互 → 持久化 → HUD 提示 → 驾驶操作生效
	main.home.open_home()
	main.home.show_page("settings")
	await process_frame
	ok(main.home.current_page() == "settings" and main.home._shortcut_buttons.size() == JHRailKeyBindings.ACTIONS.size(), "毛玻璃设置页显示 %d 项可改键操作" % JHRailKeyBindings.ACTIONS.size())
	ok(main.home._shortcut_buttons.has("throttle_up") and main.home._shortcut_buttons.has("direction_reverse") and main.home._shortcut_buttons.has("control_center"), "设置页包含牵引、换向与控制中心等常见操作键位按钮")
	# 画质设置：预设、抗锯齿、渲染缩放、阴影/贴图质量、后处理与全局 LOD 均可实时调整并持久化
	ok(main.home.find_child("QualitySettingsCard", true, false) != null, "设置页新增画质设置卡片")
	var q_high := main.home.find_child("QualityPreset_high", true, false) as Button
	ok(q_high != null, "画质预设按钮存在")
	q_high.pressed.emit()
	await process_frame
	ok(main.quality_preset == "high" and main.grass_preset == "high" and main.farmland_quality == "high" and approx(main.object_load_distance, 620.0, 0.1) and approx(main.scenery.load_distance, 620.0, 0.1) and approx(main.grass.current_load_radius(), main._lod_grass_radius(), 0.1) and approx(main.farmland.lod_near_m(), main._lod_farmland_near(), 0.1), "画质预设“高”同步草地/农田密度与全局 LOD (lod=%.0f grass_r=%.0f farm_near=%.0f)" % [main.object_load_distance, main.grass.current_load_radius(), main.farmland.lod_near_m()])
	ok(main.shadow_quality == "high" and main.texture_quality == "high" and main.weather.sun.shadow_enabled and approx(main.weather.sun.directional_shadow_max_distance, 300.0, 0.1), "画质预设“高”同时抬升阴影与贴图质量")
	var q_aa_off := main.home.find_child("QualityAA_off", true, false) as Button
	q_aa_off.pressed.emit()
	await process_frame
	ok(main.aa_mode == "off" and main.get_viewport().msaa_3d == Viewport.MSAA_DISABLED and main.quality_preset == "custom", "抗锯齿可切到关闭且记为自定义")
	var q_aa_taa := main.home.find_child("QualityAA_taa", true, false) as Button
	q_aa_taa.pressed.emit()
	await process_frame
	ok(main.aa_mode == "taa" and main.get_viewport().use_taa, "抗锯齿可切到 TAA")
	var q_smaa := main.home.find_child("QualityAA_smaa", true, false) as Button
	q_smaa.pressed.emit()
	await process_frame
	var vp := main.get_viewport()
	ok(vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_SMAA and not vp.use_taa and vp.msaa_3d == Viewport.MSAA_DISABLED, "SMAA 独立生效并关闭 TAA 与 MSAA")
	ok(JHRailPrefs.load_data().get("quality_aa") == "smaa" and main.home.find_child("QualitySummary", true, false).text.contains("SMAA"), "SMAA 保存值与设置页摘要同步")
	ok(is_instance_valid(q_aa_taa) and q_aa_taa == main.home.find_child("QualityAA_taa", true, false), "切换抗锯齿保留设置页控件")
	q_aa_taa.pressed.emit()
	await process_frame
	ok(vp.use_taa and vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED, "切回 TAA 后清除 SMAA")
	var q_scale_85 := main.home.find_child("QualityScale_85", true, false) as Button
	q_scale_85.pressed.emit()
	await process_frame
	ok(absf(main.get_viewport().scaling_3d_scale - 0.85) < 0.001, "渲染缩放可切到 85%%")
	var q_post_ssr := main.home.find_child("QualityPost_ssr", true, false) as Button
	q_post_ssr.pressed.emit()
	await process_frame
	ok(not main.quality_post_ssr and not main.weather.quality_ssr, "后处理 SSR 可独立关闭")
	# 阴影质量：三档 + 关闭，直接作用于平行光与阴影图集
	var q_sh_low := main.home.find_child("QualityShadow_low", true, false) as Button
	q_sh_low.pressed.emit()
	await process_frame
	ok(main.shadow_quality == "low" and main.weather.sun.shadow_enabled and approx(main.weather.sun.directional_shadow_max_distance, 180.0, 0.1) and not main.weather.sun.shadow_contact_shadows_allow, "阴影质量“低”缩小阴影距离并关接触阴影")
	var q_sh_off := main.home.find_child("QualityShadow_off", true, false) as Button
	q_sh_off.pressed.emit()
	await process_frame
	ok(main.shadow_quality == "off" and not main.weather.sun.shadow_enabled, "阴影质量可整体关闭")
	var q_sh_med := main.home.find_child("QualityShadow_medium", true, false) as Button
	q_sh_med.pressed.emit()
	await process_frame
	ok(main.shadow_quality == "medium" and main.weather.sun.shadow_enabled and main.weather.sun.shadow_contact_shadows_allow, "阴影质量可回到中档")
	# 贴图质量：全局 mipmap 偏置
	var q_tx_low := main.home.find_child("QualityTexture_low", true, false) as Button
	q_tx_low.pressed.emit()
	await process_frame
	ok(main.texture_quality == "low" and approx(main.get_viewport().texture_mipmap_bias, 1.0, 0.01), "贴图质量“低”提高 mipmap 偏置")
	var q_tx_high := main.home.find_child("QualityTexture_high", true, false) as Button
	q_tx_high.pressed.emit()
	await process_frame
	ok(main.texture_quality == "high" and absf(main.get_viewport().texture_mipmap_bias) < 0.01, "贴图质量“高”回到零偏置")
	# 全局 LOD：草地与农田不再有独立档位
	ok(main.home.find_child("QualityGrassRadius_130", true, false) == null and main.home.find_child("QualityGrass_medium", true, false) == null and main.home.find_child("QualityFarmland_low", true, false) == null, "设置页不再暴露草地/农田独立画质档")
	var q_lod := main.home.find_child("QualityLOD_350", true, false) as Button
	q_lod.pressed.emit()
	await process_frame
	var farm_live: Dictionary = main.farmland.get_stats()
	ok(approx(main.object_load_distance, 350.0, 0.1) and approx(main.scenery.load_distance, 350.0, 0.1) and approx(main.scenery._far_lod_end(), 350.0 * 620.0 / 470.0, 0.5), "全局 LOD 切到 350 m 并联动景物 LOD 可见距离")
	ok(approx(main.grass.current_load_radius(), main._lod_grass_radius(), 0.1) and approx(float(farm_live["lod_near_m"]), main._lod_farmland_near(), 0.1) and approx(float(farm_live["lod_mid_m"]), main._lod_farmland_mid(), 0.1), "全局 LOD 同步草地加载半径与农田近/中景 LOD (grass=%.0f near=%.0f mid=%.0f)" % [main.grass.current_load_radius(), float(farm_live["lod_near_m"]), float(farm_live["lod_mid_m"])])
	var q_med := main.home.find_child("QualityPreset_medium", true, false) as Button
	q_med.pressed.emit()
	await process_frame
	ok(main.quality_preset == "medium" and main.aa_mode == "msaa4" and main.get_viewport().msaa_3d == Viewport.MSAA_4X and main.quality_post_ssr and main.weather.quality_ssr and approx(main.get_viewport().scaling_3d_scale, 1.0, 0.001) and approx(main.object_load_distance, 470.0, 0.1) and main.shadow_quality == "medium" and main.texture_quality == "medium", "画质预设“中”恢复默认 MSAA4×/100%%/后处理全开/470 m/阴影与贴图中档")	# 首页线路页长描述换行修复：内容宽度不得跑出滚动区被横向截断
	main.home.show_page("routes")
	await process_frame
	await process_frame
	var pscroll := main.home.page_host.find_child("PageScroll", true, false) as ScrollContainer
	var pbody := pscroll.find_child("PageBody", true, false) as Control if pscroll != null else null
	var pscroll_end: float = pscroll.get_global_rect().end.x if pscroll != null else -1.0
	var ppanel_end: float = main.home.page_panel.get_global_rect().end.x if main.home.page_panel != null else -1.0
	ok(pscroll != null and pbody != null and pbody.size.x <= pscroll.size.x + 1.0 and pscroll_end <= ppanel_end + 1.0, "首页线路页内容不超出滚动区域与右侧面板 (body=%.0f scroll=%.0f scroll_end=%.0f panel_end=%.0f)" % [pbody.size.x if pbody != null else -1.0, pscroll.size.x if pscroll != null else -1.0, pscroll_end, ppanel_end])
	# 线路卡片：内置线路必有缩略图入口；有自建线路存档时还应有删除线路按钮
	var has_delete := false
	var has_thumb := false
	var walk: Array = [pbody] if pbody != null else []
	while not walk.is_empty():
		var node = walk.pop_back()
		if node is JHRailHomeWidgets.GlassButton:
			var btn_label := String((node as JHRailHomeWidgets.GlassButton).label.text)
			if btn_label == "删除线路": has_delete = true
			if btn_label == "缩略图": has_thumb = true
		walk.append_array(node.get_children())
	var saved_ids := JHRailRouteDoc.list_saved_ids()
	var custom_lines := 0
	for sid in saved_ids:
		if String(sid) != "blank" and String(sid).begins_with("line_"): custom_lines += 1
	ok(has_thumb, "线路页每张卡片带缩略图按钮")
	ok(has_delete == (custom_lines > 0), "自建线路卡片带删除线路按钮 (自建 %d 条)" % custom_lines)
	main.home.show_page("settings")
	await process_frame
	# 首页四块统一向右消失点透视
	var tile_persp_ok: bool = float(main.home._group_yaw) > 0.05 and float(main.home._group_fit) < 1.0
	for tid in main.home.tiles.keys():
		var tile_obj = main.home.tiles[tid]
		if tile_obj == null or not tile_obj.group_warp or absf(float(tile_obj.group_yaw) - main.home._group_yaw) > 0.0001:
			tile_persp_ok = false
	ok(tile_persp_ok and main.home.tiles["routes"].glass.mat.get_shader_parameter("group_warp") > 0.5, "首页四个方块作为同一整体共享向右消失点透视")
	var hit_ok := true
	for tid in main.home.tiles.keys():
		var tile_obj = main.home.tiles[tid]
		if tile_obj == null:
			continue
		var plane_center: Vector2 = tile_obj.tile_origin + Vector2(main.home._group_side, main.home._group_side) * 0.5 - main.home._group_center
		var grid_pos: Vector2 = main.home._group_center + main.home._project_group_point(plane_center)
		var area_pos: Vector2 = main.home.tile_grid.get_transform() * grid_pos
		if main.home._tile_at_tile_area_point(area_pos) != tile_obj:
			hit_ok = false
	ok(hit_ok, "整组透视后的四块方块点击命中按反投影正确映射")
	var net_tile = main.home.tiles["network"]
	net_tile.play_perspective()
	await process_frame
	await process_frame
	var tilt_fit := float(net_tile.content_mat.get_shader_parameter("fit"))
	ok(absf(float(net_tile.yaw)) > 0.001 and tilt_fit < 0.999 and absf(float(net_tile.glass.mat.get_shader_parameter("yaw")) - float(net_tile.yaw)) < 0.0001, "整组透视下点击单块仍有自身三维摆动 (yaw=%.3f fit=%.3f)" % [float(net_tile.yaw), tilt_fit])
	await create_timer(0.7).timeout
	ok(absf(float(net_tile.yaw)) < 0.001 and approx(float(net_tile.content_mat.get_shader_parameter("fit")), 1.0, 0.01) and absf(float(net_tile.glass.mat.get_shader_parameter("yaw"))) < 0.001, "点击摆动结束回到整组平面")
	main.home._on_shortcut_button_pressed("horn")
	var key_j := InputEventKey.new()
	key_j.pressed = true
	key_j.keycode = KEY_J
	main.home._input(key_j)
	await process_frame
	ok(main.key_bindings.keycode("horn") == KEY_J and main.home._capture_action == "" and main.home.notice.contains("J"), "点击键位按钮后按 J 完成鸣笛改键并给出保存回执")
	ok(main.hud.key_bindings.keycode("horn") == KEY_J, "HUD 同步使用改键后的鸣笛键")
	main.home._on_shortcut_button_pressed("camera_cycle")
	var key_h := InputEventKey.new()
	key_h.pressed = true
	key_h.keycode = KEY_H
	main.home._input(key_h)
	await process_frame
	ok(main.key_bindings.keycode("camera_cycle") == KEY_H and main.key_bindings.keycode("hud_toggle") == KEY_C and main.home.notice.contains("交换"), "设置页捕获已被占用的 H 时自动交换循环视角与 HUD 显隐")
	main.home._on_shortcut_button_pressed("brake_up")
	var key_esc := InputEventKey.new()
	key_esc.pressed = true
	key_esc.keycode = KEY_ESCAPE
	main.home._input(key_esc)
	await process_frame
	ok(main.home._capture_action == "" and main.home.current_page() == "settings" and main.key_bindings.keycode("brake_up") == KEY_A and main.home.notice.contains("取消"), "改键等待中按 Esc 只取消本次录制，不丢当前设置页也不改键")
	main._set_direction(-1)
	ok(main.train_sim.direction == -1 and main.train_sim.travel_sign == -1, "换向向后操作在停车、手柄回零时生效")
	main._set_direction(0)
	ok(main.train_sim.direction == 0, "换向中立操作生效")
	main.train_sim.set_state(0.0, 5.0)
	main._set_direction(1)
	ok(main.train_sim.direction == 0, "车辆未停稳时拒绝换向并保持中立")
	main.train_sim.set_state(0.0, 0.0)
	main.train_sim.throttle = 0.0
	var key_f := InputEventKey.new()
	key_f.pressed = true
	key_f.keycode = KEY_F
	ok(not main._dispatch_bound_shortcut(key_f), "鸣笛改键后旧 F 键不再触发已绑定的驾驶操作")
	main._set_direction(1)
	main._set_direction(1)
	ok(main.train_sim.direction == 1, "换向向前操作生效")
	main.home._on_reset_shortcuts_pressed()
	await process_frame
	ok(main.key_bindings.keycode("horn") == KEY_F and main.key_bindings.keycode("camera_cycle") == KEY_C and main.key_bindings.keycode("hud_toggle") == KEY_H and main.home.notice.contains("默认"), "设置页恢复默认可一次还原全部键位并刷新提示")
	main.home.close_home()
	await process_frame
	# 驾驶 HUD 菜单：独立画质面板不经过首页展示机位
	main.hud.toggle_menu()
	await process_frame
	ok(main.hud.is_menu_open() and main.hud.menu_panel.visible, "主场景驾驶中可弹出液态玻璃菜单")
	var before_quality := [main.cam_rig.mode, main.cam_rig.orbit_dist, main.cam_rig.orbit_yaw, main.cam_rig.orbit_pitch]
	main.hud._menu_buttons["quality"].pressed.emit()
	await process_frame
	ok(not main.home.is_open() and main.hud.quality_open and not main.hud.is_menu_open(), "驾驶菜单只打开画质浮层")
	main.home._quality_after_change("画质")
	await process_frame
	var quality_layer: Node = main.home.get_node("DriveQuality")
	ok(quality_layer.find_child("QualitySettingsCard",true,false) != null and quality_layer.find_child("PageBackHome",true,false) == null, "刷新后仅有画质卡")
	quality_layer.find_child("CloseDriveQuality",true,false).pressed.emit()
	ok(not main.hud.quality_open and not main.home.is_open() and before_quality == [main.cam_rig.mode, main.cam_rig.orbit_dist, main.cam_rig.orbit_yaw, main.cam_rig.orbit_pitch], "返回驾驶不重置相机")
	main.hud.toggle_menu()
	main.hud._menu_buttons["weather_panel"].pressed.emit()
	await process_frame
	ok(main.hud.weather_panel != null and main.hud.weather_panel.visible and not main.hud.is_menu_open(), "驾驶菜单“环境调节”在真实场景打开天气面板并收起菜单")
	main.hud.set_weather_panel_visible(false)
	main.hud.toggle_menu()
	main.hud._menu_buttons["home"].pressed.emit()
	await process_frame
	ok(main.home.is_open() and main.home.current_page() == "", "驾驶菜单“返回首页”打开毛玻璃首页")
	main.home.close_home()
	await process_frame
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
	ok(main.hud._route_info.name == "成渝·山城探索线" and main.hud._route_info.seed == 19991220, "控制中心同步线路元数据")
	ok(int(main.hud.train_diagram.get_render_info()["seed"]) == 19991220 and String(main.hud.train_diagram.get_render_info()["route_id"]) == "chengyu_1999", "线路切换后运行图蓝色线路按新种子重算")
	var main_diag: Dictionary = main.hud.train_diagram.get_render_info()
	ok(main.train_sim.consist.train_number == "559" and String(main_diag["train_number_label"]) == "559次" and int(main_diag["active_car_count"]) == main.train_sim.consist.vehicles.size() and (main_diag["trains"] as Array).size() == 1, "主场景只显示实际的 559 次编组")

	main._apply_route_choice("guangnan_2001", 20010101)
	await process_frame
	ok(main.current_route_id == "guangnan_2001" and main.track_seed == 20010101 and main.hud._route_info.name == "粤海·南国晨光线", "第二次切换线路仍完整生效")
	main._on_scenery_density_changed(0.55)
	ok(approx(float(main.scenery_overrides["density"]), 0.55, 0.001) and approx(float(main.hud._route_info.density), 0.55), "密度变更驱动景物重生成并回写 UI")

	main._on_camera_mode_requested(1)
	ok(main.cam_rig.mode == 1 and main.hud._camera_mode == 1, "视角控制联动 CameraRig 与 HUD 状态（无视角按钮）")
	main._on_camera_mode_requested(CameraRig.Mode.ORBIT)
	main.hud.set_overlay_visible(false)
	main.hud.touch_toggle_button.pressed.emit()
	ok(not main.hud.drive_touch_panel.visible, "控制中心触屏开关联动 HUD 面板")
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

func _click_at(main, pos: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = pos
	main._input(press)
	main._handle_camera_mouse_button(press)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = pos
	main._input(release)
	main._handle_camera_mouse_button(release)
	# 模拟 _input 里 call_deferred("_reset_camera_pointer") 在本次输入分发结束后的兜底清理
	main._reset_camera_pointer()

func _test_camera_orbit_interior(main) -> void:
	print("\n[camera] 环绕视角 / 点击选车 / 长按入车 / 极简内饰")
	var rig: CameraRig = main.cam_rig
	var cam: Camera3D = rig.cam
	var node = main.train_node
	var n: int = node.vehicle_count()
	ok(JHCatalog.CAMERA_MODES.size() == 6 and CameraRig.MODE_NAMES.size() == 6 and String(CameraRig.MODE_NAMES[CameraRig.Mode.FREE]) == "自由视角", "视角目录包含 6 种视角（含自由视角）")
	ok(rig.mode == CameraRig.Mode.ORBIT and main.hud._camera_mode == 3 and main.hud.get("camera_buttons") == null, "默认即为绕车自由旋转视角且已取消视角按钮")
	ok(main.home.get("_selected_cam_mode") == null and main.home.get("_on_camera_mode_chosen") == null, "首页默认驾驶视角按钮已取消")
	ok(n == 4, "默认编组 4 辆可拾取车辆 (%d)" % n)

	# --- 车辆插件节点 / 三档车灯光效 / 转向架、轮对、雨刷、受电弓 ---
	ok(node.model_loaded and String(node.model_info.get("model_name", "")) == "SS1", "SS1 插件 GLB 已加载且型号名为 SS1")
	var parts: Dictionary = node.model_info.get("plugin_parts", {})
	ok(int(parts.get("bogey", 0)) == 2 and int(parts.get("wheel", 0)) == 6 and int(parts.get("wiper", 0)) == 4 and int(parts.get("pantograph", 0)) == 2, "插件节点齐全: bogey=2 wheel=6 wiper=4 pantograph=2 (%s)" % str(parts))
	ok(int(parts.get("light_l", 0)) == 2 and int(parts.get("light_m", 0)) == 8 and int(parts.get("light_s", 0)) == 0, "三档灯命名统计: light_l=2 light_m=8 light_s=0")
	ok(node.headlights.size() == 3 and node.tail_lights.size() == 4, "前端大灯 + 外侧副灯共 3 盏前照灯，内侧 4 盏红标志灯 (前 %d / 红 %d)" % [node.headlights.size(), node.tail_lights.size()])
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
	ok(int(tier_counts.get("l", 0)) == 1 and int(tier_counts.get("m", 0)) == 2 and light_scale_ok, "前照灯档位倍率生效：大灯 1 盏 1.0 / 外侧副灯 2 盏 0.55")
	ok(light_pos_ok and light_dir_ok, "每盏前照灯位置与命名灯节点重合、朝向沿节点 -Z")
	var tail_ok := true
	var rear_right_count := 0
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
		if light.position.distance_to(ttr.origin) > 0.02:
			tail_ok = false
		if light.light_volumetric_fog_energy > 0.001 or light.light_energy > 1.0 or light.shadow_enabled:
			tail_ok = false
		if bool(light.get_meta("rear_right", false)):
			rear_right_count += 1
	ok(tail_ok and rear_right_count == 1, "红标志灯只做暗红点光：无体积散射、不投影、低能量，且只有尾端右侧一盏标为 rear_right")
	ok(node.marker_lenses.size() == 4, "内侧 4 盏小灯换成暗红标志灯玻璃 (%d)" % node.marker_lenses.size())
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
	# --- 转向架绕立轴随线路偏转；拖车轮对绕车轴滚动 ---
	var bog_a := node.model_root.find_child("bogey_A", true, false) as Node3D
	var bog_b := node.model_root.find_child("bogey_B", true, false) as Node3D
	main.train_sim.s = s_backup
	node.sync_to_track()
	var yaw_a := bog_a.rotation.y
	var yaw_b := bog_b.rotation.y
	ok(absf(yaw_a) > 0.0005 and signf(yaw_a) != signf(yaw_b), "SS1 转向架过弯时绕立轴反向偏转 (A=%.4f / B=%.4f rad)" % [yaw_a, yaw_b])
	var body_yaw: float = node._heading_of_basis(node.global_transform.basis)
	var off_a: float = -node._node_transform_in_train(bog_a).origin.z
	var exp_a := wrapf(node._heading_of_basis(main.track.sample_transform(s_backup + off_a).basis) - body_yaw, -PI, PI)
	ok(absf(wrapf(yaw_a - exp_a, -PI, PI)) < 0.001, "转向架 A 偏转角与该处轨道切线一致 (Δ=%.5f rad)" % wrapf(yaw_a - exp_a, -PI, PI))
	var tv: TrailerVisual = node.trailer_visual
	var t_item: Dictionary = tv._items[0]
	var t_bogies: Array = t_item["bogies"]
	var t_wheels: Array = t_item["wheels"]
	ok(t_bogies.size() == 2 and t_wheels.size() == 8, "拖车生成前后 2 台转向架枢轴与 8 个轮对 (%d / %d)" % [t_bogies.size(), t_wheels.size()])
	var t_y0 := (t_bogies[0]["node"] as Node3D).rotation.y
	var t_y1 := (t_bogies[1]["node"] as Node3D).rotation.y
	ok(absf(t_y0) > 0.0005 and signf(t_y0) != signf(t_y1), "拖车转向架过弯时反向偏转 (%.4f / %.4f rad)" % [t_y0, t_y1])
	var t_wheel := t_wheels[0]["node"] as Node3D
	var t_w0 := t_wheel.rotation.y
	main.train_sim.s = s_backup + 2.0
	node.sync_to_track()
	ok(absf(t_wheel.rotation.y - t_w0) > 1.0, "拖车轮对绕车轴随走行距离滚动 (Δ=%.2f rad)" % (t_wheel.rotation.y - t_w0))
	main.train_sim.s = s_backup
	node.sync_to_track()
	var wiper_node := node.model_root.find_child("wiper_A1", true, false) as Node3D
	var wiper_r0 := wiper_node.rotation
	node.set_wiper_intensity(1.0)
	var wiper_moved := 0.0
	for i in 4:
		node._update_plugin_animations(0.16)
		var wr := wiper_node.rotation
		wiper_moved = maxf(wiper_moved, maxf(absf(wr.x - wiper_r0.x), maxf(absf(wr.y - wiper_r0.y), absf(wr.z - wiper_r0.z))))
	ok(wiper_moved > 0.01, "wiper_* 按 manifest 的简单动画随雨量摆动 (Δ=%.3f rad)" % wiper_moved)
	node.set_wiper_intensity(0.0)
	node._update_plugin_animations(0.0)

	# --- 进入环绕视角 ---
	main._on_camera_mode_requested(CameraRig.Mode.ORBIT)
	ok(rig.mode == CameraRig.Mode.ORBIT and main.hud._camera_mode == 3, "环绕视角联动 CameraRig 与 HUD 状态")
	ok(main.hud.get("cam_hint_panel") == null, "环绕视角不再显示底部操作提示条")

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
	ok(main.hud.find_child("CameraHoldPanel", true, false) == null, "长按进度条控件已移除（长按机制保留）")
	rig.update(0.4)
	ok(rig.mode == CameraRig.Mode.INTERIOR and rig.interior_target == 1, "长按满 1.2 秒：进入第 2 节车厢车内视角")
	main._process(0.0)
	await process_frame
	ok(not rig.hold_active and is_zero_approx(rig.hold_progress), "入车后长按计时清零")
	ok(main.hud._camera_mode == 4, "HUD 同步切换到车内视角状态")
	ok(main.hud.get("cam_hint_panel") == null, "车内视角不再显示底部操作提示条")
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
	ok(main.hud._camera_mode == 3, "HUD 回到环绕视角状态")

	# --- 两车钩间隙悬停：命中范围、主场景解挂图标、遮挡时不显示 ---
	rig.focus_vehicle(0, true)
	rig.orbit_yaw = 1.42
	rig.orbit_pitch = 0.18
	rig.orbit_dist = 28.0
	rig.update(0.0)
	await process_frame
	var gap0_sp: Vector2 = cam.unproject_position(rig.coupler_gap_world_transform(0).origin)
	ok(rig.pick_coupler_gap(gap0_sp) == 0, "鼠标位于相邻两车钩之间时命中连接口 0 (screen=%s)" % str(gap0_sp))
	ok(rig.pick_coupler_gap(sky_pos) == -1, "鼠标移到天空时不命中解挂范围")
	var hover_motion := InputEventMouseMotion.new()
	hover_motion.position = gap0_sp
	hover_motion.relative = Vector2.ZERO
	main._handle_camera_mouse_motion(hover_motion)
	ok(main._coupler_hover_gap == 0 and main.hud.coupler_hover_icon != null and main.hud.coupler_hover_icon.gap_index == 0 and main.hud.coupler_hover_icon.visible, "主场景在车钩间隙显示解挂图标")
	ok(main.hud.coupler_hover_icon.anchor.distance_to(gap0_sp) < 1.0, "解挂图标锚定在两车钩间隙的投影位置")
	hover_motion.position = sky_pos
	main._handle_camera_mouse_motion(hover_motion)
	ok(main._coupler_hover_gap == -1 and main.hud.coupler_hover_icon.gap_index == -1, "鼠标离开车钩间隙后解挂图标收起")
	rig.focus_vehicle(1, true)
	rig.orbit_yaw = 1.35
	rig.orbit_pitch = 0.22
	rig.orbit_dist = 38.0
	rig.update(0.0)
	await process_frame
	var gap1_sp: Vector2 = cam.unproject_position(rig.coupler_gap_world_transform(1).origin)
	ok(rig.pick_coupler_gap(gap1_sp) == 1, "第 2/3 节车之间的车钩间隙同样可命中")
	rig.focus_vehicle(0, true)
	rig.orbit_yaw = 0.0
	rig.orbit_pitch = 0.05
	rig.orbit_dist = 150.0
	rig.update(0.0)
	await process_frame
	var blocked_sp: Vector2 = cam.unproject_position(rig.coupler_gap_world_transform(0).origin)
	ok(rig.pick_coupler_gap(blocked_sp) == -1, "被车体遮挡的车钩间隙不显示解挂图标")
	main._clear_coupler_hover()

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
	ok(main.hud._camera_mode == 4, "自动入车后 HUD 同步到车内视角状态")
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

	# --- 自由视角：不显示坐标，点击车体重新追随 ---
	main._on_camera_mode_requested(CameraRig.Mode.ORBIT)
	rig.focus_vehicle(0, true)
	rig.orbit_yaw = 1.42
	rig.orbit_pitch = 0.20
	rig.orbit_dist = 34.0
	rig.update(0.0)
	await process_frame
	var free_cam_pos_before: Vector3 = cam.global_position
	var free_s_before: float = main.train_sim.s
	var blank_sp: Vector2 = cam.unproject_position(cam.global_position + Vector3.UP * 300.0)
	ok(rig.pick_vehicle(blank_sp) == -1, "自由视角测试的空白点确实未命中车体")
	# 空白处拖动旋转不算敲击
	var drag_press := InputEventMouseButton.new()
	drag_press.button_index = MOUSE_BUTTON_LEFT
	drag_press.pressed = true
	drag_press.position = blank_sp
	main._handle_camera_mouse_button(drag_press)
	var drag_motion := InputEventMouseMotion.new()
	drag_motion.position = blank_sp + Vector2(40.0, 0.0)
	drag_motion.relative = Vector2(40.0, 0.0)
	main._handle_camera_mouse_motion(drag_motion)
	var drag_release := InputEventMouseButton.new()
	drag_release.button_index = MOUSE_BUTTON_LEFT
	drag_release.pressed = false
	drag_release.position = blank_sp + Vector2(40.0, 0.0)
	main._handle_camera_mouse_button(drag_release)
	ok(rig.mode == CameraRig.Mode.ORBIT and main._blank_click_count == 0, "在空白处拖动旋转不算敲击，不累计进入自由视角")
	for c in 3:
		_click_at(main, blank_sp)
	ok(rig.mode == CameraRig.Mode.ORBIT and main._blank_click_count == 3, "连续敲击空白处 3 下仍保持环绕视角 (计数 %d)" % main._blank_click_count)
	main._blank_click_last_ms = Time.get_ticks_msec() - 2000
	_click_at(main, blank_sp)
	ok(rig.mode == CameraRig.Mode.ORBIT and main._blank_click_count == 1, "敲击间隔超时后重新计数")
	_click_at(main, blank_sp)
	_click_at(main, blank_sp)
	_click_at(main, blank_sp)
	ok(rig.mode == CameraRig.Mode.FREE and main.hud._camera_mode == 5, "连续敲击空白处 4 下进入自由视角")
	ok(cam.global_position.distance_to(free_cam_pos_before) < 0.05, "进入自由视角后相机停在原机位")
	ok(not rig.has_node("FreeCoordBeacon"), "进入自由视角不创建地面坐标牌")
	ok(not main.hud.toast_panel.visible or not main.hud.toast_label.text.contains("自由视角"), "进入自由视角不弹出坐标通知")
	var free_yaw0: float = rig.free_yaw
	var free_pitch0: float = rig.free_pitch
	rig.free_drag(Vector2(60.0, -30.0))
	ok(not is_equal_approx(rig.free_yaw, free_yaw0) and rig.free_pitch > free_pitch0 and cam.global_position.distance_to(free_cam_pos_before) < 0.05, "自由视角拖动只改变朝向，不移动机位")
	var free_fov0: float = rig.free_fov
	rig.orbit_zoom(2.0)
	ok(rig.free_fov < free_fov0 and approx(cam.fov, rig.free_fov, 0.01), "自由视角滚轮缩放视野 (%.1f → %.1f°)" % [free_fov0, rig.free_fov])
	# 列车开动后自由视角相机留在原地
	main.train_sim.set_state(free_s_before + 18.0, 0.0)
	node.sync_to_track()
	rig.update(0.0)
	ok(cam.global_position.distance_to(free_cam_pos_before) < 0.05, "列车移动后自由视角相机停在原世界坐标")
	main.train_sim.set_state(free_s_before, 0.0)
	node.sync_to_track()
	rig.update(0.0)
	await process_frame
	# 自由视角点击车体：重新追随该车并回到环绕视角
	var picked_idx := -1
	var picked_sp := Vector2.ZERO
	for i in n:
		var sp_i: Vector2 = cam.unproject_position(node.vehicle_world_transform(i) * Vector3(0.0, 2.0, 0.0))
		if rig.pick_vehicle(sp_i) == i:
			picked_idx = i
			picked_sp = sp_i
			break
	ok(picked_idx >= 0, "自由视角下至少有一节车体可点中 (%d)" % picked_idx)
	# 单击车体不再跟随：机位与朝向都不动
	var single_pos: Vector3 = cam.global_position
	var single_yaw: float = rig.free_yaw
	_click_at(main, picked_sp)
	ok(rig.mode == CameraRig.Mode.FREE and cam.global_position.distance_to(single_pos) < 0.05 and is_equal_approx(rig.free_yaw, single_yaw),
			"自由视角下单击车体不再跟随")
	# 同一节车连点两下才回环绕跟随
	_click_at(main, picked_sp)
	ok(rig.mode == CameraRig.Mode.ORBIT and rig.orbit_target == picked_idx, "自由视角下双击车体：重新追随该车回到环绕视角")
	ok(approx(rig.orbit_dist, node.vehicle_length(picked_idx) * 1.15 + 8.0, 0.01), "重新追随车体后恢复该车默认环绕距离")
	# 再次连点 4 下进入自由视角，Esc 返回环绕
	rig.focus_vehicle(0, true)
	rig.orbit_yaw = 1.42
	rig.orbit_pitch = 0.20
	rig.orbit_dist = 34.0
	rig.update(0.0)
	await process_frame
	blank_sp = cam.unproject_position(cam.global_position + Vector3.UP * 300.0)
	for c in 4:
		_click_at(main, blank_sp)
	ok(rig.mode == CameraRig.Mode.FREE, "再次连点 4 下重新进入自由视角")

	# --- 自由视角：车体拾取收紧（只有点准车体实心处才回原车） ---
	var tf0: Transform3D = node.vehicle_world_transform(picked_idx)
	var roof_sp: Vector2 = cam.unproject_position(tf0 * Vector3(0.0, 3.95, 0.0))
	ok(rig.pick_vehicle(roof_sp) == picked_idx and rig.pick_vehicle_strict(roof_sp) == -1, "自由视角收紧拾取：车顶边缘旧包围盒能点中、收紧后不算点中车体")
	var body_sp: Vector2 = cam.unproject_position(tf0 * Vector3(0.0, 2.0, 0.0))
	ok(rig.pick_vehicle_strict(body_sp) == picked_idx, "自由视角收紧拾取：点准车体中部仍能选中该车")

	# --- 自由视角：上下键只调整高度（离地高低），水平位置不动 ---
	var fwd_xz := Vector3(-sin(rig.free_yaw), 0.0, -cos(rig.free_yaw))
	var pos_before_move: Vector3 = rig.free_pos
	var agl0: float = rig.free_agl
	rig.free_move_height(4.0)
	ok(not rig.has_node("FreeCoordBeacon"), "自由升降不生成坐标牌")
	ok(absf(rig.free_pos.y - (pos_before_move.y + 4.0)) < 0.01 and Vector2(rig.free_pos.x, rig.free_pos.z).distance_to(Vector2(pos_before_move.x, pos_before_move.z)) < 0.0001, "自由视角 ↑ 升高 4 m：只改高度，水平位置不动")
	ok(absf((rig.free_agl - agl0) - 4.0) < 0.01, "自由视角升高后离地高度同步增加 (AGL %.2f → %.2f)" % [agl0, rig.free_agl])
	rig.free_move_height(-4.0)
	ok(absf(rig.free_pos.y - pos_before_move.y) < 0.01 and absf(rig.free_agl - agl0) < 0.01, "自由视角 ↓ 降回原高度")
	rig.free_move_height(-9999.0)
	ok(rig.free_pos.y - main.field.height_at(rig.free_pos.x, rig.free_pos.z) >= 1.19 and absf(rig.free_agl - 1.2) < 0.05, "自由视角降低有下限：贴地不低于 1.2 m")
	rig.free_move_height(agl0 - 1.2)
	ok(absf(rig.free_pos.y - pos_before_move.y) < 0.05, "自由视角升回原高度")

	# --- 自由视角：点击空白地面，机位移动到落点上方 ---
	rig.free_drag(Vector2(0.0, 40.0))
	var g_guess := rig.free_pos + fwd_xz * 22.0
	g_guess.y = main.field.height_at(g_guess.x, g_guess.z)
	var ground_sp: Vector2 = cam.unproject_position(g_guess)
	ok(ground_sp.x > 0.0 and ground_sp.x < 1600.0 and ground_sp.y > 0.0 and ground_sp.y < 900.0, "自由视角测试地面点落在屏幕内 (%s)" % str(ground_sp))
	var fov_before_ground: float = rig.free_fov
	var glide_start: Vector3 = rig.free_pos
	_click_at(main, ground_sp)
	ok(rig.mode == CameraRig.Mode.FREE, "自由视角点击空白地面不会退出自由视角")
	ok(rig.free_glide_active and rig.free_pos.distance_to(glide_start) < 0.01, "点击空白地面不瞬移：开始时仍在原地并启动平滑飞行")
	# 飞行中途：位置在起点与落点之间，且相机带运动抖动（相机位置偏离基准机位）
	rig.update((rig.free_glide_dur) * 0.5)
	ok(not rig.has_node("FreeCoordBeacon"), "飞行途中不显示坐标")
	var glide_mid: Vector3 = rig.free_pos
	ok(glide_mid.distance_to(glide_start) > 0.5 and glide_mid.distance_to(rig.free_glide_to) > 0.5, "点击地面移动为渐进动画：中途机位在起终点之间")
	ok(cam.global_position.distance_to(rig.free_pos) > 0.004 and cam.global_position.distance_to(rig.free_pos) < 0.06, "点击地面飞行途中有柔和轻微运动抖动 (偏移 %.3f m)" % cam.global_position.distance_to(rig.free_pos))
	rig.update(rig.free_glide_dur + 0.2)
	ok(not rig.free_glide_active and rig.free_pos.distance_to(rig.free_glide_to) < 0.01, "平滑飞行结束到达落点上方")
	ok(Vector2(rig.free_pos.x, rig.free_pos.z).distance_to(Vector2(g_guess.x, g_guess.z)) < 6.0, "自由视角点击空白地面：机位移到落点上方 (偏差 %.2f m)" % Vector2(rig.free_pos.x, rig.free_pos.z).distance_to(Vector2(g_guess.x, g_guess.z)))
	ok(cam.global_position.distance_to(rig.free_pos) < 0.01, "飞行结束后抖动归零，相机稳定停在落点")
	var gy_click: float = main.field.height_at(rig.free_pos.x, rig.free_pos.z)
	ok(absf((rig.free_pos.y - gy_click) - rig.free_agl) < 0.05, "点击地面移动后仍保持相对地面高度")
	ok(not rig.has_node("FreeCoordBeacon"), "抵达后不显示坐标")
	ok(absf(rig.free_fov - fov_before_ground) < 0.01, "点击地面移动不改变缩放倍率")
	main._reset_camera_pointer()
	var esc_key := InputEventKey.new()
	esc_key.keycode = KEY_ESCAPE
	esc_key.pressed = true
	main._unhandled_input(esc_key)
	ok(rig.mode == CameraRig.Mode.ORBIT, "自由视角按 Esc 返回环绕")

	# --- C 键循环六种视角并正确收尾 ---
	main._on_camera_mode_requested(CameraRig.Mode.ORBIT)
	main._on_camera_cycle_requested()
	ok(rig.mode == CameraRig.Mode.INTERIOR and main.hud._camera_mode == 4, "视角循环：环绕 → 车内")
	main._on_camera_cycle_requested()
	ok(rig.mode == CameraRig.Mode.FREE and main.hud._camera_mode == 5, "视角循环：车内 → 自由视角")
	main._on_camera_cycle_requested()
	ok(rig.mode == CameraRig.Mode.CHASE and main.hud._camera_mode == 0 and node.model_root.visible, "视角循环：自由视角 → 追尾并恢复外侧车体")
	ok(main.hud.find_child("CameraHoldPanel", true, false) == null, "非环绕视角也没有长按进度控件")

	# --- 车内 / 追尾等其它视角同样可以空白处连点 4 下进入自由视角 ---
	main._on_camera_mode_requested(CameraRig.Mode.INTERIOR)
	var interior_blank := Vector2(800.0, 420.0)
	for i in 4:
		_click_at(main, interior_blank)
	ok(rig.mode == CameraRig.Mode.FREE, "车内视角空白处连点 4 下进入自由视角（能离开机车）")
	main._exit_free_to_orbit()
	main._on_camera_mode_requested(CameraRig.Mode.INTERIOR)
	main._reset_camera_pointer()
	var look_press := InputEventMouseButton.new()
	look_press.button_index = MOUSE_BUTTON_LEFT
	look_press.pressed = true
	look_press.position = interior_blank
	main._input(look_press)
	main._handle_camera_mouse_button(look_press)
	var look_motion := InputEventMouseMotion.new()
	look_motion.position = interior_blank + Vector2(30.0, 0.0)
	look_motion.relative = Vector2(30.0, 0.0)
	main._handle_camera_mouse_motion(look_motion)
	var look_release := InputEventMouseButton.new()
	look_release.button_index = MOUSE_BUTTON_LEFT
	look_release.pressed = false
	look_release.position = interior_blank + Vector2(30.0, 0.0)
	main._input(look_release)
	main._handle_camera_mouse_button(look_release)
	main._reset_camera_pointer()
	ok(rig.mode == CameraRig.Mode.INTERIOR and main._blank_click_count == 0, "车内拖动环顾不算空白敲击，不会误入自由视角")
	main._on_camera_mode_requested(CameraRig.Mode.CHASE)
	for i in 4:
		_click_at(main, interior_blank)
	ok(rig.mode == CameraRig.Mode.FREE, "追尾视角空白处连点 4 下进入自由视角")
	main._exit_free_to_orbit()
	main._on_camera_mode_requested(CameraRig.Mode.CHASE)

	# --- 解挂整套：停稳解挂、独立停留、惯性溜行与两车相遇自动连挂 ---
	main._on_camera_mode_requested(CameraRig.Mode.ORBIT)
	main.train_sim.throttle = 0.0
	main.train_sim.brake = 0.0
	main.train_sim.emergency = false
	main.train_sim.set_state(400.0, 0.0)
	node.sync_to_track()
	var before_count: int = main.train_sim.consist.vehicles.size()
	var before_len: float = main.train_sim.train_length_m
	ok(before_count == 4 and before_len > 80.0, "解挂前为 4 辆默认编组 (长 %.1f m)" % before_len)
	var world_before_1: Transform3D = node.vehicle_world_transform(1)
	var world_before_3: Transform3D = node.vehicle_world_transform(3)
	rig.focus_vehicle(0, true)
	rig.orbit_yaw = 1.42
	rig.orbit_pitch = 0.18
	rig.orbit_dist = 28.0
	rig.update(0.0)
	await process_frame
	# 停稳后点击：前部 1 台机车继续运行，后部 3 辆留在原地
	var gap_click_sp: Vector2 = cam.unproject_position(rig.coupler_gap_world_transform(0).origin)
	main._update_coupler_hover(gap_click_sp)
	ok(main._coupler_hover_gap == 0 and main.hud.coupler_hover_icon.visible, "停稳后车钩间隙显示解挂图标")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = gap_click_sp
	main._handle_camera_mouse_button(click)
	ok(main.train_sim.consist.vehicles.size() == 1 and node.trailer_visual.trailer_count() == 0, "点击解挂：前部仅保留本务机车")
	ok(node.detached_cuts.size() == 1 and int(node.detached_cuts[0]["vehicles"]) == 3, "被解挂的后部 3 辆车成为独立停留车列")
	var cut: Dictionary = node.detached_cuts[0]
	ok(absf(float(cut.get("velocity", 0.0))) < 0.001, "停稳解挂的后部车列初速度为 0")
	var detached_visual: TrailerVisual = cut["visual"]
	ok(detached_visual != null and detached_visual.trailer_count() == 3, "解挂后的 3 辆车均有独立外观节点")
	if detached_visual != null:
		var d1: Transform3D = detached_visual.get_vehicle_node(0).global_transform
		var d3: Transform3D = detached_visual.get_vehicle_node(2).global_transform
		ok(d1.origin.distance_to(world_before_1.origin) < 0.05 and d3.origin.distance_to(world_before_3.origin) < 0.05, "解挂后后部车辆保持原世界位置不跳变")
	ok(main.train_sim.train_length_m < before_len and main.train_sim.trailer_count == 0, "解挂后前部列车长度/质量即时重算 (%.1f → %.1f m)" % [before_len, main.train_sim.train_length_m])
	ok(main.hud.toast_label.text.contains("解挂") and main._coupler_hover_gap == -1, "解挂成功提示并收起图标")
	var parked: Array = main._parked_signal_segments()
	ok(parked.size() == 1 and float(parked[0]["length"]) > 20.0, "解挂停留车列计入信号占用")
	if detached_visual != null:
		var parked_pos_before: Vector3 = detached_visual.get_vehicle_node(0).global_transform.origin
		main.train_sim.set_state(450.0, 0.0)
		node.sync_to_track()
		await process_frame
		ok(detached_visual.get_vehicle_node(0).global_transform.origin.distance_to(parked_pos_before) < 0.001, "前车移动后解挂车列原地停留")
		ok(node.global_transform.origin.distance_to(main.track.sample_transform(450.0).origin) < 0.01, "前部机车独立运行到新里程")

	# --- 两车相遇自动挂车：主车列倒退碰到停留车列 ---
	main.train_sim.throttle = 0.0
	main.train_sim.brake = 0.0
	main.train_sim.emergency = false
	main.train_sim.direction = -1
	main.train_sim.travel_sign = -1
	main.train_sim.set_state(425.0, 5.0)
	node.sync_to_track()
	var couple_ev: Array = []
	for k in 1200:
		main.train_sim.update(1.0 / 60.0)
		couple_ev = node.step_detached(1.0 / 60.0)
		if not couple_ev.is_empty():
			main._on_detached_couple_events(couple_ev)
			break
	ok(not couple_ev.is_empty() and str(couple_ev[0].get("type", "")) == "couple_main", "前部车列倒退与停留车列相遇时自动连挂")
	ok(main.train_sim.consist.vehicles.size() == before_count and node.detached_cuts.is_empty(), "自动连挂后恢复 4 辆编组且独立车列移除")
	ok(node.trailer_visual.trailer_count() == 3 and absf(main.train_sim.train_length_m - before_len) < 0.05, "自动连挂后主列车外观与长度恢复 (%.1f m)" % main.train_sim.train_length_m)
	ok(main.hud.toast_label.text.contains("自动连挂"), "自动连挂成功提示")
	ok(main.signal_system.signalling.extra_segments.is_empty(), "自动连挂后停留车列让出额外信号占用")

	# --- 行进中解挂：后部继承速度，溜行追上停住的主车列时再次自动挂车 ---
	main.train_sim.throttle = 0.0
	main.train_sim.brake = 0.0
	main.train_sim.emergency = false
	main.train_sim.direction = 1
	main.train_sim.travel_sign = 1
	main.train_sim.set_state(600.0, 5.0)
	node.sync_to_track()
	rig.focus_vehicle(0, true)
	rig.update(0.0)
	await process_frame
	gap_click_sp = cam.unproject_position(rig.coupler_gap_world_transform(0).origin)
	main._update_coupler_hover(gap_click_sp)
	var moving_click := InputEventMouseButton.new()
	moving_click.button_index = MOUSE_BUTTON_LEFT
	moving_click.pressed = true
	moving_click.position = gap_click_sp
	main._handle_camera_mouse_button(moving_click)
	ok(main.train_sim.consist.vehicles.size() == 1 and node.detached_cuts.size() == 1, "行进中点击解挂立即分离编组")
	var moving_cut: Dictionary = node.detached_cuts[0]
	ok(absf(float(moving_cut.get("velocity", 0.0)) - 5.0) < 0.01, "行进中解挂的后部车列继承原车速 (%.2f m/s)" % float(moving_cut.get("velocity", 0.0)))
	ok(main.hud.toast_label.text.contains("惯性溜行"), "行进中解挂提示后部惯性溜行")
	main.train_sim.set_state(600.0, 0.0)
	node.sync_to_track()
	var catch_ev: Array = []
	for k in 6:
		catch_ev = node.step_detached(1.0 / 60.0)
		if not catch_ev.is_empty():
			main._on_detached_couple_events(catch_ev)
			break
	ok(not catch_ev.is_empty() and str(catch_ev[0].get("type", "")) == "couple_main", "溜行车列追上停住的主车列时自动挂车")
	ok(main.train_sim.consist.vehicles.size() == before_count and node.detached_cuts.is_empty(), "溜行追尾后编组恢复 4 辆")

	# --- 纯惯性溜行：逐渐减速并在自然阻力下停稳 ---
	main.train_sim.throttle = 0.0
	main.train_sim.brake = 0.0
	main.train_sim.emergency = false
	main.train_sim.direction = 1
	main.train_sim.travel_sign = 1
	main.train_sim.set_state(600.0, 5.0)
	node.sync_to_track()
	ok(main._try_uncouple(0), "再次行进中解挂成功")
	main.train_sim.set_state(1100.0, 0.0)
	node.sync_to_track()
	var coast_cut: Dictionary = node.detached_cuts[0]
	var coast_s0 := float(coast_cut.get("head_s", 0.0))
	var coast_v0 := float(coast_cut.get("velocity", 0.0))
	var coast_visual: TrailerVisual = coast_cut["visual"]
	var coast_pos0: Vector3 = coast_visual.get_vehicle_node(0).global_transform.origin
	for k in 30:
		var coast_ev: Array = node.step_detached(1.0)
		if not coast_ev.is_empty():
			main._on_detached_couple_events(coast_ev)
	var coast_v1 := float(coast_cut.get("velocity", 0.0))
	var coast_s1 := float(coast_cut.get("head_s", 0.0))
	ok(coast_v1 < coast_v0 and coast_v1 > 0.0, "惯性溜行车列在阻力下逐渐减速但不会瞬间停住 (%.2f → %.2f m/s)" % [coast_v0, coast_v1])
	ok(coast_s1 > coast_s0 + 10.0, "惯性溜行车列沿轨道继续前进 (%.1f m)" % (coast_s1 - coast_s0))
	ok(coast_visual.get_vehicle_node(0).global_transform.origin.distance_to(coast_pos0) > 10.0, "惯性溜行同步更新独立车列外观位置")
	var park_moved: Array = main._parked_signal_segments()
	var coast_first_half := float((coast_cut["consist"] as Consist).vehicles[0].length_m) * 0.5
	ok(park_moved.size() == 1 and absf(float(park_moved[0]["head_s"]) - (coast_s1 + coast_first_half)) < 0.01, "溜行车列的信号占用随位置更新")
	var stop_steps := 30
	while float(coast_cut.get("velocity", 0.0)) > 0.0 and stop_steps < 500:
		node.step_detached(1.0)
		stop_steps += 1
	ok(float(coast_cut.get("velocity", 0.0)) == 0.0, "惯性溜行车列在自然阻力下最终停稳 (累计 %d s)" % stop_steps)
	var stopped_s := float(coast_cut.get("head_s", 0.0))
	node.step_detached(1.0)
	ok(absf(float(coast_cut.get("head_s", 0.0)) - stopped_s) < 0.0001, "停稳后的解挂车列保持原地")

	# --- 两段独立车列相遇也可自动合并连挂 ---
	var restore_ev: Array = []
	node._couple_cut_into_main(0, restore_ev)
	main._on_detached_couple_events(restore_ev)
	main.train_sim.set_state(800.0, 0.0)
	node.sync_to_track()
	ok(main.train_sim.consist.vehicles.size() == before_count and node.detached_cuts.is_empty(), "准备双停留车列场景：恢复 4 辆编组")
	ok(main._try_uncouple(1), "先解挂第 2/3 节，留下远端停留车列 [2,3]")
	ok(main.train_sim.consist.vehicles.size() == 2 and node.detached_cuts.size() == 1 and int(node.detached_cuts[0]["vehicles"]) == 2, "远端停留车列含 2 辆车")
	main.train_sim.set_state(830.0, 0.0)
	node.sync_to_track()
	main.train_sim.direction = -1
	main.train_sim.travel_sign = -1
	main.train_sim.set_state(830.0, 5.0)
	ok(main._try_uncouple(0), "主列倒车行进中再解挂第 1/2 节，形成第二段溜行车列")
	main.train_sim.set_state(830.0, 0.0)
	node.sync_to_track()
	ok(node.detached_cuts.size() == 2 and int(node.detached_cuts[1]["vehicles"]) == 1 and float(node.detached_cuts[1]["velocity"]) < -1.0, "第 2 节单独成为向后溜行的车列")
	var cut_couple_ev: Array = []
	for k in 900:
		cut_couple_ev = node.step_detached(1.0 / 60.0)
		if not cut_couple_ev.is_empty():
			main._on_detached_couple_events(cut_couple_ev)
			break
	ok(not cut_couple_ev.is_empty() and str(cut_couple_ev[0].get("type", "")) == "couple_cuts", "向后溜行的车列撞上远端停留车列时自动合并")
	ok(node.detached_cuts.size() == 1 and int(node.detached_cuts[0]["vehicles"]) == 3, "两段停留车列合并为原顺序的 3 辆编组")
	var merged_cut_visual: TrailerVisual = node.detached_cuts[0]["visual"]
	ok(merged_cut_visual != null and merged_cut_visual.trailer_count() == 3, "合并后的停留车列外观重建为 3 辆")
	var merged_ids: Array = []
	for vh in (node.detached_cuts[0]["consist"] as Consist).vehicles:
		merged_ids.append(vh.id)
	ok(merged_ids.size() == 3 and merged_ids[0] == "coach_25g" and merged_ids[2] == "coach_25g", "合并后仍保持 3 辆客车编组")
	ok(main.hud.toast_label.text.contains("合并"), "两段停留车列合并给出提示")
	ok(main._parked_signal_segments().size() == 1 and absf(float(main._parked_signal_segments()[0]["length"]) - float(node.detached_cuts[0]["length"])) < 0.01, "合并后信号占用合并为一段车列")
