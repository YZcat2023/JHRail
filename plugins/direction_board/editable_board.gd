extends TextureRect
## Coordinates live in the SVG viewBox; letterboxing is excluded from hit testing.
var fields: Dictionary
var data: Dictionary
var classic := false
var edit := LineEdit.new()
var active := ""
var prior_relay := false
var piece := -1
var area := Rect2()
var hover := Rect2()
var canvas := Vector2(800,150)
var initial := ""
var original_roman := ""
const TITLES = {"origin":"始发站","dest":"终到站","origin_en":"始发拼音","dest_en":"终到拼音",
	"left":"徽标左字","right":"徽标右字","train":"车次","next":"套跑车次"}

func bind(sources: Dictionary, model: Dictionary, old_style := false) -> void:
	fields = sources
	data = model
	classic = old_style
	if classic: canvas = Vector2(1200,150)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_IBEAM
	edit.name = "OnBoardInput"
	edit.visible = false
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.select_all_on_focus = true
	edit.max_length = 64
	var box := StyleBoxFlat.new()
	box.bg_color = Color("fffdf6")
	box.border_color = Color("2374bc")
	box.set_border_width_all(1)
	box.set_corner_radius_all(5)
	edit.add_theme_stylebox_override("normal",box)
	edit.add_theme_stylebox_override("focus",StyleBoxEmpty.new())
	edit.add_theme_color_override("font_color",Color("10223c"))
	edit.add_theme_color_override("caret_color",Color("1266ad"))
	edit.add_theme_color_override("selection_color",Color("97cdec"))
	edit.add_theme_color_override("font_selected_color",Color("10223c"))
	edit.add_theme_font_override("font",preload("res://src/ui/noto_sc.gd").at_weight(650))
	add_child(edit)
	edit.text_changed.connect(_write)
	edit.text_submitted.connect(func(_text): finish())
	edit.focus_exited.connect(finish)
	edit.gui_input.connect(func(event):
		if event is InputEventKey and event.pressed and event.keycode==KEY_ESCAPE:
			if active=="next" and fields.has("relay"): fields.relay.button_pressed = prior_relay
			_set_value(active,initial)
			if active in ["origin","dest"]: _set_value(active+"_en",original_roman)
			edit.accept_event()
			finish()
	)
	resized.connect(_place)
	mouse_exited.connect(func():
		hover = Rect2()
		queue_redraw()
	)

func _set_value(key: String, value: String) -> void:
	var source: LineEdit = fields[key]
	source.text = value
	source.text_changed.emit(value)

func _write(value: String) -> void:
	if active=="": return
	if piece<0:
		_set_value(active,value)
		return
	var lines: PackedStringArray = initial.split(";")
	while lines.size()<=piece: lines.append("")
	lines[piece] = value
	_set_value(active,";".join(lines))
	if active in ["origin","dest"]:
		var en := original_roman.split(";")
		while en.size()<=piece: en.append("")
		en[piece] = preload("express.gd").roman(value)
		_set_value(active+"_en",";".join(en))

func finish() -> void:
	if active.is_empty(): return
	active = ""
	edit.hide()
	queue_redraw()

func _scale_factor() -> float:
	return minf(size.x/canvas.x,size.y/canvas.y)

func _rect(r: Rect2) -> Rect2:
	var scale_factor := _scale_factor()
	return Rect2((size-canvas*scale_factor)*.5+r.position*scale_factor,r.size*scale_factor)

func _place() -> void:
	if active=="": return
	var r := _rect(area)
	var w := minf(size.x,maxf(r.size.x,102))
	var h := minf(size.y,maxf(r.size.y,30))
	edit.add_theme_font_size_override("font_size",clampi(int(h*.53),14,32))
	edit.size = Vector2(w,h)
	var pos := r.get_center()-edit.size*.5
	edit.position = pos.clamp(Vector2.ZERO,(size-edit.size).max(Vector2.ZERO))

func _station(list: Array, key: String, index: int, x: float, w: float, y := 0., h := 150.) -> void:
	list.append([Rect2(x,y,w,h*.7),key,index])
	list.append([Rect2(x,y+h*.7,w,h*.3),key+"_en",index])

func _badge(list: Array, x: float, width: float, key: String) -> void:
	list.append([Rect2(x-width*.5,0,width*.25,65),"left",-1])
	list.append([Rect2(x+width*.25,0,width*.25,65),"right",-1])
	if key!="": _service(list,Rect2(x-width*.5,91,width,59),key)

func _service(list: Array, box: Rect2, key: String) -> void:
	if key=="both" and data.relay:
		box.size.x *= .5
		list.append([box,"train",-1])
		box.position.x += box.size.x
		list.append([box,"next",-1])
	else:
		list.append([box,"train" if key=="both" else key,-1])

func slots() -> Array:
	var list := []
	if classic:
		for key in preload("board.gd").SLOTS:
			var q: Array = preload("board.gd").SLOTS[key]
			var tweak: Dictionary = data.layout.get(key,{})
			var h := maxf(36,float(tweak.get("size",q[3]))+12)
			var box := Rect2(q[0]+float(tweak.get("x",0))-q[2]*.5,q[1]+float(tweak.get("y",0))-h*.5,q[2],h)
			if key=="service": _service(list,box,"both")
			else: list.append([box,key,-1])
		return list
	match int(data.layout_id):
		preload("express.gd").STACKED:
			var pair := "dest" if ";" in data.dest else "origin"
			for key in ["origin","dest"]:
				var x := 0 if key=="origin" else 476
				if key==pair:
					for i in 2:
						list.append([Rect2(x,75*i,324,46),key,i])
						list.append([Rect2(x,75*i+46,324,29),key+"_en",i])
				else: _station(list,key,-1,x,324)
			_badge(list,400,152,"both")
		1:
			for i in 3:
				_station(list,"origin" if i<2 else "dest",i if i<2 else -1,2+304*i,188)
				if i<2: _badge(list,248+304*i,116,"train" if i==0 else "next")
		2:
			for i in 2:
				var x := 166+468*i
				for j in 2: _station(list,"origin" if j==0 else "dest",i,x-165+190*j,140)
				_service(list,Rect2(x-25,20,50,130),"train" if i==0 else "next")
			_badge(list,400,136,"")
		_:
			for i in 2:
				var key := "origin" if i==0 else "dest"
				var lines := clampi(str(data[key]).count(";")+1,1,3) if int(data.layout_id)==3 else 1
				for j in lines:
					_station(list,key,j if lines>1 else -1,500*i,300,150.*j/lines,150./lines)
			_badge(list,400,200,"both")
	return list

func pick(point: Vector2) -> Array:
	for item in slots():
		if _rect(item[0]).has_point(point): return item
	return []

func start_edit(point: Vector2) -> void:
	var item := pick(point)
	finish()
	if item.is_empty(): return
	area = item[0]
	active = item[1]
	piece = item[2]
	prior_relay = data.relay
	if active=="next" and not data.relay and fields.has("relay"):
		fields.relay.button_pressed = true
	initial = fields[active].text
	if active in ["origin","dest"]: original_roman = fields[active+"_en"].text
	edit.text = initial.get_slice(";",piece) if piece>=0 else initial
	edit.placeholder_text = TITLES[active]
	_place()
	edit.show()
	edit.grab_focus()
	edit.select_all()
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var item := pick(event.position)
		hover = Rect2() if item.is_empty() else _rect(item[0])
		tooltip_text = "" if item.is_empty() else "点击编辑 · "+TITLES[item[1]]
		mouse_default_cursor_shape = Control.CURSOR_ARROW if item.is_empty() else Control.CURSOR_IBEAM
		queue_redraw()
	elif (event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed) or (event is InputEventScreenTouch and event.pressed):
		start_edit(event.position)
		accept_event()

func _draw() -> void:
	if active=="" and hover.has_area(): draw_rect(hover,Color("4d9cda"),false,2.)
