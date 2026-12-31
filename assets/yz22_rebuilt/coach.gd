extends Node3D

# Bottom rail heights, in millimetres above the sill. The highest stop
# tucks behind the fixed meeting rail, never into the upper opening.
const OPENINGS_MM := [0,0,0,104,195,280,370]
const SILL_HEIGHT := 2.166
const RADIUS := 0.41367
const SURFACE := preload("coach_finish.gdshader")
# Share one weathered, back-face culled variant across the closed meshes.
static var closed_surface: Shader
static func solid_finish() -> Shader:
    if closed_surface == null:
        closed_surface = Shader.new()
        closed_surface.code = SURFACE.code.replace("render_mode cull_disabled;", "render_mode cull_back;")
    return closed_surface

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
var markings_root:Node3D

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
    if key=="HangingPipe":item.visible=false
    if key.begins_with("Sash"):
        var original:=int(key.get_slice("_",1))
        var rng:=RandomNumberGenerator.new()
        rng.seed=int(options.serial)*31+int(key.get_slice("_",0).trim_prefix("Sash"))
        var lift:int=original if int(options.serial)==471025 else OPENINGS_MM[rng.randi_range(0,OPENINGS_MM.size()-1)]
        item.position.y=SILL_HEIGHT+lift*.001

func tint(src:StandardMaterial3D)->Color:
    var palette:Array=[["24583e","f2d454"],["1f4936","ead598"],["e5d6bd","861928"],["286657","f7da67"]][int(options.paint)]
    var paint:=src.resource_name.get_slice(" | ",0)
    if paint in ["Enamel","Door paint","DoorPaint","Door"]:return Color(palette[0])
    if paint=="Lower panel":return Color(palette[1 if int(options.paint)==2 else 0])
    if paint=="Window stripe":return Color(palette[0 if int(options.paint)==2 else 1])
    if paint=="Ivory":return Color(palette[1])
    return src.albedo_color

func _ready() -> void:
    last_point = global_position
    var cache := {}
    var normal_source:=StandardMaterial3D.new()
    normal_source.roughness=.45
    var library:Script=load("res://src/core/surface_normal_manager.gd")
    library.apply_to_material(normal_source,{"surface_group":"vehicle"},false,"vehicle")
    for part in find_children("*","MeshInstance3D",true,false):
        var item := part as MeshInstance3D
        configure_part(item)
        if item.name.begins_with("Axle"):
            axles.append(item)
        for i in item.mesh.get_surface_count():
            var src := item.mesh.surface_get_material(i) as StandardMaterial3D
            if not src or src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or src.emission_enabled:
                continue
            # Keep the imported single-sided, silver frame and the frosted pane.
            # The car paint shader disables culling and would conceal reversed faces.
            if String(item.name).begins_with("EndDoor"):
                if src.resource_name.begins_with("End door enamel"):
                    var enamel := src.duplicate() as StandardMaterial3D
                    enamel.albedo_color=Color(["24583e","1f4936","e5d6bd","286657"][int(options.paint)])
                    item.set_surface_override_material(i,enamel)
                continue
            if src.resource_name.get_slice(" | ",0) in ["Window aluminium","Privacy glass"]:
                continue
            var body_part := String(item.name)
            var roof_mode:=0
            if body_part in ["RoofSkin","RoofHatches","Roof"] and src.resource_name!="Interior":
                roof_mode=1
            elif body_part in ["Ventilators","VentHoods","Coolers"]:
                roof_mode=2
            if body_part.begins_with("Cabin") or body_part.begins_with("Curtains") or body_part.begins_with("SaloonLights"):
                continue
            var metal := body_part.begins_with("Bogie") or body_part.begins_with("Axle") or body_part.begins_with("Equipment") or body_part.begins_with("Underframe") or body_part.begins_with("Reservoir")
            var painted:=body_part in ["Body","RoofSkin","RoofHatches","VentHoods","Coolers"] or body_part.begins_with("Vestibule") or body_part.begins_with("Apron") or body_part.begins_with("Leaf")
            var apron: bool = not options.ac and body_part.begins_with("Apron")
            var underside: bool = not options.ac and (body_part in ["Underframe","EquipmentCase","Reservoir"] or (body_part=="Body" and src.resource_name.get_slice(" | ",0)=="Chassis"))
            var end_enamel: bool = not options.ac and body_part=="Body" and src.resource_name.get_slice(" | ",0)=="Enamel"
            var key := str(end_enamel) + str(apron) + str(underside) + str(src.get_instance_id()) + str(metal) + str(body_part.begins_with("Axle")) + str(painted)+str(roof_mode)
            if not cache.has(key):
                var mat := ShaderMaterial.new()
                mat.shader = solid_finish() if apron or src.cull_mode == BaseMaterial3D.CULL_BACK else SURFACE
                mat.set_shader_parameter("underside",underside)
                mat.set_shader_parameter("end_enamel",end_enamel)
                mat.set_shader_parameter("base",tint(src))
                mat.set_shader_parameter("metal",src.metallic)
                mat.set_shader_parameter("rough",src.roughness)
                if roof_mode!=0:
                    mat.set_shader_parameter("roof_mode",roof_mode)
                    mat.set_shader_parameter("deposits",preload("ac_grime.png") if options.ac else preload("roof_grime.png"))
                mat.set_shader_parameter("gear",metal)
                mat.set_shader_parameter("tread",item.name.begins_with("Axle") and src.metallic > .8)
                if painted and normal_source.detail_normal!=null:
                    mat.set_shader_parameter("finish_normal",normal_source.detail_normal)
                    mat.set_shader_parameter("detail_scale",normal_source.uv2_scale.x)
                    mat.set_shader_parameter("detail_offset",normal_source.uv2_offset)
                    mat.set_shader_parameter("sharpness",normal_source.uv2_triplanar_sharpness)
                    mat.set_shader_parameter("world_space",normal_source.uv2_world_triplanar)
                    mat.set_meta("jhrail_surface_normal",normal_source.get_meta("jhrail_surface_normal"))
                finishes.append(mat)
                cache[key] = mat
            item.set_surface_override_material(i,cache[key])
    for end in [-1,1]:
        var pipe:=preload("train_pipe.gd").new()
        pipe.setup(end)
        add_child(pipe)
        hoses[end]=pipe
    update_finish()
    install_markings()

func install_markings(body_data:Dictionary={}, shared:Dictionary={}) -> void:
    if markings_root and is_instance_valid(markings_root):
        remove_child(markings_root)
        markings_root.queue_free()
    markings_root=Node3D.new()
    markings_root.name="Markings"
    add_child(markings_root)
    var body:Dictionary={
        "number":str(body_data.get("number",options.get("serial",471025))),
        "order":int(body_data.get("order",options.get("order",1)))}
    body.ac=options.ac
    body.paint=options.paint
    var route := options.duplicate()
    route.merge(shared,true)
    var formation := preload("res://src/train/body_info.gd").formation(route)
    preload("markings.gd").install(markings_root,body,formation)
    markings_root.visible=exterior_enabled and lod_index==0

func set_body_info(body_data:Dictionary, shared:Dictionary) -> void:
    install_markings(body_data,shared)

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

var exterior_enabled := true
var lod_index := 0

func set_exterior_enabled(enabled: bool) -> void:
    exterior_enabled=enabled
    $Near.visible=enabled and lod_index==0
    $Medium.visible=enabled and lod_index==1
    $Far.visible=enabled and lod_index==2
    for hose in hoses.values(): hose.visible=enabled
    if markings_root:
        markings_root.visible=enabled and lod_index==0

func update_lod(distance:float)->void:
    var next := 0 if distance < (48.0 if lod_index==0 else 42.0) else (2 if distance >= (142.0 if lod_index==2 else 158.0) else 1)
    if next!=lod_index:
        lod_index=next
        set_exterior_enabled(exterior_enabled)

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
    update_lod(global_position.distance_to(camera.global_position))
