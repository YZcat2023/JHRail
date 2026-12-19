class_name JHRailHUD
extends CanvasLayer
## 写实操作台驾驶 HUD 与设置中心：
## - 视觉：老胡桃木框、枪灰拉丝钢板、黄铜螺钉/刻度、工业黑体标题 + Bahnschrift 仪表数字；
## - 触屏：所有交互热区 ≥ 52px，设置中心可滑动，并带双排操纵台；
## - 设置中心：线路 / 车辆 / 插件管理（内容插件 + 可运行完整 GDScript 的界面风格修改器）。

signal route_requested(route_id: String, seed_value: int)
signal scenery_density_changed(density: float)
signal reseed_scenery_requested
signal camera_cycle_requested
signal train_reset_requested
signal horn_requested
signal signal_manual_occupancy_toggled(block_index: int, occupied: bool)
signal signal_lamp_fault_toggled(signal_index: int, lamp_index: int, failed: bool)
signal signal_quick_test_requested(kind: String)
signal signal_trip_ack_requested
signal touch_drive_toggled(enabled: bool)
signal theme_refreshed
signal home_page_requested(page_id: String)

const PAGE_ORDER := ["routes", "signals", "vehicles", "plugins", "diagram"]
const PAGE_META := {
	"routes": {
		"kicker": "CONTROL CONSOLE / 01",
		"title": "线路",
		"subtitle": "选择世纪环线，调整景物密度与随机种子。",
	},
	"signals": {
		"kicker": "CONTROL CONSOLE / 02",
		"title": "信号",
		"subtitle": "1980 年代三显示自动闭塞、轨道电路与通过信号机。",
	},
	"vehicles": {
		"kicker": "CONTROL CONSOLE / 03",
		"title": "车辆",
		"subtitle": "韶山1型 0809 号机车、绕车观察与触屏驾驶。",
	},
	"plugins": {
		"kicker": "CONTROL CONSOLE / 04",
		"title": "插件管理",
		"subtitle": "内容插件与可运行完整 GDScript 的界面风格修改器。",
	},
	"diagram": {
		"kicker": "CONTROL CONSOLE / 05",
		"title": "列车运行图",
		"subtitle": "黑底蓝图：纯蓝线条表示铁路线路，纯灰小圆角矩形是一节节编组车厢；滚轮缩放、拖拽查看 559次。",
	},
}

var manager: PluginManager
var gui_mods: JHRailGuiModManager
var weather_panel: WeatherPanel
var signal_widget: JHRailSignalWidget
var signal_panel: JHRailSignalPanel
var train_diagram: JHRailTrainDiagram
var gui_context: JHRailGuiContext
var theme: JHRailMillenniumTheme
var prefs: Dictionary = {}
var key_bindings: JHRailKeyBindings

var root: Control
var hud_layer_root: Control
var hud_decor_slot: Control
var overlay: Control
var overlay_decor_slot: Control
var scrim: ColorRect
var shell: PanelContainer
var sidebar_panel: PanelContainer
var sidebar_art: JHRailY2KBackdrop
var sidebar_decor_slot: Control
var paper_backdrop: JHRailY2KBackdrop
var loco_glyph: JHRailLocoGlyph
var sidebar_mod_status: Label
var header_route_pill: Label

var content_kicker: Label
var content_title: Label
var content_subtitle: Label
var nav_buttons: Dictionary = {}
var pages: Dictionary = {}
var current_page: String = "routes"

var env_display: EnvironmentReadout
var instrument_weather: WeatherModel
var last_night := false
var right_folded := false
var menu_button: JHRailHomeWidgets.GlassButton
var menu_panel: JHRailHomeWidgets.GlassPanel
var menu_catcher: Control
var _menu_open := false
var _menu_buttons: Dictionary = {}
var _glass_fonts: JHRailHomeWidgets.Fonts
signal lamp_changed(index: int, enabled: bool)
var lamps := [true,true,true,false,false]
var light_bank: Control
var driver_sim: TrainSim
var instruments: Control
var levers: Control

func _desk(panel: PanelContainer, right: bool, bank_view := false) -> Control:
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var view := preload("res://src/ui/driver_desk.gd").new()
	view.right = right
	view.bank = bank_view
	view.hud = self
	view.mouse_filter = Control.MOUSE_FILTER_STOP if right else Control.MOUSE_FILTER_IGNORE
	panel.add_child(view)
	return view

var speed_panel: PanelContainer
var speed_route_label: Label
var speed_value_label: Label
var speed_status_pill: Label
var throttle_label: Label
var brake_label: Label
var route_progress: ProgressBar
var distance_label: Label
var traction_label: Label
var drive_touch_panel: PanelContainer
var touch_toggle_button: Button
var touch_actions: Dictionary = {}


var route_hero_name: Label
var route_hero_code: Label
var route_hero_tagline: Label
var route_hero_sketch: JHRailRouteSketch
var route_metric_values: Dictionary = {}
var route_cards: Dictionary = {}
var density_slider: HSlider
var density_value_label: Label
var density_minus_btn: Button
var density_plus_btn: Button
var scenery_seed_label: Label
var scenery_total_label: Label
var route_extra_slot: VBoxContainer
var _density_dirty := false
var _density_pending := 1.0
var _density_wait := 0.22

var vehicle_live_values: Dictionary = {}
var consist_summary_label: Label
var vehicle_extra_slot: VBoxContainer

var plugin_summary_label: Label
var plugin_sub: Label
var plugin_box: VBoxContainer
var gui_mod_sub: Label
var gui_mod_box: VBoxContainer
var content_plugin_page: VBoxContainer
var gui_mod_page: VBoxContainer
var content_tab_button: Button
var gui_mod_tab_button: Button
var theme_preset_buttons: Dictionary = {}
var plugins_extra_slot: VBoxContainer
var _plugin_subpage: String = "content"
var _rebuilding := false

var toast_panel: JHRailHomeWidgets.GlassPanel
var toast_label: Label
var _toast_time := 0.0

class IndustrialPanel extends PanelContainer:
	var theme_ref: JHRailMillenniumTheme
	var surface_kind: String = "card"

	func _draw() -> void:
		if theme_ref != null:
			theme_ref.draw_panel_surface(self, Rect2(Vector2.ZERO, size), surface_kind)

	func set_surface_kind(kind: String) -> void:
		if surface_kind != kind:
			surface_kind = kind
			queue_redraw()

class CamHoldBar extends Control:
	var progress := 0.0

	func set_progress(v: float) -> void:
		var nv := clampf(v, 0.0, 1.0)
		if not is_equal_approx(nv, progress):
			progress = nv
			queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.09, 0.08, 0.07, 0.85))
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.79, 0.63, 0.37, 0.9), false, 1.0)
		var fw := maxf((size.x - 4.0) * progress, 0.0)
		if fw > 0.0:
			draw_rect(Rect2(Vector2(2.0, 2.0), Vector2(fw, maxf(size.y - 4.0, 0.0))), Color(0.90, 0.72, 0.40))

var _style_bindings: Array = []
var _surface_panels: Array = []
var _color_bindings: Array = []
var _ui_controls: Dictionary = {}
var _slots: Dictionary = {}
var _route_info: Dictionary = {}
var _last_hud_data: Dictionary = {}
var _camera_mode := 0
var _touch_drive_enabled := true
var cam_hold_panel: PanelContainer
var cam_hold_label: Label
var cam_hold_bar: CamHoldBar
var coupler_hover_icon: Control
var _camera_focus: Dictionary = {}

func setup(p_manager: PluginManager) -> void:
	manager = p_manager
	layer = 10
	prefs = JHRailPrefs.load_data()
	key_bindings = JHRailKeyBindings.new()
	key_bindings.changed.connect(_on_key_bindings_changed)
	theme = JHRailMillenniumTheme.new(String(prefs.get("theme_preset", "vermilion")))
	_touch_drive_enabled = bool(prefs.get("touch_drive", true))
	root = Control.new()
	root.name = "HUDRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = theme.make_theme()
	add_child(root)
	_ui_controls["root"] = root
	_build_hud()
	_build_overlay()
	_build_toast()
	_build_coupler_hover_icon()
	gui_context = JHRailGuiContext.new()
	gui_context.hud = self
	gui_context.theme = theme
	refresh_visual_theme()
	set_touch_drive_enabled(_touch_drive_enabled, false)
	set_theme_preset(theme.preset_id, false)
	_set_page("routes", false)
	set_overlay_visible(false)

func attach_key_bindings(bindings: JHRailKeyBindings) -> void:
	if bindings == null:
		bindings = JHRailKeyBindings.new()
	if key_bindings != null and key_bindings != bindings and key_bindings.changed.is_connected(_on_key_bindings_changed):
		key_bindings.changed.disconnect(_on_key_bindings_changed)
	key_bindings = bindings
	if not key_bindings.changed.is_connected(_on_key_bindings_changed):
		key_bindings.changed.connect(_on_key_bindings_changed)
	_refresh_weather_key_hint()

func _on_key_bindings_changed() -> void:
	_refresh_weather_key_hint()
	_refresh_menu_labels()

func _refresh_weather_key_hint() -> void:
	if weather_panel == null:
		return
	var b := key_bindings if key_bindings != null else JHRailKeyBindings.new()
	weather_panel.set_toggle_key_name(b.key_name("weather_panel"))

func attach_gui_mods(p_mods: JHRailGuiModManager) -> void:
	gui_mods = p_mods
	if gui_mods != null and not gui_mods.changed.is_connected(_on_gui_mods_changed):
		gui_mods.changed.connect(_on_gui_mods_changed)
	refresh_gui_mods()

func get_gui_mod_context() -> JHRailGuiContext:
	return gui_context

func get_ui_control(control_id: String) -> Control:
	var c = _ui_controls.get(control_id, null)
	return c as Control if is_instance_valid(c) else null

func get_ui_slot(slot_name: String) -> Control:
	var c = _slots.get(slot_name, null)
	return c as Control if is_instance_valid(c) else null

func get_ui_slot_names() -> Array:
	return ["hud_decor", "sidebar_decor", "overlay_decor", "route_extra", "vehicle_extra", "plugins_extra"]

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if not ke.pressed or ke.echo:
		return
	if root == null or not root.visible:
		return
	if key_bindings.matches_event(ke, "control_center"):
		set_menu_open(false)
		set_overlay_visible(not overlay.visible, current_page)
		get_viewport().set_input_as_handled()
	elif ke.keycode == KEY_ESCAPE and _menu_open:
		set_menu_open(false)
		get_viewport().set_input_as_handled()
	elif ke.keycode == KEY_ESCAPE and overlay.visible:
		set_overlay_visible(false)
		get_viewport().set_input_as_handled()
	elif key_bindings.matches_event(ke, "weather_panel"):
		toggle_weather_panel()
		get_viewport().set_input_as_handled()
	elif ke.keycode == KEY_M:
		if overlay.visible and current_page == "diagram":
			set_overlay_visible(false)
		else:
			open_settings_page("diagram")
		get_viewport().set_input_as_handled()
	elif ke.keycode == KEY_P:
		if overlay.visible and current_page == "plugins":
			set_overlay_visible(false)
		else:
			open_settings_page("plugins")
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	_update_instrument_daylight()
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time <= 0.0 and toast_panel != null:
			toast_panel.visible = false
	if _density_dirty:
		_density_wait -= delta
		if _density_wait <= 0.0:
			_density_dirty = false
			scenery_density_changed.emit(clampf(_density_pending, 0.4, 1.6))

func is_overlay_open() -> bool:
	return _menu_open or (overlay != null and overlay.visible and root != null and root.visible) or (weather_panel != null and weather_panel.visible)

func set_root_visible(v: bool) -> void:
	if root != null:
		root.visible = v
	if not v:
		clear_coupler_hover()
		set_menu_open(false)
		if weather_panel != null:
			weather_panel.set_panel_visible(false)
		_release_touch_actions()

func open_settings_page(page_id: String) -> void:
	set_overlay_visible(true, page_id)

func set_overlay_visible(v: bool, page_id: String = "") -> void:
	if overlay == null:
		return
	if v and _menu_open:
		set_menu_open(false)
	overlay.visible = v
	if toast_panel != null and toast_panel.visible:
		_layout_toast()
	if v and weather_panel != null and weather_panel.visible:
		weather_panel.set_panel_visible(false)
	_release_touch_actions()
	if v:
		clear_coupler_hover()
		if page_id != "":
			_set_page(page_id, true)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if current_page == "plugins":
			refresh_plugins()
			refresh_gui_mods()
		if gui_mods != null:
			gui_mods.notify_ui_event("overlay_opened", {"page": current_page})
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if gui_mods != null:
			gui_mods.notify_ui_event("overlay_closed", {"page": current_page})

func set_coupler_hover(gap_index: int, screen_pos: Vector2) -> void:
	if coupler_hover_icon == null:
		return
	coupler_hover_icon.show_gap(gap_index, screen_pos)

func clear_coupler_hover() -> void:
	if coupler_hover_icon != null:
		coupler_hover_icon.clear_gap()

func _build_coupler_hover_icon() -> void:
	coupler_hover_icon = preload("res://src/ui/coupler_hover_icon.gd").new()
	coupler_hover_icon.name = "CouplerHoverIcon"
	coupler_hover_icon.z_index = 80
	root.add_child(coupler_hover_icon)

func toggle_plugin_panel() -> void:
	if overlay.visible and current_page == "plugins":
		set_overlay_visible(false)
	else:
		open_settings_page("plugins")

func set_plugin_panel_visible(v: bool) -> void:
	if v:
		open_settings_page("plugins")
	else:
		set_overlay_visible(false)

func _update_instrument_daylight() -> void:
	if instrument_weather == null or light_bank == null:
		return
	var night := instrument_weather.daylight(instrument_weather.time_hours) < 0.35
	if night != last_night:
		last_night = night
		lamps[3] = night
		light_bank.queue_redraw()
		instruments.queue_redraw()
func attach_weather_model(m: WeatherModel) -> void:
	instrument_weather = m
	_update_instrument_daylight()
	if weather_panel == null:
		weather_panel = WeatherPanel.new()
		weather_panel.name = "WeatherPanel"
		weather_panel.visible = false
		root.add_child(weather_panel)
	weather_panel.set_theme_ref(theme)
	weather_panel.setup(m)
	_refresh_weather_key_hint()

func toggle_weather_panel() -> void:
	set_weather_panel_visible(not (weather_panel != null and weather_panel.visible))

func set_weather_panel_visible(v: bool) -> void:
	if weather_panel == null:
		return
	if v:
		if _menu_open:
			set_menu_open(false)
		if overlay != null and overlay.visible:
			set_overlay_visible(false)
		weather_panel.z_index = 55
		weather_panel.set_panel_visible(true)
	else:
		weather_panel.set_panel_visible(false)

func _bind_box(target: Control, key: String, factory: Callable) -> void:
	target.add_theme_stylebox_override(key, factory.call(theme))
	_style_bindings.append({"target": target, "key": key, "factory": factory})

func _bind_color_resolver(target: Control, key: String, resolver: Callable) -> void:
	target.add_theme_color_override(key, resolver.call(theme))
	_color_bindings.append({"target": target, "key": key, "resolver": resolver})

func _bind_color(target: Control, key: String, color_key: String, alpha: float = -1.0) -> void:
	_bind_color_resolver(target, key, func(t: JHRailMillenniumTheme) -> Color:
		var c := t.color(color_key)
		if alpha >= 0.0:
			c.a = alpha
		return c
	)

func _bind_panel(panel: Control, kind: String) -> void:
	_bind_box(panel, "panel", func(t: JHRailMillenniumTheme) -> StyleBoxFlat:
		return t.panel_style(kind)
	)

func _bind_button_state(btn: Button, variant: String, state: String) -> void:
	_bind_box(btn, state, func(t: JHRailMillenniumTheme) -> StyleBoxFlat:
		return t.button_style(variant, state)
	)

func _bind_button_color(btn: Button, theme_key: String, variant: String, state: String) -> void:
	_bind_color_resolver(btn, theme_key, func(t: JHRailMillenniumTheme) -> Color:
		return t.button_font_color(variant, state)
	)

func _bind_button_styles(btn: Button, variant: String) -> void:
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		_bind_button_state(btn, variant, state)

func _bind_button_colors(btn: Button, variant: String) -> void:
	var states := {
		"font_color": "normal", "font_hover_color": "hover", "font_pressed_color": "pressed",
		"font_hover_pressed_color": "pressed", "font_focus_color": "normal", "font_disabled_color": "disabled",
	}
	for theme_key in states.keys():
		_bind_button_color(btn, String(theme_key), variant, String(states[theme_key]))

func _make_label(text: String, size: int = 15, color_key: String = "text", font_kind: String = "body") -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", theme.font(font_kind))
	l.add_theme_font_size_override("font_size", size)
	_bind_color(l, "font_color", color_key)
	return l

func _make_wrap(text: String, size: int = 13, color_key: String = "text_muted", font_kind: String = "body") -> Label:
	var l := _make_label(text, size, color_key, font_kind)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

func _make_button(text: String, variant: String = "secondary", min_height: float = 52.0, font_size: int = 15, font_kind: String = "body") -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0.0, min_height)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", theme.font(font_kind))
	b.add_theme_font_size_override("font_size", font_size)
	_bind_button_styles(b, variant)
	_bind_button_colors(b, variant)
	return b

func _make_pill(text: String, bg_key: String, fg_key: String) -> Label:
	var l := _make_label(text, 12, fg_key)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bind_box(l, "normal", func(t: JHRailMillenniumTheme) -> StyleBoxFlat:
		return t.pill_style(bg_key)
	)
	return l

func _bind_scrollbar_state(vbar: ScrollBar, key: String) -> void:
	_bind_box(vbar, key, func(t: JHRailMillenniumTheme) -> StyleBoxFlat:
		return t.scrollbar_style(key)
	)

func _make_scroll(min_height: float = 160.0) -> ScrollContainer:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.custom_minimum_size = Vector2(0.0, min_height)
	sc.follow_focus = true
	sc.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var vbar := sc.get_v_scroll_bar()
	vbar.custom_minimum_size.x = 14.0
	for key in ["scroll", "grabber", "grabber_highlight", "grabber_pressed"]:
		_bind_scrollbar_state(vbar, String(key))
	return sc

func _register_control(id: String, control: Control) -> void:
	_ui_controls[id] = control

func _register_slot(slot_name: String, control: Control) -> void:
	_slots[slot_name] = control

var _last_status_color_key: String = "jade"

func _make_panel(kind: String) -> PanelContainer:
	var p := IndustrialPanel.new()
	p.theme_ref = theme
	p.surface_kind = kind
	_surface_panels.append(p)
	_bind_panel(p, kind)
	return p

class EnvironmentReadout extends Control:
	const LED_RED := Color("ff4940")
	const SEGMENTS := [63,6,91,79,102,109,125,7,127,111]
	var face: Font
	var values := ["晴","10:00","20","轨面干燥","等待"]

	func refresh(weather: String,clock: String,temp: int,surface: String,signal_text: String = "等待") -> void:
		var next := [weather,clock,str(temp),surface,signal_text]
		if values != next:
			values = next
			queue_redraw()

	func caption(x: int,y: int,t: String,px: int,c: Color) -> void:
		var width := face.get_string_size(t,0,-1,px).x
		var pos := Vector2(round(x-width/2),y)
		if c == LED_RED:
			draw_string_outline(face,pos,t,0,-1,px,3,Color("ff170912"))
			draw_string_outline(face,pos,t,0,-1,px,1,Color("ff210e30"))
		draw_string(face,pos,t,0,-1,px,c)

	func digits(x: float,t: String) -> void:
		var endpoints := [Vector2(2,0),Vector2(14,0),Vector2(16,2),Vector2(16,12),Vector2(16,16),Vector2(16,26),Vector2(14,28),Vector2(2,28),Vector2(0,26),Vector2(0,16),Vector2(0,12),Vector2(0,2),Vector2(2,14),Vector2(14,14)]
		for ch in t:
			if ch == ":":
				for y in [38,50]:
					draw_circle(Vector2(x+1,y),5,Color("ff17091a"),true,-1,true)
					draw_circle(Vector2(x+1,y),2,LED_RED)
				x += 9
				continue
			var mask: int = 64 if ch=="-" else SEGMENTS[int(ch)]
			var o := Vector2(x,30)
			for k in 7:
				var a: Vector2 = o+endpoints[2*k]
				var b: Vector2 = o+endpoints[2*k+1]
				if mask & (1<<k):
					draw_line(a,b,Color("ff0a0714"),11,true)
					draw_line(a,b,Color("ff170929"),7,true)
					draw_line(a,b,Color("ff25174a"),5,true)
				draw_line(a,b,LED_RED if mask & (1<<k) else Color("301819"),3,true)
			x += 22

	func _draw() -> void:
		for i in 3:
			var frame := StyleBoxFlat.new()
			frame.set_corner_radius_all(10-i*2)
			frame.bg_color = [Color("727779"),Color("353b3f"),Color("101314")][i]
			draw_style_box(frame,Rect2(Vector2.ZERO,size).grow(-[0,1,5][i]))
		for x in [98,225,326,430]: draw_line(Vector2(x,15),Vector2(x,61),Color("404240"))
		for i in 5: caption([52,161,276,377,482][i],22,["天气","时间","气温","轨面","通过信号"][i],12,Color("bdc0b9"))
		caption(52,53,values[0],18,LED_RED)
		digits(116,values[1])
		digits(266-11*values[2].length(),values[2])
		caption(310,51,"°C",16,LED_RED)
		caption(377,53,values[3].trim_prefix("轨面"),18,LED_RED)
		var aspect_name: String = String(values[4])
		if aspect_name in ["绿灯", "黄灯", "红灯", "绿黄灯", "红黄灯", "白灯"]:
			var lamp_center := Vector2(482.0, 47.0)
			draw_circle(lamp_center + Vector2(0,1),12,Color("180b0d"))
			draw_circle(lamp_center,10,Color("30383a"))
			var top_color := Color("101516")
			var bottom_color := Color("101516")
			match aspect_name:
				"绿灯": top_color = Color("55f28b"); bottom_color = Color("55f28b")
				"黄灯": top_color = Color("ffd34f"); bottom_color = Color("ffd34f")
				"红灯": top_color = LED_RED; bottom_color = LED_RED
				"绿黄灯": top_color = Color("55f28b"); bottom_color = Color("ffd34f")
				"红黄灯": top_color = LED_RED; bottom_color = Color("ffd34f")
				"白灯": top_color = Color("fff8e8"); bottom_color = Color("fff8e8")
			draw_circle(lamp_center,8.2,top_color)
			if top_color != bottom_color:
				var lower_half := PackedVector2Array([lamp_center])
				for segment in 17:
					var angle := PI * float(segment) / 16.0
					lower_half.append(lamp_center + Vector2(cos(angle), sin(angle)) * 8.2)
				draw_colored_polygon(lower_half,bottom_color)
				draw_arc(lamp_center,8.2,0.0,TAU,32,Color("aeb7b6"),0.8,true)
			draw_circle(lamp_center+Vector2(-2.5,-3),1.8,Color(1,1,1,0.5))
		else:
			caption(482,53,aspect_name,18,LED_RED)

class FoldButton extends Button:
	var right_side := false
	func _draw() -> void:
		var c := size*.5
		var dx := 1 if right_side != button_pressed else -1
		draw_colored_polygon(PackedVector2Array([c+Vector2(dx*7,0),c+Vector2(-dx*5,-9),c+Vector2(-dx*5,9)]),Color("f2f4f3"))

func _add_fold_button(right_side: bool) -> void:
	var b := FoldButton.new()
	b.name = "FoldRight" if right_side else "FoldLeft"
	b.right_side = right_side
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.set_anchors_preset(Control.PRESET_CENTER_RIGHT if right_side else Control.PRESET_CENTER_LEFT)
	b.offset_left = -42 if right_side else 4
	b.offset_right = -4 if right_side else 42
	b.offset_top = -30
	b.offset_bottom = 30
	for state in ["normal","hover","pressed","hover_pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("525e65ec") if state.begins_with("hover") else Color("282f34de")
		style.set_corner_radius_all(10)
		style.set_border_width_all(1)
		style.border_color = Color("aab2b58c")
		b.add_theme_stylebox_override(state,style)
	var side := "右侧" if right_side else "左侧"
	b.tooltip_text = "收起"+side
	b.toggled.connect(func(folded: bool):
		b.tooltip_text = ("展开" if folded else "收起")+side
		if right_side:
			right_folded = folded
			signal_widget.visible = false
			drive_touch_panel.visible = _touch_drive_enabled and not folded
			if folded:
				_release_touch_actions()
				levers.drag = -1
		else:
			env_display.visible = not folded
			speed_panel.visible = not folded
	)
	hud_layer_root.add_child(b)

func _build_hud() -> void:
	hud_layer_root = Control.new()
	hud_layer_root.name = "HudLayer"
	hud_layer_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud_layer_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hud_layer_root)

	env_display = EnvironmentReadout.new()
	env_display.name = "EnvironmentReadout"
	env_display.face = theme.font("body")
	env_display.position = Vector2(24,24)
	env_display.size = Vector2(540,76)
	env_display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer_root.add_child(env_display)
	_register_control("hud_header",env_display)

	# 右上常驻：正视八灯位通过信号机与闭塞状态
	signal_widget = JHRailSignalWidget.new()
	signal_widget.name = "SignalWidget"
	signal_widget.theme_ref = theme
	signal_widget.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	signal_widget.offset_left = -232.0
	signal_widget.offset_right = -24.0
	signal_widget.offset_top = 94.0
	signal_widget.offset_bottom = 512.0
	signal_widget.visible = false
	signal_widget.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer_root.add_child(signal_widget)
	_register_control("signal_widget", signal_widget)

	# 左下：速度与运行仪表
	speed_panel = PanelContainer.new()
	speed_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	speed_panel.offset_left = 24.0
	speed_panel.offset_right = 458.0
	speed_panel.offset_top = -246.0
	speed_panel.offset_bottom = -24.0
	speed_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer_root.add_child(speed_panel)
	_register_control("speed_panel", speed_panel)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 4)
	sv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sv.hide() # 保留旧主题与插件的文本绑定
	speed_panel.add_child(sv)
	instruments = _desk(speed_panel, false)
	var s_top := HBoxContainer.new()
	s_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sv.add_child(s_top)
	speed_route_label = _make_label("线路 · 运行中", 14, "gold")
	speed_route_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s_top.add_child(speed_route_label)
	speed_status_pill = _make_pill("运行中", "card_jade", "jade")
	s_top.add_child(speed_status_pill)
	var s_main := HBoxContainer.new()
	s_main.add_theme_constant_override("separation", 8)
	s_main.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sv.add_child(s_main)
	speed_value_label = _make_label("0.0", 58, "dial_digit", "mono")
	speed_value_label.custom_minimum_size.x = 156.0
	s_main.add_child(speed_value_label)
	var unit_box := VBoxContainer.new()
	unit_box.size_flags_vertical = Control.SIZE_SHRINK_END
	unit_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s_main.add_child(unit_box)
	unit_box.add_child(_make_label("km/h", 15, "text_muted", "mono"))
	unit_box.add_child(_make_label("韶山1型", 11, "text_muted"))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s_main.add_child(spacer)
	var cmd_box := VBoxContainer.new()
	cmd_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cmd_box.add_theme_constant_override("separation", 5)
	cmd_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s_main.add_child(cmd_box)
	throttle_label = _make_label("牵引   0%", 15, "jade_bright")
	throttle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cmd_box.add_child(throttle_label)
	brake_label = _make_label("制动   0%", 15, "danger")
	brake_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	cmd_box.add_child(brake_label)
	route_progress = ProgressBar.new()
	route_progress.min_value = 0.0
	route_progress.max_value = 100.0
	route_progress.value = 0.0
	route_progress.show_percentage = false
	route_progress.custom_minimum_size = Vector2(0.0, 12.0)
	route_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bind_box(route_progress, "background", func(t: JHRailMillenniumTheme) -> StyleBoxFlat:
		return t._box(t.color("steel_dark"), 2, t.color("line_soft"), 1, 0, 0)
	)
	_bind_box(route_progress, "fill", func(t: JHRailMillenniumTheme) -> StyleBoxFlat:
		return t._box(t.color("brass"), 2, t.color("gold"), 1, 0, 0)
	)
	sv.add_child(route_progress)
	distance_label = _make_label("里程 0 / 0 m", 13, "text_muted", "mono")
	sv.add_child(distance_label)
	traction_label = _make_label("牵引力 0.0 kN · 黏着 0.32 · 功率 0 kW", 12, "text_muted")
	traction_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sv.add_child(traction_label)

	# 视角长按进度（仅环绕视角长按车体时显示）
	cam_hold_panel = _make_panel("hud_control")
	cam_hold_panel.name = "CameraHoldPanel"
	cam_hold_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	cam_hold_panel.offset_left = -160.0
	cam_hold_panel.offset_right = 160.0
	cam_hold_panel.offset_top = -289.0
	cam_hold_panel.offset_bottom = -241.0
	cam_hold_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cam_hold_panel.visible = false
	hud_layer_root.add_child(cam_hold_panel)
	var cam_hold_vbox := VBoxContainer.new()
	cam_hold_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cam_hold_vbox.add_theme_constant_override("separation", 4)
	cam_hold_panel.add_child(cam_hold_vbox)
	cam_hold_label = _make_label("长按 1.2 秒进入车内…", 12, "text_on_dark")
	cam_hold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cam_hold_vbox.add_child(cam_hold_label)
	cam_hold_bar = CamHoldBar.new()
	cam_hold_bar.custom_minimum_size = Vector2(0.0, 8.0)
	cam_hold_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cam_hold_vbox.add_child(cam_hold_bar)

	# 右下：双排驾驶面板
	drive_touch_panel = PanelContainer.new()
	drive_touch_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	drive_touch_panel.offset_left = -392.0
	drive_touch_panel.offset_right = -24.0
	drive_touch_panel.offset_top = -372.0
	drive_touch_panel.offset_bottom = -24.0
	drive_touch_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_layer_root.add_child(drive_touch_panel)
	_register_control("touch_panel", drive_touch_panel)
	levers = _desk(drive_touch_panel, true)
	var bank := PanelContainer.new()
	bank.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bank.offset_left = -165
	bank.offset_right = 165
	bank.offset_top = -177
	bank.offset_bottom = -69
	hud_layer_root.add_child(bank)
	light_bank = _desk(bank,false,true)
	light_bank.mouse_filter = Control.MOUSE_FILTER_STOP
	_add_fold_button(false)
	_add_fold_button(true)

	# HUD 装饰槽：修改器可在此绘制自建节点
	hud_decor_slot = Control.new()
	hud_decor_slot.name = "HudDecorSlot"
	hud_decor_slot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud_decor_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hud_decor_slot)
	_register_slot("hud_decor", hud_decor_slot)
	_build_hud_menu()

func _make_glass_label(text: String, font_size: int, color: Color, bold: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", _glass_fonts.bold if bold else _glass_fonts.ui)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.05, 0.46))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 2)
	return l

func _build_hud_menu() -> void:
	# 半透明液态玻璃菜单按钮 + 弹出菜单：控件与样式全部引用毛玻璃首页的共享实现
	_glass_fonts = JHRailHomeWidgets.Fonts.new()
	menu_catcher = Control.new()
	menu_catcher.name = "HudMenuCatcher"
	menu_catcher.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	menu_catcher.visible = false
	menu_catcher.gui_input.connect(_on_menu_catcher_input)
	hud_layer_root.add_child(menu_catcher)

	menu_button = JHRailHomeWidgets.GlassButton.new(_glass_fonts)
	menu_button.name = "MenuButton"
	menu_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	menu_button.offset_left = -152.0
	menu_button.offset_right = -24.0
	menu_button.offset_top = 24.0
	menu_button.offset_bottom = 80.0
	menu_button.configure("菜单", "menu", 128.0, 56.0, JHRailHome.LOOK_BTN, 15, 19, 14.0)
	menu_button.pressed.connect(toggle_menu)
	hud_layer_root.add_child(menu_button)
	_register_control("menu_button", menu_button)

	menu_panel = JHRailHomeWidgets.GlassPanel.new()
	menu_panel.name = "HudMenuPanel"
	menu_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	menu_panel.apply_look(JHRailHome.LOOK_PANEL)
	menu_panel.set_margins(22.0, 18.0)
	menu_panel.custom_minimum_size = Vector2(352.0, 0.0)
	menu_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	menu_panel.offset_left = -376.0
	menu_panel.offset_right = -24.0
	menu_panel.offset_top = 92.0
	menu_panel.offset_bottom = 92.0
	menu_panel.visible = false
	hud_layer_root.add_child(menu_panel)
	_register_control("menu_panel", menu_panel)

	var menu_v := VBoxContainer.new()
	menu_v.name = "MenuItems"
	menu_v.add_theme_constant_override("separation", 8)
	menu_panel.add_child(menu_v)

	var head := VBoxContainer.new()
	head.add_theme_constant_override("separation", 2)
	menu_v.add_child(head)
	head.add_child(_make_glass_label("驾驶菜单", 20, JHRailHome.COL_TEXT, true))
	head.add_child(_make_glass_label("控制中心、环境调节、设置与首页", 12, JHRailHome.COL_MUTED))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0.0, 4.0)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_v.add_child(gap)

	_add_menu_item(menu_v, "control_center", "控制中心", "gear", true)
	_add_menu_item(menu_v, "weather_panel", "环境调节", "env", false)
	_add_menu_item(menu_v, "shortcuts", "快捷键设置", "menu", false)
	_add_menu_item(menu_v, "home", "返回首页   F8", "home", false)
	_refresh_menu_labels()
	menu_panel.call_deferred("reset_size")

func _add_menu_item(parent: VBoxContainer, id: String, text: String, icon: String, primary: bool) -> void:
	var b := JHRailHomeWidgets.GlassButton.new(_glass_fonts)
	b.name = "MenuItem_" + id
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.configure(text, icon, 308.0, 54.0, JHRailHome.LOOK_BTN_PRIMARY if primary else JHRailHome.LOOK_BTN, 15, 19, 14.0)
	b.set_active(primary)
	b.pressed.connect(_on_menu_item_pressed.bind(id))
	parent.add_child(b)
	_menu_buttons[id] = b

func _refresh_menu_labels() -> void:
	if _menu_buttons.is_empty():
		return
	var bk := key_bindings if key_bindings != null else JHRailKeyBindings.new()
	if _menu_buttons.has("control_center"):
		(_menu_buttons["control_center"] as JHRailHomeWidgets.GlassButton).set_label_text("控制中心   " + bk.key_name("control_center"))
	if _menu_buttons.has("weather_panel"):
		(_menu_buttons["weather_panel"] as JHRailHomeWidgets.GlassButton).set_label_text("环境调节   " + bk.key_name("weather_panel"))

func is_menu_open() -> bool:
	return _menu_open

func toggle_menu() -> void:
	set_menu_open(not _menu_open)

func set_menu_open(v: bool) -> void:
	_menu_open = v
	if menu_panel != null:
		menu_panel.visible = v
		if v:
			menu_panel.call_deferred("reset_size")
	if menu_catcher != null:
		menu_catcher.visible = v
	if menu_button != null:
		menu_button.set_active(v)

func _on_menu_catcher_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		set_menu_open(false)
		if is_inside_tree():
			get_viewport().set_input_as_handled()

func _on_menu_item_pressed(id: String) -> void:
	set_menu_open(false)
	match id:
		"control_center":
			open_settings_page(current_page)
		"weather_panel":
			toggle_weather_panel()
		"shortcuts":
			home_page_requested.emit("settings")
		"home":
			home_page_requested.emit("")

func _make_drive_button(text: String, variant: String, action: String, hold: bool) -> Button:
	var b := _make_button(text, variant, 54.0, 14)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if hold:
		b.button_down.connect(_on_touch_hold.bind(action, true))
		b.button_up.connect(_on_touch_hold.bind(action, false))
	else:
		b.pressed.connect(_on_touch_tap.bind(action))
	return b

func _on_touch_hold(action: String, down: bool) -> void:
	if not _touch_drive_enabled or is_overlay_open():
		touch_actions[action] = false
		return
	touch_actions[action] = down

func _on_touch_tap(action: String) -> void:
	if is_overlay_open():
		return
	if action == "camera_cycle":
		camera_cycle_requested.emit()
	elif action == "horn":
		horn_requested.emit()

func _release_touch_actions() -> void:
	for key in touch_actions.keys():
		touch_actions[key] = false

func apply_touch_driving(dt: float, sim: TrainSim) -> void:
	if sim == null or not _touch_drive_enabled or is_overlay_open():
		return
	if bool(touch_actions.get("throttle_up", false)):
		sim.throttle = clampf(sim.throttle + dt * 0.55, 0.0, 1.0)
	if bool(touch_actions.get("throttle_down", false)):
		sim.throttle = clampf(sim.throttle - dt * 0.75, 0.0, 1.0)
	if bool(touch_actions.get("brake_up", false)):
		sim.brake = clampf(sim.brake + dt * 0.85, 0.0, 1.0)
	if bool(touch_actions.get("brake_down", false)):
		sim.brake = clampf(sim.brake - dt * 1.0, 0.0, 1.0)

func is_touch_emergency_held() -> bool:
	return _touch_drive_enabled and bool(touch_actions.get("emergency", false)) and not is_overlay_open()

func set_touch_drive_enabled(enabled: bool, emit_signal: bool = true) -> void:
	_touch_drive_enabled = enabled
	if drive_touch_panel != null:
		drive_touch_panel.visible = enabled and not right_folded
		light_bank.get_parent().visible = enabled
	if touch_toggle_button != null:
		touch_toggle_button.set_pressed_no_signal(enabled)
		touch_toggle_button.text = "触屏驾驶面板：已开启" if enabled else "触屏驾驶面板：已关闭"
	if not enabled:
		_release_touch_actions()
	if emit_signal:
		JHRailPrefs.save_patch({"touch_drive": enabled})
		touch_drive_toggled.emit(enabled)
		if gui_mods != null:
			gui_mods.notify_ui_event("touch_panel_toggled", {"enabled": enabled})
			gui_mods.notify_vehicle_changed(_vehicle_event_info())

func _on_touch_toggle_pressed() -> void:
	set_touch_drive_enabled(not _touch_drive_enabled, true)

func set_camera_mode(mode: int) -> void:
	_camera_mode = clampi(mode, 0, JHCatalog.CAMERA_MODES.size() - 1)
	if gui_mods != null:
		gui_mods.notify_vehicle_changed(_vehicle_event_info())

func set_camera_focus(info: Dictionary) -> void:
	_camera_focus = info
	var m := int(info.get("mode", 0))
	var in_focus_mode := (m == CameraRig.Mode.ORBIT or m == CameraRig.Mode.INTERIOR) and root != null and root.visible
	var hp := float(info.get("hold_progress", 0.0))
	var show_hold := in_focus_mode and m == CameraRig.Mode.ORBIT and hp > 0.0001
	if cam_hold_panel != null:
		if cam_hold_panel.visible != show_hold:
			cam_hold_panel.visible = show_hold
		if show_hold:
			var tgt := String(info.get("target_name", ""))
			var txt := ("长按 1.2 秒进入 %s…" % tgt) if tgt != "" else "长按 1.2 秒进入车内…"
			if cam_hold_label.text != txt:
				cam_hold_label.text = txt
			cam_hold_bar.set_progress(hp)

func _vehicle_event_info() -> Dictionary:
	return {
		"vehicle_id": String(JHCatalog.VEHICLE.get("id", "ss1_0809")),
		"camera_mode": _camera_mode,
		"camera": String(JHCatalog.CAMERA_MODES[_camera_mode]["name"]),
		"touch_drive": _touch_drive_enabled,
	}

func _surface_readout_text(d: Dictionary) -> String:
	var wet := float(d.get("wetness", 0.0))
	var snow := float(d.get("snow_cover", 0.0))
	if snow > 8.0:
		return "有积雪"
	if wet > 12.0:
		return "湿滑"
	if wet > 2.0:
		return "微湿"
	return "干燥"

func _signal_readout_text(raw: Variant) -> String:
	if not raw is Dictionary:
		return "等待"
	var next: Dictionary = raw.get("next", {})
	if next.is_empty():
		return "等待"
	return String(next.get("aspect_name", "未知"))

func update_hud(d: Dictionary) -> void:
	_last_hud_data = d
	if env_display != null:
		env_display.refresh(String(d.get("weather", "晴")), String(d.get("hour", "10:00")), roundi(float(d.get("temp", 20))), _surface_readout_text(d), _signal_readout_text(d.get("signal", {})))
	_update_instrument_daylight()
	if train_diagram != null:
		train_diagram.update_state(d)
	if weather_panel != null and weather_panel.visible:
		weather_panel.refresh()
	if speed_value_label == null:
		return
	var speed := float(d.get("speed_kmh", 0.0))
	var thr_v := float(d.get("throttle", 0.0))
	var brk_v := float(d.get("brake", 0.0))
	var thr := int(round(thr_v * 100.0))
	var brk := int(round(brk_v * 100.0))
	var slipping := bool(d.get("slipping", false))
	var emergency := bool(d.get("emergency", false))

	instruments.queue_redraw()
	levers.queue_redraw()
	speed_value_label.text = "%.1f" % speed
	throttle_label.text = "牵引 %3d%%" % thr
	brake_label.text = "制动 %3d%%" % brk
	var track_len := maxf(float(d.get("track_len", 1.0)), 1.0)
	route_progress.max_value = track_len
	route_progress.value = clampf(float(d.get("s", 0.0)), 0.0, track_len)
	distance_label.text = "里程 %04d / %04d m" % [int(round(float(d.get("s", 0.0)))), int(round(track_len))]
	traction_label.text = "牵引力 %.1f kN · 黏着 %.2f · 功率 %.0f kW" % [float(d.get("te_kn", 0.0)), float(d.get("mu", 0.32)), float(d.get("power_kw", 0.0))]
	var status_text := "惰行"
	var color_key := "text_muted"
	if emergency:
		status_text = "紧急制动"
		color_key = "danger"
	elif slipping:
		status_text = "空转打滑"
		color_key = "warning"
	elif brk_v >= 0.98 and speed < 0.2:
		status_text = "停车待命"
		color_key = "jade"
	elif brk_v > 0.0:
		status_text = "全列制动"
	elif driver_sim != null and driver_sim.independent > 0.0:
		status_text = "机车制动"
	elif driver_sim != null and driver_sim.direction == 0:
		status_text = "中立"
	elif thr_v > 0.04:
		status_text = "牵引运行"
		color_key = "jade"
	_last_status_color_key = color_key
	speed_status_pill.text = status_text
	speed_status_pill.add_theme_color_override("font_color", theme.color(color_key))
	var wet := float(d.get("wetness", 0.0))
	var snow := float(d.get("snow_cover", 0.0))
	var surface := "轨面干燥"
	if snow > 8.0:
		surface = "有积雪"
	elif wet > 12.0:
		surface = "轨面湿滑"
	elif wet > 2.0:
		surface = "轨面微湿"
	var live := {
		"speed": "%.1f" % speed,
		"te": "%.1f" % float(d.get("te_kn", 0.0)),
		"mu": "%.2f" % float(d.get("mu", 0.32)),
		"power": "%.0f" % float(d.get("power_kw", 0.0)),
	}
	for key in live.keys():
		if vehicle_live_values.has(key) and is_instance_valid(vehicle_live_values[key]):
			(vehicle_live_values[key] as Label).text = String(live[key])
	if consist_summary_label != null and d.has("motored_count"):
		consist_summary_label.text = "编组分类 · 可动车辆 %d 辆 + 拖车 %d 辆 · 共 %d 辆 · 总重 %.0f t" % [int(d.get("motored_count", 0)), int(d.get("trailer_count", 0)), int(d.get("vehicle_count", 0)), float(d.get("total_mass_t", 0.0))]
	if d.has("seed") and scenery_seed_label != null:
		scenery_seed_label.text = "景物种子 %d" % int(d["seed"])
		if d.has("total_instances"):
			var total_i := int(d["total_instances"])
			if d.has("active_instances"):
				scenery_total_label.text = "共 %d 个实例 · 当前加载 %d 个" % [total_i, int(d["active_instances"])]
			else:
				scenery_total_label.text = "共 %d 个实例" % total_i
	var sig = d.get("signal", {})
	if sig is Dictionary and not (sig as Dictionary).is_empty():
		if signal_widget != null:
			signal_widget.set_snapshot(sig as Dictionary)
		if signal_panel != null:
			signal_panel.update_from_snapshot(sig as Dictionary)

func _build_toast() -> void:
	# 与菜单/编辑器同款液态玻璃提示：磨砂 + 圆角，比旧胡桃木金框更轻更小。
	if _glass_fonts == null:
		_glass_fonts = JHRailHomeWidgets.Fonts.new()
	toast_panel = JHRailHomeWidgets.GlassPanel.new()
	toast_panel.name = "Toast"
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.z_index = 60
	toast_panel.visible = false
	toast_panel.apply_look(JHRailHome.LOOK_PANEL)
	toast_panel.set_margins(16.0, 6.0)
	root.add_child(toast_panel)
	_layout_toast()
	toast_label = _make_glass_label("", 13, JHRailHome.COL_TEXT)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	toast_panel.add_child(toast_label)

func _layout_toast() -> void:
	if toast_panel == null:
		return
	toast_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_panel.offset_left = -230.0
	toast_panel.offset_right = 230.0
	if overlay != null and overlay.visible:
		toast_panel.offset_top = 8.0
		toast_panel.offset_bottom = 46.0
	else:
		toast_panel.offset_top = 90.0
		toast_panel.offset_bottom = 128.0

func show_toast(text: String, _tone: String = "info") -> void:
	if toast_panel == null:
		return
	toast_label.text = text
	_toast_time = 3.8
	_layout_toast()
	toast_panel.visible = true

var _rule_rects: Array = []
var _sidebar_mark: JHRailMark

func _make_rule(color_key: String, alpha: float, height: float = 1.0) -> ColorRect:
	var r := ColorRect.new()
	r.custom_minimum_size = Vector2(0.0, height)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rule_rects.append({"target": r, "color_key": color_key, "alpha": alpha})
	r.color = theme.with_alpha(color_key, alpha)
	return r

func _build_overlay() -> void:
	overlay = Control.new()
	overlay.name = "SettingsOverlay"
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.visible = false
	root.add_child(overlay)
	_register_control("overlay", overlay)

	scrim = ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.color = theme.color("scrim")
	overlay.add_child(scrim)

	shell = _make_panel("shell")
	shell.name = "ControlCenterShell"
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.offset_left = 64.0
	shell.offset_right = -64.0
	shell.offset_top = 44.0
	shell.offset_bottom = -44.0
	overlay.add_child(shell)
	_register_control("shell", shell)

	var shell_h := HBoxContainer.new()
	shell_h.add_theme_constant_override("separation", 0)
	shell.add_child(shell_h)

	_build_sidebar(shell_h)

	var main_area := Control.new()
	main_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_area.clip_contents = true
	shell_h.add_child(main_area)

	var main_bg := _make_panel("paper")
	main_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_area.add_child(main_bg)

	paper_backdrop = JHRailY2KBackdrop.new()
	paper_backdrop.mode = "content"
	main_area.add_child(paper_backdrop)

	var main_margin := MarginContainer.new()
	main_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_margin.add_theme_constant_override("margin_left", 28)
	main_margin.add_theme_constant_override("margin_right", 28)
	main_margin.add_theme_constant_override("margin_top", 20)
	main_margin.add_theme_constant_override("margin_bottom", 20)
	main_area.add_child(main_margin)
	_register_control("content", main_margin)

	var main_v := VBoxContainer.new()
	main_v.add_theme_constant_override("separation", 10)
	main_margin.add_child(main_v)

	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(0.0, 92.0)
	header.add_theme_constant_override("separation", 12)
	main_v.add_child(header)
	var head_left := VBoxContainer.new()
	head_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_left.add_theme_constant_override("separation", 0)
	header.add_child(head_left)
	content_kicker = _make_label("CONTROL CONSOLE / 01", 11, "gold", "mono")
	head_left.add_child(content_kicker)
	content_title = _make_label("线路", 32, "text", "display")
	head_left.add_child(content_title)
	content_subtitle = _make_label("", 14, "text_muted")
	head_left.add_child(content_subtitle)
	var head_right := HBoxContainer.new()
	head_right.alignment = BoxContainer.ALIGNMENT_END
	head_right.add_theme_constant_override("separation", 12)
	head_right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(head_right)
	header_route_pill = _make_pill("JH-2000 · 京沪·千禧试验线", "card_jade", "jade")
	head_right.add_child(header_route_pill)
	var close_btn := _make_button("✕  返回驾驶", "secondary", 54.0, 15)
	close_btn.custom_minimum_size.x = 152.0
	close_btn.pressed.connect(func() -> void: set_overlay_visible(false))
	head_right.add_child(close_btn)

	main_v.add_child(_make_rule("line", 0.80, 2.0))

	var pages_holder := Control.new()
	pages_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pages_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_v.add_child(pages_holder)
	_register_control("pages", pages_holder)

	var route_page := _build_route_page()
	var signal_page := _build_signal_page()
	var vehicle_page := _build_vehicle_page()
	var plugins_page := _build_plugins_page()
	train_diagram = JHRailTrainDiagram.new()
	train_diagram.name = "TrainDiagramPage"
	train_diagram.set_theme_ref(theme)
	for pair in [["routes", route_page], ["signals", signal_page], ["vehicles", vehicle_page], ["plugins", plugins_page], ["diagram", train_diagram]]:
		var page_id := String(pair[0])
		var page := pair[1] as Control
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		page.visible = false
		pages_holder.add_child(page)
		pages[page_id] = page

	# 设置中心装饰槽：位于内容之上，但 mouse_filter=IGNORE，不拦截触屏
	overlay_decor_slot = Control.new()
	overlay_decor_slot.name = "OverlayDecorSlot"
	overlay_decor_slot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_decor_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay_decor_slot.z_index = 20
	shell.add_child(overlay_decor_slot)
	_register_slot("overlay_decor", overlay_decor_slot)

func _build_sidebar(parent: HBoxContainer) -> void:
	sidebar_panel = _make_panel("sidebar")
	sidebar_panel.custom_minimum_size.x = 284.0
	sidebar_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sidebar_panel.clip_contents = true
	parent.add_child(sidebar_panel)
	_register_control("sidebar", sidebar_panel)

	sidebar_art = JHRailY2KBackdrop.new()
	sidebar_art.mode = "sidebar"
	sidebar_panel.add_child(sidebar_art)

	sidebar_decor_slot = Control.new()
	sidebar_decor_slot.name = "SidebarDecorSlot"
	sidebar_decor_slot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sidebar_decor_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sidebar_panel.add_child(sidebar_decor_slot)
	_register_slot("sidebar_decor", sidebar_decor_slot)

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 20)
	m.add_theme_constant_override("margin_right", 20)
	m.add_theme_constant_override("margin_top", 22)
	m.add_theme_constant_override("margin_bottom", 18)
	sidebar_panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 11)
	m.add_child(v)

	var brand := HBoxContainer.new()
	brand.add_theme_constant_override("separation", 12)
	v.add_child(brand)
	_sidebar_mark = JHRailMark.new()
	_sidebar_mark.custom_minimum_size = Vector2(48, 48)
	_sidebar_mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brand.add_child(_sidebar_mark)
	var brand_v := VBoxContainer.new()
	brand_v.add_theme_constant_override("separation", 0)
	brand_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brand.add_child(brand_v)
	var brand_row := HBoxContainer.new()
	brand_row.add_theme_constant_override("separation", 8)
	brand_v.add_child(brand_row)
	brand_row.add_child(_make_label("JHRail", 25, "text_on_dark", "display"))
	brand_row.add_child(_make_pill("2000→2001", "vermillion", "text_on_dark"))
	brand_v.add_child(_make_label("千禧线网 · 机车操作台", 12, "text_on_dark_muted"))

	v.add_child(_make_rule("text_on_dark", 0.20, 1.0))
	v.add_child(_make_label("CONSOLE / 操作台", 11, "text_on_dark_muted", "mono"))

	var group := ButtonGroup.new()
	var nav_v := VBoxContainer.new()
	nav_v.add_theme_constant_override("separation", 6)
	v.add_child(nav_v)
	var nav_defs := [
		["routes", "01", "线路", "区段 · 景物 · 种子"],
		["signals", "02", "信号", "闭塞 · 信号机 · 断丝"],
		["vehicles", "03", "车辆", "机车 · 环绕 · 触屏"],
		["plugins", "04", "插件管理", "内容插件 · 界面风格"],
		["diagram", "05", "运行图", "黑底蓝图 · 列车位置"],
	]
	for item in nav_defs:
		var b := _make_nav_item(String(item[1]), String(item[2]), String(item[3]), String(item[0]), group)
		nav_v.add_child(b)
		nav_buttons[String(item[0])] = b

	var nav_spacer := Control.new()
	nav_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nav_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(nav_spacer)

	var mod_card := _make_panel("sidebar_card")
	v.add_child(mod_card)
	var mod_v := VBoxContainer.new()
	mod_v.add_theme_constant_override("separation", 3)
	mod_card.add_child(mod_v)
	sidebar_mod_status = _make_label("自定义界面 0 / 0", 14, "text_on_dark")
	mod_v.add_child(sidebar_mod_status)
	mod_v.add_child(_make_label("可信本地 GDScript · 完整 Godot API", 11, "text_on_dark_muted"))
	var cap := _make_label("热启停 · 槽位自动清理", 11, "cyan")
	mod_v.add_child(cap)
	v.add_child(_make_label("TAB 呼出 / 收起   ·   ESC 返回驾驶", 11, "text_on_dark_muted"))

func _make_nav_item(index: String, title: String, subtitle: String, page_id: String, group: ButtonGroup) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.button_group = group
	b.text = ""
	b.custom_minimum_size = Vector2(0.0, 72.0)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_bind_button_styles(b, "nav")
	b.toggled.connect(_on_nav_toggled.bind(page_id))
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(margin)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(h)
	var idx_l := _make_label(index, 12, "cyan", "mono")
	idx_l.custom_minimum_size.x = 24.0
	idx_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(idx_l)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 1)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(tv)
	var title_l := _make_label(title, 20, "text_on_dark", "display")
	tv.add_child(title_l)
	var sub_l := _make_label(subtitle, 11, "text_on_dark_muted")
	tv.add_child(sub_l)
	var arrow := _make_label("›", 24, "text_on_dark_muted")
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(arrow)
	b.set_meta("nav_index_label", idx_l)
	b.set_meta("nav_title_label", title_l)
	b.set_meta("nav_sub_label", sub_l)
	b.set_meta("nav_arrow", arrow)
	return b

func _on_nav_toggled(pressed: bool, page_id: String) -> void:
	if pressed:
		_set_page(page_id, true)

func _set_page(page_id: String, emit_event: bool) -> void:
	if not pages.has(page_id):
		page_id = "routes"
	current_page = page_id
	for id in pages.keys():
		var page = pages[id]
		if is_instance_valid(page):
			(page as Control).visible = String(id) == page_id
	for id in nav_buttons.keys():
		var b = nav_buttons[id]
		if is_instance_valid(b):
			(b as Button).set_pressed_no_signal(String(id) == page_id)
	var meta: Dictionary = PAGE_META.get(page_id, PAGE_META["routes"])
	if content_kicker != null:
		content_kicker.text = String(meta["kicker"])
		content_title.text = String(meta["title"])
		content_subtitle.text = String(meta["subtitle"])
	_update_nav_visuals()
	if emit_event and gui_mods != null:
		gui_mods.notify_ui_event("page_changed", {"page": page_id})

func _update_nav_visuals() -> void:
	if nav_buttons.is_empty():
		return
	for id in nav_buttons.keys():
		var b = nav_buttons[id]
		if not is_instance_valid(b):
			continue
		var active := String(id) == current_page
		var idx_l = b.get_meta("nav_index_label")
		var title_l = b.get_meta("nav_title_label")
		var sub_l = b.get_meta("nav_sub_label")
		var arrow = b.get_meta("nav_arrow")
		if is_instance_valid(idx_l):
			(idx_l as Label).add_theme_color_override("font_color", theme.color("gold") if active else theme.with_alpha("cyan", 0.78))
		if is_instance_valid(title_l):
			(title_l as Label).add_theme_color_override("font_color", theme.color("text_on_dark") if active else theme.with_alpha("text_on_dark", 0.88))
		if is_instance_valid(sub_l):
			(sub_l as Label).add_theme_color_override("font_color", theme.with_alpha("text_on_dark_muted", 0.96) if active else theme.with_alpha("text_on_dark_muted", 0.72))
		if is_instance_valid(arrow):
			(arrow as Label).add_theme_color_override("font_color", theme.color("gold") if active else theme.with_alpha("text_on_dark_muted", 0.42))

func _build_route_page() -> ScrollContainer:
	var scroll := _make_scroll(300.0)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)

	var hero := _make_panel("hero")
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(hero)
	_register_control("route_hero", hero)
	var hero_h := HBoxContainer.new()
	hero_h.add_theme_constant_override("separation", 18)
	hero.add_child(hero_h)
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_theme_constant_override("separation", 3)
	hero_h.add_child(hv)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 9)
	hv.add_child(top)
	top.add_child(_make_pill("当前线路", "card_jade", "jade"))
	route_hero_code = _make_label("JH-2000 · 2000.12 · SEED 20261215", 12, "text_muted", "mono")
	route_hero_code.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(route_hero_code)
	route_hero_name = _make_label("京沪·千禧试验线", 26, "text", "display")
	hv.add_child(route_hero_name)
	route_hero_tagline = _make_label("新世纪的第一班电力客车", 14, "text_muted")
	hv.add_child(route_hero_tagline)
	var metrics := HBoxContainer.new()
	metrics.add_theme_constant_override("separation", 26)
	hv.add_child(metrics)
	_add_route_metric(metrics, "length", "线路长度")
	_add_route_metric(metrics, "radius", "最小曲线半径")
	_add_route_metric(metrics, "cant", "最大超高")
	_add_route_metric(metrics, "seed", "线路种子")
	route_hero_sketch = JHRailRouteSketch.new()
	route_hero_sketch.custom_minimum_size = Vector2(238.0, 130.0)
	route_hero_sketch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hero_h.add_child(route_hero_sketch)

	var sec_row := HBoxContainer.new()
	sec_row.add_theme_constant_override("separation", 10)
	body.add_child(sec_row)
	sec_row.add_child(_make_label("预设环线", 18, "text", "display"))
	var sec_pill := _make_pill("3 条 · 固定种子可复现", "paper_alt", "text_muted")
	sec_row.add_child(sec_pill)
	var sec_sp := Control.new()
	sec_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sec_row.add_child(sec_sp)
	sec_row.add_child(_make_label("切换后自动重建线形、轨道与景物", 12, "text_muted"))

	var cards := HBoxContainer.new()
	cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.add_theme_constant_override("separation", 12)
	body.add_child(cards)
	for route in JHCatalog.ROUTES:
		var rd: Dictionary = route
		var rid := String(rd["id"])
		var card := _make_panel("card")
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cards.add_child(card)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 6)
		card.add_child(cv)
		var ctop := HBoxContainer.new()
		ctop.add_theme_constant_override("separation", 6)
		cv.add_child(ctop)
		var cname_v := VBoxContainer.new()
		cname_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cname_v.add_theme_constant_override("separation", 0)
		ctop.add_child(cname_v)
		cname_v.add_child(_make_label(String(rd["name"]), 17, "text", "display"))
		cname_v.add_child(_make_label("%s · %s" % [String(rd["code"]), String(rd["year"])], 11, "text_muted", "mono"))
		var badge := _make_pill("待切换", "paper_alt", "text_muted")
		ctop.add_child(badge)
		var sketch := JHRailRouteSketch.new()
		sketch.custom_minimum_size = Vector2(0.0, 78.0)
		sketch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cv.add_child(sketch)
		var desc := _make_wrap(String(rd["description"]), 12, "text_muted")
		desc.custom_minimum_size.y = 52.0
		cv.add_child(desc)
		var stat := JHCatalog.route_stats(int(rd["seed"]))
		cv.add_child(_make_label("%.0f m  ·  Rmin %.0f m  ·  %.2f°" % [float(stat["length"]), float(stat["min_radius"]), float(stat["max_cant_deg"])], 12, "jade_bright", "mono"))
		var btn := _make_button("切换到此线", "primary", 52.0, 15)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(_on_route_button_pressed.bind(rid, int(rd["seed"])))
		cv.add_child(btn)
		route_cards[rid] = {
			"card": card, "sketch": sketch, "badge": badge, "button": btn,
			"seed": int(rd["seed"]), "accent": String(rd["accent"]),
		}

	var scene_card := _make_panel("card")
	scene_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(scene_card)
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 18)
	scene_card.add_child(sh)
	var sl := VBoxContainer.new()
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.add_theme_constant_override("separation", 4)
	sh.add_child(sl)
	sl.add_child(_make_label("景物密度", 16, "gold"))
	sl.add_child(_make_wrap("拖动滑杆或点按加减；停手约 0.2 秒后同种子重建，避免连续重载。", 12, "text_muted"))
	var slider_row := HBoxContainer.new()
	slider_row.add_theme_constant_override("separation", 8)
	sl.add_child(slider_row)
	density_minus_btn = _make_button("−", "touch", 54.0, 22)
	density_minus_btn.custom_minimum_size.x = 54.0
	density_minus_btn.pressed.connect(_step_density.bind(-0.1))
	slider_row.add_child(density_minus_btn)
	density_slider = HSlider.new()
	density_slider.min_value = 0.4
	density_slider.max_value = 1.6
	density_slider.step = 0.05
	density_slider.value = clampf(float(prefs.get("scenery_density", 1.0)), 0.4, 1.6)
	density_slider.custom_minimum_size = Vector2(0.0, 56.0)
	density_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	density_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	density_slider.value_changed.connect(_on_density_slider_changed)
	slider_row.add_child(density_slider)
	density_plus_btn = _make_button("+", "touch", 54.0, 20)
	density_plus_btn.custom_minimum_size.x = 54.0
	density_plus_btn.pressed.connect(_step_density.bind(0.1))
	slider_row.add_child(density_plus_btn)
	density_value_label = _make_label("1.00×", 20, "dial_digit", "mono")
	density_value_label.custom_minimum_size.x = 74.0
	density_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	density_value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider_row.add_child(density_value_label)
	var sr := VBoxContainer.new()
	sr.custom_minimum_size.x = 200.0
	sr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sr.add_theme_constant_override("separation", 6)
	sh.add_child(sr)
	scenery_seed_label = _make_label("景物种子 —", 12, "text_muted", "mono")
	sr.add_child(scenery_seed_label)
	scenery_total_label = _make_label("共 — 个实例", 12, "text_muted")
	sr.add_child(scenery_total_label)
	var reseed_btn := _make_button("重掷景物种子", "touch_primary", 54.0, 14)
	reseed_btn.pressed.connect(func() -> void: reseed_scenery_requested.emit())
	sr.add_child(reseed_btn)

	route_extra_slot = VBoxContainer.new()
	route_extra_slot.name = "RouteExtraSlot"
	route_extra_slot.add_theme_constant_override("separation", 10)
	route_extra_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(route_extra_slot)
	_register_slot("route_extra", route_extra_slot)
	return scroll

func _add_route_metric(parent: HBoxContainer, key: String, caption: String) -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 0)
	parent.add_child(vb)
	var value := _make_label("—", 20, "dial_digit", "mono")
	vb.add_child(value)
	vb.add_child(_make_label(caption, 11, "text_muted"))
	route_metric_values[key] = value

func _on_route_button_pressed(route_id: String, seed_value: int) -> void:
	route_requested.emit(route_id, seed_value)

func _on_density_slider_changed(value: float) -> void:
	_density_pending = clampf(value, 0.4, 1.6)
	density_value_label.text = "%.2f×" % _density_pending
	_density_dirty = true
	_density_wait = 0.22

func _step_density(delta_value: float) -> void:
	var next := clampf(snappedf(density_slider.value + delta_value, 0.05), 0.4, 1.6)
	density_slider.set_value_no_signal(next)
	_density_pending = next
	density_value_label.text = "%.2f×" % next
	_density_dirty = true
	_density_wait = 0.04

func _build_signal_page() -> ScrollContainer:
	var scroll := _make_scroll(320.0)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)
	var panel_margin := MarginContainer.new()
	panel_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_margin.add_theme_constant_override("margin_right", 18)
	body.add_child(panel_margin)
	signal_panel = JHRailSignalPanel.new()
	signal_panel.name = "SignalPanel"
	signal_panel.setup(theme)
	panel_margin.add_child(signal_panel)
	signal_panel.manual_occupancy_toggled.connect(func(b: int, o: bool) -> void: signal_manual_occupancy_toggled.emit(b, o))
	signal_panel.lamp_fault_toggled.connect(func(si: int, li: int, f: bool) -> void: signal_lamp_fault_toggled.emit(si, li, f))
	signal_panel.quick_test_requested.connect(func(kind: String) -> void: signal_quick_test_requested.emit(kind))
	signal_panel.trip_ack_requested.connect(func() -> void: signal_trip_ack_requested.emit())
	_register_control("signal_panel", signal_panel)
	return scroll

func _build_vehicle_page() -> ScrollContainer:
	var scroll := _make_scroll(280.0)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)

	var hero := _make_panel("hero_jade")
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(hero)
	_register_control("vehicle_hero", hero)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	hero.add_child(h)
	loco_glyph = JHRailLocoGlyph.new()
	loco_glyph.custom_minimum_size = Vector2(334.0, 172.0)
	loco_glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(loco_glyph)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 3)
	h.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 9)
	v.add_child(top)
	top.add_child(_make_pill("当前车辆", "card_jade", "jade"))
	var code_l := _make_label("%s · 世纪干线电力机车" % String(JHCatalog.VEHICLE["code"]), 12, "text_muted", "mono")
	code_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(code_l)
	v.add_child(_make_label(String(JHCatalog.VEHICLE["name"]), 26, "text", "display"))
	v.add_child(_make_label(String(JHCatalog.VEHICLE["era"]), 13, "text_muted"))
	var specs := HBoxContainer.new()
	specs.add_theme_constant_override("separation", 22)
	v.add_child(specs)
	for sp in JHCatalog.VEHICLE["specs"]:
		var sd: Dictionary = sp
		var block := VBoxContainer.new()
		block.add_theme_constant_override("separation", 0)
		specs.add_child(block)
		var val_row := HBoxContainer.new()
		val_row.add_theme_constant_override("separation", 4)
		block.add_child(val_row)
		val_row.add_child(_make_label(String(sd["value"]), 20, "dial_digit", "mono"))
		var u := _make_label(String(sd["unit"]), 11, "text_muted", "mono")
		u.size_flags_vertical = Control.SIZE_SHRINK_END
		val_row.add_child(u)
		block.add_child(_make_label(String(sd["label"]), 11, "text_muted"))
	v.add_child(_make_wrap(String(JHCatalog.VEHICLE["summary"]), 12, "text_muted"))

	var mid := HBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 12)
	body.add_child(mid)
	var live_card := _make_panel("card")
	live_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(live_card)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	live_card.add_child(lv)
	lv.add_child(_make_label("运行仪表", 16, "gold"))
	lv.add_child(_make_label("与左下 HUD 同源，实时显示 TrainSim 解算结果", 12, "text_muted"))
	consist_summary_label = _make_label("编组 · 可动车辆 — + 拖车 — · 总重 — t", 13, "jade", "mono")
	lv.add_child(consist_summary_label)
	var live_grid := HBoxContainer.new()
	live_grid.add_theme_constant_override("separation", 24)
	lv.add_child(live_grid)
	_add_vehicle_live_metric(live_grid, "speed", "当前速度", "km/h")
	_add_vehicle_live_metric(live_grid, "te", "牵引力", "kN")
	_add_vehicle_live_metric(live_grid, "mu", "黏着系数", "μ")
	_add_vehicle_live_metric(live_grid, "power", "输出功率", "kW")
	lv.add_child(_make_wrap("主模型：res://assets/models/ss1/ss1_r24.glb；加载失败时保留程序化简化机车回退。", 12, "text_muted"))

	var actions := HBoxContainer.new()
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_theme_constant_override("separation", 12)
	body.add_child(actions)
	var touch_card := _make_panel("card")
	touch_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(touch_card)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 6)
	touch_card.add_child(tv)
	tv.add_child(_make_label("触屏驾驶面板", 16, "gold"))
	tv.add_child(_make_wrap("速度手柄上下推拉，换向和大小闸沿圆弧转动。停车回零后换向。大闸控制全列，小闸控制机车。关闭面板不影响键盘驾驶。", 12, "text_muted"))
	touch_toggle_button = _make_button("触屏驾驶面板：已开启", "touch", 54.0, 14)
	touch_toggle_button.toggle_mode = true
	touch_toggle_button.pressed.connect(_on_touch_toggle_pressed)
	tv.add_child(touch_toggle_button)

	var reset_card := _make_panel("card")
	reset_card.custom_minimum_size.x = 292.0
	actions.add_child(reset_card)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	reset_card.add_child(rv)
	rv.add_child(_make_label("回段重置", 16, "gold"))
	rv.add_child(_make_wrap("停车、清零牵引与制动，并把机车送回 0 m 起点。", 12, "text_muted"))
	var reset_btn := _make_button("回段重置机车", "touch_danger", 54.0, 14)
	reset_btn.pressed.connect(func() -> void: train_reset_requested.emit())
	rv.add_child(reset_btn)

	vehicle_extra_slot = VBoxContainer.new()
	vehicle_extra_slot.name = "VehicleExtraSlot"
	vehicle_extra_slot.add_theme_constant_override("separation", 10)
	vehicle_extra_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(vehicle_extra_slot)
	_register_slot("vehicle_extra", vehicle_extra_slot)
	return scroll

func _add_vehicle_live_metric(parent: HBoxContainer, key: String, caption: String, unit: String) -> void:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 0)
	parent.add_child(block)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	block.add_child(row)
	var val := _make_label("—", 22, "dial_digit", "mono")
	row.add_child(val)
	var u := _make_label(unit, 11, "text_muted", "mono")
	u.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(u)
	block.add_child(_make_label(caption, 11, "text_muted"))
	vehicle_live_values[key] = val

func _build_plugins_page() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 9)

	var summary := _make_panel("card")
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(summary)
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 12)
	summary.add_child(sh)
	var sl := VBoxContainer.new()
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.add_theme_constant_override("separation", 2)
	sh.add_child(sl)
	sl.add_child(_make_label("扩展与界面风格", 17, "gold"))
	plugin_summary_label = _make_label("内容插件 — · 自定义界面 —", 12, "text_muted")
	sl.add_child(plugin_summary_label)
	var rescan := _make_button("重新扫描", "secondary", 52.0, 14)
	rescan.custom_minimum_size.x = 124.0
	rescan.pressed.connect(_on_rescan_all)
	sh.add_child(rescan)
	var open_dir := _make_button("打开用户目录", "touch", 52.0, 14)
	open_dir.custom_minimum_size.x = 154.0
	open_dir.pressed.connect(_on_open_user_dir)
	sh.add_child(open_dir)

	var seg := _make_panel("segment_bg")
	seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(seg)
	var seg_h := HBoxContainer.new()
	seg_h.add_theme_constant_override("separation", 4)
	seg.add_child(seg_h)
	var seg_group := ButtonGroup.new()
	content_tab_button = _make_button("内容插件  ·  景物扩展", "segment", 52.0, 16)
	content_tab_button.toggle_mode = true
	content_tab_button.button_group = seg_group
	content_tab_button.button_pressed = true
	content_tab_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_tab_button.toggled.connect(_on_plugin_subtab_toggled.bind("content"))
	seg_h.add_child(content_tab_button)
	gui_mod_tab_button = _make_button("界面风格修改器  ·  完整 GDScript", "segment", 52.0, 16)
	gui_mod_tab_button.toggle_mode = true
	gui_mod_tab_button.button_group = seg_group
	gui_mod_tab_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gui_mod_tab_button.toggled.connect(_on_plugin_subtab_toggled.bind("mods"))
	seg_h.add_child(gui_mod_tab_button)

	var holder := Control.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(holder)

	content_plugin_page = VBoxContainer.new()
	content_plugin_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content_plugin_page.add_theme_constant_override("separation", 7)
	holder.add_child(content_plugin_page)
	plugin_sub = _make_label("", 13, "text_muted")
	content_plugin_page.add_child(plugin_sub)
	var plugin_scroll := _make_scroll(150.0)
	content_plugin_page.add_child(plugin_scroll)
	plugin_box = VBoxContainer.new()
	plugin_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	plugin_box.add_theme_constant_override("separation", 8)
	plugin_scroll.add_child(plugin_box)
	_register_control("plugin_list", plugin_box)

	gui_mod_page = VBoxContainer.new()
	gui_mod_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gui_mod_page.add_theme_constant_override("separation", 7)
	gui_mod_page.visible = false
	holder.add_child(gui_mod_page)
	var preset_row = _make_preset_row()
	gui_mod_page.add_child(preset_row)
	var warn := _make_panel("warning")
	warn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gui_mod_page.add_child(warn)
	var warn_l := _make_wrap("自定义界面运行完整 GDScript：可创建节点、动画、Shader 并连接信号。仅启用你信任的本地代码；停用时自动清理挂到语义槽位的新增节点，并重算视觉令牌。", 12, "text")
	warn_l.custom_minimum_size = Vector2(0.0, 48.0)
	warn_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	warn.add_child(warn_l)
	gui_mod_sub = _make_label("", 12, "text_muted")
	gui_mod_page.add_child(gui_mod_sub)
	var mod_scroll := _make_scroll(110.0)
	gui_mod_page.add_child(mod_scroll)
	gui_mod_box = VBoxContainer.new()
	gui_mod_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gui_mod_box.add_theme_constant_override("separation", 8)
	mod_scroll.add_child(gui_mod_box)
	_register_control("gui_mod_list", gui_mod_box)

	plugins_extra_slot = VBoxContainer.new()
	plugins_extra_slot.name = "PluginsExtraSlot"
	plugins_extra_slot.add_theme_constant_override("separation", 8)
	v.add_child(plugins_extra_slot)
	_register_slot("plugins_extra", plugins_extra_slot)
	return v

func _make_preset_row() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	box.add_child(top)
	top.add_child(_make_label("官方基调", 14, "gold"))
	top.add_child(_make_label("点按切换；自定义界面在其上继续叠加令牌与自建节点", 12, "text_muted"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(row)
	var group := ButtonGroup.new()
	for id in JHRailMillenniumTheme.PRESET_ORDER:
		var pid := String(id)
		var meta: Dictionary = JHRailMillenniumTheme.PRESET_META[pid]
		var b := _make_button("%s\n%s" % [String(meta["name"]), String(meta["subtitle"])], "chip", 64.0, 13)
		b.toggle_mode = true
		b.button_group = group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggled.connect(_on_theme_preset_button_toggled.bind(pid))
		row.add_child(b)
		theme_preset_buttons[pid] = b
	return box

func set_route_info(info: Dictionary) -> void:
	_route_info = info.duplicate(true)
	if route_hero_name == null:
		return
	var route_id := String(_route_info.get("route_id", "custom"))
	var preset := JHCatalog.route_by_id(route_id)
	var code := String(_route_info.get("code", preset.get("code", "USER")))
	var name := String(_route_info.get("name", preset.get("name", "自定义环线")))
	var year := String(_route_info.get("year", preset.get("year", "——")))
	var tagline := String(_route_info.get("tagline", preset.get("tagline", "用户指定种子的程序化环线")))
	var seed_v := int(_route_info.get("seed", 20261215))
	route_hero_name.text = name
	route_hero_code.text = "%s · %s · SEED %d" % [code, year, seed_v]
	route_hero_tagline.text = tagline
	if route_metric_values.has("length"):
		(route_metric_values["length"] as Label).text = "%.0f m" % float(_route_info.get("length", 0.0))
	if route_metric_values.has("radius"):
		(route_metric_values["radius"] as Label).text = "R %.0f m" % float(_route_info.get("min_radius", 0.0))
	if route_metric_values.has("cant"):
		(route_metric_values["cant"] as Label).text = "%.2f°" % float(_route_info.get("max_cant_deg", 0.0))
	if route_metric_values.has("seed"):
		(route_metric_values["seed"] as Label).text = "%d" % seed_v
	header_route_pill.text = "%s · %s" % [code, name]
	speed_route_label.text = "%s  /  %s" % [name, code]
	if train_diagram != null:
		train_diagram.set_route_info(_route_info)
	_refresh_route_cards()
	if gui_mods != null:
		gui_mods.notify_route_changed(_route_info)

func _refresh_route_cards() -> void:
	if route_hero_sketch != null:
		route_hero_sketch.configure(int(_route_info.get("seed", 20261215)), theme, true)
	if route_cards.is_empty():
		return
	var active_id := String(_route_info.get("route_id", ""))
	for id in route_cards.keys():
		var d: Dictionary = route_cards[id]
		var active := String(id) == active_id
		var card = d["card"]
		var sketch = d["sketch"]
		var badge = d["badge"]
		var btn = d["button"]
		if not is_instance_valid(card):
			continue
		(card as PanelContainer).add_theme_stylebox_override("panel", theme.panel_style("selected_card" if active else "card"))
		if card.has_method("set_surface_kind"):
			card.call("set_surface_kind", "selected_card" if active else "card")
		if is_instance_valid(sketch):
			(sketch as JHRailRouteSketch).configure(int(d["seed"]), theme, active)
		if is_instance_valid(badge):
			(badge as Label).text = "当前运行" if active else "待切换"
			(badge as Label).add_theme_stylebox_override("normal", theme.pill_style("vermillion" if active else "paper_alt", active))
			(badge as Label).add_theme_color_override("font_color", theme.color("text_on_dark" if active else "text_muted"))
		if is_instance_valid(btn):
			(btn as Button).text = "当前运行 · 本线" if active else "切换到此线"
			(btn as Button).disabled = active

func set_scenery_info(seed_value: int, density: float, total_instances: int, active_instances: int = -1) -> void:
	if scenery_seed_label == null:
		return
	scenery_seed_label.text = "景物种子 %d" % seed_value
	if active_instances >= 0:
		scenery_total_label.text = "共 %d 个实例 · 当前加载 %d 个" % [total_instances, active_instances]
	else:
		scenery_total_label.text = "共 %d 个实例" % total_instances
	var d := clampf(density, 0.4, 1.6)
	if density_slider != null:
		density_slider.set_value_no_signal(d)
	if density_value_label != null:
		density_value_label.text = "%.2f×" % d
	_density_pending = d
	_density_dirty = false

func reset_theme_colors() -> void:
	if theme != null:
		theme.reset_colors()

func set_theme_preset(preset_id: String, save: bool = true) -> void:
	if theme == null:
		return
	theme.set_preset(preset_id)
	if gui_context != null:
		gui_context.clear_direct_overrides()
		gui_context.reapply_theme()
	else:
		refresh_visual_theme()
	_refresh_theme_preset_buttons()
	if save:
		JHRailPrefs.save_patch({"theme_preset": theme.preset_id})
	if gui_mods != null:
		gui_mods.notify_ui_event("theme_preset_changed", {"preset": theme.preset_id})

func _refresh_theme_preset_buttons() -> void:
	for id in theme_preset_buttons.keys():
		var b = theme_preset_buttons[id]
		if is_instance_valid(b):
			(b as Button).set_pressed_no_signal(String(id) == theme.preset_id)

func _on_theme_preset_button_toggled(pressed: bool, preset_id: String) -> void:
	if pressed and preset_id != theme.preset_id:
		set_theme_preset(preset_id, true)

func refresh_visual_theme() -> void:
	if root == null or theme == null:
		return
	root.theme = theme.make_theme()
	var kept_styles: Array = []
	for b in _style_bindings:
		var target = b["target"]
		if is_instance_valid(target):
			(target as Control).add_theme_stylebox_override(String(b["key"]), (b["factory"] as Callable).call(theme))
			kept_styles.append(b)
	_style_bindings = kept_styles
	var kept_colors: Array = []
	for b in _color_bindings:
		var target = b["target"]
		if is_instance_valid(target):
			(target as Control).add_theme_color_override(String(b["key"]), (b["resolver"] as Callable).call(theme))
			kept_colors.append(b)
	_color_bindings = kept_colors
	if scrim != null:
		scrim.color = theme.color("scrim")
	for r in _rule_rects:
		var rr = r["target"]
		if is_instance_valid(rr):
			(rr as ColorRect).color = theme.with_alpha(String(r["color_key"]), float(r["alpha"]))
	if _sidebar_mark != null:
		_sidebar_mark.set_theme_ref(theme)
	if sidebar_art != null:
		sidebar_art.set_theme_ref(theme, "sidebar")
	if paper_backdrop != null:
		paper_backdrop.set_theme_ref(theme, "content")
	if loco_glyph != null:
		loco_glyph.set_theme_ref(theme)
	if weather_panel != null:
		weather_panel.set_theme_ref(theme)
	if signal_widget != null:
		signal_widget.theme_ref = theme
		signal_widget.queue_redraw()
	if signal_panel != null:
		signal_panel.theme_ref = theme
		signal_panel.refresh_theme()
	if train_diagram != null:
		train_diagram.set_theme_ref(theme)
	var kept_panels: Array = []
	for p in _surface_panels:
		if is_instance_valid(p):
			p.theme_ref = theme
			p.queue_redraw()
			kept_panels.append(p)
	_surface_panels = kept_panels
	if density_slider != null:
		density_slider.add_theme_icon_override("grabber", theme.slider_grabber_texture(false))
		density_slider.add_theme_icon_override("grabber_highlight", theme.slider_grabber_texture(false))
		density_slider.add_theme_icon_override("grabber_disabled", theme.slider_grabber_texture(true))
		var track := StyleBoxFlat.new()
		track.bg_color = theme.color("steel_dark")
		track.set_corner_radius_all(2)
		track.set_border_width_all(1)
		track.border_color = theme.color("line_soft")
		track.content_margin_top = 6.0
		track.content_margin_bottom = 6.0
		var fill: StyleBoxFlat = track.duplicate()
		fill.bg_color = theme.color("brass_dark")
		fill.border_color = theme.color("brass")
		density_slider.add_theme_stylebox_override("slider", track)
		density_slider.add_theme_stylebox_override("grabber_area", fill)
		density_slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	if speed_status_pill != null:
		speed_status_pill.add_theme_color_override("font_color", theme.color(_last_status_color_key))
	_update_nav_visuals()
	_refresh_route_cards()
	_refresh_theme_preset_buttons()
	_refresh_sidebar_summary()
	theme_refreshed.emit()

func _refresh_sidebar_summary() -> void:
	if sidebar_mod_status == null:
		return
	var total := 0
	var active := 0
	if gui_mods != null:
		total = gui_mods.mods.size()
		active = gui_mods.enabled_count()
	sidebar_mod_status.text = "自定义界面 %d / %d 运行中" % [active, total]
	if plugin_summary_label != null:
		var p_total := 0
		var p_on := 0
		var p_valid := 0
		if manager != null:
			p_total = manager.plugins.size()
			p_on = manager.enabled_count()
			p_valid = manager.valid_count()
		var m_total := 0
		var m_on := 0
		var m_valid := 0
		if gui_mods != null:
			m_total = gui_mods.mods.size()
			m_on = gui_mods.enabled_count()
			m_valid = gui_mods.valid_count()
		plugin_summary_label.text = "内容插件 %d/%d 启用（有效 %d） · 自定义界面 %d/%d 启用（有效 %d）" % [p_on, p_total, p_valid, m_on, m_total, m_valid]

func _on_gui_mods_changed() -> void:
	refresh_gui_mods()

func _on_plugin_subtab_toggled(pressed: bool, which: String) -> void:
	if pressed:
		_set_plugin_subtab(which, true)

func _set_plugin_subtab(which: String, emit_event: bool) -> void:
	_plugin_subpage = "mods" if which == "mods" else "content"
	if content_plugin_page != null:
		content_plugin_page.visible = _plugin_subpage == "content"
	if gui_mod_page != null:
		gui_mod_page.visible = _plugin_subpage == "mods"
	if content_tab_button != null:
		content_tab_button.set_pressed_no_signal(_plugin_subpage == "content")
	if gui_mod_tab_button != null:
		gui_mod_tab_button.set_pressed_no_signal(_plugin_subpage == "mods")
	if emit_event and gui_mods != null:
		gui_mods.notify_ui_event("plugin_subtab_changed", {"subtab": _plugin_subpage})

func refresh_plugins() -> void:
	if plugin_box == null:
		return
	_rebuilding = true
	for c in plugin_box.get_children():
		plugin_box.remove_child(c)
		c.queue_free()
	var list: Array = manager.get_plugin_list() if manager != null else []
	var valid_n := manager.valid_count() if manager != null else 0
	var enabled_n := manager.enabled_count() if manager != null else 0
	plugin_sub.text = "已发现 %d 个内容插件 · 有效 %d · 已启用 %d · 启停即时生效并保存到 user://plugins.json" % [list.size(), valid_n, enabled_n]
	if list.is_empty():
		plugin_box.add_child(_make_wrap("plugins/ 目录下没有发现内容插件。", 13, "text_muted"))
	for rec in list:
		var r: Dictionary = rec
		var valid := bool(r["valid"])
		var enabled := bool(r["enabled"])
		var kind := "plug_card_on" if enabled else ("plug_card" if valid else "plug_card_bad")
		var card := _make_panel(kind)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		plugin_box.add_child(card)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 5)
		card.add_child(cv)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 10)
		cv.add_child(top)
		var title_v := VBoxContainer.new()
		title_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_v.add_theme_constant_override("separation", 0)
		top.add_child(title_v)
		title_v.add_child(_make_label("%s  v%s" % [String(r["name"]), String(r["version"])], 17, "text", "display"))
		var meta_bits: Array = []
		if String(r["author"]) != "":
			meta_bits.append("作者 " + String(r["author"]))
		if not (r["dependencies"] as Array).is_empty():
			meta_bits.append("依赖 " + ", ".join(PackedStringArray(r["dependencies"])))
		meta_bits.append("id: " + String(r["id"]))
		title_v.add_child(_make_label(" · ".join(PackedStringArray(meta_bits)), 11, "text_muted"))
		var pid := String(r["id"])
		var btn := _make_button("已启用" if enabled else ("未启用" if valid else "不可用"), "touch_primary" if enabled else "touch", 52.0, 14)
		btn.custom_minimum_size.x = 112.0
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.disabled = not valid
		btn.pressed.connect(_on_content_toggle_requested.bind(pid, not enabled))
		top.add_child(btn)
		cv.add_child(_make_wrap(String(r["description"]), 13, "text_muted"))
		for err in r["errors"]:
			cv.add_child(_make_wrap("错误：" + String(err), 12, "danger"))
	_rebuilding = false
	_refresh_sidebar_summary()

func _on_content_toggle_requested(plugin_id: String, want: bool) -> void:
	if _rebuilding or manager == null:
		return
	var ok := manager.set_enabled(plugin_id, want)
	if not ok:
		show_toast("内容插件切换失败：" + plugin_id, "error")

func refresh_gui_mods() -> void:
	if gui_mod_box == null:
		return
	for c in gui_mod_box.get_children():
		gui_mod_box.remove_child(c)
		c.queue_free()
	var list: Array = gui_mods.get_mod_list() if gui_mods != null else []
	var valid_n := gui_mods.valid_count() if gui_mods != null else 0
	var enabled_n := gui_mods.enabled_count() if gui_mods != null else 0
	gui_mod_sub.text = "已发现 %d 个自定义界面 · 有效 %d · 运行中 %d · 项目 plugins/gui_mods · 用户 user://gui_mods" % [list.size(), valid_n, enabled_n]
	if list.is_empty():
		gui_mod_box.add_child(_make_wrap("尚未发现自定义界面。可在 user://gui_mods/<名称>/ 放入 plugin.json 与 mod.gd（extends JHRailGuiMod）。", 13, "text_muted"))
	for rec in list:
		var r: Dictionary = rec
		var valid := bool(r["valid"])
		var enabled := bool(r["enabled"])
		var kind := "plug_card_on" if enabled else ("plug_card" if valid else "plug_card_bad")
		var card := _make_panel(kind)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gui_mod_box.add_child(card)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 5)
		card.add_child(cv)
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 8)
		cv.add_child(top)
		var title_v := VBoxContainer.new()
		title_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_v.add_theme_constant_override("separation", 0)
		top.add_child(title_v)
		var title_row := HBoxContainer.new()
		title_row.add_theme_constant_override("separation", 8)
		title_v.add_child(title_row)
		title_row.add_child(_make_label("%s  v%s" % [String(r["name"]), String(r["version"])], 17, "text", "display"))
		var src := String(r["source"])
		title_row.add_child(_make_pill(src, "card_jade" if src == "项目内置" else "card_blue", "jade" if src == "项目内置" else "blue"))
		var meta_bits: Array = []
		if String(r["author"]) != "":
			meta_bits.append("作者 " + String(r["author"]))
		if not (r["dependencies"] as Array).is_empty():
			meta_bits.append("依赖 " + ", ".join(PackedStringArray(r["dependencies"])))
		meta_bits.append("id: " + String(r["id"]))
		title_v.add_child(_make_label(" · ".join(PackedStringArray(meta_bits)), 11, "text_muted"))
		var mid := String(r["id"])
		var btn := _make_button("运行中" if enabled else ("未启用" if valid else "不可用"), "touch_primary" if enabled else "touch", 52.0, 14)
		btn.custom_minimum_size.x = 116.0
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.disabled = not valid
		btn.pressed.connect(_on_gui_mod_toggle_requested.bind(mid, not enabled))
		top.add_child(btn)
		cv.add_child(_make_wrap(String(r["description"]), 13, "text_muted"))
		var dir_l := _make_wrap("入口：" + String(r["dir"]) + "/mod.gd", 11, "text_muted", "mono")
		cv.add_child(dir_l)
		for err in r["errors"]:
			cv.add_child(_make_wrap("错误：" + String(err), 12, "danger"))
	_refresh_sidebar_summary()

func _on_gui_mod_toggle_requested(mod_id: String, want: bool) -> void:
	if gui_mods == null:
		return
	var ok := gui_mods.set_enabled(mod_id, want)
	if ok:
		show_toast(("已接入自定义界面：" if want else "已停用并还原视觉令牌：") + mod_id, "success")
	else:
		show_toast("自定义界面无法启用：" + mod_id + "（需要 extends JHRailGuiMod）", "error")
	refresh_gui_mods()

func _on_rescan_all() -> void:
	if manager != null:
		manager.reload()
	if gui_mods != null:
		gui_mods.reload()
	refresh_plugins()
	refresh_gui_mods()
	show_toast("已重新扫描内容插件与自定义界面", "info")

func _on_open_user_dir() -> void:
	if gui_mods != null:
		gui_mods.open_user_dir()
		show_toast("已打开用户修改器目录：user://gui_mods", "info")
	else:
		var d := ProjectSettings.globalize_path("user://gui_mods")
		DirAccess.make_dir_recursive_absolute(d)
		OS.shell_open(d)
		show_toast("已打开用户修改器目录：user://gui_mods", "info")






