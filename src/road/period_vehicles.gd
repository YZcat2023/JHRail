extends RefCounted
## Metres, front -Z. Each material is one indexed surface, including accessories.
const IDS = ["square_sedan","short_nose_van","cabover_van","silver_sedan","wedge_hatch","mini_hatch","gn125","basket_cycle","longnose_truck","cabover_truck","farm_trike","walking_tractor"]
# length, width, height, belt, windshield foot, roof start/end, rear glass foot, axles, radius
const PROFILES = [
	[4.55,1.71,1.42,.88,-.98,-.38,.78,1.57,1.36,.305],
	[4.86,1.96,2.06,1.31,-1.78,-1.04,2.17,2.345,1.48,.352],
	[4.79,1.70,1.98,1.13,-2.22,-1.65,2.12,2.30,1.32,.335],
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
var wheels := {}
var body := {}
var wheel_radius := 0.0
var flat_face := false

func begin_wheel(center:Vector3,r:float):
	wheel_radius=r
	body=surfaces
	surfaces={}
	if wheels.has(center):
		surfaces=wheels[center]
	else:
		wheels[center]=surfaces

func end_wheel():
	surfaces=body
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
	surfaces={}
	wheels={}
	wheel_radius=0.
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
	var root := Node3D.new()
	root.name = IDS[i]
	root.set_meta("vehicle_length",PROFILES[i][0])
	root.set_meta("vehicle_width",PROFILES[i][1])
	var visual := MeshInstance3D.new()
	visual.mesh = commit_mesh(i,surfaces)
	root.add_child(visual)
	var front:=0.
	var rear:=0.
	for center in wheels:
		var hub:=Node3D.new()
		hub.name=("Front" if center.z<0 else "Rear")+str(root.get_child_count())
		hub.position=center
		var tire:=MeshInstance3D.new()
		tire.mesh=commit_mesh(i,wheels[center])
		tire.position=-center
		hub.add_child(tire)
		root.add_child(hub)
		front=minf(front,center.z)
		rear=maxf(rear,center.z)
	if front<0 and rear>0:
		root.set_meta("wheelbase",rear-front)
		root.set_meta("wheel_radius",wheel_radius)
	return root

func commit_mesh(i:int,parts:Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for k in parts:
		var st:SurfaceTool = parts[k]
		var mat := StandardMaterial3D.new()
		mat.resource_name = ["Enamel","TintedGlass","Rubber","Chrome","Lens","PressedGlass","Reflector"][k]
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = [.26+age*.29,.076+age*.048,.83,.2+age*.21,.18,.085,.14][k]
		mat.metallic = [.23,0.,0.,.82,.12,0.,.94][k]
		mat.metallic_specular = [.45,.78,.25,.55,.62,.85,.78][k]
		mat.clearcoat_enabled = k==0
		if k in [4,5,6]:
			mat.set_meta(PropMeshFactory.RAIN_BEADS_META, false)
		mat.clearcoat = .44-age*.35
		if k==5:
			mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color=Color(1,1,1,.33)
		if k==1 and (i<6 or i in [8,9,10]):
			mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color=Color(1,1,1,.84 if i==1 else .39)
			mat.cull_mode=BaseMaterial3D.CULL_DISABLED
			mat.metallic_specular=.96
		if k==0 and i<6:
			var enamel := ShaderMaterial.new()
			enamel.shader = preload("res://src/road/period_enamel.gdshader")
			enamel.set_meta(PropMeshFactory.RAIN_BEADS_META, true)
			enamel.set_shader_parameter("wear",age)
			enamel.set_shader_parameter("axle",PROFILES[i][8])
			enamel.set_shader_parameter("radius",PROFILES[i][9])
			st.set_material(enamel)
		else:
			st.set_material(mat)
		if k not in [1,4,5,6]:
			st.generate_normals()
		st.index()
		st.commit(mesh)
	return mesh

func quad(a:Vector3,b:Vector3,c:Vector3,d:Vector3,col:Color,k:int,hint:Vector3):
	if not surfaces.has(k):
		var s := SurfaceTool.new()
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
		surfaces[k] = s
	var st:SurfaceTool = surfaces[k]
	var n := (b-a).cross(c-a).normalized()
	var reverse := n.dot(hint)>0
	# Weld curved strips, keep orthogonal faces and end caps independent.
	st.set_smooth_group(-1 if flat_face else 0)
	st.set_normal(n if reverse else -n)
	for v in ([a,c,b,a,d,c] if reverse else [a,b,c,a,c,d]):
		st.set_color(col)
		st.add_vertex(v)

func box(p:Vector3,size:Vector3,col:Color,k:=2):
	flat_face=true
	for j in 3:
		var u := Basis.IDENTITY[(j+1)%3]*size[(j+1)%3]*.5
		var v := Basis.IDENTITY[(j+2)%3]*size[(j+2)%3]*.5
		for side in [-1.,1.]:
			var n:Vector3 = Basis.IDENTITY[j]*side
			var t := p+n*size[j]*.5
			quad(t-u-v,t+u-v,t+u+v,t-u+v,col,k,n)

	flat_face=false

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
			flat_face=true
			quad(a,a+x*r,a+y*r,a,col,k,-axis)
			quad(b,b+x*t,b+y*t,b,col,k,axis)
			flat_face=false

func car(i:int,p:Array):
	var l:float=p[0]*.5-.08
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
	for j in range(1,10):
		zlist.append(-l+.095*j/10)
		zlist.append(l-.095*j/10)
	zlist.sort()
	var prev := []
	for z in zlist:
		var dist := absf(absf(z)-axle)
		var arch := r+sqrt(maxf(0,(r+.04)**2-dist**2)) if dist<=r+.04001 else .18
		var nose := clampf((p[4]-z)/(l+p[4]),0,1)
		var top := belt-nose*(.391 if i==1 else .14 if i in [3,5] else .09)
		var t := clampf((absf(z)-l+.095)/.095,0,1)
		var x := w-.065*(1.-sqrt(1.-t*t))
		top-=.026*t*t*t
		if absf(z)>axle+r+.08 or (i==1 and absf(z)>1.9):
			arch=maxf(arch,.421 if i==1 else .314)
		var flare := .023*smoothstep(.185,.33,arch)
		var row := [Vector3(x-.045+flare,arch,z),Vector3(x+flare,arch+.038,z)]
		row.append(Vector3(x+.006,lerpf(arch+.038,top-.067,.58),z))
		for m in 9:
			var a := PI*m/16
			row.append(Vector3(x-.061+.061*cos(a),top-.067+.067*sin(a),z))
		for m in range(1,13):
			var u := m/12.
			row.append(Vector3((x-.061)*(1-u),top+.027*(2*u-u*u),z))
		if prev.size() and z-prev[0].z>.00001:
			for s in [-1.,1.]:
				var m := Vector3(s,1,1)
				for j in row.size()-1:
					# The shoulder ends at vertex 11. Only the bonnet and boot
					# should span the full width at the window sill.
					if j>=11 and prev[0].z>=p[4]-.0001 and z<=p[7]+.0001:
						continue
					var color := paint.lerp(MUD,age*rand.randf_range(.32,.68)) if j==0 else paint
					if i==0 and j==1:
						color=paint.lerp(MUD,age*.14)
					quad(prev[j]*m,row[j]*m,row[j+1]*m,prev[j+1]*m,color,0,Vector3(s,1 if j>=2 else 0,0))
				quad(prev[0]*m,row[0]*m,row[0]*m-Vector3(s*.19,0,0),prev[0]*m-Vector3(s*.19,0,0),dark,2,Vector3.DOWN)
		prev=row
	box(Vector3(0,.36,0),Vector3(w*2-.37,.35,l*2-.35),dark)
	for s in [-1.,1.]:
		for z in [-axle,axle]:
			var c := Vector3(0,r,z)
			var n := Vector3(s,0,0)
			begin_wheel(c+n*(w-.11),r)
			tire_shell(c+n*(w-.11),r,.205,.659)
			rod(c+n*(w-.016),c+n*(w-.002),r*.68,STEEL.lerp(MUD,age*(.7 if van else .32)),3,24)
			rod(c+n*w,c+n*(w+.014),r*.26,dark if van else STEEL,3,16)
			var holes:int=[7,10,12,8,16,6][i]
			for j in holes:
				var a := TAU*j/holes
				var t := c+n*w+Vector3(0,sin(a),cos(a))*r*.48
				rod(t-n*.004,t+n*.003,r*(.08 if holes>9 else .125),dark,2,12)
			end_wheel()
		if i==1:
			continue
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
	var front:float=p[4]
	var rear:float=p[7]
	var cabin_mid:=(front+rear)*.5
	var cabin_depth:=rear-front
	var trim:=Color("333537")
	var inside:=w-.073
	box(Vector3(0,.532,cabin_mid),Vector3(inside*2,.042,cabin_depth),trim)
	for side in [-1.,1.]:
		box(Vector3(side*inside,(belt+.519)*.5,cabin_mid),Vector3(.033,belt-.519,cabin_depth),trim)
		for seat_z in ([.164,.936] if i==0 else [p[5]+.43,.5,1.53] if van else [p[5]+.43,.911]):
			box(Vector3(side*inside*.5,belt-.25,seat_z-.144),Vector3(inside*.57,.123,.414),Color("525457"))
	for end_z in [front,rear]:
		box(Vector3(0,(belt+.519)*.5,end_z),Vector3(inside*2,belt-.519,.024),trim)
	if i==1:
		short_van(p,w,l,belt)
	elif i!=0:
		cabin(p,w,h,belt,van,i)
		fascia(i,w,l,axle+r+.07,belt)
	if i==0:
		detail_sedan(w,l,r,axle)


func roof_panel(a:Vector3,b:Vector3,c:Vector3,d:Vector3,col:Color,k:int,up:Vector3):
	quad(a,b,c,d,col,k,up)
	var inset:=Vector3.DOWN*.017
	quad(a+inset,d+inset,c+inset,b+inset,Color("77746b"),2,-up)

func roof_point(u:float,v:float,p:Array,x:float,h:float) -> Vector3:
	var roundness := .055 if h<1.6 else .026
	return Vector3(x*u,h-.031*u*u-.034*pow(u,8)-roundness*v*v,
		lerpf(p[5],p[6],(v+1.)*.5)-v*.041*u*u)

func cabin(p:Array,w:float,h:float,belt:float,van:bool,i:int):
	var x:=w-.065
	var upper:=x-(.067 if van else .132)
	var cloth:=Color("535557")
	var driver_z:float=lerpf(p[4],p[7],.53) if i==8 else p[5]+.43
	box(Vector3(0,belt,p[4]+.172),Vector3(2*x,.123,.337),BLACK)
	for side in [-1.,1.]:
		var n:=Vector3(side,0,0)
		var a:=Vector3(side*x,belt,p[4])
		var b:=roof_point(side,-1,p,upper,h)
		var c:=roof_point(side,1,p,upper,h)
		var d:=Vector3(side*x,belt,p[7])
		quad(a,b,c,d,Color("394f56"),1,n)
		rod(a,b,.039,paint,0,16)
		rod(c,d,.062,paint,0,16)
		rod(a,d,.022,BLACK,2)
		for j in 12:
			var v:=j/6.-1.
			rod(roof_point(side,v,p,upper,h),roof_point(side,v+1./6,p,upper,h),.021,paint,0)
		for j in 10:
			var u:float=side*j*.1
			var t:float=side*(j+1)*.1
			for m in 12:
				var v:=m/6.-1.
				roof_panel(roof_point(u,v,p,upper,h),roof_point(t,v,p,upper,h),
					roof_point(t,v+1./6,p,upper,h),roof_point(u,v+1./6,p,upper,h),paint,0,Vector3.UP)
			for end in [-1.,1.]:
				var low:=a if end<0 else d
				var f:=Vector3(x*u,belt+.027*(1-u*u),low.z)
				var g:=Vector3(x*t,belt+.027*(1-t*t),low.z)
				var r:=roof_point(u,end,p,upper,h)
				var q:=roof_point(t,end,p,upper,h)
				quad(f,g,q,r,Color("58747b"),1,Vector3(0,0,end))
				rod(r,q,.021,paint,0)
				rod(f,g,.018,BLACK,2)
				rod(r.lerp(f,.05),q.lerp(g,.05),.014,BLACK,2)
		rod(Vector3(.08*side,belt+.058,a.z),Vector3(x*.89*side,belt+.021,a.z),.011,BLACK,2)
		var posts:=[] if i==8 else [-.37,.51,1.27] if van else [.04,.91] if i!=3 else [.04]
		for z in posts:
			var wide:bool=van and z!=.51
			rod(Vector3(side*x,belt,z),Vector3(side*upper,h-.067,minf(z+.04,c.z)),.065 if wide else .027,paint if wide else BLACK,0 if wide else 2,12)
		for z in ([driver_z] if i==8 else [driver_z,.5,1.53] if van else [driver_z,.911]):
			var seat:=n*x*.5+Vector3(0,belt-.036,z)
			box(seat,Vector3(x*.56,.33,.154),cloth)
			var top:=seat+Vector3.UP*(.362 if van else .256)
			rod(top-Vector3.RIGHT*.13,top+Vector3.RIGHT*.13,.092,cloth,2,16)
			rod(seat,top,.031,STEEL)
	var center:=Vector3(-x*.5,belt+.077,driver_z-.455)
	for j in 24:
		var a:=TAU*j/24
		var b:=TAU*(j+1)/24
		rod(center+Vector3(cos(a),sin(a),sin(a)*.47)*.168,center+Vector3(cos(b),sin(b),sin(b)*.47)*.168,.016,BLACK,2)

func fascia(i:int,w:float,l:float,stop:float,belt:float):
	var cover:=paint if i in [3,4] else Color("6a6a68") if i==1 else BLACK
	for end in [-1.,1.]:
		var out:=Vector3(0,0,end)
		var face:=out*l
		var high:=belt-(.24 if i==1 else .14 if i in [3,5] else .09) if end<0 else belt
		var mid:=high-.133
		var lip:=mid-.105
		box(face-out*.116+Vector3.UP*(high*.5+.117),Vector3(w*2-.132,high-.282,.084),paint,0)
		var grill:float=[0,.294,.324,.304,.286,.265][i]
		for side in [-1.,1.]:
			var right:=Vector3(side,0,0)
			var prev:=[]
			for j in range(-1,12):
				var t:=clampf(j/10.,0.,1.)*PI*.5
				var n:=right*sin(t)+out*cos(t)
				var at:=right*(w-.136)+out*(l-.083)+n*.16
				if j<0:
					at=out*(l+.077)
				if j==11:
					at=right*(w+.024)+out*stop
				var row:=[]
				for f in [Vector2(-.114,lip),Vector2(-.027,lip),Vector2(0,lip-.03),Vector2(0,lip-.062),Vector2(-.008,lip-.076),Vector2(-.006,.307),Vector2(-.036,.245),Vector2(-.12,.222)]:
					row.append(at+n*f.x+Vector3.UP*f.y)
				if prev.size():
					for k in 7:
						var col:=BLACK if k==3 or k==6 else cover
						quad(prev[k],row[k],row[k+1],prev[k+1],col,0 if col==paint else 2,n+Vector3.UP*(1 if k<=1 else -1 if k>=5 else 0))
				prev=row
			var outer:=w-.067
			var span:=outer-grill
			var at:=face+right*(grill+span*.5)+Vector3.UP*mid
			if end<0:
				headlamp(at-right*span*.11+out*.023,span*.77,[0,.224,.238,.191,.174,.187][i],2 if i==2 else 1)
			else:
				box(at-right*span*.11+out*.015,Vector3(span*.76,.152,.025),RED,4)
			box(at+right*span*.39+out*.013,Vector3(span*.21,.18,.023),AMBER,4)
			box(face+right*.605+out*.078+Vector3.UP*.356,Vector3(.147,.052,.016),AMBER if i==2 else STEEL,4)
		if end<0:
			box(face+out*.009+Vector3.UP*mid,Vector3(2*grill,.139,.031),BLACK)
			for j in 3:
				box(face+out*.031+Vector3.UP*(mid-.046+.046*j),Vector3(2*grill,.013,.013),STEEL if i in [2,3,4] else Color("404044"),3)
			rod(face+out*.032+Vector3.UP*mid,face+out*.051+Vector3.UP*mid,.047,STEEL,3,16)
		box(face+out*.076+Vector3.UP*.321,Vector3(.931,.087,.017),BLACK)
		box(face+out*.093+Vector3.UP*(lip*.5+.135),Vector3(.44,.136,.018),Color("20457a"))

func two_wheels(motor:bool,ridden:bool):
	var r := .31 if motor else .34
	var span := .65 if motor else .55
	var tire := .053 if motor else .019
	for z in [-span,span]:
		var center := Vector3(0,r,z)
		begin_wheel(center,r)
		rod(center-Vector3.RIGHT*.073,center+Vector3.RIGHT*.073,.075 if motor else .03,STEEL,3,16)
		for j in 32:
			var angle := TAU*j/32
			var a := Vector3(0,cos(angle),sin(angle))
			var b := Vector3(0,cos(angle+TAU/32),sin(angle+TAU/32))
			rod(center+a*(r-tire),center+b*(r-tire),tire,TIRE,2)
			rod(center+a*(r-2*tire),center+b*(r-2*tire),.013,STEEL,3,6)
			rod(center+Vector3.RIGHT*(.043 if j%2 else -.043),center+a*(r-2*tire),.003,STEEL,3,4)
			if a.y>.39:
				var rim_parts:=surfaces
				surfaces=body
				rod(center+a*(r+.031),center+b*(r+.031),.025 if motor else .015,STEEL)
				surfaces=rim_parts
		end_wheel()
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
		rod(Vector3(0,.91,-.35),Vector3(0,.91,-.449),.106,STEEL,3,24)
		headlamp(Vector3(0,.91,-.522),.212,.212,1,true)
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
	begin_wheel(c,r)
	var dx := Vector3.RIGHT*width*.5
	tire_shell(c,r,width,.566)
	for s in [-1.,1.]:
		var face:Vector3 = c+dx*s*.37
		var n:Vector3 = Vector3.RIGHT*s
		rod(face-n*.012,face+n*.014,r*.574,hub,3,32)
		rod(face+n*.014,face+n*.053,r*.254,hub,3,24,r*.21)
		for j in 40:
			var a:=TAU*j/40
			var b:=TAU*(j+1)/40
			var u:=Vector3(0,cos(a),sin(a))
			var v:=Vector3(0,cos(b),sin(b))
			var lip:=c+n*width*.434
			quad(face+u*r*.475,face+v*r*.475,lip+v*r*.556,lip+u*r*.556,hub.lightened(.075),3,n-u)
			rod(lip+u*r*.556,lip+v*r*.556,r*.019,hub.lightened(.149),3,6)
			if j%5==0:
				var hole:=face+u*r*.40
				rod(hole+n*.013,hole+n*.016,r*.055,Color("101113"),2,12)
		rod(face+n*.053,face+n*.082,r*.216,BLACK,2,16)
		for j in 8:
			var a := TAU*j/8
			var p := face+Vector3(0,cos(a),sin(a))*r*.32
			rod(p,p+n*.042,r*.036,steel_tint(),3,12)
	if tread:
		for j in 16:
			var a := TAU*j/16
			var v := Vector3(0,cos(a),sin(a))*(r+.012)
			var u := Vector3(0,cos(a+.21),sin(a+.21))*r
			for s in [-1.,1.]:
				rod(c+v,c+dx*s+u,.023,BLACK,2,6)
	end_wheel()

func truck(i:int):
	var small := i==10
	var hood := i==8
	var l:float=PROFILES[i][0]*.5
	var w:float=PROFILES[i][1]*.5
	var r := .332 if small else .515
	var f := -l+(.396 if small else 1.33)
	var rear := l-(.69 if small else 1.68)
	var bed := .844 if small else 1.481 if hood else 1.32
	var start := -l+(1.51 if small else 3.53 if hood else 2.24)
	var cab := -l+(.59 if small else 1.816 if hood else .07)
	var h:float=PROFILES[i][2]-.14 if hood else PROFILES[i][2]
	var sill := 1.274 if small else 1.986 if hood else 1.97
	var rail := .369 if small else .663 if hood else .755
	var rack_top:=h+.128 if hood else h
	var worn := paint.lerp(MUD,age*.59)
	var gates := worn if small else paint
	var steel := STEEL.lerp(MUD,age*.66)
	box(Vector3(0,bed-.248,.03),Vector3(w*1.23,.245,l*1.83),BLACK)
	box(Vector3(0,bed-.078,(start+l)*.5),Vector3(w*2,.145,l-start),worn,0)
	box(Vector3(0,bed+rail*.5,l-.04),Vector3(w*2,rail,.08),gates,0)
	box(Vector3(0,bed+rail*.5,start),Vector3(w*2,rail,.074),gates,0)
	for j in 4:
		box(Vector3(0,bed+rail+(rack_top-bed-rail)*j/3,start),Vector3(w*2,.046,.05),paint,0)
	var face := -l+(.395 if small else .054)
	var y := .993 if small else 1.321
	var bottom := .465 if small else .986 if hood else 1.085
	box(Vector3(0,(sill+bottom)*.5,(cab+start-.11)*.5),Vector3(w*1.86,sill-bottom,start-.11-cab),paint,0)
	if hood:
		long_nose(face,cab,f,sill)
	else:
		if small:
			box(Vector3(0,(sill+bottom)*.5,(face+cab)*.5),Vector3(w*1.61,sill-bottom-.055,cab-face+.04),paint,0)
		box(Vector3(0,y,face-.01),Vector3(w*1.62,.213 if small else .42,.018),LENS if hood else BLACK,2)
		for j in 5:
			box(Vector3(0,y+(j-2)*(.032 if small else .074),face-.08),Vector3(w*.83,.016 if small else .039,.023),BLACK if hood else steel,3)
	if small:
		heavy_wheel(Vector3(0,r,f),r,.155,steel)
		box(Vector3(0,.718,f+.035),Vector3(.33,.074,.764),worn,0)
		rod(Vector3(0,r,f),Vector3(0,.767,cab),.056,BLACK,2)
	else:
		box(Vector3(0,.759,face),Vector3(w*2,.236,.178),BLACK)
		box(Vector3(0,.754,face-.103),Vector3(.38,.221,.03),RED if hood else AMBER,4)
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
			elif not hood:
				box(pos+Vector3(0,.578,0),Vector3(.442,.101,1.29),paint,0)
		box(Vector3(s*(w-.037),bed+rail*.5,(start+l)*.5),Vector3(.066,rail,l-start),gates,0)
		for j in 5:
			box(Vector3(s*w,bed+rail*(j+.5)/5,(start+l)*.5),Vector3(.051,rail*.107 if hood else rail*.072,l-start),gates,0)
		for j in 7:
			var z := lerpf(start,l-.046,j/6.)
			box(Vector3(s*(w+.025),bed+rail*.5,z),Vector3(.066,rail+.041,.082),paint if hood else worn,0)
			box(Vector3(s*(w+.045),bed,z),Vector3(.062,.053,.134),steel,3)
		box(Vector3(s*w,(rack_top+bed)*.5,start),Vector3(.069,rack_top-bed,.072),paint,0)
		box(Vector3(s*w*.72,bed-.154,l),Vector3(.246,.117,.045),RED,4)
		var mirror := Vector3(s*(w+.139),sill+.376,cab+.175)
		rod(mirror,Vector3(s*w*.89,sill,cab+.271),.017,BLACK,2)
		box(mirror,Vector3(.138,.264,.065),BLACK)
		box(Vector3(s*w*.93,sill-.19,start-.352),Vector3(.047,.045,.171),BLACK)
		if not hood:
			box(Vector3(s*w*.61,y,face-.022),Vector3(w*.34,.168 if small else .257,.005),BLACK)
			headlamp(Vector3(s*w*.61,y-.023,face-.094),w*.354,.181,1 if small else 2)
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
	box(Vector3(0,.819,-.48),Vector3(.434,.128,.604),cover,0)
	box(Vector3(0,.737,-.786),Vector3(.414,.223,.01),BLACK)
	headlamp(Vector3(0,.718,-.856),.307,.151)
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
			begin_wheel(n*(w-.11)+Vector3(0,r,z),r)
			var c := n*w+Vector3(0,r,z)
			for j in 48:
				var a := TAU*j/48
				var b := TAU*(j+1)/48
				var u := Vector3(0,sin(a),cos(a))
				var v := Vector3(0,sin(b),cos(b))
				for radius in [.207,.222,.273,.286]:
					rod(c+u*radius-n*.011,c+v*radius-n*.011,.004,STEEL if radius<.21 else Color("33302f"),3 if radius<.21 else 2,6)
				if j<24:
					var rim_parts:=surfaces
					surfaces=body
					rod(c+u*(r+.055)+n*.012,c+v*(r+.055)+n*.012,.016,paint,0)
					surfaces=rim_parts
			rod(c+n*.012,c+n*.027,.095,STEEL,3,32,.073)
			rod(c+n*.027,c+n*.03,.032,trim,3,24)
			end_wheel()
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
				roof_panel(_crown(u,v),_crown(t,v),_crown(t,v+1./6),_crown(u,v+1./6),paint,0,Vector3.UP)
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
			box(face+Vector3(0,.592,0)-out*.098,Vector3(1.616,.365,.08),BLACK)
			box(face+n*.789+Vector3.UP*.645-out*.034,Vector3(.015,.224,.092),BLACK)
			box(face+Vector3(0,.411,0)+out*.081,Vector3(.454,.134,.018),Color("202329"))
			box(face+n*.618+Vector3.UP*.391+out*.081,Vector3(.173,.053,.012),Color("ab4b17"),4)
			if end<0:
				_classic_optic(face+n*.649+Vector3.UP*.649+out*.013,.268,.196,false)
				_classic_optic(face+n*.456+Vector3.UP*.649+out*.013,.107,.202,true)
			else:
				box(face+n*.668+Vector3.UP*.656+out*.02,Vector3(.219,.158,.032),RED,4)
			if end>0:
				box(face+n*.448+Vector3.UP*.649+out*.006,Vector3(.095,.207,.016),Color("d59a28"),4)
			for j in 4:
				box(face+n*.199+Vector3.UP*(.564+j*.056)+out*.018,Vector3(.396,.025,.029),Color("36373b"))
			for j in 3:
				box(face+n*.236+Vector3.UP*(.271+j*.019)+out*.062,Vector3(.472,.01,.012),BLACK)
	rod(Vector3(.33,1.412,.596),Vector3(.33,1.774,.786),.005,BLACK,2)
# Local lamp plane: negative Z faces the road. Each reflector opens towards
# the lens; the bulb is mounted between the vertex and the mouth.
func headlamp(at:Vector3,width:float,height:float,sections:int=1,circular:=false):
	var depth:=minf(.067,height*.44)
	var pitch:=width/sections
	for cell in sections:
		var p:=at+Vector3.RIGHT*(pitch*(cell+.5)-width*.5)
		var rx:=pitch*.474
		var ry:=height*.466
		for j in 32:
			var a:=j*TAU/32
			var b:=(j+1)*TAU/32
			var u:=Vector3(cos(a),sin(a),0)
			var v:=Vector3(cos(b),sin(b),0)
			if not circular:
				u/=maxf(absf(u.x),absf(u.y))
				v/=maxf(absf(v.x),absf(v.y))
			u*=Vector3(rx,ry,1)
			v*=Vector3(rx,ry,1)
			var last:=p+Vector3.BACK*depth
			var prev:=last
			for k in range(1,7):
				var f:=k/6.
				var center:=p+Vector3.BACK*(.005+(depth-.005)*(1.-f*f))
				var r:=center+Vector3(rx*cos(a),ry*sin(a),0).lerp(u,f*f*f)*f
				var q:=center+Vector3(rx*cos(b),ry*sin(b),0).lerp(v,f*f*f)*f
				quad(last,r,q,prev,Color("e8e8df"),6,Vector3.FORWARD)
				last=r
				prev=q
			quad(last,prev,p+v*1.068,p+u*1.068,BLACK,2,Vector3.FORWARD)
			quad(p+u*1.068,p+v*1.068,p+v*1.068+Vector3.BACK*.079,p+u*1.068+Vector3.BACK*.079,BLACK,2,u+v)
			if circular:
				quad(p-Vector3.BACK*.009,p+u,p+v,p-Vector3.BACK*.009,Color("b5c7cc"),5,Vector3.FORWARD)
		rod(p+Vector3.BACK*depth,p+Vector3.BACK*depth*.59,height*.115,BLACK,2,16)
		rod(p+Vector3.BACK*depth*.6,p+Vector3.BACK*depth*.31,height*.085,LENS,4,16,height*.062)
	if circular:
		return
	# Single fluted lens across adjacent low/high beam cavities.
	for j in 48:
		var x:=width*(j/48.-.5)
		var dx:=width/48.
		var a:=at+Vector3(x,0,-.006+.022*x*x/width/width+.00055*(j%2))
		var b:=at+Vector3(x+dx,0,-.006+.022*(x+dx)*(x+dx)/width/width+.00055*((j+1)%2))
		var y:=Vector3.UP*height*.49
		quad(a-y,b-y,b+y,a+y,Color("92a6b1") if j%3 else Color("d5e1e2"),5,Vector3.FORWARD)

# Rounded rectangular pressed-glass units, with the outer edge set back.
func _classic_optic(p:Vector3,w:float,h:float,amber:bool):
	var side:=signf(p.x)
	var depth:=.062 if not amber else .044
	var silver:=Color("ebece9") if not amber else Color("ffc02b")
	var rim:=Color("adaca3") if not amber else Color("805416")
	var edge:=PackedVector3Array()
	for j in 48:
		var t:=TAU*j/48.
		var u:=signf(cos(t))*pow(absf(cos(t)),.29)
		var v:=signf(sin(t))*pow(absf(sin(t)),.29)
		edge.append(Vector3(u*w*.5-side*.006*v,v*h*.5,.009*u*side+.004*v))
	for j in 48:
		var a:=edge[j]
		var b:=edge[(j+1)%48]
		var r:=p+Vector3.BACK*depth
		var q:=r
		for k in range(1,10):
			var f:=k/9.
			var c:=p+Vector3.BACK*lerpf(depth,.003,f*f)
			var x:=c+a*f*.91
			var y:=c+b*f*.91
			var shade:=silver.darkened(.18 if k in [3,7] else .0)
			quad(r,x,y,q,shade,6,Vector3.FORWARD)
			r=x
			q=y
		quad(r,p+a,p+b,q,rim,3,Vector3.FORWARD)
		quad(p+a,p+b,p+b*1.055,p+a*1.055,BLACK,2,Vector3.FORWARD)
		quad(p+a*1.055,p+b*1.055,p+b*1.055+Vector3.BACK*.074,p+a*1.055+Vector3.BACK*.074,BLACK,2,a+b)
	# Rolled horizontal facets shield the bulb and break up the sky reflection.
	for j in range(-3,4):
		var y:=j*h*.102
		var a:=p+Vector3(-w*.395,y,.024+absf(y)*.12)
		var b:=a+Vector3.RIGHT*w*.79
		var rise:=Vector3(0,h*.064,.006 if j%2 else -.005)
		quad(a,b,b+rise,a+rise,silver if j%2 else rim,6,Vector3.FORWARD)
	var bulb:=p+Vector3(0,-.021 if amber else 0.,.019)
	rod(bulb+Vector3.BACK*.018,bulb,.018,silver,3,20,.012)
	rod(bulb,bulb+Vector3.FORWARD*.006,.012,silver,4,20,.006)
	var strips:=40 if amber else 104
	for j in strips:
		var ends:=[]
		for k in [j,j+1]:
			var u:float=2.*k/strips-1.
			var height:=h*.5*(1.-.143*pow(absf(u),12))
			var z:float=.009*u*side-.012+.004*u*u+.00051*(k%2)
			var delta:=Vector3(-side*.006,height,.004)
			var center:=p+Vector3(u*w*.5,0,z)
			ends.append(center-delta)
			ends.append(center+delta)
		var tint:=Color("ffac09") if amber else Color("c7d4da")
		quad(ends[0],ends[2],ends[3],ends[1],tint.darkened(.31 if j%2 else .0),5,Vector3.FORWARD)

# The van has stamped window surrounds, with a separate sliding-door aperture.
func van_side(side:float,z:float,y:float,offset:=0.) -> Vector3:
	return Vector3(side*(.977-.124*(y-1.31)+offset),y,z)

func van_pane(side:float,left:float,right:float,driver:bool):
	var normal:=Vector3(side,0,0)
	var mid:=(left+right)*.5
	var center:=van_side(side,mid,1.634,.007)
	var prev:=[]
	for j in 41:
		var a:=TAU*j/40.
		var u:=signf(cos(a))*pow(absf(cos(a)),.256)
		var v:=signf(sin(a))*pow(absf(sin(a)),.256)
		var y:=1.635+.309*v
		var z:=mid+(right-left)*u*.5
		if driver:
			z+=.348*(v+1.)*(1.-u)*.5
		var f:=maxf(absf(cos(a)),absf(sin(a)))
		var ty:=1.647+.352*sin(a)/f
		var tz:=mid+((right-left)*.5+(.055 if driver else .094))*cos(a)/f
		if driver:
			tz+=.365*(1.+sin(a)/f)*(1.-cos(a)/f)*.5
		var edge:=van_side(side,z,y,.009)
		var outer:=van_side(side,tz,ty)
		var row:=[center.lerp(edge,.918),edge,outer]
		if prev.size():
			quad(center,prev[0],row[0],center,Color("223238"),1,normal)
			quad(prev[0],row[0],row[1],prev[1],BLACK,2,normal)
			quad(prev[1],row[1],row[2],prev[2],paint,0,normal)
		prev=row

func short_van(p:Array,w:float,l:float,belt:float):
	var grey:=Color("717174")
	var dark:=Color("29292b")
	var front:=Vector3.FORWARD*l
	var top:=2.06
	for side in [-1.,1.]:
		var n:=Vector3(side,0,0)
		van_pane(side,-1.725,-.235,true)
		van_pane(side,-.074,1.013,false)
		van_pane(side,1.203,2.182,false)
		quad(van_side(side,2.276,1.295),van_side(side,2.276,1.999),van_side(side,2.35,1.999),van_side(side,2.35,1.295),paint,0,n)
		for j in 14:
			var u:float=side*j/14.
			var v:float=side*(j+1)/14.
			var a:=Vector3(.977*u,belt+.027*(1-u*u),-1.78)
			var b:=Vector3(.977*v,belt+.027*(1-v*v),-1.78)
			var c:=Vector3(.892*v,top-.061*pow(v,4),-1.05)
			var d:=Vector3(.892*u,top-.061*pow(u,4),-1.05)
			quad(a,b,c,d,Color("566c72"),1,Vector3.FORWARD)
			rod(a,b,.021,dark,2)
			rod(c,d,.025,paint,0)
			roof_panel(c,d,d+Vector3.BACK*3.40,c+Vector3.BACK*3.40,paint,0,Vector3.UP)
			quad(d+Vector3.BACK*3.40,c+Vector3.BACK*3.40,Vector3(.977*v,belt,2.35),Vector3(.977*u,belt,2.35),Color("344249"),1,Vector3.BACK)
		rod(van_side(side,-1.78,belt),van_side(side,-1.05,1.999),.044,paint,0,16)
		rod(van_side(side,-1.05,1.999),van_side(side,2.35,1.999),.031,paint,0,16)
		rod(van_side(side,2.35,belt),van_side(side,2.35,1.999),.044,paint,0,16)
		for z in [-.928,.462]:
			rod(van_side(side,z,1.342,.009),van_side(side,z,1.929,.009),.012,dark,2)
		for z in [-1.53,-.18,1.10]:
			var low:=.767 if absf(z)>1. else .219
			rod(n*.988+Vector3(0,low,z),n*.988+Vector3(0,1.265,z),.005,paint.darkened(.48),2)
		box(n*.99+Vector3(0,1.192,-.276),Vector3(.031,.155,.061),dark)
		rod(n*.986+Vector3(0,.886,-1.96),n*.986+Vector3(0,.886,2.235),.012,paint.darkened(.14),0)
		box(n*.983+Vector3(0,.606,.0),Vector3(.035,.066,2.16),dark)
		rod(n*.983+Vector3(0,.744,-.131),n*1.01+Vector3(0,.744,-.131),.063,dark,2,20)
		rod(n*.98+Vector3(0,1.32,-1.53),n*1.133+Vector3(0,1.43,-1.499),.046,dark,2)
		box(n*1.133+Vector3(0,1.451,-1.49),Vector3(.159,.274,.095),dark)
		box(n*1.133+Vector3(0,1.451,-1.44),Vector3(.138,.241,.011),STEEL,3)
		rod(n*.086+Vector3(0,1.373,-1.781),n*.828+Vector3(0,1.339,-1.781),.014,BLACK,2)
		for z in [-1.48,1.48]:
			var base:=n*.986+Vector3(0,.352,z)
			for j in 28:
				var a:=PI*j/28
				var b:=PI*(j+1)/28
				rod(base+Vector3(0,sin(a),cos(a))*.415,base+Vector3(0,sin(b),cos(b))*.415,.021,paint,0)
			rod(base+n*.013,base+n*.04,.082,dark,2,20)
			for j in 6:
				var bolt:=base+Vector3(0,sin(TAU*j/6),cos(TAU*j/6))*.116
				rod(bolt,bolt+n*.024,.018,STEEL.lerp(MUD,.58),3,12)
		for z in [-.69,.39,1.52]:
			var seat:=n*.44+Vector3(0,1.141,z)
			box(seat,Vector3(.49,.48,.165),Color("494846"))
			rod(seat+Vector3(-.114,.328,0),seat+Vector3(.114,.328,0),.095,Color("424346"),2,16)
		for end in [-1.,1.]:
			var out:=Vector3(0,0,end)
			var prev:=[]
			for j in range(-1,14):
				var angle:=PI*.5*clampf(j/12.,0,1)
				var normal:=n*sin(angle)+out*cos(angle)
				var at:=n*.798+out*(l-.132)+normal*.212
				if j<0:
					at=out*(l+.08)
				if j==13:
					at=n*1.01+out*1.91
				var row:=[]
				for f in [Vector2(-.14,.565),Vector2(-.02,.565),Vector2(0,.54),Vector2(0,.385),Vector2(-.006,.31),Vector2(-.061,.263),Vector2(-.16,.256)]:
					row.append(at+normal*f.x+Vector3.UP*f.y)
				if prev.size():
					for k in 6:
						quad(prev[k],row[k],row[k+1],prev[k+1],dark if k==0 else grey,2,normal+Vector3.UP*(1 if k<2 else -1 if k>3 else 0))
				prev=row
			box(out*l+n*.585+Vector3.UP*.445+out*.081,Vector3(.205,.08,.018),dark)
		var lamp:=front+n*.589+Vector3.UP*.747
		headlamp(lamp,.458,.196)
		for j in 12:
			var a:=j*PI/24
			var b:=(j+1)*PI/24
			var origin:=front+n*.822+Vector3(0,.746,.194)
			var left:=origin+n*.161*sin(a)+Vector3.FORWARD*.202*cos(a)
			var right:=origin+n*.161*sin(b)+Vector3.FORWARD*.202*cos(b)
			var dy:=Vector3.UP*.101
			quad(left-dy,right-dy,right+dy,left+dy,Color("da6e11") if j%2 else Color("b8520e"),4,n+Vector3.FORWARD)
			rod(left+dy,right+dy,.008,dark,2)
			rod(left-dy,right-dy,.008,dark,2)
		rod(n*.982+Vector3(0,.92,-2.027),n*.998+Vector3(0,.92,-2.027),.036,AMBER,4,16)
		box(Vector3(.836*side,.984,2.351),Vector3(.145,.431,.021),RED,4)
	box(Vector3(0,.924,2.306),Vector3(1.823,.778,.087),paint,0)
	box(Vector3(0,1.289,-1.59),Vector3(1.811,.159,.358),dark)
	box(front+Vector3(0,.712,.099),Vector3(1.838,.383,.054),paint,0)
	box(front+Vector3(0,.596,.027),Vector3(1.824,.081,.059),paint,0)
	box(front+Vector3(0,.867,.027),Vector3(1.824,.041,.059),paint,0)
	box(front+Vector3(0,.721,.024),Vector3(.683,.232,.052),paint,0)
	box(front+Vector3.UP*.697,Vector3(.612,.144,.013),BLACK)
	for j in 4:
		box(front+Vector3(0,.646+.034*j,-.011),Vector3(.591,.009,.008),grey)
	rod(front+Vector3.UP*.695,front+Vector3.UP*.695+Vector3.FORWARD*.025,.046,STEEL,3,20)
	box(front+Vector3(0,.43,-.096),Vector3(.44,.139,.029),Color("253b68"))
func steel_tint() -> Color:
	return STEEL.lerp(MUD,.38+age*.32)

# Lathe a mirrored cross-section from tread centre to bead.
func tire_shell(center:Vector3,r:float,width:float,bead:float):
	var rubber:=TIRE.lerp(MUD,age*.23)
	var profile:=[Vector2(0,1),Vector2(.26,1),Vector2(.29,.982),Vector2(.34,.982),
		Vector2(.37,1),Vector2(.61,.995),Vector2(.70,.982),Vector2(.80,.954),
		Vector2(.9,.906),Vector2(.981,.833),Vector2(1,.756),Vector2(.963,.703),
		Vector2(.905,bead+.018),Vector2(.873,bead),Vector2(0,bead)]
	for sign_x in [-1.,1.]:
		var n:=Vector3(sign_x,0,0)
		for j in 48:
			var a:=TAU*j/48
			var b:=TAU*(j+1)/48
			var u:=Vector3(0,cos(a),sin(a))
			var v:=Vector3(0,cos(b),sin(b))
			var left:=center+u*r
			var right:=center+v*r
			for k in range(1,profile.size()):
				var t:Vector2=profile[k]
				var base:=center+n*t.x*width*.5
				var x:=base+u*t.y*r
				var y:=base+v*t.y*r
				quad(left,right,y,x,rubber.darkened(.5) if k==3 else rubber,2,u if k<7 else -u if k==14 else n)
				left=x
				right=y

func long_nose(face:float,cab:float,axle:float,sill:float):
	var ivory:=Color("f4f4e6")
	var inset:=Color("171b1c")
	var z0:=face+.092
	box(Vector3(0,2.109,-.485),Vector3(2.064,.268,.065),paint,0)
	box(Vector3(0,2.682,-.536),Vector3(1.977,.134,.077),paint,0)
	for s in [-1.,1.]:
		box(Vector3(s*.72,2.418,-.504),Vector3(.543,.427,.066),paint,0)
		box(Vector3(s*.801,1.36,-.507),Vector3(.681,.94,.107),paint,0)
		box(Vector3(s*.77,1.34,2.12),Vector3(.275,.288,2.029),BLACK)
		rod(Vector3(s*.773,2.745,cab+.146),Vector3(0,2.779,cab+.118),.031,paint,0,12)
	var front:=Vector3(0,1.268,face)
	box(front+Vector3.BACK*.162,Vector3(1.87,.729,.119),paint,0)
	box(front+Vector3.BACK*.04,Vector3(2.008,.419,.043),ivory)
	box(front+Vector3.BACK*.008,Vector3(.837,.268,.023),inset)
	box(front+Vector3.FORWARD*.016,Vector3(.808,.102,.023),ivory)
	# Cast grille lettering, built into the same trim surface.
	var letters:=[[7,2,2,2,6],[7,2,2,2,7],[7,4,6,4,7],[7,4,6,4,4],[2,5,7,5,5],[5,7,7,7,5],[7,4,5,5,7]]
	for i in letters.size():
		for y in 5:
			for x in 3:
				if letters[i][y] & (4>>x):
					box(front+Vector3((13-i*4-x)*.027,(2-y)*.016,-.031),Vector3(.027,.016,.008),BLACK)
	for j in 15:
		box(Vector3(.105*j-.735,1.565,face+.017),Vector3(.094,.074,.018),inset)
	for side in [-1.,1.]:
		var n:=Vector3(side,0,0)
		box(n*1.036+Vector3(0,2.30,-1.48),Vector3(.074,.592,.056),paint,0)
		box(n*1.117+Vector3(0,1.261,-1.255),Vector3(.051,.66,1.219),paint,0)
		box(n*1.15+Vector3(0,1.589,-1.284),Vector3(.054,.026,1.352),paint.darkened(.29),2)
		box(n*.762+Vector3(0,.773,1.19),Vector3(.358,.462,2.599),BLACK)
		box(n*.859+Vector3(0,1.172,1.765),Vector3(.275,.311,2.554),BLACK)
		rod(n*.164+Vector3(0,1.985,cab),n*.851+Vector3(0,2.012,cab),.014,BLACK,2)
		var previous:=[]
		for j in 21:
			var t:=j/20.
			var z:=lerpf(z0,cab+.015,t)
			var w:=1.008+.052*smoothstep(0.,1.,t)
			var y:=lerpf(1.68,sill,t)+.038*sin(t*PI)
			var row:=[Vector3(w,.939,z),Vector3(w,y-.165,z)]
			for k in range(1,11):
				var a:=k*PI/20
				row.append(Vector3(w-.165+.165*cos(a),y-.165+.165*sin(a),z))
			row.append(Vector3(.675,y+.012,z))
			row.append(Vector3(.51,y+.028,z))
			row.append(Vector3(0,y+.048,z))
			var m:=Vector3(side,1,1)
			for k in row.size()-1:
				var a:Vector3=row[k]*m
				var b:Vector3=row[k+1]*m
				if j==0:
					var anchor:=Vector3(0,.939,z0)
					flat_face=true
					quad(a,b,anchor,a,paint,0,Vector3.FORWARD)
					flat_face=false
				else:
					quad(previous[k]*m,previous[k+1]*m,b,a,paint,0,n+Vector3.UP*(1 if k>0 else 0))
			previous=row
		# Rolled fender lip over a dark wheel well.
		var last:=[]
		for j in 33:
			var a:=PI*j/32
			var z:=axle-.808*cos(a)
			var y:=.891+.576*pow(sin(a),.59)
			var row:=[Vector3(.895,y,z),Vector3(1.156,y,z),Vector3(1.199,y-.027,z),Vector3(1.22,y-.079,z),Vector3(1.22,y-.154,z),Vector3(1.194,y-.167,z),Vector3(.89,y-.167,z)]
			var m:=Vector3(side,1,1)
			if j>0:
				for k in 6:
					quad(last[k]*m,row[k]*m,row[k+1]*m,last[k+1]*m,paint if k<5 else BLACK,0 if k<5 else 2,Vector3.UP if k<2 else n if k<5 else Vector3.DOWN)
			last=row
		box(n*.725+front+Vector3.BACK*.014,Vector3(.523,.274,.011),inset)
		for t in [.598,.846]:
			headlamp(n*t+front+Vector3.FORWARD*.008,.213,.213,1,true)
		box(n*.914+Vector3(0,1.545,face+.055),Vector3(.312,.086,.151),AMBER,4)
		box(n*.794+Vector3(0,.757,face-.093),Vector3(.212,.103,.022),LENS,4)
		box(n*.749+Vector3(0,.95,face+.051),Vector3(.324,.211,.208),paint,0)
		box(n*1.032+Vector3(0,.65,axle+.725),Vector3(.36,.521,.044),MUD)
		box(n*1.058+Vector3(0,.797,cab+.644),Vector3(.268,.069,1.062),BLACK)
		rod(n*1.124+Vector3(0,1.735,cab),n*1.124+Vector3(0,1.735,-.563),.014,paint.darkened(.49),2)
		rod(n*.949+Vector3(0,1.569,-3.24),n*1.209+Vector3(0,2.019,-3.24),.012,steel_tint())
		box(n*1.209+Vector3(0,2.075,-3.24),Vector3(.106,.203,.042),BLACK)
