extends RefCounted
## Local -Z is forward. Bake small fittings into three surfaces, not separate nodes.
const DARK := Color("202327")
const STEEL := Color("a7a59b")
const WINDOW := Color("24333c")
const AMBER := Color("ed902d")
const RED := Color("b51c26")
const TOWNS := ["枫汀","星岙","云砚","岚浦","青栖","鹭原","松汐"]
var batch := [SurfaceTool.new(), SurfaceTool.new(), SurfaceTool.new()]
var root := MeshInstance3D.new()
var w: float
var h: float
var l: float
var rake: float
var sill: float
var style: int
var paint: Color
var skirt: Color
var axles: Array
var radius: float
var accent: Color

func quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,col: Color,k := 0):
	var st: SurfaceTool = batch[k]
	st.set_color(col)
	for v in [a,b,c,a,c,d]:
		st.add_vertex(v)

func box(p: Vector3,size: Vector3,col: Color,k := 2):
	var axes := [Vector3.RIGHT,Vector3.UP,Vector3.BACK]
	for i in 3:
		var u: Vector3 = axes[(i+1)%3]*size*0.5
		var v: Vector3 = axes[(i+2)%3]*size*0.5
		for s in [-1,1]:
			var o: Vector3 = p+axes[i]*size*0.5*s
			quad(o-u-v,o-u+v,o+u+v,o+u-v,col,k)

func disc(p: Vector3,r: float,depth: float,col: Color,front := false,n := 24):
	var axis := Vector3.FORWARD if front else Vector3.RIGHT*signf(p.x)
	var u := Vector3.RIGHT if front else Vector3.BACK
	var q := p+axis*depth
	for i in n:
		var t := TAU*i/n
		var a := (u*cos(t)+Vector3.UP*sin(t))*r
		t += TAU/n
		var b := (u*cos(t)+Vector3.UP*sin(t))*r
		quad(p+a,p+b,q+b,q+a,col,2)
		quad(q,q+a,q+b,q,col,2)

static var signs := {}
func label(value:String,p:Vector3,yaw:float,size:float,col:Color):
	var plate := value.begins_with("JH-")
	var step := 65 if plate else 116
	var width := step*value.length()
	if not signs.has(value):
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="128">' % width
		for i in value.length():
			var glyph: String = preload("res://src/road/coach_letters.gd").GLYPHS.get(value[i],"")
			svg += '<path transform="translate(%d 0)" fill="white" fill-rule="evenodd" d="%s"/>' % [step*i,glyph]
		var img := Image.new()
		img.load_svg_from_string(svg+"</svg>")
		img.generate_mipmaps()
		if signs.size()>160:
			signs.clear()
		signs[value]=ImageTexture.create_from_image(img)
	var sign_mesh := QuadMesh.new()
	sign_mesh.size = Vector2(width,128)*size/96.
	var ink := StandardMaterial3D.new()
	ink.albedo_texture=signs[value]
	ink.albedo_color=col
	ink.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	ink.alpha_scissor_threshold=.32
	ink.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	sign_mesh.material=ink
	var sign_node := MeshInstance3D.new()
	sign_node.mesh=sign_mesh
	sign_node.position=p
	sign_node.rotation.y=yaw
	if p.y>h-1.32:
		sign_node.rotation.x=-atan((nose(p.y+.1)-nose(p.y-.1))*5.)
		sign_node.position.z=nose(p.y)-.092
	sign_node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(sign_node)

func nose(y: float) -> float:
	var shoulder: float = [.23,.76,.25,.42,.19,.38,.12][style]
	var t := clampf((y-h+shoulder)/shoulder,0.,1.)
	return -l+rake*pow(maxf(0,(y-1.18)/(h-1.18)),1.65)+maxf(0,.5-y)*.24+shoulder*.66*(1.-sqrt(1.-t*t))

func ring(y: float,end: int) -> Array:
	var points := []
	var t := clampf((y-h+.21)/.21,0.,1.)
	var inset := .21*(1.-sqrt(1.-t*t))
	var z := nose(y) if end < 0 else l
	for side in [-1,1]:
		for j in 9:
			var a := (j if side < 0 else 8-j)*PI/16
			points.append(Vector3(side*(w-inset-.26+.26*cos(a)),y,z-end*(.26-.26*sin(a)+inset)))
		if side==-1:
			for i in range(-7,8):
				var x := (w-inset-.26)*i/8.
				var bow := .078*(1.-pow(i/8.,2))*smoothstep(1.19,1.95,y)
				points.append(Vector3(x,y,z-end*inset-bow if end<0 else z-inset))
	return points

func shell():
	var levels := [0.28,0.41,0.65,0.84,1.12,1.19,1.36,sill, h-1.,h-.94,h-.89,h-.77,h-.61,h-.48,h-.37,h-.29,h-.23,h-.17,h-.11,h-.06,h-.025,h-.006,h]
	for end in [-1,1]:
		var prev := ring(levels[0],end)
		for y in levels.slice(1):
			var row := ring(y,end)
			var glazed: bool = y > (1.19 if end < 0 else sill) and y <= h-0.23
			for j in row.size()-1:
				var col := skirt if y <= 0.84 else paint
				var front: bool = end < 0
				var pane := glazed and j>=3 and j<29
				if glazed:
					col = DARK
				if front and y>1.19:
					var band: bool = y<=1.36 or y>h-.37
					if style==1:
						band = y<=1.36 or y>h-.89
						if y>h-.94 and y<=h-.89:
							band=true
							col=paint
						elif y>h-.89:
							col=Color("121c26")
					if style==6 and y>h-.61:
						band=true
					if band:
						pane=false
						if y<=1.36 or (style==6 and y<=h-.23):
							col=DARK
				quad(prev[j],prev[j+1],row[j+1],row[j],WINDOW if pane else col,1 if pane else 0)
			prev = row
		for i in range(16):
			quad(prev[i],prev[i+1],prev[31-i],prev[32-i],paint)
	quad(ring(h,-1)[0],ring(h,-1)[-1],ring(h,1)[-1],ring(h,1)[0],paint)
	for j in 24:
		var t := j/24.
		var z := .55+l*.76*(t-.5)
		var v := Vector3(.78,.14*pow(sin(t*PI),.34),z)
		var u := Vector3(.78,.14*pow(sin((t+1./24.)*PI),.34),z+l*.76/24.)
		for s in [-1,1]:
			var a := Vector3(.78*s,h-.01,v.z)
			var b := Vector3(.78*s,h-.01,u.z)
			var c := Vector3(.66*s,h+u.y,u.z)
			var d := Vector3(.66*s,h+v.y,v.z)
			quad(a,b,c,d,paint)
			quad(d,c,Vector3(0,c.y,c.z),Vector3(0,d.y,d.z),paint)
	for j in 12:
		box(Vector3(0,h+0.143,0.55+j*0.073),Vector3(1.28,0.008,0.042),DARK)
	box(Vector3(0,0.68,0),Vector3(2*w-0.52,0.89,l*2-0.42),DARK)
	for s in [-1,1]:
		for i in levels.size()-1:
			var y: float = levels[i]
			var top: float = levels[i+1]
			if top <= 1.19:
				continue
			var glass: bool = y >= sill and top <= h-0.23
			var a := ring(y,-1)
			var b := ring(top,-1)
			var j := 0 if s < 0 else -1
			if s==1 and not glass and top<=sill:
				quad(a[j],Vector3(w,y,-l+.57),Vector3(w,top,-l+.57),b[j],paint)
				quad(Vector3(w,y,-l+.57),Vector3(w,y,-l+1.45),Vector3(w,top,-l+1.45),Vector3(w,top,-l+.57),WINDOW,1)
				a[j].z=-l+1.45
				b[j].z=-l+1.45
			quad(a[j],ring(y,1)[j],ring(top,1)[j],b[j],WINDOW if glass else paint,1 if glass else 0)
		var start := -l+0.26
		for axle in axles:
			var r := radius+0.068
			panel(s,start,axle-r,0.28,0.28)
			for j in 20:
				var t := PI*j/20
				var u := PI*(j+1)/20
				var a := Vector3(s*w,radius+r*sin(t),axle-r*cos(t))
				var b := Vector3(s*w,radius+r*sin(u),axle-r*cos(u))
				panel(s,a.z,b.z,a.y,b.y)
				var offset := Vector3(s*0.009,0.028,0)
				quad(a,b,b+offset,a+offset,paint.lightened(0.18))
			start = axle+r
			wheel(s,axle)
		panel(s,start,l-0.26,0.28,0.28)
		side_details(s)

func panel(s:int,a:float,b:float,y:float,z:float):
	var x: float = s*w
	for cap in [0.84,1.19]:
		if minf(y,z) < cap:
			quad(Vector3(x,y,a),Vector3(x,z,b),Vector3(x,maxf(z,cap),b),Vector3(x,maxf(y,cap),a),skirt if cap < 1 else paint)
			y = maxf(y,cap)
			z = maxf(z,cap)

func wheel(s:int,axle:float):
	var saved: SurfaceTool = batch[2]
	batch[2]=SurfaceTool.new()
	batch[2].begin(Mesh.PRIMITIVE_TRIANGLES)
	var pivot := Vector3(s*(w-0.16),radius,axle)
	var p := Vector3(s*(w-0.31),radius,axle)
	disc(p,radius,0.268,Color("242322"),false,36)
	p.x = s*(w-0.04)
	disc(p,radius*0.69,0.016,Color("393833"))
	p.x += s*0.018
	disc(p,radius*0.61,0.012,STEEL)
	p.x += s*0.014
	disc(p,radius*0.27,0.04,Color("77746d"))
	for j in 10:
		var t := TAU*j/10
		var v := Vector3(0,sin(t),cos(t))*radius
		disc(p+v*0.46,radius*0.086,0.006,DARK,false,8)
		disc(p+v*0.32,0.016,0.021,STEEL,false,6)
	var tire: SurfaceTool=batch[2]
	tire.generate_normals()
	tire.index()
	var rubber := StandardMaterial3D.new()
	rubber.vertex_color_use_as_albedo=true
	rubber.vertex_color_is_srgb=true
	rubber.cull_mode=BaseMaterial3D.CULL_DISABLED
	rubber.roughness=.72
	tire.set_material(rubber)
	var wheel_node := MeshInstance3D.new()
	wheel_node.mesh=tire.commit()
	wheel_node.position=-pivot
	var hub := Node3D.new()
	hub.position=pivot
	hub.name=("Front" if axle<0 else "Rear")+str(s)
	hub.add_child(wheel_node)
	root.add_child(hub)
	batch[2]=saved
	box(Vector3(s*(w-0.11),0.31,axle+radius+0.095),Vector3(0.22,0.31,0.03),DARK)

func side_details(s:int):
	var x: float = s*(w+0.006)
	var count := 5 if style >= 5 else 8
	var split := lerpf(sill,h-0.23,0.71 if style >= 5 else 0.5)
	for j in count:
		var z := lerpf(-l+1.53,l-0.32,float(j)/count)
		box(Vector3(x,(sill+h-0.23)/2,z),Vector3(0.019,h-0.23-sill,0.047),DARK)
		if style in [1,2,3,4]:
			for k in 7:
				box(Vector3(x-s*.068,(sill+h-0.23)/2,z+0.055+k*0.031),Vector3(0.014,h-0.32-sill,0.029),Color("9caa9e") if k%2 else Color("576863"))
	var span := 2*l-1.84
	var mid := .605
	for level in [sill,h-.23]:
		box(Vector3(x,level,mid),Vector3(.023,.064,span),DARK)
	if style != 0:
		var rail: float = [0.,.24,.32,.16,.35,.067,.05][style]
		box(Vector3(x,split,mid),Vector3(.025,rail,span),Color("14191d"))
	if style in [1,2,3]:
		var lift: float = [0.,.94,1.21,1.32][style]
		for j in 24:
			var t := j/24.
			var u := (j+1)/24.
			var a := Vector3(s*(w+.027),sill+lift*(1.-smoothstep(.0,1.,t)),-l+1.5+t*1.79)
			var b := Vector3(s*(w+.027),sill+lift*(1.-smoothstep(.0,1.,u)),-l+1.5+u*1.79)
			quad(a,b,Vector3(b.x,sill,b.z),Vector3(a.x,sill,a.z),DARK,2)
			var trim := Vector3.UP*(.125 if style==1 else .07)
			quad(a,b,b+trim,a+trim,paint)
			if style==1:
				var c := Vector3(b.x,1.2+.62*u,b.z)
				var d := Vector3(a.x,1.2+.62*t,a.z)
				quad(a,b,c,d,DARK,2)
	if s == 1:
		for dz in [-.44,.44]:
			box(Vector3(x,(h+0.13)/2,-l+1.01+dz),Vector3(.031,h-.51,.05),DARK)
		box(Vector3(x+.022,1.16,-l+1.01),Vector3(.022,.07,.89),DARK)
		box(Vector3(x+0.016,0.75,-l+1.01),Vector3(0.018,0.71,0.83),paint,0)
		box(Vector3(x+0.035,1,-l+1.31),Vector3(0.03,0.07,0.14),DARK)
	for j in 5:
		var z := lerpf(axles[0]+0.7,axles[1]-0.7,j/4.0)
		box(Vector3(x,0.73,z),Vector3(0.012,0.86,0.014),Color("585655"))
		if j<4:
			box(Vector3(x,0.5,z+0.23),Vector3(0.026,0.077,0.115),DARK)
	if style != 6:
		for j in 10:
			box(Vector3(x,0.51+j*0.049,l-0.86),Vector3(0.021,0.028,0.81),DARK)
	for z in [-l+1.59,0,l-0.4]:
		box(Vector3(x,1.08,z),Vector3(0.028,0.054,0.105),AMBER)
	if style in [0,1,3,4]:
		for j in (4 if style == 3 else 2):
			var prev := Vector3.ZERO
			for i in 41:
				var t := i/40.0
				var y := 1.21-0.2*j+0.28*sin(t*4+j*0.4)-0.41*t
				if style in [1,3]:
					y = 1.47-0.13*j-0.67*t*t
				var v := Vector3(s*(w+0.019+j*0.001),maxf(y,1.09 if absf(l-0.38-t*(l-0.36)-j*.2-axles[1])<.59 else .3),l-0.38-t*(l-0.36)-j*0.2)
				var d := Vector3.UP*(0.01+sin(t*PI)*(0.24 if style == 1 else 0.114))
				if i:
					quad(prev,v,v+d,prev+d,accent if j%2 == 0 else (Color("248364") if style==0 else STEEL))
				prev = v

func fittings():
	for s in [-1,1]:
		var y := h-(.89 if style==1 else .42)
		var reach := nose(y)+l+.29
		box(Vector3(s*(w-.07),y,-l+reach),Vector3(.25,.11,.135),DARK)
		box(Vector3(s*(w+.145),y,-l+reach*.5),Vector3(.086,.098,reach+.08),paint,0)
		box(Vector3(s*w,y,-l+reach),Vector3(0.42,0.075,0.084),DARK)
		box(Vector3(s*(w+0.145),y,-l+0.07),Vector3(0.067,0.077,0.24),paint)
		var mount := Vector3(s*(w+.145),y-.23,-l)
		for j in 20:
			var t := TAU*j/20
			var u := TAU*(j+1)/20
			var a := Vector3(.085*cos(t),0,.078*sin(t))
			var b := Vector3(.085*cos(u),0,.078*sin(u))
			for k in 10:
				var v := PI*k/10
				var q := PI*(k+1)/10
				var top := mount+Vector3.UP*.247*cos(v)
				var base := mount+Vector3.UP*.247*cos(q)
				quad(top+a*pow(sin(v),.42),top+b*pow(sin(v),.42),base+b*pow(sin(q),.42),base+a*pow(sin(q),.42),skirt,0)
		box(Vector3(s*(w+0.145),y-0.23,-l+0.067),Vector3(0.121,0.39,0.016),WINDOW,1)
		var x: float = s*(w-0.38)
		var ly: float = [.736,.822,.877,.806,.786,.692,.598][style]
		var slope: float = [.01,.18,.073,.16,.0,.12,.218][style]
		for j in (0 if style==4 else 18):
			var t := j/18.
			var u := (j+1)/18.
			var a := Vector3(x+s*(t-.5)*.633,ly+(t-.5)*slope,-l-.016)
			var b := Vector3(x+s*(u-.5)*.633,ly+(u-.5)*slope,-l-.016)
			var v := Vector3.UP*.119*pow(sin(PI*t),.09 if style==0 else .58)
			var q := Vector3.UP*.119*pow(sin(PI*u),.09 if style==0 else .58)
			quad(a-v,b-q,b+q,a+v,DARK,2)
			quad(a-v,b-q,b-q-Vector3.UP*.016,a-v-Vector3.UP*.016,STEEL,2)
		for j in 3:
			var p := Vector3(x+s*(j-1)*0.177,ly+(j-1)*slope*.28,-l-0.031)
			disc(p,0.073,0.015,STEEL,true)
			disc(p+Vector3.FORWARD*0.017,0.053,0.006,AMBER if j==2 else Color("dce0d7"),true)
		if style==4:
			disc(Vector3(x-s*.18,.612,-l-.008),.06,.018,STEEL,true)
			box(Vector3(x+s*.105,.612,-l-.01),Vector3(.31,.061,.023),Color("d9cfa2"))
		disc(Vector3(x,0.424,-l+0.016),0.057,0.029,STEEL,true)
		for j in 3:
			box(Vector3(s*(w-0.34),0.57+j*0.17,l+0.012),Vector3(0.14,0.15,0.03),AMBER if j==2 else RED)
		var a := Vector3(s*0.81,1.22,-l-0.026)
		var b := Vector3(s*0.15,1.38,-l-0.026)
		quad(a,b,b+Vector3.UP*0.024,a+Vector3.UP*0.024,DARK,2)
		box(Vector3(s*0.43,1.39,-l-0.029),Vector3(0.78,0.024,0.016),DARK)
	for j in 5:
		box(Vector3((j-2)*0.26,h-0.155,nose(h-0.155)-0.08),Vector3(0.094,0.045,0.044),AMBER)
		if style == 4:
			var p := Vector3((j-2)*0.26,1.026,-l-0.009)
			for k in 5:
				var t := k*TAU/5
				quad(p,p+Vector3(sin(t-0.61),cos(t-0.61),0)*0.036,p+Vector3(sin(t),cos(t),0)*0.083,p+Vector3(sin(t+0.61),cos(t+0.61),0)*0.036,accent)
	for j in 32:
		var a := j/16.-1.
		var b := (j+1)/16.-1.
		var width: float = [.99,.65,.57,.78,.57,.49,.78][style]
		var drop: float = [0.,.052,.031,.157,.068,.04,.10][style]
		var bottom: float = [.526,.73,.785,.619,.572,.583,.775][style]
		var rise: float = [.014,.099,.032,.271,.017,.284,.189][style]
		var m := Vector3(a*width,bottom+drop*a*a,-l-.009)
		var n := Vector3(b*width,bottom+drop*b*b,-l-.009)
		var r := Vector3.UP*rise
		quad(m,n,n+r,m+r,STEEL if style==1 else paint.darkened(.19) if style<5 else DARK,2)
		quad(m,n,n+Vector3.DOWN*.021,m+Vector3.DOWN*.021,STEEL,2)
		if style==3:
			quad(Vector3(a*.79,1.2,-l-.013),Vector3(b*.79,1.2,-l-.013),Vector3(b*.79,1.2+.16*(1.-b*b),-l-.013),Vector3(a*.79,1.2+.16*(1.-a*a),-l-.013),STEEL,2)
	if style==5:
		for j in 4:
			box(Vector3(0,.63+j*.057,-l-.025),Vector3(.91,.012,.018),STEEL)
		box(Vector3(0,.73,-l-.035),Vector3(.048,.28,.032),STEEL)
	for j in 9:
		box(Vector3(0,0.65+j*0.052,l+0.009),Vector3(1.27,0.029,0.018),DARK)

func build(e: Dictionary,rng: RandomNumberGenerator) -> Node3D:
	style = int(e.style)
	l = e.target_length_m/2
	h = e.height_m
	w = 1.235 if style<5 else 1.09
	radius = 0.492 if style<5 else 0.397
	axles = [-l*0.52,l*0.53]
	sill = [1.73,1.82,1.74,1.81,1.69,1.48,1.42][style]
	rake = [0.22,0.59,0.36,0.48,0.24,0.39,0.062][style]
	var colors: PackedStringArray = str(e.colors[rng.randi_range(0,e.colors.size()-1)]).split("/")
	paint = Color(colors[0])
	skirt = Color(colors[1])
	accent = [RED,skirt,Color("efb6cc"),Color("619ccc"),Color("f3c656"),skirt,RED][style]
	for st in batch:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
	shell()
	fittings()
	root.set_meta("wheel_radius",radius)
	root.set_meta("wheelbase",axles[1]-axles[0])
	box(Vector3(0,1.12,0),Vector3(2*w-.12,.11,2*l-.42),DARK)
	box(Vector3(0,1.3,-l+.36),Vector3(w*1.71,.22,.51),DARK)
	box(Vector3(-.56,1.76,-l+1.23),Vector3(.53,.89,.19),DARK)
	box(Vector3(-.56,1.48,-l+.68),Vector3(.08,.36,.09),DARK)
	var rim := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius=.187
	torus.outer_radius=.212
	var black := StandardMaterial3D.new()
	black.albedo_color=DARK
	torus.material=black
	rim.mesh=torus
	rim.position=Vector3(-.56,1.62,-l+.68)
	rim.rotation.x=.45
	root.add_child(rim)
	box(rim.position,Vector3(.394,.038,.063),DARK)
	for j in int((2*l-2.2)/.84):
		for s in [-1,1]:
			var z := -l+2.1+j*.84
			var x:float = s*(w-.54)
			box(Vector3(x,sill+.11,z),Vector3(.79,.84,.125),Color("313c47"))
			box(Vector3(x,sill-.23,z-.23),Vector3(.79,.14,.47),Color("26343b"))
			for k in [-1,1]:
				box(Vector3(x+k*.19,sill+.51,z),Vector3(.32,.23,.158),Color("a19e8d"))
			box(Vector3(s*(w-.24),h-.37,z),Vector3(.35,.069,.85),Color("464440"))
	# Close the rear cabin and shade the ceiling above the glazing.
	box(Vector3(0,(h+1.)*.5,l-.32),Vector3(w*1.84,h-1.25,.08),Color("313239"))
	box(Vector3(0,h-.22,.45),Vector3(2*w-.2,.046,2*l-1.66),Color("373438"))
	if style==1:
		box(Vector3(0,h-.9,-l+.59),Vector3(w*1.77,.06,.92),DARK)
		box(Vector3(0,h-.45,-l+1.12),Vector3(w*1.75,.78,.09),DARK)
	var mesh := ArrayMesh.new()
	for i in 3:
		var st: SurfaceTool = batch[i]
		st.generate_normals()
		st.index()
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://src/road/coach_glass.gdshader") if i==1 else preload("res://src/road/coach.gdshader")
		mat.set_shader_parameter("finish",i)
		mat.set_shader_parameter("axles",Vector2(axles[0],axles[1]))
		mat.set_shader_parameter("wear",rng.randf_range(0.45,1.0))
		st.set_material(mat)
		st.commit(mesh)
	root.mesh = mesh
	var start := rng.randi_range(0,TOWNS.size()-1)
	var dest := (start+rng.randi_range(1,TOWNS.size()-1))%TOWNS.size()
	var company := str(e.get("company",""))
	var route := str(e.get("route",""))
	if company.is_empty():
		company = TOWNS[start]+("环线巴士" if style==6 else "旅运")
	if route.is_empty():
		route = TOWNS[start]+" "+TOWNS[dest]
	var y := h-(1.18 if style==1 else .462 if style==6 else .57)
	label(route,Vector3(0,y,nose(y-0.16)-0.024),PI,minf(0.24,1.30/route.length()),Color("ffcc52") if style in [0,6] else Color("fa5934"))
	for s in [-1,1]:
		label(company,Vector3(s*(w+0.004),(1.19+sill)/2,-l*0.26),s*PI/2,minf(0.255,(sill-1.2)*0.77),Color("f4eee0") if style in [2,3,4] else (RED if style in [0,6] else Color("184476")))
	var plate := "JH-%04d" % rng.randi_range(0,9999)
	for s in [-1,1]:
		var bg := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.47,0.142,0.018)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("db9b23")
		bm.material = mat
		bg.mesh = bm
		bg.position = Vector3(0,0.456,s*(l+0.009))
		root.add_child(bg)
		label(plate,bg.position+Vector3(0,0,s*0.014),PI if s<0 else 0,0.093,DARK)
	root.name = e.id
	root.set_meta("vehicle_model_id",e.id)
	root.set_meta("vehicle_length",2*l)
	root.set_meta("vehicle_width",2*w)
	root.set_meta("vehicle_height",h+0.147)
	root.set_meta("vehicle_fallback",false)
	return root



