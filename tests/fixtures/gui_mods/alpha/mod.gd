extends JHRailGuiMod

var attach_count := 0
var detach_count := 0
var route_count := 0
var vehicle_count := 0
var events: Array = []
var _context: JHRailGuiContext
var _swatch: ColorRect

func on_attach(context: JHRailGuiContext) -> void:
	attach_count += 1
	_context = context
	context.set_color("vermillion", Color("1a2b3c"))
	_swatch = ColorRect.new()
	_swatch.name = "AlphaSwatch"
	_swatch.custom_minimum_size = Vector2(12, 12)
	_swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var slot := context.get_slot("overlay_decor")
	if slot != null:
		slot.add_child(_swatch)

func on_detach() -> void:
	detach_count += 1
	_context = null
	_swatch = null

func on_route_changed(info: Dictionary) -> void:
	route_count += 1

func on_vehicle_changed(info: Dictionary) -> void:
	vehicle_count += 1

func on_ui_event(event_name: String, payload: Dictionary) -> void:
	events.append({"name": event_name, "payload": payload.duplicate(true)})
	if event_name == "page_changed" and _context != null:
		_context.set_color("warning", Color("fedcba"))
