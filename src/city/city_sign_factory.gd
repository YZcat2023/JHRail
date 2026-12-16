class_name CitySignFactory
extends RefCounted
## 运行时参数化生成 1990s–2000s 街边招牌：随机面板、立体字、做旧、虚构店名与虚构号段。
## 不使用预制招牌图集。店名只由「虚构街坊名 + 通用业态」组合，不含任何真实品牌/连锁名。

const PANEL_SHADER := preload("res://src/city/city_sign_panel.gdshader")

const PREFIXES := [
	"青瓦坊", "河沿街", "石臼巷", "栖榆里", "南塘埂", "望槐巷", "柳井湾", "松门坊",
	"锦溪埠", "安澜里", "丰乐埂", "竹篾坊", "老盐仓", "双井台", "茶亭巷", "柿树坪",
]
const TRADES := [
	"粮油铺", "副食店", "五金铺", "小卖部", "理发店", "裁缝铺", "面馆", "杂货店",
	"修表铺", "茶铺", "早点铺", "日杂店", "照相馆", "布店", "修车行", "文具店",
]
const SUBLINES := [
	"日用百货 ｜ 烟酒副食", "修配钥匙 ｜ 配镜刻章", "针头线脑 ｜ 布匹成衣", "早点面食 ｜ 冷饮茶座",
	"粮油米面 ｜ 调味酱菜", "公用电话 ｜ 代收信件", "农机配件 ｜ 五金电料", "照相冲印 ｜ 胶卷电池",
]
## 保守的禁用表：仅用于确保虚构店名不会误入常见真实商业/连锁词汇。
const BANNED_TERMS := [
	"沃尔玛", "家乐福", "大润发", "华联", "联华", "永辉", "物美", "麦德龙", "宜家", "7-11", "711", "全家", "罗森", "美宜佳",
	"肯德基", "麦当劳", "必胜客", "星巴克", "可口可乐", "百事", "康师傅", "统一", "娃哈哈", "农夫山泉", "蒙牛", "伊利",
	"同仁堂", "老百姓", "大参林", "益丰", "国美", "苏宁", "永乐", "迪信通", "中国移动", "中国联通", "中国电信",
	"沙县", "兰州拉面", "红星", "红旗", "新华", "人民", "东风", "解放", "中华", "牡丹", "熊猫", "永久", "凤凰",
]
const PANEL_STYLES := [
	{"name": "red_white", "paint": Color(0.63, 0.065, 0.045), "text": Color(0.95, 0.94, 0.88), "frame": Color(0.80, 0.77, 0.68), "metal": 0.06},
	{"name": "cream_brown", "paint": Color(0.83, 0.81, 0.73), "text": Color(0.19, 0.14, 0.105), "frame": Color(0.57, 0.55, 0.49), "metal": 0.10},
	{"name": "green_gold", "paint": Color(0.045, 0.31, 0.22), "text": Color(0.88, 0.70, 0.22), "frame": Color(0.80, 0.77, 0.65), "metal": 0.16},
	{"name": "blue_white", "paint": Color(0.06, 0.22, 0.44), "text": Color(0.93, 0.92, 0.86), "frame": Color(0.72, 0.72, 0.68), "metal": 0.08},
	{"name": "charcoal_gold", "paint": Color(0.105, 0.105, 0.10), "text": Color(0.84, 0.67, 0.27), "frame": Color(0.53, 0.50, 0.43), "metal": 0.12},
	{"name": "white_red", "paint": Color(0.86, 0.84, 0.76), "text": Color(0.62, 0.075, 0.055), "frame": Color(0.62, 0.60, 0.54), "metal": 0.04},
]
const FONT_NAMES := ["SimHei", "Microsoft YaHei", "KaiTi", "SimSun", "FangSong"]

static var _font_cache: Dictionary = {}
static var _frame_mat: StandardMaterial3D
static var _dark_mat: StandardMaterial3D

static func _font(family: String) -> SystemFont:
	if _font_cache.has(family):
		return _font_cache[family] as SystemFont
	var f := SystemFont.new()
	f.font_names = PackedStringArray([family, "Microsoft YaHei", "SimHei", "Noto Sans CJK SC", "Arial Unicode MS"])
	f.allow_system_fallback = true
	_font_cache[family] = f
	return f

static func fictional_name(rng: RandomNumberGenerator) -> String:
	var p := String(PREFIXES[rng.randi_range(0, PREFIXES.size() - 1)])
	var t := String(TRADES[rng.randi_range(0, TRADES.size() - 1)])
	var full := p + t
	# Defensive: a generated name can never contain a banned real-business term.
	for bad in BANNED_TERMS:
		if full.contains(String(bad)):
			return "青瓦坊日杂店"
	return full

static func fake_phone(rng: RandomNumberGenerator) -> String:
	# 000-xxxx is not a valid allocated mainland phone prefix; only decorative fiction.
	return "000-%04d" % rng.randi_range(0, 9999)

static func _text_mesh(text_value: String, family: String, pixel_size: float, depth: float) -> TextMesh:
	var tm := TextMesh.new()
	tm.font = _font(family)
	tm.text = text_value
	tm.font_size = 64
	tm.pixel_size = maxf(pixel_size, 0.001)
	tm.depth = maxf(depth, 0.01)
	tm.curve_step = 2.0
	return tm

static func _material_text(color: Color, metal: float, weather: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var dirt := Color(0.36, 0.33, 0.28)
	m.albedo_color = color.lerp(dirt, clampf(weather * 0.20, 0.0, 0.28))
	m.roughness = clampf(0.46 + weather * 0.24, 0.38, 0.78)
	m.metallic = clampf(metal, 0.0, 0.45)
	m.metallic_specular = 0.42
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 0.035
	return PropMeshFactory._wet_surface(m, false) as StandardMaterial3D

static func _shared_frame_material() -> StandardMaterial3D:
	if _frame_mat == null:
		var m := StandardMaterial3D.new()
		m.resource_name = "CitySign_FrameMetal"
		m.albedo_color = Color(0.58, 0.56, 0.50)
		m.roughness = 0.72
		m.metallic = 0.28
		_frame_mat = PropMeshFactory._wet_surface(m, false) as StandardMaterial3D
	return _frame_mat

static func _shared_dark_material() -> StandardMaterial3D:
	if _dark_mat == null:
		var m := StandardMaterial3D.new()
		m.resource_name = "CitySign_BracketIron"
		m.albedo_color = Color(0.12, 0.11, 0.10)
		m.roughness = 0.62
		m.metallic = 0.42
		_dark_mat = PropMeshFactory._wet_surface(m, false) as StandardMaterial3D
	return _dark_mat

static func _box(parent: Node3D, nm: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = nm
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi

static func build(sign_width: float, sign_height: float, rng: RandomNumberGenerator, opts: Dictionary = {}) -> Dictionary:
	var node := Node3D.new()
	node.name = "ParametricShopSign"
	var w := clampf(sign_width, 2.0, 8.5)
	var h := clampf(sign_height, 0.62, 1.25)
	var style_i := rng.randi_range(0, PANEL_STYLES.size() - 1)
	# Optional preference from a building style, kept probabilistic so every sign is rerolled.
	if opts.has("prefer_style"):
		var pref := String(opts["prefer_style"])
		for i in PANEL_STYLES.size():
			if String(PANEL_STYLES[i]["name"]) == pref and rng.randf() < 0.62:
				style_i = i
				break
	var spec: Dictionary = PANEL_STYLES[style_i]
	var wear := clampf(rng.randf_range(0.20, 0.86) * float(opts.get("wear_mult", 1.0)), 0.12, 0.96)
	var panels := float(rng.randi_range(2, 6))
	if w < 3.8:
		panels = float(rng.randi_range(2, 4))
	var name := fictional_name(rng)
	var subline := String(SUBLINES[rng.randi_range(0, SUBLINES.size() - 1)])
	var show_phone := rng.randf() < 0.68
	var phone := fake_phone(rng)
	var number_tag := "%03d" % rng.randi_range(1, 199)
	var family := String(FONT_NAMES[rng.randi_range(0, FONT_NAMES.size() - 1)])
	if style_i == 0 and rng.randf() < 0.72:
		family = "SimHei"
	if style_i == 1 and rng.randf() < 0.55:
		family = "KaiTi"

	var panel_mat := ShaderMaterial.new()
	panel_mat.shader = PANEL_SHADER
	panel_mat.set_shader_parameter("paint_color", spec["paint"])
	panel_mat.set_shader_parameter("wear", wear)
	panel_mat.set_shader_parameter("panel_count", panels)
	panel_mat.set_shader_parameter("grime_seed", rng.randf() * 20.0)
	_box(node, "PaintedPanel", Vector3(w, h, 0.14), Vector3.ZERO, panel_mat)

	var frame_col: Color = (spec["frame"] as Color).lerp(Color(0.42, 0.39, 0.34), wear * 0.2)
	var fm := _shared_frame_material().duplicate() as StandardMaterial3D
	fm.albedo_color = frame_col
	var lip := 0.085
	_box(node, "FrameTop", Vector3(w + 0.10, lip, 0.19), Vector3(0.0, h * 0.5 - lip * 0.5, 0.02), fm)
	_box(node, "FrameBottom", Vector3(w + 0.10, lip, 0.19), Vector3(0.0, -h * 0.5 + lip * 0.5, 0.02), fm)
	var side_lip := 0.065
	_box(node, "FrameLeft", Vector3(side_lip, h, 0.19), Vector3(-w * 0.5 + side_lip * 0.5, 0.0, 0.02), fm)
	_box(node, "FrameRight", Vector3(side_lip, h, 0.19), Vector3(w * 0.5 - side_lip * 0.5, 0.0, 0.02), fm)

	# Two small iron stand-offs / brackets underneath, and a service conduit.
	var dm := _shared_dark_material()
	for side in [-1.0, 1.0]:
		_box(node, "Bracket", Vector3(0.07, 0.07, 0.30), Vector3(float(side) * w * 0.32, -h * 0.5 - 0.055, -0.08), dm)
	_box(node, "Conduit", Vector3(0.035, h * 0.80, 0.035), Vector3(w * 0.5 + 0.04, 0.0, 0.08), dm)

	# Main 3D channel letters: parameterised text, font, depth, size.
	# Abstract painted motif (simple ring), never a real corporate logo: sampled first so the text can leave room for it.
	var has_motif := rng.randf() < 0.35 and w > 4.2
	var has_small := rng.randf() < 0.64
	var measured := _font(family).get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 64)
	var mw := maxf(measured.x, 1.0)
	var mh := maxf(measured.y, 1.0)
	var text_w := w * (0.64 if has_motif else 0.86)
	var main_x := w * (0.11 if has_motif else 0.0)
	var text_pixel := minf((h * 0.56) / mh, text_w / mw)
	var letter_depth := clampf(h * 0.085, 0.045, 0.105)
	var main_y := h * (0.085 if has_small else 0.0)
	var text_color: Color = spec["text"] as Color
	var main_mesh := _text_mesh(name, family, text_pixel, letter_depth)
	var main_mi := MeshInstance3D.new()
	main_mi.name = "RaisedLetters"
	main_mi.mesh = main_mesh
	main_mi.position = Vector3(main_x, main_y, 0.113 + letter_depth * 0.45)
	main_mi.material_override = _material_text(text_color, float(spec["metal"]), wear)
	main_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	node.add_child(main_mi)
	# Dark shadow lettering behind the raised ones slightly larger, giving a hand-mounted depth.
	var back_mi := MeshInstance3D.new()
	back_mi.name = "LetterShadow"
	back_mi.mesh = main_mesh
	back_mi.position = Vector3(main_x, main_y - 0.012, 0.078)
	back_mi.material_override = dm
	back_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(back_mi)

	if has_small:
		var small_text := "门牌%s ｜ %s" % [number_tag, subline]
		if show_phone:
			small_text += " ｜ 电话 " + phone
		elif rng.randf() < 0.50:
			small_text = subline
		# SimSun 的小字号标点轮廓在 Godot TextMesh 三角化时会自相交报错，小字改用仿宋，主字仍保留宋体。
		var small_family := family
		if small_family == "SimSun":
			small_family = "FangSong"
		# TextMesh 固定按 font_size = 64 的字形度量缩放 pixel_size，所以这里也必须按 64 来量宽度，避免小字溢出招牌。
		var sm_measured := _font(small_family).get_string_size(small_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 64)
		var sm_w := maxf(sm_measured.x, 1.0)
		var sm_h := maxf(sm_measured.y, 1.0)
		var small_px := minf((h * 0.15) / sm_h, (text_w * 0.98) / sm_w)
		var small_mesh := _text_mesh(small_text, small_family, small_px, 0.022)
		var small_mi := MeshInstance3D.new()
		small_mi.name = "SecondaryLettering"
		small_mi.mesh = small_mesh
		small_mi.position = Vector3(main_x, -h * 0.325, 0.086)
		small_mi.material_override = _material_text(text_color.lerp(Color(0.86, 0.84, 0.76), 0.18), 0.0, wear)
		small_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(small_mi)

	if has_motif:
		var shape := MeshInstance3D.new()
		shape.name = "AbstractMotif"
		var torus := TorusMesh.new()
		torus.inner_radius = h * 0.095
		torus.outer_radius = h * 0.155
		torus.rings = 16
		torus.ring_segments = 8
		shape.mesh = torus
		shape.material_override = _material_text(text_color, float(spec["metal"]), wear)
		shape.position = Vector3(-w * 0.41, main_y, 0.095)
		shape.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		node.add_child(shape)

	var cfg := {
		"style": String(spec["name"]), "name": name, "subline": subline, "family": family,
		"panel_width": w, "panel_height": h, "panel_count": int(panels), "wear": wear,
		"fake_phone": phone if show_phone else "", "number_tag": number_tag,
		"letter_depth": letter_depth, "has_small": has_small, "has_motif": has_motif,
		"fictional": true, "phone_is_fictitious_range": true,
	}
	node.set_meta("sign_config", cfg)
	return {"node": node, "config": cfg}

## 竖挂式灯箱招牌（垂直于立面挑出）：同样参数化随机，字符逐个立体生成。
static func build_vertical(sign_width: float, sign_height: float, rng: RandomNumberGenerator, opts: Dictionary = {}) -> Dictionary:
	var node := Node3D.new()
	node.name = "ParametricVerticalSign"
	var w := clampf(sign_width, 0.44, 0.90)
	var h := clampf(sign_height, 1.9, 4.4)
	var style_i := rng.randi_range(0, PANEL_STYLES.size() - 1)
	if opts.has("prefer_style"):
		var pref := String(opts["prefer_style"])
		for i in PANEL_STYLES.size():
			if String(PANEL_STYLES[i]["name"]) == pref and rng.randf() < 0.55:
				style_i = i
				break
	var spec: Dictionary = PANEL_STYLES[style_i]
	var wear := clampf(rng.randf_range(0.22, 0.88) * float(opts.get("wear_mult", 1.0)), 0.12, 0.96)
	var full_name := fictional_name(rng)
	var family := String(FONT_NAMES[rng.randi_range(0, FONT_NAMES.size() - 1)])
	var n_chars := clampi(int(round(h / 0.72)), 2, 5)
	var start := rng.randi_range(0, maxi(full_name.length() - n_chars, 0))
	var text_value := full_name.substr(start, n_chars)
	if text_value.length() < 2:
		text_value = full_name.substr(0, mini(2, full_name.length()))

	var panel_mat := ShaderMaterial.new()
	panel_mat.shader = PANEL_SHADER
	panel_mat.set_shader_parameter("paint_color", spec["paint"])
	panel_mat.set_shader_parameter("wear", wear)
	panel_mat.set_shader_parameter("panel_count", 1.0)
	panel_mat.set_shader_parameter("grime_seed", rng.randf() * 20.0)
	_box(node, "PaintedPanel", Vector3(w, h, 0.13), Vector3.ZERO, panel_mat)
	var fm := _shared_frame_material().duplicate() as StandardMaterial3D
	fm.albedo_color = (spec["frame"] as Color).lerp(Color(0.42, 0.39, 0.34), wear * 0.2)
	var lip := 0.055
	_box(node, "FrameTop", Vector3(w + 0.08, lip, 0.17), Vector3(0.0, h * 0.5 - lip * 0.5, 0.01), fm)
	_box(node, "FrameBottom", Vector3(w + 0.08, lip, 0.17), Vector3(0.0, -h * 0.5 + lip * 0.5, 0.01), fm)
	_box(node, "FrameLeft", Vector3(lip, h, 0.17), Vector3(-w * 0.5 + lip * 0.5, 0.0, 0.01), fm)
	_box(node, "FrameRight", Vector3(lip, h, 0.17), Vector3(w * 0.5 - lip * 0.5, 0.0, 0.01), fm)
	var dm := _shared_dark_material()
	_box(node, "MountTop", Vector3(0.06, 0.06, 0.52), Vector3(0.0, h * 0.5 - 0.22, -0.30), dm)
	_box(node, "MountBottom", Vector3(0.06, 0.06, 0.52), Vector3(0.0, -h * 0.5 + 0.22, -0.30), dm)

	var cell_h := h * 0.86 / float(n_chars)
	var text_color: Color = spec["text"] as Color
	var depth := clampf(w * 0.15, 0.045, 0.085)
	var tm := _font(family)
	var letter_mat := _material_text(text_color, float(spec["metal"]), wear)
	for ci in n_chars:
		var ch := text_value.substr(ci, 1)
		var measured := tm.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 64)
		var px := minf((cell_h * 0.82) / maxf(measured.y, 1.0), (w * 0.72) / maxf(measured.x, 1.0))
		var mesh := _text_mesh(ch, family, px, depth)
		var mi := MeshInstance3D.new()
		mi.name = "RaisedChar%d" % ci
		mi.mesh = mesh
		var y := h * 0.43 - cell_h * (float(ci) + 0.5)
		mi.position = Vector3(0.0, y, 0.105 + depth * 0.4)
		mi.material_override = letter_mat
		node.add_child(mi)

	var cfg := {
		"style": String(spec["name"]), "name": full_name, "vertical": true, "text": text_value,
		"family": family, "panel_width": w, "panel_height": h, "chars": n_chars, "wear": wear,
		"fictional": true, "phone_is_fictitious_range": true,
	}
	node.set_meta("sign_config", cfg)
	return {"node": node, "config": cfg}
