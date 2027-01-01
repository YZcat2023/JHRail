extends "res://plugins/vehicles/yz25k/coach.gd"

# Non-air-conditioned green coach. The reference shows thirteen large windows
# followed by two narrower lights. Keep this layout separate from the K/G/T toolings.
const GREEN := "28513c"
const STRAW := "f5e6a0"
const ROOF := "b7c1c9"
const CAP := "a2aeb7"
const BELT_Y := SASH_Y
const PANEL_H := 1.185
const STRAW_LOW := BELT_Y-PANEL_H*.5
const STRAW_HIGH := BELT_Y+PANEL_H*.5
# Rectified centres, in order from the near doorway of the reference.
const BAYS := [-9.51,-7.92,-6.34,-4.75,-3.17,-1.58,0.,1.58,3.17,4.75,6.34,7.92,9.51,10.62,11.34]
const VENT_Z := [-10.55,-7.54,-4.53,-1.52,1.49,4.50,7.51,10.52]

func _init(kind: Series = Series.B) -> void:
	super(kind)
	for key in leaves:
		leaves[key].position = Vector3(key.x*HINGE_X,0,key.y*HINGE_Z)

func end_paint() -> String:
	return GREEN

func surface(color: String, group := "") -> SurfaceTool:
	if color in [BLUE,"183867","244574","2b4b75"]: color = GREEN
	if color in [GREEN,STRAW,ROOF,CAP] and group=="": group = "coach_paint"
	return super.surface(color,group)

# Match the 81 mm end sheet and the centre door header in end_details().
const END_INNER := 12.6695
const END_OUTER := END_INNER+.081
const HALF_WIDTH := 1.555
const SILL_KNEE := 1.075

# Use a continuous barrel, not a lid laid over the two AC recesses.
func cut_crown(level: int) -> void:
	var shell := surface(ROOF,"crown")
	var wall := surface(GREEN,"paint_break")
	var steps: int = [48,24,12][level]
	var rim := PackedVector2Array()
	for j in steps+1:
		var t := PI*j/steps
		rim.append(Vector2(HALF_WIDTH*cos(t),_section(sin(t))))
	for j in steps:
		for k in [0,2,1,2,3,1]:
			var t: float = PI*(j+k%2)/steps
			var p := rim[j+k%2]
			roof_vertex(shell,Vector3(p.x,p.y,-END_OUTER if k<2 else END_OUTER),
					Vector3(cos(t)/HALF_WIDTH,sin(t)/_rise_rate(sin(t)),0).normalized())
	# Share every edge with the barrel above and the five wall panels below.
	for x in [-SILL_KNEE,-.44,.44,SILL_KNEE]:
		rim.append(Vector2(x,eave_y))
	for e: int in [-1,1]:
		var z := e*END_OUTER
		wall.set_normal(Vector3.BACK*e)
		for i in rim.size():
			var a := rim[i]
			var b := rim[(i+1)%rim.size()]
			wall.add_vertex(Vector3(0,CEILING,z))
			for p in ([a,b] if e<0 else [b,a]):
				wall.add_vertex(Vector3(p.x,p.y,z))

func cabin(level: int) -> void:
	super.cabin(level)
	if series!=Series.B: return
	# The vestibule ceiling is above the eaves. Return the lining down to
	# the end and side walls so the roof is closed from inside as well.
	var y := (eave_y+CEILING)*.5
	for s in [-1,1]:
		box("ded9ca",0,y,s*(END_INNER+.025),2.93,CEILING-eave_y,.05)
		box("ded9ca",s*1.49,y,0,.05,CEILING-eave_y,2.*END_INNER)

# A roof-normal flange beds into the roof; the spigot, rim and crown
# above it stay vertical/horizontal in vehicle coordinates on both flanks.
const COWL_RADIUS := .212
const COWL_RISE := .088
const COWL_RIM := .112

func roof_unit(end: int, level: int) -> void:
	for z in VENT_Z:
		if signf(z)!=end: continue
		for side: int in [-1,1]:
			var x := side*.795
			var y := crown_y(x)
			var sine := sqrt(1.-x*x/(1.555*1.555))
			var slope := Vector3(x/(1.555*1.555),sine/_rise_rate(sine),0).normalized()
			var base := Vector3(x,y,z)
			var seg: int = [20,12,8][level]
			rod(CAP,base-slope*.042,base+slope*.016,.188,seg)
			var rim := base+Vector3.UP*COWL_RIM
			rod("41494e",base-Vector3.UP*.048,rim,.127,seg)
			if level<2: rod("838e94",rim-Vector3.UP*.014,rim,COWL_RADIUS,seg)
			var hat := surface(ROOF,"coach_paint")
			var rings: int = [5,3,2][level]
			for ring in rings:
				for j in seg:
					for k in ([0,1,2] if ring==rings-1 else [0,1,2,2,1,3]):
						var angle: float = TAU*(j+k%2)/seg
						var phi: float = PI*.5*(ring+int(k/2))/rings
						var radial := Vector3(cos(angle),0,sin(angle))
						hat.set_normal((radial*COWL_RISE*cos(phi)+Vector3.UP*COWL_RADIUS*sin(phi)).normalized())
						hat.add_vertex(rim+Vector3.UP*COWL_RISE*sin(phi)+radial*COWL_RADIUS*cos(phi))
			for j in seg:
				for k in [-1,1,0]:
					var angle: float = TAU*(j+maxi(k,0))/seg
					var radial := Vector3(cos(angle),0,sin(angle))
					hat.set_normal(Vector3.DOWN)
					hat.add_vertex(rim+radial*(0. if k<0 else COWL_RADIUS))

# YZ22 build.py LeafRA/B: recessed 842 mm hinged steel leaf, high 654 x 966
# light, lever and two inside kick-panel vents. The 25B floor is higher.
const DOOR_Z := 12.15
const HINGE_Z := DOOR_Z+.421
const HINGE_X := 1.493
const SWING := 1.558
const THRESHOLD := 1.326
# Keep the fixed steps and hinge pivot. Only re-register the upper leaf
# and its surround, so the opening stays flush at the platform threshold.
const LEAF_TOP := 3.262
const HEADER := LEAF_TOP+.014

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
	box(GREEN,0,(THRESHOLD+2.025)*.5,z,.072,2.025-THRESHOLD,.842)
	# A single continuous glazed panel, including the steel above the window.
	glazed_panel(Vector3(0,2.6435,z),out,Vector2(.842,1.237),
		Vector2(.654,.966),.085,.072,-.0705,GREEN,level)
	box("c9bea4",-side*.041,1.673,z,.011,.683,.829)
	for y in [THRESHOLD-.006,LEAF_TOP+.007]:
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
	var lock := Vector3(side*.044,2.024,z-end*.373)
	box(IRON,lock.x,1.993,lock.z,.019,.139,.045)
	var lever := lock+out*.045
	rod(ALLOY,lock,lever,.019,10)
	rod(ALLOY,lever,lever+Vector3.BACK*end*.136,.014,10)
	if level==0:
		for k in [-1,1]:
			box(IRON,side*.046,3.203,z+k*.247,.025,.023,.019)

func door_paint() -> String:
	return GREEN

func vestibule_door(side: int, end: int, level: int) -> void:
	# Fixed open stairwell: no moving lower skirt, sliding track or plug-door lip.
	var z := end*DOOR_Z
	var out := Vector3.RIGHT*side
	box(STEEL,side*1.18,1.289,z,.755,.052,.885)
	box(IRON,side*1.539,1.306,z,.077,.016,.85)
	box(door_paint(),side*1.514,(HEADER+eave_y)*.5,z,.082,eave_y-HEADER,.887)
	for edge: int in [-1,1]:
		var jamb := z+end*edge*.433
		box(RUBBER,side*1.54,2.295,jamb,.026,1.96,.022)
		# Leave the hinge-side return clear of the inward swing and lever.
		var cheek := z+end*edge*(.539 if edge>0 else .469)
		box("bcb7ac",side*1.13,2.291,cheek,.68,1.95,.024)
		if level<2:
			var foot := Vector3(side*1.549,1.275,z+edge*.456)
			grab(foot,foot+Vector3.UP*1.202,out,.061,.016,.036,level)
	_boarding_steps(side,z,level)
	if level<2:
		box(door_paint(),side*1.58,HEADER+.013,z,.11,.029,.955)
		for y in [1.44,2.34,3.105]:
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
const STEP_TOE := 1.566
const STEP_HALF := .421
const CHEEK := .022

func _step_cheek(side: int, z: float, level: int) -> void:
	# Closed end plate: the inboard and outboard edges both kick out.
	# Use its own non-indexed batch, never the BoxMesh index buffer.
	var st := surface(GREEN,"paint_break")
	var profile := PackedVector2Array([
		Vector2(.895,STEP_TOP),Vector2(1.351,STEP_TOP),
		Vector2(1.351,1.098),Vector2(STEP_TOE,STEP_FLOOR),
		Vector2(STEP_TOE,STEP_FLOOR-.036),Vector2(1.177,STEP_FLOOR-.036),
		Vector2(.895,.982)])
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
		for y in [1.116,1.195]:
			var foot := Vector3(side*1.35,y,z)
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
	box(GREEN,side*(1.177+STEP_TOE)*.5,STEP_FLOOR-.018,z,STEP_TOE-1.177,.036,width)
	if level<2:
		box("386449",side*(STEP_TOE-.008),STEP_FLOOR+.003,z,.016,.012,width)
		box("315740",side*1.349,STEP_KNEE-.006,z,.016,.012,width)
		if level==0:
			for j in 5:
				box("365942",side*(1.268+.066*j),STEP_FLOOR+.001,z,.009,.002,width-.044)

# The outer edge sits above the centre sill. The flat portion is shared
# with the coupler opening, rather than a curved valance below the sill.
func end_side_wall(side: int, end: int, _level: int) -> void:
	var st := surface(end_paint(),"paint_break")
	var width := HALF_WIDTH if series==Series.B else 1.55
	var profile := [Vector2(.44,.982),Vector2(SILL_KNEE,.982),Vector2(width,1.209)]
	# Subtract the rounded endpoints so the float32 seam is exact.
	var inner := Vector3.BACK*end*END_INNER
	var dz := Vector3.BACK*end*END_OUTER-inner
	for i in 2:
		var a: Vector2 = profile[i]
		var b: Vector2 = profile[i+1]
		var u := Vector3(side*a.x,a.y,inner.z)
		var v := Vector3(side*b.x,b.y,inner.z)
		var h := Vector3(u.x,eave_y,u.z)
		var k := Vector3(v.x,eave_y,v.z)
		var normal := Vector3.BACK*end
		roof_quad(st,u,v,h,k,-normal)
		roof_quad(st,u+dz,v+dz,h+dz,k+dz,normal)
		roof_quad(st,u,v,u+dz,v+dz,Vector3(side*(b.y-a.y),a.x-b.x,0).normalized())
		roof_quad(st,h,k,h+dz,k+dz,Vector3.UP)
		if i==0: roof_quad(st,u,h,u+dz,h+dz,Vector3.LEFT*side)
		if i==1: roof_quad(st,v,k,v+dz,k+dz,Vector3.RIGHT*side)

func end_door(s: int, level: int) -> void:
	_single_end_door(s,level,GREEN,"214430")
	for y in [1.445,1.618]:
		box("365e47",0,y,s*12.823,.787,.035,.032)

func end_fittings(s: int, level: int) -> void:
	var out := Vector3.BACK*s
	for h in [1.304,1.918,2.365]:
		var a := Vector3(-s*1.465,h,s*12.748)
		grab(a,a+Vector3.RIGHT*s*.265,out,.071,.012,.03,level)
	for h in [1.69,2.19]:
		var pin := Vector3(s*1.393,h,s*12.747)
		rod(GREEN,pin,pin+out*.069,.036,8)
		rod(IRON,pin+out*.069,pin+out*.085,.027,8)
	# The B end sheet now folds all the way round to the side skin.
	if series==Series.Z:
		for side in [-1,1]:
			box("244b36",side*1.528,(1.209+eave_y)*.5,s*12.763,.041,eave_y-1.209,.033)

# Silver face width, not the glass opening. Keep the original daylight
# aperture and pier pitch; the extra metal grows into the green surround.
const SASH_FACE := .065
const SASH_HEIGHT := 1.143
const MEETING_RAIL := .047

func cabin_window_height() -> float:
	return SASH_HEIGHT

func _bay(side: int, z: float, width: float, level: int) -> void:
	var center := Vector3(side*1.51,BELT_Y,z)
	var rim_width := width+.038
	glazed_panel(center,Vector3.RIGHT*side,Vector2(width+.10,PANEL_H),
			Vector2(rim_width,SASH_HEIGHT),.121,.09,0.,GREEN,level)
	# A single cross rail rather than the former doubled, offset divider.
	window_trim(side,z,rim_width,false,level,SASH_HEIGHT,SASH_FACE,BELT_Y,.121)
	box("c2c8c9",side*1.533,BELT_Y-.012,z,.067,MEETING_RAIL,rim_width-2.*SASH_FACE+.006)
	if level==0:
		box("555e61",side*1.546,BELT_Y-.041,z,.02,.011,rim_width-2.*SASH_FACE)

func _pier(side: int, lo: float, hi: float) -> void:
	assert(hi>lo)
	box(GREEN,side*1.51,BELT_Y,(lo+hi)*.5,.09,PANEL_H,hi-lo)

func build_side(side: int, level: int) -> void:
	var x := side*1.51
	# The short end strips and door leaves stay green. Both straw lines
	# terminate at the inside door jamb, not across the glazing.
	box(GREEN,side*1.56,eave_y-.014,0,.026,.027,25.5)
	for band in [[GREEN,.98,STRAW_LOW-.1475],[STRAW,STRAW_LOW-.1475,STRAW_LOW],
			[STRAW,STRAW_HIGH,STRAW_HIGH+.0755],[GREEN,STRAW_HIGH+.0755,eave_y]]:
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
		# Stop at the end sheet, not behind its outer face.
		var jamb := DOOR_Z+.4435
		box(GREEN,x,(1.209+eave_y)*.5,e*(jamb+END_INNER)*.5,.09,eave_y-1.209,END_INNER-jamb)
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
