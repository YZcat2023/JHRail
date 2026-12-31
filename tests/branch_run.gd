extends SceneTree

const Run := preload("res://src/core/branch_run.gd")
var errors := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		push_error(label)

func _initialize() -> void:
	for sign_value: int in [-1, 1]:
		var terminal_sim := TrainSim.new()
		var bounds := terminal_sim.terminal_limits(1000.0)
		var endpoint := bounds.y if sign_value > 0 else bounds.x
		terminal_sim.select_direction(sign_value)
		terminal_sim.set_state(endpoint - sign_value * 0.1, 5.0)
		terminal_sim.update(0.1, INF, 1000.0)
		check(terminal_sim.stopped_at_terminal and terminal_sim.emergency and terminal_sim.s == endpoint, "terminal stop")
		check(terminal_sim.release_terminal_brake(), "terminal release")
		for frame in 60:
			terminal_sim.update(1.0 / 60.0, INF, 1000.0)
		check(not terminal_sim.emergency and terminal_sim.brake == 0.0 and terminal_sim.s == endpoint, "terminal release persists")
		terminal_sim.select_direction(-sign_value)
		terminal_sim.throttle = 1.0
		for frame in 120:
			terminal_sim.update(1.0 / 60.0, INF, 1000.0)
		check((terminal_sim.s - endpoint) * sign_value < 0.0, "reverse away from terminal")
	var doc := JHRailRouteDoc.new()
	doc.route_id = "qingling"
	doc.control_points.assign([Vector2.ZERO,Vector2(100,0),Vector2(200,0),Vector2(300,0),Vector2(400,0)])
	var track := TrackPath.new()
	track.from_control_points(doc.control_points,TrackPath.BASE_Y,true)
	var middle := doc.add_rail_node(Vector2(200,40),1)
	doc.rail_links.append([3,middle])
	var nodes := []
	for edge in doc.rail_links:
		var node := Node3D.new()
		var line := TrackPath.new()
		for id in edge:
			var p := doc.rail_pos(id)
			line.curve.add_point(Vector3(p.x,TrackPath.BASE_Y,p.y))
		line.length = line.curve.get_baked_length()
		node.set_meta("line",line)
		nodes.append(node)
	var system := SignalSystem.new()
	var blade := preload("res://src/core/turnout.gd").new()
	blade.number = 6
	blade.transform = Transform3D(Basis.looking_at(Vector3.RIGHT),Vector3(100,TrackPath.BASE_Y,0))
	nodes[0].add_child(blade)
	var branch: TrackPath = nodes[0].get_meta("line")
	var finish := (TrackPath.GAUGE+1.375)*blade.number
	branch.curve.set_point_position(0,blade.transform*Vector3(blade._offset(finish),0,-finish))
	branch.length = branch.curve.get_baked_length()
	system.track = track
	var run := Run.new()
	for mode in ["merge","blocked","end","red","dark","unproved"]:
		var sim := TrainSim.new()
		sim.s = 50
		system.signalling.configure(track.length,8,0.5)
		system.trip_active = false
		blade.travel = 0
		var blocks := system.signalling
		if mode == "end": doc.rail_links.pop_back()
		if mode == "red": blocks.set_manual_occupied(blocks.block_index_at(76),true)
		if mode == "blocked": blocks.set_manual_occupied(blocks.block_index_at(301),true)
		if mode == "dark": blocks.set_lamp_fault(blocks.block_index_at(301),0,true)
		blocks.set_manual_occupied(blocks.block_index_at(180),true)
		var active := nodes.slice(0,doc.rail_links.size())
		print(mode," ",run.toggle(doc,track,active,sim))
		check(run.main != null,"selection")
		if run.main == null: continue
		check(blade.target == 1,"switch commanded")
		if mode != "unproved": blade.travel = 1
		check(absf(run.sample_transform(run.entry+10).origin.z-blade._offset(10))<0.05,"turnout geometry")
		check(absf(run.sample_transform(run.entry+109).origin.z-40)<1,"branch geometry")
		var entered := false
		for i in 700:
			sim.v = 6
			var start := run.step(sim,0.1,INF,track,system)
			run.signal_step(system,start,sim,[])
			if run.main != null and run.progress > 2 and not entered:
				entered = true
				check(run.locked and is_equal_approx(sim.s,run.entry),"locked")
				check(run.sample_transform(run.entry-5).origin.z == 0,"tail on main")
			if system.trip_active or sim.stopped_at_terminal or run.main == null: break
		print("  head=",sim.s," distance=",sim.odometer," stop=",sim.stopped_at_terminal," trip=",system.trip_active)
		if mode == "unproved":
			check(sim.stopped_at_terminal and sim.s < 91 and not entered,"switch not proved")
		elif mode == "red":
			check(system.trip_active and not entered,"entry red")
		else:
			check(entered and not system.trip_active,"bypass")
			if mode == "merge":
				check(run.main == null and sim.s > 315,"merge release")
			else:
				check(blocks.train_occupied.count(1) == 0,"entry released")
				check(sim.v == 0 and sim.stopped_at_terminal and absf(run.progress-sim.terminal_limits(run.span).y)<0.01,"stop")
				sim.travel_sign = -1
				for i in 500:
					sim.v = 5
					run.step(sim,0.1,INF,track,system)
					if run.main == null: break
				check(run.main == null and sim.s < 95,"back out")
		if mode == "end": doc.rail_links.append([3,middle])
		run.clear()
		check(blade.target == 0,"switch restored")
	blade._moving.free()
	for node in nodes: node.free()
	system.free()
	print("branch_run failures=",errors)
	quit(errors)
