class_name JHRailJhrPackage
extends RefCounted
## .JHR 插件包 = ZIP 容器。
## 约定内容：
##   plugin.json                   清单（id/name/version/api_version/entry/...）
##   plugin.gd                     入口脚本（extends JHPlugin）
##   models/*.glb                  可选，运行时用 GLTFDocument 读取
##   textures/*.png|jpg            可选贴图
##   cover.png|thumbnail.png       可选封面
## 打包时跳过编辑器产物（.import / .godot / __pycache__）。

const EXTENSION := ".jhr"
const EXT_DOTLESS := "jhr"
const MANIFEST_NAME := "plugin.json"
const SKIP_SUFFIXES := [".import"]
const SKIP_DIRS := [".godot", ".import", "__pycache__", ".git"]

static func normalize_path(path: String) -> String:
	var p := path.strip_edges()
	if p.is_empty():
		return p
	if p.get_extension().to_lower() != EXT_DOTLESS:
		p += EXTENSION
	return p


static func is_package(path: String) -> bool:
	return path.get_extension().to_lower() == EXT_DOTLESS


static func absolutize(path: String) -> String:
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	return path


## 读取包内清单，不解包；失败返回空字典。
static func read_manifest(package_path: String) -> Dictionary:
	var abs_path := absolutize(package_path)
	if not FileAccess.file_exists(abs_path):
		return {}
	var reader := ZIPReader.new()
	if reader.open(abs_path) != OK:
		return {}
	var entry := _find_manifest_entry(reader.get_files())
	if entry.is_empty():
		reader.close()
		return {}
	var bytes := reader.read_file(entry)
	reader.close()
	if bytes.is_empty():
		return {}
	var parsed = JSON.parse_string(bytes.get_string_from_utf8())
	if not (parsed is Dictionary):
		return {}
	return parsed


static func _find_manifest_entry(files: PackedStringArray) -> String:
	for f in files:
		var n := String(f).replace("\\", "/")
		if n == MANIFEST_NAME:
			return String(f)
	var best := ""
	for f in files:
		var n := String(f).replace("\\", "/")
		if n.ends_with("/" + MANIFEST_NAME):
			# 取层级最浅的那个（包内常见 plugin.json 位于根或单个子目录）
			if best.is_empty() or n.count("/") < best.count("/"):
				best = n
	return best


## 列出包内所有 plugin.json（一个包里可以装多个插件），返回
## [{"prefix": "sub/dir/", "manifest": Dictionary}, ...]；prefix 为空表示在包根。
static func list_manifests(package_path: String) -> Array:
	var out: Array = []
	var abs_path := absolutize(package_path)
	if not FileAccess.file_exists(abs_path):
		return out
	var reader := ZIPReader.new()
	if reader.open(abs_path) != OK:
		return out
	for f in reader.get_files():
		var n := String(f).replace("\\", "/")
		if not n.ends_with(MANIFEST_NAME):
			continue
		if n.get_file() != MANIFEST_NAME:
			continue
		var bytes := reader.read_file(String(f))
		if bytes.is_empty():
			continue
		var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
		if not parsed is Dictionary:
			continue
		var prefix := n.substr(0, n.length() - MANIFEST_NAME.length())
		out.append({"prefix": prefix, "manifest": parsed})
	reader.close()
	out.sort_custom(func(a, b): return String(a["prefix"]).length() < String(b["prefix"]).length())
	return out


## 只解包某个子树（prefix 形如 "sub/"），prefix 会从目标路径里剥掉。
## exclude_prefixes 里的兄弟子树一律跳过，避免一个包里的多个插件互相吞文件。
static func unpack_subtree(package_path: String, prefix: String, dest_dir: String, exclude_prefixes: PackedStringArray = PackedStringArray()) -> Dictionary:
	var abs_path := absolutize(package_path)
	if not FileAccess.file_exists(abs_path):
		return {"ok": false, "files": 0, "error": "文件不存在：" + abs_path}
	var reader := ZIPReader.new()
	if reader.open(abs_path) != OK:
		return {"ok": false, "files": 0, "error": "无法打开 .JHR（不是合法 ZIP？）"}
	var written := 0
	var failed := ""
	for f in reader.get_files():
		var name := String(f).replace("\\", "/")
		if name.ends_with("/"):
			continue
		if not name.begins_with(prefix):
			continue
		var rel := name.substr(prefix.length()).trim_prefix("/")
		if rel.is_empty():
			continue
		if _skip_rel(rel):
			continue
		var excluded := false
		for ep in exclude_prefixes:
			if name.begins_with(String(ep)):
				excluded = true
				break
		if excluded:
			continue
		var target := dest_dir.path_join(rel)
		var parent := target.get_base_dir()
		if parent != "":
			DirAccess.make_dir_recursive_absolute(parent)
		var data := reader.read_file(String(f))
		var out := FileAccess.open(target, FileAccess.WRITE)
		if out == null:
			failed = "写入失败：" + target
			break
		out.store_buffer(data)
		out.close()
		written += 1
	reader.close()
	if failed != "":
		return {"ok": false, "files": written, "error": failed}
	if written == 0:
		return {"ok": false, "files": 0, "error": "包内没有任何文件"}
	return {"ok": true, "files": written, "error": ""}


## 递归真删目录（卸载用；不做暂存）。
static func purge_dir(abs_path: String) -> Error:
	if not DirAccess.dir_exists_absolute(abs_path):
		return OK
	var da := DirAccess.open(abs_path)
	if da == null:
		return ERR_CANT_OPEN
	for f in da.get_files():
		DirAccess.remove_absolute(abs_path.path_join(f))
	for d in da.get_directories():
		purge_dir(abs_path.path_join(d))
	return DirAccess.remove_absolute(abs_path)


static func _skip_rel(rel: String) -> bool:
	for part in rel.split("/"):
		if part in SKIP_DIRS:
			return true
	for suf in SKIP_SUFFIXES:
		if rel.ends_with(suf):
			return true
	return false


## 解包到目标目录（绝对路径）。返回 {"ok": bool, "files": int, "error": String}
static func unpack(package_path: String, dest_dir: String) -> Dictionary:
	var abs_path := absolutize(package_path)
	if not FileAccess.file_exists(abs_path):
		return {"ok": false, "files": 0, "error": "文件不存在：" + abs_path}
	var reader := ZIPReader.new()
	if reader.open(abs_path) != OK:
		return {"ok": false, "files": 0, "error": "无法打开 .JHR（不是合法 ZIP？）"}
	var files := reader.get_files()
	var prefix := _common_prefix(files)
	var written := 0
	var failed := ""
	for f in files:
		var name := String(f).replace("\\", "/")
		if name.ends_with("/"):
			continue
		var rel := name
		if prefix != "" and rel.begins_with(prefix):
			rel = rel.substr(prefix.length())
		rel = rel.trim_prefix("/")
		if rel.is_empty():
			continue
		var target := dest_dir.path_join(rel)
		var parent := target.get_base_dir()
		if parent != "":
			DirAccess.make_dir_recursive_absolute(parent)
		var data := reader.read_file(String(f))
		var out := FileAccess.open(target, FileAccess.WRITE)
		if out == null:
			failed = "写入失败：" + target
			break
		out.store_buffer(data)
		out.close()
		written += 1
	reader.close()
	if failed != "":
		return {"ok": false, "files": written, "error": failed}
	if written == 0:
		return {"ok": false, "files": 0, "error": "包内没有任何文件"}
	return {"ok": true, "files": written, "error": ""}


static func _common_prefix(files: PackedStringArray) -> String:
	var prefix := ""
	for f in files:
		var n := String(f).replace("\\", "/")
		var slash := n.find("/")
		if slash <= 0:
			return ""
		var head := n.substr(0, slash + 1)
		if prefix.is_empty():
			prefix = head
		elif prefix != head:
			return ""
	return prefix


## 把插件目录打包成 .JHR。返回 {"ok": bool, "files": int, "error": String}
static func pack_dir(dir_path: String, package_path: String) -> Dictionary:
	var src_abs := absolutize(dir_path)
	if not DirAccess.dir_exists_absolute(src_abs):
		return {"ok": false, "files": 0, "error": "目录不存在：" + src_abs}
	var dst_abs := absolutize(normalize_path(package_path))
	if dst_abs.get_base_dir() != "":
		DirAccess.make_dir_recursive_absolute(dst_abs.get_base_dir())
	var packer := ZIPPacker.new()
	if packer.open(dst_abs) != OK:
		return {"ok": false, "files": 0, "error": "无法写入：" + dst_abs}
	var written := _pack_walk(packer, src_abs, "")
	packer.close()
	if written <= 0:
		return {"ok": false, "files": 0, "error": "目录里没有可打包的文件"}
	return {"ok": true, "files": written, "error": ""}


static func _pack_walk(packer: ZIPPacker, base_abs: String, rel_prefix: String) -> int:
	var da := DirAccess.open(base_abs)
	if da == null:
		return 0
	var count := 0
	da.list_dir_begin()
	var item := da.get_next()
	while item != "":
		if item != "." and item != "..":
			var is_dir := da.current_is_dir()
			var child_abs := base_abs.path_join(item)
			var child_rel := item if rel_prefix.is_empty() else rel_prefix + "/" + item
			if is_dir:
				if not (item in SKIP_DIRS):
					count += _pack_walk(packer, child_abs, child_rel)
			else:
				var skip := false
				for suffix in SKIP_SUFFIXES:
					if item.ends_with(String(suffix)):
						skip = true
						break
				if not skip:
					var bytes := FileAccess.get_file_as_bytes(child_abs)
					if not bytes.is_empty() or item.get_extension().to_lower() == "json":
						if packer.start_file(child_rel) == OK:
							packer.write_file(bytes)
							packer.close_file()
							count += 1
		item = da.get_next()
	da.list_dir_end()
	return count
