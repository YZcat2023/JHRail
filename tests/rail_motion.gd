extends SceneTree
## godot_console.exe --headless --path . --script res://tests/rail_motion.gd

var failures := 0
var ground_y := 0.0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
	print("PASS | " if ok else "FAIL | ", label)

func _run() -> void:
	root.content_scale_size = Vector2i(640, 360)
	root.size = Vector2i(640, 360)
	var track := TrackPath.new()
	track.generate(20261215)
	_test_seam(track)
	_test_orbit(track)
	var line := TrackPath.new()
	line.generate(20001021)
	_check(line.sample_transform(-0.2).origin == line.curve.sample_baked(0.0, true) and line.sample_transform(line.length + 0.2).origin == line.curve.sample_baked(line.length, true), "开放线路两端独立夹紧，不跨接缝")
	quit(1 if failures else 0)

func _test_seam(track: TrackPath) -> void:
	# 以恒速跨越首尾，测世界坐标而非已经匀速的输入里程。
	for hz: int in [30, 60, 120]:
		var ds := 25.0 / hz
		var peak := 0.0
		for direction: int in [-1, 1]:
			for phase in 8:
				var s := direction * (-3.0 + ds * phase / 8.0)
				var last := track.sample_transform(s)
				for i in ceili(6.0 / ds):
					s += direction * ds
					var pose := track.sample_transform(s)
					var advance := (pose.origin - last.origin).dot(-last.basis.z) * direction
					peak = maxf(peak, absf(advance - ds))
					last = pose
		_check(peak < 0.0005, "%d Hz 双向跨接缝，最大纵向步距误差 %.6f m" % [hz, peak])

func _test_orbit(track: TrackPath) -> void:
	var spec := PoweredVehicle.new()
	spec.length_m = 21.5
	var train := TrainNode.new()
	root.add_child(train)
	train.add_child(train.cab_lamp)
	train.track = track
	train.sim = TrainSim.new(Consist.new().add(spec))
	train.sim.set_state(150.0, 25.0)
	train.sync_to_track()
	var rig := CameraRig.new()
	root.add_child(rig)
	rig.ground_height = func(_x: float, _z: float) -> float: return ground_y
	rig.setup(train, track)
	rig.orbit_yaw = PI
	rig.orbit_dist = 27.0
	rig.orbit_pitch = -0.25
	rig._snap()
	var start_y := rig.cam.global_position.y
	_check(absf(start_y - CameraRig.GROUND_CLEARANCE) < 0.001, "手动取景时贴地")
	var span := _nose_span(train, rig.cam)
	var peak := 0.0
	var drift := 0.0
	for i in 120:
		ground_y = 5.0 if i < 60 else -8.0
		train.sim.update(1.0 / 60.0)
		train.sync_to_track()
		rig.update(1.0 / 60.0)
		peak = maxf(peak, absf(_nose_span(train, rig.cam) - span))
		drift = maxf(drift, absf(rig.cam.global_position.y - start_y))
	_check(drift < 0.001, "松手跟车不随地面升降，高度偏移 %.6f m" % drift)
	_check(peak < 0.005, "弯道正面车头标距投影最大偏差 %.6f px" % peak)
	ground_y = 3.0
	rig.orbit_drag(Vector2(12.0, 0.0))
	rig.update(1.0 / 60.0)
	_check(absf(rig.cam.global_position.y - ground_y - CameraRig.GROUND_CLEARANCE) < 0.001, "重新拖动时立即按当前地面取景")
	ground_y = 4.0
	rig.orbit_zoom(1.0)
	rig.update(1.0 / 60.0)
	_check(absf(rig.cam.global_position.y - ground_y - CameraRig.GROUND_CLEARANCE) < 0.001, "滚轮缩放重新检查地面")
	rig.enter_free()
	ground_y = 5.0
	rig.exit_free()
	_check(absf(rig.cam.global_position.y - ground_y - CameraRig.GROUND_CLEARANCE) < 0.001, "切回环绕按当前地面取景")
	train.sim.consist.add(TrailerVehicle.new())
	ground_y = 6.0
	rig.focus_vehicle(1, false)
	rig.update(1.0 / 60.0)
	_check(absf(rig.cam.global_position.y - ground_y - CameraRig.GROUND_CLEARANCE) < 0.001, "切换目标重新取景")
	train.sim.consist.vehicles.pop_back()
	rig.handle_consist_changed()
	rig.update(1.0 / 60.0)
	var expected := rig._orbit_anchor().y + rig._orbit_local_offset().y
	_check(rig.orbit_target == 0 and absf(rig.cam.global_position.y - expected) < 0.001, "解挂后不沿用原车的抬升量")
	rig.orbit_pitch = -0.25
	rig.ground_open = func(_x: float, _z: float) -> bool: return true
	rig._snap()
	_check(rig.cam.global_position.y < 0.0, "切入隧道机位时不被洞顶抬高")
	rig.orbit_pitch = 0.25
	rig.orbit_dist = 22.0
	for mode in [CameraRig.Mode.ORBIT,CameraRig.Mode.CHASE]:
		for locked in [false,true]:
			rig._body_lock = locked
			rig.mode = mode
			train.global_transform = Transform3D.IDENTITY
			rig._snap()
			var samples := [Vector3(1.4,4,-9),Vector3(-1.4,1,9),Vector3(1.4,2,0)]
			var baseline := PackedVector2Array()
			for pt in samples:
				baseline.append(rig.cam.unproject_position(pt))
			var shift := 0.0
			for frame in 120:
				var t := frame / 120.0
				var basis := Basis.from_euler(Vector3(0.03*sin(5*t),t,0.08*sin(7*t)))
				train.global_transform = Transform3D(basis,Vector3(300*t,8*sin(t),-200*t))
				rig.update(1.0/30.0)
				for j in samples.size():
					var pixel := rig.cam.unproject_position(train.to_global(samples[j]))
					shift = maxf(shift,pixel.distance_to(baseline[j]))
			_check(not locked or shift < 0.005,"mode=%d body_lock=%s drift=%.6f px" % [mode,locked,shift])
	rig.free()
	train.free()

func _nose_span(train: TrainNode, cam: Camera3D) -> float:
	var left := cam.unproject_position(train.to_global(Vector3(-1.5, 2.0, -10.75)))
	var right := cam.unproject_position(train.to_global(Vector3(1.5, 2.0, -10.75)))
	return left.distance_to(right)
