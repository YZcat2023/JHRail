extends Node3D

# Visible (+X) elevation: centers from the 1770 px body span, in screen order.
# The other flank retains the original atlas until separately documented.
const BOGIE_OFFSET := 9.0
const SIDE_CENTERS := [44,110,179,274,386,498,610,722,834,946,1058,1170,1282,1394,1506,1653,1728]
const DRAPES := [0,0,0,0,0,1,2,0,3,0,2,1,1,3,3,0,0]
const WINDOWS := [[8,16],[29,43],[53,67],[79,102],[111,134],[143,166],[176,199],[208,231],[240,263],[273,296],[306,329],[339,362],[372,395],[405,428],[438,461],[469,483],[496,504]]
const BLUE := "193965"
const RED_G := "b83232"
const ORANGE_G := "e99031"
# On 25G the ochre paint continues up the curved roof, but not onto the end wall.
const CROWN_G := "b18b71"
const CROWN_RISE_G := .135
# Side elevation: 59 px of roof to 179 px of wall. Retain the crown,
# cooling-unit mounting plane and rail datum, not a scaled coach.
# Vertical registration, rail top = 0. At 1770 px / 25.5 m the K sash
# occupies rows 378..450; the blue belt spans 369..456. Keep the
# door infill and saloon openings on those same paint boundaries.
const SASH_LOW := 2.030
const SASH_TOP := 3.070
const SASH_Y := (SASH_LOW+SASH_TOP)*.5
const SASH_H := SASH_TOP-SASH_LOW
const BELT_LOW := 1.950
const BELT_TOP := 3.200
const LOW_EAVE := 3.50
const OLD_EAVE := 3.61
var eave_y: float:
	get: return OLD_EAVE if series in [Series.S,Series.BJ] else LOW_EAVE
const IVORY_G := "e6e5df"
enum Series { K, G, T, B, Z, S, BJ }
var series := Series.K
var is_g: bool:
	get: return series==Series.G

const WHITE := "f4f4ef"
const STEEL := "343942"
const GLASS := "19344985"
const DOOR_GLASS := "7cabbb5e"
const RIM := "bec6cd"
const PROFILE := preload("res://plugins/vehicles/yz25k/window_normal.tres")
const LAMP := "fff2cf"
static var cache := {}
const BAKED_DIR := "res://assets/android_coaches"

static var baked_dir := BAKED_DIR if OS.has_feature("android") else ""

static func mesh_file(key: Variant) -> String:
	return str(key).md5_text() + ".res"
static var side_mask: ImageTexture

static func weathering() -> ImageTexture:
	if not side_mask:
		var src: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/vehicles/yz25k/weathering.json"))
		var image := Image.new()
		image.load_png_from_buffer(Marshalls.base64_to_raw(src.side_mask))
		image.generate_mipmaps()
		side_mask = ImageTexture.create_from_image(image)
	return side_mask

var batches := {}
# Record openings while making the exterior. Reuse these coordinates for
# the saloon lining and for spill, even when the exterior comes from cache.
var _openings: Array[Vector4] = []
var _liners := [{},{},{}]
var interior_batch := false
var gear_batch := false
var hoses := {}

func part(parent: Node3D, title: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = title
	n.position = pos
	parent.add_child(n)
	return n

# Painted weatherproof covers follow the host roof, not bare aluminium.
func roof_enamel() -> Color:
	return Color("c8c6c0" if series==Series.T else "a7adb6")

func surface(color: String, group := "") -> SurfaceTool:
	if is_g:
		if color==BLUE: color=RED_G
		elif color in [WHITE,"183867","244574","2b4b75"]: color=IVORY_G
	var key := color+group
	if not batches.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(color)
		mat.roughness = .38
		if not is_g and color in ["b7c1c9","a2aeb7","a7adb6","858d99","c8c6c0","b6b4ae"]:
			mat.roughness = .81
			mat.metallic_specular = .18
		# Matte, dusted castings; leave the polished damper rod distinct.
		var bg_cast := gear_batch and series in [Series.B,Series.G,Series.S,Series.BJ] and color in [BG_STEEL,BG_EDGE,BG_SHADOW,BG_PLANK,BG_WIRE,"59544e","37342f"]
		if bg_cast:
			mat.roughness = .86
			mat.metallic_specular = .17
		if group=="window_reveal":
			mat.resource_name = "WindowRevealAluminium"
			mat.metallic = .43
			mat.roughness = .42
		if color == RIM:
			mat.normal_enabled = true
			mat.normal_texture = PROFILE
			mat.texture_repeat = false
			mat.vertex_color_use_as_albedo = true
			mat.metallic = .32
			mat.roughness = .31
		var equipment := color in [AC_ALLOY,COWL,"979792"] or group in ["fairing","lid"] or (series in [Series.S,Series.BJ] and color=="a7adb6" and group=="")
		if equipment:
			mat.resource_name = "RoofEquipment"
			mat.albedo_color = roof_enamel()
			mat.metallic = .035
			mat.roughness = .79
			mat.metallic_specular = .19
		elif color in [ALLOY,IRON,PISTON]:
			mat.metallic = .58
			mat.roughness = .27 if color==PISTON else .55
		if color in [RUBBER,STEEL]:
			mat.roughness = .84
		if color in [GLASS,DOOR_GLASS]:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = .12
		if color == LAMP:
			mat.emission_enabled = false
			mat.emission = Color(color)
		if equipment or group in ["coach_paint","paint_break","belt_panel","skin","rounded_deck","crown","vault"] or (series in [Series.T,Series.B,Series.Z,Series.S,Series.BJ] and group=="door_panel") or color in ["c8c6c0",CROWN_G,"c38d4e","ba864a","173354",RED_G,ORANGE_G,IVORY_G,BLUE,WHITE,"bd2637","a7adb6",AC_ALLOY]:
			mat.set_meta("jhrail_vehicle_paint",true)
			var def := {"surface_group":"vehicle"}
			var style := SurfaceNormalManager.describe_style(def)
			if not style.is_empty():
				def.normal_strength = .70 * style.strength
				SurfaceNormalManager.apply_to_material(mat,def,false,"vehicle")
		if color!=LAMP and not interior_batch and group not in ["liner","end_lining"]:
			PropMeshFactory.attach_grime(mat,true)
			if mat.next_pass is ShaderMaterial:
				var strength := .31
				if mat.has_meta("jhrail_vehicle_paint") or group=="fairing":
					var roof := group in ["crown","vault","rounded_deck"]
					var fitting := equipment or color in ["a2aeb7","b7c1c9"]
					var eave := 4.059 if series in [Series.S,Series.BJ] else eave_y
					var centers := roof_centers()
					var units := Vector2.ZERO if series==Series.B else Vector2(centers[0],centers[1])
					if series==Series.BJ and (roof or fitting):
						mat.next_pass.set_shader_parameter("bj_roof",true)
					mat.next_pass.set_shader_parameter("coach_finish",Vector4(eave,units.x,units.y,1. if roof else 2. if fitting else 0.))
					mat.next_pass.set_shader_parameter("local_weathering",true)
					mat.next_pass.set_shader_parameter("local_mask",weathering())
					mat.next_pass.set_shader_parameter("local_extent",Vector4(-12.75,0,25.5,4.5))
				if bg_cast:
					strength = .38 if color in [BG_PLANK,"59544e"] else .26
				elif gear_batch:
					strength = .055 if color in [HUB,PISTON,"635e58"] else .135
				elif color in [FRAME,IRON,LINK,STEEL,RUBBER,ALLOY]:
					strength = .16
				mat.next_pass.set_shader_parameter("grime_strength",strength)
		if group in ["crown","vault"]:
			_roof_finish(mat)
		if group=="skin":
			# Keep the paint atlas on UV1. Use a separate local-space
			# normal so the pressed sheets do not stretch over 25.5 m.
			var noise := FastNoiseLite.new()
			noise.seed = 25
			noise.frequency = .018
			noise.fractal_octaves = 2
			noise.fractal_gain = .24
			var relief := noise.get_seamless_image(512,512,false,false,.15,true)
			relief.convert(Image.FORMAT_RGBA8)
			relief.bump_map_to_normal_map(1.8)
			relief.generate_mipmaps()
			mat.normal_enabled = true
			# Flat UV1 normal: relief comes exclusively from local triplanar UV2.
			var flat := Image.create(2,2,false,Image.FORMAT_RGBA8)
			flat.fill(Color(.5,.5,1.))
			mat.normal_texture = ImageTexture.create_from_image(flat)
			mat.detail_enabled = true
			mat.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
			mat.detail_blend_mode = 3
			mat.detail_normal = ImageTexture.create_from_image(relief)
			# Local projection follows the coach and moving leaves; 64 texels/m on all axes.
			mat.uv2_triplanar = true
			mat.uv2_world_triplanar = false
			mat.uv2_triplanar_sharpness = 4.
			mat.uv2_scale = Vector3.ONE / 8.
			mat.normal_scale = .70
			mat.albedo_texture = paint_skin()
			mat.texture_repeat = true
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			mat.resource_name = "CoachSkin"
		st.set_material(mat)
		batches[key] = st
	return batches[key]

func paint_skin() -> Texture2D:
	return null

const JOINT_PITCH := 1.208
static var joint_normal: ImageTexture
static var joint_color: ImageTexture

# A shallow valley: the negative-Z shoulder faces +Z, the far one -Z.
# UV1 follows the longitudinal axis. Existing enamel microtexture stays on UV2.
func _roof_finish(mat: StandardMaterial3D) -> void:
	if not joint_normal:
		var bump := Image.create(512,4,false,Image.FORMAT_RGB8)
		var albedo := Image.create(512,4,false,Image.FORMAT_RGB8)
		for i in 512:
			var t := (i+.5-256.)*JOINT_PITCH/512./.008
			var profile := exp(-t*t)
			var slope := Vector2(-.86*t*profile,1.).normalized()
			var tint := 1.-.32*profile
			for j in 4:
				bump.set_pixel(i,j,Color(.5+.5*slope.x,.5,.5+.5*slope.y))
				albedo.set_pixel(i,j,Color(tint,tint,tint))
		bump.generate_mipmaps()
		albedo.generate_mipmaps()
		joint_normal = ImageTexture.create_from_image(bump)
		joint_color = ImageTexture.create_from_image(albedo)
	mat.normal_enabled = true
	mat.normal_texture = joint_normal
	mat.albedo_texture = joint_color
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.resource_name = "RecessedRoof"

func roof_vertex(st: SurfaceTool,p: Vector3,n: Vector3) -> void:
	st.set_normal(n)
	st.set_tangent(Plane(Vector3.BACK,1.))
	st.set_uv(Vector2(.5+p.z/JOINT_PITCH,.5+p.x*.25))
	st.add_vertex(p)

func box(c: String,x: float,y: float,z: float,w: float,h: float,l: float) -> void:
	var m := BoxMesh.new()
	m.size = Vector3(w,h,l)
	surface(c).append_from(m,0,Transform3D(Basis.IDENTITY,Vector3(x,y,z)))

# U crosses the frame from exterior lip to glazing gasket. V follows the rim.
# The same tangent-space profile works on both sides and on the divider.
func rim_quad(st: SurfaceTool, side: int, outer: Vector2, next: Vector2,
		inner: Vector2, next_inner: Vector2, u0: float, u1: float, divider := false) -> void:
	var n := Vector3(side,0,0)
	var points := [outer,next,inner,next_inner]
	var colors := [Color.WHITE,Color.WHITE,Color.WHITE,Color.WHITE]
	if series==Series.T: colors.fill(Color("38434d"))
	if u0 > .5:
		colors.fill(Color("343b43"))
	var order := [0,1,2,2,1,3] if side > 0 else [0,2,1,2,3,1]
	for i in order:
		var q: Vector2 = points[i]
		var dir: Vector2 = (points[2+i%2]-points[i%2]).normalized()
		st.set_normal(n)
		st.set_tangent(Plane(Vector3(0,dir.y,dir.x),1.0))
		st.set_uv(Vector2(u0 if i<2 else u1,0.0 if i%2==0 else 1.0))
		st.set_uv2(Vector2(0. if divider else 1.,0.))
		st.set_color(colors[i])
		st.add_vertex(Vector3(side*(1.564 if series in [Series.T,Series.B] else 1.558),q.y,q.x))

func window_trim(side: int, z: float, width: float, split: bool, lod: int,
		height := SASH_H, depth := .058, center_y := SASH_Y, radius := .0) -> void:
	if lod==0:
		_openings.append(Vector4(side,center_y,z,width))
	var st := surface(RIM)
	depth = minf(depth,width*.14)
	if radius<=0.: radius = KG_RADIUS+WINDOW_INSET
	var center := Vector2(z,center_y)
	var half := Vector2(width,height)*.5
	# The silver trim must follow the exact corner samples of the B opening.
	var arc_steps: int = [8,4,2][lod] if series in [Series.B,Series.K,Series.G] else (4 if lod==0 else 1)
	var outer := PackedVector2Array()
	var inside := PackedVector2Array()
	for corner in 4:
		var sign_xy := Vector2(1 if corner in [0,3] else -1,1 if corner<2 else -1)
		var origin := center + sign_xy*(half-Vector2.ONE*radius)
		for j in arc_steps+1:
			var axis := Vector2.from_angle((corner+float(j)/arc_steps)*PI*.5)
			outer.append(origin+axis*radius)
			inside.append(origin+axis*(radius-depth))
	for i in outer.size():
		var j := (i+1)%outer.size()
		var a := outer[i].lerp(inside[i],.72)
		var b := outer[j].lerp(inside[j],.72)
		rim_quad(st,side,outer[i],outer[j],a,b,0,.72)
		rim_quad(st,side,a,b,inside[i],inside[j],.72,1)
	if split or is_g:
		var left := z-width*.5+depth
		var right := z+width*.5-depth
		var seam := center_y+(.161 if is_g or series==Series.T else -.019)
		rim_quad(st,side,Vector2(left,seam),Vector2(right,seam),
				Vector2(left,seam+.038),Vector2(right,seam+.038),0,1,true)

const AC_ALLOY := "a7a8a5"
const ALLOY := "a1a8b0"
const WINDOW_ALUMINIUM := "bdc1c4"

func window_reveal() -> SurfaceTool:
	return surface(WINDOW_ALUMINIUM,"window_reveal")
const IRON := "504d49"
const RUBBER := "26262a"
const PISTON := "93948e"

# Cylinder axis follows the two mount points; retain right-handed bases.
func rod(c: String, a: Vector3, b: Vector3, radius: float, sides := 10) -> void:
	var y := (b-a).normalized()
	var x := y.cross(Vector3.RIGHT if absf(y.x)<.9 else Vector3.UP).normalized()
	var m := CylinderMesh.new()
	m.height = a.distance_to(b)
	m.top_radius = radius
	m.bottom_radius = radius
	m.radial_segments = sides
	m.rings = 0
	surface(c).append_from(m,0,Transform3D(Basis(x,y,x.cross(y)),(a+b)*.5))

# Smooth swept tube for helical springs and flexible hoses.
func tube(c: String, path: PackedVector3Array, r: float) -> void:
	var st := surface(c,"sweep")
	var old := PackedVector3Array()
	var old_norm := PackedVector3Array()
	var axis := Vector3.UP if absf((path[1]-path[0]).normalized().x)>.9 else Vector3.RIGHT
	for i in path.size():
		var tangent := (path[mini(i+1,path.size()-1)]-path[maxi(0,i-1)]).normalized()
		axis = axis.slide(tangent).normalized()
		var ring := PackedVector3Array()
		var normals := PackedVector3Array()
		for k in 6:
			var n := axis.rotated(tangent,TAU*k/6)
			ring.append(path[i]+r*n)
			normals.append(n)
		if i:
			for k in 6:
				for j in [0,2,1,1,2,3]:
					var q: int = (k+j%2)%6
					st.set_normal(old_norm[q] if j<2 else normals[q])
					st.add_vertex(old[q] if j<2 else ring[q])
		old = ring
		old_norm = normals

# Sweep a single U-shaped rail. Tangents at the four arc endpoints are exact.
func grab(a: Vector3,b: Vector3,out: Vector3,depth: float,r: float,bend: float,lod: int) -> void:
	var st := surface(ALLOY,"grab")
	var along := (b-a).normalized()
	var binormal := along.cross(out).normalized()
	var count := 10 if lod==0 else 6
	var steps := 8 if lod==0 else 4
	var path := [a]
	var dirs := [out]
	for turn in 2:
		var center := (a+along*bend if turn==0 else b-along*bend)+out*(depth-bend)
		for i in steps+1:
			var t := (turn+float(i)/steps)*PI*.5
			path.append(center+bend*(out*sin(t)-along*cos(t)))
			dirs.append(out*cos(t)+along*sin(t))
	path.append(b)
	dirs.append(-out)
	for j in path.size()-1:
		for k in count:
			for idx in [0,2,1,1,2,3]:
				var m: int = j+idx/2
				var n := binormal.rotated(dirs[m],TAU*(k+idx%2)/count)
				st.set_normal(n)
				st.add_vertex(path[m]+n*r)
	for mount in [a,b]:
		rod(ALLOY,mount-out*.004,mount+out*.014,r*1.48,10)

# Extrude an end-capped YZ profile for a pressed side plate.
func plate(c: String, x: float, thickness: float, points: PackedVector2Array) -> void:
	var st := surface(c,"pressed")
	var ids := Geometry2D.triangulate_polygon(points)
	for side in [-1,1]:
		var n: Vector3 = Vector3.RIGHT*side
		for j in range(0,ids.size(),3):
			var tri := [points[ids[j]],points[ids[j+1]],points[ids[j+2]]]
			if (tri[1]-tri[0]).cross(tri[2]-tri[0])*side<0:
				tri.reverse()
			for q in tri:
				st.set_normal(n)
				st.add_vertex(Vector3(x+side*thickness*.5,q.y,q.x))
	var center := Vector2.ZERO
	for q in points: center+=q
	center/=points.size()
	for j in points.size():
		var a := points[j]
		var b := points[(j+1)%points.size()]
		var axis := Vector3(0,b.y-a.y,b.x-a.x)
		var n := axis.cross(Vector3.RIGHT).normalized()
		var mid := (a+b)*.5-center
		var flip := n.dot(Vector3(0,mid.y,mid.x))<0
		for idx in ([0,2,1,2,3,1] if flip else [0,1,2,2,1,3]):
			var q := a if idx<2 else b
			st.set_normal(-n if flip else n)
			st.add_vertex(Vector3(x+(idx%2-.5)*thickness,q.y,q.x))

const FRAME := "292727"
const LINK := "46413d"
const HUB := "78716a"

# Axle centres and wheel webs come from running_gear.json. The original longitudinal
# webs occupy |x|=.830..1.028 and end at |z|=1.841. The spring plank hangs below.
# Radius profile swept about the vertical axis. Keep a flat clamping ring,
# a narrow neck and a broad lower roll instead of a stack of cylinders.
func air_spring(x: float, lod: int) -> void:
	var axis := Vector3(x,0,0)
	var n: int = [32,16,8][lod]
	var shape := PackedVector2Array([Vector2(.265,-.184),Vector2(.356,-.15),Vector2(.421,-.108),
		Vector2(.452,-.053),Vector2(.458,.006),Vector2(.443,.05),Vector2(.384,.099),
		Vector2(.362,.131),Vector2(.368,.192)])
	if lod==0:
		var dense := PackedVector2Array()
		for i in shape.size()-1:
			dense.append(shape[i])
			dense.append(shape[i].cubic_interpolate(shape[i+1],shape[maxi(0,i-1)],shape[mini(i+2,shape.size()-1)],.5))
		dense.append(shape[-1])
		shape = dense
	elif lod==2:
		shape = PackedVector2Array([shape[0],shape[2],shape[4],shape[6],shape[8]])
	var skin := surface("332e2b","spring_roll_%s"%x)
	for i in shape.size():
		var tangent := (shape[mini(i+1,shape.size()-1)]-shape[maxi(i-1,0)]).normalized()
		for j in n:
			var angle := TAU*j/n
			var radial := Vector3(cos(angle),0,sin(angle))
			skin.set_normal(radial*tangent.y-Vector3.UP*tangent.x)
			skin.add_vertex(axis+radial*shape[i].x+Vector3.UP*shape[i].y)
			if i>0:
				var a := (i-1)*n+j
				var b := (i-1)*n+(j+1)%n
				for k in [a,b,a+n,b,b+n,a+n]: skin.add_index(k)
	rod("453c34",axis+Vector3.UP*.188,axis+Vector3.UP*.319,.454,n)
	rod("332f2b",axis-Vector3.UP*.242,axis-Vector3.UP*.179,.343,n)
	rod(FRAME,axis+Vector3.UP*.314,axis+Vector3.UP*.374,.257,n)

func suspension(side: int, lod: int) -> void:
	var out := Vector3.RIGHT*side
	var n := 20 if lod==0 else 10
	var face := side*1.17
	var arm := "413a34"
	var housing := "54493e"
	var spring_x := side*.979
	air_spring(spring_x,lod)
	box(arm,spring_x,-.258,0,.437,.073,.794)
	for e in [-1,1]:
		var z: float = e*1.25
		var web := PackedVector2Array()
		for q in [Vector2(.06,.318),Vector2(.605,.349),Vector2(1.378,.349),
				Vector2(1.56,.303),Vector2(1.56,.253),Vector2(1.382,.206),
				Vector2(.914,.206),Vector2(.841,.176),Vector2(.666,.019),
				Vector2(.47,-.083),Vector2(.06,-.088)]:
			web.append(Vector2(q.x*e,q.y))
		plate(arm,side*.929,.198,web)
		# Projecting upper seat over a single short coaxial spring.
		box(arm,side*1.065,.284,z,.38,.149,.348)
		box("594e43",side*1.256,.286,z,.012,.139,.278)
		rod(FRAME,Vector3(face,.138,z),Vector3(face,.213,z),.081,n)
		if lod==0:
			var coil := PackedVector3Array()
			for k in 31:
				var theta := TAU*k/12
				coil.append(Vector3(face+.089*cos(theta),.134+.00271*k,z+.089*sin(theta)))
			tube("736353",coil,.0145)
		# Axle box: cast arch, tapered cheeks, lower semicircle and stepped cap.
		var shape := PackedVector2Array()
		for q in [Vector2(-.206,.082),Vector2(-.13,.119),Vector2(-.047,.14),
				Vector2(.05,.14),Vector2(.135,.119),Vector2(.209,.082),
				Vector2(.188,.026),Vector2(.188,-.053)]:
			shape.append(Vector2(z+q.x,q.y))
		var arc_steps := 12 if lod==0 else 6
		for k in range(1,arc_steps+1):
			var t := k*PI/arc_steps
			shape.append(Vector2(z+.188*cos(t),-.053-.186*sin(t)))
		shape.append(Vector2(z-.205,.007))
		plate(housing,side*1.113,.298,shape)
		var axle := Vector3(side*1.256,-.048,z)
		rod(arm,axle-out*.41,axle-out*.204,.159,n)
		rod("453e37",axle,axle+out*.059,.119,n)
		rod("716252",axle+out*.055,axle+out*.115,.094,n)
		rod("887660",axle+out*.114,axle+out*.124,.081,n)
		# Trailing arm to the inner pivot, plus the outboard vertical damper.
		var pin := Vector3(side*1.138,.039,e*.614)
		var link := PackedVector2Array()
		for q in [Vector2(.529,.087),Vector2(.66,.118),Vector2(.917,.081),Vector2(1.133,.066),
				Vector2(1.115,-.072),Vector2(.81,-.054),Vector2(.655,-.087),Vector2(.546,-.04)]:
			link.append(Vector2(q.x*e,q.y))
		plate(arm,side*1.047,.171,link)
		rod("4e443b",pin-out*.241,pin+out*.123,.099,n)
		rod("3e352e",pin+out*.122,pin+out*.14,.078,n)
		box(arm,side*1.117,-.055,z+e*.213,.174,.054,.152)
		var damper := Vector3(side*1.114,-.046,e*1.499)
		rod("84705e",damper,damper+Vector3.UP*.309,.031,n)
		rod("39332f",damper+Vector3.UP*.048,damper+Vector3.UP*.236,.054,n)
		for h in [.029,.25]:
			var foot: Vector3 = damper+Vector3.UP*h
			rod("5d5043",foot,foot+Vector3.UP*.029,.052,n)
		if lod==0:
			for h in [.066,.199]:
				var collar: Vector3 = damper+Vector3.UP*h
				rod("675747",collar,collar+Vector3.UP*.008,.056,n)
	# The two cheeks are asymmetric, mirrored across the vehicle centre.
	var outer := side*1.398
	var pivot := Vector3(side*1.204,.04,side*.614)
	var clevis := Vector3(outer,-.154,side*.423)
	rod("514537",pivot,clevis,.075,n)
	box(arm,side*1.375,-.154,side*.395,.151,.149,.128)
	var tab := PackedVector2Array()
	for q in [Vector2(.238,.178),Vector2(.441,.178),Vector2(.441,-.266),
			Vector2(.356,-.266),Vector2(.356,-.046),Vector2(.324,.057)]:
		tab.append(Vector2(-side*q.x,q.y))
	plate("514638",outer,.069,tab)
	box(arm,side*1.26,.155,-side*.345,.279,.054,.181)
	var a := Vector3(outer,-.154,-.38)
	var b := Vector3(outer,-.154,.38)
	rod("b8a58d",a,b,.024,n)
	for e in [-1,1]:
		var tip := Vector3(outer,-.154,e*.334)
		rod(HUB,tip-Vector3.BACK*e*.047,tip+Vector3.BACK*e*.032,.032,n)
		if lod==0:
			rod(PISTON,tip,tip+Vector3.BACK*e*.014,.035,n)

func bogie_cradle(level: int) -> void:
	# Three longitudinal ties sit inside the paired trapezoidal brake hangers.
	for x in [-.23,0.,.23]:
		box(LINK,x,-.139,0,.078,.09,1.24)
	for end in [-1,1]:
		var z: float = end*.587
		box(FRAME,0,.213,z,1.93,.21,.182)
		box(STEEL,0,.024,z,1.72,.105,.15)
		for side in [-1,1]:
			box(LINK,.789*side,.064,z,.1,.229,.176)
			var mount := Vector3(side*.767,-.024,z)
			var shoe := Vector3(side*.722,-.075,end*.708)
			rod(HUB,mount,shoe,.05,8)
			box(LINK,shoe.x,shoe.y,shoe.z,.128,.218,.06)
			var pin := Vector3(side*.356,-.142,z)
			rod(IRON,pin-Vector3.UP*.059,pin+Vector3.UP*.196,.052,10)
			if level==0:
				rod(HUB,pin-Vector3.UP*.064,pin-Vector3.UP*.033,.078,12)
				var lever := PackedVector3Array()
				for q in [Vector2(.236,.49),Vector2(.28,.63),Vector2(.358,.675),Vector2(.503,.624),Vector2(.548,.703),Vector2(.557,.828)]:
					lever.append(Vector3(side*q.x,-.151,end*q.y))
				tube("716b60",lever,.018)
				rod(HUB,lever[-1]-Vector3.UP*.038,lever[-1]+Vector3.UP*.035,.034,8)
				rod(LINK,lever[-1],Vector3(side*.711,-.092,end*.714),.021,8)
				rod(LINK,lever[0],pin,.023,8)
				rod(HUB,lever[-1],Vector3(side*.557,.086,end*.828),.019,8)
				rod(LINK,Vector3(side*.557,.086,end*.828),Vector3(side*.67,.086,z),.031,8)
		for outer in [false,true]:
			var y := -.304 if outer else -.253
			var x := .918 if outer else .57
			var offset: float = end*(.321 if outer else .425)
			var path := PackedVector3Array()
			for q in [Vector2(-x,.146),Vector2(-x,y+.147),Vector2(-x+.085,y+.031),Vector2(-x+.16,y),
					Vector2(x-.16,y),Vector2(x-.085,y+.031),Vector2(x,y+.147),Vector2(x,.146)]:
				path.append(Vector3(q.x,q.y,offset))
			tube("655f56",path,.026 if outer else .021)
			if not outer:
				for side in [-1,1]:
					rod(IRON,path[0 if side<0 else -1],Vector3(side*x,.146,z),.031,8)
	for side in [-1,1]:
		box(FRAME,side*.91,-.282,0,.101,.07,.782)
		box(LINK,side*.91,-.277,0,.351,.064,.182)
		if level==0:
			for z in [-.308,.308]:
				rod(HUB,Vector3(side*.91,-.342,z),Vector3(side*.91,-.303,z),.046,8)

func stripes(side: int) -> void:
	var st := surface(WHITE,"stripe")
	for e in [-1,1]:
		for u in [167,197,233,276,327,385]:
			var z: float = e*(10.29-(u-167)*.0048)
			for i in ([0,1,2,2,1,3] if side*e>0 else [0,2,1,2,3,1]):
				st.set_normal(Vector3(side,0,0))
				st.add_vertex(Vector3(side*1.559,1.88-.180*(i/2),z-e*(.065*(i%2)+.106*(i/2))))
		# Half-height red line from the last slash to the door.
		for i in ([0,1,2,2,1,3] if side*e>0 else [0,2,1,2,3,1]):
			var t: float = i/2
			var z: float = 10.282 if i%2==0 else 10.237-.053*t
			st.set_normal(Vector3(side,0,0))
			st.add_vertex(Vector3(side*1.56,1.791-.091*t,z*e))


# A door panel with a real aperture. Local +Z faces the platform / gangway;
# front and inside returns meet a recessed pane rather than a solid backing.
func glazed_panel(origin: Vector3, normal: Vector3, panel: Vector2, opening: Vector2,
		radius: float, depth: float, offset: float, paint: String, level: int) -> void:
	var right := Vector3.UP.cross(normal)
	var frame := surface(paint,"door_panel")
	var bead := surface(RUBBER,"door_reveal")
	# Only fixed side lights have a deep aluminium return. Preserve the
	# two thin rubber lips and both faces of the seal on actual doors.
	var reveal := window_reveal() if absf(origin.x)>1.4 and absf(origin.z)<11.7 else bead
	var glass := surface(DOOR_GLASS,"door_glass")
	var steps: int = [8,4,2][level]
	var outer := PackedVector3Array()
	var rim := PackedVector3Array()
	var lip := PackedVector3Array()
	var center := origin+Vector3.UP*offset
	var h := opening*.5
	var seal := .024 if opening.x>.4 else .019
	var front := normal*depth*.5
	var sill := normal*(depth*.5+.007)
	for corner in 4:
		var sign2 := Vector2(1 if corner in [0,3] else -1,1 if corner<2 else -1)
		for k in steps+1:
			var t := PI*.5*(corner+float(k)/steps)
			var v := Vector2(cos(t),sin(t))
			var pivot := sign2*(h-Vector2.ONE*radius)
			var a := pivot+v*radius
			var b := pivot+v*(radius-seal)
			var edge := v/maxf(absf(v.x),absf(v.y))
			var q := pivot+(panel*.5-sign2*pivot-Vector2(0,sign2.y*offset))*edge
			outer.append(center+right*q.x+Vector3.UP*q.y)
			rim.append(center+right*a.x+Vector3.UP*a.y)
			lip.append(center+right*b.x+Vector3.UP*b.y)
	for k in outer.size():
		var nxt := (k+1)%outer.size()
		var tangent := (outer[nxt]-outer[k]).normalized()
		var inward := normal.cross((lip[nxt]-lip[k]).normalized())
		roof_quad(frame,outer[k]+front,outer[nxt]+front,outer[k]-front,outer[nxt]-front,tangent.cross(normal))
		roof_quad(reveal,lip[k]+sill,lip[nxt]+sill,lip[k]-sill,lip[nxt]-sill,inward)
		for face in [-1,1]:
			var f: Vector3 = front*face
			var g: Vector3 = sill*face
			var n: Vector3 = normal*face
			if face>0:
				panel_exterior(frame,outer[k]+f,outer[nxt]+f,rim[k]+f,rim[nxt]+f,n)
			else:
				roof_quad(frame,outer[k]+f,outer[nxt]+f,rim[k]+f,rim[nxt]+f,n)
			roof_quad(bead,rim[k]+f,rim[nxt]+f,lip[k]+g,lip[nxt]+g,(n-inward*.29).normalized())
			for p in ([center,lip[nxt],lip[k]] if face>0 else [center,lip[k],lip[nxt]]):
				glass.set_normal(n)
				glass.add_vertex(p+n*.004)

# Liveries that cross an aperture may split its outer skin, never the glass or seal.
func panel_exterior(frame: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3) -> void:
	roof_quad(frame,a,b,c,d,normal)

# Gangway: rear wall flange, recessed side panel, pressure pad and threshold.
# Geometry is mirrored about the coach centre, never via a negative node scale.
const FLANGE := "77726b"
const BELLOWS := "242223"
const PAD := "373434"

func gangway_cheek(end: int, side: int, level: int) -> void:
	var out := Vector3.BACK*end
	# The rear flange overlaps the end sheet at 12.7505. A rolled return
	# supports the vertical lip from behind, rather than a floating flat bar.
	box(FLANGE,side*.623,2.30,end*12.767,.198,2.572,.038)
	box("66605a",side*.705,2.30,end*12.802,.035,2.572,.058)
	box(BELLOWS,side*.562,2.35,end*12.961,.118,2.104,.388)
	box("484446",side*.496,2.346,end*12.977,.018,2.088,.359)
	# The movable pressure pads are anchored on this fixed backing.
	box(PAD,side*.567,2.319,end*13.113,.202,2.032,.046)
	# Contoured lower shoe ties the pressure pad to the outer edge of the tread.
	box("46413e",side*.553,1.282,end*13.103,.149,.105,.307)
	box(FRAME,side*.54,1.189,end*12.914,.154,.119,.28)
	if level==2: return
	# One recessed black channel, with short transverse webs between returns.
	box("38342f",side*.641,2.353,end*12.887,.046,2.112,.151)
	box("605952",side*.663,2.35,end*12.976,.052,2.114,.032)
	box("17171a",side*.625,2.353,end*13.051,.018,2.102,.12)
	for y in [1.332,1.773,2.216,2.658,3.101,3.39]:
		box("4d4944",side*.65,y,end*13.046,.037,.026,.133)
	# The small painted junction box sits on the outer flange. Its downlead
	# runs into a stepped ferrule, not through the adjacent gangway face.
	var x := side*.766
	box(FLANGE,side*.733,2.751,end*12.783,.132,.189,.053)
	box("244574",x,2.751,end*12.869,.145,.158,.142)
	if level==0:
		box("2b4b75",x,2.751,end*12.945,.135,.148,.012)
	var lower := Vector3(x,1.263,12.847*end)
	var upper := Vector3(x,2.678,12.847*end)
	rod("504137",lower,upper,.023,10)
	rod("50453b",lower-Vector3.UP*.214,lower,.039,10)
	rod("71665a",lower,lower+Vector3.UP*.076,.047,10)
	rod("665b51",lower-Vector3.UP*.062,lower,.043,10)
	box("544d46",side*.741,1.087,end*12.811,.095,.109,.1)
	box(FLANGE,side*.681,1.115,end*12.89,.048,.225,.237)
	if level==0:
		for y in [1.321,1.902,2.487]:
			box(FLANGE,side*.741,y,end*12.824,.081,.025,.043)
			rod("8b806e",Vector3(x,y-.011,end*12.847),Vector3(x,y+.011,end*12.847),.03,10)
		for y in [1.114,1.417,1.986,2.524,3.053,3.511]:
			var boss := Vector3(side*.685,y,end*12.785)
			rod("989085",boss,boss+out*.013,.012,6)

func _single_end_door(s: int, level: int, paint: String, edge: String) -> void:
	# One clear light across the centreline, without the K-series centre seal.
	var out := Vector3.BACK*s
	glazed_panel(Vector3(0,2.28,s*12.756),out,Vector2(.88,1.94),
		Vector2(.568,.889),.063,.108,.314,paint,level)
	if level<2:
		for x in [-.409,.409]:
			box(edge,x,2.28,s*12.817,.032,1.902,.022)
		box(IRON,s*.332,2.055,s*12.82,.042,.127,.024)
		var a := Vector3(s*.331,2.085,s*12.829)
		rod(ALLOY,a,a+out*.04,.016,8)
		rod(ALLOY,a+out*.04,a+out*.04-Vector3.RIGHT*s*.121,.012,8)

func end_door(s: int, level: int) -> void:
	box(RUBBER,0,2.28,s*12.785,.014,1.94,.04)
	for leaf in [-1,1]:
		var x: float = leaf*.221
		glazed_panel(Vector3(x,2.28,s*12.756),Vector3.BACK*s,
			Vector2(.438,1.94),Vector2(.356,1.055),.049,.14,.276,"77776c",level)
		box(ALLOY,x,1.973,s*12.843,.175,.024,.041)

func end_side_wall(side: int, end: int, _level: int) -> void:
	box(end_paint(),side*.995,(.982+eave_y)*.5,end*12.71,1.11,eave_y-.982,.081)

func end_details(s: int, level: int) -> void:
	var wall := end_paint()
	var z := s*12.71
	# Split the original end wall AND its rubber backing around the opening.
	for side in [-1,1]:
		end_side_wall(side,s,level)
		box(RUBBER,side*.53,2.31,s*12.77,.18,2.18,.04)
	box(wall,0,1.146,z,.88,.328,.081)
	box(wall,0,(3.25+eave_y)*.5,z,.88,eave_y-3.25,.081)
	box(RUBBER,0,3.325,s*12.77,.88,.15,.04)
	end_door(s,level)
	box(RUBBER,0,3.717,s*12.842,1.52,.255,.202)
	box(FRAME,0,3.608,s*13.113,.818,.129,.127)
	for k in [-1,1]:
		var anchor := Vector3(.196*k,3.661,s*12.931)
		rod(FRAME,anchor,anchor+Vector3.BACK*s*.215,.041,10)
		if level==0:
			for j in 5:
				var q := anchor+Vector3.BACK*s*j*.039
				rod("373536",q,q+Vector3.BACK*s*.024,.074,12)
	# Full-depth head lining closes the corners between the two side cheeks.
	box(BELLOWS,0,3.411,s*12.975,1.306,.15,.428)
	# Close the reveal below the upper head mounting plate, behind the rubber roll.
	box("29282a",0,3.536,s*12.891,1.35,.115,.257)
	box("484446",0,3.329,s*12.976,.993,.014,.358)
	# The head roll is a separate deformable mesh, seated on the lining.
	box(PAD,0,3.486,s*13.161,1.36,.212,.057)
	box(BELLOWS,0,3.328,s*13.159,1.306,.036,.064)
	for edge in [-1,1]:
		gangway_cheek(s,edge,level)
		if level<2 and series not in [Series.B,Series.Z]:
			end_socket(s,edge,false,level)
	if level<2 and series not in [Series.B,Series.Z,Series.BJ,Series.S]:
		box(wall,-s*1.267,2.974,s*12.81,.334,.496,.14)
	box(STEEL,0,.88,s*13.033,.21,.24,.68)
	box(IRON,0,.88,s*13.36,.35,.23,.13)
	# Gangway landing: folded front apron with a central coupler relief.
	box(IRON,0,1.274,s*13.04,1.21,.08,.498)
	box(IRON,0,1.206,s*13.265,1.21,.061,.048)
	for side in [-1,1]:
		box(IRON,side*.489,1.136,s*13.265,.232,.081,.048)
		var cheek := surface(IRON,"apron")
		var verts := [Vector3(side*.373,1.095,s*13.289),Vector3(side*.373,1.176,s*13.289),
				Vector3(side*.303,1.176,s*13.289)]
		for idx in ([0,2,1] if side==s else [0,1,2]):
			cheek.set_normal(Vector3.BACK*s)
			cheek.add_vertex(verts[idx])
	if level==0:
		# Staggered raised tread and fasteners batched into the platform.
		var tread := surface("77736c","tread")
		for row in 6:
			for k in 15:
				var x := (k-7)*.076+.016*(row%2)
				var pos := Vector3(x,1.318,s*(12.85+row*.077))
				var dx := Vector3.RIGHT*.012
				var dz := Vector3.BACK*.024
				var corners := [pos+dx,pos+dz,pos-dx,pos-dz]
				for h in 4:
					var a: Vector3 = corners[h]-Vector3.UP*.005
					var b: Vector3 = corners[(h+1)%4]-Vector3.UP*.005
					tread.set_normal((b-pos).cross(a-pos).normalized())
					for point in [pos,a,b]:
						tread.add_vertex(point)
		for row in 2:
			for k in 15:
				var stud := Vector3((k-7)*.08,1.203+row*.064,s*13.286)
				rod("77736c",stud,stud+Vector3.BACK*s*.009,.009,6)
	roof_unit(s,level)
	if level<2:
		end_fittings(s,level)

# Electrical insertion is independent of the train pipe and the coupling.
# Only the selected lower fitting swaps meshes; the coach cache stays shared.
static var socket_meshes := {}
var sockets := {}

func set_lower_plug(end: int, side: int, inserted: bool) -> void:
	var key := Vector2i(end,side)
	var node: Node3D = sockets[key]
	for lod in 2:
		var variant := Vector4i(end,side,lod,int(inserted))
		if not socket_meshes.has(variant):
			batches.clear()
			end_socket(end,side,true,lod,inserted)
			var mesh := ArrayMesh.new()
			for st in batches.values():
				st.commit(mesh)
			socket_meshes[variant] = mesh
		node.get_child(lod).mesh = socket_meshes[variant]

func add_lower_socket(end: int, side: int) -> void:
	var node := part(self,"Socket_%d_%d"%[end,side],Vector3.ZERO)
	sockets[Vector2i(end,side)] = node
	for lod in 2:
		var mi := MeshInstance3D.new()
		mi.name = "LOD%d"%lod
		mi.visibility_range_begin = 0 if lod==0 else 55
		mi.visibility_range_end = 55 if lod==0 else 160
		node.add_child(mi)
	set_lower_plug(end,side,false)


func end_socket(s: int, side: int, lower: bool, level: int, inserted := false) -> void:
	var out := Vector3.BACK*s
	var up := Vector3.UP
	var across := Vector3.RIGHT
	var wall := Vector3(side*(.985 if lower else 1.208),1.085 if lower else 1.52,s*12.747)
	var nose := wall+out*(.157 if inserted else .114)
	var count := 18 if level==0 else 10
	var casting := "726b61"
	var trim := "918778"
	rod(IRON,wall,wall+out*.027,.115,count)
	rod(RUBBER,wall+out*.027,wall+out*.042,.098,count)
	rod(casting,wall+out*.042,nose-out*(.037 if inserted else 0.),.094 if inserted else .087,count)
	var pivot := nose+up*.001
	if inserted:
		var stem := nose-out*.052
		var axis := (up+out*.408).normalized()
		var cap := stem+axis*.102
		# The inserted plug casting has a tapered neck, two raised cheeks and
		# a narrow recessed slot. Keep the top ring distinct from the upper lid.
		rod(casting,stem-up*.048,cap,.077,count)
		var boot := CylinderMesh.new()
		boot.top_radius = .077
		boot.bottom_radius = .048
		boot.height = .109
		boot.rings = 0
		boot.radial_segments = count
		surface(casting).append_from(boot,0,Transform3D(Basis.IDENTITY,stem-up*.067+out*.016))
		rod("38332f",nose+out*.022-up*.046,nose+out*.057+up*.049,.009,8)
		rod(IRON,cap,cap+axis*.012,.086,count)
		rod(trim,cap+axis*.012,cap+axis*.023,.084,count)
		rod(RUBBER,cap+axis*.023,cap+axis*.024,.061,count)
		var lip := TorusMesh.new()
		lip.inner_radius = .057
		lip.outer_radius = .078
		lip.rings = count
		lip.ring_segments = 6
		surface(trim).append_from(lip,0,Transform3D(Basis(Quaternion(up,axis)),cap+axis*.026))
		var neck := stem+out*.012
		rod(casting,neck-up*.035,neck-up*.13,.060,count)
		rod(IRON,neck-up*.119,neck-up*.158,.048,count)
		rod(trim,neck-up*.151,neck-up*.166,.043,count)
		var lead := PackedVector3Array()
		for j in 9:
			var t := j/8.0
			lead.append(neck-up*(.161+.245*t)+out*(.059*t*t))
		tube(RUBBER,lead,.029)
		for flank in [-1,1]:
			var rib: Vector3 = nose+across*flank*.038
			rod(casting,rib-up*.084-out*.002,rib+up*.062+out*.046,.032,count)
			rod(IRON,rib+across*flank*.014,pivot+across*flank*.088,.023,8)
		if level==0:
			var bridge := cap+axis*.024
			for sign_x in [-1,1]:
				var stud: Vector3 = bridge+across*sign_x*.052
				rod(IRON,stud,stud+axis*.034,.009,8)
				rod(trim,stud,stud+axis*.012,.014,8)
			rod(IRON,bridge+axis*.034-across*.052,bridge+axis*.034+across*.052,.008,8)
	else:
		rod(IRON,nose,nose+out*.009,.093,count)
		rod(trim,nose+out*.009,nose+out*.022,.091,count)
		rod(casting,nose+out*.022,nose+out*.029,.076,count)
		pivot+=up*.014
		if level==0:
			var hinge := nose+up*.091
			rod(IRON,hinge-across*.039,hinge+across*.039,.014,10)
			box(casting,hinge.x,hinge.y-.014,hinge.z,.035,.049,.052)
			rod(IRON,nose+out*.058-across*.079+up*.012,nose+out*.058+across*.079+up*.012,.009,8)
	# Folded wire latch, both ends seated on the side trunnions.
	var offset := out*.123-up*.167
	var spread := .089
	for u in [-1,1]:
		var lug: Vector3 = pivot+across*spread*u
		var knee := lug+out*.073-up*.017
		rod(IRON,lug-across*.024,lug+across*.024,.018,8)
		rod(trim,lug,knee,.009,8)
		rod(trim,knee,lug+offset,.009,8)
		if level==0:
			rod(PISTON,lug+across*.022*u,lug+across*.031*u,.011,6)
	rod(trim,pivot+offset-across*.095,pivot+offset+across*.095,.009,8)

func end_fittings(s: int, level: int) -> void:
	var x := -s*.976
	var out := Vector3.BACK*s
	var base := Vector3(x,1.52,12.815*s)
	rod(IRON,base,base+Vector3.UP*2.125,.023)
	var bend := base+Vector3(-s*.114,-.174,0)
	rod(IRON,base,bend,.023)
	rod(IRON,bend,bend-Vector3.UP*.43,.023)
	for h in [1.62,2.16,2.89,3.49]:
		var anchor := Vector3(x,h,12.741*s)
		rod(STEEL,anchor,anchor+out*.076,.03)
		rod(ALLOY,anchor+out*.074,anchor+out*.074+Vector3.UP*.026,.032)
	if series in [Series.S,Series.BJ]:
		if series==Series.BJ:
			pass # BJ ladder is paired with the per-car cabinet in BodyOptions.
		return
	box("183867",-s*1.267,2.974,s*12.884,.342,.503,.015)
	for h in [2.813,3.142]:
		rod(PISTON,Vector3(-s*1.428,h-.036,s*12.896),Vector3(-s*1.428,h+.036,s*12.896),.012,8)
	for h in ([1.16,1.83,2.063,3.476,3.77,4.025] if is_g else [1.16,1.83,2.063,3.476]):
		var rail_x := .89 if h>3.61 else 1.38
		grab(Vector3(-s*rail_x,h,s*12.747),Vector3(-s*(rail_x-.218),h,s*12.747),out,.106,.013,.041,level)

# Single shared RGBA tile per grille style; opaque border and punched openings.
static var vent_maps := {}
# Seven complete rows, with a half-pitch stagger and uncut end slots.
# Half-texel centres give both outer rows the same painted margin.
static func _side_slots() -> ImageTexture:
	var mask := Image.create(1024,192,false,Image.FORMAT_RGBA8)
	mask.fill(Color.WHITE)
	for row in 7:
		var stagger := row%2
		var cy := 15+row*27
		for col in range(16-stagger):
			var cx := 32+stagger*32+col*64
			for dy in range(-7,7):
				for dx in range(-26,26):
					var corner := maxf(0.,absf(dx+.5)-19.)
					if corner*corner+(dy+.5)*(dy+.5)<=49.:
						mask.set_pixel(cx+dx,cy+dy,Color(1,1,1,0))
	mask.generate_mipmaps()
	return ImageTexture.create_from_image(mask)

func vent_surface(style: String) -> SurfaceTool:
	if style=="slots" and not vent_maps.has(style):
		vent_maps[style] = _side_slots()
	if batches.has(style):
		return batches[style]
	if not vent_maps.has(style):
		# Match the 654 x 1230 mm aperture; equal texel pitch on both axes.
		var fine := style=="perforated"
		var size := Vector2i(384,720) if fine else (Vector2i(512,96) if style=="slots" else Vector2i(256,256))
		var img := Image.create(size.x,size.y,false,Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		for y in range(6,size.y-6):
			for x in range(6,size.x-6):
				var hole := false
				if fine:
					var dx := (x+5*((y/10)%2))%10-5
					var dy := y%10-5
					hole = dx*dx+dy*dy<=10 and abs(y-360)>5
				else:
					hole = y%12<7 and abs(x-128)>5 and y%85>4
				if hole:
					img.set_pixel(x,y,Color(1,1,1,0))
		img.generate_mipmaps()
		vent_maps[style] = ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = vent_maps[style]
	if style=="slots":
		mat.resource_name = "HVACSideSlots"
		mat.texture_repeat = false
	mat.albedo_color = roof_enamel().darkened(.16 if style=="perforated" else .055)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	## Preserve area coverage when subpixel holes merge in the mip chain.
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA if style=="perforated" else BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = .5
	mat.metallic = .10
	mat.roughness = .73
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	batches[style] = st
	return st

func ac_y(x: float) -> float:
	return DECK+.5805-.208*x*x

# Sweep along longitudinal Z. Leave actual slots in the casing under the masks.
func ac_patch(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float,
		lift: float, steps: int) -> void:
	for j in steps:
		for k in [0,1,2,2,1,3]:
			var u: float = float(j+k%2)/steps
			var v: float = 1 if k>=2 else 0
			var x := lerpf(x0,x1,u)
			st.set_uv(Vector2(u,v))
			st.set_normal(Vector3(.416*x,1,0).normalized())
			st.add_vertex(Vector3(x,ac_y(x)+lift,lerpf(z0,z1,v)))

# Only the stationary deck, spindle and rim are batched with the roof.
func condenser(center: Vector3, level: int) -> void:
	var segments: int = [32,18,10][level]
	# Close the four corners of each half-bay with sheet metal up to
	# the circular inlet. Sample the rectangle corners explicitly.
	var plate := surface("80878b","fan_deck")
	var corners := [Vector3(.327,0,.304),Vector3(-.327,0,.304),
			Vector3(-.327,0,-.304),Vector3(.327,0,-.304)]
	var divisions: int = [10,6,3][level]
	for face in 4:
		for j in divisions:
			for k in [0,2,1,1,2,3]:
				var along: float = float(j+k%2)/divisions
				var edge: Vector3 = corners[face].lerp(corners[(face+1)%4],along)
				plate.set_normal(Vector3.UP)
				plate.add_vertex(center+Vector3.UP*.014+(edge.normalized()*.271 if k<2 else edge))
	var ring := TorusMesh.new()
	ring.inner_radius = .264
	ring.outer_radius = .287
	ring.rings = segments
	ring.ring_segments = 6
	surface("6d767c").append_from(ring,0,Transform3D(Basis.IDENTITY,center+Vector3.UP*.014))
	rod("939da1",center-Vector3.UP*.074,center+Vector3.UP*.035,.092,segments)
	if level==0:
		rod("b3babc",center+Vector3.UP*.035,center+Vector3.UP*.041,.078,20)
		for bolt in 4:
			var p := center+Vector3.UP*.04+Vector3.RIGHT.rotated(Vector3.UP,bolt*PI/2)*.058
			rod(STEEL,p,p+Vector3.UP*.006,.009,6)
# The crown is trimmed at both installation footprints, not hidden behind a box.
const AC_CENTERS := [-10.07,8.98]
const POCKET_HALF := 1.244
const DECK := 4.026
const INBOARD := 1.80
const OUTBOARD := 1.295
const SEAL := "494c4b"
const COWL := "b6b7b3"

func end_paint() -> String:
	return IVORY_G if is_g else BLUE

func roof_centers() -> Array:
	return AC_CENTERS

# s = sin(section angle). The quadratic shoulder correction vanishes
# with zero slope at the apex and keeps the pocket lips above DECK.
func _section(s: float) -> float:
	return OLD_EAVE+.725*s-(OLD_EAVE-eave_y)*(1.-s)*(1.-s)

func _rise_rate(s: float) -> float:
	return .725+2.*(OLD_EAVE-eave_y)*(1.-s)

func crown_y(x: float) -> float:
	return _section(sqrt(maxf(0.,1.-x*x/(1.555*1.555))))

func roof_quad(st: SurfaceTool, a: Vector3,b: Vector3,c: Vector3,d: Vector3,n: Vector3) -> void:
	var points := [a,b,c,d]
	var reverse := (c-a).cross(b-a).dot(n)<0
	for k in ([0,2,1,1,2,3] if reverse else [0,1,2,1,3,2]):
		st.set_normal(n)
		st.add_vertex(points[k])

func cut_crown(level: int) -> void:
	_ac_roof(level)

func _ac_roof(level: int) -> void:
	var top := surface("a7adb6","crown")
	var cap := surface(end_paint(),"end")
	var edge := surface("717477","cut")
	var steps: int = [40,20,8][level]
	var angles: Array[float] = []
	for j in steps+1: angles.append(PI*j/steps)
	for x in [POCKET_HALF,1.0]:
		angles.append(acos(x/1.555))
		angles.append(acos(-x/1.555))
	# Split the roof itself at a fixed height on both flanks, identical in every LOD.
	# Solve _section(s) = eave_y + CROWN_RISE_G at the paint break.
	var rate := _rise_rate(0.)
	var paint_limit := asin(2.*CROWN_RISE_G/(rate+sqrt(rate*rate-4.*(OLD_EAVE-eave_y)*CROWN_RISE_G)))
	var band := top
	if is_g:
		angles.append(paint_limit)
		angles.append(PI-paint_limit)
		band = surface(CROWN_G,"crown")
	angles.sort()
	# T and Z mount the condenser at the end. No short strip of barrel
	# between the outboard grille and the end wall. K/G have a full roof bay.
	var open_end := series in [Series.T,Series.Z]
	var a: float = -12.75 if open_end else roof_centers()[0]-OUTBOARD
	var b: float = roof_centers()[0]+(1.235 if series==Series.Z else INBOARD)
	var c: float = roof_centers()[1]-(1.235 if series==Series.Z else INBOARD)
	var d: float = 12.75 if open_end else roof_centers()[1]+OUTBOARD
	for j in angles.size()-1:
		var t0 := angles[j]
		var t1 := angles[j+1]
		var trimmed := absf(1.555*cos((t0+t1)*.5))<POCKET_HALF
		var ranges := [[-12.75,12.75]]
		if trimmed: ranges = [[b,c]] if open_end else [[-12.75,a],[b,c],[d,12.75]]
		var skin := band if is_g and (t1<=paint_limit or t0>=PI-paint_limit) else top
		for span in ranges:
			for k in [0,2,1,2,3,1]:
				var t := angles[j+k%2]
				roof_vertex(skin,Vector3(1.555*cos(t),_section(sin(t)),span[k/2]),
					Vector3(cos(t)/1.555,sin(t)/_rise_rate(sin(t)),0).normalized())
		for end in [-1,1]:
			for q in ([-1,j,j+1] if end<0 else [-1,j+1,j]):
				var t := angles[q] if q>=0 else 0.
				cap.set_normal(Vector3(0,0,end))
				var point := Vector3(0,eave_y,end*12.75) if q<0 else Vector3(1.555*cos(t),_section(sin(t)),end*12.75)
				if open_end and trimmed: point.y=minf(point.y,DECK)
				cap.add_vertex(point)
			if open_end and not trimmed:
				# The shoulder stands just above the tray. Close the small
				# wedge between the two adjacent end-wall fans.
				for t in [t0,t1]:
					var x: float = 1.555*cos(t)
					if not is_equal_approx(absf(x),POCKET_HALF): continue
					var base := Vector3(0,eave_y,end*12.75)
					var low := Vector3(x,DECK,end*12.75)
					var high := Vector3(x,crown_y(x),end*12.75)
					for point in ([base,high,low] if x*end>0 else [base,low,high]):
						cap.set_normal(Vector3.BACK*end)
						cap.add_vertex(point)
		if trimmed:
			for z in ([b,c] if open_end else [a,b,c,d]):
				var u := Vector3(1.555*cos(t0),_section(sin(t0)),z)
				var v := Vector3(1.555*cos(t1),_section(sin(t1)),z)
				roof_quad(edge,u,v,Vector3(u.x,DECK,z),Vector3(v.x,DECK,z),Vector3.BACK if z==a or z==c else Vector3.FORWARD)
	for span in [[a,b],[c,d]]:
		var lo: float = span[0]
		var hi: float = span[1]
		if open_end:
			# Single top surface: the clipped end wall already closes the tray.
			var tray := surface("979792","fairing")
			roof_quad(tray,Vector3(-POCKET_HALF,DECK,lo),Vector3(POCKET_HALF,DECK,lo),
					Vector3(-POCKET_HALF,DECK,hi),Vector3(POCKET_HALF,DECK,hi),Vector3.UP)
		else:
			box("979792",0,DECK-.025,(lo+hi)*.5,2.*POCKET_HALF,.05,hi-lo)
		for side in [-1,1]:
			var x: float = side*POCKET_HALF
			var h := crown_y(x)
			roof_quad(edge,Vector3(x,h,lo),Vector3(x,h,hi),Vector3(x,DECK,lo),Vector3(x,DECK,hi),-side*Vector3.RIGHT)

func roof_fairing(end: int, ac: float, level: int) -> void:
	var st := surface(COWL,"fairing")
	var length_steps: int = [10,5,2][level]
	var across: int = [28,14,7][level]
	var start := ac-end*1.249
	var length := INBOARD-1.249
	for j in length_steps:
		for k in across:
			for q in ([0,2,1,1,2,3] if end>0 else [0,1,2,1,3,2]):
				var t: float = float(j+q/2)/length_steps
				var x: float = 2.*(k+q%2)/across-1.
				var y := crown_y(x)-.018
				var rise := ac_y(x)-.031-y
				var weight := smoothstep(0.,1.,t)
				var sine := sqrt(1.-x*x/(1.555*1.555))
				var dx := lerpf(-.416*x,-_rise_rate(sine)*x/(1.555*1.555*sine),weight)
				var dz := end*6.*t*(1.-t)*rise/length
				st.set_normal(Vector3(-dx,1,-dz).normalized())
				st.add_vertex(Vector3(x,y+rise*(1.-weight),start-end*length*t))
		for side in [-1,1]:
			for q in ([0,1,2,2,1,3] if side==end else [0,2,1,1,2,3]):
				var t: float = float(j+q%2)/length_steps
				var top := lerpf(ac_y(1.)-.031,crown_y(1.)-.018,smoothstep(0.,1.,t))
				st.set_normal(Vector3(side,0,0))
				st.add_vertex(Vector3(side,top if q<2 else DECK,start-end*length*t))
	# Recessed dark gasket and an exposed lip separate the two metal parts.
	var joint := surface(SEAL,"seal")
	var z := ac-end*1.217
	ac_patch(joint,-1.,1.,minf(z,start),maxf(z,start),-.031,across)
	for side in [-1,1]:
		box(SEAL,side*.996,DECK+.17075,(z+start)*.5,.008,.3415,.032)
	# Bare roof deck is the mounting face; no sill, gasket strip or feet below it.
	# Square mushroom vent on the intact roof; round cowl on the exposed sill.
	var stem := Vector3(0,4.331,ac-end*2.283)
	box(STEEL,0,4.371,stem.z,.154,.088,.165)
	box("898986",0,4.415,stem.z,.255,.024,.236)
	box(COWL,0,4.448,stem.z,.277,.045,.253)
	_round_cowl(Vector3(-end*1.119,DECK,ac-end*.814),level)

# The small round vent beside the AC has a narrow dark foot, a thin lip
# and a shallow convex insert below that lip. Dimensions fitted to the photo.
const VENT_SHELL := "89847d"
const VENT_WELL := "383735"
const VENT_LID := "bcbab4"
func _round_cowl(p: Vector3, level: int) -> void:
	var seg: int = [32,16,8][level]
	# Cross section (radius, height), from the deck up the outside, then
	# down the inside and inwards across the annular recess to the lid.
	var profile := PackedVector2Array([
		Vector2(.074,0),Vector2(.074,.023),Vector2(.108,.023),
		Vector2(.110,.025),Vector2(.110,.105),Vector2(.108,.107),
		Vector2(.103,.107),Vector2(.101,.105),Vector2(.101,.077),
		Vector2(.078,.077),Vector2(.078,.089),Vector2(.071,.095),
		Vector2(.054,.099),Vector2(.030,.102),Vector2(0,.103)])
	var rings: Array = [[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14],
		[0,1,2,4,6,8,9,10,12,14],[0,1,2,4,6,8,9,10,14]][level]
	for row in rings.size()-1:
		var k: int = rings[row]
		var a := profile[k]
		var b := profile[rings[row+1]]
		var color := VENT_WELL if k<2 or (k>=6 and k<10) else VENT_SHELL if k<6 else VENT_LID
		var st := surface(color,"round_cowl")
		var slope := Vector2(b.y-a.y,a.x-b.x).normalized()
		for j in seg:
			for idx in ([0,1,2] if b.x==0. else [0,1,2,2,1,3]):
				var theta: float = TAU*((j+idx%2)%seg)/seg
				var radial := Vector3(cos(theta),0,sin(theta))
				var sample := a if idx<2 else b
				var normal := radial*slope.x+Vector3.UP*slope.y
				if k>=11: normal = (Vector3.UP+radial*sample.x*2.9).normalized()
				st.set_normal(normal)
				st.add_vertex(p+radial*sample.x+Vector3.UP*sample.y)

func roof_unit(s: int, level: int) -> void:
	_ac_unit(s,level)

func _ac_unit(s: int, level: int) -> void:
	var ac: float = roof_centers()[0 if s<0 else 1]
	if series not in [Series.Z,Series.S,Series.BJ]: roof_fairing(s,ac,level)
	var shell := surface(AC_ALLOY,"arched")
	var back := surface("262b30","cavity")
	var caps := surface(AC_ALLOY,"caps")
	var steps: int = [28,14,7][level]
	var z0 := ac-1.217
	var z1 := ac+1.217
	var grille := ac+s*.535
	var a := grille-.615
	var b := grille+.615
	ac_patch(shell,-1,1,z0,a,0,steps)
	ac_patch(shell,-1,1,b,z1,0,steps)
	ac_patch(back,-1,1,a-.015,b+.015,-.163,steps)
	if level<2:
		# Raised cover flange and inset service door, delineated on both axes.
		var lid := ac-s*.625
		var trim := surface("888985","lid")
		for edge in [-1,1]:
			var seam: float = lid+edge*.507
			ac_patch(trim,-.94,.94,seam-.011,seam+.011,.012,steps)
			ac_patch(trim,edge*.931-.012,edge*.931+.012,lid-.50,lid+.50,.012,1)
		for edge in [-1,1]:
			var rib: float = edge*.369
			ac_patch(trim,rib-.01,rib+.01,a,b,.004,1)
	# Close each air well below its mask; inside faces are real walls, not double-sided skins.
	for edge in [-1,1]:
		box("252932",0,DECK+.3875,grille+edge*.617,.72,.311,.014)
		box("252932",edge*.353,DECK+.3875,grille,.026,.315,1.226)
		box("252932",edge*.978,DECK+.2655,grille,.025,.212,1.23)
		for y_end in [a,b]:
			box("252932",edge*.661,DECK+.3105,y_end,.56,.14,.016)
		box("252932",edge*.666,DECK+.2905,grille,.587,.044,1.223)
	for sign_z in [-1,1]:
		condenser(Vector3(0,DECK+.4845,grille+sign_z*.304),level)
	box(STEEL,0,DECK+.4755,grille,.636,.153,.019)
	var cuts := [-1.,-.947,-.405,-.327,.327,.405,.947,1.]
	for i in 7:
		var st := shell
		if i%2==1:
			st = vent_surface("perforated" if i==3 else "louvres")
		ac_patch(st,cuts[i],cuts[i+1],a,b,0,maxi(1,roundi(steps*(cuts[i+1]-cuts[i])*.5)))
	for e in [-1,1]:
		var z: float = ac+e*1.217
		var cover: float = ac-s*.648
		# End closure, viewed from outside.
		for j in steps:
			for k in ([0,1,2,2,1,3] if e>0 else [0,2,1,1,2,3]):
				var x: float = -1.+2.*(j+k%2)/steps
				caps.set_normal(Vector3(0,0,e))
				caps.add_vertex(Vector3(x,ac_y(x) if k<2 else DECK,z))
		# Upper and lower rails bound the punched side panel.
		box(AC_ALLOY,e*.983,DECK+.3235,ac,.034,.098,2.434)
		box(AC_ALLOY,e*.983,DECK+.0385,ac,.034,.077,2.434)
		box(AC_ALLOY,e*.989,DECK+.18625,cover,.02,.3725,1.138)
		box("24282b",e*.948,DECK+.1775,grille,.015,.253,1.239)
		# The grille is offset toward the car end. Keep the clear opening
		# unchanged, but run its outer jamb all the way to the curved cap.
		for edge: int in [-1,1]:
			var inner := grille+edge*.548
			var outer := grille+edge*.638
			if edge==s: outer=z1 if s>0 else z0
			box(AC_ALLOY,e*.984,DECK+.1775,(inner+outer)*.5,.032,.222,absf(outer-inner))
		var vent := vent_surface("slots")
		for k in ([0,1,2,2,1,3] if e>0 else [0,2,1,1,2,3]):
			var u: float = k%2
			var v: float = 1 if k>=2 else 0
			vent.set_normal(Vector3(e,0,0))
			vent.set_uv(Vector2(u,v))
			# Map only the visible rectangle between the rails and jambs.
			vent.add_vertex(Vector3(e,DECK+lerpf(.077,.2745,v),grille+lerpf(-.548,.548,u)))
		if level<2:
			ac_patch(shell,-.997,.997,z-.015,z+.015,.009,steps)
			box(AC_ALLOY,e*.991,DECK+.3645,ac,.022,.023,2.433)
	if level<2:
		ac_patch(shell,-.923,.923,ac-s*.625-.499,ac-s*.625+.499,.014,steps)
		ac_patch(shell,-1,1,a-.016,a+.016,.012,steps)
		ac_patch(shell,-1,1,b-.016,b+.016,.012,steps)

func curtain(side: int,z: float,width: float,style: int,level: int) -> void:
	if style==0 or level==2:
		return
	for edge in [-1,1]:
		var span := .145 if style==1 else .222
		var folds := 5 if level==0 else 1
		var c := "305792" if style==1 or (style==3 and edge<0) else "e1e1d5"
		for j in folds:
			var offset := width*.5-.046-span*(j+.5)/folds
			box(c,side*(1.435+.012*(j%2)),SASH_Y,z+edge*offset,.019,SASH_H-.021,span/folds+.002)

func underframe(level: int) -> void:
	# The B and Z use this same suspended equipment layout, not the
	# shallow set behind the T skirt. Keep all mounts at their floor datum.
	var deep_equipment := series in [Series.K,Series.B,Series.Z]
	# Camera +X looks along -X: positive longitudinal Z is screen left.
	box(STEEL,0,.93,0,.08,.08,25.5)
	for side in [-1,1]:
		box(STEEL,side*1.31,.965,0,.108,.11,22.6)
		for e in [-1,1]:
			var bottom := (.14 if e>0 else .23) if deep_equipment else .478
			var case_y := (.938+bottom)*.5
			box(FRAME,side*1.026,case_y,e*11.268,.52,.938-bottom,.555)
			if level<2:
				box("48453f",side*1.3,case_y,e*11.268,.04,.920-bottom,.539)
				rod(IRON,Vector3(side*1.316,case_y-.067,e*11.31),Vector3(side*1.342,case_y-.067,e*11.31),.043)
	var tank_y := .602 if deep_equipment else .717
	# Corrugated floor, transverse braces and brake manifold. Keep wheel sweep clear.
	if level<2:
		for j in range(-11,12):
			box(STEEL,j*.112,1.044,0,.043,.044,23.2)
		for j in range(-11,12):
			box(FRAME,0,1.0,j*1.025,2.58,.055,.062)
		for offset in [-.19,.19]:
			rod(LINK,Vector3(offset,.902,-6.9),Vector3(offset,.902,6.9),.021,8)
		for entry in [[-.72,-1.25,.97],[.72,-3.12,.95],[.72,-5.37,.91]]:
			var sx := signf(entry[0])
			var z: float = entry[1]
			var stub := Vector3(entry[0],tank_y,z+entry[2]*.77)
			var elbow := Vector3(sx*.19,.902,stub.z+.21)
			tube(LINK,PackedVector3Array([stub,stub+Vector3.BACK*.125,
				stub+Vector3(-sx*.023,0,.18),stub+Vector3(-sx*.08,.02,.21),
				elbow+Vector3(sx*.09,-.035,0),elbow]),.021)
			if level==0:
				rod(HUB,elbow-Vector3.BACK*.055,elbow+Vector3.BACK*.055,.046,8)
				rod(IRON,elbow,elbow-Vector3.UP*.095,.026,8)
				box(LINK,elbow.x-sx*.046,.806,elbow.z,.153,.022,.035)
		for j in [-1,1]:
			box(FRAME,j*.90,.811,2.12,.506,.366,.753)
			box(LINK,j*.90,.622,2.12,.458,.016,.696)
			for k in [-1,1]:
				box(STEEL,j*.90,.607,2.12+k*.295,.515,.018,.043)
	var box_h := .59 if deep_equipment else .335
	var box_y := .9495-box_h*.5
	box(FRAME,0,box_y,5.0,1.91,box_h,1.03)
	for side in [-1,1]:
		if level<2:
			box(LINK,side*.968,box_y+.006,5.0,.025,box_h-.054,.956)
			for e in [-1,1]:
				box(IRON,side*.991,box_y+.008,5.0+e*.418,.05,.134,.034)
			rod(IRON,Vector3(side*1.19,.87,-7.21),Vector3(side*1.19,.87,7.21),.015)
			rod(STEEL,Vector3(side*.68,.69,-6.38),Vector3(side*.68,.69,6.82),.012)
		for tank in ([[-1.25,.218,1.14]] if side<0 else [[-3.12,.215,1.18],[-5.37,.19,1.01]]):
			var z: float = tank[0]
			var radius: float = tank[1]
			var half: float = tank[2]*.5
			var base := Vector3(side*.72,tank_y,z)
			var seg := 16 if level==0 else 8
			rod("3a3530",base-Vector3.BACK*half,base+Vector3.BACK*half,radius,seg)
			if level<2:
				for e in [-1,1]:
					var collar: Vector3 = base+Vector3.BACK*e*half*.62
					rod(STEEL,collar-Vector3.BACK*.024,collar+Vector3.BACK*.024,radius+.014,seg)
					box(STEEL,collar.x,(.96+tank_y+.047)*.5,collar.z,.078,.913-tank_y,.055)
					var end: Vector3 = base+Vector3.BACK*e*half
					rod(LINK,end,end+Vector3.BACK*e*.069,radius*.81,seg)
					rod(IRON,end,end+Vector3.BACK*e*.224,.04)
				rod(IRON,base-Vector3.UP*radius,base-Vector3.UP*(radius+.109),.038)
		box(IRON,side*.77,.754,.52,.545,.31,1.086)
		if level<2:
			rod(STEEL,Vector3(side*1.054,.708,-.02),Vector3(side*1.054,.708,1.06),.105)
			for j in 4:
				box(STEEL,side*1.07,.783,.95-j*.189,.16,.102,.064)

# Closed, flush vestibule: the waist stripe continues across the leaf.
func vestibule_door(side: int, end: int, level: int) -> void:
	var z := end*12.15
	var bottom := .68 if series==Series.K else .574
	var apron := "272b2d" if series==Series.S else "282e33" if series==Series.T else BLUE
	# Three steps descend from the saloon to the platform; side cheeks close the well.
	for j in 3:
		var high := 1.074-.237*j
		box(STEEL,side*(.946+.225*j),high,z,.229,.045,.871)
		box("999590",side*(1.052+.225*j),high+.016,z,.032,.022,.871)
		box(LINK,side*(.834+.225*j),high+.118,z,.023,.244,.87)
	for edge in [11.689,12.611]:
		box(STEEL,side*1.166,.923,end*edge,.713,.814,.042)
		box("bcb7ac",side*1.124,2.27,end*edge,.802,1.915,.038)
		if level<2:
			grab(Vector3(side*1.232,1.46,end*edge),Vector3(side*1.232,2.49,end*edge),
					Vector3.BACK*end*signf(12.15-edge),.098,.015,.043,level)
	if series==Series.K:
		# Short folded rain hood above the moving white door crown, separate
		# from the long eaves. The underside is recessed behind the outer lip.
		box("bdb7ab",side*1.174,3.315,z,.755,.052,.895)
		box("575851",side*1.563,3.291,z,.019,.014,.925)
		box(WHITE,side*1.593,3.364,z,.082,.025,.988)
		if level<2:
			box(WHITE,side*1.629,3.351,z,.017,.037,.988)
			box("686965",side*1.581,3.337,z,.048,.015,.956)
	else:
		box("bdb7ab",side*1.174,3.263,z,.755,.056,.895)
		if series in [Series.G,Series.S,Series.BJ]:
			box(IVORY_G,side*1.593,3.36,z,.082,.025,.988)
			if level<2:
				box(IVORY_G,side*1.629,3.347,z,.017,.037,.988)
				box("686965",side*1.581,3.333,z,.048,.015,.956)
		else:
			box("343b44",side*1.573,3.325,z,.068,.055,1.024)
	var apron_y := (bottom+.981)*.5
	box(apron,side*1.48,apron_y,end*12.667,.15,.981-bottom,.166)
	box(apron,side*1.483,apron_y,end*11.638,.144,.981-bottom,.137)
	box(RUBBER,side*1.504,bottom-.013,z,.145,.067,.963)
	box(STEEL,side*1.507,.522,z,.134,.023,.892)
	for edge in [11.698,12.602]:
		var top := 3.298 if series==Series.K else 3.312
		box(RUBBER,side*1.562,(top+bottom)*.5,end*edge,.019,top-bottom,.023)
	if series!=Series.K: box(STEEL,side*1.563,3.306,z,.018,.022,.925)
	# Diagonal fairing and inner return below the main side rail.
	var skin := surface(apron,"skirt")
	var tri := [Vector3(side*1.555,.981,end*11.354),Vector3(side*1.555,.981,end*11.57),
		Vector3(side*1.555,bottom,end*11.57)]
	var normal := Vector3.RIGHT*side
	for k in ([0,2,1] if side==end else [0,1,2]):
		skin.set_normal(normal)
		skin.add_vertex(tri[k])
	if level==2:
		return
	var brace := surface(IRON,"sill")
	for k in ([0,1,2] if side==end else [0,2,1]):
		brace.set_normal(normal)
		brace.add_vertex([Vector3(side*1.448,.973,end*11.354),Vector3(side*1.448,.478,end*11.354),
			Vector3(side*1.448,.478,end*11.627)][k])
	var bolt := Vector3(side*1.435,.62,end*11.43)
	rod(PISTON,bolt,bolt+normal*.032,.031,8)
	if series==Series.T: return
	for edge in [11.646,12.654]:
		var grip := Vector3(side*1.548,1.371,end*edge)
		grab(grip,grip+Vector3.UP*.993,normal,.078,.016,.043,level)
	if level==0:
		box(IRON,side*1.582,.56,z,.019,.026,.878)

# The leaf is independent of the side wall, including its own glass, seal and handles.
func g_bands(bottom: float) -> Array:
	return [[RED_G,bottom,1.15],[IVORY_G,1.15,1.814],[ORANGE_G,1.814,1.879],
		[IVORY_G,1.879,1.91],[RED_G,1.91,BELT_LOW]]

func build_leaf(side: int, end: int, level: int) -> void:
	var z := end*12.15
	var x := side*1.522
	var bands := [[BLUE,.68,1.14],[WHITE,1.14,1.79],["bd2637",1.79,1.88],
			[WHITE,1.88,BELT_LOW]]
	for band in (g_bands(.574) if is_g else bands):
		box(band[0],x,(band[1]+band[2])*.5,z,.074,band[2]-band[1],.889)
	var header := 3.282 if series==Series.K else 3.294
	box(IVORY_G if is_g else WHITE,x,(BELT_TOP+header)*.5,z,.074,header-BELT_TOP,.889)
	glazed_panel(Vector3(x,(BELT_LOW+BELT_TOP)*.5,z),Vector3.RIGHT*side,
		Vector2(.889,BELT_TOP-BELT_LOW),Vector2(.514,.986) if is_g else Vector2(.565,1.04),
		.104 if is_g else .073,.074,-.025,BLUE,level)
	if is_g:
		for height in [1.29,1.838]:
			box(ALLOY,side*1.565,height,z,.012,.153,.061)
			box(STEEL,side*1.573,height,z,.005,.111,.029)
		return
	if level<2:
		for h in [1.279,1.574]:
			box(RUBBER,side*1.564,h,end*11.876,.01,.123,.047)
			if level==0:
				box(STEEL,side*1.571,h,end*11.886,.009,.105,.012)

var leaves := {}
var opening := {-1:false,1:false}
var phase := {-1:0.0,1:0.0}
var cabin_lights: Array[OmniLight3D] = []
var window_spill: Array[SpotLight3D] = []
var cabin_glow: Array[StandardMaterial3D] = []
var night := false
var _route_clock: WeatherModel

func _ready() -> void:
	_bind_route_clock()

func _bind_route_clock() -> void:
	# Garage has its own SubViewport and time source. Parked cars in the route
	# editor are not children of TrailerVisual, but need the very same sunset.
	if get_viewport()!=get_tree().root: return
	var scene := get_tree().current_scene
	if not scene: return
	var sky := scene.get_node_or_null("Weather") as WeatherSystem
	if not sky or not sky.model or _route_clock==sky.model: return
	_unbind_route_clock()
	_route_clock = sky.model
	_route_clock.horizon_crossed.connect(set_sun_height)
	set_sun_height(_route_clock.sun_direction(_route_clock.time_hours).y)

func _unbind_route_clock() -> void:
	if _route_clock and _route_clock.horizon_crossed.is_connected(set_sun_height):
		_route_clock.horizon_crossed.disconnect(set_sun_height)
	_route_clock = null

func _exit_tree() -> void:
	_unbind_route_clock()
	request_ready()
const CABIN_LAYER := 1<<17

func set_doors(side: int, opened: bool) -> void:
	if opening.has(side):
		opening[side] = opened

func advance_doors(delta: float) -> void:
	for side in [-1,1]:
		var target := 1.0 if opening[side] else 0.0
		if phase[side]==target:
			continue
		var t := move_toward(float(phase[side]),target,delta/1.85)
		phase[side] = t
		for e in [-1,1]:
			var leaf: Node3D = leaves[Vector2i(side,e)]
			leaf.position = Vector3(side*.169*smoothstep(0.,.25,t),0,-e*.962*smoothstep(.25,1.,t))

var _sun_height := 1.
var _lighting := true
var _transmission: ShaderMaterial
var _window_rim: StandardMaterial3D
var _halo: ShaderMaterial
var _panes := {}
var _ambient_contrast := -1.0

# A garage camera can use a different environment from the route. Only read
# the ambient fill here. Local lamps and shadows are resolved on the GPU.
func _update_window_ambient() -> void:
	var camera := get_viewport().get_camera_3d()
	var env := camera.environment if camera and camera.environment else get_world_3d().environment
	var fill := 0.0
	if env and env.ambient_light_source!=Environment.AMBIENT_SOURCE_DISABLED:
		var tint := env.ambient_light_color
		if env.ambient_light_source==Environment.AMBIENT_SOURCE_BG and env.background_mode==Environment.BG_COLOR:
			tint = env.background_color
		fill = tint.srgb_to_linear().get_luminance() * env.ambient_light_energy
	var contrast := 1.0 - smoothstep(0.015, 0.15, fill)
	if is_equal_approx(contrast, _ambient_contrast): return
	_ambient_contrast = contrast
	_transmission.set_shader_parameter("ambient_contrast", contrast)
	if _halo: _halo.set_shader_parameter("ambient_contrast", contrast)

# The base glass still supplies tint, specular and reflection. Draw the filtered
# transmission just behind it, once per batched glass surface, not per window.
# Keep the shared mesh (including the Android bake) and other cars untouched.
func _fit_glass(mi: MeshInstance3D) -> void:
	if OS.has_feature("mobile") or RenderingServer.get_current_rendering_method()!="forward_plus": return
	for i in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(i) as StandardMaterial3D
		if not src: continue
		if src.normal_texture==PROFILE:
			if not _window_rim:
				_window_rim = src.duplicate() as StandardMaterial3D
				_halo = ShaderMaterial.new()
				_halo.shader = preload("window_halo.gdshader")
				_halo.render_priority = 1
				_halo.next_pass = src.next_pass
			mi.set_surface_override_material(i,_window_rim)
			continue
		if src.transparency!=BaseMaterial3D.TRANSPARENCY_ALPHA: continue
		var key := src.albedo_color.to_html()
		if key not in [GLASS,DOOR_GLASS]: continue
		if not _panes.has(key):
			if not _transmission:
				_transmission = ShaderMaterial.new()
				_transmission.shader = preload("window_transmission.gdshader")
				_transmission.set_shader_parameter("saloon_lit",night)
				_transmission.render_priority = -2
			var pane := src.duplicate() as StandardMaterial3D
			pane.next_pass = _transmission
			_panes[key] = pane
		mi.set_surface_override_material(i,_panes[key])

# Garage leaves stay closed. Match the shell's per-instance light selection
# on mobile, accounting for folding doors whose local origin is the hinge.
func align_mobile_preview_lights() -> void:
	for level in 3:
		var shell := get_node("Exterior/LOD%d"%level) as MeshInstance3D
		var bounds := shell.transform * shell.mesh.get_aabb()
		for leaf: Node3D in leaves.values():
			var panel := leaf.get_node("LOD%d"%level) as MeshInstance3D
			panel.custom_aabb = (leaf.transform * panel.transform).affine_inverse() * bounds

func set_sun_height(height: float) -> void:
	_sun_height = height
	if night==(_lighting and height<0.):
		return
	night = _lighting and height<0.
	if _transmission: _transmission.set_shader_parameter("saloon_lit",night)
	if _window_rim: _window_rim.next_pass = _halo if night else _halo.next_pass
	for lamp in cabin_lights:
		lamp.visible = night
		lamp.light_energy = .94 if night else 0.
	for spot in window_spill: spot.visible = night
	for mat in cabin_glow: mat.emission_enabled = night

# The B has the tallest sash. Its lining stops at the outer rim.
# Keep both sides of the shared lining and the entire rack outside the glazing.
const RACK_BOTTOM := 3.230
const CEILING := 3.610
func cabin_window_height() -> float:
	return SASH_H

# Share the exact contour between the K/G skin, glazing and lining. Other
# series already cut their outer skin in glazed_panel. Coordinates: (Z,Y).
func _window_ring(bay: Vector4, height: float, level: int, exterior := false) -> void:
	var st := surface(BLUE,"belt_panel") if exterior else surface("dfd5bd","lining_rim")
	var reveal := window_reveal() if exterior else st
	var pane := surface(GLASS,"saloon_glass") if exterior else null
	var steps: int = [8,4,2][level]
	var inset := WINDOW_INSET if series in [Series.K,Series.G] else .024
	var radius := KG_RADIUS
	match series:
		Series.B: radius = .121-inset
		Series.Z: radius = .107-inset
		Series.T: radius = .064-inset
	var half := Vector2(bay.w,height)*.5
	var depth := Vector3.RIGHT*bay.x*(.09 if exterior else .021)
	var face := Vector3.LEFT*bay.x
	var origin := Vector3(bay.x*(1.465 if exterior else 1.4385),bay.y,bay.z)
	var wall := PackedVector3Array()
	var lip := PackedVector3Array()
	for corner in 4:
		var sign2 := Vector2(1 if corner in [0,3] else -1,1 if corner<2 else -1)
		var pivot := sign2*(half-Vector2.ONE*(radius+inset))
		for k in steps+1:
			var v := Vector2.from_angle((corner+float(k)/steps)*PI*.5)
			var p := pivot+v*radius
			var q := pivot+v*((radius+inset)/maxf(absf(v.x),absf(v.y)))
			wall.append(origin+Vector3(0,q.y,q.x))
			lip.append(origin+Vector3(0,p.y,p.x))
	for i in lip.size():
		var j := (i+1)%lip.size()
		roof_quad(st,wall[i],wall[j],lip[i],lip[j],face)
		roof_quad(st,wall[i]+depth,wall[j]+depth,lip[i]+depth,lip[j]+depth,-face)
		var inward := (lip[j]-lip[i]).cross(Vector3.RIGHT).normalized()
		roof_quad(reveal,lip[i],lip[j],lip[i]+depth,lip[j]+depth,inward)
		if exterior:
			for side: int in [-1,1]:
				var n := Vector3.RIGHT*side
				for point in ([origin,lip[i],lip[j]] if side>0 else [origin,lip[j],lip[i]]):
					pane.set_normal(n)
					pane.add_vertex(point+depth*.5+n*.008)

func cabin(level: int) -> void:
	var saloon := 23.36
	box("ded9ca",0,CEILING+.025,0,2.94,.05,25.38)
	var half_opening := cabin_window_height()*.5
	var sill := SASH_Y-half_opening
	var lintel := SASH_Y+half_opening
	# Inward faces between the actual apertures, never across a pane.
	for side in [-1,1]:
		var left := -saloon*.5
		for bay in _openings:
			if bay.x!=side: continue
			_window_ring(bay,lintel-sill,level)
			var right := bay.z-bay.w*.5
			if right>left:
				box("dfd5bd",side*1.449,(sill+lintel)*.5,(left+right)*.5,.021,lintel-sill,right-left)
			left = bay.z+bay.w*.5
		if left<saloon*.5:
			box("dfd5bd",side*1.449,(sill+lintel)*.5,(left+saloon*.5)*.5,.021,lintel-sill,saloon*.5-left)
	box("635d55",0,1.295,0,2.93,.046,saloon)
	for side in [-1,1]:
		box("dfd5bd",side*1.449,(1.315+sill)*.5,0,.021,sill-1.315,saloon)
		box("dfd5bd",side*1.449,(lintel+CEILING)*.5,0,.021,CEILING-lintel,saloon)
		box("827768",0,1.295,side*12.196,1.639,.046,1.032)
		box(LAMP,0,3.54,side*12.085,.35,.041,.626)
		for j in 20:
			var z := (j-9.5)*1.04
			if level==0:
				box("345c63",side*.91,1.74,z,1.01,.15,.56)
			if level<2:
				box("345c63",side*.91,2.05,z+signf(z)*.26,1.01,.68,.12)
				box("e6dfca",side*.91,2.39,z+signf(z)*.26,.89,.1,.125)
			if level==0: box(LAMP,side*.55,3.56,z,.16,.04,.84)
		if level==0:
			for j in 10:
				var center := (j-4.5)*2.05
				var shelf_top := RACK_BOTTOM+.04
				box("c3b199",side*1.169,RACK_BOTTOM+.02,center,.54,.04,2.028)
				box("b9a189",side*.901,RACK_BOTTOM+.053,center,.034,.106,2.028)
				box("d0c5ae",side*1.219,(shelf_top+CEILING)*.5,center,.05,CEILING-shelf_top,.03)
		elif level==1:
			box("c3b199",side*1.163,RACK_BOTTOM+.03,0,.552,.06,20.48)
		if level>0: box(LAMP,side*.55,3.56,0,.15,.04,20.6)

func body(level: int) -> void:
	box(STEEL,0,1.17,0,3.03,.21,23.36)
	for e in [-1,1]:
		box(STEEL,0,1.17,e*12.193,1.65,.21,1.026)
	underframe(level)
	for s in [-1,1]:
		end_details(s,level)
		build_side(s,level)
	cut_crown(level)

# In the K/G belt each pier and sill used to be a closed painted box.
# Draw its two painted faces and the exposed returns separately: no
# coincident red/blue faces behind the aluminium, even at grazing angles.
func _belt_pier(side: int, lo: float, hi: float, jamb := 0) -> void:
	var paint := surface(BLUE,"belt_panel")
	var p := Vector3(side*1.465,SASH_LOW,lo)
	var x := Vector3.RIGHT*side*.09
	var y := Vector3.UP*SASH_H
	var z := Vector3.BACK*(hi-lo)
	roof_quad(paint,p,p+y,p+z,p+y+z,Vector3.LEFT*side)
	roof_quad(paint,p+x,p+x+y,p+x+z,p+x+y+z,Vector3.RIGHT*side)
	if jamb:
		var edge := p+z if jamb>0 else p
		roof_quad(paint,edge,edge+x,edge+y,edge+x+y,Vector3.BACK*jamb)

const WINDOW_INSET := .058*.80
const KG_RADIUS := .085

func build_side(s: int, level: int) -> void:
	if not is_g: stripes(s)
	# Painted drip rail beneath the roof skin; recessed joints are in the roof normal map.
	box("c38d4e" if is_g else "9da3a3",s*1.564,eave_y-.005,0,.052,.052,25.51)
	if level<2:
		box("ba864a" if is_g else "606a6e",s*1.583,eave_y-.025,0,.026,.016,25.51)
	var x: float = 1.51*s
	var bands := g_bands(.98) if is_g else [[BLUE,.98,1.14],[WHITE,1.14,1.70],
		["bd2637",1.70,1.79],["bd2637",1.79,1.88],[WHITE,1.88,BELT_LOW]]
	bands.append([BLUE,BELT_LOW,SASH_LOW])
	bands.append([BLUE,SASH_TOP,BELT_TOP])
	# The hinged G and the plug doors have different moving leaves, but
	# their painted waist and the header line stay in register when shut.
	var header := 3.294 if is_g else 3.298
	var ivory := IVORY_G if is_g else WHITE
	bands.append([ivory,BELT_TOP,header])
	box(ivory,x,(header+eave_y)*.5,0,.09,eave_y-header,25.5)
	for band in bands:
		var y: float = (band[1]+band[2])*.5
		var h: float = band[2]-band[1]
		var short_red: bool = not is_g and band[1]==1.70
		box(band[0],x,y,0,.09,h,20.56 if short_red else 23.413)
		for e in [-1,1]:
			if short_red: box(WHITE,x,y,e*10.993,.09,h,1.426)
			box(WHITE if short_red else band[0],x,y,e*12.672,.09,h,.156)
	if is_g:
		for e in [-1,1]:
			box(IRON,s*1.562,1.637,e*11.418,.021,.12,.106)
			box(ALLOY,s*1.575,1.640,e*11.418,.009,.104,.095)
	var last := -11.706
	for index in range(1,WINDOWS.size()-1):
		var win: Array = WINDOWS[index]
		var a: float = (win[0]-256)*25.5/512
		var b: float = (win[1]-256)*25.5/512
		var slot := SIDE_CENTERS.size()-1-index
		var split: bool = win[0] in [29,53,79,240,438,469]
		if s>0:
			var center: float = (885-SIDE_CENTERS[slot])*25.5/1770
			var half := .263 if slot in [0,16] else (.318 if slot in [1,2,15] else .527)
			a = center-half
			b = center+half
			split = slot in [1,2,3,9,15]
		var z := (a+b)/2
		curtain(s,z,b-a,DRAPES[slot] if s>0 else 0,level)
		if (s>0 and slot in [1,2,15]) or (s<0 and index in [1,2,15]):
			box("98acaf",s*1.423,SASH_Y,z,.021,SASH_H-.02,b-a-.04)
		_belt_pier(s,last,a,-1 if index==1 else 0)
		last = b
		_window_ring(Vector4(s,SASH_Y,z,b-a),SASH_H,level,true)
		if level<2:
			window_trim(s,z,b-a,split,level)
	_belt_pier(s,last,11.706,1)
	for e in [-1,1]:
		box(BLUE,x,SASH_Y,e*12.672,.09,SASH_H,.156)
		vestibule_door(s,e,level)

# YZ25G 351049 side elevation: axle centres 2.50 m apart, with paired
# primary coils and a dropped swing plank. Y values relative to bogie pivot.
const BG_STEEL := "514e49"
const BG_EDGE := "645f57"
const BG_PLANK := "544b40"
const BG_WIRE := "5c5954"
const BG_SHADOW := "34312e"

func _coil(x: float, z: float, bottom: float, top: float, radius: float, turns: int, level: int) -> void:
	var base := Vector3(x,bottom,z)
	var cap := Vector3(x,top,z)
	var wire := radius*.201
	var n := 12 if level==0 else 8
	if level==2:
		rod(BG_STEEL,base,cap,radius,n)
		return
	rod(BG_SHADOW,base,cap,radius*.63,n)
	for p in [base,cap]:
		rod(BG_EDGE,p-Vector3.UP*.016,p+Vector3.UP*.016,radius+wire+.009,n)
	if level==0:
		var path := PackedVector3Array()
		for i in range(turns*12+1):
			var a := i*TAU/12
			var y := lerpf(bottom+wire,top-wire,float(i)/(turns*12))
			path.append(Vector3(x+radius*cos(a),y,z+radius*sin(a)))
		tube(BG_WIRE,path,wire)
	else:
		for i in turns:
			var p := base.lerp(cap,(i+.5)/turns)
			rod(BG_WIRE,p-Vector3.UP*wire,p+Vector3.UP*wire,radius+wire,n)

func _bg_suspension(side: int, level: int) -> void:
	var out := Vector3.RIGHT*side
	var x := side*1.104
	var n: int = [24,12,8][level]
	plate(BG_STEEL,x,.264,PackedVector2Array([
		Vector2(-1.736,.163),Vector2(-1.736,.286),Vector2(-1.16,.398),
		Vector2(1.16,.398),Vector2(1.736,.286),Vector2(1.736,.163),
		Vector2(.62,.172),Vector2(.46,.207),Vector2(-.46,.207),Vector2(-.62,.172)]))
	plate(BG_PLANK,x,.395,PackedVector2Array([
		Vector2(-.49,-.194),Vector2(.49,-.194),Vector2(.49,-.288),
		Vector2(.246,-.318),Vector2(-.246,-.318),Vector2(-.49,-.288)]))
	for e: int in [-1,1]:
		var z := e*1.25
		var axle := Vector3(side*1.24,-.048,z)
		var face := axle+out*.092
		rod(BG_STEEL,axle-out*.415,axle,.185,n)
		rod(BG_EDGE,axle,axle+out*.027,.163,n)
		rod(BG_STEEL,axle+out*.027,face,.137,n)
		if level<2:
			rod("59544e",face,face+out*.012,.117,n)
			face+=out*.012
		plate(BG_PLANK,x,.303,PackedVector2Array([
			Vector2(z-.458,-.157),Vector2(z-.204,-.157),Vector2(z-.131,.022),
			Vector2(z+.131,.022),Vector2(z+.204,-.157),Vector2(z+.458,-.157),
			Vector2(z+.399,-.218),Vector2(z+.176,-.261),Vector2(z-.176,-.261),
			Vector2(z-.399,-.218)]))
		for offset in [-.311,.311]:
			_coil(x,z+offset,-.149,.163,.114,5,level)
		_coil(x,e*.211,-.184,.213,.129,6,level)
		var hook := Vector3(side*1.316,.192-.015*side*e,e*.474)
		var pivot := Vector3(side*1.316,-.243,e*.474)
		box(BG_EDGE,hook.x,(hook.y+pivot.y)*.5,hook.z,.061,hook.y-pivot.y+.043,.069)
		for pin in [hook,pivot]:
			rod(BG_STEEL,pin-out*.142,pin+out*.047,.067,n)
			if level<2: rod("777269",pin+out*.047,pin+out*.071,.032,6)
		if level==2:
			rod(BG_EDGE,hook+out*.045,hook+out*.096,.084,n)
			continue
		box(BG_STEEL,x,.161,z,.31,.031,.919)
		box(BG_EDGE,side*1.247,.177,z,.021,.017,.912)
		box(BG_STEEL,side*1.279,.293,hook.z,.205,.11,.142)
		rod(BG_EDGE,hook+out*.045,hook+out*.093,.084,n)
		rod("918c81",hook+out*.093,hook+out*.106,.052,n)
		for a in [-1,1]:
			for b in [-1,1]:
				var bolt := axle+Vector3(0,a*.12,b*.12)
				rod(BG_STEEL,bolt-out*.065,bolt+out*.051,.036,8)
				rod("857f76",bolt+out*.051,bolt+out*.071,.019,6)
		if level==0:
			var lead := PackedVector3Array([Vector3(side*1.29,.391,z+e*.209),
				Vector3(side*1.29,.193,z+e*.197),Vector3(side*1.29,.096,z+e*.167),
				Vector3(side*1.29,.078,z+e*.12)])
			tube("2d2b28",lead,.009)
			rod("aab3bc",Vector3(x,.241,z+e*.311),Vector3(side*1.27,.241,z+e*.311),.024,6)
			# White axle index stencilled directly on the cap.
			var digit := ("2" if e==1 else "4") if side>0 else ("1" if e==1 else "3")
			var path: Array = preload("markings.gd").library.digits[digit]
			var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="76"><path transform="translate(%s 5)" fill="#d5cfc1" d="%s"/></svg>'%[(64.-path[0])*.5,path[1]]
			var quad := preload("markings.gd").sheet(svg,.08)
			var index := SurfaceTool.new()
			index.begin(Mesh.PRIMITIVE_TRIANGLES)
			index.set_material(quad.material)
			index.append_from(quad,0,Transform3D(Basis(Vector3.UP,side*PI*.5),face+out*.0015))
			batches["axle%d_%s"%[side,digit]] = index
		# 351049: a single outboard damper beside the leading axle on
		# this flank. The opposite flank is staggered, not a reflected pair.
		if e==side:
			var damper := Vector3(side*1.309,-.229,e*.9)
			rod("37342f",damper,damper+Vector3.UP*.534,.051,n)
			rod("79766f",damper+Vector3.UP*.534,damper+Vector3(0,.613,-e*.072),.03,n)
			box(BG_STEEL,side*1.26,.384,e*.828,.128,.041,.096)
			for h in [.044,.181,.459,.524]:
				rod(BG_STEEL,damper+Vector3.UP*h,damper+Vector3.UP*(h+.017),.056,n)
			box(BG_STEEL,side*1.253,-.08,e*.962,.15,.065,.21)
	# Exposed piston toward the vertical damper, cylinder toward the other axle.
	# The eyes are coaxial with the hanger pins. Keep the necks inside the
	# eye thickness, and the larger sleeve and collars clear of both faces.
	var a_pin := Vector3(side*1.379,.177,side*.474)
	var b_pin := Vector3(side*1.379,.207,-side*.474)
	var axis := (b_pin-a_pin).normalized()
	var stop := b_pin-axis*.112
	rod("9b978f",a_pin+axis*.062,a_pin+axis*.645,.027,n)
	rod(BG_SHADOW,a_pin+axis*.626,stop,.044,n)
	rod(BG_STEEL,stop-axis*.004,b_pin-axis*.062,.027,n)
	if level==2: return
	for at in [a_pin+axis*.113,a_pin+axis*.626,stop-axis*.019]:
		rod("857e73",at,at+axis*.019,.052,n)
	rod(BG_SHADOW,Vector3(x,-.2,0),Vector3(x,.208,0),.04,n)

func gear(kind: int, level: int, original: Array) -> void:
	if kind==1 and series in [Series.B,Series.G]:
		preload("markings.gd").prepare()
		for side in [-1,1]:
			_bg_suspension(side,level)
			box(BG_SHADOW,0,.247,side*.568,2.07,.164,.158)
		box(BG_STEEL,0,-.246,0,2.012,.093,.672)
		box(BG_SHADOW,0,.36,0,2.05,.135,.513)
		if level<2: bogie_cradle(level)
	elif kind==1 and level<2:
		for side in [-1,1]:
			suspension(side,level)
		bogie_cradle(level)
	elif kind==1:
		for side in [-1,1]:
			box(FRAME,side*.981,.239,0,.247,.131,3.12)
			air_spring(side*.979,level)
			for end in [-1,1]:
				rod(LINK,Vector3(side*.86,-.048,end*1.25),Vector3(side*1.32,-.048,end*1.25),.19,8)
	elif level==0:
		var st := surface(STEEL,"wheel")
		var coords: Array = original[kind-1]
		# Retain the original hub and wheel web; exclude legacy flat sprite quads.
		for j in range(0,coords.size(),9):
			var tri := PackedVector3Array()
			for offset in [0,3,6]:
				var k: int = j+offset
				tri.append(Vector3(coords[k],coords[k+1],coords[k+2]))
			if tri[0].distance_to(tri[1])>.82 or tri[1].distance_to(tri[2])>.82 or tri[2].distance_to(tri[0])>.82:
				continue
			for point in tri:
				st.add_vertex(point)
		st.generate_normals()
		rod(IRON,Vector3(-1.21,0,0),Vector3(1.21,0,0),.089,12)
		for side in [-1,1]:
			# Inboard rim flange and hub collar rotate with the wheelset.
			rod("504c46",Vector3(side*.642,0,0),Vector3(side*.665,0,0),.492,36)
			rod("625d54",Vector3(side*.568,0,0),Vector3(side*.643,0,0),.135,16)
			rod(IRON,Vector3(side*.67,0,0),Vector3(side*.79,0,0),.441,36)
			var tire := CylinderMesh.new()
			tire.top_radius = .475
			tire.bottom_radius = .475
			tire.height = .133
			tire.radial_segments = 36
			tire.rings = 0
			tire.cap_top = false
			tire.cap_bottom = false
			surface("635e58").append_from(tire,0,Transform3D(Basis(Vector3.BACK,PI/2),Vector3(side*.722,0,0)))
			rod("232121",Vector3(side*.654,0,0),Vector3(side*.788,0,0),.473,36)
	else:
		var st := surface(STEEL)
		for s in [-1,1]:
			var m := CylinderMesh.new()
			m.radial_segments = 16 if level==1 else 8
			m.rings = 0
			m.top_radius = .475
			m.bottom_radius = .475
			m.height = .13
			st.append_from(m,0,Transform3D(Basis(Vector3.BACK,PI/2),Vector3(.72*s,0,0)))

func add_lods(parent: Node3D,kind: int,side := 0,end := 0) -> void:
	# The wheelsets are common. Only B/G use the coil-sprung frame; both double-deckers use K.
	var family := series if kind==0 or (kind>=4 and kind<=8) or kind==3 else Series.K
	if kind==1 and series in [Series.B,Series.G]: family = Series.G
	# G plug and hinged coaches share the running gear, not the shell or leaves.
	var key: Variant = Vector2i(kind,family)
	if is_g and (kind==0 or (kind>=5 and kind<=8)):
		key = "%s:%d" % [get_script().resource_path,kind]
	if not baked_dir.is_empty() and not cache.has(key):
		var pack := load(baked_dir.path_join(mesh_file(key)))
		if pack == null or not pack.has_meta("lods"):
			push_error("Missing Android coach mesh: " + str(key))
			return
		cache[key] = pack.get_meta("lods")
	if not cache.has(key):
		cache[key] = []
		var original: Array = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/vehicles/yz25k/running_gear.json"))
		for level in 3:
			batches.clear()
			if kind==0:
				body(level)
				# The double-deck shell emits both skins in one sweep. Only
				# the inward skin belongs on the passenger lighting layer.
				for k in ["d9d2c3liner","d9d2c3end_lining"]:
					if batches.has(k):
						_liners[level][k] = batches[k]
						batches.erase(k)
			elif kind==3:
				batches.merge(_liners[level])
				_liners[level].clear()
				interior_batch = true
				cabin(level)
				interior_batch = false
			elif kind==12:
				_side_pads(level)
			elif kind>=10:
				_pipe_part(level,kind==11)
			elif kind==9:
				_head_roll(level)
			elif kind>=4:
				build_leaf(side,end,level)
			else:
				gear_batch = true
				gear(kind,level,original)
				gear_batch = false
			var mesh := ArrayMesh.new()
			for key_name in batches:
				var st: SurfaceTool = batches[key_name]
				if key_name=="ffffffskin":
					st.generate_tangents()
				if key_name in ["ffffffskin","d9d2c3liner","dfd5bdlining_rim"]: st.index()
				st.commit(mesh)
			if kind==0 and level==0:
				_openings.sort_custom(func(a,b): return a.z<b.z)
				mesh.set_meta("saloon_openings",_openings)
			cache[key].append(mesh)
	if kind==0:
		_openings.assign(cache[key][0].get_meta("saloon_openings"))
	for level in 3:
		var mi := MeshInstance3D.new()
		mi.name = "LOD%d"%level
		mi.mesh = cache[key][level]
		if kind==0 or (kind>=5 and kind<=8):
			_fit_glass(mi)
		if kind==3:
			mi.layers |= CABIN_LAYER
			for j in mi.mesh.get_surface_count():
				var mat := mi.mesh.surface_get_material(j) as StandardMaterial3D
				# A small albedo-tinted bounce term keeps seat backs and
				# downward-facing shelves legible without brightening glass.
				var glow := mat.duplicate() as StandardMaterial3D
				if mat.albedo_color.to_html(false)==LAMP:
					glow.emission_energy_multiplier = .83
				else:
					glow.roughness = .81
					glow.metallic_specular = .16
					glow.emission = mat.albedo_color*Color(LAMP)
					glow.emission_energy_multiplier = .19
				mi.set_surface_override_material(j,glow)
				cabin_glow.append(glow)
		mi.visibility_range_begin = [0,55,160][level]
		mi.visibility_range_end = [55,160,0][level]
		parent.add_child(mi)

# Removable tail signal. +Z is the rear of a normally oriented coach.
# Zero means no fixture at all: not even an empty housing between vehicles.
static var tail_meshes: Array[ArrayMesh] = []

func set_tail_end(end: int) -> void:
	var lamp := get_node_or_null("TailSignal") as Node3D
	if end==0:
		if lamp:
			remove_child(lamp)
			lamp.queue_free()
		return
	if not lamp:
		lamp = part(self,"TailSignal",Vector3.ZERO)
		for level in 3:
			if tail_meshes.size()<=level: _make_signal(level)
			var mi := MeshInstance3D.new()
			mi.mesh = tail_meshes[level]
			mi.name = "LOD%d"%level
			mi.visibility_range_begin = [0,55,160][level]
			mi.visibility_range_end = [55,160,0][level]
			lamp.add_child(mi)
	lamp.rotation.y = PI if end<0 else 0.
	lamp.position = Vector3(-end*1.614,2.74,end*12.68)

func _make_signal(level: int) -> void:
	batches.clear()
	var segments: int = [20,12,8][level]
	box("504b42",.057,.035,-.042,.106,.042,.06)
	rod("776b53",Vector3(0,0,-.082),Vector3(0,0,.045),.072,segments)
	if level<2:
		rod("b39568",Vector3(0,0,.044),Vector3(0,0,.062),.077,segments)
		rod("382e2a",Vector3(0,0,.062),Vector3(0,0,.066),.061,segments)
	if level==0:
		for j in 8:
			var p := Vector3(.072*cos(j*PI/4),.072*sin(j*PI/4),0)
			rod("998561",p-Vector3.BACK*.066,p+Vector3.BACK*.044,.006,6)
		grab(Vector3(-.037,.064,-.033),Vector3(.037,.064,-.033),Vector3.UP,.045,.006,.013,level)
	var lens := SphereMesh.new()
	lens.radius = .055
	lens.height = .070
	lens.radial_segments = segments
	lens.rings = [8,4,2][level]
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color("b51308")
	glass.emission_enabled = true
	glass.emission = Color("ff2409")
	glass.emission_energy_multiplier = .85
	glass.roughness = .22
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(glass)
	# SphereMesh duplicates its pole vertices. Skip the zero-area triangles at both poles.
	var arrays := lens.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var axis := Basis(Vector3.RIGHT,PI/2)
	var center := Vector3(0,0,.064 if level<2 else .044)
	for k in range(0,indices.size(),3):
		var p := vertices[indices[k]]
		if (vertices[indices[k+1]]-p).cross(vertices[indices[k+2]]-p).length()<1e-8: continue
		for j in range(k,k+3):
			st.set_normal(axis*normals[indices[j]])
			st.add_vertex(axis*vertices[indices[j]]+center)
	var mesh := ArrayMesh.new()
	for item in batches.values(): item.commit(mesh)
	st.commit(mesh)
	tail_meshes.append(mesh)
	batches.clear()

var _finish_state := []

func _apply_finish(body_data: Dictionary) -> void:
	var state := [body_data.number,body_data.get("lighting",true),body_data.get("weathering",.5)]
	if _finish_state == state: return
	_finish_state = state
	_lighting = body_data.get("lighting",true)
	set_sun_height(_sun_height)
	var amount := 2.*clampf(body_data.get("weathering",.5),0.,1.)
	# Instance data only: the three cached meshes and materials are shared by the fleet.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(series)+":"+str(body_data.number))
	var pattern := rng.randf()
	for part_mesh: MeshInstance3D in find_children("LOD*","MeshInstance3D",true,false):
		part_mesh.set_instance_shader_parameter("vehicle_weathering",amount)
		part_mesh.set_instance_shader_parameter("coach_pattern",pattern)

func set_body_info(body_data: Dictionary, shared: Dictionary) -> void:
	_apply_finish(body_data)
	var signs := get_node_or_null("Markings") as Node3D
	if signs == null: signs = part(self,"Markings",Vector3.ZERO)
	preload("markings.gd").install(signs,body_data,shared,
			bogie_spacing(),is_g,series==Series.T,series==Series.B,series==Series.Z,series in [Series.S,Series.BJ],series==Series.BJ)

func bogie_spacing() -> float:
	return BOGIE_OFFSET

func lamp_positions() -> Array:
	return [Vector2(1.6,3.26),Vector2(4.8,3.26),Vector2(8.,3.26),Vector2(11.2,3.26)]

# Approximate transmitted light in the near field. The unshadowed cabin
# lights must not hit the running gear through the floor. A cone wholly
# outside the wall can light the platform without touching our own body.
func _add_window_spill() -> void:
	var last := {}
	for bay in _openings:
		if bay.w<.8: continue
		var row := Vector2i(int(bay.x),roundi(bay.y))
		if last.has(row) and bay.z-last[row]<2.6: continue
		last[row] = bay.z
		var spot := SpotLight3D.new()
		spot.position = Vector3(bay.x*1.58,bay.y,bay.z)
		spot.basis = Basis.looking_at(Vector3(bay.x,-.83,0),Vector3.UP)
		spot.spot_angle = 43.
		spot.spot_range = bay.y+3.3
		spot.spot_attenuation = 1.22
		spot.spot_angle_attenuation = 1.35
		spot.light_color = Color(LAMP)
		spot.light_energy = .88 if bay.y>2. else .33
		spot.light_specular = 0.
		spot.light_volumetric_fog_energy = 0.
		spot.light_cull_mask = 1
		spot.distance_fade_enabled = true
		spot.distance_fade_begin = 26.
		spot.distance_fade_length = 16.
		spot.visible = false
		window_spill.append(spot)
		add_child(spot)

func _init(variant: Series = Series.K) -> void:
	series = variant
	add_lods(part(self,"Exterior",Vector3.ZERO),0)
	add_lods(part(self,"Interior",Vector3.ZERO),3)
	_add_window_spill()
	if series!=Series.B:
		var fans := preload("res://src/train/ac_rotors.gd").new()
		add_child(fans)
		for ac in roof_centers():
			for shift in [-.304,.304]:
				fans.add_rotor(Vector3(0,DECK+.4845,ac+signf(ac)*.535+shift))
	for side in [-1,1]:
		for e in [-1,1]:
			var leaf := part(self,"Door_%d_%d"%[side,e],Vector3.ZERO)
			leaves[Vector2i(side,e)] = leaf
			add_lods(leaf,4+leaves.size(),side,e)
	for s in [-1,1]:
		if series not in [Series.B,Series.Z]:
			for side in [-1,1]:
				add_lower_socket(s,side)
		var bog := part(self,"bogey_A" if s<0 else "bogey_B",Vector3(0,.523,s*bogie_spacing()))
		add_lods(bog,1)
		for e in [-1,1]:
			var pivot := part(bog,"Axle%d"%(e+1),Vector3(0,-.048,e*1.25))
			pivot.rotation.z = -PI/2
			var wheel := part(pivot,"wheel_%d"%(e+1),Vector3.ZERO)
			wheel.set_meta("roll_radius",.475)
			var hub := part(wheel,"Hub",Vector3.ZERO)
			hub.rotation.z = PI/2
			add_lods(hub,2)
		for j: Vector2 in lamp_positions():
			var lamp := OmniLight3D.new()
			lamp.position = Vector3(0,j.y,j.x*s)
			lamp.omni_range = 3.75 if series in [Series.S,Series.BJ] else 4.15
			lamp.omni_attenuation = .44
			lamp.light_specular = .12
			lamp.light_volumetric_fog_energy = 0.
			lamp.light_color = Color(LAMP)
			lamp.light_cull_mask = CABIN_LAYER
			lamp.light_energy = 0
			lamp.visible = false
			cabin_lights.append(lamp)
			lamp.distance_fade_enabled = true
			lamp.distance_fade_begin = 86
			add_child(lamp)
		rolls[s] = part(self,"HeadRoll%d"%(s+1),Vector3.ZERO)
		add_lods(rolls[s],9)
		pads[s] = part(self,"SidePads%d"%(s+1),Vector3.ZERO)
		add_lods(pads[s],12)
		_update_roll(s)
		var hose := part(self,"Hose%d"%(s+1),Vector3(.47*s,.938,12.75*s))
		hoses[s] = hose
		for j in 8:
			add_lods(part(hose,"Flex%d"%j,Vector3.ZERO),10)
		add_lods(part(hose,"Ferrule",Vector3.ZERO),11)
	_process(0)

# Each section shares the same circled rib profile. Only the rubber stretches;
# the short black ferrule is built in metres, independently of the bend.
const FERRULE_LENGTH := .032
func _pipe_part(level: int, ferrule: bool) -> void:
	var n: int = [12,8,6][level]
	if ferrule:
		rod("322f2c",Vector3.DOWN*FERRULE_LENGTH,Vector3.ZERO,.029,n)
		if level<2:
			rod("41403e",Vector3.DOWN*.032,Vector3.DOWN*.025,.031,n)
			rod("211f1e",Vector3.DOWN*.004,Vector3.UP*.001,.026,n)
		return
	var st := surface(RUBBER,"flex")
	var steps := 24 if level==0 else 1
	for j in steps+1:
		var t := float(j)/steps
		var radius := .0255-.0014*cos(TAU*t*6.) if level==0 else .026
		for k in n:
			var theta := TAU*k/n
			var radial := Vector3(cos(theta),0,sin(theta))
			var slope := .63*sin(TAU*t*6.) if level==0 else 0.
			st.set_normal((radial-Vector3.UP*slope).normalized())
			st.add_vertex(radial*radius+Vector3.UP*(t-.5))
			if j==0: continue
			var a := (j-1)*n+k
			var b := (j-1)*n+(k+1)%n
			for idx in [a,b,a+n,b,b+n,a+n]: st.add_index(idx)

const ROLL_BACK := 13.18
const ROLL_DEPTH := .30
const ROLL_HEIGHT := .136
const ROLL_Y := 3.485
var rolls := {}
var pads := {}
const PAD_BACK := 13.10
const PAD_DEPTH := ROLL_BACK+ROLL_DEPTH-PAD_BACK

# A flat contact strip with radiused shoulders on each jamb. The local front
# is at z=0, so both pads keep the same contact plane even on a curve.
func _side_pads(level: int) -> void:
	var steps: int = [8,4,2][level]
	var st := surface(PAD,"jamb")
	var r := .062
	for side: int in [-1,1]:
		var x := side*.567
		var points := PackedVector3Array()
		var normals := PackedVector3Array()
		for flank: int in [-1,1]:
			for j in steps+1:
				var angle := PI*.5*((float(j)/steps)-1. if flank<0 else float(j)/steps)
				var n := Vector3(sin(angle),0,cos(angle))
				normals.append(n)
				points.append(Vector3(x+flank*(.101-r),0,-r)+n*r)
		var h := Vector3.UP*1.303
		var top := Vector3.UP*3.349
		var left := Vector3(x-.101,0,-PAD_DEPTH)
		var right := Vector3(x+.101,0,-PAD_DEPTH)
		roof_quad(st,left+h,left+top,points[0]+h,points[0]+top,Vector3.LEFT)
		roof_quad(st,right+h,right+top,points[-1]+h,points[-1]+top,Vector3.RIGHT)
		roof_quad(st,left+h,right+h,left+top,right+top,Vector3.FORWARD)
		for i in points.size()-1:
			for k in [0,2,1,1,2,3]:
				st.set_normal(normals[i+k%2])
				st.add_vertex(points[i+k%2]+(h if k<2 else top))
		points.append(right)
		points.append(left)
		for cap: int in [-1,1]:
			var offset := top if cap>0 else h
			for j in points.size():
				var a := points[j]+offset
				var b := points[(j+1)%points.size()]+offset
				var c := Vector3(x,offset.y,-.19)
				for v in ([a,c,b] if cap>0 else [a,b,c]):
					st.set_normal(Vector3.UP*cap)
					st.add_vertex(v)

var roll_peers := {}

func _head_roll(level: int) -> void:
	var n: int = [32,16,8][level]
	var st := surface(RUBBER,"hollow_roll")
	# Separate end annuli: a sharp cut across the soft, smooth inner/outer skins.
	for j in n:
		var a := TAU*j/n
		var b := TAU*((j+1)%n)/n
		var directions := [Vector3(0,cos(a),sin(a)),Vector3(0,cos(b),sin(b))]
		for inner in [false,true]:
			for k in ([0,2,1,1,2,3] if not inner else [0,1,2,1,3,2]):
				var normal: Vector3 = directions[k%2]
				st.set_normal(-normal if inner else normal)
				st.add_vertex(Vector3(.709 if k>=2 else -.709,0,0)+normal*(.118 if inner else ROLL_HEIGHT))
		for side in [-1,1]:
			for k in ([0,2,1,1,2,3] if side>0 else [0,1,2,1,3,2]):
				st.set_normal(Vector3.RIGHT*side)
				st.add_vertex(Vector3(side*.709,0,0)+directions[k%2]*(.118 if k>=2 else ROLL_HEIGHT))

func link_gangway(end: int, other: Node3D, other_end: int) -> void:
	if other and other.has_method("link_gangway"):
		roll_peers[end] = [weakref(other),other_end]
	else:
		roll_peers.erase(end)
	_update_roll(end)

func _update_roll(end: int) -> void:
	var depth := ROLL_DEPTH
	var outward := Vector3.BACK*end
	var back := Vector3(0,ROLL_Y,end*ROLL_BACK)
	var normal := outward
	if roll_peers.has(end) and is_inside_tree():
		var pair: Array = roll_peers[end]
		var peer: Node3D = pair[0].get_ref()
		if peer and peer.is_inside_tree():
			var rel := global_transform.affine_inverse()*peer.global_transform
			var other_back := rel*Vector3(0,ROLL_Y,pair[1]*ROLL_BACK)
			var bisector := (outward-rel.basis.z*int(pair[1])).normalized()
			var gap := (other_back-back).dot(bisector)
			if gap>0. and gap<2.*ROLL_DEPTH:
				depth = maxf(.145,gap*.5)
				normal = bisector
	var rot := Basis(Quaternion(outward,normal))
	var contact := back+normal*depth
	var length := depth+(ROLL_BACK-PAD_BACK)*normal.dot(outward)
	var pad_basis := rot*Basis(Vector3.UP,PI if end<0 else 0.)
	pads[end].transform = Transform3D(pad_basis.scaled_local(Vector3(1.,1.,length/PAD_DEPTH)),
			contact-rot.y*ROLL_Y)
	var bulge := 1.+.55*(1.-depth/ROLL_DEPTH)
	rolls[end].transform = Transform3D(rot.scaled_local(Vector3(1,bulge,depth/(2.*ROLL_HEIGHT))),back+normal*depth*.5)

func link_end(end: int,other: Node3D,half := 12.75) -> void:
	hoses[end].set_meta("peer",weakref(other) if other else null)
	hoses[end].set_meta("half",half)
	link_gangway(end,other,-end)

func _process(_delta: float) -> void:
	if is_inside_tree() and not _route_clock and get_viewport()==get_tree().root: _bind_route_clock()
	if night and _transmission and is_inside_tree(): _update_window_ambient()
	advance_doors(_delta)
	for s in hoses:
		if roll_peers.has(s): _update_roll(s)
		var hose: Node3D = hoses[s]
		var peer: WeakRef = hose.get_meta("peer",null) if hose.has_meta("peer") else null
		var target: Node3D = peer.get_ref() if peer else null
		var tip := Vector3(-.14*s,-.65,.27*s)
		if target and target.is_inside_tree():
			tip = hose.to_local(target.to_global(Vector3(-.47*s,.938,-s*hose.get_meta("half"))))*.5-Vector3.UP*.419
		if hose.has_meta("last_tip") and tip.is_equal_approx(hose.get_meta("last_tip")): continue
		hose.set_meta("last_tip",tip)
		var a := Vector3.ZERO
		var curve := Vector3.DOWN*.09 if target and target.is_inside_tree() else Vector3(.023*s,0,-.032*s)
		var tip_axis := (tip-curve*PI).normalized()
		var last := tip-tip_axis*(FERRULE_LENGTH-.003)
		hose.get_node("Ferrule").transform = Transform3D(Basis(Quaternion(Vector3.UP,tip_axis)),tip)
		for j in 8:
			var t := (j+1)/8.0
			var b := last*t+curve*sin(PI*t)
			var y := (b-a).normalized()
			var x := y.cross(Vector3.RIGHT).normalized()
			hose.get_child(j).transform = Transform3D(Basis(x,b-a+y*.004,x.cross(y)),(a+b)*.5)
			a = b
