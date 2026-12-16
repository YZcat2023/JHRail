extends SceneTree
func _initialize() -> void:
	var c := Curve3D.new()
	var names: Array = []
	for p in c.get_property_list(): names.append(p.name)
	print("curve_closed=", "closed" in names, " baked_props=", names.filter(func(n): return String(n).contains("bake") or String(n) == "closed"))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.append_from(BoxMesh.new(), 0, Transform3D.IDENTITY)
	var arr := st.commit_to_arrays()
	print("surface_append_ok verts=", arr[Mesh.ARRAY_VERTEX].size())
	var en := Environment.new()
	var en_names: Array = []
	for p in en.get_property_list(): en_names.append(String(p.name))
	print("env_feature_props=", en_names.filter(func(n): return n.begins_with("volumetric") or n.begins_with("ssr") or n.begins_with("ambient") or n.begins_with("tonemap") or n.begins_with("fog_") or n.begins_with("background_")))
	print("particle_amount_ratio=", "amount_ratio" in GPUParticles3D.new())
	print("multimesh_props_ok=", "instance_count" in MultiMesh.new())
	var pm := ParticleProcessMaterial.new()
	var pm_names: Array = []
	for p in pm.get_property_list(): pm_names.append(String(p.name))
	print("particle_props=", pm_names.filter(func(n): return n.begins_with("turbulence") or n.begins_with("emission_box") or n.begins_with("initial_velocity") or n.begins_with("gravity")))
	quit()
