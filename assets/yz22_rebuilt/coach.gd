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
var options:Dictionary=preload("settings.gd").DEFAULT.duplicate()
var leaves:Array[Node3D]=[]
var rotors:Array[Node3D]=[]
var pulley:Node3D
var pulleys:Array[Node3D]=[]
var hoses:Dictionary={}
var open_amount:=0.0

func link_end(end:int,other:Node3D,offset:=11.82)->void:
    hoses[end].target=other
    hoses[end].offset=offset

func configure_part(item:MeshInstance3D)->void:
    var key:=String(item.name)
    if key.begins_with("Leaf"):leaves.append(item)
    if key.begins_with("Rotor"):
        rotors.append(item)
        item.visible=options.fans
    if key=="Fans":item.visible=options.fans
    if key.begins_with("Dynamo"):
        item.visible=options.dynamo and not options.ac
        if key=="DynamoWheel":pulleys.append(item)
    if key in ["HangingPipe","FactorySigns"]:item.visible=false
    if key.begins_with("Sash"):
        var original:=int(key.get_slice("_",1))
        var rng:=RandomNumberGenerator.new()
        rng.seed=int(options.serial)*31+int(key.get_slice("_",0).trim_prefix("Sash"))
        var lift:int=original if int(options.serial)==471025 else [0,0,0,85,185,285,328][rng.randi_range(0,6)]
        item.position.y=(lift-original)*.001

func tint(src:StandardMaterial3D)->Color:
    var palette:Array=[["24583e","f2d454"],["1f4936","ead598"],["e5d6bd","861928"],["286657","f7da67"]][int(options.paint)]
    var paint:=src.resource_name.get_slice(" | ",0)
    if paint in ["Enamel","Door paint"]:return Color(palette[0])
    if paint=="Ivory":return Color(palette[1])
    return src.albedo_color

func _ready() -> void:
    last_point = global_position
    var cache := {}
    for part in find_children("*","MeshInstance3D",true,false):
        var item := part as MeshInstance3D
        configure_part(item)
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
            var key := str(src.get_instance_id()) + str(metal) + str(body_part.begins_with("Axle"))
            if not cache.has(key):
                var mat := ShaderMaterial.new()
                mat.shader = SURFACE
                mat.set_shader_parameter("base",tint(src))
                mat.set_shader_parameter("metal",src.metallic)
                mat.set_shader_parameter("rough",src.roughness)
                mat.set_shader_parameter("gear",metal)
                mat.set_shader_parameter("tread",item.name.begins_with("Axle") and src.metallic > .8)
                finishes.append(mat)
                cache[key] = mat
            item.set_surface_override_material(i,cache[key])
    for end in [-1,1]:
        var pipe:=preload("train_pipe.gd").new()
        pipe.setup(end)
        add_child(pipe)
        hoses[end]=pipe
    preload("enamel.gd").add(self,options)
    add_to_group("jh_board_hosts")
    refresh_direction_board()
    update_finish()

func refresh_direction_board()->void:
    var old:=get_node_or_null("DirectionBoard")
    if old:
        remove_child(old)
        old.queue_free()
    if not Engine.has_meta("jh_direction_board"):return
    var service=Engine.get_meta("jh_direction_board")
    var image:Texture2D=service.texture(options)
    if not image:return
    var board:=Node3D.new()
    board.name="DirectionBoard"
    var material:=StandardMaterial3D.new()
    material.albedo_texture=image
    material.roughness=.34
    var surface:=QuadMesh.new()
    surface.size=Vector2(1.92,.24)
    surface.material=material
    for side in [-1,1]:
        var plate:=MeshInstance3D.new()
        plate.mesh=surface
        plate.position=Vector3(1.562*side,1.951,0)
        plate.rotation.y=side*PI*.5
        board.add_child(plate)
    add_child(board)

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
    for wheel in pulleys:wheel.rotation.x=phase

func _process(_delta: float) -> void:
    open_amount=move_toward(open_amount,1. if options.open else 0.,_delta*1.15)
    for leaf in leaves:
        var s:=1 if leaf.name.begins_with("LeafR") else -1
        var e:=1 if leaf.name.ends_with("A") else -1
        leaf.rotation.y=s*e*1.558*smoothstep(0.,1.,open_amount)
    if options.fans and $Near.visible:
        for rotor in rotors:
            if rotor.is_visible_in_tree():rotor.rotate_object_local(Vector3(-.304,.95267,0).normalized(),_delta*8.)
    var movement := global_position-last_point
    last_point = global_position
    if movement.length_squared()<=25 and not movement.is_zero_approx():
        roll(movement.dot(global_basis.z.normalized()))
    update_finish()
    var camera := get_viewport().get_camera_3d()
    if camera == null:
        return
    var distance := global_position.distance_to(camera.global_position)
    $Near.visible = distance < 45.0
    $Medium.visible = distance >= 45.0 and distance < 150.0
    $Far.visible = distance >= 150.0
