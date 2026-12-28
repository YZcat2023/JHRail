extends "res://plugins/old_station/kit.gd"

const CREAM = "fff1cc"
const TILE = "a54e36"
const GREEN = "335449"
const STEEL = "54595b"
const RED = "c82b22"

func beam(a: Vector3, b: Vector3, size, tint):
	var st: SurfaceTool = batches[0]
	var shape := BoxMesh.new()
	shape.size = Vector3(size,a.distance_to(b),size)
	var arr := shape.get_mesh_arrays()
	var rot := Basis(Quaternion(Vector3.UP,a.direction_to(b)))
	for i in arr[Mesh.ARRAY_INDEX]:
		st.set_normal(rot * arr[Mesh.ARRAY_NORMAL][i])
		st.set_color(Color(tint))
		st.set_uv(arr[Mesh.ARRAY_TEX_UV][i])
		st.add_vertex(origin + (a+b)*.5 + rot * arr[Mesh.ARRAY_VERTEX][i])

func drum(x,y,z,r,h,tint,front=false):
	var shape := CylinderMesh.new()
	shape.radial_segments = 24
	shape.top_radius = r
	shape.bottom_radius = r
	shape.height = h
	var arr := shape.get_mesh_arrays()
	var rot := Basis(Vector3.RIGHT,PI/2 if front else 0.0)
	var st: SurfaceTool = batches[0]
	for i in arr[Mesh.ARRAY_INDEX]:
		st.set_normal(rot * arr[Mesh.ARRAY_NORMAL][i])
		st.set_color(Color(tint))
		st.set_uv(arr[Mesh.ARRAY_TEX_UV][i]*Vector2(4,2))
		st.add_vertex(origin + Vector3(x,y,z) + rot * arr[Mesh.ARRAY_VERTEX][i])

func sign_text(mesh,line,pos,width,height,tint,custom_font: Font = null,rotation_basis := Basis.IDENTITY):
	var label := TextMesh.new()
	var font := SystemFont.new()
	font.font_names = ["Microsoft YaHei","SimHei","Noto Sans CJK SC"]
	label.font = custom_font if custom_font != null else font
	label.font_size = 96
	label.text = line
	label.depth = .03
	var bounds := label.get_aabb()
	if bounds.size.x <= 0 or bounds.size.y <= 0: return
	var basis := rotation_basis * Basis.from_scale(Vector3(width/bounds.size.x,height/bounds.size.y,1))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(label,0,Transform3D(basis,pos-basis*bounds.get_center()))
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(tint)
	st.set_material(mat)
	st.commit(mesh)

# Overlapping tile courses, tapering towards the ridge on hipped roofs.
func roof(x,y,z,w,d,rise,hip,front_over_canopy := false):
	var n := ceili(d/.48)
	for s in [-1,1]:
		if s < 0 or not front_over_canopy:
			rain_edge(x,y-.05,z+s*(d*.5+.02),w-hip*.5/n)
		for j in n:
			var t := (j+.5)/n
			box(x,y+rise*t,z+s*d*.5*(1-t),w-hip*t,.115,Vector2(d*.5,rise).length()/n+.045,TILE,0,s*atan2(rise,d*.5))
			if hip:
				box(x+s*(w-hip*t)*.5,y+rise*t,z,Vector2(hip*.5,rise).length()/n+.05,.12,d*(1-t)+d*.5/n,"9c4939",0,0,0)
		if not hip:
			for j in n:
				box(x+s*(w*.5-.37),y+rise*(j+.5)/n,z,.15,rise/n+.01,d*(1-(j+.5)/n),CREAM)
	box(x,y+rise+.05,z,w-hip+.15,.16,.2,WOOD)

func block(x: float,w: float,bays: int,floors: int,tint,trim,front=3.0):
	box(x,1.7*floors,front-3,w,3.4*floors,6,tint)
	box(x,.32,front-3,w+.08,.65,6.08,trim)
	for level in floors:
		var y := level*3.4
		for i in bays:
			var u := x+w*((i+.5)/bays-.5)
			var door := i%4==1
			var h := 2.6 if door else 1.75
			for s in [-1,1]:
				var z = front-3+s*3
				box(u,y+2.7-h*.5,z,1.52,h,.14,trim)
				box(u,y+2.7-h*.5,z+s*.08,1.34,h-.16,.045,"243438")
				box(u,y+2.7-h*.5,z+s*.12,.06,h,.05,trim)
				box(u,y+2.18,z+s*.12,1.42,.07,.06,trim)
				if door: box(u,y+.54,z+s*.125,1.37,.91,.045,trim)
				else: box(u,y+.92,z+s*.1,1.66,.1,.31,CREAM)
		for s in [-1,1]:
			for k in [-1.4,1.4]:
				box(x+s*w*.5,y+1.85,front-3+k,.08,1.62,1.45,"28343a")
				box(x+s*(w*.5+.05),y+1.85,front-3+k,.08,1.7,.07,trim)
	box(x,floors*3.4,front-3,w+.46,.21,6.5,trim)

func flat_station():
	block(0,15,6,1,"e6e3d9",STEEL)
	box(0,3.58,.56,15.6,.41,7.7,"bdbab0")
	rain_edge(0,3.375,4.411,15.6)
	for x in [-6,0,6]: box(x,1.73,4.22,.23,3.46,.22,STONE)
	for x in [-5.7,-4.3]:
		for z in [5,6.4]: box(x,1.15,z,.09,2.3,.09,"d7d7ce")
		box(x,1.17,5.7,.04,2.15,1.36,"67838a")
	box(-5,1.15,5,1.4,2.3,.05,"476166")
	box(-5,2.34,5.7,1.7,.12,1.7,CREAM)
	for x in [3.45,6.55]: box(x,1.2,5.6,.09,2.4,.1,STEEL)
	box(5,1.5,5.6,3.1,1.45,.1,RED)
	box(5,1.52,5.66,2.94,1.26,.04,CREAM)
	box(5,2.37,5.6,3.44,.09,.78,STEEL,0,.12)
	for i in 6: box(5,1.15+i*.11,5.7,2.51-i*.07,.032,.02,WOOD)

func radio():
	block(0,12,5,1,"e5e59b","693f39")
	box(0,4.08,0,12,1.37,6,"e5e59b")
	roof(0,4.77,0,13,7,1.58,6)
	for s in [-1,1]:
		block(s*10,8,3,1,"e5e59b","693f39",2.6)
		for i in 2:
			var x = s*(8.65+i*2.65)
			box(x,.71,2.87,.88,.62,.45,CREAM)
			drum(x,.71,3.12,.24,.055,STEEL,true)
		for side in [-1,1]:
			box(s*.46,9,-2+side*.46,.075,9,.075,STEEL)
			for j in 6:
				beam(Vector3(s*.46,6+j*1.2,-2+side*.46),Vector3(-s*.46,7.2+j*1.2,-2+side*.46),.044,STEEL)
				beam(Vector3(s*.46,6+j*1.2,-2+side*.46),Vector3(s*.46,7.2+j*1.2,-2-side*.46),.044,STEEL)
	for y in [7,12]:
		box(0,y,-2,2,.11,2,STEEL)
		for s in [-1,1]:
			box(s*.95,y+.5,-2,.05,1,1.95,STEEL)
			box(0,y+1,-2+s*.95,2,.06,.06,STEEL)
	box(0,13.6,-2,.08,3.1,.08,STEEL)

func mountain():
	block(3,10,4,1,"cebfa5",STONE,2)
	block(-5,6,3,1,"eeeae1",STEEL,3.5)
	roof(3,3.55,-1,10.5,6.8,.65,2)
	roof(-5,3.59,.5,6.8,7,1.46,5)
	box(-5,3.11,3.65,5.82,.7,.22,CREAM)
	for i in 3: box(-5+i*.46,5.4,.3,.04,2.15,.04,STEEL)

func heritage():
	block(-4,16,6,2,"e8ad60",WOOD)
	roof(-4,6.91,0,17,7,1.66,0)
	box(-4,3.66,4.29,16.8,.15,2.96,TILE,0,.13)
	for i in 7:
		var x = -11.8+i*2.6
		beam(Vector3(x,2.72,3),Vector3(x,3.39,5.68),.085,WOOD)
		box(x,3.43,4.34,.09,.08,2.69,WOOD)
		for k in 9: box(x,3.41+k*.4,3.08,.23,.26,.21,CREAM)
	for x in [6.5,10.6]:
		if x < 7: drum(x,2.3,0,1.79,4.6,"df9f53")
		else:
			for s in [-1,1]:
				for t in [-1,1]:
					box(x+s*1.23,2.3,t*1.23,.15,4.6,.15,WOOD)
					beam(Vector3(x+s*1.23,0,t*1.23),Vector3(x-s*1.23,4.6,t*1.23),.085,WOOD)
					beam(Vector3(x+s*1.23,0,t*1.23),Vector3(x+s*1.23,4.6,-t*1.23),.085,WOOD)
		for j in 4: drum(x,5.05+j*.9,0,1.92,.9,["934326","a85932","894022","ab5e36"][j])
		for y in [4.6,6.4,8.2]: drum(x,y,0,1.96,.076,"532f22")
	for x in [9,11.4]: box(x,1.37,3.5,.14,2.74,.14,CREAM)
	box(10.2,2.24,3.5,2.4,1,.11,CREAM)

func gallery():
	block(0,24,10,2,"c69548",GREEN)
	roof(0,6.92,.72,25,8.45,2,0,true)
	for x in [-9,9]:
		box(x,7.37,3.52,4.5,1.44,2.36,"d2a667")
		for s in [-1,1]:
			box(x+s*1.125,8.04,3.52,2.25,.13,2.36,"d2a667",0,0,1.28)
			for j in 10:
				box(x+s*(j+.5)*.225,8.09,3.52,.225,1.28*(1-(j+.5)/10),2.35,"d2a667")
			# Roof planes run back into the main roof, behind the round window.
			box(x+s*1.28,8.7,3.12,2.56,.13,3.38,TILE,0,0,1.4)
			beam(Vector3(x,9.4,4.83),Vector3(x+s*2.56,8,4.83),.19,GREEN)
		drum(x,8.17,4.74,.55,.1,CREAM,true)
		drum(x,8.17,4.81,.38,.06,DARK,true)
	box(0,3.36,4,24.4,.21,2.19,STONE)
	box(0,3.13,4.98,24.6,.1,1.22,"af7840",0,.21)
	rain_edge(0,2.954,5.567,24.6)
	for i in 11: box(-12+i*2.4,3.43,4.82,.135,6.86,.135,STONE)
	for y in [3.53,4.43]: box(0,y,4.88,24,.085,.09,GREEN)
	for i in 120: box(-11.9+i*.2,3.98,4.88,.038,.9,.038,GREEN)

func signal_head(center: Vector3, side: int):
	var st: SurfaceTool = batches[0]
	var axis := Basis(Vector3.FORWARD,side*PI*.5)
	for part in [[.12,.23,.24,"202225"],[.24,.335,.04,"111316"],
			[.28,.21,.055,"27292a"],[.31,.16,.022,"b21510"]]:
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = part[1]
		cylinder.bottom_radius = part[1]
		cylinder.height = part[2]
		cylinder.radial_segments = 32
		var arrays := cylinder.get_mesh_arrays()
		for i in arrays[Mesh.ARRAY_INDEX]:
			st.set_color(Color(part[3]))
			st.set_normal(axis * arrays[Mesh.ARRAY_NORMAL][i])
			st.set_uv(arrays[Mesh.ARRAY_TEX_UV][i])
			st.add_vertex(center + axis * (arrays[Mesh.ARRAY_VERTEX][i]+Vector3.UP*part[0]))
	# Open-bottom hood, longest at the crown, with inner and outer faces.
	for i in 24:
		for face in [-1,1]:
			var order := [0,1,2,2,1,3]
			if side*face < 0: order.reverse()
			for k in order:
				var angle := lerpf(-1.93,1.93,(i+k%2)/24.0)
				var radial := Vector3(0,cos(angle),sin(angle))
				var depth := .26 if k<2 else .48+.21*cos(angle)
				st.set_normal(radial*face)
				st.set_color(Color("141619"))
				st.set_uv(Vector2(angle,depth))
				st.add_vertex(center+radial*.212+Vector3.RIGHT*side*depth)

# Track runs along local Z. Keep both rail heads and flange paths clear.
func crossing():
	for j in 10:
		var z = j*.8-3.6
		box(0,.135,z,1.15,.23,.788,STEEL)
		for s in [-1,1]:
			box(s*2.42,.125,z,3.11,.25,.788,"a39d92")
	for s in [-1,1]:
		var x = s*4.2
		box(x,.1,0,1.2,.2,8,"88847d")
		box(x,1.99,s*4.42,.15,4,.15,STEEL)
		for t in [-1,1]:
			box(x+s*.11,3.36,s*4.42,.042,1.65,.27,"eeeade",0,t*PI/4)
		box(x+s*.11,2.08,s*4.42,.05,.42,.98,"eeeade")
		beam(Vector3(x,2.4,s*4.42),Vector3(x+s*.34,2.71,s*4.42),.085,DARK)
		signal_head(Vector3(x+s*.15,2.92,s*4.42),s)
		for j in 10:
			var z = j*.8-4
			box(x,.75,z,.066,1.1,.066,CREAM)
			for t in [-1,1]:
				beam(Vector3(x,.8-.44*t,z),Vector3(x,.8+.44*t,z+.8),.046,CREAM if t==1 else RED)
			box(x,1.29,z+.4,.08,.08,.8,RED if j%2 else CREAM)
		box(x,.75,4,.07,1.1,.07,CREAM)
		for t in [-1,1]:
			for j in 12:
				box(s*7,.25+.5*j,t*4.36,.15,.5,.15,DARK if j%2 else "ffcc26")
		for j in 22:
			box(s*7,6,-4.2+j*.4,.18,.21,.4,DARK if j%2 else "ffcc26")

## flat/mountain use name; gallery uses banner. All three accept a font resource.
func build(key: String, info: Dictionary = {}) -> Mesh:
	rain_edges.clear()
	batches.clear()
	var station_name := str(info.get("name", "")).strip_edges()
	var banner := str(info.get("banner", "")).strip_edges()
	match key:
		"flat":
			flat_station()
			if not station_name.is_empty():
				for x in [-1,1]: box(x,4.1,3.7,.06,.85,.06,DARK)
		"radio": radio()
		"mountain": mountain()
		"heritage": heritage()
		"gallery":
			gallery()
			if not banner.is_empty(): box(2.4,2.39,5.04,9.6,.79,.065,RED)
		"crossing": crossing()
	var mesh := finish_mesh()
	match key:
		"crossing":
			for s in [-1,1]:
				var face := Basis(Vector3.UP,s*PI/2)
				var pole := Vector3(s*4.2,0,s*4.42)
				for t in [-1,1]:
					for u in [-1,1]:
						var glyph := ("小" if u==1 else "心") if t==1 else ("火" if u==1 else "车")
						var point := pole+face*Vector3(u*t*.435,3.36+u*.435,.138)
						sign_text(mesh,glyph,point,.185,.185,"191919",null,face*Basis(Vector3.BACK,-t*PI/4))
				for row in 2:
					var point := pole+face*Vector3(0,2.18-row*.2,.144)
					sign_text(mesh,["红灯停车","灭灯停用"][row],point,.73,.15,"191919",null,face)
		"flat":
			if not station_name.is_empty():
				sign_text(mesh,station_name,Vector3(0,4.42,3.81),2.42,.79,RED,info.get("font"))
			sign_text(mesh,"安全生产",Vector3(5,1.98,5.72),1.76,.23,RED)
		"mountain":
			if not station_name.is_empty():
				sign_text(mesh,station_name,Vector3(-5,3.1,3.79),3.6,.47,WOOD,info.get("font"))
		"heritage":
			sign_text(mesh,"碧 色 寨",Vector3(10.2,2.41,3.59),1.88,.39,DARK)
			sign_text(mesh,"BISEZHAI",Vector3(10.2,2,3.59),1.22,.16,DARK)
		"gallery":
			if not banner.is_empty():
				sign_text(mesh,banner,Vector3(2.4,2.39,5.1),8.61,.52,CREAM,info.get("font"))
	return mesh
