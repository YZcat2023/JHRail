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

const Info = preload("res://src/train/body_info.gd")
const FontFace = preload("res://src/ui/noto_sc.gd")

# Noto Sans SC is a TrueType face. Consecutive conic control points have
# an implicit on-curve midpoint. Emit paths, not user-provided XML or SVG text.
static var song: SystemFont

static func lettering(value: String, x: float, y: float, w: float, h: float, serif := false) -> String:
	if value.is_empty(): return ""
	var ts := TextServerManager.get_primary_interface()
	var rid: RID = FontFace.at_weight(700).get_rids()[0]
	if serif:
		if not song:
			song = SystemFont.new()
			song.font_names = PackedStringArray(["SimSun","宋体","Songti SC","Noto Serif CJK SC"])
		rid = song.get_rids()[0]
	var cursor := 0.
	var code := ""
	for ch in value:
		var id := ts.font_get_glyph_index(rid,100,ch.unicode_at(0),0)
		var outline := ts.font_get_glyph_contours(rid,100,id)
		var pts: PackedVector3Array = outline.get("points",PackedVector3Array())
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
	return '<g transform="translate(%s %s) scale(%s %s)">%s</g>'%[x+(w-sx*width)*.5,y+h*.88,sx,h*.01,code]

static func bureau_svg(value: String, serif := false) -> String:
	if not serif and library.inspection_proofs.has(value): return library.marks[value]
	return '<svg xmlns="http://www.w3.org/2000/svg" width="480" height="130" fill="#f0f0e5">'+lettering(value,0,0,480,130,serif)+'</svg>'

static func proof_svg(shared: Dictionary) -> String:
	if not shared.has("inspection") and library.inspection_proofs.has(shared.bureau):
		return library.inspection_proofs[shared.bureau]
	var record: Dictionary = shared.get("inspection",Info.inspection(shared))
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="1100" height="330" fill="#f0f0e5"><path d="M0 157H1100V166H0Z"/>'
	for i in 2:
		svg += lettering(record.dates[2*i],0,216*i,416,114)
		svg += lettering(record.dates[2*i+1],478,24+216*i,342,88)
		svg += lettering(record.places[i],863,11+207*i,237,108)
	return svg+"</svg>"

static func number_svg(number: String, order := false, g := false, t := false, b := false, z := false, door_right := false) -> String:
	prepare()
	var layout: Dictionary = library.layout
	var code: String = library.prefix
	var offset := 0.
	if order:
		var scale_x := minf(1.4,136./(number.length()*layout.advance))
		code = '<svg xmlns="http://www.w3.org/2000/svg" width="142" height="100" viewBox="0 0 142 100"><rect width="142" height="100" fill="#ffffff"/><g fill="#ae2027" transform="translate(71 0) scale(%s 1.4)">'%scale_x
		if t: code = code.replace("#ae2027","#196144")
	elif z:
		code = z_art.prefix.replace('width="538"','width="726"').replace('264 51 538 100','76 51 726 100')
		var cut := code.find(">")+1
		offset = -186. if door_right else 10.
		var class_x := 608 if door_right else 80
		var seat := lettering("一等座车",class_x,58,181,54)
		seat += lettering("YIDENGZUOCHE",class_x,117,181,28)
		code = code.left(cut)+seat+'<g transform="translate(%s 0)">'%offset+code.substr(cut)+'</g>'
	else:
		if g: code = g_art.prefix.replace("#a52d29","#c04439")
		if t: code = t_art.prefix
		if b: code = b_art.prefix
		# +X faces screen-left along +Z. Translate whole groups, never flip type.
		var compact := not (g or t or b)
		var shift := 546 if compact and door_right else 520 if door_right else 30 if compact else 0
		var transform := "translate(%d 37) scale(.65)"%shift if compact else "translate(%d 0)"%shift
		for key in ["class","pinyin"]:
			code = code.replace('<g id="%s">'%key,'<g transform="%s">'%transform)
		offset = -206. if door_right else -56. if compact else 0.
		for key in ["model","suffix"]:
			code = code.replace('<g id="%s">'%key,'<g transform="translate(%s 0)">'%offset)
	for i in number.length():
		var digit: Array = library.digits[number[i]]
		var x: float = (i-(number.length()-1)*.5)*layout.advance if order else layout.firstCenterX+offset+i*layout.advance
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
	if title in ["DirectionBoard","BoardFrame"]: mi.set_meta("direction_board",true)
	parent.add_child(mi,true)

static func end_mark(root: Node3D, title: String, svg: String, width: float, end: int, x: float, y: float, z := 12.754) -> void:
	var mi := MeshInstance3D.new()
	mi.name = title
	if svg.contains("#974622"):
		svg = svg.replace("#974622","#ffffff")
	mi.mesh = sheet(svg,width)
	mi.rotation.y = 0. if end>0 else PI
	mi.position = Vector3(end*x,y,end*z)
	mi.visibility_range_end = 75
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi,true)

# Rectified from the CD side stencil. 25B shares the model baseline, not
# its cap height. The class and pinyin move together towards the nearest door.
static func double_deck_number(number: String, door_right: bool) -> String:
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="1000" height="152" fill="#085792">'
	var seat := 496 if door_right else 0
	var model := 0 if door_right else 555
	var title := "双层硬座车"
	for k in title.length():
		svg += lettering(title[k],seat+82+k*78,0,56,72,true).replace('<path ', '<path stroke="#085792" stroke-width="3.6" stroke-linejoin="round" ')
	svg += lettering("SHUANGCENGYINGZUOCHE",seat,88,504,31)
	svg += '<g transform="translate(%s 0)" fill="none" stroke="#085792" stroke-linejoin="round">'%model
	# Thin, upright single-line railway lettering. The model and suffix are
	# separate paths to keep a visible gap before the variable serial.
	svg += '<path stroke-width="8" d="M44 42 C42 18 7 19 7 40 C7 61 45 52 45 76 C45 100 6 101 4 76 M55 24 L77 60 L98 24 M77 60 V96 M109 27 H150 L109 92 H152"/>'
	svg += '<path stroke-width="3.6" d="M166 72 C166 60 181 60 181 71 C181 77 166 84 166 92 H182 M203 65 H190 L189 77 C208 68 207 99 191 92 L188 88 M211 93 V65 H219 C229 65 229 78 219 78 H211 M219 78 C230 78 230 93 219 93 H211"/>'
	# Reuse the project digit outlines, compressing the advance rather than
	# replacing the editable number with the sample 46781 from the photo.
	svg += '</g><g transform="translate(%s 25) scale(.81 1.08)">'%(model+242)
	for i in number.length():
		var digit: Array = library.digits[number[i]]
		var x: float = 22.5+46.*i-.5*digit[0]
		svg += '<path transform="translate(%s 0)" d="%s"/>'%[x,digit[1]]
	return svg+"</g></svg>"

# BJ photo 345078: the two-line title takes 37% of the stencil.
# The smaller, low 25B suffix ends just before the six variable digits.
static func bj_number(number: String,door_right: bool) -> String:
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="1000" height="132" fill="#974622">'
	var seat := 628 if door_right else 0
	var model := 0 if door_right else 390
	for k in 5:
		svg += lettering(("双层硬座车")[k],seat+55+53*k,4,43,73,true).replace('<path ', '<path stroke="#974622" stroke-width="3.6" stroke-linejoin="round" ')
	svg += lettering("SHUANGCENGYINGZUOCHE",seat,83,369,34)
	svg += lettering("SYZ",model,2,180,114)
	svg += lettering("25B",model+179,56,79,48)
	# Keep existing saved five-digit serials intact instead of inventing a digit.
	var advance := 322.0/number.length()
	for k in number.length():
		var digit: Array = library.digits[number[k]]
		var x: float = model+283.+advance*(k+.5)-.5*digit[0]
		svg += '<path transform="translate(%s 18) scale(1 1.21)" d="%s"/>'%[x,digit[1]]
	return svg+"</svg>"

static func cd_speed() -> String:
	return '<svg xmlns="http://www.w3.org/2000/svg" width="360" height="114" fill="#085792">'+lettering("140",0,0,180,112)+lettering("km/h",181,40,176,66)+"</svg>"

static func install(root: Node3D, body: Dictionary, shared: Dictionary, bogie_offset: float, g := false, t := false, b := false, z := false, double_deck := false, bj := false) -> void:
	var board_data := shared.duplicate()
	for key in ["bureau","inspection","technical_proof","first_order"]:
		board_data.erase(key)
	if root.get_meta("board_data",{}) != board_data:
		_install_board(root,board_data,g,t,b,z,double_deck,bj)
		root.set_meta("board_data",board_data.duplicate(true))
	var signs := [body.number,body.order,shared.bureau,shared.get("inspection"),shared.get("technical_proof",true)]
	if root.get_meta("sign_data",[]) == signs: return
	for child in root.get_children():
		if not child.has_meta("direction_board"): child.free()
	root.set_meta("sign_data",signs.duplicate(true))
	_install_signs(root,body,shared,bogie_offset,g,t,b,z,double_deck,bj)

static func _install_signs(root: Node3D, body: Dictionary, shared: Dictionary, bogie_offset: float, g: bool, t: bool, b: bool, z: bool, double_deck: bool, bj: bool) -> void:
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
	var ink := "#ffffff" if double_deck else "#f5e6a0" if b else "#22262a" if t else "#962f2d" if g else "#f0f0e5"
	var speed: String = t_art.speed if t else g_art.speed if g else marks["限速140kmh"]
	var width := 1.36 if z else 1.31 if b else 1.39 if t else 1.48 if g else 1.34
	var numbers := []
	if bj: ink = "#974622"
	for door_right in [false,true]:
		if bj:
			numbers.append(sheet(bj_number(body.number,door_right),1.79))
		elif double_deck:
			numbers.append(sheet(double_deck_number(body.number,door_right),1.79))
		else:
			numbers.append(sheet(number_svg(body.number,false,g,t,b,z,door_right),width))
	if double_deck: speed = speed.replace("#f0f0e5",ink) if bj else cd_speed()
	var bureau := bureau_svg(shared.bureau,double_deck).replace("#f0f0e5",ink)
	var proof := proof_svg(shared).replace("#f0f0e5",ink) if shared.get("technical_proof",true) else ""
	var order := sheet(number_svg(str(int(body.order)),true,false,t),.202 if t else .142)
	for s in [-1,1]:
		# End wall, not the side sheet. Keep the stencil clear of the vertical
		# cable, ladder rungs and socket housings on both mirrored ends.
		end_mark(root,"Emblem",marks["路徽"].replace("#f0f0e5",ink),.111,s,-1.022 if b or z else -1.183,2.626)
		end_mark(root,"Bureau",bureau,.279,s,-1.022 if b or z else -1.183,2.48)
		# The K-series vertical warning is not part of the B/Z end sheet.
		# In particular it must not overwrite the B inspection dates.
		if g or t:
			end_mark(root,"Warning",marks["双列警示"].replace("#f0f0e5",ink),.151,s,-1.267,2.975,12.895)
		elif not b and not z and not double_deck:
			end_mark(root,"Warning",marks["双列警示"],.132,s,-1.45,1.505)
		for edge in [-1,1]:
			end_mark(root,"EndIndex",ends["1" if s>0 else "2"].replace("#18273A",ink),.038,s,edge*1.433,1.241 if b or z else 1.067)
		if not proof.is_empty():
			end_mark(root,"Proof",marks["技术参数"].replace("#f0f0e5",ink),.285 if b or z else .232,s,-1.025 if b or z else -1.185,2.212)
			end_mark(root,"InspectionProof",proof,.424 if b or z else .516,s,1.115 if b or z or double_deck else 1.199,1.891 if b or z else 2.067)
		for e in [-1,1]:
			var number: Mesh = numbers[int(s*e<0)]
			if double_deck:
				mount(root,"CarNumber",number,s,e*10.67,1.278 if bj else 1.37)
				# On the CD the speed sits below the number, displaced
				# toward the middle of the car, just above the sill.
				if bj: mount(root,"Speed",sheet(speed,.425),s,e*bogie_offset,1.272)
				else: mount(root,"Speed",sheet(speed,.395),s,e*bogie_offset,1.202)
				mount(root,"Order",order,s,e*(7.94 if bj else 11.35),3.625)
				continue
			# G reference 351049: the serial sits over the outboard axle.
			var center: float = e*(10.2 if g else 11.706-.32-width*.5)
			mount(root,"CarNumber",number,s,center,1.472 if z or b else 1.53 if t else 1.413)
			if z:
				mount(root,"Speed",sheet(speed,.414),s,e*bogie_offset,1.073)
				mount(root,"Order",order,s,e*11.423,3.306)
				continue
			if b:
				mount(root,"Order",order,s,e*11.4,3.339)
				mount(root,"Water",sheet(marks["注水口组合"].replace("#f0f0e5",ink),.2),s,e*10.93,1.065)
				continue
			if t:
				mount(root,"Speed",sheet(speed,.32),s,e*bogie_offset,1.105)
				mount(root,"Order",order,s,e*12.404,3.196,1.571)
				mount(root,"Water",sheet(marks["注水口组合"].replace("#f0f0e5",ink),.19),s,e*10.51,1.11)
				continue
			mount(root,"Speed",sheet(speed,.444),s,e*bogie_offset,1.065)
			mount(root,"Order",order,s,e*(11.22 if g else 11.35),3.33 if g else 3.122)
			mount(root,"Water",sheet(marks["注水口组合"],.244),s,e*10.93,1.065)

static func _install_board(root: Node3D, shared: Dictionary, g: bool, t: bool, b: bool, z: bool, double_deck: bool, bj: bool) -> void:
	for child in root.get_children():
		if child.has_meta("direction_board"): child.free()
	var policy := "green_only" if b else "red_default" if g else "" if t or z else "red_blue"
	var board := sheet(Board.svg(Board.service_board(shared,policy)),1.2)
	var raised: bool = shared.mount=="raised"
	# Use the lower edge of the actual opening, not a common centre height.
	# Leave clearance above the metal lip even looking up from the platform.
	var sill := 1.9975 if b else 2.0415 if z else 2.0785 if t else 2.03
	# BJ: align the lower frame above the lower-deck window trim.
	var board_y := 1.497+.82*.5+.048+board.size.y*.5 if bj else 2.040 if double_deck else minf(2.011,sill-.040-board.size.y*.5)
	var frame: BoxMesh
	if raised:
		frame = BoxMesh.new()
		# A thin folded metal return, seated on the 1.555 m side skin.
		frame.size = Vector3(board.size.x+.008,board.size.y+.008,.009)
		var alloy := StandardMaterial3D.new()
		alloy.albedo_color = Color("87857c")
		alloy.metallic = .42
		alloy.roughness = .66
		frame.material = alloy
	for s in [-1,1]:
		if raised: mount(root,"BoardFrame",frame,s,0,board_y,1.555+frame.size.z*.5)
		mount(root,"DirectionBoard",board,s,0,board_y,1.565 if raised else 1.557)
