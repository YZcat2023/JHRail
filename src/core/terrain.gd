class_name Terrain
extends Node3D
## 画刷地块按视距分批装入，写实草甸 PBR + 中档起伏法线 + 细粒照片法线。
## - 反照率 + 照片法线（8 m 平铺，细粒草甸/枯枝）+ ARM；
## - detail_normal 中档法线（6 m 世界三平面平铺，米级缓起伏）；
## - 顶点法线直接来自 TerrainField 高度场梯度（缓丘/走廊/建筑地基过渡）。

const TEX_DIR := "res://assets/textures/terrain/"
const NORMAL_DIR := "res://assets/textures/normals/"
const UV_TILE_M := 8.0
const MID_NORMAL_TILE_M := 6.0

var field: TerrainField
var mesh_instance: MeshInstance3D
var material: StandardMaterial3D
var meadow_texture: Texture2D
var autumn_texture: Texture2D
var winter_texture: Texture2D
var snow_texture: Texture2D
var rock_texture: Texture2D
var mid_normal_texture: Texture2D
var ground_type := "meadow"
var triangle_count: int = 0
var season: int = 1
var season_base_color := Color(0.86, 0.93, 0.78)
## 物候权重（x=秋，y=冬，0..1），由「纬度 + 月份」算出；season 只留作贴图档位。
var phenology := Vector2(0.0, 0.0)
## 草色基准（GrassField.ground_albedo()）：草甸地表远景一律按它换算 albedo 乘数，
## 避免「地表 LOD 一套季节色、草又一套色」对不上。alpha=0 表示还没拿到草色。
var grass_reference := Color(0.0, 0.0, 0.0, 0.0)
## 当前底图的平均反照率，用来把目标颜色换算成 albedo_color 乘数。
var _tex_avg := Color(0.52, 0.55, 0.42)
var _verts := PackedVector3Array()
var _arrays: Array = []

func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null

func build(p_field: TerrainField, _p_track: TrackPath = null) -> void:
	field = p_field
	ground_type = String(field.surface_type) if field != null else "meadow"
	season_base_color = season_base_color_w(phenology.x, phenology.y, ground_type, season_base_color_for(WeatherModel.Season.SPRING if season == WeatherModel.Season.SPRING else WeatherModel.Season.SUMMER, ground_type))
	field.ensure_baked()
	meadow_texture = _load_tex(TEX_DIR + "meadow_ground_Diffuse_2k.jpg")
	# 秋季：落叶/枯草地表；冬季：枯枝干草地表（均乘顶点色与季节色调，保持写实明暗）
	autumn_texture = _load_tex(TEX_DIR + "leafy_grass_Diffuse_2k.jpg")
	winter_texture = _load_tex(TEX_DIR + "forrest_ground_01_Diffuse_2k.jpg")
	snow_texture = _load_tex(TEX_DIR + "snow_ground_Diffuse_2k.jpg")
	rock_texture = _load_tex(TEX_DIR + "rock_albedo.jpg")
	mid_normal_texture = _load_tex(NORMAL_DIR + "ground_mid_nor_gl.png")
	material = StandardMaterial3D.new()
	# 压一点曝光并略偏橄榄绿，避免晴天实拍草甸贴图被高光冲成荧光绿
	material.albedo_color = season_base_color
	_apply_ground_maps()
	material.vertex_color_use_as_albedo = true
	material.normal_enabled = true
	material.normal_scale = 1.32
	if mid_normal_texture != null:
		# 中档起伏：每 6 m 一铺的世界三平面 detail normal，补足照片法线只有 1–13cm 细粒的缺口。
		var s := 1.0 / MID_NORMAL_TILE_M
		material.detail_enabled = true
		material.detail_normal = mid_normal_texture
		material.detail_albedo = null
		# 给照片法线保留主要权重，避免中档起伏盖住叶片和碎石细节。
		var mask := Image.create(1, 1, false, Image.FORMAT_R8)
		mask.fill(Color(0.28, 0.0, 0.0))
		material.detail_mask = ImageTexture.create_from_image(mask)
		# Godot 4.8 detail_blend_mode=3 是 Multiply；默认 MIX 会把未设置的白色 detail_albedo 混入，D3D12 下整面发白。
		material.detail_blend_mode = 3
		material.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
		material.uv2_triplanar = true
		material.uv2_world_triplanar = true
		material.uv2_scale = Vector3(s, s, s)
		material.uv2_offset = Vector3.ZERO
	material.ao_enabled = true
	material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	material.ao_light_affect = 0.48
	material.roughness = 1.0
	material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	material.metallic = 0.0
	material.metallic_specular = 0.32
	material.uv1_scale = Vector3(1, 1, 1)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	attach_patch_snow(material,1.0)
	_reset_tiles()

func rebuild(p_field: TerrainField) -> void:
	build(p_field)

static func season_base_color_for(s: int, p_ground_type: String = "meadow") -> Color:
	if p_ground_type != "meadow":
		var arr: Array = TerrainField.surface_spec(p_ground_type)["color"]
		return Color(float(arr[0]), float(arr[1]), float(arr[2]))
	match s:
		WeatherModel.Season.SUMMER:
			# 夏季草叶在远端逐渐稀疏，露出的草甸底图需接近活叶中间色。
			return Color(0.99, 1.19, 0.86)
		2:
			return Color(0.70, 0.63, 0.47)   # 秋：落叶/枯草地表压暖压暗，避免亮成荧光黄
		3:
			return Color(0.78, 0.78, 0.74)   # 冬：枯枝干草偏冷灰
		_:
			return Color(0.86, 0.93, 0.78)

## 底图均值：albedo_color 是乘数，只有除以底图均值，乘出来的颜色才等于「想看到的颜色」。
static func _texture_average(tex: Texture2D) -> Color:
	if tex == null:
		return Color(0.52, 0.55, 0.42)
	var img := tex.get_image()
	if img == null:
		return Color(0.52, 0.55, 0.42)
	img = img.duplicate()
	if img.is_compressed():
		img.decompress()
	img.resize(24, 24, Image.INTERPOLATE_BILINEAR)
	img.convert(Image.FORMAT_RGBA8)
	var sum := Color(0.0, 0.0, 0.0, 0.0)
	for y in 24:
		for x in 24:
			sum += img.get_pixel(x, y)
	var n := 24.0 * 24.0
	return Color(sum.r / n, sum.g / n, sum.b / n)

## 目标草色 → albedo 乘数；夹在 0.2..3.2，防止把地表压黑或烧白。
## GROUND_ALBEDO_GAIN：地面朝天才吃满光，草叶竖着只吃一部分，直接用草叶反照率会让
## 地表比草本身更亮；压到 0.78 才能让远景看着跟草同一个颜色。
const GROUND_ALBEDO_GAIN := 0.78

func _grass_ground_tint(target: Color) -> Color:
	var g := GROUND_ALBEDO_GAIN
	return Color(
		clampf(target.r * g / maxf(_tex_avg.r, 0.02), 0.20, 3.20),
		clampf(target.g * g / maxf(_tex_avg.g, 0.02), 0.20, 3.20),
		clampf(target.b * g / maxf(_tex_avg.b, 0.02), 0.20, 3.20))

## 草色一变就把草甸地表拉过去；其他地表类型保持自己的色板。
func set_grass_reference(c: Color) -> void:
	if c.a <= 0.0:
		return
	if grass_reference.is_equal_approx(c):
		return
	grass_reference = c
	if ground_type != "meadow":
		return
	var tint := _grass_ground_tint(c)
	if tint.is_equal_approx(season_base_color):
		return
	season_base_color = tint
	if material != null:
		material.albedo_color = tint
	_refresh_season_colors()

func _apply_ground_maps() -> void:
	material.albedo_texture = _base_texture_for(ground_type, season)
	_tex_avg = _texture_average(material.albedo_texture)
	var leafy := material.albedo_texture == autumn_texture and autumn_texture != null
	var prefix := TEX_DIR + ("leafy_grass" if leafy else "forrest_ground_01")
	material.normal_texture = _load_tex(prefix + "_nor_gl_2k.jpg")
	var arm := _load_tex(prefix + "_arm_2k.jpg")
	material.ao_texture = arm
	material.roughness_texture = arm

func _base_texture_for(p_ground_type: String, s: int) -> Texture2D:
	match p_ground_type:
		"saline":
			return snow_texture if snow_texture != null else meadow_texture
		"alpine":
			return rock_texture if rock_texture != null else winter_texture
		"bare":
			return winter_texture if winter_texture != null else meadow_texture
		"wetland":
			return meadow_texture
		"desert":
			return autumn_texture if autumn_texture != null else meadow_texture
		"tundra":
			return winter_texture if winter_texture != null else meadow_texture
		"snowfield":
			return snow_texture if snow_texture != null else meadow_texture
		_:
			if s == 2 and autumn_texture != null:
				return autumn_texture
			if s == 3 and winter_texture != null:
				return winter_texture
			return meadow_texture

## 切换具体地表类型（草地/盐碱地/高山/露土/湿地/荒漠/苔原/雪原）：只改外观与顶点色。
func set_ground_type(id: String) -> void:
	var nid := String(TerrainField.surface_spec(id)["id"])
	if nid == ground_type:
		return
	ground_type = nid
	if field != null:
		field.apply_terrain_params({"surface_type": nid})
	# Changing the surface must not reclassify the current calendar season.
	var green := season_base_color_for(WeatherModel.Season.SPRING if season==WeatherModel.Season.SPRING else WeatherModel.Season.SUMMER,ground_type)
	season_base_color = season_base_color_w(phenology.x,phenology.y,ground_type,green)
	if material != null:
		_apply_ground_maps()
		material.albedo_color = season_base_color
	_refresh_season_colors()

## 基底色按「秋 / 冬」权重在草甸绿 → 枯黄 → 冷灰之间插值（非草甸地表保持自己的色板）。
static func season_base_color_w(a: float, w: float, p_ground_type: String = "meadow",
		green: Color = Color(0.99, 1.19, 0.86)) -> Color:
	if p_ground_type != "meadow":
		return season_base_color_for(WeatherModel.Season.SUMMER, p_ground_type)
	return green.lerp(season_base_color_for(WeatherModel.Season.AUTUMN, p_ground_type), clampf(a, 0.0, 1.0)) \
		.lerp(season_base_color_for(WeatherModel.Season.WINTER, p_ground_type), clampf(w, 0.0, 1.0))

## 月份 + 纬度驱动的连续物候：贴图档位与顶点色都按权重过渡，8 月绿里带黄、9 月黄绿夹杂。
## season_hint 只决定「绿」那一端取春季还是夏季草甸色。
func set_phenology(autumn: float, winter: float, season_hint: int = 1) -> void:
	var a := clampf(autumn, 0.0, 1.0)
	var w := clampf(winter, 0.0, 1.0)
	var target_season := 3 if w >= 0.5 else (2 if a >= 0.5 else 1)
	var spring_hint := clampi(season_hint, 0, 3) == WeatherModel.Season.SPRING
	var green := season_base_color_for(WeatherModel.Season.SPRING if spring_hint else WeatherModel.Season.SUMMER, ground_type)
	var base := season_base_color_w(a, w, ground_type, green)
	# 草色为准：拿到草色后，草甸地表的季节色不再走手调常数，直接由草色换算。
	if ground_type == "meadow" and grass_reference.a > 0.0:
		base = _grass_ground_tint(grass_reference)
	if target_season == season and season_base_color.is_equal_approx(base) \
			and absf(a - phenology.x) < 0.001 and absf(w - phenology.y) < 0.001:
		return
	phenology = Vector2(a, w)
	season = target_season
	season_base_color = base
	if material != null:
		_apply_ground_maps()
		material.albedo_color = base
	_refresh_season_colors()

## 季节档位（F 键 / 编辑器 / 旧调用）：等价于该季节的满档权重。
func set_season(s: int) -> void:
	var ns := clampi(s, 0, 3)
	set_phenology(1.0 if ns == WeatherModel.Season.AUTUMN else 0.0,
		1.0 if ns == WeatherModel.Season.WINTER else 0.0, ns)

func _refresh_season_colors() -> void:
	if mesh_instance != null and not (tiles != null and tiles.frozen): _reset_tiles()

func attach_patch_snow(base: StandardMaterial3D, retention: float) -> void:
	var layer := ShaderMaterial.new()
	layer.shader = load("res://src/weather/patch_snow.gdshader")
	layer.set_shader_parameter("snow_tex", snow_texture)
	layer.set_shader_parameter("retention", retention)
	base.next_pass = layer
	PropMeshFactory.register_snow_material(layer)

const Tiles = preload("res://src/core/ground_tiles.gd")
var tiles: Tiles
var paint_paths := []
var _eye := Vector3.INF
var _limit := 400.0

func _reset_tiles() -> void:
	if is_instance_valid(mesh_instance):
		remove_child(mesh_instance)
		mesh_instance.queue_free()
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "GroundCells"
	add_child(mesh_instance)
	tiles = Tiles.new()
	tiles.setup(self)
	if not _eye.is_finite():
		_eye = field.track.point_at(field.track.length*0.06,0) if field.track != null else Vector3.ZERO
	update_view(_eye,_limit)

func update_view(eye: Vector3,limit: float) -> void:
	_eye = eye
	_limit = limit
	if tiles != null:
		tiles.update(mesh_instance,eye,limit)
		triangle_count = tiles.count

func edit_patch(_area: Rect2i) -> void:
	_reset_tiles()

func apply_paint(paths: Array) -> void:
	if paint_paths == paths: return
	paint_paths = paths.duplicate(true)
	_reset_tiles()
