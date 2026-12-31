extends "res://plugins/vehicles/yz25k/coach.gd"

# Non-air-conditioned green coach. The reference shows thirteen large windows
# followed by two narrower lights. Keep this layout separate from the K/G/T toolings.
const GREEN := "28513c"
const STRAW := "f5e6a0"
const ROOF := "b7c1c9"
const CAP := "a2aeb7"
const BELT_Y := 2.626
# Rectified centres, in order from the near doorway of the reference.
const BAYS := [-9.51,-7.92,-6.34,-4.75,-3.17,-1.58,0.,1.58,3.17,4.75,6.34,7.92,9.51,10.62,11.34]
const VENT_Z := [-10.55,-7.54,-4.53,-1.52,1.49,4.50,7.51,10.52]

func _init() -> void:
	super(Series.B)
	for key in leaves:
		leaves[key].position = Vector3(key.x*HINGE_X,0,key.y*HINGE_Z)

func end_paint() -> String:
	return GREEN

func surface(color: String, group := "") -> SurfaceTool:
	if color in [BLUE,"183867","244574","2b4b75"]: color = GREEN
	if color in [GREEN,STRAW,ROOF,CAP] and group=="": group = "coach_paint"
	return super.surface(color,group)

# Use a continuous barrel, not a lid laid over the two AC recesses.
func cut_crown(level: int) -> void:
	var shell := surface(ROOF,"coach_paint")
	var wall := surface(GREEN,"end")
	var steps: int = [48,24,12][level]
	for j in steps:
		for k in [0,2,1,2,3,1]:
			var t: float = PI*(j+k%2)/steps
			shell.set_normal(Vector3(cos(t)/1.555,sin(t)/.725,0).normalized())
			shell.add_vertex(Vector3(1.555*cos(t),3.61+.725*sin(t),-12.75 if k<2 else 12.75))
		for e in [-1,1]:
			for q in ([-1,j,j+1] if e<0 else [-1,j+1,j]):
				var t: float = PI*q/steps
				wall.set_normal(Vector3.BACK*e)
				wall.add_vertex(Vector3(0,3.61,e*12.75) if q<0 else Vector3(1.555*cos(t),3.61+.725*sin(t),e*12.75))

func roof_unit(end: int, level: int) -> void:
	# end_details calls once per end. All cowls have an individual neck,
	# annular inlet, drip rim and shallow domed top following the roof slope.
	for z in VENT_Z:
		if signf(z)!=end: continue
		for side in [-1,1]:
			var x: float = side*.795
			var y := crown_y(x)
			var axis := Vector3(x/(1.555*1.555),(y-3.61)/(.725*.725),0).normalized()
			var base := Vector3(x,y,z)
			var seg: int = [20,12,8][level]
			rod(CAP,base-axis*.042,base+axis*.02,.188,seg)
			rod("41494e",base+axis*.02,base+axis*.083,.127,seg)
			if level==0:
				rod("838e94",base+axis*.066,base+axis*.083,.212,seg)
			var hat := surface(ROOF,"coach_paint")
			var rings: int = [4,2,1][level]
			var right := axis.cross(Vector3.BACK)
			for ring in rings:
				for j in seg:
					for k in ([0,1,2] if ring==rings-1 else [0,1,2,2,1,3]):
						var t: float = TAU*(j+k%2)/seg
						var phi: float = PI*.5*(ring+int(k/2))/rings
						var radial := right*cos(t)+Vector3.BACK*sin(t)
						hat.set_normal((radial*.072*cos(phi)+axis*.212*sin(phi)).normalized())
						hat.add_vertex(base+axis*(.083+.072*sin(phi))+radial*.212*cos(phi))
			# The underside remains visible when looking up at a vent.
			for j in seg:
				for k in [-1,1,0]:
					var t: float = TAU*(j+maxi(k,0))/seg
					var radial := right*cos(t)+Vector3.BACK*sin(t)
					hat.set_normal(-axis)
					hat.add_vertex(base+axis*.083+radial*(0. if k<0 else .212))

# YZ22 build.py LeafRA/B: recessed 842 mm hinged steel leaf, high 654 x 966
# light, lever and two inside kick-panel vents. The 25B floor is higher.
const DOOR_Z := 12.15
const HINGE_Z := DOOR_Z+.421
const HINGE_X := 1.493
const SWING := 1.558
const THRESHOLD := 1.326

func advance_doors(delta: float) -> void:
	for side: int in [-1,1]:
		var target := 1. if opening[side] else 0.
		if phase[side]==target: continue
		var t := move_toward(float(phase[side]),target,delta*1.15)
		phase[side] = t
		for end: int in [-1,1]:
			var leaf: Node3D = leaves[Vector2i(side,end)]
			leaf.rotation.y = side*end*SWING*smoothstep(0.,1.,t)

func build_leaf(side: int, end: int, level: int) -> void:
	# The leaf mesh itself uses the hinge frame; the three LODs rotate together.
	var z := -end*.421
	var out := Vector3.RIGHT*side
	box(GREEN,0,(THRESHOLD+2.105)*.5,z,.072,2.105-THRESHOLD,.842)
	# A single continuous glazed panel, including the steel above the window.
	glazed_panel(Vector3(0,2.7235,z),out,Vector2(.842,1.237),
		Vector2(.654,.966),.085,.072,-.0705,GREEN,level)
	box("c9bea4",-side*.041,1.713,z,.011,.763,.829)
	for y in [THRESHOLD-.006,3.349]:
		box(RUBBER,side*.01,y,z,.066,.012,.842)
	if level==2: return
	# Small pressed strip low on the outside of the hinged door.
	box("4c7058",side*.039,1.633,z,.007,.023,.17)
	for k in [-1,1]:
		var center: float = z+k*.192
		box("767569",-side*.051,1.55,center,.01,.23,.292)
		for j in (6 if level==0 else 3):
			var y := 1.455+j*(.037 if level==0 else .092)
			box("d6ccb1",-side*.061,y,center,.018,.014,.291)
	var lock := Vector3(side*.044,2.104,z-end*.373)
	box(IRON,lock.x,2.073,lock.z,.019,.139,.045)
	var lever := lock+out*.045
	rod(ALLOY,lock,lever,.019,10)
	rod(ALLOY,lever,lever+Vector3.BACK*end*.136,.014,10)
	if level==0:
		for k in [-1,1]:
			box(IRON,side*.046,3.283,z+k*.247,.025,.023,.019)

func vestibule_door(side: int, end: int, level: int) -> void:
	# Fixed open stairwell: no moving lower skirt, sliding track or plug-door lip.
	var z := end*DOOR_Z
	var out := Vector3.RIGHT*side
	box(STEEL,side*1.18,1.289,z,.755,.052,.885)
	box(IRON,side*1.539,1.306,z,.077,.016,.85)
	box(GREEN,side*1.514,3.453,z,.082,.194,.887)
	for edge: int in [-1,1]:
		var jamb := z+end*edge*.433
		box(RUBBER,side*1.54,2.335,jamb,.026,2.04,.022)
		# Leave the hinge-side return clear of the inward swing and lever.
		var cheek := z+end*edge*(.539 if edge>0 else .469)
		box("bcb7ac",side*1.13,2.331,cheek,.68,2.03,.024)
		if level<2:
			var foot := Vector3(side*1.549,1.275,z+edge*.456)
			grab(foot,foot+Vector3.UP*1.202,out,.061,.016,.036,level)
	_boarding_steps(side,z,level)
	if level<2:
		box(GREEN,side*1.58,3.369,z,.11,.029,.955)
		for y in [1.44,2.34,3.185]:
			var pin := Vector3(side*1.536,y,end*HINGE_Z)
			rod(IRON,pin-Vector3.UP*.052,pin+Vector3.UP*.052,.014,10)
			if level==0: box(IRON,side*1.535,y,end*(HINGE_Z+.015),.014,.068,.06)

# The step is let into the body. In transverse section the upper well is
# vertical under the door, then rolls out to a single low, green landing.
# Each pair is (distance from centre line, height above rail) in metres.
const STEP_BACK := 1.113
const STEP_TOP := 1.268
const STEP_KNEE := .917
const STEP_FLOOR := .552
const STEP_TOE := 1.615
const STEP_HALF := .421
const CHEEK := .022

func _step_cheek(side: int, z: float, level: int) -> void:
	# Closed end plate: the inboard and outboard edges both kick out.
	# Use its own non-indexed batch, never the BoxMesh index buffer.
	var st := surface(GREEN,"paint_break")
	var profile := PackedVector2Array([
		Vector2(STEP_BACK,STEP_TOP),Vector2(1.543,STEP_TOP),
		Vector2(1.543,.985),Vector2(1.468,.966),
		Vector2(1.461,STEP_KNEE),Vector2(STEP_TOE,STEP_FLOOR),
		Vector2(STEP_TOE,STEP_FLOOR-.036),Vector2(1.204,STEP_FLOOR-.036),
		Vector2(STEP_BACK,STEP_KNEE)])
	var ids := Geometry2D.triangulate_polygon(profile)
	var dz := CHEEK*.5
	for face: int in [-1,1]:
		var normal := Vector3.BACK*face
		for j in range(0,ids.size(),3):
			var tri := PackedVector3Array()
			for k in 3:
				var q := profile[ids[j+k]]
				tri.append(Vector3(side*q.x,q.y,z+face*dz))
			if (tri[2]-tri[0]).cross(tri[1]-tri[0]).dot(normal)<0: tri.reverse()
			st.set_normal(normal)
			for point in tri: st.add_vertex(point)
	for i in profile.size():
		var a := profile[i]
		var b := profile[(i+1)%profile.size()]
		var u := Vector3(side*a.x,a.y,z-dz)
		var v := Vector3(side*b.x,b.y,z-dz)
		var offset := Vector3.BACK*CHEEK
		roof_quad(st,u,v,u+offset,v+offset,Vector3(side*(a.y-b.y),b.x-a.x,0).normalized())
	if level==0:
		for y in [1.035,1.195]:
			var foot := Vector3(side*1.542,y,z)
			rod("41634b",foot,foot+Vector3.RIGHT*side*.007,.008,8)

func _boarding_steps(side: int, z: float, level: int) -> void:
	for edge in [-1,1]:
		_step_cheek(side,z+edge*(STEP_HALF+CHEEK*.5),level)
	# The threshold overhangs a shadowed recess instead of a flush lower
	# door panel. The inner tread is set back, clear of the outer opening.
	var width := STEP_HALF*2.
	box(GREEN,side*1.185,1.257,z,.738,.034,.886)
	box("1e392c",side*(STEP_BACK+.012),(STEP_TOP+STEP_KNEE)*.5,z,
			.024,STEP_TOP-STEP_KNEE,width)
	box("234330",side*1.235,STEP_KNEE-.015,z,.244,.03,width)
	# Sloped rear wall meets the floor; no daylight behind the return.
	var a := Vector3(side*(STEP_BACK+.015),STEP_KNEE-.022,z)
	var b := Vector3(side*1.216,STEP_FLOOR-.017,z)
	var back := BoxMesh.new()
	back.size = Vector3(.028,a.distance_to(b),width)
	var slope := Basis(Vector3.BACK,atan2(b.x-a.x,a.y-b.y))
	surface("1e392c").append_from(back,0,Transform3D(slope,(a+b)*.5))
	box(GREEN,side*(1.204+STEP_TOE)*.5,STEP_FLOOR-.018,z,STEP_TOE-1.204,.036,width)
	if level<2:
		box("386449",side*(STEP_TOE-.008),STEP_FLOOR+.003,z,.016,.012,width)
		box("315740",side*1.349,STEP_KNEE-.006,z,.016,.012,width)
		if level==0:
			for j in 5:
				box("365942",side*(1.268+.066*j),STEP_FLOOR+.001,z,.009,.002,width-.044)

# The end sheet drops below the side sill on each side of the drawgear.
# |x| is measured from the car centre, not outwards from the step well.
# A tangent blend joins the outer diagonal to the short inner upturn.
func _end_drop(side: int, end: int, level: int) -> void:
	var st := surface(GREEN,"paint_break")
	var outline := PackedVector2Array([Vector2(1.55,.976)])
	var a := Vector2(1.057,.844)
	var b := Vector2(.872,.7945)
	var c := Vector2(.695,.855)
	var steps: int = [10,5,2][level]
	for j in steps+1:
		var t := float(j)/steps
		outline.append(a.lerp(b,t).lerp(b.lerp(c,t),t))
	outline.append(Vector2(.612,.8834))
	var back := end*12.593
	var front := end*12.7505
	var top := .982
	for j in outline.size()-1:
		var u := outline[j]
		var v := outline[j+1]
		var p := Vector3(side*u.x,u.y,front)
		var q := Vector3(side*v.x,v.y,front)
		var r := Vector3(p.x,top,front)
		var h := Vector3(q.x,top,front)
		var dz := Vector3.BACK*(back-front)
		var normal := Vector3.BACK*end
		roof_quad(st,p,q,r,h,normal)
		roof_quad(st,p+dz,q+dz,r+dz,h+dz,-normal)
		# Smooth only the underside. The folded front edge stays sharp.
		var nu := _drop_normal(outline,j,side)
		var nv := _drop_normal(outline,j+1,side)
		var pts := [p,q,p+dz,q+dz]
		var flip := dz.cross(q-p).dot(nu+nv)<0.
		for k in ([0,2,1,1,2,3] if flip else [0,1,2,1,3,2]):
			st.set_normal(nu if k%2==0 else nv)
			st.add_vertex(pts[k])
		if j==0:
			roof_quad(st,p,r,p+dz,r+dz,Vector3.RIGHT*side)
		if j==outline.size()-2:
			roof_quad(st,q,h,q+dz,h+dz,Vector3.LEFT*side)

func _drop_normal(outline: PackedVector2Array, j: int, side: int) -> Vector3:
	var tangent := outline[mini(j+1,outline.size()-1)]-outline[maxi(j-1,0)]
	return Vector3(-side*tangent.y,tangent.x,0).normalized()

func end_door(s: int, level: int) -> void:
	for side in [-1,1]: _end_drop(side,s,level)
	# One clear light across the centreline, without the K-series centre seal.
	var out := Vector3.BACK*s
	glazed_panel(Vector3(0,2.28,s*12.756),out,Vector2(.88,1.94),
		Vector2(.568,.889),.063,.108,.314,GREEN,level)
	for y in [1.445,1.618]:
		box("365e47",0,y,s*12.823,.787,.035,.032)
	if level<2:
		for x in [-.409,.409]:
			box("214430",x,2.28,s*12.817,.032,1.902,.022)
		box(IRON,s*.332,2.055,s*12.82,.042,.127,.024)
		var a := Vector3(s*.331,2.085,s*12.829)
		rod(ALLOY,a,a+out*.04,.016,8)
		rod(ALLOY,a+out*.04,a+out*.04-Vector3.RIGHT*s*.121,.012,8)

func end_fittings(s: int, level: int) -> void:
	var out := Vector3.BACK*s
	for h in [1.304,1.918,2.365]:
		var a := Vector3(-s*1.465,h,s*12.748)
		grab(a,a+Vector3.RIGHT*s*.265,out,.071,.012,.03,level)
	for h in [1.69,2.19]:
		var pin := Vector3(s*1.393,h,s*12.747)
		rod(GREEN,pin,pin+out*.069,.036,8)
		rod(IRON,pin+out*.069,pin+out*.085,.027,8)
	for side in [-1,1]:
		box("244b36",side*1.528,2.315,s*12.763,.041,2.59,.033)

func _bay(side: int, z: float, width: float, level: int) -> void:
	var center := Vector3(side*1.51,BELT_Y,z)
	glazed_panel(center,Vector3.RIGHT*side,Vector2(width+.10,1.185),
			Vector2(width,1.105),.102,.09,0.,GREEN,level)
	if level<2:
		window_trim(side,z,width,true,level,1.105,.046,BELT_Y,.102)
	box("c2c8c9" if level<2 else CAP,side*1.524,BELT_Y+.019,z,.061,.039,width-.066)
	if level==0:
		box("555e61",side*1.543,BELT_Y-.01,z,.018,.014,width-.081)

func _pier(side: int, lo: float, hi: float) -> void:
	assert(hi>lo)
	box(GREEN,side*1.51,BELT_Y,(lo+hi)*.5,.09,1.185,hi-lo)

func build_side(side: int, level: int) -> void:
	var x := side*1.51
	# The short end strips and door leaves stay green. Both straw lines
	# terminate at the inside door jamb, not across the glazing.
	box(GREEN,x,3.452,0,.09,.316,23.413)
	for end in [-1,1]:
		box(GREEN,x,3.452,end*12.672,.09,.316,.156)
		box(GREEN,x,3.58,end*DOOR_Z,.09,.06,.887)
	box(GREEN,side*1.56,3.596,0,.026,.027,25.5)
	for band in [[GREEN,.98,1.886],[STRAW,1.886,2.0335],
			[STRAW,3.2185,3.294]]:
		box(band[0],x,(band[1]+band[2])*.5,0,.09,band[2]-band[1],23.413)
	var last := -11.7065
	for j in BAYS.size():
		var z: float = BAYS[j]
		var w := .575 if j>=13 else 1.079
		var half := (w+.10)*.5
		_pier(side,last,z-half)
		_bay(side,z,w,level)
		last = z+half
	_pier(side,last,11.7065)
	for e in [-1,1]:
		box(GREEN,x,2.137,e*12.672,.09,2.314,.156)
		vestibule_door(side,e,level)

func body(level: int) -> void:
	box(STEEL,0,1.17,0,3.03,.21,23.36)
	for e in [-1,1]:
		box(STEEL,0,1.17,e*12.193,1.65,.21,1.026)
	underframe(level)
	for side in [-1,1]:
		end_details(side,level)
		build_side(side,level)
	cut_crown(level)
	box("ded9ca",0,3.635,0,3.01,.05,25.38)
