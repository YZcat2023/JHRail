extends Node3D
## 稀疏碰撞采样驱动的近景积雪层。
## 碰撞体积只做哨兵：地形无限平面 + 道砟分段盒（只在 layer 2），不逐雪粒做物理、不动态改碰撞体。
## 每帧有限射线预算（128 条）把命中坡度/高度写入 64x64 世界空间遮罩；渲染交给 snow_layer.gdshader。

const GRID := 64
const CELL_SIZE := 2.0
const EXTENT := 128.0
const HALF_EXTENT := 64.0
const PROBES_PER_FRAME := 128
const PROBE_Y_TOP := 18.0
const PROBE_Y_BOTTOM := -2.0
const PROBE_LAYER := 1 << 1
const OVERLAY_Y := 0.045
const BALLAST_HALF_WIDTH := 1.74
const BALLAST_TOP_Y := -0.37
const BALLAST_BOX_H := 0.24
const BALLAST_SEG_LEN := 8.0
const MAX_CACHE_CELLS := 160000
const SNOW_OVERLAY_SUBDIVISIONS := 255

var _track: TrackPath
var _field: TerrainField
var _ground_tex: ImageTexture
var _ground_min := 0.0
var _ground_max := 0.0
var _collider: StaticBody3D
var _overlay: MeshInstance3D
var _mat: ShaderMaterial
var _mask: Image
var _mask_tex: ImageTexture
var _cache: Dictionary = {}
var _mask_upload_dirty := false

var _window_cell := Vector2i(2147483000, 2147483000)
var _center := Vector3.ZERO
var _pending: Array[Vector2i] = []
var _pending_cursor := 0
var _offsets: Array[Vector2i] = []
var _snow_cover := 0.0
var _snow_thickness_m := 0.13
var _wind_dir := Vector2(1.0, 0.0)
var _active := false

var _queries_last_frame := 0
var _queries_total := 0
var _hits_total := 0
var _misses_total := 0
var _last_update_usec := 0

func _ready() -> void:
	_build_offsets()

func _build_offsets() -> void:
	if not _offsets.is_empty():
		return
	var half := GRID / 2
	var raw: Array = []
	for dz in range(-half, half):
		for dx in range(-half, half):
			raw.append([dx * dx + dz * dz, Vector2i(dx, dz)])
	raw.sort_custom(func(a, b): return int(a[0]) < int(b[0]))
	_offsets.resize(raw.size())
	for i in raw.size():
		_offsets[i] = raw[i][1]

func setup(p_track: TrackPath, p_field: TerrainField = null) -> void:
	_track = p_track
	_field = p_field
	_build_offsets()
	_apply_field()
	_build_probe_colliders()
	_build_overlay()
	clear_cache()

func reset_for_track(p_track: TrackPath, p_field: TerrainField = null) -> void:
	_track = p_track
	_field = p_field
	_apply_field()
	_build_probe_colliders()
	clear_cache()

## 主程序在建筑地基/地形重铺后调用：更新雪面贴地高度纹理与探针碰撞体。
func set_terrain(p_field: TerrainField) -> void:
	if p_field == _field and _ground_tex != null and _baked_seen_version == (p_field.version if p_field != null else -1):
		return
	_field = p_field
	_apply_field()
	_build_probe_colliders()
	clear_cache()

var _baked_seen_version := -1

## 把 TerrainField 的高度栅格编成 R8 纹理，供 snow_layer.gdshader 在顶点/片元里贴地。
func _apply_field() -> void:
	if _field != null and not _field.baked_weather.is_empty() and _field.version == _field.baked_weather.snow._baked_seen_version:
		for key in _field.baked_weather.snow: set(key,_field.baked_weather.snow[key])
		_push_ground_params()
		return
	if _field == null:
		_ground_min = 0.0
		_ground_max = 0.0
		var flat_img := Image.create(1, 1, false, Image.FORMAT_L8)
		flat_img.fill(Color(0, 0, 0, 1))
		_ground_tex = ImageTexture.create_from_image(flat_img)
		_baked_seen_version = -1
		_push_ground_params()
		return
	_field.ensure_baked()
	_baked_seen_version = _field.version
	var samples := _field.surface_samples()
	var hs: PackedFloat32Array = samples.data
	var hmin := 1e9
	var hmax := -1e9
	for h in hs:
		hmin = minf(hmin, h)
		hmax = maxf(hmax, h)
	var pad := maxf((hmax - hmin) * 0.03, 0.05)
	_ground_min = hmin - pad
	_ground_max = hmax + pad
	var span := maxf(_ground_max - _ground_min, 0.01)
	var data := PackedByteArray()
	data.resize(hs.size())
	for i in hs.size():
		data[i] = clampi(int(round((hs[i] - _ground_min) / span * 255.0)), 0, 255)
	var img := Image.create_from_data(samples.size.x,samples.size.y, false, Image.FORMAT_L8, data)
	_ground_tex = ImageTexture.create_from_image(img)
	_push_ground_params()

func _push_ground_params() -> void:
	if _mat == null:
		return
	if _ground_tex == null:
		return
	_mat.set_shader_parameter("ground_h_tex", _ground_tex)
	_mat.set_shader_parameter("ground_min", _ground_min)
	_mat.set_shader_parameter("ground_max", _ground_max)
	var rect: Rect2 = _field.surface_samples().tex
	_mat.set_shader_parameter("ground_rect", Vector4(rect.position.x,rect.position.y,rect.size.x,rect.size.y))

func clear_cache() -> void:
	_cache.clear()
	_pending.clear()
	_pending_cursor = 0
	_window_cell = Vector2i(2147483000, 2147483000)
	_queries_last_frame = 0
	_queries_total = 0
	_hits_total = 0
	_misses_total = 0
	if _mask != null:
		_mask.fill(Color(0, 0, 0, 1))
		_mask_upload_dirty = true

func _build_probe_colliders() -> void:
	if _collider != null and is_instance_valid(_collider):
		if _collider.get_parent() == self:
			remove_child(_collider)
		_collider.queue_free()
	if _field != null and not _field.baked_weather.is_empty() and _field.version == _field.baked_weather.snow._baked_seen_version:
		_collider = _field.baked_weather.colliders.instantiate()
		add_child(_collider)
		return
	_collider = StaticBody3D.new()
	_collider.name = "SnowProbeColliders"
	_collider.collision_layer = PROBE_LAYER
	_collider.collision_mask = 0
	add_child(_collider)
	if _field != null:
		# 与可见地形同源的高度图碰撞体：探针射线取到真实起伏高度与法线。
		_field.ensure_baked()
		var hm := HeightMapShape3D.new()
		var samples := _field.surface_samples()
		hm.map_width = samples.size.x
		hm.map_depth = samples.size.y
		hm.map_data = samples.collision
		var hm_col := CollisionShape3D.new()
		hm_col.name = "GroundHeightMap"
		hm_col.shape = hm
		var middle: Vector2 = samples.bounds.get_center()
		hm_col.transform = Transform3D(Basis.from_scale(Vector3(samples.step.x,1.0,samples.step.y)),Vector3(middle.x,0,middle.y))
		_collider.add_child(hm_col)
	else:
		# 未挂高度场时的平地兜底探针面。
		var ground_shape := WorldBoundaryShape3D.new()
		ground_shape.plane = Plane(Vector3.UP, 0.0)
		var ground_col := CollisionShape3D.new()
		ground_col.name = "GroundPlane"
		ground_col.shape = ground_shape
		ground_col.position = Vector3.ZERO
		_collider.add_child(ground_col)
	if _track == null:
		return
	# 道砟顶面代理：8m 一段的薄盒，远少于逐枕木/逐网格碰撞。
	var box := BoxShape3D.new()
	box.size = Vector3(BALLAST_HALF_WIDTH * 2.0, BALLAST_BOX_H, BALLAST_SEG_LEN + 0.3)
	var n := maxi(int(ceil(_track.length / BALLAST_SEG_LEN)), 1)
	var y_off := BALLAST_TOP_Y - BALLAST_BOX_H * 0.5
	for i in n:
		var s := (float(i) + 0.5) * BALLAST_SEG_LEN
		var fr := _track.sample_transform(s)
		var cs := CollisionShape3D.new()
		cs.name = "Ballast_%03d" % i
		cs.shape = box
		cs.transform = Transform3D(fr.basis, fr.origin + fr.basis.y * y_off)
		_collider.add_child(cs)

func _build_overlay() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		remove_child(_overlay)
		_overlay.queue_free()
	_mask = Image.create(GRID, GRID, false, Image.FORMAT_RGBA8)
	_mask.fill(Color(0, 0, 0, 1))
	_mask_tex = ImageTexture.create_from_image(_mask)
	_mat = ShaderMaterial.new()
	# Draw after both underlying snow coats regardless of camera sorting.
	_mat.render_priority = 1
	var shader_path := "res://src/weather/snow_layer.gdshader"
	if ResourceLoader.exists(shader_path):
		_mat.shader = load(shader_path)
	_mat.set_shader_parameter("snow_mask", _mask_tex)
	_mat.set_shader_parameter("snow_cover", 0.0)
	_mat.set_shader_parameter("center_xz", Vector2.ZERO)
	_mat.set_shader_parameter("half_extent", HALF_EXTENT)
	_mat.set_shader_parameter("wind_dir", _wind_dir)
	if _ground_tex == null:
		_apply_field()
	_push_ground_params()
	_overlay = MeshInstance3D.new()
	_overlay.name = "SnowLayer"
	var plane := PlaneMesh.new()
	plane.size = Vector2(EXTENT, EXTENT)
	# 128m 雪层至少按 0.5m 一格细分，避免厚雪顶点位移被 2m 三角面拉成锐利折痕。
	plane.subdivide_width = SNOW_OVERLAY_SUBDIVISIONS
	plane.subdivide_depth = SNOW_OVERLAY_SUBDIVISIONS
	_overlay.mesh = plane
	_overlay.material_override = _mat
	_overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overlay.position = Vector3(0.0, OVERLAY_Y, 0.0)
	_overlay.visible = false
	add_child(_overlay)

static func world_to_cell(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor(x / CELL_SIZE)), int(floor(z / CELL_SIZE)))

static func cell_center_xz(cx: int, cz: int) -> Vector2:
	return Vector2((float(cx) + 0.5) * CELL_SIZE, (float(cz) + 0.5) * CELL_SIZE)


func update_snow(dt: float, focus_pos: Vector3, snow_cover: float, wind_vec: Vector2 = Vector2(1.0, 0.0), thickness_m: float = 0.13) -> void:
	_snow_cover = clampf(snow_cover, 0.0, 1.0)
	_snow_thickness_m = clampf(thickness_m, 0.02, 0.5)
	var want_active := _snow_cover > 0.015
	if want_active != _active:
		_active = want_active
		if _overlay != null:
			_overlay.visible = _active
	if not _active:
		_queries_last_frame = 0
		_last_update_usec = 0
		return
	_wind_dir = wind_vec.normalized() if wind_vec.length_squared() > 1e-8 else Vector2(1.0, 0.0)
	if _mat != null:
		_mat.set_shader_parameter("snow_cover", _snow_cover)
		_mat.set_shader_parameter("wind_dir", _wind_dir)
		_mat.set_shader_parameter("half_extent", HALF_EXTENT)
		_mat.set_shader_parameter("snow_thickness_m", _snow_thickness_m)
	var cc := world_to_cell(focus_pos.x, focus_pos.z)
	if cc != _window_cell:
		_reset_window(cc)
		_mat.set_shader_parameter("center_xz", Vector2(float(cc.x) * CELL_SIZE, float(cc.y) * CELL_SIZE))
		_overlay.position = Vector3(float(cc.x) * CELL_SIZE, OVERLAY_Y, float(cc.y) * CELL_SIZE)
	var t0 := Time.get_ticks_usec()
	var used := 0
	var half := GRID / 2
	while used < PROBES_PER_FRAME and _pending_cursor < _pending.size():
		var wc: Vector2i = _pending[_pending_cursor]
		_pending_cursor += 1
		var dx := wc.x - cc.x
		var dy := wc.y - cc.y
		if absi(dx) > half or absi(dy) > half:
			continue
		var val := _probe_cell(wc.x, wc.y)
		_cache[wc] = val
		used += 1
		_mask.set_pixel(dx + half, dy + half, Color(val.x, val.y, val.z, 1.0))
		_mask_upload_dirty = true
		_queries_total += 1
		if val.z > 0.5:
			_hits_total += 1
		else:
			_misses_total += 1
	if _cache.size() > MAX_CACHE_CELLS:
		_prune_cache(cc)
	if _mask_upload_dirty and _mask_tex != null:
		_mask_tex.update(_mask)
		_mask_upload_dirty = false
	_queries_last_frame = used
	_last_update_usec = Time.get_ticks_usec() - t0

func _prune_cache(cc: Vector2i) -> void:
	var half := GRID / 2
	var to_remove: Array[Vector2i] = []
	for wc in _cache.keys():
		var dx: int = wc.x - cc.x
		var dy: int = wc.y - cc.y
		if absi(dx) > half * 3 or absi(dy) > half * 3:
			to_remove.append(wc)
	for wc in to_remove:
		_cache.erase(wc)

func _reset_window(cc: Vector2i) -> void:
	_window_cell = cc
	_center = Vector3(float(cc.x) * CELL_SIZE, 0.0, float(cc.y) * CELL_SIZE)
	_pending.clear()
	_pending_cursor = 0
	var half := GRID / 2
	for off in _offsets:
		var wc := cc + off
		if not _cache.has(wc):
			_pending.append(wc)
	# 重建整张遮罩，使旧窗口缓存直接复用。
	for iz in GRID:
		for ix in GRID:
			var wc := Vector2i(cc.x - half + ix, cc.y - half + iz)
			var v: Vector3 = _cache.get(wc, Vector3.ZERO)
			_mask.set_pixel(ix, iz, Color(v.x, v.y, v.z, 1.0))
	_mask_upload_dirty = true

func _probe_cell(cx: int, cz: int) -> Vector3:
	var c := cell_center_xz(cx, cz)
	var space := get_world_3d().direct_space_state
	if space == null:
		return Vector3.ZERO
	var from := Vector3(c.x, PROBE_Y_TOP, c.y)
	var to := Vector3(c.x, PROBE_Y_BOTTOM, c.y)
	var q := PhysicsRayQueryParameters3D.create(from, to, PROBE_LAYER)
	q.collide_with_bodies = true
	q.collide_with_areas = false
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return Vector3.ZERO
	var n: Vector3 = hit.get("normal", Vector3.UP)
	var pos: Vector3 = hit.get("position", Vector3.ZERO)
	var catch_v := clampf((n.y - 0.2) / 0.8, 0.0, 1.0)
	var height_norm := clampf(pos.y / 4.0, 0.0, 1.0)
	return Vector3(catch_v, height_norm, 1.0)

func probe_world(x: float, z: float) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var from := Vector3(x, PROBE_Y_TOP, z)
	var to := Vector3(x, PROBE_Y_BOTTOM, z)
	var q := PhysicsRayQueryParameters3D.create(from, to, PROBE_LAYER)
	q.collide_with_bodies = true
	q.collide_with_areas = false
	var hit := space.intersect_ray(q) if space != null else {}
	if hit.is_empty():
		return {"hit": false, "position": Vector3.ZERO, "normal": Vector3.ZERO, "catch": 0.0}
	var n: Vector3 = hit.get("normal", Vector3.UP)
	var pos: Vector3 = hit.get("position", Vector3.ZERO)
	return {"hit": true, "position": pos, "normal": n, "catch": clampf((n.y - 0.2) / 0.8, 0.0, 1.0)}

func sample_catch(x: float, z: float) -> float:
	var wc := world_to_cell(x, z)
	if _cache.has(wc):
		var v: Vector3 = _cache[wc]
		return v.x
	var d := probe_world(x, z)
	return float(d.get("catch", 0.0))

func mask_coverage() -> float:
	if _mask == null:
		return 0.0
	var total := 0.0
	for iz in GRID:
		for ix in GRID:
			total += _mask.get_pixel(ix, iz).r
	return total / float(GRID * GRID)

func get_stats() -> Dictionary:
	return {
		"active": _active,
		"overlay_visible": _overlay != null and _overlay.visible,
		"queries_last_frame": _queries_last_frame,
		"queries_total": _queries_total,
		"hits_total": _hits_total,
		"misses_total": _misses_total,
		"cache_cells": _cache.size(),
		"pending_cells": maxi(_pending.size() - _pending_cursor, 0),
		"last_update_ms": float(_last_update_usec) / 1000.0,
		"snow_thickness_m": _snow_thickness_m,
		"collider_shapes": _collider.get_child_count() if _collider != null else 0,
	}
