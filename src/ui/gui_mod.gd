class_name JHRailGuiMod
extends Node
## GUI 风格修改器基类。继承它即可运行完整 Godot GDScript：
## 可创建任意 Control/Node、动画、Shader、连接信号，并通过 context 读写界面令牌与语义槽位。

func on_attach(_context: JHRailGuiContext) -> void:
	pass

func on_detach() -> void:
	pass

func on_route_changed(_info: Dictionary) -> void:
	pass

func on_vehicle_changed(_info: Dictionary) -> void:
	pass

func on_ui_event(_event_name: String, _payload: Dictionary) -> void:
	pass
