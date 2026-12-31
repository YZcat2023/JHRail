extends "res://plugins/vehicles/yz25k/yz25b.gd"

# RZ25Z: the step well, inward hinge and end sill share the B tooling.
# The upper body, cut roof and side glazing are separate exterior meshes.
const CREAM := "e9e5d9"
const CYAN := "438b9e"
const END_BLUE := "27667e"
const STEP_BLUE := "225565"
const AC_Z := [-11.395,11.395]
const SALOON := [-8.55,-6.65,-4.75,-2.85,-.95,.95,2.85,4.75,6.65,8.55]

func _init() -> void:
	super(Series.Z)

func door_paint() -> String:
	return CREAM

func end_paint() -> String:
	return END_BLUE

func roof_centers() -> Array:
	return AC_Z

func cut_crown(level: int) -> void:
	_ac_roof(level)

func roof_unit(s: int, level: int) -> void:
	_ac_unit(s,level)

func surface(color: String, group := "") -> SurfaceTool:
	if color in [GREEN,BLUE,"183867","244574","2b4b75"]: color = STEP_BLUE
	if color in ["1e392c","234330","386449","315740","365942","41634b"]: color = "1d4957"
	if color in ["244b36","214430","365e47"]: color = END_BLUE
	if color in [CREAM,CYAN,STEP_BLUE,END_BLUE] and group=="": group="coach_paint"
	return super.surface(color,group)

func build_leaf(side: int, end: int, level: int) -> void:
	var z := -end*.421
	box(CREAM,0,(THRESHOLD+2.069)*.5,z,.072,2.069-THRESHOLD,.842)
	glazed_panel(Vector3(0,2.7055,z),Vector3.RIGHT*side,Vector2(.842,1.273),
		Vector2(.63,1.066),.096,.072,-.047,CREAM,level)
	for edge in [-1,1]:
		box(CYAN,side*.0365,3.1215,z+edge*.368,.002,.167,.105)
	for y in [THRESHOLD-.006,3.349]: box(RUBBER,side*.01,y,z,.066,.012,.842)
	if level==2: return
	var lock := Vector3(side*.045,2.102,z-end*.371)
	box(ALLOY,lock.x,2.082,lock.z,.018,.142,.046)
	var lever := lock+Vector3.RIGHT*side*.045
	rod(ALLOY,lock,lever,.019,10)
	rod(ALLOY,lever,lever+Vector3.BACK*end*.136,.014,10)
	if level==0:
		box("c5c2b5",-side*.041,1.705,z,.011,.735,.829)
		box(IRON,side*.039,1.63,z,.007,.022,.146)

# Two breaks in the blue waist band point in the same direction: the
# ivory rule below the main windows ends UNDER the first service light,
# the broad cyan tail continues to the middle of the second one.
func _paint(side: int, end: int, color: String, lo: float, hi: float,
		bottom: float, top: float, left_shift := 0., right_shift := 0.) -> void:
	var x := side*1.5564
	roof_quad(surface(color,"paint_break"),
		Vector3(x,bottom,end*lo),Vector3(x,bottom,end*hi),
		Vector3(x,top,end*(lo+left_shift)),Vector3(x,top,end*(hi+right_shift)),
		Vector3.RIGHT*side)

func _infill(side: int, lo: float, hi: float, color: String) -> void:
	assert(hi>lo)
	box(color,side*1.51,2.635,(lo+hi)*.5,.09,1.14,hi-lo)

func _saloon_window(side: int, z: float, narrow: bool, level: int) -> void:
	var w := .654 if narrow else 1.397
	var panel := CREAM if absf(z)>10.6 else CYAN
	glazed_panel(Vector3(side*1.51,2.635,z),Vector3.RIGHT*side,
		Vector2(w+.08,1.14),Vector2(w,1.017),.107,.09,0.,panel,level)
	if narrow:
		_narrow_surround(side,z,level)
	elif level<2:
		window_trim(side,z,w,false,level,1.017,.044,2.635,.107)

# Follow the exact corner centres and subdivision of glazed_panel. The
# enamel return wraps the raised rubber reveal, not four separate bars.
const IVORY_RIM := "d4cfc0"
func _narrow_surround(side: int, z: float, level: int) -> void:
	var axis := Vector3.RIGHT*side
	var along := Vector3.UP.cross(axis)
	var origin := Vector3(0,2.635,z)
	var frame := surface(IVORY_RIM,"narrow_surround")
	var steps: int = [8,4,2][level]
	var section := [Vector2(.113,1.554),Vector2(.113,1.565),
		Vector2(.109,1.569),Vector2(.079,1.569),Vector2(.075,1.565),Vector2(.075,1.558)]
	if level>0:
		section = [section[0],Vector2(.113,1.569),Vector2(.075,1.569),section[-1]]
	var centers := PackedVector3Array()
	var radial := PackedVector3Array()
	for corner in 4:
		var pivot := origin+along*(.220 if corner in [0,3] else -.220)+Vector3.UP*(.4015 if corner<2 else -.4015)
		for k in steps+1:
			var angle := (corner+float(k)/steps)*PI*.5
			centers.append(pivot)
			radial.append(along*cos(angle)+Vector3.UP*sin(angle))
	for i in centers.size():
		var j := (i+1)%centers.size()
		var out := (radial[i]+radial[j]).normalized()
		for k in section.size()-1:
			var a: Vector2 = section[k]
			var b: Vector2 = section[k+1]
			var normal := (out*(b.y-a.y)-axis*(b.x-a.x)).normalized()
			roof_quad(frame,centers[i]+axis*a.y+radial[i]*a.x,centers[j]+axis*a.y+radial[j]*a.x,
				centers[i]+axis*b.y+radial[i]*b.x,centers[j]+axis*b.y+radial[j]*b.x,normal)
	# Meet the inside returns on both sides without a detached crossbar.
	box(IVORY_RIM,side*1.539,2.827,z,.056,.059,.594)

func build_side(side: int, level: int) -> void:
	var x := side*1.51
	box(CREAM,x,3.452,0,.09,.316,23.413)
	box("aab2b2",side*1.561,3.596,0,.028,.03,25.5)
	for band in [[CYAN,.98,1.17],[CREAM,1.17,1.838],[CYAN,1.838,1.988],
			[CREAM,1.988,2.065],[CREAM,3.205,3.294]]:
		var half: float = 10.67 if band[0]==CYAN and band[1]>1.5 else 11.7065
		box(band[0],x,(band[1]+band[2])*.5,0,.09,band[2]-band[1],2.*half)
	var last := -9.61
	for z in SALOON:
		_infill(side,last,z-.7385,CYAN)
		_saloon_window(side,z,false,level)
		last=z+.7385
	_infill(side,last,9.61,CYAN)
	for e: int in [-1,1]:
		for span in [[9.61,9.673,CYAN],[10.407,10.649,CYAN],[11.383,11.7065,CREAM]]:
			var a: float=span[0]*e
			var b: float=span[1]*e
			_infill(side,minf(a,b),maxf(a,b),span[2])
		for centre in [10.04,11.016]:
			_saloon_window(side,e*centre,true,level)
		box(CREAM,x,1.913,e*(10.67+11.7065)*.5,.09,.15,11.7065-10.67)
		_paint(side,e,CYAN,10.668,10.756,1.838,1.988,0.,.082)
		_paint(side,e,CYAN,9.93,10.838,1.988,2.065,.035,.042)
		_paint(side,e,CYAN,10.648,10.88,2.065,2.132,0.,.036)
		_paint(side,e,CYAN,10.648,10.701,2.132,3.14)
		# The sloping notch touches the first small window's upper bead.
		_paint(side,e,CREAM,10.155,10.365,3.126,3.205,.041,.041)
		_paint(side,e,CYAN,10.649,11.7065,3.142,3.205)
		_paint(side,e,CYAN,11.303,11.7065,3.038,3.142)
		_paint(side,e,CREAM,9.411,9.455,2.423,2.784)
		box(CREAM,x,3.452,e*12.672,.09,.316,.156)
		box(CREAM,x,3.58,e*DOOR_Z,.09,.06,.887)
		box(CREAM,x,2.2515,e*12.672,.09,2.085,.156)
		_paint(side,e,CYAN,12.594,12.75,3.038,3.205)
		vestibule_door(side,e,level)
