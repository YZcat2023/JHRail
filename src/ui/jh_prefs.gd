class_name JHRailPrefs
extends RefCounted
## 轻量 UI 偏好持久化：线路、主题基调、触屏面板、景物密度与视角。

const PATH := "user://ui_preferences.json"

static func load_data() -> Dictionary:
	if not FileAccess.file_exists(PATH):
		return {}
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return (parsed as Dictionary).duplicate(true) if parsed is Dictionary else {}

static func save_patch(patch: Dictionary) -> void:
	var data := load_data()
	for key in patch.keys():
		data[key] = patch[key]
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()
