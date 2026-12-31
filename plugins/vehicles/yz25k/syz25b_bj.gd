extends "res://plugins/vehicles/yz25k/syz25b.gd"

# Low, paired doors inboard of the bogies. Dimensions estimated from BJ photo.
const DOOR := 7.28
const HALF_LEAF := .615
var partners := {}

func _init() -> void:
	super(Series.BJ)
	for key in leaves:
		var twin := part(self,"Inner_%s_%s"%[key.x,key.y],Vector3.BACK*key.y*HALF_LEAF)
		for mi in leaves[Vector2i(-key.x,key.y)].get_children():
			var second := mi.duplicate() as MeshInstance3D
			second.rotation.y=PI
			second.position.z=key.y*(2.*DOOR-HALF_LEAF)
			second.position.x=0.
			twin.add_child(second)
		partners[key]=twin

func surface(color: String,group := "") -> SurfaceTool:
	if color in [INDIGO,BLUE]: color="e28321"
	if color in [PORCELAIN,SAGE]: color="f4e9cb"
	if color in ["e28321","f4e9cb"] and group=="": group="coach_paint"
	return super.surface(color,group)

func build_side(side: int,level: int) -> void:
	var wall = Shell.new(self,side)
	for j in 9:
		_window(wall,level,(j-4)*1.78,3.62,.655 if j in [0,8] else 1.065,j in [1,7])
	for j in 8:
		_window(wall,level,(j-3.5)*1.56,1.497,1.03,false)
	for e in [-1,1]:
		for j in 4: _window(wall,level,e*(8.60+j*1.115),2.455,.827,j==1)
		wall.notch(e*DOOR,2.*HALF_LEAF,1.011,2.93)
		box("b2aaa0",side*1.59,2.991,e*DOOR,.078,.034,1.35)
	wall.build(-12.75,12.75,1.011,SHOULDER)

func build_leaf(side: int,end: int,level: int) -> void:
	door_half(side,end,level,false)

func door_half(side: int,end: int,level: int,second: bool) -> void:
	var edge := -end if second else end
	var z := end*(DOOR-HALF_LEAF*.5)
	var door = Shell.new(self,side,true)
	door.opening(Vector2(z,2.42),Vector2(.345,.785),.086,level)
	door.build(z-HALF_LEAF*.5,z+HALF_LEAF*.5,.51,2.93)
	box(RUBBER,side*1.557,1.72,z+edge*.301,.011,2.42,.012)
	if level<2:
		var a := Vector3(side*1.556,1.632,z+edge*.224)
		grab(a,a+Vector3.UP*.327,Vector3.RIGHT*side,.062,.013,.031,level)

func advance_doors(delta: float) -> void:
	for side in [-1,1]:
		var target := 1. if opening[side] else 0.
		if phase[side]==target: continue
		var t := move_toward(float(phase[side]),target,delta/1.85)
		phase[side]=t
		for end in [-1,1]:
			var key := Vector2i(side,end)
			var x: float = side*.135*smoothstep(0.,.25,t)
			var dz: float = end*HALF_LEAF*smoothstep(.25,1.,t)
			leaves[key].position=Vector3(x,0,-dz)
			partners[key].position=Vector3(x,0,end*HALF_LEAF+dz)
