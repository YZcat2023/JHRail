class_name DriverController
extends RefCounted
## 通用驾驶输入层：只依赖 TrainSim 的操纵接口，不依赖某个车型或车号。
var sim: TrainSim
func setup(p_sim: TrainSim) -> void:
	sim = p_sim
func update(dt: float, bindings: JHRailKeyBindings) -> void:
	if sim == null or bindings == null or dt <= 0.0: return
	if bindings.is_pressed("throttle_up"): sim.throttle = clampf(sim.throttle + dt * 0.55, 0.0, 1.0)
	if bindings.is_pressed("throttle_down"): sim.throttle = clampf(sim.throttle - dt * 0.75, 0.0, 1.0)
	if bindings.is_pressed("brake_up"): sim.brake = clampf(sim.brake + dt * 0.85, 0.0, 1.0)
	if bindings.is_pressed("brake_down"): sim.brake = clampf(sim.brake - dt * 1.0, 0.0, 1.0)
func emergency() -> void:
	if sim != null: sim.throttle = 0.0
