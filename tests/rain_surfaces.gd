extends SceneTree
## Godot --headless --script res://tests/rain_surfaces.gd
var failed := 0
var checked := 0

func _initialize() -> void:
	run.call_deferred()

func check(value: bool, label: String) -> void:
	checked += 1
	if not value:
		failed += 1
		push_error("FAIL "+label)
	else:
		print("PASS ",label)

func wet_layer(mat: Material) -> ShaderMaterial:
	while mat != null:
		if PropMeshFactory._is_shader_path(mat,"surface_puddle.gdshader"):
			return mat
		mat = mat.next_pass
	return null

func run() -> void:
	var smooth := StandardMaterial3D.new()
	smooth.roughness = .21
	var rough := StandardMaterial3D.new()
	rough.roughness = .92
	var clear := StandardMaterial3D.new()
	clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	clear.roughness = .08
	var lamp := smooth.duplicate() as StandardMaterial3D
	lamp.emission_enabled = true
	for mat in [smooth,rough,clear,lamp]:
		PropMeshFactory.attach_snow_coat_auto(mat)
	check(wet_layer(smooth).get_shader_parameter("smooth_beads"),"无车型标签的光滑材质自动挂珠")
	check(not wet_layer(rough).get_shader_parameter("smooth_beads"),"粗糙墙面不挂珠")
	check(wet_layer(clear).get_shader_parameter("smooth_beads"),"透明玻璃有雨珠，无积雪")
	check(not PropMeshFactory.receives_beads(lamp),"不向自发光灯芯铺雨珠")
	smooth.set_meta(PropMeshFactory.RAIN_BEADS_META,false)
	check(not PropMeshFactory.receives_beads(smooth),"可明确排除非承雨面")
	PropMeshFactory.register_building_surface(rough)
	PropMeshFactory.update_wet_surfaces(1.)
	check(rough.roughness<.78,"建筑高光随湿度增强")
	PropMeshFactory.update_wet_surfaces(0.)
	check(is_equal_approx(rough.roughness,.92),"干燥无累积漂移")

	var puddles := PuddleLayer.new()
	root.add_child(puddles)
	puddles.has_mask = true
	for level in [.35,.425,.50]:
		puddles.update_state(0.,level,.0,1.,null,Vector2.ZERO,1.)
		check(puddles.visible == (level>.35),"零积水时独立浸润 "+str(level))
	puddles.update_state(1.,1.,1.,1.,null,Vector2.ZERO,1.,.7)
	check(not puddles.visible,"积雪盖住水层")
	puddles.free()

	var ri := RainImpacts.new()
	root.add_child(ri)
	ri.setup(WeatherModel.new())
	var cam := Camera3D.new()
	root.add_child(cam)
	ri._cam = cam
	for x in [-.045,.045]:
		ri._spawn_ring(Vector3(x,0.,0.),Vector3.UP,.30,.8)
	ri._step_rings(.26)
	ri._wave_field()
	var mid := RainImpacts.WAVE_CELLS >> 1
	var u := mid*RainImpacts.WAVE_SLOTS*2
	var a := ri._waves.get_pixel(u,mid)
	var b := ri._waves.get_pixel(u+2,mid)
	check(a.r<0. and b.r>0. and is_equal_approx(a.a,.15) and is_equal_approx(b.a,.15),"相交落点共用同一波场格，不覆盖邻滴")
	check(is_equal_approx(ri._waves.get_pixel(u+1,mid).a,.325),"波场相位随水滴年龄推进")
	ri._step_rings(1.)
	ri._wave_field()
	check(not ri._wave_active,"波纹耗散后停止上传")
	cam.position = Vector3(3.,1.,2.)
	var platform := MeshInstance3D.new()
	var slab := BoxMesh.new()
	slab.size = Vector3(7.,.2,6.)
	platform.mesh = slab
	platform.rotation.y = .7
	platform.position.y = 1.86
	platform.add_to_group("rain_receivers")
	root.add_child(platform)
	var roof := MeshInstance3D.new()
	var roof_mesh := BoxMesh.new()
	roof_mesh.set_meta("rain_eaves",PackedVector3Array([Vector3(-1.,0.,0.),Vector3(1.,0.,0.)]))
	roof.mesh = roof_mesh
	roof.rotation.y = -.94
	roof.position.y = 4.1
	roof.add_to_group("rain_eaves")
	root.add_child(roof)
	ri.prime_precipitation()
	for i in 96:
		ri.step(.016,0.,0.,0.,Vector2.ZERO,cam,Vector3.ZERO)
	check(ri.eave_hits>0 and ri._s_n>0,"独立旋转雨棚的檐滴触发水花")
	var large := false
	var supported := true
	for i in ri._s_n:
		large = large or ri._s_size[i]>.1
		supported = supported and is_equal_approx(ri._s_pos[i].y,1.96)
	check(large and supported,"檐滴水冠大于普通雨点且命中真实台面")
	platform.free()
	roof.free()

	var library := RoadVehicleLibrary.new()
	var auto := library.build_fallback(RandomNumberGenerator.new(),"car")
	root.add_child(auto)
	var body := auto.get_node("Body") as MeshInstance3D
	check(wet_layer(body.get_active_material(0)).get_shader_parameter("smooth_beads"),"道路车辆复用雨珠层")
	for i in 24:
		ri.step(.016,1.,0.,0.,Vector2.ZERO,cam,Vector3.FORWARD*20.)
	check(ri._nearby_vehicles.has(auto.get_instance_id()) and ri._spray_n==0,"停放车不跟随主列车扬雾")
	for i in 20:
		auto.position.z -= .14
		ri.step(.016,1.,0.,0.,Vector2.ZERO,cam,Vector3.ZERO)
	check(ri._spray_n>0 and ri._spray_n<=RainImpacts.MAX_SPRAY,"独立行驶车辆按位移扬雾")
	for i in 64:
		ri.step(.016,1.,0.,0.,Vector2.ZERO,cam,Vector3.ZERO)
	check(ri._spray_n==0,"停车雾消散")
	auto.free()
	ri.step(.016,0.,0.,0.,Vector2.ZERO,cam,Vector3.ZERO)
	check(ri._nearby_vehicles.is_empty(),"移出车辆回收受雨记录")
	ri.free()

	var car := Node3D.new()
	root.add_child(car)
	for speed in [-18.,0.,18.]:
		ri = RainImpacts.new()
		root.add_child(ri)
		ri.setup(WeatherModel.new())
		var record := {"node":car,"aabb":AABB(Vector3(-1,0,-2),Vector3(2,2,4)),"velocity":Vector3.FORWARD*speed}
		var anchor := Vector3(1.,1.7,0.)
		ri._spawn_drip(car.global_transform*anchor,Vector3.ZERO,1.,.1,record,anchor)
		car.position += record.velocity*.05
		ri._step_drips(.05,Vector2.ZERO)
		check(ri._d_pos[0].is_equal_approx(car.global_transform*anchor),"脱落前挂滴跟随 "+str(speed))
		car.position += record.velocity*.1
		ri._step_drips(.1,Vector2.ZERO)
		var delta := ri._d_pos[0] - car.global_transform*anchor
		check(delta.y<0. and (delta.z*speed>0. if speed!=0. else absf(delta.z)<.0001),"相对车身向后甩落 "+str(speed))
		ri.free()
	car.free()
	cam.free()
	print("RAIN RESULT ",checked-failed,"/",checked)
	quit(int(failed>0))
