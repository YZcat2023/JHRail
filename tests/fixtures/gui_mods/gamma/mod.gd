extends JHRailGuiMod

func on_attach(context: JHRailGuiContext) -> void:
	context.set_color("card_jade", Color("abcdef"))
	var sw := ColorRect.new()
	sw.name = "GammaSwatch"
	sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var slot := context.get_slot("plugins_extra")
	if slot != null:
		slot.add_child(sw)
