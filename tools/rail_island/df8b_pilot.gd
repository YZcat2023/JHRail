extends SceneTree
## Rebuild just the two ends of the Rail Island DF8B. Run with --script from the project root.
## Positions in metres, looking at the +Z end. Rotate the complete assembly for -Z.
const MODEL := "res://plugins/vehicles/df8b/lod0.scn"
const LOD := preload("res://plugins/vehicles/df8b/pilot_lod.gd")
const LIVERY := "res://tools/rail_island/df8b_apron.svg"
const FINISH := {
	"apron": ["ffffff", .65, .08], "rim": ["898684", .58, .32],
	"iron": ["483a30", .69, .36], "edge": ["806047", .56, .42],
	"socket": ["261f1b", .82, .15], "rubber": ["242223", .86, .0],
	"red": ["b3362e", .6, .1]
}
const SOLO := ["apron", "cock", "hose", "pilot", "knuckle"]
const MERGED := {"black": 224, "gear": 72, "gearLight": 24}
var materials := {}
var batches := {}
var detail: int
var sides: int

func _initialize() -> void:
	var car := (load(MODEL) as PackedScene).instantiate() as Node3D
	var body := car.get_node("proc-vehicle-cr-df8b") as Node3D
	if car.has_node("PilotFront") and car.has_node("PilotRear"):
		car.get_node("PilotFront").free()
		car.get_node("PilotRear").free()
	else:
		for key in SOLO:
			body.get_node(key).free()
		for key in MERGED:
			if not _strip(body.get_node(key), body.transform, MERGED[key]):
				push_error("Unexpected DF8B donor geometry: " + key)
				car.free()
				quit(1)
				return
	var image := Image.new()
	if image.load_svg_from_string(FileAccess.get_file_as_string(LIVERY)) != OK:
		car.free()
		quit(1)
		return
	image.generate_mipmaps()
	for key in FINISH:
		var m := StandardMaterial3D.new()
		m.resource_name = "DF8B pilot / " + key
		m.albedo_color = Color(FINISH[key][0])
		m.roughness = FINISH[key][1]
		m.metallic = FINISH[key][2]
		m.cull_mode = BaseMaterial3D.CULL_BACK
		if key == "apron":
			m.albedo_texture = ImageTexture.create_from_image(image)
			m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			m.texture_repeat = false
		materials[key] = m
	var levels: Array[ArrayMesh] = []
	for i in 3:
		detail = i
		sides = [16, 10, 6][i]
		_shield()
		_drawgear()
		_air_line()
		_lifter()
		var mesh := ArrayMesh.new()
		mesh.resource_name = "DF8B Pilot LOD%d" % i
		for builder: SurfaceTool in batches.values():
			builder.index()
			builder.commit(mesh)
		batches.clear()
		levels.append(mesh)
		print(mesh.resource_name, " triangles ", mesh.get_faces().size()/3)
	for front in [true,false]:
		var unit := LOD.new()
		unit.name = "PilotFront" if front else "PilotRear"
		unit.levels = levels
		unit.mesh = levels[0]
		unit.rotation.y = PI if front else 0.
		unit.set_meta("lod_level", 0)
		car.add_child(unit)
		unit.owner = car
	var packed := PackedScene.new()
	var status := packed.pack(car)
	if status == OK:
		status = ResourceSaver.save(packed, MODEL, ResourceSaver.FLAG_COMPRESS)
	car.free()
	print("DF8B pilot bake ", error_string(status))
	quit(status)

# The slots, carrier and old release rod share materials with unrelated body parts.
func _strip(part: MeshInstance3D, parent: Transform3D, count: int) -> bool:
	if part.mesh.get_surface_count() != 1: return false
	var xf := parent * part.transform
	var arrays := part.mesh.surface_get_arrays(0)
	var vs: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var kept := PackedInt32Array()
	for i in range(0,idx.size(),3):
		var remove := true
		for j in 3:
			var p := xf * vs[idx[i+j]]
			if p.y >= 1.001 or absf(p.z) <= 9.95: remove = false
		if not remove: kept.append_array(idx.slice(i,i+3))
	if idx.size() - kept.size() != count * 3: return false
	arrays[Mesh.ARRAY_INDEX] = kept
	var clean := ArrayMesh.new()
	clean.resource_name = part.mesh.resource_name
	clean.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	clean.surface_set_material(0,part.mesh.surface_get_material(0))
	part.mesh = clean
	return true

func _batch(key: String) -> SurfaceTool:
	if not batches.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(materials[key])
		batches[key] = st
	return batches[key]

func _face(key: String, pts: Array, outside: Vector3, smooth := []) -> void:
	var st := _batch(key)
	var n: Vector3 = (pts[2]-pts[0]).cross(pts[1]-pts[0]).normalized()
	var flip := n.dot(outside) < 0.
	if flip: n = -n
	for i in range(1,pts.size()-1):
		for j in ([0,i+1,i] if flip else [0,i,i+1]):
			var p: Vector3 = pts[j]
			st.set_normal(n if smooth.is_empty() else smooth[j])
			if key == "apron": st.set_uv(Vector2(.5+p.x/3.072,(1.062-p.y)/.902))
			st.add_vertex(p)

func _box(key: String, center: Vector3, size: Vector3, tilt := 0.) -> void:
	var box := BoxMesh.new()
	box.size = size
	var xf := Transform3D(Basis(Vector3.UP,tilt),center)
	var arrays := box.surface_get_arrays(0)
	var st := _batch(key)
	for i in arrays[Mesh.ARRAY_INDEX]:
		st.set_normal(xf.basis * arrays[Mesh.ARRAY_NORMAL][i])
		st.add_vertex(xf * arrays[Mesh.ARRAY_VERTEX][i])

# Parallel-transport section rings along the centreline; cap only the two open ends.
func _pipe(key: String, path: Array, radius: float, facets := 0) -> void:
	var steps := sides if facets == 0 else facets
	var axis := Vector3.UP
	var prev := []
	var normals := []
	for i in path.size():
		var dir: Vector3 = (path[mini(i+1,path.size()-1)]-path[maxi(i-1,0)]).normalized()
		if absf(dir.dot(axis)) > .99: axis = Vector3.RIGHT if absf(dir.x)<.9 else Vector3.FORWARD
		axis = axis.slide(dir).normalized()
		var ring := []
		var ns := []
		for j in steps:
			var radial := axis.rotated(dir,TAU*j/steps)
			ring.append(path[i]+radius*radial)
			ns.append(radial)
		if i == 0: _face(key,ring,-dir)
		else:
			for j in steps:
				var k := (j+1)%steps
				var shade := [normals[j],normals[k],ns[k],ns[j]] if facets==0 else []
				_face(key,[prev[j],prev[k],ring[k],ring[j]],ns[j]+ns[k],shade)
		if i == path.size()-1: _face(key,ring,dir)
		prev = ring
		normals = ns

func _curve(a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> Array:
	var points := []
	var steps: int = [22,11,5][detail]
	for i in steps+1: points.append(a.bezier_interpolate(b,c,d,float(i)/steps))
	return points

# The nose is slightly swept back. Only the carrier opening interrupts the painted face.
func _skin(x: float,y: float) -> Vector3:
	return Vector3(x,y,10.193-.071*absf(x)-.098*(y-.16))

func _shield() -> void:
	for side: int in [-1,1]:
		var lateral := Vector3.RIGHT*side
		var corners := [_skin(0,.16),_skin(.98*side,.16),_skin(1.44*side,.135),
			_skin(1.525*side,1.062),_skin(.255*side,1.062),_skin(.255*side,.659),_skin(0,.659)]
		var back := Vector3.FORWARD*.029
		var inner := []
		for p: Vector3 in corners: inner.append(p+back)
		inner[2] -= lateral*.03
		inner[3] -= lateral*.03
		for panel in [[0,1,5,6],[1,2,3,4],[1,4,5]]:
			var outer := []
			var inside := []
			for i in panel:
				outer.append(corners[i])
				inside.append(inner[i])
			_face("apron",outer,Vector3.BACK)
			_face("rim",inside,Vector3.FORWARD)
		for j in 6:
			if j==2: continue
			var normal: Vector3 = (corners[j+1]-corners[j]).cross(Vector3.BACK)*side
			_face("rim",[corners[j],corners[j+1],inner[j+1],inner[j]],normal)
		var a: Vector3 = corners[2]
		var b: Vector3 = corners[3]
		var c := Vector3(side*1.53,1.062,9.46)
		var d := Vector3(side*1.451,.135,9.78)
		_face("rim",[a,b,c,d],lateral)
		_face("rim",[inner[2],inner[3],c-lateral*.03,d-lateral*.03],-lateral)
		_face("rim",[c,d,d-lateral*.03,c-lateral*.03],Vector3.FORWARD)
		_face("rim",[a,d,d-lateral*.03,inner[2]],Vector3.DOWN)
		_box("iron",Vector3(.49*side,.152,10.153),Vector3(.982,.017,.088),.071*side)
		_box("rim",Vector3(1.222*side,.138,10.104),Vector3(.49,.031,.144),.071*side)
		if detail<2:
			_box("edge",Vector3(1.222*side,.128,10.173),Vector3(.49,.012,.019),.071*side)
			for x in [1.04,1.205,1.392]:
				var p := Vector3(x*side,.15,10.145-.071*(x-1.22))
				_pipe("iron",[p,p+Vector3.UP*.013],.017,6)

# Tapered casting with clipped corners. Each section is (width,height,z,x offset).
func _casting(key: String, sections: Array, y: float, bevel: float) -> void:
	var last := []
	for section: Vector4 in sections:
		var ring := []
		var x := section.x*.5
		var h := section.y*.5
		var cut := minf(bevel,minf(x,h)*.68)
		for p in [Vector2(-x+cut,-h),Vector2(x-cut,-h),Vector2(x,-h+cut),Vector2(x,h-cut),
			Vector2(x-cut,h),Vector2(-x+cut,h),Vector2(-x,h-cut),Vector2(-x,-h+cut)]:
			ring.append(Vector3(p.x+section.w,p.y+y,section.z))
		if last.is_empty(): _face(key,ring,Vector3.FORWARD)
		else:
			for j in ring.size():
				var k := (j+1)%ring.size()
				var out: Vector3 = (ring[k]-ring[j]).cross(Vector3.BACK)
				_face(key,[last[j],last[k],ring[k],ring[j]],out)
		last = ring
	_face(key,last,Vector3.BACK)

func _drawgear() -> void:
	# Recess and wear plate, upper retainer, shank, fork and movable jaw.
	_box("socket",Vector3(0,.858,10.042),Vector3(.536,.419,.048))
	_box("iron",Vector3(0,.66,10.185),Vector3(.525,.049,.26))
	_box("rim",Vector3(0,1.048,10.16),Vector3(.592,.084,.192))
	for sign_x in [-1,1]:
		_box("iron",Vector3(.245*sign_x,.846,10.131),Vector3(.037,.339,.201))
		if detail < 2:
			for x in [.136,.237]:
				var center := Vector3(x*sign_x,1.047,10.25)
				_pipe("iron",[center,center+Vector3.BACK*.023],.019,6)
	_casting("iron",[Vector4(.195,.191,10.044,0),Vector4(.19,.177,10.482,0),
		Vector4(.339,.281,10.637,.015),Vector4(.378,.335,10.71,.01)],.88,.034)
	_casting("iron",[Vector4(.173,.303,10.66,.112),Vector4(.134,.311,10.786,.153),
		Vector4(.086,.276,10.879,.169),Vector4(.077,.234,10.941,.143)],.88,.023)
	_casting("socket",[Vector4(.19,.268,10.694,0),Vector4(.181,.25,10.763,.012)],.88,.033)
	for sign_y in [-1,1]:
		_casting("iron",[Vector4(.377,.067,10.678,.004),Vector4(.322,.063,10.81,-.028),
			Vector4(.211,.042,10.909,-.079)],.88+.146*sign_y,.017)
	_casting("iron",[Vector4(.134,.218,10.736,-.122),Vector4(.209,.22,10.909,-.1),
		Vector4(.201,.221,10.974,-.094),Vector4(.143,.177,11.,-.09)],.88,.027)
	_pipe("iron",[Vector3(-.117,.68,10.825),Vector3(-.117,1.077,10.825)],.047)
	if detail == 2: return
	_pipe("edge",[Vector3(-.117,1.063,10.825),Vector3(-.117,1.092,10.825)],.057,8)
	_pipe("edge",[Vector3(-.117,.672,10.825),Vector3(-.117,.7,10.825)],.052,8)
	_pipe("socket",[Vector3(.04,.622,10.736),Vector3(.04,.723,10.736)],.037)
	for y in [.831,.927]:
		_box("edge",Vector3(.211,y,10.814),Vector3(.016,.012,.151),.078)
	_box("socket",Vector3(.153,.885,10.933),Vector3(.04,.116,.018),-.22)
	if detail == 0:
		for y in [.813,.943]:
			_box("edge",Vector3(-.089,y,10.999),Vector3(.108,.006,.002))
		for x in [-.19,.19]:
			_pipe("edge",[Vector3(x,.66,10.30),Vector3(x,.66,10.331)],.017,6)
		_pipe("iron",_curve(Vector3(-.119,.696,10.818),Vector3(-.082,.613,10.854),
			Vector3(.015,.629,10.818),Vector3(.04,.654,10.732)),.012)

func _air_line() -> void:
	# Fixed steel run, angle cock, ferrule, hanging rubber hose and gladhand.
	_pipe("iron",[Vector3(0,.781,0),Vector3(0,.781,9.357)],.022)
	_pipe("iron",[Vector3(-.018,.781,9.35),Vector3(.36,.781,9.35)],.022)
	var joint := Vector3(.334,.781,10.235)
	var mouth := Vector3(.279,.701,10.344)
	var tip := Vector3(.045,.272,10.388)
	_pipe("iron",[Vector3(.343,.781,9.34),joint],.022)
	_pipe("iron",[Vector3(.343,.781,10.081),Vector3(.343,.781,10.178)],.078,8)
	_pipe("socket",[joint+Vector3(0,0,-.083),joint],.057,8)
	_pipe("iron",[joint,mouth],.041,8)
	var dir := (mouth-joint).normalized()
	_pipe("rim",[mouth-dir*.047,mouth+dir*.01],.039)
	_pipe("rubber",_curve(mouth,Vector3(.202,.564,10.481),Vector3(.203,.364,10.485),tip),.028)
	var tail := Vector3(-.046,-.035,-.028)
	_pipe("iron",[tip-tail*.45,tip+tail],.043,8)
	_pipe("edge",[tip+tail*.7,tip+tail*1.2],.053,8)
	if detail == 2: return
	_pipe("iron",[joint,Vector3(.363,.845,10.231)],.026)
	_pipe("iron",[Vector3(.345,.867,10.216),Vector3(.413,.796,10.252)],.017)
	_pipe("red",[Vector3(.413,.796,10.252),Vector3(.455,.708,10.275)],.013)
	_pipe("rim",[tip+tail*.84,tip+tail*.84+Vector3(.009,.052,.003)],.015,6)
	if detail == 0:
		for t in [.12,.68]:
			var p: Vector3 = mouth - dir*.049*t
			_pipe("edge",[p,p+dir*.008],.042,10)
		for a in 4:
			var pt := Vector3(.343+.057*cos(a*PI/2.),.781+.057*sin(a*PI/2.),10.175)
			_pipe("rim",[pt,pt+Vector3.BACK*.016],.01,6)

func _lifter() -> void:
	var z := 10.241
	var post := Vector3(-1.102,.744,z)
	_pipe("rim",[post-Vector3.BACK*.223,post-Vector3.BACK*.111],.062)
	_pipe("iron",[post-Vector3.BACK*.156,post],.028)
	_pipe("iron",[post,post+Vector3.DOWN*.058],.014)
	var path := [Vector3(-1.362,.588,z)]
	var count: int = [10,5,3][detail]
	for i in count+1:
		var a := lerpf(PI-.185,PI*.5,float(i)/count)
		path.append(Vector3(-1.301+.041*cos(a),.683+.041*sin(a),z))
	path.append(Vector3(-.561,.724,z))
	path.append(Vector3(-.397,.65,z))
	path.append(Vector3(.021,.639,10.329))
	path.append(Vector3(.04,.646,10.728))
	_pipe("iron",path,.0105)
	_pipe("red",[path[0]+Vector3(.001,.004,0),Vector3(-1.38,.502,z)],.0115)
	if detail < 2:
		_pipe("edge",[Vector3(-1.121,.724,z),Vector3(-1.082,.724,z)],.023)
		_box("iron",Vector3(-.575,.739,10.167),Vector3(.026,.066,.17))
		_box("edge",Vector3(-.575,.71,10.24),Vector3(.048,.013,.033))
