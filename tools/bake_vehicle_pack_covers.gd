extends SceneTree
## 车辆包封面烘焙：每个 plugins/vehicles/<包>/ 目录渲染一张真车 512×288 封面，
## 存成 <包>/jhr_preview.png，插件管理卡片直接读这张图，不再用程序假风景。
## 用法：godot_console.exe --path <项目根> --script tools/bake_vehicle_pack_covers.gd

const OUT_NAME := "jhr_preview.png"
const SIZE := Vector2i(336, 296)


func _init() -> void:
	var packs := {}
	for spec in VehicleRegistry.catalog():
		var folder := spec.manifest_path.get_base_dir()
		if not packs.has(folder):
			packs[folder] = []
		(packs[folder] as Array).append(spec)
	var done := 0
	for folder in packs:
		if await _bake_pack(String(folder), packs[folder]):
			done += 1
	print("baked_packs=", done, " total=", packs.size())
	quit()


func _bake_pack(folder: String, specs: Array) -> bool:
	var scene_path := ""
	for spec in specs:
		var p := String(spec.model_path)
		if p == "" and String(spec.side_view_path) != "":
			p = String(spec.side_view_path)
		if p == "" or not ResourceLoader.exists(p):
			continue
		scene_path = p
		break
	if scene_path == "":
		print("skip ", folder, "：没有可渲染的模型")
		return false
	var packed := load(scene_path) as PackedScene
	if packed == null:
		print("skip ", folder, "：载入失败 ", scene_path)
		return false
	var vp := SubViewport.new()
	vp.size = SIZE
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var world := Node3D.new()
	vp.add_child(world)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.095, 0.125)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.60, 0.72, 0.86)
	env.ambient_light_energy = 1.05
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, -42, 0)
	sun.light_energy = 1.45
	world.add_child(sun)
	var node := packed.instantiate() as Node3D
	world.add_child(node)
	await process_frame
	await process_frame
	var box := _world_aabb(node)
	if box.size.length() < 0.01:
		print("skip ", folder, "：没有网格")
		vp.queue_free()
		return false
	var center := box.get_center()
	var radius := maxf(box.size.length() * 0.5, 0.5)
	var cam := Camera3D.new()
	cam.fov = 27.0
	cam.current = true
	world.add_child(cam)
	cam.look_at_from_position(center + Vector3(1.0, 0.46, 0.86).normalized() * radius * 2.15, center, Vector3.UP)
	cam.near = maxf(radius * 0.01, 0.05)
	cam.far = radius * 20.0 + 50.0
	await process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	var ok := false
	if img != null and not img.is_empty():
		var target := folder.path_join(OUT_NAME)
		ok = img.save_png(target) == OK
		print("cover ", target, " size=", img.get_size(), " ok=", ok)
	vp.queue_free()
	await process_frame
	return ok


func _world_aabb(n: Node) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array = [n]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and (cur as MeshInstance3D).mesh != null:
			var mi := cur as MeshInstance3D
			var b: AABB = mi.global_transform * mi.mesh.get_aabb()
			if first:
				box = b
				first = false
			else:
				box = box.merge(b)
		for c in cur.get_children():
			stack.append(c)
	return box
