extends SceneTree

var failed := false

func check(ok: bool,info: String) -> void:
	if not ok:
		push_error(info)
		failed = true
	else: print("PASS ",info)

func _init() -> void:
	call_deferred("run")

func run() -> void:
	var brush_doc := JHRailRouteDoc.new()
	var editor := JHRailRouteEditor.new()
	editor.doc = brush_doc
	editor.active_tab = "ground"
	editor.surface_tool = "extend"
	editor.finish_water_path([[816.2,306.0,0.0]])
	var grid := TerrainField.Footprint.new()
	grid.reset(brush_doc.ground.coverage)
	check(grid.contains(811,301) and grid.contains(819,309) and not grid.contains(821,301) and not grid.contains(809,301),"one 10 m cell per click")
	editor.finish_water_path([[815,305,0],[865,305,0]])
	grid.reset(brush_doc.ground.coverage)
	check(grid.contains(845,305) and grid.contains(865,305) and not grid.contains(845,315),"10 m brush drag")
	editor.surface_tool = "cut"
	editor.finish_water_path([[845,305,0]])
	grid.reset(brush_doc.ground.coverage)
	check(not grid.contains(845,305) and grid.contains(835,305) and grid.contains(855,305),"erase exactly one cell")
	editor.free()
	var line := TrackPath.new()
	line.generate(TrackPath.XIHE)
	check(not line.curve.closed and absf(line.length-3000)<0.01,"Xihe 3000 m %.4f"%line.length)
	var doc := JHRailRouteDoc.from_catalog(JHCatalog.route_by_id("xihe"),line)
	var restored := TrackPath.new()
	JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict()))).build_track(restored)
	check(restored.seed_value==TrackPath.XIHE and not restored.curve.closed and absf(restored.length-3000.0)<0.01,"open line roundtrip")
	var task := JHRailTaskDoc.create_for_route("xihe",line.length)
	check(task.validate(line.length)[0].level=="ok","station timetable")
	var field := TerrainField.new()
	field.build(line,TrackPath.XIHE+17)
	var cells := 0
	for tile in field.footprint.tiles.values(): cells+=tile.size()
	check(cells==4800,"strip coverage %d m2"%(cells*100))
	var valid := true
	for u in range(1,3000,2):
		for lat in [-80.01,-79.99,0.0,79.99,80.01]:
			var p := line.point_at(u,lat)
			if field.in_bounds(p.x,p.z)!=(absf(lat)<80): valid = false
	check(valid,"both 80 m sides")
	var terrain := Terrain.new()
	root.add_child(terrain)
	terrain.build(field)
	var seen := {}
	var timings := []
	var peak := 0
	for u in range(0,3000,2):
		var eye := line.point_at(u,0,3)
		var tick := Time.get_ticks_usec()
		terrain.update_view(eye,400)
		timings.append(Time.get_ticks_usec()-tick)
		var faces := 0
		for tile in terrain.tiles.active.values():
			if tile.node.visible: faces += tile.indices[tile.level].size()/3
		peak = maxi(faces,peak)
	timings.sort()
	print("BENCH 400m 1500 camera steps (2m), us: median=",timings[750]," p95=",timings[1425]," p99=",timings[1485]," max=",timings[-1]," peak_faces=",peak)
	var sample := Vector2i.ZERO
	for u in [1500,1300,1180]:
		terrain.update_view(line.point_at(u,0,3),400)
		var tile: Dictionary = terrain.tiles.active[sample]
		seen[tile.level] = tile.node.mesh.surface_get_array_index_len(0)/3
	for u in [10,180,750,1500,2460,2890]:
		var eye := line.point_at(u,0,3)
		terrain.update_view(eye,400)
		for tile in terrain.tiles.active.values():
			if tile.node.visible:
				var bb: AABB = tile.bounds
				valid = valid and eye.distance_to(eye.clamp(bb.position,bb.end))<400
	check(valid and seen.size()==3 and seen[0]>seen[1] and seen[1]>seen[2],"LOD faces %s"%str(seen))
	var blank := JHRailRouteDoc.new()
	field.apply_terrain_params(blank.terrain_params())
	terrain.update_view(Vector3.ZERO,400)
	terrain.edit_patch(Rect2i())
	check(terrain.triangle_count==200 and field.in_bounds(49.9,-49.9) and not field.in_bounds(51,0),"100 m starter")
	var flat := true
	for tile in terrain.tiles.active.values():
		for v in tile.arrays[Mesh.ARRAY_VERTEX]:
			if absf(v.y)>0.001: flat=false
	check(flat,"flat starter")
	var blank_track := TrackPath.new()
	blank_track.generate(TrackPath.BLANK)
	var patch := TerrainField.new()
	patch.build(blank_track,TrackPath.BLANK+17)
	patch.set_sculpt([{"kind":"raise","radius":1.5,"depth":0.04,"path":[[23.2,26.4,0.0]]},{"kind":"dig","radius":6.0,"depth":0.05,"path":[[-23.2,-26.4,0.0]]}])
	var builder := Terrain.Tiles.new()
	builder.field = patch
	var test_tile := builder.build_tile(Vector2i.ZERO)
	var found := false
	for v in test_tile.arrays[Mesh.ARRAY_VERTEX]:
		if v.distance_to(Vector3(23.2,0.04,26.4))<0.001: found=true
	check(found and builder.spacing(Vector2i(2,2))==2 and builder.spacing(Vector2i(-3,-3))==5 and builder.spacing(Vector2i.ZERO)==10,"10/5/2 m stages and 4 cm off-center peak")
	var brush := VegetationBrush.new()
	brush.watch_document(blank)
	blank.ground.coverage.append({"radius":12,"path":[[860,300],[915,300]]})
	brush.checkpoint()
	blank.ground.coverage.append({"radius":8,"path":[[900,300]],"erase":true})
	brush.checkpoint()
	check(brush.restore(false) and blank.ground.coverage.size()==2,"undo erase")
	check(brush.restore(true) and blank.ground.coverage.size()==3,"redo erase")
	brush.free()
	var copy := JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(blank.to_dict())))
	field.apply_terrain_params(copy.terrain_params())
	check(field.in_bounds(875,300) and not field.in_bounds(900,300) and not field.in_bounds(450,150),"isolated brush, gap and cut after reload")
	terrain.edit_patch(Rect2i())
	terrain.update_view(Vector3(900,5,300),400)
	check(terrain.triangle_count>0 and terrain.triangle_count<300,"distant tiles only")
	terrain.queue_free()
	await process_frame
	quit(1 if failed else 0)
