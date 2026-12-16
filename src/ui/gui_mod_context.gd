class_name JHRailGuiContext
extends RefCounted
## 传给界面风格修改器的完整上下文。这里不是沙箱：修改器运行真实本地 GDScript。
## 建议通过语义槽位挂载自建节点，并用 set_colors + refresh_theme 修改视觉令牌。

const API_VERSION := 1
const DIRECT_OWNER := "__direct__"

var hud
var manager
var theme: JHRailMillenniumTheme
var current_mod_id: String = ""
var active_order: Array = []
var _mod_overrides: Dictionary = {}
var _owned_nodes: Dictionary = {}

func get_control(control_id: String) -> Control:
	if hud != null and hud.has_method("get_ui_control"):
		return hud.get_ui_control(control_id)
	return null

func get_slot(slot_name: String) -> Control:
	if hud != null and hud.has_method("get_ui_slot"):
		return hud.get_ui_slot(slot_name)
	return null

func slot_names() -> Array:
	if hud != null and hud.has_method("get_ui_slot_names"):
		return hud.get_ui_slot_names()
	return []

func open_page(page_id: String) -> void:
	if hud != null and hud.has_method("open_settings_page"):
		hud.open_settings_page(page_id)

func is_overlay_open() -> bool:
	return hud != null and hud.has_method("is_overlay_open") and bool(hud.is_overlay_open())

func set_color(key: String, value: Color) -> void:
	set_colors({key: value})

func set_colors(overrides: Dictionary) -> void:
	var owner_id := current_mod_id if current_mod_id != "" else DIRECT_OWNER
	if not _mod_overrides.has(owner_id):
		_mod_overrides[owner_id] = {}
	var own: Dictionary = _mod_overrides[owner_id]
	for key in overrides.keys():
		if overrides[key] is Color:
			own[String(key)] = overrides[key]
	reapply_theme()

func clear_direct_overrides() -> void:
	_mod_overrides.erase(DIRECT_OWNER)

func get_color(key: String) -> Color:
	return theme.color(key)

func refresh_theme() -> void:
	reapply_theme()

func reapply_theme() -> void:
	if hud != null and hud.has_method("reset_theme_colors"):
		hud.reset_theme_colors()
	if _mod_overrides.has(DIRECT_OWNER):
		theme.set_colors(_mod_overrides[DIRECT_OWNER])
	for id in active_order:
		if _mod_overrides.has(id):
			theme.set_colors(_mod_overrides[id])
	if hud != null and hud.has_method("refresh_visual_theme"):
		hud.refresh_visual_theme()

func set_active_order(order: Array) -> void:
	active_order = order.duplicate()

func forget_mod(mod_id: String) -> void:
	_mod_overrides.erase(mod_id)

func clear_mod_overrides() -> void:
	_mod_overrides.clear()

func adopt(node: Node, owner_id: String = "") -> void:
	var id := owner_id if owner_id != "" else current_mod_id
	if id == "" or node == null:
		return
	node.set_meta("jhr_gui_mod_owner", id)
	if not _owned_nodes.has(id):
		_owned_nodes[id] = []
	_owned_nodes[id].append(node)

func begin_attach(mod_id: String) -> Dictionary:
	var snap := {}
	for slot_name in slot_names():
		var slot := get_slot(String(slot_name))
		if slot == null:
			continue
		var ids: Array = []
		for child in slot.get_children():
			ids.append(child.get_instance_id())
		snap[String(slot_name)] = ids
	return {"mod_id": mod_id, "slots": snap}

func finish_attach(snapshot: Dictionary) -> void:
	var mod_id := String(snapshot.get("mod_id", ""))
	var snap: Dictionary = snapshot.get("slots", {})
	for slot_name in slot_names():
		var slot := get_slot(String(slot_name))
		if slot == null:
			continue
		var before: Array = snap.get(String(slot_name), [])
		for child in slot.get_children():
			if not before.has(child.get_instance_id()):
				adopt(child, mod_id)

func cleanup_mod_nodes(mod_id: String) -> void:
	for slot_name in slot_names():
		var slot := get_slot(String(slot_name))
		if slot == null:
			continue
		for child in slot.get_children():
			if String(child.get_meta("jhr_gui_mod_owner", "")) == mod_id:
				slot.remove_child(child)
				child.queue_free()
	if _owned_nodes.has(mod_id):
		for entry in _owned_nodes[mod_id]:
			var node := entry as Node
			if node != null and is_instance_valid(node):
				var parent: Node = node.get_parent()
				if parent != null:
					parent.remove_child(node)
				node.queue_free()
		_owned_nodes.erase(mod_id)

func notify(text: String, tone: String = "info") -> void:
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast(text, tone)
