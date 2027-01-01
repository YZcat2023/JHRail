class_name JHRailHome
extends CanvasLayer
## 毛玻璃首页：独立于旧 HUD 的 CanvasLayer，只负责首页与首页里的线路/车辆/插件/联机/设置子页。
## - 左侧四个圆角磨砂玻璃方块：线路 / 车辆 / 插件管理 / 联机，点击时播放三维透视摆动；
## - 右上角齿轮打开设置；背景是当前加载环线与最近使用的编组（例如 SS1）；
## - 所有卡片、按钮、开关与车辆页控件都使用圆角灰色毛玻璃底面。

const PAGE_META := {
	"routes": {"title": "线路", "subtitle": "选择已安装的线路。"},
	"vehicles": {"title": "车辆"},
	"network": {"title": "联机", "subtitle": "接入中继：按住说话，对方列车实时在线路上行驶。"},
	"settings": {"title": "设置", "subtitle": "画质、机车操作快捷键、首页展示、触屏面板与快捷入口。"},
	"tutorial": {"title": "教程", "subtitle": "检修库的视角、快进与横幅编辑。"},
}
const TILE_ORDER := ["routes", "vehicles", "plugins", "network"]
const QUALITY_AA_LABELS := {"off": "关闭", "fxaa": "FXAA", "smaa": "SMAA", "msaa2": "MSAA 2×", "msaa4": "MSAA 4×", "msaa8": "MSAA 8×", "taa": "TAA"}
const MOTION_SHUTTERS := {0: "关", 240: "1/240 秒", 120: "1/120 秒", 60: "1/60 秒"}
const MOTION_PERSISTENCE := {0: "关", 12: "自然", 22: "明显"}
const ROUTE_NOTES := {
	"default": "3 公里单线，西埠站经柳塘站至石岙站。",
	"chengyu_1999": "连续曲线更紧凑，沿线景物更密，适合检验小半径通过。",
	"guangnan_2001": "舒缓的南方晨光线，适合晴天、阵雨与黄昏长时间巡航。",
}
const COL_TEXT := Color(0.975, 0.985, 1.0, 0.96)
const COL_MUTED := Color(0.92, 0.95, 0.98, 0.86)
const COL_FAINT := Color(0.87, 0.91, 0.95, 0.72)
const COL_ACCENT := Color(0.79, 0.90, 1.0, 0.97)
const COL_WARN := Color(1.0, 0.72, 0.64, 0.96)
# 磨砂玻璃：表面本身接近全覆盖（alpha 高）才能用模糊后的屏幕替换背景；
# 通透感与白度由 tint 的混合比例（tint.a）控制，而不是把背景重新露出来。
const LOOK_TILE := {"tint": Color(1.0, 1.0, 1.0, 0.0), "alpha": 1.0, "blur": 0.0, "border": 0.95, "sheen": 0.50, "desat": 0.0, "bright": 1.0, "refraction": 30.0, "dispersion": 0.0, "zoom": 0.20, "clarity": 1.0}
const LOOK_TILE_GEAR := {"tint": Color(1.0, 1.0, 1.0, 0.0), "alpha": 1.0, "blur": 0.0, "border": 0.95, "sheen": 0.48, "desat": 0.0, "bright": 1.0, "refraction": 10.0, "dispersion": 0.0, "zoom": 0.12, "clarity": 1.0}
const LOOK_PANEL := {"tint": Color(0.03, 0.04, 0.06, 0.24), "alpha": 1.0, "blur": 8.0, "border": 0.60, "sheen": 0.30, "desat": 0.0, "bright": 1.0, "refraction": 22.0, "dispersion": 0.0, "zoom": 0.030, "clarity": 1.0}
const LOOK_CARD := {"tint": Color(0.03, 0.04, 0.06, 0.18), "alpha": 1.0, "radius": 20.0, "blur": 6.0, "border": 0.50, "sheen": 0.24, "desat": 0.0, "bright": 1.0, "refraction": 12.0, "dispersion": 0.0, "zoom": 0.022, "clarity": 1.0}
const LOOK_BLOCK := {"tint": Color(0.03, 0.04, 0.06, 0.16), "alpha": 1.0, "radius": 16.0, "blur": 6.0, "border": 0.45, "sheen": 0.20, "desat": 0.0, "bright": 1.0, "refraction": 9.0, "dispersion": 0.0, "zoom": 0.018, "clarity": 1.0}
const LOOK_BTN := {"tint": Color(0.03, 0.04, 0.06, 0.20), "alpha": 1.0, "radius": 16.0, "blur": 6.0, "border": 0.58, "sheen": 0.26, "desat": 0.0, "bright": 1.0, "refraction": 9.0, "dispersion": 0.0, "zoom": 0.020, "clarity": 1.0}
const LOOK_BTN_PRIMARY := {"tint": Color(0.05, 0.07, 0.10, 0.34), "alpha": 1.0, "radius": 17.0, "blur": 7.0, "border": 0.78, "sheen": 0.34, "desat": 0.0, "bright": 1.0, "refraction": 10.0, "dispersion": 0.0, "zoom": 0.022, "clarity": 1.0}
const LOOK_SMALL := {"tint": Color(0.03, 0.04, 0.06, 0.16), "alpha": 1.0, "radius": 13.0, "blur": 5.0, "border": 0.45, "sheen": 0.20, "desat": 0.0, "bright": 1.0, "refraction": 8.0, "dispersion": 0.0, "zoom": 0.016, "clarity": 1.0}
const LOOK_BTN_DANGER := {"tint": Color(0.16, 0.04, 0.04, 0.30), "alpha": 1.0, "radius": 16.0, "blur": 5.0, "border": 0.62, "sheen": 0.26, "desat": 0.0, "bright": 1.0, "refraction": 8.0, "dispersion": 0.0, "zoom": 0.016, "clarity": 1.0}
var main_ref = null
var fonts: JHRailHomeWidgets.Fonts
var root: Control
var backdrop: ColorRect
var backdrop_mat: ShaderMaterial
var tiles: Dictionary = {}
var gear_tile: JHRailHomeWidgets.HomeTile
var tutorial_btn: JHRailHomeWidgets.GlassButton
var page_panel: JHRailHomeWidgets.GlassPanel
const VehicleGallery := preload("res://src/ui/vehicle_gallery.gd")
const LoadTransition := preload("res://src/ui/load_transition.gd")
var vehicle_gallery: VehicleGallery
var garage_transition: JHRailLoadTransition
var home_margin: MarginContainer
var page_host: VBoxContainer
var _drive_quality: Control
var _drive_scroll: ScrollContainer
var _drive_body: VBoxContainer
var _back_quit := true
var tile_center: CenterContainer
var tile_grid: GridContainer
var _group_yaw := deg_to_rad(16.0)
var _group_pitch := 0.0
var _group_dist := 1000.0
var _group_fit := 1.0
var _group_center := Vector2.ZERO
var _group_side := 300.0
var _group_gap := 18.0
var _hovered_home_tile: JHRailHomeWidgets.HomeTile = null
var home_dock: JHRailHomeWidgets.GlassPanel
var dock_kicker: Label
var dock_code: Label
var dock_meta: Label
var dock_route: Label
var dock_enter: JHRailHomeWidgets.GlassButton
var brand_sub: Label
var page := ""
var plugin_subtab := "content"
var notice := ""
var _is_open := false
var _saved_hud_visible := true
var _capture_action := ""
var _shortcut_buttons: Dictionary = {}
var _fallback_bindings: JHRailKeyBindings
var _recent_short := "SS1"
var _recent_code := JHCatalog.vehicle_code()
var _recent_number := "559次"
var _recent_route_name := "DEFAULT"

func setup(p_main = null) -> void:
	main_ref = p_main
	layer = 30
	fonts = JHRailHomeWidgets.Fonts.new()
	_fallback_bindings = JHRailKeyBindings.new()
	_capture_action = ""
	_build_ui()
	_refresh_display_state()
	root.visible = false
	_is_open = false
	if not get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.connect(_on_viewport_size_changed)
	_on_viewport_size_changed()

func is_open() -> bool:
	return _is_open

func current_page() -> String:
	return page

func open_home() -> void:
	close_drive_quality()
	if _is_open:
		refresh_state()
		return
	if main_ref != null:
		if main_ref.hud != null:
			main_ref.hud.set_overlay_visible(false)
			main_ref.hud.set_weather_panel_visible(false)
			_saved_hud_visible = main_ref.hud.root.visible if main_ref.hud.root != null else true
			main_ref.hud.set_root_visible(false)
	root.visible = true
	_is_open = true
	notice = ""
	_refresh_display_state()
	show_page("")
	_apply_showcase_camera()

func close_home() -> void:
	if not _is_open:
		return
	_remember_consist()
	_root_leave_showcase()
	if main_ref != null:
		main_ref.set_hud_visible(_saved_hud_visible)
	root.visible = false
	_is_open = false
	show_page("")

func enter_driving() -> void:
	if main_ref != null and main_ref.has_method("prepare_driving") and not main_ref.prepare_driving():
		notice = "没有可接管的机车领头编组，请在线路编辑器检查车辆"
		if page != "":
			_build_page()
		elif dock_meta != null:
			dock_meta.text = notice
		return
	close_home()
	# 进入驾驶强制显示 HUD：首页打开时保存的可见性可能正好是隐藏（例如用过编辑器或 HUD 快捷键），
	# 原样恢复会让仪表盘与控制控件不出现。
	if main_ref != null:
		main_ref.set_hud_visible(true)

func refresh_state() -> void:
	_refresh_display_state()
	if _is_open and page != "" and page != "vehicles":
		_build_page()

func show_page(page_id: String) -> void:
	if page_id != "" and not PAGE_META.has(page_id):
		return
	page = page_id
	_capture_action = ""
	notice = ""
	_update_nav_state()
	# 车库独占首页，返回时销毁独立世界；不切驾驶镜头、不重排运行编组。
	var vehicles := page == "vehicles"
	home_margin.visible = not vehicles
	backdrop.visible = not vehicles
	page_panel.visible = page != "" and not vehicles
	home_dock.visible = page == ""
	if vehicles:
		_set_hover_tile(null)
		if vehicle_gallery == null:
			_open_garage()
		return
	_dismiss_garage_transition()
	if vehicle_gallery != null:
		root.remove_child(vehicle_gallery)
		vehicle_gallery.queue_free()
		vehicle_gallery = null
	if page != "":
		_build_page()

## 进入车库：先挂扁平风过场（一条两端淡出的灰线 + 编组里已烘好的侧视缩略图），
## 车库同步建好垫在过场下面，过场播完后自己淡出。
func _open_garage() -> void:
	var catalog := VehicleRegistry.catalog()
	garage_transition = LoadTransition.new()
	garage_transition.name = "GarageLoadTransition"
	add_child(garage_transition)
	garage_transition.play("garage", catalog, "正在进入检修库", "")
	# 先把过场真正画到屏幕上，再建车库：手机上车库要建几百毫秒，先建就会“先闪出车库再补过场”。
	await get_tree().process_frame
	await get_tree().process_frame
	if page != "vehicles" or vehicle_gallery != null or garage_transition == null \
			or not is_instance_valid(garage_transition):
		return
	vehicle_gallery = VehicleGallery.new()
	root.add_child(vehicle_gallery)
	vehicle_gallery.setup(self, catalog)
	garage_transition.finish()

func _dismiss_garage_transition() -> void:
	if garage_transition != null and is_instance_valid(garage_transition):
		garage_transition.dismiss()
	garage_transition = null

func _input(event: InputEvent) -> void:
	if _drive_quality != null:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			close_drive_quality()
			get_viewport().set_input_as_handled()
		return
	if not _is_open:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		if _capture_action != "":
			_handle_shortcut_capture(ke)
			get_viewport().set_input_as_handled()
			return
		if ke.keycode == KEY_ESCAPE and page != "":
			show_page("")
			get_viewport().set_input_as_handled()

func _on_enter_home() -> void:
	open_home()


func _build_ui() -> void:
	root = Control.new()
	root.name = "HomeRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	backdrop = ColorRect.new()
	backdrop.name = "HomeBackdrop"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop_mat = ShaderMaterial.new()
	backdrop_mat.shader = load("res://src/ui/home_backdrop.gdshader")
	backdrop.material = backdrop_mat
	root.add_child(backdrop)

	var margin := MarginContainer.new()
	home_margin = margin
	margin.name = "HomeMargin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 46)
	margin.add_theme_constant_override("margin_right", 46)
	margin.add_theme_constant_override("margin_top", 30)
	margin.add_theme_constant_override("margin_bottom", 28)
	root.add_child(margin)

	var columns := HBoxContainer.new()
	columns.name = "HomeColumns"
	columns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	columns.add_theme_constant_override("separation", 0)
	margin.add_child(columns)

	var left := VBoxContainer.new()
	left.name = "HomeLeft"
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.0
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_theme_constant_override("separation", 0)
	columns.add_child(left)

	var brand := VBoxContainer.new()
	brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand.add_theme_constant_override("separation", 1)
	left.add_child(brand)
	var title := _make_label("JHRail", 38, COL_TEXT, true)
	title.name = "BrandTitle"
	brand.add_child(title)
	brand_sub = _make_label("铁路模拟", 13, COL_MUTED)
	brand_sub.name = "BrandSub"
	brand.add_child(brand_sub)

	tile_center = CenterContainer.new()
	tile_center.name = "HomeTileCenter"
	tile_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tile_center.mouse_filter = Control.MOUSE_FILTER_STOP
	tile_center.gui_input.connect(_on_tile_area_gui_input)
	tile_center.mouse_exited.connect(_on_tile_area_mouse_exited)
	left.add_child(tile_center)

	tile_grid = GridContainer.new()
	tile_grid.name = "HomeTiles"
	tile_grid.columns = 2
	tile_grid.add_theme_constant_override("h_separation", 18)
	tile_grid.add_theme_constant_override("v_separation", 18)
	tile_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile_center.add_child(tile_grid)

	var defs := [
		{"id": "routes", "label": "线路", "icon": "route", "swing": -1.0},
		{"id": "vehicles", "label": "车辆", "icon": "train", "swing": 1.0},
		{"id": "plugins", "label": "插件管理", "icon": "folder", "swing": -1.0},
		{"id": "network", "label": "联机", "icon": "network", "swing": 1.0},
	]
	for d in defs:
		var tile := JHRailHomeWidgets.HomeTile.new(fonts)
		tile.name = "Tile_" + String(d["id"])
		tile.custom_minimum_size = Vector2(300.0, 300.0)
		tile.configure(String(d["icon"]), String(d["label"]), float(d["swing"]), LOOK_TILE)
		# 四块作为一个整体参与同一透视：鼠标由 HomeTileCenter 统一反投影命中，避免透视后矩形错位。
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.activated.connect(_on_tile_activated.bind(String(d["id"])))
		tile_grid.add_child(tile)
		tiles[String(d["id"])] = tile

	var foot := _make_label("DEFAULT · 本地运行", 11, COL_FAINT)
	foot.name = "HomeFoot"
	left.add_child(foot)

	var right := Control.new()
	right.name = "HomeRight"
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	columns.add_child(right)

	gear_tile = JHRailHomeWidgets.HomeTile.new(fonts)
	gear_tile.name = "Tile_settings"
	gear_tile.circular = true
	gear_tile.configure("gear", "", -1.0, LOOK_TILE_GEAR)
	gear_tile.anchor_left = 1.0
	gear_tile.anchor_top = 0.0
	gear_tile.anchor_right = 1.0
	gear_tile.anchor_bottom = 0.0
	gear_tile.offset_left = -64.0
	gear_tile.offset_top = 12.0
	gear_tile.offset_right = 0.0
	gear_tile.offset_bottom = 76.0
	gear_tile.tooltip_text = "设置"
	gear_tile.activated.connect(_on_gear_activated)
	right.add_child(gear_tile)

	# 教程入口：和设置齿轮同一顶栏、同高、同一份玻璃外观（LOOK_TILE_GEAR），圆角跟着齿轮走。
	tutorial_btn = _make_glass_button("教程", "book", 112.0, 64.0, LOOK_TILE_GEAR, 15, 22, 14.0)
	tutorial_btn.name = "HomeTutorial"
	tutorial_btn.tooltip_text = "查看操作教程"
	tutorial_btn.glass.set_radius(gear_tile.glass.base_radius)
	gear_tile.resized.connect(func() -> void: tutorial_btn.glass.set_radius(gear_tile.glass.base_radius))
	tutorial_btn.label.add_theme_color_override("font_color", Color(0.955, 0.972, 0.992, 0.95))
	tutorial_btn.icon_view.set_icon("book", 22.0, Color(0.955, 0.972, 0.992, 0.95), 2.0)
	tutorial_btn.anchor_left = 1.0
	tutorial_btn.anchor_top = 0.0
	tutorial_btn.anchor_right = 1.0
	tutorial_btn.anchor_bottom = 0.0
	tutorial_btn.offset_left = -64.0 - 10.0 - 112.0
	tutorial_btn.offset_top = 12.0
	tutorial_btn.offset_right = -74.0
	tutorial_btn.offset_bottom = 76.0
	tutorial_btn.pressed.connect(_on_tutorial_activated)
	right.add_child(tutorial_btn)

	page_panel = _make_card(LOOK_PANEL, 22.0, 20.0)
	page_panel.name = "HomePagePanel"
	page_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	# 设置页作为浮动面板贴右：移动端不让整块面板按左侧起点铺开，避免右边内容被裁掉。
	page_panel.anchor_left = 1.0 if OS.has_feature("mobile") else 0.5
	page_panel.anchor_top = 0.0
	page_panel.anchor_right = 1.0
	page_panel.anchor_bottom = 1.0
	page_panel.offset_left = -680.0 if OS.has_feature("mobile") else 4.0
	page_panel.offset_top = 86.0
	page_panel.offset_right = -4.0
	page_panel.offset_bottom = -14.0
	page_panel.visible = false
	root.add_child(page_panel)
	page_host = VBoxContainer.new()
	page_host.name = "PageHost"
	page_host.add_theme_constant_override("separation", 12)
	page_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page_panel.add_child(page_host)

	home_dock = _make_card(LOOK_CARD, 22.0, 18.0)
	home_dock.name = "HomeDock"
	home_dock.anchor_left = 1.0
	home_dock.anchor_top = 1.0
	home_dock.anchor_right = 1.0
	home_dock.anchor_bottom = 1.0
	home_dock.offset_left = -398.0
	home_dock.offset_top = -170.0
	home_dock.offset_right = 0.0
	home_dock.offset_bottom = 0.0
	right.add_child(home_dock)
	var dock_v := VBoxContainer.new()
	dock_v.add_theme_constant_override("separation", 5)
	home_dock.add_child(dock_v)
	dock_kicker = _make_label("最近使用的编组", 12, COL_MUTED)
	dock_v.add_child(dock_kicker)
	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 10)
	dock_v.add_child(code_row)
	dock_code = _make_label(JHCatalog.vehicle_code(), 32, COL_TEXT, false, true)
	dock_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_row.add_child(dock_code)
	dock_enter = _make_glass_button("进入驾驶", "train", 126.0, 44.0, LOOK_BTN_PRIMARY, 14, 18, 12.0, true)
	dock_enter.name = "HomeEnterDriving"
	dock_enter.pressed.connect(_on_dock_enter_pressed)
	code_row.add_child(dock_enter)
	dock_meta = _make_label("559次 · " + JHCatalog.vehicle_name(), 13, COL_MUTED)
	dock_v.add_child(dock_meta)
	dock_route = _make_label("DEFAULT", 13, COL_TEXT)
	dock_v.add_child(dock_route)

func _on_viewport_size_changed() -> void:
	if tile_grid == null or not is_instance_valid(tile_grid):
		return
	_layout_home_tiles.call_deferred()
	_layout_page_panel.call_deferred()

func _layout_page_panel() -> void:
	if page_panel == null or not is_instance_valid(page_panel) or root == null:
		return
	if OS.has_feature("mobile"):
		page_panel.anchor_left = 1.0
		page_panel.offset_left = -minf(680.0, maxf(root.size.x - 24.0, 320.0))
		page_panel.offset_right = -12.0
	else:
		page_panel.anchor_left = 0.5
		page_panel.offset_left = 4.0
		page_panel.offset_right = -4.0

## 窗口放大/缩小时按左侧半屏重新计算 2x2 方块边长，方块内容与磨砂一起跟随。
func _layout_home_tiles() -> void:
	if tile_grid == null or not is_instance_valid(tile_grid) or root == null:
		return
	# 直接用视口尺寸推算左侧半屏可用区域，避免容器几何尚未刷新时读到旧尺寸。
	var vp := root.size
	if vp.x < 2.0 or vp.y < 2.0:
		vp = get_viewport().get_visible_rect().size
	var gap := float(tile_grid.get_theme_constant("h_separation"))
	var left_w := (vp.x - 92.0) * 0.5
	var left_h := vp.y - 142.0
	var side := floorf(minf((left_w - 44.0 - gap) * 0.5, (left_h - 28.0 - gap) * 0.5))
	side = clampf(side, 120.0, 720.0)
	var blur_scale := clampf(side / 344.0, 0.7, 1.6)
	for id in tiles.keys():
		var t = tiles[id]
		if t == null or not is_instance_valid(t):
			continue
		t.custom_minimum_size = Vector2(side, side)
		if t.glass != null:
			t.glass.set_blur(float(LOOK_TILE["blur"]) * blur_scale)
			t.glass.set_refraction(float(LOOK_TILE["refraction"]) * blur_scale)
	_apply_tile_group_projection(side, gap)

## 四块作为同一平面参与一个向右消失点的透视：共享同一组中心/角度/投影距离与整体 fit。
func _apply_tile_group_projection(side: float, gap: float) -> void:
	_group_side = side
	_group_gap = gap
	var group_w := side * 2.0 + gap
	var center := Vector2(group_w * 0.5, group_w * 0.5)
	_group_center = center
	_group_yaw = deg_to_rad(15.0)
	_group_pitch = 0.0
	_group_dist = 1000.0
	var mx := 0.001
	var my := 0.001
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var p := _project_group_point(Vector2(sx * group_w * 0.5, sy * group_w * 0.5))
			mx = maxf(mx, absf(p.x))
			my = maxf(my, absf(p.y))
	_group_fit = clampf(minf((group_w * 0.5) / mx, (group_w * 0.5) / my), 0.30, 1.0)
	var ids := ["routes", "vehicles", "plugins", "network"]
	for i in ids.size():
		var t = tiles.get(ids[i])
		if t == null or not is_instance_valid(t):
			continue
		var origin := Vector2(float(i % 2) * (side + gap), float(i / 2) * (side + gap))
		t.set_group_projection(origin, center, _group_yaw, _group_pitch, _group_dist, _group_fit)

func _project_group_point(g: Vector2) -> Vector2:
	var cy := cos(_group_yaw)
	var sy := sin(_group_yaw)
	var cp := cos(_group_pitch)
	var sp := sin(_group_pitch)
	var v := Vector3(g.x * cy, g.y, -g.x * sy)
	var v2 := Vector3(v.x, v.y * cp - v.z * sp, v.y * sp + v.z * cp)
	var w := _group_dist / maxf(_group_dist - v2.z, 1.0)
	return Vector2(v2.x, v2.y) * w * _group_fit

func _unproject_group_point(grid_pos: Vector2) -> Vector2:
	# 还原到以整组中心为原点的未透视平面坐标。
	var target := (grid_pos - _group_center) / maxf(_group_fit, 0.01)
	var cy := cos(_group_yaw)
	var sy := sin(_group_yaw)
	var cp := cos(_group_pitch)
	var sp := sin(_group_pitch)
	var cam := Vector3(0.0, 0.0, _group_dist)
	var ray := Vector3(target.x, target.y, -_group_dist)
	cam = Vector3(cam.x, cam.y * cp + cam.z * sp, -cam.y * sp + cam.z * cp)
	ray = Vector3(ray.x, ray.y * cp + ray.z * sp, -ray.y * sp + ray.z * cp)
	cam = Vector3(cam.x * cy - cam.z * sy, cam.y, cam.x * sy + cam.z * cy)
	ray = Vector3(ray.x * cy - ray.z * sy, ray.y, ray.x * sy + ray.z * cy)
	if absf(ray.z) < 0.0001:
		return Vector2(INF, INF)
	var t := -cam.z / ray.z
	return Vector2(cam.x + ray.x * t, cam.y + ray.y * t)

func _tile_at_tile_area_point(local_pos: Vector2) -> JHRailHomeWidgets.HomeTile:
	if tile_grid == null or not is_instance_valid(tile_grid):
		return null
	var grid_pos: Vector2 = tile_grid.get_transform().affine_inverse() * local_pos
	var g := _unproject_group_point(grid_pos)
	var ids := ["routes", "vehicles", "plugins", "network"]
	for i in ids.size():
		var origin := Vector2(float(i % 2) * (_group_side + _group_gap), float(i / 2) * (_group_side + _group_gap))
		var p_local := g + _group_center - origin
		if p_local.x >= 0.0 and p_local.y >= 0.0 and p_local.x <= _group_side and p_local.y <= _group_side:
			return tiles.get(ids[i]) as JHRailHomeWidgets.HomeTile
	return null

func _set_hover_tile(t: JHRailHomeWidgets.HomeTile) -> void:
	if _hovered_home_tile == t:
		return
	if _hovered_home_tile != null and is_instance_valid(_hovered_home_tile):
		_hovered_home_tile.call("_on_hover", false)
	_hovered_home_tile = t
	if t != null:
		t.call("_on_hover", true)
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if t != null else Input.CURSOR_ARROW)

func _on_tile_area_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_set_hover_tile(_tile_at_tile_area_point((event as InputEventMouseMotion).position))
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var hit := _tile_at_tile_area_point(mb.position)
			if hit != null:
				hit.grab_focus()
				hit.activate()
				get_viewport().set_input_as_handled()

func _on_tile_area_mouse_exited() -> void:
	_set_hover_tile(null)

const FONT_SCALE := 1.2

func _make_label(text: String, font_size: int, color: Color, bold: bool = false, mono: bool = false, wrap: bool = false) -> Label:
	font_size = int(round(float(font_size) * FONT_SCALE))
	var l := Label.new()
	l.text = text
	var f: Font = fonts.ui
	if mono:
		f = fonts.mono
	elif bold:
		f = fonts.bold
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", font_size)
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

func _make_card(look: Dictionary, mx: float = 18.0, my: float = 14.0) -> JHRailHomeWidgets.GlassPanel:
	var p := JHRailHomeWidgets.GlassPanel.new()
	p.apply_look(look)
	p.set_margins(mx, my)
	return p

func _make_strip(text: String, color: Color = COL_MUTED, font_size: int = 12) -> JHRailHomeWidgets.GlassPanel:
	var p := _make_card(LOOK_BLOCK, 14.0, 9.0)
	var l := _make_label(text, font_size, color, false, false, true)
	p.add_child(l)
	return p

func _make_info_block(caption: String, value: String, note: String = "", min_w: float = 142.0) -> JHRailHomeWidgets.GlassPanel:
	var p := _make_card(LOOK_BLOCK, 15.0, 11.0)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size = Vector2(min_w, 72.0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	p.add_child(v)
	v.add_child(_make_label(caption, 12, COL_MUTED))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	v.add_child(row)
	row.add_child(_make_label(value, 21, COL_TEXT, false, true))
	if note != "":
		var nl := _make_label(note, 12, COL_MUTED)
		nl.size_flags_vertical = Control.SIZE_SHRINK_END
		row.add_child(nl)
	return p

func _make_chip(text: String, active: bool = false) -> JHRailHomeWidgets.GlassPanel:
	var p := _make_card(LOOK_SMALL, 12.0, 6.0)
	var l := _make_label(text, 12, COL_TEXT if active else COL_MUTED)
	p.add_child(l)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return p

func _make_glass_button(text: String, icon: String, w: float, h: float, look: Dictionary = LOOK_BTN, font_size: int = 14, rule_size: int = 18, pad: float = 12.0, primary: bool = false) -> JHRailHomeWidgets.GlassButton:
	var b := JHRailHomeWidgets.GlassButton.new(fonts)
	b.configure(text, icon, w, h, LOOK_BTN_PRIMARY if primary else look, font_size, rule_size, pad)
	b.set_active(primary)
	return b

func _make_flow(h_sep: float = 10.0, v_sep: float = 8.0) -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", int(h_sep))
	f.add_theme_constant_override("v_separation", int(v_sep))
	return f

func _make_spacer(horizontal: bool = true) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if horizontal:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


func _make_scroll_body() -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "PageScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	page_host.add_child(scroll)
	var body := VBoxContainer.new()
	body.name = "PageBody"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.custom_minimum_size = Vector2(0, 920)
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)
	return body

func _build_page(preserve_scroll: bool = false) -> void:
	var keep_scroll := 0
	if preserve_scroll and page_host != null:
		var old_scroll := page_host.find_child("PageScroll", true, false) as ScrollContainer
		if old_scroll != null:
			keep_scroll = old_scroll.scroll_vertical
	_shortcut_buttons.clear()
	for c in page_host.get_children():
		page_host.remove_child(c)
		c.queue_free()
	var meta: Dictionary = PAGE_META.get(page, {})
	page_host.add_child(_build_page_header(String(meta.get("title", "首页")), String(meta.get("subtitle", ""))))
	if notice != "":
		var strip := _make_strip(notice, COL_ACCENT, 12)
		strip.name = "PageNotice"
		page_host.add_child(strip)
	var body := _make_scroll_body()
	match page:
		"routes":
			_build_routes_page(body)
		"network":
			_build_network_page(body)
		"settings":
			_build_settings_page(body)
		"tutorial":
			_build_tutorial_page(body)
		_:
			pass
	if preserve_scroll and keep_scroll > 0:
		var new_scroll := body.get_parent() as ScrollContainer
		if new_scroll != null:
			new_scroll.set_deferred("scroll_vertical", keep_scroll)

func _build_page_header(title: String, subtitle: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.name = "PageHeader"
	h.custom_minimum_size = Vector2(0.0, 66.0)
	h.add_theme_constant_override("separation", 12)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tv.add_theme_constant_override("separation", 2)
	h.add_child(tv)
	tv.add_child(_make_label(title, 30, COL_TEXT, true))
	tv.add_child(_make_label(subtitle, 14, COL_MUTED, false, false, true))
	var back := _make_glass_button("返回首页", "", 112.0, 42.0, LOOK_BTN, 13, 18, 12.0)
	back.name = "PageBackHome"
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(_on_back_home_pressed)
	h.add_child(back)
	var enter := _make_glass_button("进入驾驶", "train", 126.0, 42.0, LOOK_BTN_PRIMARY, 13, 18, 11.0, true)
	enter.name = "PageEnterDriving"
	enter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	enter.pressed.connect(_on_dock_enter_pressed)
	h.add_child(enter)
	return h

func _on_back_home_pressed() -> void:
	show_page("")

func _on_dock_enter_pressed() -> void:
	enter_driving()

func _on_tile_activated(tile_id: String) -> void:
	if tile_id == "plugins":
		_open_plugin_window()
		return
	show_page(tile_id)

func _open_plugin_window() -> void:
	if main_ref != null and main_ref.has_method("open_plugin_manager_window"):
		main_ref.open_plugin_manager_window()
		return
	notice = "插件管理窗口不可用。"
	_build_page()

func _on_gear_activated() -> void:
	show_page("settings")

func _on_tutorial_activated() -> void:
	show_page("tutorial")

func _update_nav_state() -> void:
	for id in tiles.keys():
		var t = tiles[id]
		if is_instance_valid(t):
			t.set_active(page == String(id))
	if gear_tile != null and is_instance_valid(gear_tile):
		gear_tile.set_active(page == "settings")
	if tutorial_btn != null and is_instance_valid(tutorial_btn):
		tutorial_btn.set_active(page == "tutorial")

# ---------------- 首页背景与最近编组 ----------------

func _refresh_display_state() -> void:
	_collect_recent_consist()
	if dock_code != null:
		dock_code.text = _recent_code
	if dock_meta != null:
		dock_meta.text = "进入驾驶时接管或创建列车" if _recent_number == "" else "%s · %s" % [_recent_number, JHCatalog.vehicle_name()]
	if dock_route != null:
		dock_route.text = "%s · 当前线路" % _recent_route_name
	if brand_sub != null:
		brand_sub.text = "铁路模拟 · %s" % _recent_route_name if _recent_route_name != "" else "铁路模拟"

func _collect_recent_consist() -> void:
	var actual_short := "SS1"
	var actual_code := JHCatalog.vehicle_code()
	var actual_number := "559次"
	var route_name := "DEFAULT"
	if main_ref != null:
		if main_ref.train_node != null:
			var mi: Dictionary = main_ref.train_node.model_info
			var mn := String(mi.get("model_name", "")).strip_edges()
			if mn != "":
				actual_short = mn
				actual_code = JHCatalog.vehicle_code() if mn.to_upper().begins_with("SS1") else mn
		if main_ref.train_sim != null:
			var cls: Dictionary = main_ref.train_sim.classification()
			actual_number = String(cls.get("train_number_label", "559次"))
			if int(cls.get("vehicle_count", 0)) == 0:
				actual_short = "未接管"
				actual_code = "未接管列车"
				actual_number = ""
		if main_ref.current_route_doc != null:
			route_name = main_ref.current_route_doc.name
		elif main_ref.current_route_id != "":
			var preset := JHCatalog.route_by_id(String(main_ref.current_route_id))
			if not preset.is_empty():
				route_name = String(preset.get("name", route_name))
	_recent_short = actual_short
	_recent_code = actual_code
	_recent_number = actual_number
	_recent_route_name = route_name

func _remember_consist() -> void:
	_refresh_display_state()
	JHRailPrefs.save_patch({
		"recent_consist": _recent_short,
		"recent_vehicle_code": _recent_code,
		"recent_train_number": _recent_number,
		"recent_route_id": String(main_ref.current_route_id) if main_ref != null else "",
		"recent_route_name": _recent_route_name,
	})

func _apply_showcase_camera() -> void:
	if main_ref == null or main_ref.cam_rig == null:
		return
	var rig = main_ref.cam_rig
	rig.set_mode(CameraRig.Mode.ORBIT)
	rig.cancel_hold()
	rig.hover_target = -1
	rig.orbit_target = 0
	var train_len := 20.0
	if main_ref.train_sim != null:
		var cls: Dictionary = main_ref.train_sim.classification()
		train_len = float(cls.get("train_length_m", 20.0))
	var is_default_route := String(main_ref.current_route_id) == "default"
	rig.orbit_yaw = 3.32 if is_default_route else 2.36
	rig.orbit_pitch = 0.19
	rig.orbit_dist = clampf(train_len * 0.42 + 7.0, 27.0, 52.0)
	# 左侧一半留给 2x2 玻璃方块：把展示主体平移到右半屏。
	# DEFAULT 线路侧树带距轨道约 32 m，限制实际镜头横移，避免进入树冠。
	rig.cam.h_offset = -12.0 if is_default_route else -20.0
	rig.cam.v_offset = 0.0
	rig._snap()
	# 直接切到展示机位时不经过主控的 _after_camera_mode_change，避免把“展示环绕”写进用户视角偏好。
	main_ref._last_cam_mode = rig.mode
	main_ref._cam_pointer_down = false
	main_ref._cam_drag_moved = false
	main_ref._last_hover_target = -2
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)

func _root_leave_showcase() -> void:
	if main_ref == null or main_ref.cam_rig == null:
		return
	var rig = main_ref.cam_rig
	var prev_mode: int = int(rig.mode)
	rig.cam.h_offset = 0.0
	rig.cam.v_offset = 0.0
	# 取消默认视角按钮后，离开首页统一回到默认的绕车自由旋转视角。
	rig.set_mode(CameraRig.Mode.ORBIT)
	if main_ref.has_method("_after_camera_mode_change"):
		main_ref._after_camera_mode_change(prev_mode)


# ---------------- 操作教程页 ----------------

## 检修库（首页「车辆」）的操作说明，原先是底部常驻提示条，现收进本页。
const TUTORIAL_GARAGE_ROWS := [
	{"action": "拖动环绕", "detail": "在检修库里按住鼠标左键拖动，绕展车旋转视角。"},
	{"action": "滚轮缩放", "detail": "滚动鼠标滚轮，拉近或拉远展车。"},
	{"action": "自由视角", "detail": "在空白处连点 4 下进入自由视角：按住左键拖动环顾，↑ / ↓ 升降，点地面移动，点车或 Esc 返回环绕。"},
	{"action": "G 快进", "detail": "按 G 快进：在正常时间与 1200 倍快进之间切换，右上角时钟按钮同样有效。"},
	{"action": "编辑横幅", "detail": "点黄色横梁编辑横幅：输入文字后保存（最多 48 字），文字会立即挂到横梁上。"},
]

const TUTORIAL_DRIVE_ROWS := [
	{"action":"准备出发","detail":"从首页选线路与机车后点进入驾驶。列车停稳且牵引手柄归零时，E 前进、X 中立、Q 后退；运行中不能换向。"},
	{"action":"牵引与制动","detail":"按住 W 增加牵引、S 减少牵引；A 增加制动、D 缓解制动。空格施加紧急制动，列车停稳后自动缓解。F 鸣笛。"},
	{"action":"信号与停车","detail":"R 用于停稳后的冒进解锁确认。注意信号、限速和站台停车目标；进站时逐步减速并留意停车标记。"},
	{"action":"切换视角","detail":"C 循环可用驾驶视角；环绕视角拖动鼠标观察，滚轮缩放，方向键可调高低。移动端用触屏手势旋转/缩放，并使用屏幕驾驶面板。"},
	{"action":"环境与控制中心","detail":"K 打开天气调节台，Tab 打开控制中心；H 显示/隐藏 HUD，P 暂停/继续。F8 返回毛玻璃首页。"},
	{"action":"联机语音","detail":"在首页联机页填写同一服务器地址。一人点发起并分享联机号，另一人输入号码加入；按住设置里的说话键发送语音。"},
	{"action":"更改按键","detail":"首页设置页可点按键框后按新键，立即保存；冲突按键自动交换。Esc 取消正在等待的新键；恢复默认可还原驾驶键位。"},
]

func _build_tutorial_page(body: VBoxContainer) -> void:
	var drive := _make_card(LOOK_CARD, 18.0, 13.0)
	drive.name = "TutorialDrivingCard"
	body.add_child(drive)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 8)
	drive.add_child(dv)
	dv.add_child(_make_label("驾驶与联机", 17, COL_TEXT, true))
	dv.add_child(_make_label("下面的默认键位可在设置中更改。", 13, COL_MUTED, false, false, true))
	for r in TUTORIAL_DRIVE_ROWS:
		dv.add_child(_build_tutorial_row(String(r["action"]), String(r["detail"])))
	var card := _make_card(LOOK_CARD, 18.0, 13.0)
	card.name = "TutorialGarageCard"
	body.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	v.add_child(_make_label("检修库", 17, COL_TEXT, true))
	v.add_child(_make_label("首页点「车辆」进入检修库。选好展车后，可以用下面的操作查看车辆、快进昼夜和编辑行车横幅。", 13, COL_MUTED, false, false, true))
	for r in TUTORIAL_GARAGE_ROWS:
		v.add_child(_build_tutorial_row(String(r["action"]), String(r["detail"])))

func _build_tutorial_row(action: String, detail: String) -> JHRailHomeWidgets.GlassPanel:
	var row_card := _make_card(LOOK_BLOCK, 14.0, 9.0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row_card.add_child(row)
	var key_label := _make_label(action, 14, COL_ACCENT, true)
	key_label.custom_minimum_size = Vector2(132.0 if not OS.has_feature("mobile") else 0.0, 0.0)
	if OS.has_feature("mobile"):
		row.vertical = true
	key_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(key_label)
	var text := _make_label(detail, 13, COL_TEXT, false, false, true)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(text)
	return row_card

# ---------------- 线路页 ----------------

func _build_routes_page(body: VBoxContainer) -> void:
	var info: Dictionary = main_ref._route_info() if main_ref != null and main_ref.has_method("_route_info") else {}
	var summary := _make_card(LOOK_CARD, 20.0, 16.0)
	body.add_child(summary)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 8)
	summary.add_child(sv)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	sv.add_child(top)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_theme_constant_override("separation", 2)
	top.add_child(tv)
	tv.add_child(_make_label("当前线路", 11, COL_MUTED))
	tv.add_child(_make_label(String(info.get("name", "未加载")), 24, COL_TEXT, true))
	tv.add_child(_make_label(String(info.get("tagline", "")), 13, COL_MUTED, false, false, true))
	top.add_child(_make_chip("%s · %s" % [String(info.get("code", "--")), String(info.get("year", "--"))], true))
	var edit_card := _make_card(LOOK_CARD, 18.0, 12.0)
	body.add_child(edit_card)
	var erow2 := HBoxContainer.new()
	erow2.add_theme_constant_override("separation", 12)
	edit_card.add_child(erow2)
	var etv2 := VBoxContainer.new()
	etv2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	erow2.add_child(etv2)
	etv2.add_child(_make_label("线路与任务编辑", 17, COL_TEXT, true))
	etv2.add_child(_make_label("顶部重磨砂书签 + 分类面板：铁路线形、地表类型、景物搜索、绿植、信号、水系、环境基线；任务侧含多列车、AI 列车、时刻表、独立环境、目标与评分。", 12, COL_MUTED, false, false, true))
	var edit_btn := _make_glass_button("打开线路编辑", "route", 150.0, 42.0, LOOK_BTN_PRIMARY, 13, 17, 10.0)
	edit_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	edit_btn.pressed.connect(_on_open_route_editor)
	erow2.add_child(edit_btn)
	var task_btn := _make_glass_button("打开任务编辑", "mission", 150.0, 42.0, LOOK_BTN, 13, 17, 10.0)
	task_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	task_btn.pressed.connect(_on_open_task_editor)
	erow2.add_child(task_btn)
	var stats := _make_flow(10.0, 8.0)
	sv.add_child(stats)
	stats.add_child(_make_info_block("线路长度", "%.2f" % (float(info.get("length", 0.0)) / 1000.0), "km"))
	stats.add_child(_make_info_block("最小曲线半径", "%.0f" % float(info.get("min_radius", 0.0)), "m"))
	stats.add_child(_make_info_block("景物密度", "%.2f" % float(info.get("density", 1.0)), "×", 128.0))

	var create := _make_glass_button("新增空白线路", "route", 160.0, 42.0, LOOK_BTN_PRIMARY, 13, 17, 10.0)
	create.pressed.connect(main_ref.open_blank_line.bind(""))
	body.add_child(create)
	body.add_child(_make_label("线路列表", 14, COL_MUTED))
	for key in JHRailRouteDoc.list_saved_ids():
		if key != "blank" and not key.begins_with("line_"): continue
		var saved := JHRailRouteDoc.load_saved(key)
		if saved == null or saved.route_id != "blank": continue
		var current: bool = main_ref.current_route_doc != null and main_ref.current_route_doc.storage_id == key
		var card := _make_card(LOOK_CARD,18.0,13.0)
		body.add_child(card)
		var srow := HBoxContainer.new()
		srow.add_theme_constant_override("separation", 12)
		card.add_child(srow)
		srow.add_child(_make_route_thumb(key))
		var scol := VBoxContainer.new()
		scol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scol.add_theme_constant_override("separation", 6)
		srow.add_child(scol)
		var stitle := VBoxContainer.new()
		stitle.add_theme_constant_override("separation", 1)
		scol.add_child(stitle)
		stitle.add_child(_make_label(saved.name,19,COL_TEXT,true))
		stitle.add_child(_make_label("自建线路 · %s" % ("旧存档" if key=="blank" else key.right(6)),13,COL_MUTED))
		var flow := _make_flow(12,8)
		scol.add_child(flow)
		var edit := _make_glass_button("继续编辑","route",126,42,LOOK_BTN,13,17,10)
		edit.pressed.connect(main_ref.open_blank_line.bind(key))
		flow.add_child(edit)
		var switch := _make_glass_button("正在运行" if current else "切换线路","route",126,42,LOOK_BTN,13,17,10)
		switch.disabled = current
		switch.set_active(current)
		switch.pressed.connect(_select_saved_line.bind(key))
		flow.add_child(switch)
		var thumb := _make_glass_button("缩略图","book",110,42,LOOK_BTN,13,17,10)
		thumb.pressed.connect(_open_thumb_dialog.bind(key, String(saved.name)))
		flow.add_child(thumb)
		var erase := _make_glass_button("删除线路","trash",118,42,LOOK_BTN_DANGER,13,17,10)
		erase.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		erase.pressed.connect(_ask_delete_saved_line.bind(key, String(saved.name)))
		flow.add_child(erase)
	for route in JHCatalog.ROUTES:
		if route.id != "default": continue
		var r: Dictionary = JHCatalog.route_by_id(route.id)
		var rid := String(r["id"])
		var seed_value := int(r["seed"])
		var is_current := main_ref != null and String(main_ref.current_route_id) == rid
		var card := _make_card(LOOK_CARD, 18.0, 13.0)
		body.add_child(card)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 5)
		card.add_child(cv)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		cv.add_child(row)
		row.add_child(_make_route_thumb(rid))
		var lv := VBoxContainer.new()
		lv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lv.add_theme_constant_override("separation", 1)
		row.add_child(lv)
		lv.add_child(_make_label(String(r["name"]), 19, COL_TEXT, true))
		lv.add_child(_make_label("%s · %s" % [String(r["code"]), String(r["year"])], 13, COL_MUTED))
		var btn := _make_glass_button("正在运行" if is_current else "切换线路", "route", 126.0, 42.0, LOOK_BTN, 13, 17, 10.0)
		btn.set_active(is_current)
		btn.disabled = is_current
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.pressed.connect(_on_route_selected.bind(rid, seed_value))
		# 两个按钮放进流式容器：窄窗口时自动换行，不把卡片撑出滚动区。
		var acts := _make_flow(10.0, 8.0)
		acts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		acts.add_child(btn)
		var thumb_btn := _make_glass_button("缩略图", "book", 110.0, 42.0, LOOK_BTN, 13, 17, 10.0)
		thumb_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		thumb_btn.pressed.connect(_open_thumb_dialog.bind(rid, String(r["name"])))
		acts.add_child(thumb_btn)
		row.add_child(acts)
		cv.add_child(_make_label(String(r.get("tagline", "")), 13, COL_MUTED))
		cv.add_child(_make_label(String(r.description if rid == "default" and OS.has_feature("jh_shared_default") else ROUTE_NOTES.get(rid, r.get("description", ""))), 13, COL_MUTED, false, false, true))

var _modal_layer: Control
var _thumb_preview: TextureRect
var _thumb_route_id := ""
var _thumb_route_name := ""
var _picker_list: VBoxContainer
var _picker_path_label: Label
var _picker_dir := ""
var _picker_selected := ""
var _picker_use_btn: JHRailHomeWidgets.GlassButton
var _picker_rows: Array = []

## 应用内弹窗：全部用项目自己的玻璃面板画，不弹系统/引擎原生窗口。
## 结构 = 全屏暗幕（吃掉点击）+ 居中玻璃卡片（标题行 + 内容 + 按钮行）。
func _open_modal(title: String, width: float) -> Dictionary:
	_close_modal()
	var layer := Control.new()
	layer.name = "HomeModal"
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(layer)
	_modal_layer = layer
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.04, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)
	var card := _make_card(LOOK_PANEL, 24.0, 20.0)
	card.custom_minimum_size = Vector2(width, 0.0)
	center.add_child(card)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	card.add_child(body)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	body.add_child(head)
	var title_label := _make_label(title, 17, COL_TEXT, true)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title_label)
	var close := _make_glass_button("关闭", "", 96.0, 36.0, LOOK_SMALL, 12, 15, 8.0)
	close.pressed.connect(_close_modal)
	head.add_child(close)
	return {"layer": layer, "card": card, "body": body}

func _close_modal() -> void:
	if _modal_layer != null and is_instance_valid(_modal_layer):
		root.remove_child(_modal_layer)
		_modal_layer.queue_free()
	_modal_layer = null

func _modal_open() -> bool:
	return _modal_layer != null and is_instance_valid(_modal_layer)

## 卡片左侧的线路缩略图块：有图用图，内置线路没图时画线路示意图，其余写 NEW。
func _make_route_thumb(route_id: String) -> Control:
	var card := _make_card(LOOK_SMALL, 0.0, 0.0)
	card.custom_minimum_size = Vector2(168.0, 94.0)
	card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	card.clip_contents = true
	var tex := JHRailRouteDoc.thumb_texture(route_id)
	if tex != null:
		var shot := TextureRect.new()
		shot.texture = tex
		shot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		shot.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		shot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(shot)
		return card
	# 没有缩略图就用文字占位：新建的空白线路写 NEW，其它线路写 UNKNOWN。
	# 不再自己画线路示意图当默认图。
	var hint := _make_label("NEW" if route_id == "blank" else "UNKNOWN", 14, COL_MUTED, false, true)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	card.add_child(hint)
	return card

func _line_is_loaded(route_id: String) -> bool:
	return main_ref != null and main_ref.has_method("is_line_loaded") and main_ref.is_line_loaded(route_id)

func _refresh_thumb_preview() -> void:
	if _thumb_preview == null or not is_instance_valid(_thumb_preview):
		return
	_thumb_preview.texture = JHRailRouteDoc.thumb_texture(_thumb_route_id)

func _open_thumb_dialog(route_id: String, line_name: String) -> void:
	_thumb_route_id = route_id
	_thumb_route_name = line_name
	var modal := _open_modal("线路缩略图 · %s" % line_name, 620.0)
	var body: VBoxContainer = modal["body"]
	var frame := _make_card(LOOK_SMALL, 0.0, 0.0)
	frame.custom_minimum_size = Vector2(384.0, 216.0)
	frame.clip_contents = true
	body.add_child(frame)
	_thumb_preview = TextureRect.new()
	_thumb_preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_thumb_preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_thumb_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(_thumb_preview)
	body.add_child(_make_label("可以挑一张本地图片（PNG / JPG / WebP），也可以用这条线路当前的画面直接生成；两种都会压到 640×360 以内，跟着线路存档走。", 12, COL_MUTED, false, false, true))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(row)
	var pick := _make_glass_button("从文件选择", "book", 150.0, 42.0, LOOK_BTN, 13, 17, 10.0)
	pick.pressed.connect(_open_thumb_file_picker)
	row.add_child(pick)
	var shot := _make_glass_button("用当前画面生成", "", 176.0, 42.0, LOOK_BTN, 13, 17, 10.0)
	shot.pressed.connect(_render_thumb)
	if not _line_is_loaded(route_id):
		shot.disabled = true
		shot.tooltip_text = "先把这条线路切成当前线路，再生成缩略图"
	row.add_child(shot)
	var clear := _make_glass_button("移除缩略图", "trash", 140.0, 42.0, LOOK_BTN_DANGER, 13, 17, 10.0)
	clear.pressed.connect(_clear_thumb)
	if not JHRailRouteDoc.has_user_thumb(route_id):
		clear.disabled = true
	row.add_child(clear)
	_refresh_thumb_preview()

func _render_thumb() -> void:
	var route_id := _thumb_route_id
	var line_name := _thumb_route_name
	if route_id == "" or main_ref == null:
		return
	if not main_ref.has_method("capture_route_thumb"):
		return
	var done: bool = await main_ref.capture_route_thumb(route_id)
	notice = ("已用当前画面生成「%s」的缩略图" % line_name) if done else ("「%s」的缩略图没取到画面" % line_name)
	_refresh_thumb_preview()
	_build_page()

func _clear_thumb() -> void:
	var route_id := _thumb_route_id
	var line_name := _thumb_route_name
	if route_id == "":
		return
	if JHRailRouteDoc.remove_user_thumb(route_id):
		notice = "已移除「%s」的缩略图" % line_name
	else:
		notice = "「%s」没有可移除的缩略图" % line_name
	_refresh_thumb_preview()
	_close_modal()
	_build_page()

## ---------------------------------------------------------------- 应用内文件选择

const PICKER_IMAGE_EXT := ["png", "jpg", "jpeg", "webp", "bmp"]

func _picker_start_dir() -> String:
	var last := String(JHRailPrefs.load_data().get("thumb_pick_dir", ""))
	if last != "" and DirAccess.dir_exists_absolute(last):
		return last
	var pics := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if pics != "" and DirAccess.dir_exists_absolute(pics):
		return pics
	var home_dir := OS.get_environment("USERPROFILE")
	if home_dir != "" and DirAccess.dir_exists_absolute(home_dir):
		return home_dir
	return "C:/"

func _open_thumb_file_picker() -> void:
	if _thumb_route_id == "":
		return
	var modal := _open_modal("选择缩略图图片 · %s" % _thumb_route_name, 660.0)
	var body: VBoxContainer = modal["body"]
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	body.add_child(bar)
	var up := _make_glass_button("上一级", "", 104.0, 36.0, LOOK_SMALL, 12, 15, 8.0)
	up.pressed.connect(func():
		var parent := _picker_dir.get_base_dir()
		if parent != "" and parent != _picker_dir:
			_populate_picker(parent))
	bar.add_child(up)
	var pics := _make_glass_button("图片", "book", 84.0, 36.0, LOOK_SMALL, 12, 15, 8.0)
	pics.pressed.connect(func():
		var dir := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
		if dir != "" and DirAccess.dir_exists_absolute(dir):
			_populate_picker(dir))
	bar.add_child(pics)
	var home_btn := _make_glass_button("主目录", "home", 96.0, 36.0, LOOK_SMALL, 12, 15, 8.0)
	home_btn.pressed.connect(func():
		var dir := OS.get_environment("USERPROFILE")
		if dir != "" and DirAccess.dir_exists_absolute(dir):
			_populate_picker(dir))
	bar.add_child(home_btn)
	_picker_path_label = _make_label("", 11, COL_FAINT, false, true)
	_picker_path_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker_path_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_picker_path_label.clip_text = true
	bar.add_child(_picker_path_label)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0.0, 300.0)
	body.add_child(scroll)
	_picker_list = VBoxContainer.new()
	_picker_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_picker_list)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	footer.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(footer)
	var cancel := _make_glass_button("取消", "", 108.0, 40.0, LOOK_BTN, 13, 16, 10.0)
	cancel.pressed.connect(func():
		_close_modal()
		_open_thumb_dialog(_thumb_route_id, _thumb_route_name))
	footer.add_child(cancel)
	_picker_use_btn = _make_glass_button("选用这张", "book", 140.0, 40.0, LOOK_BTN_PRIMARY, 13, 16, 10.0)
	_picker_use_btn.disabled = true
	_picker_use_btn.pressed.connect(_apply_picked_thumb)
	footer.add_child(_picker_use_btn)
	_populate_picker(_picker_start_dir())

func _populate_picker(dir_path: String) -> void:
	if _picker_list == null or not is_instance_valid(_picker_list):
		return
	for c in _picker_list.get_children():
		_picker_list.remove_child(c)
		c.queue_free()
	_picker_rows.clear()
	_picker_selected = ""
	if _picker_use_btn != null and is_instance_valid(_picker_use_btn):
		_picker_use_btn.disabled = true
	var dir_key := dir_path.simplify_path().replace("\\", "/")
	if dir_key.ends_with("/") and dir_key.length() > 3:
		dir_key = dir_key.substr(0, dir_key.length() - 1)
	_picker_dir = dir_key
	if _picker_path_label != null and is_instance_valid(_picker_path_label):
		_picker_path_label.text = dir_key
	var dir := DirAccess.open(dir_key)
	if dir == null:
		_picker_list.add_child(_make_label("这个文件夹打不开。", 12, COL_MUTED))
		return
	var folders := PackedStringArray()
	var files := PackedStringArray()
	for d in dir.get_directories():
		if not String(d).begins_with("."):
			folders.append(String(d))
	for f in dir.get_files():
		if String(f).get_extension().to_lower() in PICKER_IMAGE_EXT:
			files.append(String(f))
	folders.sort()
	files.sort()
	for d in folders:
		var row := _make_glass_button(d, "book", 600.0, 34.0, LOOK_SMALL, 12, 15, 10.0)
		row.pressed.connect(_populate_picker.bind(dir_key.path_join(d)))
		_picker_list.add_child(row)
	for f in files:
		var row := _make_glass_button(f, "", 600.0, 34.0, LOOK_SMALL, 12, 15, 10.0)
		row.pressed.connect(_select_picker_file.bind(row, dir_key.path_join(f)))
		_picker_list.add_child(row)
		_picker_rows.append(row)
	if folders.is_empty() and files.is_empty():
		_picker_list.add_child(_make_label("这个文件夹里没有图片，去别的目录看看。", 12, COL_MUTED))

func _select_picker_file(row: JHRailHomeWidgets.GlassButton, path: String) -> void:
	_picker_selected = path
	for r in _picker_rows:
		if is_instance_valid(r):
			r.set_active(r == row)
	if _picker_use_btn != null and is_instance_valid(_picker_use_btn):
		_picker_use_btn.disabled = false

func _apply_picked_thumb() -> void:
	var path := _picker_selected
	if path == "" or _thumb_route_id == "":
		return
	if JHRailRouteDoc.store_thumb_file(_thumb_route_id, path):
		JHRailPrefs.save_patch({"thumb_pick_dir": path.get_base_dir()})
		notice = "已设置「%s」的缩略图" % _thumb_route_name
		_close_modal()
		_open_thumb_dialog(_thumb_route_id, _thumb_route_name)
		_build_page()
	else:
		notice = "这张图片无法作为缩略图：%s" % path
		_build_page()

func _ask_delete_saved_line(key: String, line_name: String) -> void:
	if main_ref == null:
		return
	if _modal_open():
		return
	var running: bool = main_ref.current_route_doc != null and String(main_ref.current_route_doc.storage_id) == key
	var modal := _open_modal("删除线路", 560.0)
	var body: VBoxContainer = modal["body"]
	var text := "确定删除「%s」？存档会移入回收目录 user://editor/routes_trash，需要时还能找回。" % line_name
	if running:
		text += "\n这条线路正在运行，删除后会自动切回默认线路。"
	body.add_child(_make_label(text, 13, COL_MUTED, false, false, true))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_END
	body.add_child(row)
	var cancel := _make_glass_button("取消", "", 110.0, 40.0, LOOK_BTN, 13, 16, 10.0)
	cancel.pressed.connect(_close_modal)
	row.add_child(cancel)
	var confirm := _make_glass_button("删除", "trash", 126.0, 40.0, LOOK_BTN_DANGER, 13, 16, 10.0)
	confirm.pressed.connect(func():
		_close_modal()
		_on_delete_saved_line(key, line_name))
	row.add_child(confirm)

func _on_delete_saved_line(key: String, line_name: String) -> void:
	if main_ref == null:
		return
	if main_ref.delete_saved_line(key):
		_recent_route_name = main_ref.current_route_doc.name if main_ref.current_route_doc != null else _recent_route_name
		notice = "已删除线路「%s」，存档已移入回收目录" % line_name
	else:
		notice = "删除线路「%s」失败，存档保持原样" % line_name
	_refresh_display_state()
	_build_page()

func _select_saved_line(key: String) -> void:
	if not main_ref.select_saved_line(key):
		notice = "无法载入自建线路"
	else:
		_refresh_display_state()
		notice = "已切换到 " + main_ref.current_route_doc.name
	_update_nav_state()
	_build_page()

func _on_route_selected(route_id: String, seed_value: int) -> void:
	if main_ref == null:
		return
	notice = "正在切换线路……"
	if main_ref.has_method("request_route_switch"):
		main_ref.request_route_switch(route_id, seed_value)
		_build_page()
		return
	if main_ref.has_method("_apply_route_choice"):
		main_ref._apply_route_choice(route_id, seed_value)
	if main_ref.train_node != null:
		main_ref.train_node.sync_to_track()
	_apply_showcase_camera()
	_collect_recent_consist()
	notice = "已切换到 %s" % _recent_route_name
	_update_nav_state()
	_build_page()

func _on_touch_toggle_pressed() -> void:
	if main_ref == null or main_ref.hud == null:
		return
	var cur := bool(main_ref.hud._touch_drive_enabled)
	main_ref.hud.set_touch_drive_enabled(not cur, true)
	notice = "触屏驾驶面板已%s。" % ("开启" if not cur else "关闭")
	_build_page()

# ---------------- 插件管理页 ----------------

func _build_plugins_page(body: VBoxContainer) -> void:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 10)
	body.add_child(tabs)
	var tab_content := _make_glass_button("内容插件", "plug", 138.0, 42.0, LOOK_BTN, 13, 17, 10.0)
	tab_content.set_active(plugin_subtab == "content")
	tab_content.pressed.connect(_on_plugin_subtab.bind("content"))
	tabs.add_child(tab_content)
	var tab_mods := _make_glass_button("自定义界面", "gear", 150.0, 42.0, LOOK_BTN, 13, 17, 10.0)
	tab_mods.set_active(plugin_subtab == "mods")
	tab_mods.pressed.connect(_on_plugin_subtab.bind("mods"))
	tabs.add_child(tab_mods)
	tabs.add_child(_make_spacer(true))

	if plugin_subtab == "content":
		_build_content_plugins(body)
	else:
		_build_gui_mods(body)

func _build_content_plugins(body: VBoxContainer) -> void:
	var mgr = main_ref.plugins if main_ref != null else null
	var list: Array = mgr.get_plugin_list() if mgr != null else []
	var valid_n: int = int(mgr.valid_count()) if mgr != null else 0
	var enabled_n: int = int(mgr.enabled_count()) if mgr != null else 0
	var strip := _make_card(LOOK_CARD, 16.0, 11.0)
	body.add_child(strip)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 7)
	strip.add_child(sv)
	var sr := HBoxContainer.new()
	sr.add_theme_constant_override("separation", 10)
	sv.add_child(sr)
	var sl := _make_label("已发现 %d 个内容插件 · 有效 %d · 已启用 %d" % [list.size(), valid_n, enabled_n], 13, COL_TEXT)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sr.add_child(sl)
	var rescan := _make_glass_button("重新扫描", "", 104.0, 40.0, LOOK_BTN, 13, 16, 10.0)
	rescan.pressed.connect(_on_plugins_rescan)
	sr.add_child(rescan)
	sv.add_child(_make_label("启停即时生效并保存到 user://plugins.json；内容插件来自 res://plugins 与用户插件目录。", 12, COL_MUTED, false, false, true))
	if list.is_empty():
		body.add_child(_make_strip("plugins/ 目录下没有发现内容插件。", COL_MUTED, 13))
	for rec in list:
		var r: Dictionary = rec
		body.add_child(_build_plugin_row(r, false))

func _build_gui_mods(body: VBoxContainer) -> void:
	var mgr = main_ref.gui_mods if main_ref != null else null
	var list: Array = mgr.get_mod_list() if mgr != null else []
	var valid_n: int = int(mgr.valid_count()) if mgr != null else 0
	var enabled_n: int = int(mgr.enabled_count()) if mgr != null else 0
	var strip := _make_card(LOOK_CARD, 16.0, 11.0)
	body.add_child(strip)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 7)
	strip.add_child(sv)
	var sr := HBoxContainer.new()
	sr.add_theme_constant_override("separation", 10)
	sv.add_child(sr)
	var sl := _make_label("已发现 %d 个自定义界面 · 有效 %d · 运行中 %d" % [list.size(), valid_n, enabled_n], 13, COL_TEXT)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sr.add_child(sl)
	var rescan := _make_glass_button("重新扫描", "", 104.0, 40.0, LOOK_BTN, 13, 16, 10.0)
	rescan.pressed.connect(_on_plugins_rescan)
	sr.add_child(rescan)
	var open_dir := _make_glass_button("打开修改器目录", "", 142.0, 40.0, LOOK_BTN, 13, 16, 10.0)
	open_dir.pressed.connect(_on_open_mods_dir)
	sr.add_child(open_dir)
	sv.add_child(_make_label("自定义界面来自 res://plugins/gui_mods 与 user://gui_mods；启用后按加载顺序附加到旧 HUD。", 12, COL_MUTED, false, false, true))
	if list.is_empty():
		body.add_child(_make_strip("尚未发现自定义界面。可在 user://gui_mods/<名称>/ 放入 plugin.json 与 mod.gd（extends JHRailGuiMod）。", COL_MUTED, 13))
	for rec in list:
		var r: Dictionary = rec
		body.add_child(_build_plugin_row(r, true))

func _build_plugin_row(r: Dictionary, is_mod: bool) -> JHRailHomeWidgets.GlassPanel:
	var card := _make_card(LOOK_CARD, 17.0, 12.0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	card.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	v.add_child(top)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_theme_constant_override("separation", 1)
	top.add_child(tv)
	tv.add_child(_make_label("%s  v%s" % [String(r.get("name", r.get("id", "未命名"))), String(r.get("version", "0"))], 17, COL_TEXT, true))
	var bits: Array = []
	if String(r.get("author", "")) != "":
		bits.append("作者 " + String(r.get("author", "")))
	var deps: Array = r.get("dependencies", [])
	if not deps.is_empty():
		bits.append("依赖 " + ", ".join(PackedStringArray(deps)))
	bits.append("id: " + String(r.get("id", "")))
	tv.add_child(_make_label(" · ".join(PackedStringArray(bits)), 12, COL_MUTED))
	var valid := bool(r.get("valid", true))
	var enabled := bool(r.get("enabled", false))
	var pid := String(r.get("id", ""))
	var toggle_text := "已启用" if enabled else ("未启用" if valid else "不可用")
	var toggle := _make_glass_button(toggle_text, "", 112.0, 40.0, LOOK_BTN, 13, 16, 10.0)
	toggle.set_active(enabled)
	toggle.disabled = not valid
	toggle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if is_mod:
		toggle.pressed.connect(_on_gui_mod_toggle.bind(pid, not enabled))
	else:
		toggle.pressed.connect(_on_content_plugin_toggle.bind(pid, not enabled))
	top.add_child(toggle)
	var desc := String(r.get("description", ""))
	if desc != "":
		v.add_child(_make_label(desc, 13, COL_MUTED, false, false, true))
	var errors: Array = r.get("errors", [])
	for err in errors:
		v.add_child(_make_label("错误：" + String(err), 12, COL_WARN, false, false, true))
	return card

func _on_plugin_subtab(tab_id: String) -> void:
	plugin_subtab = "mods" if tab_id == "mods" else "content"
	notice = ""
	_build_page()

func _on_content_plugin_toggle(plugin_id: String, want: bool) -> void:
	if main_ref == null or main_ref.plugins == null:
		return
	var ok: bool = bool(main_ref.plugins.set_enabled(plugin_id, want))
	if ok:
		notice = "内容插件 %s：%s" % [plugin_id, "已启用" if want else "已停用"]
		if main_ref.hud != null:
			main_ref.hud.refresh_plugins()
	else:
		notice = "内容插件切换失败：" + plugin_id
	_build_page()

func _on_gui_mod_toggle(mod_id: String, want: bool) -> void:
	if main_ref == null or main_ref.gui_mods == null:
		return
	var ok: bool = bool(main_ref.gui_mods.set_enabled(mod_id, want))
	if ok:
		notice = "自定义界面 %s：%s" % [mod_id, "已启用" if want else "已停用"]
		if main_ref.hud != null:
			main_ref.hud.refresh_gui_mods()
	else:
		notice = "自定义界面切换失败：" + mod_id
	_build_page()

func _on_plugins_rescan() -> void:
	if main_ref != null:
		if main_ref.plugins != null:
			main_ref.plugins.reload()
		if main_ref.gui_mods != null:
			main_ref.gui_mods.reload()
		if main_ref.hud != null:
			main_ref.hud.refresh_plugins()
			main_ref.hud.refresh_gui_mods()
	notice = "已重新扫描内容插件与自定义界面。"
	_build_page()

func _on_open_mods_dir() -> void:
	if main_ref != null and main_ref.gui_mods != null:
		main_ref.gui_mods.open_user_dir()
		notice = "已打开用户修改器目录。"
	else:
		notice = "修改器管理器不可用。"
	_build_page()


# ---------------- 联机页 ----------------

var _net_status_label: Label
var _net_title_label: Label
var _net_hint_label: Label
var _net_address_edit: LineEdit
var _net_code_edit: LineEdit
var _net_name_edit: LineEdit
var _net_join_btn: JHRailHomeWidgets.GlassButton
var _net_leave_btn: JHRailHomeWidgets.GlassButton
var _net_mic_btn: JHRailHomeWidgets.GlassButton
var _net_out_btn: JHRailHomeWidgets.GlassButton
var _net_mic_fill: Control
var _net_peer_fill: Control
var _net_mic_caption: Label
var _net_peer_caption: Label

func _net_link():
	if main_ref == null:
		return null
	return main_ref.voice_link

func _net_audio():
	if main_ref == null:
		return null
	return main_ref.voice_audio

func _build_network_page(body: VBoxContainer) -> void:
	var snap: Dictionary = main_ref.voice_snapshot() if main_ref != null and main_ref.has_method("voice_snapshot") else {}
	var online := bool(snap.get("online", false))
	var busy := false
	var link = _net_link()
	if link != null:
		busy = link.is_busy()
	var ptt_key := "N"
	if main_ref != null and main_ref.key_bindings != null:
		ptt_key = main_ref.key_bindings.key_name("voice_ptt")

	var hero := _make_card(LOOK_CARD, 22.0, 18.0)
	body.add_child(hero)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 8)
	hero.add_child(hv)
	_net_status_label = _make_label("当前状态 · 离线", 11, COL_MUTED)
	hv.add_child(_net_status_label)
	_net_title_label = _make_label("填写服务器地址后接入中继", 26, COL_TEXT, true)
	hv.add_child(_net_title_label)
	_net_hint_label = _make_label("先填服务器地址（域名:端口 或 ws:// / wss://，默认端口 8765）；发起方点「发起」生成联机号，对方填同一串号点「加入联机」。", 13, COL_MUTED, false, false, true)
	hv.add_child(_net_hint_label)

	var conn := _make_card(LOOK_CARD, 18.0, 13.0)
	body.add_child(conn)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 8)
	conn.add_child(cv)
	cv.add_child(_make_label("连接中继", 16, COL_TEXT, true))
	_net_address_edit = _make_line_edit(String(snap.get("address", "")), "例如 203.0.113.10:8765 或 wss://rail.example.com/voice", 380.0, 120)
	cv.add_child(_make_field_row("服务器地址", _net_address_edit))
	_net_code_edit = _make_line_edit(String(snap.get("code", "")), "4 位临时联机号", 120.0, 16)
	var code_row := _make_field_row("联机号", _net_code_edit)
	var host := _make_glass_button("发起", "", 88.0, 40.0, LOOK_BTN, 13, 17, 10.0)
	host.pressed.connect(_on_net_host_pressed)
	code_row.add_child(host)
	var copy := _make_glass_button("复制", "", 88.0, 40.0, LOOK_BTN, 13, 17, 10.0)
	copy.pressed.connect(_on_net_copy_code)
	code_row.add_child(copy)
	cv.add_child(code_row)
	_net_name_edit = _make_line_edit(String(snap.get("name", "司机")), "对方看到的称呼", 200.0, 24)
	cv.add_child(_make_field_row("称呼", _net_name_edit))
	var btn_row := _make_flow(10.0, 8.0)
	cv.add_child(btn_row)
	_net_join_btn = _make_glass_button("加入联机", "", 132.0, 42.0, LOOK_BTN_PRIMARY, 13, 17, 10.0, true)
	_net_join_btn.pressed.connect(_on_net_join_pressed)
	_net_join_btn.visible = not (online or busy)
	btn_row.add_child(_net_join_btn)
	_net_leave_btn = _make_glass_button("断开中继", "", 132.0, 42.0, LOOK_BTN, 13, 17, 10.0)
	_net_leave_btn.pressed.connect(_on_net_leave_pressed)
	_net_leave_btn.visible = online or busy
	btn_row.add_child(_net_leave_btn)
	var back_btn := _make_glass_button("返回首页", "", 118.0, 42.0, LOOK_BTN, 13, 17, 10.0)
	back_btn.pressed.connect(_on_back_home_pressed)
	btn_row.add_child(back_btn)

	var voice := _make_card(LOOK_CARD, 18.0, 13.0)
	body.add_child(voice)
	var vv := VBoxContainer.new()
	vv.add_theme_constant_override("separation", 8)
	voice.add_child(vv)
	vv.add_child(_make_label("语音（扬声器与麦克风）", 16, COL_TEXT, true))
	var dev_row := _make_flow(10.0, 8.0)
	vv.add_child(dev_row)
	var audio = _net_audio()
	var mic_name := "默认输入设备"
	var out_name := "默认输出设备"
	if audio != null:
		mic_name = audio.mic_device if String(audio.mic_device) != "" else "默认输入设备"
		out_name = audio.output_device if String(audio.output_device) != "" else "默认输出设备"
	_net_mic_btn = _make_glass_button("麦克风 · %s" % _short_device(mic_name), "mic", 268.0, 42.0, LOOK_BTN, 13, 17, 10.0)
	_net_mic_btn.custom_minimum_size.x = 0
	_net_mic_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_mic_btn.pressed.connect(_on_net_cycle_mic)
	dev_row.add_child(_net_mic_btn)
	_net_out_btn = _make_glass_button("扬声器 · %s" % _short_device(out_name), "sound", 268.0, 42.0, LOOK_BTN, 13, 17, 10.0)
	_net_out_btn.custom_minimum_size.x = 0
	_net_out_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_out_btn.pressed.connect(_on_net_cycle_out)
	dev_row.add_child(_net_out_btn)
	var refresh := _make_glass_button("重新扫描设备", "", 148.0, 42.0, LOOK_BTN, 13, 17, 10.0)
	refresh.custom_minimum_size.x = 0
	refresh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	refresh.pressed.connect(_on_net_refresh_devices)
	dev_row.add_child(refresh)
	var test_btn := _make_glass_button("测试扬声器", "sound", 142.0, 42.0, LOOK_BTN, 13, 17, 10.0)
	test_btn.custom_minimum_size.x = 0
	test_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	test_btn.pressed.connect(_on_net_test_speaker)
	dev_row.add_child(test_btn)
	_net_mic_caption = _make_label("麦克风电平", 12, COL_MUTED)
	vv.add_child(_net_mic_caption)
	var mic_meter := _make_meter(340.0, Color(0.72, 0.92, 1.0, 0.92))
	vv.add_child(mic_meter["holder"])
	_net_mic_fill = mic_meter["fill"]
	_net_peer_caption = _make_label("对方语音", 12, COL_MUTED)
	vv.add_child(_net_peer_caption)
	var peer_meter := _make_meter(340.0, Color(0.78, 1.0, 0.82, 0.92))
	vv.add_child(peer_meter["holder"])
	_net_peer_fill = peer_meter["fill"]
	vv.add_child(_make_label("按住 %s 说话（联机中生效，打字时不会触发）；松开即停止上行。对方语音从所选扬声器播放。" % ptt_key, 12, COL_MUTED, false, false, true))

	_refresh_network_live()

func _make_field_row(caption: String, field: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var l := _make_label(caption, 13, COL_MUTED)
	l.custom_minimum_size = Vector2(84.0, 0.0)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	row.add_child(field)
	return row

func _make_line_edit(value: String, placeholder: String, width: float, max_len: int = 0) -> LineEdit:
	var e := LineEdit.new()
	e.text = value
	e.placeholder_text = placeholder
	e.custom_minimum_size = Vector2(width, 40.0)
	if max_len > 0:
		e.max_length = max_len
	e.add_theme_font_override("font", fonts.ui)
	e.add_theme_font_size_override("font_size", int(round(14.0 * FONT_SCALE)))
	e.add_theme_color_override("font_color", COL_TEXT)
	e.add_theme_color_override("font_placeholder_color", Color(0.86, 0.90, 0.95, 0.50))
	e.add_theme_color_override("caret_color", COL_TEXT)
	e.add_theme_color_override("selection_color", Color(0.78, 0.90, 1.0, 0.30))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.04, 0.05, 0.07, 0.34)
	normal.border_color = Color(1.0, 1.0, 1.0, 0.34)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(12)
	normal.content_margin_left = 12.0
	normal.content_margin_right = 12.0
	normal.content_margin_top = 6.0
	normal.content_margin_bottom = 6.0
	var focused := normal.duplicate() as StyleBoxFlat
	focused.border_color = Color(1.0, 1.0, 1.0, 0.74)
	focused.set_border_width_all(2)
	e.add_theme_stylebox_override("normal", normal)
	e.add_theme_stylebox_override("focus", focused)
	e.add_theme_stylebox_override("read_only", normal)
	return e

func _make_meter(width: float, tint: Color) -> Dictionary:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(width, 9.0)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := Panel.new()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sbg := StyleBoxFlat.new()
	sbg.bg_color = Color(1.0, 1.0, 1.0, 0.16)
	sbg.set_corner_radius_all(5)
	bg.add_theme_stylebox_override("panel", sbg)
	holder.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var fill := Panel.new()
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sfl := StyleBoxFlat.new()
	sfl.bg_color = tint
	sfl.set_corner_radius_all(5)
	fill.add_theme_stylebox_override("panel", sfl)
	holder.add_child(fill)
	fill.set_anchors_preset(Control.PRESET_TOP_LEFT)
	fill.size = Vector2(0.0, 9.0)
	fill.set_meta("bar_width", width)
	fill.set_meta("bar_height", 9.0)
	return {"holder": holder, "fill": fill}

func _short_device(name: String) -> String:
	var s := name.strip_edges()
	if s == "":
		return "系统默认"
	if s.length() > 18:
		return s.substr(0, 17) + "…"
	return s

func _process(_delta: float) -> void:
	if not _is_open or page != "network":
		return
	_refresh_network_live()

func _refresh_network_live() -> void:
	if main_ref == null or not main_ref.has_method("voice_snapshot"):
		return
	var snap: Dictionary = main_ref.voice_snapshot()
	var st := String(snap.get("state", "offline"))
	var rtt := int(snap.get("rtt", 0))
	var peers := int(snap.get("peers", 0))
	var detail := String(snap.get("detail", ""))
	var status_text := "当前状态 · 离线"
	var title := "尚未连接中继"
	var hint := "先填服务器地址；发起方点「发起」生成联机号，对方填同一串号点「加入联机」。"
	match st:
		"validating":
			status_text = "当前状态 · 校验地址"
			title = "正在检查服务器地址"
			hint = detail
		"connecting":
			status_text = "当前状态 · 连接中"
			title = "正在建立 WebSocket 连接"
			hint = detail
		"retrying":
			status_text = "当前状态 · 重连中"
			title = "连接中断，正在自动重试"
			hint = detail
		"online":
			status_text = "当前状态 · 在线 · 延迟 %d ms" % rtt
			title = "已联机 · 联机号 %s" % String(snap.get("code", ""))
			var ptt_key := "N"
			if main_ref.key_bindings != null:
				ptt_key = main_ref.key_bindings.key_name("voice_ptt")
			hint = "同房间 %d 人。按住 %s 说话，对方的车会出现在同一线路上。" % [peers, ptt_key]
	if _net_status_label != null and is_instance_valid(_net_status_label):
		_net_status_label.text = status_text
	if _net_title_label != null and is_instance_valid(_net_title_label):
		_net_title_label.text = title
	if _net_hint_label != null and is_instance_valid(_net_hint_label):
		_net_hint_label.text = hint
	var busy := st == "validating" or st == "connecting" or st == "retrying"
	if _net_join_btn != null and is_instance_valid(_net_join_btn):
		_net_join_btn.visible = not (st == "online" or busy)
	if _net_leave_btn != null and is_instance_valid(_net_leave_btn):
		_net_leave_btn.visible = st == "online" or busy
	var mic_raw := clampf(float(snap.get("mic_level", 0.0)), 0.0, 1.0)
	var peer_raw := clampf(float(snap.get("peer_level", 0.0)), 0.0, 1.0)
	var mic := clampf(mic_raw * 5.0, 0.0, 1.0)
	var peer := clampf(peer_raw * 4.0, 0.0, 1.0)
	_set_meter(_net_mic_fill, mic)
	_set_meter(_net_peer_fill, peer)
	if _net_mic_caption != null and is_instance_valid(_net_mic_caption):
		_net_mic_caption.text = "麦克风电平 · %d%%%s" % [int(round(mic_raw * 100.0)), " · 发送中" if bool(snap.get("transmitting", false)) else ""]
	if _net_peer_caption != null and is_instance_valid(_net_peer_caption):
		_net_peer_caption.text = "对方语音 · %d%%" % int(round(peer_raw * 100.0))

func _set_meter(fill: Control, ratio: float) -> void:
	if fill == null or not is_instance_valid(fill):
		return
	var w := float(fill.get_meta("bar_width", 340.0))
	var h := float(fill.get_meta("bar_height", 9.0))
	fill.size = Vector2(w * clampf(ratio, 0.0, 1.0), h)

## 发起：现场生成一串临时联机号，自动复制，并立刻用这串号进房。
func _on_net_host_pressed() -> void:
	var code := JHRailVoiceLink.make_session_code()
	if _net_code_edit != null and is_instance_valid(_net_code_edit):
		_net_code_edit.text = code
	DisplayServer.clipboard_set(code)
	notice = "已发起联机，联机号 %s 已复制，发给对方即可。" % code
	_net_begin_with(code)

func _net_begin_with(code: String) -> void:
	var link = _net_link()
	if link == null:
		notice = "联机模块尚未就绪。"
		_build_page()
		return
	var addr := _net_address_edit.text if _net_address_edit != null and is_instance_valid(_net_address_edit) else ""
	var nm := _net_name_edit.text if _net_name_edit != null and is_instance_valid(_net_name_edit) else ""
	if main_ref.has_method("_push_voice_state"):
		main_ref._push_voice_state()
	var res: Dictionary = link.begin(addr, code, nm)
	if not bool(res.get("ok", false)):
		notice = String(res.get("msg", "无法连接"))
	_build_page()

func _on_net_copy_code() -> void:
	var code := _net_code_edit.text.strip_edges() if _net_code_edit != null and is_instance_valid(_net_code_edit) else ""
	if code == "":
		notice = "联机号为空。"
	else:
		DisplayServer.clipboard_set(code)
		notice = "联机号 %s 已复制。" % code
	_build_page()

## 加入：用输入框里的那串联机号进房（对方发起后复制给你的号）。
func _on_net_join_pressed() -> void:
	var code := _net_code_edit.text.strip_edges() if _net_code_edit != null and is_instance_valid(_net_code_edit) else ""
	if code == "":
		notice = "联机号是空的：让对方点「发起」把号复制给你，粘贴进来再点「加入联机」。"
		_build_page()
		return
	_net_begin_with(code.to_upper())

func _on_net_leave_pressed() -> void:
	var link = _net_link()
	if link != null:
		link.disconnect_user()
	notice = "已断开中继。"
	_build_page()

func _on_net_cycle_mic() -> void:
	var audio = _net_audio()
	if audio == null:
		notice = "语音模块尚未就绪。"
		_build_page()
		return
	var picked: String = audio.cycle_input_device(1)
	JHRailPrefs.save_patch({"voice_mic": picked})
	notice = "麦克风切换为：%s" % (picked if picked != "" else "系统默认")
	_build_page()

func _on_net_cycle_out() -> void:
	var audio = _net_audio()
	if audio == null:
		notice = "语音模块尚未就绪。"
		_build_page()
		return
	var picked: String = audio.cycle_output_device(1)
	JHRailPrefs.save_patch({"voice_out": picked})
	notice = "扬声器切换为：%s" % (picked if picked != "" else "系统默认")
	_build_page()

func _on_net_refresh_devices() -> void:
	var audio = _net_audio()
	if audio != null:
		audio.refresh_devices()
	notice = "已重新扫描音频设备。"
	_build_page()

func _on_net_test_speaker() -> void:
	var audio = _net_audio()
	if audio == null:
		notice = "语音模块尚未就绪。"
		_build_page()
		return
	audio.play_test_tone()
	notice = "已在所选扬声器播放测试音；听不到就换一个输出设备再试。"
	_build_page()

# ---------------- 设置页 ----------------

func _build_settings_page(body: VBoxContainer) -> void:
	_build_quality_card(body)
	var ai_card := _make_card(LOOK_CARD,18.0,13.0)
	body.add_child(ai_card)
	preload("res://src/editor/ai_provider.gd").settings(ai_card)
	_build_shortcut_group(body, JHRailKeyBindings.GROUP_DRIVE)
	_build_shortcut_group(body, JHRailKeyBindings.GROUP_UI)

	var touch_card := _make_card(LOOK_CARD, 18.0, 13.0)
	body.add_child(touch_card)
	var tr := HBoxContainer.new()
	tr.add_theme_constant_override("separation", 12)
	touch_card.add_child(tr)
	var tv := VBoxContainer.new()
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_theme_constant_override("separation", 2)
	tr.add_child(tv)
	tv.add_child(_make_label("触屏驾驶面板", 16, COL_TEXT, true))
	tv.add_child(_make_label("统一控制环境栏、驾驶仪表、开关、操纵杆和折叠按钮。", 13, COL_MUTED))
	var touch_on := bool(main_ref.hud._touch_drive_enabled) if main_ref != null and main_ref.hud != null else true
	var tb := _make_glass_button("关闭面板" if touch_on else "开启面板", "", 112.0, 42.0, LOOK_BTN, 13, 16, 10.0)
	tb.name = "TouchDriveToggle"
	tb.set_active(touch_on)
	tb.pressed.connect(_on_touch_toggle_pressed)
	tr.add_child(tb)

	var quick := _make_card(LOOK_CARD, 18.0, 13.0)
	body.add_child(quick)
	var qv := VBoxContainer.new()
	qv.add_theme_constant_override("separation", 8)
	quick.add_child(qv)
	qv.add_child(_make_label("快捷入口", 16, COL_TEXT, true))
	var qr := _make_flow(10.0, 8.0)
	qv.add_child(qr)
	var qr1 := _make_glass_button("线路", "route", 132.0, 44.0, LOOK_BTN, 13, 17, 10.0)
	qr1.pressed.connect(_on_tile_activated.bind("routes"))
	qr.add_child(qr1)
	var qr2 := _make_glass_button("车辆", "train", 132.0, 44.0, LOOK_BTN, 13, 17, 10.0)
	qr2.pressed.connect(_on_tile_activated.bind("vehicles"))
	qr.add_child(qr2)
	var qr3 := _make_glass_button("插件管理", "plug", 142.0, 44.0, LOOK_BTN, 13, 17, 10.0)
	qr3.pressed.connect(_open_plugin_window)
	qr.add_child(qr3)
	qr.add_child(_make_spacer(true))


func _quality_main_val(key: String, fallback: Variant) -> Variant:
	if main_ref == null:
		return fallback
	var v: Variant = main_ref.get(key)
	return fallback if v == null else v

## 选中/未选中的整套外观：建页与运行期切换必须共用，否则白底板只会留在建页时那颗按钮上
## （用户 2026-12-28：点了 FXAA 但白底还挂在上一颗上，看着像「选不中」）。
func _apply_quality_selection(button: JHRailHomeWidgets.GlassButton, active: bool) -> void:
	button.glass.apply_look(LOOK_BTN_PRIMARY if active else LOOK_BTN)
	button.set_active(active)
	var old := button.get_node_or_null("ActiveFill")
	if old != null:
		button.remove_child(old)
		old.queue_free()
	if active:
		# 选中项要有真白底：光靠玻璃 tint 只是提亮，看不出「被选中」，这里垫一层白色圆角面板。
		button.glass.set_emphasis(0.68)
		button.label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 1.0))
		var bg := Panel.new()
		bg.name = "ActiveFill"
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1.0, 1.0, 1.0, 0.38)
		sb.set_corner_radius_all(14)
		bg.add_theme_stylebox_override("panel", sb)
		button.add_child(bg)
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		button.move_child(bg, 1)
	else:
		# 未选中压暗一档，让选中项在手机上也能一眼看出来。
		button.label.add_theme_color_override("font_color", Color(0.80, 0.84, 0.90, 0.86))

func _quality_btn(text: String, active: bool, w: float, cb: Callable) -> JHRailHomeWidgets.GlassButton:
	# 选中项要一眼分得出来（用户 2026-12-28）：更白的玻璃底 + 更亮描边 + 纯白字。
	var look: Dictionary = LOOK_BTN
	if active:
		look = LOOK_BTN_PRIMARY.duplicate(true)
		look["tint"] = Color(0.85, 0.89, 0.95, 0.58)
		look["border"] = 0.70
		look["sheen"] = 0.55
	var b := _make_glass_button(text, "", w, 38.0, look, 12, 15, 9.0, active)
	_apply_quality_selection(b, active)
	b.pressed.connect(cb)
	return b

func _quality_section(v: VBoxContainer, title: String, hint: String = "") -> HFlowContainer:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	v.add_child(row)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	row.add_child(head)
	var tl := _make_label(title, 13, COL_TEXT, true)
	tl.custom_minimum_size = Vector2(92.0, 0.0)
	head.add_child(tl)
	if hint != "":
		var hl := _make_label(hint, 12, COL_MUTED)
		hl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(hl)
	var flow := _make_flow(8.0, 6.0)
	row.add_child(flow)
	return flow

func _quality_summary() -> String:
	var qp := String(_quality_main_val("quality_preset", "medium"))
	var preset_names := {"low": "低", "medium": "中", "high": "高", "ultra": "极致"}
	var aa_m := String(_quality_main_val("aa_mode", "msaa4"))
	var sc_v := float(_quality_main_val("render_scale", 1.0))
	if OS.has_feature("android") and int(_quality_main_val("_android_scale_guard", 0)) == 2:
		sc_v = 1.0
	if bool(_quality_main_val("fsr_active", false)):
		aa_m = "FSR 2"
		sc_v = 0.67
	elif bool(_quality_main_val("dlss_active", false)):
		aa_m = "DLSS"
		sc_v = 0.66
	var sh_m := String(_quality_main_val("shadow_quality", "medium"))
	var tx_m := String(_quality_main_val("texture_quality", "medium"))
	var shadow_names := {"off": "关", "low": "低", "medium": "中", "high": "高"}
	var texture_names := {"low": "低", "medium": "中", "high": "高"}
	var post_bits: Array[String] = []
	for pb in [["ssao", "SSAO"], ["ssr", "SSR"], ["glow", "辉光"], ["volfog", "体积雾"]]:
		if bool(_quality_main_val("quality_post_" + String(pb[0]), true)):
			post_bits.append(String(pb[1]))
	var post_summary := "全开" if post_bits.size() == 4 else ("全关" if post_bits.is_empty() else " · ".join(PackedStringArray(post_bits)))
	return "当前预设：%s · 抗锯齿 %s · 渲染缩放 %d%% · 阴影 %s · 贴图 %s · 后处理 %s" % [String(preset_names.get(qp, "自定义")), String(QUALITY_AA_LABELS.get(aa_m, aa_m)), int(round(sc_v * 100.0)), String(shadow_names.get(sh_m, sh_m)), String(texture_names.get(tx_m, tx_m)), post_summary]

# Separate sibling of the hidden home root. Never run showcase/enter-driving
# code here: both can change the player camera and the HUD visibility.
func open_drive_quality() -> void:
	if _drive_quality != null or _is_open:
		return
	main_ref.hud.quality_open = true
	_back_quit = get_tree().quit_on_go_back
	get_tree().quit_on_go_back = false
	_drive_quality = Control.new()
	_drive_quality.name = "DriveQuality"
	_drive_quality.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_drive_quality)
	_drive_quality.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := _make_card(LOOK_CARD, 12, 10)
	_drive_quality.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_right = -12
	panel.offset_top = 12
	panel.offset_bottom = -12
	var resize := func():
		panel.offset_left = -minf(680.0, _drive_quality.size.x - 12.0)
	_drive_quality.resized.connect(resize)
	resize.call()
	var v := VBoxContainer.new()
	panel.add_child(v)
	var close_btn := _make_glass_button("返回驾驶", "", 124.0, 42.0, LOOK_BTN_PRIMARY, 14, 18, 12.0, true)
	close_btn.name = "CloseDriveQuality"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	close_btn.pressed.connect(close_drive_quality)
	v.add_child(close_btn)
	_drive_scroll = ScrollContainer.new()
	_drive_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_drive_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_drive_scroll)
	_drive_body = VBoxContainer.new()
	_drive_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drive_scroll.add_child(_drive_body)
	_build_quality_card(_drive_body)

func close_drive_quality() -> void:
	if _drive_quality == null:
		return
	get_tree().quit_on_go_back = _back_quit
	main_ref.hud.quality_open = false
	remove_child(_drive_quality)
	_drive_quality.queue_free()
	_drive_quality = null
	_drive_scroll = null
	_drive_body = null

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and _drive_quality != null:
		close_drive_quality.call_deferred()

func _build_quality_card(body: VBoxContainer) -> void:
	var card := _make_card(LOOK_CARD, 18.0, 13.0)
	card.name = "QualitySettingsCard"
	body.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 9)
	card.add_child(v)
	var qp := String(_quality_main_val("quality_preset", "medium"))
	var preset_names := {"low": "低", "medium": "中", "high": "高", "ultra": "极致"}
	var aa_m := String(_quality_main_val("aa_mode", "msaa4"))
	var header := VBoxContainer.new()
	header.add_theme_constant_override("separation", 2)
	v.add_child(header)
	header.add_child(_make_label("画质设置", 16, COL_TEXT, true))
	var summary := _make_label(_quality_summary(), 12, COL_MUTED, false, false, true)
	summary.name = "QualitySummary"
	header.add_child(summary)

	# 预设
	var fp := _quality_section(v, "画质预设", "一键调整画质；单项调整后记为自定义")
	for pid in ["low", "medium", "high", "ultra"]:
		var b := _quality_btn(String(preset_names[pid]), qp == pid, 92.0, _on_quality_preset.bind(pid))
		b.name = "QualityPreset_" + pid
		fp.add_child(b)
	if OS.has_feature("android") and main_ref != null and main_ref.has_method("set_frame_stats"):
		var mobile_tools := _quality_section(v, "移动端", "帧率统计每秒刷新。视觉暂留可独立调节。")
		var stats_on := bool(_quality_main_val("frame_stats", false))
		var stats := _quality_btn("帧率统计 · 开" if stats_on else "帧率统计 · 关", stats_on, 150.0, func():
			main_ref.set_frame_stats(not stats_on)
			_quality_after_change("帧率统计已关闭" if stats_on else "帧率统计已开启")
		)
		stats.name = "QualityFrameStats"
		mobile_tools.add_child(stats)
		var feedback := _make_label("", 14, COL_TEXT)
		var copy_log := _quality_btn("复制诊断日志", false, 178, func():
			feedback.text = preload("res://src/ui/android_diagnostics.gd").copy_log(JHRailPrefs.load_data())
		)
		copy_log.name = "CopyAndroidDiagnostics"
		mobile_tools.add_child(copy_log)
		mobile_tools.add_child(feedback)
		if OS.has_feature("jh_zero_test"):
			_zero_panel(v)
		else:
			_neural_panel(v)
	var fsr_on := bool(_quality_main_val("fsr_active", false))
	var active := bool(_quality_main_val("dlss_active", false)) or fsr_on
	if not OS.has_feature("mobile") and not bool(_quality_main_val("mobile_render", false)):
		var selected := bool(_quality_main_val("dlss_requested", false))
		var toggle := _quality_btn("DLSS", selected, 92.0, func():
			var enabled := not selected
			main_ref.dlss_requested = enabled
			JHRailPrefs.save_patch({"dlss": enabled})
			_quality_after_change("DLSS 设置已保存，重启后生效")
		)
		toggle.name = "QualityDLSS"
		toggle.disabled = not bool(_quality_main_val("dlss_available", false))
		var row := _make_flow(8.0, 6.0)
		v.add_child(row)
		row.add_child(toggle)
		var rt := get_viewport().get_meta("jh_hybrid") as CompositorEffect if get_viewport().has_meta("jh_hybrid") else null
		var rt_on := rt != null and rt.enabled
		var rtx := _quality_btn("RTX", rt_on, 92.0, func():
			main_ref.set_hybrid_rt(not rt_on)
			_quality_after_change("RTX 已关闭" if rt_on else "RTX 已开启")
		)
		rtx.name = "QualityRTX"
		rtx.disabled = rt == null
		row.add_child(rtx)
		var fsr := _quality_btn("FSR 2", fsr_on, 92.0, func():
			main_ref.set_fsr(not fsr_on)
			_quality_after_change("FSR 2 已关闭" if fsr_on else "FSR 2 已开启")
		)
		fsr.name = "QualityFSR"
		fsr.disabled = not bool(_quality_main_val("fsr_available", false)) or bool(_quality_main_val("dlss_active", false))
		row.add_child(fsr)
	if active:
		aa_m = ""
	# 抗锯齿
	var faa := _quality_section(v, "抗锯齿", "MSAA 平滑几何边缘，SMAA / FXAA 处理画面边缘，TAA 减少运动闪烁")
	for mid in QUALITY_AA_LABELS:
		var b := _quality_btn(QUALITY_AA_LABELS[mid], aa_m == mid, 92.0, _on_quality_aa.bind(mid))
		b.name = "QualityAA_" + mid
		b.disabled = active
		faa.add_child(b)
	# 渲染缩放
	var sc_v := float(_quality_main_val("render_scale", 1.0))
	var native_only := OS.has_feature("android") and int(_quality_main_val("_android_scale_guard", 0)) == 2
	if native_only:
		sc_v = 1.0
	if active:
		sc_v = 0.67 if fsr_on else 0.66
	var fsc := _quality_section(v, "渲染缩放", "降低 3D 内部渲染分辨率，再缩放回窗口")
	var scales := [[0.5, "50%"], [0.67, "67%"], [1.0, "100%"]]
	if OS.has_feature("android"):
		scales.push_front([0.35, "35%"])
		scales.insert(2, [0.85, "85%"])
	else:
		scales.insert(2, [0.85, "85%"])
	for sv in scales:
		var vv := float(sv[0])
		var b := _quality_btn(String(sv[1]), absf(sc_v - vv) < 0.02, 92.0, _on_quality_scale.bind(vv))
		b.name = "QualityScale_%d" % int(round(vv * 100.0))
		b.disabled = active or native_only
		fsc.add_child(b)
	# 阴影质量
	var sh_m := String(_quality_main_val("shadow_quality", "medium"))
	var fsh := _quality_section(v, "阴影质量", "平行光阴影图集、软阴影过滤与接触阴影；关闭后不再投射阳光阴影")
	for tier in [["off", "关"], ["low", "低"], ["medium", "中"], ["high", "高"]]:
		var tid0 := String(tier[0])
		var b := _quality_btn(String(tier[1]), sh_m == tid0, 92.0, _on_quality_shadow.bind(tid0))
		b.name = "QualityShadow_" + tid0
		fsh.add_child(b)
	# 贴图质量
	var tx_m := String(_quality_main_val("texture_quality", "medium"))
	var ftx := _quality_section(v, "贴图质量", "全局 mipmap 偏置：低档更省带宽、远景更糊；高档更锐利")
	for tier in [["low", "低"], ["medium", "中"], ["high", "高"]]:
		var tid1 := String(tier[0])
		var b := _quality_btn(String(tier[1]), tx_m == tid1, 92.0, _on_quality_texture.bind(tid1))
		b.name = "QualityTexture_" + tid1
		ftx.add_child(b)
	# 后处理
	var fpost := _quality_section(v, "后处理", "独立开关，立即生效")
	for pb in [["ssao", "SSAO"], ["ssr", "SSR"], ["glow", "辉光"], ["volfog", "体积雾"]]:
		var pk := String(pb[0])
		var on := bool(_quality_main_val("quality_post_" + pk, true))
		var b := _quality_btn("%s · %s" % [String(pb[1]), "开" if on else "关"], on, 112.0, _on_quality_post.bind(pk))
		b.name = "QualityPost_" + pk
		fpost.add_child(b)
	var has_shutter: bool = main_ref != null and main_ref.has_method("supports_motion_blur") and main_ref.supports_motion_blur()
	var has_trail: bool = main_ref != null and main_ref.has_method("supports_persistence") and main_ref.supports_persistence()
	var shutter := int(_quality_main_val("motion_shutter", 120))
	if has_shutter:
		var fm := _quality_section(v, "运动模糊", "快门越慢，拖影越长。默认 1/120 秒，不随预设改变")
		for hz in MOTION_SHUTTERS:
			var b := _quality_btn(MOTION_SHUTTERS[hz], shutter == hz, 112.0, _on_motion_shutter.bind(hz))
			b.name = "MotionShutter_%d" % hz
			fm.add_child(b)
	# 手机端没有快门（Forward Mobile 写不回颜色），改用按场景深度重投影的动态模糊 / 暂留。
	if has_trail and (not has_shutter or shutter != 0):
		var persistence := int(_quality_main_val("motion_persistence", 12))
		var section_title := "视觉暂留" if has_shutter else "动态模糊 · 视觉暂留"
		var hint_text := "掠过的景物逐渐淡去；关闭后只保留快门模糊" if has_shutter \
				else "范围跟随列车模型：只模糊车体附近，随实际距离逐渐减弱到清晰；追车时车体保持清晰，自由视角下由车体自身运动产生拖影"
		var fv := _quality_section(v, section_title, hint_text)
		for ms in MOTION_PERSISTENCE:
			var b := _quality_btn(MOTION_PERSISTENCE[ms], persistence == ms, 112.0, _on_motion_persistence.bind(ms))
			b.name = "MotionPersistence_%d" % ms
			fv.add_child(b)
	# 全局 LOD：同时决定景物分块、草地近景半径、农田近/中景 LOD 与网格 LOD 阈值
	var cur_od := float(_quality_main_val("object_load_distance", 470.0))
	var fod := _quality_section(v, "全局视距与 LOD", "地面与景物共用视距，远端渐隐入雾（当前 %.0f m）" % cur_od)
	for om in [[250.0, "250 m"], [350.0, "350 m"], [400.0,"400 m"], [470.0, "470 m"], [620.0, "620 m"], [760.0, "760 m"]]:
		var mv := float(om[0])
		var b := _quality_btn(String(om[1]), absf(cur_od - mv) < 5.0, 92.0, _on_quality_lod.bind(mv))
		b.name = "QualityLOD_%d" % int(mv)
		fod.add_child(b)
	v.add_child(_make_label("改动即时生效并保存；草地与农田跟随全局 LOD，不再单独调节。", 12, COL_MUTED, false, false, true))

func _quality_after_change(msg: String) -> void:
	if _drive_quality != null:
		var offset := _drive_scroll.scroll_vertical
		for child in _drive_body.get_children():
			_drive_body.remove_child(child)
			child.queue_free()
		_build_quality_card(_drive_body)
		_drive_scroll.set_deferred("scroll_vertical", offset)
	else:
		notice = msg
		_build_page(true)
	if main_ref != null and main_ref.hud != null:
		main_ref.hud.show_toast(msg, "info")

func _on_quality_preset(id: String) -> void:
	if main_ref != null and main_ref.has_method("apply_quality_preset"):
		main_ref.apply_quality_preset(id)
	var pn := {"low": "低", "medium": "中", "high": "高", "ultra": "极致"}
	_quality_after_change("画质预设：%s" % String(pn.get(id, id)))

func _on_quality_aa(mode: String) -> void:
	if main_ref == null or not main_ref.has_method("set_quality_aa") or mode == main_ref.aa_mode:
		return
	main_ref.set_quality_aa(mode)
	if _drive_quality != null:
		_quality_after_change("抗锯齿：%s" % QUALITY_AA_LABELS[mode])
		return
	# Keep the scroll container and shortcut controls alive while the renderer switches.
	var card := page_host.find_child("QualitySettingsCard", true, false)
	var summary := card.find_child("QualitySummary", true, false) as Label
	summary.text = _quality_summary()
	for pattern in ["QualityAA_*", "QualityPreset_*"]:
		for button in card.find_children(pattern, "Button", true, false):
			var active: bool = button.name == "QualityAA_" + main_ref.aa_mode or button.name == "QualityPreset_" + main_ref.quality_preset
			_apply_quality_selection(button as JHRailHomeWidgets.GlassButton, active)
	notice = "抗锯齿：%s" % QUALITY_AA_LABELS[main_ref.aa_mode]
	var old_notice := page_host.get_node_or_null("PageNotice")
	if old_notice != null:
		page_host.remove_child(old_notice)
		old_notice.queue_free()
	var strip := _make_strip(notice, COL_ACCENT, 12)
	strip.name = "PageNotice"
	page_host.add_child(strip)
	page_host.move_child(strip, 1)
	if main_ref.hud != null:
		main_ref.hud.show_toast(notice, "info")

func _on_quality_scale(v: float) -> void:
	if main_ref != null and main_ref.has_method("set_render_scale"):
		main_ref.set_render_scale(v)
	_quality_after_change("渲染缩放：%d%%" % int(round(v * 100.0)))

func _on_quality_post(key: String) -> void:
	var names := {"ssao": "SSAO", "ssr": "SSR", "glow": "辉光", "volfog": "体积雾"}
	var cur := bool(_quality_main_val("quality_post_" + key, true))
	if main_ref != null and main_ref.has_method("set_post_effect"):
		main_ref.set_post_effect(key, not cur)
	_quality_after_change("后处理 %s：%s" % [String(names.get(key, key)), "开" if not cur else "关"])

func _on_motion_shutter(hz: int) -> void:
	main_ref.set_motion_shutter(hz)
	_quality_after_change("运动模糊：" + String(MOTION_SHUTTERS[hz]))

func _on_motion_persistence(ms: int) -> void:
	main_ref.set_motion_persistence(ms)
	_quality_after_change("视觉暂留：" + String(MOTION_PERSISTENCE[ms]))

func _on_quality_shadow(q: String) -> void:
	if main_ref != null and main_ref.has_method("set_shadow_quality"):
		main_ref.set_shadow_quality(q)
	var names := {"off": "关", "low": "低", "medium": "中", "high": "高"}
	_quality_after_change("阴影质量：%s" % String(names.get(q, q)))

func _on_quality_texture(q: String) -> void:
	if main_ref != null and main_ref.has_method("set_texture_quality"):
		main_ref.set_texture_quality(q)
	var names := {"low": "低", "medium": "中", "high": "高"}
	_quality_after_change("贴图质量：%s" % String(names.get(q, q)))

func _on_quality_lod(m: float) -> void:
	if main_ref != null and main_ref.has_method("set_object_load_distance"):
		main_ref.set_object_load_distance(m)
	_quality_after_change("全局 LOD：%.0f m" % m)
func _key_bindings() -> JHRailKeyBindings:
	if main_ref != null and main_ref.key_bindings != null:
		return main_ref.key_bindings
	if _fallback_bindings == null:
		_fallback_bindings = JHRailKeyBindings.new()
	return _fallback_bindings

func _build_shortcut_group(body: VBoxContainer, group_id: String) -> JHRailHomeWidgets.GlassPanel:
	var b := _key_bindings()
	var defs := b.actions_in_group(group_id)
	var card := _make_card(LOOK_CARD, 18.0, 13.0)
	card.name = "ShortcutCard_" + group_id
	body.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	var title_v := VBoxContainer.new()
	title_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_v.add_theme_constant_override("separation", 1)
	head.add_child(title_v)
	var group_title := "机车操作快捷键" if group_id == JHRailKeyBindings.GROUP_DRIVE else "驾驶辅助快捷键"
	title_v.add_child(_make_label(group_title, 16, COL_TEXT, true))
	var hint := "点击右侧键位后按下新键，立即保存；重复按键会自动与原操作交换，Esc 取消。"
	if group_id == JHRailKeyBindings.GROUP_UI:
		hint = "界面辅助操作同样可以改键；修改后驾驶台底部提示与天气台按钮会同步更新。"
	title_v.add_child(_make_label(hint, 12, COL_MUTED, false, false, true))
	if group_id == JHRailKeyBindings.GROUP_DRIVE:
		var reset_btn := _make_glass_button("恢复默认", "", 124.0, 46.0, LOOK_BTN, 13, 17, 10.0)
		reset_btn.name = "ResetShortcuts"
		reset_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		reset_btn.pressed.connect(_on_reset_shortcuts_pressed)
		head.add_child(reset_btn)
	var sep := ColorRect.new()
	sep.color = Color(0.92, 0.96, 1.0, 0.14)
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sep)
	for def in defs:
		var d: Dictionary = def
		var action_id := String(d["id"])
		var row := HBoxContainer.new()
		row.name = "ShortcutRow_" + action_id
		row.custom_minimum_size = Vector2(0.0, 56.0)
		row.add_theme_constant_override("separation", 14)
		v.add_child(row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info.add_theme_constant_override("separation", 1)
		row.add_child(info)
		info.add_child(_make_label(String(d["label"]), 14, COL_TEXT, true))
		info.add_child(_make_label(String(d["detail"]), 11, COL_MUTED, false, false, true))
		var waiting := _capture_action == action_id
		var key_text := "请按键…" if waiting else b.key_name(action_id)
		var key_btn := _make_glass_button(key_text, "", 148.0, 50.0, LOOK_BTN_PRIMARY if waiting else LOOK_BTN, 15, 18, 10.0, waiting)
		key_btn.name = "ShortcutKey_" + action_id
		key_btn.label.add_theme_font_override("font", fonts.mono)
		key_btn.label.add_theme_font_size_override("font_size", 20)
		key_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		key_btn.pressed.connect(_on_shortcut_button_pressed.bind(action_id))
		row.add_child(key_btn)
		_shortcut_buttons[action_id] = key_btn
		row.move_child(info, 0)
	return card

func _on_shortcut_button_pressed(action_id: String) -> void:
	_capture_action = action_id
	notice = "正在为「%s」录制新键；请直接按下新键，按 Esc 取消。" % _key_bindings().action_label(action_id)
	_build_page(true)

func _handle_shortcut_capture(ke: InputEventKey) -> void:
	if ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE:
		_cancel_shortcut_capture()
		return
	var code := ke.keycode if ke.keycode != 0 else ke.physical_keycode
	var b := _key_bindings()
	var action_id := _capture_action
	var result := b.set_key(action_id, code)
	notice = String(result.get("message", "改键失败。"))
	if bool(result.get("ok", false)):
		_capture_action = ""
		if main_ref != null and main_ref.hud != null:
			main_ref.hud.show_toast(notice, "success")
	_build_page(true)

func _cancel_shortcut_capture() -> void:
	_capture_action = ""
	notice = "已取消改键，原快捷键未变。"
	_build_page(true)

func _on_reset_shortcuts_pressed() -> void:
	_capture_action = ""
	_key_bindings().reset_defaults()
	notice = "已恢复全部默认快捷键。"
	if main_ref != null and main_ref.hud != null:
		main_ref.hud.show_toast(notice, "success")
	_build_page(true)


func _on_open_route_editor() -> void:
	if main_ref != null and main_ref.has_method("open_route_editor"):
		main_ref.open_route_editor("railway")

func _on_open_task_editor() -> void:
	if main_ref != null and main_ref.has_method("open_task_editor"):
		main_ref.open_task_editor("mission")


static func _neural_status(report: String, sdk: int) -> String:
	var fields := report.split("|")
	if fields.size() != 3:
		return "未取得 Vulkan 检测结果"
	var missing := fields[1].strip_edges()
	if missing == "unknown":
		return "Vulkan %s · 驱动能力未知" % fields[0]
	if sdk < 36:
		missing = ("需 Android 16+" if sdk > 0 else "系统版本未知") + " " + missing
	var common := "初筛通过" if missing.is_empty() else "未通过"
	var flow := common if fields[2] == "yes" else ("缺少光流" if fields[2] == "no" else "未确认")
	return "Vulkan %s · NSS %s · NFRU %s" % [fields[0],common,flow] + ("" if missing.is_empty() else "\n共同要求未满足：" + missing)

func _zero_panel(v: VBoxContainer) -> void:
	var row := _quality_section(v,"AI 插帧","默认按所选倍率申请插帧。开启刷新率自适应后，按屏幕可用刷新次数减少申请。")
	if not OS.has_method("jh_zerofg"):
		row.add_child(_make_label("未加载插帧接口",14,COL_TEXT))
		return
	var state := str(OS.call("jh_zerofg",-1))
	var max_factor := 4
	var scale_guard := 0
	var profile := str(OS.call("jh_zerofg", -10))
	if profile.is_valid_int():
		max_factor = int(OS.call("jh_zerofg", -12))
		scale_guard = int(OS.call("jh_zerofg", -11))
		var paths := ["Vulkan 增强", "Vulkan 标准交换链", "Vulkan 基础", "OpenGL ES"]
		var scales := ["可用超分", "双线性", "原生分辨率"]
		var details := "%s · %s · %s" % [paths[profile.to_int()], scales[scale_guard], "插帧上限 ×%d" % max_factor if max_factor else "插帧不可用"]
		var recovery := _quality_section(v, "启动兼容性", details)
		var retry := _quality_btn("下次启动重新检测", false, 202, func():
			var scheduled := str(OS.call("jh_zerofg", 132)) == "1"
			_quality_after_change("下次冷启动将重新检测图形功能" if scheduled else "无法重置启动记录")
		)
		retry.name = "AndroidGraphicsRecheck"
		recovery.add_child(retry)
	var current := state.get_slice("|",0).to_int()
	var selected := int(JHRailPrefs.load_data().get("zero_factor",2))
	if selected not in [2,3,4]:
		selected = 2
	if max_factor > 0:
		selected = mini(selected, max_factor)
	var enabled := current > 0
	var toggle := _quality_btn("已开启" if enabled else "已关闭",enabled,122,func():
		OS.call("jh_zerofg",0 if enabled else selected)
		JHRailPrefs.save_patch({"zero_enabled":not enabled})
		_quality_after_change("AI 插帧已关闭" if enabled else "AI 插帧 ×%d" % selected)
	)
	toggle.name = "ZeroFGEnable"
	toggle.disabled = max_factor == 0
	row.add_child(toggle)
	for factor: int in [2,3,4]:
		var caption := "×%d" % factor
		var button := _quality_btn(caption,current == factor,86,func():
			if current == factor:
				return
			OS.call("jh_zerofg",factor)
			JHRailPrefs.save_patch({"zero_factor":factor,"zero_enabled":true})
			_quality_after_change("AI 插帧 " + caption)
		)
		button.name = "ZeroFG%dx" % factor
		button.disabled = factor > max_factor
		row.add_child(button)
	var adaptive := str(OS.call("jh_zerofg",-3)) == "1"
	var adapt := _quality_btn("刷新率自适应 · 开" if adaptive else "刷新率自适应 · 关",adaptive,194,func():
		OS.call("jh_zerofg",110 if adaptive else 111)
		JHRailPrefs.save_patch({"zero_adaptive":not adaptive})
		_quality_after_change("按倍率申请插帧" if adaptive else "按刷新率分配插帧")
	)
	adapt.name = "ZeroFGAdaptive"
	adapt.disabled = max_factor == 0
	row.add_child(adapt)
	var sr := _quality_section(v,"SGSR 空间超分","在界面合成前放大 3D 画面。请选择低于 100% 的渲染比例。可单独使用。")
	var sr_on := str(OS.call("jh_zerofg",-2)) == "1"
	var sr_button := _quality_btn("SGSR · 开" if sr_on else "SGSR · 关",sr_on,148,func():
		OS.call("jh_zerofg",100 if sr_on else 101)
		JHRailPrefs.save_patch({"zero_sgsr":not sr_on})
		_quality_after_change("SGSR 已关闭" if sr_on else "SGSR 已开启")
	)
	sr_button.name = "ZeroSGSR"
	sr_button.disabled = scale_guard > 0
	sr.add_child(sr_button)
	# var describe := func(value: String) -> String:
	# 	var status := value.get_slice("|",1) if "|" in value else value
	# 	var sizes := str(OS.call("jh_zerofg",-4))
	# 	if sizes == "SGSR: bypass":
	# 		sizes = "SGSR 未放大（检查渲染比例和当前 3D 视口）"
	# 	return "AI 插帧 " + status + ("" if sizes.is_empty() else "\n" + sizes)
	# var result := _make_label(describe.call(state),14,COL_TEXT,true,false,true)
	# v.add_child(result)
	# var poll := Timer.new()
	# poll.wait_time = 0.5
	# result.add_child(poll)
	# poll.timeout.connect(func():
	# 	var live := str(OS.call("jh_zerofg",-1))
	# 	result.text = describe.call(live)
	# 	if live.get_slice("|", 0).to_int() != current or (sr_on and str(OS.call("jh_zerofg",-2)) == "0"):
	# 		poll.stop()
	# 		_quality_after_change(result.text)
	# )
	# poll.start()

	# Keep switch state in sync even when the diagnostic label is hidden.
	var sync := Timer.new()
	sync.wait_time = 0.5
	sr.add_child(sync)
	sync.timeout.connect(func():
		var live := str(OS.call("jh_zerofg",-1))
		if live.get_slice("|",0).to_int()!=current or (sr_on and str(OS.call("jh_zerofg",-2))=="0"):
			sync.stop()
			_quality_after_change("")
	)
	sync.start()

func _neural_panel(v: VBoxContainer) -> void:
	var ml_test := OS.has_feature("jh_ml_test") and OS.has_method("jh_ml_test")
	var row := _quality_section(v,"Arm 神经图形","选择项目后手动离屏实测，不接管游戏画面" if ml_test else "仅检测和保存意向，未运行 AI 模型")
	if OS.has_feature("jh_ml_test"):
		var state := OS.get_environment("JH_ML_LAYERS")
		var states := {"active":"Graph + Tensor 已加载（不是模型运行）","not_found":"未发现两层","missing_tensor":"缺 Tensor","missing_graph":"缺 Graph","old_api":"Vulkan 实例低于 1.3"}
		v.add_child(_make_label("ML 模拟层：" + str(states.get(state,"状态未知")),14,COL_TEXT,true,false,true))
	var prefs := JHRailPrefs.load_data()
	for entry in [["arm_nss","NSS 超分"],["arm_nfru","NFRU 插帧"]]:
		var key := String(entry[0])
		var title := String(entry[1])
		var requested := bool(prefs.get(key,ml_test))
		var button := _quality_btn(title + ((" · 已选" if ml_test else " · 已请求") if requested else " · 关"), requested, 176, func():
			var patch := {}
			patch[key] = not requested
			JHRailPrefs.save_patch(patch)
			_quality_after_change(title + (" 实测选择已保存" if ml_test else " 偏好已保存，未启用模型"))
		)
		button.name = key
		row.add_child(button)
	var sdk := OS.get_version_alias().get_slice("SDK ",1).get_slice(" ",0).to_int()
	var status := _neural_status(OS.get_environment("JH_ARM_NG_PROBE"),sdk)
	v.add_child(_make_label(RenderingServer.get_video_adapter_name()+" · API "+str(sdk)+("\n原生要求：" if ml_test else "\n")+status,13,COL_TEXT,false,false,true))
	if not ml_test:
		return
	var mask := int(bool(prefs.get("arm_nss",true))) + 2 * int(bool(prefs.get("arm_nfru",true)))
	var result := _make_label("",14,COL_TEXT,true,false,true)
	v.add_child(result)
	var poll := Timer.new()
	poll.wait_time = 0.5
	result.add_child(poll)
	var refresh := func(mode: int):
		var message := str(OS.call("jh_ml_test",mode))
		result.text = message if not message.is_empty() else ("首次编译可能较慢，每次启动可测一轮。" if mask else "请先选择 NSS 或 NFRU。")
		if "测试结束" in message:
			poll.stop()
	poll.timeout.connect(refresh.bind(0))
	poll.start()
	refresh.call(0)
	var run := _quality_btn("离屏实测",false,150,func():
		refresh.call(mask)
	)
	run.name = "ArmMLRun"
	row.add_child(run)




