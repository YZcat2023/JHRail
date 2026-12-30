extends SceneTree
const Board=preload("res://plugins/direction_board/board.gd")
const Entry=preload("res://plugins/direction_board/plugin.gd")
func _initialize()->void:
    call_deferred("check")
func check()->void:
    var instance:=Entry.new()
    instance.on_enable()
    assert(Engine.has_meta("jh_direction_board"))
    var host:=Control.new()
    root.add_child(host)
    host.size=Vector2(640,360)
    var result:={}
    var data:={"origin":"北京","dest":"上海","train":"K22","next":"K21","relay":true}
    for station in Board.STATIONS:
        var opt:={"origin":station,"dest":"上海" if station!="上海" else "北京"}
        assert(Board.validate(opt)=="")
    var service=Engine.get_meta("jh_direction_board")
    service.show_editor(host,data,func(value):result.merge(value,true))
    var editor=host.get_node("DirectionBoardEditor")
    editor.fields.origin.text_changed.emit("天津")
    editor.adjust.x.value=4
    assert(editor.data.origin_en=="TIANJIN")
    assert(editor.data.layout.origin.x==4)
    for button in editor.find_children("*","Button",true,false):
        if button.text=="应用到本车":button.pressed.emit()
    assert(result.origin=="天津")
    var svg:=Board.svg(data)
    assert("<text" not in svg and "<path" in svg and "font" not in svg)
    assert(service.texture(data)!=null)
    assert(not Board.validate({"origin":"未知"}).is_empty())
    if "--export-board" in OS.get_cmdline_user_args():
        print(Board.export_pair(data,"C:/Users/Administrator/Desktop/JHRail-方向牌"))
    var vehicle_options:={}
    var controls=preload("res://assets/yz22_rebuilt/settings.gd")
    controls.show_on(host,controls.DEFAULT,func(conf):vehicle_options.merge(conf,true))
    var form:=host.get_node("CoachOptions")
    for btn in form.find_children("*","Button",true,false):
        if btn.text.begins_with("方向牌"):btn.pressed.emit()
    var board=form.get_node("DirectionBoardEditor")
    board.fields.origin.text="苏州"
    board.fields.origin.text_changed.emit("苏州")
    for btn in board.find_children("*","Button",true,false):
        if btn.text=="应用到本车":btn.pressed.emit()
    for btn in form.find_children("*","Button",true,false):
        if btn.text=="应用":btn.pressed.emit()
    assert(vehicle_options.origin=="苏州" and vehicle_options.origin_en=="SUZHOU")
    print("FORM -> BOARD -> COACH ", vehicle_options.origin_en)
    var coach=preload("res://assets/yz22_rebuilt/factory.gd").create(vehicle_options)
    root.add_child(coach)
    assert(coach.has_node("DirectionBoard"))
    instance.on_disable()
    assert(not Engine.has_meta("jh_direction_board") and not coach.has_node("DirectionBoard"))
    instance.on_enable()
    assert(coach.has_node("DirectionBoard"))
    instance.on_disable()
    print("BOARD PASS stations=",Board.STATIONS.size()," xml=",svg.length())
    quit()
