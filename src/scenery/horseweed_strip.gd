extends Node3D
## 只在轨旁有草且未被擦除的肩地小群生长。固定地点、朝向和批次；换月不重新撒点。
const Plant := preload("res://src/scenery/horseweed.gd")
const CELL := 16.0
const NEAR := 7.0
const FAR := 32.0

var _material := Plant.material()
var _meshes := {}
var _cells := {}
var _batches: Array[MultiMeshInstance3D] = []
var _stages := [-1, -1]
var _last_eye := Vector3.INF
var _calendar: WeatherModel.Calendar
var _month := 0
var _clear: Array = []
var _low := false
var _range := FAR
var plant_count := 0

func _init() -> void:
	name = "Horseweed"
	for i in 4:
		var batch := MultiMeshInstance3D.new()
		batch.name = ("Near" if i < 2 else "Far") + str(i % 2)
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		batch.multimesh = MultiMesh.new()
		batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		add_child(batch)
		_batches.append(batch)

func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))

func scatter(field: TerrainField, track: TrackPath, mask: Image, rect: Rect2) -> void:
	_cells.clear()
	plant_count = 0
	_last_eye = Vector3.INF
	if field.surface_type in ["desert", "snowfield", "tundra"] or track == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = field.seed_value + 3717
	var size := Vector2(mask.get_size())
	var s := rng.randf_range(1.0, 5.0)
	while s < track.length:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var center := track.point_at(s, side * rng.randf_range(3.9, 8.4))
		s += rng.randf_range(3.0, 11.0)
		for i in rng.randi_range(3, 8):
			var p := center + Vector3(rng.randfn(0.0, 0.55), 0, rng.randfn(0.0, 0.55))
			var yaw := rng.randf_range(-PI, PI)
			var scale := rng.randf_range(0.78, 1.06)
			var cohort := rng.randi_range(0, 1)
			var xz := Vector2(p.x, p.z)
			if not rect.has_point(xz) or field.distance_to_track(p.x, p.z) < 3.7:
				continue
			var texel := Vector2i((xz - rect.position) / rect.size * size)
			if mask.get_pixelv(texel).r < 0.10 or field.is_cut_face(p.x, p.z):
				continue
			p.y = field.mesh_height_at(p.x, p.z)
			if absf(p.y - center.y - TerrainField.TRACK_OFFSET_Y) > 1.4:
				continue
			var key := _cell(p)
			if not _cells.has(key): _cells[key] = [[], []]
			_cells[key][cohort].append(Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * scale), p))
			plant_count += 1

func set_clear(areas: Array) -> void:
	_clear = areas
	_last_eye = Vector3.INF

func _excluded(p: Vector3) -> bool:
	for area in _clear:
		var delta := Vector2(p.x - float(area.x), p.z - float(area.z))
		if delta.length_squared() < float(area.r) * float(area.r):
			return true
	return false

func set_quality(active: bool, low: bool, radius: float) -> void:
	var next_range := minf(radius, FAR)
	if active == visible and low == _low and is_equal_approx(_range, next_range):
		return
	visible = active
	set_process(active)
	_low = low
	_range = next_range
	_last_eye = Vector3.INF

func set_wind(direction: Vector2, strength: float) -> void:
	_material.set_shader_parameter("breeze", direction * strength)

func set_weather(wetness: float, frost: float) -> void:
	_material.set_shader_parameter("wetness", wetness)
	_material.set_shader_parameter("frost", frost)

func set_calendar(month: int, calendar: WeatherModel.Calendar) -> void:
	if month == _month and calendar == _calendar:
		return
	_month = month
	_calendar = calendar
	for i in 2:
		var stage := Plant.stage_for(calendar.local_month(month), calendar.region, i)
		if _stages[i] != stage:
			_stages[i] = stage
			_last_eye = Vector3.INF

func _process(_delta: float) -> void:
	if _calendar == null: return
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		stream(cam.global_position)

func stream(eye: Vector3) -> void:
	if _last_eye.distance_squared_to(eye) < 0.36:
		return
	_last_eye = eye
	var groups := [[], [], [], []]
	var tile := _cell(eye)
	var radius := ceili(_range / CELL)
	for x in range(tile.x - radius, tile.x + radius + 1):
		for z in range(tile.y - radius, tile.y + radius + 1):
			var key := Vector2i(x, z)
			if not _cells.has(key): continue
			for cohort in 2:
				if _stages[cohort] <= Plant.Stage.DORMANT: continue
				for xf: Transform3D in _cells[key][cohort]:
					var d := eye.distance_squared_to(xf.origin)
					if d > _range * _range or _excluded(xf.origin): continue
					var lod := 0 if not _low and d < NEAR * NEAR else 2
					groups[cohort + lod].append(xf)
	for i in 4:
		var mm := _batches[i].multimesh
		var count: int = groups[i].size()
		if count > 0:
			var stage: int = _stages[i % 2]
			var key := Vector2i(stage, i)
			if not _meshes.has(key):
				_meshes[key] = Plant.new().build(stage, i % 2, i >= 2, _material)
			if mm.mesh != _meshes[key]:
				mm.mesh = _meshes[key]
			if mm.instance_count < count:
				mm.instance_count = maxi(8, count * 2)
			for j in count:
				mm.set_instance_transform(j, groups[i][j])
		mm.visible_instance_count = count
