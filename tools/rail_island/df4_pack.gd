extends SceneTree
## Offline only. See df4_front.py. The baked scene is also its own rebuild input.
const DIR := "res://plugins/vehicles/df4/"
const OUTPUT := DIR + "lod0.scn"
const SHADER := preload("res://plugins/vehicles/df4/pressed_glass.gdshader")
# Donor mesh triangle counts and exclusive ranges. Retain steps, side plates,
# running gear, roof horns and the remaining shared paint.
const CUTS := {
	"paint":[2094,0,1112,1178,1200,1266,1288,1508,1540,1669,1691,1757,1779,1999,2031],
	"roof":[978,368,460,790,882], "pilot":[182,0,51,75,126],
	"stripe":[416,120,212,324,416], "stripeDark":[312,0,312],
	"glass":[284,0,284], "rubber":[340,0,340], "paintDark":[408,0,408],
	"black":[488,0,52,54,74,76,204,232,284,286,306,308,436],
	"rail":[768,0,768],
	"bezel":[176,0,28,44,72,88,116,132,160],
	"lampHead":[296,0,296], "lampRed":[176,0,176], "reflector":[24,0,24],
}

func trim(body: Node3D) -> void:
	for key in CUTS:
		var part: MeshInstance3D = body.get_node(key)
		var src := part.mesh
		var a := src.surface_get_arrays(0)
		var ids: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		if ids.is_empty(): ids = PackedInt32Array(range(a[0].size()))
		var cuts: Array = CUTS[key]
		assert(ids.size() == 3*cuts[0],key)
		for i in range(cuts.size()-2,0,-2):
			ids = ids.slice(0,cuts[i]*3) + ids.slice(cuts[i+1]*3)
		if ids.is_empty():
			part.free()
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in ids:
			st.set_normal(a[Mesh.ARRAY_NORMAL][i])
			st.add_vertex(a[Mesh.ARRAY_VERTEX][i])
		st.index()
		part.mesh = st.commit()
		part.mesh.surface_set_material(0,src.surface_get_material(0))

func finish(key: String, body: Node3D) -> Material:
	if key in ["paint","roof","stripe","pilot"]:
		return body.get_node(key).mesh.surface_get_material(0)
	var glass := {
		# Colour, physical thickness, transmission diffusion, surface roughness, flow.
		"head":["b5c2c9",.010,4.65,.39,.085], "clear":["fffaf3",.005,6.75,.405,.095],
		"ruby":["820711",.005,6.75,.42,.085], "window":["b5cfe4",.008,.065,.088,.047],
	}
	if glass.has(key):
		var g := ShaderMaterial.new()
		var params: Array = glass[key]
		g.resource_name = "DF4_" + key
		g.shader = SHADER
		g.set_shader_parameter("tint",Color(params[0]))
		g.set_shader_parameter("thickness",params[1])
		g.set_shader_parameter("haze",params[2])
		g.set_shader_parameter("polish",params[3])
		g.set_shader_parameter("stretch",params[4])
		g.set_shader_parameter("cab",key=="window")
		g.set_shader_parameter("signal_red",key=="ruby")
		g.set_shader_parameter("marker",key in ["ruby","clear"])
		return g
	var finishes := {
		"lip":["d32918",.16,.35], "blade":["dd301a",.12,.39], "bladeBack":["812016",.12,.44],
		"joint":["791b12",.14,.51], "duct":["542621",.20,.53], "screen":["74332a",.21,.47],
		"radiator":["291f1b",.29,.60], "machinery":["333737",.12,.58], "gasket":["242326",0,.48],
		"fastener":["ad3926",.36,.32], "rail":["d8dad7",.62,.26],
		"seal":["212127",0,.49], "silver":["c9c7c1",.70,.235], "nickel":["fffef9",.22,.24],
		"socket":["353332",.47,.31], "bulb":["fff4d9",.06,.28],
		"polish":["c6c5bc",.69,.235], "plate":["deded6",.25,.325], "steel":["aaaeb1",.59,.3],
		"lining":["51585c",0,.65], "wiper":["35383b",.48,.38], "desk":["263335",0,.57],
	}
	var m := StandardMaterial3D.new()
	var v: Array = finishes[key]
	m.resource_name = "DF4_" + key
	m.albedo_color = Color(v[0])
	m.vertex_color_use_as_albedo = key=="plate"
	m.metallic = v[1]
	m.roughness = v[2]
	if key=="screen":
		var sheet := Image.load_from_file(DIR+"perforations.png")
		sheet.generate_mipmaps()
		m.albedo_texture = ImageTexture.create_from_image(sheet)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		m.alpha_scissor_threshold = .48
	m.set_meta("jhrail_no_vehicle_bump",true)
	return m

func _initialize() -> void:
	bake.call_deferred()

func bake() -> void:
	var args := OS.get_cmdline_user_args()
	var src := args[1] if args.size()>1 else OUTPUT
	var car := (load(src) as PackedScene).instantiate()
	var body: Node3D = car.get_node("proc-vehicle-cr-df4")
	if body.has_node("CabEndA"):
		body.get_node("CabEndA").free()
		body.get_node("CabEndB").free()
		body.get_node("EngineRoom").free()
	else:
		trim(body)
	# ArrayMesh LOD survives the garage's mesh-only copy; per-node visibility
	# ranges do not. Both ends share the same resources and real index buffers.
	install(body,car,args[0].path_join("ends.bin"),["CabEndA","CabEndB"])
	install(body,car,args[0].path_join("sides.bin"),["EngineRoom"])
	finish_scene(car,body)

func install(body: Node3D, car: Node, path: String, names: Array) -> void:
	var opaque := ArrayMesh.new()
	var glass := ArrayMesh.new()
	var totals := [0,0,0]
	var f := FileAccess.open(path,FileAccess.READ)
	while f.get_position()<f.get_length():
		var key := ""
		var pos := PackedVector3Array()
		var normals := PackedVector3Array()
		var levels := {}
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		for i in 3:
			var header := f.get_line().split(" ")
			if i==0: key = header[0]
			assert(key==header[0])
			var size := int(header[1])
			if i>0 and int(header[2])>=arr[Mesh.ARRAY_INDEX].size():
				f.seek(f.get_position()+size*24+int(header[2])*4)
				totals[i] += arr[Mesh.ARRAY_INDEX].size()/3
				continue
			var offset := pos.size()
			pos.append_array(f.get_buffer(size*12).to_vector3_array())
			normals.append_array(f.get_buffer(size*12).to_vector3_array())
			var idx := f.get_buffer(int(header[2])*4).to_int32_array()
			for j in idx.size(): idx[j] += offset
			totals[i] += idx.size()/3
			if i==0: arr[Mesh.ARRAY_INDEX] = idx
			else: levels[[0.,.028,.115][i]] = idx
		arr[Mesh.ARRAY_VERTEX] = pos
		arr[Mesh.ARRAY_NORMAL] = normals
		if key=="plate":
			# Derive soft self-occlusion from the pressed profile. Use one
			# neutral finish, attenuating the recesses only; no stripe map.
			var bounds := AABB(pos[0],Vector3.ZERO)
			for vertex in pos: bounds = bounds.expand(vertex)
			var occlusion := PackedColorArray()
			for vertex in pos:
				var valley := (bounds.get_center().x - vertex.x) / bounds.size.x
				var shade := 1.0 - .17 * smoothstep(-.36,.5,valley)
				occlusion.append(Color(shade,shade,shade))
			arr[Mesh.ARRAY_COLOR] = occlusion
		if key=="screen":
			var uv := PackedVector2Array()
			for v in pos: uv.append(Vector2(v.x,v.y)*7.0)
			arr[Mesh.ARRAY_TEX_UV] = uv
		var material := finish(key,body)
		var mesh := glass if material is ShaderMaterial else opaque
		var index := mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arr,[],levels)
		mesh.surface_set_material(index,material)
		mesh.surface_set_name(index,key)
	print(path," ",totals)
	for end in names:
		var node := Node3D.new()
		node.name = end
		body.add_child(node)
		node.owner = car
		if end=="CabEndB": node.rotation.y = PI
		for mesh in [opaque,glass]:
			var part := MeshInstance3D.new()
			part.name = "Optics" if mesh==glass else "Metalwork"
			part.mesh = mesh
			part.set_meta("lod_level",0)
			if mesh==glass: part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(part)
			part.owner = car

func finish_scene(car: Node,body: Node3D) -> void:
	if not body.has_node("light_l_main"):
		var main := Node3D.new()
		main.name = "light_l_main"
		body.add_child(main)
		main.owner = car
		main.position = Vector3(10.19,4.155,0)
		main.rotation.y = -PI/2
	var scene := PackedScene.new()
	var err := scene.pack(car)
	if err==OK: err = ResourceSaver.save(scene,OUTPUT,ResourceSaver.FLAG_COMPRESS)
	print("DF4 saved ",error_string(err))
	car.free()
	quit(err)
