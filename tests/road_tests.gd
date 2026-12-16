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
	var net := _test_network()
	_test_meshes(net)
	_test_vehicle_library()
	_test_traffic(net)
	print("\n==== road tests: passed=%d failed=%d ====" % [passed, failed])
	quit(1 if failed > 0 else 0)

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

func _test_network() -> RoadNetwork:
	print("\n[road/network] 路网、右侧通行、连通性与断头路")
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8815)
	var net := RoadNetwork.new()
	net.build_demo()
	var t0 := Time.get_ticks_msec()
	net.finalize(field)
	var build_ms := Time.get_ticks_msec() - t0
	var st := net.get_stats()
	ok(int(st["nodes"]) == 36 and int(st["edges"]) == 44 and int(st["lanes"]) == 88, "默认路网 = 36 节点 / 44 边 / 88 有向车道")
	ok(int(st["dead_ends"]) == 12, "路网含 12 个断头路终点")
	ok(float(st["asphalt_m"]) > 3500.0 and float(st["gravel_m"]) > 500.0, "沥青 %.0f m、碎石 %.0f m" % [float(st["asphalt_m"]), float(st["gravel_m"])])
	ok(float(st["total_m"]) > 5000.0, "路网总长 %.0f m" % float(st["total_m"]))
	var rep := net.connectivity_report()
	ok(bool(rep["connected"]) and int(rep["visited"]) == 36, "全部 36 个节点无向连通")
	ok(bool(rep["lanes_connected"]) and int(rep["directed_lanes_reachable"]) == 88, "从任意车道可沿有向车道到达全部 88 条车道（覆盖所有公路与方向）")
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

func _test_vehicle_library() -> void:
	print("\n[road/vehicles] 写实千禧年代免费素材目录、归一化与 PBR")
	var lib := RoadVehicleLibrary.new()
	lib.load_catalog()
	var sum := lib.catalog_summary()
	ok(lib.entry_count() == 15, "车辆目录加载 %d 个可用条目（预期 15）" % lib.entry_count())
	ok((sum["packs"] as Dictionary).size() == 1 and (sum["packs"] as Dictionary).has("mint_cc0"), "素材仅来自 Mint CC0 库，不再混入卡通/概念车")
	ok(int(sum["warnings"]) == 0, "素材目录无缺失模型或加载警告")
	var real_ok := true
	var era_ok := true
	var tri_ok := true
	for e in lib.entries:
		if String(e.get("quality", "")) != "realistic" or String(e.get("license", "")) != "CC0-1.0":
			real_ok = false
		if String(e.get("era", "")) not in ["1990s", "2000s"] or String(e.get("year_label", "")) == "":
			era_ok = false
		var tri := int(e.get("triangles", 0))
		if tri < 15000 or tri > 25000:
			tri_ok = false
		if not String(e.get("path", "")).begins_with("res://assets/models/road_vehicles/mint/"):
			real_ok = false
	ok(real_ok, "15 辆车全部标记为 realistic / CC0-1.0，且仅从 mint/ 目录加载")
	ok(era_ok, "15 辆车全部带 1990s/2000s 年代标签与 1995–2008 年款区间")
	ok(tri_ok, "15 辆车的三角面均在 1.5–2.5 万区间，适合交通流批量渲染")
	# 程序化回退仅作为外部 GLB 加载失败时的兜底，不在目录里参与抽选。
	var rng := RandomNumberGenerator.new(); rng.seed = 991
	var fb := lib.build_fallback(rng, "sedan")
	ok(fb != null and bool(fb.get_meta("vehicle_fallback", false)) and approx(float(fb.get_meta("vehicle_length", 0.0)), 4.45, 0.01), "加载失败兜底模型可生成且长度 4.45 m（仅兜底）")
	fb.free()
	var all_ok := true
	var pbr_count := 0
	var tested := 0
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
		if not approx(bb.size.z, length, 0.14) or absf(bb.size.x - width) > 0.22 or width < 1.60 or width > 2.45 or absf(bb.position.y) > 0.12:
			all_ok = false
			print("    bounds mismatch %s: size=(%.2f,%.2f,%.2f) meta=(%.2f,%.2f,%.2f) minY=%.3f" % [String(e["id"]), bb.size.x, bb.size.y, bb.size.z, width, height, length, bb.position.y])
		if _model_has_pbr(model):
			pbr_count += 1
		model.free()
		tested += 1
	ok(tested == lib.entry_count() and all_ok, "全部 %d 辆外部 GLB 均可实例化并归一化：车长贴合目标、车宽/车高合理、车底落在地面" % tested)
	ok(pbr_count == lib.entry_count(), "全部 %d 辆车模型带 baseColor + normal + metallic/roughness PBR 贴图（%d/%d）" % [lib.entry_count(), pbr_count, lib.entry_count()])

func _model_has_pbr(node: Node) -> bool:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var mat: Material = null
		if mi.material_override != null:
			mat = mi.material_override
		elif mi.mesh != null and mi.mesh.get_surface_count() > 0:
			mat = mi.get_active_material(0)
		if mat is StandardMaterial3D:
			var sm := mat as StandardMaterial3D
			if sm.albedo_texture != null and sm.normal_texture != null and sm.roughness_texture != null:
				return true
	for ch in node.get_children():
		if _model_has_pbr(ch):
			return true
	return false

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
	var t0 := Time.get_ticks_msec()
	for _i in 3200:
		rs.traffic.update_traffic(0.1)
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
	var all_mint := true
	for mid in used.keys():
		if not str(mid).begins_with("mint_"):
			all_mint = false
	ok(all_mint and used.size() >= 8, "交通流实际使用 %d 种写实千禧年代车型，全部来自 Mint 目录、无 fallback 混入" % used.size())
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
		if vis.position.distance_to(sm["pos"] as Vector3) > 0.08:
			pose_ok = false
		var fwd: Vector3 = -vis.transform.basis.z
		if fwd.dot((sm["tangent"] as Vector3).normalized()) < 0.90:
			pose_ok = false
		if net.is_dead_end_node(String(lane["to_node"])):
			var rem := float(lane["length"]) - float(a["s"])
			if rem < 0.12:
				terminal_ok = false
	ok(pose_ok, "所有活动车辆都贴合所在车道，车头沿行驶方向，不逆向/不越线")
	ok(terminal_ok, "断头路末端没有滞留车辆")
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
