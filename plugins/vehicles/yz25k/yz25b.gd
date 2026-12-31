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

func build_leaf(side: int, end: int, level: int) -> void:
	var x := side*1.522
	var z := end*12.15
	box(GREEN,x,1.3145,z,.074,1.481,.889)
	glazed_panel(Vector3(x,2.6745,z),Vector3.RIGHT*side,
			Vector2(.889,1.239),Vector2(.484,.951),.075,.074,.008,GREEN,level)
	if level<2:
		box(ALLOY,side*1.566,1.815,end*11.888,.016,.146,.051)
		var h := Vector3(side*1.567,1.859,end*11.879)
		grab(h,h+Vector3.BACK*end*.164,Vector3.RIGHT*side,.038,.011,.023,level)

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
	box(GREEN,x,3.452,0,.09,.316,25.5)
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
