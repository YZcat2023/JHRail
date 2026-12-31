extends "res://plugins/vehicles/yz25k/coach.gd"

# The ZY keeps the G roof, interior, signs and running gear. The ZY uses
# the B single gangway door and hinged side lights, with G paint and no lower bars.
const DOOR_Z := 12.15
const HINGE_Z := DOOR_Z+.421
const HINGE_X := 1.493

func _init() -> void:
	super(Series.G)
	for key in leaves:
		leaves[key].position = Vector3(key.x*HINGE_X,0,key.y*HINGE_Z)

func advance_doors(delta: float) -> void:
	for side: int in [-1,1]:
		var t := move_toward(float(phase[side]),1.0 if opening[side] else 0.0,delta*1.15)
		phase[side] = t
		for end: int in [-1,1]:
			var leaf: Node3D = leaves[Vector2i(side,end)]
			leaf.rotation.y = side*end*1.558*smoothstep(0.,1.,t)

func end_door(s: int, level: int) -> void:
	_single_end_door(s,level,IVORY_G,"bcb7ac")

func build_leaf(side: int, end: int, level: int) -> void:
	var z := -end*.421
	var out := Vector3.RIGHT*side
	for band in g_bands(.98):
		var low := maxf(1.326,band[1])
		if band[2]>low:
			box(band[0],0,(low+band[2])*.5,z,.072,band[2]-low,.842)
	box(IVORY_G,0,(BELT_TOP+3.287)*.5,z,.072,3.287-BELT_TOP,.842)
	glazed_panel(Vector3(0,(BELT_TOP+BELT_LOW)*.5,z),out,Vector2(.842,BELT_TOP-BELT_LOW),
			Vector2(.654,.966),.085,.072,-.002,RED_G,level)
	for y in [1.32,3.293]:
		box(RUBBER,side*.01,y,z,.066,.012,.842)
	if level==2: return
	var lock := Vector3(side*.044,2.024,z-end*.373)
	box(IRON,lock.x,1.993,lock.z,.019,.139,.045)
	var lever := lock+out*.045
	rod(ALLOY,lock,lever,.019,10)
	rod(ALLOY,lever,lever+Vector3.BACK*end*.136,.014,10)

func vestibule_door(side: int, end: int, level: int) -> void:
	var z := end*DOOR_Z
	var out := Vector3.RIGHT*side
	box(STEEL,side*1.18,1.289,z,.755,.052,.885)
	box(IRON,side*1.539,1.306,z,.077,.016,.85)
	box(IVORY_G,side*1.58,3.36,z,.11,.029,.955)
	for edge: int in [-1,1]:
		var jamb := z+end*edge*.433
		box(RUBBER,side*1.54,2.304,jamb,.026,1.98,.022)
		var cheek := z+end*edge*(.539 if edge>0 else .469)
		box("bcb7ac",side*1.13,2.305,cheek,.68,1.99,.024)
		if level<2:
			var foot := Vector3(side*1.549,1.275,z+edge*.456)
			grab(foot,foot+Vector3.UP*1.202,out,.061,.016,.036,level)
	_boarding_steps(side,z,level)
	if level<2:
		for y in [1.44,2.34,3.185]:
			var pin := Vector3(side*1.536,y,end*HINGE_Z)
			rod(IRON,pin-Vector3.UP*.052,pin+Vector3.UP*.052,.014,10)
			if level==0: box(IRON,side*1.535,y,end*(HINGE_Z+.015),.014,.068,.06)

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
	var st := surface(RED_G,"paint_break")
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
			rod(IRON,foot,foot+Vector3.RIGHT*side*.007,.008,8)

func _boarding_steps(side: int, z: float, level: int) -> void:
	for edge in [-1,1]:
		_step_cheek(side,z+edge*(STEP_HALF+CHEEK*.5),level)
	# The threshold overhangs a shadowed recess instead of a flush lower
	# door panel. The inner tread is set back, clear of the outer opening.
	var width := STEP_HALF*2.
	box(RED_G,side*1.185,1.257,z,.738,.034,.886)
	box(STEEL,side*(STEP_BACK+.012),(STEP_TOP+STEP_KNEE)*.5,z,
			.024,STEP_TOP-STEP_KNEE,width)
	box(FRAME,side*1.235,STEP_KNEE-.015,z,.244,.03,width)
	# Sloped rear wall meets the floor; no daylight behind the return.
	var a := Vector3(side*(STEP_BACK+.015),STEP_KNEE-.022,z)
	var b := Vector3(side*1.216,STEP_FLOOR-.017,z)
	var back := BoxMesh.new()
	back.size = Vector3(.028,a.distance_to(b),width)
	var slope := Basis(Vector3.BACK,atan2(b.x-a.x,a.y-b.y))
	surface(STEEL).append_from(back,0,Transform3D(slope,(a+b)*.5))
	box(RED_G,side*(1.177+STEP_TOE)*.5,STEP_FLOOR-.018,z,STEP_TOE-1.177,.036,width)
	if level<2:
		box(IRON,side*(STEP_TOE-.008),STEP_FLOOR+.003,z,.016,.012,width)
		box(LINK,side*1.349,STEP_KNEE-.006,z,.016,.012,width)
		if level==0:
			for j in 5:
				box(IRON,side*(1.268+.066*j),STEP_FLOOR+.001,z,.009,.002,width-.044)
