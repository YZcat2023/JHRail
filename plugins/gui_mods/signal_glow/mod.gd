extends JHRailGuiMod
## 内置写实操作台示例：黄铜灯圈信号灯牌 + 令牌覆盖 + 逐帧自绘 + 页面事件响应。
## 这是普通完整 GDScript，可继续扩展为任意复杂节点、动画与 Shader。

const SignalCanvas = preload("res://plugins/gui_mods/signal_glow/signal_canvas.gd")

var _overlay_decor: Control
var _hud_decor: Control
var _context: JHRailGuiContext

func on_attach(context: JHRailGuiContext) -> void:
	_context = context
	context.set_colors({
		"vermillion": Color("c24e36"),
		"vermillion_dark": Color("842d21"),
		"cyan": Color("b1cec4"),
		"gold": Color("e0b76d"),
		"brass": Color("cfa45c"),
		"dial_digit": Color("ffd88d"),
		"dial_bg": Color("080b0b"),
		"steel_dark": Color("111415"),
	})
	_overlay_decor = SignalCanvas.new()
	_overlay_decor.configure("overlay", context.get_color("vermillion"), context.get_color("cyan"), context.get_color("gold"))
	var overlay_slot := context.get_slot("overlay_decor")
	if overlay_slot != null:
		overlay_slot.add_child(_overlay_decor)
	_hud_decor = SignalCanvas.new()
	_hud_decor.configure("hud", context.get_color("vermillion"), context.get_color("cyan"), context.get_color("gold"))
	var hud_slot := context.get_slot("hud_decor")
	if hud_slot != null:
		hud_slot.add_child(_hud_decor)
	context.notify("信号灯牌已接入：黄铜灯圈与令牌覆盖即时生效", "success")

func on_detach() -> void:
	_overlay_decor = null
	_hud_decor = null

func on_ui_event(event_name: String, payload: Dictionary) -> void:
	if event_name == "page_changed":
		var page := String(payload.get("page", ""))
		if page == "vehicles":
			_context.set_color("gold", Color("e7bd73"))
		else:
			_context.set_color("gold", Color("e0b76d"))
