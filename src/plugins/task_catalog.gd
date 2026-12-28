extends RefCounted
## 内容插件的 task 字段可以是任务字典，或相对于插件根目录的 JSON 文件名。
static func enabled(manager: PluginManager) -> Dictionary:
	var result := {}
	if manager == null:
		return result
	for id in manager.load_order:
		var rec: Dictionary = manager.plugins[id]
		if not rec.enabled or not rec.valid or rec.instance == null:
			continue
		var data: Variant = rec.manifest.get("task")
		if data is String:
			var file := String(data).replace("\\", "/")
			if file.is_absolute_path() or ".." in file.split("/") or file.get_extension() != "json":
				continue
			var path := String(rec.dir).path_join(file)
			if not FileAccess.file_exists(path):
				continue
			data = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not data is Dictionary or not data.has("name"):
			continue
		var fields: Dictionary = data.duplicate(true)
		for key in ["fleet", "checkpoints", "timetable", "objectives"]:
			if not fields.get(key) is Array:
				fields[key] = []
		for key in ["rules", "score_weights", "grades"]:
			if not fields.get(key) is Dictionary:
				fields[key] = {}
		var doc := JHRailTaskDoc.from_dict(fields)
		# 稀疏的插件文档不能带入编辑器的示例列车、目标或车站。
		doc.task_id = String(data.get("task_id", id))
		doc.route_id = String(data.get("route_id", ""))
		doc.briefing = String(data.get("briefing", rec.get("description", "")))
		doc.prestart_hint = String(data.get("prestart_hint", ""))
		doc.start_sec = float(data.get("start_sec", 0))
		doc.unlimited = bool(data.get("unlimited", not data.has("end_sec")))
		for field in ["fleet", "checkpoints", "timetable", "objectives"]:
			var rows: Array = []
			if data.get(field) is Array:
				for row in data[field]:
					if row is Dictionary:
						rows.append(row.duplicate(true))
			doc.set(field, rows)
		if doc.task_id.is_valid_filename() and JHRailTaskDoc.has_saved(doc.task_id):
			var edited := JHRailTaskDoc.load_saved(doc.task_id)
			if edited != null and edited.task_id == doc.task_id:
				doc = edited
		var player := doc.player_train()
		if doc.task_id == "morning_first" and player.get("code") == "K559":
			player.code = Consist.DEFAULT_TRAIN_NUMBER
		result[id] = doc
	return result
