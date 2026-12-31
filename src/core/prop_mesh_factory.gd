class_name PropMeshFactory
extends RefCounted
## 写实景物网格工厂：岩石为噪声位移网格，民居/砖房使用 PBR 灰泥/砖墙/瓦顶；
## 另提供全项目共用的积雪 next_pass、淋雨变暗与风场材质登记。
## （树与草已全部改用第三方：树 = addons/cosmo_tree_gen，草 = addons/open_grass。）

const TEX_TERRAIN := "res://assets/textures/terrain/"
const TEX_BUILDINGS := "res://assets/textures/buildings/"

## 全局积雪叠加材质（next_pass）：屋顶/岩石随雪量与厚度档位覆雪，不改源模型。
static var _snow_coat_mats: Array[ShaderMaterial] = []
const SNOW_COAT_META := "jhrail_snow_coat"
const SNOW_IN_SHADER_META := "jhrail_snow_in_shader"
const NO_SNOW_COAT_META := "jhrail_no_snow_coat"
const SNOW_COAT_SHADER_PATH := "res://src/weather/snow_coat.gdshader"
## 仅近景增加细流；干燥时从材质链摘下，避免额外绘制。
const RUNOFF_RANGE := Vector2(12.0, 20.0)
static var _runoff: ShaderMaterial
## tail_instance_id -> [weakref(tail), 本网格专属 runoff 材质]（rm 必须强引用：摘链时若只靠 next_pass，rm 会被释放后无法再挂回）
static var _runoff_tails: Dictionary = {}
static var _flowing := false
## 车辆雨水层：统一用列车局部坐标，避免各零件 UV/局部轴产生拉伸和接缝。
static var _vehicle_bead_mats: Array[ShaderMaterial] = []
static var _vehicle_frame_origin := Vector3.ZERO
static var _vehicle_frame_x := Vector3.RIGHT
static var _vehicle_frame_y := Vector3.UP
static var _vehicle_frame_z := Vector3.BACK
static var _vehicle_speed_signed := 0.0

static func _set_vehicle_frame_on(sm: ShaderMaterial) -> void:
	if sm == null or not is_instance_valid(sm):
		return
	sm.set_shader_parameter("vehicle_origin", _vehicle_frame_origin)
	sm.set_shader_parameter("vehicle_right", _vehicle_frame_x)
	sm.set_shader_parameter("vehicle_up", _vehicle_frame_y)
	sm.set_shader_parameter("vehicle_fwd", _vehicle_frame_z)
	sm.set_shader_parameter("vehicle_speed_signed", _vehicle_speed_signed)

## TrainNode.sync_to_track() 每帧同步车体原点与正交基；所有车体雨水层共享同一坐标系。
static func set_vehicle_frame(origin: Vector3, basis: Basis, speed_signed: float = 0.0) -> void:
	var bx := basis.x
	var by := basis.y
	var bz := basis.z
	bx = bx.normalized() if bx.length_squared() > 1e-8 else Vector3.RIGHT
	by = by.normalized() if by.length_squared() > 1e-8 else Vector3.UP
	bz = bz.normalized() if bz.length_squared() > 1e-8 else Vector3.BACK
	if origin.is_equal_approx(_vehicle_frame_origin) and bx.is_equal_approx(_vehicle_frame_x) \
			and by.is_equal_approx(_vehicle_frame_y) and bz.is_equal_approx(_vehicle_frame_z) and is_equal_approx(speed_signed, _vehicle_speed_signed):
		return
	_vehicle_frame_origin = origin
	_vehicle_frame_x = bx
	_vehicle_frame_y = by
	_vehicle_frame_z = bz
	_vehicle_speed_signed = speed_signed
	for sm in _vehicle_bead_mats:
		if sm != null and is_instance_valid(sm):
			_set_vehicle_frame_on(sm)

## 车体雨水只接收车漆外蒙皮与拖车漆面，不铺到胶条、风口、灯罩、设备件或转向架。
static func is_vehicle_paint_material(mat: Material) -> bool:
	if mat == null:
		return false
	if mat.has_meta("jhrail_vehicle_paint"):
		return true
	var nm := String(mat.resource_name)
	return nm.begins_with("0809 外蒙皮") or nm.begins_with("象牙白 · 飘带")

## 近景细流：每个材质链一份 runoff 材质，用普通 uniform 传边界。
## （同一网格的 next_pass 链里还有带实例 uniform 的旧化层，实例 uniform 只会喂给链中第一个材质，后续材质读到 0。）
static func _new_runoff_mat() -> ShaderMaterial:
	var rm := ShaderMaterial.new()
	rm.shader = preload("res://src/weather/runoff.gdshader")
	rm.render_priority = 2
	rm.set_shader_parameter("near_range", RUNOFF_RANGE)
	rm.set_shader_parameter("flow", 0.0)
	rm.set_shader_parameter("clock_s", 0.0)
	return rm

static func _is_shader_path(m: Material, suffix: String) -> bool:
	if not m is ShaderMaterial:
		return false
	var sh := (m as ShaderMaterial).shader
	return sh != null and sh.resource_path.ends_with(suffix)

static func _chain_has_shader(mat: Material, suffix: String) -> bool:
	var cur := mat
	var guard := 0
	while cur != null and guard < 32:
		if _is_shader_path(cur, suffix):
			return true
		cur = cur.next_pass
		guard += 1
	return false

static func attach_runoff(base: Material) -> void:
	if not base is BaseMaterial3D or base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or base.emission_enabled:
		return
	if receives_beads(base) and _chain_has_shader(base, "surface_puddle.gdshader"):
		return
	var tail := base
	while tail.next_pass != null:
		tail = tail.next_pass
		if _is_shader_path(tail, "runoff.gdshader"):
			return
	var rm := _new_runoff_mat()
	_runoff_tails[tail.get_instance_id()] = [weakref(tail), rm]
	tail.next_pass = rm

## 给网格表面材质链里的 runoff 层写入当前网格局部 Y 边界。
static func set_runoff_bounds(mesh: Mesh) -> void:
	if mesh == null:
		return
	var bb := mesh.get_aabb()
	for s in mesh.get_surface_count():
		var m: Material = mesh.surface_get_material(s)
		while m != null:
			if _is_shader_path(m, "runoff.gdshader"):
				(m as ShaderMaterial).set_shader_parameter("runoff_y_bounds", Vector2(bb.position.y, bb.end.y))
			m = m.next_pass

static func update_runoff(amount: float, seconds: float) -> void:
	if _runoff_tails.is_empty():
		return
	var active := amount > 0.001
	_flowing = active
	for id in _runoff_tails.keys():
		var e: Array = _runoff_tails[id]
		var tail := e[0].get_ref() as Material
		var rm := e[1] as ShaderMaterial
		if tail == null or rm == null:
			_runoff_tails.erase(id)
			continue
		if active:
			if tail.next_pass == null:
				tail.next_pass = rm
		elif tail.next_pass == rm:
			tail.next_pass = null
		rm.set_shader_parameter("flow", amount if active else 0.0)
		if active:
			rm.set_shader_parameter("clock_s", seconds)

## 湿膜与小水洼位于雪层之后、近景细流之前。
static var _mud_materials: Array[WeakRef] = []
static var _mud_wetness := 0.0

static func register_mud_material(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("mud_wetness", _mud_wetness)
	_mud_materials.append(weakref(mat))

# Dry mobile surfaces bypass only the water pass; preserve later runoff/beads.
static var _wet_parents := {}
static var _wet_active := true
static var _wet_dirty := false

static func _track_film(parent: Material, film: ShaderMaterial) -> void:
	if OS.has_feature("mobile"):
		_wet_parents[film] = weakref(parent)
		_wet_dirty = true

static func _sync_film(active: bool) -> void:
	if active == _wet_active and not _wet_dirty:
		return
	_wet_active = active
	_wet_dirty = false
	for film in _wet_parents.keys():
		var parent := _wet_parents[film].get_ref() as Material
		if parent == null:
			_wet_parents.erase(film)
			continue
		if not active and parent.next_pass == film:
			parent.next_pass = film.next_pass
			film.next_pass = null
		elif active and parent.next_pass != film and not _chain_has_shader(parent.next_pass, "surface_puddle.gdshader"):
			film.next_pass = parent.next_pass
			parent.next_pass = film

static var _surface_wet_mats: Array[ShaderMaterial] = []

# Retain dry values once so repeated updates do not compound the tint.
static var _wet_surfaces: Dictionary = {}
## 雨天镜面高光强度（相对旧值）：1/3。
const WET_HIGHLIGHT_SCALE := 1.0 / 3.0
const RAIN_BEADS_META := &"jhrail_rain_beads"

## 对已接入天气的外表面，按干态粗糙度判定，不随雨量改变资格。自定义 shader 可声明布尔值。
static func receives_beads(mat: Material) -> bool:
	if mat == null or mat.has_meta("flora_flower"):
		return false
	if mat is BaseMaterial3D and (mat.emission_enabled or mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED):
		return false
	if mat.has_meta(RAIN_BEADS_META):
		return bool(mat.get_meta(RAIN_BEADS_META))
	if not mat is BaseMaterial3D or mat.transparency not in [BaseMaterial3D.TRANSPARENCY_DISABLED, BaseMaterial3D.TRANSPARENCY_ALPHA]:
		return false
	var rough: float = _wet_surfaces[mat][1] if _wet_surfaces.has(mat) else mat.roughness
	return is_vehicle_paint_material(mat) or rough <= 0.41 or mat.clearcoat_enabled or (mat.metallic >= 0.5 and rough <= 0.54)

static func register_building_surface(mat: Material) -> void:
	if not mat is StandardMaterial3D or mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return
	mat.set_meta("jhrail_building_wet", true)
	_wet_surface(mat, mat.roughness >= 0.65 and mat.metallic < 0.35)

static func _wet_surface(mat: Material, porous: bool = false) -> Material:
	if mat is StandardMaterial3D and mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and not mat.emission_enabled and not _wet_surfaces.has(mat):
		_wet_surfaces[mat] = [mat.albedo_color, mat.roughness, mat.metallic_specular, porous, -1.0]
	return mat

static func wet_color(dry: Color, w: float, absorption: float) -> Color:
	var c := Color.from_hsv(dry.h, minf(1.0, dry.s * (1.0 + 0.24*w)), dry.v * (1.0 - absorption*w), dry.a)
	return c if w > 0.0 else dry

static func update_wet_surfaces(w: float) -> void:
	RenderingServer.global_shader_parameter_set(&"building_wet", w)
	for mat in _wet_surfaces:
		var dry: Array = _wet_surfaces[mat]
		if dry[4] == w:
			continue
		dry[4] = w
		mat.albedo_color = wet_color(dry[0], w, 0.24 if dry[3] else 0.095)
		# 2026-12-27 用户要求：雨天高光压到原来的 1/3，只把「变亮变滑」的那部分按 1/3 权重混入，
		# 表面变深（albedo）仍按原雨量走，避免雨天整体变灰。
		var gloss_w := w * (0.51 if mat.has_meta("jhrail_building_wet") else WET_HIGHLIGHT_SCALE)
		mat.roughness = lerpf(dry[1], minf(dry[1], 0.49 if dry[3] else 0.18), gloss_w)
		mat.metallic_specular = lerpf(dry[2], maxf(dry[2], 0.52), gloss_w)

static func register_snow_material(sm: ShaderMaterial) -> void:
	if sm == null:
		return
	if not _snow_coat_mats.has(sm):
		_snow_coat_mats.append(sm)
	# 着色器自己在内部画积雪（如树叶）的材质，不再叠全局 snow_coat next_pass。
	sm.set_meta(SNOW_IN_SHADER_META, true)

static func unregister_snow_material(sm: ShaderMaterial) -> void:
	if sm == null:
		return
	_snow_coat_mats.erase(sm)
	if sm.has_meta(SNOW_IN_SHADER_META):
		sm.remove_meta(SNOW_IN_SHADER_META)

## 季节材质（落叶树叶片 + 树下落叶层 + 爬墙虎）：枯黄程度与落叶比例都由 0..1 的连续权重驱动，
## 权重来自「纬度 + 月份」（Phenology），不是季节枚举 —— 8 月只是零星叶片先黄，9 月黄绿夹杂。
static var _season_mats: Array[ShaderMaterial] = []
const SEASON_SPRING := 0
const SEASON_SUMMER := 1
const SEASON_AUTUMN := 2
const SEASON_WINTER := 3
static var _season := SEASON_SUMMER
static var _season_bound := false
static var _autumn_weight := 0.0
static var _winter_weight := 0.0

static func register_season_material(sm: ShaderMaterial) -> void:
	if sm == null or _season_mats.has(sm):
		return
	_season_mats.append(sm)
	_apply_phenology(sm, _autumn_weight, _winter_weight)

static func unregister_season_material(sm: ShaderMaterial) -> void:
	_season_mats.erase(sm)

## 月份 + 纬度驱动的连续物候：树叶、落叶层、爬墙虎共用这套权重（0..1）。
static func set_phenology(autumn: float, winter: float) -> void:
	var a := clampf(autumn, 0.0, 1.0)
	var w := clampf(winter, 0.0, 1.0)
	if _season_bound and absf(a - _autumn_weight) < 0.0005 and absf(w - _winter_weight) < 0.0005:
		return
	_autumn_weight = a
	_winter_weight = w
	_season_bound = true
	_season = SEASON_WINTER if w >= 0.5 else (SEASON_AUTUMN if a >= 0.5 else SEASON_SUMMER)
	var alive: Array[ShaderMaterial] = []
	for sm in _season_mats:
		if sm != null:
			_apply_phenology(sm, a, w)
			alive.append(sm)
	_season_mats = alive

## 四季档位（F 键 / 编辑器）：等价于该季节的满档权重，不覆盖按月的连续值。
static func set_season(season: int) -> void:
	match clampi(season, SEASON_SPRING, SEASON_WINTER):
		SEASON_AUTUMN:
			set_phenology(1.0, 0.0)
		SEASON_WINTER:
			set_phenology(0.0, 1.0)
		_:
			set_phenology(0.0, 0.0)

static func _apply_phenology(sm: ShaderMaterial, autumn: float, winter: float) -> void:
	sm.set_shader_parameter("season_autumn", autumn)
	sm.set_shader_parameter("season_winter", winter)

static func autumn_weight() -> float:
	return _autumn_weight

static func winter_weight() -> float:
	return _winter_weight

static func current_season() -> int:
	return _season

## 叶片风场材质（第三方 Cosmo Tree Gen leaves.gdshader 的 wind_* uniform）。
static var _wind_mats: Array[ShaderMaterial] = []
static var _wind_strength := -1.0
static var _wind_dir := Vector2.ZERO

static func register_wind_material(sm: ShaderMaterial) -> void:
	if sm == null or _wind_mats.has(sm):
		return
	_wind_mats.append(sm)
	if _wind_strength >= 0.0:
		_apply_wind(sm, _wind_strength, _wind_dir)

static func unregister_wind_material(sm: ShaderMaterial) -> void:
	_wind_mats.erase(sm)

## 所有树种共用真实天气风：strength01 0..1 风级，dir 为世界 (x, z) 风向。
static func set_wind(strength01: float, dir: Vector2) -> void:
	var s := clampf(strength01, 0.0, 1.0)
	var d := dir.normalized() if dir.length_squared() > 1e-8 else Vector2(1.0, 0.3)
	if absf(s - _wind_strength) < 0.006 and d.dot(_wind_dir) >= 0.9996:
		return
	_wind_strength = s
	_wind_dir = d
	var alive: Array[ShaderMaterial] = []
	for sm in _wind_mats:
		if sm != null:
			_apply_wind(sm, s, d)
			alive.append(sm)
	_wind_mats = alive

static func _apply_wind(sm: ShaderMaterial, s: float, d: Vector2) -> void:
	# 叶片卡片以枝干为根：无风也有 6 cm 级微摆，雷暴（0.95）约 40 cm 且频率更高。
	sm.set_shader_parameter("wind_direction", Vector3(d.x, 0.0, d.y))
	sm.set_shader_parameter("wind_strength", 0.06 + 0.36 * s)
	sm.set_shader_parameter("wind_speed", 0.85 + 1.5 * s)

## Keep weather passes intact. Negative transparent priority draws dirt under snow.
const GRIME := preload("res://src/weather/environment_grime.gdshader")

static func attach_grime(base: Material, vehicle: bool = false, ledges: Texture2D = null) -> void:
	if not base is BaseMaterial3D or base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or base.emission_enabled:
		return
	if base.next_pass is ShaderMaterial and base.next_pass.shader == GRIME:
		if ledges!=null: base.next_pass.set_shader_parameter("ledge_map",ledges)
		return
	var coat := ShaderMaterial.new()
	coat.shader = GRIME
	coat.set_shader_parameter("grime_mask", preload("res://assets/textures/weather/grime_mask.png"))
	if ledges != null:
		coat.set_shader_parameter("ledge_map", ledges)
	coat.render_priority = -1
	coat.set_shader_parameter("vehicle_mode", vehicle)
	coat.set_shader_parameter("grime_strength", 0.34 if vehicle else 0.28)
	coat.next_pass = base.next_pass
	base.next_pass = coat
	if _runoff_tails.has(base.get_instance_id()):
		var re: Array = _runoff_tails[base.get_instance_id()]
		_runoff_tails.erase(base.get_instance_id())
		re[0] = weakref(coat)
		_runoff_tails[coat.get_instance_id()] = re

## 全局自动覆雪入口：所有建筑、插件建筑与设施的任意不透明硬表面默认生效，
## 不需要各 builder/plugin 单独调用 _attach_snow_coat；树叶等在着色器内积雪的材质、
## 透明外窗只接收雨水；无光照材质和显式豁免材质不覆雪。
static func attach_snow_coat_auto(mat: Material, vehicle_beads: bool = false) -> void:
	if mat == null or mat.has_meta(SNOW_COAT_META) or mat.has_meta(SNOW_IN_SHADER_META) or mat.has_meta(NO_SNOW_COAT_META):
		return
	if mat.has_meta("flora_flower"):
		return
	if mat is BaseMaterial3D:
		var bm := mat as BaseMaterial3D
		if bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or bm.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
			_attach_clear_rain(bm)
			return
	if _chain_has_shader(mat, "snow_coat.gdshader"):
		mat.set_meta(SNOW_COAT_META, true)
		return
	_insert_snow_coat(mat, vehicle_beads)

static func _attach_clear_rain(mat: BaseMaterial3D) -> void:
	if mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA and receives_beads(mat):
		attach_surface_wet_after(mat, false, true, true)

static func _attach_snow_coat(mat: Material, vehicle_beads: bool = false) -> void:
	if mat == null or mat.has_meta(SNOW_COAT_META):
		return
	if mat is BaseMaterial3D and (mat as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		_attach_clear_rain(mat)
		return
	if mat.next_pass != null:
		return
	_insert_snow_coat(mat, vehicle_beads)

static func _insert_snow_coat(mat: Material, vehicle_beads: bool = false) -> void:
	var coat_path := "res://src/weather/train_snow_coat.gdshader" if vehicle_beads else SNOW_COAT_SHADER_PATH
	if not ResourceLoader.exists(coat_path):
		return
	var sm := ShaderMaterial.new()
	sm.shader = load(coat_path)
	sm.set_shader_parameter("snow_cover", 0.0)
	sm.set_shader_parameter("snow_thickness_m", 0.13)
	sm.set_shader_parameter("wind_dir", Vector2(1.0, 0.0))
	# 若基材质已带旧化层，雪层插在旧化之后，并保留原有 next_pass 链。
	var insert_after: Material = mat
	if insert_after.next_pass is ShaderMaterial and insert_after.next_pass.shader == GRIME:
		insert_after = insert_after.next_pass
	sm.next_pass = insert_after.next_pass
	insert_after.next_pass = sm
	mat.set_meta(SNOW_COAT_META, true)
	_snow_coat_mats.append(sm)
	var paint_beads := vehicle_beads and is_vehicle_paint_material(mat) and receives_beads(mat)
	attach_surface_wet_after(sm, false, not paint_beads and receives_beads(mat), vehicle_beads or mat.has_meta("jhrail_mobile_shell"))
	if paint_beads:
		_attach_vehicle_beads_after(sm)
	# 车漆由专用 vehicle_rain_beads 全权负责；全局 runoff 只挂非车漆，避免两层流水叠加截断。
	if not paint_beads:
		attach_runoff(mat)

static func attach_surface_wet_after(sm: Material, road_surface := false, beads := false, mobile_shell := false) -> void:
	if sm == null:
		return
	if _chain_has_shader(sm.next_pass, "surface_puddle.gdshader"):
		return
	var path := "res://src/weather/surface_puddle.gdshader"
	if not ResourceLoader.exists(path):
		return
	var wm := ShaderMaterial.new()
	wm.shader = load(path)
	wm.render_priority = 1
	wm.set_shader_parameter("wet_amount", 0.0)
	wm.set_shader_parameter("standing_water", 0.0)
	wm.set_shader_parameter("rain_amount", 0.0)
	wm.set_shader_parameter("snow_cover", 0.0)
	wm.set_shader_parameter("time_s", 0.0)
	wm.set_shader_parameter("noise_seed", 3.17)
	wm.set_shader_parameter("road_surface", road_surface)
	wm.set_shader_parameter("smooth_beads", beads)
	wm.set_shader_parameter("mobile_shell", mobile_shell)
	wm.next_pass = sm.next_pass
	sm.next_pass = wm
	_track_film(sm, wm)
	_surface_wet_mats.append(wm)

## 车辆外蒙皮/拖车专用附着小雨滴层：挂在湿膜之后、近景流水之前，不改模型网格与 UV。
static func _attach_vehicle_beads_after(base: Material) -> void:
	if base == null:
		return
	var path := "res://src/weather/vehicle_rain_beads.gdshader"
	if not ResourceLoader.exists(path):
		return
	var tail := base
	while tail.next_pass != null:
		if tail.next_pass is ShaderMaterial:
			var existing := (tail.next_pass as ShaderMaterial).shader
			if existing != null and existing.resource_path.ends_with("vehicle_rain_beads.gdshader"):
				return
		tail = tail.next_pass
	var wm := ShaderMaterial.new()
	wm.shader = load(path)
	wm.render_priority = 1
	wm.set_shader_parameter("wet_amount", 0.0)
	wm.set_shader_parameter("standing_water", 0.0)
	wm.set_shader_parameter("rain_amount", 0.0)
	wm.set_shader_parameter("snow_cover", 0.0)
	wm.set_shader_parameter("time_s", 0.0)
	wm.set_shader_parameter("noise_seed", 3.17)
	_set_vehicle_frame_on(wm)
	tail.next_pass = wm
	_surface_wet_mats.append(wm)
	_vehicle_bead_mats.append(wm)

# Only complete texels inside a solid lower rim can deposit on the adjacent wall.
static func _ledge_map(boxes: Array[AABB]) -> Texture2D:
	const Cache := preload("res://src/core/surface_bake.gd")
	var path := Cache.key("grime-",var_to_bytes(boxes))
	var bytes: Variant = Cache.read(path)
	if bytes is PackedByteArray and bytes.size() == 512*512*8:
		return ImageTexture.create_from_image(Image.create_from_data(512,512,false,Image.FORMAT_RGBAH,bytes))
	var image := Image.create(512, 512, false, Image.FORMAT_RGBAH)
	boxes.sort_custom(func(a: AABB, b: AABB): return a.position.y > b.position.y)
	for box in boxes:
		var y := box.position.y
		var axis := 0 if box.size.x < box.size.z else 2
		var along := 2 - axis
		var positive := box.get_center()[axis] > 0.0
		var side := axis + (0 if positive else 1)
		var extent := 16.0 if axis == 0 else 4.0
		var x0 := clampi(ceili(256 + 256 * box.position[along] / extent), 0, 512)
		var x1 := clampi(floori(256 + 256 * box.end[along] / extent), 0, 512)
		var top := ceili(y * 128 / 6.0)
		var bottom := maxi(0, top - 12)
		var front := box.end[axis] if positive else -box.position[axis]
		if x1 > x0:
			image.fill_rect(Rect2i(x0, side * 128 + bottom, x1 - x0, top - bottom), Color(y, front, front - box.size[axis], 1))
	Cache.write(path,image.get_data())
	return ImageTexture.create_from_image(image)

# Intersect the spans of the front and rear lower edges. Never bridge holes
# between disconnected pieces in a shared mesh. Ignore paint and thin trim.
static func _solid_rims(mesh: Mesh, frame: Transform3D, boxes: Array[AABB]) -> void:
	var bounds := frame * mesh.get_aabb()
	var axis := 0 if bounds.size.x < bounds.size.z else 2
	var along := 2 - axis
	var y := bounds.position.y
	if y < 0.12 or y > 6.0 or bounds.size.y < 0.035 or bounds.size.y > 1.25:
		return
	if bounds.size[axis] < 0.015 or bounds.size[along] < 0.23:
		return
	# Mirrored parts can share a mesh. Pair only nearby edges on the same side.
	var edges: Array[Vector3] = []
	var faces := frame * mesh.get_faces()
	for i in range(0, faces.size(), 3):
		for k in 3:
			var a := faces[i+k]
			var b := faces[i+(k+1)%3]
			if maxf(a.y,b.y) > y + 0.012 or absf(a[axis]-b[axis]) > 0.003:
				continue
			var edge := Vector3(minf(a[along],b[along]), maxf(a[along],b[along]), a[axis])
			if edge.y - edge.x >= maxf(0.23,bounds.size.y*0.65) and not edges.has(edge):
				edges.append(edge)
	for rear in edges:
		for outer in edges:
			var thickness := absf(outer.z) - absf(rear.z)
			if outer.z*rear.z <= 0 or thickness < 0.015 or thickness > 0.55:
				continue
			var rim := bounds
			rim.position[axis] = minf(rear.z,outer.z)
			rim.size[axis] = thickness
			rim.position[along] = maxf(rear.x,outer.x)
			rim.size[along] = minf(rear.y,outer.y) - rim.position[along]
			if rim.size[along] >= 0.23:
				boxes.append(rim)

static func _collect_ledges(node: Node, parent_frame: Transform3D, boxes: Array[AABB]) -> void:
	var frame := parent_frame
	if node is Node3D and not node.get_parent() is TrailerVisual:
		frame = parent_frame * node.transform
	if node is MeshInstance3D and node.mesh != null and node.visible:
		_solid_rims(node.mesh, frame, boxes)
	for child in node.get_children():
		_collect_ledges(child, frame, boxes)

## 找到指定 next_pass 着色器；若它来自别的网格，就复制一份作为本网格专属材质并登记更新。
static func _claim_pass_for_mesh(mi: MeshInstance3D, surface: int, suffix: String) -> ShaderMaterial:
	var base := mi.get_active_material(surface)
	if base == null:
		return null
	var owner_id := mi.get_instance_id()
	var prev: Material = null
	var m: Material = base
	while m != null:
		if _is_shader_path(m, suffix):
			var sm := m as ShaderMaterial
			if sm.has_meta("jhrail_pass_owner") and int(sm.get_meta("jhrail_pass_owner")) != owner_id:
				var dup := sm.duplicate() as ShaderMaterial
				dup.set_meta("jhrail_pass_owner", owner_id)
				if prev != null:
					prev.next_pass = dup
				else:
					mi.set_surface_override_material(surface, dup)
				if suffix == "runoff.gdshader":
					# 更新对应 tail 记录的材质引用
					for id in _runoff_tails.keys():
						var e: Array = _runoff_tails[id]
						var t := e[0].get_ref() as Material
						if t != null and e[1] == sm:
							e[1] = dup
				elif suffix == "vehicle_rain_beads.gdshader":
					_surface_wet_mats.append(dup)
					if dup.shader.resource_path.ends_with("surface_puddle.gdshader"):
						_track_film(prev, dup)
					_vehicle_bead_mats.append(dup)
					_set_vehicle_frame_on(dup)
				return dup
			sm.set_meta("jhrail_pass_owner", owner_id)
			return sm
		prev = m
		m = m.next_pass
	return null

## 给任意节点子树里的不透明 MeshInstance3D 材质挂 snow_coat next_pass；
## vehicle_beads=true 时仅给车漆材质追加雨水层（不改 GLB / 程序化网格及其 UV）。
static func attach_snow_coat_to_tree(root: Node, vehicle_beads: bool = false, rest: Transform3D = Transform3D.IDENTITY, ledges: Texture2D = null, mobile_shell := false) -> void:
	if root == null:
		return
	if vehicle_beads and ledges == null and not root is TrailerVisual:
		var boxes: Array[AABB] = []
		_collect_ledges(root, rest, boxes)
		ledges = _ledge_map(boxes)
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		if mobile_shell and mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				var shell := mi.get_active_material(s)
				if shell != null:
					shell.set_meta("jhrail_mobile_shell", true)
		if mi.has_meta("solid_snow"):
			for s in mi.mesh.get_surface_count():
				var base := mi.get_active_material(s)
				if base != null:
					var own := base.duplicate() as Material
					if own.has_meta("jhrail_snow_coat"):
						own.next_pass = null
					mi.set_surface_override_material(s, _wet_surface(own))
					var solid_paint := vehicle_beads and is_vehicle_paint_material(own) and receives_beads(own)
					if solid_paint:
						_attach_vehicle_beads_after(own)
					elif receives_beads(own):
						attach_surface_wet_after(own, false, true, true)
					else:
						attach_runoff(own)
		elif mi.material_override != null:
			_attach_snow_coat(_wet_surface(mi.material_override), vehicle_beads)
		elif mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				_attach_snow_coat(_wet_surface(mi.get_active_material(s)), vehicle_beads)
		if mi.mesh != null:
			for surface in mi.mesh.get_surface_count():
				var base := mi.get_active_material(surface)
				attach_grime(base, vehicle_beads, ledges)
			# 全局近景流水用当前网格局部 Y 边界；车体专用雨水用换算到车体坐标的 Y 边界。
			# 这些值写在按网格专属的普通 uniform 上，不依赖 next_pass 链里的实例 uniform。
			var mesh_box := mi.mesh.get_aabb()
			for surface in mi.mesh.get_surface_count():
				var runoff_mat := _claim_pass_for_mesh(mi, surface, "runoff.gdshader")
				if runoff_mat != null:
					runoff_mat.set_shader_parameter("runoff_y_bounds", Vector2(mesh_box.position.y, mesh_box.end.y))
				if vehicle_beads:
					var bead_mat := _claim_pass_for_mesh(mi, surface, "vehicle_rain_beads.gdshader")
					if bead_mat != null:
						var flow_frame := rest * mi.transform
						var flow_box := flow_frame * mesh_box
						bead_mat.set_shader_parameter("part_to_car", flow_frame)
						bead_mat.set_shader_parameter("flow_bounds", Vector4(flow_box.position.y, flow_box.end.y, 0.0, 0.0))
			# Freeze the part-to-car transform once, including import scale and orientation.
			var frame := (rest * mi.transform) if vehicle_beads else Transform3D.IDENTITY
			var rows := frame.basis.transposed()
			for i in 3:
				var r := rows[i]
				mi.set_instance_shader_parameter("grime_row%d" % i, Vector4(r.x, r.y, r.z, frame.origin[i]))
			if not vehicle_beads:
				mi.set_instance_shader_parameter("grime_floor", mi.mesh.get_aabb().position.y)
	var child_frame := rest
	if root is Node3D and not root is TrailerVisual and not root.get_parent() is TrailerVisual:
		child_frame = rest * root.transform
	for c in root.get_children():
		attach_snow_coat_to_tree(c, vehicle_beads, child_frame, ledges, mobile_shell)

static func set_snow_coat(snow_cover: float, thickness_m: float, wind_vec: Vector2) -> void:
	var cov := clampf(snow_cover, 0.0, 1.0)
	var tm := clampf(thickness_m, 0.02, 0.5)
	var wd := wind_vec.normalized() if wind_vec.length_squared() > 1e-8 else Vector2(1.0, 0.0)
	var alive: Array[ShaderMaterial] = []
	for sm in _snow_coat_mats:
		if sm != null:
			sm.set_shader_parameter("snow_cover", cov)
			sm.set_shader_parameter("snow_thickness_m", tm)
			sm.set_shader_parameter("wind_dir", wd)
			alive.append(sm)
	_snow_coat_mats = alive

## 天气 → 屋顶/车顶/岩石等表面的湿膜与小水洼。snow_cover 用于在有雪时关闭水洼层。
static func set_surface_wet(wet: float, standing: float, rain_now: float, snow: float, time_s: float) -> void:
	var w := clampf(wet, 0.0, 1.0)
	var sw := clampf(standing, 0.0, 1.0)
	var ra := clampf(rain_now, 0.0, 1.0)
	var sc := clampf(snow, 0.0, 1.0)
	var t := maxf(time_s, 0.0)
	var alive: Array[ShaderMaterial] = []
	if OS.has_feature("mobile"):
		_sync_film(w > 0.002 or sw > 0.002 or ra > 0.0)
	_mud_wetness = maxf(w,ra)
	for i in range(_mud_materials.size()-1,-1,-1):
		var mud := _mud_materials[i].get_ref() as ShaderMaterial
		if mud == null:
			_mud_materials.remove_at(i)
		else:
			mud.set_shader_parameter("mud_wetness",_mud_wetness)
	for wm in _surface_wet_mats:
		if wm != null:
			wm.set_shader_parameter("wet_amount", w)
			wm.set_shader_parameter("standing_water", sw)
			wm.set_shader_parameter("rain_amount", ra)
			wm.set_shader_parameter("snow_cover", sc)
			wm.set_shader_parameter("time_s", t)
			alive.append(wm)
	_surface_wet_mats = alive
	var alive_beads: Array[ShaderMaterial] = []
	for bm in _vehicle_bead_mats:
		if bm != null:
			alive_beads.append(bm)
	_vehicle_bead_mats = alive_beads

static func mat(color: Color, roughness: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m

static func combine(parts: Array) -> ArrayMesh:
	var out := ArrayMesh.new()
	var eaves := PackedVector3Array()
	for part in parts:
		if part.has("eave"):
			eaves.append_array(part["eave"])
		var src: Mesh = part["mesh"]
		var xf: Transform3D = part.get("transform", Transform3D.IDENTITY)
		for s in src.get_surface_count():
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			st.append_from(src, s, xf)
			var arrays := st.commit_to_arrays()
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var m = part.get("material", null)
			if m == null:
				m = src.surface_get_material(s)
			if m != null:
				out.surface_set_material(out.get_surface_count() - 1, m)
	if not eaves.is_empty():
		out.set_meta("rain_eaves", eaves)
	return out

# ---------------------------------------------------------------- 材质
static func _tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null

static func _pbr_mat(diff_path: String, nor_path: String, tint: Color, uv_scale: Vector3, rough: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = _tex(diff_path)
	m.normal_enabled = true
	m.normal_texture = _tex(nor_path)
	m.normal_scale = 1.1
	m.uv1_scale = uv_scale
	m.roughness = rough
	m.metallic_specular = 0.3
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m

# ---------------------------------------------------------------- SurfaceTool 几何助手
static func _finish(st: SurfaceTool, mesh: ArrayMesh, material: Material) -> void:
	var arrays := st.commit_to_arrays()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)

static func house_mesh(kind := 0) -> ArrayMesh:
	return preload("res://src/scenery/rural_house.gd").new().build(kind)

static func brick_hut_mesh() -> ArrayMesh:
	var parts: Array = []
	var wall := _wall_material_brick()
	var roof := _roof_material()
	var trim := mat(Color(0.18, 0.15, 0.12), 0.82)
	var glass := mat(Color(0.09, 0.12, 0.15), 0.18, 0.3)
	glass.metallic_specular = 0.7
	var stone := mat(Color(0.38, 0.36, 0.33), 0.94)
	var W := 6.4
	var D := 4.8
	var wall_h := 2.8
	parts.append(_box_part(Vector3(W + 0.14, 0.36, D + 0.14), Vector3(0, 0.18, 0), Vector3.ZERO, stone))
	parts.append(_box_part(Vector3(W, wall_h, D), Vector3(0, 0.36 + wall_h * 0.5, 0), Vector3.ZERO, wall))
	var eave_y := 0.36 + wall_h
	var rise := 1.55
	_gable_roof(parts, eave_y, W * 0.5, D * 0.5, rise, 0.45, roof, wall)
	_add_window(parts, Vector3(1.35, 1.80, 0.0), Vector3(1.05, 1.05, 0.0), D * 0.5, trim, glass)
	_add_window(parts, Vector3(1.35, 1.80, 0.0), Vector3(1.05, 1.05, 0.0), -D * 0.5, trim, glass)
	# 木门
	parts.append(_box_part(Vector3(0.95, 2.02, 0.08), Vector3(-1.35, 1.42, D * 0.5 + 0.045), Vector3.ZERO, mat(Color(0.25, 0.18, 0.12), 0.72)))
	parts.append(_box_part(Vector3(1.15, 0.09, 0.14), Vector3(-1.35, 2.46, D * 0.5 + 0.055), Vector3.ZERO, trim))
	parts.append(_box_part(Vector3(0.09, 2.12, 0.14), Vector3(-1.88, 1.42, D * 0.5 + 0.055), Vector3.ZERO, trim))
	parts.append(_box_part(Vector3(0.09, 2.12, 0.14), Vector3(-0.82, 1.42, D * 0.5 + 0.055), Vector3.ZERO, trim))
	return combine(parts)
# ---------------------------------------------------------------- 岩石（噪声位移网格）
static func rock_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_rock_blob(st, Vector3(0.0, 0.28, 0.0), Vector3(1.15, 0.72, 0.92), 11, 7, 1.0)
	_add_rock_blob(st, Vector3(1.02, 0.10, 0.52), Vector3(0.55, 0.38, 0.48), 9, 6, 2.3)
	_add_rock_blob(st, Vector3(-0.82, 0.08, -0.48), Vector3(0.42, 0.30, 0.40), 8, 5, 4.1)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.86, 0.84, 0.80)
	m.albedo_texture = _tex(TEX_TERRAIN + "rock_albedo.jpg")
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.55, 0.55, 0.55)
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	m.metallic_specular = 0.22
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_attach_snow_coat(m)
	_finish(st, mesh, m)
	return mesh

static func _rock_disp(d: Vector3, seed_v: float) -> float:
	return 1.0 + 0.20 * sin(d.x * 2.3 + seed_v) * cos(d.z * 2.1 - seed_v * 0.7) + 0.13 * sin(d.y * 3.1 + d.x * 1.7 + seed_v * 1.9) + 0.07 * sin(d.y * 6.3 + d.z * 5.1 + seed_v)

static func _rock_point(center: Vector3, radii: Vector3, dir: Vector3, seed_v: float) -> Vector3:
	var d := dir.normalized()
	return center + Vector3(d.x * radii.x, d.y * radii.y, d.z * radii.z) * _rock_disp(d, seed_v)

static func _add_rock_blob(st: SurfaceTool, center: Vector3, radii: Vector3, seg: int, rings: int, seed_v: float) -> void:
	for r in rings:
		var v0 := PI * float(r) / float(rings)
		var v1 := PI * float(r + 1) / float(rings)
		for s in seg:
			var u0 := TAU * float(s) / float(seg)
			var u1 := TAU * float(s + 1) / float(seg)
			var d00 := Vector3(sin(v0) * cos(u0), cos(v0), sin(v0) * sin(u0))
			var d10 := Vector3(sin(v0) * cos(u1), cos(v0), sin(v0) * sin(u1))
			var d01 := Vector3(sin(v1) * cos(u0), cos(v1), sin(v1) * sin(u0))
			var d11 := Vector3(sin(v1) * cos(u1), cos(v1), sin(v1) * sin(u1))
			var p00 := _rock_point(center, radii, d00, seed_v)
			var p10 := _rock_point(center, radii, d10, seed_v)
			var p01 := _rock_point(center, radii, d01, seed_v)
			var p11 := _rock_point(center, radii, d11, seed_v)
			var n00 := (d00 + Vector3(0.18, 0.12, -0.1)).normalized()
			var n10 := (d10 + Vector3(0.18, 0.12, -0.1)).normalized()
			var n01 := (d01 + Vector3(0.18, 0.12, -0.1)).normalized()
			var n11 := (d11 + Vector3(0.18, 0.12, -0.1)).normalized()
			var tri := [[p00, n00, Color(0.86, 0.84, 0.8), Vector2(0, 0)], [p10, n10, Color(0.90, 0.88, 0.84), Vector2(1, 0)], [p11, n11, Color(0.98, 0.96, 0.92), Vector2(1, 1)], [p00, n00, Color(0.86, 0.84, 0.8), Vector2(0, 0)], [p11, n11, Color(0.98, 0.96, 0.92), Vector2(1, 1)], [p01, n01, Color(0.94, 0.92, 0.88), Vector2(0, 1)]]
			for t in tri:
				st.set_normal(t[1])
				st.set_color(t[2])
				st.set_uv(t[3])
				st.add_vertex(t[0])

# ---------------------------------------------------------------- 建筑材质与构件
static func _wall_material_brick() -> StandardMaterial3D:
	return _wet_surface(_pbr_mat(TEX_BUILDINGS + "brick_wall_001_Diffuse_1k.jpg", TEX_BUILDINGS + "brick_wall_001_nor_gl_1k.jpg", Color(0.84, 0.76, 0.70), Vector3(0.32, 0.32, 1.0), 0.93), true) as StandardMaterial3D

static func _wall_material_plaster() -> StandardMaterial3D:
	return _wet_surface(_pbr_mat(TEX_BUILDINGS + "clay_plaster_Diffuse_1k.jpg", TEX_BUILDINGS + "clay_plaster_nor_gl_1k.jpg", Color(0.95, 0.92, 0.85), Vector3(0.28, 0.28, 1.0), 0.92), true) as StandardMaterial3D

static func _roof_material() -> StandardMaterial3D:
	var m := _pbr_mat(TEX_BUILDINGS + "clay_roof_tiles_Diffuse_1k.jpg", TEX_BUILDINGS + "clay_roof_tiles_nor_gl_1k.jpg", Color(0.78, 0.72, 0.68), Vector3(0.42, 0.42, 1.0), 0.86)
	_attach_snow_coat(m)
	_wet_surface(m, true)
	return m

static func _box_mesh(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b

static func _box_part(size: Vector3, pos: Vector3, rot: Vector3, mat_i: Material) -> Dictionary:
	return {"mesh": _box_mesh(size), "transform": Transform3D(Basis.from_euler(rot), pos), "material": mat_i}

static func _add_window(parts: Array, pos: Vector3, size: Vector3, face_z: float, frame_mat: Material, glass_mat: Material) -> void:
	var dir := 1.0 if face_z > 0.0 else -1.0
	parts.append(_box_part(Vector3(size.x, size.y, 0.06), Vector3(pos.x, pos.y, face_z + dir * 0.035), Vector3.ZERO, glass_mat))
	var ft := 0.09
	parts.append(_box_part(Vector3(size.x + ft * 2.0, ft, 0.12), Vector3(pos.x, pos.y + size.y * 0.5 + ft * 0.5, face_z + dir * 0.045), Vector3.ZERO, frame_mat))
	parts.append(_box_part(Vector3(size.x + ft * 2.0, ft, 0.12), Vector3(pos.x, pos.y - size.y * 0.5 - ft * 0.5, face_z + dir * 0.045), Vector3.ZERO, frame_mat))
	parts.append(_box_part(Vector3(ft, size.y + ft * 2.0, 0.12), Vector3(pos.x - size.x * 0.5 - ft * 0.5, pos.y, face_z + dir * 0.045), Vector3.ZERO, frame_mat))
	parts.append(_box_part(Vector3(ft, size.y + ft * 2.0, 0.12), Vector3(pos.x + size.x * 0.5 + ft * 0.5, pos.y, face_z + dir * 0.045), Vector3.ZERO, frame_mat))
	parts.append(_box_part(Vector3(ft * 0.75, size.y, 0.10), Vector3(pos.x, pos.y, face_z + dir * 0.05), Vector3.ZERO, frame_mat))
	parts.append(_box_part(Vector3(size.x + 0.30, 0.08, 0.26), Vector3(pos.x, pos.y - size.y * 0.5 - ft - 0.04, face_z + dir * 0.13), Vector3.ZERO, frame_mat))

static func _gable_roof(parts: Array, eave_y: float, half_span_x: float, half_len_z: float, rise: float, overhang: float, roof_mat: Material, gable_mat: Material) -> void:
	var run := half_span_x + overhang
	var slope_len := sqrt(run * run + rise * rise) + 0.18
	var ang := atan2(rise, run)
	for sx in [-1.0, 1.0]:
		var mid_x: float = float(sx) * run * 0.5
		var mid_y := eave_y + rise * 0.5
		parts.append(_box_part(Vector3(slope_len, 0.14, half_len_z * 2.0 + overhang * 2.0), Vector3(mid_x, mid_y + 0.09, 0.0), Vector3(0.0, 0.0, -float(sx) * ang), roof_mat))
		# 瓦板外侧下棱：与实际斜板共用旋转、加长量和厚度。端点成对存为模型局部坐标。
		var tile: Dictionary = parts.back()
		var xf: Transform3D = tile["transform"]
		var half: Vector3 = tile["mesh"].size * 0.5
		tile["eave"] = PackedVector3Array([
			xf * Vector3(sx * half.x, -half.y, -half.z),
			xf * Vector3(sx * half.x, -half.y, half.z)])
	var gable := PrismMesh.new()
	gable.size = Vector3(half_span_x * 2.0 - 0.04, rise - 0.06, half_len_z * 2.0 - 0.04)
	gable.left_to_right = 0.5
	parts.append({"mesh": gable, "transform": Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.0, eave_y + rise * 0.5 - 0.02, 0.0)), "material": gable_mat})
