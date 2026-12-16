extends JHRailGuiMod

var attach_count := 0

func on_attach(context: JHRailGuiContext) -> void:
	attach_count += 1
	context.set_color("gold", Color("4d5e6f"))
	var sw := ColorRect.new()
	sw.name = "BetaSwatch"
	sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var slot := context.get_slot("sidebar_decor")
	if slot != null:
		slot.add_child(sw)
