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

## ---------------- 插件身份（ID）----------------
## ID 固定 10 位 = 2 位类别码 + 8 位身份码。
## 身份码 = sha256(本机设备码 + 插件名) 前 8 位，由作者机在新建/打包时算一次写入清单，之后冻结；
## 安装方只读不算（否则每个用户都会算出自己的目录）。
## 类别码让 ID 一眼可分：01 车 02 景物 03 树木 04 信号 05 界面 06 音频 07 工具 09 其他。
const ID_LENGTH := 10
const CATEGORY_CODES := {
	"01": "车辆", "02": "景物", "03": "树木", "04": "信号",
	"05": "界面", "06": "音频", "07": "工具", "09": "其他",
}
const CATEGORY_CODES_TO_LIBRARY := {
	"01": "车辆与编组", "02": "建筑与城市", "03": "植被与树林", "04": "信号与闭塞",
	"05": "界面与风格", "06": "音频", "07": "工具", "09": "其他",
}
const LIBRARY_TO_CATEGORY_CODES := {
	"车辆与编组": "01", "建筑与城市": "02", "景物与设施": "02", "植被与树林": "03",
	"信号与闭塞": "04", "界面与风格": "05", "音频": "06", "工具": "07", "其他": "09",
}


## 插件库分类名 -> 2 位类别码（未知归 09 其他）。
static func category_code_for(library_category: String) -> String:
	return String(LIBRARY_TO_CATEGORY_CODES.get(library_category.strip_edges(), "09"))


## 类别码 -> 短标签（车辆/景物/树木…）。
static func category_label_of_id(plugin_id: String) -> String:
	if plugin_id.length() < 2:
		return ""
	return String(CATEGORY_CODES.get(plugin_id.substr(0, 2), ""))


## 类别码 -> 插件库分类名（列表分组用）。
static func library_category_of_id(plugin_id: String) -> String:
	if plugin_id.length() < 2:
		return ""
	return String(CATEGORY_CODES_TO_LIBRARY.get(plugin_id.substr(0, 2), ""))


## 生成插件身份：2 位类别码 + 8 位身份码。
static func compute_plugin_id(library_category: String, plugin_name: String) -> String:
	var code := category_code_for(library_category)
	var seed_text := OS.get_unique_id() + "|" + plugin_name.strip_edges().to_lower()
	return code + seed_text.sha256_text().substr(0, ID_LENGTH - 2)


## 是否新格式身份 ID（老插件的手写 id 会返回 false）。
static func is_identity_id(plugin_id: String) -> bool:
	var pid := plugin_id.strip_edges()
	if pid.length() != ID_LENGTH:
		return false
	if not CATEGORY_CODES.has(pid.substr(0, 2)):
		return false
	for ch in pid.substr(2):
		var c := String(ch)
		if not ((c >= "0" and c <= "9") or (c >= "a" and c <= "f")):
			return false
	return true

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
