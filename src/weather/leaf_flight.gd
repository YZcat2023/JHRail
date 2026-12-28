extends MultiMeshInstance3D
## 记录过去 16 秒风程。叶片位移只累计出生以后的风，不用当前风速重算整条路径。
const STEP := 0.25
const COUNT := 65
var history := PackedVector2Array()
var clock := 0.0
var remainder := 0.0
var travel := Vector2.ZERO
var started := false

func _ready() -> void:
	var sm := material_override as ShaderMaterial
	sm.set_shader_parameter("leaf_atlas", preload("res://src/weather/autumn_leaves.res"))
	sm.set_shader_parameter("leaf_form", 1)
	history.resize(COUNT)
	extra_cull_margin = 230.0

func _process(delta: float) -> void:
	if PropMeshFactory.current_season() != PropMeshFactory.SEASON_AUTUMN:
		started = false
		return
	var sm := material_override as ShaderMaterial
	var strength := clampf(PropMeshFactory._wind_strength, 0.0, 1.0)
	var speed := 0.32 * strength + 15.0 * strength * strength
	var velocity := PropMeshFactory._wind_dir * speed * (1.0 + 0.12 * sin(clock * 0.73))
	if not started:
		started = true
		travel = Vector2.ZERO
		remainder = 0.0
		for i in COUNT:
			history[i] = velocity * STEP * i
		sm.set_shader_parameter("wind_path", history)
	clock = fposmod(clock + delta, 720.0)
	remainder += delta
	travel += velocity * delta
	while remainder >= STEP:
		remainder -= STEP
		var at_tick := travel - velocity * remainder
		for i in range(COUNT - 1, 0, -1):
			history[i] = history[i-1] + at_tick
		history[0] = Vector2.ZERO
		travel -= at_tick
		sm.set_shader_parameter("wind_path", history)
	sm.set_shader_parameter("partial_wind", travel)
	sm.set_shader_parameter("tick_age", remainder)
	sm.set_shader_parameter("leaf_clock", clock)
