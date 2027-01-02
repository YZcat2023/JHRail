extends "res://plugins/vehicles/ss9/locomotive.gd"
## SS9. All visible bodywork is baked. Only suspension/collector,
## lamps and flexible pipe connections change in service.
@export var half_length_m := 10.8
@export var hook_tip_m := 11.146
const HOSE_SEGMENTS := 12
var _links := {}
var _hoses := {}
var _lamp_faces := [[],[],[]]
var _diffuser: StandardMaterial3D
var _glass: ShaderMaterial
var _night := false

func _ready() -> void:
	super()
	# Materials must not share light state across parked and driven units.
	var parts := [$CabWindows,$Canopy,$TwinLamps,$CabInterior]
	if has_node("Clerestory"): parts.append($Clerestory)
	for part: MeshInstance3D in parts:
		for i in part.mesh.get_surface_count():
			var mat := part.mesh.surface_get_material(i) as StandardMaterial3D
			var key := mat.resource_name
			if key.begins_with("Lit"):
				var tier := 2 if key in ["LitRuby","LitRedLens"] else (0 if part == $Canopy else 1)
				var lens := mat.duplicate() as StandardMaterial3D
				part.set_surface_override_material(i,lens)
				_lamp_faces[tier].append(lens)
			elif key == "Diffuser":
				_diffuser = mat.duplicate()
				part.set_surface_override_material(i,_diffuser)
			elif key in ["Glass","Tint"] and RenderingServer.get_current_rendering_method()=="forward_plus":
				if not _glass:
					_glass = ShaderMaterial.new()
					_glass.shader = preload("glass_0006.gdshader")
					_glass.render_priority = -2
				var pane := mat.duplicate() as StandardMaterial3D
				pane.next_pass = _glass
				part.set_surface_override_material(i,pane)
	$CabFixtures.visibility_changed.connect(_sync_cab)
	_sync_cab()
	for end in [-1,1]:
		_make_hose(end)
		_fit_end(end)

func set_exterior_lamp(tier:int, enabled:bool) -> void:
	for mat:StandardMaterial3D in _lamp_faces[tier]:
		mat.emission_enabled = enabled

func set_sun_height(height:float) -> void:
	var dark := height < 0.
	if dark != _night:
		_night = dark
		$CabFixtures.visible = dark
	_sync_cab()

func _sync_cab() -> void:
	if _diffuser: _diffuser.emission_enabled = $CabFixtures.visible
	if _glass:
		_glass.set_shader_parameter("lit",$CabFixtures.visible)
		var env := get_world_3d().environment
		var fill := env.ambient_light_energy if env else 0.
		_glass.set_shader_parameter("ambient",clampf(1.-fill*.6,0.,1.))

func _make_hose(end:int) -> void:
	var joint := Node3D.new()
	joint.name = "Hose%d" % end
	joint.position = Vector3(.47*end,.938,half_length_m*end)
	add_child(joint)
	var rubber := CylinderMesh.new()
	rubber.radial_segments = 10
	rubber.rings = 0
	rubber.top_radius = .029
	rubber.bottom_radius = .029
	rubber.height = 1.
	rubber.material = $TrainPipe.mesh.surface_get_material($TrainPipe.mesh.surface_find_by_name("Seal"))
	for j in HOSE_SEGMENTS+1:
		var body := MeshInstance3D.new()
		if j < HOSE_SEGMENTS:
			body.mesh = rubber
		else:
			var ferrule := rubber.duplicate() as CylinderMesh
			ferrule.top_radius = .055
			ferrule.bottom_radius = .041
			ferrule.material = $TrainPipe.mesh.surface_get_material($TrainPipe.mesh.surface_find_by_name("Worn"))
			body.mesh = ferrule
		joint.add_child(body)
	_hoses[end] = joint

func set_nose_coupled(joined:bool) -> void:
	if not joined: link_end(-1,null)
	elif _hoses.has(-1): _place_hook(-1,true)

func link_end(end:int, other:Node3D, half:=0.) -> void:
	if other: _links[end] = [weakref(other),half]
	else: _links.erase(end)
	if _hoses.has(end): _fit_end(end)

func _place_hook(end:int, joined:bool) -> void:
	var hook := get_node("Knuckle%d"%end) as MeshInstance3D
	# Meet the neighbour at the standard gap midpoint, leaving the
	# drawbox in place. Only extend the shank when the vehicle is coupled.
	var scale_z := global_basis.z.length()
	var extra := (half_length_m+Consist.VEHICLE_GAP_M*.5)/scale_z-hook_tip_m if joined else 0.
	hook.position = Vector3(0,Consist.COUPLER_Y/global_basis.y.length()-.925,extra*end)

func _fit_end(end:int) -> void:
	var joint: Node3D = _hoses[end]
	var peer: Node3D = _links[end][0].get_ref() if _links.has(end) else null
	var paired := is_instance_valid(peer) and peer.is_inside_tree() and not peer.is_queued_for_deletion()
	var tip := Vector3(-.14*end,-.65,.27*end)
	if paired:
		var anchor := peer.to_global(Vector3(-.47*end,.938,-_links[end][1]*end))
		var nominal := joint.global_position
		tip = joint.to_local((nominal+anchor)*.5-Vector3.UP*.419)
	else:
		_links.erase(end)
	if joint.has_meta("tip") and tip.is_equal_approx(joint.get_meta("tip")): return
	joint.set_meta("tip",tip)
	_place_hook(end,paired)
	var sag := Vector3(0,-.096,.056*end)
	var last := Vector3.ZERO
	var neck := tip-(tip-sag*PI).normalized()*.083
	for j in HOSE_SEGMENTS+1:
		var t := float(j+1)/HOSE_SEGMENTS
		var p := neck*t+sag*sin(PI*t) if j<HOSE_SEGMENTS else tip
		var y := (p-last).normalized()
		var x := y.cross(Vector3.RIGHT).normalized()
		joint.get_child(j).transform = Transform3D(Basis(x,p-last+y*.004,x.cross(y)),(p+last)*.5)
		last = p

func _process(delta:float) -> void:
	super(delta)
	for end in _links.keys(): _fit_end(end)
