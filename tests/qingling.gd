extends SceneTree

func _init() -> void:
	call_deferred("run")

func run() -> void:
	var line := TrackPath.new()
	line.generate(20001021)
	var loop := TrackPath.new()
	loop.generate(20261215)
	assert(loop.sample_transform(loop.length).origin.is_equal_approx(loop.sample_transform(0).origin))
	var field := TerrainField.new()
	field.build(line,20001038)
	var task := JHRailTaskDoc.create_for_route("qingling",line.length)
	print("L=",line.length," closed=",line.curve.closed," ends=",line.point_at(0,0),line.point_at(line.length,0)," terrain=",field.tunnel_spans," validation=",task.validate(line.length))
	var ok: bool = not line.curve.closed and line.length>3000 and line.length<4000 and task.validate(line.length)[0].level=="ok"
	var signals := SignalSystem.new()
	root.add_child(signals)
	signals.setup(line)
	for j in signals.signalling.block_count:
		var u := signals.signalling.signal_boundary(j)
		print("signal ",u," ",line.point_at(u,0))
		ok = ok and field.tunnel_span_index_at(u)<0
	var built := TrackBuilder.build(line,{"tunnel_spans":field.tunnel_spans})
	var stream = built.stream
	root.add_child(stream)
	var sim := TrainSim.new(Consist.single_ss1("单5700"))
	sim.s = line.length*0.03
	stream.advance(sim,150)
	ok = ok and stream.elapsed<0 and sim.consist.vehicles.size()==1
	sim.v = 1
	stream.advance(sim,119.99)
	ok = ok and is_equal_approx(stream.ai_s,line.length*0.97)
	stream.advance(sim,1)
	ok = ok and stream.ai_s<line.length*0.97
	print("departure ",stream.elapsed," ai=",stream.ai_s," stats=",built.stats)
	var scenery := preload("res://tools/offline_scenery.gd").new()
	root.add_child(scenery)
	for id in ["cosmo_spruce","cosmo_ash","cosmo_bush","old_flat_dorm_0"]:
		scenery.register_prop(id,{"category":"tree","builder":func(): return BoxMesh.new(),"weight":1.0,"scale":Vector2.ONE})
	scenery.generate(line,field,1)
	for j in 12:
		sim.s = line.length*(j+0.1)/12
		stream.advance(sim,12)
		scenery.update_streaming(sim.s)
		await process_frame
		print("step ",j," blocks=",stream.blocks.keys()," ai=",stream.other!=null," scenery=",scenery.chunks.size()," count=",scenery.total_instances)
		ok = ok and stream.blocks.size()==line.live_blocks(sim.s).size() and built.stats.masts>0 and built.stats.fence_posts>0
		if j == 3: ok = ok and stream.find_child("禾水双线大桥",true,false)!=null
		if j == 5:
			var plant_counts := {}
			scenery._ridge_grove(plant_counts)
			var trees := (plant_counts.get("cosmo_spruce",[]) as Array).size()+(plant_counts.get("cosmo_ash",[]) as Array).size()
			var bushes := (plant_counts.get("cosmo_bush",[]) as Array).size()
			print("ridge sample trees=",trees," bushes=",bushes)
			ok = ok and trees>100 and bushes>100
		if j == 7: ok = ok and stream.other!=null
		if j == 11: ok = ok and stream.other==null
	var limits := sim.terminal_limits(line.length)
	for direction in [1,-1]:
		sim.reset()
		sim.select_direction(direction)
		var edge := limits.y if direction>0 else limits.x
		sim.set_state(edge-direction*0.01,40)
		var odo := sim.odometer
		for frame in 30:
			sim.emergency = false
			sim.brake = 0
			sim.throttle = 1
			sim.update(1.0/60,INF,line.length)
			ok = ok and sim.s==edge and sim.v==0 and sim.emergency and sim.throttle==0 and sim.brake==1
		print("terminal ",edge," v=",sim.v," distance=",sim.odometer-odo)
		ok = ok and absf(sim.odometer-odo-0.01)<0.0001
		ok = ok and sim.select_direction(-direction)
		sim.emergency = false
		sim.brake = 0
		sim.throttle = 1
		sim.update(0.1,INF,line.length)
		ok = ok and sim.v>0 and (sim.s-edge)*direction<0
	var weather := WeatherModel.new(1,10.0)
	weather.update(360.0)
	ok = ok and absf(weather.time_hours-10.1)<0.001 and not weather.auto_weather
	signals.queue_free()
	stream.queue_free()
	scenery.queue_free()
	await process_frame
	print("PASS=",ok)
	quit(0 if ok else 1)
