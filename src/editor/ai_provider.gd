extends RefCounted

static var base := ""
static var key := ""
static var models: Array[String] = []
static var model := ""
static var revision := 0

static func valid_url(url: String) -> bool:
	if url.contains("@") or url.contains("?") or url.contains("#") or url.contains("\\"):
		return false
	for c in url:
		if c.unicode_at(0) <= 32:
			return false
	var host := url.get_slice("/", 2).get_slice(":", 0)
	return not host.is_empty() and (url.begins_with("https://") or
		(url.begins_with("http://") and host in ["localhost", "127.0.0.1"]))

static func request(parent: Node, path: String, payload: Dictionary, done: Callable) -> HTTPRequest:
	var http := HTTPRequest.new()
	parent.add_child(http)
	http.timeout = 60
	http.max_redirects = 0
	http.body_size_limit = 2097152
	var headers := PackedStringArray(["Content-Type: application/json"])
	if key != "":
		headers.append("Authorization: Bearer " + key)
	http.request_completed.connect(func(result, code, _headers, bytes):
		http.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			done.call({}, "连接失败（HTTP %d，网络状态 %d）" % [code, result])
			return
		var data = JSON.parse_string(bytes.get_string_from_utf8())
		if data is Dictionary:
			done.call(data, "")
		else:
			done.call({}, "提供商未返回 JSON 对象")
	)
	var get_models := payload.is_empty()
	var err := http.request(base + path, headers, HTTPClient.METHOD_GET if get_models else HTTPClient.METHOD_POST,
		"" if get_models else JSON.stringify(payload))
	if err != OK:
		http.queue_free()
		done.call({}, error_string(err))
		return null
	return http

static func settings(card: Control) -> void:
	var box := VBoxContainer.new()
	card.add_child(box)
	var title := Label.new()
	title.text = "AI 布景助手   ·   OpenAI 兼容接口   /   配置仅本次运行有效"
	box.add_child(title)
	var url := LineEdit.new()
	url.placeholder_text = "提供商 API 根地址（含版本，如 https://example.com/v1）"
	url.text = base
	box.add_child(url)
	var secret := LineEdit.new()
	secret.secret = true
	secret.placeholder_text = "API 密钥（本地服务可留空）"
	secret.text = key
	box.add_child(secret)
	var row := HBoxContainer.new()
	box.add_child(row)
	var select := OptionButton.new()
	select.fit_to_longest_item = false
	select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(select)
	for id in models:
		select.add_item(id)
	select.select(models.find(model))
	select.item_selected.connect(func(i): model = models[i])
	var refresh := Button.new()
	refresh.text = "获取模型"
	row.add_child(refresh)
	var status := Label.new()
	status.text = "输入后自动查询模型。更换地址会清空密钥。"
	box.add_child(status)
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = 1.2
	box.add_child(timer)
	var fetch := func():
		timer.stop()
		if not valid_url(base):
			status.text = "请用 HTTPS，或本机 HTTP 地址"
			return
		revision += 1
		var ticket := revision
		status.text = "正在查询模型…"
		request(box, "/models", {}, func(data, error):
			if ticket != revision: return
			models.clear()
			select.clear()
			if data.get("data") is Array:
				for entry in data.data:
					if entry is Dictionary and entry.get("id") is String and not entry.id.is_empty() and not entry.id in models:
						models.append(entry.id)
						select.add_item(entry.id)
			if not model in models:
				model = "" if models.is_empty() else models[0]
			select.select(models.find(model))
			status.text = error if error else ("没有可选模型" if models.is_empty() else "已获取 %d 个模型 · 在任务或线路编辑中点击 AI" % models.size())
		)
	timer.timeout.connect(fetch)
	refresh.pressed.connect(fetch)
	var invalidate := func():
		revision += 1
		model = ""
		models.clear()
		select.clear()
		status.text = "等待获取模型…"
		timer.start()
	url.text_changed.connect(func(value):
		base = value.strip_edges().trim_suffix("/")
		key = ""
		secret.clear()
		invalidate.call()
	)
	secret.text_changed.connect(func(value):
		key = value.strip_edges()
		invalidate.call()
	)
