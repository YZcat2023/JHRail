class_name PavingSurfaceFactory
extends RefCounted
## 旧城人行道压模方砖：4×2 图集（赭黄肋条 / 蓝圆格 / 绿红弧格 / 灰水泥等），
## 带 albedo / normal / ORM PBR，以及与公路相同的雨雪湿润响应。

const TEX_DIR := "res://assets/textures/paving/"
const ROAD_DIR := "res://assets/textures/road/"
const CONCRETE_DIR := "res://assets/textures/concrete/"
const ATLAS_COLS := 4
const ATLAS_ROWS := 2
const TILE_M := 0.42
const STYLE_OCHRE_RIBS := 0
const STYLE_BLUE_RING := 1
const STYLE_GREEN_ARC := 2
const STYLE_RED_ARC := 3
const STYLE_GRAY_PLAIN := 4
const STYLE_CREAM_RIBS := 5
const STYLE_GRAY_RING := 6
const STYLE_OCHRE_GRID := 7

static func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null

static func style_uv_rect(style: int) -> Rect2:
	var s := posmod(style, ATLAS_COLS * ATLAS_ROWS)
	var col := s % ATLAS_COLS
	var row := s / ATLAS_COLS
	var pad_u := 0.0018
	var pad_v := 0.0036
	return Rect2(
		float(col) / float(ATLAS_COLS) + pad_u,
		float(row) / float(ATLAS_ROWS) + pad_v,
		1.0 / float(ATLAS_COLS) - pad_u * 2.0,
		1.0 / float(ATLAS_ROWS) - pad_v * 2.0
	)

static func style_uv(style: int, s: float, t: float) -> Vector2:
	var r := style_uv_rect(style)
	return Vector2(r.position.x + r.size.x * s, r.position.y + r.size.y * t)

static func create_materials() -> Dictionary:
	var paving := StandardMaterial3D.new()
	paving.resource_name = "Paving_WeatheredMoldedTiles"
	paving.albedo_texture = _load_tex(TEX_DIR + "paving_atlas_albedo.png")
	paving.albedo_color = Color(1.0, 1.0, 1.0)
	paving.vertex_color_use_as_albedo = true
	paving.normal_enabled = true
	paving.normal_texture = _load_tex(TEX_DIR + "paving_atlas_normal.png")
	paving.normal_scale = 1.35
	var porm := _load_tex(TEX_DIR + "paving_atlas_orm.png")
	paving.roughness_texture = porm
	paving.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	paving.roughness = 1.0
	paving.ao_enabled = porm != null
	paving.ao_texture = porm
	paving.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	paving.ao_light_affect = 0.58
	paving.metallic = 0.0
	paving.metallic_specular = 0.35
	paving.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	paving.cull_mode = BaseMaterial3D.CULL_BACK

	var curb := StandardMaterial3D.new()
	curb.resource_name = "Paving_KerbConcrete"
	curb.albedo_texture = _load_tex(CONCRETE_DIR + "concrete_albedo.png")
	curb.albedo_color = Color(0.96, 0.93, 0.87)
	curb.vertex_color_use_as_albedo = true
	curb.normal_enabled = true
	curb.normal_texture = _load_tex(CONCRETE_DIR + "concrete_normal.png")
	curb.normal_scale = 1.05
	var corm := _load_tex(CONCRETE_DIR + "concrete_orm.png")
	curb.roughness_texture = corm
	curb.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	curb.roughness = 1.0
	curb.ao_enabled = corm != null
	curb.ao_texture = corm
	curb.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	curb.ao_light_affect = 0.5
	curb.metallic = 0.0
	curb.metallic_specular = 0.32
	curb.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	var bed := StandardMaterial3D.new()
	bed.resource_name = "Paving_SandGroovedBed"
	bed.albedo_texture = _load_tex(ROAD_DIR + "gravel_albedo.png")
	bed.albedo_color = Color(1.02, 0.86, 0.63)
	bed.vertex_color_use_as_albedo = true
	bed.normal_enabled = true
	bed.normal_texture = _load_tex(ROAD_DIR + "gravel_normal.png")
	bed.normal_scale = 1.25
	var borm := _load_tex(ROAD_DIR + "gravel_orm.png")
	bed.roughness_texture = borm
	bed.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	bed.roughness = 1.0
	bed.ao_enabled = borm != null
	bed.ao_texture = borm
	bed.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	bed.ao_light_affect = 0.5
	bed.metallic = 0.0
	bed.metallic_specular = 0.25
	bed.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	var has_textures := paving.albedo_texture != null and paving.normal_texture != null and paving.roughness_texture != null
	return {
		"paving": paving, "curb": curb, "bed": bed,
		"has_paving_textures": has_textures,
		"has_curb_textures": curb.albedo_texture != null and curb.normal_texture != null,
	}

static func apply_weather(mats: Dictionary, wet: float, frost: float = 0.0) -> void:
	var w := clampf(wet, 0.0, 1.0)
	var fr := clampf(frost, 0.0, 1.0)
	var p: StandardMaterial3D = mats.get("paving")
	var k: StandardMaterial3D = mats.get("curb")
	var b: StandardMaterial3D = mats.get("bed")
	if p != null:
		p.albedo_color = Color(1.0, 1.0, 1.0).lerp(Color(0.66, 0.69, 0.73), w * 0.58).lerp(Color(0.90, 0.94, 0.98), fr * 0.30)
		p.roughness = lerpf(1.0, 0.62, w)
		p.metallic_specular = lerpf(0.35, 0.54, w)
	if k != null:
		k.albedo_color = Color(0.96, 0.93, 0.87).lerp(Color(0.68, 0.71, 0.74), w * 0.55).lerp(Color(0.92, 0.95, 0.98), fr * 0.28)
		k.roughness = lerpf(1.0, 0.68, w)
		k.metallic_specular = lerpf(0.32, 0.48, w)
	if b != null:
		b.albedo_color = Color(1.02, 0.86, 0.63).lerp(Color(0.62, 0.57, 0.49), w * 0.55).lerp(Color(0.88, 0.90, 0.93), fr * 0.22)
		b.roughness = lerpf(1.0, 0.76, w)
