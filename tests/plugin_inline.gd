extends SceneTree
## Run with --resolution 640x360 --script res://tests/plugin_inline.gd
## No writes to the plugin directory, no credentials or network needed.
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(value: bool, description: String) -> void:
	print("PASS " if value else "FAIL ", description)
	if not value:
		failures += 1


func _run() -> void:
	root.size = Vector2i(640, 360)
	root.content_scale_size = Vector2i.ZERO
	var surface := ColorRect.new()
	surface.color = Color("#89aabb")
	surface.size = Vector2(640, 360)
	root.add_child(surface)
	var confirm := JHRailAppModal.open(surface, "返回线路列表")
	confirm.add_text("是否保存「DEFAULT」？")
	confirm.add_buttons([{"text":"继续编辑"}, {"text":"不保存"}, {"text":"保存", "primary":true}])
	for i in 4:
		await process_frame
	check(confirm.mouse_filter == Control.MOUSE_FILTER_STOP, "modal blocks click-through")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		check(image.get_pixel(8, 8).to_html() == surface.color.to_html(), "outside color unchanged")
		check(image.get_pixel(220, 140).get_luminance() < 0.2, "dark card")
	confirm.close()
	var editor := JHRailPluginEditorDialog.new()
	surface.add_child(editor)
	var records := []
	editor.submitted.connect(func(data): records.append(data))
	editor.setup_create()
	editor.open_inline()
	editor.name_edit.text = "新插件"
	editor.ok_button.pressed.emit()
	check(records.size() == 1 and records[0].glb_path == "", "create without GLB")
	editor.setup_edit({"id":"07abcd1234", "name":"原插件", "category":"工具"})
	editor.name_edit.text = "改名"
	editor.category_option._choose(1)
	editor.ok_button.pressed.emit()
	check(records.size() == 2 and records[1].id == "07abcd1234" and not records[1].has("tags"), "keep ID and existing tags")
	var mesh := BoxMesh.new()
	mesh.size = Vector3(3, 4, 22)
	editor.model_preview.set_mesh(mesh)
	editor.scale_edit.text_changed.emit("2")
	check(editor.model_size.text.contains("44.000 m"), "scaled Z extent")
	for i in 4:
		await process_frame
	check(editor.card.get_rect().end.y <= surface.size.y, "footer fits in the editor")
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.relative = Vector2(12, 8)
	var before := editor.model_preview.camera.position
	editor.model_preview._gui_input(motion)
	check(before != editor.model_preview.camera.position, "drag rotates GLB view")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	editor.model_preview._gui_input(wheel)
	check(editor.model_preview.zoom < 1, "wheel zoom")
	editor._on_cancel()
	check(not editor.visible and not JHRailAppModal.any_open(), "no modal left")
	surface.queue_free()
	await process_frame
	print("plugin_inline failures=", failures)
	quit(failures)
