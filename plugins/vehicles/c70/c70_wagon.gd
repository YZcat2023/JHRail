extends Node3D
## C70 weathering is per car, while painted stencil marks get their own
## overspray pass so dirt never smears the lettering.

const GrimeFactory := preload("res://src/core/prop_mesh_factory.gd")
const LEVELS := ["LOD0", "LOD1", "LOD2"]

var _weathering := 0.0
var _pattern := 0.0

func _ready() -> void:
	_setup_materials()
	_roll_weathering()
	_select_lod(_active_lod())

func _process(_delta: float) -> void:
	_select_lod(_active_lod())

func _active_lod() -> int:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return 0
	var distance := global_position.distance_to(camera.global_position)
	return 0 if distance < 85.0 else (1 if distance < 310.0 else 2)

func _select_lod(level: int) -> void:
	for i in LEVELS.size():
		var node := get_node_or_null(LEVELS[i])
		if node:
			node.visible = i == level

func _setup_materials() -> void:
	var blue := bool(get_meta("blue_variant", false))
	for level_name in LEVELS:
		var level := get_node_or_null(level_name)
		if level == null:
			continue
		for mesh: MeshInstance3D in level.find_children("*", "MeshInstance3D", true, false):
			if mesh.name == "C70StencilMark":
				mesh.set_instance_shader_parameter("mark_seed", randf())
				continue
			if mesh.mesh == null:
				continue
			for surface in mesh.mesh.get_surface_count():
				var source := mesh.get_active_material(surface) as StandardMaterial3D
				if source == null:
					continue
				var paint := source.duplicate() as StandardMaterial3D
				paint.resource_local_to_scene = true
				if blue:
					match source.resource_name:
						"wgBody": paint.albedo_color = Color("0751a2")
						"wgDark": paint.albedo_color = Color("07386b")
						"wgEdge": paint.albedo_color = Color("0a427b")
						"wgShade": paint.albedo_color = Color("062d59")
						"wgWorn": paint.albedo_color = Color("547598")
				if source.resource_name in ["wgBody", "wgDark", "wgEdge", "wgShade", "wgWorn"]:
					mesh.set_meta("jhrail_vehicle_paint", true)
					paint.set_meta("jhrail_vehicle_paint", true)
					paint.roughness = 0.72
					GrimeFactory.attach_grime(paint, true)
					var coat := paint.next_pass as ShaderMaterial
					if coat:
						coat.set_shader_parameter("grime_strength", 0.42)
						coat.set_shader_parameter("vehicle_mode", true)
				mesh.set_surface_override_material(surface, paint)

func _roll_weathering() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	# Most cars stay moderately worn; a smaller share receives deep grime and
	# muddy spray streaks like the strongly weathered freight references.
	_weathering = rng.randf_range(0.72, 1.0) if rng.randf() < 0.24 else rng.randf_range(0.12, 0.68)
	_pattern = rng.randf_range(0.0, 1000.0)
	for level_name in LEVELS:
		var level := get_node_or_null(level_name)
		if level == null:
			continue
		for mesh: MeshInstance3D in level.find_children("*", "MeshInstance3D", true, false):
			if mesh.has_meta("jhrail_vehicle_paint"):
				mesh.set_instance_shader_parameter("vehicle_weathering", _weathering)
				mesh.set_instance_shader_parameter("grime_row0", Vector4(1.0, 0.0, 0.0, _pattern))
				mesh.set_instance_shader_parameter("grime_row1", Vector4(0.0, 1.0, 0.0, _pattern * 0.37))
				mesh.set_instance_shader_parameter("grime_row2", Vector4(0.0, 0.0, 1.0, _pattern * 0.71))
			elif mesh.name == "C70StencilMark":
				mesh.set_instance_shader_parameter("mark_seed", _pattern)

func set_body_info(_body: Dictionary, _formation: Dictionary) -> void:
	pass

