extends MeshInstance3D
## Independent switches, driven by the simulation clock while in the main scene.
var interior_lights := false:
	set(on):
		interior_lights = on
		cabin.visible = on
var exterior_lights := false:
	set(on):
		exterior_lights = on
		exterior.visible = on
		for mat in lamps:
			mat.emission_enabled = on

var cabin := Node3D.new()
var exterior := Node3D.new()
var lamps: Array[StandardMaterial3D] = []
var clock: Object

func _init():
	cabin.name = "CabinLights"
	exterior.name = "ExteriorLights"
	add_child(cabin)
	add_child(exterior)
	cabin.hide()
	exterior.hide()

func _ready():
	var scene := get_tree().current_scene
	if scene != null and "weather_model" in scene:
		clock = scene.get("weather_model")
	set_process(clock != null)
	if clock != null:
		_process(0.)

func _process(_delta: float):
	var hour := float(clock.time_hours)
	apply_time(hour, clock.daylight(hour))

func apply_time(hour: float, daylight: float):
	var local_hour := fposmod(hour,24.)
	var outside := daylight <= .3
	var inside := outside and local_hour >= 12. and local_hour < 22.
	if outside != exterior_lights:
		exterior_lights = outside
	if inside != interior_lights:
		interior_lights = inside

func lamp_material(rear: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = .22
	m.emission = Color("ff2610") if rear else Color("ffe2ac")
	m.emission_energy_multiplier = 2.4 if rear else 9.
	lamps.append(m)
	return m

func install(half_length: float, height: float, half_width: float, lamp_y: float):
	for side in [-1,1]:
		var beam := SpotLight3D.new()
		beam.add_to_group("rain_lights")
		beam.position = Vector3(side*(half_width-.35),lamp_y,-half_length-.085)
		beam.rotation.x = -.088
		beam.light_color = Color("ffe2ac")
		beam.light_energy = 5.
		beam.spot_range = 32.
		beam.spot_angle = 21.
		beam.spot_attenuation = .54
		beam.distance_fade_enabled = true
		beam.distance_fade_begin = 90.
		exterior.add_child(beam)
	var strip := BoxMesh.new()
	strip.size = Vector3(.14,.025,half_length*.46)
	var diffuser := StandardMaterial3D.new()
	diffuser.emission_enabled = true
	diffuser.emission = Color("ffefcd")
	diffuser.emission_energy_multiplier = 1.5
	strip.material = diffuser
	for i in 3:
		var fixture := MeshInstance3D.new()
		fixture.mesh = strip
		fixture.position = Vector3(0,height-.28,(i-1)*half_length*.52+.28)
		cabin.add_child(fixture)
		var light := OmniLight3D.new()
		light.position = fixture.position-Vector3.UP*.24
		light.light_color = diffuser.emission
		light.light_energy = .78
		light.omni_range = 2.1
		light.distance_fade_enabled = true
		light.distance_fade_begin = 55.
		cabin.add_child(light)
