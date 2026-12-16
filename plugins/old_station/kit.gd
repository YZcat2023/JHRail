extends RefCounted

const TEXTURES = [preload("cement.png"), preload("brick.png"), preload("nameboard.png")]
const STONE = "aaa596"
const DARK = "302f2c"
const WOOD = "773d2c"
var batches := {}
var origin := Vector3.ZERO

# One surface per texture. Project in metres so masonry keeps its course height.
func box(x, y, z, w, h, d, tint = STONE, tex = 0, pitch = 0.0):
	if not batches.has(tex):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		batches[tex] = tool
	var st: SurfaceTool = batches[tex]
	var b := BoxMesh.new()
	b.size = Vector3(w,h,d)
	var a := b.get_mesh_arrays()
	var rot := Basis(Vector3.RIGHT,pitch)
	for i in a[Mesh.ARRAY_INDEX]:
		var n: Vector3 = a[Mesh.ARRAY_NORMAL][i]
		var p: Vector3 = a[Mesh.ARRAY_VERTEX][i]
		var v := origin + Vector3(x,y,z) + rot*p
		var uv := Vector2(v.z if n.x else v.x, -v.z if n.y else -v.y) / Vector2(2.08,1.16)
		if tex == 2:
			uv = Vector2(p.x/w+0.5,0.5-p.y/h)
		st.set_uv(uv)
		st.set_normal(rot*n)
		st.set_color(Color(tint))
		st.add_vertex(v)

func board():
	for x in [-1.29,1.29]:
		box(x,1.38,0,.17,2.86,.18,"fffdf6")
		box(x,.3,0,.18,.62,.19,DARK)
		for j in 6:
			box(x,1.74+j*.19,0,.18,.09,.19,DARK)
	box(0,2.22,0,2.43,1.12,.13,"ffffff",2)
	for y in [1.64,2.8]: box(0,y,0,2.48,.065,.18)

func deck():
	box(0,.28,0,6,1.16,5.98,"736c61")
	for i in 6:
		for j in 6:
			box(i-2.5,.91,j-2.5,.994,.1,.994,"afa99b" if j<5 else "898272")

func fence():
	for y in [.22,1.24]: box(0,y,0,6,.16,.2)
	for i in 20: box(i*.3-2.85,.73,0,.132,.9,.12,"898476")
	for x in [-2.87,2.87]: box(x,.63,0,.26,1.55,.28)

func opening(x, z, door):
	var h := 2.48 if door else 1.55
	var y := 2.69-h/2
	box(x,y,z,1.48,h,.09,WOOD)
	box(x,y,z+.05,1.34,h-.14,.04,"243438")
	for i in [-1,0,1]: box(x+i*.34,y,z+.085,.038,h,.05,WOOD)
	for top in [2.15,2.42]: box(x,top,z+.09,1.4,.04,.048,WOOD)
	if door:
		for side in [-1,1]:
			box(x+side*.34,.61,z+.09,.63,.81,.05,WOOD)
			box(x+side*.34,.61,z+.12,.49,.64,.02,"593526")
			box(x+side*.09,1.16,z+.13,.025,.23,.05,"c1a877")
	else: box(x,1.1,z+.06,1.64,.1,.25)

func house(small):
	var w := 3.7 if small else 15.0
	var d := 3.2 if small else 5.0
	var z := d/2
	box(0,1.66,0,w,3.32,d,"f4e4bf" if small else "ffffff",0 if small else 1)
	box(0,.14,0,w+.09,.5,d+.09,"716d61")
	box(0,.08,z+.3,w+.3,.16,.7)
	for i in (2 if small else 7):
		opening((i-.5)*1.65 if small else (i-3)*2.1,z+.04,i==0 if small else i%3==0)
	for side in [-1,1]:
		box(side*w/2,1.92,0,.08,1.58,1.55,"304143")
		for i in 9: box(side*(w/2+.06),1.92,(i-4)*.18,.05,1.61,.035,DARK)
		box(side*w/2,1.1,0,.34,.09,1.78)
		for end in [-1,1]: box(side*(w/2-.11),1.76,end*z,.24,3.12,.23,"cdc3ae")
	var span := z+.58
	for side in [-1,1]:
		box(0,3.53,side*span*.5,w+.8,.115,span*1.025,"864b38",0,side*.18)
		for i in int((w+.8)/.16):
			box(i*.16-w/2-.31,3.595,side*span*.5,.026,.035,span*1.025,"693d30",0,side*.18)
	box(0,3.53+span*.09,0,w+.86,.13,.22,WOOD)
	for i in 9:
		box(0,3.32+i*.055,0,w,.06,maxf(.1,span-i*.61),"785343")
	if small: return
	box(0,3.14,z+1.84,16,.17,3.85)
	box(0,3.21,z+3.75,16,.35,.16,"878379")
	for i in 6:
		var x := (i-2.5)*3.0
		box(x,1.51,z+2.91,.21,3.02,.24,"77746b")
		box(x,.24,z+2.91,.34,.48,.38)
		box(x,2.94,z+1.84,.2,.27,3.74)
		box(x,2.54,z+2.48,.15,.16,1.12,STONE,0,.66)
	for x in [-3.15,3.15]:
		for j in 4: box(x,.48,z+.52+j*.115,2.35,.07,.1,WOOD)
		for j in 3: box(x,.67+j*.123,z+.45,2.35,.1,.06,WOOD)
		for k in [-.88,.88]: box(x+k,.22,z+.69,.15,.46,.41,DARK)

func build(key: String) -> Mesh:
	match key:
		"hall": house(false)
		"hut": house(true)
		"deck": deck()
		"board": board()
		"fence": fence()
		"yard":
			for i in 6:
				origin = Vector3(i*6-15,0,0)
				deck()
				origin = Vector3(i*6-15,.96,-2.8)
				if i != 1 and i != 2 and i != 3: fence()
			origin = Vector3(-3,.96,-3.9)
			box(0,-.62,-.95,15.15,1.24,3.3,"756f63")
			house(false)
			origin = Vector3(9,.96,.55)
			board()
			origin = Vector3(15,.96,-.9)
			house(true)
	var mesh := ArrayMesh.new()
	for id in batches:
		var st: SurfaceTool = batches[id]
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = TEXTURES[id]
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		st.set_material(mat)
		st.index()
		st.generate_tangents()
		st.commit(mesh)
	return mesh
