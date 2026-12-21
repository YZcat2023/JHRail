extends SceneTree
## 公路系统无头测试：godot_console.exe --headless --path . --script res://tests/road_tests.gd

var passed := 0
var failed := 0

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
	print("==== JHRail road system tests ====")
	_test_textures_and_materials()
	_test_concrete_textures_and_materials()
	var net := _test_network()
	_test_meshes(net)
	_test_joins(net)
	var surfaces := RoadMeshBuilder.build_meshes(net)
	net._field.ensure_baked()
	var bank: PackedVector3Array = surfaces.bank.get_faces()
	var buried := not bank.is_empty()
	for i in range(0, bank.size(), 12):
		for j in 9:
			var q := bank[i+8].lerp(bank[i+11], j / 8.0)
			buried = buried and q.y < net._field.mesh_height_at(q.x, q.z)
	ok(buried, "路基两侧、端头和路口边坡连续埋入地形：%d 段" % (bank.size()/12))
	var max_slopes := [0.0, 0.0]
	for e in net.edges:
		var kind := int(not e.get("underpasses", []).is_empty())
		for i in range(1, e.center.size()):
			var slope := absf(e.center[i].y - e.center[i-1].y) / maxf(0.001, e.cum[i] - e.cum[i-1])
			max_slopes[kind] = maxf(max_slopes[kind], slope)
	ok(max_slopes[0] <= RoadNetwork.MAX_GRADE + 0.00001 and max_slopes[1] <= RoadNetwork.RAMP_GRADE + 0.00001, "普通/下穿最大纵坡 %s" % [max_slopes])
	for key in ["asphalt", "gravel"]:
		var mesh: ArrayMesh = surfaces[key]
		var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var gap := INF
		var baked_gap := INF
		for v in vertices:
			gap = minf(gap, v.y - net._field.height_at(v.x, v.z))
			baked_gap = minf(baked_gap, v.y - net._field.mesh_height_at(v.x, v.z))
		ok(baked_gap > 0.0, "%s baked gap %.4f" % [key, baked_gap])
		ok(gap > 0.0, "%s 地形净空 %.4f m (%d 点)" % [key, gap, vertices.size()])
	_test_underpasses(net)
	_test_vehicle_library()
	_test_traffic(net)
	print("\n==== road tests: passed=%d failed=%d ====" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _test_joins(net: RoadNetwork) -> void:
	var separation := INF
	for spur in net.edges:
		if not spur.id.begins_with("field_spur_"):
			continue
		for trunk in net.edges:
			if not trunk.id.begins_with("arterial_"):
				continue
			for p in spur.center2d:
				var foot := Geometry2D.get_closest_point_to_segment(p, trunk.center2d[0], trunk.center2d[-1])
				separation = minf(separation, p.distance_to(foot) - spur.half_width - trunk.half_width - RoadMeshBuilder.SHOULDER_GRAVEL - RoadMeshBuilder.SHOULDER_ASPHALT)
		ok(RoadMeshBuilder._through_pair(net, spur.a).size() == 2, "%s 接入主路，不铺圆盘" % spur.id)
	ok(separation > 0.0 and separation < INF, "田间支路和下穿干道路肩最小间距 %.2f m" % separation)
	var continuous := true
	var clear := true
	var bends := 0
	var branches := 0
	for nid in net.nodes:
		var links: Array = net.nodes[nid]["edges"]
		if links.size() == 2:
			var a: Dictionary = net.edges[links[0]]
			var b: Dictionary = net.edges[links[1]]
			if a["width"] != b["width"] or a["surface"] != b["surface"]:
				continue
			bends += 1
			var r := RoadMeshBuilder._join_right(net, a, nid)
			var q := RoadMeshBuilder._join_right(net, b, nid)
			continuous = continuous and r.length() >= 0.999 and minf((r-q).length(), (r+q).length()) < 0.0001
			continuous = continuous and RoadMeshBuilder._trim(net, a, nid) == 0.0 and RoadMeshBuilder._trim(net, b, nid) == 0.0
		elif links.size() >= 3:
			branches += 1
			for idx in links:
				var e: Dictionary = net.edges[idx]
				var stop := RoadMeshBuilder._trim(net, e, nid)
				for adjacent in links:
					clear = clear and stop > float(net.edges[adjacent]["half_width"])
	ok(bends > 0 and continuous, "连续路段共用路面和路肩截面，白线无断口")
	ok(branches > 0 and clear, "岔路标线退到相邻道路半宽之外")

func _test_textures_and_materials() -> void:
	print("\n[road/textures] 程序化 PBR 贴图与材质")
	for mat in ["asphalt", "gravel"]:
		for suf in ["albedo", "normal", "orm", "height"]:
			var p := "res://assets/textures/road/%s_%s.png" % [mat, suf]
			ok(ResourceLoader.exists(p), "%s_%s.png 已生成并可加载" % [mat, suf])
		var norm_img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/road/%s_normal.png" % mat))
		var orm_img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/road/%s_orm.png" % mat))
		var alb_img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/road/%s_albedo.png" % mat))
		ok(norm_img != null and norm_img.get_width() == 1024 and norm_img.get_height() == 1024, "%s 法线图为 1024²" % mat)
		var blue_sum := 0.0
		var rough_sum := 0.0
		var lum_sum := 0.0
		var samples := 0
		for i in 64:
			var x := (i * 37) % 1024
			var y := (i * 83 + 11) % 1024
			var nc := norm_img.get_pixel(x, y)
			var oc := orm_img.get_pixel(x, y)
			var ac := alb_img.get_pixel(x, y)
			blue_sum += nc.b
			rough_sum += oc.g
			lum_sum += ac.get_luminance()
			samples += 1
		var blue_avg := blue_sum / float(samples)
		var rough_avg := rough_sum / float(samples)
		var lum_avg := lum_sum / float(samples)
		ok(blue_avg > 0.50 and blue_avg < 0.995, "%s 法线蓝通道有效 (%.3f)" % [mat, blue_avg])
		ok(rough_avg > 0.72 and rough_avg < 0.99, "%s ORM 粗糙度落在天然路面区间 (%.3f)" % [mat, rough_avg])
		ok(lum_avg > 0.04 and lum_avg < 0.62, "%s 反照率亮度写实偏低饱和 (%.3f)" % [mat, lum_avg])
		# 无缝检查：首尾像素行/列的差应接近普通邻域差，而不是明显断层。
		var seam := 0.0
		var inner := 0.0
		for k in 128:
			var a := alb_img.get_pixel(k * 8, 0)
			var b := alb_img.get_pixel(k * 8, 1023)
			var c := alb_img.get_pixel(k * 8, 511)
			var d := alb_img.get_pixel(k * 8, 512)
			seam += absf(a.get_luminance() - b.get_luminance())
			inner += absf(c.get_luminance() - d.get_luminance())
		ok(seam <= inner * 2.2 + 0.01, "%s 反照率上下边界无缝（接缝差 %.4f vs 内部 %.4f）" % [mat, seam / 128.0, inner / 128.0])
	var mats := RoadSurfaceFactory.create_materials()
	var asph: StandardMaterial3D = mats["asphalt"]
	var grav: StandardMaterial3D = mats["gravel"]
	ok(bool(mats["has_asphalt_textures"]) and bool(mats["has_gravel_textures"]), "沥青与碎石均装配 albedo / normal / ORM 三套 PBR 贴图")
	ok(asph.normal_enabled and asph.roughness_texture != null and asph.ao_texture != null and asph.ao_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_RED, "沥青材质启用 normal、粗糙度纹理与 AO 红通道")
	ok(grav.normal_enabled and grav.roughness_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_GREEN and grav.normal_scale > asph.normal_scale, "碎石材质启用绿色粗糙度通道且法线更强")
	var rough_dry_a := asph.roughness
	var rough_dry_g := grav.roughness
	RoadSurfaceFactory.apply_weather(mats, 1.0, 0.0)
	ok(asph.roughness < rough_dry_a and grav.roughness < rough_dry_g and asph.albedo_color.r < 0.9, "雨天材质响应：粗糙度下降并压暗反照率")
	RoadSurfaceFactory.apply_weather(mats, 0.0, 0.0)

func _test_concrete_textures_and_materials() -> void:
	print("\n[road/concrete] 参数化混凝土 PBR 贴图与框架桥材质")
	for suf in ["albedo", "normal", "orm", "height"]:
		var p := "res://assets/textures/concrete/concrete_%s.png" % suf
		ok(ResourceLoader.exists(p), "concrete_%s.png 已生成并可加载" % suf)
	var alb_img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/concrete/concrete_albedo.png"))
	var norm_img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/concrete/concrete_normal.png"))
	var orm_img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/concrete/concrete_orm.png"))
	var hgt_img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/concrete/concrete_height.png"))
	ok(alb_img != null and alb_img.get_width() == 1024 and alb_img.get_height() == 1024, "混凝土反照率 1024²")
	ok(hgt_img != null and hgt_img.get_width() == 1024 and hgt_img.get_height() == 1024, "混凝土高度图 1024²")
	var blue_sum := 0.0
	var rough_sum := 0.0
	var lum_sum := 0.0
	var sat_sum := 0.0
	var tallied := 0
	for i in 128:
		var x := (i * 37 + 5) % 1024
		var y := (i * 83 + 17) % 1024
		var nc := norm_img.get_pixel(x, y)
		var oc := orm_img.get_pixel(x, y)
		var ac := alb_img.get_pixel(x, y)
		blue_sum += nc.b
		rough_sum += oc.g
		var lum := ac.get_luminance()
		lum_sum += lum
		sat_sum += maxf(ac.r, maxf(ac.g, ac.b)) - minf(ac.r, minf(ac.g, ac.b))
		tallied += 1
	ok(blue_sum / float(tallied) > 0.50 and blue_sum / float(tallied) < 0.995, "混凝土法线蓝通道有效 (%.3f)" % (blue_sum / float(tallied)))
	ok(rough_sum / float(tallied) > 0.74 and rough_sum / float(tallied) < 0.99, "混凝土 ORM 粗糙度落在风化水泥区间 (%.3f)" % (rough_sum / float(tallied)))
	ok(lum_sum / float(tallied) > 0.25 and lum_sum / float(tallied) < 0.65, "混凝土反照率亮度写实 (%.3f)" % (lum_sum / float(tallied)))
	ok(sat_sum / float(tallied) < 0.10, "混凝土反照率低饱和 (%.3f)" % (sat_sum / float(tallied)))
	var seam := 0.0
	var inner := 0.0
	for k in 128:
		var a := alb_img.get_pixel(k * 8, 0)
		var b := alb_img.get_pixel(k * 8, 1023)
		var c := alb_img.get_pixel((k * 8 + 1) % 1024, 511)
		var d := alb_img.get_pixel((k * 8 + 1) % 1024, 512)
		seam += absf(a.get_luminance() - b.get_luminance())
		inner += absf(c.get_luminance() - d.get_luminance())
	ok(seam <= inner * 2.4 + 0.012, "混凝土反照率上下无缝（接缝差 %.4f vs 内部 %.4f）" % [seam / 128.0, inner / 128.0])
	# 模板缝 / 气孔 / 水渍等参数化细节：高度图应存在明显的局部起伏与孔隙凹坑。
	var hmin := 1.0
	var hmax := 0.0
	for i in 64:
		for j in 64:
			var hv := hgt_img.get_pixel(i * 16, j * 16).r
			hmin = minf(hmin, hv)
			hmax = maxf(hmax, hv)
	ok(hmax - hmin > 0.25, "高度图有孔隙/模板缝/裂缝造成的有效起伏 (range %.2f)" % (hmax - hmin))
	var mats := ConcreteSurfaceFactory.create_materials()
	var cm: StandardMaterial3D = mats["concrete"]
	var dm: StandardMaterial3D = mats["concrete_damp"]
	ok(bool(mats["has_textures"]) and cm.albedo_texture != null and cm.normal_texture != null and cm.roughness_texture != null and cm.ao_texture != null, "混凝土材质装配 albedo / normal / ORM(R+G) 三套 PBR 贴图")
	ok(cm.normal_enabled and cm.vertex_color_use_as_albedo and dm.roughness_texture != null and dm.normal_scale > cm.normal_scale, "桥体材质启用顶点色做旧、潮湿内壁变体与更强法线")
	var r_dry := cm.roughness
	var d_dry := dm.roughness
	ConcreteSurfaceFactory.apply_weather(mats, 1.0, 0.0)
	ok(cm.roughness < r_dry and dm.roughness < d_dry and cm.albedo_color.r < 0.95, "雨天混凝土响应：粗糙度下降并压暗反照率")
	ConcreteSurfaceFactory.apply_weather(mats, 0.0, 0.0)

func _test_network() -> RoadNetwork:
	print("\n[road/network] 路网、右侧通行、连通性与断头路")
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8815)
	var net := RoadNetwork.new()
	net.build_demo(track)
	var t0 := Time.get_ticks_msec()
	net.finalize(field)
	var build_ms := Time.get_ticks_msec() - t0
	var st := net.get_stats()
	ok(int(st["nodes"]) == 44 and int(st["edges"]) == 48 and int(st["lanes"]) == 96, "默认路网 = 44 节点 / 48 边 / 96 有向车道（含 4 条正交穿心干道）")
	ok(int(st["dead_ends"]) == 12, "路网含 12 个断头路终点")
	ok(float(st["asphalt_m"]) > 3500.0 and float(st["gravel_m"]) > 500.0, "沥青 %.0f m、碎石 %.0f m" % [float(st["asphalt_m"]), float(st["gravel_m"])])
	ok(float(st["total_m"]) > 5000.0, "路网总长 %.0f m" % float(st["total_m"]))
	var rep := net.connectivity_report()
	ok(bool(rep["connected"]) and int(rep["visited"]) == 44, "全部 44 个节点无向连通")
	ok(bool(rep["lanes_connected"]) and int(rep["directed_lanes_reachable"]) == 96, "从任意车道可沿有向车道到达全部 96 条车道（覆盖所有公路与方向）")
	# 右侧通行：每条有向车道的取样点都应位于其行进方向右侧半幅；按车道自身切线计算，
	# 并投影到最近的边中心线，避免弯道弧长差造成假误差。
	var rh_ok := true
	var offset_err := 0.0
	for li in net.lanes.size():
		var lane: Dictionary = net.lanes[li]
		var e: Dictionary = net.edges[int(lane["edge"])]
		var lane_len := float(lane["length"])
		for frac in [0.2, 0.5, 0.8]:
			var sm_l := net.sample_lane(li, lane_len * float(frac))
			var lp: Vector3 = sm_l["pos"] as Vector3
			var lt: Vector3 = sm_l["tangent"] as Vector3
			var best_d := 1e9
			var best_p := Vector3.ZERO
			var s_scan := 0.0
			while s_scan <= float(e["length"]):
				var cs := net.sample_edge_center(int(lane["edge"]), s_scan)
				var cp: Vector3 = cs["pos"] as Vector3
				var d := Vector2(lp.x - cp.x, lp.z - cp.z).length()
				if d < best_d:
					best_d = d
					best_p = cp
				s_scan += 1.25
			var lt_h := Vector3(lt.x, 0.0, lt.z).normalized()
			var right := Vector3(-lt_h.z, 0.0, lt_h.x)
			var off := (Vector3(lp.x - best_p.x, 0.0, lp.z - best_p.z)).dot(right)
			var want := float(lane["lane_width"]) * 0.5
			offset_err = maxf(offset_err, absf(off - want))
			if off <= 0.2 or absf(off - want) > 0.35:
				rh_ok = false
	ok(rh_ok, "全部车道都位于行进方向右侧半幅（最大偏移误差 %.2f m）" % offset_err)
	# 断头路：所有进入度 1 节点的车道都没有下一段。
	var terminal_ok := true
	var dead_incoming := 0
	for li in net.lanes.size():
		var to_id := String(net.lanes[li]["to_node"])
		if net.is_dead_end_node(to_id):
			dead_incoming += 1
			if net.choose_next_lane(li, _rng(7), 0.5) != -1:
				terminal_ok = false
	ok(terminal_ok and dead_incoming == 12, "12 个断头路均无后继车道，车辆到达只能终止")
	# 非断头路节点：除掉头外总有后继，且随机行走覆盖整个网络并能撞上断头路。
	var rng := RandomNumberGenerator.new(); rng.seed = 424242
	var visited := {}
	var hits_dead := 0
	var total_steps := 0
	for w in 600:
		var start := rng.randi() % net.lanes.size()
		var route := net.random_walk(start, rng, 48, 0.36)
		for li in route:
			visited[int(li)] = true
		total_steps += route.size()
		var last_id := String(net.lanes[int(route[route.size() - 1])]["to_node"])
		if net.is_dead_end_node(last_id):
			hits_dead += 1
	ok(visited.size() == net.lanes.size(), "600 次随机行走覆盖全部 %d/%d 条有向车道" % [visited.size(), net.lanes.size()])
	ok(hits_dead > 60 and total_steps > 600, "随机行走自然抵达断头路 %d 次（总步数 %d）" % [hits_dead, total_steps])
	# 草地/景物避让查询
	ok(net.grass_mask_at(0.0, 0.0) > 0.98, "远离公路的中心草地不被路网遮罩")
	ok(net.grass_mask_at(net.node_pos("outer_E").x, net.node_pos("outer_E").y) < 0.02, "公路节点处草地密度被压到 0")
	ok(net.blocks_scenery(net.node_pos("outer_N").x, net.node_pos("outer_N").y, 4.0), "景物布点查询在路面范围内返回阻挡")
	ok(not net.blocks_scenery(0.0, 0.0, 4.0), "远离公路处景物布点查询不阻挡")
	ok(build_ms < 2000, "路网与 512² 草地遮罩构建 %d ms（阈值 2000 ms）" % build_ms)
	root.set_meta("road_test_field", field)
	return net

func _rng(seed_value: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	return r

func _test_meshes(net: RoadNetwork) -> void:
	print("\n[road/mesh] 路面、路肩、标线、示廓桩与断头路挡板")
	var meshes := RoadMeshBuilder.build_meshes(net)
	var asph: ArrayMesh = meshes.get("asphalt")
	var grav: ArrayMesh = meshes.get("gravel")
	var mark: ArrayMesh = meshes.get("mark")
	ok(asph != null and asph.get_surface_count() == 1, "沥青路面网格生成成功")
	ok(grav != null and grav.get_surface_count() == 1, "碎石路与沥青路肩网格生成成功")
	ok(mark != null and mark.get_surface_count() == 1, "车道边线与中心虚线网格生成成功")
	var at := asph.get_faces() if asph != null else PackedVector3Array()
	var gt := grav.get_faces() if grav != null else PackedVector3Array()
	var mt := mark.get_faces() if mark != null else PackedVector3Array()
	ok(at.size() / 3 > 4000, "沥青路面三角形 %d" % (at.size() / 3))
	ok(gt.size() / 3 > 4000, "碎石/路肩三角形 %d" % (gt.size() / 3))
	ok(mt.size() / 3 > 1000, "车道标线三角形 %d" % (mt.size() / 3))
	var aa := asph.get_aabb() if asph != null else AABB()
	ok(aa.size.x > 700.0 and aa.size.z > 700.0, "路面网格覆盖 1 km 地形（AABB %.0f × %.0f m）" % [aa.size.x, aa.size.z])
	var posts := RoadMeshBuilder.build_roadside_posts(net)
	var post_total := 0
	for ch in posts.get_children():
		if ch is MultiMeshInstance3D:
			post_total += (ch as MultiMeshInstance3D).multimesh.instance_count
	ok(post_total > 500, "沿沥青公路两侧布置示廓/反光件 %d 个实例" % post_total)
	posts.free()
	var barrier := RoadMeshBuilder.build_dead_end_barrier(4.4)
	ok(barrier.get_child_count() >= 6, "断头路红白挡板由立柱、交错条板与反光灯构成")
	barrier.free()

func _test_underpasses(net: RoadNetwork) -> void:
	print("\n[road/underpass] 铁路—公路交叉自动识别、路堑剖面与下穿净空")
	var field: TerrainField = root.get_meta("road_test_field")
	var st := net.get_stats()
	ok(int(st["underpasses"]) == 4 and net.underpasses.size() == 4, "默认路网与环形铁路自动识别出 4 处交叉并全部生成下穿")
	ok(field.road_carves_count() == 4, "下穿路堑剖面已登记进地形高度场")
	var edges_with := {}
	var clearance_ok := true
	var carve_ok := true
	var ramp_ok := true
	var orthogonal_ok := true
	var worst_angle_err := 0.0
	var min_clear := 1e9
	for raw in net.underpasses:
		var c: Dictionary = raw
		var ei := int(c["edge"])
		edges_with[ei] = true
		var angle_err := absf(float(c["angle_deg"]) - 90.0)
		worst_angle_err = maxf(worst_angle_err, angle_err)
		if angle_err > 1.0 or float(c["sin_angle"]) < 0.9998:
			orthogonal_ok = false
		var p: Vector2 = c["point"]
		var d: Vector2 = c["dir"]
		var r: Vector2 = c["right"]
		var road_y: float = net.sample_edge_center(ei, c.s2d).pos.y
		var gap := RoadUnderpass.UNDERSIDE_Y - road_y
		min_clear = minf(min_clear, gap)
		if gap < RoadUnderpass.CLEARANCE - 0.04 or absf(road_y - RoadUnderpass.ROAD_SURFACE_BOTTOM_Y) > 0.06:
			clearance_ok = false
		var fh_center := field.height_at(p.x, p.y)
		if fh_center > RoadUnderpass.ROAD_SURFACE_BOTTOM_Y - 0.05 or fh_center < RoadUnderpass.ROAD_SURFACE_BOTTOM_Y - 0.16:
			carve_ok = false
		for u in [-6.0, -4.0, 4.0, 6.0]:
			var lat_y := field.height_at(p.x + r.x * float(u), p.y + r.y * float(u))
			if lat_y > RoadUnderpass.ROAD_SURFACE_BOTTOM_Y - 0.05:
				carve_ok = false
		var flat_s := float(c["flat_s"])
		if absf(field.corridor_height_at(p.x, p.y) - fh_center) < RoadUnderpass.CARVE_DEPTH - 0.08:
			ramp_ok = false
		for sgn in [1.0, -1.0]:
			var prev_y := road_y
			var ramp_len := net._ramp_run(net.edges[ei], c, sgn < 0)
			for frac in [0.15, 0.3, 0.5, 0.7, 0.85, 1.0]:
				var dist: float = flat_s + ramp_len * float(frac)
				var ex: float = p.x + d.x * sgn * dist
				var ez: float = p.y + d.y * sgn * dist
				var y: float = net.sample_edge_center(ei, c.s2d + sgn * dist).pos.y
				if y < prev_y - 0.001 or field.mesh_height_at(ex,ez) >= y:
					ramp_ok = false
				prev_y = y
		field.ensure_baked()
		for zi in range(-int(float(c["half_len"])), int(float(c["half_len"])) + 1):
			for xi in range(-4, 5):
				var px: float = p.x + d.x * float(zi) + r.x * float(xi)
				var pz: float = p.y + d.y * float(zi) + r.y * float(xi)
				if field.mesh_height_at(px, pz) > RoadUnderpass.ROAD_SURFACE_BOTTOM_Y - 0.02:
					carve_ok = false
	ok(edges_with.size() == 4, "4 处交叉分别位于 4 条穿心干道上")
	ok(orthogonal_ok, "全部 4 座框架桥的桥孔轴线与铁路切线严格 90° 垂直（最大偏差 %.2f°）" % worst_angle_err)
	ok(clearance_ok and min_clear >= RoadUnderpass.CLEARANCE - 0.04, "桥下净空满足设计值 %.2f m（实测最小 %.2f m，路面最低 %.2f m）" % [RoadUnderpass.CLEARANCE, min_clear, RoadUnderpass.ROAD_SURFACE_BOTTOM_Y])
	ok(carve_ok, "地形高度场在桥孔与坡道路段被切至路面以下，地形网格不穿入桥孔")
	ok(ramp_ok, "下穿前后路面单调回升且路床不穿面")
	ok(net.blocks_scenery((net.underpasses[0]["point"] as Vector2).x, (net.underpasses[0]["point"] as Vector2).y, 1.0), "下穿桥位与路堑范围内禁止布景")
	var lane_dip_ok := true
	for c in net.underpasses:
		var best := 1e9
		for li_raw in (net.edges[int(c["edge"])]["lanes"] as Array):
			var lane: Dictionary = net.lanes[int(li_raw)]
			for pt in (lane["points"] as PackedVector3Array):
				best = minf(best, pt.y)
		if best > RoadUnderpass.ROAD_SURFACE_BOTTOM_Y + 0.10:
			lane_dip_ok = false
	ok(lane_dip_ok, "双向车道采样均沿坡道降至桥下路面")
func _test_vehicle_library() -> void:
	print("\n[road/vehicles] 客车目录、归一化与 PBR")
	var lib := RoadVehicleLibrary.new()
	lib.load_catalog()
	var sum := lib.catalog_summary()
	ok(lib.entry_count() == 7 and sum.packs.get("jh_coaches",0)==7, "七款客车全部在库")
	ok(sum.warnings == 0, "车辆目录无警告")
	var styles := {}
	for e in lib.entries:
		styles[e.style] = true
	ok(styles.size()==7,"七种独立车身配置")
	var rng := RandomNumberGenerator.new(); rng.seed = 991
	var fb := lib.build_fallback(rng, "sedan")
	ok(fb != null and bool(fb.get_meta("vehicle_fallback", false)) and approx(float(fb.get_meta("vehicle_length", 0.0)), 4.45, 0.01), "加载失败兜底模型可生成且长度 4.45 m（仅兜底）")
	fb.free()
	var all_ok := true
	var pbr_count := 0
	var tested := 0
	var max_model_h := 0.0
	for e in lib.entries:
		var model := lib.instantiate_entry(e)
		if model == null:
			all_ok = false
			print("    missing instantiate: ", String(e["id"]))
			continue
		var bb := lib._collect_scene_aabb(model)
		var length := float(model.get_meta("vehicle_length", 0.0))
		var width := float(model.get_meta("vehicle_width", 0.0))
		var height := float(model.get_meta("vehicle_height", 0.0))
		max_model_h = maxf(max_model_h, height)
		if not approx(bb.size.z, length, 0.14) or absf(bb.size.x - width - 0.460) > 0.02 or width < 1.60 or width > 2.55 or absf(bb.position.y) > 0.12:
			all_ok = false
			print("    bounds mismatch %s: size=(%.2f,%.2f,%.2f) meta=(%.2f,%.2f,%.2f) minY=%.3f" % [String(e["id"]), bb.size.x, bb.size.y, bb.size.z, width, height, length, bb.position.y])
		if _model_has_pbr(model):
			pbr_count += 1
		model.free()
		tested += 1
	ok(tested == lib.entry_count() and all_ok, "全部 %d 辆客车 均可实例化并归一化：车长贴合目标、车宽/车高合理、车底落在地面" % tested)
	ok(pbr_count == lib.entry_count(), "全部 %d 辆车模型带 独立漆面及玻璃材质（%d/%d）" % [lib.entry_count(), pbr_count, lib.entry_count()])
	var clearance_for_tallest := RoadUnderpass.UNDERSIDE_Y - RoadUnderpass.ROAD_SURFACE_BOTTOM_Y
	ok(max_model_h > 1.0 and max_model_h + 0.30 < clearance_for_tallest, "最高车辆 %.2f m 加 0.30 m 余量后仍低于框架桥净空 %.2f m" % [max_model_h, clearance_for_tallest])

func _model_has_pbr(node: Node) -> bool:
	var mesh := node as MeshInstance3D
	if not mesh or mesh.mesh.get_surface_count() < 3:
		return false
	var paint := mesh.get_active_material(0) as ShaderMaterial
	var glass := mesh.get_active_material(1) as ShaderMaterial
	return paint != null and glass != null and paint.shader != glass.shader

func _test_traffic(net: RoadNetwork) -> void:
	print("\n[road/traffic] 公路交通仿真、路口占用与断头路消失")
	var field: TerrainField = root.get_meta("road_test_field")
	var holder := Node3D.new()
	root.add_child(holder)
	var rs := RoadSystem.new()
	holder.add_child(rs)
	rs.setup(field, 24, 20261216, true)
	var st := rs.get_stats()
	ok(bool(st["has_pbr"]), "RoadSystem 装配的沥青与碎石材质均带程序化 PBR 贴图")
	ok(rs.traffic != null and rs.traffic.agents.size() == 24, "初始生成 24 辆公路车辆")
	ok(rs.road_root != null and rs.road_root.get_node_or_null("DeadEndBarriers").get_child_count() == 12, "12 条断头路均放置实体挡板")
	ok(rs.road_root.get_node_or_null("LaneMarkings") != null and rs.road_root.get_node_or_null("RoadDelineators") != null, "主场景节点包含标线网格与示廓件")
	ok(bool(st["has_concrete_pbr"]), "框架桥装配参数化混凝土 PBR 材质（albedo / normal / ORM）")
	var up_root := rs.road_root.get_node_or_null("Underpasses")
	ok(up_root != null and up_root.get_child_count() == 4 and int(st.get("underpasses", 0)) == 4, "每个铁路—公路交叉点都自动生成一座框架桥节点（4 座）")
	var frames_ok := true
	var signs_total := 0
	var lamps_total := 0
	var tri_count := 0
	if up_root != null:
		for ch in up_root.get_children():
			var mi := ch.get_node_or_null("ConcreteFrame") as MeshInstance3D
			if mi == null or mi.mesh == null or mi.mesh.get_surface_count() < 1:
				frames_ok = false
				continue
			var mat := mi.material_override as StandardMaterial3D
			if mat == null or mat.albedo_texture == null or mat.normal_texture == null or mat.roughness_texture == null or mat.ao_texture == null:
				frames_ok = false
			var faces := mi.mesh.get_faces()
			tri_count += faces.size() / 3
			var bb := mi.mesh.get_aabb()
			# 局部 X 宽 16 m、Y 高 5 m+、Z 长 8~16 m
			if bb.size.x < 15.0 or bb.size.y < 4.5 or bb.size.z < 8.0:
				frames_ok = false
			var signs := ch.get_node_or_null("ClearanceSigns")
			if signs != null:
				signs_total += signs.get_child_count()
			var lamps := ch.get_node_or_null("WallLamps") as MeshInstance3D
			if lamps != null and lamps.mesh != null:
				lamps_total += lamps.mesh.get_faces().size() / 108
	ok(frames_ok and tri_count > 200, "4 座框架桥含桥台/中墩/顶板/底板/翼墙网格（共 %d 三角形），材质带 PBR 贴图" % tri_count)
	ok(signs_total >= 48, "每孔两侧均设限高牌与 4.5m 文字标志（%d 个标志部件）" % signs_total)
	ok(lamps_total >= 8, "桥孔内壁布置照明灯具（%d 组）" % lamps_total)
	var t0 := Time.get_ticks_msec()
	var underpass_visits := {}
	for step_i in 3200:
		rs.traffic.update_traffic(0.1)
		if step_i % 10 == 0:
			for a in rs.traffic.agents:
				var li := int(a["lane"])
				var lane: Dictionary = net.lanes[li]
				var sm := net.sample_lane(li, clampf(float(a["s"]), 0.0, float(lane["length"])))
				var pos: Vector3 = sm["pos"] as Vector3
				if pos.y > RoadUnderpass.ROAD_SURFACE_BOTTOM_Y + 0.25:
					continue
				for c in net.underpasses:
					var lc := RoadUnderpass.local_coords(c, pos.x, pos.z)
					if absf(lc.y) < 3.9 and absf(lc.x) <= float(c["half_len"]) + 0.5:
						underpass_visits[String(c["id"])] = true
	var sim_ms := Time.get_ticks_msec() - t0
	rs.traffic.sync_visuals()
	var ts := rs.traffic.get_stats()
	ok(int(ts["spawned"]) > 24 and int(ts["lane_transitions"]) > 120, "320 秒仿真产生持续补车与跨路段行驶（生成 %d、换段 %d）" % [int(ts["spawned"]), int(ts["lane_transitions"])])
	ok(int(ts["despawned_dead_end"]) > 3, "车辆到达断头路后从场景消失 %d 次" % int(ts["despawned_dead_end"]))
	ok(int(ts["visited_lanes"]) >= int(ts["lanes_total"]), "交通实际驶过全部 %d/%d 条有向车道（含全部沥青路和碎石支路）" % [int(ts["visited_lanes"]), int(ts["lanes_total"])])
	ok(int(ts["agents"]) >= 18 and int(ts["agents"]) <= 24, "补车后活动车辆保持在目标附近（%d/24）" % int(ts["agents"]))
	ok(float(ts["max_speed"]) <= 17.3 and float(ts["max_speed"]) > 8.0, "最高速度 %.1f m/s 受车种与限速约束" % float(ts["max_speed"]))
	ok(int(ts["active_locks"]) <= net.nodes.size(), "交叉口占用锁数量有界（%d）" % int(ts["active_locks"]))
	var used: Dictionary = ts["models_used"] as Dictionary
	var all_coaches := true
	for mid in used.keys():
		if not str(mid).begins_with("jh_"):
			all_coaches = false
	ok(all_coaches and used.size() == 7, "交通流实际使用 %d 种写实千禧年代车型，全部来自客车目录、无 fallback 混入" % used.size())
	# 所有活动车辆都位于车道采样点、模型前向与切线一致，不在断头路终点滞留。
	var pose_ok := true
	var terminal_ok := true
	for a in rs.traffic.agents:
		var li := int(a["lane"])
		var lane: Dictionary = net.lanes[li]
		var sm := net.sample_lane(li, clampf(float(a["s"]), 0.0, float(lane["length"])))
		var vis: Node3D = a["visual"] as Node3D
		if vis == null:
			pose_ok = false
			continue
		var curve := rs.traffic._path_point(a,a.s)
		var offset := vis.position-curve
		if Vector2(offset.x,offset.z).length()>0.08 or absf(offset.y)>.32 or curve.distance_to(sm.pos)>5.0:
			pose_ok = false
		var fwd: Vector3 = -vis.transform.basis.z
		var tangent := rs.traffic._path_point(a,a.s-.4).direction_to(rs.traffic._path_point(a,a.s+.4))
		if fwd.dot(tangent) < 0.90:
			pose_ok = false
		if net.is_dead_end_node(String(lane["to_node"])):
			var rem := float(lane["length"]) - float(a["s"])
			if rem < 0.12:
				terminal_ok = false
	ok(pose_ok, "所有活动车辆都贴合所在车道，车头沿行驶方向，不逆向/不越线")
	ok(terminal_ok, "断头路末端没有滞留车辆")
	ok(underpass_visits.size() == 4, "320 秒仿真中车辆实际驶入全部 4 座下穿桥孔（%d/4）" % underpass_visits.size())
	# 统计同时占据同一路段最近点的最小间距，验证没有明显穿模。
	var min_gap := 1e9
	for i in rs.traffic.agents.size():
		for j in range(i + 1, rs.traffic.agents.size()):
			var aa: Dictionary = rs.traffic.agents[i]
			var bb: Dictionary = rs.traffic.agents[j]
			if int(aa["lane"]) == int(bb["lane"]):
				var gap := absf(float(aa["s"]) - float(bb["s"])) - (float(aa["length"]) + float(bb["length"])) * 0.5
				min_gap = minf(min_gap, gap)
	ok(min_gap > -0.6, "同车道车辆无穿模（最小中心间距余量 %.2f m）" % min_gap)
	ok(sim_ms < 30000, "320 秒交通仿真耗时 %d ms" % sim_ms)
	# 碎石慢速规则：碎石限速低于沥青干道。
	var gravel_speeds: Array = []
	var asphalt_speeds: Array = []
	for li in net.lanes.size():
		if String(net.lanes[li]["surface"]) == "gravel":
			gravel_speeds.append(float(net.lanes[li]["speed_limit"]))
		else:
			asphalt_speeds.append(float(net.lanes[li]["speed_limit"]))
	gravel_speeds.sort(); asphalt_speeds.sort()
	ok(float(gravel_speeds.back()) < float(asphalt_speeds.back()), "碎石路最高限速 %.1f m/s 低于沥青干道 %.1f m/s" % [float(gravel_speeds.back()), float(asphalt_speeds.back())])
	holder.queue_free()
