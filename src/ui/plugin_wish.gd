extends VBoxContainer
const API := preload("res://src/editor/ai_provider.gd")
const Modal := preload("app_modal.gd")
var answer := ScrollContainer.new()
var prompt := Modal.line_edit("描述想要的改动…", "", 0, 2000)
var result := Modal.label("", 13, Modal.COL_TEXT, false, false, true)
var send := Modal.button("向 AI 许愿", "", 112, 38)
var context: Callable
var request: HTTPRequest


func _init(read_context: Callable) -> void:
	context = read_context
	var row := HBoxContainer.new()
	add_child(row)
	prompt.name = "PluginWish"
	prompt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(prompt)
	send.name = "AIWish"
	send.pressed.connect(_send)
	send.tooltip_text = "发送愿望、当前名称、简介和尺寸，获取建议。不会上传模型。"
	row.add_child(send)
	answer.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	answer.custom_minimum_size.y = 80
	answer.hide()
	add_child(answer)
	answer.add_child(result)


func clear() -> void:
	if is_instance_valid(request):
		request.cancel_request()
		request.queue_free()
	request = null
	send.disabled = false
	prompt.clear()
	answer.hide()


func _send() -> void:
	answer.show()
	if prompt.text.strip_edges().is_empty():
		result.text = "请先写下你的愿望。"
		return
	if not API.valid_url(API.base) or API.model.is_empty():
		result.text = "请先在首页设置中配置 AI 提供商并选择模型。"
		return
	send.disabled = true
	result.text = "正在生成建议…"
	var messages := [
		{"role":"system", "content":"你是铁路模拟器插件设计助手。根据插件资料和用户愿望，给出简短可执行的修改建议。不要声称已修改文件。"},
		{"role":"user", "content":JSON.stringify({"资料":context.call(), "愿望":prompt.text})}]
	request = API.request(self, "/chat/completions", {"model":API.model, "messages":messages, "stream":false}, _reply)


func _reply(data: Dictionary, error: String) -> void:
	request = null
	send.disabled = false
	result.text = error if error != "" else "没有收到可显示的建议。"
	var choices = data.get("choices")
	if choices is Array and not choices.is_empty() and choices[0] is Dictionary:
		var message = choices[0].get("message")
		if message is Dictionary and message.get("content") is String and not message.content.is_empty():
			result.text = message.content
