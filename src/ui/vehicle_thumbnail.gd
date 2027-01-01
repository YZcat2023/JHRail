extends RefCounted
## Same lighting and framing for shipped cards and models selected in the editor.
## Takes ownership of node along with the temporary viewport.
static func render(host: Node, node: Node3D, size: Vector2i) -> Image:
	var vp := SubViewport.new()
	vp.size = size
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	host.add_child(vp)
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
	sun.rotation_degrees = Vector3(-32, -46, 0)
	sun.light_energy = 1.5
	world.add_child(sun)
	world.add_child(node)
	await host.get_tree().process_frame
	await host.get_tree().process_frame
	var box := _world_aabb(node)
	if box.size.length() < 0.01:
		vp.queue_free()
		return null
	var center := box.get_center()
	var radius := maxf(box.size.length() * 0.5, 0.5)
	var cam := Camera3D.new()
	cam.fov = 30.0
	cam.current = true
	world.add_child(cam)
	cam.look_at_from_position(center + Vector3(1.0, 0.42, 1.0).normalized() * radius * 1.94, center + Vector3(0.0, 0.10, 0.0), Vector3.UP)
	cam.near = maxf(radius * 0.01, 0.05)
	cam.far = radius * 20.0 + 50.0
	await host.get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img


static func _world_aabb(n: Node) -> AABB:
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
