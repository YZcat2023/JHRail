extends "res://plugins/vehicles/yz25k/syz25b.gd"

# Low, paired doors inboard of the bogies. Dimensions estimated from BJ photo.
const BAY_WIDTH := .78
const PITCH := BAY_WIDTH + .55
const DOOR := 4.5 * PITCH
const HALF_LEAF := .615
var partners := {}

# One finish per coach, not per door, camera distance or animation frame.
var door_finish := randi_range(1,3)

func _init() -> void:
	super(Series.BJ)
	for key in leaves:
		var twin := part(self,"Inner_%s_%s"%[key.x,key.y],Vector3.BACK*key.y*HALF_LEAF)
		for mi in leaves[Vector2i(-key.x,key.y)].get_children():
			var second := mi.duplicate() as MeshInstance3D
			second.rotation.y=PI
			second.position.z=key.y*(2.*DOOR-HALF_LEAF)
			second.position.x=0.
			twin.add_child(second)
		partners[key]=twin

	_apply_door_finish()

func set_body_info(body_data: Dictionary, shared: Dictionary) -> void:
	super.set_body_info(body_data,shared)
	door_finish = int(body_data.get("door_finish",0))
	if door_finish==0: door_finish = 1+posmod(hash("BJ-door:"+str(body_data.number)),3)
	_apply_door_finish()

func _apply_door_finish() -> void:
	for leaf in leaves.values()+partners.values():
		for lod in leaf.get_children():
			if not lod is MeshInstance3D: continue
			for i in lod.mesh.get_surface_count():
				var mat = lod.mesh.surface_get_material(i)
				if mat.resource_name!="CoachSkin": continue
				if door_finish==2:
					lod.set_surface_override_material(i,null)
					continue
				var finish := mat.duplicate() as StandardMaterial3D
				finish.albedo_texture = null
				finish.albedo_color = Color("b54926")
				if door_finish==3:
					finish.albedo_color = Color("bcbab4")
					finish.metallic = .65
					finish.roughness = .44
				lod.set_surface_override_material(i,finish)

func surface(color: String,group := "") -> SurfaceTool:
	if color in [INDIGO,BLUE]: color="e28321"
	if color in [PORCELAIN,SAGE]: color="f4e9cb"
	if color in ["e28321","f4e9cb"] and group=="": group="coach_paint"
	return super.surface(color,group)

func _door_center() -> float:
	return DOOR

func build_side(side: int,level: int) -> void:
	var wall = Shell.new(self,side)
	for j in 10:
		_window(wall,level,(j-4.5)*PITCH,3.62,BAY_WIDTH,j in [0,1,8,9],.66)
	for j in 8:
		_window(wall,level,(j-3.5)*PITCH,1.437,BAY_WIDTH,false,.70)
	for e in [-1,1]:
		for j in 4:
			if e<0 and j==3: continue
			_window(wall,level,e*(DOOR+1.55+j*1.55 if e<0 or j<2 else DOOR+4.41+(j-2)*.92),2.455,.57 if e>0 and j>=2 else .94,j==1)
		_side_vent(wall,e,level)
		_skirt(wall,e)
		wall.notch(e*DOOR,2.*HALF_LEAF,1.011,2.93)
		box("b2aaa0",side*1.59,2.991,e*DOOR,.078,.034,1.35)
	wall.build(-END_Z,END_Z,1.011,SHOULDER)

# Fixed apron outside the moving leaf. Keep paint continuous with the flank.
func _skirt(wall: Shell,e: int) -> void:
	var z := DOOR+HALF_LEAF
	var a := Vector2(e*z,1.011)
	var b := Vector2(e*(z+.96),1.011)
	var c := Vector2(e*(z+.53),.51)
	var d := Vector2(e*z,.51)
	for f in [1,-1]:
		var x: float = wall.front if f==1 else wall.back
		var st: SurfaceTool = wall.outer if f==1 else wall.inside
		var n: Vector3 = Vector3.RIGHT*wall.side*f
		wall._tri(st,wall._point(a,x),wall._point(b,x),wall._point(c,x),n)
		wall._tri(st,wall._point(a,x),wall._point(c,x),wall._point(d,x),n)
	wall._return(b,c,Vector3(0,-.43,.501*e).normalized())
	# Continue the folded well below the fixed threshold, not on the door.
	var inner := e*(DOOR-HALF_LEAF)
	var outer := e*(z+.53)
	var u := Vector3(wall.side*1.555,.51,inner)
	var v := Vector3(wall.side*1.555,.51,outer)
	var w := Vector3(wall.side*1.316,.25,inner)
	var q := Vector3(wall.side*1.316,.25,outer-e*.26*.43/.501)
	var n_fold := Vector3(wall.side*.26,-.239,0).normalized()
	wall._tri(wall.outer,u,v,w,n_fold)
	wall._tri(wall.outer,w,v,q,n_fold)
	var inset := Vector3.LEFT*wall.side*.035
	roof_quad(wall.inside,u+inset,v+inset,w+inset,q+inset,-n_fold)
	roof_quad(wall.inside,v,q,v+inset,q+inset,Vector3(0,-.43,.501*e).normalized())
	roof_quad(wall.inside,w,q,w+inset,q+inset,Vector3.DOWN)
	roof_quad(wall.inside,u,Vector3(u.x,u.y,e*z),u+inset,Vector3(u.x,u.y,e*z)+inset,Vector3.UP)
	wall._return(d,a,Vector3.FORWARD*e)

func build_leaf(side: int,end: int,level: int) -> void:
	door_half(side,end,level,false)

func door_half(side: int,end: int,level: int,second: bool) -> void:
	var edge := -end if second else end
	var z := end*(DOOR-HALF_LEAF*.5)
	var door = Shell.new(self,side,true)
	door.opening(Vector2(z,2.42),Vector2(.345,.785),.086,level)
	door.build(z-HALF_LEAF*.5,z+HALF_LEAF*.5,.51,2.93)
	box(RUBBER,side*1.557,1.72,z+edge*.301,.011,2.42,.012)
	if level<2:
		var a := Vector3(side*1.556,1.632,z+edge*.224)
		grab(a,a+Vector3.UP*.327,Vector3.RIGHT*side,.062,.013,.031,level)

func advance_doors(delta: float) -> void:
	for side in [-1,1]:
		var target := 1. if opening[side] else 0.
		if phase[side]==target: continue
		var t := move_toward(float(phase[side]),target,delta/1.85)
		phase[side]=t
		for end in [-1,1]:
			var key := Vector2i(side,end)
			var x: float = side*.135*smoothstep(0.,.25,t)
			var dz: float = end*HALF_LEAF*smoothstep(.25,1.,t)
			leaves[key].position=Vector3(x,0,-dz)
			partners[key].position=Vector3(x,0,end*HALF_LEAF+dz)

# Recessed maker plate on the service panel inboard of each grille.
# Bake the worn enamel into the small atlas too, so GLB previews retain it.
static var badge: StandardMaterial3D

static func _maker_plate() -> StandardMaterial3D:
	if badge: return badge
	var artwork := '<svg xmlns="http://www.w3.org/2000/svg" width="384" height="152"><rect width="384" height="152" fill="#705128"/><rect x="5" y="5" width="374" height="142" rx="4" fill="#bd9343" stroke="#dfbd73" stroke-width="3"/><g fill="#c62113">'
	artwork += """<path fill="none" stroke="#ce2015" stroke-width="15" stroke-linecap="round" stroke-linejoin="round" d="M31 121Q91 119 125 32L110 86 M123 112L177 31 M150 76L226 62 M197 112L248 28 M236 121Q273 99 304 32 M294 41C362 7 374 68 304 73L343 116"/></g></svg>"""
	var im := Image.new()
	var error := im.load_svg_from_string(artwork)
	assert(error==OK)
	var noise := FastNoiseLite.new()
	noise.seed = 345078
	noise.frequency = .045
	noise.fractal_octaves = 4
	for y in im.get_height():
		for x in im.get_width():
			var p := Vector2(x,y)
			var pit := noise.get_noise_2dv(p*5.7)
			var tarnish := noise.get_noise_2dv(p)
			var edge := 1.-smoothstep(0.,17.,minf(mini(x,383-x),mini(y,151-y)))
			var wear := clampf(.29+.36*edge+.35*tarnish+.23*pit,.035,.89)
			var ink := im.get_pixel(x,y).lerp(Color("382e21"),wear)
			if pit>.56: ink=ink.lerp(Color("655235"),.72)
			im.set_pixel(x,y,ink)
	im.generate_mipmaps()
	badge=StandardMaterial3D.new()
	badge.resource_name="JHRail_BurnishedBrass"
	badge.albedo_texture=ImageTexture.create_from_image(im)
	badge.texture_repeat=false
	badge.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	badge.metallic=.32
	badge.roughness=.72
	return badge

func roof_unit(end: int,level: int) -> void:
	super.roof_unit(end,level)
	var st: SurfaceTool = batches.get("maker_plate")
	if not st:
		st=SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(_maker_plate())
		batches["maker_plate"]=st
	var z := end*(11.233-.648*AC_SCALE.z)
	var y := AC_BASE+.19*AC_SCALE.y
	for side: int in [-1,1]:
		var n := Vector3.RIGHT*side
		var center := Vector3(1.178*side,y,z)
		if level<2: box("51432d",side*1.175,y,z,.007,.157,.394)
		for k in [0,2,1,1,2,3]:
			var u := float(k%2)
			var v := float(k/2)
			st.set_normal(n)
			st.set_uv(Vector2(u,1.-v))
			st.add_vertex(center+n*.002+Vector3.UP*(v-.5)*.15+Vector3.FORWARD*side*(u-.5)*.382)
		if level==0:
			for e in [-1,1]:
				var p: Vector3 = center+Vector3.BACK*e*.176
				rod("7e6d4e",p+n*.001,p+n*.005,.007,8)
