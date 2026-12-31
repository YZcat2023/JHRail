extends RefCounted
const Board = preload("res://plugins/direction_board/express.gd")
static var library: Dictionary = {}
static var cache: Dictionary = {}

static func prepare() -> void:
	if library.is_empty():
		library = JSON.parse_string(FileAccess.get_file_as_string("res://assets/rail_marks_25.json"))

static func number_svg(number: String, order := false) -> String:
	prepare()
	var layout: Dictionary = library.layout
	var code: String = library.prefix
	if order:
		code = '<svg xmlns="http://www.w3.org/2000/svg" width="142" height="100" viewBox="0 0 142 100"><rect width="142" height="100" fill="#ffffff"/><g fill="#ae2027" transform="translate(71 0) scale(1.4)">'
	for i in number.length():
		var digit: Array = library.digits[number[i]]
		var x: float = (i-(number.length()-1)*.5)*layout.advance if order else layout.firstCenterX+i*layout.advance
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

static func install(root: Node3D, body: Dictionary, shared: Dictionary) -> void:
	prepare()
	var marks: Dictionary = library.marks
	var blue := "#13579c"
	var number := sheet(number_svg(body.number),1.32)
	var bureau := sheet(marks[shared.bureau].replace("#f0f0e5",blue),.52)
	var order := sheet(number_svg(str(int(body.order)),true),.142)
	var board := sheet(Board.svg(shared),1.2)
	var raised: bool = shared.mount=="raised"
	var frame := BoxMesh.new()
	frame.size = Vector3(1.23,.255,.034)
	var alloy := StandardMaterial3D.new()
	alloy.albedo_color = Color("7c8790")
	alloy.metallic = .62
	frame.material = alloy
	for s in [-1,1]:
		if raised: mount(root,"BoardFrame",frame,s,0,1.49,1.572)
		mount(root,"DirectionBoard",board,s,0,1.49,1.590 if raised else 1.558)
		mount(root,"Bureau",bureau,s,s*8.92,1.54)
		mount(root,"Emblem",sheet(marks["路徽"].replace("#f0f0e5",blue),.174),s,s*8.92,3.445)
		mount(root,"Speed",sheet(marks["限速140kmh"].replace("#f0f0e5",blue),.405),s,-s*8.96,1.52)
		if body.get("technical_proof",false):
			mount(root,"InspectionProof",sheet(library.inspection_proofs[shared.bureau].replace("#f0f0e5",blue),.78),s,s*8.15,1.49)
			mount(root,"Proof",sheet(marks["技术参数"].replace("#f0f0e5",blue),.36),s,-s*8.38,1.49)
		for e in [-1,1]:
			mount(root,"CarNumber",number,s,e*10.49,1.543)
			mount(root,"Order",order,s,e*11.35,3.207)
			mount(root,"Warning",sheet(marks["双列警示"],.12),s,e*11.40,2.93)
			mount(root,"Water",sheet(marks["注水口组合"],.244),s,e*10.93,1.065)
