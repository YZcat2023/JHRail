extends Node3D
## CR400AF first-class head car. One shared seat shell batch, one lining
## batch and one translucent surface per existing window group. Dimensions m.
const FABRIC := Color('9e3430')
const BOLSTER := Color('6a2925')
const IVORY := Color('d8c9ad')
const WALL := Color('c6baa4')
const FLOOR := Color('644938')
const DARK := Color('383638')
const LIGHT_MASK := 1 << 16
static var _saloon: ArrayMesh
static var _cabin: ArrayMesh
static var _panes := {}
static var _tints := {}
var _transmission: ShaderMaterial
var _contrast := -1.0
var _lights: Node3D

class Parts:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var ids: Array[PackedInt32Array] = [PackedInt32Array(),PackedInt32Array(),PackedInt32Array()]

	func panel(a: Vector3,b: Vector3,c: Vector3,d: Vector3, front: Vector3, color: Color, last := 2) -> void:
		var p := vertices.size()
		var n := (c-a).cross(b-a).normalized()
		if n.dot(front)<0.0:
			var temp := d
			d = b
			b = temp
			n = -n
		vertices.append_array(PackedVector3Array([a,b,c,d]))
		for j in 4:
			normals.append(n)
			colors.append(color)
		for level in range(last+1):
			ids[level].append_array(PackedInt32Array([p,p+1,p+2,p,p+2,p+3]))

	# Local X/Y half-extents, z interval. End walls and hidden bottoms are
	# omitted where the trim meets the body, avoiding stacked box meshes.
	func rail(x: float,y: float,w: float,h: float,start: float,stop: float,color: Color,last := 2, caps := false) -> void:
		var a := Vector3(x-w*.5,y-h*.5,start)
		var b := Vector3(x+w*.5,y-h*.5,start)
		var up := Vector3.UP*h
		var z := Vector3.BACK*(stop-start)
		panel(a+up,b+up,b+up+z,a+up+z,Vector3.UP,color,last)
		panel(a,b,b+z,a+z,Vector3.DOWN,color,last)
		panel(a,a+up,a+up+z,a+z,Vector3.LEFT,color,last)
		panel(b,b+up,b+up+z,b+z,Vector3.RIGHT,color,last)
		if caps:
			panel(a,b,b+up,a+up,Vector3.FORWARD,color,last)
			panel(a+z,b+z,b+up+z,a+up+z,Vector3.BACK,color,last)

	func seat(x: float,z: float) -> void:
		# Three widths in the swept back: lumbar, shoulder and headrest.
		var origin := Vector3(x,1.29,z)
		var shape := [Vector3(.245,.37,.095),Vector3(.258,1.015,.188),Vector3(.193,1.165,.203)]
		for i in 2:
			var low: Vector3 = shape[i]
			var high: Vector3 = shape[i+1]
			var a := origin + Vector3(-low.x,low.y,low.z)
			var b := origin + low
			var c := origin + high
			var d := origin + Vector3(-high.x,high.y,high.z)
			var depth := Vector3.BACK*.098
			panel(a,b,c,d,Vector3.FORWARD,FABRIC)
			panel(a+depth,b+depth,c+depth,d+depth,Vector3.BACK,IVORY)
			panel(a,d,d+depth,a+depth,Vector3.LEFT,BOLSTER,1)
			panel(b,c,c+depth,b+depth,Vector3.RIGHT,BOLSTER,1)
			if i==1: panel(d,c,c+depth,d+depth,Vector3.UP,FABRIC,1)
		var front := origin+Vector3(-.244,.416,-.365)
		var width := Vector3.RIGHT*.488
		var back := Vector3.BACK*.48
		panel(front,front+width,front+width+back,front+back,Vector3.UP,FABRIC,1)
		var down := Vector3.DOWN*.109
		panel(front,front+width,front+width+down,front+down,Vector3.FORWARD,BOLSTER,1)
		rail(x,1.478,.295,.37,z-.196,z+.143,DARK,0,true)
		rail(x,2.373,.320,.146,z+.167,z+.215,Color('ebe2d1'),0,true)
		rail(x,2.049,.325,.221,z+.291,z+.309,Color('9c9282'),0,true)

	func bake(label: String) -> ArrayMesh:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = vertices
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_COLOR] = colors
		a[Mesh.ARRAY_INDEX] = ids[0]
		var mesh := ArrayMesh.new()
		mesh.resource_name = label
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a,[],{.030:ids[1],.101:ids[2]})
		var mat := StandardMaterial3D.new()
		mat.resource_name = label
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = .69
		mesh.surface_set_material(0,mat)
		return mesh

static func _seats() -> ArrayMesh:
	var parts := Parts.new()
	# Pairs flank the clear aisle. Keep the vestibule by the -0.87 m door free.
	for z in [-5.84,-4.68,-3.52,-2.36,1.05,2.20,3.35,4.50,5.65,6.80,7.95,9.10]:
		for side: float in [-1.0,1.0]:
			for x in [.546,1.093]: parts.seat(side*x,z)
			for x in [.287,.820,1.357]: parts.rail(side*x,1.902,.055,.078,z-.287,z+.182,IVORY,0,true)
	return parts.bake('AF first class')

static func _lining() -> ArrayMesh:
	var p := Parts.new()
	p.rail(0,1.250,2.90,.08,-6.76,13.10,FLOOR)
	p.rail(0,3.33,1.84,.04,-6.68,13.10,IVORY)
	for side: float in [-1.0,1.0]:
		var inward := Vector3.LEFT*side
		# A swept liner, narrower at the cab bulkhead. The three strips
		# share edges so that there is no line of sight through the ceiling.
		for span in [[-6.68,-5.06,1.335,1.39],[-5.06,-1.63,1.39,1.44],[.05,13.08,1.44,1.44]]:
			var z0: float = span[0]
			var z1: float = span[1]
			var x0: float = side*span[2]
			var x1: float = side*span[3]
			for r in [[0.0,2.64,-.025,2.90,WALL],[-.025,2.90,-.19,3.10,IVORY]]:
				p.panel(Vector3(x0+side*r[0],r[1],z0),Vector3(x1+side*r[0],r[1],z1),
					Vector3(x1+side*r[2],r[3],z1),Vector3(x0+side*r[2],r[3],z0),inward,r[4])
			p.panel(Vector3(x0-side*.19,3.10,z0),Vector3(x1-side*.19,3.10,z1),
				Vector3(side*.92,3.31,z1),Vector3(side*.92,3.31,z0),Vector3.DOWN,IVORY)
		for span in [[-6.64,-1.68],[.10,12.96]]:
			p.rail(side*1.117,2.915,.389,.053,span[0],span[1],IVORY,1,true)
			p.rail(side*.924,2.959,.044,.064,span[0],span[1],Color('8f8373'),0,true)
			p.rail(side*.889,3.277,.052,.045,span[0],span[1],Color('efcf9a'),0,true)
		# Recessed bays, piers and sills. No panels behind the windows.
		for span in [[-6.68,-1.63,1.345,1.801],[.05,13.08,1.44,2.034]]:
			p.rail(side*(span[2]-.012),(1.29+span[3])*.5,.024,span[3]-1.29,span[0],span[1],WALL)
		for span in [[-6.68,-6.36],[-4.817,-4.098],[-2.56,-1.63],[.05,1.84],[3.164,3.87],[5.214,5.91],[7.264,7.95],[9.314,13.08]]:
			var x := side*(1.34 if span[0]<0 else 1.428)
			var y := 1.801 if span[0]<0 else 2.034
			p.rail(x,(2.64+y)*.5,.024,2.64-y,span[0],span[1],IVORY,0,true)
		for z in [-6.65,-1.63,.05,9.88,12.98]:
			var w := .933 if z < -6 else 1.041
			p.rail(side*(.4+w*.5),1.977,w,1.374,z-.03,z+.03,WALL,1,true)
			p.panel(Vector3(.4*side,2.66,z),Vector3((.4+w)*side,2.66,z),Vector3((.92 if z < -6 else 1.39 if z<1 else 1.20)*side,3.31,z),Vector3(.4*side,3.31,z),Vector3.BACK,WALL)
			p.panel(Vector3(.4*side,2.66,z),Vector3((.4+w)*side,2.66,z),Vector3((.92 if z < -6 else 1.39 if z<1 else 1.20)*side,3.31,z),Vector3(.4*side,3.31,z),Vector3.FORWARD,WALL)
		for span in [[-1.64,-1.35],[-.395,.06]]:
			p.rail(1.46*side,2.17,.09,1.82,span[0],span[1],WALL,1,true)
		p.panel(Vector3(.92*side,3.31,-1.63),Vector3(.92*side,3.31,.05),Vector3(1.462*side,3.00,.05),Vector3(1.462*side,3.00,-1.63),Vector3.DOWN,WALL)
		p.rail(1.46*side,3.117,.09,.25,-1.63,.05,WALL,1,true)
		# Cab wall and window sill follow the shrinking nose. Keep the
		# windscreen and the two triangular side lights unobstructed.
		for span in [[-10.94,-10.1,.68,1.03,2.225,2.39],[-10.1,-9.2,1.03,1.15,2.39,2.53],[-9.2,-6.69,1.15,1.335,2.53,2.51]]:
			var x0: float = span[2]*side
			var x1: float = span[3]*side
			var a := Vector3(x0,span[4],span[0])
			var b := Vector3(x1,span[5],span[1])
			p.panel(a,b,Vector3(x1,1.5,b.z),Vector3(x0,1.5,a.z),inward,DARK)
			p.panel(a,b,Vector3(0,b.y-.09,b.z),Vector3(0,a.y-.09,a.z),Vector3.UP,Color("424b51"))
		p.panel(Vector3(.65*side,3.283,-8.67),Vector3(.65*side,3.40,-6.69),Vector3(0,3.44,-6.69),Vector3(0,3.294,-8.67),Vector3.DOWN,DARK)
	p.rail(0,1.275,1.15,.028,9.79,10.06,FLOOR,1,true)
	for z in [-6.65,9.88,12.98]:
		p.rail(0,2.233,.799,1.889,z-.03,z+.03,Color('735a48'),1,true)
	for z in [-6.65,-1.63,.05,9.88,12.98]:
		p.rail(0,3.241,.809,.141,z-.03,z+.03,DARK,1,true)
	# The cab has only the grey console body and visor requested in the photo.
	p.rail(0,1.554,2.03,.081,-10.95,-6.67,DARK)
	p.rail(0,1.89,1.41,.623,-10.94,-10.90,DARK,1,true)
	p.rail(0,1.992,1.588,.705,-10.55,-9.50,Color('555b5f'),2,true)
	p.rail(0,2.355,1.59,.069,-10.35,-9.66,Color('797f83'),1,true)
	p.rail(0,2.413,.89,.087,-10.147,-9.784,Color('4b5358'),0,true)
	p.rail(0,3.190,1.13,.067,-8.80,-8.51,Color('373e41'),2,true)
	p.rail(0,3.132,1.08,.066,-8.764,-8.713,Color('555956'),0,true)
	return p.bake('AF cabin lining')

func _glaze(car: Node3D) -> void:
	preload('apertures.gd').install(car)
	if RenderingServer.get_current_rendering_method()=='forward_plus' and not OS.has_feature('mobile'):
		_transmission = ShaderMaterial.new()
		_transmission.shader = preload('res://plugins/vehicles/cr400af/window_transmission.gdshader')
		_transmission.render_priority = -2
		_transmission.set_shader_parameter("glass_filter",Vector3(.53,.61,.69))
	for node: MeshInstance3D in car.find_children('*','MeshInstance3D',true,false):
		var key := String(node.name)
		if not (key.begins_with('glass') or key in ['screenGlass','cabGlass']): continue
		var cab := key in ['screenGlass','cabGlass']
		if not _tints.has(cab):
			var mat := StandardMaterial3D.new()
			mat.resource_name = 'AF cab safety glass' if cab else 'AF smoked saloon glass'
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(.052,.100,.137,.53) if cab else Color(.040,.077,.109,.69)
			mat.roughness = .087
			mat.metallic_specular = .72
			mat.clearcoat_enabled = true
			mat.clearcoat = .65
			mat.clearcoat_roughness = .08
			_tints[cab] = mat
		# Door glazing already has its own inner face and a perimeter wall.
		if key in ['glass2','glass3']:
			node.set_surface_override_material(0,_tints[false])
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		# Make a separately wound inner pane; do not disable culling.
		var source := node.mesh
		if not _panes.has(source):
			var a := source.surface_get_arrays(0)
			var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var ns: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			var ids: PackedInt32Array = a[Mesh.ARRAY_INDEX]
			var n := vs.size()
			for i in n:
				vs.append(vs[i]-ns[i]*.004)
				ns.append(-ns[i])
			for i in range(0,ids.size(),3):
				ids.append_array(PackedInt32Array([ids[i]+n,ids[i+2]+n,ids[i+1]+n]))
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = vs
			arr[Mesh.ARRAY_NORMAL] = ns
			arr[Mesh.ARRAY_INDEX] = ids
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr)
			mesh.surface_set_material(0,_tints[cab])
			_panes[source] = mesh
		node.mesh = _panes[source]
		if not cab and _transmission:
			var tint := _tints[false].duplicate() as StandardMaterial3D
			tint.next_pass = _transmission
			node.set_surface_override_material(0,tint)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func install(car: Node3D) -> void:
	if car.has_node('AFInterior'): return
	if _saloon == null:
		_saloon = _seats()
		_cabin = _lining()
	var cabin := new()
	cabin.name = 'AFInterior'
	car.add_child(cabin)
	cabin._glaze(car)
	for mesh in [_saloon,_cabin]:
		var n := MeshInstance3D.new()
		n.name = mesh.resource_name
		n.mesh = mesh
		n.layers |= LIGHT_MASK
		cabin.add_child(n)
	cabin._lights = Node3D.new()
	cabin._lights.name = 'SaloonLights'
	cabin.add_child(cabin._lights)
	for z in [-4.40,-.85,1.65,4.63,7.83]:
		var fixture := OmniLight3D.new()
		fixture.position = Vector3(0,2.97,z)
		fixture.light_color = Color('ffe3bd')
		fixture.light_energy = 1.42
		fixture.omni_range = 3.41 if z!=-.85 else 2.26
		fixture.light_cull_mask = LIGHT_MASK
		fixture.light_volumetric_fog_energy = 0.0
		cabin._lights.add_child(fixture)
	cabin.set_sun_height(1.0)

func set_sun_height(height: float) -> void:
	var lit := height<0.0
	if _lights.visible != lit:
		_lights.visible = lit
		if _transmission: _transmission.set_shader_parameter("saloon_lit",lit)
	if not lit or not _transmission or not is_inside_tree(): return
	var cam := get_viewport().get_camera_3d()
	var env := cam.environment if cam and cam.environment else get_world_3d().environment
	var fill := 0.0
	if env and env.ambient_light_source!=Environment.AMBIENT_SOURCE_DISABLED:
		var tint := env.ambient_light_color
		if env.ambient_light_source==Environment.AMBIENT_SOURCE_BG and env.background_mode==Environment.BG_COLOR:
			tint = env.background_color
		fill = tint.srgb_to_linear().get_luminance()*env.ambient_light_energy
	var contrast := 1.0-smoothstep(.015,.15,fill)
	if not is_equal_approx(_contrast,contrast):
		_contrast = contrast
		_transmission.set_shader_parameter("ambient_contrast",contrast)
