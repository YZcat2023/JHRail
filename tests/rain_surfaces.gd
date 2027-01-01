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
	test_objects()
	if "--objects-only" in OS.get_cmdline_user_args():
		quit(failed)
		return
	test_waterline()
	test_contacts()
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
	for level in [.35,.425,.50,1.]:
		puddles.update_state(0.,level,.0,1.,null,Vector2.ZERO,1.)
		check(not puddles.visible,"自然地面零积水不因雨强变水面 "+str(level))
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
		ri._strike(Vector3(x,0.,0.),Vector3.UP,Vector3.ZERO,.12,.3,.30,.8)
	ri._step_rings(.26)
	ri._step_splashes(.26)
	ri._wave_field()
	var mid := RainImpacts.WAVE_CELLS >> 1
	var u := mid*RainImpacts.WAVE_SLOTS*2
	var a := ri._waves.get_pixel(u,mid)
	var b := ri._waves.get_pixel(u+2,mid)
	check(a.r<0. and b.r>0. and is_equal_approx(a.a,.15) and is_equal_approx(b.a,.15),"相交落点共用同一波场格，不覆盖邻滴")
	check(is_equal_approx(ri._waves.get_pixel(u+1,mid).a,.325),"波场相位随水滴年龄推进")
	check(is_equal_approx(ri._waves.get_pixel(u+1,mid).b,.4),"首波从对应水冠外沿张开")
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

func test_waterline() -> void:
	# 造一个有最低溢出口的封闭浅坑，旁边则是高地和平面。
	var field := TerrainField.new()
	var n := TerrainField.COLS*TerrainField.ROWS
	field._grid_h.resize(n)
	field._grid_h.fill(.08)
	field._grid_n.resize(n)
	field._grid_n.fill(Vector3.UP)
	field._baked_version = field.version
	var k := n >> 1
	field._grid_h[k] = 0.
	field._grid_h[k+1] = .024
	var layer := PuddleLayer.new()
	layer.set_terrain(field)
	check(layer.mesh.get_surface_count()==2,"水平地块和封闭洼地分开建面")
	var flat := true
	for s in layer.mesh.get_surface_count():
		var arrays := layer.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for i in range(0,ids.size(),3):
			if v[ids[i]].y!=v[ids[i+1]].y or v[ids[i]].y!=v[ids[i+2]].y:
				flat = false
				break
	check(flat,"水面没有沿地形起伏的三角形")
	var a := PuddleLayer.rain_surface(field,0.,0.,.5)
	var b := PuddleLayer.rain_surface(field,.2,.2,.5)
	check(is_equal_approx(a.y,.012) and is_equal_approx(a.y,b.y) and b.normal==Vector3.UP,"不同坡点共用水平水位，雨点命中水面")
	field._grid_h[k-1] = -.003
	check(PuddleLayer.capacity(field.grid_heights(),k)==0.,"有下泄坡口时不积水")
	layer.free()

func test_objects() -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(2,2,2)
	var ri := RainImpacts.new()
	root.add_child(ri)
	ri.setup(WeatherModel.new())
	ri._cam = cam
	var deck := MeshInstance3D.new()
	deck.mesh = BoxMesh.new()
	deck.position.y = .6
	root.add_child(deck)
	deck.add_to_group("rain_receivers")
	var roof := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = BoxMesh.new()
	mm.instance_count = 1
	mm.set_instance_transform(0,Transform3D.IDENTITY)
	roof.multimesh = mm
	roof.position.y = 3.
	root.add_child(roof)
	roof.add_to_group("rain_receivers")
	ri._collect_receivers()
	check(is_equal_approx(ri._contact_surface(0,0).y,3.5),"批量实例屋顶先于下层站台截雨")
	roof.hide()
	ri._collect_receivers()
	check(is_equal_approx(ri._contact_surface(0,0).y,1.1),"隐藏实例不挡站台")
	roof.free()
	deck.free()
	var car := Node3D.new()
	root.add_child(car)
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(3,3,6)
	body.mesh = box
	body.position.y = 1.5
	body.set_meta("rain_hull",true)
	car.add_child(body)
	var equipment := MeshInstance3D.new()
	equipment.mesh = BoxMesh.new()
	equipment.position.y = 3.5
	car.add_child(equipment)
	ri._add_vehicle_record(car,ri._subtree_local_aabb(car,car))
	check(is_equal_approx(ri._sample_vehicle_roof(ri._vehicles[0],0.,0.).position.y,4.),"车壳标记不遮掉车顶设备")
	ri.rng.seed = 131
	for i in 30:
		ri.step(.016,1.,0.,1.,Vector2.RIGHT,cam,Vector3.ZERO)
	var side := false
	var top := false
	for i in ri._s_n:
		if ri._s_age[i]<0.:
			continue
		side = side or (ri._s_nrm[i].x<-.9 and is_equal_approx(ri._s_pos[i].x,-1.5))
		top = top or is_equal_approx(ri._s_pos[i].y,3.)
	check(side and top,"迎雨侧墙和车顶均生成已撞击水花")
	ri.free()
	car.free()
	cam.free()

func test_contacts() -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(0.,.7,0.)
	var ri := RainImpacts.new()
	root.add_child(ri)
	ri.setup(WeatherModel.new())
	ri._cam = cam
	var p := Vector3(.14,0.,-1.)
	ri._strike(p,Vector3.UP,Vector3.ZERO,.13,.32,.28,.7,Vector3(2.,-12.,0.),.05)
	ri._render_pools()
	check(ri._fall_mm.visible_instance_count==1 and ri.active_splashes()==0 and ri.active_rings()==0,"落地前只有雨滴，无提前水花或涟漪")
	ri._step_rings(.08)
	ri._step_splashes(.08)
	ri._render_pools()
	check(ri._fall_mm.visible_instance_count==0 and ri._crown_mm.visible_instance_count==1 and ri._splash_mm.visible_instance_count==0,"近处撞击切成立体水冠，不叠纸片")
	check(ri._r_pos[0]==p and ri._s_pos[0]==p and ri._r_age[0]==ri._s_age[0],"大圈与水冠同位置同起点")
	cam.position.z = 3.
	ri._render_pools()
	check(ri._crown_mm.visible_instance_count==0 and ri._splash_mm.visible_instance_count==1,"拉远退到同一事件的二维水花")
	ri._r_n = RainImpacts.MAX_RING
	ri._strike(p,Vector3.UP,Vector3.ZERO,.13,.32,.28,.7)
	check(ri._s_n==1,"波场池满时不拆散撞击对")
	ri.free()
	ri = RainImpacts.new()
	root.add_child(ri)
	ri.setup(WeatherModel.new())
	var lamp := SpotLight3D.new()
	lamp.position = Vector3(0.,4.,-2.)
	lamp.rotation.y = .7
	lamp.spot_angle = 18.
	lamp.spot_range = 8.
	lamp.add_to_group("rain_lights")
	root.add_child(lamp)
	ri.step(.016,1.,0.,.0,Vector2.ZERO,cam,Vector3.ZERO)
	var lit := 0
	var in_cone := true
	for i in ri._s_n:
		if ri._s_lit[i]:
			var q := lamp.to_local(ri._s_pos[i]+ri._s_fall[i]*ri._s_age[i])
			in_cone = in_cone and q.z<0. and q.length()<lamp.spot_range and Vector2(q.x,q.y).length()<-q.z*tan(deg_to_rad(lamp.spot_angle))
			lit += 1
	check(lit>=8 and in_cone,"旋转灯锥内实际生成世界空间雨滴")
	lamp.hide()
	ri.step(.016,1.,0.,0.,Vector2.ZERO,cam,Vector3.ZERO)
	check(ri._light_candidates.is_empty(),"关灯停止定向加密")
	lamp.free()
	for i in 90:
		ri.step(.016,1.,0.,0.,Vector2.ZERO,cam,Vector3.ZERO)
	check(ri._crown_mm.visible_instance_count>18 and ri.spawned_splashes==ri.spawned_rings,"暴雨近处有密集水冠，所有波纹有对应撞击")
	ri.set_view_hidden(true)
	check(not ri.get_node("CrownMultiMesh").visible and not ri.get_node("ContactRain").visible,"车内不绘制近处立体水花和下落雨滴")
	ri.free()
	cam.free()
