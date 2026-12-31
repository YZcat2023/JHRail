@tool
extends EditorPlugin

const BASE := "res://addons/treegen/"
const MENU := "TreeGen · 离线生成树木"
var importer := preload("import.gd").new()
var dialog := ConfirmationDialog.new()
var species := OptionButton.new()
var fields: Array[SpinBox] = []
var status := Label.new()
var worker := Thread.new()

func _enter_tree():
	add_import_plugin(importer)
	add_tool_menu_item(MENU, func(): dialog.popup_centered())
	add_child(dialog)
	dialog.title = MENU
	dialog.get_ok_button().text = "生成并保存"
	dialog.dialog_hide_on_ok = false
	var panel := VBoxContainer.new()
	panel.custom_minimum_size.x = 380
	dialog.add_child(panel)
	var search := LineEdit.new()
	search.placeholder_text = "输入英文树种名筛选"
	panel.add_child(search)
	panel.add_child(species)
	var names := FileAccess.get_file_as_string(BASE+"species.txt").split("\n",false)
	var filter := func(query: String):
		species.clear()
		for item in names:
			if item.findn(query) >= 0 or query.is_empty():
				species.add_item(item.strip_edges())
	search.text_changed.connect(filter)
	filter.call("")
	for spec in [["随机种子",1,999999,1,413],["树高 (m)",1,60,0.1,9.3],["树干半径 (m)",0.01,2,0.01,0.33]]:
		var box := SpinBox.new()
		box.prefix = spec[0]
		box.min_value = spec[1]
		box.max_value = spec[2]
		box.step = spec[3]
		box.value = spec[4]
		fields.append(box)
		panel.add_child(box)
	panel.add_child(status)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.text = "保存到 res://assets/treegen/，含三级 LOD"
	dialog.confirmed.connect(_generate)

func _generate():
	if species.selected < 0 or worker.is_started():
		return
	var path := "res://assets/treegen/Tree_%d_%d.treegen" % [fields[0].value,Time.get_unix_time_from_system()]
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir())) != OK:
		status.text = "无法创建输出目录"
		return
	var args := PackedStringArray([ProjectSettings.globalize_path(BASE+"core.cjs"),ProjectSettings.globalize_path(path),species.get_item_text(species.selected)])
	for box in fields:
		args.append(str(box.value))
	status.text = "正在生成 " + args[2]
	dialog.get_ok_button().disabled = true
	if worker.start(_run.bind(args)) != OK:
		status.text = "无法启动生成线程"
	else:
		while worker.is_alive():
			await get_tree().process_frame
		var error: String = worker.wait_to_finish()
		if error.is_empty():
			var fs := EditorInterface.get_resource_filesystem()
			while fs.is_scanning():
				await get_tree().process_frame
			fs.scan()
			for attempt in 200:
				await get_tree().create_timer(0.1).timeout
				if not fs.is_scanning() and FileAccess.file_exists(path+".import"):
					break
			if ResourceLoader.exists(path,"PackedScene"):
				status.text = "已保存 " + path
				dialog.hide()
				var scene_path := path.get_basename()+".tscn"
				var wrapper := Node3D.new()
				wrapper.name = "TreePreview"
				var instance := (load(path) as PackedScene).instantiate()
				wrapper.add_child(instance)
				instance.owner = wrapper
				var packed := PackedScene.new()
				if packed.pack(wrapper) == OK and ResourceSaver.save(packed,scene_path) == OK:
					fs.update_file(scene_path)
					EditorInterface.open_scene_from_path(scene_path)
				else:
					push_error("无法保存 " + scene_path)
				wrapper.free()
			else:
				status.text = "已生成，等待导入 " + path
		else:
			status.text = error
	dialog.get_ok_button().disabled = false

func _run(args: PackedStringArray) -> String:
	var output := []
	var code := OS.execute("node",args,output,true)
	return "" if code == 0 else "生成失败，请检查 Node.js (%s) " % code + "".join(output).right(300)

func _exit_tree():
	if worker.is_started():
		worker.wait_to_finish()
	remove_tool_menu_item(MENU)
	remove_import_plugin(importer)
	dialog.queue_free()
