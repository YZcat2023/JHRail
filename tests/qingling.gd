extends SceneTree

func _init() -> void:
	var route := JHCatalog.route_by_id("qingling")
	var track := TrackPath.new()
	track.generate(route.seed)
	var field := TerrainField.new()
	field.build(track, route.seed + 17)
	var roads := RoadNetwork.new()
	roads.build_demo(track)
	roads.finalize(field, track)
	var doc := JHRailRouteDoc.from_catalog(route, track)
	var city := CitySystem.new()
	city.plan(doc.city_areas(), field, roads)
	var nodes := TrackBuilder.build(track, {"tunnel_spans":field.tunnel_spans})
	var ok := roads.underpasses.size() > 0 and field.tunnel_spans.size() == 1
	print("length=", track.length, " bridges=", roads.underpasses.size(), " tunnels=", field.tunnel_spans, " plans=", city._plans.size(), " pads=",city.pads.size())
	for i in 2:
		var p := track.point_at(track.length * i / 2, 0)
		var station: Node3D = nodes.root.get_node(JHCatalog.station_names("qingling")[i])
		print(station.name, " ", p, " ",station.get_child_count())
		ok = ok and station.get_child_count() == 18 and absf(p.z) < 0.1
	ok = ok and city._plans.size() == 2 and city.pads.size() > 0
	nodes.root.free()
	city.free()
	quit(0 if ok else 1)
