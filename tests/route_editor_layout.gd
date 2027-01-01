extends SceneTree
## godot_console --headless --path . --script res://tests/route_editor_layout.gd
## 只测编辑器控件的逻辑尺寸，不加载线路场景或读写玩家存档。

var failures := 0
var cases := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for route_id in ["default", "blank"]:
		var editor := JHRailRouteEditor.new()
		root.add_child(editor)
		editor.setup(null)
		var doc := JHRailRouteDoc.new()
		doc.route_id = route_id
		doc.tagline = "长标语测试".repeat(12)
		editor.open("railway", doc)
		editor.set_process(false)
		editor.root.set_anchors_preset(Control.PRESET_TOP_LEFT)
		# 覆盖最小宽度、桌面默认宽度、最大宽度，以及从宽窗口缩回窄窗口。
		for width in [1440, 1600, 1920, 1440]:
			editor.root.size = Vector2(width, 900)
			var expected := clampf(width * 0.25, JHRailRouteEditor.COLUMN_MIN_WIDTH, JHRailRouteEditor.COLUMN_MAX_WIDTH)
			for tab in JHRailRouteEditor.TABS:
				editor._on_tab_pressed(tab.id)
				# 等待换行和垂直滚动条改变可用宽度后的容器重排。
				for i in 5:
					await process_frame
				var context := "%s / %d / %s" % [route_id, width, tab.id]
				_check(editor, expected, context)
				cases += 1
		editor.queue_free()
		await process_frame
	print("Route editor layout: %d cases, %d failures" % [cases, failures])
	quit(1 if failures else 0)

func _check(editor: JHRailRouteEditor, expected: float, context: String) -> void:
	var edge := editor.backdrop.get_global_rect().end.x
	var column_edge := editor.column.get_global_rect().end.x
	var scroll := editor.panel_scroll
	var available := scroll.size.x
	if scroll.get_v_scroll_bar().visible:
		available -= scroll.get_v_scroll_bar().size.x
	if not is_equal_approx(edge, expected) or not is_equal_approx(column_edge, edge):
		_fail(context, "目标宽 %.0f，底色 %.0f，侧栏 %.0f" % [expected, edge, column_edge])
	if scroll.get_h_scroll_bar().visible or editor.panel_content.size.x > available + 1.0:
		_fail(context, "内容 %.0f 超过滚动区可用宽度 %.0f" % [editor.panel_content.size.x, available])
	for row in editor.column.get_child(0).get_children():
		if row.get_global_rect().end.x > edge - editor.column.get_theme_constant("margin_right") + 1.0:
			_fail(context, "%s 越过右侧内边距" % row.name)

func _fail(context: String, reason: String) -> void:
	failures += 1
	push_error("%s: %s" % [context, reason])
