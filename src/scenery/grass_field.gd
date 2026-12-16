class_name GrassField
extends Node3D
## JHRail 草地：第三方 OpenGrass（addons/open_grass，MIT）的场景封装。
## 草丝网格、LOD、密度遮罩、风摆、踩踏全部由 OpenGrass3D + grass.gdshader 完成；
## 本类只负责：
##   - 把 TerrainField 的高度场烘成 OpenGrass 需要的红通道高度图（纹理像素中心与地形顶点对齐）；
##   - 生成密度遮罩：轨枕道砟走廊不长草、建筑地基不长草，轨旁由稀到密；
##   - 画质档（off / low / medium / high / ultra）与真实天气风速/风向驱动。

const OPEN_GRASS_PRESET := "meadow"
const QUALITIES: Array[String] = ["off", "low", "medium", "high", "ultra"]
const DEFAULT_QUALITY := "medium"
const MASK_SIZE := 512
const MASK_RECT := Rect2(-TerrainField.HALF, -TerrainField.HALF, TerrainField.WORLD_SIZE, TerrainField.WORLD_SIZE)
## 高度图 251×251、间距 4 m，像素中心落在 -500 + 4i 的地形顶点上：
## 矩形向四周各扩半格（4 m 间距 → 共扩 4 m），shader 的双线性采样才与地形网格完全重合。
const HEIGHT_RECT := Rect2(
	-TerrainField.HALF - TerrainField.CELL_SIZE * 0.5,
	-TerrainField.HALF - TerrainField.CELL_SIZE * 0.5,
	TerrainField.WORLD_SIZE + TerrainField.CELL_SIZE,
	TerrainField.WORLD_SIZE + TerrainField.CELL_SIZE)
## 道砟坡脚约 3 + 3 = 6 m：5.6 m 起有草，15 m 外满密度。
const GRASS_START_M := 5.6
const GRASS_FULL_M := 15.0

var field: TerrainField
var track: TrackPath
var preset_name := OPEN_GRASS_PRESET
var quality := DEFAULT_QUALITY
var open_grass: OpenGrass3D
var pads: Array = []

var _height_tex: ImageTexture
var _mask_tex: ImageTexture
var _height_min := 0.0
var _height_scale := 1.0
var _wind_strength := -1.0
var _wind_dir := Vector2.ZERO
var _weather_key := ""
var _base_look: Dictionary = {}
var _last_tex_ms := 0.0
var _snow_cover := 0.0
var _snow_thickness := 0.13
var _snow_dirty := true

## 创建/重配 OpenGrass 节点，并按当前 TerrainField 重烘高度图与密度遮罩。
func setup(p_field: TerrainField, p_track: TrackPath, p_quality: String = DEFAULT_QUALITY) -> void:
	field = p_field
	track = p_track
	if open_grass == null:
		open_grass = OpenGrass3D.new()
		open_grass.name = "OpenGrass"
		add_child(open_grass)
		# 草被列车/角色踩倒的痕迹：OpenGrass 自带（固定 64 m 窗口，纹理上传最多 30 Hz）
		open_grass.trails = true
		open_grass.trail_size = 64.0
		open_grass.trail_recovery = 25.0
		# 起伏只有 ±1.7 m 的缓丘，地平线剔除收益近乎为零、还要每帧维护坡表，关掉。
		open_grass.horizon_culling = false
		open_grass.blade_horizon_culling = false
	open_grass.apply_preset(preset_name)
	_capture_base_look()
	_set_quality(p_quality if QUALITIES.has(p_quality) else DEFAULT_QUALITY)
	_rebuild_textures()
	_apply_look()

func refresh_terrain(p_field: TerrainField, p_pads: Array = []) -> void:
	field = p_field
	pads = p_pads if p_pads != null else []
	_rebuild_textures()

func set_quality(p_quality: String) -> void:
	if not QUALITIES.has(p_quality):
		return
	_set_quality(p_quality)

func get_stats() -> Dictionary:
	var blades := open_grass.blade_count() if (open_grass != null and quality != "off") else 0
	return {
		"preset": preset_name,
		"quality": quality,
		"radius": open_grass.radius if open_grass != null else 0.0,
		"density": open_grass.density if open_grass != null else 0.0,
		"density_scale": open_grass.density_scale if open_grass != null else 0.0,
		"blade_height": open_grass.blade_height if open_grass != null else 0.0,
		"blade_width": open_grass.blade_width if open_grass != null else 0.0,
		"blades": blades,
		"height_min": _height_min,
		"height_scale": _height_scale,
		"pads": pads.size(),
		"tex_ms": _last_tex_ms,
		"snow_cover": _snow_cover,
		"snow_thickness_m": _snow_thickness,
	}

## 真实天气风：strength01 为 0..1 的风力，dir 为世界 (x, z) 方向。
## 只在数值有变化时写入，避免每帧把 OpenGrass 的 look 置脏。
func set_wind(strength01: float, dir: Vector2) -> void:
	if open_grass == null:
		return
	var s := clampf(strength01, 0.0, 1.0)
	var d := dir.normalized() if dir.length_squared() > 1e-8 else Vector2(1.0, 0.35)
	if absf(s - _wind_strength) > 0.006 or d.dot(_wind_dir) < 0.9996:
		_wind_strength = s
		_wind_dir = d
		# 无风也留一点轻微摆动；雷暴（wind≈0.95）时接近满幅
		open_grass.wind_strength = clampf(0.10 + 0.86 * s, 0.0, 1.0)
		open_grass.wind_direction = d

## 雨/雪/霜自动驱动草色与挂雪：湿了变深、下雪/结霜自动转冷变淡，并把积雪量 + 厚度写进 grass.gdshader 让草叶上端和草穗积雪。
func set_weather(wet: float, snow: float, frost: float = 0.0, thickness_m: float = 0.13) -> void:
	if open_grass == null or _base_look.is_empty():
		return
	var w := clampf(wet, 0.0, 1.0)
	var sn := clampf(maxf(snow, frost * 0.45), 0.0, 1.0)
	var th := clampf(thickness_m, 0.02, 0.40)
	var key := "%.2f:%.2f:%.3f" % [w, sn, th]
	if key == _weather_key:
		return
	_weather_key = key
	_snow_cover = sn
	_snow_thickness = th
	_snow_dirty = true
	_apply_look()

func _capture_base_look() -> void:
	_base_look = {
		"root_color": open_grass.root_color,
		"tip_color": open_grass.tip_color,
		"dry_color": open_grass.dry_color,
		"dryness": open_grass.dryness,
	}

func _apply_look() -> void:
	if open_grass == null or _base_look.is_empty():
		return
	var w := 0.0
	var sn := 0.0
	if _weather_key != "":
		var parts := _weather_key.split(":")
		if parts.size() >= 2:
			w = clampf(float(parts[0]), 0.0, 1.0)
			sn = clampf(float(parts[1]), 0.0, 1.0)
	if w <= 0.0 and sn <= 0.0:
		open_grass.root_color = _base_look["root_color"]
		open_grass.tip_color = _base_look["tip_color"]
		open_grass.dry_color = _base_look["dry_color"]
	else:
		# 有雨/雪/霜时草底色自动转换：淋湿变深，积雪/结霜转冷变淡（挂雪细节由 grass.gdshader 按 snow_cover 叠加）
		var root_base: Color = _base_look["root_color"]
		var tip_base: Color = _base_look["tip_color"]
		var dry_base: Color = _base_look["dry_color"]
		var snow_col := Color(0.80, 0.85, 0.93)
		open_grass.root_color = root_base.darkened(0.18 * w).lerp(snow_col.darkened(0.42), sn * 0.42)
		open_grass.tip_color = tip_base.darkened(0.06 * w).lerp(snow_col.darkened(0.12), sn * 0.50)
		open_grass.dry_color = dry_base.darkened(0.05 * w).lerp(snow_col.darkened(0.10), sn * 0.45)
	open_grass.dryness = float(_base_look["dryness"])
	_push_snow_uniforms()

## 把积雪量 / 雪厚写进 OpenGrass 的 grass.gdshader（JHRail 追加的 snow_cover / snow_thickness_m uniform）。
func _push_snow_uniforms() -> void:
	if open_grass == null:
		return
	var mat := open_grass.get("_material") as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter(&"snow_cover", _snow_cover)
	mat.set_shader_parameter(&"snow_thickness_m", _snow_thickness)
	_snow_dirty = false

func _process(_delta: float) -> void:
	# OpenGrass 的 ShaderMaterial 在首帧 _rebuild() 里才创建；创建前写入的雪参数在这里补推。
	if _snow_dirty:
		_push_snow_uniforms()

func _set_quality(p_quality: String) -> void:
	quality = p_quality
	if open_grass == null:
		return
	if quality == "off":
		open_grass.visible = false
		open_grass.set_process(false)
		return
	open_grass.visible = true
	open_grass.set_process(true)
	open_grass.apply_quality(quality)

func _rebuild_textures() -> void:
	if field == null or open_grass == null:
		return
	var t0 := Time.get_ticks_msec()
	_rebuild_heightmap()
	_rebuild_mask()
	_last_tex_ms = float(Time.get_ticks_msec() - t0)

func _rebuild_heightmap() -> void:
	field.ensure_baked()
	var heights: PackedFloat32Array = field.grid_heights()
	var lo := INF
	var hi := -INF
	for h in heights:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	var span := maxf(hi - lo, 0.001)
	var data := PackedFloat32Array()
	data.resize(heights.size())
	for i in heights.size():
		data[i] = (heights[i] - lo) / span
	var w := field.cols
	var hgt := field.rows
	var img := Image.create_from_data(w, hgt, false, Image.FORMAT_RF, data.to_byte_array())
	_height_tex = ImageTexture.create_from_image(img)
	_height_min = lo
	_height_scale = span
	open_grass.position = Vector3(0.0, _height_min, 0.0)
	open_grass.terrain_rect = HEIGHT_RECT
	open_grass.height_scale = _height_scale
	open_grass.heightmap = _height_tex

func _rebuild_mask() -> void:
	var n := MASK_SIZE
	var bytes := PackedByteArray()
	bytes.resize(n * n)
	var inv := 1.0 / float(n)
	var ox := MASK_RECT.position.x
	var oz := MASK_RECT.position.y
	var sx := MASK_RECT.size.x * inv
	var sz := MASK_RECT.size.y * inv
	for iz in n:
		var z := oz + (float(iz) + 0.5) * sz
		var row := iz * n
		for ix in n:
			var x := ox + (float(ix) + 0.5) * sx
			var d := field.distance_to_track(x, z)
			var m := smoothstep(GRASS_START_M, GRASS_FULL_M, d)
			if m > 0.0 and not pads.is_empty():
				for pad in pads:
					var pd: Dictionary = pad
					var dx := x - float(pd.get("x", 0.0))
					var dz := z - float(pd.get("z", 0.0))
					var r := float(pd.get("radius", 3.0))
					var rr := r + float(pd.get("blend", 7.0)) * 0.8
					var dist := sqrt(dx * dx + dz * dz)
					if dist < rr:
						m *= smoothstep(r * 0.92, rr, dist)
						if m <= 0.0:
							break
			bytes[row + ix] = int(round(clampf(m, 0.0, 1.0) * 255.0))
	var img := Image.create_from_data(n, n, false, Image.FORMAT_R8, bytes)
	_mask_tex = ImageTexture.create_from_image(img)
	open_grass.mask_rect = MASK_RECT
	open_grass.mask = _mask_tex