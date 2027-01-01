extends RefCounted

const DEFAULT := {"serial":471025,"order":6,"paint":0,"ac":false,"dynamo":true,"fans":true,"origin":"北京","dest":"上海","train":"K22","relay":false,"next":"K21","open":false,"service_level":"普客","service_color":"#2d7d46"}
const STATIONS := ["北京","天津","济南","南京","上海"]
const PAINTS := ["松绿黄带","深绿米带","米红直达（仅自定义）","青绿黄带"]
const RANDOM_PAINTS := [0, 1, 3]
const SERVICE_LEVELS := ["普客", "普快", "快速", "特快", "直达特快", "临时旅客列车", "通勤列车"]
const SERVICE_COLORS := {"普客":"#2d7d46","普快":"#2d7d46","快速":"#cd2430","特快":"#083cae","直达特快":"#083cae","临时旅客列车":"#1d71bb","通勤列车":"#2d7d46"}
static func randomize_record(data:Dictionary) -> Dictionary:
    var r:=RandomNumberGenerator.new()
    r.randomize()
    var next:=data.duplicate(true)
    next.serial=r.randi_range(300000,499999)
    next.order=r.randi_range(1,10)
    next.paint=RANDOM_PAINTS[r.randi_range(0,RANDOM_PAINTS.size()-1)]
    next.service_level=SERVICE_LEVELS[r.randi_range(0,SERVICE_LEVELS.size()-1)]
    next.service_color=SERVICE_COLORS[next.service_level]
    next.ac=r.randf()<.34
    next.dynamo=not next.ac and r.randf()<.65
    next.fans=r.randf()<.53
    return next

static func saved() -> Dictionary:
    var config:=ConfigFile.new()
    if FileAccess.file_exists("user://yz22.cfg") and config.load("user://yz22.cfg")==OK:
        var data:=DEFAULT.duplicate()
        data.merge(config.get_value("garage","car",{}),true)
        return data
    return DEFAULT.duplicate()

static func valid_train(t:String) -> bool:
    if t.is_empty() or t.length()>7:return false
    var digits:=t.substr(1) if t[0] in "KTDGZ" else t
    if digits.is_empty():return false
    for ch in digits:
        if ch not in "0123456789":return false
    return true

static func show_on(host:Control,source:Dictionary,save:Callable) -> void:
    var values:=DEFAULT.duplicate()
    values.merge(source,true)
    var stations:=STATIONS.duplicate()
    data.service_color = SERVICE_COLORS.get(String(data.service_level), "#2d7d46")
        for k in ["origin","dest"]:
        if not values[k] in stations:stations.append(values[k])
    var shade:=ColorRect.new()
    shade.name="CoachOptions"
    shade.color=Color(0.015,.04,.05,.79)
    host.add_child(shade)
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var frame:=PanelContainer.new()
    shade.add_child(frame)
    frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var w:=minf(530,host.size.x-16)
    var h:=minf(612,host.size.y-16)
    frame.offset_left=(host.size.x-w)/2
    frame.offset_right=-frame.offset_left
    frame.offset_top=(host.size.y-h)/2
    frame.offset_bottom=-frame.offset_top
    var style:=StyleBoxFlat.new()
    style.bg_color=Color("193238")
    style.set_corner_radius_all(14)
    style.set_content_margin_all(17)
    frame.add_theme_stylebox_override("panel",style)
    var scroll:=ScrollContainer.new()
    frame.add_child(scroll)
    var stack:=VBoxContainer.new()
    stack.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroll.add_child(stack)
    var title:=Label.new()
    title.text="22 型客车     /     单车配置"
    title.add_theme_font_size_override("font_size",20)
    title.add_theme_color_override("font_color",Color("f8da8c"))
    stack.add_child(title)
    var grid:=GridContainer.new()
    grid.columns=2
    grid.add_theme_constant_override("h_separation",16)
    stack.add_child(grid)
    var fields:={}
    var names:={"serial":"车号  300000 – 499999","order":"车厢号  1 – 10","paint":"车身涂装","ac":"车顶双机组 · 固定窗","dynamo":"轴带皮带发电机","fans":"客室吊扇","open":"打开侧门（静态）","origin":"始发站","dest":"终到站","train":"车次","service_level":"服务等级","relay":"套跑","next":"套跑车次"}
    for key in names:
        var label:=Label.new()
        label.text=names[key]
        grid.add_child(label)
        var input:Control
        if key in ["origin","dest","paint","service_level"]:
            var choice:=OptionButton.new()
            for option in (PAINTS if key=="paint" else SERVICE_LEVELS if key=="service_level" else stations):choice.add_item(option)
            input=choice
        elif values[key] is bool:
            input=CheckBox.new()
        else:
            input=LineEdit.new()
        input.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        input.name=key
        grid.add_child(input)
        fields[key]=input
    var update:=func():
        fields.dynamo.disabled=fields.ac.button_pressed
        if fields.ac.button_pressed:fields.dynamo.button_pressed=false
        fields.next.editable=fields.relay.button_pressed
        title.text="22 型客车     /     "+("YZ22B" if fields.ac.button_pressed else "YZ22")
    var fill:=func(data:Dictionary):
        for key in fields:
            var f:Control=fields[key]
            if f is OptionButton:f.select(int(data[key]) if key=="paint" else SERVICE_LEVELS.find(data[key]) if key=="service_level" else stations.find(data[key]))
            elif f is CheckBox:f.button_pressed=data[key]
            else:f.text=str(data[key])
        update.call()
    var collect:=func():
        var data:=values.duplicate(true)
        for key in fields:
            var f:Control=fields[key]
            if f is OptionButton:data[key]=f.selected if key=="paint" else SERVICE_LEVELS[f.selected] if key=="service_level" else stations[f.selected]
            elif f is CheckBox:data[key]=f.button_pressed
            else:data[key]=f.text.strip_edges().to_upper()
        data.service_color = SERVICE_COLORS.get(String(data.service_level), "#2d7d46")
        for k in ["origin","dest"]:
            if data[k]!=values[k]:data.erase(k+"_en")
        return data
    fields.ac.toggled.connect(func(_v):update.call())
    fields.relay.toggled.connect(func(_v):update.call())
    fill.call(values)
    var status:=Label.new()
    status.text="随机只改变车号、车厢号、涂装及设备"
    status.add_theme_font_size_override("font_size",13)
    stack.add_child(status)
    var bar:=HBoxContainer.new()
    stack.add_child(bar)
    for caption in ["随机配置","取消","应用"]:
        var btn:=Button.new()
        btn.text=caption
        btn.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        bar.add_child(btn)
        btn.pressed.connect(func():
            if caption=="随机配置":
                fill.call(randomize_record(collect.call()))
                return
            if caption=="应用":
                var data:Dictionary=collect.call()
                if not data.serial.is_valid_int() or not data.order.is_valid_int() or int(data.serial)<300000 or int(data.serial)>499999 or int(data.order)<1 or int(data.order)>10:
                    status.text="请核对车号与车厢号范围"
                    return
                if data.origin==data.dest or not valid_train(data.train) or (data.relay and not valid_train(data.next)):
                    status.text="两站不能相同；车次用数字或 K/T/D/G/Z 加数字"
                    return
                data.serial=int(data.serial)
                data.order=int(data.order)
                if not data.relay:data.next=DEFAULT.next
                save.call(data)
            shade.queue_free()
        )
