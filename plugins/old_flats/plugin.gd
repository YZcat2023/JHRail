extends JHPlugin

const Block = preload("res://plugins/old_flats/block.gd")
const Settings = preload("res://plugins/old_flats/variants.gd")
var materials: Array[ShaderMaterial] = []
var last_hour := -1.0

func on_enable() -> void:
	for spec in Settings.TYPES:
		var facade := ShaderMaterial.new()
		facade.shader = preload("res://plugins/old_flats/facade.gdshader")
		facade.set_shader_parameter("plaster", preload("res://assets/textures/buildings/clay_plaster_Diffuse_1k.jpg"))
		facade.set_shader_parameter("dirt", preload("res://assets/textures/weather/grime_mask.png"))
		facade.set_shader_parameter("age", spec.age)
		facade.set_shader_parameter("lit", spec.lit)
		materials.append(facade)
		for i in Settings.VARIANTS:
			var key := "old_flat_%s_%d" % [spec.id,i]
			api.register_prop(key, {
				"builder": build.bind(spec, i, facade), "category":"building", "weight":1.0,
				"scale":Vector2(0.95, 1.03), "shadow":true, "normal_profile":"none"})
	update_lights()
	Engine.get_main_loop().process_frame.connect(update_lights)

func build(spec: Dictionary, i: int, facade: ShaderMaterial) -> Mesh:
	return Block.new().make(spec, i, Settings.SEED, facade)

func update_lights() -> void:
	var weather := api.weather_model
	if weather.time_hours == last_hour:
		return
	last_hour = weather.time_hours
	for facade in materials:
		facade.set_shader_parameter("night", 1.0 - smoothstep(0.0, 0.55, weather.daylight(last_hour)))
		facade.set_shader_parameter("awake", 1.0 - smoothstep(22.0, 24.0, last_hour) * 0.8 if last_hour >= 6 else 0.2 + 0.8 * smoothstep(4.0, 6.0, last_hour))

func on_disable() -> void:
	Engine.get_main_loop().process_frame.disconnect(update_lights)
	materials.clear()
	last_hour = -1.0
