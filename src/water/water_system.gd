class_name WaterSystem
extends Node3D
## 统一水系运行时：管理湖泊/河流数据、水面网格、着色器与每帧风浪指标。
## 两种驱动方式：
## 1) 实验室自动：保持 _process 开启，内部按 base_wind01 + 可选阵风推进；
## 2) 主程序驱动：调用 update(delta, wind01, az_deg) 后由外部天气模型提供风场，内部 _process 自动停用。

signal bodies_changed
signal body_updated(id: StringName)

const WATER_SHADER := preload("res://src/water/water_surface.gdshader")
const LAKE_MASK_RANGE_MIN := 0.035

var field: WaterField
var lakes: Array[WaterLake] = []
var rivers: Array[WaterRiver] = []
var base_wind01: float = 0.30
var wind_azimuth_deg: float = 62.0
var gust_enabled: bool = true
var sun_dir := Vector3(-0.28, 0.56, 0.78).normalized()
var sun_color := Color(1.0, 0.88, 0.72)
var daylight: float = 1.0
var camera_world_pos := Vector3(0.0, 60.0, 90.0)
var fog_color := Color(0.72, 0.79, 0.88)
var fog_density: float = 0.0018
var last_error := ""
var _time: float = 0.0
var _external_driven: bool = false
var _external_wind01: float = 0.0
var _external_wind_dir := Vector2(0.4695, 0.8829)
var _effective_wind01: float = 0.0
var _last_metrics: Dictionary = {}
var _lake_nodes: Dictionary = {}
var _river_nodes: Dictionary = {}
var _next_lake: int = 1
var _next_river: int = 1
var _lake_mesh_cache: ArrayMesh

func _ready() -> void:
	set_process(not _external_driven)

func setup(p_field: WaterField) -> void:
	_clear_nodes()
	lakes.clear()
	rivers.clear()
	_last_metrics.clear()
	_lake_nodes.clear()
	_river_nodes.clear()
	_next_lake = 1
	_next_river = 1
	_lake_mesh_cache = null
	field = p_field
	_time = 0.0
	_effective_wind01 = clampf(base_wind01, 0.0, 1.0)
	set_process(not _external_driven)

func _clear_nodes() -> void:
	for d in _lake_nodes.values():
		var mi: MeshInstance3D = d.get("mesh_instance")
		if is_instance_valid(mi):
			mi.queue_free()
	for d in _river_nodes.values():
		var mi: MeshInstance3D = d.get("mesh_instance")
		if is_instance_valid(mi):
			mi.queue_free()
	_lake_nodes.clear()
	_river_nodes.clear()

func clear_all() -> void:
	_clear_nodes()
	lakes.clear()
	rivers.clear()
	_last_metrics.clear()
	_next_lake = 1
	_next_river = 1
	last_error = ""
	bodies_changed.emit()

# ------------------------------------------------------------------ 列表与查询
func all_bodies() -> Array:
	var out: Array = []
	for l in lakes:
		out.append(l)
	for r in rivers:
		out.append(r)
	return out

func find_body(id: StringName) -> WaterBody:
	for l in lakes:
		if l.id == id:
			return l
	for r in rivers:
		if r.id == id:
			return r
	return null

func find_lake(id: StringName) -> WaterLake:
	for l in lakes:
		if l.id == id:
			return l
	return null

func find_river(id: StringName) -> WaterRiver:
	for r in rivers:
		if r.id == id:
			return r
	return null

func get_metrics(id: StringName) -> Dictionary:
	return (_last_metrics.get(id, {}) as Dictionary).duplicate()

func get_effective_wind01() -> float:
	return _effective_wind01

func get_effective_wind_mps() -> float:
	return WaterBody.wind_to_speed_mps(_effective_wind01)

func get_simulation_time() -> float:
	return _time

# ------------------------------------------------------------------ 风场与指标更新
func set_wind(wind01: float, azimuth_deg: float = NAN) -> void:
	base_wind01 = clampf(wind01, 0.0, 1.0)
	if not is_nan(azimuth_deg):
		wind_azimuth_deg = azimuth_deg
	if _external_driven:
		# 外部模式由 update() 写风；set_wind 只作为便利入口。
		_external_wind01 = base_wind01
		_external_wind_dir = _azimuth_to_dir(wind_azimuth_deg)

func set_gust_enabled(enabled: bool) -> void:
	gust_enabled = enabled

static func _azimuth_to_dir(deg: float) -> Vector2:
	var a := deg_to_rad(deg)
	return Vector2(cos(a), sin(a))

## 外部驱动器每帧入口：delta 秒，wind01 与 WeatherModel.current["wind"] 同量纲(0..1)。
func update(delta: float, wind01: float, az_deg: float = NAN) -> void:
	if not _external_driven:
		_external_driven = true
		set_process(false)
	_external_wind01 = clampf(wind01, 0.0, 1.0)
	if not is_nan(az_deg):
		wind_azimuth_deg = az_deg
	_external_wind_dir = _azimuth_to_dir(wind_azimuth_deg)
	_advance(delta)

## 外部已有风向向量时的入口（例如 WeatherModel.wind_vector()）。
func update_with_wind_vector(delta: float, wind01: float, wind_vector: Vector2) -> void:
	if not _external_driven:
		_external_driven = true
		set_process(false)
	_external_wind01 = clampf(wind01, 0.0, 1.0)
	_external_wind_dir = wind_vector.normalized() if wind_vector.length_squared() > 1e-8 else Vector2(1.0, 0.0)
	_advance(delta)

func _process(delta: float) -> void:
	if _external_driven:
		return
	_advance(delta)

func _advance(delta: float) -> void:
	if field == null:
		return
	_time += maxf(delta, 0.0)
	var w_base := _external_wind01 if _external_driven else base_wind01
	var wdir := _external_wind_dir if _external_driven else _azimuth_to_dir(wind_azimuth_deg)
	if wdir.length_squared() < 1e-8:
		wdir = Vector2(1.0, 0.0)
	wdir = wdir.normalized()
	var gust := 1.0
	if gust_enabled:
		# 约 8.6 s 与 3.3 s 两个周期叠加，风越大浪越成阵，但不超过 1。
		gust = 1.0 + 0.105 * sin(_time * 0.73) + 0.055 * sin(_time * 1.93 + 1.1) + 0.03 * sin(_time * 3.70 + 0.4)
		gust = clampf(gust, 0.74, 1.07)
	_effective_wind01 = clampf(w_base * gust, 0.0, 1.0)
	for lake in lakes:
		if _lake_nodes.has(lake.id):
			_refresh_metrics_and_uniforms(lake, wdir)
	for river in rivers:
		if _river_nodes.has(river.id):
			_refresh_metrics_and_uniforms(river, wdir)

func _refresh_metrics_and_uniforms(body: WaterBody, wdir: Vector2) -> void:
	var m: Dictionary
	if body is WaterLake:
		m = body.metrics(_effective_wind01, wdir)
	else:
		var river := body as WaterRiver
		m = river.metrics(_effective_wind01, wdir, maxf(12.0, river.half_width_m * 4.0), river.mean_depth_m)
	_last_metrics[body.id] = m
	var d: Dictionary = _lake_nodes.get(body.id, _river_nodes.get(body.id, {}))
	if d.is_empty():
		return
	var mat: ShaderMaterial = d.get("material")
	if mat != null:
		_push_uniforms(mat, body, m)
	body_updated.emit(body.id)

func _push_uniforms(mat: ShaderMaterial, body: WaterBody, m: Dictionary) -> void:
	mat.set_shader_parameter("terrain_height_tex", field.height_texture)
	mat.set_shader_parameter("world_half", WaterField.WORLD_HALF)
	mat.set_shader_parameter("terrain_h_min", WaterField.HEIGHT_ENC_MIN)
	mat.set_shader_parameter("terrain_h_max", WaterField.HEIGHT_ENC_MAX)
	mat.set_shader_parameter("water_level", body.water_level_m)
	mat.set_shader_parameter("water_y", body.water_level_m)
	mat.set_shader_parameter("body_seed", _body_seed(body.id))
	mat.set_shader_parameter("wave_height", float(m.get("wave_height_m", 0.03)))
	mat.set_shader_parameter("wavelength", float(m.get("wavelength_m", 4.0)))
	mat.set_shader_parameter("wind01", _effective_wind01)
	mat.set_shader_parameter("wind_speed", WaterBody.wind_to_speed_mps(_effective_wind01))
	var wd: Vector2 = m.get("wind_dir", Vector2(1.0, 0.0))
	mat.set_shader_parameter("wind_dir", wd)
	mat.set_shader_parameter("flow_speed", body.flow_speed_mps())
	mat.set_shader_parameter("bank_speed", float(m.get("bank_impact_speed_mps", 0.5)))
	mat.set_shader_parameter("bank_amplitude", float(m.get("bank_amplitude_m", 0.02)))
	mat.set_shader_parameter("bank_frequency", float(m.get("bank_impact_hz", 0.3)))
	mat.set_shader_parameter("sparkle", float(m.get("sparkle", 0.12)))
	mat.set_shader_parameter("turbidity", body.turbidity)
	mat.set_shader_parameter("sun_dir", sun_dir.normalized())
	mat.set_shader_parameter("sun_color", Vector3(sun_color.r, sun_color.g, sun_color.b))
	mat.set_shader_parameter("daylight", daylight)
	mat.set_shader_parameter("camera_world_pos", camera_world_pos)
	mat.set_shader_parameter("fog_color", Vector3(fog_color.r, fog_color.g, fog_color.b))
	mat.set_shader_parameter("fog_density", fog_density)

func _body_seed(id: StringName) -> float:
	return float(absi(hash(String(id))) % 1000) * 0.137 + 1.0

## 供外部天气/场景同步水面的距离雾（与 WorldEnvironment 的雾色、雾密度保持一致）。
func set_atmosphere_fog(p_color: Color, p_density: float) -> void:
	fog_color = p_color
	fog_density = maxf(p_density, 0.0)
	for d in _lake_nodes.values():
		d["dirty_look"] = true
	for d in _river_nodes.values():
		d["dirty_look"] = true

func set_weather_look(p_sun_dir: Vector3, p_sun_color: Color, p_daylight: float) -> void:
	sun_dir = p_sun_dir.normalized()
	sun_color = p_sun_color
	daylight = clampf(p_daylight, 0.0, 1.0)
	for d in _lake_nodes.values():
		d["dirty_look"] = true
	for d in _river_nodes.values():
		d["dirty_look"] = true

# ------------------------------------------------------------------ 创建 / 删除水体
func create_lake_from_basin(center: Vector2, fill_ratio: float = 0.72, search_radius: float = 24.0) -> WaterLake:
	last_error = ""
	if field == null:
		last_error = "WaterSystem 尚未 setup(field)"
		return null
	var info := field.depression_info(center, search_radius)
	if not bool(info.get("ok", false)):
		last_error = String(info.get("reason", "这里没有可蓄水的坑"))
		return null
	var idx := _next_lake
	_next_lake += 1
	var lake := WaterLake.new(StringName("lake_%d" % idx), "湖泊 %d" % idx)
	lake.center_xz = center
	lake.basin_radius_m = float(info["basin_radius"])
	lake.level_min_m = float(info["level_min"])
	lake.level_max_m = maxf(float(info["level_max"]), lake.level_min_m + 0.05)
	lake.water_level_m = lerpf(lake.level_min_m, lake.level_max_m, clampf(fill_ratio, 0.0, 1.0))
	lake.set_turbidity(0.18)
	lakes.append(lake)
	_ensure_lake_node(lake)
	_refresh_lake_mask(lake)
	_refresh_metrics_and_uniforms(lake, _current_wind_dir())
	bodies_changed.emit()
	return lake

func add_river(display_name: String = "") -> WaterRiver:
	if field == null:
		return null
	var idx := _next_river
	_next_river += 1
	var river := WaterRiver.new(StringName("river_%d" % idx), display_name if not display_name.is_empty() else "河流 %d" % idx)
	river.set_turbidity(0.22)
	rivers.append(river)
	_ensure_river_node(river)
	_refresh_metrics_and_uniforms(river, _current_wind_dir())
	bodies_changed.emit()
	return river

func remove_body(id: StringName) -> bool:
	var body := find_body(id)
	if body == null:
		return false
	if body is WaterLake:
		lakes.erase(body)
		_free_mesh_node(_lake_nodes, id)
	else:
		rivers.erase(body)
		_free_mesh_node(_river_nodes, id)
	_last_metrics.erase(id)
	bodies_changed.emit()
	return true

func _free_mesh_node(store: Dictionary, id: StringName) -> void:
	if not store.has(id):
		return
	var d: Dictionary = store[id]
	var mi: MeshInstance3D = d.get("mesh_instance")
	if is_instance_valid(mi):
		mi.queue_free()
	store.erase(id)

# ------------------------------------------------------------------ 湖泊
func _refresh_lake_mask(lake: WaterLake) -> void:
	if field == null:
		return
	var res := field.flood_lake_mask(lake.center_xz, lake.water_level_m, lake.basin_radius_m)
	lake.mask_bytes = res["bytes"]
	lake.mask_cells = int(res["area_cells"])
	lake.max_depth_m = float(res["max_depth"])
	lake.mean_depth_m = maxf(float(res["mean_depth"]), 0.18)
	lake.open_water_ratio = clampf(float(res["coverage"]), 0.10, 1.0)
	if _lake_nodes.has(lake.id):
		var d: Dictionary = _lake_nodes[lake.id]
		var mat: ShaderMaterial = d.get("material")
		d["mask_texture"] = res["texture"]
		if mat != null:
			mat.set_shader_parameter("lake_mask_tex", res["texture"])

func _ensure_lake_node(lake: WaterLake) -> void:
	if _lake_nodes.has(lake.id):
		return
	if _lake_mesh_cache == null:
		_lake_mesh_cache = _build_lake_mesh()
	var mi := MeshInstance3D.new()
	mi.name = "WaterLake_%s" % String(lake.id)
	mi.mesh = _lake_mesh_cache
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 2.5
	var mat := ShaderMaterial.new()
	mat.shader = WATER_SHADER
	mat.render_priority = 2
	# 先填贴图，避免首帧材质采样空 sampler。
	var res := field.flood_lake_mask(lake.center_xz, lake.water_level_m, lake.basin_radius_m)
	mat.set_shader_parameter("terrain_height_tex", field.height_texture)
	mat.set_shader_parameter("lake_mask_tex", res["texture"])
	mat.set_shader_parameter("use_lake_mask", 1.0)
	mi.material_override = mat
	add_child(mi)
	_lake_nodes[lake.id] = {"mesh_instance": mi, "material": mat, "mask_texture": res["texture"], "dirty_look": false}

func _build_lake_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	verts.resize(WaterField.N)
	norms.resize(WaterField.N)
	for iz in WaterField.ROWS:
		var z := -WaterField.WORLD_HALF + float(iz) * WaterField.CELL_SIZE
		for ix in WaterField.COLS:
			var x := -WaterField.WORLD_HALF + float(ix) * WaterField.CELL_SIZE
			var k := iz * WaterField.COLS + ix
			verts[k] = Vector3(x, 0.0, z)
			norms[k] = Vector3.UP
	var idx := PackedInt32Array()
	idx.resize((WaterField.COLS - 1) * (WaterField.ROWS - 1) * 6)
	var w := 0
	for iz in WaterField.ROWS - 1:
		for ix in WaterField.COLS - 1:
			var a := iz * WaterField.COLS + ix
			var b := a + 1
			var c := a + WaterField.COLS
			var d := c + 1
			idx[w] = a; idx[w + 1] = b; idx[w + 2] = c; w += 3
			idx[w] = b; idx[w + 1] = d; idx[w + 2] = c; w += 3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

# ------------------------------------------------------------------ 河流
func set_river_start(river: WaterRiver, p: Vector2) -> void:
	if river == null or not rivers.has(river):
		return
	river.set_start_point(p)
	_rebuild_river_mesh(river)
	_refresh_metrics_and_uniforms(river, _current_wind_dir())
	bodies_changed.emit()

func set_river_end(river: WaterRiver, p: Vector2) -> void:
	if river == null or not rivers.has(river):
		return
	river.set_end_point(p)
	_rebuild_river_mesh(river)
	_refresh_metrics_and_uniforms(river, _current_wind_dir())
	bodies_changed.emit()

func build_river_channel(river: WaterRiver) -> Dictionary:
	if field == null or river == null or not rivers.has(river):
		return {"ok": false, "reason": "河流不存在"}
	var res := river.build_channel(field, river.start_xz, river.end_xz)
	if not bool(res.get("ok", false)):
		_rebuild_river_mesh(river)
		_refresh_metrics_and_uniforms(river, _current_wind_dir())
		bodies_changed.emit()
		return res
	# 河道开挖可能改变相邻湖盆的连通域，全部刷新。
	for lake in lakes:
		_refresh_lake_mask(lake)
	_refresh_river_depth(river)
	_rebuild_river_mesh(river)
	_refresh_metrics_and_uniforms(river, _current_wind_dir())
	bodies_changed.emit()
	return res

func _refresh_river_depth(river: WaterRiver) -> void:
	if field == null or river.path_points.size() < 2:
		river.mean_depth_m = river.center_depth_m * 0.62
		return
	var total := 0.0
	var count := 0
	for i in range(0, river.path_points.size(), 3):
		total += maxf(river.water_level_m - field.height_at(river.path_points[i].x, river.path_points[i].y), 0.05)
		count += 1
	river.mean_depth_m = total / float(maxi(count, 1))
	river.open_water_ratio = 1.0

func _ensure_river_node(river: WaterRiver) -> void:
	if _river_nodes.has(river.id):
		return
	var mi := MeshInstance3D.new()
	mi.name = "WaterRiver_%s" % String(river.id)
	mi.mesh = ArrayMesh.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 4.0
	var mat := ShaderMaterial.new()
	mat.shader = WATER_SHADER
	mat.render_priority = 2
	mat.set_shader_parameter("terrain_height_tex", field.height_texture)
	mat.set_shader_parameter("use_lake_mask", 0.0)
	mi.material_override = mat
	add_child(mi)
	_river_nodes[river.id] = {"mesh_instance": mi, "material": mat, "dirty_look": false}

func _rebuild_river_mesh(river: WaterRiver) -> void:
	if not _river_nodes.has(river.id):
		return
	var d: Dictionary = _river_nodes[river.id]
	var mi: MeshInstance3D = d.get("mesh_instance")
	var mat: ShaderMaterial = d.get("material")
	if mi == null or mat == null:
		return
	var empty := ArrayMesh.new()
	if not river.path_ready or river.path_points.size() < 2:
		mi.mesh = empty
		return
	var pts := river.path_points
	var n := pts.size()
	var across := 14
	var reach := river.half_width_m + 2.4
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uv2 := PackedVector2Array()
	verts.resize((n) * (across + 1))
	norms.resize((n) * (across + 1))
	uv2.resize((n) * (across + 1))
	for i in n:
		var prev := pts[maxi(i - 1, 0)]
		var nxt := pts[mini(i + 1, n - 1)]
		var tan := nxt - prev
		tan = tan.normalized() if tan.length_squared() > 1e-8 else Vector2(1.0, 0.0)
		var side := Vector2(-tan.y, tan.x)
		for j in across + 1:
			var lat := -reach + 2.0 * reach * float(j) / float(across)
			var p := pts[i] + side * lat
			var k := i * (across + 1) + j
			verts[k] = Vector3(p.x, 0.0, p.y)
			norms[k] = Vector3.UP
			uv2[k] = tan
	var idx := PackedInt32Array()
	idx.resize((n - 1) * across * 6)
	var w := 0
	for i in range(n - 1):
		for j in across:
			var a := i * (across + 1) + j
			var b := a + 1
			var c := (i + 1) * (across + 1) + j
			var e := c + 1
			idx[w] = a; idx[w + 1] = b; idx[w + 2] = c; w += 3
			idx[w] = b; idx[w + 1] = e; idx[w + 2] = c; w += 3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, mat)
	mi.mesh = mesh
	mi.custom_aabb = AABB(Vector3(-WaterField.WORLD_HALF, -4.0, -WaterField.WORLD_HALF), Vector3(WaterField.WORLD_SIZE, 12.0, WaterField.WORLD_SIZE))

# ------------------------------------------------------------------ 参数编辑入口
func set_water_level(id: StringName, value: float) -> bool:
	var body := find_body(id)
	if body == null:
		return false
	body.set_water_level(value)
	_after_body_edit(body)
	return true

func set_turbidity(id: StringName, value: float) -> bool:
	var body := find_body(id)
	if body == null:
		return false
	body.set_turbidity(value)
	_after_body_edit(body)
	return true

func set_flow_speed(id: StringName, value: float) -> bool:
	var body := find_body(id)
	if body == null:
		return false
	if not body.set_flow_speed(value):
		return false
	_after_body_edit(body)
	return true

func _after_body_edit(body: WaterBody) -> void:
	if body is WaterLake:
		_refresh_lake_mask(body)
	elif body is WaterRiver:
		_refresh_river_depth(body)
	_refresh_metrics_and_uniforms(body, _current_wind_dir())
	body_updated.emit(body.id)

## 地形编辑（挖坑/抬升/开挖河槽）结束后调用：湖面连通域、深度、岸边指标全部重算。
func refresh_after_terrain_edit() -> void:
	if field == null:
		return
	for d in _lake_nodes.values():
		d["dirty_look"] = true
	for lake in lakes:
		_refresh_lake_mask(lake)
		_refresh_metrics_and_uniforms(lake, _current_wind_dir())
	for river in rivers:
		_refresh_river_depth(river)
		_refresh_metrics_and_uniforms(river, _current_wind_dir())
	bodies_changed.emit()

func _current_wind_dir() -> Vector2:
	if _external_driven:
		return _external_wind_dir.normalized() if _external_wind_dir.length_squared() > 1e-8 else Vector2(1.0, 0.0)
	return _azimuth_to_dir(wind_azimuth_deg)

## 选中水体后按点击位置做命中测试，供编辑器点水选体。
func pick_body(world_xz: Vector2) -> WaterBody:
	var best: WaterBody = null
	var best_score := INF
	for lake in lakes:
		var d := lake.center_xz.distance_to(world_xz)
		if d <= lake.basin_radius_m and field.height_at(world_xz.x, world_xz.y) < lake.water_level_m:
			var score := d - lake.basin_radius_m
			if score < best_score:
				best_score = score
				best = lake
	for river in rivers:
		if river.contains(world_xz, 1.5):
			var score := river.distance_to_centerline(world_xz) - river.half_width_m
			if score < best_score:
				best_score = score
				best = river
	return best