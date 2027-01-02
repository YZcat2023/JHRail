extends Node3D
# CRH2A cars carry their own interior, aperture seals and an articulated running rig.
var _layers := [[],[],[]]
var _level := -1
var _lamps:Array[OmniLight3D]=[]
var _night:=false
var _collector:Node3D
var _raise:=1.0
var _doors:={-1:0.,1:0.}
var _desired:={-1:0.,1:0.}
var _train:TrainNode
var _neighbours:={}
var _ends:={}
var _half:=0.
var _cab:=0
static var _hose_mesh:Dictionary={}
var _links:Dictionary={}
const GRIME_FACTORY=preload("res://src/core/prop_mesh_factory.gd")
var _weathering_amount:=0.0

func _ready()->void:
	_half=float(get_meta("half"))
	_cab=int(get_meta("cab"))
	_collector=get_node_or_null("Collector")
	var host:Node=get_parent()
	while host:
		if host is TrainNode:
			_train=host
			break
		host=host.get_parent()
	for part in find_children("*","MeshInstance3D",true,false):
		if part.has_meta("lod_level"):
			_layers[int(part.get_meta("lod_level"))].append(part)
	_apply_weathering()
	for lamp:OmniLight3D in find_children("*","OmniLight3D",true,false):
		_lamps.append(lamp)
		lamp.visible=_night
	for side in [-1,1]:
		if side!=_cab: _make_hose(side)
	_select(0)
	# TrainNode normalizes visibility after instantiation. Reapply the LOD once.
	_restore_level.call_deferred()

func _apply_weathering()->void:
	# Materials and meshes are shared by all CRH2 cars; keep the variation on
	# each mesh instance so adjacent vehicles can carry different service grime.
	var rng:=RandomNumberGenerator.new()
	rng.randomize()
	var amount:=rng.randf_range(.12,1.0)
	var pattern:=rng.randf()
	_weathering_amount=amount
	for part:MeshInstance3D in _layers[0]+_layers[1]+_layers[2]:
		var painted:=false
		if part.mesh:
			for surface in part.mesh.get_surface_count():
				var material:=part.get_active_material(surface) as StandardMaterial3D
				if material and material.has_meta("jhrail_vehicle_paint"):
					GRIME_FACTORY.attach_grime(material,true)
					var coat:=material.next_pass as ShaderMaterial
					if coat and coat.shader.resource_path=="res://src/weather/environment_grime.gdshader":
						coat.set_shader_parameter("grime_strength",.46)
						coat.set_shader_parameter("local_weathering",true)
						coat.set_shader_parameter("coach_finish",Vector4(1.28,0.,0.,0.))
						coat.set_shader_parameter("local_extent",Vector4(-12.85,0.,25.7,4.5))
					painted=true
		if painted:
			part.set_instance_shader_parameter("vehicle_weathering",amount)
			part.set_instance_shader_parameter("coach_pattern",pattern)

func _restore_level()->void:
	var current:=_level
	_level=-1
	_select(current)

func _select(lod:int)->void:
	if _level==lod: return
	_level=lod
	for i in 3:
		for part in _layers[i]: part.visible=i==lod
	for lamp in _lamps: lamp.visible=_night and lod<2

func set_sun_height(height:float)->void:
	if _night==(height<0.): return
	_night=height<0.
	for lamp in _lamps: lamp.visible=_night and _level<2

func set_doors(side:int,opened:bool)->void:
	if _desired.has(side): _desired[side]=1. if opened else 0.

func lift(fraction:float)->void:
	var base:=get_node("Collector") as Node3D
	# Each link keeps its physical length. Only the knee position changes.
	var rise:=lerpf(.235,1.72,fraction)
	var bend:=asin(rise/3.19)
	var knee:=Vector3(0,1.53*sin(bend),1.53*cos(bend))
	base.get_node("Lower").rotation.x=-bend
	base.get_node("Fork").position=knee
	base.get_node("Joint").position=knee
	base.get_node("Fork").rotation.x=bend
	var link:=base.get_node("Link") as Node3D
	var origin:=Vector3(-.139,0.,.532)
	var axis:=knee+Vector3(-.139,-.165,0.)-origin
	link.position=origin
	link.rotation.x=-atan2(axis.y,axis.z)
	link.scale.z=axis.length()/1.53
	base.get_node("Shoe").position=knee+Vector3(0,1.66*sin(bend),-1.66*cos(bend))

func link_end(e:int,other:Node3D,half:=0.)->void:
	if other==null:
		_neighbours.erase(e)
		if _ends.has(e): _fit_hose(e)
	else: _neighbours[e]=[other,half]

func link_gangway(e:int,peer:Node3D,peer_end:int)->void:
	if peer and peer.has_meta("half"):
		_links[e]=peer_end
		link_end(e,peer,float(peer.get_meta("half")))
	else:
		link_end(e,null)
		_links.erase(e)

func _make_hose(e:int)->void:
	var parts:=[]
	for i in 8:
		var part:=MeshInstance3D.new()
		var collar:=i==7
		if not _hose_mesh.has(collar):
			var tube:=CylinderMesh.new()
			tube.height=1.
			tube.radial_segments=10
			tube.rings=0
			tube.top_radius=.047 if collar else .027
			tube.bottom_radius=tube.top_radius
			var paint:=StandardMaterial3D.new()
			paint.albedo_color=Color("857352" if collar else "282626")
			var mesh:=ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,tube.get_mesh_arrays())
			mesh.surface_set_material(0,paint)
			_hose_mesh[collar]=mesh
		part.mesh=_hose_mesh[collar]
		part.name="Pipe%d_%d"%[e,i]
		add_child(part)
		parts.append(part)
	_ends[e]=parts
	_fit_hose(e)

func _fit_hose(e:int)->void:
	var start:=Vector3(.47,.843,e*(_half-.116))
	var tip:=Vector3(.334,.463,e*(_half-.086))
	if _neighbours.has(e):
		var pair:Array=_neighbours[e]
		if is_instance_valid(pair[0]) and pair[0].is_inside_tree():
			var end:Vector3=to_local(pair[0].to_global(Vector3(.47,.843,float(_links.get(e,-e))*(float(pair[1])-.116))))
			tip=(start+end)*.5-Vector3.UP*.215
	var a:=start
	for i in 8:
		var t:float=(i+1)/8.
		var b:=start.lerp(tip,t)+Vector3(0,-.032,.027*e)*sin(PI*t)
		var y:=(b-a).normalized()
		var x:=y.cross(Vector3.RIGHT).normalized()
		_ends[e][i].transform=Transform3D(Basis(x,y*a.distance_to(b),x.cross(y)),(a+b)*.5)
		a=b

func _process(delta:float)->void:
	var cam:=get_viewport().get_camera_3d()
	if cam:
		var d:=global_position.distance_to(cam.global_position)
		_select(0 if d<85 else (1 if d<310 else 2))
	var scene:=get_tree().current_scene
	var weather:=scene.get_node_or_null("Weather") as WeatherSystem if scene else null
	if weather and weather.model: set_sun_height(weather.model.sun_direction(weather.model.time_hours).y)
	for e in _ends:
		if _level<2 and _neighbours.has(e): _fit_hose(e)
	if _collector and _train and _train.sim:
		var unit:=int(get_meta("unit"))
		var up:=_train.sim.pantograph_up and unit==(6 if _train.sim.travel_sign>0 else 4)
		var target:=1. if up else 0.
		if _raise!=target:
			_raise=move_toward(_raise,target,delta*.45)
			lift(_raise)
	for side:int in _desired:
		if _doors[side]==_desired[side]: continue
		var t:=move_toward(float(_doors[side]),float(_desired[side]),delta/1.7)
		_doors[side]=t
		var leaf:=get_node("DoorL" if side<0 else "DoorR") as Node3D
		leaf.position=Vector3(side*.134*smoothstep(0.,.22,t),0.,(-1 if _cab==1 else 1)*.907*smoothstep(.22,1.,t))

		if _cab==0:
			var other:=get_node("DoorLRear" if side<0 else "DoorRRear") as Node3D
			other.position=Vector3(leaf.position.x,0.,-leaf.position.z)
