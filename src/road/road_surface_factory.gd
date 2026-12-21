class_name RoadSurfaceFactory
extends RefCounted
## 把程序化生成的沥青 / 碎石贴图装配成完整 PBR 材质，并提供雨天干燥/湿润响应。

const TEX_DIR := "res://assets/textures/road/"
const ASPHALT_TILE_M := 4.2
const GRAVEL_TILE_M := 2.6

static func _tex(file: String) -> Texture2D:
	var path := TEX_DIR + file
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null

static func _pbr_material(prefix: String, normal_scale: float, specular: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = "Road_%s_PBR" % prefix.capitalize()
	m.albedo_texture = _tex(prefix + "_albedo.png")
	m.albedo_color = Color(1.0, 1.0, 1.0)
	m.normal_enabled = true
	m.normal_texture = _tex(prefix + "_normal.png")
	m.normal_scale = normal_scale
	var orm := _tex(prefix + "_orm.png")
	m.roughness_texture = orm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = 1.0
	m.ao_enabled = orm != null
	m.ao_texture = orm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.ao_light_affect = 0.55
	m.metallic = 0.0
	m.metallic_specular = specular
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_scale = Vector3.ONE
	m.uv1_triplanar = false
	m.cull_mode = BaseMaterial3D.CULL_BACK
	return m

static func create_materials() -> Dictionary:
	var asphalt := _pbr_material("asphalt", 1.10, 0.46)
	var gravel := _pbr_material("gravel", 1.32, 0.34)
	var markings := StandardMaterial3D.new()
	markings.resource_name = "Road_Markings_WornPaint"
	markings.vertex_color_use_as_albedo = true
	markings.albedo_color = Color(1.0, 1.0, 1.0)
	markings.roughness = 0.78
	markings.metallic = 0.0
	markings.metallic_specular = 0.24
	markings.cull_mode = BaseMaterial3D.CULL_DISABLED
	markings.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return {
		"asphalt": asphalt, "gravel": gravel, "markings": markings,
		"has_asphalt_textures": asphalt.albedo_texture != null and asphalt.normal_texture != null and asphalt.roughness_texture != null,
		"has_gravel_textures": gravel.albedo_texture != null and gravel.normal_texture != null and gravel.roughness_texture != null,
	}

static func apply_weather(mats: Dictionary, wet: float, frost: float = 0.0) -> void:
	var w := clampf(wet, 0.0, 1.0)
	var fr := clampf(frost, 0.0, 1.0)
	var a: StandardMaterial3D = mats.get("asphalt")
	var g: StandardMaterial3D = mats.get("gravel")
	var mk: StandardMaterial3D = mats.get("markings")
	if a != null:
		a.albedo_color = Color(1.0, 1.0, 1.0).lerp(Color(0.68, 0.71, 0.77), w * 0.72).lerp(Color(0.86, 0.90, 0.96), fr * 0.35)
		a.roughness = lerpf(1.0, 0.52, w)
		a.metallic_specular = lerpf(0.46, 0.62, w)
	if g != null:
		g.albedo_color = Color(1.0, 1.0, 1.0).lerp(Color(0.73, 0.72, 0.70), w * 0.62).lerp(Color(0.88, 0.91, 0.96), fr * 0.28)
		g.roughness = lerpf(1.0, 0.68, w)
		g.metallic_specular = lerpf(0.34, 0.46, w)
	if mk != null:
		mk.roughness = lerpf(0.78, 0.48, w)
		mk.albedo_color = Color(1.0, 1.0, 1.0).lerp(Color(0.76, 0.78, 0.82), w * 0.6)

static func apply_snow_pass(base: Material, retention: float, snow_tex: Texture2D) -> ShaderMaterial:
	if base == null:
		return null
	var layer := ShaderMaterial.new()
	layer.shader = load("res://src/weather/patch_snow.gdshader") as Shader
	if snow_tex != null:
		layer.set_shader_parameter("snow_tex", snow_tex)
	layer.set_shader_parameter("retention", retention)
	base.next_pass = layer
	PropMeshFactory.register_snow_material(layer)
	PropMeshFactory.attach_surface_wet_after(layer, true)
	return layer
