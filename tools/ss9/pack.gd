extends SceneTree
## Offline baker. Reuse 0006's existing truck, roof equipment and Lift rig.
## No texture, source path or dependency on the donor survives serialization.
const FINISH := {
	"Blue":["056e8d",.18,.27], "Sky":["008dbb",.17,.25],
	"Orange":["ff611f",.07,.27], "Ice":["c5d4d4",.21,.28],
	"White":["fffef4",.06,.28], "Pearl":["c6d1cf",.33,.33],
	"Satin":["9ea9ab",.54,.35], "Nickel":["d6ddd9",.71,.23],
	"RoofDeck":["a4907e",.25,.48], "Louvre":["abb6b3",.39,.38],
	"Returns":["525c5c",.32,.42], "Worn":["766150",.61,.43],
	"Cast":["55483e",.57,.58], "Iron":["404344",.47,.56],
	"Seal":["222629",.02,.68], "Well":["141c22",.06,.74],
	"Shadow":["292f33",.10,.7], "Panel":["69857c",.12,.43],
	"Desk":["36565b",.09,.39], "Seat":["344656",.0,.73],
	"Dial":["e3e3d6",.05,.42], "GlassFrame":["23363f",.12,.23],
	"Lining":["c1cabe",.07,.52], "Diffuser":["ffedcd",.03,.31],
	"Glass":["527f954d",.05,.093], "Tint":["19344993",.03,.115],
	"Red":["c6352b",.18,.39], "Ruby":["ac261d",.18,.18],
	"Mirror":["f4f3e7",.83,.24], "Lens":["a9cadb2c",.09,.087],
	"RedLens":["a41015de",.16,.19], "Ridge":["a7b7bf45",.21,.17],
	"Crystal":["fff9df",.07,.24], "Porcelain":["874631",.12,.26],
}
var mats := {}
var meshes := {}
var palette := FINISH.duplicate()
var vehicle: Node3D
var scratch: String

func finish(key:String) -> StandardMaterial3D:
	if mats.has(key): return mats[key]
	var m := StandardMaterial3D.new()
	m.resource_name = key
	var f: Array = palette[key.trim_prefix("Lit")]
	m.albedo_color = Color(f[0])
	m.metallic = f[1]
	m.roughness = f[2]
	if m.albedo_color.a < 1:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.render_priority = 1 if key=="Lens" else 0
	if key.begins_with("Lit") or key=="Diffuser":
		m.resource_local_to_scene=true
		m.emission=Color("ff2811") if key in ["LitRuby","LitRedLens"] else Color("ffe5b0")
		m.emission_energy_multiplier=1.15 if key=="Diffuser" else 4.0
	mats[key]=m
	return m

func make(parent:Node, tag:String, mesh:Mesh) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = tag
	part.mesh = mesh
	parent.add_child(part)
	part.owner = vehicle
	return part

func read_parts() -> void:
	for record in FileAccess.get_file_as_string(scratch+"/parts.txt").split("\n",false):
		var s := record.split(" ")
		var file := FileAccess.open(scratch+"/%s_%s.bin"%[s[0],s[1]],FileAccess.READ)
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = file.get_buffer(12*int(s[2])).to_vector3_array()
		a[Mesh.ARRAY_NORMAL] = file.get_buffer(12*int(s[2])).to_vector3_array()
		a[Mesh.ARRAY_INDEX] = file.get_buffer(4*int(s[3])).to_int32_array()
		if not meshes.has(s[0]): meshes[s[0]]=ArrayMesh.new()
		var mesh: ArrayMesh = meshes[s[0]]
		var i:=mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
		mesh.surface_set_material(i,finish(s[1]))
		mesh.surface_set_name(i,s[1])

func auxiliary(part:MeshInstance3D, source:Mesh, running_gear:=false) -> ArrayMesh:
	# Several original render groups mix parts from above and below the
	# floor. Keep the mechanical faces only. No traced UV colours.
	var output:=ArrayMesh.new()
	var name:=String(part.name)
	var buckets:={}
	for j in source.get_surface_count():
		var a:=source.surface_get_arrays(j)
		var v:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
		var n:PackedVector3Array=a[Mesh.ARRAY_NORMAL]
		var idx:PackedInt32Array=a[Mesh.ARRAY_INDEX]
		for k in range(0,idx.size(),3):
			var p:=v[idx[k]]
			var q:=v[idx[k+1]]
			var r:=v[idx[k+2]]
			var c:Vector3=part.transform*((p+q+r)/3)
			var mat:="Iron"
			if running_gear:
				mat="Iron" if absf(c.x)<1.29 else ("Cast" if c.y<.68 else "Returns")
			elif name in ["GROUP03","GROUP06","GROUP07","GROUP08"]:
				if c.y>1.49 or (name=="GROUP03" and absf(c.z)<1.9): continue
				mat="Cast" if c.y<.85 else "Iron"
			elif name=="GROUP02":
				# Keep corner receptacles; the coupler, valves and hoses are new.
				if absf(c.x)<.72 or c.y<.84 or c.y>1.4: continue
				mat="Satin" if absf(c.z)>10.48 else "Blue"
			elif name=="Axle":
				mat="Satin" if j else "Iron"
			elif name.begins_with("bogey"):
				mat="Cast" if absf(c.x)>1.15 else "Iron"
			elif name.begins_with("PANTOGRAPH"):
				mat="Worn" if "TOP" in name else "Red"
			elif c.y>4.05:
				mat="Porcelain" if c.y<4.56 else "Cast"
				if name=="GROUP01": mat="Returns"
				if absf(c.z)>8.8: mat="Satin"
			var cross:=(r-p).cross(q-p)
			if cross.length_squared()<1e-19: continue
			var avg:=n[idx[k]]+n[idx[k+1]]+n[idx[k+2]]
			var order:=[0,2,1] if cross.dot(avg)<0 else [0,1,2]
			if not buckets.has(mat):
				var surf:=SurfaceTool.new()
				surf.begin(Mesh.PRIMITIVE_TRIANGLES)
				surf.set_material(finish(mat))
				buckets[mat]=surf
			var st:SurfaceTool=buckets[mat]
			for offset in order:
				st.set_normal(n[idx[k+offset]])
				st.add_vertex(v[idx[k+offset]])
	for st:SurfaceTool in buckets.values():
		st.index()
		st.commit(output)
	return output

func fit_vehicle() -> void:
	for part:MeshInstance3D in vehicle.find_children("*","MeshInstance3D",true,false):
		match String(part.name):
			"MAIN":
				part.mesh=meshes.SideShell
				part.remove_meta("distant_mesh")
				part.remove_meta("switch_level")
			"INNER","DENG","GROUP04","GROUP05","GROUP12":
				part.free()
			_:
				part.mesh=auxiliary(part,part.mesh)
				if part.has_meta("distant_mesh"):
					part.set_meta("distant_mesh",auxiliary(part,part.get_meta("distant_mesh")))
				if part.name=="Axle":
					make(part,"Dish",meshes.WheelDish)
	for key in meshes:
		if key not in ["SideShell","Knuckle","WheelDish"]:
			var part:=make(vehicle,key,meshes[key])
			if key in ["FrontShell","Corners","Roof"]:
				part.set_meta("rain_hull",true)
	for end in [-1,1]:
		var hook:=make(vehicle,"Knuckle%d"%end,meshes.Knuckle)
		if end<0: hook.rotation.y=PI
		for s in [-1,1]:
			var lamp:=Node3D.new()
			lamp.name=("light_m_" if end<0 else "light_s_")+str(s)
			lamp.position=Vector3(s*(.801 if end<0 else 1.011),2.027,end*10.517)
			if end>0: lamp.rotation.y=PI
			vehicle.add_child(lamp)
			lamp.owner=vehicle
	var top:=Node3D.new()
	top.name="light_l_projector"
	top.position=Vector3(0,3.961,-9.60)
	vehicle.add_child(top)
	top.owner=vehicle

func _initialize():
	bake("0006", "E78EFE3B9527279C9B77A7712B2046DCF5CBF67272F17A5E7D2B3C8F09281285")

func bake(number:String, original_sha:String) -> void:
	var args:=OS.get_cmdline_user_args()
	scratch=args[0]
	if args[1]==args[2] or FileAccess.get_sha256(args[1]).to_upper()!=original_sha:
		push_error("Expected a separate original SS9-"+number+" scene")
		quit(1)
		return
	vehicle=load(args[1]).instantiate()
	read_parts()
	fit_vehicle()
	var pack:=PackedScene.new()
	var result:=pack.pack(vehicle)
	if result==OK: result=ResourceSaver.save(pack,args[2],ResourceSaver.FLAG_COMPRESS)
	print("BAKED SS9-",number,": ",result," ",vehicle.get_child_count()," root children")
	vehicle.free()
	quit(result)

