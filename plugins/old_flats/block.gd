extends RefCounted

# One indexed surface per type. UV2 carries finish and apartment number.
enum { WALL, METAL, GLASS, STAIR, FAN, LAMP }
const RUST = "60483a"
const TRIM = "c5baa3"
const CEMENT = "999282"
var st := SurfaceTool.new()
var cube := BoxMesh.new().get_mesh_arrays()
var width_scale := 1.0
var side := 1
var room := 0

func box(x:float,y:float,z:float,w:float,h:float,d:float,tint:String,kind:int=WALL, pitch:float=0.0, shell:bool=false) -> void:
	var scale := Vector3(w,h,d)
	var center := Vector3(x,y,z)
	var slope := Basis(Vector3.RIGHT,pitch)
	var turn := Basis(Vector3.UP, PI if side < 0 else 0.0)
	var color := Color(tint).srgb_to_linear()
	for i in cube[Mesh.ARRAY_INDEX]:
		var normal:Vector3 = cube[Mesh.ARRAY_NORMAL][i]
		# Packed BoxMesh normals have small residuals on perpendicular axes.
		if shell and absf(normal.z) > 0.5:
			continue # Front and back are emitted per bay with their actual sill.
		st.set_color(color)
		st.set_normal(turn * slope * cube[Mesh.ARRAY_NORMAL][i])
		var local:Vector3 = cube[Mesh.ARRAY_VERTEX][i]
		st.set_uv(Vector2(local.x+0.5,local.y+0.5))
		st.set_uv2(Vector2(-h if shell and absf(normal.x) > 0.5 else kind,room))
		var point:Vector3 = turn * (center + slope * (scale * cube[Mesh.ARRAY_VERTEX][i]))
		point.x *= width_scale
		st.add_vertex(point)

# Negative UV2.x marks the main wall and carries its roof height.
# UV stores horizontal offset and distance below this bay's sill underside.
func wall_bay(x:float, y:float, height:float, paint:String, sill_y:float, sill_width:float) -> void:
	var color := Color(paint).srgb_to_linear()
	for i in cube[Mesh.ARRAY_INDEX]:
		if cube[Mesh.ARRAY_NORMAL][i].z < 0.5:
			continue
		var local:Vector3 = cube[Mesh.ARRAY_VERTEX][i]
		var dx := local.x*3.6
		var py := y+3.0 if local.y>0 else (0.0 if y<1.0 else y)
		st.set_color(color)
		st.set_normal(Vector3(0,0,side))
		st.set_uv(Vector2(dx,sill_y-py))
		st.set_uv2(Vector2(-height,sill_width*0.5))
		st.add_vertex(Vector3(side*(x+dx)*width_scale,py,side*4.0))

func make(spec:Dictionary, variant:int, seed_value:int, mat:Material) -> ArrayMesh:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + String(spec.id).hash() + variant
	var paint:String = spec.color
	var floors := clampi(spec.floors[variant % spec.floors.size()],2,24)
	var half := clampi(int(spec.bays) >> 1,1,3)
	var span := (2*half+1)*3.6
	width_scale = minf(1.0,20.0/span)
	var height := 3.0 * floors + 0.4
	box(0,height/2,0,span,height,8,paint,WALL,0.0,true)
	box(0,-0.15,0,span+0.1,1.6,8.1,"77756b")
	box(0,height,0,span+0.6,0.22,8.8,CEMENT)
	if spec.roof in ["tile","sheet"]:
		var pitch := 0.36 if spec.roof=="tile" else 0.09
		var roof_color := "975b43" if spec.roof=="tile" else "51463e"
		for sign_z in [-1,1]:
			box(0,height+0.16+2.32*tan(pitch),sign_z*2.3,span+1,0.14,4.66/cos(pitch),roof_color,METAL,sign_z*pitch)
			for k in 20:
				box(0,height+0.1+(k+0.5)*0.2*tan(pitch),sign_z*(1.95-k*0.1),span,0.21*tan(pitch),4.1-k*0.2,paint)
		box(0,height+0.24+4.6*tan(pitch),0,span+1,0.18,0.22,roof_color)
	else:
		box(0,height+0.29,0,span+0.15,0.42,8.15,paint)
		box(0,height+0.53,0,span+0.28,0.1,8.3,"874e3c" if spec.id=="ochre" else CEMENT)
		var crown:bool = spec.roof=="crown"
		box(0,height+1.4,0,7 if crown else 3.3,2,4,paint)
		box(0,height+2.45,0,7.5 if crown else 3.7,0.17,4.4,CEMENT)
		if crown:
			box(0,height+1.8,0,7.1,0.57,4.1,"436975",METAL)
			box(0,height+2.95,0,6,0.9,3.4,paint)
	for face in [1,-1]:
		side = face
		for x in [-span/2+0.11,span/2-0.11]:
			box(x,height/2,4.15,0.11,height,0.11,"827669",METAL)
		if spec.get("ribs",false):
			for j in range(-half,half+2):
				box(j*3.6-1.8,height/2,4.19,0.46,height,0.46,"ede6d7")
		for f in floors:
			var y := 3.0*f + 0.4
			if side==1:
				box(0,y+2.89,0,span+0.04,0.045,8.04,CEMENT)
			for col in range(-half,half+1):
				room += 1
				var x := col*3.6
				if col==0 and f==0:
					wall_bay(x,y,height,paint,0.0,0.0)
					box(0,1.45,4.09,1.95,2.5,0.18,"36443e",METAL)
					box(0,2.99,4.8,3.25,0.18,1.7,CEMENT)
					box(0,2.82,4.39,0.65,0.12,0.22,TRIM,LAMP)
					box(0,0.31,4.48,2.8,0.22,1,CEMENT)
					continue
				var balcony:bool = absi(col) in spec.rows
				var open:bool = balcony and (spec.balcony=="open" or (spec.balcony=="mixed" and rng.randf()<0.36))
				var extension := 0.67 if spec.get("stagger",false) and (col+f/2)%2==0 else 1.03
				var z := 4.0+extension if balcony and not open else 4.07
				var w := 3.22 if balcony else (1.2 if col==0 else 2.25)
				if open:
					box(x,y+0.09,4.68,3.53,0.18,1.4,CEMENT)
					box(x,y+0.49,5.32,3.52,0.7,0.13,paint)
					box(x,y+1.12,5.32,3.53,0.06,0.06,RUST,METAL)
					for k in 9:
						box(x-1.72+k*0.43,y+0.97,5.32,0.035,0.32,0.04,RUST,METAL)
					for edge in [-1,1]:
						box(x+edge*1.72,y+0.62,4.65,0.08,1.03,1.35,paint)
				elif balcony:
					box(x,y+0.53,4+extension/2,3.39,1.06,extension+0.08,paint)
					box(x,y+2.82,4+extension/2,3.39,0.36,extension+0.08,paint)
					for s in [-1,1]:
						box(x+s*1.63,y+1.9,4+extension/2,0.12,1.8,extension+0.05,paint)
				elif spec.get("columns",false):
					box(x-1.68,y+1.5,4.12,0.32,3,0.28,"c98473")
				box(x,y+1.81,z,w,1.62,0.16,"40504e",STAIR if col==0 else GLASS)
				for k in (5 if col!=0 else 3):
					box(x+w*(k/(4.0 if col!=0 else 2.0)-0.5),y+1.81,z+0.1,0.048,1.66,0.065,TRIM,METAL)
				for dy in [1.0,2.23,2.62]:
					box(x,y+dy,z+0.1,w+0.05,0.052,0.08,TRIM,METAL)
				var sill_width := 3.59 if spec.get("columns",false) else w+0.17
				var sill_y := y+0.94
				box(x,sill_y,z+0.06,sill_width,0.12,0.48,CEMENT)
				wall_bay(x,y,height,paint,sill_y-0.06,0.0 if balcony else sill_width)
				var barred:bool = rng.randf()<spec.cage
				if not open and (balcony or barred):
					box(x,y+2.71,z-0.31 if balcony else z+0.16,w+0.21,0.09,1.62 if balcony else 0.74,RUST,METAL)
					if barred:
						for k in 15:
							box(x+w*(k/14.0-0.5),y+1.81,z+0.29,0.022,1.74,0.023,RUST,METAL)
						for dy in [1.1,1.63,2.53]:
							box(x,y+dy,z+0.29,w,0.03,0.035,RUST,METAL)
				if col!=0 and rng.randf()<spec.ac:
					box(x+0.65,y+0.54,z+0.19,0.82,0.54,0.36,"d8ccb3",METAL)
					box(x+0.55,y+0.54,z+0.38,0.47,0.47,0.02,"d8ccb3",FAN)
	st.index()
	st.set_material(mat)
	return st.commit()
