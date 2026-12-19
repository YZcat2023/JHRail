extends RefCounted
## Metres, front -Z. Each material is one indexed surface, including accessories.
const IDS = ["square_sedan","short_nose_van","cabover_van","silver_sedan","wedge_hatch","mini_hatch","gn125","basket_cycle","longnose_truck","cabover_truck","farm_trike","walking_tractor"]
# length, width, height, belt, windshield foot, roof start/end, rear glass foot, axles, radius
const PROFILES = [
	[4.55,1.71,1.42,.88,-.98,-.38,.78,1.57,1.36,.305],
	[4.86,1.96,2.06,1.15,-1.66,-.94,2.17,2.35,1.48,.36],
	[4.79,1.70,1.98,1.13,-2.22,-1.65,2.12,2.31,1.32,.335],
	[4.45,1.70,1.46,.91,-1.08,-.28,.61,1.53,1.31,.302],
	[4.07,1.70,1.37,.87,-1.03,-.39,1.00,1.91,1.26,.293],
	[3.65,1.59,1.44,.88,-.94,-.34,1.18,1.70,1.16,.28],
	[1.96,.79,1.64],[1.78,.58,1.15],[7.65,2.41,2.95],[8.4,2.47,3.12],[3.69,1.53,2.08],[2.19,.93,1.14]]
const BLACK = Color("242529")
const TIRE = Color("202024")
const STEEL = Color("b7b6ad")
const RED = Color("a22019")
const AMBER = Color("e08224")
const LENS = Color("e4e3cf")
const GLASS = Color("344954")
const MUD = Color("79644d")
const PAINTS = ["ddd9cd","999fa2","273341","702c31","384940","c1af90","212329","b5bcc3"]
var surfaces := {}
var paint: Color
var age: float
var rand: RandomNumberGenerator

static func entries() -> Array:
	var out := []
	for i in IDS.size():
		out.append({"id":"jh_"+IDS[i],"kind":"period","pack":"jh_1990_2009",
			"category": ("truck" if i in [8,9] else "farm" if i>=10 else "cycle" if i==7 else "motorcycle" if i==6 else "van" if i in [1,2] else "car"),
			"style":i,"procedural":true,"target_length_m":PROFILES[i][0],
			"weight":.55 if i in [6,8,9] else 1.6})
	return out

func build(i:int, rng:RandomNumberGenerator, ridden:=false, finish:=Color.TRANSPARENT) -> Node3D:
	rand = rng
	surfaces.clear()
	age = rng.randf_range(.12,.84)
	var palette := PAINTS
	if i in [1,2]:
		palette = ["e2dfd5","e7e7e0","d2d1c7","a8b3b8","557187"]
	elif i>=8:
		palette = ["246b85","166865","286094","92372b","506449"]
	elif i>=6:
		palette = ["a92928","1a252d","54242a","213949"]
	paint = Color(palette[rng.randi()%palette.size()]).lerp(Color("c5bca9"),age*.16)
	if finish.a>0:
		paint=finish
	if i==11:
		tiller()
	elif i>=8:
		truck(i)
	elif i<6:
		car(i,PROFILES[i])
	else:
		two_wheels(i==6,ridden)
	var mesh := ArrayMesh.new()
	for k in surfaces:
		var st:SurfaceTool = surfaces[k]
		var mat := StandardMaterial3D.new()
		mat.resource_name = ["Enamel","TintedGlass","Rubber","Chrome","Lens"][k]
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = [.26+age*.29,.076+age*.048,.83,.2+age*.21,.18][k]
		mat.metallic = [.23,0.,0.,.82,.12][k]
		mat.metallic_specular = [.45,.78,.25,.55,.62][k]
		mat.clearcoat_enabled = k==0
		mat.clearcoat = .44-age*.35
		if k==1 and i==0:
			mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color=Color(1,1,1,.39)
			mat.cull_mode=BaseMaterial3D.CULL_DISABLED
			mat.metallic_specular=.96
		if k==0 and i<6:
			var enamel := ShaderMaterial.new()
			enamel.shader = preload("res://src/road/period_enamel.gdshader")
			enamel.set_shader_parameter("wear",age)
			enamel.set_shader_parameter("axle",PROFILES[i][8])
			enamel.set_shader_parameter("radius",PROFILES[i][9])
			st.set_material(enamel)
		else:
			st.set_material(mat)
		if k!=4 and k!=1:
			st.generate_normals()
		st.index()
		st.commit(mesh)
	var root := Node3D.new()
	root.name = IDS[i]
	root.set_meta("vehicle_length",PROFILES[i][0])
	root.set_meta("vehicle_width",PROFILES[i][1])
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	root.add_child(visual)
	return root

func quad(a:Vector3,b:Vector3,c:Vector3,d:Vector3,col:Color,k:int,hint:Vector3):
	if not surfaces.has(k):
		var s := SurfaceTool.new()
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
		surfaces[k] = s
	var st:SurfaceTool = surfaces[k]
	var n := (b-a).cross(c-a).normalized()
	var reverse := n.dot(hint)>0
	# Weld curved strips, keep orthogonal faces and end caps independent.
	var normal := n if reverse else -n
	st.set_smooth_group(1+normal.max_axis_index()*2+int(normal[normal.max_axis_index()]<0) if normal.abs()[normal.max_axis_index()]>.99999 and hint.length_squared()==1.0 and k!=0 else 0)
	st.set_normal(n if reverse else -n)
	for v in ([a,c,b,a,d,c] if reverse else [a,b,c,a,c,d]):
		st.set_color(col)
		st.add_vertex(v)

func box(p:Vector3,size:Vector3,col:Color,k:=2):
	for j in 3:
		var u := Basis.IDENTITY[(j+1)%3]*size[(j+1)%3]*.5
		var v := Basis.IDENTITY[(j+2)%3]*size[(j+2)%3]*.5
		for side in [-1.,1.]:
			var n:Vector3 = Basis.IDENTITY[j]*side
			var t := p+n*size[j]*.5
			quad(t-u-v,t+u-v,t+u+v,t-u+v,col,k,n)

func rod(a:Vector3,b:Vector3,r:float,col:Color,k:=3,count:=8,end_r:=-1.):
	var axis := (b-a).normalized()
	var u := axis.cross(Vector3.UP if absf(axis.y)<.95 else Vector3.RIGHT).normalized()
	var v := axis.cross(u)
	var t := r if end_r<0 else end_r
	for j in count:
		var f := TAU*j/count
		var g := TAU*(j+1)/count
		var x := u*cos(f)+v*sin(f)
		var y := u*cos(g)+v*sin(g)
		quad(a+x*r,b+x*t,b+y*t,a+y*r,col,k,x+y)
		if count>=12:
			quad(a,a+x*r,a+y*r,a,col,k,-axis)
			quad(b,b+x*t,b+y*t,b,col,k,axis)

func car(i:int,p:Array):
	var l:float=p[0]*.5-(.08 if i==0 else 0.)
	var w:float=p[1]*.5
	var h:float=p[2]
	var belt:float=p[3]
	var axle:float=p[8]
	var r:float=p[9]
	var van := i in [1,2]
	var dark := BLACK.lerp(MUD,age*.28)
	var bumper := dark if i<3 or i==5 else paint
	var zlist := [-l,-l+.095,p[4],p[7],l-.095,l]
	for z in [-axle,axle]:
		for j in 17:
			zlist.append(z+(r+.04)*cos(PI*j/16))
	if i==0:
		for j in range(1,10):
			zlist.append(-l+.095*j/10)
	zlist.sort()
	var prev := []
	for z in zlist:
		var dist := absf(absf(z)-axle)
		var arch := r+sqrt(maxf(0,(r+.04)**2-dist**2)) if dist<=r+.04001 else .18
		var nose := clampf((p[4]-z)/(l+p[4]),0,1)
		var top := belt-nose*(.24 if i==1 else .14 if i in [3,5] else .09)
		var x := w-.065*clampf((absf(z)-l+.095)/.095,0,1)
		if i==0:
			var t := clampf((absf(z)-l+.095)/.095,0,1)
			x=w-.065*(1.-sqrt(1.-t*t))
			top-=.026*t*t*t
		if i==0 and absf(z)>1.752:
			arch=maxf(arch,.314)
		var row := [Vector3(x-.045,arch,z),Vector3(x,arch+.038,z)]
		if i==0:
			var flare := .023*smoothstep(.185,.33,arch)
			row[0].x+=flare
			row[1].x+=flare
			row.append(Vector3(x+.006,lerpf(arch+.038,top-.067,.58),z))
			for m in 9:
				var a := PI*m/16
				row.append(Vector3(x-.061+.061*cos(a),top-.067+.067*sin(a),z))
			for m in range(1,13):
				var u := m/12.
				row.append(Vector3((x-.061)*(1-u),top+.027*(2*u-u*u),z))
		else:
			row.append_array([Vector3(x,top-.047,z),Vector3(x-.062,top,z),Vector3(0,top+.027,z)])
		if prev.size() and z-prev[0].z>.00001:
			for s in [-1.,1.]:
				var m := Vector3(s,1,1)
				for j in row.size()-1:
					var color := paint.lerp(MUD,age*rand.randf_range(.32,.68)) if j==0 else paint
					if i==0 and j==1:
						color=paint.lerp(MUD,age*.14)
					quad(prev[j]*m,row[j]*m,row[j+1]*m,prev[j+1]*m,color,0,Vector3(s,1 if j>=2 else 0,0))
				quad(prev[0]*m,row[0]*m,row[0]*m-Vector3(s*.19,0,0),prev[0]*m-Vector3(s*.19,0,0),dark,2,Vector3.DOWN)
		prev=row
	box(Vector3(0,.36,0),Vector3(w*2-.37,.35,l*2-(.35 if i==0 else .04)),dark)
	for s in [-1.,1.]:
		for z in [-axle,axle]:
			var c := Vector3(0,r,z)
			var n := Vector3(s,0,0)
			rod(c+n*(w-.216),c+n*(w-.012),r,TIRE.lerp(MUD,age*.16),2,24)
			rod(c+n*(w-.016),c+n*(w-.002),r*.68,STEEL.lerp(MUD,age*(.7 if van else .32)),3,24)
			rod(c+n*w,c+n*(w+.014),r*.26,dark if van else STEEL,3,16)
			var holes:int=[7,10,12,8,16,6][i]
			for j in holes:
				var a := TAU*j/holes
				var t := c+n*w+Vector3(0,sin(a),cos(a))*r*.48
				rod(t-n*.004,t+n*.003,r*(.08 if holes>9 else .125),dark,2,12)
		var span := axle-r-.045
		box(Vector3(s*w,.48,0),Vector3(.023,.055,2*span),bumper)
		if i==2:
			for y in [.68,.716,.752]:
				box(Vector3(s*w,y,0),Vector3(.012,.019,2*l-.19),dark)
		for j in 18:
			var z := rand.randf_range(-span,span)
			box(Vector3(s*w,.235+rand.randf_range(0,.07),z),Vector3(.003,.008,rand.randf_range(.03,.15)),paint.lerp(MUD,age*.47),0)
		for z in [0.,span]:
			box(Vector3(s*w,(belt+.19)*.5,z),Vector3(.006,belt-.29,.009),paint.darkened(.5))
			box(Vector3(s*(w+.014),belt-.145,z-.14),Vector3(.035,.037,.152),dark if i!=3 else STEEL)
		var mirror := Vector3(s*(w+.063),belt+.086,p[4]+.23)
		rod(mirror,mirror-Vector3(.16*s,.065,0),.026,dark,2)
		box(mirror,Vector3(.165,.098,.083),bumper)
		box(mirror+Vector3(0,0,.046),Vector3(.16,.087,.006),STEEL,1)
		if i==0:
			continue
		var z:float=s*l
		var y := belt-(.36 if i==1 and s<0 else .208 if s<0 else .15)
		box(Vector3(0,(y+.28)*.5,z-s*.05),Vector3(2*w-.13,y-.08,.1),paint,0)
		box(Vector3(0,.367,z),Vector3(w*2-.046,.196,.112),bumper,2 if i<3 else 0)
		box(Vector3(0,.337,z+s*.059),Vector3(w*1.27,.099,.012),BLACK)
		box(Vector3(0,.414 if s<0 else y-.087,z+s*.073),Vector3(.44,.138,.018),Color("25487a"))
		var grille:float=[.49,.38,.37,.405,.34,.39][i]
		if s<0:
			box(Vector3(0,y,z-.008),Vector3(grille*2,.159,.035),BLACK)
			for j in 3:
				box(Vector3(0,y-.05+j*.05,z-.03),Vector3(grille*2,.012,.013),dark if i in [0,5] else STEEL,3)
			box(Vector3(0,y,z-.044),Vector3(.054,.104,.02),STEEL,3)
		for side in [-1.,1.]:
			var outer := w-.071
			box(Vector3(side*(outer+grille)*.5,y,z+s*.014),Vector3(outer-grille,.146,.038),LENS if s<0 else RED,4)
			box(Vector3(side*(grille+.034 if i==0 and s<0 else outer-.034),y,z+s*.036),Vector3(.066,.134,.009),AMBER,4)
	if i!=0:
		cabin(p,w,h,belt,van,i)
	if i==0:
		detail_sedan(w,l,r,axle)


func cabin(p:Array,w:float,h:float,belt:float,van:bool,i:int):
	var x := w-.065
	var upper := x-(.068 if van else .137)
	var y := h-.073
	for side in [-1.,1.]:
		var a := Vector3(side*x,belt,p[4])
		var b := Vector3(side*upper,y,p[5])
		var c := Vector3(side*upper,y,p[6])
		var d := Vector3(side*x,belt,p[7])
		var n := Vector3(side,0,0)
		quad(a,b,c,d,Color("537174") if i==0 else GLASS,1,n)
		rod(a,d,.022,BLACK,2)
		rod(b,c,.037,paint,0,16)
		rod(a,b,.034,paint,0,16)
		rod(c,d,.059,paint,0,16)
		for z in ([] if i==8 else [.02,1.18] if van else [.04,.88] if i in [0,4,5] else [.04]):
			rod(Vector3(side*x,belt,z),Vector3(side*upper,y,minf(z+.052,p[6])),.047,paint if van else BLACK,0 if van else 2)
		var mid := Vector3(0,h,p[5])
		var end := Vector3(0,h,p[6])
		var edge := b.lerp(mid,.16)+Vector3.UP*.038
		var back := c.lerp(end,.16)+Vector3.UP*.038
		quad(b,c,back,edge,paint,0,Vector3.UP)
		quad(edge,back,end,mid,paint,0,Vector3.UP)
		for rear in [false,true]:
			var low := d if rear else a
			var high := c if rear else b
			var base := Vector3(0,belt+.027,low.z)
			var peak := end if rear else mid
			quad(low,high,peak,base,Color("638082") if i==0 else GLASS,1,Vector3.BACK if rear else Vector3.FORWARD)
			rod(high,peak,.03,paint,0)
			rod(base,low,.021,BLACK,2)
			if not rear:
				rod(base.lerp(low,.82)+Vector3.UP*.024,base.lerp(low,.14)+Vector3.UP*.033,.012,BLACK,2)

func two_wheels(motor:bool,ridden:bool):
	var r := .31 if motor else .34
	var span := .65 if motor else .55
	var tire := .053 if motor else .019
	for z in [-span,span]:
		var center := Vector3(0,r,z)
		rod(center-Vector3.RIGHT*.073,center+Vector3.RIGHT*.073,.075 if motor else .03,STEEL,3,16)
		for j in 32:
			var angle := TAU*j/32
			var a := Vector3(0,cos(angle),sin(angle))
			var b := Vector3(0,cos(angle+TAU/32),sin(angle+TAU/32))
			rod(center+a*(r-tire),center+b*(r-tire),tire,TIRE,2)
			rod(center+a*(r-2*tire),center+b*(r-2*tire),.013,STEEL,3,6)
			rod(center+Vector3.RIGHT*(.043 if j%2 else -.043),center+a*(r-2*tire),.003,STEEL,3,4)
			if a.y>.39:
				rod(center+a*(r+.031),center+b*(r+.031),.025 if motor else .015,STEEL)
	var head := Vector3(0,.88,-.366)
	var saddle := Vector3(0,.78,.173)
	var hub := Vector3(0,.305,.065)
	rod(head,Vector3(0,.33,-.12),.03,paint,0)
	rod(Vector3(0,.33,-.12),hub,.028,paint,0)
	rod(hub,saddle,.026,paint,0)
	rod(head,Vector3(0,1.035,-.31),.019,STEEL)
	for s in [-1.,1.]:
		var offset := Vector3(s*.068,0,0)
		rod(head+offset,Vector3(0,r,-span)+offset,.022 if motor else .012,STEEL if motor else paint)
		rod(hub+offset,Vector3(0,r,span)+offset,.014,paint,0)
		rod(saddle+offset,Vector3(0,r,span)+offset,.025 if motor else .012,STEEL if motor else paint)
		var grip := Vector3(.27*s,1.04,-.235)
		rod(Vector3(0,1.035,-.31),grip,.014,STEEL)
		rod(grip,grip+Vector3(0,0,.101),.019,BLACK,2)
		if motor:
			rod(grip,Vector3(.35*s,1.24,-.31),.007,STEEL)
			rod(Vector3(.35*s,1.24,-.31),Vector3(.35*s,1.24,-.28),.052,STEEL,3,16)
			rod(Vector3(.153*s,.89,-.44),Vector3(.153*s,.89,-.51),.039,AMBER,4,12)
		else:
			rod(Vector3(0,r,span)+offset,Vector3(0,.737,.68)+offset,.006,STEEL)
			rod(hub+offset,hub+offset+Vector3(0,s*.145,0),.009,STEEL)
			box(hub+offset+Vector3(.05*s,s*.145,0),Vector3(.1,.022,.058),BLACK)
	if motor:
		rod(head,saddle,.039,BLACK,2)
		rod(Vector3(0,.878,-.312),Vector3(0,.783,-.073),.099,paint,0,20,.146)
		rod(Vector3(0,.783,-.073),Vector3(0,.709,.085),.146,paint,0,20,.053)
		rod(Vector3(0,.74,.065),Vector3(0,.78,.674),.106,BLACK,2,16,.123)
		box(Vector3(0,.587,.204),Vector3(.21,.17,.26),paint,0)
		rod(Vector3(-.136,.375,0),Vector3(.136,.375,0),.127,STEEL,3,20)
		for j in 8:
			box(Vector3(0,.45+j*.024,-.061),Vector3(.25,.016,.17),STEEL,3)
		rod(Vector3(.112,.46,-.136),Vector3(.17,.22,-.082),.027,STEEL)
		rod(Vector3(.17,.22,-.082),Vector3(.17,.29,.84),.027,STEEL,3,16,.062)
		rod(Vector3(0,.91,-.35),Vector3(0,.91,-.52),.11,STEEL,3,20)
		rod(Vector3(0,.91,-.52),Vector3(0,.91,-.531),.091,LENS,4,20)
		box(Vector3(0,.75,.715),Vector3(.14,.097,.099),RED,4)
		if ridden:
			rider()
	else:
		rod(saddle-Vector3(0,0,.12),saddle+Vector3(0,0,.11),.04,BLACK,2,12,.087)
		box(Vector3(.072,.335,.318),Vector3(.04,.084,.55),STEEL,3)
		rod(Vector3(.05,.305,.065),Vector3(.1,.305,.065),.094,STEEL,3,16)
		for j in 5:
			rod(Vector3(-.08,.737,.337+j*.089),Vector3(.08,.737,.337+j*.089),.007,STEEL)
		for s in [-1.,1.]:
			rod(Vector3(.08*s,.737,.27),Vector3(.08*s,.737,.73),.007,STEEL)
		var basket := Vector3(0,.735,-.578)
		box(basket,Vector3(.32,.014,.27),BLACK)
		rod(basket,head,.011,BLACK,2)
		for j in 4:
			var a := Vector3(.16 if j<2 else -.16,0,.135 if j in [1,2] else -.135)
			var b := Vector3(a.x,0,-a.z) if j%2==0 else Vector3(-a.x,0,a.z)
			for m in 11:
				var u := a.lerp(b,m*.1)
				rod(basket+u,basket+u*1.16+Vector3.UP*.238,.003,BLACK,2,4)
			for m in 6:
				var t := basket+Vector3.UP*m*.0476
				rod(t+a*(1+m*.032),t+b*(1+m*.032),.005,BLACK,2,4)

func rider():
	var coat := Color(["424a51","5d5544","343438"][rand.randi()%3])
	rod(Vector3(0,.856,.185),Vector3(0,1.307,.054),.142,coat,2,16,.189)
	rod(Vector3(0,1.31,.032),Vector3(0,1.534,.032),.127,BLACK,2,16,.148)
	rod(Vector3(0,1.534,.032),Vector3(0,1.622,.032),.148,BLACK,2,16,.072)
	box(Vector3(0,1.467,-.087),Vector3(.22,.097,.082),GLASS,1)
	for s in [-1.,1.]:
		var knee := Vector3(.19*s,.636,-.102)
		rod(Vector3(.08*s,.909,.17),knee,.088,Color("303848"),2,12)
		rod(knee,Vector3(.188*s,.309,.084),.067,Color("303848"),2,12)
		box(Vector3(.188*s,.293,.028),Vector3(.11,.088,.226),BLACK)
		var elbow := Vector3(.249*s,1.051,.047)
		rod(Vector3(.132*s,1.274,.059),elbow,.071,coat,2,12)
		rod(elbow,Vector3(.27*s,1.04,-.211),.055,coat,2,12)


func heavy_wheel(c:Vector3,r:float,width:float,hub:Color,tread:=false):
	var dx := Vector3.RIGHT*width*.5
	rod(c-dx,c+dx,r,TIRE.lerp(MUD,age*.32),2,28)
	for s in [-1.,1.]:
		var face:Vector3 = c+dx*s
		var n:Vector3 = Vector3.RIGHT*s
		rod(face,face+n*.014,r*.57,hub,3,24)
		rod(face+n*.014,face+n*.045,r*.216,BLACK,2,16)
		for j in 8:
			var a := TAU*j/8
			var p := face+Vector3(0,cos(a),sin(a))*r*.32
			rod(p,p+n*.027,r*.049,STEEL,3,8)
	if tread:
		for j in 16:
			var a := TAU*j/16
			var v := Vector3(0,cos(a),sin(a))*(r+.012)
			var u := Vector3(0,cos(a+.21),sin(a+.21))*r
			for s in [-1.,1.]:
				rod(c+v,c+dx*s+u,.023,BLACK,2,6)

func truck(i:int):
	var small := i==10
	var hood := i==8
	var l:float=PROFILES[i][0]*.5
	var w:float=PROFILES[i][1]*.5
	var r := .332 if small else .515
	var f := -l+(.396 if small else 1.33)
	var rear := l-(.69 if small else 1.68)
	var bed := .844 if small else 1.32
	var start := -l+(1.51 if small else 3.41 if hood else 2.24)
	var cab := -l+(.59 if small else 1.91 if hood else .07)
	var h:float=PROFILES[i][2]
	var sill := 1.274 if small else 1.97
	var rail := .369 if small else .755
	var worn := paint.lerp(MUD,age*.59)
	var gates := worn if small else paint
	var steel := STEEL.lerp(MUD,age*.66)
	box(Vector3(0,bed-.248,.03),Vector3(w*1.23,.245,l*1.83),BLACK)
	box(Vector3(0,bed-.078,(start+l)*.5),Vector3(w*2,.145,l-start),worn,0)
	box(Vector3(0,bed+rail*.5,l-.04),Vector3(w*2,rail,.08),gates,0)
	box(Vector3(0,bed+rail*.5,start),Vector3(w*2,rail,.074),gates,0)
	for j in 4:
		box(Vector3(0,bed+rail+(h-bed-rail)*j/3,start),Vector3(w*2,.046,.05),paint,0)
	var face := -l+(.395 if small else .054)
	var y := .993 if small else 1.321
	var bottom := .465 if small else 1.085
	box(Vector3(0,(sill+bottom)*.5,(cab+start-.11)*.5),Vector3(w*1.86,sill-bottom,start-.11-cab),paint,0)
	if hood or small:
		box(Vector3(0,(sill+bottom)*.5,(face+cab)*.5),Vector3(w*1.61,sill-bottom-.055,cab-face+.04),paint,0)
	box(Vector3(0,y,face-.035),Vector3(w*1.62,.213 if small else .42,.07),LENS if hood else BLACK,2)
	for j in 5:
		box(Vector3(0,y+(j-2)*(.032 if small else .074),face-.08),Vector3(w*.83,.016 if small else .039,.023),BLACK if hood else steel,3)
	if small:
		heavy_wheel(Vector3(0,r,f),r,.155,steel)
		box(Vector3(0,.718,f+.035),Vector3(.33,.074,.764),worn,0)
		rod(Vector3(0,r,f),Vector3(0,.767,cab),.056,BLACK,2)
	else:
		box(Vector3(0,.759,face),Vector3(w*2,.236,.178),BLACK)
		box(Vector3(0,.754,face-.103),Vector3(.456,.176,.03),AMBER,4)
	cabin([0,0,0,0,cab,cab+(.332 if small else .236),start-.19,start-.11],w*.93,h,sill,true,8)
	for s in [-1.,1.]:
		for z in [rear,f]:
			if z==f and small:
				continue
			var pos := Vector3(s*(w-.17),r,z)
			heavy_wheel(pos,r,.232,BLACK.lerp(steel,.29))
			if z==rear:
				box(pos+Vector3(0,-.081,r+.1),Vector3(.306,r,.041),BLACK)
				if not small:
					heavy_wheel(pos-Vector3(s*.25,0,0),r,.228,BLACK)
			else:
				box(pos+Vector3(0,.578,0),Vector3(.442,.101,1.29),paint,0)
		box(Vector3(s*(w-.037),bed+rail*.5,(start+l)*.5),Vector3(.066,rail,l-start),gates,0)
		for j in 5:
			box(Vector3(s*w,bed+rail*(j+.5)/5,(start+l)*.5),Vector3(.041,rail*.072,l-start),gates,0)
		for j in 7:
			var z := lerpf(start,l-.046,j/6.)
			box(Vector3(s*(w+.025),bed+rail*.5,z),Vector3(.066,rail+.041,.082),worn,0)
			box(Vector3(s*(w+.045),bed,z),Vector3(.062,.053,.134),steel,3)
		box(Vector3(s*w,(h+bed)*.5,start),Vector3(.069,h-bed,.072),paint,0)
		box(Vector3(s*w*.72,bed-.154,l),Vector3(.246,.117,.045),RED,4)
		var mirror := Vector3(s*(w+.139),sill+.376,cab+.175)
		rod(mirror,Vector3(s*w*.89,sill,cab+.271),.017,BLACK,2)
		box(mirror,Vector3(.138,.264,.065),BLACK)
		box(Vector3(s*w*.93,sill-.19,start-.352),Vector3(.047,.045,.171),BLACK)
		box(Vector3(s*w*.61,y,face-.074),Vector3(w*.34,.168 if small else .257,.038),BLACK)
		if hood:
			for t in [.52,.69]:
				rod(Vector3(s*w*t,y,face-.084),Vector3(s*w*t,y,face-.124),.089,LENS,4,16)
		else:
			box(Vector3(s*w*.61,y-.023,face-.104),Vector3(w*.274,.133,.031),LENS,4)
		box(Vector3(s*w*.734,y+(.158 if small else .349),face-.035),Vector3(.121,.072,.095),AMBER,4)
		if not small:
			rod(Vector3(s*.871,.82,start+.24),Vector3(s*.871,.82,start+1.29),.225,BLACK,2,16)

func tiller():
	var cover := Color(["c63819","a72c19","ce531f"][rand.randi()%3])
	for s in [-1.,1.]:
		heavy_wheel(Vector3(s*.353,.376,.026),.341,.201,Color("e2a422"),true)
		rod(Vector3(s*.077,.58,0),Vector3(s*.294,1.045,1.13),.032,paint,0)
		rod(Vector3(s*.294,1.045,1.13),Vector3(s*.317,1.081,1.335),.026,BLACK,2)
		rod(Vector3(s*.175,.277,-.625),Vector3(s*.115,.014,-.491),.012,STEEL)
	rod(Vector3(-.115,.014,-.491),Vector3(.115,.014,-.491),.012,STEEL)
	rod(Vector3(-.4,.376,.026),Vector3(.4,.376,.026),.079,BLACK,2,12)
	rod(Vector3(-.294,1.045,1.13),Vector3(.294,1.045,1.13),.012,STEEL)
	box(Vector3(0,.328,-.271),Vector3(.369,.114,1.056),STEEL,3)
	box(Vector3(0,.53,-.462),Vector3(.396,.345,.637),BLACK)
	box(Vector3(0,.788,-.48),Vector3(.434,.19,.662),cover,0)
	box(Vector3(0,.737,-.82),Vector3(.414,.223,.047),BLACK)
	box(Vector3(0,.733,-.85),Vector3(.255,.137,.02),LENS,4)
	rod(Vector3(0,.883,-.622),Vector3(0,.917,-.622),.068,STEEL,3,16)
	rod(Vector3(.128,.48,-.083),Vector3(.128,.852,-.083),.075,BLACK,2,16)
	rod(Vector3(-.203,.536,-.44),Vector3(-.271,.536,-.44),.19,STEEL,3,20)
	for j in 6:
		box(Vector3(.199,.437+j*.034,-.466),Vector3(.026,.012,.388),STEEL,3)

func detail_sedan(w:float,l:float,r:float,axle:float):
	var cloth := Color("656768")
	var trim := Color("343536")
	box(Vector3(0,.88,-.704),Vector3(1.53,.147,.428),trim)
	box(Vector3(0,.888,1.297),Vector3(1.52,.071,.51),cloth)
	box(Vector3(0,1.264,-.465),Vector3(.212,.061,.035),BLACK)
	rod(Vector3(0,1.27,-.465),Vector3(0,1.36,-.436),.011,BLACK,2)
	for j in 32:
		var a := j*TAU/32
		var b := (j+1)*TAU/32
		var center := Vector3(-.393,.946,-.443)
		rod(center+Vector3(cos(a),sin(a),sin(a)*.43)*.172,center+Vector3(cos(b),sin(b),sin(b)*.43)*.172,.017,BLACK,2)
	for side in [-1.,1.]:
		var n := Vector3(side,0,0)
		for z in [.164,.936]:
			var seat := n*.397+Vector3(0,.806,z)
			box(seat,Vector3(.53,.362,.166),cloth)
			rod(seat-Vector3(.205,0,0)+Vector3.UP*.176,seat+Vector3(.205,0,0)+Vector3.UP*.176,.081,cloth,2,16)
			for t in [-.081,.081]:
				rod(seat+Vector3(t,.21,0),seat+Vector3(t,.331,0),.009,STEEL)
			rod(seat+Vector3(-.119,.341,0),seat+Vector3(.119,.341,0),.085,cloth,2,20)
		for z in [-axle,axle]:
			var c := n*w+Vector3(0,r,z)
			for j in 48:
				var a := TAU*j/48
				var b := TAU*(j+1)/48
				var u := Vector3(0,sin(a),cos(a))
				var v := Vector3(0,sin(b),cos(b))
				for radius in [.207,.222,.273,.286]:
					rod(c+u*radius-n*.011,c+v*radius-n*.011,.004,STEEL if radius<.21 else Color("33302f"),3 if radius<.21 else 2,6)
				if j<24:
					rod(c+u*(r+.055)+n*.012,c+v*(r+.055)+n*.012,.016,paint,0)
			rod(c+n*.012,c+n*.027,.095,STEEL,3,32,.073)
			rod(c+n*.027,c+n*.03,.032,trim,3,24)
		for y in [.462,.659,.819]:
			var length := .99 if y<.6 else 1.93 if y<.8 else 1.18
			rod(n*(w+.002)+Vector3(0,y,-length),n*(w+.002)+Vector3(0,y,length),.006,STEEL if y<.6 else paint,3 if y<.6 else 0)
		for z in [-.896,.013,.947]:
			rod(n*(w+.008)+Vector3(0,.302,z),n*(w+.008)+Vector3(0,.829,z),.004,trim,2)
		box(n*(w+.008)+Vector3(0,.624,-1.053),Vector3(.014,.041,.085),AMBER,4)
	_sedan_shell(l)
	rod(Vector3(0,.67,-l-.036),Vector3(0,.67,-l-.052),.068,STEEL,3,32)
	rod(Vector3(0,.67,-l-.052),Vector3(0,.67,-l-.054),.058,BLACK,2,32)
	for j in [-1.,1.]:
		rod(Vector3(.047*j,.699,-l-.056),Vector3(.019*j,.626,-l-.056),.006,STEEL)
		rod(Vector3(.019*j,.626,-l-.056),Vector3(0,.665,-l-.056),.006,STEEL)
		rod(Vector3(.021*j,.715,-l-.056),Vector3(0,.674,-l-.056),.006,STEEL)
# Shared roof and screen perimeter; crown falls away towards the gutters.
func _crown(u:float,v:float) -> Vector3:
	return Vector3(.666*u,1.426-.034*u*u-.025*pow(u,8)-.018*v*v,.2+v*(.618-.046*u*u))

func _sedan_shell(l:float):
	for side in [-1.,1.]:
		var n := Vector3(side,0,0)
		for j in 16:
			var u:float=side*j/16.
			var t:float=side*(j+1)/16.
			for m in 12:
				var v := m/6.-1.
				quad(_crown(u,v),_crown(t,v),_crown(t,v+1./6),_crown(u,v+1./6),paint,0,Vector3.UP)
		var a := Vector3(.79*side,.881,-.98)
		var b := _crown(side,-1)
		var c := _crown(side,1)
		var d := Vector3(.79*side,.881,1.57)
		quad(a,b,c,d,Color("537174"),1,n)
		rod(a,b,.033,paint,0,16)
		rod(c,d,.056,paint,0,16)
		rod(a,d,.018,BLACK,2)
		for j in 12:
			var v := j/6.-1.
			rod(_crown(side,v),_crown(side,v+1./6),.018,paint,0)
		for z in [.036,.867]:
			rod(Vector3(.79*side,.88,z),Vector3(.666*side,1.34,minf(.733,z+.042)),.032,BLACK,2)
		for end in [-1.,1.]:
			var out := Vector3(0,0,end)
			var low := a if end<0 else d

			for j in 16:
				var u:float=side*j/16.
				var t:float=side*(j+1)/16.
				var p := _crown(u,end)
				var q := _crown(t,end)
				var f := Vector3(.79*u,.881+.027*(1-u*u),low.z)
				var g := Vector3(.79*t,.881+.027*(1-t*t),low.z)
				quad(p,q,g,f,Color("526c70"),1,out)
				rod(p,q,.018,paint,0)
				rod(p.lerp(f,.048)+out*.006,q.lerp(g,.048)+out*.006,.012,BLACK,2)
				rod(f,g,.016,BLACK,2)
			if end<0:
				rod(Vector3(.74*side,.909,-.981),Vector3(.056*side,.936,-.981),.011,BLACK,2)
			# Sweep the bumper section round each corner to the wheel opening.
			var path := [Vector3(0,0,end*(l+.077))]
			var normals := [out]
			for j in 13:
				var angle := PI*j/24
				var normal := n*sin(angle)+out*cos(angle)
				path.append(n*.719+out*(l-.083)+normal*.16)
				normals.append(normal)
			path.append(n*.879+out*1.755)
			normals.append(n)
			var profile := [Vector2(-.12,.518),Vector2(-.027,.518),Vector2(-.005,.506),Vector2(0,.482),Vector2(0,.462),Vector2(-.004,.452),Vector2(0,.443),Vector2(-.004,.343),Vector2(-.018,.307),Vector2(-.057,.252),Vector2(-.135,.245)]
			for j in path.size()-1:
				var prev := Vector3.ZERO
				var last := Vector3.ZERO
				for k in profile.size():
					var p:Vector3=path[j]+normals[j]*profile[k].x+Vector3.UP*profile[k].y
					var q:Vector3=path[j+1]+normals[j+1]*profile[k].x+Vector3.UP*profile[k].y
					if k>0:
						quad(prev,last,q,p,STEEL if k==4 else Color("202125") if k<8 else Color("312d2b"),3 if k==4 else 2,normals[j]+Vector3.UP*(1 if k<=2 else -1 if k>=9 else 0))
					prev=p
					last=q
			var face := out*l
			box(face+Vector3(0,.592,0)-out*.04,Vector3(1.578,.365,.08),BLACK)
			box(face+Vector3(0,.411,0)+out*.081,Vector3(.454,.134,.018),Color("202329"))
			box(face+n*.618+Vector3.UP*.391+out*.081,Vector3(.173,.053,.012),Color("ab4b17"),4)
			box(face+n*.632+Vector3.UP*.656+out*.014,Vector3(.31,.192,.039),Color("121318"))
			box(face+n*.669+Vector3.UP*.658+out*.036,Vector3(.209,.157,.016),STEEL,3)
			for j in 25:
				var x := .569+j*.0082
				for m in 6:
					var y := .589+m*.023
					var shade := .42+.44*absf(cos(m*.78))+.09*cos(j*2.4)
					var center := face+n*x+Vector3.UP*y+out*.048
					var dx := n*.00415
					var dy := Vector3.UP*.0115
					quad(center-dx-dy,center+dx-dy,center+dx+dy,center-dx+dy,Color(shade,shade,shade*.98) if end<0 else RED,4,out)
			box(face+n*.519+Vector3.UP*.656+out*.04,Vector3(.061,.143,.02),Color("d59a28"),4)
			for j in 4:
				box(face+n*.238+Vector3.UP*(.564+j*.056)+out*.018,Vector3(.476,.025,.029),Color("36373b"))
			for j in 3:
				box(face+n*.236+Vector3.UP*(.271+j*.019)+out*.062,Vector3(.472,.01,.012),BLACK)
	rod(Vector3(.33,1.412,.596),Vector3(.33,1.774,.786),.005,BLACK,2)
