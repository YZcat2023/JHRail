extends SceneTree
# Development machine only: node tools/treegen_preview.cjs "<dir>"
func _initialize():
	var source := FileAccess.get_file_as_string("res://addons/treegen/import.gd")
	var parser := GDScript.new()
	parser.source_code = 'extends RefCounted\nconst SHADER = preload("res://addons/treegen/foliage.gdshader")\nconst DRIVER = preload("res://addons/treegen/tree.gd")\n'+source.substr(source.find("func _vectors("))
	assert(parser.reload()==OK)
	var reader = parser.new()
	# All route batches share wind. Reserve instance uniforms only for standalone plugin trees.
	var route_shader := Shader.new()
	var shader_code := FileAccess.get_file_as_string("res://addons/treegen/foliage.gdshader")
	assert(shader_code.contains("instance uniform vec2 flow;"))
	route_shader.code = shader_code.replace("instance uniform vec2 flow;", "const vec2 flow = vec2(.65,.25);")
	var bank := Resource.new()
	var models := {}
	var forms := {}
	var dir := OS.get_cmdline_user_args()[0]
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("manifest.json")))
	var east := OS.get_cmdline_user_args().has("--east-asia")
	assert(manifest.size()==(20 if east else 30))
	for species in manifest:
		var id := "tg_"+String(species).to_lower().replace(" ","_")
		forms[id] = manifest[species]
		var path := dir.path_join(String(species)+"-413.treegen")
		var tree = reader.read_tree(path)
		assert(tree != null)
		var near_tree = tree
		if forms[id] != "grass":
			near_tree = reader.read_tree(dir.path_join(String(species)+"-near.treegen"))
			assert(near_tree != null and near_tree.get_meta("recipe").branchCards == "off")
		var levels := []
		var counts := []
		for i in 3:
			var mesh := ArrayMesh.new()
			var count := 0
			for part in (near_tree if i == 0 else tree).get_child(i).get_children():
				var src: ArrayMesh = part.mesh
				var flags := src.surface_get_format(0) & (Mesh.ARRAY_FORMAT_CUSTOM_MASK << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,src.surface_get_arrays(0),[],{},flags)
				var material := src.surface_get_material(0) as ShaderMaterial
				material.shader = route_shader
				mesh.surface_set_material(mesh.get_surface_count()-1,material)
				count += src.surface_get_array_index_len(0)/3
			levels.append(mesh)
			counts.append(count)
		assert(counts[0]>counts[1] and counts[1]>counts[2])
		print("TREE ",species," ",counts," bounds=",levels[0].get_aabb())
		models[id] = levels
		if near_tree != tree: near_tree.free()
		tree.free()
	bank.set_meta("forms",forms)
	bank.set_meta("models",models)
	var output := "res://assets/treegen_east_asia.res" if east else "res://assets/treegen_library.res"
	quit(ResourceSaver.save(bank,output,ResourceSaver.FLAG_COMPRESS))
