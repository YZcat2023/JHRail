extends JHPlugin

const Block = preload("res://plugins/millennium_buildings/block.gd")
const Settings = preload("res://plugins/millennium_buildings/variants.gd")
var materials: Array[ShaderMaterial] = []
var last_hour := -1.0

func on_enable() -> void:
	for spec in Settings.TYPES:
		var mats: Dictionary = Block.materials_for(spec)
		materials.append(mats["glass"])
		materials.append(mats["curtain"])
		for i in Settings.VARIANTS:
			var key := "mill_%s" % String(spec.id) if Settings.VARIANTS == 1 else "mill_%s_%d" % [String(spec.id), i]
			api.register_prop(key, {
				"builder": Block.make.bind(spec, i, mats), "display_name": String(spec.name),
				"category": "building", "weight": 1.0, "scale": Vector2(0.95, 1.03),
				"shadow": true, "normal_profile": "none"})
	update_lights()
	Engine.get_main_loop().process_frame.connect(update_lights)

func update_lights() -> void:
	var weather := api.weather_model
	if weather == null:
		return
	if weather.time_hours == last_hour:
		return
	last_hour = weather.time_hours
	for m in materials:
		m.set_shader_parameter("night", 1.0 - smoothstep(0.0, 0.55, weather.daylight(last_hour)))
		m.set_shader_parameter("awake", 1.0 - smoothstep(22.0, 24.0, last_hour) * 0.8 if last_hour >= 6.0 else 0.2 + 0.8 * smoothstep(4.0, 6.0, last_hour))

func on_disable() -> void:
	if Engine.get_main_loop().process_frame.is_connected(update_lights):
		Engine.get_main_loop().process_frame.disconnect(update_lights)
	materials.clear()
	last_hour = -1.0
