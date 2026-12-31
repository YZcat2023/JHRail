class_name PluginManager
extends Node
## 轻量现代插件管理器：
## - 扫描插件目录里的 plugin.json 清单（id/name/version/api_version/entry/dependencies/default_enabled）；
## - 校验清单与入口脚本、拓扑排序解析依赖、检测缺失依赖与循环依赖；
## - 方便地启用/禁用（勾选即生效：启动时自动启用依赖，禁用时级联禁用依赖它的插件）；
## - 启用状态持久化到 user://plugins.json；
## - 禁用插件时自动回收它注册的景物等资源。

signal changed

const API_VERSION := 1

var plugin_dirs: PackedStringArray = PackedStringArray()
var state_path: String = "user://plugins.json"
var plugins: Dictionary = {}
var load_order: Array = []
var state: Dictionary = {}
var api: PluginAPI
var save_enabled: bool = true

func setup(p_dirs: PackedStringArray, p_state_path: String, p_api: PluginAPI) -> void:
	plugin_dirs = p_dirs
	state_path = p_state_path
	api = p_api
	if api != null:
		api.manager = self
	_load_state()

func scan_and_activate() -> void:
	scan()
	resolve()
	activate_all()

func scan() -> void:
	for id in load_order:
		if plugins.has(id):
			_stop_plugin(String(id))
	plugins.clear()
	load_order.clear()
	for dir in plugin_dirs:
		_scan_dir(dir)

func _scan_dir(dir_path: String) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	var subdirs := da.get_directories()
	subdirs.sort()
	for sub in subdirs:
		if dir_path=="res://plugins" and sub in ["cosmo_trees","regional_flora","rail_scrub","horseweed","crepidiastrum"]: continue
		if sub.begins_with(".") or sub == "__pycache__" or sub.begins_with("_"):
			continue
		var base := dir_path.path_join(sub)
		var manifest_path := base.path_join("plugin.json")
		if not FileAccess.file_exists(manifest_path):
			continue
		var rec := _load_manifest(base, manifest_path)
		var pid := String(rec["id"])
		if plugins.has(pid):
			continue
		plugins[pid] = rec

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
		"id": "", "name": "", "version": "", "description": "", "author": "", "dir": base,
		"manifest": {}, "dependencies": [], "valid": true, "errors": [], "enabled": false,
		"default_enabled": true, "instance": null, "entry_path": "",
	}
	var f := FileAccess.open(manifest_path, FileAccess.READ)
	if f == null:
		rec["valid"] = false
		rec["errors"].append("无法读取 plugin.json")
		rec["id"] = base.get_file()
		return rec
	var j := JSON.new()
	var jerr := j.parse(f.get_as_text())
	if jerr != OK or not (j.data is Dictionary):
		rec["valid"] = false
		rec["errors"].append("plugin.json 不是合法 JSON 对象")
		rec["id"] = base.get_file()
		return rec
	var m: Dictionary = j.data
	rec["manifest"] = m
	rec["id"] = String(m.get("id", base.get_file()))
	rec["name"] = String(m.get("name", rec["id"]))
	rec["version"] = String(m.get("version", "0.0.0"))
	rec["description"] = String(m.get("description", ""))
	rec["author"] = String(m.get("author", ""))
	rec["default_enabled"] = bool(m.get("default_enabled", true))
	if not _valid_id(String(m.get("id", ""))):
		rec["valid"] = false
		rec["errors"].append("id 缺失或含非法字符")
	if int(m.get("api_version", -1)) != API_VERSION:
		rec["valid"] = false
		rec["errors"].append("api_version 不兼容（需要 %d）" % API_VERSION)
	var deps = m.get("dependencies", [])
	if deps is Array:
		for d in deps:
			rec["dependencies"].append(String(d))
	else:
		rec["valid"] = false
		rec["errors"].append("dependencies 必须是数组")
	var entry := String(m.get("entry", "plugin.gd"))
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
	# 缺失/无效依赖向上传播
	var changed_flag := true
	while changed_flag:
		changed_flag = false
		for id in plugins.keys():
			var r: Dictionary = plugins[id]
			if not bool(r["valid"]):
				continue
			for dep in r["dependencies"]:
				if not plugins.has(dep):
					r["valid"] = false
					r["errors"].append("缺少依赖: " + String(dep))
					changed_flag = true
					break
				if not bool(plugins[dep]["valid"]):
					r["valid"] = false
					r["errors"].append("依赖无效: " + String(dep))
					changed_flag = true
					break
	# 拓扑排序 + 循环检测
	load_order.clear()
	var visiting := {}
	var visited := {}
	var ids: Array = plugins.keys()
	ids.sort()
	for id in ids:
		_topo_visit(String(id), visiting, visited)
	# 只保留依赖已就绪的有效插件（保持依赖在前）
	var final_order: Array = []
	for id in load_order:
		var r2: Dictionary = plugins[id]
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
	if visited.has(id):
		return
	if not plugins.has(id):
		return
	if visiting.has(id):
		var rc: Dictionary = plugins[id]
		rc["valid"] = false
		if not ("存在循环依赖" in rc["errors"]):
			rc["errors"].append("存在循环依赖")
		return
	var r0: Dictionary = plugins[id]
	if not bool(r0["valid"]):
		visited[id] = true
		return
	visiting[id] = true
	for dep in r0["dependencies"]:
		if plugins.has(dep):
			_topo_visit(String(dep), visiting, visited)
	visiting.erase(id)
	visited[id] = true
	load_order.append(id)

func activate_all() -> void:
	for id in plugins.keys():
		var r: Dictionary = plugins[id]
		r["instance"] = null
		r["enabled"] = false
	for id in load_order:
		if bool(plugins[id]["valid"]):
			plugins[id]["enabled"] = bool(state[id]) if state.has(id) else bool(plugins[id]["default_enabled"])
	for id in load_order:
		if bool(plugins[id]["enabled"]):
			for dep in plugins[id]["dependencies"]:
				plugins[dep]["enabled"] = true
	for id in load_order:
		if bool(plugins[id]["enabled"]):
			_start_plugin(String(id))
	changed.emit()

func _start_plugin(id: String) -> bool:
	if not plugins.has(id):
		return false
	var r: Dictionary = plugins[id]
	if r["instance"] != null:
		return true
	var scr = load(r["entry_path"])
	if scr == null or not (scr is GDScript):
		r["valid"] = false
		r["errors"].append("无法加载入口脚本")
		r["enabled"] = false
		return false
	var inst = scr.new()
	if not (inst is JHPlugin):
		r["valid"] = false
		r["errors"].append("入口脚本必须 extends JHPlugin")
		r["enabled"] = false
		return false
	var plugin: JHPlugin = inst
	plugin.plugin_id = id
	plugin.manifest = r["manifest"]
	plugin.api = api
	r["instance"] = plugin
	if api != null:
		api.current_plugin_id = id
		api.current_manifest = r["manifest"]
		api.current_instance = plugin
	plugin.on_load()
	plugin.on_enable()
	if api != null:
		api.current_plugin_id = ""
		api.current_manifest = {}
		api.current_instance = null
	r["enabled"] = true
	return true

func _stop_plugin(id: String) -> void:
	if not plugins.has(id):
		return
	var r: Dictionary = plugins[id]
	var inst = r["instance"]
	if inst != null:
		if api != null:
			api.current_plugin_id = id
			api.current_manifest = r["manifest"]
			api.current_instance = inst
		(inst as JHPlugin).on_disable()
		if api != null:
			api.release_owned(id)
		(inst as JHPlugin).on_unload()
		if api != null:
			api.current_plugin_id = ""
			api.current_manifest = {}
			api.current_instance = null
		r["instance"] = null
	r["enabled"] = false

func _collect_deps(id: String) -> Array:
	var out: Array = []
	var queue: Array = []
	var seen := {}
	for dep in plugins[id]["dependencies"]:
		queue.append(String(dep))
	while not queue.is_empty():
		var d := String(queue.pop_front())
		if seen.has(d) or d == id or not plugins.has(d):
			continue
		seen[d] = true
		out.append(d)
		for dd in plugins[d]["dependencies"]:
			queue.append(String(dd))
	var ordered: Array = []
	for pid in load_order:
		if out.has(pid):
			ordered.append(pid)
	return ordered

func set_enabled(id: String, want: bool) -> bool:
	if not plugins.has(id):
		return false
	var r: Dictionary = plugins[id]
	if want:
		if not bool(r["valid"]):
			return false
		for dep in _collect_deps(id):
			if not plugins.has(dep) or not bool(plugins[dep]["valid"]):
				return false
			if plugins[dep]["instance"] == null:
				if not _start_plugin(String(dep)):
					return false
		if r["instance"] == null:
			if not _start_plugin(id):
				return false
	else:
		var to_disable: Array = [id]
		var grew := true
		while grew:
			grew = false
			for other_id in plugins.keys():
				if to_disable.has(other_id):
					continue
				var od: Dictionary = plugins[other_id]
				for dep in od["dependencies"]:
					if to_disable.has(dep):
						to_disable.append(String(other_id))
						grew = true
						break
		for i in range(load_order.size() - 1, -1, -1):
			var pid := String(load_order[i])
			if to_disable.has(pid) and (plugins[pid]["instance"] != null or bool(plugins[pid]["enabled"])):
				_stop_plugin(pid)
	_save_state()
	changed.emit()
	return true

## 只登记启用状态并写盘，不启停任何插件：关闭插件管理器后不立刻联动，
## 下次启动时 apply_saved_state() 一次性生效，避免运行时卡顿。
func stage_enabled(id: String, want: bool) -> bool:
	if not plugins.has(id):
		return false
	if want and not bool(plugins[id]["valid"]):
		return false
	var targets: Array = [id]
	if not want:
		var grew := true
		while grew:
			grew = false
			for other_id in plugins.keys():
				if targets.has(other_id):
					continue
				for dep in plugins[other_id]["dependencies"]:
					if targets.has(dep):
						targets.append(String(other_id))
						grew = true
						break
	for pid in targets:
		if plugins.has(pid):
			plugins[pid]["enabled"] = want
	_save_state()
	return true


func reload() -> void:
	scan()
	resolve()
	activate_all()

func get_plugin_list() -> Array:
	var out: Array = []
	var seen := {}
	for id in load_order:
		var r: Dictionary = plugins[id]
		out.append(_public_record(id, r))
		seen[id] = true
	var rest: Array = []
	for id in plugins.keys():
		if not seen.has(id):
			rest.append(String(id))
	rest.sort()
	for id in rest:
		out.append(_public_record(id, plugins[id]))
	return out

func _public_record(id: String, r: Dictionary) -> Dictionary:
	var manifest: Dictionary = r["manifest"] if r["manifest"] is Dictionary else {}
	return {
		"id": id, "name": String(r["name"]), "version": String(r["version"]),
		"description": String(r["description"]), "author": String(r["author"]),
		"dependencies": (r["dependencies"] as Array).duplicate(), "enabled": bool(r["enabled"]),
		"valid": bool(r["valid"]), "errors": (r["errors"] as Array).duplicate(),
		"default_enabled": bool(r["default_enabled"]), "dir": String(r["dir"]),
		"source": "用户安装" if String(r["dir"]).begins_with("user://") else "项目内置",
		"entry": String(manifest.get("entry", "plugin.gd")),
		"thumbnail": String(manifest.get("thumbnail", "")),
		"preview_prop": String(manifest.get("preview_prop", "")),
		"model_attributes": PluginAPI.model_attributes(manifest),
		"category": String(manifest.get("category", "")),
		"tags": (manifest.get("tags", []) as Array).duplicate() if manifest.get("tags", []) is Array else [],
		"surface_group": String(manifest.get("surface_group", "")),
		"pbr_level": manifest.get("pbr_level", null),
		"normal_profile": String(manifest.get("normal_profile", "")),
	}

func get_preview_prop_ids(plugin_id: String) -> Array:
	var out: Array = []
	if api == null or api.scenery == null:
		return out
	var catalog: Dictionary = api.scenery.catalog
	for prop_id in catalog.keys():
		var def: Dictionary = catalog[prop_id]
		if String(def.get("plugin_id", "")) == plugin_id and def.get("builder", null) is Callable:
			out.append(String(prop_id))
	out.sort()
	return out


func get_preview_prop_def(plugin_id: String, preferred: String = "") -> Dictionary:
	if api == null or api.scenery == null:
		return {}
	var catalog: Dictionary = api.scenery.catalog
	if preferred != "" and catalog.has(preferred):
		var preferred_def: Dictionary = catalog[preferred]
		if String(preferred_def.get("plugin_id", "")) == plugin_id:
			return preferred_def.duplicate(false)
	for prop_id in get_preview_prop_ids(plugin_id):
		if catalog.has(prop_id):
			return (catalog[prop_id] as Dictionary).duplicate(false)
	return {}


func enabled_count() -> int:
	var n := 0
	for id in plugins.keys():
		if bool(plugins[id]["enabled"]):
			n += 1
	return n

func valid_count() -> int:
	var n := 0
	for id in plugins.keys():
		if bool(plugins[id]["valid"]):
			n += 1
	return n

func _load_state() -> void:
	state.clear()
	if not FileAccess.file_exists(state_path):
		return
	var f := FileAccess.open(state_path, FileAccess.READ)
	if f == null:
		return
	var j := JSON.new()
	if j.parse(f.get_as_text()) != OK or not (j.data is Dictionary):
		return
	var parsed: Dictionary = j.data
	if parsed.has("enabled") and parsed["enabled"] is Dictionary:
		for k in parsed["enabled"].keys():
			state[String(k)] = bool(parsed["enabled"][k])

func _save_state() -> void:
	if not save_enabled:
		return
	var enabled := {}
	for id in plugins.keys():
		enabled[String(id)] = bool(plugins[id]["enabled"])
	var f := FileAccess.open(state_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"enabled": enabled}, "\t"))
		f.close()

