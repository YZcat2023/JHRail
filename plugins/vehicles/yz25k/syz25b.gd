extends "res://plugins/vehicles/yz25k/coach.gd"

# SYZ25B UV limits u=1.4..1014.2; both sides use the same longitudinal datum.
# Landings and the stepped floor follow the separate S25Bin interior.
const PORCELAIN := "ebebe8"
const INDIGO := "254469"
const SAGE := "97a49d"
const SCARLET := "db1515"
const ROOF := "a7adb6"
const LOW := .521
const HIGH := 2.492
const LANDING := 1.257
const SHOULDER := 4.059
const AC_BASE := 4.115
const AC_SCALE := Vector3(1.175,1.09,1.2325)

const Shell = preload("coach_shell.gd")

func _init(kind: Series = Series.S) -> void:
	super(kind)
	for fan: Node3D in get_node("ACRotors").get_children():
		fan.position = _unit_transform(signi(int(fan.position.z)))*fan.position
		fan.scale = Vector3(AC_SCALE.x,AC_SCALE.y,AC_SCALE.x)
func bogie_spacing() -> float:
	return 9.25

func lamp_positions() -> Array:
	return [Vector2(1.58,1.993),Vector2(4.74,1.993),Vector2(1.58,4.108),
			Vector2(4.74,4.108),Vector2(7.84,3.63),Vector2(10.95,3.63)]

func surface(color: String, group := "") -> SurfaceTool:
	if color in ["244574","2b4b75"]: color=end_paint()
	if color==BLUE: color=INDIGO
	if color in [PORCELAIN,INDIGO,SAGE,SCARLET,"b54926","70847f"] and group=="": group="coach_paint"
	return super.surface(color,group)

func end_paint() -> String:
	return "b54926" if series==Series.BJ else "70847f"

func roof_centers() -> Array:
	return [-11.233,11.233]

func _unit_transform(end: int) -> Transform3D:
	var base := Vector3(0,DECK,end*11.233)
	return Transform3D(Basis.from_scale(AC_SCALE),Vector3(0,AC_BASE,base.z)-base*AC_SCALE)

func roof_unit(end: int, level: int) -> void:
	# Refit the curved assembly about its own mounting face, not the coach.
	var shell := batches
	batches = {}
	_ac_unit(end,level)
	var trans := _unit_transform(end)
	for key in batches:
		var raw: ArrayMesh = batches[key].commit()
		var item := SurfaceTool.new()
		item.begin(Mesh.PRIMITIVE_TRIANGLES)
		item.set_material(raw.surface_get_material(0))
		item.append_from(raw,0,trans)
		shell["hvac%d"%end+key]=item
	batches = shell
	# Recessed twin louvre on the outboard cap.
	box("434644",0,4.365,end*12.74,.568,.282,.012)
	for side in [-1,1]:
		box(AC_ALLOY,side*.139,4.365,end*12.748,.258,.252,.008)
		for j in (4 if level<2 else 2):
			box("555956",side*.139,4.365+(j-1.5 if level<2 else j-.5)*.05,end*12.756,.205,.021,.012)

func cut_crown(level: int) -> void:
	var profile := PackedVector2Array([Vector2(0,4.75),Vector2(.588,4.701),Vector2(1.15,4.544),
			Vector2(1.399,4.394),Vector2(1.504,4.232),Vector2(1.534,4.123),Vector2(1.555,SHOULDER)])
	if level==2: profile=PackedVector2Array([profile[0],profile[2],profile[3],profile[6]])
	var shell := surface(ROOF,"vault")
	var end_wall := surface(PORCELAIN,"crown_end")
	for side: int in [-1,1]:
		for j in profile.size()-1:
			var steps := 3 if level==0 else 1
			for sub in steps:
				var edge := PackedVector3Array()
				var normals := PackedVector3Array()
				for k in 2:
					var t := float(sub+k)/steps
					var prev := profile[j-1] if j else Vector2(-profile[1].x,profile[1].y)
					var after := profile[mini(profile.size()-1,j+2)]
					var pt := profile[j].cubic_interpolate(profile[j+1],prev,after,t)
					var tangent := (profile[j+1]-prev).lerp(after-profile[j],t)
					normals.append(Vector3(-side*tangent.y,tangent.x,0).normalized())
					edge.append(Vector3(side*pt.x,pt.y,0))
				for k in ([0,1,2,1,3,2] if side>0 else [0,2,1,1,2,3]):
					roof_vertex(shell,edge[k%2]+Vector3.BACK*(-9.553 if k<2 else 9.553),normals[k%2])
				for end: int in [-1,1]:
					var a := edge[0]+Vector3.BACK*end*9.553
					var b := edge[1]+Vector3.BACK*end*9.553
					var base := Vector3(0,SHOULDER,end*9.553)
					for v in ([a,b,base] if side==end else [b,a,base]):
						end_wall.set_normal(Vector3.BACK*end)
						end_wall.add_vertex(v)
		_end_deck(side,level)
		box(end_paint(),0,3.8345,side*12.71,.88,.449,.081)
		box("8e969b",side*1.559,4.054,0,.026,.035,2.*(12.75-CORNER))

# Radius stays inside the short fixed pier beyond the sliding door.
const CORNER := .10
const END_X := 1.555-CORNER
const END_Z := 12.75-CORNER

func _arc(side: int,end: int,i: int,count: int) -> Vector3:
	var angle := PI*.5*i/count
	return Vector3(side*cos(angle),0,end*sin(angle))

func _end_deck(end: int,level: int) -> void:
	var st := surface(ROOF,"rounded_deck")
	var count: int = [8,4,2][level]
	var center := Vector3(0,SHOULDER,end*9.553)
	var lift := Vector3.UP*(AC_BASE-SHOULDER)
	for side: int in [-1,1]:
		var pivot := Vector3(side*END_X,SHOULDER,end*END_Z)
		var edge := [center+Vector3.RIGHT*side*1.555]
		for i in count+1: edge.append(pivot+_arc(side,end,i,count)*CORNER)
		edge.append(Vector3(0,SHOULDER,end*12.75))
		for i in edge.size()-1:
			var a: Vector3 = edge[i]
			var b: Vector3 = edge[i+1]
			var na := _arc(side,end,clampi(i-1,0,count),count)
			var nb := _arc(side,end,clampi(i,0,count),count)
			for j in ([0,1,2,1,3,2] if side==end else [0,2,1,1,2,3]):
				st.set_normal(na if j%2==0 else nb)
				st.add_vertex((a if j%2==0 else b)+(lift if j>=2 else Vector3.ZERO))
			for face in [1,-1]:
				for v in ([center,a,b] if side*end==face else [center,b,a]):
					st.set_normal(Vector3.UP*face)
					st.add_vertex(v+(lift if face>0 else Vector3.ZERO))

func _z(u: float) -> float:
	return (u-507.8)*25.5/1012.8

func paint_skin() -> Texture2D:
	return Shell.texture(series==Series.BJ)

func _window(wall,level: int,z: float,y: float,width: float,split: bool,height := -1.) -> void:
	if height<0.: height = .82 if series==Series.BJ else .611
	wall.opening(Vector2(z,y),Vector2(width,height),.074,level)
	if level<2: window_trim(wall.side,z,width+.048,false,level,height+.048,.043,y,.098)
	if split: box("7c8587",wall.side*1.535,y+.092,z,.035,.031,width-.039)

func _side_vent(wall: Shell,end: int,level: int) -> void:
	# Cut both skins in the sweep. A notch has jambs and a head but no sill.
	var z := end*12.15
	var side := wall.side
	wall.notch(z,.32,3.571,3.821)
	wall._return(Vector2(z-.16,3.571),Vector2(z+.16,3.571),Vector3.UP)
	var count: int = [9,5,3][level]
	var pitch := .25/count
	var blade := BoxMesh.new()
	blade.size = Vector3(.035,.003,.32)
	var tilt := Basis(Vector3.BACK,-side*.51)
	var st := surface("a7a89e")
	for j in count:
		var center := Vector3(side*(wall.front-.022),3.571+(j+.5)*pitch,z)
		st.append_from(blade,0,Transform3D(tilt,center))

func build_side(side: int,level: int) -> void:
	var wall = Shell.new(self,side)
	for u in [182.5,832.5]: _window(wall,level,_z(u),3.589,.566,false)
	for j in 9:
		var z := _z(238.5+67*j)
		_window(wall,level,z,3.589,1.075,j%2==1)
		_window(wall,level,z,1.506,1.075,j%2==1)
	for bay in [[65.5,.566,false],[135.5,.566,true],[891.5,1.075,true],[949.5,.566,false]]:
		_window(wall,level,_z(bay[0]),2.469,bay[1],bay[2])
	for end in [-1,1]:
		wall.notch(end*12.15,.889,1.011,3.294)
		_side_vent(wall,end,level)
		vestibule_door(side,end,level)
	wall.build(-END_Z,END_Z,1.011,SHOULDER)

func build_leaf(side: int,end: int,level: int) -> void:
	var z := end*12.15
	var door = Shell.new(self,side,true)
	door.opening(Vector2(z,2.603),Vector2(.529,1.148),.075,level)
	door.build(z-.4445,z+.4445,.574,3.294)
	for j in 3:
		box("a6aaa2",side*1.568,2.432+j*.088,z,.021,.022,.531)
	if level<2:
		box(ALLOY,side*1.565,1.35,z,.012,.123,.087)
		var latch := Vector3(side*1.559,1.953,z-end*.336)
		rod(IRON,latch,latch+Vector3.RIGHT*side*.032,.035,10)
		grab(latch,latch+Vector3.DOWN*.158,Vector3.RIGHT*side,.057,.011,.026,level)

# Keep the end door's unindexed contour vertices separate from indexed boxes.
# Seen from outside, the handle is on the right and points into the leaf.
func end_door(end: int,level: int) -> void:
	var out := Vector3.BACK*end
	var right := Vector3.RIGHT*end
	var paint := end_paint()
	glazed_panel(Vector3(0,2.28,end*12.756),out,
			Vector2(.88,1.94),Vector2(.64,1.082),.109,.14,.298,paint,level)
	if level<2:
		for face: int in [-1,1]:
			var latch := Vector3(end*.324,1.985,end*(12.756+.071*face))
			rod(ALLOY,latch,latch+out*face*.04,.039,10)
			grab(latch,latch-right*.166,out*face,.067,.014,.033,level)

func end_side_wall(side: int,end: int,level: int) -> void:
	var wall := surface("ffffff","skin")
	var liner := surface("d9d2c3","end_lining")
	var n := Vector3.BACK*end
	var count: int = [8,4,2][level]
	var pivot := Vector3(side*END_X,0,end*END_Z)
	for i in count:
		for k in ([0,1,2,1,3,2] if side==end else [0,2,1,1,2,3]):
			var normal := _arc(side,end,i+k%2,count)
			var y := 1.011 if k<2 else SHOULDER
			wall.set_normal(normal)
			wall.set_uv2(Shell.metric(Vector3(0,y,end*(END_Z+CORNER*PI*.5*(i+k%2)/count))))
			wall.set_uv(Vector2(12.75+end*(END_Z+.098*float(i+k%2)/count),y)/Vector2(28,4.375))
			wall.add_vertex(pivot+normal*CORNER+Vector3.UP*y)
	for span in [[.44,1.43],[1.43,END_X]]:
		for k in ([0,1,2,1,3,2] if side!=end else [0,2,1,1,2,3]):
			var y := 1.011 if k<2 else SHOULDER
			var x: float = span[k%2]
			wall.set_normal(n)
			wall.set_uv2(Shell.metric(Vector3(0,y,end*(END_Z+CORNER*PI*.5+END_X-x))))
			wall.set_uv(Vector2(27.01+.95*(x-.44) if span[0]<1.43 or series==Series.BJ else 23.9+x-1.43,y)/Vector2(28,4.375))
			wall.add_vertex(Vector3(side*x,y,end*12.75))
	var a := Vector3(side*.44,.982,end*12.669)
	var b := Vector3(side*1.465,.982,end*12.669)
	roof_quad(liner,a,b,a+Vector3.UP*3.077,b+Vector3.UP*3.077,-n)
	roof_quad(liner,a,a+Vector3.UP*3.077,a+n*.082,a+n*.082+Vector3.UP*3.077,Vector3.LEFT*side)

func _door_center() -> float:
	return 12.15

func _well() -> void:
	# The belly narrows in both axes; link the three footprint rings and
	# close the end ramps. No box corners sticking through the sloping skin.
	var skin := surface(INDIGO,"paint_break")
	var flank := surface("ffffff","skin")
	var rings := [Vector3(1.316,.25,7.184),Vector3(1.555,.51,7.361),
		Vector3(1.555,.935,7.649),Vector3(1.555,1.011,7.881)]
	for j in rings.size()-1:
		var a: Vector3 = rings[j]
		var b: Vector3 = rings[j+1]
		for sign_axis in [-1,1]:
			var s := Vector3(sign_axis,1,1)
			var e := Vector3(1,1,sign_axis)
			var n := Vector3(sign_axis*(b.y-a.y),a.x-b.x,0).normalized()
			# Continue the flank atlas below the wall datum. Keep the real
			# lower fold hard, but share the straight wall normal and UVs.
			var lo := a if series!=Series.BJ else Vector3(a.x,a.y,_door_center()-.615)
			var hi := b if series!=Series.BJ else Vector3(b.x,b.y,_door_center()-.615)
			var pts := [lo*s,lo*s*Vector3(1,1,-1),hi*s,hi*s*Vector3(1,1,-1)]
			for k in ([0,1,2,1,3,2] if sign_axis<0 else [0,2,1,1,2,3]):
				var v: Vector3 = pts[k]
				flank.set_normal(n)
				flank.set_uv2(Shell.metric(v))
				flank.set_uv(Vector2(v.z+12.75,v.y)/Vector2(28.,4.375))
				flank.add_vertex(v)
			n=Vector3(0,a.z-b.z,sign_axis*(b.y-a.y)).normalized()
			if series!=Series.BJ:
				roof_quad(skin,a*e,a*e*Vector3(-1,1,1),b*e,b*e*Vector3(-1,1,1),n)
			else:
				roof_quad(skin,lo*e,lo*e*Vector3(-1,1,1),hi*e,hi*e*Vector3(-1,1,1),Vector3.BACK*sign_axis)
	box(STEEL,0,.352,0,2.632,.204,2.*(_door_center()-.615) if series==Series.BJ else 14.368)

func body(level: int) -> void:
	cut_crown(level)
	_well()
	var line := PackedVector3Array([Vector3(-.47,.938,-12.75),Vector3(-.47,.938,-7.435),
		Vector3(-.47,.316,-6.91),Vector3(.47,.316,6.91),Vector3(.47,.938,7.435),Vector3(.47,.938,12.75)])
	if series==Series.BJ:
		# Keep the train pipe behind the apron and above its outboard cut.
		for i in [1,2,3,4]:
			line[i].z = signf(line[i].z)*(_door_center()+(.86 if i in [1,4] else .36))
	tube(LINK,line,.031)
	for end: int in [-1,1]:
		end_details(end,level)
		build_side(end,level)
		if series==Series.BJ:
			var inner_end := 12.665 # Stop behind the liner, not coplanar with the painted end.
			var start := _door_center()+.80
			box(STEEL,0,1.10,end*(inner_end+start)*.5,2.90,.18,inner_end-start)
			box(STEEL,0,.453,end*(_door_center()+.158),3.03,.114,.95)
			box(STEEL,0,.747,end*(_door_center()+.653),3.04,.523,.077)
			continue
		box(STEEL,0,1.10,end*9.62,3.02,.18,4.12)
		box(STEEL,0,1.092,end*12.193,1.65,.215,1.026)
		box("817d73",-.716,.746,end*7.05,1.432,.586,.06)
		box(STEEL,-.716,.965,end*7.225,1.432,.106,.38)
		for side in [-1,1]:
			if end>0: box("b8b0a2",side*1.457,.765,0,.02,.492,13.928)
			if level<2: box(FRAME,side*.93,.795,end*11.38,.54,.346,.42)

func _seats(level: int, floor_y: float,z: float) -> void:
	for side in [-1,1]:
		var x: float = side*.903
		var back := z+signf(z)*.24
		box("447176",x,floor_y+.764,back,1.064,.66,.093)
		if level<2:
			box("407077",x,floor_y+.416,z,1.064,.13,.536)
			box("e1ded0",x,floor_y+1.068,back,.972,.112,.103)
		if level==0:
			box("625955",x,floor_y+.178,z,.18,.356,.268)
			box("9c9280",side*.395,floor_y+.611,z,.057,.05,.474)

func cabin(level: int) -> void:
	box("665b52",0,LOW-.034,0,2.94,.068,2.*(_door_center()-.316) if series==Series.BJ else 13.928)
	box("dfd5bd",0,2.3415,0,2.94,.301,12.)
	box("dfd5bd",0,4.362,0,2.49,.048,18.96)
	for side in [-1,1]:
		var ceiling := surface("dfd5bd","lining")
		var a := Vector3(1.245*side,4.338,-9.48)
		var b := Vector3(1.46*side,4.015,-9.48)
		roof_quad(ceiling,a,b,a+Vector3.BACK*18.96,b+Vector3.BACK*18.96,
				Vector3(-.323*side,-.215,0).normalized())
		box("dfd5bd",0,4.037,side*11.09,2.94,.044,3.22)
		box("dfd5bd",0,4.18,side*9.48,2.49,.33,.034)
	for end: int in [-1,1]:
		if series==Series.BJ:
			box("665b52",0,LANDING-.034,end*(12.665+_door_center()+.80)*.5,2.90,.068,12.665-_door_center()-.80)
			box("665b52",0,LOW-.034,end*(_door_center()+.158),2.94,.068,.95)
		else: box("665b52",0,LANDING-.034,end*9.62,2.94,.068,4.12)
		if series!=Series.BJ: box("665b52",0,LANDING-.034,end*12.193,1.65,.068,1.026)
		for j in 7:
			_seats(level,LOW,end*(j+.5)*.837)
			_seats(level,HIGH,end*(j+.5)*.837)
		for j in 4: _seats(level,LANDING,end*((_door_center()+1.52 if series==Series.BJ else 8.04)+j*.958))
		# Parallel flights to the two decks from each landing.
		for j in 7:
			var z := end*(6.+(j+.5)*(_door_center()-5.2 if series==Series.BJ else 1.56)/7.)
			var h := lerpf(HIGH,LANDING,(j+1)/7.)
			box("978b78",-.55 if series==Series.BJ else -.716,h-.093,z,1.1 if series==Series.BJ else 1.432,.186,(_door_center()-5.2)/7. if series==Series.BJ else .224)
		for j in 2:
			var z := end*((_door_center()+.205 if series==Series.BJ else 6.964)+(j+.5)*.2975)
			var h := .766 if j==0 else 1.01
			box("978b78",.716,h-.125,z,1.432,.25,.298)
		if series!=Series.BJ: box("dfd5bd",-.716,1.307,end*6.80,1.432,.098,1.6)
		for side in [-1,1]:
			for h in [1.91,3.965]:
				box("c3b199",side*1.192,h,3.*end,.465,.035,5.948)
				if level==0: box("b9a189",side*.962,h+.025,3.*end,.031,.083,5.948)
			box("c3b199",side*1.192,3.005,end*9.655,.465,.035,3.91)
		for y in [2.157,4.31]:
			for z in [1.58,4.74]: box(LAMP,0,y,z*end,.289,.037,2.55)
		box(LAMP,0,3.971,9.675*end,.289,.037,5.938)


func set_body_info(body_data: Dictionary, shared: Dictionary) -> void:
	var old := get_node_or_null("BodyOptions")
	if old: old.free()
	var ribs: bool = body_data.get("side_ribs",false)
	var boxes: bool = body_data.get("end_boxes",series==Series.BJ)
	if ribs or boxes or series==Series.BJ:
		var fittings := part(self,"BodyOptions",Vector3.ZERO)
		for level in 3:
			batches.clear()
			for side: int in [-1,1]:
				if series==Series.BJ and level<2:
					var s := side
					var out := Vector3.BACK*side
					for h in [2.27,2.56,2.85,3.14,3.43,3.72]:
						if boxes and absf(h-3.12)<.25: continue
						grab(Vector3(s*1.36,h,s*12.747),Vector3(s*1.07,h,s*12.747),out,.095,.012,.036,level)
				if boxes:
					box(end_paint(),side*(1.215 if series==Series.BJ else -1.26),3.12,side*12.806,.31,.42,.11)
					if level<2: box(STEEL,side*(1.215 if series==Series.BJ else -1.26),3.12,side*12.865,.285,.395,.009)
					if level==0: box(end_paint(),side*(1.215 if series==Series.BJ else -1.26),3.12,side*12.872,.277,.387,.009)
					if series==Series.BJ:
						var marks = preload("markings.gd")
						marks.prepare()
						var art: String = marks.library.marks["双列警示"].replace("#f0f0e5","#ffffff")
						# Independent visibility range; one stencil per end, not per LOD.
						if level==0: marks.end_mark(fittings,"CabinetStencil",art,.128,side,1.215,3.12,12.879)
				if ribs:
					var tone := "ba502b" if series==Series.BJ else SAGE
					for h in [2.35,2.60,2.83]:
						var reach := _door_center()-.75 if series==Series.BJ else 6.53
						var a := Vector3(side*1.553,h,-reach)
						rod(tone,a,a+Vector3.BACK*2.*reach,.018,[12,8,5][level])
					if series==Series.BJ:
						for end in [-1,1]:
							for h in [1.20,1.46,1.72]:
								var start := Vector3(side*1.553,h,end*(_door_center()+.81))
								rod(PORCELAIN,start,start+Vector3.BACK*end*(11.67-_door_center()),.018,[12,8,5][level])
			var mesh := ArrayMesh.new()
			for st in batches.values(): st.commit(mesh)
			var mi := MeshInstance3D.new()
			mi.name = "LOD%d"%level
			mi.mesh = mesh
			mi.visibility_range_begin = [0,55,160][level]
			mi.visibility_range_end = [55,160,0][level]
			fittings.add_child(mi)
		batches.clear()
	super.set_body_info(body_data,shared)
