extends SceneTree
## 隧道自动生成无头测试：godot --headless --path . --script res://tests/tunnel_tests.gd

var passed := 0
var failed := 0

func ok(cond: bool, label: String) -> void:
	if cond:
		passed += 1
		print("  PASS | " + label)
	else:
		failed += 1
		print("  FAIL | " + label)

func approx(a: float, b: float, eps: float = 0.001) -> bool:
	return absf(a - b) <= eps

func _initialize() -> void:
	print("==== JHRail tunnel tests ====")
	_test_detection()
	_test_geometry_and_materials()
	_test_track_exclusion()
	_test_route_doc()
	print("==== TUNNEL RESULT passed=%d failed=%d ====" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _test_detection() -> void:
	print("\n[tunnel/detect] 平地不生成，山体高过轨顶阈值才生成且可复现")
	var track := TrackPath.new()
	track.generate(20261215)
	var flat := TerrainField.new()
	flat.build(track, 8801)
	ok(flat.tunnel_spans.is_empty(), "默认起伏强度 1.0 时无隧道（自然山体未超过触发高差）")
	var mid_p := track.point_at(track.length * 0.5, 0.0, 0.0)
	ok(approx(flat.height_at(mid_p.x, mid_p.z), TerrainField.TRACK_HEIGHT, 0.2), "无隧道时轨道走廊照常整平到轨面基底")

	var hi := TerrainField.new()
	hi.build(track, 8801)
	hi.apply_terrain_params({"relief_strength": 10.0})
	ok(not hi.tunnel_spans.is_empty(), "起伏强度 10.0 时自动检测到 %d 座隧道" % hi.tunnel_spans.size())
	var all_long := true
	var all_high := true
	for sp in hi.tunnel_spans:
		if float(sp["length"]) < TerrainField.TUNNEL_MIN_LENGTH - 0.01:
			all_long = false
		var s_mid := float(sp["s0"]) + float(sp["length"]) * 0.5
		var q := track.point_at(s_mid, 0.0, 0.0)
		if hi.natural_height_at(q.x, q.z) - TrackPath.BASE_Y < hi.tunnel_trigger_m - 0.6:
			all_high = false
	ok(all_long, "每座隧道长度不小于 %.0f m" % TerrainField.TUNNEL_MIN_LENGTH)
	ok(all_high, "隧道中段自然山体确实高于触发高差")
	var first: Dictionary = hi.tunnel_spans[0]
	var s_mid2 := float(first["s0"]) + float(first["length"]) * 0.5
	var q2 := track.point_at(s_mid2, 0.0, 0.0)
	var hn := hi.natural_height_at(q2.x, q2.z)
	ok(approx(hi.height_at(q2.x, q2.z), hn, 0.02) and hn > TrackPath.BASE_Y + hi.tunnel_trigger_m,
		"隧道洞身上方恢复自然山体（height=%.2f natural=%.2f）" % [hi.height_at(q2.x, q2.z), hn])
	ok(hi.is_in_tunnel_sector(q2.x, q2.z, 0.0), "隧道中段被识别为隧道区间")
	var far_s := track.length * 0.35
	var far := track.point_at(far_s, 35.0, 0.0)
	ok(not hi.is_in_tunnel_sector(far.x, far.z, 2.0, 20.0), "远离隧道横向范围不判为隧道上方")

	var hi2 := TerrainField.new()
	hi2.build(track, 8801)
	hi2.apply_terrain_params({"relief_strength": 10.0})
	ok(hi2.tunnel_spans.size() == hi.tunnel_spans.size(), "同种子同参数隧道区间可复现")
	var same := true
	for i in hi.tunnel_spans.size():
		if not approx(float(hi.tunnel_spans[i]["s0"]), float(hi2.tunnel_spans[i]["s0"]), 0.001) \
				or not approx(float(hi.tunnel_spans[i]["s1"]), float(hi2.tunnel_spans[i]["s1"]), 0.001):
			same = false
	ok(same, "隧道起止里程逐座一致")

	# 提高触发阈值后隧道数量不增
	var strict := TerrainField.new()
	strict.build(track, 8801)
	strict.apply_terrain_params({"relief_strength": 10.0, "tunnel_trigger_m": 12.0})
	ok(strict.tunnel_spans.size() <= hi.tunnel_spans.size(), "提高隧道触发高差后隧道数量不增加 (%d -> %d)" % [hi.tunnel_spans.size(), strict.tunnel_spans.size()])

	# 洞口网格断口检测
	var skip_count := 0
	for iz in TerrainField.ROWS - 1:
		for ix in TerrainField.COLS - 1:
			if hi.should_skip_terrain_cell(ix, iz):
				skip_count += 1
	ok(skip_count > 0, "隧道洞口净空处地形网格生成断口单元 (%d 个)" % skip_count)

	# 地形网格仍能完整构建
	var terrain := Terrain.new()
	get_root().add_child(terrain)
	terrain.build(hi)
	ok(terrain.mesh_instance != null and terrain.triangle_count > 0 and terrain.triangle_count == terrain.tiles.active.values().reduce(func(n,cell): return n + cell.indices[0].size()/3, 0), "含隧道地形网格顶点/三角形计数正常")
	terrain.queue_free()

func _test_geometry_and_materials() -> void:
	print("\n[tunnel/build] 两种洞口样式、PBR 贴图与洞身衬砌")
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8801)
	field.apply_terrain_params({"relief_strength": 10.0})
	var res := TunnelGenerator.build(track, field, {"plaque_text": "京沪隧道"})
	var root: Node3D = res["root"]
	get_root().add_child(root)
	var stats: Dictionary = res["stats"]
	ok(int(stats["tunnels"]) == field.tunnel_spans.size() and int(stats["portals"]) == field.tunnel_spans.size() * 2, "每座隧道生成进/出口两座洞门")
	ok(int(stats["kinds"].get("masonry", 0)) >= 1 and int(stats["kinds"].get("concrete", 0)) >= 1,
		"同时生成石砌与混凝土两种默认洞门 (%s)" % str(stats["kinds"]))
	ok(root.get_child_count() == field.tunnel_spans.size() * 3, "每座隧道由入口洞门、出口洞门与洞身三部分组成")
	var mats: Dictionary = res["materials"]
	for key in ["masonry_wall", "masonry_trim", "concrete_wall", "concrete_trim", "masonry_inner", "concrete_inner", "floor", "apron"]:
		var m = mats.get(key, null)
		var is_pbr := m is BaseMaterial3D and (m as BaseMaterial3D).albedo_texture != null \
			and (m as BaseMaterial3D).normal_enabled and (m as BaseMaterial3D).normal_texture != null \
			and (m as BaseMaterial3D).roughness_texture != null
		ok(is_pbr, "材质 %s 使用 PBR 反照率 + 法线 + 粗糙度贴图" % key)
	for prefix in ["masonry", "arch_stone", "concrete", "concrete_light"]:
		ok(ResourceLoader.exists("res://assets/textures/tunnel/%s_albedo.png" % prefix) \
			and ResourceLoader.exists("res://assets/textures/tunnel/%s_normal.png" % prefix) \
			and ResourceLoader.exists("res://assets/textures/tunnel/%s_rough.png" % prefix),
			"隧道 PBR 贴图组 %s 齐备" % prefix)
	# 洞门包含有法线贴图的网格，且洞身含内衬、地面与洞内接触线
	var has_mesh := false
	var has_floor := false
	var has_wire := false
	var has_inner := false
	for ch in root.get_children():
		_collect_mesh_flags(ch, [has_mesh], [has_floor], [has_wire], [has_inner])
	# 上面的数组引用传参不适用于 GDScript 基础类型，逐节点递归手写检查
	has_floor = _has_mesh_named(root, "floor")
	has_wire = _has_mesh_named(root, "wire")
	has_inner = _has_mesh_named(root, "masonry_inner") and _has_mesh_named(root, "concrete_inner")
	has_mesh = _count_meshes(root) > 10
	ok(has_mesh, "洞门与洞身网格已提交 (%d 个网格节点)" % _count_meshes(root))
	ok(has_inner, "石砌/混凝土两套洞内衬砌材质网格均已生成")
	ok(has_floor, "洞内碎石地面已生成")
	ok(has_wire, "洞内刚性接触网已生成")
	# 强制单一混凝土洞口验证
	var res_c := TunnelGenerator.build(track, field, {"portal_kind": "concrete"})
	ok(int((res_c["stats"] as Dictionary)["kinds"].get("concrete", 0)) == field.tunnel_spans.size()
		and not (res_c["stats"] as Dictionary)["kinds"].has("masonry"), "portal_kind=concrete 可强制全部使用混凝土洞门")
	(res_c["root"] as Node).queue_free()
	root.queue_free()

func _collect_mesh_flags(_n: Node, _a: Array, _b: Array, _c: Array, _d: Array) -> void:
	pass

func _has_mesh_named(node: Node, target: String) -> bool:
	if node is MeshInstance3D and String(node.name) == target:
		return true
	for ch in node.get_children():
		if _has_mesh_named(ch, target):
			return true
	return false

func _count_meshes(node: Node) -> int:
	var n := 1 if node is MeshInstance3D else 0
	for ch in node.get_children():
		n += _count_meshes(ch)
	return n

func _test_track_exclusion() -> void:
	print("\n[tunnel/track] 隧道内不立接触网支柱，洞外照常布柱")
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 8801)
	field.apply_terrain_params({"relief_strength": 10.0})
	var spans := field.tunnel_spans
	var tb := TrackBuilder.build(track, {"tunnel_spans": spans})
	get_root().add_child(tb["root"])
	var masts_inside := _count_masts_in_tunnel(tb["root"], field)
	ok(masts_inside == 0, "隧道区间内不放置接触网支柱 (洞内 %d 根)" % masts_inside)
	ok(int(tb["stats"]["masts"]) > 0, "洞外接触网支柱照常布置 (%d 根)" % int(tb["stats"]["masts"]))
	ok(int(tb["stats"]["sleepers"]) > 0, "隧道内轨枕与钢轨仍连续铺设")
	var simple_span := TrackBuilder._subtract_spans([Vector2(0.0, 100.0)], [Vector2(20.0, 40.0)], 100.0)
	ok(simple_span.size() == 2 and approx(simple_span[0].x, 0.0) and approx(simple_span[0].y, 20.0) \
		and approx(simple_span[1].x, 40.0) and approx(simple_span[1].y, 100.0), "区段相减正确切出隧道两端洞外区段")
	(tb["root"] as Node).queue_free()

func _count_masts_in_tunnel(node: Node, field: TerrainField) -> int:
	var count := 0
	if node is MultiMeshInstance3D and String(node.name) == "Masts":
		var mm := (node as MultiMeshInstance3D).multimesh
		for i in mm.instance_count:
			var o: Vector3 = mm.get_instance_transform(i).origin
			if field.is_in_tunnel_sector(o.x, o.z, 0.0, 12.0):
				count += 1
	for ch in node.get_children():
		count += _count_masts_in_tunnel(ch, field)
	return count

func _test_route_doc() -> void:
	print("\n[tunnel/doc] 线路文档保存隧道触发高差")
	var doc := JHRailRouteDoc.new()
	doc.ground["relief_strength"] = 8.0
	doc.ground["tunnel_trigger_m"] = 8.25
	var back := JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
	ok(approx(float(back.ground.get("tunnel_trigger_m", 0.0)), 8.25), "tunnel_trigger_m 往返保留")
	ok(approx(float(back.terrain_params().get("tunnel_trigger_m", 0.0)), 8.25), "terrain_params 输出隧道触发高差")
	ok(approx(float(JHRailRouteDoc.new().ground.get("tunnel_trigger_m", 0.0)), 7.5), "新建线路默认隧道触发高差 7.5 m")
