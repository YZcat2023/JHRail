class_name ConcreteSurfaceFactory
extends RefCounted
## 参数化程序化混凝土 PBR 贴图（由 tools/gen_concrete_textures.py 生成）到材质装配。
## 提供标准现浇混凝土 / 潮湿背阴面两套变体，并接入雨雪天气响应。

const TEX_DIR := "res://assets/textures/concrete/"
const TILE_M := 2.4
const DEFAULT_PARAMS := {
	"tile_m": TILE_M, "normal_scale": 1.15, "specular": 0.30,
	"damp_tint": Color(0.76, 0.78, 0.76), "damp_normal_scale": 1.28,
}

static func _tex(file: String) -> Texture2D:
	var path := TEX_DIR + file
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null

static func _make_material(prefix: String, tint: Color, normal_scale: float, specular: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "Concrete_%s_PBR" % prefix
	m.albedo_texture = _tex("concrete_albedo.png")
	m.albedo_color = tint
	var nrm := _tex("concrete_normal.png")
	m.normal_enabled = nrm != null
	m.normal_texture = nrm
	m.normal_scale = normal_scale
	var orm := _tex("concrete_orm.png")
	m.roughness_texture = orm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = 1.0
	m.ao_enabled = orm != null
	m.ao_texture = orm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.ao_light_affect = 0.55
	m.metallic = 0.0
	m.metallic_specular = specular
	m.vertex_color_use_as_albedo = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.cull_mode = BaseMaterial3D.CULL_BACK
	PropMeshFactory.attach_surface_wet_after(m, true)
	return m

static func create_materials(user_params: Dictionary = {}) -> Dictionary:
	var p := DEFAULT_PARAMS.duplicate()
	for k in user_params.keys():
		p[k] = user_params[k]
	var tile_m := maxf(float(p["tile_m"]), 0.5)
	var concrete := _make_material("weathered", Color(1.0, 1.0, 1.0), float(p["normal_scale"]), float(p["specular"]))
	# 潮湿背阴面 / 桥孔内壁：稍暗、偏冷绿，并加强法线。
	var damp := _make_material("damp", p["damp_tint"], float(p["damp_normal_scale"]), 0.36)
	var has_tex := concrete.albedo_texture != null and concrete.normal_texture != null and concrete.roughness_texture != null
	return {
		"concrete": concrete, "concrete_damp": damp,
		"tile_m": tile_m, "params": p,
		"has_textures": has_tex,
		"has_height": ResourceLoader.exists(TEX_DIR + "concrete_height.png"),
	}

static func apply_weather(mats: Dictionary, wet: float, frost: float = 0.0) -> void:
	var w := clampf(wet, 0.0, 1.0)
	var fr := clampf(frost, 0.0, 1.0)
	var c: StandardMaterial3D = mats.get("concrete")
	var d: StandardMaterial3D = mats.get("concrete_damp")
	if c != null:
		c.albedo_color = Color(1.0, 1.0, 1.0).lerp(Color(0.70, 0.73, 0.76), w * 0.55).lerp(Color(0.90, 0.93, 0.97), fr * 0.30)
		c.roughness = lerpf(1.0, 0.62, w)
		c.metallic_specular = lerpf(0.30, 0.45, w)
	if d != null:
		var base: Color = mats.get("params", {}).get("damp_tint", Color(0.76, 0.78, 0.76))
		d.albedo_color = base.lerp(Color(0.56, 0.61, 0.65), w * 0.45).lerp(Color(0.82, 0.86, 0.92), fr * 0.26)
		d.roughness = lerpf(1.0, 0.58, w)
		d.metallic_specular = lerpf(0.36, 0.52, w)
