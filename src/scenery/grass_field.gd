class_name GrassField
extends Node3D
## JHRail 草地：第三方 OpenGrass（addons/open_grass，MIT）的场景封装。
## 草丝网格、LOD、密度遮罩、风摆、踩踏全部由 OpenGrass3D + grass.gdshader 完成；
## 本类只负责：
##   - 把 TerrainField 的高度场烘成 OpenGrass 需要的红通道高度图（纹理像素中心与地形顶点对齐）；
##   - 生成密度遮罩：轨枕道砟走廊不长草、建筑地基不长草，轨旁由稀到密；
##   - 画质档（off / low / medium / high / ultra）与真实天气风速/风向驱动；
##   - 区域草层混合：主层 + 最多 2 个点缀层（各自独立 OpenGrass 参数/预设），用于四区植被插件。

const Phenology := preload("res://src/weather/phenology.gd")
const OPEN_GRASS_PRESET := "meadow"
const QUALITIES: Array[String] = ["off", "low", "medium", "high", "ultra"]
const DEFAULT_QUALITY := "medium"
## 1024：遮罩一个像素约 0.98 m。512 时像素 1.95 m，路基肩这 3~7 m 的范围只有两三个像素，草边只能靠“拉到 15 m 才满密度”来掩盖。
const MASK_SIZE := 1024
const MASK_RECT := Rect2(-TerrainField.HALF, -TerrainField.HALF, TerrainField.WORLD_SIZE, TerrainField.WORLD_SIZE)
## 高度图 251×251、间距 4 m，像素中心落在 -500 + 4i 的地形顶点上：
## 矩形向四周各扩半格（4 m 间距 → 共扩 4 m），shader 的双线性采样才与地形网格完全重合。
const HEIGHT_RECT := Rect2(
	-TerrainField.HALF - TerrainField.CELL_SIZE * 0.5,
	-TerrainField.HALF - TerrainField.CELL_SIZE * 0.5,
	TerrainField.WORLD_SIZE + TerrainField.CELL_SIZE,
	TerrainField.WORLD_SIZE + TerrainField.CELL_SIZE)
## 积雪覆盖度超过 30% 时整层草被雪埋住，直接不生成：
## 草不可能被这么厚的雪压着还立着，留几根枯莖反而穿帮。
const SNOW_BURY_COVER := 0.30
## 草从路基外沿起算：道砟坡脚在轨心 2.95 m（Ballast.build 的 toe），外面还有 3 m 道砟外坡
## （config/ballast.json 的 radius），所以路基面外沿约 5.95 m。草必须切在这条边上，
## 压在道砟/路基面上的草就是穿帮；0.35 m 内从 0 拉到满密度，只留一条避免锯齿的窄羽化。
const ROADBED_TOE_M := 2.95
const ROADBED_SLOPE_M := 3.0
const GRASS_EDGE_FEATHER_M := 0.35
## 沿线草带：距轨心 GRASS_BAND_FULL_M 内照常生成，到 GRASS_BAND_END_M 渐隐为 0。
## 以前全图满密度，一进线路远处的田地也铺满草丝，看着像整张地图都种了草。
const GRASS_BAND_FULL_M := 26.0
const GRASS_BAND_END_M := 38.0
## 沿线带遮罩的粗算网格：逐像素求轨心距离太贵，带遮罩是平滑函数，256² 足够。
const BAND_GRID := 256
const FLOAT_LAYER_KEYS: Array[String] = ["density", "blade_height", "blade_width", "clumping", "dryness", "seed_heads", "backlight", "arch", "flexibility", "tile_size"]
const COLOR_LAYER_KEYS: Array[String] = ["root_color", "tip_color", "dry_color", "head_color", "head_color_2"]

var field: TerrainField
var track: TrackPath
var preset_name := OPEN_GRASS_PRESET
var quality := DEFAULT_QUALITY
## >0 时覆盖 OpenGrass 画质自带的加载半径（米）；<=0 跟随画质档。
var load_radius_override := -1.0
var open_grass: OpenGrass3D
var herb_layers: Dictionary = {}
var _herb_mask: Image
var _herb_month := 7
var _herb_calendar: WeatherModel.Calendar = WeatherModel.Calendar.new()
var pads: Array = []

## 主程序注入 (x, z) -> 0..1 密度系数；公路路面与路肩为 0。
var road_mask_query: Callable = Callable()

var _height_tex: ImageTexture
var _mask_tex: ImageTexture
var _clear_base: Image
var _clear_target: ImageTexture
var _clear_signature := -1
var flooded := {}
var flood_field: TerrainField
var _slope_tex: ImageTexture
var _height_min := 0.0
var _height_scale := 1.0
## 路基外沿半径（轨心起算，米）：道砟坡脚 + 道砟外坡，随线形逐段半径取最大值。
var _roadbed_edge := ROADBED_TOE_M + ROADBED_SLOPE_M
var _baked_maps := false
var _wind_strength := -1.0
var _wind_dir := Vector2.ZERO
var _weather_key := ""
var _base_look: Dictionary = {}
var _last_tex_ms := 0.0
var _snow_cover := 0.0
## 地面实际积雪覆盖度（不含霜）：只有它过 SNOW_BURY_COVER 才把草埋掉。
var _snow_ground := 0.0
var _snow_thickness := 0.13
var _snow_dirty := true
var _motion_lod := 0.0
var _season: int = 1  # 0 春 / 1 夏 / 2 秋 / 3 冬（与 WeatherModel.Season 对齐）
## 物候权重（x=秋，y=冬，0..1）：由「纬度 + 月份」算，草色按它连续过渡。
var _autumn_weight := 0.0
var _winter_weight := 0.0

var _layer_nodes: Array[OpenGrass3D] = []
var _layer_bases: Array[Dictionary] = []
var _layer_meta: Array[Dictionary] = []
var _grass_region := ""
var _grass_species: Array = []

## 手绘草区：每组草层一个独立 OpenGrass 节点，mask 只在该组画过的圆区里有密度；
## keep_clear 是禁植刷绘制的禁植区，草也一并让开。
var painted_groups: Array = []
var painted_zones: Array = []
var painted_clear: Array = []
## 橡皮擦掉的草区：只压草，不封树种；自动散草与手绘草都让开。
var painted_erase: Array = []
var _painted_nodes: Array[OpenGrass3D] = []
var _painted_bases: Array = []
var _painted_role: Array = []
const PAINTED_MASK_SIZE := 512

## 创建/重配 OpenGrass 节点，并按当前 TerrainField 重烘高度图与密度遮罩。
var _mask_rect := MASK_RECT
var _height_rect := HEIGHT_RECT

func setup(p_field: TerrainField, p_track: TrackPath, p_quality: String = DEFAULT_QUALITY, maps: Dictionary = {}) -> void:
	field = p_field
	track = p_track
	_refresh_roadbed_edge()
	_baked_maps = not maps.is_empty()
	if _baked_maps:
		_mask_rect = MASK_RECT
		_height_rect = HEIGHT_RECT
		for key in maps:
			set(key, maps[key])
		_last_tex_ms = 0.0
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
	if _baked_maps:
		# 烘焙遮罩是离线烘好的（还带着旧的全图满密度），这里运行时统一再乘一层沿线草带，
		# 免得为一处公式改动整条线路重烘。
		_mask_tex = ImageTexture.create_from_image(_banded_mask_image(_mask_tex.get_image()))
		_herb_mask = _mask_tex.get_image()
	_clear_extra_layers()
	_layer_nodes = [open_grass]
	_configure_grass_node(open_grass, preset_name, {}, true)
	_grass_region = ""
	_grass_species.clear()
	_layer_meta = [{"role": "matrix", "label": "默认草甸", "preset": preset_name, "species": []}]
	_capture_base_look()
	_set_quality(p_quality if QUALITIES.has(p_quality) else DEFAULT_QUALITY)
	_rebuild_textures()
	_apply_look()
	_rebuild_painted_grass()
	_refresh_grass_visibility()

## 道砟外坡半径逐段可改（赛道段设置），草边取整条线的最大值，宁肯多让一点也不能压上路基。
func _refresh_roadbed_edge() -> void:
	var slope := ROADBED_SLOPE_M
	if track != null and not track.ballast_radius.is_empty():
		for v in track.ballast_radius:
			slope = maxf(slope, float(v))
	_roadbed_edge = ROADBED_TOE_M + slope

func refresh_terrain(p_field: TerrainField, p_pads: Array = []) -> void:
	_baked_maps = false
	field = p_field
	pads = p_pads if p_pads != null else []
	_refresh_roadbed_edge()
	_rebuild_textures()
	_rebuild_painted_grass()

func set_quality(p_quality: String) -> void:
	if not QUALITIES.has(p_quality):
		return
	_set_quality(p_quality)

## 不改画质预设，也不重烘地形。30–80 km/h 连续过渡；急停时约半秒恢复。
func update_motion_lod(speed_kmh: float, delta: float) -> void:
	var target := smoothstep(30.0, 80.0, speed_kmh)
	var next := move_toward(_motion_lod, target, delta / (0.65 if target > _motion_lod else 0.5))
	if next == _motion_lod:
		return
	_motion_lod = next
	for node in _layer_nodes:
		node.set_motion_lod(_motion_lod)
	for node in _painted_nodes:
		node.set_motion_lod(_motion_lod)

## 近景草丛加载半径（米）；传入 <=0 恢复跟随草地质量档的默认半径。
func set_load_radius(m: float) -> void:
	load_radius_override = clampf(m, 20.0, 220.0) if m > 0.0 else -1.0
	_set_quality(quality)

func current_load_radius() -> float:
	if load_radius_override > 0.0:
		return load_radius_override
	if open_grass != null:
		return float(open_grass.radius)
	return 65.0

func get_stats() -> Dictionary:
	_ensure_layer_nodes()
	var blades := open_grass.blade_count() if (open_grass != null and quality != "off") else 0
	var layers: Array = []
	for i in _layer_nodes.size():
		var node := _layer_nodes[i]
		if node == null:
			continue
		var meta: Dictionary = _layer_meta[i] if i < _layer_meta.size() else {}
		layers.append({
			"role": String(meta.get("role", "matrix")),
			"label": String(meta.get("label", "")),
			"preset": String(meta.get("preset", preset_name)),
			"species": (meta.get("species", []) as Array).duplicate(),
			"blade_height": node.blade_height,
			"density": node.density,
			"density_scale": node.density_scale,
			"seed_heads": node.seed_heads,
			"head_shape": node.head_shape,
			"tile_size": node.tile_size,
		})
	var main_preset := preset_name
	if not _layer_meta.is_empty():
		main_preset = String(_layer_meta[0].get("preset", preset_name))
	return {
		"preset": main_preset,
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
		"snow_ground": _snow_ground,
		"snow_buried": snow_buried(),
		"snow_thickness_m": _snow_thickness,
		"season": _season,
		"region": _grass_region,
		"mix": _grass_species.duplicate(),
		"layer_count": layers.size(),
		"layers": layers,
		"herb_species": herb_layers.size(),
		"herbs": get_herb_stats(),
		"herb_plants": herb_layers.values().reduce(func(accum: int, layer): return accum + int(layer.plant_count), 0),
		"herb_patches": herb_layers.values().reduce(func(accum: int, layer): return accum + int(layer.cluster_count), 0),
		"painted_layers": _painted_nodes.size(),
		"painted_zones": painted_zones.size(),
		"painted_groups": painted_groups.size(),
		"keep_clear": painted_clear.size(),
	}

## 区域草层混合：layers 来自 regional_flora 的 grass_layers（最多 3 层，空数组恢复默认草甸）。
func set_regional_mix(region_id: String, layers: Array) -> void:
	if open_grass == null:
		return
	_clear_extra_layers()
	_layer_nodes = [open_grass]
	_layer_meta.clear()
	_grass_species.clear()
	_grass_region = region_id
	if layers.is_empty():
		_configure_grass_node(open_grass, preset_name, {}, true)
		_layer_meta.append({"role": "matrix", "label": "默认草甸", "preset": preset_name, "species": []})
		_capture_base_look()
		_set_quality(quality)
		_rebuild_textures()
		_apply_look()
		_refresh_grass_visibility()
		return
	var max_layers := mini(layers.size(), 3)
	for i in max_layers:
		var ly: Dictionary = layers[i]
		var node: OpenGrass3D
		if i == 0:
			node = open_grass
		else:
			node = OpenGrass3D.new()
			node.name = "OpenGrass_%s" % String(ly.get("role", "layer%d" % i))
			add_child(node)
			_layer_nodes.append(node)
		var p_preset := String(ly.get("preset", OPEN_GRASS_PRESET))
		_configure_grass_node(node, p_preset, ly, i == 0)
		var ids: Array = []
		for sid in ly.get("species", []):
			ids.append(String(sid))
			_grass_species.append(String(sid))
		_layer_meta.append({
			"role": String(ly.get("role", "matrix")),
			"label": String(ly.get("label", "")),
			"preset": p_preset,
			"species": ids,
		})
	_capture_base_look()
	_set_quality(quality)
	_rebuild_textures()
	_apply_look()
	_refresh_grass_visibility()

func _configure_grass_node(node: OpenGrass3D, p_preset: String, overrides: Dictionary, primary: bool) -> void:
	node.apply_preset(p_preset)
	for key in FLOAT_LAYER_KEYS:
		if overrides.has(key):
			node.set(key, float(overrides[key]))
	for key in COLOR_LAYER_KEYS:
		if overrides.has(key):
			node.set(key, _arr_color(overrides[key], Color.WHITE))
	if overrides.has("head_shape"):
		node.head_shape = int(overrides["head_shape"])
	node.trails = primary
	node.horizon_culling = false
	node.blade_horizon_culling = false
	if primary:
		node.name = "OpenGrass"

func _arr_color(v: Variant, fallback: Color) -> Color:
	if v is Array and (v as Array).size() >= 3:
		var a: Array = v
		return Color(float(a[0]), float(a[1]), float(a[2]), float(a[3]) if a.size() > 3 else 1.0)
	return fallback

func _ensure_layer_nodes() -> void:
	if open_grass == null:
		return
	if _layer_nodes.is_empty() or _layer_nodes[0] != open_grass:
		_layer_nodes = [open_grass]

func _clear_extra_layers() -> void:
	for i in range(1, _layer_nodes.size()):
		var node := _layer_nodes[i]
		if node != null and is_instance_valid(node) and node != open_grass:
			if node.get_parent() == self:
				remove_child(node)
			node.queue_free()
	_layer_nodes.clear()
	_layer_bases.clear()

## 手绘草区刷新入口：zones 来自线路文档 vegetation.grass，groups 是用户草组，
## clear 是擦除留下的永久禁植区；每组最多取 3 种草（OpenGrass 一层一种）。
func register_herb(id: String, plant_script: Script, profile: Dictionary) -> void:
	if id == "" or plant_script == null:
		return
	var layer: TracksideHerbLayer
	if herb_layers.has(id):
		layer = herb_layers[id]
	else:
		layer = preload("res://src/scenery/trackside_herb_layer.gd").new()
		layer.name = "Herb_" + id
		add_child(layer)
		herb_layers[id] = layer
	layer.configure(id, plant_script, profile)
	_scatter_herbs()
	layer.set_calendar(_herb_month, _herb_calendar)
	layer.set_wind(_wind_dir, _wind_strength if _wind_strength >= 0.0 else 0.1)
	var wet := float(_weather_key.split(":")[0]) if _weather_key != "" else 0.0
	layer.set_weather(wet, _snow_cover)
	layer.set_quality(quality != "off" and not snow_buried(), quality == "low", current_load_radius())

func unregister_herb(id: String) -> void:
	if not herb_layers.has(id):
		return
	var layer: TracksideHerbLayer = herb_layers[id]
	layer.queue_free()
	herb_layers.erase(id)
	_scatter_herbs()

func set_herb_weight(id: String, value: float) -> void:
	if not herb_layers.has(id):
		return
	var layer: TracksideHerbLayer = herb_layers[id]
	layer.spec["abundance"] = clampf(value, 0.0, 3.0)
	_scatter_herbs()

func set_herb_weights(values: Dictionary) -> void:
	var changed := false
	for id in herb_layers:
		var layer: TracksideHerbLayer = herb_layers[id]
		var value := clampf(float(values.get(String(id), 1.0)), 0.0, 3.0)
		if not is_equal_approx(float(layer.spec.get("abundance", 1.0)), value):
			layer.spec["abundance"] = value
			changed = true
	if changed:
		_scatter_herbs()

func _scatter_herbs() -> void:
	if _baked_maps: return
	if field == null or track == null or _herb_mask == null or _herb_mask.is_empty():
		return
	var ids: Array = []
	var weights: Dictionary = {}
	var total := 0.0
	for key in herb_layers:
		var layer: TracksideHerbLayer = herb_layers[key]
		layer.begin_scatter()
		var rates: Dictionary = layer.spec.get("regional_rates", {})
		var rate := float(rates.get(_herb_calendar.region, rates.get("north_china", 0.0)))
		var abundance := float(layer.spec.get("abundance", 1.0))
		var weight := maxf(rate * abundance, 0.0)
		if weight <= 0.0:
			continue
		ids.append(String(key))
		weights[String(key)] = weight
		total += weight
	if total <= 0.0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash("jhrail-herb-patches:%d" % field.seed_value) & 0x7fffffff)
	var spacing := 1000.0 / total
	var distance := rng.randf_range(0.0, spacing)
	while distance < track.length:
		var draw := rng.randf() * total
		var picked := String(ids[ids.size() - 1])
		for id in ids:
			draw -= float(weights[id])
			if draw <= 0.0:
				picked = String(id)
				break
		var layer: TracksideHerbLayer = herb_layers[picked]
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		layer.add_patch(field, track, _herb_mask, _mask_rect, distance, side, rng)
		distance += spacing * rng.randf_range(0.62, 1.40)

func get_herb_stats() -> Dictionary:
	var out := {}
	for id in herb_layers:
		out[String(id)] = (herb_layers[id] as TracksideHerbLayer).get_stats()
	return out

func set_painted_grass(zones: Array, groups: Array, clear: Array, erased: Array = []) -> void:
	painted_zones = zones if zones != null else []
	painted_groups = groups if groups != null else []
	painted_clear = clear if clear != null else []
	painted_erase = erased if erased != null else []
	_sync_clear_mask()
	for layer in herb_layers.values():
		layer.set_clear(painted_clear)
	_rebuild_painted_grass()

## 画刷只改分布，不改组的参数。保留已配置的 OpenGrass 节点和材质；
## 新增/移除组（含画满 900 圈淘汰旧组）才需要重建层。
func refresh_painted_masks(zones: Array, groups: Array, clear: Array, dirty: Dictionary, erased: Array = []) -> void:
	var live := {}
	for zone in zones:
		live[zone.group] = true
	var masks := {}
	for i in _painted_nodes.size():
		masks[_painted_role[i].group] = _painted_nodes[i].mask
	if live.size() != masks.size() or not live.has_all(masks.keys()) or groups != painted_groups:
		set_painted_grass(zones, groups, clear, erased)
		return
	painted_zones = zones
	painted_clear = clear
	painted_erase = erased if erased != null else []
	_sync_clear_mask()
	if dirty.has("*"):
		for layer in herb_layers.values():
			layer.set_clear(clear)
	for gid in masks:
		if dirty.has("*") or dirty.has(gid):
			(masks[gid] as ImageTexture).update(_painted_mask_image(gid))

func _clear_painted_nodes() -> void:
	for node in _painted_nodes:
		if node != null and is_instance_valid(node):
			if node.get_parent() == self:
				remove_child(node)
			node.queue_free()
	_painted_nodes.clear()
	_painted_bases.clear()
	_painted_role.clear()

func _rebuild_painted_grass() -> void:
	_clear_painted_nodes()
	if open_grass == null or field == null:
		return
	if painted_zones.is_empty() or painted_groups.is_empty():
		return
	for g in painted_groups:
		if not (g is Dictionary):
			continue
		var gd: Dictionary = g
		if String(gd.get("kind", "grass")) != "grass":
			continue
		var gid := String(gd.get("id", ""))
		var members: Array = gd.get("members", [])
		var has_zone := false
		for z in painted_zones:
			if z is Dictionary and String((z as Dictionary).get("group", "")) == gid:
				has_zone = true
				break
		if not has_zone or members.is_empty():
			continue
		var mask_tex := _build_painted_mask(gid)
		var used := 0
		for m in members:
			if used >= 3:
				break
			if not (m is Dictionary):
				continue
			var preset := String(m.get("id", ""))
			if not OpenGrassPresets.GRASSES.has(preset):
				continue
			var node := OpenGrass3D.new()
			node.name = "PaintedGrass_%s" % preset
			add_child(node)
			_configure_grass_node(node, preset, {}, false)
			node.density_scale = clampf(float(m.get("abundance", 1.0)) * 0.6, 0.05, 2.0)
			node.trails = false
			node.horizon_culling = false
			node.blade_horizon_culling = false
			node.position.y = _height_min
			node.terrain_rect = _height_rect
			node.height_scale = _height_scale
			node.heightmap = _height_tex
			node.mask = mask_tex
			node.mask_rect = _mask_rect
			_apply_node_quality(node)
			var qscale := 0.55
			if OpenGrassPresets.QUALITY.has(quality):
				qscale = float((OpenGrassPresets.QUALITY[quality] as Array)[0])
			node.density_scale = clampf(float(m.get("abundance", 1.0)) * 0.6 * (qscale / 0.55), 0.03, 2.0)
			node.visible = quality != "off"
			_painted_nodes.append(node)
			_painted_bases.append({
				"seed_heads": node.seed_heads,
				"root_color": node.root_color, "tip_color": node.tip_color, "dry_color": node.dry_color,
				"dryness": node.dryness, "head_color": node.head_color, "head_color_2": node.head_color_2,
			})
			_painted_role.append({"group": gid, "preset": preset, "abundance": float(m.get("abundance", 1.0))})
			used += 1
	_apply_layer_look(_painted_nodes, _painted_bases, [], _last_w(), _snow_cover)
	_refresh_grass_visibility()

func _last_w() -> float:
	if _weather_key == "":
		return 0.0
	var parts := _weather_key.split(":")
	if parts.size() >= 1:
		return clampf(float(parts[0]), 0.0, 1.0)
	return 0.0

## 单组草区的密度遮罩：圆内按密度、边缘 22% 平滑收边；公路、建筑地基与禁植区让开，铁路不裁手绘草。
func _build_painted_mask(group_id: String) -> ImageTexture:
	return ImageTexture.create_from_image(_painted_mask_image(group_id))

# Automatic cover follows real rails, never the blank camera spline.
static func _rail_distance(fld: TerrainField, x: float, z: float) -> float:
	if fld.track != null and fld.track.seed_value == TrackPath.BLANK:
		return fld.branch_distance(x,z)
	return fld.distance_to_track(x,z)

func _clearance_start(_sx: float, _sz: float) -> float:
	# 2027-01-01 用户要求：草要贴到路基上，草边从道砟坡脚（轨心 2.95 m）起算，
	# 长满道砟外坡那圈原来秃着的边坡；只留道砟边噪声与线性过滤余量。
	return ROADBED_TOE_M + 0.15

func _painted_mask_image(group_id: String) -> Image:
	var n := PAINTED_MASK_SIZE
	var buf := PackedFloat32Array()
	buf.resize(n * n)
	buf.fill(0.0)
	var sx := _mask_rect.size.x / float(n)
	var sz := _mask_rect.size.y / float(n)
	var ox := _mask_rect.position.x
	var oz := _mask_rect.position.y
	# 密度图只需检查笔触实际覆盖的像素，而非逐个查询整幅 512² 遮罩。
	var touched := PackedInt32Array()
	for z in painted_zones:
		if not (z is Dictionary):
			continue
		var zd: Dictionary = z
		if String(zd.get("group", "")) != group_id:
			continue
		var cx := float(zd.get("x", 0.0))
		var cz := float(zd.get("z", 0.0))
		var r := maxf(float(zd.get("r", 4.0)), 1.0)
		var dens := clampf(float(zd.get("density", 0.5)), 0.02, 1.0)
		var x0 := maxi(0, int(floor((cx - r - ox) / sx)))
		var x1 := mini(n - 1, int(ceil((cx + r - ox) / sx)))
		var z0 := maxi(0, int(floor((cz - r - oz) / sz)))
		var z1 := mini(n - 1, int(ceil((cz + r - oz) / sz)))
		var soft := 0.22
		for iz in range(z0, z1 + 1):
			var wz := oz + (float(iz) + 0.5) * sz
			var rowz := (wz - cz) * (wz - cz)
			for ix in range(x0, x1 + 1):
				var wx := ox + (float(ix) + 0.5) * sx
				var dx := (wx - cx) * (wx - cx)
				var dist := sqrt(dx + rowz)
				if dist > r:
					continue
				var erased := false
				for cut in zd.get("cuts", []):
					if Vector2(wx-cut.x,wz-cut.z).length_squared() <= cut.r*cut.r:
						erased = true
						break
				if erased:
					continue
				var k := 1.0
				if dist > r * (1.0 - soft):
					k = (r - dist) / (r * soft)
				var v := dens * k
				var idx := iz * n + ix
				if v > buf[idx]:
					if buf[idx] == 0.0:
						touched.append(idx)
					buf[idx] = v
	for c in painted_clear:
		if not (c is Dictionary):
			continue
		var cd: Dictionary = c
		if cd.has("rect"):
			var box := JHRailRouteDoc.clear_rect(cd)
			var low := Vector2i(((box.position-_mask_rect.position)/Vector2(sx,sz)).floor())
			var high := Vector2i(((box.end-_mask_rect.position)/Vector2(sx,sz)).ceil())
			for z in range(maxi(0,low.y),mini(n,high.y)):
				for x in range(maxi(0,low.x),mini(n,high.x)):
					buf[z*n+x] = 0
			continue
		var ccx := float(cd.get("x", 0.0))
		var ccz := float(cd.get("z", 0.0))
		var cr := maxf(float(cd.get("r", 6.0)), 1.0)
		var cx0 := maxi(0, int(floor((ccx - cr - ox) / sx)))
		var cx1 := mini(n - 1, int(ceil((ccx + cr - ox) / sx)))
		var cz0 := maxi(0, int(floor((ccz - cr - oz) / sz)))
		var cz1 := mini(n - 1, int(ceil((ccz + cr - oz) / sz)))
		for iz2 in range(cz0, cz1 + 1):
			var wz2 := oz + (float(iz2) + 0.5) * sz
			for ix2 in range(cx0, cx1 + 1):
				var wx2 := ox + (float(ix2) + 0.5) * sx
				if Vector2(wx2 - ccx, wz2 - ccz).length() <= cr:
					buf[iz2 * n + ix2] = 0.0
	var bytes := PackedByteArray()
	bytes.resize(n * n)
	for idx3 in touched:
		var iz3 := idx3 / n
		var ix3 := idx3 % n
		var wz3 := oz + (float(iz3) + 0.5) * sz
		var v := buf[idx3]
		if v>0 and _under_water(ox+(float(ix3)+0.5)*sx,wz3): continue
		if v <= 0.0:
			continue
		var wx3 := ox + (float(ix3) + 0.5) * sx
		if v > 0.0 and road_mask_query.is_valid():
			v *= clampf(float(road_mask_query.call(wx3, wz3)), 0.0, 1.0)
		if v > 0.0 and not pads.is_empty():
			for pad in pads:
				var pd: Dictionary = pad
				var pdx := wx3 - float(pd.get("x", 0.0))
				var pdz := wz3 - float(pd.get("z", 0.0))
				var pr := float(pd.get("radius", 3.0))
				var prr := pr + float(pd.get("blend", 7.0)) * 0.8
				var pdist := sqrt(pdx * pdx + pdz * pdz)
				if pdist < prr:
					v *= smoothstep(pr * 0.92, prr, pdist)
		bytes[idx3] = int(round(clampf(v, 0.0, 1.0) * 255.0))
	return Image.create_from_data(n, n, false, Image.FORMAT_R8, bytes)

## 真实天气风：strength01 为 0..1 的风力，dir 为世界 (x, z) 方向。
## 只在数值有变化时写入，避免每帧把 OpenGrass 的 look 置脏。
func set_wind(strength01: float, dir: Vector2) -> void:
	if open_grass == null:
		return
	_ensure_layer_nodes()
	var s := clampf(strength01, 0.0, 1.0)
	var d := dir.normalized() if dir.length_squared() > 1e-8 else Vector2(1.0, 0.35)
	if absf(s - _wind_strength) > 0.006 or d.dot(_wind_dir) < 0.9996:
		_wind_strength = s
		_wind_dir = d
		for herb in herb_layers.values():
			herb.set_wind(d, s)
		# 无风也留一点轻微摆动；雷暴（wind≈0.95）时接近满幅
		for node in _layer_nodes:
			if node == null:
				continue
			node.wind_strength = clampf(0.10 + 0.86 * s, 0.0, 1.0)
			node.wind_direction = d
		for node in _painted_nodes:
			if node == null:
				continue
			node.wind_strength = clampf(0.10 + 0.86 * s, 0.0, 1.0)
			node.wind_direction = d

func set_calendar(month: int, calendar: WeatherModel.Calendar) -> void:
	_herb_month = month
	_herb_calendar = calendar
	for herb in herb_layers.values():
		herb.set_calendar(month, calendar)
	set_phenology_from_month()

## 季节档位（F 键 / 编辑器 / 旧调用）：只给满档权重，游戏里真正驱动的是月份。
func set_season(s: int) -> void:
	var ns := clampi(s, 0, 3)
	var a := 1.0 if ns == WeatherModel.Season.AUTUMN else 0.0
	var w := 1.0 if ns == WeatherModel.Season.WINTER else 0.0
	if ns == _season and is_equal_approx(a, _autumn_weight) and is_equal_approx(w, _winter_weight):
		return
	_season = ns
	_autumn_weight = a
	_winter_weight = w
	_apply_look()

## 按当前月份 + 纬度重算物候权重（南半球、气候区与纬度偏移都在 Phenology 里处理）。
func set_phenology_from_month() -> void:
	var wt: Vector2 = Phenology.weights(float(_herb_month), _herb_calendar)
	_season = int(_herb_calendar.season_at(_herb_month)) if _herb_calendar != null else _season
	set_phenology(wt.x, wt.y)

## 月份 + 纬度驱动的连续物候：8 月梢头见黄、9 月黄绿夹杂，不再整层按季节翻转。
func set_phenology(autumn: float, winter: float) -> void:
	var a := clampf(autumn, 0.0, 1.0)
	var w := clampf(winter, 0.0, 1.0)
	if absf(a - _autumn_weight) < 0.002 and absf(w - _winter_weight) < 0.002:
		return
	_autumn_weight = a
	_winter_weight = w
	_apply_look()

## 雨/雪/霜自动驱动草色与挂雪：湿了变深、下雪/结霜自动转冷变淡，并把积雪量 + 厚度写进 grass.gdshader 让草叶上端和草穗积雪。
func set_weather(wet: float, snow: float, frost: float = 0.0, thickness_m: float = 0.13) -> void:
	if open_grass == null or _base_look.is_empty():
		return
	var w := clampf(wet, 0.0, 1.0)
	var sn := clampf(maxf(snow, frost * 0.45), 0.0, 1.0)
	var ground := clampf(snow, 0.0, 1.0)
	var th := clampf(thickness_m, 0.02, 0.40)
	var key := "%.2f:%.2f:%.3f:%.2f" % [w, sn, th, ground]
	if key == _weather_key:
		return
	_weather_key = key
	for herb in herb_layers.values():
		herb.set_weather(w, sn)
	_snow_cover = sn
	_snow_ground = ground
	_snow_thickness = th
	_snow_dirty = true
	_apply_look()
	_refresh_grass_visibility()

## 倒伏程度按物候权重连续给：秋天轻、冬天重，春夏不倒伏。
func _lodge_value() -> float:
	return clampf(0.30 * _autumn_weight + 0.32 * _winter_weight, 0.0, 0.62)

## 积雪覆盖度 >30% 时草不再生成（整层让位给雪面）。
func snow_buried() -> bool:
	return _snow_ground > SNOW_BURY_COVER

## 统一决定草层是否可见：画质 off 或雪埋都整层关闭渲染与每帧更新。
func _refresh_grass_visibility() -> void:
	var show := quality != "off" and not snow_buried()
	for herb in herb_layers.values():
		herb.set_quality(show, quality == "low", current_load_radius())
	for node in _layer_nodes:
		if node != null and is_instance_valid(node):
			node.visible = show
			node.set_process(node.visible)
	for node in _painted_nodes:
		if node != null and is_instance_valid(node):
			node.visible = show
			node.set_process(show)

func _capture_base_look() -> void:
	if open_grass == null:
		return
	_ensure_layer_nodes()
	_layer_bases.clear()
	for node in _layer_nodes:
		_layer_bases.append({
			"seed_heads": node.seed_heads,
			"root_color": node.root_color,
			"tip_color": node.tip_color,
			"dry_color": node.dry_color,
			"dryness": node.dryness,
			"head_color": node.head_color,
			"head_color_2": node.head_color_2,
		})
	_base_look = _layer_bases[0] if not _layer_bases.is_empty() else {}

func _apply_look() -> void:
	if open_grass == null or _base_look.is_empty():
		return
	_ensure_layer_nodes()
	if _layer_bases.size() != _layer_nodes.size():
		_capture_base_look()
	var w := 0.0
	var sn := 0.0
	if _weather_key != "":
		var parts := _weather_key.split(":")
		if parts.size() >= 2:
			w = clampf(float(parts[0]), 0.0, 1.0)
			sn = clampf(float(parts[1]), 0.0, 1.0)
	_apply_layer_look(_layer_nodes, _layer_bases, _layer_meta, w, sn)
	_apply_layer_look(_painted_nodes, _painted_bases, [], w, sn)
	_push_snow_uniforms()

## 每层草自己的物候偏移：同一个月里早熟种先抽穗发黄、晚熟种还青着，草甸才有「有绿有黄」。
## 当前物候与天气下草地的代表色（根色→梢色按叶面积加权），地表远景以它为准调色。
func ground_albedo() -> Color:
	var acc := Color(0.0, 0.0, 0.0, 0.0)
	var n := 0
	for node in _layer_nodes:
		if node == null or not is_instance_valid(node):
			continue
		acc += node.root_color.lerp(node.tip_color, 0.62)
		n += 1
	if n == 0:
		return Color(0.0, 0.0, 0.0, 0.0)
	return Color(acc.r / float(n), acc.g / float(n), acc.b / float(n))

func _layer_autumn(meta: Dictionary) -> float:
	var key := String(meta.get("label", "")) + "|" + String(meta.get("preset", ""))
	if key == "|":
		return _autumn_weight
	var h := 0
	for c in key:
		h = (h * 31 + c.unicode_at(0)) % 9973
	var offset := (float(h) / 9973.0 - 0.5) * 0.8   # ±0.4 个月，确定性的错峰
	return Phenology.weights(float(_herb_month) + offset, _herb_calendar).x

func _apply_layer_look(nodes: Array[OpenGrass3D], bases: Array, metas: Array, w: float, sn: float) -> void:
	var snow_col := Color(0.80, 0.85, 0.93)
	for i in nodes.size():
		var node := nodes[i]
		if node == null or i >= bases.size():
			continue
		var base: Dictionary = bases[i]
		var meta: Dictionary = metas[i] if i < metas.size() and metas[i] is Dictionary else {}
		var a := _layer_autumn(meta)
		# 权重到观感要压一档：9 月（权重约 0.6）仍应是黄绿夹杂，不是整片枯黄。
		var ac := pow(a, 1.4)
		var ww := clampf(_winter_weight + (a - _autumn_weight) * 0.35, 0.0, 1.0)
		# 草穗随物候逐步出现：明显见黄才抽穗，不是一到秋季整层同时打开。
		node.seed_heads = float(base["seed_heads"]) if ac > 0.30 or node.head_shape == 3 else 0.0
		var root_base: Color = base["root_color"]
		var tip_base: Color = base["tip_color"]
		var dry_base: Color = base["dry_color"]
		var head_base: Color = base["head_color"]
		var head2_base: Color = base["head_color_2"]
		var dry_val := clampf(float(base["dryness"]), 0.0, 1.0)
		# 春夏按品种折算枯草比例；草甸约 6% / 10%，高干度草原和留茬保留本色。
		var green_k := 0.34 if _season == WeatherModel.Season.SPRING else 0.56
		var dry_green := dry_val * lerpf(green_k, 1.0, smoothstep(0.40, 1.0, dry_val))
		var dry_autumn := lerpf(dry_val, 0.92, 0.85)
		var dry_winter := lerpf(dry_val, 0.95, 0.85)
		# 枯叶比例比叶色更晚跟上：9 月仍是绿底夹黄，不是过半枯黄。
		dry_val = lerpf(dry_green, dry_autumn, ac * ac)
		dry_val = lerpf(dry_val, dry_winter, ww)
		# 秋：叶尖与草穗转金褐，按权重逐步加深（八月初只是梢头见黄）。
		root_base = root_base.lerp(Color(0.16, 0.11, 0.045), 0.65 * ac)
		tip_base = tip_base.lerp(Color(0.72, 0.56, 0.20), 0.82 * ac)
		dry_base = dry_base.lerp(Color(0.66, 0.47, 0.17), 0.72 * ac)
		head_base = head_base.lerp(Color(0.88, 0.70, 0.34), 0.85 * ac)
		head2_base = head2_base.lerp(Color(0.66, 0.47, 0.22), 0.85 * ac)
		# 冬：干枯发冷的土褐色。
		root_base = root_base.lerp(Color(0.17, 0.14, 0.09), 0.70 * ww)
		tip_base = tip_base.lerp(Color(0.58, 0.50, 0.35), 0.85 * ww)
		dry_base = dry_base.lerp(Color(0.60, 0.54, 0.40), 0.80 * ww)
		head_base = head_base.lerp(Color(0.70, 0.62, 0.47), 0.85 * ww)
		head2_base = head2_base.lerp(Color(0.56, 0.49, 0.36), 0.85 * ww)
		if w > 0.0 or sn > 0.0:
			root_base = root_base.darkened(0.18 * w).lerp(snow_col.darkened(0.42), sn * 0.42)
			tip_base = tip_base.darkened(0.06 * w).lerp(snow_col.darkened(0.12), sn * 0.50)
			dry_base = dry_base.darkened(0.05 * w).lerp(snow_col.darkened(0.10), sn * 0.45)
			head_base = head_base.darkened(0.08 * w).lerp(snow_col.darkened(0.10), sn * 0.45)
			head2_base = head2_base.darkened(0.08 * w).lerp(snow_col.darkened(0.18), sn * 0.45)
		node.root_color = root_base
		node.tip_color = tip_base
		node.dry_color = dry_base
		node.head_color = head_base
		node.head_color_2 = head2_base
		node.dryness = dry_val

## 把积雪量 / 雪厚写进 OpenGrass 的 grass.gdshader（JHRail 追加的 snow_cover / snow_thickness_m uniform）。
func _push_snow_uniforms() -> void:
	if open_grass == null:
		return
	_ensure_layer_nodes()
	var any_missing := false
	var all_nodes: Array = []
	all_nodes.append_array(_layer_nodes)
	all_nodes.append_array(_painted_nodes)
	for node in all_nodes:
		if node == null:
			continue
		var mat := node.get("_material") as ShaderMaterial
		if mat == null:
			any_missing = true
			continue
		mat.set_shader_parameter(&"snow_cover", _snow_cover)
		mat.set_shader_parameter(&"lodge", _lodge_value())
		mat.set_shader_parameter(&"summer_leaf", _autumn_weight < 0.35 and _winter_weight < 0.35)
		mat.set_shader_parameter(&"snow_thickness_m", _snow_thickness)
		mat.set_shader_parameter(&"slope_mask", _slope_tex)
		mat.set_shader_parameter(&"slope_mask_rect", Vector4(_mask_rect.position.x, _mask_rect.position.y, _mask_rect.size.x, _mask_rect.size.y))
		mat.set_shader_parameter(&"use_slope_mask", _slope_tex != null)
		mat.set_shader_parameter(&"slope_height_scale", 0.42)
	_snow_dirty = any_missing

func _process(_delta: float) -> void:
	# OpenGrass 的 ShaderMaterial 在首帧 _rebuild() 里才创建；创建前写入的雪参数在这里补推。
	if _snow_dirty:
		_push_snow_uniforms()

func _apply_node_quality(node: OpenGrass3D) -> void:
	if node == null:
		return
	node.set_motion_lod(_motion_lod)
	if quality == "off" or snow_buried():
		node.visible = false
		node.set_process(false)
	else:
		node.visible = true
		node.set_process(true)
		node.apply_quality(quality)
		if load_radius_override > 0.0:
			node.radius = load_radius_override

func _set_quality(p_quality: String) -> void:
	quality = p_quality
	if open_grass == null:
		return
	_ensure_layer_nodes()
	for node in _layer_nodes:
		_apply_node_quality(node)
	for node in _painted_nodes:
		_apply_node_quality(node)
	_refresh_grass_visibility()

func _rebuild_textures() -> void:
	if field == null or open_grass == null:
		return
	# Changing the regional grass mix creates new layer nodes, not new terrain.
	if _baked_maps:
		_bind_heightmap()
		_bind_mask()
		return
	var t0 := Time.get_ticks_msec()
	_rebuild_heightmap()
	_rebuild_mask()
	_last_tex_ms = float(Time.get_ticks_msec() - t0)

func _rebuild_heightmap() -> void:
	var samples := field.surface_samples()
	_mask_rect = samples.bounds
	_height_rect = samples.tex
	var heights: PackedFloat32Array = samples.data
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
	var w: int = samples.size.x
	var hgt: int = samples.size.y
	var img := Image.create_from_data(w, hgt, false, Image.FORMAT_RF, data.to_byte_array())
	_height_tex = ImageTexture.create_from_image(img)
	_height_min = lo
	_height_scale = span
	_bind_heightmap()

func _bind_heightmap() -> void:
	_ensure_layer_nodes()
	for node in _layer_nodes:
		if node == null:
			continue
		node.position = Vector3(0.0, _height_min, 0.0)
		node.terrain_rect = _height_rect
		node.height_scale = _height_scale
		node.heightmap = _height_tex

func _rebuild_mask() -> void:
	var n := clampi(ceili(_mask_rect.size.x),16,4096)
	var rows := clampi(ceili(_mask_rect.size.y),16,4096)
	var bytes := PackedByteArray()
	var slope_bytes := PackedByteArray()
	bytes.resize(n * rows)
	slope_bytes.resize(n * rows)
	var inv := 1.0 / float(n)
	var ox := _mask_rect.position.x
	var oz := _mask_rect.position.y
	var sx := _mask_rect.size.x * inv
	var sz := _mask_rect.size.y / float(rows)
	# Reserve a sampling fringe so linear filtering cannot spill onto ballast.
	var grass_start := _clearance_start(sx,sz)
	var cut_max_d := TerrainField.FLAT_RADIUS + TerrainField.CUT_RUN_PER_RISE * 14.0
	# 1024² 像素逐点求距离，单线程要十几秒：按行带交给工作线程，各自写局部缓冲再拼回。
	var pad_list: Array = pads
	var query := road_mask_query
	var fld := field
	var band_rows := 16
	var band_count := ceili(float(rows) / float(band_rows))
	var bands := {}
	var mutex := Mutex.new()
	var task := WorkerThreadPool.add_group_task(func(bi: int) -> void:
		var iz0 := bi * band_rows
		var iz1 := mini(rows, iz0 + band_rows)
		var mb := PackedByteArray()
		var sb := PackedByteArray()
		mb.resize((iz1 - iz0) * n)
		sb.resize((iz1 - iz0) * n)
		for iz in range(iz0, iz1):
			var z := oz + (float(iz) + 0.5) * sz
			var row := (iz - iz0) * n
			for ix in n:
				var x := ox + (float(ix) + 0.5) * sx
				if not fld.in_bounds(x,z): continue
				var d := _rail_distance(fld,x,z)
				if d >= GRASS_BAND_END_M: continue
				var m := smoothstep(grass_start, grass_start + GRASS_EDGE_FEATHER_M, d)
				if m > 0.0:
					# 沿线草带：超过 GRASS_BAND_FULL_M 逐渐变稀，GRASS_BAND_END_M 外一根都不留。
					m *= 1.0 - smoothstep(GRASS_BAND_FULL_M, GRASS_BAND_END_M, d)
				if m > 0.0 and query.is_valid():
					m *= clampf(float(query.call(x, z)), 0.0, 1.0)
				if m > 0.0 and not pad_list.is_empty():
					for pad in pad_list:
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
				var sm := 0.0
				# 挖方切坡护坡：格内草皮加密并压短，让混凝土骨架露出来。
				if d > TerrainField.FLAT_RADIUS - 0.8 and d < cut_max_d:
					if fld.mesh_height_at(x, z) > TerrainField.TRACK_HEIGHT + 0.04 and fld.is_cut_face(x, z):
						sm = 1.0
						m = maxf(m, 0.95)
				mb[row + ix] = int(round(clampf(m, 0.0, 1.0) * 255.0))
				sb[row + ix] = int(round(clampf(sm, 0.0, 1.0) * 255.0))
		mutex.lock()
		bands[bi] = [mb, sb]
		mutex.unlock()
	, band_count, -1, true, "grass mask")
	WorkerThreadPool.wait_for_group_task_completion(task)
	for bi in band_count:
		var pair: Array = bands[bi]
		var mb: PackedByteArray = pair[0]
		var sb: PackedByteArray = pair[1]
		var off := bi * band_rows * n
		for k in mb.size():
			bytes[off + k] = mb[k]
			slope_bytes[off + k] = sb[k]
	# Clear after slope reinforcement, including the bilinear sampling fringe.
	for pad in pads:
		if not pad.get("yard", false):
			continue
		var cx := int((float(pad.x) - ox) / sx)
		var cz := int((float(pad.z) - oz) / sz)
		var reach := ceili(10.5 / minf(sx, sz)) + 1
		for iz in range(maxi(0, cz-reach), mini(rows, cz+reach+1)):
			for ix in range(maxi(0, cx-reach), mini(n, cx+reach+1)):
				var offset := Vector2(ox+(ix+0.5)*sx-float(pad.x), oz+(iz+0.5)*sz-float(pad.z))
				if offset.length_squared() <= 13.5*13.5:
					bytes[iz*n+ix] = 0
	var img := Image.create_from_data(n, rows, false, Image.FORMAT_R8, bytes)
	var banded := _banded_mask_image(img)
	_mask_tex = ImageTexture.create_from_image(banded)
	_herb_mask = banded
	_scatter_herbs()
	var slope_img := Image.create_from_data(n, rows, false, Image.FORMAT_R8, slope_bytes)
	_slope_tex = ImageTexture.create_from_image(slope_img)
	_bind_mask()

## 沿线草带遮罩：把距轨心的距离换成 1→0 的系数乘到密度图上。
## 粗网格 256² 先算距离（逐像素算要十几秒），再双线性采样到遮罩分辨率；按行带并行写回。
func _banded_mask_image(src: Image) -> Image:
	if src == null or field == null:
		return src
	var img := src.duplicate()
	if img.is_compressed():
		img.decompress()
	if img.get_format() != Image.FORMAT_R8:
		img.convert(Image.FORMAT_R8)
	var w: int = img.get_width()
	var h: int = img.get_height()
	if w < 4 or h < 4:
		return img
	var g := BAND_GRID
	var band := PackedFloat32Array()
	band.resize(g * g)
	var bx := _mask_rect.size.x / float(g)
	var bz := _mask_rect.size.y / float(g)
	for iz in g:
		var z := _mask_rect.position.y + (float(iz) + 0.5) * bz
		for ix in g:
			var x := _mask_rect.position.x + (float(ix) + 0.5) * bx
			var d := _rail_distance(field, x, z)
			band[iz * g + ix] = 1.0 - smoothstep(GRASS_BAND_FULL_M, GRASS_BAND_END_M, d)
	var data: PackedByteArray = img.get_data()
	var out := PackedByteArray()
	out.resize(w * h)
	var band_rows := 32
	var band_count := ceili(float(h) / float(band_rows))
	var parts := {}
	var mutex := Mutex.new()
	var task := WorkerThreadPool.add_group_task(func(bi: int) -> void:
		var iy0 := bi * band_rows
		var iy1 := mini(h, iy0 + band_rows)
		var buf := PackedByteArray()
		buf.resize((iy1 - iy0) * w)
		for iy in range(iy0, iy1):
			var fz := (float(iy) + 0.5) / float(h) * float(g) - 0.5
			var z0 := clampi(int(floor(fz)), 0, g - 1)
			var z1 := mini(z0 + 1, g - 1)
			var tz := clampf(fz - float(z0), 0.0, 1.0)
			var row: int = (iy - iy0) * w
			for ix in w:
				var fx := (float(ix) + 0.5) / float(w) * float(g) - 0.5
				var x0 := clampi(int(floor(fx)), 0, g - 1)
				var x1 := mini(x0 + 1, g - 1)
				var tx := clampf(fx - float(x0), 0.0, 1.0)
				var b := lerpf(lerpf(band[z0*g+x0], band[z0*g+x1], tx), lerpf(band[z1*g+x0], band[z1*g+x1], tx), tz)
				var v: int = data[iy * w + ix]
				buf[row + ix] = v if b >= 0.999 else int(round(float(v) * clampf(b, 0.0, 1.0)))
		mutex.lock()
		parts[bi] = buf
		mutex.unlock()
	, band_count, -1, true, "grass band")
	WorkerThreadPool.wait_for_group_task_completion(task)
	for bi in band_count:
		var buf: PackedByteArray = parts[bi]
		var off: int = bi * band_rows * w
		for k in buf.size():
			out[off + k] = buf[k]
	return Image.create_from_data(w, h, false, Image.FORMAT_R8, out)

func _sync_clear_mask() -> void:
	if _mask_tex == null:
		return
	if _clear_target != _mask_tex:
		_clear_target = _mask_tex
		_clear_base = _mask_tex.get_image()
		_clear_signature = hash([])
	var signature := hash([painted_clear,painted_erase,flooded])
	if signature == _clear_signature or _clear_base == null:
		return
	_mask_tex.update(_masked_grass_image())
	_clear_signature = signature

func _masked_grass_image() -> Image:
	var img := _clear_base.duplicate() as Image
	var scale := Vector2(img.get_size()) / _mask_rect.size
	for disc in painted_clear + painted_erase:
		if disc.has("rect"):
			var box := JHRailRouteDoc.clear_rect(disc)
			var low := Vector2i(((box.position-_mask_rect.position)*scale).floor())
			var high := Vector2i(((box.end-_mask_rect.position)*scale).ceil())
			img.fill_rect(Rect2i(low,high-low).intersection(Rect2i(Vector2i.ZERO,img.get_size())),Color.BLACK)
			continue
		var center := (Vector2(disc.x,disc.z)-_mask_rect.position)*scale
		var radius := float(disc.r)*scale.x+0.7
		for y in range(maxi(0,floori(center.y-radius)),mini(img.get_height(),ceili(center.y+radius))):
			var dy := y+0.5-center.y
			var dx := sqrt(maxf(0,radius*radius-dy*dy))
			var start := maxi(0,ceili(center.x-dx-0.5))
			var end := mini(img.get_width(),floori(center.x+dx-0.5)+1)
			if end>start:
				img.fill_rect(Rect2i(start,y,end-start,1),Color.BLACK)
	for tile in flooded:
		var low := Vector2i(((Vector2(tile)*TerrainField.CELL_SIZE-_mask_rect.position)*scale).floor())
		var high := Vector2i(((Vector2(tile+Vector2i.ONE)*TerrainField.CELL_SIZE-_mask_rect.position)*scale).ceil())
		for y in range(maxi(0,low.y),mini(img.get_height(),high.y)):
			for x in range(maxi(0,low.x),mini(img.get_width(),high.x)):
				var at := _mask_rect.position+Vector2(x+0.5,y+0.5)/scale
				if _under_water(at.x,at.y):
					img.set_pixel(x,y,Color.BLACK)
	return img

func _bind_mask() -> void:
	_sync_clear_mask()
	_snow_dirty = true
	_ensure_layer_nodes()
	for node in _layer_nodes:
		if node == null:
			continue
		node.mask_rect = _mask_rect
		node.mask = _mask_tex

func _under_water(x: float,z: float) -> bool:
	if flooded.is_empty(): return false
	var key := Vector2i((Vector2(x,z)/TerrainField.CELL_SIZE).floor())
	return flooded.has(key) and flood_field.mesh_height_at(x,z) <= flooded[key]

func set_flood(levels: Dictionary, ground: TerrainField) -> void:
	if flooded.is_empty() and levels.is_empty(): return
	flooded = levels
	flood_field = ground
	_clear_signature = -1
	_sync_clear_mask()
	var done := {}
	for i in _painted_nodes.size():
		var group: String = _painted_role[i].group
		if not done.has(group):
			(_painted_nodes[i].mask as ImageTexture).update(_painted_mask_image(group))
			done[group] = true
