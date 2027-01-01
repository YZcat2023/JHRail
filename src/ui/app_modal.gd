extends Control
class_name JHRailAppModal
## 应用内模态：透明点击拦截层 + 深色玻璃卡片，保持外围画面原亮度。
## 本项目的弹窗一律用它绘制，不弹引擎/系统原生窗口（AcceptDialog / ConfirmationDialog / FileDialog）。

const COL_TEXT := Color(0.975, 0.985, 1.0, 0.96)
const COL_MUTED := Color(0.92, 0.95, 0.98, 0.86)
const COL_FAINT := Color(0.87, 0.91, 0.95, 0.72)
const LOOK_CARD := {"tint": Color(0.055, 0.085, 0.12, 0.98), "alpha": 1.0, "radius": 22.0, "blur": 10.0, "border": 0.66, "sheen": 0.30, "desat": 0.0, "bright": 1.0, "refraction": 16.0, "dispersion": 0.0, "zoom": 0.020, "clarity": 1.0}
const LOOK_BTN := {"tint": Color(0.11, 0.17, 0.23, 0.96), "alpha": 1.0, "radius": 16.0, "blur": 6.0, "border": 0.58, "sheen": 0.26, "desat": 0.0, "bright": 1.0, "refraction": 9.0, "dispersion": 0.0, "zoom": 0.020, "clarity": 1.0}
const LOOK_BTN_PRIMARY := {"tint": Color(0.08, 0.33, 0.43, 0.97), "alpha": 1.0, "radius": 17.0, "blur": 7.0, "border": 0.78, "sheen": 0.34, "desat": 0.0, "bright": 1.0, "refraction": 10.0, "dispersion": 0.0, "zoom": 0.022, "clarity": 1.0}
const LOOK_BTN_DANGER := {"tint": Color(0.16, 0.04, 0.04, 0.30), "alpha": 1.0, "radius": 16.0, "blur": 5.0, "border": 0.62, "sheen": 0.26, "desat": 0.0, "bright": 1.0, "refraction": 8.0, "dispersion": 0.0, "zoom": 0.016, "clarity": 1.0}
const LOOK_ROW := {"tint": Color(0.10, 0.15, 0.21, 0.96), "alpha": 1.0, "radius": 13.0, "blur": 5.0, "border": 0.45, "sheen": 0.20, "desat": 0.0, "bright": 1.0, "refraction": 8.0, "dispersion": 0.0, "zoom": 0.016, "clarity": 1.0}
const IMAGE_EXT := ["png", "jpg", "jpeg", "webp", "bmp"]

signal closed

static var _fonts: JHRailHomeWidgets.Fonts
## 当前打开的应用内模态数量：主节点据此放行鼠标，避免画布把弹窗点击吞掉。
static var _open_count := 0

static func any_open() -> bool:
	return _open_count > 0

static func fonts() -> JHRailHomeWidgets.Fonts:
	if _fonts == null:
		_fonts = JHRailHomeWidgets.Fonts.new()
	return _fonts

var card: JHRailHomeWidgets.GlassPanel
var body: VBoxContainer
var title_label: Label
var host_ref: Control
var _closed := false
var _list: VBoxContainer
var _path_label: Label
var _dir := ""
var _picked := ""
var _use_btn: JHRailHomeWidgets.GlassButton
var _rows: Array = []
var _mode := "file"
var _exts: Array = []
var _name_edit: LineEdit
var _on_pick: Callable

static func label(text_value: String, size: int, color: Color, bold: bool = false, mono: bool = false, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text_value
	var f: Font = fonts().ui
	if mono:
		f = fonts().mono
	elif bold:
		f = fonts().bold
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", int(round(float(size) * 1.2)))
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0.02, 0.03, 0.05, 0.48))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

static func button(text_value: String, icon: String, w: float, h: float, look: Dictionary = LOOK_BTN, size: int = 13, rule: int = 17, pad: float = 10.0) -> JHRailHomeWidgets.GlassButton:
	var b := JHRailHomeWidgets.GlassButton.new(fonts())
	b.configure(text_value, icon, w, h, look, size, rule, pad)
	return b

## 输入框也用应用内样式：深色圆角底 + 项目字体，不跟系统主题走。
static func line_edit(placeholder: String, value: String, width: float = 280.0, max_len: int = 64) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text = value
	e.max_length = max_len
	e.custom_minimum_size = Vector2(width, 38.0)
	e.add_theme_font_override("font", fonts().ui)
	e.add_theme_font_size_override("font_size", 15)
	e.add_theme_color_override("font_color", COL_TEXT)
	e.add_theme_color_override("font_placeholder_color", COL_FAINT)
	e.add_theme_color_override("caret_color", COL_TEXT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.06, 0.42)
	sb.set_corner_radius_all(13)
	sb.set_border_width_all(1)
	sb.border_color = Color(0.72, 0.80, 0.92, 0.34)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	e.add_theme_stylebox_override("normal", sb)
	var foc: StyleBoxFlat = sb.duplicate()
	foc.border_color = Color(0.86, 0.93, 1.0, 0.72)
	e.add_theme_stylebox_override("focus", foc)
	return e

static func card_panel(look: Dictionary, mx: float, my: float) -> JHRailHomeWidgets.GlassPanel:
	var p := JHRailHomeWidgets.GlassPanel.new()
	p.apply_look(look)
	p.set_margins(mx, my)
	return p

## 在某个 Control 宿主上开一个应用内模态；同一宿主上的旧模态会被关掉。
static func open(host: Control, title_text: String, width: float = 560.0) -> JHRailAppModal:
	if host == null:
		return null
	for c in host.get_children():
		if c is JHRailAppModal:
			(c as JHRailAppModal).close()
	var modal := JHRailAppModal.new()
	_open_count += 1
	modal.host_ref = host
	modal.name = "AppModal"
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(modal)
	# 先入树再铺满：入树前设 anchors 会按 0 尺寸算偏移，弹窗会跑到宿主外面点不到。
	modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	modal._build(title_text, width)
	return modal

func _build(title_text: String, width: float) -> void:
	# The modal Control intercepts input. Only the card changes the picture.
	mouse_force_pass_scroll_events = false
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	card = card_panel(LOOK_CARD, 24.0, 20.0)
	if width > 0.0:
		var fit := func():
			card.custom_minimum_size.x = clampf(size.x - 20, 0, width)
		resized.connect(fit)
		fit.call()
	center.add_child(card)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	card.add_child(body)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	body.add_child(head)
	title_label = label(title_text, 17, COL_TEXT, true)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title_label)
	var close_btn := button("关闭", "", 96.0, 36.0, LOOK_ROW, 12, 15)
	close_btn.pressed.connect(close)
	head.add_child(close_btn)

func add_text(text_value: String, size: int = 13) -> Label:
	var l := label(text_value, size, COL_MUTED, false, false, true)
	body.add_child(l)
	return l

## items: [{"text": "删除", "danger": true, "callback": Callable}]
func add_buttons(items: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(row)
	for it in items:
		var d: Dictionary = it
		var look: Dictionary = LOOK_BTN_DANGER if bool(d.get("danger", false)) else (LOOK_BTN_PRIMARY if bool(d.get("primary", false)) else LOOK_BTN)
		var b := button(String(d.get("text", "确定")), String(d.get("icon", "")), float(d.get("width", 120.0)), 40.0, look, 13, 16)
		var cb: Callable = d.get("callback", Callable())
		if cb.is_valid():
			b.pressed.connect(cb)
		row.add_child(b)
	return row

func close() -> void:
	if _closed:
		return
	_closed = true
	for child in get_children():
		if child is JHRailAppModal:
			child.close()
	if JHRailAppModal._open_count > 0:
		JHRailAppModal._open_count -= 1
	if host_ref != null and is_instance_valid(host_ref) and get_parent() == host_ref:
		host_ref.remove_child(self)
	closed.emit()
	queue_free()

func is_open() -> bool:
	return not _closed and is_inside_tree() and visible

static func confirm(host: Control, title_text: String, message: String, ok_text: String,
		on_ok: Callable, danger: bool = false, cancel_text: String = "取消") -> JHRailAppModal:
	var modal := open(host, title_text, 560.0)
	if modal == null:
		return null
	modal.add_text(message)
	modal.add_buttons([
		{"text": cancel_text, "callback": modal.close},
		{"text": ok_text, "danger": danger, "primary": not danger, "callback": func():
			modal.close()
			if on_ok.is_valid():
				on_ok.call()},
	])
	return modal

static func prompt_text(host: Control, title_text: String, message: String, placeholder: String,
		initial: String, on_ok: Callable, ok_text: String = "确定", max_len: int = 48) -> JHRailAppModal:
	var modal := open(host, title_text, 560.0)
	if modal == null:
		return null
	modal.add_text(message)
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.text = initial
	edit.max_length = max_len
	edit.custom_minimum_size = Vector2(400.0, 40.0)
	edit.add_theme_font_override("font", JHRailAppModal.fonts().ui)
	edit.add_theme_font_size_override("font_size", 15)
	modal.body.add_child(edit)
	modal.add_buttons([
		{"text": "取消", "callback": modal.close},
		{"text": ok_text, "primary": true, "callback": func():
			var value := edit.text.strip_edges()
			modal.close()
			if value != "" and on_ok.is_valid():
				on_ok.call(value)},
	])
	edit.text_submitted.connect(func(t: String):
		var value := t.strip_edges()
		if value == "":
			return
		modal.close()
		if on_ok.is_valid():
			on_ok.call(value))
	edit.grab_focus.call_deferred()
	return modal

## 应用内选路径：mode = "file" / "dir" / "save"；filters 传扩展名数组（如 ["png","jpg"]）。
static func pick_path(host: Control, title_text: String, mode: String, exts: Array,
		on_pick: Callable, start_dir: String = "", default_name: String = "") -> JHRailAppModal:
	var modal := open(host, title_text, 680.0)
	if modal == null:
		return null
	modal._mode = mode
	modal._on_pick = on_pick
	modal._exts = []
	for e in exts:
		modal._exts.append(String(e).to_lower().trim_prefix("*."))
	modal._build_picker()
	if default_name != "" and modal._name_edit != null:
		modal._name_edit.text = default_name
	modal._populate(start_dir)
	return modal

func _build_picker() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	body.add_child(bar)
	var up := button("上一级", "", 104.0, 36.0, LOOK_ROW, 12, 15)
	up.pressed.connect(func():
		var parent := _dir.get_base_dir()
		if parent != "" and parent != _dir:
			_populate(parent))
	bar.add_child(up)
	var home_btn := button("主目录", "home", 96.0, 36.0, LOOK_ROW, 12, 15)
	home_btn.pressed.connect(func():
		var dir := OS.get_environment("USERPROFILE")
		if dir != "" and DirAccess.dir_exists_absolute(dir):
			_populate(dir))
	bar.add_child(home_btn)
	_path_label = label("", 11, COL_FAINT, false, true)
	_path_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_path_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_path_label.clip_text = true
	bar.add_child(_path_label)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var fit := func():
		scroll.custom_minimum_size.y = clampf(size.y - (278 if _mode == "save" else 220), 70, 320)
	resized.connect(fit)
	fit.call()
	body.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_list)
	if _mode == "save":
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 8)
		body.add_child(name_row)
		name_row.add_child(label("文件名", 12, COL_MUTED))
		_name_edit = LineEdit.new()
		_name_edit.custom_minimum_size = Vector2(360.0, 38.0)
		_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_row.add_child(_name_edit)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	footer.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(footer)
	var cancel := button("取消", "", 108.0, 40.0, LOOK_BTN, 13, 16)
	cancel.pressed.connect(close)
	footer.add_child(cancel)
	var ok_text := "保存到这里" if _mode == "save" else ("选用此目录" if _mode == "dir" else ("选用文件或目录" if _mode == "any" else "选用"))
	_use_btn = button(ok_text, "", 148.0, 40.0, LOOK_BTN_PRIMARY, 13, 16)
	_use_btn.pressed.connect(_commit_pick)
	footer.add_child(_use_btn)
	_update_use_state()

func _start_dir() -> String:
	var last := String(JHRailPrefs.load_data().get("pick_dir", ""))
	if last != "" and DirAccess.dir_exists_absolute(last):
		return last
	var home_dir := OS.get_environment("USERPROFILE")
	if home_dir != "" and DirAccess.dir_exists_absolute(home_dir):
		return home_dir
	return "C:/"

func _populate(dir_path: String) -> void:
	if _list == null or not is_instance_valid(_list):
		return
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_rows.clear()
	_picked = ""
	var key := dir_path.simplify_path().replace("\\", "/")
	if key.ends_with("/") and key.length() > 3:
		key = key.substr(0, key.length() - 1)
	if key == "":
		key = _start_dir()
	_dir = key
	if _path_label != null and is_instance_valid(_path_label):
		_path_label.text = key
	_update_use_state()
	var dir := DirAccess.open(key)
	if dir == null:
		_list.add_child(label("这个目录打不开。", 12, COL_MUTED))
		return
	var folders := PackedStringArray()
	var files := PackedStringArray()
	for d in dir.get_directories():
		if not String(d).begins_with("."):
			folders.append(String(d))
	for f in dir.get_files():
		var ext := String(f).get_extension().to_lower()
		if _mode != "dir" and not _exts.is_empty() and ext not in _exts:
			continue
		files.append(String(f))
	folders.sort()
	files.sort()
	for d in folders:
		var row := button(d, "book", 0.0, 34.0, LOOK_ROW, 12, 15)
		row.pressed.connect(_populate.bind(key.path_join(d)))
		_list.add_child(row)
	for f in files:
		var row := button(f, "", 0.0, 34.0, LOOK_ROW, 12, 15)
		row.pressed.connect(_select_file.bind(row, key.path_join(f)))
		_list.add_child(row)
		_rows.append(row)
	if folders.is_empty() and files.is_empty():
		_list.add_child(label("这个目录是空的。", 12, COL_MUTED))

func _select_file(row: JHRailHomeWidgets.GlassButton, path: String) -> void:
	_picked = path
	for r in _rows:
		if is_instance_valid(r):
			r.set_active(r == row)
	_update_use_state()

func _update_use_state() -> void:
	if _use_btn == null or not is_instance_valid(_use_btn):
		return
	if _mode == "dir" or _mode == "any":
		_use_btn.disabled = _dir == ""
	elif _mode == "save":
		_use_btn.disabled = _dir == "" or (_name_edit != null and _name_edit.text.strip_edges() == "")
	else:
		_use_btn.disabled = _picked == ""

func _commit_pick() -> void:
	var result := ""
	if _mode == "dir":
		result = _dir
	elif _mode == "any":
		result = _picked if _picked != "" else _dir
	elif _mode == "save":
		var name := _name_edit.text.strip_edges() if _name_edit != null else ""
		if name == "":
			return
		result = _dir.path_join(name)
	else:
		result = _picked
	if result == "":
		return
	JHRailPrefs.save_patch({"pick_dir": result.get_base_dir() if _mode != "dir" else result})
	var cb := _on_pick
	close()
	if cb.is_valid():
		cb.call(result)
