extends SceneTree

const Info = preload("res://src/train/body_info.gd")

func _initialize() -> void:
	call_deferred("check")

func check() -> void:
	for id in ["yz25k","yz25g","yz25b","yz25t","rz25z","syz25b","syz25b_bj"]:
		var spec := VehicleRegistry.build(id)
		var scene: PackedScene = load(spec.model_path)
		var a = scene.instantiate()
		var b = scene.instantiate()
		var shared := Info.formation({})
		var number := "46781" if id.begins_with("syz25b") else "351049"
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
				types[int(profile.w)]=true
				assert(is_equal_approx(profile.x,4.059 if id.begins_with("syz25b") else 3.61))
			assert(types.has(0) and types.has(1))
		a.set_body_info({"number":number,"order":9,"weathering":.5},shared)
		assert(a.get_node("Exterior/LOD0").get_instance_shader_parameter("coach_pattern")==seed)
		a.free()
		b.free()
		print("PASS ",id," paint, roof, stable serial and instance isolation")
	quit()
