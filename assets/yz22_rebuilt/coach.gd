extends Node3D

const RADIUS := 0.41367
const SURFACE := preload("coach_finish.gdshader")
@export_range(0,1,.01) var dust := .48
@export_range(0,1,.01) var streaks := .38
@export_range(0,1,.01) var rust := .28
@export_range(0,1,.01) var fade := .25
@export var pattern_seed := 22
var axles: Array[Node3D] = []
var finishes: Array[ShaderMaterial] = []
var last_point: Vector3
var phase := 0.0
var previous := Vector4(-1,-1,-1,-1)
var previous_seed := -1

func _ready() -> void:
    last_point = global_position
    var cache := {}
    for part in find_children("*","MeshInstance3D",true,false):
        var item := part as MeshInstance3D
        if item.name.begins_with("Axle"):
            axles.append(item)
        for i in item.mesh.get_surface_count():
            var src := item.mesh.surface_get_material(i) as StandardMaterial3D
            if not src or src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or src.emission_enabled:
                continue
            var body_part := String(item.name)
            if body_part.begins_with("Cabin") or body_part.begins_with("Curtains") or body_part.begins_with("SaloonLights"):
                continue
            var metal := body_part.begins_with("Bogie") or body_part.begins_with("Axle") or body_part.begins_with("Equipment") or body_part.begins_with("Underframe") or body_part.begins_with("Reservoir")
            var key := str(src.get_instance_id()) + str(metal)
            if not cache.has(key):
                var mat := ShaderMaterial.new()
                mat.shader = SURFACE
                mat.set_shader_parameter("base",src.albedo_color)
                mat.set_shader_parameter("metal",src.metallic)
                mat.set_shader_parameter("rough",src.roughness)
                mat.set_shader_parameter("gear",metal)
                mat.set_shader_parameter("tread",item.name.begins_with("Axle") and src.metallic > .8)
                finishes.append(mat)
                cache[key] = mat
            item.set_surface_override_material(i,cache[key])
    update_finish()

func update_finish() -> void:
    var controls := Vector4(dust,streaks,rust,fade)
    if controls == previous and previous_seed == pattern_seed:
        return
    previous = controls
    previous_seed = pattern_seed
    for mat in finishes:
        mat.set_shader_parameter("weather",controls)
        mat.set_shader_parameter("variation",float(pattern_seed))

func roll(distance_m: float) -> void:
    phase = fposmod(phase + distance_m/RADIUS, TAU)
    for wheel in axles:
        wheel.rotation.x = phase

func _process(_delta: float) -> void:
    var movement := global_position-last_point
    last_point = global_position
    if not movement.is_zero_approx():
        roll(movement.dot(global_basis.z.normalized()))
    update_finish()
    var camera := get_viewport().get_camera_3d()
    if camera == null:
        return
    var distance := global_position.distance_to(camera.global_position)
    $Near.visible = distance < 45.0
    $Medium.visible = distance >= 45.0 and distance < 150.0
    $Far.visible = distance >= 150.0
