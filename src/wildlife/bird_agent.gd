class_name BirdAgent
extends Node3D
## 单只飞鸟：本地随机状态机 + 低多边形骨骼式节点动画。
## 动作不是固定时间轴：每只鸟有自己的 RNG，按物种权重随机选下一状态，
## 再随机生成目标点、高度、时长、翼频倍率、速度倍率与转向，因此每次运行和每只个体都不同。

signal action_changed(agent: BirdAgent, old_state: int, new_state: int)

enum State { CRUISE, GLIDE, BURST, CLIMB, SWOOP, HOVER, PERCH, CALL }

const STATE_KEYS := ["cruise", "glide", "burst", "climb", "swoop", "hover", "perch", "call"]
const STATE_LABELS := {
	State.CRUISE: "巡游", State.GLIDE: "展翅滑翔", State.BURST: "振翅加速", State.CLIMB: "乘风爬升",
	State.SWOOP: "俯冲掠行", State.HOVER: "悬停吸蜜", State.PERCH: "停歇跳跃", State.CALL: "引颈鸣叫",
}
const DURATIONS := {
	State.CRUISE: Vector2(2.4, 5.0), State.GLIDE: Vector2(2.8, 5.6), State.BURST: Vector2(1.1, 2.3),
	State.CLIMB: Vector2(1.8, 3.4), State.SWOOP: Vector2(1.25, 2.5), State.HOVER: Vector2(1.3, 3.0),
	State.PERCH: Vector2(3.2, 6.2), State.CALL: Vector2(1.3, 2.4),
}

var species: Dictionary = {}
var species_id := ""
var region: Dictionary = {}
var region_id := ""
var bird_id := 0
var world = null
var rng := RandomNumberGenerator.new()

var center := Vector3.ZERO
var axis_u := Vector3.RIGHT
var axis_v := Vector3.BACK
var u_half := 20.0
var v_half := 30.0
var alt_min := 5.0
var alt_max := 16.0
var perches: Array = []
var arena_scale := 1.0

# 轨道曲线坐标（主世界）：u 为相对巡飞带中心的横向偏移，v 为沿轨道里程偏移。
# 每个区域的巡飞带整体偏在轨道一侧，最近边缘离轨道中心线 10m 以上。
var _curvilinear := false
var _track = null
var _center_s := 0.0
var _base_lateral := 0.0
# 当前季节（0春/1夏/2秋/3冬）与时刻，用于季节活动和晨昏/午间行为权重。
var _season := 1
var _hour := 10.0

var state: int = State.CRUISE
var state_elapsed := 0.0
var state_duration := 3.0
var state_label := "巡游"
var state_changes := 0
var _weights: Dictionary = {}
var _can_perch := false
var _base_speed := 8.0
var _flap_freq := 2.5
var _max_bank := 0.5

var _u := 0.0
var _v := 0.0
var _alt := 8.0
var _tgt_u := 0.0
var _tgt_v := 0.0
var _tgt_alt := 8.0
var _vel := Vector3.ZERO
var _basis := Basis.IDENTITY
var _bank := 0.0
var _turn_smooth := 0.0
var _perched := false
var _perch_anchor: Dictionary = {}
var _was_perched := false
var _taking_off := 0.0

var _speed_mult := 1.0
var _freq_mult := 1.0
var _flap_target := 0.6
var _flap_amp := 0.6
var _glide_fold := 0.0
var _fold_blend := 0.0
var _leg_trail := 1.15
var _phase := 0.0
var _tail_lift := 0.02
var _state_pitch := 0.0
var _neck_extra := 0.0
var _call_wave := 0.0
var _hover_bob := 0.0

var _hop_timer := 0.0
var _hop_t := 0.0
var _hop_dur := 0.34
var _hop_height := 0.0
var _peck_timer := 0.0
var _peck_phase := 0.0
var _perch_yaw := 0.0
var _perch_look_t := 0.0

var _model: Node3D
var _wing_l: Node3D
var _wing_r: Node3D
var _outer_l: Node3D
var _outer_r: Node3D
var _tail: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _neck: Node3D
var _head: Node3D
var _model_scale := 1.0
var _body_half_h := 0.1
var _leg_len := 0.1
var _perch_center_offset := 0.15
var _collision_radius := 0.5
var avoid := Vector3.ZERO
# 候鸟秋季编队（雁阵）：leader 为 0 时是普通个体；跟队者按 _flock_arm/_flock_back 的队位飞行。
var flock_id := 0
var _flock_leader: BirdAgent = null
var _is_flock_leader := false
var _flock_style: Dictionary = {}
var _flock_arm := 0.0
var _flock_back := 0.0

func setup(p_species: Dictionary, p_region: Dictionary, p_arena: Dictionary, p_world, p_seed: int, p_bird_id: int = 0, p_scale_mul: float = 1.0, p_prototype: Node3D = null) -> void:
	species = p_species
	species_id = String(species.get("id", ""))
	region = p_region
	region_id = String(region.get("id", ""))
	world = p_world
	bird_id = p_bird_id
	name = "Bird_%s_%02d" % [species_id, bird_id]
	rng = RandomNumberGenerator.new()
	rng.seed = int(abs(p_seed)) % 2147483647 + 1
	center = p_arena.get("center", Vector3.ZERO)
	axis_u = (p_arena.get("axis_u", Vector3.RIGHT) as Vector3).normalized()
	axis_v = (p_arena.get("axis_v", Vector3.BACK) as Vector3).normalized()
	u_half = float(p_arena.get("u_half", 20.0))
	v_half = float(p_arena.get("v_half", 30.0))
	alt_min = float(p_arena.get("alt_min", 5.0))
	alt_max = float(p_arena.get("alt_max", 16.0))
	perches = p_arena.get("perches", [])
	arena_scale = float(p_arena.get("scale", 1.0))
	_curvilinear = bool(p_arena.get("curvilinear", false))
	_center_s = float(p_arena.get("center_s", 0.0))
	_base_lateral = float(p_arena.get("base_lateral", 0.0))
	_track = null
	if _curvilinear and p_world != null:
		var tr = p_world.get("track")
		if tr is TrackPath:
			_track = tr
		else:
			_curvilinear = false
	_season = clampi(int(p_arena.get("season", _season)), 0, 3)
	_hour = fposmod(float(p_arena.get("hour", _hour)), 24.0)
	_weights = species.get("behavior", {})
	_can_perch = bool(species.get("perch", false)) and not perches.is_empty()
	_base_speed = float(species.get("speed", 8.0))
	_flap_freq = float(species.get("flap_freq", 2.5))
	_max_bank = float(species.get("max_bank", 0.5))
	var proto := p_prototype if p_prototype != null else BirdModelFactory.build_prototype(species_id)
	_model = BirdModelFactory.spawn_instance(species_id, proto)
	_model_scale = float(species.get("scale_world", 1.0)) * p_scale_mul * arena_scale
	_model.scale = Vector3.ONE * _model_scale
	add_child(_model)
	_cache_model_nodes()
	var m: Dictionary = species.get("model", {})
	var body: Vector3 = m.get("body", Vector3(0.1, 0.1, 0.2))
	_body_half_h = body.y
	_leg_len = float(m.get("leg_len", 0.1))
	_perch_center_offset = (_body_half_h * 0.72 + _leg_len + float(m.get("leg_r", 0.01)) * 0.8) * _model_scale
	_collision_radius = clampf(maxf(body.x, body.z) * _model_scale * 1.9, 0.45, 2.8)
	# 初始位置与状态
	var init_r := sqrt(rng.randf()) * 0.58
	var init_a := rng.randf() * TAU
	_u = cos(init_a) * init_r * u_half
	_v = sin(init_a) * init_r * v_half
	_alt = rng.randf_range(lerpf(alt_min, alt_max, 0.20), lerpf(alt_min, alt_max, 0.78))
	_phase = rng.randf() * TAU
	_perch_look_t = rng.randf() * TAU
	_basis = Basis.looking_at(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), Vector3.UP)
	position = local_to_world(_u, _v, _alt)
	basis = _basis
	_pick_initial_state()
	_apply_pose()

func _cache_model_nodes() -> void:
	_wing_l = _model.get_node_or_null("WingL") as Node3D
	_wing_r = _model.get_node_or_null("WingR") as Node3D
	_outer_l = _model.get_node_or_null("WingL/OuterL") as Node3D
	_outer_r = _model.get_node_or_null("WingR/OuterR") as Node3D
	_tail = _model.get_node_or_null("Tail") as Node3D
	_leg_l = _model.get_node_or_null("LegL") as Node3D
	_leg_r = _model.get_node_or_null("LegR") as Node3D
	_neck = _model.get_node_or_null("Neck") as Node3D
	_head = _model.get_node_or_null("Neck/Head") as Node3D

func _pick_initial_state() -> void:
	var st := _pick_weighted([State.PERCH])
	if st == State.GLIDE and not _weights.has("glide"):
		st = State.CRUISE
	_set_state(st, true, -1.0, false)
	state_elapsed = rng.randf_range(0.0, state_duration * 0.30)

func ground_height(x: float, z: float) -> float:
	if world != null and world.has_method("ground_height"):
		return float(world.ground_height(x, z))
	return center.y

func set_environment(p_season: int, p_hour: float) -> void:
	_season = clampi(p_season, 0, 3)
	_hour = fposmod(p_hour, 24.0)

func local_to_world(u: float, v: float, alt: float) -> Vector3:
	var p: Vector3
	if _curvilinear and _track != null:
		var fr: Transform3D = _track.sample_transform(fposmod(_center_s + v, _track.length))
		var lat_axis := Vector3(fr.basis.x.x, 0.0, fr.basis.x.z)
		if lat_axis.length_squared() < 1e-6:
			lat_axis = axis_u
		lat_axis = lat_axis.normalized()
		p = fr.origin + lat_axis * (_base_lateral + u)
	else:
		p = center + axis_u * u + axis_v * v
	p.y = ground_height(p.x, p.z) + alt
	return p

## 当前 (u,v) 处的轨道局部横向/沿轨单位轴；曲线模式下随轨道弯曲。
func _local_axes_at(v: float) -> Array:
	if _curvilinear and _track != null:
		var fr: Transform3D = _track.sample_transform(fposmod(_center_s + v, _track.length))
		var au := Vector3(fr.basis.x.x, 0.0, fr.basis.x.z)
		var av := Vector3(-fr.basis.z.x, 0.0, -fr.basis.z.z)
		if au.length_squared() < 1e-6:
			au = axis_u
		if av.length_squared() < 1e-6:
			av = axis_v
		return [au.normalized(), av.normalized()]
	return [axis_u, axis_v]

func world_to_local(p: Vector3) -> Vector3:
	var rel := Vector3(p.x - center.x, 0.0, p.z - center.z)
	return Vector3(rel.dot(axis_u), rel.dot(axis_v), p.y - ground_height(p.x, p.z))

func _fwd() -> Vector3:
	var f := -_basis.z
	f.y = 0.0
	if f.length_squared() < 1e-6:
		return Vector3.FORWARD
	return f.normalized()

## 基础行为权重 × 季节活动系数 × 晨昏/午间系数。每次切换动作时按当时季节和时刻实时计算。
func _effective_weight(key: String) -> float:
	var w := float(_weights.get(key, 0.0))
	if w <= 0.0:
		return 0.0
	return w * BirdCatalog.season_behavior_multiplier(species, _season, key) * BirdCatalog.time_activity_multiplier(_season, _hour, key)

func _pick_weighted(exclude: Array = []) -> int:
	var total := 0.0
	for i in STATE_KEYS.size():
		if i in exclude:
			continue
		var w := _effective_weight(STATE_KEYS[i])
		if i == State.PERCH and not _can_perch:
			w = 0.0
		if w > 0.0:
			total += w
	if total <= 0.0:
		return State.CRUISE
	var r := rng.randf() * total
	var acc := 0.0
	for i in STATE_KEYS.size():
		if i in exclude:
			continue
		var w2 := _effective_weight(STATE_KEYS[i])
		if i == State.PERCH and not _can_perch:
			w2 = 0.0
		if w2 <= 0.0:
			continue
		acc += w2
		if r <= acc:
			return i
	return State.CRUISE

func _pick_duration(s: int, override: float = -1.0) -> float:
	if override > 0.0:
		return override
	var band: Vector2 = DURATIONS.get(s, Vector2(2.0, 4.0))
	# 三角形分布让时长有随机性又不过分离谱
	var d := rng.randf_range(band.x, band.y) * 0.65 + rng.randf_range(band.x, band.y) * 0.35
	if _is_flock_leader:
		d *= 1.9
	return clampf(d, band.x, band.y * (1.9 if _is_flock_leader else 1.0))

func _choose_random_target(radius_frac: float = 0.82) -> Vector2:
	var best := Vector2.ZERO
	for attempt in 2:
		var rr := sqrt(rng.randf()) * radius_frac
		var aa := rng.randf() * TAU
		best = Vector2(cos(aa) * rr * u_half, sin(aa) * rr * v_half)
		if Vector2(best.x - _u, best.y - _v).length() > maxf(1.2, minf(u_half, v_half) * 0.25):
			break
	return best

func _normal_target_alt(bias: float = 0.0) -> float:
	var lo := lerpf(alt_min, alt_max, 0.08)
	var hi := lerpf(alt_min, alt_max, 0.96)
	return clampf(rng.randf_range(lo, hi) + bias, lo, hi)

func _set_state(new_state: int, forced: bool = false, duration_override: float = -1.0, announce: bool = true) -> void:
	var old := state
	state = new_state
	state_elapsed = 0.0
	state_duration = _pick_duration(new_state, duration_override)
	state_label = String(STATE_LABELS.get(new_state, "巡游"))
	_speed_mult = 1.0
	_freq_mult = rng.randf_range(0.94, 1.08)
	_flap_target = 0.65
	_glide_fold = 0.0
	_tail_lift = 0.03
	_state_pitch = 0.0
	_neck_extra = 0.0
	match new_state:
		State.CRUISE:
			var tu := _choose_random_target(0.84)
			_tgt_u = tu.x
			_tgt_v = tu.y
			_tgt_alt = _normal_target_alt()
			_speed_mult = rng.randf_range(0.86, 1.14)
			_freq_mult = rng.randf_range(0.92, 1.08)
			_flap_target = rng.randf_range(0.52, 0.72)
			_tail_lift = 0.02
		State.GLIDE:
			var tg := _choose_random_target(0.90)
			_tgt_u = tg.x
			_tgt_v = tg.y
			_tgt_alt = clampf(_normal_target_alt(rng.randf_range(-2.0, 0.5)), alt_min, alt_max)
			_speed_mult = rng.randf_range(1.14, 1.36)
			_freq_mult = rng.randf_range(0.32, 0.46)
			_flap_target = rng.randf_range(0.035, 0.085)
			_glide_fold = rng.randf_range(0.08, 0.16)
			_tail_lift = 0.065
			_state_pitch = -0.015
		State.BURST:
			var tb := _choose_random_target(0.94)
			_tgt_u = tb.x
			_tgt_v = tb.y
			_tgt_alt = _normal_target_alt(rng.randf_range(-1.0, 2.0))
			_speed_mult = rng.randf_range(1.52, 1.88)
			_freq_mult = rng.randf_range(1.15, 1.34)
			_flap_target = rng.randf_range(0.86, 1.0)
			_tail_lift = 0.0
			_state_pitch = 0.045
		State.CLIMB:
			_tgt_u = clampf(_u + rng.randf_range(-0.35, 0.35) * u_half, -u_half * 0.9, u_half * 0.9)
			_tgt_v = clampf(_v + rng.randf_range(-0.30, 0.30) * v_half, -v_half * 0.9, v_half * 0.9)
			_tgt_alt = clampf(_alt + rng.randf_range(3.2, 7.0) * arena_scale, alt_min, alt_max + 2.5 * arena_scale)
			_speed_mult = rng.randf_range(0.80, 1.02)
			_freq_mult = rng.randf_range(1.02, 1.18)
			_flap_target = rng.randf_range(0.82, 0.96)
			_tail_lift = -0.02
			_state_pitch = 0.075
		State.SWOOP:
			var ts := _choose_random_target(0.88)
			_tgt_u = ts.x
			_tgt_v = ts.y
			var low := clampf((0.65 + rng.randf() * 0.9) * maxf(0.75, arena_scale), 0.65, alt_max * 0.55)
			_tgt_alt = rng.randf_range(low, low + 0.8 * arena_scale)
			_speed_mult = rng.randf_range(1.52, 1.86)
			_freq_mult = rng.randf_range(0.52, 0.70)
			_flap_amp = 0.72
			_flap_target = rng.randf_range(0.10, 0.20)
			_glide_fold = 0.12
			_tail_lift = 0.12
			_state_pitch = -0.035
		State.HOVER:
			_tgt_u = clampf(_u + rng.randf_range(-0.9, 0.9) * arena_scale, -u_half * 0.88, u_half * 0.88)
			_tgt_v = clampf(_v + rng.randf_range(-0.9, 0.9) * arena_scale, -v_half * 0.88, v_half * 0.88)
			var hlo := clampf(maxf(1.0, alt_min * 0.55), 0.9, alt_max)
			var hhi := clampf(hlo + 1.8 * arena_scale, hlo + 0.3, alt_max)
			_tgt_alt = rng.randf_range(hlo, hhi)
			_speed_mult = rng.randf_range(0.26, 0.42)
			_freq_mult = rng.randf_range(1.70, 2.04)
			_flap_target = rng.randf_range(0.66, 0.80)
			_tail_lift = 0.10
			_state_pitch = 0.16
		State.PERCH:
			if not _can_perch:
				new_state = State.CRUISE
				state = State.CRUISE
				state_label = String(STATE_LABELS[state])
				_state_fallback_cruise()
			else:
				var anchor: Dictionary = perches[rng.randi() % perches.size()]
				for _try in 3:
					if Vector2(float(anchor.get("u", 0.0)) - _u, float(anchor.get("v", 0.0)) - _v).length() > 2.5:
						break
					anchor = perches[rng.randi() % perches.size()]
				_perch_anchor = anchor
				_tgt_u = float(anchor.get("u", 0.0))
				_tgt_v = float(anchor.get("v", 0.0))
				_tgt_alt = float(anchor.get("alt", 2.2)) + _perch_center_offset
				_speed_mult = rng.randf_range(0.84, 1.0)
				_freq_mult = rng.randf_range(0.96, 1.10)
				_flap_target = rng.randf_range(0.58, 0.74)
				_tail_lift = 0.04
		State.CALL:
			var tc := _choose_random_target(0.75)
			_tgt_u = tc.x
			_tgt_v = tc.y
			_tgt_alt = _normal_target_alt(rng.randf_range(0.3, 2.2))
			_speed_mult = rng.randf_range(0.62, 0.82)
			_freq_mult = rng.randf_range(0.78, 0.92)
			_flap_target = rng.randf_range(0.28, 0.42)
			_tail_lift = 0.09
			_state_pitch = 0.045
			_neck_extra = rng.randf_range(0.16, 0.30)
	if new_state != state:
		new_state = state
	if _is_flock_leader and new_state != State.PERCH:
		_apply_flock_leader_target()
	state_changes += 1
	if announce and old != new_state and old >= 0:
		action_changed.emit(self, old, new_state)

func _state_fallback_cruise() -> void:
	var tu := _choose_random_target(0.84)
	_tgt_u = tu.x
	_tgt_v = tu.y
	_tgt_alt = _normal_target_alt()
	_speed_mult = rng.randf_range(0.86, 1.14)
	_flap_target = rng.randf_range(0.52, 0.72)
	_glide_fold = 0.0
	_state_pitch = 0.0
	_neck_extra = 0.0
	_tail_lift = 0.02

## 给图鉴面板的“随机触发”按钮 / 自动化测试使用：强制换一个与当前不同的飞行动作。
func force_random_action(duration_override: float = -1.0) -> String:
	if _perched:
		_perched = false
		_taking_off = 0.25
	var candidates: Array = [State.CRUISE, State.GLIDE, State.BURST, State.CLIMB]
	for extra in [State.SWOOP, State.CALL, State.HOVER]:
		if _effective_weight(STATE_KEYS[extra]) > 0.0:
			candidates.append(extra)
	var pool: Array = []
	for st in candidates:
		if st != state:
			pool.append(st)
	if pool.is_empty():
		pool = candidates
	var chosen: int = pool[rng.randi() % pool.size()]
	_set_state(chosen, true, duration_override, true)
	return state_label

## 编队领队：改成长距离巡航/滑翔，负责挑队形前方的航路。
func make_flock_leader(p_flock_id: int, p_style: Dictionary) -> void:
	flock_id = p_flock_id
	_is_flock_leader = true
	_flock_style = p_style
	_perched = false
	_was_perched = false
	_can_perch = false
	# 领队从带子中部起飞，保证整个“人”字能落在飞行带里。
	_u = clampf(_u, -u_half * 0.45, u_half * 0.45)
	position = local_to_world(_u, _v, _alt)
	basis = _basis
	_set_state(State.CRUISE, true, -1.0, false)

## 加入雁阵：左右交替排在领队后方，队形随领队航向转动。
func join_flock(p_leader: BirdAgent, p_flock_id: int, p_arm: float, p_back: float) -> void:
	flock_id = p_flock_id
	_flock_leader = p_leader
	_flock_arm = p_arm
	_flock_back = p_back
	_can_perch = false
	_perched = false
	_was_perched = false
	_taking_off = 0.0
	if state == State.PERCH:
		_set_state(State.CRUISE, true, -1.0, false)
	# 出生即入队：直接摆到队位上，避免整队先花几十秒互相追赶。
	var axes: Array = p_leader._local_axes_at(p_leader._v)
	var fw: Vector3 = p_leader._fwd()
	var fu: float = fw.dot(axes[0])
	var fv: float = fw.dot(axes[1])
	var flen: float = sqrt(fu * fu + fv * fv)
	if flen < 1e-4:
		fu = 0.0
		fv = 1.0
		flen = 1.0
	fu /= flen
	fv /= flen
	_u = clampf(p_leader._u + (-fv) * p_arm - fu * p_back, -u_half * 0.96, u_half * 0.96)
	_v = clampf(p_leader._v + fu * p_arm - fv * p_back, -v_half * 0.96, v_half * 0.96)
	_alt = p_leader._alt
	_vel = p_leader._vel
	_basis = p_leader._basis
	position = local_to_world(_u, _v, _alt)
	basis = _basis

## 跟队每帧：镜像领队的动作与翼频，并把队位换算成世界坐标里的刚性槽位。
func _update_flock_targets() -> void:
	var L := _flock_leader
	if L == null or not is_instance_valid(L) or L == self:
		_flock_leader = null
		flock_id = 0
		return
	if L.state != state and L.state != State.PERCH:
		_set_state(L.state, true, -1.0, false)
		state_elapsed = L.state_elapsed * 0.65
	_phase = L._phase
	_freq_mult = L._freq_mult
	_flap_target = L._flap_target
	var fwd: Vector3 = L._fwd()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	# 前馈一点领队速度，抵消跟随转向的滞后，队形不会被拉长。
	var want: Vector3 = L.position + L._vel * (0.18 + 0.055 * _flock_back) + right * _flock_arm - fwd * _flock_back
	var axes := _local_axes_at(_v)
	var delta := want - position
	_tgt_u = clampf(_u + delta.dot(axes[0]), -u_half * 0.96, u_half * 0.96)
	_tgt_v = clampf(_v + delta.dot(axes[1]), -v_half * 0.96, v_half * 0.96)
	_tgt_alt = clampf(want.y - ground_height(want.x, want.z), maxf(0.6, alt_min * 0.4), alt_max + 6.0 * arena_scale)
	_speed_mult = clampf(L._vel.length() / maxf(_base_speed, 0.1), 0.55, 1.85)

## 领队的航路：沿飞行带做一次长距离对角线巡航，到带子一端再折返，整队跟着走。
func _apply_flock_leader_target() -> void:
	var lead := float(_flock_style.get("lead_m", 70.0))
	var toward := -signf(_v) if absf(_v) > 1.0 else 1.0
	_tgt_v = clampf(_v + toward * lead * rng.randf_range(0.55, 0.95), -v_half * 0.86, v_half * 0.86)
	if absf(_tgt_v - _v) < lead * 0.35:
		_tgt_v = clampf(_v - toward * lead * rng.randf_range(0.55, 0.95), -v_half * 0.86, v_half * 0.86)
	_tgt_u = clampf(rng.randf_range(-0.30, 0.30) * u_half, -u_half * 0.62, u_half * 0.62)
	_tgt_alt = clampf(_alt + rng.randf_range(-0.8, 1.2), alt_min, alt_max * 0.92)

## 景物重新生成后把栖枝锚点换成新树；正飞向旧栖枝或停在旧树上的个体改为重新巡游。
func rebind_perches(p_perches: Array) -> void:
	perches = p_perches
	_can_perch = bool(species.get("perch", false)) and not perches.is_empty()
	if state == State.PERCH:
		if _perched:
			_perched = false
			_was_perched = false
			_taking_off = 0.22
			_vel = _fwd() * _base_speed * 0.75 + Vector3.UP * (0.75 * arena_scale + 0.2)
		_set_state(State.CRUISE, true, -1.0, true)

func tick(dt: float) -> void:
	if not visible:
		return
	_update_motion(dt)
	_update_animation(dt)

func _update_motion(dt: float) -> void:
	if _flock_leader != null and is_instance_valid(_flock_leader):
		_update_flock_targets()
	state_elapsed += dt
	if _perched:
		if state_elapsed >= state_duration:
			_perched = false
			_was_perched = false
			_taking_off = 0.22
			_vel = _fwd() * _base_speed * 0.75 + Vector3.UP * (0.75 * arena_scale + 0.2)
			_set_state(_pick_weighted([State.PERCH]), true, -1.0, true)
		return
	var target := local_to_world(_tgt_u, _tgt_v, _tgt_alt)
	var pos := position
	var to := target - pos
	var dist := to.length()
	var desired_dir := to / dist if dist > 0.03 else -_basis.z
	var speed := _base_speed * _speed_mult
	if state == State.HOVER and dist < 0.30 * arena_scale:
		speed *= 0.22
	var steer := 3.2
	if state == State.GLIDE:
		steer = 1.9
	elif state == State.BURST or state == State.SWOOP:
		steer = 2.9
	elif state == State.HOVER:
		steer = 5.0
	elif state == State.PERCH:
		steer = 3.5
	var alpha := 1.0 - exp(-steer * dt)
	_vel = _vel.lerp(desired_dir * speed, alpha)
	# 邻鸟避让（由 BirdSystem 汇总后写入 avoid）
	if avoid.length_squared() > 1e-6:
		_vel += avoid * dt
	var vmax := _base_speed * 2.15
	if _vel.length() > vmax:
		_vel = _vel.normalized() * vmax
	var np := pos + _vel * dt
	var move := np - pos
	var axes := _local_axes_at(_v)
	var nu := _u + move.dot(axes[0])
	var nv := _v + move.dot(axes[1])
	var e := sqrt((nu / maxf(u_half, 0.01)) * (nu / maxf(u_half, 0.01)) + (nv / maxf(v_half, 0.01)) * (nv / maxf(v_half, 0.01)))
	if e > 0.985:
		var k := 0.985 / e
		nu *= k
		nv *= k
		# 撞到巡飞边界时，把目标拉回内侧，让下一拍自然转向
		if state == State.PERCH:
			_tgt_u = clampf(_tgt_u, -u_half * 0.92, u_half * 0.92)
			_tgt_v = clampf(_tgt_v, -v_half * 0.92, v_half * 0.92)
		else:
			var edge := Vector2(nu, nv) / Vector2(maxf(u_half, 0.01), maxf(v_half, 0.01))
			_tgt_u = -edge.x * u_half * rng.randf_range(0.35, 0.82)
			_tgt_v = -edge.y * v_half * rng.randf_range(0.35, 0.82)
			_tgt_alt = _normal_target_alt(0.5)
	_u = nu
	_v = nv
	var floor_p := local_to_world(_u, _v, 0.0)
	var min_alt := clampf(0.55 * arena_scale, 0.45, 1.5)
	_alt = clampf(np.y - floor_p.y, min_alt, alt_max + 9.0 * arena_scale)
	# 航向与侧倾
	var horiz_vel := Vector3(_vel.x, 0.0, _vel.z)
	var fwd := horiz_vel.normalized() if horiz_vel.length_squared() > 0.04 else _fwd()
	var turn := _fwd().cross(fwd).y
	_turn_smooth = lerpf(_turn_smooth, turn, 1.0 - exp(-5.0 * dt))
	var bank_target := clampf(-_turn_smooth * 2.65, -_max_bank, _max_bank)
	if state == State.HOVER:
		bank_target *= 0.35
	_bank = lerpf(_bank, bank_target, 1.0 - exp(-5.5 * dt))
	var full_fwd := _vel.normalized() if _vel.length_squared() > 0.16 else fwd
	if full_fwd.length_squared() < 0.5:
		full_fwd = fwd
	var desired_basis := Basis.looking_at(full_fwd, Vector3.UP)
	desired_basis = desired_basis.rotated(full_fwd, _bank)
	_basis = _basis.slerp(desired_basis.orthonormalized(), 1.0 - exp(-6.5 * dt))
	position = local_to_world(_u, _v, _alt)
	basis = _basis
	# 到达或超时 → 下一段随机动作
	if state == State.PERCH:
		if position.distance_to(target) < maxf(0.32, 0.20 * _model_scale):
			_enter_perch()
			return
	elif state == State.HOVER:
		if position.distance_to(target) < 0.24 * arena_scale:
			_vel *= 0.55
	else:
		if position.distance_to(target) < maxf(0.65, 1.1 * arena_scale):
			if _flock_leader != null and is_instance_valid(_flock_leader):
				_vel *= 0.92
			else:
				_set_state(_pick_weighted([state]), false, -1.0, true)
			return
	if state == State.PERCH and state_elapsed > 9.0 * maxf(1.0, arena_scale):
		# 长时间没能落到栖枝：改为正常巡游，不强行瞬移
		_set_state(_pick_weighted([State.PERCH]), true, -1.0, true)
	elif state != State.PERCH and state_elapsed >= state_duration:
		if _flock_leader != null and is_instance_valid(_flock_leader):
			state_elapsed = 0.0
		elif state == State.HOVER:
			_set_state(_pick_weighted([State.HOVER]), true, -1.0, true)
		else:
			_set_state(_pick_weighted([state]), true, -1.0, true)

func _enter_perch() -> void:
	_perched = true
	_was_perched = true
	_vel = Vector3.ZERO
	_u = float(_perch_anchor.get("u", _tgt_u))
	_v = float(_perch_anchor.get("v", _tgt_v))
	_alt = float(_perch_anchor.get("alt", 2.2)) + _perch_center_offset
	state = State.PERCH
	state_elapsed = 0.0
	state_duration = _pick_duration(State.PERCH)
	state_label = String(STATE_LABELS[State.PERCH])
	_perch_yaw = rng.randf() * TAU
	_basis = Basis(Vector3.UP, _perch_yaw)
	_bank = 0.0
	_turn_smooth = 0.0
	position = local_to_world(_u, _v, _alt)
	basis = _basis
	_hop_timer = rng.randf_range(0.35, 1.1)
	_hop_t = 0.0
	_hop_dur = rng.randf_range(0.26, 0.40)
	_peck_timer = rng.randf_range(0.8, 2.0)
	_peck_phase = 0.0
	state_changes += 1
	action_changed.emit(self, State.PERCH, State.PERCH)

func _update_animation(dt: float) -> void:
	if _perched:
		_update_perched_animation(dt)
		return
	# 起飞后的短暂上扬
	if _taking_off > 0.0:
		_taking_off = maxf(0.0, _taking_off - dt)
	# 翼频与扇翅
	var phase_speed := _flap_freq * _freq_mult
	_phase = fposmod(_phase + dt * phase_speed * TAU, TAU * 64.0)
	_flap_amp = lerpf(_flap_amp, _flap_target, 1.0 - exp(-4.2 * dt))
	_fold_blend = lerpf(_fold_blend, _glide_fold, 1.0 - exp(-3.5 * dt))
	_leg_trail = lerpf(_leg_trail, 1.22, 1.0 - exp(-4.0 * dt))
	var amp := _flap_amp
	var s := sin(_phase)
	var wing_angle := 0.09 + amp * (0.86 * s + 0.06 * sin(2.0 * _phase + 0.5))
	var outer_lag := -amp * 0.25 * sin(_phase - 0.62) - _fold_blend
	_wing_r.rotation.z = wing_angle
	_wing_l.rotation.z = -wing_angle
	_outer_r.rotation.z = outer_lag
	_outer_l.rotation.z = -outer_lag
	# 尾、颈、身体
	_tail_lift = lerpf(_tail_lift, _state_pitch * 0.25 + 0.03, 0.2)
	_tail.rotation.x = -_tail_lift + 0.028 * sin(_phase * 0.5 + float(bird_id) * 1.7)
	_tail.rotation.z = 0.025 * sin(_phase * 0.5 + 0.8) * amp
	var bob := 0.018 * _model_scale * amp * cos(_phase * 2.0)
	_model.position = Vector3(0.0, bob - _taking_off * 0.12 * _model_scale, 0.0)
	var pitch_bob := 0.022 * amp * sin(_phase + 0.4)
	_model.rotation.x = _state_pitch + pitch_bob
	_model.rotation.z = 0.018 * amp * sin(_phase)
	_model.rotation.y = 0.0
	if _neck != null:
		_call_wave = maxf(0.0, _call_wave - dt)
		var n_target := _neck_extra
		if state == State.CALL:
			_call_wave = 0.5 + 0.5 * sin(state_elapsed * 7.0)
			n_target += 0.05 * sin(state_elapsed * 9.0)
		_neck.rotation.x = lerpf(_neck.rotation.x, n_target, 1.0 - exp(-4.5 * dt))
		_neck.rotation.y = 0.05 * sin(state_elapsed * 0.9 + float(bird_id) * 0.7) * (1.0 if state == State.HOVER else 0.35)
	if _head != null:
		_head.rotation.x = -0.05 + 0.03 * sin(state_elapsed * 1.3) + (_call_wave * 0.10 if state == State.CALL else 0.0)
	for leg in [_leg_l, _leg_r]:
		if leg != null:
			leg.rotation.x = -_leg_trail
			leg.rotation.z = 0.0

func _update_perched_animation(dt: float) -> void:
	_fold_blend = lerpf(_fold_blend, 0.86, 1.0 - exp(-8.0 * dt))
	_glide_fold = 0.0
	_flap_amp = lerpf(_flap_amp, 0.0, 1.0 - exp(-9.0 * dt))
	_wing_r.rotation.z = lerpf(_wing_r.rotation.z, -1.08, 1.0 - exp(-9.0 * dt))
	_wing_l.rotation.z = -_wing_r.rotation.z
	_outer_r.rotation.z = lerpf(_outer_r.rotation.z, -0.72, 1.0 - exp(-9.0 * dt))
	_outer_l.rotation.z = -_outer_r.rotation.z
	_leg_trail = lerpf(_leg_trail, 0.0, 1.0 - exp(-10.0 * dt))
	for leg in [_leg_l, _leg_r]:
		if leg != null:
			leg.rotation.x = -_leg_trail
	# 枝头小跳
	_hop_timer -= dt
	var hop_y := 0.0
	if _hop_t > 0.0:
		_hop_t += dt / _hop_dur
		if _hop_t >= 1.0:
			_hop_t = 0.0
			_hop_timer = rng.randf_range(0.65, 2.2)
		else:
			hop_y = sin(PI * _hop_t) * _hop_height
	elif _hop_timer <= 0.0:
		_hop_t = 0.0001
		_hop_dur = rng.randf_range(0.26, 0.42)
		_hop_height = rng.randf_range(0.035, 0.075) * _model_scale
		_hop_timer = 10.0
		if rng.randf() < 0.45:
			_peck_timer = 0.0
	# 啄食与转头
	_peck_timer -= dt
	var peck := 0.0
	if _peck_timer <= 0.0:
		_peck_phase += dt / 0.55
		if _peck_phase >= 1.0:
			_peck_phase = 0.0
			_peck_timer = rng.randf_range(1.1, 3.2)
		else:
			peck = -sin(PI * _peck_phase) * 0.46
	_perch_look_t += dt * rng.randf_range(0.25, 0.55)
	_model.position = Vector3(0.0, hop_y, 0.0)
	_model.rotation.x = peck
	_model.rotation.y = 0.16 * sin(_perch_look_t * 0.6)
	_model.rotation.z = 0.02 * sin(_perch_look_t)
	_tail.rotation.x = -0.05 + 0.08 * sin(PI * _hop_t) if _hop_t > 0.0 else -0.05
	_tail.rotation.z = 0.05 * sin(state_elapsed * 2.2)
	if _neck != null:
		_neck.rotation.x = lerpf(_neck.rotation.x, 0.0, 0.2)

func _apply_pose() -> void:
	if _wing_r != null:
		_wing_r.rotation.z = 0.12
		_wing_l.rotation.z = -0.12
		_outer_r.rotation.z = -0.05
		_outer_l.rotation.z = 0.05
	if _tail != null:
		_tail.rotation.x = -0.03
	position = local_to_world(_u, _v, _alt)
	basis = _basis

func get_status() -> Dictionary:
	return {
		"id": bird_id, "species_id": species_id, "region_id": region_id, "state": state,
		"state_key": STATE_KEYS[state], "action": state_label, "perched": _perched,
		"u": _u, "v": _v, "alt": _alt, "speed": _vel.length(), "changes": state_changes,
		"flock_id": flock_id, "flock_leader": (_flock_leader.bird_id if _flock_leader != null and is_instance_valid(_flock_leader) else 0),
		"season": _season, "hour": _hour, "curvilinear": _curvilinear,
	}
