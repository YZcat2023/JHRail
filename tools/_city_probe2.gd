extends SceneTree
func _init() -> void:
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8801)
	var net := RoadNetwork.new()
	net.build_demo(track)
	net.finalize(field)
	var best := Vector2.ZERO
	var best_score := -1e9
	for iz in range(-80, 81, 5):
		for ix in range(-80, 81, 5):
			var x := float(ix) * 4.0
			var z := float(iz) * 4.0
			if absf(x) > 320.0 or absf(z) > 320.0:
				continue
			var d: float = field.distance_to_track(x, z)
			var rd: float = net.distance_to_center(x, z)
			var score := minf(d, 60.0) + minf(rd, 30.0) * 1.5
			if score > best_score:
				best_score = score
				best = Vector2(x, z)
	print("center=", best, " track_d=", field.distance_to_track(best.x, best.y), " road_d=", net.distance_to_center(best.x, best.y))
	var cs := CitySystem.new()
	get_root().add_child(cs)
	var area := {"id": "t", "x0": best.x - 48, "z0": best.y - 36, "x1": best.x + 48, "z1": best.y + 36, "seed": 424242, "style": "auto", "density": 1.0}
	cs.plan([area], field, net)
	var p: Dictionary = cs._plans[0]
	print("L=", float(p["u1"]) - float(p["u0"]), " v_lim=", p["v_lim"], " sites=", p["sites"].size(), " buildings=", p["buildings"].size())
	for b in p["buildings"]:
		print("  b side=", b["side"], " u=", snappedf(float(b["u0"]), 0.1), "..", snappedf(float(b["u1"]), 0.1), " depth=", snappedf(float(b["depth"]), 0.1), " floors=", b["floors"])
	# road distance samples across z at center x
	for dz in range(-36, 37, 6):
		print("   z=", best.y + dz, " road_d=", snappedf(net.distance_to_center(best.x, best.y + dz), 0.1), " track_d=", snappedf(field.distance_to_track(best.x, best.y + dz), 0.1), " h=", snappedf(field.height_at(best.x, best.y + dz), 0.1))
	cs.queue_free()
	quit()
