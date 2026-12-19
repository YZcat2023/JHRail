extends RefCounted

# Reference order: rendered cottage, earth, timber gallery, shed, concrete,
# two-storey tiled, tiled bungalow, red brick. Dimensions in metres.
const WIDTHS := [8.2,9.6,9.4,6.8,9.2,8.8,9.0,8.4,8.6,9.0,9.0,9.2,8.8]
const DEPTHS := [5.6,5.3,5.8,4.5,5.6,6.0,5.7,5.8,5.5,5.8,5.8,5.6,5.8]
const RISES := [1.15,1.55,1.35,1.05,0.,0.,0.,1.55,1.4,1.35,1.35,0.,1.45]
const FINISH := preload("res://src/scenery/rural_surface.gdshader")
var groups := {}
var style: int
var wood: Material
var trim: Material
var cement: Material
var glass: Material
var wall: Material
var brick: Material
var eaves := PackedVector3Array()

func texture(mode: int, color: String, tile_style := 0) -> Material:
	var m := ShaderMaterial.new()
	m.shader = FINISH
	m.set_shader_parameter("finish", mode)
	m.set_shader_parameter("tint", Color(color))
	m.set_shader_parameter("tile_style", tile_style)
	return m

func batch(m: Material) -> SurfaceTool:
	if not groups.has(m):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		groups[m] = st
	return groups[m]

func box(m: Material, x: float, y: float, z: float, w: float, h: float, d: float, pitch := 0.0) -> void:
	# Only structural parts: keep bars, glass, equipment and thin trim precise.
	if m != glass and w >= 1.0 and d >= 0.14 and h >= 0.055 and (h <= 0.65 or h >= 2.0):
		var edges := preload("res://src/city/city_batch.gd").new()
		edges.streams["house"] = {"st": batch(m), "mat": m, "color": true}
		edges.box("house", m, Vector3(x,y,z), Vector3(w,h,d), Basis(Vector3.RIGHT,pitch), Color.WHITE, 1.0 / maxf(w,d))
		return
	var b := BoxMesh.new()
	b.size = Vector3(w,h,d)
	batch(m).append_from(b,0,Transform3D(Basis(Vector3.RIGHT,pitch),Vector3(x,y,z)))

func opening(x: float, floor_y: float, z: float, door: bool, w: float) -> void:
	var h := 2.42 if door else 1.53
	var y := floor_y + (0.0 if door else .86) + h/2
	var frame := trim if door else wood
	box(cement,x,y,z+.023,w+.21,h+.18,.075)
	box(wood,x,y,z+.065,w+.09,h+.06,.07)
	box(glass,x,y,z+.104,w,h,.022)
	var bars := roundi(w/.14) if style==2 else (2 if door else 4)
	for i in bars+1:
		box(frame,x-w/2+w*i/bars,y,z+.134,.035 if i%2 else .061,h,.057)
	for f: float in [0.,.41,.79,1.]:
		box(frame,x,y+h*(f-.5),z+.139,w+.06,.055,.065)
	if door:
		var leaves := 6 if w>3 else 2
		for i in leaves:
			var xx := x-w/2+w*(i+.5)/leaves
			var panel := 1.05 if style in [2,7] else 1.92
			box(trim,xx,floor_y+panel/2,z+.16,w/leaves-.02,panel,.067)
			for yy: float in [.065,panel-.065]:
				box(wood,xx,floor_y+yy,z+.205,w/leaves-.04,.065,.032)
			box(wood,xx-w/leaves/2+.04,floor_y+panel/2,z+.205,.055,panel,.035)
		box(cement,x,floor_y-.08,z+.28,w+.36,.15,.6)
	else:
		box(cement,x,y-h/2-.07,z+.14,w+.32,.105,.32)
	if style==2:
		for i in 6:
			box(wood,x,y+.05+i*.105,z+.175,w,.023,.025)

func gallery(w: float, z: float, y: float) -> void:
	var mat := wood if style==2 else cement
	box(mat,0,y-.1,z+.64,w+.14,.2,1.33)
	for side: float in [-1.,1.]:
		for ratio: float in [.17,.48]:
			var x := side*w*ratio
			box(mat,x,y+.51,z+1.2,.17,1.02,.18)
			if style==2:
				box(wood,x,y-.1,z+1.2,.18,6.25,.18)
			else:
				box(cement,x,y-.26,z+.6,.18,.19,1.3)
		for j in 3:
			box(wood,side*(w/2-.1),y+.31+j*.3,z+.6,.049,.048,1.24)
	for j in 3:
		box(wood,0,y+.31+j*.3,z+1.2,w,.055,.065)
	if style==2:
		for i in 45:
			box(wood,w*(i/44.-.5),y+.46,z+1.2,.047,.92,.048)
	if style==4:
		box(brick,0,y+.29,z+1.19,w,.58,.21)
		for i in 19:
			box(cement,w*(i/18.-.5),y+.74,z+1.2,.086,.32,.15)

func roof(w: float, z: float, y: float, rise: float) -> void:
	var edge := z+(1.63 if style in [2,4,7] else .65)
	var span := w+.82
	var back := -z-.56
	var mid := (edge+back)/2
	var run := (edge-back)/2
	if rise==0.:
		box(cement,0,y,mid,span,.21,2*run)
		box(wall,0,y+.29,edge-.09,span,.58,.18)
		box(cement,0,y+.61,edge-.09,span+.08,.065,.24)
		for side: float in [-1.,1.]:
			box(cement,side*(span/2-.1),y+.26,mid,.18,.52,2*run-.36)
			box(cement,side*(w/2-.13),y-.22,(z+edge)/2,.22,.25,edge-z)
		box(cement,w/2+.062,y/2,z-.2,.108,y,.11)
		if style==4:
			for side: float in [-1.,1.]:
				for i in 6:
					var support_z := back+.3+i*(run*2-.6)/5
					var support_h := .85-.035*(support_z-mid)
					box(wood,side*(w/2-.12),y+support_h/2,support_z,.09,support_h,.09)
			box(wood,0,y+.74,edge-.24,w,.12,.12)
			box(PropMeshFactory.mat(Color('455a63')),0,y+.88,mid,span+.18,.085,2*run+.14,.035)
	else:
		var tile := PropMeshFactory.mat(Color('505052'))
		tile.normal_enabled = true
		tile.normal_texture = PropMeshFactory._tex(PropMeshFactory.TEX_BUILDINGS + "clay_roof_tiles_nor_gl_1k.jpg")
		PropMeshFactory._attach_snow_coat(tile)
		PropMeshFactory._wet_surface(tile,true)
		tile.uv1_scale = Vector3(5,2,1)
		var slope := atan2(rise,run)
		var length := sqrt(run*run+rise*rise)
		# Match the roof plane at each wall, including asymmetric overhangs.
		var rear_h := rise*(run-mid-z)/run
		var front_h := rise*(run+mid-z)/run
		box(wall,0,y+rear_h/2,-z+.12,w,rear_h,.24)
		box(wall,0,y+front_h/2,z-.12,w,front_h,.24)
		for side: float in [-1.,1.]:
			# Append indexed faces like the BoxMeshes in the same wall batch.
			var gable := SurfaceTool.new()
			gable.begin(Mesh.PRIMITIVE_TRIANGLES)
			var x_end := side*w/2
			for v: Vector3 in [Vector3(x_end,y,-z), Vector3(x_end,y+rear_h,-z),
					Vector3(x_end,y+rise,mid), Vector3(x_end,y+front_h,z), Vector3(x_end,y,z)]:
				gable.set_normal(Vector3.RIGHT*side)
				gable.set_uv(Vector2(v.z,v.y))
				gable.add_vertex(v)
			var indices := PackedInt32Array([0,1,2, 0,2,4, 2,3,4])
			if side>0: indices.reverse()
			for idx in indices:
				gable.add_index(idx)
			batch(wall).append_from(gable.commit(),0,Transform3D.IDENTITY)
			box(tile,0,y+rise/2,mid+side*run/2,span,.13,length,side*slope)
			var cols := ceili(span/.19)
			for i in cols:
				var x := span*((i+.5)/cols-.5)
				box(tile,x,y+rise/2+.076,mid+side*run/2,.085,.073,length+.055,side*slope)
			for i in ceili(length/.24):
				var t := i*.24/length
				box(tile,0,y+rise*t+.105,mid+side*run*(1-t),span,.026,.043,side*slope)
			box(wood,0,y-.09,mid+side*(run-.09),span-.08,.16,.13)
			for i in 20:
				box(wood,(w-.1)*(i/19.-.5),y-.12+rise*.5,mid+side*run/2,.077,.105,length,side*slope)
		box(tile,0,y+rise+.11,mid,span+.13,.2,.24)
	eaves = PackedVector3Array([Vector3(-span/2,y,edge),Vector3(span/2,y,edge),Vector3(span/2,y,back),Vector3(-span/2,y,back)])

func build(kind: int, width := 0.0, depth := 0.0, pitch_rise := -1.0) -> ArrayMesh:
	groups.clear()
	style = kind
	var w := width if width>0 else float(WIDTHS[kind])
	var z := (depth if depth>0 else float(DEPTHS[kind]))/2
	var floors := 2 if kind in [2,4,5,7,9,10,12] else 1
	var top := .4+floors*3.1
	wood = texture(3,'435748' if kind==7 else ('4b3c33' if kind>=8 else '514139'))
	trim = texture(3,['665045','463325','513731','483324','76392e','65493e','873f40','465b47','4a3930','4f4038','3f4a4f','5a4a3c','4e3b32'][kind])
	cement = texture(5,'a49e91')
	brick = texture(1,'ae6844')
	wall = texture(0,'b6afa0')
	if kind==1: wall=texture(4,'c59964')
	if kind==2: wall=texture(0,'d0b591')
	if kind in [3,7]: wall=brick
	if kind==5: wall=texture(0,'a39e91')
	if kind==8: wall=brick
	if kind==9: wall=texture(2,'e2ded4')
	if kind==10: wall=texture(2,'eeece6',1)
	if kind==11: wall=texture(2,'e8e6de',2)
	if kind==12: wall=texture(2,'e5ded0',3)
	glass=PropMeshFactory.mat(Color('394b56'),.2,.23)
	box(cement,0,.2,0,w+.13,.4,z*2+.12)
	box(wall,0,(top+.4)/2,-z+.12,w,top-.4,.24)
	for side: float in [-1.,1.]:
		box(wall,side*(w/2-.12),(top+.4)/2,0,.24,top-.4,2*z-.48)
		if kind!=3:
			for level in floors:
				var y := 2.+level*3.1
				box(wood,side*(w/2+.015),y,-.62,.07,1.52,1.18)
				box(glass,side*(w/2+.06),y,-.62,.03,1.36,1.04)
				for j in 5:
					box(wood,side*(w/2+.09),y,-1.08+j*.23,.045,1.38,.026)
				box(cement,side*(w/2+.16),y+.8,-.62,.42,.085,1.44)
	if kind==3:
		for side: float in [-1.,1.]:
			box(brick,side*(w/4+.31),.84,z-.12,w/2-.62,.88,.24)
			for x: float in [.79,w/2-.18]:
				box(brick,side*x,1.95,z-.12,.36,3.1,.35)
		box(wood,0,top-.08,z,w,.22,.25)
		box(wood,0,1.1,-z+.7,w-.5,.085,.9)
	else:
		var facade := texture(2,'e5e3dc') if kind in [5,6] else wall
		for level in floors:
			var fy := .4+3.1*level
			var front := z+(.76 if kind==5 and level==1 else 0.)
			box(facade,0,fy+1.55,front-.12,w,3.1,.24)
			if kind==5 and level==1:
				box(cement,0,fy-.09,z+.38,w,.18,.82)
				for side: float in [-1.,1.]:
					box(wall,side*(w/2-.12),fy+1.55,z+.14,.24,3.1,.76)
			if kind==1:
				opening(w*.14,fy,front,true,1.04)
				opening(-w*.32,fy,front,false,.79)
				box(cement,0,.32,front+.49,w+.4,.23,1.02)
				for i in 9:
					box(wood,-2.21+i*.09,.98,front+.32,.063,1.24+.21*sin(i),.065,.22)
			elif kind==7 and level==1:
				for side: float in [-1.,1.]: opening(side*w*.24,fy,front,true,1.54)
			else:
				opening(0.,fy,front,level==0 or kind!=5,3.36 if kind==2 else (1.94 if kind==6 else 1.28))
				for side: float in [-1.,1.]:
					opening(side*w*.327,fy,front,kind==0 and side<0,1.29 if kind!=1 else .92)
			if kind in [2,4,7] and level==1: gallery(w,z,fy)
		if kind==0:
			var tank := CylinderMesh.new()
			tank.top_radius=.31
			tank.bottom_radius=.31
			tank.height=.85
			batch(PropMeshFactory.mat(Color('b9bcb7'),.31,.56)).append_from(tank,0,Transform3D(Basis.IDENTITY,Vector3(-2.6,top+1.43,0)))
		if kind==5: z+=.76
	roof(w,z,top,pitch_rise if pitch_rise>=0 else float(RISES[kind]))
	var mesh := ArrayMesh.new()
	for material in groups:
		var st: SurfaceTool=groups[material]
		st.set_material(material)
		st.commit(mesh)
	mesh.set_meta('rain_eaves',eaves)
	return mesh
