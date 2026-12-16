extends JHRailGuiMod
## 可复制的完整 GUI 修改器模板。复制本目录到 user://gui_mods/my_style/ 并修改 id。
## 修改器运行完整 GDScript，仅启用你信任的代码。

class SignalPlate extends Control:
	var _t := 0.0
	var _accent := Color("c24e36")
	var _brass := Color("cfa45c")

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func configure(accent: Color, brass: Color) -> void:
		_accent = accent
		_brass = brass
		queue_redraw()

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		if size.x < 160.0 or size.y < 80.0:
			return
		var box := Rect2(size.x - 132.0, size.y - 48.0, 94.0, 24.0)
		draw_rect(box, Color("111415"), true)
		draw_rect(box, Color(_brass, 0.52), false, 1.0)
		var pulse := 0.45 + 0.55 * sin(_t * 2.2)
		var lamp := box.position + Vector2(22.0, 12.0)
		draw_circle(lamp, 10.0 + pulse * 2.0, Color(_accent, 0.08 + pulse * 0.10))
		draw_circle(lamp, 7.0, Color("090b0b"))
		draw_arc(lamp, 6.2, 0.0, TAU, 20, _brass, 1.6, true)
		draw_circle(lamp, 4.0, Color(_accent, 0.45 + pulse * 0.55).lerp(Color(1, 0.95, 0.85), pulse * 0.2))
		for k in 3:
			var x := box.position.x + 44.0 + float(k) * 12.0
			draw_line(Vector2(x, box.position.y + 8.0), Vector2(x, box.position.y + 16.0), Color(_brass, 0.38 + float(k == 1) * pulse * 0.4), 1.5, true)

var _context: JHRailGuiContext
var _layer: SignalPlate

func on_attach(context: JHRailGuiContext) -> void:
	_context = context
	context.set_colors({
		"vermillion": Color("bd4a34"),
		"brass": Color("d0a55c"),
		"dial_digit": Color("ffd88d"),
	})
	_layer = SignalPlate.new()
	_layer.configure(context.get_color("vermillion"), context.get_color("brass"))
	var slot := context.get_slot("overlay_decor")
	if slot != null:
		slot.add_child(_layer)
	context.notify("我的操作台涂装已启用", "success")

func on_detach() -> void:
	_context = null
	_layer = null

func on_route_changed(info: Dictionary) -> void:
	if _context != null and String(info.get("route_id", "")) == "chengyu_1999":
		_context.set_color("gold", Color("e6b968"))

func on_vehicle_changed(info: Dictionary) -> void:
	if _context != null and int(info.get("camera_mode", 0)) == 1:
		_context.set_color("cyan", Color("c1d8d2"))

func on_ui_event(event_name: String, payload: Dictionary) -> void:
	if event_name == "page_changed" and _context != null:
		var page := String(payload.get("page", ""))
		_context.set_color("cyan", Color("b9d3cd") if page == "plugins" else Color("9ab9b4"))
