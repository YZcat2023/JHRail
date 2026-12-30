extends SceneTree
func _initialize()->void:
    call_deferred("show_board")
func show_board()->void:
    var host:=Control.new()
    root.add_child(host)
    host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var editor:=preload("editor.gd").new()
    editor.open(host,{},Callable())
    editor.tree_exited.connect(func():quit())
