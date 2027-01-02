extends SceneTree
## Offline only: --script res://tools/rail_island/pack.gd -- <clean GLB folder>
## Model name, source half-wheelbase, simulation limits (km/h, t, kW, kN).
## The latter are gameplay presets for a single unit, not a complete train.
const CARS := {
	"crh2g": ["CRH2G",1.25,250,56,1200,70],
	"qj": ["前进型 QJ",1.6,80,133,2200,320],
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
	"hxd3d": ["HXD3D",2.175,160,126,7200,420],
	"hxd2": ["HXD2",1.30,120,200,10000,700],
	"hxd3c": ["HXD3C",2.125,120,138,7200,520],
	"cr450af": ["CR450AF",1.25,400,55,1400,75],
	"crh3c": ["CRH3C",1.25,350,56,1250,70],
	"crh380d": ["CRH380D",1.35,380,56,1250,70],
	"df8b": ["东风8B型 DF8B",1.8,100,150,3680,480],
}
const DIESEL := ["df4","df8b"]
const ELECTRIC_LOCO := ["hxd3d","hxd3c","hxd2"]
const THREE_AXLE := ["df4","df8b","hxd3d","hxd3c"]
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
	var slots := [-1,0,1] if key in THREE_AXLE else [-1,1]
	var hubs := {}
	var offsets := {}
	var parts := bogie.get_children()
	# Some locomotive trucks have unequal axle spacing. Measure the actual
	# tyre centres independently on each truck, including the mirrored end.
	for mi:MeshInstance3D in parts:
		if mi.mesh.surface_get_material(0).resource_name!="tyre" or key=="df4": continue
		for v in mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var slot := clampi(roundi(v.x/span),-1,1)
			offsets[slot] = offsets[slot].expand(v) if offsets.has(slot) else AABB(v,Vector3.ZERO)
	for slot in slots:
		var offset:Vector3 = offsets[slot].get_center() if offsets.has(slot) else Vector3(slot*span,0,0)
		offsets[slot] = offset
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
		if mat.resource_name not in ["tread","wheel","tyre","wheelDisc","brakeDisc","steel","disc"]: continue
		# HXD 'tread' is the fixed access step outside the wheelset.
		if mat.resource_name=="tread" and key in ELECTRIC_LOCO: continue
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
			var shift:Vector3 = Vector3.ZERO if slot==99 else offsets[slot]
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

const CAB_EYE := Vector3(5.647,2.882,-.68)
const CAB_LAYER := 1 << 16

func fit_star(body: Node3D) -> void:
	# As on 25G, tint and specular are independent of the filtered pass.
	# Only exterior faces get the latter: never blur the driver's view.
	var transmission := ShaderMaterial.new()
	transmission.shader = Shader.new()
	transmission.shader.code = """
shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, cull_back;
uniform sampler2D background : hint_screen_texture, filter_linear_mipmap, repeat_disable;
void fragment() {
	float haze = 1.0 - exp(-0.10 * max(length(VERTEX)-1.0,0.0));
	ALBEDO = textureLod(background, SCREEN_UV, haze*1.7).rgb;
	ALPHA = 0.58 * sqrt(haze);
}
"""
	transmission.render_priority = -2
	# Lining and upholstery are enclosed, not exterior paint. Keep direct
	# skylight subdued even in the unshadowed vehicle selection preview.
	var lining := Shader.new()
	lining.code = """
shader_type spatial;
render_mode cull_back, diffuse_burley;
uniform vec4 tint : source_color;
uniform float finish;
uniform float metal;
void fragment() {
	ALBEDO = tint.rgb;
	ROUGHNESS = finish;
	METALLIC = metal;
	AO = 0.48;
}
void light() {
	float flux = LIGHT_IS_DIRECTIONAL ? 0.19 : 1.0;
	float nl = max(dot(NORMAL,LIGHT),0.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * (ATTENUATION * flux * nl / PI);
	float nh = max(dot(NORMAL,normalize(VIEW+LIGHT)),0.0);
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * flux * nl * (0.025+metal*0.09) *
		pow(nh,mix(70.0,8.0,finish));
}
"""
	for mi:MeshInstance3D in body.find_children("*","MeshInstance3D",true,false):
		var mat := mi.mesh.surface_get_material(0) as StandardMaterial3D
		mat.set_meta("jhrail_no_vehicle_bump", true)
		if mat.resource_name in ["screenGlass","cabGlass","CabInnerGlass"]:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if mat.resource_name!="CabInnerGlass":
				mat.next_pass = transmission
			else:
				mat.set_meta("jhrail_rain_beads",false)
		elif mat.resource_name in ["StarSerial", "StarPlate"]:
			var art := "star_serial" if mat.resource_name == "StarSerial" else "star_plate"
			var src := FileAccess.get_file_as_string("res://tools/rail_island/"+art+".svg")
			var image := Image.new()
			var err := image.load_svg_from_string(src)
			assert(err == OK)
			image.fix_alpha_edges()
			image.generate_mipmaps()
			mat.albedo_texture = ImageTexture.create_from_image(image)
			mat.texture_repeat = false
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			if mat.resource_name == "StarSerial":
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				mat.alpha_scissor_threshold = .42
		elif mat.resource_name == "SkirtEnamel":
			# Extend only the horizontal recess above the wheel wells.
			# Runtime GLB import leaves the texture repeating without mips.
			var grooves := mat.normal_texture.get_image()
			grooves.generate_mipmaps(true)
			mat.normal_texture = ImageTexture.create_from_image(grooves)
			mat.texture_repeat = false
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		elif mat.resource_name in ["louvreDark","grille"]:
			assert(mat.albedo_texture!=null)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			mat.alpha_scissor_threshold = .5
			mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		elif mat.resource_name.begins_with("Cab"):
			mi.layers |= CAB_LAYER
			var inside := ShaderMaterial.new()
			inside.resource_name = mat.resource_name
			inside.shader = lining
			inside.set_shader_parameter("tint",mat.albedo_color)
			inside.set_shader_parameter("finish",mat.roughness)
			inside.set_shader_parameter("metal",mat.metallic)
			mi.mesh.surface_set_material(0,inside)
	var lights := branch(body,"CabLighting")
	lights.visible = false
	for side in [-1,1]:
		var light := OmniLight3D.new()
		light.name = "CeilingLeft" if side<0 else "CeilingRight"
		light.position = Vector3(5.40,3.244,side*.64)
		light.light_cull_mask = CAB_LAYER
		light.light_volumetric_fog_energy = 0
		light.light_color = Color("ffeac8")
		light.light_energy = .86
		light.omni_range = 2.63
		lights.add_child(light)

func fit_steam(scene: Node3D, body: Node3D) -> void:
	# The single upper lamp is centered on the real reflector, not the beam.
	branch(body,"light_l_center",Vector3(7.135,3.725,0)).rotation.y = -PI/2
	for part: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		var mat := part.mesh.surface_get_material(0) as StandardMaterial3D
		match mat.resource_name:
			"lampHead":
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.albedo_color = Color(.40,.48,.54,.32)
				mat.roughness = .075
				mat.metallic_specular = .86
				mat.set_meta("jhrail_no_vehicle_bump", true)
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			"lampRim":
				mat.roughness = .29
				mat.metallic = .54
			"pilot":
				mat.albedo_color = Color("a02e24")
				mat.roughness = .55
			"rib":
				mat.albedo_color = Color("45494d")
	# The original distance-driven valve gear is retained. Wheelset roll is
	# applied by TrainNode on all seven named axles from each tread radius.
	var player := scene.find_children("*","AnimationPlayer",true,false)[0] as AnimationPlayer
	var clip := player.get_animation("running")
	for i in range(clip.get_track_count()-1,-1,-1):
		var path := String(clip.track_get_path(i))
		if path.contains("/wheel_") and clip.track_get_type(i)==Animation.TYPE_ROTATION_3D:
			clip.remove_track(i)
	for node:Node in scene.find_children("wheel_*","Node3D",true,false):
		# GLTFDocument may suffix repeated mesh names across the seven axles.
		var tread: MeshInstance3D
		for part in node.get_children():
			if part is MeshInstance3D and part.mesh.surface_get_material(0).resource_name == "tread":
				tread = part
				break
		assert(tread != null)
		var box := tread.get_aabb()
		assert(is_equal_approx(box.size.x, box.size.y))
		node.set_meta("roll_axis", "z")
		node.set_meta("roll_radius", box.size.y * .5)

# Keep all three index buffers on the same surface: the garage copies meshes,
# not node visibility ranges. This also keeps the seven animated pivots unique.
func pack_qj_detail(scene: Node3D) -> bool:
	var groups := 0
	var discard := []
	var counts := Vector3i.ZERO
	for near: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if String(near.name).begins_with("Detail"): continue
		var mat := near.mesh.surface_get_material(0)
		var levels := [near]
		for other in near.get_parent().get_children():
			if other is MeshInstance3D and String(other.name).begins_with("Detail") and other.mesh.surface_get_material(0) == mat:
				levels.append(other)
		if levels.size() == 1:
			counts += Vector3i.ONE * int(near.mesh.get_faces().size()/3)
			continue
		assert(levels.size()==3 and levels[1].name.begins_with("Detail1") and levels[2].name.begins_with("Detail2"))
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var indices := []
		for level in 3:
			var arrays: Array = levels[level].mesh.surface_get_arrays(0)
			var offset := vertices.size()
			vertices.append_array(arrays[Mesh.ARRAY_VERTEX])
			normals.append_array(arrays[Mesh.ARRAY_NORMAL])
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if idx.is_empty(): idx = PackedInt32Array(range(vertices.size()-offset))
			for i in idx.size(): idx[i] += offset
			indices.append(idx)
			counts[level] += int(idx.size()/3)
		var mesh := ArrayMesh.new()
		var combined := []
		combined.resize(Mesh.ARRAY_MAX)
		combined[Mesh.ARRAY_VERTEX] = vertices
		combined[Mesh.ARRAY_NORMAL] = normals
		combined[Mesh.ARRAY_INDEX] = indices[0]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, combined, [], {0.035:indices[1], 0.105:indices[2]})
		mesh.surface_set_material(0, mat)
		near.mesh = mesh
		discard.append_array(levels.slice(1))
		groups += 1
	for part in discard: part.free()
	assert(groups == 70 and scene.find_children("Detail*", "MeshInstance3D", true, false).is_empty())
	print("QJ index LOD: ", counts)
	return groups == 70 and counts.x > counts.y and counts.y > counts.z

func bake() -> void:
	var src := OS.get_cmdline_user_args()[0]
	var selected := OS.get_cmdline_user_args().slice(1)
	for key:String in CARS:
		if not selected.is_empty() and key not in selected: continue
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
		if key == "qj" and not pack_qj_detail(scene):
			push_error("Incomplete QJ detail meshes")
			scene.free()
			quit(1)
			return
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
			if key=="crh2g":
				mi.mesh.surface_get_material(0).set_meta("jhrail_no_vehicle_bump",true)
			if mi.mesh.surface_get_material(0).resource_name=="lampHead" and key!="qj":
				var vs:PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
				for side in [-1,1]:
					var boxes := {}
					for v in vs:
						var point:Vector3 = xf*v
						if point.z*side<=0 or point.x<0: continue
						var tier := "l" if point.y>3.5 or (key=="china-star" and absf(point.z)<.4) else "m"
						if key not in ELECTRIC_LOCO and key not in ["df8b","china-star","cr450af"]:
							if tier=="l" or absf(point.z)<.1: continue
						boxes[tier] = boxes[tier].expand(point) if boxes.has(tier) else AABB(point,Vector3.ZERO)
					for tier:String in boxes:
						var anchor:Vector3 = boxes[tier].get_center()
						branch(body,"light_"+tier+"_"+str(side+1),anchor).rotation.y = -PI/2
		body.rotation.y = PI/2
		body.position.z = aabb.get_center().x
		var eye := body.transform * CAB_EYE
		if key=="china-star": fit_star(body)
		if key=="crh2g":
			for side in [-1,1]:
				branch(body,"light_m_"+str(side+1),Vector3(11.02,2.079,side*.576)).rotation.y = -PI/2
		if key=="qj": fit_steam(scene,body)
		var bogeys := []
		for i in range(4 if key=="hxd2" else 2):
			var tag := "ABCD"[i]
			if key!="qj": mount(body.get_node("bogie"+str(i)),key,tag)
			bogeys.append("bogey_"+tag)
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
			"vehicle_class":"freight" if not powered else ("locomotive" if id in DIESEL or id in ELECTRIC_LOCO else "passenger"),
			"cargo":"敞车" if not powered else ("内燃机车" if id in DIESEL else ("电力机车" if id in ELECTRIC_LOCO else "动车")),
			"length_m":snappedf(aabb.size.x,.001),"mass_t":cfg[3],"max_speed_kmh":cfg[2],
			"bogey":bogeys,
		}
		if key=="china-star":
			spec.animations = [{"clip":"pantograph1","driver":"pantograph","autoplay":false}]
			spec.integrated_interior = true
			spec.camera = {"eye_local":[eye.x,eye.y,eye.z],"driver_seat":true}
			spec.cab_lights = "CabLighting"
		if powered:
			spec.traction = {"type":"diesel" if id in DIESEL else "electric","power_kw":cfg[4],"max_traction_kn":cfg[5]}
		if id=="qj":
			spec.integral_coupling = true
			spec.vehicle_class = "locomotive"
			spec.cargo = "蒸汽机车"
			spec.traction.type = "steam"
			spec.smoke = {"position":[0,4.79,-5.455],"type":"steam","size":.3}
			spec.animations = [{"clip":"running","driver":"distance","metres_per_cycle":TAU*.75,"autoplay":false}]
		if id=="crh2g":
			spec.animations = [{"clip":"doors-left","autoplay":false},{"clip":"doors-right","autoplay":false}]
		if id=="df4": spec.smoke = {"position":[0,4.74,-1.75],"type":"diesel","size":.2}
		if id=="df8b": spec.smoke = {"position":[0,4.74,2.05],"type":"diesel","size":.2}
		var manifest := {"schema":"jhrail.vehicle/1","id":id,"name":cfg[0],
			"description":"Rail Island · 单车 LOD0，运行参数为模拟预设。","vehicles":{id:spec}}
		if id=="qj":
			manifest.description = "Rail Island · 前进型机车轮对、扶手及灯组三级 LOD，运行参数为模拟预设。"
			manifest.vehicles.qj_tender = {
				"role":"base","display_name":"前进型 · 六轴煤水车","model_name":"QJ 煤水车",
				"model_path":folder+"tender.scn","kind":"trailer","scene_trailer":true,
				"vehicle_class":"freight","cargo":"煤、水","length_m":11.6,"mass_t":80,
				"max_speed_kmh":80,"bogey":["bogey_A","bogey_B"],"integral_coupling":true}
		var output := FileAccess.open(folder+"manifest.json",FileAccess.WRITE)
		if not output:
			push_error("Cannot register "+id)
			quit(1)
			return
		output.store_string(JSON.stringify(manifest,"\t")+"\n")
		output.close()
		print("BAKED ", id," ",before," tris ",spec.length_m," m")
	quit()
