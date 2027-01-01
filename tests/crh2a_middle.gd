extends SceneTree
const Yard=preload("res://src/editor/vehicle_placement.gd")
const Views=preload("res://src/train/vehicle_side_views.gd")
var failures:=0

func check(condition:bool,msg:String)->void:
	if not condition:
		failures+=1
		push_error(msg)

func _initialize():
	_run.call_deferred()

func _run():
	var ui:=JHRailPluginManagerWindow.new()
	var packs:=ui._collect_entries().filter(func(e): return e.get("vehicle_id","")=="crh2a")
	check(packs.size()==1 and packs[0].vehicle_items.size()==16,"plugin catalog")
	if packs.size():
		print("Plugin manager: ",packs[0].name," ",packs[0].vehicle_items.map(func(i):return i.model_name))
	ui.free()
	var rail:=TrackPath.new()
	var points:=[]
	for j in 44: points.append(Vector2(510*cos(.04*j),510*sin(.04*j)))
	rail.from_control_points(points,TrackPath.BASE_Y,true)
	var camera:=Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	for series in [2455,2032]:
		var con:=Consist.new()
		var request:=[]
		for i in range(2,8):
			var id:=("crh2a_0" if series==2455 else "crh2a_2032_0")+str(i)
			var v:=VehicleRegistry.build(id)
			check(v!=null and not v.used_fallback and v.id==id,id)
			con.add(v)
			request.append({"id":id,"reverse":false})
			var stage:=Node3D.new()
			var box:=Views.build_meshes(v,stage,true)
			check(box.size.z>24.4 and box.size.x>3.35,id+" garage")
			stage.free()
		var placement:=Yard.place(rail,[],request,415.)
		check(placement.has("cars") and Yard.groups(rail,placement.cars).size()==1,"yard layout")
		if placement.has("cars"):
			var tail_row:Dictionary=placement.cars.pop_back()
			var res:=Yard.place(rail,placement.cars,[tail_row],float(tail_row.rail_s))
			check(res.get("joined",false),"yard automatic snap")
		check(con.powered_count()==4 and is_equal_approx(con.total_length_with_gaps_m(),150.),"six-car pitch")
		var train:=TrainNode.new()
		train.remote_silent=true
		train.add_child(train.cab_lamp)
		root.add_child(train)
		train.sim=TrainSim.new(con)
		train.sim.s=480.
		train.track=rail
		var tv:=TrailerVisual.new()
		train.add_child(tv)
		tv.setup(rail,con,true)
		tv.sync_to_track(480.)
		var last:Node3D
		for i in 6:
			var car:Node3D=tv.get_vehicle_node(i)
			var counts:=[]
			for d in [20,140,410]:
				camera.global_position=car.global_position+Vector3.RIGHT*d
				car._process(.1)
				var lod:=0 if d<85 else (1 if d<310 else 2)
				var tris:=0
				check(car._level==lod,"LOD distance")
				for mi:MeshInstance3D in car.find_children("*","MeshInstance3D",true,false):
					if not mi.has_meta("lod_level"): continue
					check(mi.visible==(int(mi.get_meta("lod_level"))==lod),"LOD overlap")
					if not mi.visible: continue
					for j in mi.mesh.get_surface_count():
						tris+=int(mi.mesh.surface_get_array_index_len(j)/3.)
						check(mi.get_active_material(j).cull_mode==BaseMaterial3D.CULL_BACK,"backface")
				counts.append(tris)
			check(counts[0]>counts[1] and counts[1]>counts[2],"detail reduction")
			print(car.name," LOD=",counts)
			camera.global_position=car.global_position+Vector3.RIGHT*10.
			car._process(0.)
			if last:
				last._fit_hose(1)
				car._fit_hose(-1)
				var a:Node3D=last._ends[1][7]
				var b:Node3D=car._ends[-1][7]
				check(a.to_global(Vector3.UP*.5).distance_to(b.to_global(Vector3.UP*.5))<.002,"hose joint")
			last=car
			check(absf(car.get_node("bogey_A").rotation.y)>.002,"curve yaw")
			if i in [2,4]:
				train.sim.pantograph_up=false
				car._process(3.)
				var shoe:=car.get_node("Collector/Shoe") as Node3D
				check(shoe.position.y<.25,"collector down")
				train.sim.pantograph_up=true
				train.sim.travel_sign=1 if i==4 else -1
				car._process(3.)
				check(absf(shoe.position.y+4.16+.12-6.)<.001,"contact wire height")
			car.set_sun_height(-.2)
			check(car._lamps[0].visible,"interior light")
			car.set_sun_height(.2)
			check(not car._lamps[0].visible,"daylight")
		var wheel:Node3D=last.find_children("wheel_*","Node3D",true,false)[0]
		var start:=wheel.rotation.z
		tv.sync_to_track(480.43)
		check(absf(wheel.rotation.z-start+1.)<.001,"forward")
		tv.sync_to_track(480.43)
		check(absf(wheel.rotation.z-start+1.)<.001,"stop")
		tv.sync_to_track(480.)
		check(absf(wheel.rotation.z-start)<.001,"reverse")
		check(not tv.command_doors(1,true,5.),"speed lock")
		check(tv.command_doors(1,true,0.),"station open")
		last._process(2.)
		check(last.get_node("DoorR").position.z>.89 and last.get_node("DoorRRear").position.z<-.89,"door direction")
		train.free()
		camera.position=Vector3.ZERO
		var drive:=TrainNode.new()
		drive.remote_silent=true
		root.add_child(drive)
		var sim:=TrainSim.new(con)
		sim.s=400.
		drive.setup(sim,rail)
		drive.sync_to_track(410.)
		camera.global_position=drive.global_position+Vector3.RIGHT*14.
		await process_frame
		await process_frame
		for part in drive.loco_model.find_children("*","MeshInstance3D",true,false):
			if part.has_meta("lod_level"):
				check(part.visible==(part.get_meta("lod_level")==0),"leading mesh visibility")
		check(drive.model_loaded and absf(drive.model_info.scale-1.)<.0001,"actual driving model pitch")
		check(drive.trailer_visual.trailer_count()==5,"trailing vehicles")
		drive.free()
	print("CRH2A_MIDDLE failures=",failures)
	quit(1 if failures else 0)
