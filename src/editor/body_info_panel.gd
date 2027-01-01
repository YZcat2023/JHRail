extends ColorRect
## Commit both tabs atomically. Drafts never mutate the route or garage settings.
const Info = preload("res://src/train/body_info.gd")
const Settings = preload("res://assets/yz22_rebuilt/settings.gd")
var draft: Dictionary
var shared: Dictionary
var service_policy := ""
var initial_board: Dictionary
var board_store := Info.LAST_BOARD
var profile: Dictionary
var used: Dictionary
var accepted: Callable
var inputs := {}
var message := Label.new()
const Kit = preload("res://src/editor/editor_kit.gd")
var fonts := JHRailHomeWidgets.Fonts.new()
var preview := preload("res://plugins/direction_board/editable_board.gd").new()
var debounce := Timer.new()
var rendered_board := {}
var tabs := TabContainer.new()

func _button(parent: Control, title: String, action: Callable) -> Button:
	var button := Kit.PillButton.new(fonts)
	button.configure(title,title.begins_with("保存"))
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _label(parent: Control, value: String) -> Label:
	var text := Kit.make_label(fonts,value,14,Kit.COL_MUTED)
	parent.add_child(text)
	return text

func _page(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	Kit.style_scroll(scroll)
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
	var edit := Kit.make_line_edit(fonts,value,94,14)
	edit.name = key
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row(column,title).add_child(edit)
	inputs[key] = edit
	return edit

func _choice(column: Control, title: String, key: String, items: Array, index: int) -> OptionButton:
	var menu := OptionButton.new()
	menu.custom_minimum_size.y = 32
	menu.fit_to_longest_item = false
	menu.add_theme_font_override("font",fonts.ui)
	for state in ["normal","hover","pressed","focus"]:
		var focused: bool = state!="normal"
		menu.add_theme_stylebox_override(state,Kit.flat_style(Color(1,1,1,.10 if focused else .06),Color(1,1,1,.39 if focused else .19),10,11,4))
	for item in items: menu.add_item(item)
	menu.selected = index
	menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row(column,title).add_child(menu)
	inputs[key] = menu
	return menu

func _color_picker(row: Control, key: String, title: String, base: String) -> void:
	_label(row,title)
	var picker := ColorPickerButton.new()
	picker.name = key
	picker.edit_alpha = false
	picker.custom_minimum_size = Vector2(56,30)
	var shown := Info.Express.service_board(shared,service_policy)
	picker.color = Color.from_string(str(shown.get(key,base)),Color(base))
	if key=="band_color" and service_policy in ["green_only","red_blue"]:
		picker.disabled = true
		picker.tooltip_text = "色带由服务等级决定"
	if not picker.disabled: picker.tooltip_text = "点击选择"+title+"颜色"
	row.add_child(picker)
	inputs[key] = picker
	var hex := _label(row,"#"+picker.color.to_html(false).to_upper())
	picker.color_changed.connect(func(value: Color):
		var code := "#"+value.to_html(false)
		hex.text = code.to_upper()
		var default_color := Info.Express.preset(Info.Express.service_board(shared,service_policy)) if key=="band_color" else Info.Express.PAPER
		if code==default_color: shared.erase(key)
		else: shared[key] = code
		if debounce.is_inside_tree(): debounce.start()
	)

func _reset_color(key: String, value: String) -> void:
	var picker: ColorPickerButton = inputs[key]
	picker.color = Color(value)
	picker.color_changed.emit(picker.color)

func _toggle(column: Control, title: String, key: String, value: bool) -> CheckBox:
	var toggle := CheckBox.new()
	toggle.text = title
	toggle.button_pressed = value
	column.add_child(toggle)
	inputs[key] = toggle
	return toggle

func open(host: Control, spec: VehicleSpec, source: Dictionary, count: int, occupied: Dictionary, save: Callable) -> void:
	name = "BodyInfoPanel"
	color = Color(0.02,0.035,0.06,.76)
	host.add_child(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Theme.new()
	theme.default_font = fonts.ui
	theme.default_font_size = 14
	for type in ["Label","Button","OptionButton","LineEdit","CheckBox"]:
		theme.set_color("font_color",type,Color("edf6ff"))
	theme.set_color("font_uneditable_color","LineEdit",Color("abd1ec"))
	draft = source.duplicate(true)
	profile = Info.rules(spec)
	var fixed := str(draft.get("_fixed_bureau",profile.get("fixed_bureau","")))
	draft.erase("_fixed_bureau")
	used = occupied.duplicate()
	accepted = save
	if profile.get("legacy_coach",false):
		var options := Settings.DEFAULT.duplicate()
		options.merge(draft.get("coach_options",Settings.saved()),true)
		draft.coach_options = options
	Info.ensure(draft,profile,used)
	shared = Info.formation(draft.get("formation",draft.get("coach_options",{})))
	if not fixed.is_empty(): shared.bureau = fixed
	service_policy = str(profile.get("service_policy",""))
	initial_board = shared.duplicate()
	initial_board.origin_en = shared.get("origin_en",Info.Express.roman(shared.origin))
	initial_board.dest_en = shared.get("dest_en",Info.Express.roman(shared.dest))
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := Kit.make_glass_panel(center,Kit.LOOK_PANEL,19,16)
	var stack := Kit.make_vbox(panel,8)
	stack.custom_minimum_size = Vector2(clampf(host.size.x-72,326,676),clampf(host.size.y-68,230,490))
	var heading := Kit.make_hbox(stack,10)
	heading.add_child(Kit.make_label(fonts,"车体信息",21,Kit.COL_TEXT,true))
	heading.add_child(Kit.make_spacer())
	heading.add_child(Kit.make_chip_label(fonts,spec.model_name))
	var compact := host.size.y<480 and host.size.x>=540
	var bar := Kit.make_hbox(heading if compact else stack,6)
	var pages := []
	for title in ["本车","全编组 · %d 辆"%count]:
		var index := pages.size()
		var pill := Kit.PillButton.new(fonts)
		pill.configure(title,index==0)
		pill.pressed.connect(func(): tabs.current_tab = index)
		bar.add_child(pill)
		pages.append(pill)
	tabs.tabs_visible = false
	tabs.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	tabs.tab_changed.connect(func(index):
		for i in pages.size(): pages[i].set_active(i==index)
		preview.finish()
	)
	Kit.make_divider(stack)
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(tabs)
	var local := _page("本车")
	var group := _page("全编组")
	_label(local,"%s    ·    %.2f m    ·    %d 位车号"%[spec.display_name,spec.length_m,int(profile.digits)])
	var mode := _choice(local,"编号方式","mode",["随机 · 保存后保留","指定车号"],int(draft.body.mode=="fixed"))
	var number := _entry(local,"车号","number",draft.body.number)
	number.max_length = int(profile.digits)
	var redraw := _button(number.get_parent(),"重抽",_redraw_number)
	number.editable = mode.selected==1
	redraw.disabled = number.editable
	mode.item_selected.connect(func(index):
		number.editable = index==1
		redraw.disabled = number.editable
		if index==0: _redraw_number()
	)
	if spec.id in ["syz25b","syz25b_bj"]:
		_toggle(local,"端面电器盒 · 两端对称","end_boxes",draft.body.get("end_boxes",spec.id=="syz25b_bj"))
		_toggle(local,"侧墙加强筋","side_ribs",draft.body.get("side_ribs",false))
		if spec.id=="syz25b_bj":
			_choice(local,"双扇门外观","door_finish",["按车号随机","橙红色","贯通腰带","银色金属"],int(draft.body.get("door_finish",0)))
	if profile.get("weathering",false):
		var row := _row(local,"旧化程度")
		var slider := HSlider.new()
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.value = roundf(100.*float(draft.body.get("weathering",.5)))
		row.add_child(slider)
		inputs.weathering = slider
		var readout := _label(row,"%d%%"%slider.value)
		readout.custom_minimum_size.x = 50
		slider.value_changed.connect(func(value): readout.text = "%d%%"%value)
		if profile.get("lighting",false):
			_toggle(local,"客室照明 · 日落后自动开启","lighting",draft.body.get("lighting",true))
	if profile.get("legacy_coach",false):
		_choice(local,"车身涂装","paint",Settings.PAINTS,int(draft.coach_options.paint))
		var equipment := {"ac":"车顶空调 · 固定窗","fans":"客室吊扇","dynamo":"轴带发电机","open":"打开侧门（静态）"}
		for k in equipment: _toggle(local,equipment[k],k,draft.coach_options[k])
	var intro := Kit.make_hbox(group)
	intro.add_child(Kit.make_label(fonts,"直接点击水牌上的文字编辑",14,Kit.COL_ACCENT,true))
	intro.add_child(Kit.make_spacer())
	_button(intro,"对调两侧",_swap)
	preview.custom_minimum_size.y = clampf(stack.custom_minimum_size.x*.1875,68,127)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	group.add_child(preview)
	var colors := HFlowContainer.new()
	colors.add_theme_constant_override("h_separation",16)
	group.add_child(colors)
	_color_picker(Kit.make_hbox(colors,6),"paper_color","底板",Info.Express.PAPER)
	var shown := Info.Express.service_board(shared,service_policy)
	_color_picker(Kit.make_hbox(colors,6),"band_color","拼音色带",Info.Express.preset(shown))
	_button(colors,"恢复预设",func():
		_reset_color("paper_color",Info.Express.PAPER)
		if service_policy!="green_only":
			shared.erase("band_color")
			shared.erase("band_explicit")
			shared.band=0
			var reset := Info.Express.service_board(shared,service_policy)
			inputs.band.selected=reset.band
			_reset_color("band_color",Info.Express.preset(reset))
		_refresh()
	)
	var controls := Kit.make_vbox(Kit.make_card(group,10,8),7)
	var bureau := _entry(controls,"所属局 / 段","bureau",shared.bureau)
	bureau.editable = fixed.is_empty()
	bureau.placeholder_text = "手动输入，如呼局包段"
	if profile.get("order",false) or count>1:
		var row := _row(controls,"编组起始号")
		var order := SpinBox.new()
		order.min_value = 1
		order.max_value = 99
		order.value = int(shared.get("first_order",1))
		inputs.order = order
		row.add_child(order)
		_label(row,"按客车顺序自动递增")
	_choice(controls,"安装方式","mount",["凸起 · 金属牌框","平贴 · 无框"],int(shared.mount=="flat"))
	_choice(controls,"版式","layout_id",Info.Express.LAYOUTS,int(shared.layout_id)).item_selected.connect(_layout_changed)
	var service_options := Info.Express.SERVICE_LEVELS
	var service_current := Info.Express.service_level(shared)
	var service := _choice(controls,"服务等级","service_level",service_options,service_options.find(service_current))
	service.item_selected.connect(func(i):
		preview.finish()
		shared.service_level = service_options[i]
		shared.erase("mark_explicit")
		Info.Express.apply_service_marks(shared)
		inputs.left.text = shared.left
		inputs.right.text = shared.right
		shared.band = Info.Express.SERVICE_TO_BAND[service_options[i]]
		shared.erase("band_color")
		shared.band_explicit = false
		var resolved := Info.Express.service_board(shared,service_policy)
		inputs.band.selected = resolved.band
		_reset_color("band_color",Info.Express.preset(resolved))
		_refresh()
	)
	var band := _choice(controls,"色带","band",Info.Express.BAND_NAMES,int(shown.band))
	band.disabled = service_policy=="green_only"
	if service_policy=="red_blue":
		for i in range(2,band.item_count): band.set_item_disabled(i,true)
	band.item_selected.connect(func(i):
		if band.disabled or band.is_item_disabled(i): return
		shared.erase("band_color")
		shared.band_explicit = true
		shared.band = i
		_reset_color("band_color",Info.Express.preset(shared))
		_refresh()
	)
	_toggle(controls,"显示套跑车次","relay",shared.relay).toggled.connect(func(on):_refresh())
	var repairs := Kit.make_vbox(Kit.make_card(group,10,8),7)
	_toggle(repairs,"显示技术参数及检修标记","technical_proof",shared.get("technical_proof",true))
	var record: Dictionary = shared.get("inspection",Info.inspection(shared))
	_label(repairs,"检修日期（年.月）                              检修地点")
	for i in 2:
		var line := Kit.make_hbox(repairs,5)
		_label(line,"上栏" if i==0 else "下栏")
		for j in 3:
			var key := "site%d"%i if j==2 else "date%d"%(2*i+j)
			var field := Kit.make_line_edit(fonts,record.places[i] if j==2 else record.dates[2*i+j],58,14)
			field.placeholder_text = "地点" if j==2 else "年.月"
			field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.add_child(field)
			inputs[key] = field
	bureau.text_changed.connect(func(value):
		var places: Array = Info.BUREAUS.get(value.strip_edges(),["",""])
		for i in 2:
			var field: LineEdit = inputs["site%d"%i]
			if not field.has_meta("manual"): field.text = places[i]
	)
	for i in 2:
		var site: LineEdit = inputs["site%d"%i]
		if shared.has("inspection"): site.set_meta("manual",true)
		site.text_changed.connect(func(_value):site.set_meta("manual",true))
	var details := Kit.make_vbox(group)
	details.visible = false
	var expand := _button(group,"展开文字字段",func():details.visible=not details.visible)
	expand.pressed.connect(func():expand.text = "收起文字字段" if details.visible else "展开文字字段")
	group.move_child(expand,details.get_index())
	_label(details,"多站用英文分号分隔，最多三行。")
	for key in ["origin","dest"]:
		var station := _entry(details,"始发站" if key=="origin" else "终到站",key,shared[key])
		var roman := _entry(details,"拼音",key+"_en",shared.get(key+"_en",Info.Express.roman(shared[key])))
		station.text_changed.connect(func(value): roman.text = Info.Express.roman(value))
	for key in ["left","right","train","next"]:
		_entry(details,{"left":"徽标左字","right":"徽标右字","train":"车次","next":"套跑车次"}[key],key,shared[key])
	preview.bind(inputs,shared)
	debounce.one_shot = true
	debounce.wait_time = .22
	add_child(debounce)
	debounce.timeout.connect(_refresh)
	for key in ["origin","dest","origin_en","dest_en","left","right","train","next","bureau"]:
		var field: LineEdit = inputs[key]
		if field != null:
			field.text_changed.connect(func(_v):debounce.start())
	Kit.make_divider(stack)
	var footer := HBoxContainer.new()
	stack.add_child(footer)
	message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	message.modulate = Color("ffcb87")
	message.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	footer.add_child(message)
	_button(footer,"取消",queue_free)
	_button(footer,"保存 · 编组同步",_save)
	_refresh()

func _redraw_number() -> void:
	used[inputs.number.text] = true
	inputs.number.text = Info.draw(profile,used)

func _swap() -> void:
	preview.finish()
	for suffix in ["","_en"]:
		var first: LineEdit = inputs["origin"+suffix]
		var last: LineEdit = inputs["dest"+suffix]
		var tmp := first.text
		first.text = last.text
		last.text = tmp
	_refresh()

func _layout_changed(index: int) -> void:
	preview.finish()
	if index==Info.Express.STACKED:
		inputs.relay.button_pressed = true
	_refresh()

func _preview_incomplete(index: int) -> void:
	if index==Info.Express.STACKED:
		var sample := shared.duplicate()
		var key := "dest" if ";" in sample.dest else "origin"
		if not ";" in sample[key]:
			sample[key] += ";站"
			sample[key+"_en"] += ";"
		_render_board(sample)
	elif index in [1,2]:
		# Show the empty target slots immediately instead of requiring a valid
		# multi-stop string before the user can click the second station.
		var draft_board := shared.duplicate()
		for k in ["origin","dest"]:
			if k=="dest" and index==1: continue
			if not ";" in draft_board[k]:
				draft_board[k] += ";站"
				draft_board[k+"_en"] += ";"
		_render_board(draft_board)

func _refresh() -> void:
	debounce.stop()
	for key in ["origin","dest","origin_en","dest_en","left","right","train","next"]:
		shared[key] = inputs[key].text.strip_edges()
	var pair: Array = Info.Express.SERVICE_TO_MARK[shared.service_level]
	if [shared.left,shared.right]!=pair: shared.mark_explicit = true
	else: shared.erase("mark_explicit")
	shared.layout_id = inputs.layout_id.selected
	shared.relay = inputs.relay.button_pressed
	shared.bureau = inputs.bureau.text.strip_edges()
	shared.mount = "flat" if inputs.mount.selected==1 else "raised"
	message.text = Info.Express.validate(shared)
	if shared.left.length() not in [1,2] or shared.left.length()!=shared.right.length():
		message.text = "徽标左右请各填一个字或各填两个字"
	if shared.bureau.is_empty(): message.text = "请填写所属局 / 段"
	for ch in shared.bureau:
		if not preload("res://src/ui/noto_sc.gd").FACE.has_char(ch.unicode_at(0)):
			message.text = "配属缺少字形："+ch
			break
	message.tooltip_text = message.text
	if message.text!="":
		_preview_incomplete(shared.layout_id)
		return
	_render_board(shared)

func _render_board(value: Dictionary) -> void:
	var board := Info.Express.service_board(value,service_policy)
	if board == rendered_board and preview.texture != null: return
	var code := Info.Express.svg(board)
	if code.is_empty(): return
	var image := Image.new()
	if image.load_svg_from_string(code,1.25)==OK:
		preview.texture = ImageTexture.create_from_image(image)
		rendered_board = board.duplicate(true)
	else: message.text = "水牌渲染失败"

func _save_inspection() -> String:
	var record := {"dates":[],"places":[]}
	for i in 4:
		var date: String = inputs["date%d"%i].text.strip_edges()
		var parts := date.split(".")
		if parts.size()!=2 or parts[0].length() not in [2,4] or parts[1].length() not in [1,2] or not (parts[0]+parts[1]).is_valid_int() or date.contains("-") or date.contains("+") or int(parts[1])<1 or int(parts[1])>12:
			inputs["date%d"%i].grab_focus()
			return "检修日期请填年.月，例如 07.11 或 2026.11"
		record.dates.append(parts[0]+"."+parts[1].pad_zeros(2))
	for i in 2:
		var site: String = inputs["site%d"%i].text.strip_edges()
		for ch in site:
			if not preload("res://src/ui/noto_sc.gd").FACE.has_char(ch.unicode_at(0)):
				return "检修地点缺少字形："+ch
		record.places.append(site)
	shared.technical_proof = inputs.technical_proof.button_pressed
	if record==Info.inspection(shared): shared.erase("inspection")
	else: shared.inspection = record
	return ""

func _save() -> void:
	preview.finish()
	_refresh()
	if message.text.is_empty(): message.text = _save_inspection()
	if message.text!="" or preview.texture==null:
		tabs.current_tab = 1
		return
	var value: String = inputs.number.text.strip_edges()
	var number_error := Info.check_number(value,profile)
	if number_error!="":
		tabs.current_tab = 0
		message.text = number_error
		message.tooltip_text = message.text
		return
	draft.body.erase("deck_class")
	if inputs.has("door_finish"): draft.body.door_finish = inputs.door_finish.selected
	for option in ["end_boxes","side_ribs"]:
		if inputs.has(option): draft.body[option] = inputs[option].button_pressed
	draft.body.number = value
	draft.body.mode = "fixed" if inputs.mode.selected==1 else "random"
	if inputs.has("order"):
		shared.first_order = int(inputs.order.value)
		if profile.get("order",false) and not draft.has("rail_s"): draft.body.order = shared.first_order
	draft.body.erase("technical_proof")
	if inputs.has("weathering") and (draft.body.has("weathering") or inputs.weathering.value!=50):
		draft.body.weathering = inputs.weathering.value/100.
	if inputs.has("lighting"): draft.body.lighting = inputs.lighting.button_pressed
	if inputs.has("paint"):
		draft.coach_options.paint = inputs.paint.selected
		for key in ["ac","fans","dynamo","open"]: draft.coach_options[key] = inputs[key].button_pressed
	Info.ensure(draft,profile)
	Info.propagate([draft],[0],shared)
	if (Info.board_data(shared)!=Info.board_data(initial_board) or tabs.current_tab==1) and not Info.remember_board(shared,board_store):
		message.text = "无法写入最近水牌设置"
		return
	accepted.call(draft)
	queue_free()
