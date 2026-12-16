extends SceneTree
class World extends Node3D:
	var current_route_doc := JHRailRouteDoc.new()
func _initialize():
	run.call_deferred()
func run():
	var world := World.new()
	root.add_child(world)
	var sc := SceneryGenerator.new()
	sc.name = "Scenery"
	world.add_child(sc)
	var track := TrackPath.new()
	track.generate(98)
	var field := TerrainField.new()
	field.relief_strength = 5
	field.build(track, 51)
	sc.field = field
	var doc := world.current_route_doc
	doc.reset_default_loop()
	doc.set_accessory_enabled("fence",true)
	doc.add_accessory_exclusion("fence",1,3)
	var cam := Camera3D.new()
	world.add_child(cam)
	var best := -1.0
	var fr := track.sample_transform(32)
	for u in range(10,75):
		var a := track.point_at(u-5,24,0)
		var b := track.point_at(u+5,24,0)
		var delta := absf(clampf(field.natural_height_at(a.x,a.z),-1,3)-clampf(field.natural_height_at(b.x,b.z),-1,3))
		if delta > best:
			best = delta
			fr = track.sample_transform(u)
	cam.position = fr*Vector3(10.5,1.33,2.45)
	cam.look_at(fr*Vector3(4.8,0.68,0))
	cam.fov = 50
	var light := DirectionalLight3D.new()
	world.add_child(light)
	light.rotation_degrees = Vector3(-45,45,0)
	light.shadow_enabled = true
	light.light_energy = 1.35
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("bed2df")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.55
	cam.environment = env
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(800,800)
	ground.mesh = plane
	var earth := StandardMaterial3D.new()
	earth.albedo_color = Color("948069")
	ground.material_override = earth
	world.add_child(ground)
	root.msaa_3d = Viewport.MSAA_4X
	for style in range(6):
		doc.accessories.fence.style = style
		world.current_route_doc = JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
		assert(world.current_route_doc.accessories.fence.style == style)
		assert(world.current_route_doc.accessory_exclusions("fence").size()==1)
		var result := TrackBuilder.build(track,{"accessories":{"fence":{"enabled":true,"spans":[Vector2(0,85)]}}})
		world.add_child(result.root)
		var fence = result.root.get_node("LineFence")
		assert(fence.materials.Cast.normal_texture != null and fence.materials.Frame.normal_texture != null)
		sc.base_seed += 333
		sc.building_pads = [{"x":fr.origin.x,"z":fr.origin.z},{"x":fr.origin.x+10,"z":fr.origin.z}]
		sc.generated.emit({})
		assert(fence.sector_styles[0] in [3,4] if style==0 else fence.sector_styles[0]==style)
		sc.building_pads.clear()
		sc.generated.emit({})
		assert(fence.sector_styles[0] in [1,2,5] if style==0 else fence.sector_styles[0]==style)
		print("PASS style ",style, " sectors ",fence.sector_styles.size())
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://captures/fence_%s.png"%style)
		result.root.free()
	quit()
