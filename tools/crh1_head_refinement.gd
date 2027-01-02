extends SceneTree
## Offline update of existing scenes. First run this script with -- --art <dir>,
## then crh1_build.py --heads-only <chart> <dir> or crh1_build.py <trainset> <dir>.
## Finally run this script with -- <dir> [source_dir] [output_dir] [--fleet].
## Replace only the supplied LOD0 meshes, preserving pivots and animations.
const ROOT := "res://plugins/vehicles/crh1"
const ART := "res://tools/crh2a/insignia.svg"

func export_art(dest: String) -> bool:
	# Same source and UV rectangles as tools/crh2a/{bake.gd,form.py}.
	var svg := FileAccess.get_file_as_string(ART)
	var black := 'id="name" fill="#141925"'
	if svg.count(black) != 1:
		push_error("Missing unique CRH2A name path in " + ART)
		return false
	var image := Image.new()
	if image.load_svg_from_string(svg) != OK or image.get_size() != Vector2i(3072, 1024):
		return false
	image.fix_alpha_edges()
	if image.save_png(dest.path_join("CRH2SideMark.png")) != OK:
		return false
	# Repaint only the name path, not the railway emblem, wing or background.
	var white := svg.replace(black, 'id="name" fill="#f4f7fa"')
	if image.load_svg_from_string(white) != OK:
		return false
	var nameplate := image.get_region(Rect2i(20, 600, 1952, 348))
	nameplate.fix_alpha_edges()
	print("CRH2A SVG ", ART, " #name -> #f4f7fa")
	return nameplate.save_png(dest.path_join("CRH2FrontMark.png")) == OK

static func prepare_material(mat: StandardMaterial3D) -> void:
	var tag := mat.resource_name
	assert(not mat.normal_texture and not mat.emission_texture)
	assert((mat.albedo_texture != null) == (tag in ["PilotSlots", "CRH2FrontMark", "CRH2SideMark"]))
	if tag in ["CRH2FrontMark", "CRH2SideMark"]:
		# GLTFDocument imports an embedded PNG without the CRH2A mip chain.
		var ink := mat.albedo_texture.get_image()
		if not ink.has_mipmaps():
			ink.generate_mipmaps()
			mat.albedo_texture = ImageTexture.create_from_image(ink)
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mat.texture_repeat = false
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		mat.alpha_scissor_threshold = .45
	elif tag == "LampGlass":
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.metallic_specular = .85
		mat.clearcoat_enabled = true
		mat.clearcoat = .6
		mat.clearcoat_roughness = .1

func mesh_path(key: String) -> String:
	if key in ["Shell", "Couplings"]:
		return key + "/LOD0"
	if key in ["BOGIE1", "BOGIE2"]:
		return "bogey_%s/LOD0" % ("A" if key == "BOGIE1" else "B")
	assert(key in ["WHEELS11", "WHEELS12", "WHEELS21", "WHEELS22"])
	return "bogey_%s/Axle%s/wheel_%s/LOD0" % ["A" if key[6] == "1" else "B", key[7], key.right(2)]

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	assert(args.size() >= 1)
	if args[0] == "--art":
		quit(0 if export_art(args[1]) else 1)
		return
	var fleet := "--fleet" in args
	if fleet:
		args.remove_at(args.find("--fleet"))
	var source := args[1] if args.size() > 1 else ROOT
	var output := args[2] if args.size() > 2 else ROOT
	for number in (range(1, 9) if fleet else [1, 8]):
		var file := "crh1_%d.scn" % number
		var scene := load(source.path_join(file)) as PackedScene
		var car := scene.instantiate() as Node3D
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var path := args[0].path_join("CRH1_%d_LOD0.glb" % number)
		if doc.append_from_file(path, state) != OK:
			push_error("Invalid CRH1 mesh: " + path)
			car.free()
			quit(1)
			return
		var gltf := doc.generate_scene(state)
		var updated := {}
		var tags := {}
		for part: MeshInstance3D in gltf.find_children("*", "MeshInstance3D", true, false):
			var near := car.get_node(mesh_path(part.name)) as MeshInstance3D
			near.mesh = part.mesh
			for i in near.mesh.get_surface_count():
				var mat := near.mesh.surface_get_material(i) as StandardMaterial3D
				prepare_material(mat)
				tags[mat.resource_name] = true
			updated[part.name] = true
		assert(updated.has("Shell") and updated.size() == (8 if fleet else 1))
		if number in [1, 8]:
			for tag in ["LampGlass", "CRH2FrontMark", "CRH2SideMark", "PilotSlots"]:
				assert(tags.has(tag), tag)
		gltf.free()
		var packed := PackedScene.new()
		if packed.pack(car) != OK or ResourceSaver.save(packed, output.path_join(file), ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("Cannot save " + file)
			car.free()
			quit(1)
			return
		print("PACK ", file, " LOD0 meshes=", updated.size())
		car.free()
	print("FLEET_SAVED" if fleet else "HEADS_SAVED")
	quit()
