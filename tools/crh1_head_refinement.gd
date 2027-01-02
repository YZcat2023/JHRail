extends SceneTree
## Offline, shell-only update. Run crh1_build.py --heads-only crh1_1.png <dir>,
## then --script res://tools/crh1_head_refinement.gd -- <dir> [source_dir] [output_dir].
## Keep the vehicle script, pivots, other components and existing distance ranges.
const ROOT := "res://plugins/vehicles/crh1"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	assert(args.size() >= 1)
	var source := args[1] if args.size() > 1 else ROOT
	var output := args[2] if args.size() > 2 else ROOT
	for number in [1, 8]:
		var file := "crh1_%d.scn" % number
		var scene := load(source.path_join(file)) as PackedScene
		var car := scene.instantiate() as Node3D
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var path := args[0].path_join("CRH1_%d_LOD0.glb" % number)
		if doc.append_from_file(path, state) != OK:
			push_error("Invalid cab shell: " + path)
			car.free()
			quit(1)
			return
		var gltf := doc.generate_scene(state)
		var shell := gltf.find_child("Shell", true, false) as MeshInstance3D
		assert(shell and shell.mesh and car.has_node("Shell/LOD0"))
		var near := car.get_node("Shell/LOD0") as MeshInstance3D
		near.mesh = shell.mesh
		gltf.free()
		var packed := PackedScene.new()
		if packed.pack(car) != OK or ResourceSaver.save(packed, output.path_join(file), ResourceSaver.FLAG_COMPRESS) != OK:
			push_error("Cannot save " + file)
			car.free()
			quit(1)
			return
		print("PACK ", file, " shell triangles=", near.mesh.get_faces().size()/3)
		car.free()
	print("HEADS_SAVED")
	quit()
