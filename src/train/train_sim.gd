class_name TrainSim
extends RefCounted
## 编组动力学：PoweredVehicle（可动车辆）提供牵引与黏着；
## TrailerVehicle（拖车）没有牵引，只提供质量/载重、阻力与制动。
## 默认单机 SS1 兼容基础测试；主场景按 --consist=solo|passenger|freight 构造 Consist。

const MASS := 138000.0
const G := 9.81
const MAX_POWER_W := 3780.0e3
const MAX_TRACTION_N := 430.0e3
const MAX_SPEED_MPS := 25.0  # 90 km/h：韶山一型定型最高运行速度
const MAX_BRAKE_N := 320.0e3
const EMERGENCY_BRAKE_N := 385.0e3
const VEHICLE_GAP_M := Consist.VEHICLE_GAP_M

var consist: Consist = Consist.new()
var total_mass_kg: float = 0.0
var motored_mass_kg: float = 0.0
var trailer_mass_kg: float = 0.0
var motored_count: int = 0
var trailer_count: int = 0
var train_length_m: float = 0.0
var max_speed_mps: float = MAX_SPEED_MPS

var s := 0.0
var v := 0.0
var throttle := 0.0
var brake := 0.0
var independent := 0.0
var direction := 1
var travel_sign := 1
# 司机台操纵状态：电力/动车组升弓、内燃机起机。默认已就绪，保持旧存档与测试的行为不变。
var pantograph_up := true
var engine_running := true
# 牵引力逐级上升：手柄推到底也只是让牵引力在 TRACTION_RAMP_SECONDS 内爬满，
# 模拟司机逐级提手柄，避免起步瞬间满牵引把车弹出去。
const TRACTION_RAMP_SECONDS := 15.0
const TRACTION_RAMP_DOWN_SECONDS := 8.0
var traction_notch := 0.0

func select_direction(value: int) -> bool:
	if v > 0.0 or throttle > 0.0 or absi(value) > 1:
		return false
	direction = value
	if value != 0:
		travel_sign = value
	return true

## 当前编组需要的司机台操纵项："pantograph"（升弓）/ "engine"（起机）/ ""（无需操纵）。
func traction_control() -> String:
	for vh in consist.vehicles:
		if not (vh is PoweredVehicle):
			continue
		match (vh as PoweredVehicle).traction_type:
			"electric", "emu":
				return "pantograph"
			"diesel":
				return "engine"
			_:
				return ""
	return ""

func traction_control_label() -> String:
	match traction_control():
		"pantograph":
			return "升弓"
		"engine":
			return "起机"
	return ""

func traction_control_enabled() -> bool:
	match traction_control():
		"pantograph":
			return pantograph_up
		"engine":
			return engine_running
	return true

func set_traction_control(enabled: bool) -> void:
	match traction_control():
		"pantograph":
			pantograph_up = enabled
		"engine":
			engine_running = enabled

func toggle_traction_control() -> bool:
	set_traction_control(not traction_control_enabled())
	return traction_control_enabled()

## 升弓落下或内燃机未起机时，牵引力不可用。
func traction_ready() -> bool:
	return traction_control_enabled()

func cylinder_ratio() -> float:
	return 1.0 if emergency else maxf(brake, independent)

var emergency := false
# 尽头线冲撞后被物理积分强制停车，紧急状态保持到重新起步。
var stopped_at_terminal := false
var wetness := 0.0
var snow := 0.0
var frost := 0.0
var slipping := false
var last_te := 0.0
var last_brake := 0.0
var last_res := 0.0
var last_accel := 0.0
var last_mu := 0.32
var odometer := 0.0

func _init(p_consist = null) -> void:
	if p_consist == null:
		set_consist(Consist.single_ss1())
	else:
		set_consist(p_consist)

func set_consist(p_consist = null) -> void:
	var next: Consist = Consist.new()
	if p_consist is Consist:
		next = p_consist as Consist
	elif p_consist is Array:
		for item in p_consist:
			if item is VehicleSpec:
				next.add(item as VehicleSpec)
	if next.vehicles.is_empty() and not (p_consist is Consist):
		push_warning("TrainSim: 空编组，自动加入单台韶山一型电力机车")
		next = Consist.single_ss1()
	consist = next
	_recalculate_consist()

func _recalculate_consist() -> void:
	total_mass_kg = maxf(consist.total_mass_kg(), 1.0)
	motored_mass_kg = 0.0
	motored_count = 0
	trailer_count = 0
	max_speed_mps = 1e9
	for vh in consist.vehicles:
		if vh.kind == "powered":
			motored_count += 1
			motored_mass_kg += vh.mass_kg
			max_speed_mps = minf(max_speed_mps, vh.max_speed_mps)
		else:
			trailer_count += 1
	trailer_mass_kg = maxf(total_mass_kg - motored_mass_kg, 0.0)
	train_length_m = consist.total_length_with_gaps_m()
	if motored_count == 0:
		max_speed_mps = 0.0

func treat_as_motored(index: int) -> bool:
	return index >= 0 and index < consist.vehicles.size() and consist.vehicles[index].kind == "powered"

func classification() -> Dictionary:
	return {
		"train_number": consist.train_number,
		"train_number_label": consist.train_number_label(),
		"vehicle_count": consist.vehicles.size(),
		"motored_count": motored_count,
		"trailer_count": trailer_count,
		"total_mass_t": total_mass_kg / 1000.0,
		"motored_mass_t": motored_mass_kg / 1000.0,
		"trailer_mass_t": trailer_mass_kg / 1000.0,
		"train_length_m": train_length_m,
		"has_traction": motored_count > 0,
		"summary": consist.summary(),
	}

func placement_offsets() -> Array:
	return consist.placement_offsets()

func tail_behind_first_m() -> float:
	return consist.tail_behind_first_m()

func adhesion_coefficient() -> float:
	var mu := lerpf(0.32, 0.20, clampf(wetness, 0.0, 1.0))
	mu = lerpf(mu, 0.12, clampf(snow, 0.0, 1.0) * 0.9)
	mu = lerpf(mu, minf(mu, 0.17), clampf(frost, 0.0, 1.0) * 0.6)
	return clampf(mu, 0.08, 0.36)

func _commanded_traction_n() -> float:
	if direction == 0 or emergency or traction_notch <= 0.0 or not traction_ready():
		return 0.0
	var total := 0.0
	for vh in consist.vehicles:
		if not (vh is PoweredVehicle):
			continue
		var pv: PoweredVehicle = vh as PoweredVehicle
		if pv.max_traction_n <= 0.0 or pv.power_w <= 0.0:
			continue
		var f := traction_notch * pv.max_traction_n
		if v > 0.5:
			f = minf(f, traction_notch * pv.power_w / maxf(v, 1.5))
		f *= clampf((pv.max_speed_mps - v) / 2.0, 0.0, 1.0)
		total += maxf(f, 0.0)
	return total

func _total_resistance_n() -> float:
	var total := 0.0
	for vh in consist.vehicles:
		total += vh.resistance_n(v)
	return total

func _total_brake_n() -> float:
	var total := 0.0
	for vh in consist.vehicles:
		if emergency:
			total += vh.emergency_brake_n
		elif vh is TrailerVehicle and not (vh as TrailerVehicle).braked:
			continue
		else:
			total += clampf(cylinder_ratio() if vh is PoweredVehicle else brake, 0.0, 1.0) * vh.brake_force_n
	return total

## s 是首辆车中心。尽头线在物理积分内截断位移，里程表只计实际走行。
func terminal_limits(line_length: float) -> Vector2:
	var nose := consist.vehicles[0].length_m * 0.5
	return Vector2(train_length_m - nose + 1.0, line_length - nose - 1.0)

func update(dt: float, limit_kmh: float = INF, line_length: float = INF) -> void:
	if dt <= 0.0 or consist.vehicles.is_empty():
		return
	if speed_kmh() >= limit_kmh:
		throttle = 0.0
	var demand := throttle if (direction != 0 and not emergency and throttle > 0.0 and traction_ready()) else 0.0
	var ramp := (1.0 / TRACTION_RAMP_SECONDS) if demand > traction_notch else (1.0 / TRACTION_RAMP_DOWN_SECONDS)
	traction_notch = move_toward(traction_notch, demand, ramp * dt)
	if v > 0.5:
		stopped_at_terminal = false
	var mu := adhesion_coefficient()
	last_mu = mu
	var f_cmd := _commanded_traction_n()
	if motored_count == 0:
		f_cmd = 0.0
	# 只有可动车辆的自重能产生黏着牵引力，拖车不计入黏着质量。
	var f_adh := mu * motored_mass_kg * G
	slipping = traction_notch > 0.25 and motored_count > 0 and f_cmd > f_adh and v < 24.0
	var f_te := minf(f_cmd, f_adh)
	if traction_notch <= 0.001 or motored_count == 0:
		f_te = 0.0
		slipping = false
	var f_res := _total_resistance_n()
	var f_brake := _total_brake_n()
	if v <= 0.0 and throttle <= 0.0:
		f_res = 0.0
	var net := f_te - f_res - f_brake
	var accel := net / total_mass_kg
	if v <= 0.0 and accel < 0.0:
		accel = 0.0
	v += accel * dt
	if v < 0.0:
		v = 0.0
	if v > limit_kmh / 3.6:
		v = limit_kmh / 3.6
		throttle = 0.0
	var ds := v * dt
	if is_finite(line_length):
		var bounds := terminal_limits(line_length)
		var remaining := bounds.y-s if travel_sign>0 else s-bounds.x
		# A stationary train on the boundary must not reapply the brake after release.
		if remaining < 0.0 or (ds > 0.0 and ds >= remaining):
			s = bounds.y if travel_sign>0 else bounds.x
			odometer += maxf(remaining,0)
			throttle = 0
			brake = 1
			emergency = true
			stopped_at_terminal = true
			v = 0
			slipping = false
			last_te = 0
			last_res = 0
			last_accel = 0
			last_brake = _total_brake_n()
			return
	s += ds * travel_sign
	odometer += ds
	last_te = f_te
	last_brake = f_brake
	last_res = f_res
	last_accel = accel

func release_terminal_brake() -> bool:
	if not stopped_at_terminal or v > 0.0:
		return false
	stopped_at_terminal = false
	emergency = false
	throttle = 0.0
	traction_notch = 0.0
	brake = 0.0
	return true

func set_state(p_s: float, p_v: float) -> void:
	s = p_s
	v = maxf(p_v, 0.0)
	if v > 0.5:
		stopped_at_terminal = false

func reset() -> void:
	traction_notch = 0.0
	direction = 1
	travel_sign = 1
	pantograph_up = true
	engine_running = true
	independent = 0.0
	s = 0.0
	v = 0.0
	throttle = 0.0
	brake = 0.0
	emergency = false
	stopped_at_terminal = false
	slipping = false
	last_te = 0.0
	last_brake = 0.0
	last_res = 0.0
	last_accel = 0.0

func speed_kmh() -> float:
	return v * 3.6

func power_kw() -> float:
	return last_te * v / 1000.0
