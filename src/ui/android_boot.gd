extends CanvasLayer

const MAIN := "res://main.tscn"
const FACE = preload("res://src/ui/noto_sc.gd")
var caption := Label.new()
var percent := Label.new()
var fill := ColorRect.new()

func _ready() -> void:
	var paper := ColorRect.new()
	paper.color = Color.WHITE
	add_child(paper)
	paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var logo := TextureRect.new()
	logo.texture = preload("res://assets/branding/jhrail_logo_boot.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	paper.add_child(logo)
	logo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := VBoxContainer.new()
	paper.add_child(panel)
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	panel.offset_left = -340
	panel.offset_right = 340
	panel.offset_top = -126
	panel.offset_bottom = -55
	panel.add_theme_constant_override("separation",14)
	var line := HBoxContainer.new()
	panel.add_child(line)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for label in [caption,percent]:
		line.add_child(label)
		label.add_theme_font_override("font", FACE.at_weight(600))
		label.add_theme_font_size_override("font_size",24)
		label.add_theme_color_override("font_color",Color("173849"))
	var track := ColorRect.new()
	track.custom_minimum_size.y = 6
	track.color = Color("dfe8e8")
	panel.add_child(track)
	track.add_child(fill)
	fill.anchor_bottom = 1.0
	fill.color = Color("008675")
	_start.call_deferred()

func show_stage(title: String, value: int) -> void:
	caption.text = title
	percent.text = "%d%%" % value
	fill.anchor_right = value / 100.0
	print("[startup] ",value," ",title," ",Time.get_ticks_msec())
	await RenderingServer.frame_post_draw
	await get_tree().process_frame

func _start() -> void:
	# Hold the same resources until the main scene owns its preloads.
	var banks := []
	for entry in [["基础植被","treegen_library",0],["东亚植被","treegen_east_asia",8]]:
		await show_stage("正在加载" + str(entry[0]),entry[2])
		var bank := load("res://assets/%s.res" % entry[1])
		if bank == null:
			caption.text = "植被资源加载失败：" + str(entry[0])
			return
		banks.append(bank)
	await show_stage("正在加载主场景和界面资源",16)
	var scene := load(MAIN) as PackedScene
	if scene == null:
		caption.text = "主场景加载失败"
		return
	await show_stage("正在初始化模拟系统",52)
	var app := scene.instantiate()
	app.set_meta("startup_overlay",self)
	app.process_mode = Node.PROCESS_MODE_DISABLED
	get_tree().root.add_child(app)
	get_tree().current_scene = app
