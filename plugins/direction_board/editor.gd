extends ColorRect
const Board=preload("board.gd")
var data:Dictionary
var preview:=preload("editable_board.gd").new()
var status:=Label.new()
var fields:Dictionary={}
var colors:Array[ColorPickerButton]=[]
var adjust:Dictionary={}
var selected:="origin"
var syncing:=false
var accept:Callable
const PALETTE:=["background","foreground","ink","paper"]

func field(parent:Container,label:String,key:String)->void:
    var title:=Label.new()
    title.text=label
    title.add_theme_font_size_override("font_size",13)
    parent.add_child(title)
    var input:=LineEdit.new()
    input.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    input.custom_minimum_size.x=104
    input.text=str(data[key])
    input.name=key
    fields[key]=input
    parent.add_child(input)
    input.text_changed.connect(func(text:String):
        data[key]=text.strip_edges()
        if key in ["origin","dest"] and Board.STATIONS.has(data[key]):
            data[key+"_en"]=Board.STATIONS[data[key]]
            fields[key+"_en"].text=data[key+"_en"]
        refresh()
    )

func action(parent:Container,label:String,cb:Callable)->Button:
    var b:=Button.new()
    b.text=label
    b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    b.pressed.connect(cb)
    parent.add_child(b)
    return b

func refresh()->void:
    if syncing:return
    status.text=Board.validate(data)
    if not status.text.is_empty():
        return
    var img:=Board.raster(data,1.)
    if img!=null:preview.texture=ImageTexture.create_from_image(img)
    status.text="直接点击牌面文字编辑 · 回车确认，Esc 撤销"

func choose(index:int)->void:
    syncing=true
    selected=Board.FIELDS.keys()[index]
    var slot:Array=Board.SLOTS[selected]
    var local:Dictionary=data.layout.get(selected,{})
    for key in adjust:
        var initial:float=slot[3] if key=="size" else (slot[4] if key=="gap" else 0.)
        adjust[key].value=local.get(key,initial)
    syncing=false
    refresh()

func open(host:Control,source:Dictionary,apply:Callable)->void:
    name="DirectionBoardEditor"
    data=Board.normalize(source.duplicate(true))
    accept=apply
    color=Color(0.02,0.035,0.06,.76)
    host.add_child(self)
    add_to_group("jh_board_editors")
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var frame:=PanelContainer.new()
    add_child(frame)
    frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var w:=minf(host.size.x-8,800)
    var h:=minf(host.size.y-8,646)
    frame.offset_left=(host.size.x-w)*.5
    frame.offset_right=-frame.offset_left
    frame.offset_top=(host.size.y-h)*.5
    frame.offset_bottom=-frame.offset_top
    var skin:=StyleBoxFlat.new()
    skin.set_corner_radius_all(12)
    skin.bg_color=Color("17282f")
    skin.set_content_margin_all(13)
    frame.add_theme_stylebox_override("panel",skin)
    var stack:=VBoxContainer.new()
    frame.add_child(stack)
    var heading:=HBoxContainer.new()
    stack.add_child(heading)
    var title:=Label.new()
    title.text="方向牌     /     搪瓷水牌"
    title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    title.add_theme_color_override("font_color",Color("f3d994"))
    heading.add_child(title)
    var scheme:=OptionButton.new()
    for option in ["墨绿","枣红","靛蓝"]:scheme.add_item(option)
    heading.add_child(scheme)
    scheme.item_selected.connect(func(i:int):
        for j in 4:
            data[PALETTE[j]]=Board.PRESETS[i][j]
            colors[j].color=Color(data[PALETTE[j]])
        refresh()
    )
    action(heading,"对调两站",func():
        for suffix in ["","_en"]:
            var a:String="origin"+suffix
            var b:String="dest"+suffix
            var tmp=data[a]
            data[a]=data[b]
            data[b]=tmp
            fields[a].text=data[a]
            fields[b].text=data[b]
        refresh()
    )
    preview.custom_minimum_size.y=w/8.
    preview.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
    preview.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    stack.add_child(preview)
    var scroll:=ScrollContainer.new()
    scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
    stack.add_child(scroll)
    var content:=VBoxContainer.new()
    content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
    scroll.add_child(content)
    var stations:=HBoxContainer.new()
    content.add_child(stations)
    for k in ["origin","dest"]:
        var pick:=OptionButton.new()
        pick.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        for name_key in Board.STATIONS:pick.add_item(Board.FIELDS[k]+" · "+name_key)
        pick.select(Board.STATIONS.keys().find(data[k]))
        stations.add_child(pick)
        pick.item_selected.connect(func(i:int):
            var station:String=Board.STATIONS.keys()[i]
            fields[k].text=station
            fields[k].text_changed.emit(station)
        )
    var grid:=GridContainer.new()
    grid.visible=false
    action(content,"文字字段  /  展开或收起",func():grid.visible=not grid.visible)
    grid.columns=4
    grid.add_theme_constant_override("h_separation",9)
    content.add_child(grid)
    for key in ["origin","dest","origin_en","dest_en","left","right","train","next"]:
        field(grid,{"train":"车次","next":"套跑车次"}.get(key,Board.FIELDS.get(key,"")),key)
    var relay:=CheckBox.new()
    fields.relay=relay
    preview.bind(fields,data,true)
    relay.text="在牌面同时显示套跑车次"
    relay.button_pressed=data.relay
    fields.next.editable=data.relay
    relay.toggled.connect(func(on:bool):
        data.relay=on
        fields.next.editable=on
        refresh()
    )
    content.add_child(relay)
    var palette:=HBoxContainer.new()
    content.add_child(palette)
    for i in 4:
        var ink:=ColorPickerButton.new()
        ink.edit_alpha=false
        ink.text=["色带","英文","主字","底板"][i]
        ink.color=Color(data[PALETTE[i]])
        ink.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        colors.append(ink)
        palette.add_child(ink)
        ink.color_changed.connect(func(c:Color):
            data[PALETTE[i]]="#"+c.to_html(false)
            refresh()
        )
    var focus:=OptionButton.new()
    for label in Board.FIELDS.values():focus.add_item("调整 · "+label)
    content.add_child(focus)
    focus.item_selected.connect(choose)
    var sliders:=GridContainer.new()
    sliders.columns=4
    content.add_child(sliders)
    for key in ["size","gap","x","y"]:
        var label:=Label.new()
        label.text={"size":"字号","gap":"字距","x":"横移","y":"纵移"}[key]
        sliders.add_child(label)
        var slider:=HSlider.new()
        slider.size_flags_horizontal=Control.SIZE_EXPAND_FILL
        slider.min_value={"size":10,"gap":0,"x":-42,"y":-16}[key]
        slider.max_value={"size":84,"gap":36,"x":42,"y":16}[key]
        sliders.add_child(slider)
        adjust[key]=slider
        slider.value_changed.connect(func(v:float):
            if syncing:return
            data.layout.get_or_add(selected,{})[key]=v
            refresh()
        )
    status.add_theme_font_size_override("font_size",13)
    status.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
    stack.add_child(status)
    var bar:=HBoxContainer.new()
    stack.add_child(bar)
    action(bar,"重置排版",func():
        data.layout={}
        choose(focus.selected)
    )
    action(bar,"导出 SVG / PNG",func():
        status.text=Board.export_pair(data,OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP).path_join("JHRail-方向牌"))
    )
    action(bar,"关闭",queue_free)
    if accept.is_valid():
        action(bar,"应用到本车",func():
            refresh()
            if Board.validate(data).is_empty() and preview.texture!=null:
                accept.call(data.duplicate(true))
                queue_free()
        )
    choose(0)
