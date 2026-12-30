class_name JHRailHUD
extends CanvasLayer
## 驾驶 HUD。控制中心与首页共用毛玻璃组件，保留 routes/vehicles 等插件页 ID。

signal route_requested(route_id: String, seed_value: int)
signal scenery_density_changed(density: float)
signal camera_cycle_requested
signal train_reset_requested
signal yz22_requested
signal horn_requested
signal signal_manual_occupancy_toggled(block_index: int, occupied: bool)
signal signal_lamp_fault_toggled(signal_index: int, lamp_index: int, failed: bool)
signal signal_quick_test_requested(kind: String)
signal signal_trip_ack_requested
signal touch_drive_toggled(enabled: bool)
signal theme_refreshed
signal home_page_requested(page_id: String)
signal quality_requested
var quality_open := false
signal plugin_window_requested
signal pause_toggle_requested

const PAGE_ORDER := ["routes", "vehicles", "diagram"]
const PAGE_META := {
	"routes": ["任务", "menu"], "signals": ["信号", "network"],
	"vehicles": ["编组", "train"], "diagram": ["运行图", "route"],
}
const SUBTLE := Color("d2dfef")
const SideViews := preload("res://src/train/vehicle_side_views.gd")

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
var sidebar_decor_slot: Control
var content_title: Label
var nav_buttons: Dictionary = {}
var pages: Dictionary = {}
var current_page: String = "routes"

var env_display: EnvironmentReadout
var instrument_weather: WeatherModel
var last_night := false
var left_fold: FoldButton
var right_fold: FoldButton
var menu_button: JHRailHomeWidgets.GlassButton
var menu_panel: JHRailHomeWidgets.GlassPanel
var menu_catcher: Control
var _menu_open := false
var _menu_buttons: Dictionary = {}
var _glass_fonts: JHRailHomeWidgets.Fonts
signal lamp_changed(index: int, enabled: bool)
signal emergency_pressed
var lamps := [false,false,false,false,false]
var light_bank: Control
var center_fold: FoldButton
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
var touch_toggle_button: JHRailHomeWidgets.GlassButton
var _hover_hint: JHRailHomeWidgets.GlassPanel
var _hover_text: Label
var _hover_delay: Timer
var _hover_target: Control
var touch_actions: Dictionary = {}


var task_info: VBoxContainer
var task_picker: HFlowContainer
var selected_task_plugin := ""
var _tasks := {}
var task_goals: VBoxContainer
var task_times: VBoxContainer
var route_extra_slot: VBoxContainer
var vehicle_extra_slot: VBoxContainer
var train_title: Label
var consist_summary_label: Label
var vehicle_rows: VBoxContainer
var strip: Control
var views: SideViews
var _shown_vehicles: Array = []
var _shown_number := ""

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
var pause_button: JHRailHomeWidgets.GlassButton
var _paused := false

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

var _style_bindings: Array = []
var _surface_panels: Array = []
var _color_bindings: Array = []
var _ui_controls: Dictionary = {}
var _slots: Dictionary = {}
var _route_info: Dictionary = {}
var _last_hud_data: Dictionary = {}
var _camera_mode := 0
var _touch_drive_enabled := true
var coupler_hover_icon: Control
var _camera_focus: Dictionary = {}

func setup(p_manager: PluginManager) -> void:
	manager = p_manager
	if manager != null:
		manager.changed.connect(_on_task_plugins_changed)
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
	set_paused(_paused)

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
	if quality_open:
		return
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
	elif key_bindings.matches_event(ke, "pause"):
		pause_toggle_requested.emit()
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	_update_instrument_daylight()
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time <= 0.0 and toast_panel != null:
			toast_panel.visible = false

func is_overlay_open() -> bool:
	return quality_open or _menu_open or (overlay != null and overlay.visible and root != null and root.visible) or (weather_panel != null and weather_panel.visible)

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
	if page_id == "plugins":
		plugin_window_requested.emit()
		return
	set_overlay_visible(true, page_id)

func set_overlay_visible(v: bool, page_id: String = "") -> void:
	if overlay == null:
		return
	if v and page_id == "plugins":
		plugin_window_requested.emit()
		return
	if v and _menu_open:
		set_menu_open(false)
	overlay.visible = v
	hud_layer_root.visible = not v
	hud_decor_slot.visible = not v
	if toast_panel != null and toast_panel.visible:
		_layout_toast()
	if v and weather_panel != null and weather_panel.visible:
		weather_panel.set_panel_visible(false)
	_release_touch_actions()
	if v:
		clear_coupler_hover()
		if page_id != "":
			_set_page(page_id, true)
		else:
			_refresh_page()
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
	plugin_window_requested.emit()

func set_plugin_panel_visible(v: bool) -> void:
	if v:
		plugin_window_requested.emit()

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
	vbar.custom_minimum_size.x = 10.0
	vbar.add_theme_stylebox_override("scroll", StyleBoxEmpty.new())
	for key in ["grabber", "grabber_highlight", "grabber_pressed"]:
		var bar := StyleBoxFlat.new()
		bar.bg_color = Color(0.84, 0.92, 1, 0.36 if key == "grabber" else 0.62)
		bar.set_corner_radius_all(5)
		vbar.add_theme_stylebox_override(key, bar)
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
	var direction := Vector2.LEFT
	func _draw() -> void:
		var c := size*.5
		var axis := -direction if button_pressed else direction
		var base := c - axis * 5
		var half := axis.orthogonal() * 9
		draw_colored_polygon(PackedVector2Array([c + axis * 7, base - half, base + half]), Color("f2f4f3"))

func _make_fold_button(id: String, direction: Vector2, caption: String) -> FoldButton:
	var b := FoldButton.new()
	b.name = id
	b.direction = direction
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal","hover","pressed","hover_pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("525e65ec") if state.begins_with("hover") else Color("282f34de")
		style.set_corner_radius_all(10)
		style.set_border_width_all(1)
		style.border_color = Color("aab2b58c")
		b.add_theme_stylebox_override(state,style)
	b.tooltip_text = "收起" + caption
	b.toggled.connect(func(folded: bool):
		b.tooltip_text = ("展开" if folded else "收起") + caption
		b.queue_redraw()
	)
	hud_layer_root.add_child(b)
	return b

func _add_fold_button(right_side: bool) -> FoldButton:
	var b := _make_fold_button("FoldRight" if right_side else "FoldLeft",
		Vector2.RIGHT if right_side else Vector2.LEFT, "右侧" if right_side else "左侧")
	b.set_anchors_preset(Control.PRESET_CENTER_RIGHT if right_side else Control.PRESET_CENTER_LEFT)
	b.offset_left = -42 if right_side else 4
	b.offset_right = -4 if right_side else 42
	b.offset_top = -30
	b.offset_bottom = 30
	b.toggled.connect(_sync_touch_panels.unbind(1))
	return b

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
	unit_box.add_child(_make_label("韶山一型", 11, "text_muted"))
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
	bank.name = "CenterSwitchPanel"
	bank.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bank.offset_left = -165
	bank.offset_right = 165
	bank.offset_top = -177
	bank.offset_bottom = -69
	hud_layer_root.add_child(bank)
	light_bank = _desk(bank,false,true)
	light_bank.mouse_filter = Control.MOUSE_FILTER_STOP
	left_fold = _add_fold_button(false)
	right_fold = _add_fold_button(true)
	# Keep the tab outside the bank so it is still reachable when folded.
	center_fold = _make_fold_button("FoldCenter", Vector2.DOWN, "中间开关面板")
	center_fold.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	center_fold.offset_left = -42
	center_fold.offset_right = 42
	center_fold.offset_top = -64
	center_fold.offset_bottom = -12
	center_fold.toggled.connect(_sync_touch_panels.unbind(1))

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
	_add_menu_item(menu_v, "pause", "暂停", "pause", false)
	_add_menu_item(menu_v, "quality", "画质设置", "menu", false)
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
	if _menu_buttons.has("pause"):
		var pb := _menu_buttons["pause"] as JHRailHomeWidgets.GlassButton
		pb.set_label_text(("继续运行   " if _paused else "暂停   ") + bk.key_name("pause"))
		pb.icon_view.set_icon("play" if _paused else "pause", 19.0, Color(0.94, 0.96, 0.99, 0.94), 2.0)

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
		"pause":
			pause_toggle_requested.emit()
		"quality":
			set_weather_panel_visible(false)
			_release_touch_actions()
			quality_requested.emit()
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
	elif action == "emergency":
		emergency_pressed.emit()

func _release_touch_actions() -> void:
	if levers != null:
		levers.drag = -1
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

func _sync_touch_panels() -> void:
	for tab in [left_fold, center_fold, right_fold]:
		tab.visible = _touch_drive_enabled
	speed_panel.visible = _touch_drive_enabled and not left_fold.button_pressed
	env_display.visible = speed_panel.visible
	light_bank.get_parent().visible = _touch_drive_enabled and not center_fold.button_pressed
	drive_touch_panel.visible = _touch_drive_enabled and not right_fold.button_pressed
	if not drive_touch_panel.visible:
		_release_touch_actions()

func set_touch_drive_enabled(enabled: bool, emit_signal: bool = true) -> void:
	_touch_drive_enabled = enabled
	if drive_touch_panel != null:
		_sync_touch_panels()
	if touch_toggle_button != null:
		touch_toggle_button.set_active(enabled)
		touch_toggle_button.set_label_text("关闭面板" if enabled else "开启面板")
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
	# 长按进车的进度控件已按用户要求删除：长按机制保留，不再弹提示面板。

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
	if overlay.visible and current_page == "vehicles" and driver_sim != null:
		var c := driver_sim.consist
		if c != null and (c.vehicles != _shown_vehicles or c.train_number != _shown_number):
			_refresh_consist()
	var sig = d.get("signal", {})
	if sig is Dictionary and not (sig as Dictionary).is_empty():
		if signal_widget != null:
			signal_widget.set_snapshot(sig as Dictionary)
		if signal_panel != null:
			signal_panel.update_from_snapshot(sig as Dictionary)

func set_paused(v: bool) -> void:
	_paused = v
	if pause_button != null:
		pause_button.label.text = "继续运行" if v else "暂停"
		pause_button.set_active(v)
	_refresh_menu_labels()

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

func _glass_card(look: Dictionary, x: float, y: float) -> JHRailHomeWidgets.GlassPanel:
	var panel := JHRailHomeWidgets.GlassPanel.new()
	panel.apply_look(look)
	panel.set_margins(x, y)
	return panel

func _glass_button(caption: String, width: float, icon := "") -> JHRailHomeWidgets.GlassButton:
	var b := JHRailHomeWidgets.GlassButton.new(_glass_fonts)
	b.configure(caption, icon, width, 56.0, JHRailHome.LOOK_BTN, 16, 22)
	return b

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
	scrim.color = Color(0.02, 0.04, 0.07, 0.40)
	overlay.add_child(scrim)
	shell = _glass_card(JHRailHome.LOOK_PANEL, 22, 22)
	shell.name = "ControlCenterShell"
	overlay.add_child(shell)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.offset_left = 46
	shell.offset_right = -46
	shell.offset_top = 36
	shell.offset_bottom = -36
	_register_control("shell", shell)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	shell.add_child(row)
	sidebar_panel = _glass_card(JHRailHome.LOOK_BLOCK, 14, 20)
	row.add_child(sidebar_panel)
	_register_control("sidebar", sidebar_panel)
	var nav := VBoxContainer.new()
	nav.add_theme_constant_override("separation", 12)
	sidebar_panel.add_child(nav)
	var title := _make_glass_label("控制中心", 23, Color.WHITE, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.custom_minimum_size.y = 58
	nav.add_child(title)
	var group := ButtonGroup.new()
	for id in PAGE_ORDER:
		var b := _glass_button(PAGE_META[id][0], 196, PAGE_META[id][1])
		b.custom_minimum_size.y = 66
		b.toggle_mode = true
		b.button_group = group
		b.pressed.connect(_set_page.bind(id, true))
		nav.add_child(b)
		nav_buttons[id] = b
	nav.add_spacer(false)
	pause_button = _glass_button("暂停", 196)
	pause_button.name = "PauseToggle"
	pause_button.pressed.connect(func() -> void: pause_toggle_requested.emit())
	nav.add_child(pause_button)
	_bind_hover_hint(pause_button, "暂停或继续：冻结列车、时流与天气动画，镜头仍可自由观察")
	touch_toggle_button = _glass_button("", 196)
	touch_toggle_button.name = "TouchDriveToggle"
	touch_toggle_button.pressed.connect(_on_touch_toggle_pressed)
	nav.add_child(touch_toggle_button)
	var reset := _glass_button("重新开始", 196)
	reset.name = "ResetTrain"
	reset.pressed.connect(train_reset_requested.emit)
	nav.add_child(reset)
	var close_btn := _glass_button("返回驾驶", 196)
	close_btn.pressed.connect(set_overlay_visible.bind(false))
	nav.add_child(close_btn)
	sidebar_decor_slot = Control.new()
	sidebar_decor_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sidebar_panel.add_child(sidebar_decor_slot)
	_register_slot("sidebar_decor", sidebar_decor_slot)

	var main_v := VBoxContainer.new()
	main_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_v.add_theme_constant_override("separation", 16)
	row.add_child(main_v)
	_register_control("content", main_v)
	content_title = _make_glass_label("", 30, Color.WHITE, true)
	main_v.add_child(content_title)
	var pages_holder := Control.new()
	pages_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_v.add_child(pages_holder)
	_register_control("pages", pages_holder)
	views = SideViews.new()
	add_child(views)
	views.prepare(VehicleRegistry.catalog())
	var route_page := _build_task_page()
	var signal_page := _build_signal_page()
	var vehicle_page := _build_vehicle_page()
	train_diagram = JHRailTrainDiagram.new()
	train_diagram.name = "TrainDiagramPage"
	train_diagram.set_theme_ref(theme)
	for pair in [["routes", route_page], ["signals", signal_page], ["vehicles", vehicle_page], ["diagram", train_diagram]]:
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
	plugins_extra_slot = VBoxContainer.new()
	plugins_extra_slot.name = "PluginsExtraSlot"
	plugins_extra_slot.visible = false
	plugins_extra_slot.add_theme_constant_override("separation", 8)
	overlay_decor_slot.add_child(plugins_extra_slot)
	_register_slot("plugins_extra", plugins_extra_slot)
	_build_hover_hint()

func _build_hover_hint() -> void:
	_hover_hint = _glass_card(JHRailHome.LOOK_SMALL, 15, 10)
	_hover_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_hint.z_index = 30
	_hover_hint.hide()
	overlay.add_child(_hover_hint)
	_hover_text = _make_glass_label("", 16, Color.WHITE)
	_hover_hint.add_child(_hover_text)
	_hover_delay = Timer.new()
	_hover_delay.one_shot = true
	_hover_delay.wait_time = 0.45
	_hover_delay.timeout.connect(_show_hover_hint)
	overlay.add_child(_hover_delay)
	_bind_hover_hint(touch_toggle_button, "显示或隐藏全部触屏驾驶面板和折叠按钮")
	for button in [train_diagram.zoom_in_button, train_diagram.zoom_out_button, train_diagram.zoom_reset_button]:
		_bind_hover_hint(button, button.tooltip_text)

func _bind_hover_hint(button: Button, tip: String) -> void:
	# 在原画布内绘制，玻璃材质才能采样下层画面。
	button.tooltip_text = ""
	button.mouse_entered.connect(func():
		_hover_target = button
		_hover_text.text = tip
		_hover_delay.start()
	)
	button.mouse_exited.connect(_dismiss_hover_hint)
	button.button_down.connect(_dismiss_hover_hint)
	button.visibility_changed.connect(_dismiss_hover_hint)

func _dismiss_hover_hint() -> void:
	_hover_delay.stop()
	_hover_target = null
	_hover_hint.hide()

func _show_hover_hint() -> void:
	if not is_instance_valid(_hover_target) or not _hover_target.is_visible_in_tree():
		return
	_hover_hint.show()
	_hover_hint.reset_size()
	var pos := overlay.get_local_mouse_position() + Vector2(16, 22)
	var limit := overlay.size - _hover_hint.size - Vector2(12, 12)
	if pos.y > limit.y:
		pos.y -= _hover_hint.size.y + 36
	_hover_hint.position = pos.clamp(Vector2(12, 12), limit)

func _set_page(page_id: String, emit_event: bool) -> void:
	if page_id == "plugins":
		plugin_window_requested.emit()
		return
	current_page = page_id if pages.has(page_id) else "routes"
	for id in pages:
		pages[id].visible = id == current_page
	for id in nav_buttons:
		var button: JHRailHomeWidgets.GlassButton = nav_buttons[id]
		button.set_pressed_no_signal(id == current_page)
		button.set_active(id == current_page)
		button.label.add_theme_color_override("font_color", Color("a7eaff") if id == current_page else Color.WHITE)
	content_title.text = PAGE_META[current_page][0]
	content_title.visible = current_page != "diagram"
	if overlay.visible:
		_refresh_page()
	if emit_event and gui_mods != null:
		gui_mods.notify_ui_event("page_changed", {"page": current_page})

func _refresh_page() -> void:
	match current_page:
		"routes":
			_refresh_tasks()
		"vehicles":
			_refresh_consist()

func _body_column(scroll: ScrollContainer) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 16)
	scroll.add_child(col)
	return col

func _section(parent: Control) -> VBoxContainer:
	var card := _glass_card(JHRailHome.LOOK_CARD, 26, 22)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)
	return box

func _line(parent: Control, caption: String, px := 18, bold := false, color := Color.WHITE) -> Label:
	var l := _make_glass_label(caption, px, color, bold)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(l)
	return l

func _clear_rows(box: Control) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()

func _build_task_page() -> ScrollContainer:
	var scroll := _make_scroll()
	var body := _body_column(scroll)
	task_picker = HFlowContainer.new()
	body.add_child(task_picker)
	task_info = _section(body)
	_register_control("route_hero", task_info.get_parent())
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	body.add_child(columns)
	task_goals = _section(columns)
	task_times = _section(columns)
	route_extra_slot = VBoxContainer.new()
	body.add_child(route_extra_slot)
	_register_slot("route_extra", route_extra_slot)
	return scroll

func _on_task_plugins_changed() -> void:
	if overlay.visible and current_page == "routes":
		_refresh_tasks()

func _refresh_tasks() -> void:
	_tasks = preload("res://src/plugins/task_catalog.gd").enabled(manager)
	if not _tasks.has(selected_task_plugin):
		selected_task_plugin = "" if _tasks.is_empty() else String(_tasks.keys()[0])
	_clear_rows(task_picker)
	task_picker.visible = _tasks.size() > 1
	if task_picker.visible:
		for id in _tasks:
			var b := _glass_button(_tasks[id].name, 210)
			b.set_meta("plugin", id)
			b.pressed.connect(_select_task.bind(id))
			task_picker.add_child(b)
	_select_task(selected_task_plugin)

func _select_task(id: String) -> void:
	selected_task_plugin = id
	for b in task_picker.get_children():
		b.set_active(b.get_meta("plugin") == id)
	show_task(_tasks.get(id))

func show_task(doc: JHRailTaskDoc) -> void:
	for box in [task_info, task_goals, task_times]:
		_clear_rows(box)
		box.get_parent().hide()
	task_info.get_parent().show()
	var route := String(_route_info.get("name", ""))
	if doc == null:
		_line(task_info, "自由驾驶", 28, true)
		_line(task_info, route, 18, false, SUBTLE)
		_line(task_info, "当前没有启用的任务。")
		return
	var time := "不限时" if doc.unlimited else doc.display_time(doc.start_sec) + " – " + doc.display_time(doc.end_sec)
	route = "不限线路" if doc.route_id.is_empty() else String(JHCatalog.route_by_id(doc.route_id).get("name", doc.route_id))
	if not doc.route_id.is_empty() and doc.route_id != _route_info.get("route_id"):
		route = "任务线路：" + route + "（当前未加载）"
	_line(task_info, doc.name, 30, true)
	_line(task_info, route + "      " + time, 17, false, SUBTLE)
	var content := doc.task_content()
	if not content.description.is_empty():
		_line(task_info, "任务描述", 19, true)
		_line(task_info, content.description, 20)
	if not content.rules.is_empty() or not content.errors.is_empty():
		task_goals.get_parent().show()
		_line(task_goals, "任务要求", 22, true)
	for rule in content.rules:
		var color := JHRailTaskDoc.Conditions.BAN if rule.ban else JHRailTaskDoc.Conditions.MUST
		_line(task_goals, ("禁止    " if rule.ban else "强制    ") + rule.text, 18, true, color)
	for message in content.errors:
		_line(task_goals, "条件错误    " + message, 16, false, Color("ffcf7b"))
	var player := doc.player_train()
	for event in doc.timetable:
		if player.is_empty() or event.get("train_id") != player.get("id", "player"):
			continue
		var idx := int(event.get("cp", -1))
		if idx < 0 or idx >= doc.checkpoints.size():
			continue
		if task_times.get_child_count() == 0:
			task_times.get_parent().show()
			_line(task_times, "计划时刻    " + String(player.get("code", "")).trim_suffix("次") + "次", 22, true)
		var kind := String(event.get("kind", ""))
		var at := doc.display_time(float(event.get("dep" if kind == "depart" else "arr", 0)))
		if kind == "stop":
			at += " – " + doc.display_time(float(event.get("dep", 0)))
		var action := String({"depart":"始发", "pass":"通过", "stop":"停靠", "arrive":"终到"}.get(kind, kind))
		_line(task_times, "%s    %s    %s" % [at, action, doc.checkpoints[idx].get("name", "")], 17)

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
	var scroll := _make_scroll()
	var body := _body_column(scroll)
	var hero := _section(body)
	_register_control("vehicle_hero", hero.get_parent())
	train_title = _line(hero, "", 30, true)
	strip = preload("res://src/ui/consist_strip.gd").new()
	hero.add_child(strip)
	views.rendered.connect(strip.on_rendered)
	consist_summary_label = _line(hero, "", 19, false, SUBTLE)
	var attach := _make_button("停车加挂 YZ22", "secondary", 44.0, 15)
	attach.name = "AttachYZ22"
	attach.pressed.connect(func():yz22_requested.emit())
	hero.add_child(attach)
	vehicle_rows = _section(body)
	vehicle_extra_slot = VBoxContainer.new()
	body.add_child(vehicle_extra_slot)
	_register_slot("vehicle_extra", vehicle_extra_slot)
	return scroll

func _refresh_consist() -> void:
	var c := driver_sim.consist if driver_sim != null else null
	_clear_rows(vehicle_rows)
	_shown_vehicles = c.vehicles.duplicate() if c != null else []
	_shown_number = c.train_number if c != null else ""
	strip.set_consist(c)
	vehicle_rows.get_parent().visible = c != null and not c.vehicles.is_empty()
	if c == null or c.vehicles.is_empty():
		train_title.text = "暂无编组"
		consist_summary_label.text = ""
		return
	views.prepare(c.vehicles)
	train_title.text = "%s     %s" % [c.train_number_label(), _route_info.get("name", "")]
	consist_summary_label.text = "全列 %d 辆    ·    动力车 %d 辆    ·    拖车 %d 辆    ·    全长 %.1f m    ·    总重 %.1f t" % [c.vehicles.size(), c.powered_count(), c.trailer_count(), c.total_length_with_gaps_m(), c.total_mass_kg() / 1000.0]
	var i := 0
	while i < c.vehicles.size():
		var v := c.vehicles[i]
		var start := i
		i += 1
		while i < c.vehicles.size() and c.vehicles[i].id == v.id:
			i += 1
		var pos := "%02d" % (start + 1)
		if i > start + 1:
			pos += " – %02d" % i
		var mass: float = v.mass_kg + (v.payload_kg if v is TrailerVehicle else 0.0)
		_line(vehicle_rows, "%s     %s    × %d" % [pos, JHCatalog.vehicle_label_for(v), i - start], 20, true)
		var role := v.cargo if not v.cargo.is_empty() else v.kind_name()
		_line(vehicle_rows, "%s    ·    单车 %.1f m    ·    %.1f t    ·    最高 %.0f %s" % [role, v.length_m, mass / 1000.0, v.max_speed_display_value(), v.speed_unit], 17, false, SUBTLE)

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
	var preset := JHCatalog.route_by_id(String(info.get("route_id", "custom")))
	var code := String(info.get("code", preset.get("code", "USER")))
	var route_name := String(info.get("name", preset.get("name", "自定义线路")))
	_route_info["name"] = route_name
	speed_route_label.text = "%s  /  %s" % [route_name, code]
	if train_diagram != null:
		train_diagram.set_route_info(_route_info)
	if overlay.visible:
		_refresh_page()
	if gui_mods != null:
		gui_mods.notify_route_changed(_route_info)

func set_scenery_info(seed_value: int, density: float, total_instances: int, active_instances: int = -1) -> void:
	# 首页负责景物设置；控制中心不再展示调试计数。
	_route_info.merge({"scenery_seed": seed_value, "density": density, "total_instances": total_instances, "active_instances": active_instances}, true)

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
	if speed_status_pill != null:
		speed_status_pill.add_theme_color_override("font_color", theme.color(_last_status_color_key))
	_refresh_theme_preset_buttons()
	_refresh_sidebar_summary()
	theme_refreshed.emit()

func _refresh_sidebar_summary() -> void:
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
