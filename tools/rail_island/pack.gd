extends SceneTree
## Offline only: --script res://tools/rail_island/pack.gd -- <clean GLB folder>
## Model name, source half-wheelbase, simulation limits (km/h, t, kW, kN).
## The latter are gameplay presets for a single unit, not a complete train.
const CARS := {
	"cr400af": ["CR400AF",1.25,350,56,1250,70],
	"crh380a": ["CRH380A",1.25,350,55,1200,70],
	"crh380am": ["CRH380AM",1.25,350,55,1200,70],
	"crh3a": ["CRH3A",1.25,250,54,1100,65],
	"crh5a": ["CRH5A",1.35,250,55,1100,65],
	"df4": ["东风4型 DF4",1.8,100,138,2426,420],
	"crh6a": ["CRH6A",1.25,200,52,1000,65],
	"c70-wagon": ["C70 敞车",.915,120,23.8,0,0],
	"blue-arrow": ["蓝箭",1.46,200,80,4800,240],
	"china-star": ["中华之星",1.5,270,80,4800,240],
	"cr200j": ["CR200J",1.4,160,80,5600,250],
}
const DIR := "res://plugins/vehicles/"

func _initialize() -> void:
	call_deferred("bake")

func branch(host:Node3D, label:String, pos:=Vector3.ZERO) -> Node3D:
	var child := Node3D.new()
	child.name = label
	child.position = pos
	host.add_child(child)
	return child

func own(root_node:Node, here:Node) -> void:
	for child in here.get_children():
		child.owner = root_node
		own(root_node,child)

func triangle_count(scene:Node) -> int:
	var count := 0
	for mi:MeshInstance3D in scene.find_children("*","MeshInstance3D",true,false):
		count += mi.mesh.get_faces().size()/3
	return count

func mount(bogie:Node3D, key:String, tag:String) -> void:
	bogie.name = "bogey_"+tag
	var span := float(CARS[key][1])
	var slots := [-1,0,1] if key=="df4" else [-1,1]
	var hubs := {}
	var parts := bogie.get_children()
	for slot in slots:
		var offset := Vector3(slot*span,0,0)
		# The lead driver rotates the outermost wheel_* about Z. TrailerVisual
		# uses only radius-tagged pivots, about Y. Both map to source +Z.
		var lead := branch(bogie,"wheel_"+tag+str(slot+1),offset)
		var axis := branch(lead,"Axle")
		axis.rotation.x = PI/2
		var trail := branch(axis,"wheel_roll")
		hubs[slot] = branch(trail,"Parts")
		hubs[slot].rotation.x = -PI/2
	for mi:MeshInstance3D in parts:
		var mat := mi.mesh.surface_get_material(0)
		var steel := mat.resource_name == "steel"
		if mat.resource_name not in ["tread","wheel","tyre","wheelDisc","brakeDisc","steel"]: continue
		var arrays := mi.mesh.surface_get_arrays(0)
		var xyz:PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx:PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if idx.is_empty(): idx = PackedInt32Array(range(xyz.size()))
		var groups := {}
		for i in range(0,idx.size(),3):
			var center := (xyz[idx[i]]+xyz[idx[i+1]]+xyz[idx[i+2]])/3.
			var slot := clampi(roundi(center.x/span),-1,1)
			# Separate axle steel from stationary springs, brake linkage and dampers.
			if steel and absf(center.z)>.96: slot = 99
			assert(slot==99 or slot in slots)
			if not groups.has(slot): groups[slot] = PackedInt32Array()
			groups[slot].append_array(idx.slice(i,i+3))
		for slot in groups:
			# Only retain this axle's vertices, otherwise the engine picks a
			# whole-bogie bounding box to estimate the rolling radius.
			var dst := ArrayMesh.new()
			var split := SurfaceTool.new()
			split.begin(Mesh.PRIMITIVE_TRIANGLES)
			var shift := Vector3.ZERO if slot==99 else Vector3(slot*span,0,0)
			for i in groups[slot]:
				split.set_normal(arrays[Mesh.ARRAY_NORMAL][i])
				split.add_vertex(xyz[i]-shift)
			split.index()
			split.commit(dst)
			dst.surface_set_material(0,mat)
			var piece := MeshInstance3D.new()
			piece.name = "Part_"+mat.resource_name
			piece.mesh = dst
			piece.set_meta("lod_level",0)
			var parent:Node3D = bogie if slot==99 else hubs[slot]
			parent.add_child(piece)
			if slot!=99:
				# Match the engine's wheel-plane radius. The original pivot height
				# is the lowest polygon vertex, not always the tread radius.
				var roller := parent.get_parent()
				var size := dst.get_aabb().size
				var radius := maxf(size.x,size.y)*.5
				roller.set_meta("roll_radius",maxf(radius,float(roller.get_meta("roll_radius",0.))))
		mi.free()

func bake() -> void:
	var src := OS.get_cmdline_user_args()[0]
	for key:String in CARS:
		var cfg:Array = CARS[key]
		var id := key.replace("-","_").trim_suffix("_wagon")
		var folder := DIR+id+"/"
		var file := folder+"lod0.scn"
		var doc := GLTFDocument.new()
		var data := GLTFState.new()
		var err := doc.append_from_file(src.path_join("proc-vehicle-cr-"+key+".glb"),data)
		if err!=OK:
			push_error("Cannot read "+key)
			quit(1)
			return
		var scene := doc.generate_scene(data)
		var before := triangle_count(scene)
		var body := scene.get_child(0) as Node3D
		var aabb := AABB()
		for mi:MeshInstance3D in body.find_children("*","MeshInstance3D",true,false):
			var xf := mi.transform
			var node := mi.get_parent()
			while node!=body:
				xf = node.transform*xf
				node = node.get_parent()
			aabb = aabb.merge(xf*mi.get_aabb())
			mi.set_meta("lod_level",0)
			if mi.mesh.surface_get_material(0).resource_name=="lampHead":
				var vs:PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
				for side in [-1,1]:
					var box := AABB()
					for v in vs:
						if v.z*side<0 or absf(v.z)<.1 or v.x<0 or v.y>3.5: continue
						box = AABB(v,Vector3.ZERO) if box==AABB() else box.expand(v)
					if box!=AABB():
						var lamp := branch(body,"light_m_"+str(side+1),box.get_center())
						lamp.rotation.y = -PI/2
		body.rotation.y = PI/2
		body.position.z = aabb.get_center().x
		mount(body.get_node("bogie0"),key,"A")
		mount(body.get_node("bogie1"),key,"B")
		assert(before==triangle_count(scene))
		scene.name = id.to_upper()
		own(scene,scene)
		var packed := PackedScene.new()
		err = DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))
		if err==OK: err = packed.pack(scene)
		if err==OK: err = ResourceSaver.save(packed,file,ResourceSaver.FLAG_COMPRESS)
		scene.free()
		if err!=OK:
			push_error("Cannot bake "+file+": "+error_string(err))
			quit(1)
			return
		var powered := id!="c70"
		var spec := {
			"role":"base","model_name":cfg[0],"display_name":cfg[0],"model_path":file,
			"kind":"powered" if powered else "trailer","scene_trailer":not powered,
			"vehicle_class":"freight" if not powered else ("locomotive" if id=="df4" else "passenger"),
			"cargo":"敞车" if not powered else ("内燃机车" if id=="df4" else "动车"),
			"length_m":snappedf(aabb.size.x,.001),"mass_t":cfg[3],"max_speed_kmh":cfg[2],
			"bogey":["bogey_A","bogey_B"],
		}
		if powered:
			spec.traction = {"type":"diesel" if id=="df4" else "electric","power_kw":cfg[4],"max_traction_kn":cfg[5]}
		if id=="df4": spec.smoke = {"position":[0,4.74,-1.75],"type":"diesel","size":.2}
		var manifest := {"schema":"jhrail.vehicle/1","id":id,"name":cfg[0],
			"description":"Rail Island · 单车 LOD0，运行参数为模拟预设。","vehicles":{id:spec}}
		var output := FileAccess.open(folder+"manifest.json",FileAccess.WRITE)
		if not output:
			push_error("Cannot register "+id)
			quit(1)
			return
		output.store_string(JSON.stringify(manifest,"\t")+"\n")
		output.close()
		print("BAKED ", id," ",before," tris ",spec.length_m," m")
	quit()
