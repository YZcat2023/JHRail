class_name JHPlugin
extends RefCounted
## JHRail 插件基类。入口脚本必须 extends JHPlugin 并实现需要的生命周期回调。

var plugin_id: String = ""
var manifest: Dictionary = {}
var api: PluginAPI

func on_load() -> void:
	pass

func on_enable() -> void:
	pass

func on_disable() -> void:
	pass

func on_unload() -> void:
	pass
