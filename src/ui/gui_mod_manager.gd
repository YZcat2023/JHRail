class_name JHRailGuiModManager
extends Node
## 界面风格修改器管理器（可运行完整 GDScript）：
## - 扫描 res://plugins/gui_mods 与 user://gui_mods 下的 plugin.json；
## - 校验 api_version / entry / 依赖，支持缺失依赖与循环依赖诊断；
## - 启停即时生效、依赖级联、状态持久化到 user://gui_mods.json；
## - 自动清理修改器挂到语义槽位的新增节点；停用后重算视觉令牌。

signal changed

const API_VERSION := 1

var mod_dirs: PackedStringArray = PackedStringArray()
var state_path: String = "user://gui_mods.json"
var context: JHRailGuiContext
var mods: Dictionary = {}
var load_order: Array = []
var state: Dictionary = {}
var save_enabled: bool = true

func setup(p_dirs: PackedStringArray, p_context: JHRailGuiContext, p_state_path: String = "user://gui_mods.json") -> void:
	mod_dirs = p_dirs
	context = p_context
	state_path = p_state_path
	ensure_user_dir()
	_load_state()
	if context != null:
		context.manager = self

func ensure_user_dir() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://gui_mods"))

func user_dir_global() -> String:
	return ProjectSettings.globalize_path("user://gui_mods")

func open_user_dir() -> void:
	ensure_user_dir()
	OS.shell_open(user_dir_global())

func scan_and_attach() -> void:
	scan()
	resolve()
	attach_enabled()

func scan() -> void:
	detach_all()
	mods.clear()
	load_order.clear()
	for dir_path in mod_dirs:
		_scan_dir(dir_path)

func _scan_dir(dir_path: String) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	var subdirs := da.get_directories()
	subdirs.sort()
	for sub in subdirs:
		if sub.begins_with(".") or sub.begins_with("_"):
			continue
		var base := dir_path.path_join(sub)
		var manifest_path := base.path_join("plugin.json")
		if not FileAccess.file_exists(manifest_path):
			continue
		var rec := _load_manifest(base, manifest_path)
		var pid := String(rec["id"])
		if mods.has(pid):
			rec["valid"] = false
			rec["errors"].append("修改器 id 重复: " + pid)
			rec["id"] = pid + "@" + base.get_file()
			pid = String(rec["id"])
		mods[pid] = rec

func _valid_id(s: String) -> bool:
	if s.is_empty() or s.length() > 48:
		return false
	for ch in s:
		var c := String(ch)
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_" or c == "-"):
			return false
	return true

func _load_manifest(base: String, manifest_path: String) -> Dictionary:
	var rec := {
		"id": base.get_file(), "name": base.get_file(), "version": "0.0.0",
		"description": "", "author": "", "dir": base, "manifest": {},
		"dependencies": [], "valid": true, "errors": [], "enabled": false,
		"default_enabled": false, "instance": null, "entry_path": "",
		"source": "用户目录" if base.begins_with("user://") else "项目内置",
	}
	var f := FileAccess.open(manifest_path, FileAccess.READ)
	if f == null:
		rec["valid"] = false
		rec["errors"].append("无法读取 plugin.json")
		return rec
	var json := JSON.new()
	var parse_err := json.parse(f.get_as_text())
	f.close()
	if parse_err != OK or not (json.data is Dictionary):
		rec["valid"] = false
		rec["errors"].append("plugin.json 不是合法 JSON 对象")
		return rec
	var m: Dictionary = json.data
	rec["manifest"] = m
	var raw_id := String(m.get("id", ""))
	rec["id"] = raw_id if raw_id != "" else base.get_file()
	rec["name"] = String(m.get("name", rec["id"]))
	rec["version"] = String(m.get("version", "0.0.0"))
	rec["description"] = String(m.get("description", ""))
	rec["author"] = String(m.get("author", ""))
	rec["default_enabled"] = bool(m.get("default_enabled", false))
	if not _valid_id(raw_id):
		rec["valid"] = false
		rec["errors"].append("id 缺失或含非法字符")
	if int(m.get("api_version", -1)) != API_VERSION:
		rec["valid"] = false
		rec["errors"].append("api_version 不兼容（需要 %d）" % API_VERSION)
	var deps = m.get("dependencies", [])
	if deps is Array:
		for dep in deps:
			rec["dependencies"].append(String(dep))
	else:
		rec["valid"] = false
		rec["errors"].append("dependencies 必须是数组")
	var entry := String(m.get("entry", "mod.gd"))
	rec["entry_path"] = base.path_join(entry)
	if not ResourceLoader.exists(rec["entry_path"]):
		rec["valid"] = false
		rec["errors"].append("入口脚本不存在: " + entry)
	else:
		var scr = load(rec["entry_path"])
		if not (scr is GDScript):
			rec["valid"] = false
			rec["errors"].append("入口不是 GDScript")
	return rec

func resolve() -> void:
	var grew := true
	while grew:
		grew = false
		for id in mods.keys():
			var r: Dictionary = mods[id]
			if not bool(r["valid"]):
				continue
			for dep in r["dependencies"]:
				if not mods.has(dep):
					r["valid"] = false
					r["errors"].append("缺少依赖: " + String(dep))
					grew = true
					break
				if not bool(mods[dep]["valid"]):
					r["valid"] = false
					r["errors"].append("依赖无效: " + String(dep))
					grew = true
					break
	load_order.clear()
	var visiting := {}
	var visited := {}
	var ids: Array = mods.keys()
	ids.sort()
	for id in ids:
		_topo_visit(String(id), visiting, visited)
	var final_order: Array = []
	for id in load_order:
		var r2: Dictionary = mods[id]
		if not bool(r2["valid"]):
			continue
		var deps_ok := true
		for dep in r2["dependencies"]:
			if not (String(dep) in final_order):
				deps_ok = false
				r2["valid"] = false
				r2["errors"].append("依赖未就绪: " + String(dep))
				break
		if deps_ok:
			final_order.append(id)
	load_order = final_order

func _topo_visit(id: String, visiting: Dictionary, visited: Dictionary) -> void:
	if visited.has(id) or not mods.has(id):
		return
	if visiting.has(id):
		var rc: Dictionary = mods[id]
		rc["valid"] = false
		if not ("存在循环依赖" in rc["errors"]):
			rc["errors"].append("存在循环依赖")
		return
	var r0: Dictionary = mods[id]
	if not bool(r0["valid"]):
		visited[id] = true
		return
	visiting[id] = true
	for dep in r0["dependencies"]:
		if mods.has(dep):
			_topo_visit(String(dep), visiting, visited)
	visiting.erase(id)
	visited[id] = true
	load_order.append(id)

func attach_enabled() -> void:
	for id in mods.keys():
		mods[id]["instance"] = null
		mods[id]["enabled"] = false
	for id in load_order:
		if bool(mods[id]["valid"]):
			mods[id]["enabled"] = bool(state[id]) if state.has(id) else bool(mods[id]["default_enabled"])
	for id in load_order:
		if bool(mods[id]["enabled"]):
			for dep in mods[id]["dependencies"]:
				if mods.has(dep) and bool(mods[dep]["valid"]):
					mods[dep]["enabled"] = true
	_sync_context_order()
	for id in load_order:
		if bool(mods[id]["enabled"]):
			_attach_one(String(id))
	# 全部挂载后重算一次，保证层叠令牌与启用顺序一致
	if context != null:
		context.reapply_theme()
	changed.emit()

func _enabled_ids() -> Array:
	var out: Array = []
	for id in load_order:
		if bool(mods[id]["enabled"]):
			out.append(id)
	return out

func _sync_context_order() -> void:
	if context != null:
		context.set_active_order(_enabled_ids())

func _attach_one(id: String) -> bool:
	if not mods.has(id):
		return false
	var r: Dictionary = mods[id]
	if r["instance"] != null:
		return true
	var scr = load(r["entry_path"])
	if scr == null or not (scr is GDScript):
		r["valid"] = false
		r["enabled"] = false
		r["errors"].append("入口脚本加载失败")
		return false
	var inst = scr.new()
	if not (inst is JHRailGuiMod):
		r["valid"] = false
		r["enabled"] = false
		r["errors"].append("入口脚本必须 extends JHRailGuiMod")
		if inst is Node:
			(inst as Node).free()
		return false
	var mod := inst as JHRailGuiMod
	mod.name = "GuiMod_" + id
	r["instance"] = mod
	add_child(mod)
	var snapshot := {}
	if context != null:
		context.current_mod_id = id
		snapshot = context.begin_attach(id)
	mod.on_attach(context)
	if context != null:
		context.current_mod_id = ""
		context.finish_attach(snapshot)
	r["enabled"] = true
	return true

func _detach_one(id: String) -> void:
	if not mods.has(id):
		return
	var r: Dictionary = mods[id]
	var inst = r["instance"]
	if inst != null:
		if context != null:
			context.current_mod_id = id
		(inst as JHRailGuiMod).on_detach()
		if context != null:
			context.current_mod_id = ""
			context.cleanup_mod_nodes(id)
		if inst.get_parent() != null:
			inst.get_parent().remove_child(inst)
		(inst as Node).queue_free()
		r["instance"] = null
	r["enabled"] = false

func detach_all() -> void:
	var ids: Array = mods.keys()
	for i in range(ids.size() - 1, -1, -1):
		_detach_one(String(ids[i]))
	if context != null:
		context.set_active_order([])
		context.clear_mod_overrides()

func _collect_deps(id: String) -> Array:
	var out: Array = []
	var queue: Array = []
	var seen := {}
	for dep in mods[id]["dependencies"]:
		queue.append(String(dep))
	while not queue.is_empty():
		var d := String(queue.pop_front())
		if seen.has(d) or d == id or not mods.has(d):
			continue
		seen[d] = true
		out.append(d)
		for dd in mods[d]["dependencies"]:
			queue.append(String(dd))
	var ordered: Array = []
	for pid in load_order:
		if out.has(pid):
			ordered.append(pid)
	return ordered

## 只登记状态并写盘，不立即挂载/卸载界面修改器（下次启动生效）。
func stage_enabled(id: String, want: bool) -> bool:
	if not mods.has(id):
		return false
	if want and not bool(mods[id]["valid"]):
		return false
	var targets: Array = [id]
	if not want:
		var grew := true
		while grew:
			grew = false
			for other_id in mods.keys():
				if targets.has(other_id):
					continue
				for dep in mods[other_id]["dependencies"]:
					if targets.has(dep):
						targets.append(String(other_id))
						grew = true
						break
	for pid in targets:
		if mods.has(pid):
			mods[pid]["enabled"] = want
	_save_state()
	return true


func set_enabled(id: String, want: bool) -> bool:
	if not mods.has(id):
		return false
	var r: Dictionary = mods[id]
	if want:
		if not bool(r["valid"]):
			return false
		for dep in _collect_deps(id):
			if not mods.has(dep) or not bool(mods[dep]["valid"]):
				return false
			mods[dep]["enabled"] = true
			_sync_context_order()
			if mods[dep]["instance"] == null:
				if not _attach_one(String(dep)):
					return false
		r["enabled"] = true
		_sync_context_order()
		if r["instance"] == null:
			if not _attach_one(id):
				_save_state()
				changed.emit()
				return false
		if context != null:
			context.reapply_theme()
	else:
		var to_disable: Array = [id]
		var grew := true
		while grew:
			grew = false
			for other_id in mods.keys():
				if to_disable.has(other_id):
					continue
				for dep in mods[other_id]["dependencies"]:
					if to_disable.has(dep):
						to_disable.append(String(other_id))
						grew = true
						break
		for i in range(load_order.size() - 1, -1, -1):
			var pid := String(load_order[i])
			if to_disable.has(pid) and (mods[pid]["instance"] != null or bool(mods[pid]["enabled"])):
				_detach_one(pid)
				if context != null:
					context.forget_mod(pid)
		_sync_context_order()
		if context != null:
			context.reapply_theme()
	_save_state()
	changed.emit()
	return true

func reload() -> void:
	scan()
	resolve()
	attach_enabled()

func get_mod_list() -> Array:
	var out: Array = []
	var seen := {}
	for id in load_order:
		out.append(_public_record(id, mods[id]))
		seen[id] = true
	var rest: Array = []
	for id in mods.keys():
		if not seen.has(id):
			rest.append(String(id))
	rest.sort()
	for id in rest:
		out.append(_public_record(id, mods[id]))
	return out

func _public_record(id: String, r: Dictionary) -> Dictionary:
	var manifest: Dictionary = r["manifest"] if r["manifest"] is Dictionary else {}
	return {
		"id": id, "name": String(r["name"]), "version": String(r["version"]),
		"description": String(r["description"]), "author": String(r["author"]),
		"dependencies": (r["dependencies"] as Array).duplicate(),
		"enabled": bool(r["enabled"]), "valid": bool(r["valid"]),
		"errors": (r["errors"] as Array).duplicate(),
		"default_enabled": bool(r["default_enabled"]), "dir": String(r["dir"]),
		"source": String(r["source"]),
		"entry": String(manifest.get("entry", "mod.gd")),
		"thumbnail": String(manifest.get("thumbnail", "")),
		"preview_prop": String(manifest.get("preview_prop", "")),
		"category": String(manifest.get("category", "")),
		"tags": (manifest.get("tags", []) as Array).duplicate() if manifest.get("tags", []) is Array else [],
	}

func _dispatch_hook(method_name: String, args: Array) -> void:
	for id in load_order:
		var inst = mods[id]["instance"]
		if inst == null or not bool(mods[id]["enabled"]):
			continue
		if context != null:
			context.current_mod_id = String(id)
		(inst as JHRailGuiMod).callv(method_name, args)
		if context != null:
			context.current_mod_id = ""

func notify_route_changed(info: Dictionary) -> void:
	_dispatch_hook("on_route_changed", [info])

func notify_vehicle_changed(info: Dictionary) -> void:
	_dispatch_hook("on_vehicle_changed", [info])

func notify_ui_event(event_name: String, payload: Dictionary = {}) -> void:
	_dispatch_hook("on_ui_event", [event_name, payload])

func enabled_count() -> int:
	var n := 0
	for id in mods.keys():
		if bool(mods[id]["enabled"]):
			n += 1
	return n

func valid_count() -> int:
	var n := 0
	for id in mods.keys():
		if bool(mods[id]["valid"]):
			n += 1
	return n

func _load_state() -> void:
	state.clear()
	if not FileAccess.file_exists(state_path):
		return
	var f := FileAccess.open(state_path, FileAccess.READ)
	if f == null:
		return
	var json := JSON.new()
	var parse_err := json.parse(f.get_as_text())
	f.close()
	if parse_err == OK and json.data is Dictionary and json.data.has("enabled") and json.data["enabled"] is Dictionary:
		for k in json.data["enabled"].keys():
			state[String(k)] = bool(json.data["enabled"][k])

func _save_state() -> void:
	if not save_enabled:
		return
	var enabled := {}
	for id in mods.keys():
		enabled[String(id)] = bool(mods[id]["enabled"])
	var f := FileAccess.open(state_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"enabled": enabled}, "\t"))
		f.close()
