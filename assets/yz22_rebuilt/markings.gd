extends RefCounted

# 22-series stencils are independent of the 25-series artwork.
const Art = preload("yz22_art.gd").SHAPES
const FontFace = preload("res://src/ui/noto_sc.gd")
const Board = preload("res://plugins/direction_board/express.gd")
const Info = preload("res://src/train/body_info.gd")
static var cache: Dictionary = {}
const YELLOW := "#f7da85"
const ROW_CENTER := 1.604
const ROW_HEIGHT := .150
# Vertical ink extents in the source paths, excluding unequal scan margins.
# Scale the complete class/pinyin block and model together with their subscript.
const INK_BOUNDS := {
	"model": Vector2(17,186),
	"class": Vector2(19,252),
	"digit3": Vector2(11,180),
	"digit7": Vector2(11,180),
	"digit9": Vector2(11,180),
	"digit4": Vector2(11,180),
	"digit5": Vector2(11,180),
	"base_model": Vector2(17,186),
}

# Noto Sans SC is a TrueType face. Consecutive conic control points have
# an implicit on-curve midpoint. Emit paths, not user-provided XML or SVG text.
static func lettering(value: String, x: float, y: float, w: float, h: float, fit_ink := false) -> String:
	if value.is_empty(): return ""
	var ts := TextServerManager.get_primary_interface()
	var rid := FontFace.at_weight(780).get_rids()[0]
	var cursor := 0.
	var top := INF
	var bottom := -INF
	var code := ""
	for ch in value:
		var id := ts.font_get_glyph_index(rid,100,ch.unicode_at(0),0)
		var outline := ts.font_get_glyph_contours(rid,100,id)
		var pts: PackedVector3Array = outline.get("points",PackedVector3Array())
		if fit_ink:
			for point in pts:
				top=minf(top,point.y)
				bottom=maxf(bottom,point.y)
		var d := ""
		var first := 0
		for last: int in outline.get("contours",[]):
			var a := pts[first]
			var b := pts[last]
			var origin := a if a.z==1. else b if b.z==1. else (a+b)*.5
			d += "M%.2f %.2f"%[origin.x,origin.y]
			for k in range(first+int(a.z==1.),last+1):
				var p := pts[k]
				if p.z==1.:
					d += "L%.2f %.2f"%[p.x,p.y]
				else:
					var to := pts[k+1] if k<last else origin
					if k<last and to.z==0.: to=(p+to)*.5
					d += "Q%.2f %.2f %.2f %.2f"%[p.x,p.y,to.x,to.y]
			d += "Z"
			first = last+1
		if not d.is_empty(): code += '<path transform="translate(%s 0)" d="%s"/>'%[cursor,d]
		cursor += ts.font_get_glyph_advance(rid,100,id).x+6.
	var width := maxf(1.,cursor-6.)
	var sx := minf(w/width,h*.011)
	if fit_ink and bottom>top:
		var sy := h/(bottom-top)
		return '<g transform="translate(%s %s) scale(%s %s)">%s</g>'%[x+(w-sx*width)*.5,y-top*sy,sx,sy,code]
	return '<g transform="translate(%s %s) scale(%s %s)">%s</g>'%[x+(w-sx*width)*.5,y+h*.88,sx,h*.01,code]


static func _svg(w: int, h: int, color: String, paths: String) -> String:
	return '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" fill="%s" fill-rule="evenodd">%s</svg>'%[w,h,w,h,color,paths]

static func _shape(key: String, x: float, y: float, w: float, h: float) -> String:
	var art: Array = Art[key]
	if INK_BOUNDS.has(key):
		var bounds: Vector2 = INK_BOUNDS[key]
		var sy := h*.92/(bounds.y-bounds.x)
		y+=h*.04-bounds.x*sy
		h=art[1]*sy
	return '<path transform="translate(%s %s) scale(%s %s)" d="%s"/>'%[x,y,w/art[0],h/art[1],art[2]]

static func _stamp(key: String, ink: String) -> String:
	var art: Array = Art[key]
	return _svg(art[0],art[1],ink,_shape(key,0,0,art[0],art[1]))

static func _number(number: String, ink: String) -> String:
	var paths := ""
	for i in number.length():
		var key := "digit"+number[i]
		# The flat-topped 3 is specific to 22B. Repeat it in any position.
		if Art.has(key):
			paths+=_shape(key,i*72.,0.,66.,100.)
		else:
			paths+=lettering(number[i],i*72.-3.,4.,72.,92.,true)
	return _svg(72*number.length(),100,ink,paths)

static func _sheet(svg: String, width: float) -> QuadMesh:
	var key := [svg, width]
	if cache.has(key):
		return cache[key]
	var image := Image.new()
	if svg.is_empty() or image.load_svg_from_string(svg, 2.0) != OK:
		push_error("无法绘制 YZ22 SVG 标记")
		return null
	image.fix_alpha_edges()
	image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = .52
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var mesh := QuadMesh.new()
	mesh.size = Vector2(width, width * image.get_height() / image.get_width())
	mesh.material = material
	if cache.size()>=96: cache.erase(cache.keys()[0])
	cache[key] = mesh
	return mesh

static func _side(root: Node3D, title: String, svg: String, width: float, side: int, z: float, y: float) -> void:
	var mesh := _sheet(svg, width)
	if mesh == null:
		return
	var item := MeshInstance3D.new()
	item.name = title
	item.mesh = mesh
	if title in ["Model","CarNumber","Class"]:
		item.scale.y=ROW_HEIGHT/mesh.size.y
	item.rotation.y = side * PI / 2.0
	item.position = Vector3(side * 1.553, y, z)
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	item.visibility_range_end = 85.0
	root.add_child(item, true)

static func _end(root: Node3D, title: String, svg: String, width: float, end: int, x: float, y: float, depth := 12.052) -> void:
	var mesh := _sheet(svg, width)
	if mesh == null:
		return
	var item := MeshInstance3D.new()
	item.name = title
	item.mesh = mesh
	item.rotation.y = 0.0 if end > 0 else PI
	item.position = Vector3(end * x, y, end * depth)
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	item.visibility_range_end = 75.0
	root.add_child(item, true)


# The two-line label shares the serial's visible height, not its aspect ratio.
# Recover the width from the traced sheet before the transparent margins were fitted.
static func _class_width() -> float:
	var bounds: Vector2 = INK_BOUNDS["class"]
	return ROW_HEIGHT*.92*float(Art["class"][0])/(bounds.y-bounds.x)

static func _boards(root: Node3D, shared: Dictionary) -> void:
	var data := Board.service_board(shared,"green_default")
	var board := _sheet(Board.svg(data),1.2)
	if not board: return
	var raised: bool = shared.mount=="raised"
	# The lower cream bead projects to x=1.561. Clear it on both mounting
	# styles and keep the top of the plate below the sill at 2.074.
	var height := 2.074-.024-board.size.y*.5
	var frame := BoxMesh.new()
	frame.size=Vector3(board.size.x+.010,board.size.y+.010,.014)
	var steel := StandardMaterial3D.new()
	steel.albedo_color=Color("55594c")
	steel.roughness=.66
	frame.material=steel
	for side: int in [-1,1]:
		if raised:
			var rim := MeshInstance3D.new()
			rim.name="BoardFrame"
			rim.mesh=frame
			rim.rotation.y=side*PI*.5
			rim.position=Vector3(side*1.558,height,0)
			rim.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(rim,true)
		var panel := MeshInstance3D.new()
		panel.name="DirectionBoard"
		panel.mesh=board
		panel.rotation.y=side*PI*.5
		panel.position=Vector3(side*(1.567 if raised else 1.563),height,0)
		panel.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(panel,true)

static func install(root: Node3D, body: Dictionary, shared: Dictionary) -> void:
	_boards(root,shared)
	var number := str(body.number)
	var order := str(body.order)
	var dark := int(body.paint)==2
	var ink := "#fff0cb" if dark and body.ac else "#78241e" if dark else YELLOW
	var cream := "#78241e" if dark else "#f3edd6"
	var speed_ink := "#fff0cb" if dark and body.ac else cream
	var model := "model" if body.ac else "base_model"
	var bureau := _svg(420,108,YELLOW,lettering(str(shared.bureau),0,0,420,108))
	var serial := _number(number,ink)
	var plaque := _svg(144,169,"#9f3a20",'<rect width="144" height="169" rx="8" fill="#faf0cc"/>'+lettering(order,6,9,132,151))
	for side: int in [-1,1]:
		for end: int in [-1,1]:
			# Put class next to the vestibule. Model + serial read left to right
			# on either flank, without flipping the glyphs or reversing the digits.
			var z := 9.25*end
			_side(root,"Model",_stamp(model,ink),.428 if body.ac else .351,side,z+side*.345,ROW_CENTER)
			_side(root,"CarNumber",serial,.665,side,z-side*.231,ROW_CENTER)
			_side(root,"Class",_stamp("class",ink),_class_width(),side,end*(9.865+_class_width()*.5),ROW_CENTER)
			_side(root,"Speed",_stamp("speed",speed_ink),.325,side,z-side*.231,1.283)
			_side(root,"Order",plaque,.139,side,end*10.572,3.276)
		_end(root,"Emblem",_stamp("emblem",YELLOW),.113,side,-1.027,2.145)
		_end(root,"Bureau",bureau,.266,side,-1.027,2.033)
		if shared.get("technical_proof",true):
			_end(root,"Proof",_stamp("proof",YELLOW),.304,side,-1.027,1.792)
			var record: Dictionary=shared.get("inspection",Info.inspection(shared))
			var lines := '<path d="M0 104H580V110H0Z"/>'
			for i in 2:
				lines+=lettering(str(record.dates[2*i]),0,115*i,180,88)
				lines+=lettering(str(record.dates[2*i+1]),192,115*i,180,88)
				lines+=lettering(str(record.places[i]),387,115*i,190,88)
			_end(root,"Inspection",_svg(580,216,YELLOW,lines),.326,side,1.027,1.724)
		_end(root,"EndIndex",_stamp("1" if side>0 else "2",YELLOW),.031 if side>0 else .045,side,-1.365,1.248,11.753)
