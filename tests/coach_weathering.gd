extends SceneTree

const Info = preload("res://src/train/body_info.gd")

func _initialize() -> void:
	call_deferred("check")

# U increases along +Z. A valley has opposing normals facing the centre,
# not away from the centre as on a raised rib. Check the final mesh basis too.
func check_recess(mesh: Mesh, surface: int, paint: StandardMaterial3D) -> void:
	assert(paint.resource_name=="RecessedRoof" and paint.normal_enabled and paint.normal_scale>0.)
	var bump := paint.normal_texture.get_image()
	var tint := paint.albedo_texture.get_image()
	var mid := bump.get_width()/2
	assert(bump.get_pixel(mid-3,0).r>.55 and bump.get_pixel(mid+2,0).r<.45)
	assert(tint.get_pixel(mid,0).r<tint.get_pixel(0,0).r-.2)
	var data := mesh.surface_get_arrays(surface)
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var basis: PackedFloat32Array = data[Mesh.ARRAY_TANGENT]
	for j in vertices.size():
		assert(basis[4*j+2]>.99)
		assert(absf(uv[j].x-(.5+vertices[j].z/1.208))<.001)

# Outboard of the unit, neither the roof skin nor the end wall may
# project above the installation plane. Check both ends on all three meshes.
func check_open_ends(mesh: Mesh, limit: float) -> void:
	var ends := {}
	for i in mesh.get_surface_count():
		var points: PackedVector3Array = mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		for point in points:
			if absf(point.z)<limit or absf(point.x)>1.243: continue
			assert(point.y<=4.027, "Uncut crown outside HVAC")
			if is_equal_approx(absf(point.z),12.75) and is_equal_approx(point.y,4.026):
				ends[signf(point.z)]=true
	assert(ends.size()==2)

# Test the actual outward triangles, not the dark backing behind the vents.
func check_hvac_jambs(car, mesh: Mesh, double_deck: bool) -> void:
	var faces := mesh.get_faces()
	for end: int in [-1,1]:
		var center: float = car.roof_centers()[0 if end<0 else 1]
		var fit := Transform3D.IDENTITY
		if double_deck: fit=car._unit_transform(end)
		for side: int in [-1,1]:
			var point: Vector3 = fit*Vector3(side,car.DECK+.18,center+end*1.199)
			var delta := Vector3.RIGHT*side*.009
			var closed := false
			for j in range(0,faces.size(),3):
				var a := faces[j]
				if absf(a.x-point.x)>.01 or absf(a.z-point.z)>.3: continue
				var b := faces[j+1]
				var c := faces[j+2]
				if (c-a).cross(b-a).x*side<=0.: continue
				if Geometry3D.segment_intersects_triangle(point+delta,point-delta,a,b,c)!=null:
					closed=true
					break
			assert(closed, "Open side post between HVAC grille and end cap")

# Count transparent spans on each scan line. A clipped top or bottom
# slot, a shortened row, or a half-hole at a jamb must fail the check.
func check_slots(mask: Image) -> void:
	var heights := PackedInt32Array()
	var active := false
	var first := -1
	var last := -1
	for y in mask.get_height():
		var count := 0
		var hole := false
		for x in mask.get_width():
			var clear := mask.get_pixel(x,y).a<.5
			if clear and not hole: count+=1
			if clear: assert(x>0 and x<mask.get_width()-1)
			hole=clear
		if count and not active: heights.append(0)
		active=count>0
		if active:
			if first<0: first=y
			last=y
			assert(count==16-(heights.size()-1)%2)
			heights[heights.size()-1]+=1
	assert(heights.size()==7 and first>0 and first==mask.get_height()-last-1)
	for height in heights: assert(height==14)

func check() -> void:
	for id in ["yz25k","yz25g","yz25b","yz25t","rz25z","syz25b","syz25b_bj"]:
		var spec := VehicleRegistry.build(id)
		var scene: PackedScene = load(spec.model_path)
		var a = scene.instantiate()
		var b = scene.instantiate()
		var shared := Info.formation({})
		var number := "46781" if id=="syz25b" else "351049"
		a.set_body_info({"number":number,"order":1,"weathering":0.},shared)
		b.set_body_info({"number":str(int(number)+1),"order":2,"weathering":1.},shared)
		var seed = a.get_node("Exterior/LOD0").get_instance_shader_parameter("coach_pattern")
		for level in 3:
			var path := "Exterior/LOD%d"%level
			var first: MeshInstance3D = a.get_node(path)
			var other: MeshInstance3D = b.get_node(path)
			assert(first.mesh==other.mesh)
			assert(first.get_instance_shader_parameter("vehicle_weathering")==0.)
			assert(other.get_instance_shader_parameter("vehicle_weathering")==2.)
			assert(first.get_instance_shader_parameter("coach_pattern")==seed)
			assert(other.get_instance_shader_parameter("coach_pattern")!=seed)
			if id in ["yz25t","rz25z"]:
				check_open_ends(first.mesh,a.roof_centers()[1]+1.24)
			var enamel := Color("c8c6c0" if id=="yz25t" else "a7adb6")
			if id!="yz25b": check_hvac_jambs(a,first.mesh,id.begins_with("syz25b"))
			var slot_surfaces := 0
			var covers := 0
			var types := {}
			for i in first.mesh.get_surface_count():
				var paint := first.get_active_material(i) as StandardMaterial3D
				if not paint: continue
				if paint.resource_name=="HVACSideSlots":
					if level==0 and slot_surfaces==0: check_slots(paint.albedo_texture.get_image())
					slot_surfaces+=1
				var coat := paint.next_pass as ShaderMaterial
				if not coat or coat.shader!=PropMeshFactory.GRIME: continue
				if not coat.get_shader_parameter("local_weathering"): continue
				assert(paint.transparency==BaseMaterial3D.TRANSPARENCY_DISABLED)
				var profile: Vector4=coat.get_shader_parameter("coach_finish")
				if paint.resource_name=="RoofEquipment":
					assert(profile.w==2. and paint.albedo_color.is_equal_approx(enamel))
					assert(paint.metallic<.1 and paint.roughness>.7)
					covers+=1
				if profile.w==1.:
					check_recess(first.mesh,i,paint)
					var flag = coat.get_shader_parameter("bj_roof")
					if id=="syz25b_bj": assert(flag==true)
					else: assert(not flag)
				types[int(profile.w)]=true
				assert(is_equal_approx(profile.x,4.059 if id.begins_with("syz25b") else 3.61))
			assert(types.has(0) and types.has(1))
			if id!="yz25b":
				assert(covers>=2 and slot_surfaces>0)
		a.set_body_info({"number":number,"order":9},shared)
		for level in 3:
			var part: MeshInstance3D = a.get_node("Exterior/LOD%d"%level)
			assert(part.get_instance_shader_parameter("vehicle_weathering")==1.)
		assert(a.get_node("Exterior/LOD0").get_instance_shader_parameter("coach_pattern")==seed)
		a.free()
		b.free()
		print("PASS ",id," paint, roof, stable serial and instance isolation")
	quit()
