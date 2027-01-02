extends SceneTree
# Run with --script res://tools/crh2a/bake.gd -- <scratch path>
const ART := "res://tools/crh2a/"
const DIR := "res://plugins/vehicles/crh2a/"
const PAINT := {
	"early":"ffffff","middle":"ffffff","numbers":"ffffff","lampglass":"63768c46","joint":"9ca0a6",
	"orange":"db681c","wood":"be9264","linen":"dbcfb8","monitor":"173653",
	"oxide":"723523","velvet":"ffffff","net":"ffffff","belt":"ffffff", "white":"f7f8fa", "blue":"094cb7", "seal":"181c23",
	"mask":"222832", "glass":"2a3845be", "glass_in":"71829150", "windscreen":"122a459e",
	"liner":"c6c7c9", "slots":"ffffff", "under":"1b2027", "frame":"373c41",
	"metal":"77797d", "silver":"b3b2ae", "rubber":"242424", "seam":"565c65",
	"insignia":"ffffff", "seat":"ffffff", "rest":"e4dfd8", "floor":"66656c",
	"console":"343e4b", "led":"c9efff", "headlamp":"f4f2e3", "redlamp":"ed4049"}
var paints := {}
var meshes := {}
var car:Node3D
var work:String

func paint(key:String) -> StandardMaterial3D:
	if paints.has(key): return paints[key]
	if "heads" in OS.get_cmdline_user_args() and key in ["belt","early","insignia","slots","seat","velvet","net"]:
		return load(DIR+key+".res")
	var m := StandardMaterial3D.new()
	m.resource_name = "CRH2A / "+key
	m.albedo_color = Color(PAINT[key])
	m.roughness = .56
	if key in ["belt","early","middle","numbers","insignia","slots","seat","velvet","net"]:
		var im := Image.new()
		var e := im.load(ART+key+".png") if key in ["slots","seat","velvet","net"] else im.load_svg_from_string(FileAccess.get_file_as_string(ART+key+".svg"))
		assert(e==OK)
		if key in ["insignia","numbers","slots","net"]: im.fix_alpha_edges()
		else: im.convert(Image.FORMAT_RGB8)
		im.generate_mipmaps()
		m.albedo_texture = ImageTexture.create_from_image(im)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if key in ["insignia","numbers","slots","net"]:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.alpha_scissor_threshold = .61 if key=="slots" else .45
	if key in ["belt","early","middle","white","blue"]:
		m.roughness = .29
		m.clearcoat_enabled = true
		m.clearcoat = .48
		m.clearcoat_roughness = .24
		m.set_meta("jhrail_vehicle_paint",true)
	if key in ["glass","glass_in","windscreen","lampglass"]:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = .12
		m.metallic_specular = .75
	if key in ["silver","metal"]:
		m.metallic = .72
		m.roughness = .32
	if key in ["led","monitor","headlamp","redlamp"]:
		m.emission_enabled=true
		m.emission=m.albedo_color
		m.emission_energy_multiplier=3.4 if key=="headlamp" else (2.4 if key=="redlamp" else .48)
		if key in ["headlamp","redlamp"]:
			m.emission_enabled=false
			m.albedo_color=Color("720d17" if key=="redlamp" else "adb7bf")
	if m.albedo_texture:
		var saved:=ResourceSaver.save(m,DIR+key+".res",ResourceSaver.FLAG_COMPRESS)
		assert(saved==OK)
		m=load(DIR+key+".res")
	paints[key]=m
	return m

func put(parent:Node3D,node:Node3D,label:String,xyz:=Vector3.ZERO)->Node3D:
	node.name=label
	parent.add_child(node)
	node.position=xyz
	node.owner=car
	return node

func attach(host:Node3D,label:String)->void:
	for i in 3:
		var mesh = meshes.get(str(i)+"/"+label)
		if not mesh: continue
		var mi := put(host,MeshInstance3D.new(),label.capitalize().replace(" ","")+"LOD"+str(i)) as MeshInstance3D
		if label=="Shell": mi.name="LOD"+str(i)
		mi.mesh=mesh
		mi.set_meta("lod_level",i)
		mi.visible=i==0
		if label=="Interior": mi.layers=1|(1<<13)
		if label=="Glass": mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func build(series:int,index:int)->void:
	meshes.clear()
	car=Node3D.new()
	var id:="%d%02d"%[series,index]
	car.name="CRH2A_"+id
	var head:=index in [1,8]
	var half:=12.85 if head else 12.5
	car.set_meta("cab",(-1 if index==1 else 1) if head else 0)
	car.set_meta("half",half)
	car.set_meta("unit",index)
	car.set_script(load(DIR+"lead.gd"))
	var f:=FileAccess.open(work.path_join(id+".bin"),FileAccess.READ)
	while f.get_position()<f.get_length():
		var length:=f.get_32()
		var count:=f.get_32()
		var indices:=f.get_32()
		var names:=f.get_buffer(length).get_string_from_utf8().split("/")
		var arrays:=[]
		arrays.resize(Mesh.ARRAY_MAX)
		var pos:=f.get_buffer(count*12).to_float32_array()
		var normals:=f.get_buffer(count*12).to_float32_array()
		var uv:=f.get_buffer(count*8).to_float32_array()
		var points:=PackedVector3Array()
		var ns:=PackedVector3Array()
		var tex:=PackedVector2Array()
		points.resize(count)
		ns.resize(count)
		tex.resize(count)
		for j in count:
			points[j]=Vector3(pos[j*3],pos[j*3+1],pos[j*3+2])
			ns[j]=Vector3(normals[j*3],normals[j*3+1],normals[j*3+2])
			tex[j]=Vector2(uv[j*2],uv[j*2+1])
		arrays[Mesh.ARRAY_VERTEX]=points
		arrays[Mesh.ARRAY_NORMAL]=ns
		arrays[Mesh.ARRAY_TEX_UV]=tex
		arrays[Mesh.ARRAY_INDEX]=f.get_buffer(indices*4).to_int32_array()
		var label:=names[1]
		if label=="Shell" and names[2]=="liner": label="Interior"
		if label=="Shell" and names[2] in ["glass","glass_in","windscreen","lampglass"]: label="Glass"
		var key:=names[0]+"/"+label
		if not meshes.has(key): meshes[key]=ArrayMesh.new()
		var mesh:ArrayMesh=meshes[key]
		var slot:=mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		mesh.surface_set_material(slot,paint(names[2]))
		mesh.surface_set_name(slot,names[2])
	f.close()
	attach(car,"Shell")
	attach(car,"Glass")
	attach(car,"Interior")
	for side in (["DoorL","DoorR"] if head else ["DoorL","DoorR","DoorLRear","DoorRRear"]):
		var leaf:=put(car,Node3D.new(),side)
		attach(leaf,side)
	for code in ["A","B"]:
		var z:float=(-8.50 if code=="A" else 9.0) if head else (-8.75 if code=="A" else 8.75)
		if index==8: z=-z
		var pivot:=put(car,Node3D.new(),"bogey_"+code,Vector3(0,0,z))
		attach(pivot,"bogey_"+code)
		for sign_z in [-1,1]:
			var fixed:=put(pivot,Node3D.new(),"Axle"+str(sign_z),Vector3(0,.43,sign_z*1.25))
			fixed.rotation.y=PI/2
			var axle:=put(fixed,Node3D.new(),"wheel_"+code+str(sign_z))
			axle.set_meta("roll_radius",.43)
			axle.set_meta("roll_axis","z")
			attach(axle,"wheel_"+code)
	if head:
		for j in [-1,1]:
			var lamp:=put(car,Node3D.new(),"light_l_"+str(j),Vector3(j*.164,3.174,-9.24 if index==1 else 9.24))
			if index==8: lamp.rotation.y=PI
	if index in [4,6]:
		var arm:=put(car,Node3D.new(),"Collector",Vector3(0,4.16,-9.4 if index==4 else 9.4))
		if index==4: arm.rotation.y=PI
		attach(arm,"Base")
		for part in ["Lower","Fork","Link","Joint","Shoe"]:
			attach(put(arm,Node3D.new(),part),part)
		car.lift(1.)
	for j in range(-5,6):
		var z:=j*2.035
		if head and z< -6.11 and j!=-4: continue
		var lamp:=OmniLight3D.new()
		put(car,lamp,"Room"+str(j),Vector3(0,2.83 if head and j==-4 else 3.08,-z if index==8 else z))
		lamp.light_color=Color("ffe4bf")
		lamp.light_energy=1.67
		lamp.omni_range=2.34
		lamp.light_cull_mask=1<<13
		lamp.visible=false
	var scene:=PackedScene.new()
	assert(scene.pack(car)==OK)
	var file:="lead" if id=="245501" else id
	var result:=ResourceSaver.save(scene,DIR+file+".scn",ResourceSaver.FLAG_COMPRESS)
	print(id,": ",error_string(result))
	assert(result==OK)
	car.free()

func _init()->void:
	work=OS.get_cmdline_user_args()[0]
	var only_heads:=OS.get_cmdline_user_args().has("heads")
	for series in [2455,2032]:
		for index in ([1,8] if only_heads else (range(2,8) if "middle" in OS.get_cmdline_user_args() else range(1,9))):
			build(series,index)
	quit()
