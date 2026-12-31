extends RefCounted
const Board = preload("res://plugins/direction_board/express.gd")
static var library: Dictionary = {}
static var z_art: Dictionary = {}
static var b_art: Dictionary = {}
static var t_art: Dictionary = {}
static var g_art: Dictionary = {}
static var ends: Dictionary = {}
static var cache: Dictionary = {}

static func prepare() -> void:
	if library.is_empty():
		ends = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/vehicles/yz25k/end_marks.json"))
		library = JSON.parse_string(FileAccess.get_file_as_string("res://assets/rail_marks_25.json"))

static func number_svg(number: String, order := false, g := false, t := false, b := false, z := false) -> String:
	prepare()
	var layout: Dictionary = library.layout
	# YZ25K / number / class. Retain the V3 glyphs, change block order for this livery.
	var code: String = library.prefix
	code = code.replace('<g id="class">','<g transform="translate(546 37) scale(.65)">')
	code = code.replace('<g id="pinyin">','<g transform="translate(546 37) scale(.65)">')
	code = code.replace('<g id="model">','<g transform="translate(-221 0)">')
	code = code.replace('<g id="suffix">','<g transform="translate(-221 0)">')
	if g and not order: code = g_art.prefix
	if t and not order: code = t_art.prefix
	if b and not order: code = b_art.prefix
	if z and not order: code = z_art.prefix
	if order:
		code = '<svg xmlns="http://www.w3.org/2000/svg" width="142" height="100" viewBox="0 0 142 100"><rect width="142" height="100" fill="#ffffff"/><g fill="#ae2027" transform="translate(71 0) scale(1.4)">'
		if t: code = code.replace("#ae2027","#196144")
	for i in number.length():
		var digit: Array = library.digits[number[i]]
		var x: float = (i-(number.length()-1)*.5)*layout.advance if order else layout.firstCenterX-(0 if g or t or b or z else 220)+i*layout.advance
		x += layout.offsetX.get(number[i],0.) - .5*digit[0]
		code += '<path transform="translate(%s %s)" d="%s"/>' % [x,3 if order else layout.top,digit[1]]
	return code + ("</g>" if order else "") + "</svg>"

static func sheet(svg: String, width: float) -> QuadMesh:
	var key := [svg,width]
	if cache.has(key): return cache[key]
	var image := Image.new()
	if svg.is_empty() or image.load_svg_from_string(svg,2.)!=OK:
		push_error("无法绘制车体 SVG")
		return null
	image.fix_alpha_edges()
	image.generate_mipmaps()
	var paint := StandardMaterial3D.new()
	paint.albedo_texture = ImageTexture.create_from_image(image)
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.roughness = .48
	paint.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var mesh := QuadMesh.new()
	mesh.size = Vector2(width,width*image.get_height()/image.get_width())
	mesh.material = paint
	if cache.size()>=96: cache.erase(cache.keys()[0])
	cache[key] = mesh
	return mesh

static func mount(parent: Node3D, title: String, mesh: Mesh, side: int, z: float, y: float, x := 1.558) -> void:
	if not mesh: return
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.name = title
	mi.rotation.y = side*PI/2
	mi.position = Vector3(side*x,y,z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 160 if title in ["DirectionBoard","BoardFrame"] else 85
	parent.add_child(mi,true)

static func end_mark(root: Node3D, title: String, svg: String, width: float, end: int, x: float, y: float, z := 12.754) -> void:
	var mi := MeshInstance3D.new()
	mi.name = title
	mi.mesh = sheet(svg,width)
	mi.rotation.y = 0. if end>0 else PI
	mi.position = Vector3(end*x,y,end*z)
	mi.visibility_range_end = 75
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi,true)

static func install(root: Node3D, body: Dictionary, shared: Dictionary, bogie_offset: float, g := false, t := false, b := false, z := false) -> void:
	prepare()
	if g and g_art.is_empty():
		g_art = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/vehicles/yz25k/yz25g_marks.json"))
	if t and t_art.is_empty():
		t_art = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/vehicles/yz25k/yz25t_marks.json"))
	if b and b_art.is_empty():
		b_art = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/vehicles/yz25k/yz25b_marks.json"))
	if z and z_art.is_empty():
		z_art = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/vehicles/yz25k/rz25z_marks.json"))
	var marks: Dictionary = library.marks
	var ink := "#f5e6a0" if b else "#22262a" if t else "#962f2d" if g else "#f0f0e5"
	var speed: String = t_art.speed if t else g_art.speed if g else marks["限速140kmh"]
	var number := sheet(number_svg(body.number,false,g,t,b,z),1.16 if z else 1.31 if b else 1.39 if t else 1.48 if g else 1.34)
	var order := sheet(number_svg(str(int(body.order)),true,false,t),.202 if t else .142)
	var policy := "green_only" if b else "red_default" if g else "" if t or z else "red_blue"
	var board := sheet(Board.svg(Board.service_board(shared,policy)),1.2)
	var raised: bool = shared.mount=="raised"
	var frame := BoxMesh.new()
	frame.size = Vector3(1.211,.236,.040)
	var alloy := StandardMaterial3D.new()
	alloy.albedo_color = Color("c4b899")
	alloy.metallic = .62
	frame.material = alloy
	for s in [-1,1]:
		if raised: mount(root,"BoardFrame",frame,s,0,2.011,1.575)
		mount(root,"DirectionBoard",board,s,0,2.011,1.596 if raised else 1.561)
		# End wall, not the side sheet. Keep the stencil clear of the vertical
		# cable, ladder rungs and socket housings on both mirrored ends.
		end_mark(root,"Emblem",marks["路徽"].replace("#f0f0e5",ink),.111,s,-1.022 if b or z else -1.183,2.626)
		end_mark(root,"Bureau",marks[shared.bureau].replace("#f0f0e5",ink),.279,s,-1.022 if b or z else -1.183,2.48)
		# The K-series vertical warning is not part of the B/Z end sheet.
		# In particular it must not overwrite the B inspection dates.
		if g or t:
			end_mark(root,"Warning",marks["双列警示"].replace("#f0f0e5",ink),.151,s,-1.267,2.975,12.895)
		elif not b and not z:
			end_mark(root,"Warning",marks["双列警示"],.132,s,-1.45,1.505)
		for edge in [-1,1]:
			end_mark(root,"EndIndex",ends["1" if s>0 else "2"].replace("#18273A",ink),.038,s,edge*1.433,1.241 if b or z else 1.067)
		if not z and body.get("technical_proof",true):
			end_mark(root,"Proof",marks["技术参数"].replace("#f0f0e5",ink),.285 if b else .232,s,-1.025 if b or z else -1.185,2.212)
			end_mark(root,"InspectionProof",library.inspection_proofs[shared.bureau].replace("#f0f0e5",ink),.424 if b else .516,s,1.115 if b else 1.199,1.891 if b else 2.067)
		for e in [-1,1]:
			if z:
				mount(root,"CarNumber",number,s,e*10.42,1.557)
				mount(root,"Speed",sheet(speed,.414),s,e*bogie_offset,1.073)
				mount(root,"Order",order,s,e*11.423,3.391)
				continue
			if b:
				mount(root,"CarNumber",number,s,e*10.015,1.558)
				mount(root,"Order",order,s,e*11.4,3.415)
				mount(root,"Water",sheet(marks["注水口组合"].replace("#f0f0e5",ink),.2),s,e*10.93,1.065)
				continue
			if t:
				mount(root,"CarNumber",number,s,e*9.98,1.596)
				mount(root,"Speed",sheet(speed,.32),s,e*bogie_offset,1.105)
				mount(root,"Order",order,s,e*12.404,3.218,1.571)
				mount(root,"Water",sheet(marks["注水口组合"].replace("#f0f0e5",ink),.19),s,e*10.51,1.11)
				continue
			mount(root,"CarNumber",number,s,e*(9.78 if g else 10.49),1.472)
			mount(root,"Speed",sheet(speed,.444),s,e*bogie_offset,1.065)
			mount(root,"Order",order,s,e*(11.22 if g else 11.35),3.387 if g else 3.207)
			mount(root,"Water",sheet(marks["注水口组合"],.244),s,e*10.93,1.065)
