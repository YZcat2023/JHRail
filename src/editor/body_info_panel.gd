extends ColorRect
## Commit both tabs atomically. Drafts never mutate the route or garage settings.
const Info = preload("res://src/train/body_info.gd")
const Settings = preload("res://assets/yz22_rebuilt/settings.gd")
var draft: Dictionary
var shared: Dictionary
var initial_board: Dictionary
var board_store := Info.LAST_BOARD
var profile: Dictionary
var used: Dictionary
var accepted: Callable
var inputs := {}
var message := Label.new()
var preview := TextureRect.new()
var debounce := Timer.new()
var tabs := TabContainer.new()

func _button(parent: Control, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _label(parent: Control, value: String) -> Label:
	var text := Label.new()
	text.text = value
	parent.add_child(text)
	return text

func _page(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation",8)
	scroll.add_child(column)
	return column

func _row(column: Control, title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	column.add_child(row)
	_label(row,title).custom_minimum_size.x = 108
	return row

func _entry(column: Control, title: String, key: String, value: String) -> LineEdit:
	var edit := LineEdit.new()
	edit.text = value
	edit.name = key
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row(column,title).add_child(edit)
	inputs[key] = edit
	return edit

func _choice(column: Control, title: String, key: String, items: Array, index: int) -> OptionButton:
	var menu := OptionButton.new()
	for item in items: menu.add_item(item)
	menu.selected = index
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row(column,title).add_child(menu)
	inputs[key] = menu
	return menu

func _toggle(column: Control, title: String, key: String, value: bool) -> CheckBox:
	var toggle := CheckBox.new()
	toggle.text = title
	toggle.button_pressed = value
	column.add_child(toggle)
	inputs[key] = toggle
	return toggle

func open(host: Control, spec: VehicleSpec, row: Dictionary, count: int, occupied: Dictionary, save: Callable) -> void:
	name = "BodyInfoPanel"
	color = Color(0.02,0.035,0.06,.76)
	host.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Theme.new()
	theme.default_font = preload("res://assets/fonts/NotoSansSC.ttf")
	theme.default_font_size = 17
	for type in ["Label","Button","OptionButton","LineEdit","CheckBox"]:
		theme.set_color("font_color",type,Color("edf6ff"))
	theme.set_color("font_uneditable_color","LineEdit",Color("abd1ec"))
	draft = row.duplicate(true)
	profile = Info.rules(spec)
	used = occupied.duplicate()
	accepted = save
	if profile.get("legacy_coach",false):
		var options := Settings.DEFAULT.duplicate()
		options.merge(draft.get("coach_options",Settings.saved()),true)
		draft.coach_options = options
	Info.ensure(draft,profile,used)
	shared = Info.formation(draft.get("formation",draft.get("coach_options",{})))
	initial_board = shared.duplicate()
	initial_board.origin_en = shared.get("origin_en",Info.Express.roman(shared.origin))
	initial_board.dest_en = shared.get("dest_en",Info.Express.roman(shared.dest))
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("172637")
	style.set_corner_radius_all(12)
	style.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel",style)
	var stack := VBoxContainer.new()
	stack.custom_minimum_size = Vector2(clampf(host.size.x-80,370,550),clampf(host.size.y-68,256,620))
	panel.add_child(stack)
	var title := _label(stack,"车体信息   /   "+spec.display_name)
	title.add_theme_font_size_override("font_size",19)
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(tabs)
	var local := _page("本车")
	var group := _page("全编组 · %d 辆"%count)
	_label(local,"%s    ·    %.2f m    ·    %d 位车号"%["机车" if spec.kind=="powered" else "车辆",spec.length_m,int(profile.digits)])
	var mode := _choice(local,"编号方式","mode",["随机 · 保存后保留","指定车号"],int(draft.body.mode=="fixed"))
	var number := _entry(local,"车号","number",draft.body.number)
	number.max_length = int(profile.digits)
	var redraw := _button(number.get_parent(),"重抽",_draw)
	number.editable = mode.selected==1
	redraw.disabled = number.editable
	mode.item_selected.connect(func(index):
		number.editable = index==1
		redraw.disabled = number.editable
		if index==0: _draw()
	)
	if profile.get("order",false):
		var order := SpinBox.new()
		order.min_value = 1
		order.max_value = 10 if profile.get("legacy_coach",false) else 99
		order.value = draft.body.order
		_row(local,"车厢顺序号").add_child(order)
		inputs.order = order
	if profile.get("technical_proof",false):
		_toggle(local,"显示技术参数及检修日期校样（待核实）","technical_proof",draft.body.get("technical_proof",false))
	if profile.get("legacy_coach",false):
		_choice(local,"车身涂装","paint",Settings.PAINTS,int(draft.coach_options.paint))
		var equipment := {"ac":"车顶空调 · 固定窗","fans":"客室吊扇","dynamo":"轴带发电机","open":"打开侧门（静态）"}
		for k in equipment: _toggle(local,equipment[k],k,draft.coach_options[k])
	if profile.get("board",false):
		var author := _label(local,"")
		author.modulate = Color("8cdddc")
		var board := _label(local,"")
		board.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var update := func():
			author.text = "全编组配属    "+shared.bureau+"    ·    "+shared.train
			board.text = "方向牌    "+shared.origin+"  —  "+shared.dest+"    /    "+("平贴" if shared.mount=="flat" else "凸起")
		update.call()
		tabs.tab_changed.connect(func(index):
			if index==0:
				_refresh()
				update.call()
		)
		_label(local,"修改配属和水牌请切换到「全编组」。")
	else:
		_label(local,"配属和水牌随编组保存。未设挂点的模型不贴牌。")
	_label(group,"以下设置同步至全编组，不允许单车覆盖。").modulate = Color("8cdddc")
	_choice(group,"所属局 / 段","bureau",Info.BUREAUS,Info.BUREAUS.find(shared.bureau))
	_choice(group,"版式","layout_id",Info.Express.LAYOUTS,int(shared.layout_id)).item_selected.connect(func(_i):debounce.start())
	_choice(group,"色带","band",["深蓝","红色","湖蓝"],int(shared.band)).item_selected.connect(func(_i):debounce.start())
	_choice(group,"方向牌","mount",["凸起 · 金属牌框","平贴 · 无框"],int(shared.mount=="flat"))
	preview.custom_minimum_size.y = 82
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	group.add_child(preview)
	_label(group,"多站用英文分号分隔，最多三行。")
	for key in ["origin","dest"]:
		var station := _entry(group,"始发站" if key=="origin" else "终到站",key,shared[key])
		var roman := _entry(group,"拼音",key+"_en",shared.get(key+"_en",Info.Express.roman(shared[key])))
		station.text_changed.connect(func(value): roman.text = Info.Express.roman(value))
	for key in ["left","right","train","next"]:
		_entry(group,{"left":"徽标左字","right":"徽标右字","train":"车次","next":"套跑车次"}[key],key,shared[key])
	_toggle(group,"显示套跑车次","relay",shared.relay).toggled.connect(func(on):debounce.start())
	debounce.one_shot = true
	debounce.wait_time = .2
	add_child(debounce)
	debounce.timeout.connect(_refresh)
	for field in inputs.values():
		if field is LineEdit and field!=number:
			field.text_changed.connect(func(_v):debounce.start())
	var footer := HBoxContainer.new()
	stack.add_child(footer)
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message.modulate = Color("ffcb87")
	message.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	footer.add_child(message)
	_button(footer,"取消",queue_free)
	_button(footer,"保存 · 编组同步",_save)
	_refresh()

func _draw() -> void:
	used[inputs.number.text] = true
	inputs.number.text = Info.draw(profile,used)

func _refresh() -> void:
	for key in ["origin","dest","origin_en","dest_en","left","right","train","next"]:
		shared[key] = inputs[key].text.strip_edges()
	shared.band = inputs.band.selected
	shared.layout_id = inputs.layout_id.selected
	shared.relay = inputs.relay.button_pressed
	shared.bureau = Info.BUREAUS[inputs.bureau.selected]
	shared.mount = "flat" if inputs.mount.selected==1 else "raised"
	message.text = Info.Express.validate(shared)
	preview.texture = null
	if message.text!="": return
	var image := Image.new()
	if image.load_svg_from_string(Info.Express.svg(shared),.75)==OK:
		preview.texture = ImageTexture.create_from_image(image)
	else: message.text = "水牌渲染失败"

func _save() -> void:
	_refresh()
	if message.text!="":
		tabs.current_tab = 1
		return
	var value: String = inputs.number.text.strip_edges()
	message.text = Info.check_number(value,profile)
	if message.text!="":
		tabs.current_tab = 0
		return
	draft.body.number = value
	draft.body.mode = "fixed" if inputs.mode.selected==1 else "random"
	if inputs.has("order"): draft.body.order = int(inputs.order.value)
	if inputs.has("technical_proof"): draft.body.technical_proof = inputs.technical_proof.button_pressed
	if inputs.has("paint"):
		draft.coach_options.paint = inputs.paint.selected
		for key in ["ac","fans","dynamo","open"]: draft.coach_options[key] = inputs[key].button_pressed
	Info.ensure(draft,profile)
	Info.propagate([draft],[0],shared)
	if (shared!=initial_board or tabs.current_tab==1) and not Info.remember_board(shared,board_store):
		message.text = "无法写入最近水牌设置"
		return
	accepted.call(draft)
	queue_free()
