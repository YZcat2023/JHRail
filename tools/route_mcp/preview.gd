extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(640,360)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("JH_PREVIEW")))
	var doc := JHRailRouteDoc.new()
	doc.rail_datum = float(data.rail_datum)
	doc.rail_heights = data.rail_heights
	for row in data.rail_nodes:
		doc.rail_nodes[int(row[0])] = Vector2(row[1],row[2])
	for pair in data.rail_links:
		if not doc.connect_rail(int(pair[0]),int(pair[1])):
			printerr("connect_rail rejected ",pair)
			quit(2)
			return
	var focus: Array = doc.rail_links[int(data.focus)]
	var start := point(doc,focus[0])
	var finish := point(doc,focus[1])
	var center := start.lerp(finish,data.t)
	var axis := (finish-start).normalized()
	var budget := 5000.0
	for edge in doc.rail_links:
		var ends := [point(doc,edge[0]),point(doc,edge[1])]
		if Geometry3D.get_closest_point_to_segment(center,ends[0],ends[1]).distance_to(center)>105:
			continue
		budget -= ends[0].distance_to(ends[1])
		if budget < 0:
			printerr("Local geometry exceeds 5 km budget")
			quit(3)
			return
		var line := TrackPath.new()
		line.curve.closed = false
		line.curve.bake_interval = 0.5
		line.curve.add_point(ends[0])
		line.curve.add_point(ends[1])
		line.length = line.curve.get_baked_length()
		line.control_points = PackedVector3Array(ends)
		line._build_samples()
		var built := TrackBuilder.build(line,{"bed_style":doc.bed_style,"sleeper_style":doc.sleeper_style,"sleeper_spacing":doc.sleeper_spacing_m,"accessories":{"catenary":{"enabled":false}}})
		root.add_child(built.root)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48,35,0)
	root.add_child(sun)
	var cam := Camera3D.new()
	cam.environment = Environment.new()
	cam.environment.background_mode = Environment.BG_COLOR
	cam.environment.background_color = Color("afc7da")
	cam.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	cam.environment.ambient_light_color = Color.WHITE
	cam.environment.ambient_light_energy = 0.55
	cam.far = 85
	cam.fov = 48
	root.add_child(cam)
	axis.y = 0
	axis = axis.normalized().rotated(Vector3.UP,deg_to_rad(data.yaw))
	cam.look_at_from_position(center+axis*15+Vector3.UP*6,center)
	for i in 4:
		await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	quit(img.save_png(OS.get_environment("JH_OUTPUT")))

func point(doc: JHRailRouteDoc,id: int) -> Vector3:
	var p := doc.rail_pos(id)
	return Vector3(p.x,doc.rail_height(id),p.y)
