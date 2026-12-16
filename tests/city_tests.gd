extends SceneTree
## 随机城市系统无头测试：godot_console.exe --headless --path . --script res://tests/city_tests.gd

var passed := 0
var failed := 0

func ok(cond: bool, label: String) -> void:
	if cond:
		passed += 1
		print("  PASS | " + label)
	else:
		failed += 1
		print("  FAIL | " + label)

func _initialize() -> void:
	print("==== JHRail city system tests ====")
	_test_paving_textures()
	_test_sign_factory()
	_test_normalize_area()
	_test_utility_factory()
	var ctx := _make_world()
	_test_rural_utilities(ctx)
	_test_city_generation(ctx)
	_test_determinism_and_reseed(ctx)
	_test_construction_style(ctx)
	_test_boundary_masks(ctx)
	_test_road_avoidance(ctx)
	print("\n==== city tests: passed=%d failed=%d ====" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _make_world() -> Dictionary:
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8801)
	var net := RoadNetwork.new()
	net.build_demo(track)
	net.finalize(field)
	# 找一块离铁路与公路都足够远、面积够大的地块
	var best := Vector2.ZERO
	var best_score := -1e9
	for iz in range(-80, 81, 5):
		for ix in range(-80, 81, 5):
			var x := float(ix) * 4.0
			var z := float(iz) * 4.0
			if absf(x) > 320.0 or absf(z) > 320.0:
				continue
			var d: float = field.distance_to_track(x, z)
			var rd: float = net.distance_to_center(x, z)
			var score := minf(d, 60.0) + minf(rd, 30.0) * 1.5
			if score > best_score:
				best_score = score
				best = Vector2(x, z)
	return {"track": track, "field": field, "net": net, "center": best}

func _area(c: Vector2, w: float, d: float, seed_v: int, style: String = "auto", id: String = "test_city") -> Dictionary:
	return {"id": id, "x0": c.x - w * 0.5, "z0": c.y - d * 0.5, "x1": c.x + w * 0.5, "z1": c.y + d * 0.5, "seed": seed_v, "style": style, "density": 1.0}

func _city_for_tree(center: Vector2) -> CitySystem:
	var holder := Node3D.new()
	get_root().add_child(holder)
	var cs := CitySystem.new()
	holder.add_child(cs)
	cs.set_areas([_area(center, 96.0, 72.0, 424242, "auto")])
	var field: TerrainField = (get_meta("ctx") as Dictionary)["field"] as TerrainField
	var net = (get_meta("ctx") as Dictionary)["net"]
	cs.plan(cs.area_rects, field, net)
	return cs


func _test_utility_factory() -> void:
	print("\n[city/utility] 2000s–2010s 电线杆与路灯工厂")
	var mats := CityUtilityFactory.create_materials()
	for key in ["concrete", "steel", "wire", "ceramic", "lamp_sodium", "lamp_white", "lamp_red"]:
		ok(mats.has(key), "材质键 %s 存在" % key)
	var sodium := mats["lamp_sodium"] as StandardMaterial3D
	CityUtilityFactory.apply_night(mats, 0.0)
	ok(is_zero_approx(sodium.emission_energy_multiplier), "白天灯罩发光关闭")
	CityUtilityFactory.apply_night(mats, 1.0)
	ok(sodium.emission_energy_multiplier > 4.0, "夜间钠灯材质发光已点亮")
	CityUtilityFactory.apply_weather(mats, 1.0, 0.0)
	ok((mats["concrete"] as StandardMaterial3D).roughness < 0.75, "雨天混凝土杆材质变湿反光")
	var batch := CityBatch.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261217
	var stats: Dictionary = {}
	var pole_opts := {"transformer": true, "clamp_lamp": true, "road_sign": 1.0}
	var out := CityUtilityFactory.build_utility_pole(batch, mats, Transform3D.IDENTITY, 3.0, rng, pole_opts, stats)
	ok((out["anchors"] as Array).size() == 7, "混凝土杆双横担共 3+4=7 个挂线点")
	ok(bool(out["has_transformer"]), "柱上变压器已生成")
	ok(out["light"] != null, "杆挂高压钠灯已生成")
	ok(int(stats.get("transformer_poles", 0)) == 1 and int(stats.get("pole_lamps", 0)) == 1, "电杆统计写入变压器/杆挂灯")
	var anchors_b := CityUtilityFactory.build_utility_pole(batch, mats, Transform3D(Basis.IDENTITY, Vector3(30.0, 0.0, 0.0)), 4.0, rng, {}, stats)["anchors"] as Array
	var wire_n := CityUtilityFactory.build_wire(batch, mats, out["anchors"][0] as Vector3, anchors_b[0] as Vector3, 0.7)
	ok(wire_n == 7, "相邻电杆导线按 7 段垂度折线拟合")
	var lights: Array = []
	for i in 4:
		var style: String = ["sodium_single", "sodium_double", "yulan", "lantern"][i]
		lights.append_array(CityUtilityFactory.build_street_lamp(batch, mats, Transform3D(Basis.IDENTITY, Vector3(float(i) * 4.0, 0.0, 0.0)), style, rng, stats))
	ok(int(stats.get("lamps", 0)) == 4, "四种 2000s–2010s 路灯均可生成")
	ok(int(stats.get("lamps_lantern", 0)) == 1 and int(stats.get("lamps_yulan", 0)) == 1 and int(stats.get("lamps_double", 0)) == 1, "双挑/玉兰/灯笼样式统计正确")
	ok(lights.size() == 7, "四盏灯共生成 7 个夜间光点（含两组三灯笼的合并光点）")
	var holder := Node3D.new()
	get_root().add_child(holder)
	var n := batch.commit(holder, "UtilityTest")
	ok(n >= 5, "工厂批次提交为合并网格（%d 条材质流）" % n)
	holder.queue_free()

func _test_rural_utilities(ctx: Dictionary) -> void:
	print("\n[rural/utility] 部分乡村电杆与路灯")
	var track: TrackPath = ctx["track"] as TrackPath
	var field: TerrainField = ctx["field"] as TerrainField
	var net: RoadNetwork = ctx["net"] as RoadNetwork
	var rus := RuralUtilitySystem.new()
	get_root().add_child(rus)
	var st := rus.build(track, field, net, null, null, null, 20261217)
	ok(int(st.get("edges", 0)) > 0, "只选择部分乡村/郊外道路（%d 条）" % int(st.get("edges", 0)))
	ok(int(st.get("poles", 0)) >= 8, "生成乡村混凝土电线杆 %d 根" % int(st.get("poles", 0)))
	ok(int(st.get("poles", 0)) <= RuralUtilitySystem.MAX_POLES, "乡村电杆数量受上限约束")
	ok(int(st.get("poles_concrete", 0)) == int(st.get("poles", 0)), "乡村杆全部为拔梢混凝土杆")
	ok(int(st.get("wire_spans", 0)) > 0 and int(st.get("wires", 0)) > 0, "乡村有连续跨距的 7 线架空线路")
	ok(int(st.get("lamps", 0)) > 0, "部分乡村道路配有钠灯/灯笼路灯（%d 盏）" % int(st.get("lamps", 0)))
	ok(int(st.get("light_points", 0)) > 0 and rus.light_pool != null, "乡村路灯注册到夜间照明池")
	var st2 := rus.build(track, field, net, null, null, null, 20261217)
	ok(int(st2.get("poles", 0)) == int(st.get("poles", 0)) and int(st2.get("lamps", 0)) == int(st.get("lamps", 0)), "同一景物种子下乡村设施布局可复现")
	rus.queue_free()

func _test_paving_textures() -> void:
	print("\n[city/paving] 旧城压模方砖图集与材质")
	for suf in ["albedo", "normal", "orm", "height"]:
		var p := "res://assets/textures/paving/paving_atlas_%s.png" % suf
		ok(ResourceLoader.exists(p), "paving_atlas_%s.png 存在" % suf)
	var alb := Image.load_from_file(ProjectSettings.globalize_path("res://assets/textures/paving/paving_atlas_albedo.png"))
	ok(alb != null and alb.get_width() == 2048 and alb.get_height() == 1024, "图集 2048×1024（4×2 格，每格 512²，对应 0.42 m 单块）")
	var mats := PavingSurfaceFactory.create_materials()
	ok(bool(mats["has_paving_textures"]), "铺装 PBR 贴图完整（albedo/normal/ORM）")
	ok(bool(mats["has_curb_textures"]), "路缘石混凝土 PBR 贴图完整")
	var rects: Array = []
	for s in 8:
		var r := PavingSurfaceFactory.style_uv_rect(s)
		ok(r.position.x >= 0.0 and r.position.y >= 0.0 and r.end.x <= 1.0 and r.end.y <= 1.0, "款式 %d UV 矩形在 0..1 内" % s)
		var overlap := false
		for o in rects:
			var rr: Rect2 = o as Rect2
			if rr.intersects(r):
				overlap = true
		ok(not overlap, "款式 %d UV 与其它款式不重叠" % s)
		rects.append(r)
	# 款式 1/2/3 中心盘面颜色应与边角不同（非纯色、非均匀）
	var img := alb
	for s in [1, 2, 3]:
		var r := PavingSurfaceFactory.style_uv_rect(s)
		var c := Vector2i(int(r.position.x * img.get_width() + r.size.x * img.get_width() * 0.5), int(r.position.y * img.get_height() + r.size.y * img.get_height() * 0.5))
		var e := Vector2i(int(r.position.x * img.get_width() + r.size.x * img.get_width() * 0.06), int(r.position.y * img.get_height() + r.size.y * img.get_height() * 0.14))
		var dc := img.get_pixelv(c)
		var de := img.get_pixelv(e)
		ok(absf(dc.r - de.r) + absf(dc.g - de.g) + absf(dc.b - de.b) > 0.04, "款式 %d 中心盘面与四角格纹颜色不同" % s)
	PavingSurfaceFactory.apply_weather(mats, 1.0, 0.0)
	var pm: StandardMaterial3D = mats["paving"] as StandardMaterial3D
	ok(pm.roughness < 0.9 and pm.roughness > 0.0, "雨天湿润响应已作用到铺装材质")

func _test_sign_factory() -> void:
	print("\n[city/signs] 2000 年代参数化随机招牌")
	ok(not FileAccess.file_exists("res://assets/textures/city/signs_2000s_atlas.png"), "不存在预烘焙招牌图集（招牌必须运行时参数化生成）")
	var rng_a := RandomNumberGenerator.new(); rng_a.seed = 777
	var rng_b := RandomNumberGenerator.new(); rng_b.seed = 777
	var ra := CitySignFactory.build(5.2, 0.9, rng_a)
	var rb := CitySignFactory.build(5.2, 0.9, rng_b)
	ok(ra["config"] == rb["config"], "同种子参数化结果可复现")
	var names := {}
	var styles := {}
	var fams := {}
	var wear_vals := {}
	var widths := {}
	var phone_re := RegEx.new(); phone_re.compile("^000-[0-9]{4}$")
	var phone_bad := 0
	for i in 60:
		var rng := RandomNumberGenerator.new(); rng.seed = 1000 + i * 37
		var res := CitySignFactory.build(rng.randf_range(2.4, 6.2), rng.randf_range(0.78, 1.05), rng)
		var cfg: Dictionary = res["config"] as Dictionary
		var nm := String(cfg["name"])
		names[nm] = true
		styles[String(cfg["style"])] = true
		fams[String(cfg["family"])] = true
		wear_vals[snappedf(float(cfg["wear"]), 0.05)] = true
		widths[snappedf(float(cfg["panel_width"]), 0.2)] = true
		ok(bool(cfg["fictional"]) and bool(cfg["phone_is_fictitious_range"]), "招牌 #%d 标记为虚构" % i) if i == 0 else null
		if String(cfg["fake_phone"]) != "" and phone_re.search(String(cfg["fake_phone"])) == null:
			phone_bad += 1
		for bad in CitySignFactory.BANNED_TERMS:
			if nm.contains(String(bad)):
				phone_bad += 1
		var node: Node3D = res["node"] as Node3D
		if i == 0:
			ok(node.get_meta("sign_config", null) != null, "节点携带参数化配置元数据")
			var has_text := false
			for ch in node.get_children():
				if (ch as MeshInstance3D).mesh is TextMesh:
					has_text = true
			ok(has_text, "立体字由 TextMesh 运行时生成")
	ok(names.size() >= 30, "60 次生成出现 %d 个不同虚构店名" % names.size())
	ok(styles.size() >= 4, "出现 %d 种面板配色" % styles.size())
	ok(fams.size() >= 3, "出现 %d 种字体" % fams.size())
	ok(wear_vals.size() >= 6, "做旧磨损参数随机变化（%d 档）" % wear_vals.size())
	ok(widths.size() >= 8, "面板尺寸随参数变化（%d 档）" % widths.size())
	ok(phone_bad == 0, "所有店名无真实商业禁用词，电话号段均为虚构 000-xxxx")
	# 竖挂招牌
	var vrng := RandomNumberGenerator.new(); vrng.seed = 99
	var vres := CitySignFactory.build_vertical(0.64, 2.8, vrng)
	var vcfg: Dictionary = vres["config"] as Dictionary
	ok(bool(vcfg.get("vertical", false)) and int(vcfg.get("chars", 0)) >= 2, "竖挂灯箱招牌参数化生成（%d 字）" % int(vcfg.get("chars", 0)))
	ok(bool(vcfg["fictional"]) and String(vcfg["style"]) != "", "竖挂招牌为虚构名 + 随机配色")
	# 虚构词表检查
	var vocab_bad := 0
	for p in CitySignFactory.PREFIXES:
		for t in CitySignFactory.TRADES:
			var full := String(p) + String(t)
			for bad in CitySignFactory.BANNED_TERMS:
				if full.contains(String(bad)):
					vocab_bad += 1
	ok(vocab_bad == 0, "全部 16×16 虚构店名组合均不含禁用商业词")

func _test_normalize_area() -> void:
	print("\n[city/area] 区域规范化与边界")
	ok(CitySystem.normalize_area({"x0": 0, "z0": 0, "x1": 10, "z1": 10}).is_empty(), "小于 18 m 的区域被忽略")
	var a := CitySystem.normalize_area({"x0": 80, "z0": 60, "x1": -20, "z1": -10, "style": "weird", "seed": 0, "id": "α"})
	ok(not a.is_empty() and float(a["x0"]) == -20.0 and float(a["x1"]) == 80.0 and float(a["z0"]) == -10.0 and float(a["z1"]) == 60.0, "坐标自动排序归一")
	ok(String(a["style"]) == "auto" and int(a["seed"]) != 0, "非法风格回退 auto；未给种子时生成确定非零种子")
	var b := CitySystem.normalize_area({"x0": -9999, "z0": -9999, "x1": 9999, "z1": 9999})
	ok(float(b["x0"]) >= -498.0 and float(b["x1"]) <= 498.0, "超界坐标夹在世界范围内")

func _test_city_generation(ctx: Dictionary) -> void:
	print("\n[city/generate] 区域城市生成内容与严格边界")
	set_meta("ctx", ctx)
	var field: TerrainField = ctx["field"] as TerrainField
	var net: RoadNetwork = ctx["net"] as RoadNetwork
	var center: Vector2 = ctx["center"] as Vector2
	var area := _area(center, 96.0, 72.0, 424242, "auto")
	var cs := CitySystem.new()
	get_root().add_child(cs)
	var pads := cs.plan([area], field, net)
	ok(pads.size() > 0, "为建筑地基登记了 %d 个整平垫层" % pads.size())
	cs.build(field)
	var st := cs.get_stats()
	print("    stats: ", st)
	ok(int(st["areas"]) == 1, "生成 1 个区域")
	ok(int(st["buildings"]) >= 4, "生成 %d 栋临街商铺" % int(st["buildings"]))
	ok(int(st["signs"]) >= int(st["buildings"]), "每栋至少一块参数化招牌（共 %d 块）" % int(st["signs"]))
	ok(int(st["tiles"]) >= 300, "人行道逐块生成 %d 块 0.42 m 方砖" % int(st["tiles"]))
	ok(int(st["tiles_missing"]) > 0, "存在缺砖露出砂垫层（%d 块）" % int(st["tiles_missing"]))
	ok(int(st["tiles_lifted"]) > 0, "存在翘起/错位砖（%d 块）" % int(st["tiles_lifted"]))
	ok(int(st["tiles_cracked"]) > 0, "存在开裂成两半的砖（%d 块）" % int(st["tiles_cracked"]))
	ok(int(st["tiles_sunken"]) > 0, "存在下沉砖（%d 块）" % int(st["tiles_sunken"]))
	ok(int(st["trees"]) > 0 and int(st["poles"]) > 0 and int(st["lamps"]) > 0, "行道树/电线杆/路灯已布置（%d/%d/%d）" % [int(st["trees"]), int(st["poles"]), int(st["lamps"])])
	var reports: Array = st["area_reports"] as Array
	var rep: Dictionary = reports[0] as Dictionary
	var rb: Rect2 = rep["content_bounds"] as Rect2
	var ar: Rect2 = rep["area_rect"] as Rect2
	ok(bool(rep["inside_area"]), "全部城市网格 AABB %s 严格位于所选矩形 %s 内" % [str(rb), str(ar)])
	ok(rb.size.x > ar.size.x * 0.8 and rb.size.y > ar.size.y * 0.6, "区域内容充实地覆盖所选框（%.1f×%.1f m）" % [rb.size.x, rb.size.y])
	# 招牌节点逐个检查
	var sign_count := 0
	var names := {}
	var cfg_ok := true
	var phone_re := RegEx.new(); phone_re.compile("^000-[0-9]{4}$")
	var stack: Array = [cs]
	while not stack.is_empty():
		var cur: Node = stack.pop_back() as Node
		for child in cur.get_children():
			stack.append(child)
		var cfg = cur.get_meta("sign_config") if cur.has_meta("sign_config") else null
		if cfg is Dictionary:
			sign_count += 1
			names[String(cfg["name"])] = true
			if not bool(cfg.get("fictional", false)):
				cfg_ok = false
			if String(cfg.get("fake_phone", "")) != "" and phone_re.search(String(cfg.get("fake_phone"))) == null:
				cfg_ok = false
	ok(sign_count == int(st["signs"]) + int(st["signs_vertical"]), "场景中参数化招牌节点数 %d 与统计一致" % sign_count)
	ok(cfg_ok and names.size() >= 2, "场景招牌均为虚构名/虚构号段，且随机出 %d 个不同店名" % names.size())
	cs.queue_free()

func _test_determinism_and_reseed(ctx: Dictionary) -> void:
	print("\n[city/reseed] 同种子确定性与重掷")
	var field: TerrainField = ctx["field"] as TerrainField
	var net: RoadNetwork = ctx["net"] as RoadNetwork
	var center: Vector2 = ctx["center"] as Vector2
	var cs1 := CitySystem.new(); get_root().add_child(cs1)
	cs1.plan([_area(center, 96.0, 72.0, 5150, "auto")], field, net)
	cs1.build(field)
	var s1 := cs1.get_stats()
	var b1: Rect2 = ((s1["area_reports"] as Array)[0] as Dictionary)["content_bounds"] as Rect2
	var cs2 := CitySystem.new(); get_root().add_child(cs2)
	cs2.plan([_area(center, 96.0, 72.0, 5150, "auto")], field, net)
	cs2.build(field)
	var s2 := cs2.get_stats()
	var b2: Rect2 = ((s2["area_reports"] as Array)[0] as Dictionary)["content_bounds"] as Rect2
	ok(int(s1["buildings"]) == int(s2["buildings"]) and int(s1["tiles"]) == int(s2["tiles"]) and int(s1["signs"]) == int(s2["signs"]), "同种子重生成统计完全一致")
	ok(b1.is_equal_approx(b2), "同种子几何包围盒完全一致")
	var cs3 := CitySystem.new(); get_root().add_child(cs3)
	cs3.plan([_area(center, 96.0, 72.0, 5151, "auto")], field, net)
	cs3.build(field)
	var s3 := cs3.get_stats()
	var b3: Rect2 = ((s3["area_reports"] as Array)[0] as Dictionary)["content_bounds"] as Rect2
	ok(int(s3["buildings"]) != int(s1["buildings"]) or not b1.is_equal_approx(b3) or int(s3["signs"]) != int(s1["signs"]), "换种子后布局/建筑/招牌发生变化（重掷有效）")
	ok(bool(((s3["area_reports"] as Array)[0] as Dictionary)["inside_area"]), "重掷后仍严格在矩形内")
	cs1.queue_free(); cs2.queue_free(); cs3.queue_free()

func _test_construction_style(ctx: Dictionary) -> void:
	print("\n[city/construction] 建筑工地风格")
	var field: TerrainField = ctx["field"] as TerrainField
	var net: RoadNetwork = ctx["net"] as RoadNetwork
	var center: Vector2 = ctx["center"] as Vector2
	var cs := CitySystem.new(); get_root().add_child(cs)
	cs.plan([_area(center, 96.0, 64.0, 8181, "construction")], field, net)
	cs.build(field)
	var st := cs.get_stats()
	print("    site stats: ", st)
	ok(int(st["buildings"]) == 0, "建筑工地风格不再生成商铺")
	ok(int(st["sites"]) >= 1, "生成 %d 个围挡工地" % int(st["sites"]))
	ok(int(st["fence_panels"]) >= 20, "蓝色瓦楞铁皮围挡 %d 块" % int(st["fence_panels"]))
	ok(int(st["piles"]) >= 4, "外露桩头/钢筋笼 %d 根" % int(st["piles"]))
	ok(int(st["workers"]) >= 4, "戴安全帽工人 %d 个" % int(st["workers"]))
	ok(int(st["cranes"]) >= 1, "塔吊 %d 台" % int(st["cranes"]))
	ok(int(st["rubble_heaps"]) >= 8, "碎砖/渣土堆 %d 处" % int(st["rubble_heaps"]))
	ok(bool(((st["area_reports"] as Array)[0] as Dictionary)["inside_area"]), "工地的围挡/塔吊/挖机全部严格在区域矩形内")
	cs.queue_free()

func _test_boundary_masks(ctx: Dictionary) -> void:
	print("\n[city/mask] 草地与野外景物避让")
	var center: Vector2 = ctx["center"] as Vector2
	var cs := CitySystem.new(); get_root().add_child(cs)
	cs.set_areas([_area(center, 80.0, 60.0, 33, "old_town")])
	ok(cs.area_at(center.x, center.y) == 0, "区域内点命中区域 0")
	ok(cs.area_at(center.x + 60.0, center.y) == -1, "区域外点不命中")
	ok(cs.blocks_scenery(center.x, center.y, 0.0), "区域内禁止生成野外景物")
	ok(not cs.blocks_scenery(center.x + 55.0, center.y, 0.0), "区域外允许野外景物")
	ok(cs.grass_mask_at(center.x, center.y) == 0.0, "区域内草地遮罩为 0")
	ok(cs.grass_mask_at(center.x + 45.0, center.y) == 1.0, "区域外草地遮罩为 1")
	var edge := cs.grass_mask_at(center.x + 39.2, center.y)
	ok(edge > 0.0 and edge < 1.0, "区域边界 1.6 m 内草地平滑过渡（%.2f）" % edge)
	cs.queue_free()

func _test_road_avoidance(ctx: Dictionary) -> void:
	print("\n[city/road] 避开既有公路与铁路")
	var field: TerrainField = ctx["field"] as TerrainField
	var net: RoadNetwork = ctx["net"] as RoadNetwork
	var center: Vector2 = ctx["center"] as Vector2
	var cs := CitySystem.new(); get_root().add_child(cs)
	cs.plan([_area(center, 120.0, 90.0, 2468, "auto")], field, net)
	var plans: Array = cs._plans
	var ok_clear := true
	var total_b := 0
	for p in plans:
		var xf: Dictionary = (p as Dictionary)["xf"] as Dictionary
		for raw in (p as Dictionary)["buildings"]:
			var b: Dictionary = raw as Dictionary
			total_b += 1
			var uc := (float(b["u0"]) + float(b["u1"])) * 0.5
			var vc := float(b["side"]) * (float(b["front"]) + float(b["depth"]) * 0.5)
			for corner in [Vector2(0, 0), Vector2(-0.5, -0.5), Vector2(0.5, 0.5)]:
				var w := CityLayout.to_world(xf, uc + float(corner.x) * (float(b["u1"]) - float(b["u0"])), vc + float(corner.y) * float(b["depth"]))
				if net.distance_to_center(w.x, w.y) < 5.0 or field.distance_to_track(w.x, w.y) < 15.0:
					ok_clear = false
	ok(ok_clear, "全部 %d 栋建筑均避开公路（>5 m）与铁路走廊（>15 m）" % total_b)
	cs.queue_free()
