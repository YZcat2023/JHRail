extends RefCounted

const TEXTURES = [preload("cement.png"), preload("brick.png"), preload("nameboard.png")]
const STONE = "aaa596"
const DARK = "302f2c"
const WOOD = "773d2c"
var batches := {}
var origin := Vector3.ZERO
var rain_edges := PackedVector3Array()

func rain_edge(x: float,y: float,z: float,width: float) -> void:
	rain_edges.append(origin+Vector3(x-width*.5,y,z))
	rain_edges.append(origin+Vector3(x+width*.5,y,z))

# One surface per texture. Project in metres so masonry keeps its course height.
func box(x, y, z, w, h, d, tint = STONE, tex = 0, pitch = 0.0, ridge = 0.0):
	if not batches.has(tex):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		batches[tex] = tool
	var st: SurfaceTool = batches[tex]
	var b := BoxMesh.new()
	b.size = Vector3(w,h,d)
	var a := b.get_mesh_arrays()
	var rot := Basis(Vector3.RIGHT,pitch)
	for i in a[Mesh.ARRAY_INDEX]:
		var n: Vector3 = a[Mesh.ARRAY_NORMAL][i]
		var p: Vector3 = a[Mesh.ARRAY_VERTEX][i]
		if ridge and (p.y > 0 or h < .1):
			p.y += ridge*(.5-signf(p.x)*.5*signf(x))
			if n.y: n = Vector3(signf(x)*ridge/w,1,0).normalized()*n.y
		var v := origin + Vector3(x,y,z) + rot*p
		var uv := Vector2(v.z if n.x else v.x, -v.z if n.y else -v.y) / Vector2(2.08,1.16)
		if tex == 2:
			uv = Vector2((p.x+x)/2.24+.5, .005 if p.y > 0 else .995)
		st.set_uv(uv)
		st.set_normal(rot*n)
		st.set_color(Color(tint))
		st.add_vertex(v)

var board_pos := Vector3.ZERO

func board():
	board_pos = origin
	for x in [-1.19,1.19]:
		box(x,1.32,0,.145,2.77,.155,"fffdf6")
		box(x,.27,0,.15,.59,.16,DARK)
		for j in 6:
			box(x,1.74+j*.17,0,.15,.083,.16,"201f20")
	for side in [-1,1]:
		box(side*.56,2.1995,0,1.12,.989,.107,"ffffff",2,0,.164)
	box(0,1.68,0,2.38,.061,.156,"d4cfc5")
	for side in [-1,1]:
		box(side*.649,2.678,0,1.298,.056,.197,"aba698",0,0,.19)
	box(0,1.885,.059,.455,.026,.012,DARK)
	for side in [-1,1]:
		for j in 5: box(side*(.19+.014*j),1.885,.059,.017,.102-.019*j,.012,DARK)

func deck():
	box(0,.09,0,6,.64,5.94,"71695b")
	for i in 8:
		for j in 7:
			box(i*.75-2.625,.45,j*.79-2.605,.743,.09,.782,["b7b4ab","aaa79a","b3b2ab"][(i*5+j*j)%3])
		box(i*.75-2.625,.41,2.78,.742,.17,.49,["938570","817868","998b7d"][i%3])
		for j in 2: box(i*.75-2.625,.085+.16*j,2.966,.743,.155,.07,"655e53")

func fence():
	for y in [.22,1.24]: box(0,y,0,6,.16,.2)
	for i in 20: box(i*.3-2.85,.73,0,.132,.9,.12,"898476")
	for x in [-2.87,2.87]: box(x,.63,0,.26,1.55,.28)

func opening(x, z, door):
	var h := 2.48 if door else 1.55
	var y := 2.69-h/2
	box(x,y,z,1.48,h,.09,WOOD)
	box(x,y,z+.05,1.34,h-.14,.04,"243438")
	for i in [-1,0,1]: box(x+i*.34,y,z+.085,.038,h,.05,WOOD)
	for top in [2.15,2.42]: box(x,top,z+.09,1.4,.04,.048,WOOD)
	if door:
		for side in [-1,1]:
			box(x+side*.34,.61,z+.09,.63,.81,.05,WOOD)
			box(x+side*.34,.61,z+.12,.49,.64,.02,"593526")
			box(x+side*.09,1.16,z+.13,.025,.23,.05,"c1a877")
	else: box(x,1.1,z+.06,1.64,.1,.25)

func hut():
	# Recessed porch, three-sided shell and window counter.
	box(0,.07,0,3.56,.23,3.58,"847768")
	box(0,1.55,-.61,3.32,3.1,2.0,"e4d5ae")
	for side in [-1,1]:
		box(1.56*side,1.56,.99,.21,3.12,1.3,"e6d7b0")
		box(1.56*side,.38,1.01,.23,.76,1.33,"b19264")
		box(1.56*side,1.73,1.01,.235,1.52,.87,"433d30")
		for j in 4: box(1.56*side,1.73,.67+j*.22,.255,1.52,.035,WOOD)
	box(0,2.86,1.52,3.34,.46,.22,"ebdbb5")
	box(-.34,1.39,.41,2.04,2.43,.06,"1c1a15")
	box(.17,.61,.47,1.04,.9,.15,"b3a07d")
	box(.17,1.07,.53,1.13,.09,.33,"78624d")
	for x in [-1.36,-.38,.68]: box(x,1.4,.47,.062,2.46,.082,"68342a")
	for y in [2.16,2.37,2.59]: box(-.34,y,.47,2.07,.045,.08,WOOD)
	for x in [-.88,.14]: box(x,2.37,.47,.036,.43,.05,WOOD)
	box(.14,1.62,.47,.04,1.1,.07,WOOD)
	box(.16,1.68,.47,1.02,.04,.07,WOOD)
	box(1.09,1.44,.48,.52,1.74,.14,"ae9d7e")
	for j in 9: box(1.09,2.09-j*.041,.56,.4,.018,.03,DARK)
	box(0,3.11,0,3.76,.16,3.8,"b6a789")
	box(0,3.31,0,4.02,.116,4.14,"92543c",0,.079)
	box(0,3.117,2.04,4.04,.16,.054,"6e3827")
	rain_edge(0,3.037,2.068,4.04)
	for i in 47: box(i*.086-1.978,3.378,0,.019,.029,4.14,"643a2a",0,.079)
	box(0,.06,1.97,1.96,.12,.42)

func hall():
	box(0,1.91,-.18,20.8,3.82,4.64,"e7d1bf",1)
	box(0,.26,-.18,20.94,.64,4.76,"797264")
	box(0,3.86,0,21.48,.24,5.34,"817c72")
	for i in 8:
		var x := (i-3.5)*2.58
		var door := i in [1,4,6]
		box(x,1.96,2.155,2.36,3.16,.055,"bfb39b" if i in [1,2,4,5] else "dcbaa3",0 if i in [1,2,4,5] else 1)
		opening(x,2.23,door)
		box(x,2.81,2.3,1.86,.15,.29,"988f7f")
		if door: box(x,.085,2.51,1.86,.17,.66)
	for i in 9: box((i-4)*2.58,1.9,2.23,.235,3.8,.34,"908774")
	# Deep concrete canopy with a continuous fascia and exposed transverse ribs.
	box(0,3.48,4.14,24.6,.15,4.41,"98948b",0,-.031)
	box(0,3.63,6.29,24.66,.42,.17,"877f72")
	rain_edge(0,3.42,6.376,24.66)
	box(0,3.85,6.29,24.72,.055,.23,"b8b1a5")
	box(0,3.2,4.96,24.5,.32,.23,"726d63")
	for i in 15:
		var x := (i-7)*1.72
		box(x,3.3,4.15,.16,.25,4.29,"827e74",0,-.031)
		if i%2: continue
		box(x,1.56,4.96,.23,3.12,.27,"655e53")
		box(x,.24,4.96,.36,.48,.42,"746d61")
		box(x,2.98,4.96,.34,.22,.56,"7e776c")
		for side in [-1,1]: box(x,2.92,4.96+.49*side,.17,.19,1.21,"847e70",0,-.58*side)
		box(x,3.33,2.97,.07,.12,.06,DARK)
		box(x,3.19,2.97,1.18,.075,.13,"ede8cc")
	for x in [-4,3.7]:
		for j in 4: box(x,.48,2.68+j*.115,2.35,.07,.1,WOOD)
		for j in 3: box(x,.67+j*.123,2.61,2.35,.1,.06,WOOD)
		for k in [-.88,.88]: box(x+k,.22,2.83,.15,.46,.41,DARK)

func _lettering(mesh: ArrayMesh, info: Dictionary):
	var font := SystemFont.new()
	font.font_names = ["Microsoft YaHei", "Noto Sans CJK SC", "SimHei"]
	font.font_weight = 800
	var ink := StandardMaterial3D.new()
	ink.albedo_color = Color("201f20")
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := [["name","长河碥",0,2.435,1.84,.351], ["pinyin","CHANG HE BIAN",0,2.115,1.84,.143],
		["left","双石桥",-.61,1.885,.64,.169], ["right","大足",.61,1.885,.64,.169]]
	var any_text := false
	for row in rows:
		var line := str(info.get(row[0],row[1])).strip_edges().replace("\n"," ")
		if line.is_empty(): continue
		if row[0] == "name" and line.length() <= 4: line = "　".join(line.split(""))
		var letters := TextMesh.new()
		letters.font = font
		letters.text = line
		letters.font_size = 100
		letters.depth = 0
		letters.curve_step = 2.0
		var bounds := letters.get_aabb()
		if bounds.size.x <= 0 or bounds.size.y <= 0: continue
		var sy := float(row[5])/bounds.size.y
		var sx := minf(float(row[4])/bounds.size.x, sy*1.22)
		var basis := Basis.from_scale(Vector3(sx,sy,1))
		var center := board_pos + Vector3(row[2],row[3],.056)
		st.append_from(letters,0,Transform3D(basis,center-basis*bounds.get_center()))
		any_text = true
	if any_text:
		st.set_material(ink)
		st.commit(mesh)

## board and yard accept {name, pinyin, left, right}. Empty strings hide individual lines.
func build(key: String, info: Dictionary = {}) -> Mesh:
	rain_edges.clear()
	origin = Vector3.ZERO
	batches.clear()
	match key:
		"hall": hall()
		"hut": hut()
		"deck": deck()
		"board": board()
		"fence": fence()
		"yard":
			for i in 8:
				origin = Vector3(i*6-21,0,0)
				deck()
				origin = Vector3(i*6-21,.495,-2.8)
				if i in [0,5,6,7]: fence()
			origin = Vector3(-6,.495,-4.18)
			box(0,-.42,-.65,21.1,.84,3.8,"756f63")
			hall()
			origin = Vector3(9,.495,.55)
			board()
			origin = Vector3(19,.495,-.78)
			hut()
	var mesh := finish_mesh()
	if key in ["board","yard"]: _lettering(mesh,info)
	return mesh

func finish_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if not rain_edges.is_empty():
		mesh.set_meta("rain_eaves", rain_edges.duplicate())
	for id in batches:
		var st: SurfaceTool = batches[id]
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = TEXTURES[id]
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		PropMeshFactory.register_building_surface(mat)
		st.set_material(mat)
		st.index()
		st.generate_tangents()
		st.commit(mesh)
	return mesh
