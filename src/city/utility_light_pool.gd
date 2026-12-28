class_name UtilityLightPool
extends Node3D
## 2000s–2010s 路灯夜间照明池：把大量发光灯头收敛为少量无阴影 OmniLight3D，
## 仅点亮离镜头最近的一批，避免每盏灯一个实时光源拖垮帧率。

const DEFAULT_POOL_SIZE := 10
const MIN_DARKNESS := 0.03
const REPOSITION_DISTANCE := 5.0

var pool_size := DEFAULT_POOL_SIZE
var _lights: Array = []
var _omnis: Array[OmniLight3D] = []
var _last_cam_pos := Vector3(1e9, 1e9, 1e9)
var _last_darkness := -1.0
var _forced := true

func _ready() -> void:
	_ensure_omnis()

func set_lights(lights: Array) -> void:
	_lights = lights.duplicate()
	_forced = true

func clear_lights() -> void:
	_lights.clear()
	_forced = true
	for l in _omnis:
		l.visible = false

func _ensure_omnis() -> void:
	while _omnis.size() < pool_size:
		var l := OmniLight3D.new()
		l.add_to_group("rain_lights")
		l.name = "UtilityOmni_%02d" % _omnis.size()
		l.shadow_enabled = false
		l.omni_attenuation = 0.82
		l.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID
		l.light_specular = 0.42
		l.light_volumetric_fog_energy = 0.45
		l.visible = false
		add_child(l)
		_omnis.append(l)
	if _omnis.size() > pool_size:
		for i in range(pool_size, _omnis.size()):
			_omnis[i].queue_free()
		_omnis.resize(pool_size)

func update_pool(darkness: float, cam_pos: Vector3, active_radius: float = 170.0) -> void:
	_ensure_omnis()
	var d := clampf(darkness, 0.0, 1.0)
	if d < MIN_DARKNESS or _lights.is_empty():
		if _last_darkness >= MIN_DARKNESS or _forced:
			for l in _omnis:
				l.visible = false
			_last_darkness = d
			_last_cam_pos = cam_pos
			_forced = false
		return
	if not _forced and absf(d - _last_darkness) < 0.02 and cam_pos.distance_squared_to(_last_cam_pos) < REPOSITION_DISTANCE * REPOSITION_DISTANCE:
		return
	_last_darkness = d
	_last_cam_pos = cam_pos
	_forced = false
	var r2 := active_radius * active_radius
	var cand: Array = []
	for i in _lights.size():
		var l: Dictionary = _lights[i] as Dictionary
		var p: Vector3 = l.get("pos", Vector3.ZERO) as Vector3
		var dist2 := p.distance_squared_to(cam_pos)
		if dist2 <= r2:
			# 靠近镜头的灯优先；玉兰/钠灯给轻微权重，避免灯笼的红光抢满灯池。
			var priority := float(l.get("priority", 1.0))
			cand.append([dist2 / maxf(priority, 0.1), i])
	if cand.is_empty():
		for l in _omnis:
			l.visible = false
		return
	cand.sort_custom(func(a, b): return float((a as Array)[0]) < float((b as Array)[0]))
	var used := mini(pool_size, cand.size())
	for k in pool_size:
		var l := _omnis[k]
		if k >= used:
			l.visible = false
			continue
		var src: Dictionary = _lights[int((cand[k] as Array)[1])] as Dictionary
		var p: Vector3 = src.get("pos", Vector3.ZERO) as Vector3
		l.global_position = p + Vector3(0.0, -0.08, 0.0)
		l.light_color = src.get("color", Color(1.0, 0.6, 0.3)) as Color
		l.omni_range = float(src.get("range", 17.0))
		l.light_energy = float(src.get("energy", 1.5)) * d * 2.6
		l.visible = true

func visible_light_count() -> int:
	var n := 0
	for l in _omnis:
		if l.visible:
			n += 1
	return n
