extends SceneTree
## 城乡杂物与 LOD 无头测试：godot_console.exe --headless --path . --script res://tests/clutter_tests.gd

const YardScript = preload("res://src/scenery/house_yards.gd")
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
	print("==== JHRail clutter / LOD tests ====")
	_test_materials()
	_test_factory_and_lod()
	_test_city_clutter()
	_test_yard_clutter()
	print("\n==== clutter tests: passed=%d failed=%d ====" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _tri_total(holder: Node) -> int:
	var total := 0
	for raw in holder.get_children():
		var mi := raw as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			var idx = arr[Mesh.ARRAY_INDEX]
			if idx != null:
				total += (idx as PackedInt32Array).size() / 3
			else:
				total += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return total

func _test_materials() -> void:
	print("\n[clutter/materials] 纯程序化着色器：无贴图、顶点色做旧")
	var mats := CityClutterFactory.create_materials()
	for key in ["plain", "plastic", "metal", "cloth", "ceramic"]:
		ok(mats.has(key), "材质 %s 存在" % key)
		var m := mats[key] as ShaderMaterial
		var code := m.shader.code if m != null and m.shader != null else ""
		ok(m != null and code.contains("vnoise") and code.contains("COLOR.rgb"), "%s 使用程序化噪声与顶点色" % key)
		ok(code.length() > 200 and not code.contains("sampler2D") and not code.contains("sampler2DArray"), "%s 不依赖任何贴图采样" % key)
	ok((mats["cloth"] as ShaderMaterial).shader.code.contains("cull_disabled"), "布料材质双面渲染")
	ok(float((mats["metal"] as ShaderMaterial).get_shader_parameter("metallic_base")) > 0.0, "金属材质带金属度")
	ok(CityClutterFactory.KINDS.size() == 9, "共 9 类 2000s 城乡杂物")

func _test_factory_and_lod() -> void:
	print("\n[clutter/factory] 九类杂物几何、LOD0/LOD1 分层与可见距离")
	var mats := CityClutterFactory.create_materials()
	for kind in CityClutterFactory.KINDS:
		var stats: Dictionary = {}
		var rng := RandomNumberGenerator.new(); rng.seed = hash(["clutter_test", kind])
		var h0 := Node3D.new()
		var h1 := Node3D.new()
		var b0 := CityBatch.new()
		var b1 := CityBatch.new()
		CityClutterFactory.build_lod(b0, b1, mats, Transform3D.IDENTITY, kind, rng, stats)
		var n0 := b0.commit(h0, "L0")
		var n1 := b1.commit(h1, "L1")
		var t0 := _tri_total(h0)
		var t1 := _tri_total(h1)
		print("    %-12s LOD0=%d tris (%d meshes)  LOD1=%d tris (%d meshes)" % [kind, t0, n0, t1, n1])
		ok(t0 > 0 and n0 > 0, "%s LOD0 有高细节几何（%d tris）" % [kind, t0])
		ok(t1 > 0 and n1 > 0, "%s LOD1 有几何（%d tris）" % [kind, t1])
		ok(t1 * 1.5 < t0 and t1 <= 1000, "%s 低面数只放 LOD1：%d < %d 且 ≤1000 tris" % [kind, t1, t0])
		if kind == "umbrella":
			var us := int(stats.get("clutter_stool", 0))
			var ut := int(stats.get("clutter_total", 0))
			print("    umbrella stats: ", stats)
			ok(int(stats.get("clutter_umbrella", 0)) == 1 and ut == 1 + us, "umbrella build_lod 主实例与伞下 %d 张凳统计一致" % us)
		else:
			ok(int(stats.get("clutter_" + kind, 0)) == 1 and int(stats.get("clutter_total", 0)) == 1, "%s build_lod 只统计一次实例" % kind)
		for raw in h0.get_children():
			var mi := raw as MeshInstance3D
			if mi != null:
				CityClutterFactory.apply_lod_ranges(mi, 0)
		for raw in h1.get_children():
			var mi := raw as MeshInstance3D
			if mi != null:
				CityClutterFactory.apply_lod_ranges(mi, 1)
		var l0 := h0.get_child(0) as MeshInstance3D
		var l1 := h1.get_child(0) as MeshInstance3D
		ok(is_equal_approx(l0.visibility_range_end, CityClutterFactory.LOD0_END) and l0.visibility_range_fade_mode == GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF and l0.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "%s LOD0 近景 88m 内可见且投影" % kind)
		ok(is_equal_approx(l1.visibility_range_begin, CityClutterFactory.LOD1_BEGIN) and is_equal_approx(l1.visibility_range_end, CityClutterFactory.LOD1_END) and l1.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "%s LOD1 72–420m 可见且关闭投影" % kind)
		# 同随机种子：两次构建面数一致
		var rng2 := RandomNumberGenerator.new(); rng2.seed = hash(["clutter_test", kind])
		var ha := Node3D.new(); var hb := Node3D.new()
		var ba := CityBatch.new(); var bb := CityBatch.new()
		CityClutterFactory.build_lod(ba, bb, mats, Transform3D.IDENTITY, kind, rng2, {})
		ba.commit(ha, "A"); bb.commit(hb, "B")
		ok(_tri_total(ha) == t0 and _tri_total(hb) == t1, "%s 同种子 LOD0/LOD1 几何一致" % kind)
		for n in [h0, h1, ha, hb]:
			(n as Node).free()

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
			if absf(x) > 320.0 or absf(z) > 320.0:
				continue
			var d: float = field.distance_to_track(x, z)
			var rd: float = net.distance_to_center(x, z)
			var score := minf(d, 60.0) + minf(rd, 30.0) * 1.5
			if score > best_score:
				best_score = score
				best = Vector2(x, z)
	return {"track": track, "field": field, "net": net, "center": best}

func _area(center: Vector2, style: String, id: String) -> Dictionary:
	return {"id": id, "x0": center.x - 48.0, "z0": center.y - 36.0, "x1": center.x + 48.0, "z1": center.y + 36.0, "seed": 424242, "style": style, "density": 1.0}

func _scan_clutter_nodes(root: Node) -> Dictionary:
	var out := {"lod0": 0, "lod1": 0, "ranges_ok": true}
	var stack: Array = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back() as Node
		for ch in cur.get_children():
			stack.append(ch)
		var mi := cur as MeshInstance3D
		if mi == null:
			continue
		if "_Clutter_LOD0_" in mi.name:
			out["lod0"] = int(out["lod0"]) + 1
			if not is_equal_approx(mi.visibility_range_end, 88.0) or mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
				out["ranges_ok"] = false
		elif "_Clutter_LOD1_" in mi.name:
			out["lod1"] = int(out["lod1"]) + 1
			if not is_equal_approx(mi.visibility_range_begin, 72.0) or not is_equal_approx(mi.visibility_range_end, 420.0) or mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				out["ranges_ok"] = false
	return out

func _test_city_clutter() -> void:
	print("\n[clutter/city] 城市人行道接入、边界、确定性与工地抑制")
	var ctx := _make_world()
	var field: TerrainField = ctx["field"] as TerrainField
	var net: RoadNetwork = ctx["net"] as RoadNetwork
	var center: Vector2 = ctx["center"] as Vector2
	var cs := CitySystem.new(); get_root().add_child(cs)
	cs.plan([_area(center, "auto", "clutter_city")], field, net)
	cs.build(field)
	var st := cs.get_stats()
	print("    city stats: ", st)
	var total := int(st.get("clutter_total", 0))
	var sum := 0
	var kinds_nonzero := 0
	for kind in CityClutterFactory.KINDS:
		var n := int(st.get("clutter_" + kind, 0))
		sum += n
		if n > 0:
			kinds_nonzero += 1
	ok(total >= 12, "城市区域生成杂物 %d 件" % total)
	ok(sum == total, "九类杂物分项之和 %d 等于总数 %d" % [sum, total])
	ok(kinds_nonzero >= 5, "至少 %d 类杂物实际出现" % kinds_nonzero)
	var rep: Dictionary = (st["area_reports"] as Array)[0] as Dictionary
	ok(bool(rep["inside_area"]), "加入杂物后城市网格 AABB 仍严格位于区域内")
	var nodes := _scan_clutter_nodes(cs)
	ok(int(nodes["lod0"]) > 0 and int(nodes["lod1"]) > 0, "城市提交了 LOD0(%d 网格) 与 LOD1(%d 网格)" % [int(nodes["lod0"]), int(nodes["lod1"])])
	ok(bool(nodes["ranges_ok"]), "城市全部杂物网格的可见距离与投影开关正确")
	cs.queue_free()
	# 同种子复现
	var cs2 := CitySystem.new(); get_root().add_child(cs2)
	cs2.plan([_area(center, "auto", "clutter_city")], field, net)
	cs2.build(field)
	var st2 := cs2.get_stats()
	var same := int(st2["clutter_total"]) == total
	for kind in CityClutterFactory.KINDS:
		if int(st2.get("clutter_" + kind, 0)) != int(st.get("clutter_" + kind, 0)):
			same = false
	ok(same, "同种子城市杂物数量完全复现")
	cs2.queue_free()
	# 工地风格不摆居民杂物
	var cs3 := CitySystem.new(); get_root().add_child(cs3)
	cs3.plan([_area(center, "construction", "clutter_construction")], field, net)
	cs3.build(field)
	ok(int(cs3.get_stats().get("clutter_total", -1)) == 0, "construction 工地风格不生成居民杂物")
	cs3.queue_free()

func _test_yard_clutter() -> void:
	print("\n[clutter/yard] 农家院落接入与 LOD")
	var yard := Node3D.new()
	var rng := RandomNumberGenerator.new(); rng.seed = 20261217
	var hy = YardScript.new()
	hy._build_clutter(yard, rng)
	ok(yard.has_meta("clutter_stats"), "院落写入 clutter_stats 元数据")
	var stats: Dictionary = yard.get_meta("clutter_stats") as Dictionary
	var total := int(stats.get("clutter_total", 0))
	ok(total >= 8, "院落生成 %d 件杂物" % total)
	var l0 := 0
	var l1 := 0
	var ranges_ok := true
	for raw in yard.get_children():
		var mi := raw as MeshInstance3D
		if mi == null:
			continue
		if mi.name.begins_with("YardClutter_LOD0"):
			l0 += 1
			if not is_equal_approx(mi.visibility_range_end, 58.0) or mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
				ranges_ok = false
		elif mi.name.begins_with("YardClutter_LOD1"):
			l1 += 1
			if not is_equal_approx(mi.visibility_range_begin, 42.0) or not is_equal_approx(mi.visibility_range_end, 360.0) or mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				ranges_ok = false
	ok(l0 > 0 and l1 > 0, "院落提交了 LOD0(%d 网格) 与 LOD1(%d 网格)" % [l0, l1])
	ok(ranges_ok, "院落 LOD0(≤58m 投影) / LOD1(42–360m 关闭投影) 距离正确")
	var t0 := 0
	var t1 := 0
	for raw in yard.get_children():
		var mi := raw as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var tc := 0
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			var idx = arr[Mesh.ARRAY_INDEX]
			if idx != null:
				tc += (idx as PackedInt32Array).size() / 3
			else:
				tc += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
		if mi.name.begins_with("YardClutter_LOD0"):
			t0 += tc
		elif mi.name.begins_with("YardClutter_LOD1"):
			t1 += tc
	print("    yard clutter tris: LOD0=%d LOD1=%d" % [t0, t1])
	ok(t0 > t1 and t1 > 0, "院落 LOD1 面数显著低于 LOD0")
	yard.free()
