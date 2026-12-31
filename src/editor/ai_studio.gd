extends JHRailHomeWidgets.GlassPanel

const API = preload("res://src/editor/ai_provider.gd")
const Program = preload("res://src/editor/ai_program.gd")
const GUIDE := """只返回布景指令 JSON，不加 Markdown。格式 {"place":[{"id":"目录ID","s":100,"side":10,"yaw":0}],"env":{"weather":0}}。
place 和 env 可省略其一。最多64个单点景物，s 为线路起点起算米数，side 为右正左负横距，绝对值4到200米，yaw为世界朝向角度±360。天气0晴1多云2阴3雨4雷雨5雷暴6雪7雾。只设置用户要求的字段。无法完成返回 {}。"""
var editor
var task := false
var prompt := LineEdit.new()
var attach := CheckBox.new()
var output := TextEdit.new()
var send := Button.new()
var apply := Button.new()
var undo := Button.new()
var save_route := Button.new()
var pending := {}
var previous := {}
var http: HTTPRequest
var generation := 0
var dirty_route
var dragging := false

var upload := Button.new()
var remove_file := Button.new()
var filename := Label.new()
var attachment := {}

static func install(host, actions: Control, toolbar := false) -> void:
	var button := JHRailEditorKit.GlassIconButton.new()
	button.name = "AIButton"
	button.configure("✦ AI 助手" if toolbar else "AI","",96 if toolbar else 42,36 if toolbar else 42,JHRailEditorKit.LOOK_BTN_PRIMARY,host.fonts,14 if toolbar else 16)
	button.tooltip_text = "打开 / 关闭布景助手"
	button.custom_minimum_size = Vector2(96,36) if toolbar else Vector2(42,42)
	actions.add_child(button)
	button.pressed.connect(func():
		var panel = host.root.get_node_or_null("AIStudio")
		if panel == null:
			panel = load("res://src/editor/ai_studio.gd").new()
			panel.name = "AIStudio"
			host.root.add_child(panel)
			panel.setup(host)
		else:
			panel.visible = not panel.visible
			if panel.visible: panel.move_to_front()
	)

func setup(host) -> void:
	editor = host
	task = editor.doc is JHRailTaskDoc
	z_index = 80
	apply_look(JHRailEditorKit.LOOK_PANEL)
	set_margins(14,12)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	var title := Label.new()
	title.text = "✦  AI 布景    ·    拖动标题移动"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	title.gui_input.connect(_drag)
	header.add_child(title)
	var close := Button.new()
	close.text = "关闭"
	close.pressed.connect(hide)
	header.add_child(close)
	prompt.placeholder_text = "例：在 100–180 米右侧每隔 10 米放一棵树"
	prompt.max_length = 2000
	box.add_child(prompt)
	var files := HBoxContainer.new()
	box.add_child(files)
	attach.text = "附上截图"
	attach.tooltip_text = "仅本次发送当前 3D 场景，不含界面"
	upload.text = "上传文件"
	upload.pressed.connect(_choose_file)
	filename.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filename.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	remove_file.text = "移除"
	remove_file.hide()
	remove_file.pressed.connect(_clear_file)
	for item in [attach,upload,filename,remove_file]:
		files.add_child(item)
	output.editable = false
	output.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	output.size_flags_vertical = Control.SIZE_EXPAND_FILL
	output.custom_minimum_size.y = 68
	box.add_child(output)
	output.text = "先在设置中配置 AI 提供商并选择模型。" if API.model == "" else "将向 %s 发送指令、景物目录、线路长度和相机位置。" % API.model
	var note := Label.new()
	note.text = "景物影响共享线路，需单独保存；天气仅改任务。" if task else "指令确认后写入当前线路，退出编辑时自动保存。"
	note.add_theme_font_size_override("font_size",13)
	box.add_child(note)
	var row := HBoxContainer.new()
	box.add_child(row)
	for b in [send, apply, undo, save_route]:
		row.add_child(b)
	send.text = "生成方案"
	send.pressed.connect(_send)
	apply.text = "执行"
	apply.disabled = true
	apply.pressed.connect(_apply)
	undo.text = "撤销"
	undo.disabled = true
	undo.pressed.connect(_undo)
	save_route.visible = task
	save_route.text = "保存共享线路"
	save_route.disabled = true
	save_route.pressed.connect(_save)
	prompt.text_changed.connect(func(_v): _discard())
	visibility_changed.connect(_visibility)
	editor.closed.connect(queue_free)
	size = Vector2(410,300).min(editor.root.size)
	position = (editor.root.size-size-Vector2(12,12)).max(Vector2.ZERO)

func _choose_file() -> void:
	var picker := FileDialog.new()
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.use_native_dialog = true
	picker.filters = PackedStringArray(["*.png,*.jpg,*.jpeg,*.webp ; 图片","*.txt,*.md,*.json,*.csv ; 文本"])
	add_child(picker)
	picker.file_selected.connect(_select_file)
	picker.file_selected.connect(func(_path): picker.queue_free())
	picker.canceled.connect(picker.queue_free)
	picker.popup_centered_ratio(0.8)

func _clear_file() -> void:
	attachment = {}
	filename.text = ""
	filename.tooltip_text = ""
	remove_file.hide()
	_discard()

func _select_file(path: String) -> void:
	if not is_visible_in_tree() or send.disabled: return
	_clear_file()
	var file := FileAccess.open(path,FileAccess.READ)
	var ext := path.get_extension().to_lower()
	var images := {"png":"png","jpg":"jpeg","jpeg":"jpeg","webp":"webp"}
	var limit := 8388608 if images.has(ext) else 65536
	if file == null or file.get_length() == 0 or file.get_length() > limit:
		output.text = "文件不可读或大小不符。图片限 8 MB，文本限 64 KB。"
		return
	if images.has(ext):
		var data := Marshalls.raw_to_base64(file.get_buffer(file.get_length()))
		attachment = {"type":"image_url","image_url":{"url":"data:image/%s;base64,%s" % [images[ext],data]}}
	elif ext in ["txt","md","json","csv"]:
		attachment = {"type":"text","text":"参考文件 %s\n%s" % [path.get_file(),file.get_as_text()]}
	else:
		output.text = "请选择 PNG、JPEG、WebP 或文本文件。"
		return
	filename.text = path.get_file()
	filename.tooltip_text = filename.text
	remove_file.show()
	output.text = "文件将在本次生成时发送给所选模型。"

func _drag(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = event.pressed
	if event is InputEventMouseMotion and dragging:
		position = (position+event.relative).clamp(Vector2.ZERO,(editor.root.size-size).max(Vector2.ZERO))

func _discard() -> void:
	pending.clear()
	apply.disabled = true

func _visibility() -> void:
	if is_visible_in_tree(): return
	generation += 1
	_clear_file()
	_discard()
	attach.button_pressed = false
	if is_instance_valid(http):
		http.cancel_request()
		http.queue_free()
	_finish("已关闭，未执行的方案已取消。")

func _finish(message: String) -> void:
	output.text = message
	send.disabled = false
	prompt.editable = true
	attach.disabled = false
	upload.disabled = false
	remove_file.disabled = false
	undo.disabled = previous.is_empty()
	save_route.disabled = dirty_route == null

# Render only World3D, never the desktop or the UI canvas.
func _shot(camera: Camera3D) -> String:
	if camera == null or camera.projection != Camera3D.PROJECTION_PERSPECTIVE or absf(camera.global_basis.z.y) > 0.8:
		return ""
	var view := SubViewport.new()
	view.size = Vector2i(640,360)
	view.world_3d = camera.get_world_3d()
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(view)
	var lens := Camera3D.new()
	view.add_child(lens)
	lens.global_transform = camera.global_transform
	lens.set_perspective(camera.fov,camera.near,camera.far)
	lens.cull_mask = camera.cull_mask
	lens.environment = camera.environment
	lens.attributes = camera.attributes
	await RenderingServer.frame_post_draw
	var img := view.get_texture().get_image()
	view.queue_free()
	if img == null or img.is_empty(): return ""
	return "data:image/jpeg;base64," + Marshalls.raw_to_base64(img.save_jpg_to_buffer(0.82))

func _send() -> void:
	_discard()
	if API.model.is_empty():
		_finish("请在设置里获取模型。")
		return
	var main = editor.main_ref
	if prompt.text.strip_edges().is_empty() or main == null or main.track == null or main.scenery == null:
		_finish("请输入布景要求，并等待线路加载。")
		return
	var ticket := generation
	var version := API.revision
	var doc = editor.doc
	var track = main.track
	var route_id = main.current_route_id
	var geometry = track.control_points.duplicate()
	var environment := _env().duplicate(true)
	send.disabled = true
	undo.disabled = true
	save_route.disabled = true
	prompt.editable = false
	attach.disabled = true
	upload.disabled = true
	remove_file.disabled = true
	output.text = "正在生成…"
	var cam := get_viewport().get_camera_3d()
	var context := {"length":track.length,"limits":Program.LIMITS,"catalog":Program.catalog(main.scenery.catalog)}
	if cam:
		context.camera_s = track.closest_s(cam.global_position)
		context.camera_xyz = str(cam.global_position)
		context.forward = str(-cam.global_basis.z)
	var parts := [{"type":"text","text":prompt.text}]
	if attach.button_pressed:
		attach.button_pressed = false
		var url := await _shot(cam)
		if ticket != generation: return
		if url == "" or version != API.revision:
			_finish("无法附图，已停止发送。请使用局部透视视角。")
			return
		parts.append({"type":"image_url","image_url":{"url":url}})
	if not attachment.is_empty():
		parts.append(attachment)
		_clear_file()
	var messages := [{"role":"system","content":GUIDE+JSON.stringify(context)},
		{"role":"user","content":parts if parts.size()>1 else prompt.text}]
	http = API.request(self,"/chat/completions",{"model":API.model,"messages":messages,"stream":false},func(data,error):
		if ticket != generation: return
		if error:
			_finish(error)
			return
		var choices = data.get("choices")
		if not choices is Array or choices.is_empty() or not choices[0] is Dictionary or not choices[0].get("message") is Dictionary:
			_finish("未收到 Chat Completions 消息。")
			return
		var content = choices[0].message.get("content")
		if not content is String:
			_finish("没有文本方案。")
			return
		var raw = JSON.parse_string(content.strip_edges().trim_prefix("```json").trim_prefix("```").trim_suffix("```"))
		if Program.compile(raw,context.catalog,track).is_empty():
			_finish("方案含无效指令或超出范围，未执行。")
			return
		pending = {"raw":raw,"doc":doc,"track":track,"route_id":route_id,"geometry":geometry,"environment":environment}
		apply.disabled = false
		_finish("待确认 · 景物 %d 件\n%s" % [raw.get("place",[]).size(),JSON.stringify(raw,"  ")])
	)

func _env() -> Dictionary:
	if not task: return editor.doc.env
	var d := {}
	for k in Program.LIMITS:
		d[k] = editor.doc.get("weather_type" if k=="weather" else k)
	return d

func _refresh(route, values: Dictionary) -> void:
	for k in values:
		if task: editor.doc.set("weather_type" if k=="weather" else k,values[k])
		else: editor.doc.env[k] = values[k]
	if route:
		editor.main_ref.sync_props(route)
		dirty_route = route
		save_route.disabled = false
	if not values.is_empty():
		if task: editor._preview_task_env()
		else: editor._preview_env()
	if not task: editor._checkpoint()
	editor._rebuild_panel()

func _apply() -> void:
	var main = editor.main_ref
	var plan := pending
	pending = {}
	apply.disabled = true
	if plan.is_empty() or plan.doc != editor.doc or plan.track != main.track or plan.route_id != main.current_route_id:
		_finish("编辑对象已变化，请重新生成。")
		return
	if plan.geometry != main.track.control_points or plan.environment != _env():
		_finish("轨道或环境发生变化，请重新生成。")
		return
	var batch := Program.compile(plan.raw,Program.catalog(main.scenery.catalog),main.track)
	if batch.is_empty():
		_finish("目录或线路已变化，未执行。")
		return
	var route = null
	var before := {}
	for k in batch.env: before[k] = _env()[k]
	if not task: editor._checkpoint()
	if not batch.records.is_empty():
		route = main.get_or_create_route_doc() if task else editor.doc
		if route == null or route.route_id != plan.route_id:
			_finish("线路不匹配，未执行。")
			return
		route.scenery.get_or_add("placed",[]).append_array(batch.records)
	previous = {"route":route,"doc":editor.doc,"before":before,"batch":batch.duplicate(true)}
	_refresh(route,batch.env)
	undo.disabled = false
	_finish("已执行，可撤销最近一次操作。")

func _undo() -> void:
	_discard()
	var route = previous.route
	var batch = previous.batch
	if previous.doc != editor.doc or (route and route != editor.main_ref.current_route_doc):
		_finish("编辑对象已切换，无法撤销。")
		return
	for k in batch.env:
		if _env()[k] != batch.env[k]:
			_finish("环境已修改，未覆盖手工操作。")
			return
	if route:
		var records: Array = route.scenery.get("placed",[])
		var start: int = records.size()-batch.records.size()
		if start < 0 or records.slice(start) != batch.records:
			_finish("景物已修改，未覆盖手工操作。")
			return
		records.resize(start)
	_refresh(route,previous.before)
	previous = {}
	undo.disabled = true
	_finish("已撤销。")

func _save() -> void:
	_discard()
	var route = editor.main_ref.current_route_doc
	if route == null or route != dirty_route or route.route_id != editor.main_ref.current_route_id:
		_finish("线路已变化，未保存。")
		return
	route.save_to_disk()
	var saved := JHRailRouteDoc.load_saved(route.route_id)
	if saved == null or not is_same_layout(saved,route):
		_finish("无法验证保存结果，请检查线路存档。")
		return
	save_route.disabled = true
	_finish("已保存共享线路：" + route.route_id)

func is_same_layout(a,b) -> bool:
	return JSON.stringify(a.scenery.get("placed",[])) == JSON.stringify(b.scenery.get("placed",[]))
