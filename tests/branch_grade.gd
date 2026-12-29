extends SceneTree

class TestGrade extends TerrainField:
	func ungraded_height(x: float,_z: float) -> float:
		if x< -40: return -10
		if x>40: return 15
		return 3.0

func _initialize():
	run.call_deferred()

func run():
	var world = load("res://src/main.gd").new()
	var doc := JHRailRouteDoc.new()
	doc.reset_default_loop()
	world.track = TrackPath.new()
	doc.build_track(world.track)
	world.field = TestGrade.new()
	world.field.build(world.track,12)
	world.terrain = Terrain.new()
	world.add_child(world.terrain)
	world.terrain.build(world.field)
	var first := doc.add_rail_node(Vector2(-120,0))
	doc.begin_grade(first,world.field)
	assert(is_equal_approx(doc.rail_datum,-9.24))
	doc.add_rail_node(Vector2(120,0),first)
	doc.rail_datum = 1.0
	var copy := JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
	assert(copy.rail_height(first)==1.0)
	world.sync_rail_links(copy)
	var node: Node = world._rail_links.values()[0]
	var works = node.get_meta("works")
	print("bridge=",works.bridges," tunnel=",works.tunnels," slopes=",works.slopes)
	assert(works.bridges.size()==1 and works.tunnels.size()==1 and works.slopes.size()>0)
	assert(node.has_node("Deck") and node.has_node("Pier") and node.has_node("Tunnels"))
	assert(world.field.mesh_height_at(-80,0)< -9)
	assert(world.field.mesh_height_at(80,0)>14)
	assert(absf(world.field.mesh_height_at(0,0)-0.24)<0.02)
	copy.rail_links.clear()
	world.sync_rail_links(copy)
	assert(is_equal_approx(world.field.mesh_height_at(0,0),3.0))
	world.free()
	var editor := JHRailRouteEditor.new()
	root.add_child(editor)
	editor.setup(null)
	editor.open("railway",doc)
	editor._track_picker("bridge",[{"id":"beam","name":"梁桥"}])
	var view := editor.tree_picker.find_children("*","SubViewport",true,false)[0] as SubViewport
	assert(view.has_node("Deck") and view.has_node("Pier"))
	editor._track_picker("tunnel",[{"id":"masonry","name":"石砌洞门"}])
	view = editor.tree_picker.find_children("*","SubViewport",true,false)[0] as SubViewport
	assert(view.has_node("Tunnels"))
	print("GRADE_PASS")
	quit()
