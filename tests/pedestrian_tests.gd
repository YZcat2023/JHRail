extends SceneTree
## 2000 年代东亚行人库 + PedestrianSystem 无头测试：
## godot_console.exe --headless --path . --script res://tests/pedestrian_tests.gd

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
	print("==== JHRail pedestrian library tests ====")
	_test_catalog_and_assets()
	var world := _make_world()
	_test_system_world(world)
	print("\n==== pedestrian tests: passed=%d failed=%d ====" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _find_skel(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for ch in node.get_children():
		var s := _find_skel(ch)
		if s != null:
			return s
	return null

func _mesh_count(node: Node) -> int:
	var n := 1 if node is MeshInstance3D else 0
	for ch in node.get_children():
		n += _mesh_count(ch)
	return n

func _first_mesh_aabb(node: Node) -> AABB:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		return mi.mesh.get_aabb()
	var total := AABB()
	var first := true
	for ch in node.get_children():
		var got := _first_mesh_aabb(ch)
		if got.size.length_squared() > 0.000001:
			if first:
				total = got
				first = false
			else:
				total = total.merge(got)
	return total

func _test_catalog_and_assets() -> void:
	print("\n[pedestrians/catalog] 9 个 2000s 东亚行人 GLB")
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(PedestrianSystem.CATALOG_PATH))
	ok(parsed is Dictionary, "catalog.json 可解析")
	var variants: Array = (parsed as Dictionary).get("variants", []) if parsed is Dictionary else []
	ok(variants.size() == 9, "目录共 9 个变体")
	var roles := {}
	for weights in [PedestrianSystem.W_CITY_OLD, PedestrianSystem.W_CITY_SHOP, PedestrianSystem.W_CITY_SITE, PedestrianSystem.W_STATION, PedestrianSystem.W_STATION_YARD, PedestrianSystem.W_STATION_WORK, PedestrianSystem.W_LANDMARK]:
		for role in weights:
			ok(variants.any(func(v): return v["role"] == role), "刷新角色有对应模型：" + str(role))
	var all_ok := true
	var total_kb := 0
	for raw in variants:
		var d: Dictionary = raw as Dictionary
		var id := String(d.get("id", ""))
		var path := PedestrianSystem.MODEL_DIR + String(d.get("file", ""))
		roles[String(d.get("role", ""))] = true
		if not ResourceLoader.exists(path):
			all_ok = false
			print("    missing: ", path)
			continue
		var sc := load(path) as PackedScene
		if sc == null:
			all_ok = false
			continue
		var inst := sc.instantiate() as Node3D
		var sk := _find_skel(inst)
		var ab := _first_mesh_aabb(inst)
		var meshes := _mesh_count(inst)
		total_kb += int(d.get("file_kb", 0))
		if inst == null or sk == null or meshes <= 0 or ab.size.y < 1.2 or ab.size.y > 2.1:
			all_ok = false
			print("    bad asset: ", id, " skel=", sk != null, " meshes=", meshes, " h=", ab.size.y)
		if inst != null:
			inst.free()
	ok(all_ok, "9 个 GLB 均可加载/实例化，带 Skeleton3D 与 Mesh，身高级别 1.2–2.1m")
	ok(roles.has("migrant") and roles.has("traveler") and roles.has("office"), "角色覆盖 migrant/traveler/office")
	print("    catalog variants=%d, declared size=%d KB, roles=%s" % [variants.size(), total_kb, str(roles.keys())])

func _make_world() -> Dictionary:
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8801)
	var net := RoadNetwork.new()
	net.build_demo(track)
	net.finalize(field)
	var best := Vector2.ZERO
	var best_score := -1e9
	for iz in range(-80, 81, 5):
		for ix in range(-80, 81, 5):
			var x := float(ix) * 4.0
			var z := float(iz) * 4.0
			if absf(x) > 300.0 or absf(z) > 300.0:
				continue
			var score := minf(field.distance_to_track(x, z), 60.0) + minf(net.distance_to_center(x, z), 30.0) * 1.5
			if score > best_score:
				best_score = score
				best = Vector2(x, z)
	return {"track": track, "field": field, "net": net, "center": best}

func _make_fake_scenery(center: Vector2, field: TerrainField) -> SceneryGenerator:
	var scenery := preload("res://tools/offline_scenery.gd").new()
	get_root().add_child(scenery)
	var kit = preload("res://plugins/old_station/kit.gd").new()
	for k in ["yard", "hall", "deck", "hut", "board"]:
		scenery.catalog["old_station_" + k] = {"_mesh": kit.build(k), "category": "老站设施"}
	var house_mesh: Mesh = PropMeshFactory.house_mesh(3)
	scenery.catalog["mill_probe"] = {"_mesh": house_mesh, "category": "building"}
	scenery.catalog["old_flat_probe"] = {"_mesh": house_mesh, "category": "building"}
	var station_base := Vector3(center.x + 112.0, field.height_at(center.x + 112.0, center.y + 12.0), center.y + 12.0)
	var bld_base := Vector3(center.x - 24.0, field.height_at(center.x - 24.0, center.y + 58.0), center.y + 58.0)
	var layout: Array = [
		{"type": "old_station_yard", "transform": Transform3D(Basis.IDENTITY, station_base)},
		{"type": "old_station_hall", "transform": Transform3D(Basis.IDENTITY, station_base + Vector3(32.0, 0.0, 0.0))},
		{"type": "old_station_deck", "transform": Transform3D(Basis.IDENTITY, station_base + Vector3(-8.0, 0.0, 0.0))},
		{"type": "old_station_hut", "transform": Transform3D(Basis.IDENTITY, station_base + Vector3(24.0, 0.0, -7.0))},
		{"type": "old_station_board", "transform": Transform3D(Basis.IDENTITY, station_base + Vector3(12.0, 0.0, 4.5))},
		{"type": "mill_probe", "transform": Transform3D(Basis.IDENTITY, bld_base)},
		{"type": "old_flat_probe", "transform": Transform3D(Basis.IDENTITY, bld_base + Vector3(24.0, 0.0, 0.0))},
	]
	scenery.chunks = [{"index": 0, "layout": layout}]
	scenery.set_meta("station_base", station_base)
	scenery.set_meta("bld_base", bld_base)
	return scenery

func _test_system_world(world: Dictionary) -> void:
	print("\n[pedestrians/system] 城市/站台/建筑刷新、移动、天气与回收")
	var track: TrackPath = world["track"] as TrackPath
	var field: TerrainField = world["field"] as TerrainField
	var net: RoadNetwork = world["net"] as RoadNetwork
	var center: Vector2 = world["center"] as Vector2
	var cs := CitySystem.new()
	get_root().add_child(cs)
	var area := {"id": "ped_city", "x0": center.x - 48.0, "z0": center.y - 32.0, "x1": center.x + 48.0, "z1": center.y + 32.0, "seed": 424242, "style": "auto", "density": 1.0}
	cs.plan([area], field, net)
	cs.build(field)
	ok(int(cs.get_stats().get("buildings", 0)) > 0 or int(cs.get_stats().get("sites", 0)) > 0, "测试城市区域生成建筑或工地")
	var scenery := _make_fake_scenery(center, field)
	var station_base: Vector3 = scenery.get_meta("station_base") as Vector3
	var bld_base: Vector3 = scenery.get_meta("bld_base") as Vector3
	var ps := PedestrianSystem.new()
	get_root().add_child(ps)
	ps.setup(field, cs, scenery, 20261217, 24)
	var st := ps.get_stats()
	print("    stats: ", st)
	var srcs: Dictionary = st["candidate_sources"] as Dictionary
	ok(int(st["catalog"]) == 9 and int(st["pool"]) == 24, "系统读取 9 变体并建 24 槽位对象池")
	ok(int(st["candidates"]) >= 12, "系统收集到 %d 个刷新点" % int(st["candidates"]))
	ok(int(srcs.get("city_sidewalk", 0)) >= 2 and int(srcs.get("city_storefront", 0)) >= 1, "城市人行道与店前刷新点存在 (%s)" % str(srcs))
	ok(int(srcs.get("station_yard", 0)) >= 1 and int(srcs.get("station_hall_front", 0)) >= 1 and int(srcs.get("station_board", 0)) >= 1, "老站台/站房/站牌刷新点存在")
	ok(int(srcs.get("landmark_front", 0)) >= 2, "millennium/old_flats 建筑外围驻足点存在 (%d)" % int(srcs.get("landmark_front", 0)))

	ps.update_system(0.016, Vector3(center.x, 0.0, center.y))
	st = ps.get_stats()
	ok(int(st["active"]) > 0 and int(st["active"]) <= 24, "镜头位于旧城时激活 %d 个行人" % int(st["active"]))
	var s0 := ps.get_active_summary()
	var city_spawn_ok := false
	for a in s0:
		if String((a as Dictionary).get("source", "")).begins_with("city_"):
			city_spawn_ok = true
	ok(city_spawn_ok, "旧城镜头下刷出 city_* 来源的行人")

	var before := {}
	for a in s0:
		var ad: Dictionary = a as Dictionary
		before[String(ad["variant"]) + "@" + str(ad["candidate"])] = ad["pos"] as Array
	for i in 5:
		ps.update_system(0.1, Vector3(center.x, 0.0, center.y))
	var moved := false
	for a in ps.get_active_summary():
		var ad: Dictionary = a as Dictionary
		if String(ad["kind"]) != "route":
			continue
		var k := String(ad["variant"]) + "@" + str(ad["candidate"])
		if before.has(k):
			var p0: Array = before[k] as Array
			var p1: Array = ad["pos"] as Array
			if Vector2(float(p1[0]) - float(p0[0]), float(p1[2]) - float(p0[2])).length() > 0.05:
				moved = true
				break
	ok(moved, "路线上的行人随 update_system 产生位置移动")

	ps.update_system(0.016, station_base + Vector3(12.0, 0.0, 0.0))
	var station_spawn_ok := false
	for a in ps.get_active_summary():
		if String((a as Dictionary).get("source", "")).begins_with("station_"):
			station_spawn_ok = true
	ok(station_spawn_ok, "镜头移到老站台时刷出 station_* 来源行人，活跃 %d" % int(ps.get_stats()["active"]))

	ps.update_system(0.016, bld_base + Vector3(8.0, 0.0, 4.0))
	var landmark_spawn_ok := false
	for a in ps.get_active_summary():
		if String((a as Dictionary).get("source", "")).begins_with("landmark_"):
			landmark_spawn_ok = true
	ok(landmark_spawn_ok, "镜头移到旧楼/千禧楼附近时刷出 landmark_* 来源行人，活跃 %d" % int(ps.get_stats()["active"]))

	# 天气：材质底色/粗糙度应随湿润度变化，再恢复。
	ok(int(ps.get_stats()["materials"]) > 0, "已收集 %d 个行人 GLB 材质基准" % int(ps.get_stats()["materials"]))
	var first_ent: Dictionary = {}
	for ent in ps._material_bases.values():
		first_ent = ent as Dictionary
		break
	var base_col: Color = first_ent["color"] as Color
	ps.set_weather(1.0, 0.0, 0.0)
	var wet_col: Color = (first_ent["mat"] as StandardMaterial3D).albedo_color
	ok(wet_col.r < base_col.r - 0.005 and is_equal_approx(float(ps.get_stats()["weather"][0]), 1.0), "雨天行人材质变暗 (%.2f → %.2f)" % [base_col.r, wet_col.r])
	ps.set_weather(0.0, 0.0, 0.0)
	var dry_col: Color = (first_ent["mat"] as StandardMaterial3D).albedo_color
	ok(absf(dry_col.r - base_col.r) < 0.003, "雨停后行人材质恢复基准色")
	var expected_summary := ps.get_active_summary()

	ps.set_enabled(false)
	ok(not ps.enabled and not ps._agents_root.visible, "set_enabled(false) 隐藏行人根节点")
	ps.set_enabled(true)
	ok(ps.enabled and ps._agents_root.visible, "set_enabled(true) 恢复显示")

	var released_before := int(ps.get_stats()["released_total"])
	ps.update_system(0.016, Vector3(4200.0, 0.0, 4200.0))
	st = ps.get_stats()
	ok(int(st["active"]) == 0 and int(st["released_total"]) > released_before, "镜头远离后全部回收（active=0, released=%d）" % int(st["released_total"]))

	# 同种子复现
	var ps2 := PedestrianSystem.new()
	get_root().add_child(ps2)
	ps2.setup(field, cs, scenery, 20261217, 24)
	ps2.update_system(0.016, bld_base + Vector3(8.0, 0.0, 4.0))
	var ps3 := PedestrianSystem.new()
	get_root().add_child(ps3)
	ps3.setup(field, cs, scenery, 20261217, 24)
	ps3.update_system(0.016, bld_base + Vector3(8.0, 0.0, 4.0))
	var a0 := ps2.get_active_summary()
	var a1 := ps3.get_active_summary()
	ok(a0.size() == a1.size() and a0.size() > 0, "同种子重开对象池活跃数量一致 (%d)" % a0.size())
	var same := true
	var n := mini(a0.size(), a1.size())
	for i in n:
		var x0: Dictionary = a0[i] as Dictionary
		var x1: Dictionary = a1[i] as Dictionary
		if String(x0["variant"]) != String(x1["variant"]) or String(x0["source"]) != String(x1["source"]):
			same = false
			break
		var p0: Array = x0["pos"] as Array
		var p1: Array = x1["pos"] as Array
		if Vector3(float(p0[0]) - float(p1[0]), float(p0[1]) - float(p1[1]), float(p0[2]) - float(p1[2])).length() > 0.01:
			same = false
			break
	ok(same, "同种子同焦点刷出相同变体/来源/位置")
	ps3.queue_free()
	ps2.queue_free()
	ps.queue_free()
	scenery.queue_free()
	cs.queue_free()
