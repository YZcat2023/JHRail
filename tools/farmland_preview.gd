extends SceneTree
## --resolution 640x360 --script res://tools/farmland_preview.gd -- corn 1
## 只构建地形采样数据和农田。参数为作物 ID、季节 0..3。

func _initialize() -> void:
	_preview.call_deferred()

func _preview() -> void:
	var args := OS.get_cmdline_user_args()
	var crop := args[0] if args.size() else "corn"
	var season := int(args[1]) if args.size() > 1 else 1
	if FarmlandField.Catalog.index_of(crop) < 0 or season < 0 or season > 3:
		quit(1)
		return
	root.size = Vector2i(640, 360)
	var path := TrackPath.new()
	path.generate(20261215)
	var field := TerrainField.new()
	field.build(path, 8801)
	var farm := FarmlandField.new()
	root.add_child(farm)
	farm.setup(field, Callable(), [], 20261916, "medium", "north")
	var view_m := float(args[2]) if args.size() > 2 else 470.0
	var radii := FarmlandField.global_radii(view_m)
	farm.set_lod_radii(radii.x, radii.y)
	root.mesh_lod_threshold = clampf(376.0 / maxf(view_m, 1.0), 0.30, 2.0)
	farm.set_season(season)
	var target := Vector3.ZERO
	var best := -1.0
	for fd in farm.fields:
		if farm.Catalog.CROPS[int(fd.crop_idx)].id != crop:
			continue
		var mask := farm.mask_at(fd.x, fd.z)
		if mask > best:
			best = mask
			target = Vector3(fd.x, farm.ground_height_at(fd.x, fd.z), fd.z)
	if best <= 0.0:
		printerr("No visible field for ", crop)
		quit(1)
		return
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var cam := Camera3D.new()
	cam.environment = Environment.new()
	cam.environment.background_mode = Environment.BG_COLOR
	cam.environment.background_color = Color("c4d9e6")
	cam.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	cam.environment.ambient_light_color = Color("c2c9d0")
	cam.environment.ambient_light_energy = 0.48
	cam.fov = 38.0
	root.add_child(cam)
	cam.position = target + Vector3(-36, 13, 18)
	cam.look_at(target)
	farm.update_streaming(cam.position, true)
	print("LOD radii=", farm.lod_near_m(), "/", farm.lod_mid_m(), " counts=", farm.get_stats()["lod_counts"])
	print("farm ready ms=", Time.get_ticks_msec())
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var folder := "D:/TempFiles/" + Time.get_date_string_from_system().replace("-", "") + "-" + Time.get_time_string_from_system().replace(":", "").left(4) + "-farm-preview"
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		quit(1)
		return
	var file := folder.path_join("field-%d.png" % OS.get_process_id())
	if FileAccess.file_exists(file) or root.get_texture().get_image().save_png(file) != OK:
		quit(1)
		return
	print("preview ms=", Time.get_ticks_msec(), " file=", file)
	quit()
