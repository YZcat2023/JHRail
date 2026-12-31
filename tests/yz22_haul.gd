extends SceneTree
const Yard=preload("res://src/editor/vehicle_placement.gd")
func _initialize()->void:
	call_deferred("run")

func run()->void:
	var host:=preload("res://src/main.gd").new()
	var track:=TrackPath.new()
	track.generate(2214)
	host.track=track
	var train:=TrainNode.new()
	train.add_child(train.cab_lamp)
	root.add_child(train)
	var sim:=TrainSim.new(Consist.single_ss1())
	host.train_node=train
	host.train_sim=sim
	train.track=track
	train.sim=sim
	train._load_model()
	assert(train.model_loaded)
	var baked:=load(TrainNode.MOBILE_LOD0_PATH).instantiate() as Node3D
	var collectors:=baked.find_children("pantograph_*","MeshInstance3D",true,false)
	assert(collectors.size()==2)
	for part:MeshInstance3D in collectors:
		assert(part.mesh.get_surface_count()==12)
		var lifted:=preload("res://src/train/ss1_collector.gd").raised(part.mesh,1. if part.name=="pantograph_A" else -1.,10.29)
		assert(absf(lifted.get_aabb().end.y-10.29)<.003)
	print("PASS MOBILE: two collectors, 12 surfaces each")
	baked.free()
	train._setup_plugin_parts()
	assert(train._collectors.size()==2)
	for end in [-1,1]:
		sim.travel_sign=end
		sim.pantograph_up=true
		train._sync_collectors()
		for item in train._collectors:
			var part:MeshInstance3D=item.mesh
			if item.end!=end:
				assert(part.mesh==item.rest)
				continue
			var h:float=(train._node_transform_in_train(part)*part.get_aabb()).end.y
			var error:=0.
			for i in part.mesh.get_surface_count():
				var p:PackedVector3Array=item.rest.surface_get_arrays(i)[0]
				var q:PackedVector3Array=part.mesh.surface_get_arrays(i)[0]
				for j in p.size():
					error=maxf(error,absf(q[0].distance_to(q[j])-p[0].distance_to(p[j])))
					if i in [3,6,7]:assert(q[j].distance_to(p[j])<.001)
			print(part.name," height=",h," max rigid error=",error, " scale=",part.scale)
			assert(error<.002 and absf(h-6)<.002)
	sim.pantograph_up=false
	train._sync_collectors(.8)
	for item in train._collectors:
		if item.end==sim.travel_sign:
			assert(is_equal_approx(item.lift,.5))
			assert(item.mesh.mesh.get_aabb().end.y > item.rest.get_aabb().end.y)
			assert(item.mesh.mesh.get_aabb().end.y < item.raised.get_aabb().end.y)
	sim.pantograph_up=true
	train._sync_collectors(.6)
	for item in train._collectors:
		if item.end==sim.travel_sign: assert(is_equal_approx(item.lift,.75))
	sim.pantograph_up=false
	train._sync_collectors()
	for item in train._collectors:assert(item.mesh.mesh==item.rest)
	train.detached_root=Node3D.new()
	root.add_child(train.detached_root)
	train.trailer_visual=TrailerVisual.new()
	root.add_child(train.trailer_visual)
	train.trailer_visual.setup(track,sim.consist)
	var cars:=[]
	var v:={"id":"yz22","reverse":false,"coach_options":{"serial":471025}}
	var c:=Yard.place(track,cars,[v],200.)
	cars.append_array(c.cars)
	var another:=Yard.place(track,cars,[v],213.)
	assert(another.joined)
	cars.append_array(another.cars)
	assert(cars[1].coach_options.serial!=cars[0].coach_options.serial)
	var group:=Yard.groups(track,cars)
	assert(group.size()==1)
	var set_data:=Yard.pack(cars,group[0])
	var duplicate:=Yard.place(track,cars,JSON.parse_string(JSON.stringify(set_data)),500.)
	assert(duplicate.cars.size()==2 and not duplicate.joined)
	var wrap:=Yard.place(track,[],set_data,0.)
	assert(Yard.groups(track,wrap.cars).size()==1)
	var doc:=JHRailRouteDoc.new()
	doc.scenery.vehicles=cars
	var restored:=JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
	assert(restored.scenery.vehicles.size()==2)
	host.sync_static_vehicles(restored)
	assert(host._yard_sets.size()==1)
	var events:=[]
	var stop:float=host._yard_sets[0].rear-sim.consist.vehicles[0].length_m*.5-Consist.VEHICLE_GAP_M
	sim.set_state(stop+2.,23.)
	host._resolve_yard_motion(stop-.4,events)
	assert(absf(sim.s-stop)<.0001 and sim.v==0. and events.is_empty())
	assert(host._yard_limit(stop,stop+.4)==stop)
	assert(absf(host._yard_limit(stop,stop-.4)-(stop-.4))<.001)
	var attach:float=host._yard_sets[0].front+sim.consist.tail_behind_first_m()+Consist.VEHICLE_GAP_M
	sim.travel_sign=-1
	sim.set_state(attach-.9,2.)
	host._resolve_yard_motion(attach+.09,events)
	assert(events.size()==1)
	print("PASS swept nose stop, reverse pickup")
	assert(host._static_cars.is_empty())
	assert(sim.consist.trailer_count()==2 and train.trailer_visual.trailer_count()==2)
	var coach = train.trailer_visual.get_vehicle_node(1)
	for pair in [[44,0],[46,0],[49,1],[44,1],[159,2],[145,2],[141,1],[41,0]]:
		coach.update_lod(pair[0])
		assert(coach.lod_index==pair[1])
		train.trailer_visual.set_cab_view_active(-1)
		assert(int(coach.get_node("Near").visible)+int(coach.get_node("Medium").visible)+int(coach.get_node("Far").visible)==1)
	coach.set_exterior_enabled(false)
	coach.update_lod(200)
	assert(not coach.get_node("Far").visible)
	coach.set_exterior_enabled(true)
	assert(coach.get_node("Far").visible)
	print("PASS coach LOD hysteresis and cab visibility")
	print("coupled: ",sim.consist.summary())
	assert(train.uncouple_at(0).ok)
	assert(train.detached_cuts.size()==1)
	sim.s-=.09
	train.step_detached(.016)
	assert(sim.consist.trailer_count()==2)
	assert(Consist.by_preset("passenger").trailer_count()==3)
	print("PASS YARD / SS1 / YZ22")
	host.free()
	quit()
