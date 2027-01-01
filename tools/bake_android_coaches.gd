extends SceneTree

const Coach = preload("res://plugins/vehicles/yz25k/coach.gd")

func _initialize() -> void:
	var folder := Coach.BAKED_DIR
	if not OS.get_cmdline_user_args().is_empty():
		folder = OS.get_cmdline_user_args()[0]
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder)) != OK:
		quit(1)
		return
	var count := 0
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/vehicles/yz25k/manifest.json"))
	for spec in manifest.vehicles.values():
		var car := (load(spec.model_path) as PackedScene).instantiate()
		car.queue_free()
		count += 1
	for key in Coach.cache:
		var pack := Resource.new()
		var meshes: Array = Coach.cache[key]
		pack.set_meta("lods", meshes)
		var path := folder.path_join(Coach.mesh_file(key))
		if ResourceSaver.save(pack, path, ResourceSaver.FLAG_COMPRESS) != OK:
			quit(1)
			return
		var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if loaded == null or not verify(meshes, loaded.get_meta("lods", [])):
			push_error("Invalid coach mesh: " + path)
			quit(1)
			return
	print("Verified coaches: ", count, " mesh sets: ", Coach.cache.size())
	quit(0 if count > 0 and not Coach.cache.is_empty() else 1)

func verify(source: Array, copy: Array) -> bool:
	if copy.size() != 3:
		return false
	for level in 3:
		var a: ArrayMesh = source[level]
		var b: ArrayMesh = copy[level]
		if a.get_meta("saloon_openings", []) != b.get_meta("saloon_openings", []):
			return false
		if a.get_surface_count() != b.get_surface_count() or a.get_aabb() != b.get_aabb():
			return false
		for i in a.get_surface_count():
			if a.surface_get_array_len(i) != b.surface_get_array_len(i) or a.surface_get_array_index_len(i) != b.surface_get_array_index_len(i):
				return false
			var m: StandardMaterial3D = a.surface_get_material(i)
			var n: StandardMaterial3D = b.surface_get_material(i)
			if m == null or n == null or m.albedo_color != n.albedo_color:
				return false
			for slot in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL]:
				var tex := m.get_texture(slot)
				var saved := n.get_texture(slot)
				if tex and (not saved or tex.get_size() != saved.get_size() or saved.get_image() == null):
					return false
	return true
