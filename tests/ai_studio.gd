extends SceneTree

const API = preload("res://src/editor/ai_provider.gd")
const Program = preload("res://src/editor/ai_program.gd")
const Home = preload("res://src/ui/home.gd")
var track := TrackPath.new()
var scenery := {"catalog":{"oak":{"builder":func(): return null}}}
var current_route_id := "test"
var current_route_doc := JHRailRouteDoc.new()

func sync_props(_doc): pass
func get_or_create_route_doc(): return current_route_doc

func _initialize():
	run.call_deferred()

func run():
	print("RUN")
	current_route_doc.route_id = current_route_id
	track.generate(32)
	assert(API.valid_url("https://example.com/v1"))
	assert(not API.valid_url("http://127.0.0.1.evil/v1"))
	var card := PanelContainer.new()
	root.add_child(card)
	API.settings(card)
	var server := TCPServer.new()
	assert(server.listen(0,"127.0.0.1")==OK)
	var fields := card.find_children("*","LineEdit",true,false)
	fields[0].text_changed.emit("http://127.0.0.1:%d/v1" % server.get_local_port())
	fields[1].text_changed.emit("dummy")
	await respond(server,"GET /v1/models",{"data":[{"id":"local"}]})
	assert(API.model=="local")
	print("MODELS PASS")
	if DisplayServer.get_name() != "headless":
		var camera := Camera3D.new()
		root.add_child(camera)
		camera.make_current()
		await process_frame
	var op := {"id":"oak","s":100,"side":10,"yaw":45}
	var ids := Program.catalog(scenery.catalog)
	assert(Program.compile({"place":[op,{}]},ids,track).is_empty())
	assert(Program.compile({"env":{"weather":9}},ids,track).is_empty())
	assert(Program.compile({"code":"noop"},ids,track).is_empty())
	for e in [JHRailTaskEditor.new(),JHRailRouteEditor.new()]:
		root.add_child(e)
		e.setup(null)
		e.doc = JHRailTaskDoc.new() if e is JHRailTaskEditor else current_route_doc
		e.root.show()
		e.main_ref = self
		var button = e.root.find_child("AIButton",true,false)
		assert(button is JHRailEditorKit.GlassIconButton)
		button.pressed.emit()
		var panel = e.root.get_node("AIStudio")
		assert(panel is JHRailHomeWidgets.GlassPanel)
		panel._select_file("res://assets/branding/android_main_192x192.png")
		assert(not panel.attachment.is_empty())
		panel.prompt.text = "test"
		panel.attach.button_pressed = DisplayServer.get_name() != "headless"
		panel._send()
		var msg := {"content":JSON.stringify({"place":[op],"env":{"weather":4}})}
		await respond(server,"POST /v1/chat/completions",{"choices":[{"message":msg}]})
		assert(not panel.apply.disabled)
		assert(panel.attachment.is_empty())
		print("CHAT PASS")
		var old = panel._env().weather
		panel._apply()
		assert(current_route_doc.scenery.placed.size()==1 and panel._env().weather==4)
		var saved := JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(current_route_doc.to_dict())))
		assert(panel.is_same_layout(saved,current_route_doc))
		panel._undo()
		assert(current_route_doc.scenery.placed.is_empty() and panel._env().weather==old)
		panel._send()
		panel.hide()
		assert(panel.pending.is_empty() and not panel.send.disabled and panel.apply.disabled)
		e.free()
		server.stop()
		assert(server.listen(0,"127.0.0.1")==OK)
		API.base = "http://127.0.0.1:%d/v1" % server.get_local_port()
	print("AI PASS")
	quit()

func respond(server, prefix, data):
	var deadline := Time.get_ticks_msec()+6000
	while not server.is_connection_available():
		assert(Time.get_ticks_msec()<deadline)
		await process_frame
	var client = server.take_connection()
	var request := ""
	while true:
		await process_frame
		assert(Time.get_ticks_msec()<deadline)
		client.poll()
		if client.get_available_bytes()>0: request += client.get_string(client.get_available_bytes())
		if request.contains("\r\n\r\n"):
			var n := int(request.to_lower().get_slice("content-length: ",1).get_slice("\r",0)) if prefix.begins_with("POST") else 0
			if request.get_slice("\r\n\r\n",1).to_utf8_buffer().size()>=n: break
	assert(request.begins_with(prefix) and request.to_lower().contains("authorization: bearer dummy"))
	if prefix.begins_with("POST"): assert(request.contains("data:image/png;base64,"))
	if prefix.begins_with("POST") and DisplayServer.get_name() != "headless":
		assert(request.contains("data:image/jpeg;base64,"))
		print("VIEW PASS")
	var body := JSON.stringify(data)
	client.put_data(("HTTP/1.1 200 OK\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [body.length(),body]).to_utf8_buffer())
	await create_timer(0.15).timeout
