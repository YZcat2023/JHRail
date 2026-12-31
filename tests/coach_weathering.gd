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
			var types := {}
			for i in first.mesh.get_surface_count():
				var paint := first.get_active_material(i) as StandardMaterial3D
				if not paint: continue
				var coat := paint.next_pass as ShaderMaterial
				if not coat or coat.shader!=PropMeshFactory.GRIME: continue
				if not coat.get_shader_parameter("local_weathering"): continue
				assert(paint.transparency==BaseMaterial3D.TRANSPARENCY_DISABLED)
				var profile: Vector4=coat.get_shader_parameter("coach_finish")
				if id.begins_with("syz25b") and profile.w==1.:
					check_recess(first.mesh,i,paint)
					var flag = coat.get_shader_parameter("bj_roof")
					if id=="syz25b_bj": assert(flag==true)
					else: assert(not flag)
				types[int(profile.w)]=true
				assert(is_equal_approx(profile.x,4.059 if id.begins_with("syz25b") else 3.61))
			assert(types.has(0) and types.has(1))
		a.set_body_info({"number":number,"order":9,"weathering":.5},shared)
		assert(a.get_node("Exterior/LOD0").get_instance_shader_parameter("coach_pattern")==seed)
		a.free()
		b.free()
		print("PASS ",id," paint, roof, stable serial and instance isolation")
	quit()
