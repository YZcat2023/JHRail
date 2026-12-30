extends SceneTree
## 22B 车厢驾驶位：机位、环顾范围、进入/退出与编组变化回退。
func _initialize()->void:
	call_deferred("run")

func run()->void:
	var track:=TrackPath.new()
	track.generate(2214)
	var consist:=Consist.by_preset("passenger")
	assert(consist.vehicles.size()>=2, "passenger preset needs a coach")
	var sim:=TrainSim.new(consist)
	var train:=TrainNode.new()
	root.add_child(train)
	train.setup(sim,track)
	assert(train.trailer_visual!=null, "trailer visual built by setup()")
	train.sync_to_track(sim.s)
	var rig:=CameraRig.new()
	root.add_child(rig)
	rig.setup(train,track)
	assert(rig.coach_cab_available(1), "index 1 must be a 22 coach")
	assert(not rig.coach_cab_available(0), "the loco is not a coach")
	assert(rig.enter_coach_cab(1))
	assert(rig.mode==CameraRig.Mode.COACH_CAB)
	var tf:=train.vehicle_world_transform(1)
	var local:=tf.affine_inverse()*rig.cam.global_position
	print("eye local=",local)
	# 眼高要落在端窗范围内（窗台 2.28、窗楣 2.96），才看得到线路而不是裙板。
	assert(local.y>2.28 and local.y<2.96, "eye height inside the end window band (%.2f)" % local.y)
	assert(local.z>-train.vehicle_length(1)*.5+1.5, "eye sits just behind the front end wall")
	var cab := train.find_child("CoachCabInterior",true,false) as VehicleInterior
	assert(cab != null and cab.visible, "coach cab interior built and visible")
	var car := train.trailer_visual.get_vehicle_node(1)
	var body_hidden := true
	for child in car.get_children():
		if child == cab:
			continue
		if child is Node3D and (child as Node3D).visible:
			body_hidden = false
	assert(body_hidden, "coach body meshes hidden in cab view")
	var fwd:=-(rig.cam.global_transform.basis.z)
	var coach_fwd:=-(tf.basis.z)
	assert(fwd.dot(coach_fwd)>.9, "view looks along the coach front")
	rig.coach_look(Vector2(4000,0))
	rig.update(0.016)
	assert(absf(rig.coach_yaw)<=CameraRig.COACH_LOOK_YAW_LIMIT+.001)
	rig.coach_look(Vector2(-8000,0))
	rig.update(0.016)
	print("yaw after look=",rig.coach_yaw)
	rig.orbit_zoom(-6.)
	assert(rig.coach_fov<=CameraRig.COACH_FOV_MAX+.001)
	rig.exit_coach_cab()
	assert(rig.mode==CameraRig.Mode.ORBIT and rig.orbit_target==1)
	assert(cab.visible==false, "cab interior hidden after exit")
	var body_back := false
	for child in car.get_children():
		if child != cab and child is Node3D and (child as Node3D).visible:
			body_back = true
	assert(body_back, "coach body meshes restored after exit")
	assert(String(CameraRig.mode_title(CameraRig.Mode.COACH_CAB))=="22B 驾驶位")
	assert(CameraRig.MODE_NAMES.size()==6, "cycle list keeps six entries")
	print("PASS 22B COACH CAB VIEW")
	quit()
