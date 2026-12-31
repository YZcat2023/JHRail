extends SceneTree
## 无头自动化测试：godot --headless --path . --script res://tests/run_tests.gd

var passed := 0
var failed := 0

## 内置插件的 ID 现在是「类别码 + 身份码」，不再等于目录名；按目录取才稳。
func plugin_id_by_dir(pm: PluginManager, dir_suffix: String) -> String:
	for r in pm.get_plugin_list():
		if String(r.get("dir", "")).ends_with(dir_suffix):
			return String(r.get("id", ""))
	return ""


func ok(cond: bool, label: String) -> void:
	if cond:
		passed += 1
		print("  PASS | " + label)
	else:
		failed += 1
		print("  FAIL | " + label)

func approx(a: float, b: float, eps: float) -> bool:
	return absf(a - b) <= eps

func _initialize() -> void:
	print("==== JHRail tests ====")
	_test_track()
	_test_terrain()
	_test_camera_ground()
	_test_slope_protection()
	_test_train()
	_test_vehicle_plugins()
	_test_weather()
	_test_weather_controls()
	_test_season_weather()
	_test_phenology()
	_test_weather_impacts()
	_test_puddles()
	_test_scenery()
	_test_plugins()
	_test_regional_flora()
	_test_birds_weather()
	_test_surface_normals()
	_test_signals()
	_test_farmland()
	_finish_with_runoff.call_deferred()

func _test_weather_vehicle_rain() -> void:
	print("\n[weather/vehicle] 雨丝速度、车窗落雨、车内隐藏、雨刷与车体水珠")
	var motion_sh := load("res://src/weather/precipitation_motion.gdshader") as Shader
	var rain_sh := load("res://src/weather/precipitation.gdshader") as Shader
	var win_sh := load("res://src/weather/window_rain.gdshader") as Shader
	var wf_sh := load("res://src/weather/windshield_rain.gdshader") as Shader
	var bead_sh := load("res://src/weather/vehicle_rain_beads.gdshader") as Shader
	ok(motion_sh != null and rain_sh != null and win_sh != null and wf_sh != null and bead_sh != null, "新增/调整的 5 个天气着色器均可加载")
	ok(motion_sh.code.contains("uniform vec3 train_velocity") and motion_sh.code.contains("VELOCITY.xz - train_velocity.xz"), "雨滴粒子把相对车速写入 CUSTOM，供雨丝沿相对速度倾斜")
	ok(rain_sh.code.contains("2.6 + 3.4 * slope") and rain_sh.code.contains("INSTANCE_CUSTOM.z, -1.0, INSTANCE_CUSTOM.w"), "雨丝长度随相对水平速度增加并沿相机空间速度方向拉长")
	ok(win_sh.code.contains("wiper_enabled") and win_sh.code.contains("regrow") and wf_sh.code.contains("fan_clear") and wf_sh.code.contains("wipe_lo"), "窗面雨滴与司机室挡风玻璃均按雨刷扇形范围清除并回潮")
	ok(bead_sh.code.contains("vehicle_origin") and bead_sh.code.contains("flow_layer") and bead_sh.code.contains("side_patch") and bead_sh.code.contains("snow_gate"), "车体雨水使用统一列车局部坐标、接收斑块门控与细流层")

	# 速度→雨丝密度与粒子参数传递
	var ws := WeatherSystem.new()
	get_root().add_child(ws)
	var d0 := ws._precip_speed_density(0.0)
	var d11 := ws._precip_speed_density(11.0)
	var d28 := ws._precip_speed_density(28.0)
	ok(approx(d0, 0.34, 0.001) and d11 > d0 and d28 > d11 and approx(d28, 1.0, 0.001), "雨丝密度随车速单调增加: %.2f → %.2f → %.2f" % [d0, d11, d28])
	var gp := GPUParticles3D.new()
	var pm := ShaderMaterial.new()
	pm.shader = motion_sh
	gp.process_material = pm
	var qm := QuadMesh.new()
	var dm := ShaderMaterial.new()
	dm.shader = rain_sh
	qm.material = dm
	gp.draw_pass_1 = qm
	var vel := Vector3(2.0, 0.0, -21.0)
	ws._set_precipitation(gp, Vector2(0.3, -0.2), 0.8, vel)
	var got_vel: Variant = pm.get_shader_parameter("train_velocity")
	ok(got_vel is Vector3 and (got_vel as Vector3).is_equal_approx(vel) and approx(float(dm.get_shader_parameter("daylight")), 0.8, 0.001), "车速向量与日光参数正确写入粒子/绘制材质")
	gp.free()

	# 车内视角隐藏外部 3D 雨雪、落地水花与滴水
	var rp := GPUParticles3D.new()
	rp.name = "RainParticles"
	var sp := GPUParticles3D.new()
	sp.name = "SnowParticles"
	ws.add_child(rp)
	ws.add_child(sp)
	ws.rain_particles = rp
	ws.snow_particles = sp
	ws.impacts = RainImpacts.new()
	ws.add_child(ws.impacts)
	ws.impacts.setup(WeatherModel.new(7, 12.0))
	var cam := Camera3D.new()
	ws.add_child(cam)
	ws.camera = cam
	ws.add_child(ws.mist)
	ws.mist_mat = ShaderMaterial.new()
	ws.mist_mat.shader = load("res://src/weather/mist.gdshader")
	var splash := ws.impacts.get_node_or_null("SplashMultiMesh") as MultiMeshInstance3D
	ws.update_view(cam, 4)
	ok(not rp.visible and not sp.visible and (splash == null or not splash.visible), "车内视角隐藏雨/雪粒子与外部水花")
	ws.update_view(cam, 0)
	ok(rp.visible and sp.visible and (splash == null or splash.visible), "离开车内视角后恢复雨/雪粒子与水花")

	# GLB 中 window 命名的分组节点（即使子网格不叫 window）也自动获得窗面雨滴
	var wt := TrainNode.new()
	get_root().add_child(wt)
	wt.model_root = Node3D.new()
	wt.model_root.name = "WindowProbeRoot"
	wt.add_child(wt.model_root)
	var grp := Node3D.new()
	grp.name = "Window_FrontGroup"
	grp.position = Vector3(0.0, 2.0, -5.0)
	wt.model_root.add_child(grp)
	var gm := MeshInstance3D.new()
	gm.name = "Glass_A"
	var gq := QuadMesh.new()
	gq.size = Vector2(1.2, 0.7)
	gm.mesh = gq
	grp.add_child(gm)
	var wiper := Node3D.new()
	wiper.name = "wiper_probe"
	wiper.position = Vector3(0.25, 1.72, -5.1)
	wt.model_root.add_child(wiper)
	wt._build_exterior_window_rain()
	ok(wt._window_rain_items.size() == 1, "window 分组节点生成 1 片窗面雨滴层 (items=%d)" % wt._window_rain_items.size())
	if wt._window_rain_items.size() == 1:
		var it: Dictionary = wt._window_rain_items[0]
		var pane := it["node"] as MeshInstance3D
		var pmat := it["mat"] as ShaderMaterial
		ok(bool(it["wiper"]) and pmat != null and pmat.shader == win_sh and not pane.visible, "前挡风 window 分组自动启用雨刷并从隐藏/干燥状态起步")
		wt.update_window_rain(0.8, 12.0, 2.0, true, deg_to_rad(-55.0), deg_to_rad(55.0), deg_to_rad(20.0), 0.2)
		ok(pane.visible and approx(float(pmat.get_shader_parameter("rain")), 0.8, 0.001) and approx(float(pmat.get_shader_parameter("train_speed")), 12.0, 0.001) and approx(float(pmat.get_shader_parameter("wipe_edge")), deg_to_rad(20.0), 0.001), "窗面雨滴接收雨量、车速与雨刷扇形参数")
		wt.update_window_rain(0.0, 0.0, 2.0, false, 0.0, 0.0, 0.0, 9.0)
		ok(not pane.visible, "雨停后窗面雨滴层隐藏")
	wt.free()

	# 雨刷用 rotation:x 绕挡风玻璃法线左右摆；天气系统与 3D 雨刷使用同一相位
	var ss1 := VehicleRegistry.build("ss1_base")
	var win_anim: Dictionary = ss1.animations[0]
	ok(String(win_anim.get("property", "")) == "rotation:x" and String(win_anim.get("driver", "")) == "rain" and approx(float(win_anim.get("from", 0.0)), -55.0, 0.01) and approx(float(win_anim.get("to", 0.0)), 55.0, 0.01), "SS1 雨刷动画为绕本地 X 轴 -55°..+55° 摆动")
	var tn2 := TrainNode.new()
	get_root().add_child(tn2)
	tn2.model_root = Node3D.new()
	tn2.model_root.name = "WiperRoot"
	tn2.add_child(tn2.model_root)
	var wa := Node3D.new()
	wa.name = "wiper_A1"
	tn2.model_root.add_child(wa)
	tn2.wiper_intensity = 1.0
	tn2._register_animation({"name": "wiper", "type": "simple", "nodes": "wiper_*", "driver": "rain", "property": "rotation:x", "unit": "deg", "from": -55.0, "to": 55.0, "duration": 1.0, "loop": true, "phase": 0.0})
	tn2._anim_time = 0.0
	var st0 := tn2.get_wiper_state()
	tn2._anim_time = 0.5
	var st5 := tn2.get_wiper_state()
	ok(approx(float(st0["angle_deg"]), -55.0, 0.1) and approx(float(st5["angle_deg"]), 55.0, 0.1) and approx(float(st5["phase"]), 0.5, 0.001), "get_wiper_state 与简单动画相位一致 (-55° → +55°)")
	var ws2 := WeatherSystem.new()
	get_root().add_child(ws2)
	ws2.add_child(ws2.mist)
	ws2.model = WeatherModel.new(8, 12.0)
	ws2.model.snap_to(WeatherModel.Type.RAIN)
	ws2._train = tn2
	ws2._ws_wet = 1.0
	tn2._anim_time = 0.0
	ws2._update_windshield(0.016)
	var lo0 := ws2._ws_wipe_lo
	var hi0 := ws2._ws_wipe_hi
	var edge0 := ws2._ws_wipe_edge
	tn2._anim_time = 0.5
	ws2._update_windshield(0.016)
	ok(ws2._ws_wipe_active and approx(lo0, deg_to_rad(-55.0), 0.01) and approx(hi0, deg_to_rad(55.0), 0.01) and approx(edge0, deg_to_rad(55.0), 0.01) and approx(ws2._ws_wipe_edge, deg_to_rad(-55.0), 0.01), "玻璃扇形范围与雨刷边缘角度同相且方向一致")
	ws2.free()
	tn2.free()
	ws.free()

	# 车辆材质链：只有车漆接收车体雨水；胶条/设备件不挂；车漆不再叠全局 runoff，避免两层流水互相截断
	var rootn := Node3D.new()
	var body := MeshInstance3D.new()
	body.name = "BodyProbe"
	body.mesh = BoxMesh.new()
	var base_mat := StandardMaterial3D.new()
	base_mat.resource_name = "0809 外蒙皮 | 接收区探针"
	body.material_override = base_mat
	rootn.add_child(body)
	var trim := MeshInstance3D.new()
	trim.name = "TrimProbe"
	trim.mesh = BoxMesh.new()
	var trim_mat := StandardMaterial3D.new()
	trim_mat.resource_name = "石墨 · 密封胶条"
	trim.material_override = trim_mat
	rootn.add_child(trim)
	ok(PropMeshFactory.is_vehicle_paint_material(base_mat) and not PropMeshFactory.is_vehicle_paint_material(trim_mat), "车漆外蒙皮属于雨水接收材质，密封胶条不属于")
	PropMeshFactory.attach_snow_coat_to_tree(rootn, true)
	PropMeshFactory.update_runoff(1.0, 12.0)
	var paths: Array[String] = []
	var bead_mat: ShaderMaterial = null
	var cur: Material = base_mat
	var guard := 0
	while cur != null and guard < 16:
		if cur is ShaderMaterial and (cur as ShaderMaterial).shader != null:
			paths.append((cur as ShaderMaterial).shader.resource_path)
			if (cur as ShaderMaterial).shader.resource_path.ends_with("vehicle_rain_beads.gdshader"):
				bead_mat = cur as ShaderMaterial
		cur = cur.next_pass
		guard += 1
	var trim_paths: Array[String] = []
	var tcur: Material = trim_mat
	var tguard := 0
	while tcur != null and tguard < 16:
		if tcur is ShaderMaterial and (tcur as ShaderMaterial).shader != null:
			trim_paths.append((tcur as ShaderMaterial).shader.resource_path)
		tcur = tcur.next_pass
		tguard += 1
	ok(paths.find("res://src/weather/environment_grime.gdshader") == 0 and paths.count("res://src/weather/environment_grime.gdshader") == 1 and paths.find("res://src/weather/train_snow_coat.gdshader") == 1, "固定旧化仅一次，位于车体积雪前")
	var i_wet := paths.find("res://src/weather/surface_puddle.gdshader")
	var i_bead := paths.find("res://src/weather/vehicle_rain_beads.gdshader")
	var i_run := paths.find("res://src/weather/runoff.gdshader")
	ok(i_wet >= 0 and i_bead > i_wet and i_run < 0, "车漆材质 next_pass 只含湿膜与车体雨水层、不再叠全局细流 %s" % str(paths))
	ok(trim_paths.find("res://src/weather/vehicle_rain_beads.gdshader") < 0, "密封胶条不接收车体雨水层 %s" % str(trim_paths))
	var fb: Variant = null
	var rb: Variant = null
	for probe_mat in [base_mat, trim_mat]:
		var cur2: Material = probe_mat
		var g2 := 0
		while cur2 != null and g2 < 16:
			if cur2 is ShaderMaterial and (cur2 as ShaderMaterial).shader != null:
				var spp := (cur2 as ShaderMaterial).shader.resource_path
				if spp.ends_with("vehicle_rain_beads.gdshader"):
					fb = (cur2 as ShaderMaterial).get_shader_parameter("flow_bounds")
				elif spp.ends_with("runoff.gdshader"):
					rb = (cur2 as ShaderMaterial).get_shader_parameter("runoff_y_bounds")
			cur2 = cur2.next_pass
			g2 += 1
	ok(fb is Vector4 and (fb as Vector4).y > (fb as Vector4).x and rb is Vector2 and (rb as Vector2).y > (rb as Vector2).x, "车体雨水与近景细流都拿到当前网格的上下边界")
	PropMeshFactory.update_runoff(0.0, 0.0)
	PropMeshFactory.set_vehicle_frame(Vector3(1.5, 2.5, -3.5), Basis.IDENTITY)
	var frame_ok := bead_mat != null
	if bead_mat != null:
		var fo: Variant = bead_mat.get_shader_parameter("vehicle_origin")
		frame_ok = fo is Vector3 and (fo as Vector3).is_equal_approx(Vector3(1.5, 2.5, -3.5))
	ok(frame_ok, "车体雨水层同步列车局部坐标原点")
	PropMeshFactory.set_vehicle_frame(Vector3.ZERO, Basis.IDENTITY)
	rootn.free()

func _test_farmland() -> void:
	print("\n[farmland] 参数化共享曲边农田 / 作物目录 / 四季收割")
	var C = load("res://src/scenery/farmland_catalog.gd")
	var GM = load("res://src/scenery/farmland_crop_meshes.gd")
	var sh_ground := load("res://src/scenery/farmland_ground.gdshader") as Shader
	var sh_crop := load("res://src/scenery/crop.gdshader") as Shader
	ok(C.count() == 35 and C.CROPS.size() == 35, "主粮/油料/蔬菜目录共 35 种作物")
	var ids := {}
	var names_ok := true
	var arrays_ok := true
	for crop in C.CROPS:
		var cid := String(crop["id"])
		ids[cid] = true
		if String(crop.get("name", "")) == "":
			names_ok = false
		for key in ["stages", "bloom", "fruit", "ripe"]:
			var arr: Array = crop.get(key, [])
			if arr.size() != 4:
				arrays_ok = false
	for need in ["rice", "winter_wheat", "spring_wheat", "barley", "corn", "sorghum", "millet", "soybean", "peanut", "potato", "sweetpotato", "rapeseed", "cotton", "sugarcane", "napa", "cabbage", "bokchoy", "spinach", "lettuce", "celery", "tomato", "cucumber", "eggplant", "pepper", "cowpea", "radish", "carrot", "onion", "garlic", "scallion", "watermelon", "pumpkin", "taro", "lotus"]:
		if not ids.has(need):
			names_ok = false
	ok(ids.size() == 35 and names_ok, "稻麦玉豆薯油菜棉糖及大宗蔬菜全部在目录中（无缺项）")
	ok(arrays_ok, "每种作物的 stages/bloom/fruit/ripe 均完整覆盖春夏秋冬四季")
	ok(sh_ground != null and sh_crop != null, "农田共享曲边地表与作物着色器可加载")
	var src_g: String = sh_ground.code
	ok(src_g.contains("field_warp") and src_g.contains("sin(p.y * 0.0105 + p.x * 0.0031") and src_g.contains("cos(p.x * 0.0112 - p.y * 0.0038"), "GPU 地表分田使用带相位扭曲的共享 Voronoi 曲边")
	var total_tris := 0
	var lod_tris := [0, 0, 0]
	var all_mesh_ok := true
	var lod_mesh_ok := true
	for crop in C.CROPS:
		for lod in 3:
			var m: ArrayMesh = GM.build(crop, lod)
			if m == null or m.get_surface_count() != 1:
				all_mesh_ok = false
				lod_mesh_ok = false
				continue
			var arrs := m.surface_get_arrays(0)
			var vi: PackedInt32Array = arrs[Mesh.ARRAY_INDEX]
			var uv2: PackedVector2Array = arrs[Mesh.ARRAY_TEX_UV2]
			lod_tris[lod] += vi.size() / 3
			if lod == 0:
				total_tris += vi.size() / 3
				if vi.size() < 60:
					all_mesh_ok = false
			if vi.size() < 6 or uv2.size() != (arrs[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
				lod_mesh_ok = false
	ok(all_mesh_ok and total_tris > 10000, "35 种作物均生成非空 3D 植株网格（合计 %d 三角形，含部件 UV2 标记）" % total_tris)
	ok(lod_mesh_ok and int(lod_tris[1]) > 0 and int(lod_tris[2]) > 0 and int(lod_tris[1]) < total_tris and int(lod_tris[2]) < int(lod_tris[1]), "作物网格三层 LOD 逐级减面（L0 %d → L1 %d → L2 %d 三角形）" % [int(lod_tris[0]), int(lod_tris[1]), int(lod_tris[2])])

	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 20261232)
	var road_query := func(_x: float, _z: float) -> float: return 1.0
	var farm := FarmlandField.new()
	get_root().add_child(farm)
	farm.setup(field, road_query, [], 8801, "medium")
	var st := farm.get_stats()
	ok(int(st["fields"]) == 90 and int(st["field_crop_kinds"]) == 35 and int(st["crop_catalog"]) == 35, "1 km² 生成 90 块扭曲 Voronoi 田，35 种作物均落田")
	ok(farm.warp_at(12.0, -35.0).is_equal_approx(Vector2(
		sin(-35.0 * 0.0105 + 12.0 * 0.0031 + farm._warp_phase.x) * 7.5 + sin(-35.0 * 0.0240 - 12.0 * 0.0080 + 1.7) * 2.6 + sin((12.0 - 35.0) * 0.0390 + 0.4) * 0.7,
		cos(12.0 * 0.0112 + 35.0 * 0.0038 + farm._warp_phase.y) * 7.5 + cos(12.0 * 0.0220 - 35.0 * 0.0070 + 2.2) * 2.6 + cos((12.0 + 35.0) * 0.0360 + 1.1) * 0.7)), "CPU warp_at 与地表着色器同式同相位")
	# 同一物理边界只能属于一条 Voronoi 边：在边界附近分类，最近两田的距离差连续且非负。
	var owners := {}
	var min_gap := 1.0e9
	var max_gap := 0.0
	for iz in 31:
		for ix in 31:
			var cl: Array = farm.classify_at(-420.0 + float(ix) * 27.0, -430.0 + float(iz) * 28.0)
			owners[int(cl[0])] = true
			min_gap = minf(min_gap, float(cl[1]))
			max_gap = maxf(max_gap, float(cl[1]))
	ok(owners.size() >= 20 and min_gap >= -0.0001, "全图网格采样命中 %d 个田块，Voronoi 边界间距始终非负" % owners.size())
	var sample_pts := [Vector2(-201.0, 133.0), Vector2(77.0, -244.0), Vector2(330.0, 260.0), Vector2(-61.0, -50.0)]
	var owner_consistent := true
	for sp in sample_pts:
		var cl: Array = farm.classify_at(sp.x, sp.y)
		var qi: Vector2 = sp + farm.warp_at(sp.x, sp.y)
		var best_i := -1
		var best_d := 1.0e30
		for i in farm.fields.size():
			var fd: Dictionary = farm.fields[i]
			var d: float = qi.distance_squared_to(Vector2(float(fd["x"]), float(fd["z"])))
			if d < best_d:
				best_d = d
				best_i = i
		if int(cl[0]) != best_i:
			owner_consistent = false
	ok(owner_consistent, "CPU 分类与直接按扭曲坐标求最近田心一致，种植点不会越过共享曲边")
	# 共享边界：找到一对真实相邻田块，沿连心线存在一点到两田等距，且附近分类两侧分别归属两田。
	var adj_pair := Vector2i(-1, -1)
	for iz in 80:
		for ix in 80:
			var a := int(farm.classify_at(-440.0 + float(ix) * 11.0, -440.0 + float(iz) * 11.0)[0])
			var b := int(farm.classify_at(-440.0 + float(ix + 1) * 11.0, -440.0 + float(iz) * 11.0)[0])
			var c := int(farm.classify_at(-440.0 + float(ix) * 11.0, -440.0 + float(iz + 1) * 11.0)[0])
			if a != b:
				adj_pair = Vector2i(a, b); break
			if a != c:
				adj_pair = Vector2i(a, c); break
		if adj_pair.x >= 0: break
	ok(adj_pair.x >= 0 and adj_pair.y >= 0, "相邻采样点可找到共享同一条曲边的两块不同田 (%d ↔ %d)" % [adj_pair.x, adj_pair.y])

	var ground_idx: PackedInt32Array = farm._ground_mesh_instance.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	ok(ground_idx.size() == 375000 and farm._ground_mat.next_pass == null and farm._ground_mat.get_shader_parameter("snow_tex") != null, "农田 125000 三角形，田面与雪同一材质绘制")
	farm.set_season(3)
	var winter := farm.get_stats()
	ok(int(winter["active_fields"]) > 10 and int(winter["active_fields"]) < 90, "冬季有收割露地也有越冬作物：%d/90 块仍长作物，其余露出带垄沟土壤" % int(winter["active_fields"]))
	farm.set_season(0)
	var spring := farm.get_stats()
	ok(int(spring["active_fields"]) > int(winter["active_fields"]) and int(spring["active_fields"]) <= 90, "春季复种后作物田数量回升（冬 %d → 春 %d）" % [int(winter["active_fields"]), int(spring["active_fields"])])
	# 找一块覆盖遮罩 > 0.8 且春季有作物的田心，强制重建近景。
	var probe := Vector2.ZERO
	var found := false
	for fd in farm.fields:
		var p := Vector2(float(fd["x"]), float(fd["z"]))
		if farm.mask_at(p.x, p.y) > 0.78:
			var cl: Array = farm.classify_at(p.x, p.y)
			if int(cl[0]) >= 0 and farm._field_stage(int(cl[0])) > 0.05:
				var ck: Dictionary = C.CROPS[int(farm.fields[int(cl[0])]["crop_idx"])]
				if int(ck.get("weight", 5)) >= 7:
					probe = p
					found = true
					break
	ok(found, "找到覆盖遮罩与作物期都有效的近景流式探针田")
	farm.update_streaming(Vector3(probe.x, 0.0, probe.y), true)
	var live := farm.get_stats()
	ok(int(live["active_instances"]) > 100 and int(live["active_crop_kinds"]) >= 2, "近景流式生成 %d 个 3D 作物实例 / %d 类作物（%.0f ms）" % [int(live["active_instances"]), int(live["active_crop_kinds"]), float(live["instance_ms"])])
	var lc: Array = live["lod_counts"]
	ok(lc.size() == 3 and int(lc[0]) + int(lc[1]) + int(lc[2]) == int(live["active_instances"]) and int(live["active_triangles"]) > 0, "LOD 近/中/远实例分桶与总数一致（L0 %d / L1 %d / L2 %d，三角 %d）" % [int(lc[0]), int(lc[1]), int(lc[2]), int(live["active_triangles"])])
	var blocked_inside := farm.block_scenery_at(probe.x, probe.y, 7.5)
	ok(blocked_inside and farm.grass_mask_at(probe.x, probe.y) < 0.1, "田内同时禁止随机树/灌木与 OpenGrass 草层穿生")
	farm.set_weather(0.85, 0.7, 0.3, 0.26)
	var mat0: ShaderMaterial = farm._crop_mats["rapeseed"]
	ok(approx(float(mat0.get_shader_parameter("wetness")), 0.85, 0.001) and approx(float(farm._ground_mat.get_shader_parameter("wetness")), 0.85, 0.001), "降雨/积雪参数同步驱动湿土与植株材质")
	farm.set_wind(0.9, Vector2(1.0, 0.0))
	ok(approx(float(mat0.get_shader_parameter("wind_strength")), 0.9, 0.001), "真实天气风速/风向驱动作物风摆")
	farm.set_quality("off")
	var off_st := farm.get_stats()
	ok(int(off_st["active_instances"]) == 0 and farm.grass_mask_at(probe.x, probe.y) < 0.1, "农田质量 off 仅关闭近景 3D 作物，田块土壤与草层避让仍保留")
	farm.free()

func _test_birds_weather() -> void:
	print("\n[wildlife/birds] 雨雪天气全群撤场，雨停后恢复")
	var bs := BirdSystem.new()
	get_root().add_child(bs)
	var sid := String(BirdCatalog.SPECIES_ORDER[0])
	var spec := BirdCatalog.species(sid)
	var arena := {
		"center": Vector3(0.0, 8.0, 0.0), "axis_u": Vector3.RIGHT, "axis_v": Vector3.BACK,
		"u_half": 20.0, "v_half": 30.0, "alt_min": 5.0, "alt_max": 16.0, "perches": [],
	}
	var ag := BirdAgent.new()
	ag.setup(spec, BirdCatalog.region(String(spec.get("region", ""))), arena, bs, 12345)
	bs.add_child(ag)
	bs.agents.append(ag)
	var cam := Vector3(0.0, 8.0, 0.0)
	bs.update_system(0.016, cam, 1.0, 0.0, Vector3.ZERO, 10.0, 0.0)
	ok(ag.visible, "晴天下飞鸟可见")
	bs.update_system(0.016, cam, 1.0, 0.0, Vector3.ZERO, 10.0, 0.72)
	ok(not ag.visible and int(bs.get_stats()["visible"]) == 0, "雨强 0.72 时飞鸟全部撤场")
	bs.update_system(0.016, cam, 1.0, 0.0, Vector3.ZERO, 10.0, 0.88)
	ok(not ag.visible, "雪强 0.88 时飞鸟仍撤场")
	bs.update_system(0.016, cam, 1.0, 0.0, Vector3.ZERO, 10.0, 0.0)
	ok(ag.visible, "雨停后飞鸟恢复可见")
	bs.update_system(0.016, Vector3(5000.0, 8.0, 5000.0), 1.0, 0.0, Vector3.ZERO, 10.0, 0.0)
	ok(not ag.visible, "晴天超视距仍按距离裁剪隐藏")
	ok(approx(float(bs.get_stats()["precip"]), 0.0, 1e-6), "stats 记录当前降水强度")
	bs.queue_free()

func _finish_with_runoff() -> void:
	_test_weather_vehicle_rain()
	var m := WeatherModel.new(20261215, 10.0)
	var tilt_root := Node3D.new()
	get_root().add_child(tilt_root)
	# 建筑和插件都从斜板实际下棱取点；视距按相机，而不是列车里程。
	var cam := Camera3D.new()
	tilt_root.add_child(cam)
	var probe := RainImpacts.new()
	tilt_root.add_child(probe)
	probe.setup(m)
	for mesh in [PropMeshFactory.house_mesh(), PropMeshFactory.brick_hut_mesh()]:
		var ends: PackedVector3Array = mesh.get_meta("rain_eaves")
		ok(ends.size() == 4 and ends[0].x < 0 and ends[2].x > 0 and ends[0].y > 3.0, "双坡屋顶左右檐线与墙顶匹配")
		probe.building_eaves = [{"owner": tilt_root, "a": ends[0], "b": ends[1], "acc": 0.0}]
		cam.position = ends[0] + Vector3.LEFT * 2.0
		probe.prime_precipitation(1.0)
		for i in 20:
			probe.step(0.016, 0.75, 0.0, 0.0, Vector2.ZERO, cam, Vector3.ZERO)
		var on_edge := probe.active_drips() > 0
		for i in probe.active_drips():
			var p := probe._d_pos[i]
			p.y = ends[0].y
			on_edge = on_edge and p.distance_to(Geometry3D.get_closest_point_to_segment(p,ends[0],ends[1])) < .001
		ok(on_edge, "近景各水滴均从实际檐线内落下，不假定屋檐沿 Z 轴")
		ok(approx(probe._drip_visibility(cam.position + Vector3.RIGHT * 16.0), 0.5, 0.001), "16米滴水半透明")
		cam.position += Vector3.LEFT * 22.0
		var before := probe.spawned_drips
		for i in 20:
			probe.step(0.016, 0.75, 0.0, 0.0, Vector2.ZERO, cam, Vector3.ZERO)
		ok(probe.active_drips() == 0 and before == probe.spawned_drips, "远景清空旧水滴并停止生成")
	var metal := StandardMaterial3D.new()
	PropMeshFactory.attach_runoff(metal)
	ok(metal.next_pass != null, "降雨中新增硬表面自动挂细流")
	probe.step(0.016, 0.9, 1.0, 0.0, Vector2.ZERO, cam, Vector3.ZERO)
	ok(metal.next_pass != null, "雨 0.9 + 雪 1.0 可叠加：近景细流绘制层保持挂载")
	tilt_root.queue_free()
	print("==== RESULT passed=%d failed=%d ====" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _test_track() -> void:
	print("\n[track] 程序化连续线形")
	var a := TrackPath.new()
	a.generate(12345)
	var b := TrackPath.new()
	b.generate(12345)
	var c := TrackPath.new()
	c.generate(54321)
	ok(a.length > 900.0, "线形长度 > 900m (%.1f m)" % a.length)
	ok(approx(a.length, b.length, 0.001), "同种子长度完全一致")
	ok(absf(a.length - c.length) > 0.1, "不同种子线形不同 (%.1f vs %.1f m)" % [a.length, c.length])
	var max_err := 0.0
	var ortho_err := 0.0
	for i in 24:
		var s := a.length * float(i) / 24.0
		var t1 := a.sample_transform(s)
		var t2 := a.sample_transform(s + a.length)
		max_err = maxf(max_err, t1.origin.distance_to(t2.origin))
		var bx := t1.basis.x
		var by := t1.basis.y
		var bz := t1.basis.z
		ortho_err = maxf(ortho_err, absf(bx.length() - 1.0) + absf(by.length() - 1.0) + absf(bz.length() - 1.0) + absf(bx.dot(by)) + absf(by.dot(bz)) + absf(bx.dot(bz)))
	ok(max_err < 0.01, "里程环绕连续 (max_err=%.5f m)" % max_err)
	ok(ortho_err < 0.01, "轨道截面坐标系正交归一 (err=%.5f)" % ortho_err)
	ok(a.max_cant > 0.0 and a.min_radius > 50.0, "曲率→外轨超高: Rmin=%.1f m, max_cant=%.2f°" % [a.min_radius, rad_to_deg(a.max_cant)])
	var p0 := a.point_at(100.0, 0.0, 0.0)
	var p1 := a.point_at(100.0, 2.0, 0.0)
	ok(approx(p0.distance_to(p1), 2.0, 0.01), "横向偏移 2m 距离正确")
	# 连续线形确实不是固定曲率拼接：曲率沿里程连续变化
	var k0 := a.curvature_at(50.0)
	var k1 := a.curvature_at(60.0)
	var k2 := a.curvature_at(70.0)
	ok(absf(k0 - k1) > 1e-5 or absf(k1 - k2) > 1e-5, "曲率随里程连续变化 (非固定半径块)")

func _test_camera_ground() -> void:
	print("\n[camera] 机位不许落到地表以下（隧道洞身除外）")
	var rig := CameraRig.new()
	rig.ground_height = func(_x: float, _z: float) -> float: return 10.0
	# 平地 10 m：环绕机位若扎进地表，必须沿视线退回到地表以上
	var low: Vector3 = rig._ground_clamped_pos(Vector3(0.0, -8.0, 30.0))
	ok(approx(low.y, 10.0 + CameraRig.GROUND_CLEARANCE, 0.001) and approx(low.z, 30.0, 0.001), "扎进地表的机位原地抬到地表净空以上、水平位置不变 (y=%.2f, z=%.2f)" % [low.y, low.z])
	var high: Vector3 = rig._ground_clamped_pos(Vector3(0.0, 20.0, 30.0))
	ok(high.is_equal_approx(Vector3(0.0, 20.0, 30.0)), "未扎进地表的机位原样保留")
	# 其它视角的兜底：机位在地表以下就抬回地表以上
	var lifted: Vector3 = rig._ground_clamped_pos(Vector3(0.0, 2.0, -20.0))
	ok(lifted.y >= 10.0 + CameraRig.GROUND_CLEARANCE - 0.001, "任意视角落到地表以下都被抬回 (y=%.2f)" % lifted.y)
	# 隧道洞身：地表其实是洞顶，不能把机位顶到洞顶之上
	rig.ground_open = func(_x: float, _z: float) -> bool: return true
	var in_tunnel: Vector3 = rig._ground_clamped_pos(Vector3(0.0, 2.0, -20.0))
	ok(approx(in_tunnel.y, 2.0, 0.001), "隧道洞身内不把机位顶到洞顶之上 (y=%.2f)" % in_tunnel.y)
	rig.ground_open = Callable()
	# 自由视角：切进来时若在地表以下，贴回离地 1.2 m
	rig.mode = CameraRig.Mode.FREE
	rig.free_pos = Vector3(0.0, -3.0, 0.0)
	rig.free_fov = CameraRig.BASE_FOV
	rig.free_yaw = 0.0
	rig.free_pitch = 0.0
	rig.free_agl = 6.0
	rig._clamp_free_height()
	ok(rig.free_pos.y >= 10.0 + CameraRig.FREE_MIN_AGL - 0.001, "自由视角机位贴回地表以上 %.1f m (y=%.2f)" % [CameraRig.FREE_MIN_AGL, rig.free_pos.y])
	# 真实地形：沿整条线路铺一圈环绕机位，逐个核对都不在地表以下
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8801)
	var probe := CameraRig.new()
	probe.ground_height = Callable(field, "height_at")
	probe.ground_open = func(x: float, z: float) -> bool:
		return field.is_in_tunnel_sector(x, z, 0.0, TerrainField.TUNNEL_WALL_HALF)
	var worst := 0.0
	var checked := 0
	for i in 16:
		var s := track.length * float(i) / 16.0
		var anchor := track.point_at(s, 0.0, 2.0)
		for pitch in [-0.25, -0.1, 0.0, 0.3]:
			for dist in [8.0, 40.0, 120.0]:
				for yaw in [0.0, 1.6, 3.2, 4.8]:
					var cp: float = cos(pitch)
					var want: Vector3 = anchor + Vector3(sin(yaw) * cp, sin(pitch), cos(yaw) * cp) * dist
					var got: Vector3 = probe._ground_clamped_pos(want)
					var floor_y: float = probe._ground_floor(got.x, got.z)
					if floor_y > -1.0e9:
						worst = maxf(worst, floor_y - got.y)
						checked += 1
	ok(checked > 500 and worst <= 0.02, "真实地形 %d 个环绕机位全部停在地表净空以上 (最大越界 %.3f m)" % [checked, worst])

func _test_terrain() -> void:
	print("\n[terrain] 1 km × 1 km 随机平缓起伏 + 约束整平 + 中档法线")
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8801)
	var max_dev := 0.0
	for i in 12:
		var s := track.length * float(i) / 12.0
		var p := track.point_at(s, 0.0, 0.0)
		var h := field.height_at(p.x, p.z)
		max_dev = maxf(max_dev, absf(h - (p.y + TerrainField.TRACK_OFFSET_Y)))
	ok(max_dev < 0.25, "轨道走廊地形整平 (max_dev=%.3f m)" % max_dev)
	ok(field.height_at(123.0, -77.0) == field.height_at(123.0, -77.0), "高度场确定性")
	ok(approx(TerrainField.WORLD_SIZE, 1000.0, 0.001) and field.in_bounds(-500.0, -500.0) and field.in_bounds(500.0, 500.0) and not field.in_bounds(500.01, 0.0), "初始世界为 1 km × 1 km 平面")
	ok(approx(TrackPath.BASE_Y + TrackBuilder.BALLAST_BASE, 0.0, 0.001) and approx(TerrainField.TRACK_OFFSET_Y, -0.77, 0.001), "轨顶 0.77m 与道砟底面落地对齐")
	ok(field.cols > 50 and field.rows > 50, "地形栅格 %dx%d" % [field.cols, field.rows])
	var hr := field.height_range()
	ok(hr.y - hr.x > 0.5, "自然地表非平面，起伏 %.2f..%.2f m (高差 %.2f m)" % [hr.x, hr.y, hr.y - hr.x])
	var max_slope := 0.0
	var sum_slope := 0.0
	var slope_n := 0
	for iz in range(0, TerrainField.ROWS, 10):
		for ix in range(0, TerrainField.COLS, 10):
			var wx := -TerrainField.HALF + float(ix) * TerrainField.CELL_SIZE
			var wz := -TerrainField.HALF + float(iz) * TerrainField.CELL_SIZE
			var sl := field.slope_at(wx, wz)
			max_slope = maxf(max_slope, sl)
			sum_slope += sl
			slope_n += 1
	ok(max_slope > 0.005 and max_slope < 0.40, "地表坡度平缓且非零 (最大 %.3f，均值 %.3f)" % [max_slope, sum_slope / float(slope_n)])
	var far_x := 0.0
	var far_z := 0.0
	var far_best := -1.0
	for iz in range(0, TerrainField.ROWS, 20):
		for ix in range(0, TerrainField.COLS, 20):
			var wx := -TerrainField.HALF + float(ix) * TerrainField.CELL_SIZE
			var wz := -TerrainField.HALF + float(iz) * TerrainField.CELL_SIZE
			var dd := field.distance_to_track(wx, wz)
			if dd > far_best:
				far_best = dd
				far_x = wx
				far_z = wz
	ok(far_best > TerrainField.FLAT_RADIUS + TerrainField.BLEND_WIDTH and approx(field.height_at(far_x, far_z), field.natural_height_at(far_x, far_z), 1e-5), "远离轨道处保持自然起伏 (距轨 %.1f m)" % far_best)
	var ver0 := field.version
	field.add_pad(far_x, far_z, 1.5, 6.0, 8.0)
	ok(field.version > ver0 and field.pads_count() == 1, "登记建筑地基后版本递增、计数 1")
	ok(approx(field.height_at(far_x, far_z), 1.5, 1e-4) and approx(field.height_at(far_x + 5.0, far_z), 1.5, 1e-4), "地基范围内整平到落点高度 y=1.50")
	ok(approx(field.height_at(far_x + 15.0, far_z), field.corridor_height_at(far_x + 15.0, far_z), 1e-4), "地基范围外保持原高度")
	var blend_h := field.height_at(far_x + 10.0, far_z)
	var blend_base := field.corridor_height_at(far_x + 10.0, far_z)
	var blend_lo := minf(blend_base, 1.5)
	var blend_hi := maxf(blend_base, 1.5)
	ok(blend_h > blend_lo + 0.001 and blend_h < blend_hi - 0.001 and approx(field.height_at(far_x + 14.0, far_z), field.corridor_height_at(far_x + 14.0, far_z), 1e-4), "地基外缘平滑过渡且回到原地表 (blend h=%.3f, base=%.3f)" % [blend_h, blend_base])
	field.clear_pads()
	ok(field.pads_count() == 0, "清空建筑地基")
	var gn := field.ground_normal(far_x, far_z)
	ok(approx(gn.length(), 1.0, 1e-3) and gn.y > 0.9, "地面法线单位且朝上 n=(%.3f,%.3f,%.3f)" % [gn.x, gn.y, gn.z])
	var terrain := Terrain.new()
	get_root().add_child(terrain)
	terrain.build(field)
	ok(terrain.triangle_count > 0 and terrain.triangle_count == terrain.tiles.active.values().reduce(func(n,cell): return n + cell.indices[0].size()/3, 0) and terrain.mesh_instance != null, "地形网格 %d 三角形" % terrain.triangle_count)
	var mat := terrain.material
	ok(mat != null and mat.normal_enabled and mat.normal_texture != null, "地面照片细粒法线保留")
	ok(mat != null and ResourceLoader.exists("res://assets/textures/normals/ground_mid_nor_gl.png") and terrain.mid_normal_texture != null and mat.detail_enabled and mat.detail_normal != null and mat.detail_blend_mode == 3 and mat.uv2_triplanar and mat.uv2_world_triplanar and approx(mat.uv2_scale.x, 1.0 / Terrain.MID_NORMAL_TILE_M, 1e-5), "地面中档法线 detail_normal 已启用（6 m 世界三平面）")
	# 季节地表：秋换落叶/枯草地表并转暖黄顶点色，冬换枯枝干草，春夏回草甸绿
	var spring_tex := terrain.material.albedo_texture
	terrain.set_season(WeatherModel.Season.AUTUMN)
	var autumn_cols: PackedColorArray = terrain.tiles.active.values()[0].node.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	ok(terrain.autumn_texture != null and terrain.material.albedo_texture == terrain.autumn_texture and terrain.material.albedo_texture != spring_tex and terrain.season_base_color.r > terrain.season_base_color.b and autumn_cols.size() > 0 and autumn_cols[0].r > autumn_cols[0].b, "秋季地表切换落叶/枯草地表并转暖黄（albedo 基底 %.2f,%.2f,%.2f）" % [terrain.season_base_color.r, terrain.season_base_color.g, terrain.season_base_color.b])
	terrain.set_season(WeatherModel.Season.WINTER)
	ok(terrain.winter_texture != null and terrain.material.albedo_texture == terrain.winter_texture and terrain.season_base_color.r >= terrain.season_base_color.b, "冬季地表切换枯枝干草地表并偏冷灰")
	terrain.set_season(WeatherModel.Season.SUMMER)
	ok(terrain.material.albedo_texture == spring_tex and terrain.season_base_color == Terrain.season_base_color_for(1), "夏季地表恢复草甸绿与默认底色")
	terrain.queue_free()

func _test_slope_protection() -> void:
	print("\n[slope] 山体切坡自动形成拱形骨架植草护坡与程序化混凝土")
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 20261215 + 17)
	field.ensure_baked()
	var cut_samples := 0
	var face_ok := false
	var face_depth_max := 0.0
	for i in range(0, int(track.length), 6):
		for side in [-1.0, 1.0]:
			var p0 := track.point_at(float(i), side * (TerrainField.FLAT_RADIUS + 0.5), 0.0)
			if not field.is_cut_face(p0.x, p0.z):
				continue
			cut_samples += 1
			for dd in [10.0, 12.0, 14.0, 16.0]:
				var pd := track.point_at(float(i), side * dd, 0.0)
				if field.is_cut_face(pd.x, pd.z):
					face_depth_max = maxf(face_depth_max, field.height_at(pd.x, pd.z) - TerrainField.TRACK_HEIGHT)
			if not face_ok:
				var p1 := track.point_at(float(i), side * (TerrainField.FLAT_RADIUS + 0.3), 0.0)
				var p2 := track.point_at(float(i), side * (TerrainField.FLAT_RADIUS + 1.3), 0.0)
				if field.is_cut_face(p1.x, p1.z) and field.is_cut_face(p2.x, p2.z):
					var rise := field.height_at(p2.x, p2.z) - field.height_at(p1.x, p1.z)
					face_ok = absf(rise - 1.0 / TerrainField.CUT_RUN_PER_RISE) < 0.035
	ok(cut_samples > 0 and face_depth_max > 0.2, "山体挖方自动切出工程切坡 (样本 %d, 切深 %.2f m)" % [cut_samples, face_depth_max])
	ok(face_ok, "切坡坡率按 1:%d 成形 (%.3f)" % [int(TerrainField.CUT_RUN_PER_RISE), 1.0 / TerrainField.CUT_RUN_PER_RISE])
	# 切坡面程序化混凝土与草地：坡面格内保留草色，骨架贴合地形网格
	var cut_pt := Vector3.ZERO
	var cut_found := false
	for i in range(0, int(track.length), 6):
		for side in [-1.0, 1.0]:
			var p := track.point_at(float(i), side * (TerrainField.FLAT_RADIUS + 0.8), 0.0)
			if field.is_cut_face(p.x, p.z):
				cut_pt = p
				cut_found = true
				break
		if cut_found:
			break
	if cut_found:
		var cc := field.ground_color(cut_pt.x, cut_pt.z, 1)
		ok(cc.g > cc.r and cc.g > cc.b, "切坡护坡格内草色压过近轨土色 (rgb %.2f,%.2f,%.2f)" % [cc.r, cc.g, cc.b])
	else:
		ok(false, "未找到切坡色样点")
	var sp := SlopeProtection.new()
	get_root().add_child(sp)
	sp.setup(track, field)
	ok(int(sp.get_stats()["triangles"]) == 0 and not bool(sp.get_stats()["has_mesh"]), "仅单侧或低矮切坡不生成护坡（默认起伏最高切深约 1.8 m）")
	sp.queue_free()
	# 高大地形：提高起伏形成两侧同时深切的山体，才自动生成护坡
	var high_field := TerrainField.new()
	high_field.build(track, 20261215 + 17)
	high_field.apply_terrain_params({"relief_strength": 2.5})
	high_field.ensure_baked()
	var both_high := 0
	for i in range(0, int(track.length), 6):
		var pl := track.point_at(float(i), -(TerrainField.FLAT_RADIUS + 1.0), 0.0)
		var pr := track.point_at(float(i), TerrainField.FLAT_RADIUS + 1.0, 0.0)
		if high_field.is_cut_face(pl.x, pl.z) and high_field.is_cut_face(pr.x, pr.z):
			both_high += 1
	ok(both_high > 0, "高起伏地形存在两侧同时深切区段 (样本 %d)" % both_high)
	sp.setup(track, high_field)
	var st := sp.get_stats()
	ok(int(st["triangles"]) > 1000 and int(st["bays"]) > 0 and bool(st["has_mesh"]), "两侧高大地形区段自动生成拱形骨架网格 (%d 跨 / %d 段 / %d 三角形)" % [int(st["bays"]), int(st["runs"]), int(st["triangles"])])
	var mat := sp.concrete_material
	var albedo_ok := ResourceLoader.exists("res://assets/textures/slope/concrete_albedo.png") and ResourceLoader.exists("res://assets/textures/slope/concrete_normal.png") and ResourceLoader.exists("res://assets/textures/slope/concrete_orm.png")
	ok(albedo_ok and mat != null and mat.albedo_texture != null and mat.normal_enabled and mat.normal_texture != null and mat.roughness_texture != null and mat.ao_enabled, "程序化混凝土反照率/法线/粗糙度-AO 贴图已接入")
	ok(mat != null and mat.uv1_triplanar and mat.uv1_world_triplanar and approx(mat.uv1_scale.x, 1.0 / SlopeProtection.CONCRETE_TILE_M, 1e-5), "混凝土使用世界三平面投影覆盖骨架与挡墙")
	var mesh := sp.mesh_instance.mesh as ArrayMesh
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var max_ground_dev := 0.0
	var normals_ok := true
	var stride := maxi(1, int(verts.size() / 600))
	for i in range(0, verts.size(), stride):
		var v := verts[i]
		max_ground_dev = maxf(max_ground_dev, absf(v.y - high_field.mesh_height_at(v.x, v.z)))
		if absf(norms[i].length() - 1.0) > 0.02:
			normals_ok = false
	ok(max_ground_dev < SlopeProtection.WALL_HEIGHT + 0.30, "骨架与挡墙贴合渲染地形表面 (最大高差 %.2f m)" % max_ground_dev)
	ok(normals_ok and verts.size() > 0, "骨架网格法线为单位向量 (%d 顶点)" % verts.size())
	sp.queue_free()
	# 无起伏/无切坡：不生成任何护坡网格
	var flat := TerrainField.new()
	flat.build(track, 1)
	flat.apply_terrain_params({"relief_strength": 0.0})
	var sp2 := SlopeProtection.new()
	get_root().add_child(sp2)
	sp2.setup(track, flat)
	ok(int(sp2.get_stats()["triangles"]) == 0 and not bool(sp2.get_stats()["has_mesh"]), "无山体切坡时不生成护坡")
	sp2.queue_free()
	# 草层：坡面草皮压短 uniform 与密度遮罩接入
	var sh := load("res://addons/open_grass/grass.gdshader") as Shader
	ok(sh != null and sh.code.contains("use_slope_mask") and sh.code.contains("slope_height_scale") and sh.code.contains("slope_mask_rect"), "草地着色器支持切坡面草皮压短并保留骨架")
	var gf_src := FileAccess.get_file_as_string("res://src/scenery/grass_field.gd")
	ok(gf_src.contains("slope_mask") and gf_src.contains("is_cut_face"), "草地密度与压短遮罩由切坡面自动生成")

## 测试夹具：客车 25G / 敞车 C64 / 棚车 P64 已从游戏移除，用例改用内存清单构造同尺寸拖车，
## 拖车物理、编组、解挂、外观与内饰逻辑仍然照常覆盖。
func _fixture_trailer(kind_id: String) -> VehicleSpec:
	var dims := {
		"boxcar": {"model": "P64", "name": "棚车 P64", "cargo": "棚车", "length": 15.5, "mass": 22.0, "payload": 60.0},
		"flatcar": {"model": "C64", "name": "敞车 C64", "cargo": "敞车", "length": 13.5, "mass": 21.0, "payload": 61.0},
		"coach_25g": {"model": "25G", "name": "客车 25G 硬座", "cargo": "客车", "length": 25.5, "mass": 48.0, "payload": 0.0},
	}
	var d: Dictionary = dims.get(kind_id, dims["coach_25g"])
	var manifest := {
		"schema": "jhrail.vehicle/1", "id": "fixture_" + kind_id, "model_name": String(d["model"]),
		"units": {"speed": "km/h", "length": "m", "mass": "t", "region": "CN"},
		"fallback": kind_id,
		"vehicles": {
			kind_id: {
				"role": "base", "kind": "trailer", "display_name": String(d["name"]), "model_name": String(d["model"]),
				"cargo": String(d["cargo"]), "length_m": float(d["length"]), "mass_t": float(d["mass"]),
				"payload_t": float(d["payload"]), "max_speed_kmh": 100.0,
				"brake": {"service_kn": 280.0, "emergency_kn": 320.0},
				"resistance": {"a": 1300.0, "b": 45.0, "c": 5.0}, "bogey": true,
			},
		},
	}
	return VehicleRegistry.build_from_manifest(manifest, kind_id)

func _test_train() -> void:
	print("\n[train] 车辆分类与韶山一型电力机车动力学")
	var mixed := Consist.single_ss1("559")
	for _i in 3:
		mixed.add(_fixture_trailer("coach_25g"))
	ok(mixed.train_number == "559" and mixed.train_number_label() == "559次", "每个编组带车次属性，默认驾驶编组为 559次")
	var named_consist := Consist.single_ss1("K17")
	ok(named_consist.train_number == "K17" and named_consist.train_number_label() == "K17次" and mixed.train_number == "559", "车次可按编组分别设置，互不串号")
	ok(mixed.vehicles.size() == 4 and mixed.powered_count() == 1 and mixed.trailer_count() == 3, "编组 = 可动车辆 1 + 拖车 3")
	var lead: VehicleSpec = mixed.vehicles[0]
	var coach: VehicleSpec = mixed.vehicles[1]
	ok(lead is PoweredVehicle and lead.kind == "powered" and (lead as PoweredVehicle).power_w > 0.0 and (lead as PoweredVehicle).max_traction_n > 0.0, "机车分类为可动车辆并具备牵引参数")
	ok(ResourceLoader.exists(lead.horn_sound_path) and ResourceLoader.exists(lead.engine_sound_path), "SS1 声明可选喇叭与引擎音频资源")
	var horn_stream = load(lead.horn_sound_path) as AudioStream
	var engine_stream = load(lead.engine_sound_path) as AudioStream
	ok(horn_stream != null and horn_stream.get_length() > 1.0 and engine_stream != null and engine_stream.get_length() > 1.0, "占位喇叭/引擎音频可加载且有有效时长")
	ok(coach is TrailerVehicle and coach.kind == "trailer" and not (coach is PoweredVehicle) and coach.brake_force_n > 0.0, "客车分类为拖车: 无牵引、有制动")
	ok(mixed.summary().begins_with("可动车辆 1 辆") and "拖车 3 辆" in mixed.summary(), "编组摘要明确分类: " + mixed.summary())
	var mixed_sim := TrainSim.new(mixed)
	var mc := mixed_sim.classification()
	ok(int(mc["motored_count"]) == 1 and int(mc["trailer_count"]) == 3 and int(mc["vehicle_count"]) == 4, "动力学分类计数: 可动 1 + 拖车 3")
	ok(String(mc["train_number"]) == "559" and String(mc["train_number_label"]) == "559次", "动力学分类快照保留编组车次 559次")
	ok(approx(float(mc["total_mass_t"]), 282.0, 0.01) and approx(mixed_sim.train_length_m, 99.95, 0.001), "编组总重 %.0f t、列车长 %.1f m" % [float(mc["total_mass_t"]), mixed_sim.train_length_m])
	ok(approx(float(mc["trailer_mass_t"]), 144.0, 0.01) and approx(float(mc["motored_mass_t"]), 138.0, 0.01), "可动/拖车质量分开统计 %.0f + %.0f t" % [float(mc["motored_mass_t"]), float(mc["trailer_mass_t"])])
	mixed_sim.throttle = 1.0
	for i in 120:
		mixed_sim.update(0.05)
	ok(mixed_sim.last_te > 0.0 and mixed_sim.v > 0.0, "可动车辆牵引整列前进 (Te %.0f kN)" % (mixed_sim.last_te / 1000.0))
	mixed_sim.set_state(0.0, 0.0)
	var towed := TrainSim.new([_fixture_trailer("boxcar"), _fixture_trailer("coach_25g")])
	towed.throttle = 1.0
	for i in 60:
		towed.update(0.05)
	ok(towed.motored_count == 0 and towed.last_te == 0.0 and towed.v == 0.0 and towed.s == 0.0, "纯拖车编组没有牵引力、无法自行起步")
	ok(approx((_fixture_trailer("boxcar") as TrailerVehicle).payload_kg, 60000.0, 0.01) and _fixture_trailer("boxcar").kind == "trailer", "拖车载重计入质量、类别仍为拖车")
	mixed_sim.throttle = 0.0
	mixed_sim.brake = 1.0
	mixed_sim.update(0.05)
	var brake_solo := TrainSim.new(Consist.by_preset("solo"))
	brake_solo.brake = 1.0
	brake_solo.update(0.05)
	ok(mixed_sim.last_brake > brake_solo.last_brake, "拖车参与制动: 编组 %.0f kN > 单机 %.0f kN" % [mixed_sim.last_brake / 1000.0, brake_solo.last_brake / 1000.0])
	var offsets := mixed_sim.placement_offsets()
	ok(offsets.size() == 4 and approx(float(offsets[1]), 23.8, 0.001) and approx(float(offsets[3]), 77.5, 0.001) and float(offsets[3]) > float(offsets[2]), "拖车沿车尾依次排布 offsets=%s" % str(offsets))
	var ramp := TrainSim.new()
	ramp.throttle = 1.0
	ramp.update(0.05)
	var full_te: float = (ramp.consist.vehicles[0] as PoweredVehicle).max_traction_n
	ok(ramp.last_te < full_te * 0.05 and ramp.traction_notch < 0.05, "手柄推到底也只是逐级上牵引，不会一帧满牵引 (%.1f kN)" % (ramp.last_te / 1000.0))
	for i in 400:
		ramp.update(0.05)
	ok(approx(ramp.traction_notch, 1.0, 0.02), "约 15 s 后牵引力爬满")
	var t := TrainSim.new()
	t.throttle = 1.0
	for i in 400:
		t.update(0.05)
	ok(t.v > 10.0, "20s 加速到 %.1f km/h" % t.speed_kmh())
	ok(t.s > 50.0, "20s 走行 %.1f m" % t.s)
	t.throttle = 0.0
	t.brake = 1.0
	for i in 400:
		t.update(0.05)
	ok(t.v < 0.2, "制动后停车 v=%.3f m/s" % t.v)
	var top := TrainSim.new()
	top.throttle = 1.0
	for i in 6000:
		top.update(0.05)
	ok(top.speed_kmh() <= 100.5 and top.speed_kmh() > 80.0, "恒功率最高速度限制: %.1f km/h" % top.speed_kmh())
	# 牵引力逐级上升后，先把手柄推满爬升到满牵引，再把速度归零比较各天气下的黏着上限。
	var dry := TrainSim.new()
	dry.throttle = 1.0
	for i in 400:
		dry.update(0.05)
	dry.set_state(0.0, 0.0)
	dry.update(0.05)
	var wet := TrainSim.new()
	wet.throttle = 1.0
	wet.wetness = 1.0
	for i in 400:
		wet.update(0.05)
	wet.set_state(0.0, 0.0)
	wet.update(0.05)
	var snowy := TrainSim.new()
	snowy.throttle = 1.0
	snowy.wetness = 1.0
	snowy.snow = 1.0
	for i in 400:
		snowy.update(0.05)
	snowy.set_state(0.0, 0.0)
	snowy.update(0.05)
	ok(dry.last_te > wet.last_te and wet.last_te > snowy.last_te, "黏着随天气下降: 干 %.0f / 湿 %.0f / 雪 %.0f kN" % [dry.last_te / 1000.0, wet.last_te / 1000.0, snowy.last_te / 1000.0])
	ok(wet.slipping, "湿轨大牵引触发空转标记")
	ok(not dry.slipping, "干轨不空转")

func _test_vehicle_plugins() -> void:
	print("\n[vehicle_plugins] 车辆插件 base / variant / fallback / 单位 / 动画")
	var manifests := VehicleRegistry.list_manifests()
	ok(manifests.size() == 1, "车辆插件目录只剩韶山一型一个清单（客车/货车已移除），扫描到 %d 个" % manifests.size())
	var base := VehicleRegistry.build("ss1_base")
	var v := VehicleRegistry.build("ss1_0809")
	ok(base is PoweredVehicle and v is PoweredVehicle and base.display_name != "" and v.display_name != "", "SS1 基型与变体都是可显示、可实例化的可动车辆")
	ok(v.model_name == "SS1" and v.variant_of == "ss1_base" and v.display_name.contains("SS1 0809"), "SS1 为型号名，ss1_0809 继承 base 并保留自己的显示名")
	ok(JHCatalog.vehicle_label().begins_with("韶山一型电力机车 SS1 ") and not JHCatalog.vehicle_label().contains("-") and JHCatalog.vehicle_number().length() == 4, "机车全名按「韶山一型电力机车 SS1 车号」书写：空格分隔、无连字符、四位车号")
	ok(v.bogey_specified and v.bogey_nodes.size() == 2 and v.bogey_nodes[0] == "bogey_A" and v.bogey_nodes[1] == "bogey_B", "变体省略 bogey 时继承基型转向架清单")
	ok(v.interior_file.ends_with("interior_cab.json") and v.eye_local_overridden and v.orbit_anchor_overridden and v.pick_bounds_overridden, "变体省略 interior_file 时继承基型车内视角文件")
	ok(v.eye_local.distance_to(Vector3(0.0, 2.62, -7.65)) < 0.001 and v.orbit_anchor.distance_to(Vector3(0.0, 2.0, 0.0)) < 0.001, "eye_local / orbit_anchor 解析正确 %s %s" % [str(v.eye_local), str(v.orbit_anchor)])
	ok(v.pick_bounds.position.distance_to(Vector3(-1.66, -0.03, -9.70)) < 0.001 and v.pick_bounds.size.distance_to(Vector3(3.32, 4.78, 19.4)) < 0.001, "pick_bounds AABB 解析正确 %s" % str(v.pick_bounds))
	ok(v.speed_unit == "km/h" and approx(v.max_speed_kmh(), 90.0, 0.01) and approx(v.mass_kg, 138000.0, 0.1), "非美国车辆默认 km/h，物理量 SI 存储；SS1 最高 90 km/h")
	ok(ResourceLoader.exists(v.engine_sound_path) and ResourceLoader.exists(v.horn_sound_path) and v.animations.size() == 1, "SS1 插件带引擎/喇叭音频与雨刷雨量驱动动画")
	var smoke_manifest := {
		"schema": "jhrail.vehicle/1", "id": "smoke_demo", "model_name": "Smoke",
		"vehicles": {
			"diesel_base": {"role": "base", "kind": "powered", "display_name": "内燃演示", "model": "demo.glb",
				"traction": {"type": "diesel"}, "smoke": {"position": [0.0, 3.8, -8.0], "type": "diesel", "size": 0.6}},
			"diesel_big": {"role": "variant", "base": "diesel_base", "smoke": {"size": 2.5}},
			"steam_base": {"role": "base", "kind": "powered", "display_name": "蒸汽演示", "model": "demo.glb",
				"traction": {"type": "steam"}, "smoke_position": [0.0, 4.5, -6.0], "smoke_type": "white", "smoke_size": 0.01},
		}
	}
	var diesel := VehicleRegistry.build_from_manifest(smoke_manifest, "diesel_base") as PoweredVehicle
	var diesel_big := VehicleRegistry.build_from_manifest(smoke_manifest, "diesel_big") as PoweredVehicle
	var steam := VehicleRegistry.build_from_manifest(smoke_manifest, "steam_base") as PoweredVehicle
	ok(diesel != null and diesel.has_smoke() and diesel.smoke_type == "diesel" and approx(diesel.smoke_size, 0.6, 0.001) and diesel.smoke_position.distance_to(Vector3(0.0, 3.8, -8.0)) < 0.001, "内燃插件 smoke 段解析位置/类型/大小")
	ok(diesel_big != null and approx(diesel_big.smoke_size, 1.0, 0.001), "smoke.size 超过 1.0 时钳制到 1.0")
	ok(steam != null and steam.smoke_type == "steam" and approx(steam.smoke_size, 0.1, 0.001), "平铺 smoke_* 字段可用，white 归一为 steam，过小值钳制到 0.1")
	var diesel_sim := TrainSim.new([diesel])
	ok(diesel_sim.traction_control() == "engine" and diesel_sim.traction_control_label() == "起机" and diesel_sim.traction_ready(), "内燃机车司机台操纵项为“起机”")
	diesel_sim.set_traction_control(false)
	diesel_sim.throttle = 1.0
	diesel_sim.update(0.05)
	ok(not diesel_sim.traction_ready() and diesel_sim.last_te == 0.0, "未起机时不输出牵引力")
	diesel_sim.set_traction_control(true)
	diesel_sim.update(0.05)
	ok(diesel_sim.traction_ready() and diesel_sim.last_te > 0.0, "起机后恢复牵引")
	var electric_sim := TrainSim.new(Consist.by_preset("solo"))
	ok(electric_sim.traction_control() == "pantograph" and electric_sim.traction_control_label() == "升弓" and electric_sim.traction_ready(), "电力机车司机台操纵项为“升弓”")
	electric_sim.set_traction_control(false)
	ok(not electric_sim.traction_ready() and electric_sim.toggle_traction_control() and electric_sim.pantograph_up, "落弓后不可牵引，再按一次升弓恢复")
	var steam_sim := TrainSim.new([steam])
	ok(steam_sim.traction_control() == "" and steam_sim.traction_control_label() == "", "蒸汽机车不显示升弓/起机开关")
	var smoke_node := TrainNode.new()
	smoke_node.sim = TrainSim.new([diesel])
	get_root().add_child(smoke_node)
	smoke_node._setup_smoke()
	ok(smoke_node.smoke_particles != null and smoke_node.smoke_particles.position.distance_to(Vector3(0.0, 3.8, -8.0)) < 0.001, "插件 smoke 位置生成排烟粒子节点")
	smoke_node._update_smoke(0.1)
	var emitting_on := smoke_node.smoke_particles.emitting
	smoke_node.sim.engine_running = false
	smoke_node._update_smoke(0.1)
	ok(emitting_on and not smoke_node.smoke_particles.emitting, "起机时排烟、停机时停止")
	smoke_node.free()
	var box := _fixture_trailer("boxcar")
	var flat := _fixture_trailer("flatcar")
	var coach := _fixture_trailer("coach_25g")
	ok(box.model_name == "P64" and approx(box.length_m, 15.5, 0.01) and approx(box.payload_kg, 60000.0, 0.1), "无动力拖车由车辆清单 base 条目构造（棚车夹具）")
	ok(flat.model_name == "C64" and approx(flat.length_m, 13.5, 0.01) and coach.model_name == "25G" and approx(coach.length_m, 25.5, 0.01), "敞车与客车夹具同样由车辆清单构造")
	var synth := {
		"schema": "jhrail.vehicle/1", "id": "demo", "model_name": "Demo",
		"units": {"speed": "mph", "region": "US"}, "fallback": "demo_fallback",
		"vehicles": {
			"demo_base": {"role": "base", "kind": "powered", "display_name": "Demo Base", "length_m": 20.0, "mass_t": 100.0, "max_speed_mph": 75.0, "model": "demo.glb", "bogey": ["bogey_A"], "interior_file": "", "engine_sound": "e.wav", "horn_sound": "h.wav"},
			"demo_var": {"role": "variant", "base": "demo_base", "display_name": "Demo Variant", "bogey": [], "animations": [
				{"name": "a0", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a1", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a2", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a3", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a4", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a5", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a6", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a7", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a8", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a9", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a10", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a11", "type": "simple", "nodes": "wheel_*", "property": "rotation:z", "from": 0, "to": 360, "duration": 1.0},
				{"name": "a12", "type": "clip", "clip": "ComplexMove", "loop": true}
			]},
			"empty_var": {"role": "variant", "base": "", "display_name": "空变体", "animations": []},
			"demo_fallback": {"role": "base", "kind": "trailer", "display_name": "Demo Fallback", "length_m": 12.0, "mass_t": 10.0}
		}
	}
	var dv := VehicleRegistry.build_from_manifest(synth, "demo_var")
	ok(dv is PoweredVehicle and dv.speed_unit == "mph" and approx(dv.max_speed_kmh(), 75.0 * 1.609344, 0.01), "美国车辆可用 mph 声明并换算为 km/h (%.2f)" % dv.max_speed_kmh())
	ok(dv.bogey_specified and dv.bogey_nodes.is_empty() and dv.interior_file == "", "变体显式 bogey=[] / interior_file 为空可清空基型缺省项")
	ok(dv.animations.size() == 13 and String(dv.animations[12]["type"]) == "clip", "自定义动画不设 10 组上限，超过 10 组仍完整保留")
	var fbv := VehicleRegistry.build_from_manifest(synth, "empty_var", "demo_fallback")
	ok(fbv != null and fbv is TrailerVehicle and fbv.id == "demo_fallback" and fbv.used_fallback and fbv.fallback_id == "demo_fallback", "无任何可显示/动力/声音参数的条目回退到用户指定的任意 base")
	var fbv2 := VehicleRegistry.build_from_manifest(synth, "missing_vehicle", "demo_base")
	ok(fbv2 != null and fbv2.id == "demo_base" and fbv2.used_fallback, "缺失车辆 id 也回退到 fallback_override 指定的 base")
	# 运行时动画：简单属性驱动 + 复杂 AnimationPlayer 片段
	var tn := TrainNode.new()
	get_root().add_child(tn)
	tn.model_root = Node3D.new()
	tn.model_root.name = "ProbeModelRoot"
	tn.add_child(tn.model_root)
	tn.loco_model = Node3D.new()
	tn.loco_model.name = "ProbeModel"
	tn.model_root.add_child(tn.loco_model)
	var target := Node3D.new()
	target.name = "Target"
	tn.loco_model.add_child(target)
	var ap := AnimationPlayer.new()
	tn.model_root.add_child(ap)
	var anim := Animation.new()
	anim.length = 1.0
	var tr_idx := anim.add_track(Animation.TYPE_VALUE)
	anim.track_set_path(tr_idx, NodePath("Target:position"))
	anim.track_insert_key(tr_idx, 0.0, Vector3.ZERO)
	anim.track_insert_key(tr_idx, 1.0, Vector3.UP)
	var ap_lib: AnimationLibrary
	if ap.has_animation_library(""):
		ap_lib = ap.get_animation_library("")
	else:
		ap_lib = AnimationLibrary.new()
		ap.add_animation_library("", ap_lib)
	ap_lib.add_animation("ComplexMove", anim)
	tn._register_animation({"name": "complex", "type": "clip", "clip": "ComplexMove", "loop": true, "autoplay": true})
	ok(tn._clip_anims.size() == 1 and ap.is_playing() and ap.has_animation("ComplexMove__plugin_loop"), "复杂动画直接复用 AnimationPlayer 片段并支持循环播放")
	ok(tn.play_plugin_animation("complex"), "可按名字再次触发复杂动画片段")
	var wn := Node3D.new()
	wn.name = "wiper_probe"
	tn.model_root.add_child(wn)
	tn.wiper_intensity = 1.0
	tn._register_animation({"name": "wiper", "type": "simple", "nodes": "wiper_*", "driver": "rain", "property": "rotation:z", "unit": "deg", "from": 0.0, "to": 90.0, "duration": 1.0, "loop": true})
	tn._update_plugin_animations(0.5)
	ok(absf(absf(wn.rotation.z) - PI * 0.5) < 0.03, "无限组简单动画按雨量驱动，0.5 周期转到 90°")
	tn.queue_free()

func _test_weather() -> void:
	print("\n[weather] 天气模型")
	var m := WeatherModel.new(7, 10.0)
	m.auto_weather = false
	m.force(WeatherModel.Type.RAIN, false)
	for i in 120:
		m.update(0.1)
	ok(m.blend >= 1.0 and float(m.current["rain"]) > 0.6, "晴→雨 过渡完成 rain=%.2f" % float(m.current["rain"]))
	ok(m.wetness > 0.4, "降雨使湿轨累积 wetness=%.2f" % m.wetness)
	ok(m.current_type == WeatherModel.Type.RAIN, "过渡完成后当前天气=雨")
	var wet_before := m.wetness
	m.force(WeatherModel.Type.CLEAR, false)
	for i in 100:
		m.update(0.1)
	ok(float(m.current["cloud"]) < 0.2, "雨→晴 云量下降 cloud=%.2f" % float(m.current["cloud"]))
	ok(m.wetness < wet_before and m.wetness > 0.3, "放晴后湿轨缓慢消退 wetness=%.2f" % m.wetness)
	m.set_season(WeatherModel.Season.WINTER)
	m.snap_to(WeatherModel.Type.SNOW)
	ok(m.snow_cover > 0.8, "冬季雪天积雪覆盖 snow_cover=%.2f" % m.snow_cover)
	m.force(WeatherModel.Type.THUNDERSTORM, true)
	m.lightning_timer = 999.0
	m.trigger_lightning()
	ok(m.flash > 0.95, "闪电触发 flash=%.2f" % m.flash)
	m.update(0.1)
	ok(m.flash < 0.95 and m.flash > 0.0, "闪电影像衰减 flash=%.2f" % m.flash)
	for i in 10:
		m.update(0.1)
	ok(m.flash == 0.0 and m.lightning_count >= 1, "闪电归零 count=%d" % m.lightning_count)
	m.set_time(23.9)
	m.time_scale = 1.0
	m.update(1.0)
	ok(m.time_hours < 1.0, "时间跨日环绕 %.2f" % m.time_hours)
	var noon := m.sun_elevation_deg(12.0)
	var midnight := m.sun_elevation_deg(0.0)
	ok(approx(noon, 38.1, 0.5) and approx(midnight, -80.7, 0.5), "华中 1 月太阳高度角: 正午 %.1f°, 午夜 %.1f°" % [noon, midnight])
	var m2 := WeatherModel.new(11, 10.0)
	m2.auto_weather = true
	m2.hold_timer = 0.5
	m2.transition_duration = 0.2
	m2.update(1.0)
	ok(m2.transition_count == 1, "自动天气到时切换 (transition_count=%d)" % m2.transition_count)

	# 用户主动切晴：清掉冲突手动覆盖，并在约 5s 内雨停云散、湿轨/水洼/积雪全部收尾
	var q := WeatherModel.new(19, 15.0)
	q.auto_weather = false
	q.snap_to(WeatherModel.Type.RAIN)
	q.set_manual("rain", 0.8)
	q.set_manual("fog", 0.9)
	q.update(0.1)
	q.force(WeatherModel.Type.CLEAR, false, true)
	ok(q.rain_manual < 0.0 and q.fog_manual < 0.0, "用户选晴会清除雨/雾等冲突手动覆盖")
	for i in 60:
		q.update(0.1)
	ok(q.blend >= 1.0 and float(q.current["rain"]) < 0.02 and float(q.current["cloud"]) < 0.1 and q.wetness < 0.05 and q.standing_water < 0.05, "用户切晴 6s 内雨停云散且湿轨/水洼收尾 rain=%.2f cloud=%.2f wet=%.2f puddle=%.2f" % [float(q.current["rain"]), float(q.current["cloud"]), q.wetness, q.standing_water])
	var qs := WeatherModel.new(19, 15.0)
	qs.auto_weather = false
	qs.set_season(WeatherModel.Season.WINTER)
	qs.snap_to(WeatherModel.Type.SNOW)
	qs.force(WeatherModel.Type.CLEAR, false, true)
	for i in 60:
		qs.update(0.1)
	ok(qs.snow_cover < 0.05 and float(qs.current["snow"]) < 0.02, "雪天用户切晴 6s 内积雪融尽 snow_cover=%.2f" % qs.snow_cover)
	# 自动天气仍是雨时，把雨滑杆拉到 0 也要能在 12s 内干轨/退水（不再被预设 wet=1 锁住）
	var mr := WeatherModel.new(23, 15.0)
	mr.auto_weather = false
	mr.snap_to(WeatherModel.Type.RAIN)
	mr.update(0.1)
	mr.set_manual("rain", 0.0)
	for i in 150:
		mr.update(0.1)
	ok(mr.wetness < 0.05 and mr.standing_water < 0.05, "自动雨天手动雨=0：12s 内湿轨/水洼收尾 wet=%.2f puddle=%.2f" % [mr.wetness, mr.standing_water])

	# --- 雷雨（THUNDER_RAIN）：介于「雨」与「雷暴」之间的独立天气档 ---
	ok(WeatherModel.TYPE_COUNT == 8 and WeatherModel.TYPE_NAMES[WeatherModel.Type.THUNDER_RAIN] == "雷雨" and WeatherModel.TYPE_KEYS[WeatherModel.Type.THUNDER_RAIN] == "thunder_rain", "天气共 8 档，含独立「雷雨」档 (key=thunder_rain)")
	ok(WeatherModel.Type.RAIN < WeatherModel.Type.THUNDER_RAIN and WeatherModel.Type.THUNDER_RAIN < WeatherModel.Type.THUNDERSTORM, "枚举顺序：雨 < 雷雨 < 雷暴")
	var pr := m.profile(WeatherModel.Type.RAIN)
	var ptr := m.profile(WeatherModel.Type.THUNDER_RAIN)
	var pts := m.profile(WeatherModel.Type.THUNDERSTORM)
	ok(float(ptr["rain"]) > float(pr["rain"]) and float(ptr["rain"]) < float(pts["rain"]), "雷雨雨量介于雨与雷暴之间 (%.2f)" % float(ptr["rain"]))
	ok(float(ptr["wind"]) > float(pr["wind"]) and float(ptr["wind"]) < float(pts["wind"]), "雷雨风力介于雨与雷暴之间 (%.2f)" % float(ptr["wind"]))
	ok(WeatherModel.LIGHTNING_INTERVAL_THUNDER_RAIN.x > WeatherModel.LIGHTNING_INTERVAL_THUNDERSTORM.x and WeatherModel.LIGHTNING_INTERVAL_THUNDER_RAIN.y > WeatherModel.LIGHTNING_INTERVAL_THUNDERSTORM.y, "雷雨闪电间隔比雷暴更长 (%.1f–%.1fs vs %.1f–%.1fs)" % [WeatherModel.LIGHTNING_INTERVAL_THUNDER_RAIN.x, WeatherModel.LIGHTNING_INTERVAL_THUNDER_RAIN.y, WeatherModel.LIGHTNING_INTERVAL_THUNDERSTORM.x, WeatherModel.LIGHTNING_INTERVAL_THUNDERSTORM.y])
	var tr := WeatherModel.new(17, 18.0)
	tr.auto_weather = false
	tr.snap_to(WeatherModel.Type.THUNDER_RAIN)
	ok(float(tr.current["rain"]) > 0.8 and tr.standing_water > 0.6, "雷雨预设：大雨 + 地面积水 (rain=%.2f standing=%.2f)" % [float(tr.current["rain"]), tr.standing_water])
	tr.lightning_timer = 999.0
	for i in 20:
		tr.update(0.1)
	ok(tr.lightning_count == 0, "雷雨 lightning_timer 未到时不会误触闪电")
	tr.lightning_timer = 0.05
	tr.update(0.1)
	ok(tr.lightning_count == 1 and tr.flash > 0.9, "雷雨到时触发闪电 (count=%d flash=%.2f)" % [tr.lightning_count, tr.flash])
	tr.snap_to(WeatherModel.Type.RAIN)
	tr.lightning_count = 0
	tr.lightning_timer = 0.05
	for i in 10:
		tr.update(0.1)
	ok(tr.lightning_count == 0, "普通雨天不触发闪电")
	# 雷雨自动闪电间隔应落在雷雨区间内；雷暴仍按雷暴区间
	tr.snap_to(WeatherModel.Type.THUNDER_RAIN)
	ok(tr.lightning_timer >= WeatherModel.LIGHTNING_INTERVAL_THUNDER_RAIN.x and tr.lightning_timer <= WeatherModel.LIGHTNING_INTERVAL_THUNDER_RAIN.y, "雷雨 snap_to 后闪电定时在区间内 (%.2fs)" % tr.lightning_timer)
	tr.snap_to(WeatherModel.Type.THUNDERSTORM)
	ok(tr.lightning_timer >= WeatherModel.LIGHTNING_INTERVAL_THUNDERSTORM.x and tr.lightning_timer <= WeatherModel.LIGHTNING_INTERVAL_THUNDERSTORM.y, "雷暴 snap_to 后闪电定时在区间内 (%.2fs)" % tr.lightning_timer)

func _test_puddles() -> void:
	print("\n[weather] 地面积水（水洼）：累积/消退逻辑 + 区域掩码 + 着色器")
	var m := WeatherModel.new(21, 14.0)
	m.auto_weather = false
	m.snap_to(WeatherModel.Type.CLEAR)
	ok(m.standing_water == 0.0, "晴天无水洼 standing=%.2f" % m.standing_water)
	m.snap_to(WeatherModel.Type.RAIN)
	ok(m.standing_water > 0.5 and approx(float(m.snapshot()["standing_water"]), m.standing_water, 1e-6), "雨天预设自带水洼 standing=%.2f 并写入快照" % m.standing_water)
	m.set_season(WeatherModel.Season.WINTER)
	m.snap_to(WeatherModel.Type.SNOW)
	ok(m.standing_water == 0.0, "冬季雪天地面不积水 standing=%.2f" % m.standing_water)
	# 动态累积：从 0 开始，持续降雨逐步上涨并饱和
	var d := WeatherModel.new(21, 14.0)
	d.auto_weather = false
	d.snap_to(WeatherModel.Type.PARTLY_CLOUDY)
	d.standing_water = 0.0
	d.set_manual("rain", 0.85)
	for i in 15:
		d.update(0.1)
	ok(d.standing_water > 0.0 and d.standing_water < 0.25, "降雨初期水洼缓慢出现 standing=%.3f" % d.standing_water)
	var prev := d.standing_water
	var mono := true
	for i in 150:
		d.update(0.1)
		if d.standing_water + 1e-6 < prev:
			mono = false
		prev = d.standing_water
	ok(mono and d.standing_water > 0.5, "持续降雨 16.5s 后水洼明显增大 standing=%.2f 单调=%s" % [d.standing_water, str(mono)])
	for i in 1200:
		d.update(0.1)
	ok(d.standing_water > 0.9 and d.standing_water <= 1.0, "长时间强降雨后水洼接近饱和 standing=%.3f" % d.standing_water)
	# 雨停：先缩小、后干透
	var peak := d.standing_water
	d.set_manual("rain", 0.0)
	for i in 50:
		d.update(0.1)
	ok(d.standing_water < peak and d.standing_water > peak * 0.5, "雨停 5s 后水洼仍在但已缩小 %.2f→%.2f" % [peak, d.standing_water])
	for i in 600:
		d.update(0.1)
	ok(d.standing_water < 0.5, "雨停 65s 后水洼明显消退 standing=%.3f" % d.standing_water)
	for i in 1800:
		d.update(0.1)
	ok(d.standing_water == 0.0, "最终完全干透 standing=%.3f" % d.standing_water)
	# 雨雪可叠加：冬季同时开雨 0.9 与雪 0.9，雪不再把液态降水乘成 0（温度允许时水洼照常形成）
	var sn := WeatherModel.new(22, 14.0)
	sn.auto_weather = false
	sn.set_season(WeatherModel.Season.WINTER)
	sn.snap_to(WeatherModel.Type.SNOW)
	sn.set_manual("temp", 10.0)
	sn.set_manual("rain", 0.9)
	sn.set_manual("snow", 0.9)
	sn.standing_water = 0.0
	for i in 50:
		sn.update(0.1)
	ok(sn.standing_water > 0.10 and float(sn.snapshot()["snow"]) > 0.85 and float(sn.snapshot()["rain"]) > 0.85, "雨 0.9 + 雪 0.9 可叠加：雨雪同时生效且形成水洼 standing=%.3f" % sn.standing_water)
	# 同种子/相同操作完全可复现
	var a := WeatherModel.new(5, 14.0)
	var b := WeatherModel.new(5, 14.0)
	for x in [a, b]:
		x.auto_weather = false
		x.snap_to(WeatherModel.Type.PARTLY_CLOUDY)
		x.set_manual("rain", 0.7)
		for i in 100:
			x.update(0.1)
	ok(approx(a.standing_water, b.standing_water, 1e-9), "积水演化确定性一致 %.4f" % a.standing_water)

	# 水洼层：贴合起伏地形、掩码按轨道种子生成、走廊内阻挡、轨旁与真实洼地可汇水、着色器可加载
	var t1 := TrackPath.new()
	t1.generate(20261215)
	var t2 := TrackPath.new()
	t2.generate(20261215)
	var t3 := TrackPath.new()
	t3.generate(54321)
	var tf := TerrainField.new()
	tf.build(t1, 8801)
	var l1 := PuddleLayer.new()
	get_root().add_child(l1)
	l1.build_for_track(t1, tf)
	var digest1 := l1.mask_digest
	var stats1 := l1.mask_stats.duplicate()
	ok(l1.has_mask and l1.mask_texture != null and l1.material != null and l1.material.shader != null, "水洼层着色器与区域掩码加载成功")
	# 道砟水洼壳：直接复用实际道砟网格几何，逐顶点/三角形重合，不悬空
	ok(l1.ballast_material != null and l1.ballast_material.shader != null and l1._ballast_node != null, "道砟水洼壳材质与节点存在")
	var bmesh: ArrayMesh = l1._ballast_node.mesh if l1._ballast_node != null else null
	var actual_ballast: ArrayMesh = TrackBuilder.Ballast.build(t1, TrackBuilder.BALLAST_TOP, TrackBuilder.BALLAST_BASE)
	ok(bmesh != null and bmesh.get_surface_count() == 1, "道砟水洼壳网格已生成")
	if bmesh != null and actual_ballast != null:
		var barrays := bmesh.surface_get_arrays(0)
		var aarrays := actual_ballast.surface_get_arrays(0)
		var bverts: PackedVector3Array = barrays[Mesh.ARRAY_VERTEX]
		var averts: PackedVector3Array = aarrays[Mesh.ARRAY_VERTEX]
		var max_dev := 0.0
		var ncmp := mini(bverts.size(), averts.size())
		for i in ncmp:
			max_dev = maxf(max_dev, bverts[i].distance_to(averts[i]))
		ok(bverts.size() == averts.size() and max_dev < 0.0005, "道砟水洼壳逐顶点与道砟网格重合（%d 点，最大偏差 %.4f m，无浮空）" % [bverts.size(), max_dev])
		ok((barrays[Mesh.ARRAY_INDEX] as PackedInt32Array) == (aarrays[Mesh.ARRAY_INDEX] as PackedInt32Array), "道砟水洼壳三角形索引与道砟网格一致")
		var buv2: PackedVector2Array = barrays[Mesh.ARRAY_TEX_UV2] if barrays[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
		ok(buv2.size() == bverts.size(), "道砟水洼壳带 UV2 支撑遮罩（排除边坡与外沿）")
	ok(PuddleLayer.SURFACE_OFFSET <= 0.0001, "地面水洼层几何偏移 %.3f m（直接贴合地形）" % PuddleLayer.SURFACE_OFFSET)
	var surface_mesh := l1.mesh as ArrayMesh
	ok(surface_mesh != null and l1.position == Vector3.ZERO and l1.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "水洼网格贴合地形网格、不投射阴影")
	var verts: PackedVector3Array = surface_mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var vcols := TerrainField.COLS
	var probe_ix := 120
	var probe_iz := 60
	var probe_k := probe_iz * vcols + probe_ix
	var probe_x := -TerrainField.HALF + float(probe_ix) * TerrainField.CELL_SIZE
	var probe_z := -TerrainField.HALF + float(probe_iz) * TerrainField.CELL_SIZE
	ok(verts.size() == TerrainField.COLS * TerrainField.ROWS and approx(verts[probe_k].y, tf.grid_height(probe_ix, probe_iz) + PuddleLayer.SURFACE_OFFSET, 0.001) and absf(verts[probe_k].x - probe_x) < 0.001 and absf(verts[probe_k].z - probe_z) < 0.001, "水洼顶点 = 地形高度 + 薄层偏移 (%.3f m)" % verts[probe_k].y)
	var ymin := 1e9
	var ymax := -1e9
	for i in range(0, verts.size(), 37):
		ymin = minf(ymin, verts[i].y)
		ymax = maxf(ymax, verts[i].y)
	ok(ymax - ymin > 0.5, "水洼层随起伏地表贴合（高度跨度 %.2f m）" % (ymax - ymin))
	var l2 := PuddleLayer.new()
	get_root().add_child(l2)
	l2.build_for_track(t2, tf)
	ok(l2.mask_digest == digest1 and approx(float(stats1["blocked_ratio"]), float(l2.mask_stats["blocked_ratio"]), 1e-9), "同一线路种子水洼分布完全一致 digest=%d" % digest1)
	l2.build_for_track(t3, tf)
	ok(l2.mask_digest != digest1, "不同线路种子水洼分布不同")
	ok(float(stats1["blocked_ratio"]) > 0.002 and float(stats1["blocked_ratio"]) < 0.12, "轨道走廊被阻挡（%.2f%% 区域）" % (float(stats1["blocked_ratio"]) * 100.0))
	ok(float(stats1["verge_ratio"]) > 0.02, "轨旁排水沟/露土汇水区存在（%.2f%% 区域）" % (float(stats1["verge_ratio"]) * 100.0))
	ok(float(stats1["concavity_mean"]) > 0.0 and float(stats1["concavity_max"]) > 0.05, "真实地形洼地参与积水（均值 %.3f 峰值 %.2f）" % [float(stats1["concavity_mean"]), float(stats1["concavity_max"])])
	l1.update_state(0.0, 0.0, 0.0, 0.0, null, Vector2(1, 0), 1.0)
	ok(not l1.visible and not l1._ballast_node.visible, "无水时水洼层与道砟薄带一起隐藏")
	l1.update_state(0.6, 0.72, 1.0, 12.5, null, Vector2(1, 0), 1.0)
	ok(l1.visible and approx(float(l1.material.get_shader_parameter("standing_water")), 0.6, 1e-6) and approx(float(l1.material.get_shader_parameter("rain_amount")), 0.72, 1e-6), "水位/雨强写入水洼着色器参数并显示")
	ok(l1._ballast_node.visible and approx(float(l1.ballast_material.get_shader_parameter("standing_water")), 0.6, 1e-6) and approx(float(l1.ballast_material.get_shader_parameter("rain_amount")), 0.72, 1e-6), "水位/雨强同步写入道砟薄带并显示")
	# 物体表面（屋顶/车顶）湿膜 + 小水洼 next_pass：挂在积雪层后面，晴天/有雪时由着色器自行关闭
	var hm := PropMeshFactory.house_mesh()
	var surface_chain_ok := false
	for si in hm.get_surface_count():
		var smat := hm.surface_get_material(si)
		if smat != null and smat.next_pass != null and smat.next_pass.next_pass != null:
			var wshader: Shader = (smat.next_pass.next_pass as ShaderMaterial).shader if smat.next_pass.next_pass is ShaderMaterial else null
			if wshader != null and wshader.resource_path.ends_with("surface_puddle.gdshader"):
				surface_chain_ok = true
				break
	ok(surface_chain_ok, "屋顶材质 next_pass 链包含 surface_puddle.gdshader")
	PropMeshFactory.set_surface_wet(1.0, 0.8, 0.9, 0.1, 12.34)
	var surface_uniform_ok := false
	for wm in PropMeshFactory._surface_wet_mats:
		if wm != null and approx(float(wm.get_shader_parameter("wet_amount")), 1.0, 1e-6) and approx(float(wm.get_shader_parameter("standing_water")), 0.8, 1e-6) and approx(float(wm.get_shader_parameter("snow_cover")), 0.1, 1e-6):
			surface_uniform_ok = true
			break
	ok(surface_uniform_ok, "屋顶/车顶湿膜参数由天气写入")
	# 建筑地基改变高度场后，水洼网格按新版本高度自动重铺
	var pad_y := tf.grid_height(probe_ix, probe_iz) + 1.0
	tf.add_pad(verts[probe_k].x, verts[probe_k].z, pad_y, 10.0, 6.0)
	l1.update_state(0.6, 0.72, 1.0, 12.6, null, Vector2(1, 0), 1.0)
	var verts2: PackedVector3Array = (l1.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	ok(absf(verts2[probe_k].y - (tf.grid_height(probe_ix, probe_iz) + PuddleLayer.SURFACE_OFFSET)) < 0.001 and absf(verts2[probe_k].y - verts[probe_k].y) > 0.9, "地形重铺（建筑地基）后水洼网格自动贴合新高度 %.2f→%.2f" % [verts[probe_k].y, verts2[probe_k].y])
	l1.queue_free()
	l2.queue_free()

func _test_scenery() -> void:
	print("\n[scenery] 随机景物生成")
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8801)
	var sg1 := preload("res://tools/offline_scenery.gd").new()
	get_root().add_child(sg1)
	var sg2 := preload("res://tools/offline_scenery.gd").new()
	get_root().add_child(sg2)
	var sg3 := preload("res://tools/offline_scenery.gd").new()
	get_root().add_child(sg3)
	sg1.generate(track, field, 424242, {})
	var st1 := sg1.get_stats()
	sg2.generate(track, field, 424242, {})
	ok(String(st1["signature"]) == String(sg2.get_stats()["signature"]), "同种子景物布局完全一致 sig=%s" % String(st1["signature"]).substr(0, 10))
	ok(int(st1["total_instances"]) > 300, "景物实例数=%d (chunks=%d)" % [int(st1["total_instances"]), int(st1["chunks"])])
	sg3.generate(track, field, 987654, {})
	ok(String(st1["signature"]) != String(sg3.get_stats()["signature"]), "不同种子布局不同")
	# 秋季树下落叶对象：落叶树生成 LeafLitter MultiMesh（附逐实例随机数），并接入风场/季节材质。
	var lit_sg := preload("res://tools/offline_scenery.gd").new()
	get_root().add_child(lit_sg)
	lit_sg.register_prop("test_deciduous", {"builder": func() -> Mesh: return BoxMesh.new(), "weight": 999.0, "category": "tree", "scale": Vector2(1.0, 1.0), "shadow": false, "deciduous": true})
	lit_sg.register_prop("test_evergreen", {"builder": func() -> Mesh: return BoxMesh.new(), "weight": 1.0, "category": "tree", "scale": Vector2(1.0, 1.0), "shadow": false, "deciduous": false})
	lit_sg.register_prop("test_lobed", {"builder": func() -> Mesh: return BoxMesh.new(), "category": "tree", "deciduous": true, "name_cn": "梧桐", "archetype": "broad_spreading"})
	lit_sg.register_prop("test_conifer", {"builder": func() -> Mesh: return BoxMesh.new(), "category": "tree", "deciduous": false, "archetype": "conifer_pine"})
	ok(lit_sg._leaf_form_for_tree("test_lobed", lit_sg.catalog["test_lobed"]) == "lobed", "梧桐落叶绑定掌状裂叶图集")
	ok(lit_sg._leaf_form_for_tree("test_deciduous", lit_sg.catalog["test_deciduous"]) == "oval", "未标注叶型的阔叶树使用基础宽叶，不混入掌状叶")
	ok(lit_sg._leaf_form_for_tree("test_conifer", lit_sg.catalog["test_conifer"]) == "none", "常绿针叶树不生成落叶")
	lit_sg.generate(track, field, 424242, {})
	var lst := lit_sg.get_stats()
	ok(int(lst["leaf_litter"]) > 0, "落叶树树下生成落叶对象 leaf_litter=%d" % int(lst["leaf_litter"]))
	var litter_found := false
	var litter_custom_ok := false
	var litter_mat_ok := false
	for c in lit_sg.chunks:
		var lmat: ShaderMaterial = c.get("litter_mat", null)
		var mmi: MultiMeshInstance3D = (c["root"] as Node3D).get_node_or_null("LeafLitter") as MultiMeshInstance3D
		if lmat != null and mmi != null and mmi.multimesh != null:
			litter_found = true
			litter_custom_ok = mmi.multimesh.use_custom_data and mmi.multimesh.instance_count > 0 and mmi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			litter_mat_ok = mmi.material_override == lmat and lmat.shader != null and lmat.shader.resource_path.ends_with("leaf_litter.gdshader") and PropMeshFactory._season_mats.has(lmat) and PropMeshFactory._wind_mats.has(lmat)
			if litter_custom_ok and litter_mat_ok:
				break
	ok(litter_found and litter_custom_ok, "LeafLitter 为 MultiMesh + INSTANCE_CUSTOM 逐实例随机数且不投影")
	ok(litter_mat_ok, "落叶材质接入 PropMeshFactory 季节与风场并随 set_season/set_wind 更新")
	# 季节参数下发：秋=1、冬=1 分别控制枯黄/脱落与冬季全落（只对落叶树/落叶层生效）
	PropMeshFactory.set_season(WeatherModel.Season.AUTUMN)
	var season_sm := ShaderMaterial.new()
	season_sm.shader = load("res://addons/cosmo_tree_gen/shaders/leaves.gdshader")
	PropMeshFactory.register_season_material(season_sm)
	ok(approx(float(season_sm.get_shader_parameter("season_autumn")), 1.0, 0.001) and approx(float(season_sm.get_shader_parameter("season_winter")), 0.0, 0.001), "set_season(秋) 下发 autumn=1 winter=0")
	PropMeshFactory.set_season(WeatherModel.Season.WINTER)
	ok(approx(float(season_sm.get_shader_parameter("season_autumn")), 0.0, 0.001) and approx(float(season_sm.get_shader_parameter("season_winter")), 1.0, 0.001), "set_season(冬) 下发 autumn=0 winter=1")
	PropMeshFactory.unregister_season_material(season_sm)
	PropMeshFactory.set_season(WeatherModel.Season.SUMMER)
	lit_sg.queue_free()
	# 各分块数量随机不等 → 非规则排布
	var counts: Array = []
	for c in sg1.chunks:
		counts.append(int(c["count"]))
	var cmin: int = counts.min()
	var cmax: int = counts.max()
	ok(cmax > cmin, "各分块景物数量随机不等 (%d..%d)" % [cmin, cmax])
	# 净空校验：所有自动生成实例距轨道中心线水平距离 >= 3.5m
	var track_xz: Array = []
	var nsamples := int(track.length / 4.0)
	for i in nsamples:
		var tp := track.point_at(track.length * float(i) / float(nsamples), 0.0, 0.0)
		track_xz.append(Vector2(tp.x, tp.z))
	var min_clear := 1e9
	var total_checked := 0
	for c in sg1.chunks:
		for lay in c["layout"]:
			var lx: Dictionary = lay
			var lxf: Transform3D = lx["transform"]
			var oz := Vector2(lxf.origin.x, lxf.origin.z)
			var best := 1e9
			for txz in track_xz:
				var d2: float = (txz as Vector2).distance_squared_to(oz)
				if d2 < best:
					best = d2
			min_clear = minf(min_clear, sqrt(best))
			total_checked += 1
	ok(total_checked == int(st1["total_instances"]), "景物布局记录与统计一致 (%d)" % total_checked)
	# 内置目录现在只有非植物道具（rock/house），树=第三方 cosmo_trees 插件，近轨草=OpenGrass。
	ok(min_clear >= 3.5, "轨旁净空 >= 3.5m (内置道具实测最小 %.2f m)" % min_clear)
	ok(not st1["catalog"].has("pine") and not st1["catalog"].has("broadleaf") and not st1["catalog"].has("weeds"), "内置自写树/草已移除，目录只剩非植物道具: %s" % str(st1["catalog"]))
	# 用户手动覆盖 + 其余照常随机
	var manual := [{"type": "house", "s": 30.0, "lateral": 22.0, "scale": 1.0}, {"type": "rock", "s": 45.0, "lateral": -18.0, "scale": 1.1}]
	sg2.generate(track, field, 424242, {"manual": manual})
	var st2 := sg2.get_stats()
	# 手动指定必须精确出现在布局里；随机部分可能因避让建筑少一棵，所以不能只断言计数严格增加。
	var manual_found := {}
	for c in sg2.chunks:
		for lay in c["layout"]:
			var lx: Dictionary = lay
			var lxf: Transform3D = lx["transform"]
			for mm in manual:
				var md: Dictionary = mm
				var mp := track.point_at(float(md["s"]), float(md["lateral"]), 0.0)
				if String(lx["type"]) == String(md["type"]) and Vector2(lxf.origin.x - mp.x, lxf.origin.z - mp.z).length() < 0.05:
					manual_found[String(md["type"])] = true
	ok(manual_found.has("house") and manual_found.has("rock"), "手动指定景物精确落在指定里程/横向位置 (house %d→%d, rock %d→%d)" % [int(st1["per_type"]["house"]), int(st2["per_type"]["house"]), int(st1["per_type"]["rock"]), int(st2["per_type"]["rock"])])
	ok(int(st2["total_instances"]) > int(st1["total_instances"]), "手动覆盖后自动生成其余部分 (总数 %d→%d)" % [int(st1["total_instances"]), int(st2["total_instances"])])
	# 流式加载
	sg1.update_streaming(0.0)
	ok(sg1.last_active_chunks > 0 and sg1.last_active_chunks < int(st1["chunks"]), "流式加载只激活部分块 active=%d/%d" % [sg1.last_active_chunks, int(st1["chunks"])])
	ok(sg1.last_active_instances < int(st1["total_instances"]), "未加载块的实例不激活 (%d/%d)" % [sg1.last_active_instances, int(st1["total_instances"])])
	# 插件目录热注册
	var before := String(sg1.get_stats()["signature"])
	sg1.register_prop("test_extra", {"builder": func() -> Mesh: return BoxMesh.new(), "weight": 999.0, "category": "near", "scale": Vector2(1, 1), "shadow": false})
	sg1.generate(track, field, 424242, {})
	ok(int(sg1.get_stats()["per_type"].get("test_extra", 0)) > 0, "运行时注册新景物后自动进入随机生成")
	sg1.unregister_prop("test_extra")
	sg1.generate(track, field, 424242, {})
	ok(String(sg1.get_stats()["signature"]) == before, "注销后布局恢复原签名")
	# 区域过滤：带 regions 标签的候选只在对应区域出现，无标签旧道具/内置道具保持通用
	sg1.register_prop("test_region_a", {"builder": func() -> Mesh: return BoxMesh.new(), "weight": 1000.0, "category": "near", "scale": Vector2(1.0, 1.0), "shadow": false, "regions": ["zone_a"]})
	sg1.register_prop("test_region_b", {"builder": func() -> Mesh: return BoxMesh.new(), "weight": 1000.0, "category": "near", "scale": Vector2(1.0, 1.0), "shadow": false, "regions": ["zone_b"]})
	sg1.set_active_region("zone_a")
	sg1.generate(track, field, 424242, {})
	var st_a := sg1.get_stats()
	var pt_a: Dictionary = st_a["per_type"]
	ok(String(st_a["active_region"]) == "zone_a" and int(pt_a.get("test_region_a", 0)) > 0 and int(pt_a.get("test_region_b", 0)) == 0, "区域过滤只启用对应标签景物（zone_a 命中 %d，zone_b 排除）" % int(pt_a.get("test_region_a", 0)))
	ok(int(pt_a.get("rock", 0)) > 0 and int(pt_a.get("house", 0)) > 0, "区域过滤下内置无标签景物照常生成")
	sg1.set_active_region("zone_b")
	sg1.generate(track, field, 424242, {})
	var st_b := sg1.get_stats()
	var pt_b: Dictionary = st_b["per_type"]
	ok(String(st_b["active_region"]) == "zone_b" and int(pt_b.get("test_region_b", 0)) > 0 and int(pt_b.get("test_region_a", 0)) == 0, "切换到 zone_b 后区域候选同步替换（命中 %d，zone_a 排除）" % int(pt_b.get("test_region_b", 0)))
	sg1.set_active_region("")
	sg1.generate(track, field, 424242, {})
	var st_all := sg1.get_stats()
	var pt_all: Dictionary = st_all["per_type"]
	ok(String(st_all["active_region"]) == "" and int(pt_all.get("test_region_a", 0)) > 0 and int(pt_all.get("test_region_b", 0)) > 0, "清空 active_region 后全部标签恢复通用")
	sg1.queue_free()
	sg2.queue_free()
	sg3.queue_free()

func _test_plugins() -> void:
	print("\n[plugins] 插件管理器")
	var api := PluginAPI.new()
	var scenery := preload("res://tools/offline_scenery.gd").new()
	get_root().add_child(scenery)
	api.scenery = scenery
	var state_path := "user://test_plugins_state.json"
	if FileAccess.file_exists(state_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(state_path))
	var pm := PluginManager.new()
	get_root().add_child(pm)
	pm.setup(PackedStringArray(["res://tests/fixtures/plugins"]), state_path, api)
	pm.scan_and_activate()
	var recs := {}
	for r in pm.get_plugin_list():
		recs[String(r["id"])] = r
	ok(recs.has("alpha") and bool(recs["alpha"]["enabled"]), "发现并启用默认插件 alpha")
	ok(pm.load_order.find("alpha") >= 0 and pm.load_order.find("beta") > pm.load_order.find("alpha"), "依赖排序: alpha 在 beta 之前 load_order=%s" % str(pm.load_order))
	ok(recs.has("gamma") and not bool(recs["gamma"]["enabled"]), "gamma 默认禁用")
	ok(recs.has("cycle_a") and not bool(recs["cycle_a"]["valid"]), "循环依赖被识别无效: %s" % str(recs.get("cycle_a", {}).get("errors", [])))
	ok(recs.has("missing_dep") and not bool(recs["missing_dep"]["valid"]), "缺失依赖被识别无效")
	ok(recs.has("broken_entry") and not bool(recs["broken_entry"]["valid"]), "入口脚本缺失被识别无效")
	ok(recs.has("bad_json") and not bool(recs["bad_json"]["valid"]), "损坏 json 被识别无效")
	ok(scenery.catalog.has("test_alpha") and scenery.catalog.has("test_beta"), "插件 on_enable 注册景物成功")
	ok(not scenery.catalog.has("test_gamma"), "未启用插件不注册景物")
	ok(pm.set_enabled("gamma", true), "勾选启用 gamma")
	recs.clear()
	for r in pm.get_plugin_list():
		recs[String(r["id"])] = r
	ok(bool(recs["gamma"]["enabled"]) and scenery.catalog.has("test_gamma"), "启用 gamma 即时生效并注册景物")
	ok(pm.set_enabled("alpha", false), "禁用 alpha")
	recs.clear()
	for r in pm.get_plugin_list():
		recs[String(r["id"])] = r
	ok(not bool(recs["alpha"]["enabled"]) and not bool(recs["beta"]["enabled"]) and not bool(recs["gamma"]["enabled"]), "禁用 alpha 级联禁用 beta/gamma")
	ok(not scenery.catalog.has("test_alpha") and not scenery.catalog.has("test_beta") and not scenery.catalog.has("test_gamma"), "禁用后自动回收景物注册")
	ok(pm.set_enabled("alpha", true), "重新启用 alpha（依赖自动处理）")
	pm.queue_free()
	var api2 := PluginAPI.new()
	api2.scenery = scenery
	var pm2 := PluginManager.new()
	get_root().add_child(pm2)
	pm2.setup(PackedStringArray(["res://tests/fixtures/plugins"]), state_path, api2)
	pm2.scan_and_activate()
	var recs2 := {}
	for r in pm2.get_plugin_list():
		recs2[String(r["id"])] = r
	ok(bool(recs2["alpha"]["enabled"]) and not bool(recs2["beta"]["enabled"]) and not bool(recs2["gamma"]["enabled"]), "启停状态跨实例持久化: alpha=%s beta=%s gamma=%s" % [str(recs2["alpha"]["enabled"]), str(recs2["beta"]["enabled"]), str(recs2["gamma"]["enabled"])])
	pm2.reload()
	ok(pm2.enabled_count() == 1, "reload() 后状态一致 enabled=%d" % pm2.enabled_count())
	pm2.queue_free()
	var pm3 := PluginManager.new()
	get_root().add_child(pm3)
	var api3 := PluginAPI.new()
	api3.scenery = scenery
	pm3.setup(PackedStringArray(["res://plugins"]), "user://test_plugins_bundled_state.json", api3)
	pm3.scan_and_activate()
	var bundled := {}
	for r in pm3.get_plugin_list():
		bundled[String(r["id"])] = r
	var cosmo_trees_id := plugin_id_by_dir(pm3, "/cosmo_trees")
	ok(bundled.size() >= 2 and cosmo_trees_id != "" and bool(bundled.get(cosmo_trees_id, {}).get("valid", false)) and bool(bundled.get(cosmo_trees_id, {}).get("enabled", false)), "内置插件 cosmo_trees（第三方 Cosmo Tree Gen）有效且默认启用，ID=%s" % cosmo_trees_id)
	var cosmo_tree_ids := ["cosmo_ash", "cosmo_ash_b", "cosmo_spruce", "cosmo_spruce_b", "cosmo_bush", "cosmo_bush_b"]
	var cosmo_ok := true
	for tid in cosmo_tree_ids:
		if not scenery.catalog.has(tid):
			cosmo_ok = false
	ok(cosmo_ok and scenery.catalog.has("brick_hut"), "第三方 cosmo_trees 注册 6 种树/灌木，rural_huts 注册 brick_hut")
	ok(bool(scenery.catalog["cosmo_ash"].get("deciduous", false)) and bool(scenery.catalog["cosmo_bush"].get("deciduous", false)) and not bool(scenery.catalog["cosmo_spruce"].get("deciduous", true)), "cosmo_trees 注册落叶标记：白蜡/灌木落叶，云杉常绿")
	ok(not scenery.catalog.has("silver_pine") and not bundled.has("extra_pines"), "自写银松插件已弃用")
	pm3.queue_free()
	scenery.queue_free()



func _flora_has_id(reg: Dictionary, sid: String) -> bool:
	for sv in reg.get("species", []):
		if String((sv as Dictionary).get("id", "")) == sid:
			return true
	return false

func _flora_find(reg: Dictionary, sid: String) -> Dictionary:
	for sv in reg.get("species", []):
		if String((sv as Dictionary).get("id", "")) == sid:
			return sv
	return {}

func _test_regional_flora() -> void:
	print("\n[regional_flora] 四区植被目录、低面数参数与 OpenGrass 草层")
	var raw = JSON.parse_string(FileAccess.get_file_as_string("res://plugins/regional_flora/data/regions.json"))
	ok(raw is Dictionary, "四区植被目录 JSON 可解析")
	var data: Dictionary = raw if raw is Dictionary else {}
	var regions: Array = data.get("regions", [])
	ok(regions.size() == 4, "目录含 4 个区域 (%d)" % regions.size())
	var region_map := {}
	var counts_ok := true
	var meta_ok := true
	var layer_ref_ok := true
	var arch_set := {}
	var total_wood := 0
	for rv in regions:
		var reg: Dictionary = rv
		var rid := String(reg.get("id", ""))
		region_map[rid] = reg
		var sps: Array = reg.get("species", [])
		var cnts: Dictionary = reg.get("counts", {})
		if sps.size() < 15 or int(reg.get("species_count", 0)) != sps.size():
			counts_ok = false
		var sum_forms := 0
		for ck in ["tree", "shrub", "herb"]:
			var cv := int(cnts.get(ck, 0))
			sum_forms += cv
			if cv <= 0:
				counts_ok = false
		if sum_forms != sps.size():
			counts_ok = false
		if (reg.get("evidence", []) as Array).size() < 2:
			meta_ok = false
		var by_id := {}
		var actual_forms := {}
		for sv in sps:
			var sp: Dictionary = sv
			var sid := String(sp.get("id", ""))
			var form := String(sp.get("form", ""))
			if sid == "" or by_id.has(sid):
				meta_ok = false
			by_id[sid] = sp
			actual_forms[form] = int(actual_forms.get(form, 0)) + 1
			if String(sp.get("name_cn", "")) == "" or String(sp.get("latin", "")) == "" or String(sp.get("archetype", "")) == "":
				meta_ok = false
			if not (sp.get("gbif") is Dictionary) or not (sp.get("inat") is Dictionary):
				meta_ok = false
			if form == "herb":
				continue
			if form == "tree" or form == "shrub":
				total_wood += 1
				arch_set[String(sp.get("archetype", ""))] = true
				var hts = sp.get("height_m", null)
				var lt = sp.get("leaf_tint", null)
				if not (hts is Array) or (hts as Array).size() != 2 or float((hts as Array)[0]) <= 0.0 or float((hts as Array)[1]) < float((hts as Array)[0]):
					meta_ok = false
				if float(sp.get("crown_ratio", 0.0)) <= 0.0:
					meta_ok = false
				if not (String(sp.get("leaf_tex", "")) in ["broad", "fine", "needle"]):
					meta_ok = false
				if not (lt is Array) or (lt as Array).size() != 3:
					meta_ok = false
				if not (sp.get("deciduous") is bool):
					meta_ok = false
			else:
				meta_ok = false
		for ck in ["tree", "shrub", "herb"]:
			if int(cnts.get(ck, 0)) != int(actual_forms.get(ck, 0)):
				counts_ok = false
		var grass_ids := {}
		for lv0 in reg.get("grass_layers", []):
			var lv: Dictionary = lv0
			if String(lv.get("role", "")) == "" or not OpenGrassPresets.GRASSES.has(String(lv.get("preset", ""))):
				meta_ok = false
			var ids: Array = lv.get("species", [])
			if ids.is_empty():
				layer_ref_ok = false
			for sid0 in ids:
				var sid := String(sid0)
				if not by_id.has(sid) or String((by_id[sid] as Dictionary).get("form", "")) != "herb" or grass_ids.has(sid):
					layer_ref_ok = false
				grass_ids[sid] = true
		for sid in by_id.keys():
			if String((by_id[sid] as Dictionary).get("form", "")) == "herb" and not grass_ids.has(String(sid)):
				layer_ref_ok = false
	var region_ids_ok := region_map.has("north_china") and region_map.has("south_china") and region_map.has("southwest") and region_map.has("northeast")
	ok(counts_ok, "四区各 >=15 种（16/16/16/16），乔木/灌木/草本计数与清单一致")
	ok(meta_ok, "物种字段、证据、木本高度/叶色/落叶属性完整")
	ok(layer_ref_ok, "每个草本物种都且只被一个区域草层覆盖，层预设合法")
	ok(region_ids_ok and total_wood == 41 and arch_set.size() >= 10, "四区标识齐全，木本 %d 种，树形原型 %d 类" % [total_wood, arch_set.size()])
	var shared_ok := false
	if region_ids_ok:
		shared_ok = _flora_has_id(region_map["north_china"], "zisuihuai") and _flora_has_id(region_map["northeast"], "zisuihuai_ne") \
			and _flora_has_id(region_map["north_china"], "shaji") and _flora_has_id(region_map["northeast"], "shaji_ne") \
			and _flora_has_id(region_map["south_china"], "chesangzi") and _flora_has_id(region_map["southwest"], "chesangzi_sw") \
			and _flora_has_id(region_map["north_china"], "zihuamuxu") and _flora_has_id(region_map["southwest"], "zihuamuxu")
	ok(shared_ok, "跨区共享物种 ID 去重正确（东北/西南木本加后缀，共享草本复用 ID）")
	var flower_ok := true
	var flower_kinds := {}
	for rv in regions:
		for sv in (rv as Dictionary).get("species", []):
			var sp: Dictionary = sv
			if String(sp.get("form", "")) == "herb":
				continue
			var fl0 = sp.get("flower", null)
			if not (fl0 is Dictionary):
				flower_ok = false
				continue
			var fd: Dictionary = fl0
			var months0 = fd.get("months", null)
			if String(fd.get("period", "")) == "" or String(fd.get("color", "")) == "" or not (months0 is Array) or (months0 as Array).is_empty():
				flower_ok = false
			if not (fd.get("spring_bloom") is bool) or not (fd.get("showy") is bool) or not (fd.get("phenology", "") in ["先花后叶", "花叶同放", "先叶后花"]):
				flower_ok = false
			flower_kinds[String(fd.get("kind", "none"))] = true
	ok(flower_ok, "41 个木本均带花期/花色/花径/先花后叶物候字段，花序类型含 %d 类" % flower_kinds.size())
	var summary: Dictionary = data.get("catalog_summary", {})
	ok(int(summary.get("woody_cards", 0)) == 41 and int(summary.get("woody_unique_species", 0)) == 38 and (summary.get("woody_duplicates", []) as Array).size() == 3, "跨区重复木本统计正确：41 卡 / 38 个唯一物种 / 3 个重复种")
	var meta_tax_ok := _flora_has_id(region_map["southwest"], "huanghuamu") and _flora_has_id(region_map["northeast"], "xingandujuan")
	if meta_tax_ok:
		meta_tax_ok = String((_flora_find(region_map["southwest"], "huanghuamu") as Dictionary).get("name_cn", "")) == "尼泊尔黄花木" \
			and String((_flora_find(region_map["southwest"], "zangchuanyang") as Dictionary).get("latin", "")) == "Populus szechuanica var. tibetica" \
			and String((_flora_find(region_map["south_china"], "taiwanxiangsi") as Dictionary).get("form", "")) == "tree" \
			and String((_flora_find(region_map["northeast"], "xingandujuan") as Dictionary).get("protection", "")) != ""
	ok(meta_tax_ok, "名称/学名/形态/保护等级修订已生效（尼泊尔黄花木、藏川杨变种、台湾相思乔木、兴安杜鹃保护）")

	var state_path := "user://test_regional_flora_state.json"
	if FileAccess.file_exists(state_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(state_path))
	var api := PluginAPI.new()
	var sg := preload("res://tools/offline_scenery.gd").new()
	var gf := GrassField.new()
	get_root().add_child(sg)
	get_root().add_child(gf)
	gf.quality = "off"
	gf.open_grass = OpenGrass3D.new()
	gf.open_grass.name = "OpenGrass"
	gf.add_child(gf.open_grass)
	gf._capture_base_look()
	api.scenery = sg
	api.grass = gf
	var pm := PluginManager.new()
	get_root().add_child(pm)
	pm.setup(PackedStringArray(["res://plugins"]), state_path, api)
	pm.scan_and_activate()
	var regional_flora_id := plugin_id_by_dir(pm, "/regional_flora")
	var rec: Dictionary = pm.plugins.get(regional_flora_id, {})
	var inst = rec.get("instance")
	ok(regional_flora_id != "" and bool(rec.get("valid", false)) and bool(rec.get("enabled", false)) and inst != null, "regional_flora 插件有效且默认启用，ID=%s" % regional_flora_id)
	var reg_expected := 0
	var reg_count := 0
	for rv in regions:
		var reg: Dictionary = rv
		var rid := String(reg.get("id", ""))
		for sv in reg.get("species", []):
			var sp: Dictionary = sv
			if String(sp.get("form", "")) == "herb":
				continue
			reg_expected += 1
			var pid := "flora_%s_%s" % [rid, String(sp.get("id", ""))]
			if sg.catalog.has(pid) and (sg.catalog[pid].get("regions", []) as Array).has(rid):
				reg_count += 1
	var flora_prop_count := 0
	for k in sg.catalog.keys():
		if String(k).begins_with("flora_"):
			flora_prop_count += 1
	ok(reg_expected == 41 and reg_count == 41 and flora_prop_count == 41, "每区木本注册为带区域标签的 prop（共 %d 个），草本不单独建高模" % flora_prop_count)

	var preset_ok := true
	var thin_ok := true
	var branch_ok := true
	for rv in regions:
		var reg: Dictionary = rv
		for sv in reg.get("species", []):
			var sp: Dictionary = sv
			if String(sp.get("form", "")) == "herb":
				continue
			var preset: CosmoTreePreset = inst._make_preset(sp)
			if preset == null or preset.foliage_params == null or preset.trunk_params == null:
				preset_ok = false
				continue
			if preset.foliage_params.leaf_double or preset.foliage_params.type != CosmoFoliageParams.Type.LEAVES:
				preset_ok = false
			if not (preset.foliage_material is ShaderMaterial) or not (preset.trunk_material is StandardMaterial3D):
				preset_ok = false
			var fl_test: Dictionary = sp.get("flower", {})
			var expect_leafless := String(fl_test.get("kind", "none")) != "none" and String(fl_test.get("phenology", "")) == "先花后叶"
			if preset.trunk_params.quality != 1 or not preset.create_trunk or preset.create_foliage == expect_leafless:
				thin_ok = false
			if preset.branch_levels.is_empty() or preset.branch_levels.size() > 2:
				branch_ok = false
			for lv0 in preset.branch_levels:
				var lv: CosmoBranchLevel = lv0
				if lv.segments < 1 or lv.segments > 2:
					branch_ok = false
	ok(preset_ok, "41 个木本预设均为单层叶片薄卡（leaf_double=false）并带合法材质")
	ok(thin_ok and branch_ok, "41 个木本预设树干 quality=1、枝级<=2、枝段 segments<=2")
	var arch_sigs := {}
	for arch in arch_set.keys():
		var shape: Dictionary = inst._archetype_params(String(arch), 6.0, 1.0)
		arch_sigs["%s|%s|%s" % [str(shape.get("trunk")), str(shape.get("levels")), str(shape.get("foliage"))]] = true
	ok(arch_sigs.size() == arch_set.size(), "树形原型参数彼此不同 (%d/%d)" % [arch_sigs.size(), arch_set.size()])

	var sample_ids := ["flora_north_china_maobaiyang", "flora_north_china_hanliu", "flora_south_china_maweisong", "flora_northeast_xinganluoyesong", "flora_north_china_zisuihuai"]
	var build_ok := true
	var lowpoly_ok := true
	var far_ok := true
	var tri_parts := PackedStringArray()
	for pid in sample_ids:
		if not sg.catalog.has(pid):
			build_ok = false
			continue
		var e: Dictionary = sg.catalog[pid]
		var near = (e["builder"] as Callable).call()
		var far = (e["builder_far"] as Callable).call()
		if not (near is ArrayMesh) or not (far is ArrayMesh):
			build_ok = false
			continue
		var models: Dictionary = inst.get_stats().get("models", {})
		if not models.has(pid):
			build_ok = false
			continue
		var mst: Dictionary = models[pid]
		var nt := int(mst.get("tris_lod0", 0))
		var ft := int(mst.get("tris_far", 0))
		if nt <= 0 or ft <= 0 or float(mst.get("height_m", 0.0)) <= 0.0:
			build_ok = false
		if nt > 12000:
			lowpoly_ok = false
		if ft > nt:
			far_ok = false
		tri_parts.append("%s=%d/%d" % [String(pid).replace("flora_", ""), nt, ft])
	ok(build_ok, "抽样构建 5 个代表木本（杨/柳/松/落叶松/灌木）成功")
	ok(lowpoly_ok and far_ok, "抽样 LOD0<=12000 三角形且远景 LOD 更省: %s" % ", ".join(tri_parts))

	inst.set_region("north_china")
	var g0: Dictionary = gf.get_stats()
	var ly0: Array = g0.get("layers", [])
	var north_ok := String(g0.get("region", "")) == "north_china" and int(g0.get("layer_count", 0)) == 3 and (g0.get("mix", []) as Array).size() == 6 and gf.get_child_count() == 3 and ly0.size() == 3
	if north_ok:
		var l0: Dictionary = ly0[0]
		var l1: Dictionary = ly0[1]
		var l2: Dictionary = ly0[2]
		north_ok = String(l0.get("preset", "")) == "steppe" and String(l1.get("preset", "")) == "feather_grass" and String(l2.get("preset", "")) == "wildflowers" and int(l1.get("head_shape", -1)) == 1
	ok(north_ok, "华北草层=3 层 OpenGrass（steppe/feather_grass/wildflowers），6 种草本全覆盖")
	var mix_cfg_ok := false
	if north_ok and gf._layer_nodes.size() == 3:
		var plume: OpenGrass3D = gf._layer_nodes[1]
		mix_cfg_ok = approx(plume.blade_height, 0.76, 0.001) and approx(plume.seed_heads, 0.26, 0.001) and approx(plume.density, 34.0, 0.001) and plume.head_shape == 1 and plume.root_color.is_equal_approx(Color(0.18, 0.16, 0.07))
	ok(mix_cfg_ok, "区域草层覆盖 OpenGrass 高度/密度/穗型/颜色参数")
	inst.set_region("southwest")
	var g1: Dictionary = gf.get_stats()
	var ly1: Array = g1.get("layers", [])
	var sw_ok := String(g1.get("region", "")) == "southwest" and int(g1.get("layer_count", 0)) == 3 and (g1.get("mix", []) as Array).size() == 6 and gf.get_child_count() == 3 and ly1.size() == 3
	if sw_ok:
		sw_ok = String((ly1[0] as Dictionary).get("preset", "")) == "fescue_tussock" and String((ly1[1] as Dictionary).get("preset", "")) == "rye" and String((ly1[2] as Dictionary).get("role", "")) == "forb"
	ok(sw_ok, "切换西南后替换为高原草甸/高草穗/杂类草 3 层，旧层节点已回收")
	inst.set_region("not_a_region")
	var g2: Dictionary = gf.get_stats()
	ok(String(g2.get("region", "")) == "north_china" and int(g2.get("layer_count", 0)) == 3, "无效区域名回落到 north_china")
	pm.set_enabled(regional_flora_id, false)
	var gd: Dictionary = gf.get_stats()
	ok(String(gd.get("region", "")) == "" and int(gd.get("layer_count", 0)) == 1 and (gd.get("mix", []) as Array).is_empty() and String(sg.active_region) == "", "禁用插件后移除景物区域过滤并恢复默认草甸")
	if FileAccess.file_exists(state_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(state_path))
	gf.queue_free()
	sg.queue_free()
	pm.queue_free()


func _test_surface_normals() -> void:
	print("\n[surface_normals] 全局参数化凹凸法线")
	SurfaceNormalManager.load_config()
	var profiles := SurfaceNormalManager._profiles()
	ok(profiles.has("vehicle_gentle") and profiles.has("concrete") and profiles.has("concrete_rough"), "配置包含 vehicle_gentle / concrete / concrete_rough 三套档位")
	ok(SurfaceNormalManager.resolve_profile({"surface_group": "vehicle"}) == "vehicle_gentle", "车辆组解析到 vehicle_gentle")
	ok(SurfaceNormalManager.resolve_profile({"category": "building", "pbr_level": 0}) == "concrete" and SurfaceNormalManager.resolve_profile({"category": "building", "pbr_level": 1}) == "concrete", "建筑 pbr_level 0/1 → concrete")
	ok(SurfaceNormalManager.resolve_profile({"category": "building", "pbr_level": 2}) == "concrete_rough" and SurfaceNormalManager.resolve_profile({"category": "building", "pbr_level": 3}) == "concrete_rough" and SurfaceNormalManager.resolve_profile({"category": "building", "pbr_level": 99}) == "concrete_rough", "建筑 pbr_level 2/3/99 → concrete_rough")
	ok(SurfaceNormalManager.resolve_profile({"surface_group": "railway_subgrade", "pbr_level": 1}) == "concrete" and SurfaceNormalManager.resolve_profile({"surface_group": "railway_subgrade", "pbr_level": 2}) == "concrete_rough", "铁路路基组同样按 pbr_level 选择 concrete / concrete_rough")
	ok(SurfaceNormalManager.resolve_profile({"category": "building", "pbr_level": "high"}) == "concrete_rough" and SurfaceNormalManager.resolve_profile({"category": "building", "pbr_level": "smooth"}) == "concrete", "pbr_level 支持 high / smooth 等文本档位")
	ok(SurfaceNormalManager.resolve_profile({"category": "building"}) == "concrete" and SurfaceNormalManager.resolve_profile({"category": "railway_subgrade"}) == "concrete_rough", "缺省 pbr_level 时建筑用 concrete、路基用 concrete_rough")
	ok(SurfaceNormalManager.resolve_profile({"surface_group": "vehicle", "normal_profile": "concrete_rough"}) == "concrete_rough", "显式 normal_profile 覆盖组默认值")
	ok(SurfaceNormalManager.resolve_profile({"surface_group": "vehicle", "normal_profile": "none"}) == "" and SurfaceNormalManager.resolve_profile({"category": "building", "custom_normal": true}) == "", "normal_profile=none / custom_normal 可显式关闭全局法线")
	ok(SurfaceNormalManager.resolve_profile({"category": "tree"}) == "" and SurfaceNormalManager.resolve_profile({"category": "near"}) == "", "未归类的植物/近景不套用全局凹凸法线")

	# 材质级：只处理没有自定义法线的 StandardMaterial3D / ORMMaterial3D。
	var plain := StandardMaterial3D.new()
	plain.roughness = 0.82
	plain.metallic = 0.0
	var building_def := {"surface_group": "building", "pbr_level": 2}
	var out := SurfaceNormalManager.apply_to_material(plain, building_def, true, "unit_building") as StandardMaterial3D
	ok(out != null and out != plain and out.detail_enabled and out.detail_normal != null and out.normal_texture == null, "无自定义法线建筑材质获得 detail_normal，原 normal_texture 仍为空")
	ok(out.detail_blend_mode == 3 and out.detail_albedo == null, "detail 使用 Multiply 混合（默认白色 albedo 不改变底色，避免 D3D12 发白）" )
	ok(out.detail_normal.get_image().get_format() == Image.FORMAT_RGBAH and out.detail_normal.get_image().has_mipmaps(), "detail normal 使用 half-float + mipmap，低强度下不存在 8-bit 色阶且缩小时平滑")
	ok(approx(out.uv2_triplanar_sharpness, 0.5, 0.01), "建筑/路基三轴投影低速混合，曲面/倒角过渡更平滑")
	ok(not plain.detail_enabled, "默认复制材质，不污染共享源材质")
	ok(out.uv2_triplanar and out.detail_uv_layer == BaseMaterial3D.DETAIL_UV_2, "detail normal 使用 UV2 三平面，摆脱插件 UV 限制")
	ok(out.uv2_world_triplanar, "建筑/路基默认世界空间三平面：任意缩放/朝向的插件表面凹凸密度一致")
	var meta: Dictionary = out.get_meta(SurfaceNormalManager.META_APPLIED, {})
	ok(String(meta.get("profile", "")) == "concrete_rough" and String(meta.get("owner", "")) == "unit_building", "材质元数据记录 concrete_rough 与来源插件")

	var soft := SurfaceNormalManager.apply_to_material(plain, {"surface_group": "building", "pbr_level": 2, "normal_strength": 0.5}, true, "unit") as StandardMaterial3D
	ok(soft != null and soft.detail_enabled and soft.detail_normal != out.detail_normal and approx(float((soft.get_meta(SurfaceNormalManager.META_APPLIED) as Dictionary).get("strength", 0.0)), 0.5, 0.001), "normal_strength=0.5 生成不同强度的法线贴图")
	var zero := SurfaceNormalManager.apply_to_material(plain, {"surface_group": "building", "normal_strength": 0.0}, true, "unit")
	ok(zero == plain and not zero.has_meta(SurfaceNormalManager.META_APPLIED), "strength=0 不套用法线")
	var twice := SurfaceNormalManager.apply_to_material(out, building_def, true, "unit")
	ok(twice == out, "同一材质重复调用不会叠加第二层法线")

	var ntex := PlaceholderTexture2D.new()
	ntex.size = Vector2i(4, 4)
	var custom := StandardMaterial3D.new()
	custom.roughness = 0.82
	custom.normal_enabled = true
	custom.normal_texture = ntex
	var custom_out := SurfaceNormalManager.apply_to_material(custom, building_def, true, "unit")
	ok(custom_out == custom and not custom_out.has_meta(SurfaceNormalManager.META_APPLIED) and (custom_out as StandardMaterial3D).normal_texture == ntex, "已有 normal_texture 的自定义法线材质保持原样")
	var custom_detail := StandardMaterial3D.new()
	custom_detail.roughness = 0.82
	custom_detail.detail_enabled = true
	custom_detail.detail_normal = ntex
	ok(SurfaceNormalManager.apply_to_material(custom_detail, building_def, true, "unit") == custom_detail, "已有 detail_normal 的材质不被覆盖")
	var shader_mat := ShaderMaterial.new()
	ok(SurfaceNormalManager.apply_to_material(shader_mat, building_def, true, "unit") == shader_mat and not shader_mat.has_meta(SurfaceNormalManager.META_APPLIED), "ShaderMaterial 视为自定义着色器法线，保持原样")

	var glass := StandardMaterial3D.new()
	glass.roughness = 0.82
	glass.metallic = 0.45
	ok(SurfaceNormalManager.apply_to_material(glass, building_def, true, "unit") == glass, "建筑组跳过高金属度玻璃/五金")
	var alpha_mat := StandardMaterial3D.new()
	alpha_mat.roughness = 0.82
	alpha_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ok(SurfaceNormalManager.apply_to_material(alpha_mat, building_def, true, "unit") == alpha_mat, "透明材质跳过凹凸法线")
	var emi := StandardMaterial3D.new()
	emi.roughness = 0.82
	emi.emission_enabled = true
	ok(SurfaceNormalManager.apply_to_material(emi, building_def, true, "unit") == emi, "自发光材质跳过凹凸法线")

	# 车辆：缓和凹凸。
	var paint := StandardMaterial3D.new()
	paint.roughness = 0.36
	paint.metallic = 0.45
	var car_out := SurfaceNormalManager.apply_to_material(paint, {"surface_group": "vehicle"}, true, "train_unit") as StandardMaterial3D
	var car_meta: Dictionary = car_out.get_meta(SurfaceNormalManager.META_APPLIED, {}) if car_out != null else {}
	ok(car_out != null and car_out.detail_enabled and String(car_meta.get("profile", "")) == "vehicle_gentle", "车辆漆面材质获得 vehicle_gentle 缓和凹凸")
	ok(car_out != null and not car_out.uv2_world_triplanar, "车辆保持随车物体空间三平面，行驶时不发生世界空间纹理滑动")
	ok(car_out != null and approx(car_out.uv2_triplanar_sharpness, 0.35, 0.01), "车辆三轴投影低速混合，过渡更平滑")

	# Mesh / 节点树：逐表面跳过已有法线的表面。
	var mixed_mesh := _normal_test_mesh(plain)
	var st2 := SurfaceTool.new()
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	st2.set_normal(Vector3.UP)
	st2.add_vertex(Vector3(1, 0, 0)); st2.add_vertex(Vector3(0, 0, 1)); st2.add_vertex(Vector3(1, 0, 1))
	mixed_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st2.commit_to_arrays())
	mixed_mesh.surface_set_material(1, custom)
	var mesh_applied := SurfaceNormalManager.apply_to_mesh(mixed_mesh, building_def, "mesh_unit")
	var mesh_s0 := mixed_mesh.surface_get_material(0) as StandardMaterial3D
	ok(mesh_applied == 1 and mesh_s0 != null and mesh_s0.detail_enabled and String((mesh_s0.get_meta(SurfaceNormalManager.META_APPLIED) as Dictionary).get("profile", "")) == "concrete_rough" and mixed_mesh.surface_get_material(1) == custom, "ArrayMesh 只给无自定义法线的表面加 detail_normal")

	var tree_root := Node3D.new()
	var mi_plain := MeshInstance3D.new()
	mi_plain.mesh = _normal_test_mesh(plain)
	mi_plain.material_override = paint
	tree_root.add_child(mi_plain)
	var mi_custom := MeshInstance3D.new()
	mi_custom.mesh = _normal_test_mesh(custom)
	tree_root.add_child(mi_custom)
	var tree_applied := SurfaceNormalManager.apply_to_tree(tree_root, {"surface_group": "vehicle"}, "tree_unit")
	var over := mi_plain.material_override as StandardMaterial3D
	ok(tree_applied == 1 and over != null and over.detail_enabled and String((over.get_meta(SurfaceNormalManager.META_APPLIED) as Dictionary).get("profile", "")) == "vehicle_gentle", "节点树给车辆 GLB/回退模型的无语法线材质加 vehicle_gentle")
	ok(mi_custom.get_active_material(0) == custom and not custom.has_meta(SurfaceNormalManager.META_APPLIED), "节点树保留已有自定义法线的材质")
	tree_root.free()

	# 内置对象：房屋只补无自定义法线的表面，道砟/轨枕接入轨道交通表面组。
	var sg := preload("res://tools/offline_scenery.gd").new()
	get_root().add_child(sg)
	var house_def: Dictionary = sg.catalog["house"]
	ok(String(house_def.get("surface_group", "")) == "building" and int(house_def.get("pbr_level", -1)) == 2, "内置 house 从配置接入 building / pbr_level=2")
	sg._ensure_meshes()
	var house_mesh: Mesh = sg.catalog["house"]["_mesh"]
	var house_applied := 0
	var house_custom_kept := 0
	for si in house_mesh.get_surface_count():
		var hm := house_mesh.surface_get_material(si) as BaseMaterial3D
		if hm == null:
			continue
		if hm.has_meta(SurfaceNormalManager.META_APPLIED):
			house_applied += 1
		if hm.normal_texture != null and not hm.has_meta(SurfaceNormalManager.META_APPLIED):
			house_custom_kept += 1
	ok(house_applied > 0 and house_custom_kept > 0, "内置 house: 无自定义法线表面补齐(%d)，原有墙/瓦法线保留(%d)" % [house_applied, house_custom_kept])

	# 插件 API：manifest、插件实例 pbr_level、运行期 setter 与 register_prop 显式值。
	var api := PluginAPI.new()
	api.scenery = sg
	api.current_plugin_id = "test_building_plugin"
	api.current_manifest = {"pbr_level": 1, "surface_group": "building"}
	var fake_plugin := _FakePbrPlugin.new()
	fake_plugin.pbr_level = 3
	api.current_instance = fake_plugin
	var plugin_mesh := _normal_test_mesh(plain)
	api.register_prop("test_pbr_building", {"builder": func() -> Mesh: return plugin_mesh, "category": "building", "weight": 0.0, "scale": Vector2(1, 1), "shadow": false})
	ok(int(sg.catalog["test_pbr_building"].get("pbr_level", -1)) == 3 and String(sg.catalog["test_pbr_building"].get("plugin_id", "")) == "test_building_plugin", "插件实例的 pbr_level=3 自动带入注册景物")
	api.set_pbr_level(1)
	var plugin_mesh2 := _normal_test_mesh(plain)
	api.register_prop("test_runtime_building", {"builder": func() -> Mesh: return plugin_mesh2, "category": "building", "weight": 0.0, "scale": Vector2(1, 1), "shadow": false})
	ok(int(sg.catalog["test_runtime_building"].get("pbr_level", -1)) == 1, "PluginAPI.set_pbr_level() 覆盖 manifest/实例值")
	var plugin_mesh3 := _normal_test_mesh(plain)
	api.register_prop("test_explicit_building", {"builder": func() -> Mesh: return plugin_mesh3, "category": "building", "pbr_level": 2, "weight": 0.0, "scale": Vector2(1, 1), "shadow": false})
	ok(int(sg.catalog["test_explicit_building"].get("pbr_level", -1)) == 2, "register_prop 显式 pbr_level 优先级最高")
	# 第二个插件的 manifest 不应收到上一个插件 set_pbr_level 的残留。
	api.current_plugin_id = "test_second_plugin"
	api.current_manifest = {"pbr_level": 0, "surface_group": "building"}
	api.current_instance = null
	var plugin_mesh4 := _normal_test_mesh(plain)
	api.register_prop("test_second_building", {"builder": func() -> Mesh: return plugin_mesh4, "category": "building", "weight": 0.0, "scale": Vector2(1, 1), "shadow": false})
	ok(int(sg.catalog["test_second_building"].get("pbr_level", -1)) == 0, "set_pbr_level 的运行期默认值按插件隔离，不串到下一个插件")
	api.current_plugin_id = ""
	sg._ensure_meshes()
	var pm1 := (sg.catalog["test_pbr_building"]["_mesh"] as Mesh).surface_get_material(0) as BaseMaterial3D
	var pm2 := (sg.catalog["test_runtime_building"]["_mesh"] as Mesh).surface_get_material(0) as BaseMaterial3D
	var pm3 := (sg.catalog["test_explicit_building"]["_mesh"] as Mesh).surface_get_material(0) as BaseMaterial3D
	ok(pm1 != null and String((pm1.get_meta(SurfaceNormalManager.META_APPLIED, {}) as Dictionary).get("profile", "")) == "concrete_rough", "pbr_level=3 的建筑插件材质得到 concrete_rough")
	ok(pm2 != null and String((pm2.get_meta(SurfaceNormalManager.META_APPLIED, {}) as Dictionary).get("profile", "")) == "concrete", "pbr_level=1 的建筑插件材质得到 concrete")
	ok(pm3 != null and String((pm3.get_meta(SurfaceNormalManager.META_APPLIED, {}) as Dictionary).get("profile", "")) == "concrete_rough", "显式 pbr_level=2 按 concrete_rough 应用")
	api.release_owned("test_building_plugin")
	ok(not sg.catalog.has("test_pbr_building") and not sg.catalog.has("test_runtime_building") and not sg.catalog.has("test_explicit_building"), "禁用插件回收注册景物与法线归属")
	api.release_owned("test_second_plugin")
	sg.queue_free()

	# 轨道：道砟使用独立纹理和分段散布半径，轨枕=concrete，钢轨不套用。
	var track := TrackPath.new()
	track.generate(20261215)
	var ds_radius := track.length / track.ballast_radius.size()
	track.ballast_radius[0] = 5.0
	track.ballast_radius[1] = 1.0
	track.ballast_radius[-1] = 2.0
	ok(is_equal_approx(track.ballast_radius_at(ds_radius*0.5), 5.0) and is_equal_approx(track.ballast_radius_at(ds_radius*1.5), 1.0), "分段半径独立")
	ok(is_equal_approx(track.ballast_radius_at(ds_radius), 3.0), "相邻段半径平滑过渡")
	ok(is_equal_approx(track.ballast_radius_at(0), 3.5) and is_equal_approx(track.ballast_radius_at(track.length), 3.5), "闭环半径连续")
	var tb := TrackBuilder.build(track)
	var mats: Dictionary = tb["materials"]
	var ballast_mat := mats["ballast"] as StandardMaterial3D
	var sleeper_mat := mats["sleeper"] as StandardMaterial3D
	var rail_mat := mats["rail"] as StandardMaterial3D
	ok(ballast_mat.normal_enabled and ballast_mat.normal_texture != null and ballast_mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, "道砟使用匹配石粒的法线及坡脚裁切")
	ok(sleeper_mat.detail_enabled and String((sleeper_mat.get_meta(SurfaceNormalManager.META_APPLIED, {}) as Dictionary).get("profile", "")) == "concrete", "混凝土轨枕得到 concrete 细法线")
	ok(not rail_mat.detail_enabled and not rail_mat.has_meta(SurfaceNormalManager.META_APPLIED), "钢轨等未归类金属不套用路基凹凸")
	(tb["root"] as Node).free()
	SurfaceNormalManager.load_config()
	print("  INFO | 纹理缓存 %d 项（含默认贴图与测试强度变体）" % SurfaceNormalManager._texture_cache.size())


func _normal_test_mesh(mat: Material = null) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	st.add_vertex(Vector3(-1, 0, 0))
	st.add_vertex(Vector3(0, 0, 1))
	st.add_vertex(Vector3(-1, 0, 1))
	var mesh := st.commit() as ArrayMesh
	if mat != null:
		mesh.surface_set_material(0, mat)
	return mesh


func _test_season_weather() -> void:
	print("\n[weather] 季节温度 / 云量 / 积水 / 连续积雪厚度 / 雨雾共存")
	var m := WeatherModel.new(31, 12.0)
	m.auto_weather = false
	m.snap_to(WeatherModel.Type.PARTLY_CLOUDY)
	m.set_season(WeatherModel.Season.SPRING)
	var t_spring := m.effective_temp()
	m.set_season(WeatherModel.Season.SUMMER)
	var t_summer := m.effective_temp()
	m.set_season(WeatherModel.Season.AUTUMN)
	var t_autumn := m.effective_temp()
	m.set_season(WeatherModel.Season.WINTER)
	var t_winter := m.effective_temp()
	ok(t_summer > t_spring and t_spring > t_autumn and t_winter < 0.0, "四季自动温度：春 %.1f / 夏 %.1f / 秋 %.1f / 冬 %.1f°C，冬季 <0" % [t_spring, t_summer, t_autumn, t_winter])
	ok(approx(t_winter, -3.0, 0.001), "冬季自动温度压到 %.1f°C（< 0°C）" % t_winter)
	m.snap_to(WeatherModel.Type.RAIN)
	ok(m.effective_temp() < 0.0, "冬季雨天自动温度仍 <0°C (%.1f°C)" % m.effective_temp())
	m.set_manual("temp", 23.5)
	m.update(0.1)
	ok(m.is_manual("temp") and m.manual_active().has("温") and approx(float(m.snapshot()["temp"]), 23.5, 0.001), "手动温度覆盖写入快照 temp=%.1f°C" % float(m.snapshot()["temp"]))
	m.clear_manual_key("temp")
	ok(not m.is_manual("temp") and m.effective_temp() < 0.0, "清除手动温度后恢复季节自动温度")
	# 云量
	m.snap_to(WeatherModel.Type.PARTLY_CLOUDY)
	var cloud_auto := float(m.snapshot()["cloud"])
	m.set_manual("cloud", 0.22)
	m.update(0.1)
	ok(approx(float(m.snapshot()["cloud"]), 0.22, 0.001) and m.is_manual("cloud"), "手动云量生效 cloud=%.2f" % float(m.snapshot()["cloud"]))
	m.clear_manual_key("cloud")
	m.update(0.1)
	ok(approx(float(m.snapshot()["cloud"]), cloud_auto, 0.001), "清除手动云量后恢复天气预设 %.2f" % float(m.snapshot()["cloud"]))
	# 地面积水手动
	m.set_manual("standing_water", 0.37)
	m.update(0.1)
	ok(m.is_manual("standing_water") and approx(m.standing_water, 0.37, 0.001) and approx(float(m.snapshot()["standing_water"]), 0.37, 0.001), "手动地面积水生效 standing=%.2f" % m.standing_water)
	m.clear_manual_key("standing_water")
	# 温度 <0：持续降雨也不形成液态积水，而是结霜
	var cold := WeatherModel.new(32, 12.0)
	cold.auto_weather = false
	cold.snap_to(WeatherModel.Type.PARTLY_CLOUDY)
	cold.set_manual("temp", -3.0)
	cold.set_manual("rain", 0.9)
	cold.standing_water = 0.0
	cold.frost = 0.0
	var peak_water := 0.0
	for i in 80:
		cold.update(0.1)
		peak_water = maxf(peak_water, cold.standing_water)
	ok(peak_water == 0.0 and cold.frost > 0.10, "温度 -3°C 下降雨不积水（peak=%.2f）而结霜 frost=%.2f" % [peak_water, cold.frost])
	# 连续积雪厚度 5–26cm
	m.set_snow_thickness_m(0.050)
	ok(m.snow_thickness_level == 0 and m.snow_thickness_name() == "小" and approx(m.snow_thickness_m(), 0.05, 0.0001), "积雪拖动条 5cm → 小档")
	m.set_snow_thickness_m(0.187)
	ok(m.snow_thickness_level == 1 and m.snow_thickness_name() == "中" and approx(float(m.snapshot()["snow_thickness_m"]), 0.187, 0.0001), "积雪厚度连续值 18.7cm 写入快照（中档）")
	m.set_snow_thickness_m(0.260)
	ok(m.snow_thickness_level == 2 and m.snow_thickness_name() == "大" and approx(m.snow_thickness_m(), 0.26, 0.0001), "积雪拖动条 26cm → 大档")
	m.set_snow_thickness_m(0.01)
	ok(approx(m.snow_thickness_m(), WeatherModel.SNOW_THICKNESS_MIN_M, 0.0001), "积雪厚度下限夹到 5cm")
	m.set_snow_thickness_m(0.9)
	ok(approx(m.snow_thickness_m(), WeatherModel.SNOW_THICKNESS_MAX_M, 0.0001), "积雪厚度上限夹到 26cm")
	# 着色器规则检查：常绿排除、秋 40% 脱落、冬全落
	var leaf_sh := load("res://addons/cosmo_tree_gen/shaders/leaves.gdshader") as Shader
	var leaf_code := leaf_sh.code if leaf_sh != null else ""
	ok(leaf_sh != null and leaf_code.contains("uniform bool deciduous") and leaf_code.contains("if (deciduous)") and leaf_code.contains("card_rand < season_winter") and leaf_code.contains("drop_k = season_autumn * 0.40") and leaf_code.contains("autumn_color"), "leaves.gdshader：常绿树跳过季节分支，落叶树冬全落/秋四成脱落并枯黄")
	var litter_sh := load("res://src/weather/leaf_litter.gdshader") as Shader
	var litter_code := litter_sh.code if litter_sh != null else ""
	ok(litter_sh != null and litter_code.contains("INSTANCE_CUSTOM") and litter_code.contains("leaf_atlas") and litter_code.contains("leaf_form") and litter_code.contains("wind_direction") and litter_code.contains("float arc = sin(cyc") and litter_code.contains("partial_wind"), "leaf_litter.gdshader：叶型图集按树种绑定 + 逐实例随机与风级飘移")
	# PropMeshFactory 季节材质登记
	var ssm := ShaderMaterial.new()
	ssm.shader = leaf_sh
	PropMeshFactory.register_season_material(ssm)
	PropMeshFactory.set_season(WeatherModel.Season.AUTUMN)
	ok(approx(float(ssm.get_shader_parameter("season_autumn")), 1.0, 0.001) and approx(float(ssm.get_shader_parameter("season_winter")), 0.0, 0.001), "PropMeshFactory 秋季参数：autumn=1 winter=0")
	PropMeshFactory.set_season(WeatherModel.Season.WINTER)
	ok(approx(float(ssm.get_shader_parameter("season_autumn")), 0.0, 0.001) and approx(float(ssm.get_shader_parameter("season_winter")), 1.0, 0.001), "PropMeshFactory 冬季参数：autumn=0 winter=1")
	PropMeshFactory.unregister_season_material(ssm)
	PropMeshFactory.set_season(WeatherModel.Season.SUMMER)

	# 秋季草地也要枯黄：GrassField 接入季节色（草叶尖/枯黄比例/草穗），夏恢复青绿
	var gf := GrassField.new()
	gf.open_grass = OpenGrass3D.new()
	gf._capture_base_look()
	gf.set_season(WeatherModel.Season.AUTUMN)
	var autumn_tip := gf.open_grass.tip_color
	ok(gf.get_stats()["season"] == WeatherModel.Season.AUTUMN and gf.open_grass.dryness > 0.8 and autumn_tip.r > autumn_tip.b * 2.0 and autumn_tip.r > autumn_tip.g, "秋季草地转枯黄：dryness=%.2f tip=(%.2f, %.2f, %.2f)" % [gf.open_grass.dryness, autumn_tip.r, autumn_tip.g, autumn_tip.b])
	gf.set_season(WeatherModel.Season.SUMMER)
	var summer_tip := gf.open_grass.tip_color
	ok(gf.get_stats()["season"] == WeatherModel.Season.SUMMER and summer_tip.g > summer_tip.r and gf.open_grass.dryness < 0.5, "夏季草地恢复青绿：dryness=%.2f tip=(%.2f, %.2f, %.2f)" % [gf.open_grass.dryness, summer_tip.r, summer_tip.g, summer_tip.b])
	gf.free()

class _FakePbrPlugin:
	var pbr_level = 2


class _FakeTrain extends Node3D:
	var model_root: Node3D
	var trailing_nodes: Array = []

func _test_weather_controls() -> void:
	print("\n[weather] 风/霜/雨/雪手动调节、结霜累积消退与随机雾事件")
	var m := WeatherModel.new(3, 12.0)
	m.auto_weather = false
	m.snap_to(WeatherModel.Type.CLEAR)
	m.update(0.1)
	# 风
	m.set_manual("wind", 0.82)
	m.update(0.1)
	ok(approx(float(m.snapshot()["wind"]), 0.82, 0.0001) and m.manual_active().has("风"), "手动风速立即覆盖预设 wind=%.2f" % float(m.snapshot()["wind"]))
	# 雨（晴天手动开雨也应起作用）
	m.set_manual("rain", 0.7)
	for i in 40:
		m.update(0.1)
	ok(approx(float(m.snapshot()["rain"]), 0.7, 0.0001) and m.wetness > 0.01, "晴天手动降雨生效并开始湿轨 rain=%.2f wetness=%.2f" % [float(m.snapshot()["rain"]), m.wetness])
	# 雪（仅冬季）
	m.set_season(WeatherModel.Season.WINTER)
	m.set_manual("snow", 0.9)
	for i in 60:
		m.update(0.1)
	ok(approx(float(m.snapshot()["snow"]), 0.9, 0.0001) and m.snow_cover > 0.01, "冬季手动降雪生效并开始积雪 snow=%.2f snow_cover=%.2f" % [float(m.snapshot()["snow"]), m.snow_cover])
	# 雾雪共存（冬季）：雾预设自带降雪，手动雾+雪也可叠加；非冬季一律禁雪
	var fw := WeatherModel.new(33, 12.0)
	fw.auto_weather = false
	fw.set_season(WeatherModel.Season.WINTER)
	fw.snap_to(WeatherModel.Type.FOG)
	fw.update(0.1)
	ok(float(fw.snapshot()["snow"]) > 0.5 and fw.snow_cover > 0.8 and float(fw.snapshot()["fog"]) > 0.02, "冬季雾天可降雪积雪 snow=%.2f cover=%.2f fog=%.3f" % [float(fw.snapshot()["snow"]), fw.snow_cover, float(fw.snapshot()["fog"])])
	var fs := WeatherModel.new(34, 12.0)
	fs.auto_weather = false
	fs.set_season(WeatherModel.Season.WINTER)
	fs.snap_to(WeatherModel.Type.CLEAR)
	fs.set_manual("fog", 0.85)
	fs.set_manual("snow", 0.8)
	fs.update(0.1)
	ok(float(fs.snapshot()["snow"]) > 0.79 and float(fs.snapshot()["fog"]) > 0.03, "冬季手动雾 0.85 + 雪 0.80 可叠加 snow=%.2f fog=%.3f" % [float(fs.snapshot()["snow"]), float(fs.snapshot()["fog"])])
	var ns := WeatherModel.new(35, 12.0)
	ns.auto_weather = false
	ns.set_season(WeatherModel.Season.SUMMER)
	ns.snap_to(WeatherModel.Type.FOG)
	ns.set_manual("snow", 0.9)
	for _i in 20:
		ns.update(0.1)
	ok(float(ns.snapshot()["snow"]) == 0.0 and ns.snow_cover == 0.0, "非冬季（夏季）雾天与手动雪均不降雪不积雪 snow=%.2f cover=%.2f" % [float(ns.snapshot()["snow"]), ns.snow_cover])
	ok(RainImpacts.liquid_amount(0.9, 0.9) > 0.85, "雨雪叠加：liquid_amount(0.9, 0.9)=%.2f 不被雪归零" % RainImpacts.liquid_amount(0.9, 0.9))
	# 云量耦合：下雨/下雪时等量拉动云量；雨雪减弱后自动云量回落，手动云量也不能低于雨雪
	var cl := WeatherModel.new(36, 12.0)
	cl.auto_weather = false
	cl.set_season(WeatherModel.Season.WINTER)
	cl.snap_to(WeatherModel.Type.CLEAR)
	cl.set_manual("rain", 0.65)
	cl.update(0.1)
	ok(float(cl.snapshot()["cloud"]) >= 0.649, "手动雨 0.65 等量拉起云量 cloud=%.2f" % float(cl.snapshot()["cloud"]))
	cl.set_manual("snow", 0.85)
	cl.update(0.1)
	ok(float(cl.snapshot()["cloud"]) >= 0.849, "手动雪 0.85 等量拉起云量 cloud=%.2f" % float(cl.snapshot()["cloud"]))
	cl.set_manual("cloud", 0.10)
	cl.update(0.1)
	ok(float(cl.snapshot()["cloud"]) <= 0.11 and cl.is_manual("cloud"), "手动云量可单独调低 cloud=%.2f" % float(cl.snapshot()["cloud"]))
	cl.set_manual("rain", 0.70)
	cl.update(0.1)
	ok(float(cl.snapshot()["cloud"]) >= 0.699, "已有手动云量在重新拉动雨时被等量抬升 cloud=%.2f" % float(cl.snapshot()["cloud"]))
	var cl2 := WeatherModel.new(37, 12.0)
	cl2.auto_weather = false
	cl2.set_season(WeatherModel.Season.WINTER)
	cl2.snap_to(WeatherModel.Type.CLEAR)
	cl2.set_manual("snow", 0.70)
	cl2.update(0.1)
	var cloud_hi := float(cl2.snapshot()["cloud"])
	cl2.set_manual("snow", 0.0)
	for _i in 60:
		cl2.update(0.1)
	ok(cloud_hi >= 0.69 and float(cl2.snapshot()["cloud"]) < 0.2, "自动云量随雪量回落 %.2f→%.2f" % [cloud_hi, float(cl2.snapshot()["cloud"])])
	# 雨强拉满 = 真实雷暴雨：雷电计数增长、闪电影像产生、天气名显示雷暴雨
	var th := WeatherModel.new(38, 12.0)
	th.auto_weather = false
	th.snap_to(WeatherModel.Type.CLEAR)
	th.set_manual("rain", 1.0)
	th.lightning_timer = 0.2
	for _i in 30:
		th.update(0.1)
	ok(th.lightning_count > 0 and String(th.snapshot()["name"]) == "雷暴雨", "雨强 100%% 触发真实雷暴雨 lightning=%d name=%s" % [th.lightning_count, String(th.snapshot()["name"])])
	ok(th.lightning_timer > 0.0, "雷暴雨雷电定时器持续推进")
	# 恢复自动
	m.clear_manual()
	m.update(0.1)
	ok(m.manual_active().is_empty() and approx(float(m.snapshot()["wind"]), 0.15, 0.01) and float(m.snapshot()["rain"]) < 0.01, "clear_manual 后恢复预设 wind=%.2f rain=%.2f" % [float(m.snapshot()["wind"]), float(m.snapshot()["rain"])])
	# 霜：手动覆盖 + 回落
	m.snap_to(WeatherModel.Type.CLEAR)
	m.set_manual("frost", 1.0)
	for i in 20:
		m.update(0.1)
	ok(m.frost > 0.5, "手动霜覆盖上升 frost=%.2f" % m.frost)
	m.set_manual("frost", 0.0)
	for i in 40:
		m.update(0.1)
	ok(m.frost < 0.05, "手动霜回落到 0 frost=%.2f" % m.frost)
	# 自动结霜：寒冷有雾 30s 累积，转降雨/暖湿后退霜
	var f := WeatherModel.new(5, 2.0)
	f.auto_weather = false
	f.snap_to(WeatherModel.Type.FOG)
	f.set_manual("temp", -2.0)
	f.frost = 0.0
	for i in 300:
		f.update(0.1)
	ok(f.frost > 0.05, "寒冷有雾自动结霜 frost=%.2f" % f.frost)
	f.clear_manual_key("temp")
	f.force(WeatherModel.Type.RAIN, true)
	for i in 400:
		f.update(0.1)
	ok(f.frost < 0.02, "降雨后霜消退 frost=%.2f" % f.frost)
	# 霜降低钢轨黏着
	var dry := TrainSim.new()
	dry.throttle = 1.0
	for i in 400:
		dry.update(0.05)
	dry.set_state(0.0, 0.0)
	dry.update(0.05)
	var frosted := TrainSim.new()
	frosted.throttle = 1.0
	frosted.frost = 1.0
	for i in 400:
		frosted.update(0.05)
	frosted.set_state(0.0, 0.0)
	frosted.update(0.05)
	ok(frosted.last_te < dry.last_te and frosted.last_mu < dry.last_mu, "霜使黏着下降: 干 μ=%.2f → 霜 μ=%.2f" % [dry.last_mu, frosted.last_mu])
	# 随机雾事件：同种子可复现、提高雾密度、结束后衰减
	var fa := WeatherModel.new(99, 12.0)
	var fb := WeatherModel.new(99, 12.0)
	for fm in [fa, fb]:
		fm.auto_weather = true
		fm.hold_timer = 999.0
		fm.fog_event_timer = 1.0
		fm.fog_events_enabled = true
		fm.fog_burst = 0.0
		fm.fog_event_count = 0
	for i in 15:
		fa.update(0.1)
		fb.update(0.1)
	ok(fa.fog_event_count == 1 and fb.fog_event_count == 1 and approx(fa.fog_burst, fb.fog_burst, 0.0001), "随机雾事件触发且同种子可复现 burst=%.3f" % fa.fog_burst)
	var clear_fog := float(fa.profile(WeatherModel.Type.PARTLY_CLOUDY)["fog"])
	ok(float(fa.snapshot()["fog"]) > clear_fog + 0.005, "雾事件提高雾密度 fog=%.4f → %.4f" % [clear_fog, float(fa.snapshot()["fog"])])
	var burst_before := fa.fog_burst
	for i in 300:
		fa.update(0.1)
	ok(fa.fog_burst < burst_before - 0.5, "雾事件约 28s 内自然消散 burst=%.3f" % fa.fog_burst)
	ok(fa.wind_vector().length() > 0.99 and fa.manual_value("wind") < 0.0, "风向向量归一且默认跟随自动")

	# 雾天：深度雾（近景无雾、远处按曲线渐隐）+ 原生体积雾（低全域底雾 + FogVolume 雾团）
	var wf := WeatherSystem.new()
	get_root().add_child(wf)
	wf.setup(WeatherModel.new(7, 12.0))
	wf.model.auto_weather = false
	wf.model.snap_to(WeatherModel.Type.FOG)
	wf.model.set_time(8.2)
	wf._apply()
	var fe := wf.env
	ok(fe.fog_mode == Environment.FOG_MODE_DEPTH and fe.fog_depth_begin >= 20.0 and fe.fog_depth_end > fe.fog_depth_begin + 80.0, "雾天深度雾为 FOG_MODE_DEPTH：begin=%.0fm end=%.0fm（近景无雾、远处渐隐）" % [fe.fog_depth_begin, fe.fog_depth_end])
	ok(fe.fog_density > 0.9 and fe.fog_depth_curve > 1.2, "雾天深度雾远端不透明度足够 density=%.2f curve=%.2f" % [fe.fog_density, fe.fog_depth_curve])
	ok(fe.volumetric_fog_enabled and fe.volumetric_fog_density < 0.001 and wf.mist.visible and wf.mist.size.x >= 400.0, "雾天原生体积雾启用：极低全域底雾（<0.001，避免远背景压暗、雾中树反白） %.4f + FogVolume 采样范围 %.0fm" % [fe.volumetric_fog_density, wf.mist.size.x])
	var mstrength: Variant = wf.mist_mat.get_shader_parameter("strength")
	ok(mstrength != null and float(mstrength) > 0.008 and float(mstrength) < 0.03, "FogVolume 雾团为近地补充层、密度不过曝 strength=%.3f" % float(mstrength if mstrength != null else 0.0))
	var msh := load("res://src/weather/mist.gdshader") as Shader
	ok(msh != null and msh.code.contains("cam_pos") and msh.code.contains("near_fade") and msh.code.contains("noise3"), "mist.gdshader 使用 3D 噪声雾团并按相机距离近景清零")
	var fsoft := load("res://src/weather/fog_soften.gdshader") as Shader
	ok(fsoft != null and fsoft.code.contains("max_radius_px") and fsoft.code.contains("view_dist") and fsoft.code.contains("near_guard_m") and fsoft.code.contains("INV_PROJECTION_MATRIX") and not fsoft.code.contains("uniform mat4 inv_projection"), "fog_soften.gdshader 用内建 INV_PROJECTION_MATRIX 还原视距（自定义 mat4 传参会变成恒近距、整 pass 失效），并可剔除更近的前景采样")
	ok(wf.fog_soft_quad != null and wf.fog_soft_quad.visible and wf.fog_soft_mat != null and float(wf.fog_soft_mat.get_shader_parameter("max_radius_px")) > 10.0, "雾天启用轮廓柔化 pass（最大模糊半径 %.0fpx）" % float(wf.fog_soft_mat.get_shader_parameter("max_radius_px")))
	wf.model.snap_to(WeatherModel.Type.CLEAR)
	wf.model.set_time(12.5)
	wf._apply()
	ok(wf.env.fog_mode == Environment.FOG_MODE_DEPTH and wf.env.fog_depth_begin <= 0.01 and wf.env.fog_density < 0.15 and not wf.mist.visible, "晴天深度雾退化为从镜头起算的等效衰减、不启用地面雾团")
	ok(not wf.fog_soft_quad.visible, "晴天关闭轮廓柔化 pass（不影响非雾天清晰度）")
	wf.model.snap_to(WeatherModel.Type.RAIN)
	wf._apply()
	ok(not wf.mist.visible and wf.env.fog_depth_begin <= 0.01, "雨天保持全天候距离雾，不生成地面雾团")
	# 雨雾共存：拉高雨量不会把已有的雾清零（用户确认的耦合例外）。
	wf.model.set_manual("fog", 0.85)
	wf.model.set_manual("rain", 0.90)
	wf.model.update(0.1)
	wf._apply()
	ok(wf.mist.visible and wf.mist_factor > 0.5 and wf.env.fog_depth_begin > 10.0 and float(wf.model.snapshot()["rain"]) > 0.89, "手动雨 0.90 + 雾 0.85 可共存：mist=%.2f begin=%.0fm rain=%.2f" % [wf.mist_factor, wf.env.fog_depth_begin, float(wf.model.snapshot()["rain"])])
	# 手动把云/雨/雾清零后，太阳不再被雨天预设的 sun=0.26 压在低值
	wf.model.snap_to(WeatherModel.Type.RAIN)
	wf.model.set_time(12.0)
	wf.model.set_manual("cloud", 0.0)
	wf.model.set_manual("rain", 0.0)
	wf.model.set_manual("fog", 0.0)
	wf.model.update(0.1)
	wf._apply()
	ok(wf.sun.light_energy > 3.0, "手动云/雨/雾清零后阳光恢复（不再锁在雨天预设）energy=%.2f" % wf.sun.light_energy)
	wf.model.clear_manual()
	wf.free()

func _test_phenology() -> void:
	print("\n[phenology] 纬度 + 月份 -> 连续物候权重（草地与树不再按季节二值跳变）")
	var Phen = load("res://src/weather/phenology.gd")
	var wm := WeatherModel.new()                 # 华中 30.6N
	wm.set_month(7)
	var jul := wm.phenology().x
	wm.set_month(8)
	var aug := wm.phenology().x
	wm.set_month(9)
	var sep := wm.phenology().x
	wm.set_month(10)
	var oct := wm.phenology().x
	ok(jul < 0.03, "7 月基本全绿（秋权重 %.2f）" % jul)
	ok(aug > 0.08 and aug < 0.30, "8 月刚开始见黄（秋权重 %.2f）" % aug)
	ok(sep > aug + 0.2 and sep < 0.85, "9 月黄绿夹杂，不是瞬间全黄（秋权重 %.2f）" % sep)
	ok(oct > 0.99, "10 月才基本全黄（秋权重 %.2f）" % oct)
	var north = load("res://src/weather/route_calendar.gd").new("central_china", 45.0, 126.0)
	var south = load("res://src/weather/route_calendar.gd").new("central_china", 23.0, 113.0)
	var aug_north := float(Phen.weights(8.0, north).x)
	var aug_south := float(Phen.weights(8.0, south).x)
	ok(aug_north > aug and aug_south < aug, "同一个月纬度越高黄得越早（45N %.2f / 30.6N %.2f / 23N %.2f）" % [aug_north, aug, aug_south])
	ok(float(Phen.weights(1.0, wm.calendar).y) > 0.99 and float(Phen.weights(7.0, wm.calendar).y) < 0.01, "冬季权重只在冬半年升起")
	# 树叶/落叶层材质拿到的是小数权重，不是 0/1
	var sm := ShaderMaterial.new()
	sm.shader = load("res://addons/cosmo_tree_gen/shaders/leaves.gdshader")
	PropMeshFactory.register_season_material(sm)
	PropMeshFactory.set_phenology(aug, 0.0)
	ok(approx(float(sm.get_shader_parameter("season_autumn")), aug, 0.001), "树叶材质收到 8 月的小数权重（%.2f）" % aug)
	PropMeshFactory.unregister_season_material(sm)
	PropMeshFactory.set_season(WeatherModel.Season.SUMMER)
	# 草地：8 月枯黄比例落在夏季与秋季之间
	var gf := GrassField.new()
	gf.open_grass = OpenGrass3D.new()
	gf._capture_base_look()
	gf.set_phenology(1.0, 0.0)
	var autumn_dry: float = gf.open_grass.dryness
	gf.set_phenology(0.0, 0.0)
	var summer_dry: float = gf.open_grass.dryness
	gf.set_phenology(aug, 0.0)
	var aug_dry: float = gf.open_grass.dryness
	ok(aug_dry > summer_dry and aug_dry < autumn_dry, "8 月草地枯黄比例介于夏秋之间（%.2f < %.2f < %.2f）" % [summer_dry, aug_dry, autumn_dry])
	gf.free()

func _test_weather_impacts() -> void:
	print("\n[weather] 雨滴撞击：落地水花 / 涟漪 / 车顶溅水 / 檐口滴水 / 雪天抑制")
	var track := TrackPath.new()
	track.generate(20261215)
	var m := WeatherModel.new(2, 12.0)
	m.auto_weather = false
	m.snap_to(WeatherModel.Type.RAIN)
	var ri := RainImpacts.new()
	get_root().add_child(ri)
	ri.setup(m, track)
	# 轨道走廊高度栅格：轨顶/道砟高于平地
	var tp := track.point_at(300.0, 0.0, 0.0)
	var gy_track := ri.ground_y(tp.x, tp.z)
	ok(gy_track > 0.3, "轨道走廊落点取道砟/轨面高度 %.2f m（平地 0）" % gy_track)
	# 受雨面法线：道砟顶面随超高，边坡法线外倾（不再一律假设朝上）
	var fr300 := track.sample_transform(300.0)
	var right_p := fr300.origin + fr300.basis.x * 2.35
	var left_p := fr300.origin - fr300.basis.x * 2.35
	var n_right := ri.ground_normal(right_p.x, right_p.z)
	var n_left := ri.ground_normal(left_p.x, left_p.z)
	# 外倾角相对水平横轴，不相对带超高的轨道轴。再和渲染用道砟原网格对照。
	var lateral := fr300.basis.x.slide(Vector3.UP).normalized()
	ok(n_right.y < 0.99 and n_right.y > 0.8 and n_right.dot(lateral) > 0.12, "右侧道砟边坡法线向外倾 n=(%.2f,%.2f,%.2f)" % [n_right.x, n_right.y, n_right.z])
	ok(n_left.y < 0.998 and n_left.y > 0.8 and n_left.dot(lateral) < -0.12, "左侧道砟边坡法线向外倾 n=(%.2f,%.2f,%.2f)" % [n_left.x, n_left.y, n_left.z])
	var rock := TrackBuilder.Ballast.build(track,TrackBuilder.BALLAST_TOP,TrackBuilder.BALLAST_BASE).generate_triangle_mesh()
	for p: Vector3 in [left_p,right_p]:
		var hit := rock.intersect_ray(p+Vector3.UP,Vector3.DOWN)
		var impact := ri._surface_at(p.x,p.z)
		ok(impact.kind=="ballast_slope" and absf(impact.y-hit.position.y)<.0005 and impact.normal.dot(hit.normal)>.9999,"水花落点高度和方向与道砟坡面三角形一致")
	var top_p := fr300.origin + fr300.basis.x * 0.5
	var n_top := ri.ground_normal(top_p.x, top_p.z)
	ok(n_top.dot(fr300.basis.y) > 0.999, "道砟顶面法线跟随轨道超高/侧倾")
	var flat_p := Vector3(60.0, 0.0, 60.0)
	var n_flat := ri.ground_normal(flat_p.x, flat_p.z)
	ok(n_flat.distance_to(Vector3.UP) < 0.001, "平地法线朝上")
	# 边缘避让：轨顶/轨枕边/道砟坡边拒绝，轨枕与平台内部接受
	var rail_pt := track.point_at(300.3, 0.7175, 0.0)
	ok(not ri._ground_edge_safe(rail_pt.x, rail_pt.z, 0.10), "轨顶窄边拒绝水花/涟漪")
	var sleeper_mid := track.point_at(300.3, 0.0, 0.0)
	var surf_sl := ri._surface_at(sleeper_mid.x, sleeper_mid.z)
	ok(str(surf_sl.get("kind", "")) == "sleeper" and ri._ground_edge_safe(sleeper_mid.x, sleeper_mid.z, 0.09), "轨枕中部可生成（高度按实际轨枕顶 %.2f m）" % float(surf_sl.get("y", 0.0)))
	var sleeper_edge := track.point_at(300.43, 0.0, 0.0)
	ok(not ri._ground_edge_safe(sleeper_edge.x, sleeper_edge.z, 0.12), "轨枕边缘拒绝")
	var slope_edge_pt := track.point_at(300.0, 2.35, 0.0)
	ok(not ri._ground_edge_safe(slope_edge_pt.x, slope_edge_pt.z, 0.12), "道砟边坡拒绝")
	var bench_pt := track.point_at(300.0, 4.6, 0.0)
	var surf_bench := ri._surface_at(bench_pt.x, bench_pt.z)
	ok(str(surf_bench.get("kind", "")) == "ballast_bench" and ri._ground_edge_safe(bench_pt.x, bench_pt.z, 0.16), "道砟平台内部可生成，贴平台面（kind=%s）" % str(surf_bench.get("kind", "")))
	# 无雨：无水花、无涟漪
	for i in 60:
		ri.step(1.0 / 60.0, 0.0, 0.0, 0.0, Vector2(1, 0), null, Vector3.ZERO)
	ok(ri.active_splashes() == 0 and ri.active_rings() == 0 and ri.active_drips() == 0, "无雨时不产生任何水花/涟漪/滴水")
	# 降雨：产生水花与涟漪，且与雨强正相关
	for i in 30:
		ri.step(1.0 / 60.0, 0.35, 0.0, 0.3, Vector2(1, 0), null, Vector3.ZERO)
	var low_spawned := ri.spawned_splashes
	var low_expect := 0.5 * 0.35 * RainImpacts.GROUND_SPAWN_RATE
	ok(ri.spawned_rings == low_spawned and low_spawned > int(low_expect * 0.72) and low_spawned <= int(low_expect) + 1, "地面雨滴与涟漪成对生成，边缘过滤后 %d/%d" % [low_spawned, int(low_expect)])
	ok(ri.active_splashes() > 5 and ri.active_rings() > 5, "小雨即有落地水花与涟漪 splashes=%d rings=%d" % [ri.active_splashes(), ri.active_rings()])
	ri.spawned_splashes = 0
	for i in 30:
		ri.step(1.0 / 60.0, 0.95, 0.0, 0.3, Vector2(1, 0), null, Vector3.ZERO)
	ok(ri.spawned_splashes > low_spawned, "雨强越大水花越多 0.35→%d 个 / 0.95→%d 个" % [low_spawned, ri.spawned_splashes])
	ok(ri.roof_wetness() > 0.2, "降雨使车顶湿润 roof_wetness=%.2f" % ri.roof_wetness())
	# 车顶溅水 + 檐口滴水（用程序化假车体，避免加载 36MB GLB）
	var ft := _FakeTrain.new()
	get_root().add_child(ft)
	var mr := Node3D.new()
	ft.add_child(mr)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(3.0, 4.0, 20.0)
	mi.mesh = bm
	mi.position = Vector3(0.0, 2.0, 0.0)
	mr.add_child(mi)
	ft.model_root = mr
	var tr_node := Node3D.new()
	ft.add_child(tr_node)
	var mi2 := MeshInstance3D.new()
	var bm2 := BoxMesh.new()
	bm2.size = Vector3(3.0, 3.2, 24.0)
	mi2.mesh = bm2
	mi2.position = Vector3(0.0, 1.6, -26.0)
	tr_node.add_child(mi2)
	ft.trailing_nodes.append(tr_node)
	ri.attach_world(track, ft)
	ri.spawned_drips = 0
	ri.spawned_rings = 0
	for i in 120:
		ri.step(1.0 / 60.0, 0.9, 0.0, 0.25, Vector2(1, 0), null, Vector3.ZERO)
	ok(ri.spawned_drips > 0 and ri.active_drips() > 0, "车顶檐口开始滴水 spawned=%d active=%d" % [ri.spawned_drips, ri.active_drips()])
	ok(ri.spawned_rings > 0, "车顶溅水同时产生车顶涟漪 rings=%d" % ri.spawned_rings)
	# 雨停后：车顶仍湿、滴水继续，落地再溅起小水花
	var spawn_before := ri.spawned_splashes
	var drip_before := ri.spawned_drips
	for i in 120:
		ri.step(1.0 / 60.0, 0.0, 0.0, 0.0, Vector2(1, 0), null, Vector3.ZERO)
	ok(ri.roof_wetness() > 0.3 and ri.spawned_drips > drip_before, "雨停 2s 后车顶仍湿并继续滴水 wet=%.2f +%d 滴" % [ri.roof_wetness(), ri.spawned_drips - drip_before])
	ok(ri.active_splashes() < 40 and ri.active_splashes() < int(120.0 * 0.9 * 360.0 / 60.0), "雨停 2s 后地面落雨水花基本消失，仅剩少量滴水落地小水花 active=%d" % ri.active_splashes())
	# 大雪抑制液态水花
	ri.prime_precipitation(0.0)
	for i in 150:
		ri.step(1.0 / 60.0, 0.0, 0.0, 0.0, Vector2(1, 0), null, Vector3.ZERO)
	var s0 := ri.spawned_splashes
	for i in 120:
		ri.step(1.0 / 60.0, 0.9, 0.9, 0.2, Vector2(1, 0), null, Vector3.ZERO)
	ok(ri.spawned_splashes - s0 > 6, "雨 0.9 + 雪 0.9 可叠加：液态水花照常出现（2s 新增 %d 个）" % (ri.spawned_splashes - s0))
	# 涟漪平面/水花向上轴跟随受雨面法线，而不是固定水平面
	# （MultiMesh 实例缓冲在 headless 下不可回读，这里直接验证定向函数）
	var slope_pt := track.point_at(300.0, 2.35, 0.0)
	var slope_n := ri.ground_normal(slope_pt.x, slope_pt.z)
	var ring_b := ri._ring_basis(slope_n, 0.2)
	ok(ring_b.y.normalized().dot(slope_n) > 0.999, "涟漪平面法线对齐受雨面法线")
	var expect_up := (slope_n - Vector3(0.0, 0.0, 1.0) * slope_n.z).normalized()
	var splash_up := ri._splash_up(slope_n, Vector3.UP, Vector3(0.0, 0.0, 1.0))
	ok(splash_up.dot(expect_up) > 0.999 and absf(splash_up.z) < 0.001, "水花向上轴跟随受雨面法线（相机平面投影）")
	# 车顶：真实网格射线采样应返回倾斜顶面的法线，而不是固定朝上
	var tilt_root := Node3D.new()
	get_root().add_child(tilt_root)
	var tilt_mi := MeshInstance3D.new()
	var tilt_box := BoxMesh.new()
	tilt_box.size = Vector3(2.0, 0.2, 4.0)
	tilt_mi.mesh = tilt_box
	tilt_mi.rotation.z = deg_to_rad(20.0)
	tilt_root.add_child(tilt_mi)
	var tilt_surfs := ri._collect_roof_surfaces(tilt_root, tilt_root)
	var fake_v := {"aabb": AABB(Vector3(-1.5, -0.2, -2.5), Vector3(3.0, 1.2, 5.0)), "roof_surfaces": tilt_surfs}
	var roof_hit := ri._sample_vehicle_roof(fake_v, 0.0, 0.0)
	var expect_roof_n := Vector3(-sin(deg_to_rad(20.0)), cos(deg_to_rad(20.0)), 0.0)
	ok(not roof_hit.is_empty() and (roof_hit["normal"] as Vector3).dot(expect_roof_n) > 0.99, "车顶射线采样返回倾斜顶面的真实法线 %s" % str(roof_hit.get("normal", Vector3.ZERO)))
	if not roof_hit.is_empty():
		var rp: Vector3 = roof_hit["position"]
		var rn: Vector3 = roof_hit["normal"]
		ok(ri._roof_edge_safe(fake_v, 0.0, 0.0, 0.20, rp, rn), "车顶中心整圈支撑通过（允许 20° 倾斜平顶）")
		ok(not ri._roof_edge_safe(fake_v, 0.90, 0.0, 0.18, rp, rn), "车顶侧缘支撑拒绝（水花/涟漪不出檐）")
		ok(not ri._roof_edge_safe(fake_v, 0.0, 1.90, 0.18, rp, rn), "车顶端部边缘支撑拒绝")
	tilt_root.queue_free()
	ft.queue_free()
	ri.queue_free()

func _test_signals() -> void:
	print("\n[signal] 三显示自动闭塞 / 轨道电路 / 灯丝监督 / 冒进停车")
	var sig := BlockSignalling.new()
	sig.configure(1200.0, 6, 0.35)
	ok(approx(sig.block_length, 200.0, 0.001) and approx(sig.boundary_offset, 70.0, 0.001), "6 个闭塞分区、每区 200 m、边界偏移 70 m")
	ok(approx(sig.signal_boundary(0), 70.0, 0.001) and approx(sig.signal_boundary(5), 1070.0, 0.001), "通过信号机 T1..T6 位于各分区入口")
	ok(sig.block_index_at(0.0) == 5 and sig.block_index_at(69.9) == 5 and sig.block_index_at(70.0) == 0 and sig.block_index_at(269.9) == 0 and sig.block_index_at(270.0) == 1, "闭环分区归属与边界取整正确（0 m 落在 B6 内部）")
	ok(sig.next_signal_index(0.0) == 0 and approx(sig.distance_to_signal_ahead(0.0, 0), 70.0, 0.001), "0 m 处下一架为 T1，距离 70 m")
	ok(sig.next_signal_index(100.0) == 1 and sig.next_signal_index(1190.0) == 0 and approx(sig.distance_to_signal_ahead(1190.0, 0), 80.0, 0.001), "下一架信号按运行方向跨环线起点计算")

	sig.update_train_occupancy(100.0, 102.0)
	sig.recompute_aspects()
	ok(sig.train_occupied[5] != 0 and sig.train_occupied[0] != 0 and sig.train_occupied[1] == 0, "长 102 m 列车头在 B1、尾跨环线起点，同时占用 B6 与 B1")
	ok(sig.aspects[5] == BlockSignalling.Aspect.RED and sig.aspects[0] == BlockSignalling.Aspect.RED, "被占用分区入口 T6/T1 显示红灯")
	ok(sig.aspects[4] == BlockSignalling.Aspect.YELLOW, "占用分区前一架 T5 自动显示黄灯")
	ok(sig.aspects[3] == BlockSignalling.Aspect.GREEN and sig.aspects[1] == BlockSignalling.Aspect.GREEN and sig.aspects[2] == BlockSignalling.Aspect.GREEN, "其余前方分区有至少两个空闲分区，显示绿灯")

	sig.refresh(100.0, 0.0)
	ok(sig.aspects[0] == BlockSignalling.Aspect.RED and sig.aspects[5] == BlockSignalling.Aspect.YELLOW and sig.aspects[1] == BlockSignalling.Aspect.GREEN, "单分区占用：本区红、前一架黄、更前一架绿")
	sig.set_manual_occupied(2, true)
	sig.refresh(100.0, 0.0)
	ok(sig.aspects[2] == BlockSignalling.Aspect.RED and sig.aspects[1] == BlockSignalling.Aspect.YELLOW and sig.aspects[3] == BlockSignalling.Aspect.GREEN, "人工占用 B3 叠加列车占用，三显示逐级更新")
	ok(sig.occupied_reason(2) == "人工占用（试验）" and sig.occupied_reason(0) == "列车占用", "轨道电路占用原因区分列车/人工试验")
	sig.clear_manual_occupancy()
	ok(sig.manual_occupied[2] == 0 and sig.aspects[2] == BlockSignalling.Aspect.GREEN, "清除人工占用后恢复")

	# 灯丝监督（主副灯丝均断，相当于该灯位完全失效）
	sig.refresh(100.0, 0.0)
	sig.set_lamp_fault(1, BlockSignalling.LAMP_GREEN, true)
	ok(sig.command_aspects[1] == BlockSignalling.Aspect.GREEN and sig.aspects[1] == BlockSignalling.Aspect.RED, "绿灯灯丝失效：允许灯光自动降级为红灯")
	sig.set_lamp_fault(5, BlockSignalling.LAMP_YELLOW, true)
	ok(sig.command_aspects[5] == BlockSignalling.Aspect.YELLOW and sig.aspects[5] == BlockSignalling.Aspect.RED, "黄灯灯丝失效：允许灯光自动降级为红灯")
	sig.set_lamp_fault(0, BlockSignalling.LAMP_RED, true)
	ok(sig.command_aspects[0] == BlockSignalling.Aspect.RED and sig.aspects[0] == BlockSignalling.Aspect.DARK, "红灯灯丝失效：禁止信号开放并灭灯，按停车办理")
	sig.set_lamp_fault(2, BlockSignalling.LAMP_GREEN, true)
	sig.set_lamp_fault(2, BlockSignalling.LAMP_RED, true)
	ok(sig.command_aspects[2] == BlockSignalling.Aspect.GREEN and sig.aspects[2] == BlockSignalling.Aspect.DARK, "红灯监督失效时不得开放绿灯，改为灭灯")
	sig.clear_lamp_faults()
	ok(sig.aspects[0] == BlockSignalling.Aspect.RED and sig.aspects[5] == BlockSignalling.Aspect.YELLOW and sig.aspects[1] == BlockSignalling.Aspect.GREEN and sig.aspects[2] == BlockSignalling.Aspect.GREEN, "清除灯丝故障后恢复命令显示")

	# 三维信号系统、快捷试验、冒进监督与解锁
	var track := TrackPath.new()
	track.generate(20261215)
	var sys := SignalSystem.new()
	get_root().add_child(sys)
	sys.setup(track)
	ok(sys.signal_entries.size() == 6 and sys.signals_root != null and sys.signals_root.get_child_count() == 6, "主系统生成 6 架三维通过信号机")
	var lamp_geom_ok := true
	for ent in sys.signal_entries:
		var group: Node3D = ent["node"]
		if group.find_child("Backboard", true, false) == null or group.find_child("Lamp_0", true, false) == null or group.find_child("Lamp_1", true, false) == null or group.find_child("Lamp_2", true, false) == null:
			lamp_geom_ok = false
	ok(lamp_geom_ok, "每架信号机包含方形背板与红/黄/绿三灯位几何体")
	sys.reset_runtime(280.0, 0.0)
	var snap0 := sys.build_snapshot(280.0, 0.0)
	ok(int(snap0.get("signal_count", 0)) == 6 and (snap0["blocks"] as Array).size() == 6 and (snap0["signals"] as Array).size() == 6, "快照提供 6 个分区与 6 架信号机的完整状态")
	var next0: Dictionary = snap0.get("next", {})
	ok(String(next0.get("signal_id", "")) == "T2" and int(next0.get("aspect", -1)) == BlockSignalling.Aspect.GREEN, "280 m 处下一架为 T2 绿灯 (%s)" % String(next0.get("signal_id", "?")))
	sys.apply_quick_test("yellow", 280.0, 0.0)
	var next_y: Dictionary = sys.build_snapshot(280.0, 0.0).get("next", {})
	ok(int(next_y.get("aspect", -1)) == BlockSignalling.Aspect.YELLOW, "「前方黄灯试验」把下一架 T2 设为黄灯")
	sys.apply_quick_test("red", 280.0, 0.0)
	var next_r: Dictionary = sys.build_snapshot(280.0, 0.0).get("next", {})
	ok(int(next_r.get("aspect", -1)) == BlockSignalling.Aspect.RED, "「前方红灯试验」把下一架 T2 设为红灯")

	var red_boundary := sys.signalling.signal_boundary(1)
	var trip_ev := sys.on_train_step(red_boundary - 1.0, red_boundary + 1.0, 0.0, 35.0)
	ok(bool(trip_ev.get("type", "") == "spad") and sys.is_trip_active() and sys.trip_count == 1, "越过红灯触发一次冒进/自动停车监督（T2）")
	ok(String(sys.last_trip.get("signal_id", "")) == "T2" and String(sys.last_trip.get("aspect_name", "")) == "红灯", "冒进记录保存信号机号与越过瞬间显示")
	sys.on_train_step(red_boundary - 1.0, red_boundary + 1.0, 0.0, 35.0)
	ok(sys.trip_count == 1, "同一停车动作重复跨过不重复累计冒进次数")
	ok(not sys.acknowledge_trip(12.0) and sys.is_trip_active(), "未停稳（>0.5 km/h）不能确认解锁")
	ok(sys.acknowledge_trip(0.4) and not sys.is_trip_active(), "停稳至 0.5 km/h 以下可确认解锁")

	sys.apply_quick_test("clear", 280.0, 0.0)
	var green_boundary := sys.signalling.signal_boundary(1)
	var green_ev := sys.on_train_step(green_boundary - 1.0, green_boundary + 1.0, 0.0, 35.0)
	ok(green_ev.is_empty() and not sys.is_trip_active() and sys.trip_count == 1, "绿灯正常通过不触发冒进")

	sys.set_lamp_fault(2, BlockSignalling.LAMP_RED, true, 280.0, 0.0)
	sys.set_manual_occupied(0, true, 280.0, 0.0)
	sys.reset_runtime(280.0, 0.0)
	ok(not sys.is_trip_active() and sys.trip_count == 0 and sys.signalling.manual_occupied[0] == 0 and not sys.signalling.is_lamp_failed(2, BlockSignalling.LAMP_RED), "reset_runtime 清除人工占用、灯丝故障与冒进状态")
	sys.reset_for_track(track)
	ok(sys.signal_entries.size() == 6 and approx(sys.signalling.track_length, track.length, 0.01), "reset_for_track 按新线形重建 6 架信号机与闭塞分区")
	sys.queue_free()


