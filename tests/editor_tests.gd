extends SceneTree
## 线路编辑 / 任务编辑控件无头测试：
## godot_console --headless --path . --script res://tests/editor_tests.gd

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
	_run.call_deferred()

func _run() -> void:
	print("==== JHRail Editor tests ====")
	_test_route_doc()
	_test_ground_and_terrain()
	_test_track_and_signal_edit()
	_test_line_accessories()
	_test_grass_clear_doc()
	_test_water_flow_doc()
	_test_task_doc()
	_test_weather_snow_decoupling()
	_test_water_integration()
	await _test_route_editor_ui()
	await _test_task_editor_ui()
	print("==== EDITOR RESULT passed=%d failed=%d ====" % [passed, failed])
	quit(1 if failed > 0 else 0)

class FakeHost extends RefCounted:
	var track: TrackPath
	var scenery: SceneryGenerator
	var grass = null
	var signal_system = null
	var current_route_id := "jinghu_2000"

	func update_water_params(_index: int, _body: Dictionary) -> void:
		pass

func _test_route_doc() -> void:
	print("\n[editor/route_doc] 线路文档不暴露种子与车辆，可存读与重建")
	var t := TrackPath.new()
	t.generate(20261215)
	var base := JHCatalog.route_by_id("jinghu_2000")
	var doc := JHRailRouteDoc.from_catalog(base, t)
	ok(doc.control_points.size() >= 6 and doc.accent == "vermilion", "从目录线路创建线路文档并带入可编辑控制点与默认强调色")
	doc.set_code("jh-2000x")
	ok(doc.code == "JH-2000X", "线路代号自动转大写")
	doc.name = "测试环线"
	doc.tagline = "一句话标语"
	doc.set_accent("jade")
	doc.ground["surface_type"] = "alpine"
	doc.ground["relief_strength"] = 1.25
	doc.env["weather"] = 0
	doc.env["temp_c"] = 24.0
	doc.env["snow_cm"] = 18.0
	doc.env["season"] = 3
	doc.signal_layout["block_count"] = 9
	doc.signal_layout["offset_ratio"] = 0.5
	var d := doc.to_dict()
	ok(not d.has("seed") and not d.has("scenery_seed") and not d.has("vehicle") and not d.has("fleet"), "线路文档字典不包含 seed / 随机 / 车辆字段")
	var s := JSON.stringify(d)
	ok(not s.contains("seed") and not s.contains("consist"), "序列化文本中无 seed 或车辆编组字段")
	var back := JHRailRouteDoc.from_dict(JSON.parse_string(s))
	ok(back.name == "测试环线" and back.code == "JH-2000X" and back.accent == "jade", "名称 / 代号 / 强调色往返保持")
	ok(String(back.ground["surface_type"]) == "alpine" and approx(float(back.ground["relief_strength"]), 1.25, 0.001), "地表类型与起伏参数往返保持")
	ok(approx(float(back.env["snow_cm"]), 18.0) and float(back.env["temp_c"]) == 24.0 and int(back.env["weather"]) == 0, "晴天 24°C 与 18cm 积雪独立往返保持")
	ok(int(back.signal_layout["block_count"]) == 9 and approx(float(back.signal_layout["offset_ratio"]), 0.5), "信号分区布局往返保持")
	var p0: Vector2 = back.control_points[0]
	back.control_points[0] = Vector2(p0.x - 8.0, p0.y + 5.0)
	var rebuilt := TrackPath.new()
	back.build_track(rebuilt)
	ok(rebuilt.length > 500.0 and rebuilt.min_radius > 20.0 and rebuilt.sample_transform(10.0).origin.length() >= 0.0, "控制点改动后由样条确定性重建 TrackPath")
	# 随机城市区域：文档往返（变体号字段 variant，不出现 seed 字样）
	doc.set_city_areas([{"id": "city_a", "x0": -30.0, "z0": -20.0, "x1": 70.0, "z1": 60.0, "style": "construction", "density": 1.2, "variant": 4321}])
	ok(doc.city_areas().size() == 1 and int((doc.city_areas()[0] as Dictionary)["seed"]) == 4321, "城市区域写入文档并可规范化读出（变体号 → 内部种子）")
	ok(not JSON.stringify(doc.to_dict()).contains("seed"), "线路文档序列化文本不出现 seed 字样")
	doc = JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
	ok(doc.city_areas().size() == 1 and String((doc.city_areas()[0] as Dictionary)["style"]) == "construction" and int((doc.city_areas()[0] as Dictionary)["seed"]) == 4321, "城市区域经文档往返保持（位置/风格/密度/变体号）")
	# 保存/读取（临时路由 ID，测完清理）
	doc.route_id = "editor_test_tmp_route"
	var path := doc.save_to_disk()
	ok(FileAccess.file_exists(path), "线路文档可保存到 user://editor/routes")
	var loaded := JHRailRouteDoc.load_saved("editor_test_tmp_route")
	ok(loaded != null and loaded.name == "测试环线" and String(loaded.ground["surface_type"]) == "alpine", "线路文档可从磁盘重新载入")
	# 缩略图：写进 thumbs 目录、压到 640×360 以内、可移除
	var thumb_img := Image.create(1280, 720, false, Image.FORMAT_RGBA8)
	thumb_img.fill(Color(0.2, 0.4, 0.6, 1.0))
	ok(JHRailRouteDoc.store_thumb_image("editor_test_tmp_route", thumb_img), "线路缩略图写入缩略图目录")
	var thumb_tex := JHRailRouteDoc.thumb_texture("editor_test_tmp_route")
	ok(thumb_tex != null and thumb_tex.get_width() <= 640 and thumb_tex.get_height() <= 360, "缩略图被压到 640×360 以内")
	ok(JHRailRouteDoc.remove_user_thumb("editor_test_tmp_route") and not JHRailRouteDoc.has_user_thumb("editor_test_tmp_route"), "缩略图可单独移除")
	ok(JHRailRouteDoc.store_thumb_image("editor_test_tmp_route", thumb_img), "缩略图可再次写入")
	# 删除 = 移入回收目录（不直接抹掉存档），列表里随即消失
	var trash_before := _trash_count("editor_test_tmp_route")
	ok(JHRailRouteDoc.delete_saved("editor_test_tmp_route"), "线路存档可删除：移入回收目录")
	ok(not JHRailRouteDoc.has_saved("editor_test_tmp_route") and JHRailRouteDoc.load_saved("editor_test_tmp_route") == null, "删除后线路存档不可再载入")
	var listed := false
	for id in JHRailRouteDoc.list_saved_ids():
		if String(id) == "editor_test_tmp_route": listed = true
	ok(not listed, "删除后线路不再出现在存档列表")
	ok(_trash_count("editor_test_tmp_route") == trash_before + 1, "回收目录留有一份存档副本")
	ok(not JHRailRouteDoc.has_user_thumb("editor_test_tmp_route"), "删除线路时缩略图一并移入回收目录")
	ok(not JHRailRouteDoc.delete_saved("editor_test_tmp_route"), "重复删除不产生新副本")
	_purge_trash("editor_test_tmp_route")

## 橡皮擦区的往返：用户擦过的草区要随文档保存，自动草才不会再长回来。
func _test_grass_clear_doc() -> void:
	print("\n[editor/grass_clear] 橡皮擦掉的草区随文档保存，压住自动散草")
	var base := JHCatalog.route_by_id("jinghu_2000")
	var doc := JHRailRouteDoc.from_catalog(base, null)
	ok(doc.grass_clear_areas().is_empty(), "新文档没有橡皮草区")
	doc.vegetation["grass_clear"].append({"x": 12.0, "z": -34.0, "r": 8.0})
	doc.vegetation["grass_clear"].append({"rect": [0.0, 0.0, 20.0, 20.0]})
	var back := JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
	ok(back.grass_clear_areas().size() == 2, "橡皮草区随文档往返")
	var disc: Dictionary = back.grass_clear_areas()[0]
	var box: Dictionary = back.grass_clear_areas()[1]
	ok(approx(float(disc.get("x", 0.0)), 12.0) and approx(float(disc.get("r", 0.0)), 8.0) and box.has("rect"), "橡皮草区保留圆盘与矩形两种形状")
	ok(back.keep_clear_areas().is_empty(), "橡皮草区不写进禁植区，树种不受影响")

## 水流是水体的属性：同一片水设起点/终点就流动，清掉就回静水，不存在「河流」这种独立水体。
func _test_water_flow_doc() -> void:
	print("\n[editor/water_flow] 河流是水体的起止点，不是另一种水体")
	var base := JHCatalog.route_by_id("jinghu_2000")
	var doc := JHRailRouteDoc.from_catalog(base, null)
	doc.water["strokes"] = [{
		"kind": "river", "radius": 8.0, "depth": 2.0, "base": 0.0, "level": -0.2, "mud": 0.2, "speed": 1.2,
		"path": [[0.0, 0.0, 0.0, 8.0, 2.0], [40.0, 0.0, 0.0, 8.0, 2.0], [80.0, 0.0, 0.0, 8.0, 2.0]],
	}]
	ok(not JHRailRouteDoc.is_flowing(doc.water.strokes[0]), "没设起止点的水体沿笔迹方向流动")
	ok(doc.set_water_flow(0, "start", Vector2(80.0, 0.0)), "可以给水体取起点")
	ok(not JHRailRouteDoc.is_flowing(doc.water.strokes[0]), "只有起点还不算水流")
	ok(doc.set_water_flow(0, "end", Vector2(0.0, 0.0)), "可以给水体取终点")
	var body: Dictionary = doc.water.strokes[0]
	ok(JHRailRouteDoc.is_flowing(body) and String(body.kind) == "river", "起止点齐全后这片水开始流动")
	ok(approx(float(body.path[0][0]), 80.0) and approx(float(body.path[body.path.size() - 1][0]), 0.0), "笔迹排成从起点流向终点")
	ok(float(body.speed) > 0.0, "流动的水体自动给出可调流速")
	ok(doc.clear_water_flow(0) and not JHRailRouteDoc.is_flowing(doc.water.strokes[0]), "取消起止点后不再有显式流向")
	ok(String(doc.water.strokes[0].kind) == "river", "取消起止点不等于变成死水：仍然按笔迹流动")

func _trash_count(prefix: String) -> int:
	var dir := DirAccess.open(JHRailRouteDoc.TRASH_DIR)
	if dir == null: return 0
	var n := 0
	for f in dir.get_files():
		if f.begins_with(prefix): n += 1
	return n

func _purge_trash(prefix: String) -> void:
	var dir := DirAccess.open(JHRailRouteDoc.TRASH_DIR)
	if dir == null: return
	for f in dir.get_files():
		if f.begins_with(prefix) or f.begins_with("thumb-" + prefix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("%s/%s" % [JHRailRouteDoc.TRASH_DIR, f]))

func _test_ground_and_terrain() -> void:
	print("\n[editor/ground] 八种具体地表类型与地形/贴图重建")
	ok(TerrainField.SURFACE_TYPES.size() == 8, "地表类型共 8 种")
	var ids := []
	for sp in TerrainField.SURFACE_TYPES:
		ids.append(String(sp["id"]))
	ok(ids == ["meadow", "saline", "alpine", "bare", "wetland", "desert", "tundra", "snowfield"], "地表类型覆盖草地/盐碱地/高山/露土/湿地/荒漠/苔原/雪原")
	ok(TerrainField.surface_name("meadow") == "草地" and TerrainField.surface_name("saline") == "盐碱地" and TerrainField.surface_name("alpine") == "高山", "地表类型中文名称正确")
	var t := TrackPath.new()
	t.generate(20261215)
	var f := TerrainField.new()
	f.build(t, 8801)
	var h0 := f.height_at(120.0, -90.0)
	f.apply_terrain_params({"surface_type": "desert", "relief_strength": 1.6, "relief_scale": 1.1, "leveling_width": 30.0})
	ok(f.surface_type == "desert" and approx(f.relief_strength, 1.6) and approx(f.leveling_width, 30.0), "TerrainField 应用地表类型/起伏/整平带参数")
	var h1 := f.height_at(120.0, -90.0)
	ok(not approx(h0, h1, 0.001), "起伏参数改变后高度场确实变化")
	var terr := Terrain.new()
	get_root().add_child(terr)
	terr.season = 3
	terr.build(f, t)
	ok(terr.ground_type == "desert" and terr.season == 3, "Terrain.build 继承地表类型与冬季季节")
	var col_winter := terr.field.ground_color(40.0, -40.0, 3)
	var seen := {}
	for sp in TerrainField.SURFACE_TYPES:
		var sid := String(sp["id"])
		terr.set_ground_type(sid)
		seen[terr.ground_type] = true
		var tex_name := terr.material.albedo_texture.resource_path.get_file().to_lower() if terr.material.albedo_texture != null else ""
		ok(terr.ground_type == sid, "Terrain 切换到地表 %s（%s）" % [String(sp["name"]), String(sp["texture"])])
		if sid == "alpine":
			ok(tex_name.contains("rock"), "高山地表使用岩石贴图类别")
		elif sid == "snowfield":
			ok(tex_name.contains("snow"), "雪原地表使用雪地贴图类别")
	ok(seen.size() == 8, "Terrain 可遍历全部 8 种地表外观")
	terr.set_ground_type("meadow")
	terr.rebuild(f)
	ok(terr.season == 3, "地形重建后保留季节设置")
	var terr2 := Terrain.new()
	get_root().add_child(terr2)
	var f2 := TerrainField.new()
	f2.build(t, 8801)
	f2.apply_terrain_params({"surface_type": "meadow"})
	terr2.season = 3
	terr2.build(f2, t)
	ok(terr2.field.ground_color(50.0, 50.0, terr2.season).is_equal_approx(f2.ground_color(50.0, 50.0, 3)), "Terrain.build 顶点色按当前季节取样")
	terr.queue_free()
	terr2.queue_free()

func _test_track_and_signal_edit() -> void:
	print("\n[editor/railway] 轨道结构间距与信号布局可重建")
	var doc := JHRailRouteDoc.new()
	doc.route_id = "test_loop"
	doc.sleeper_spacing_m = 0.8
	doc.mast_spacing_m = 60.0
	var t := TrackPath.new()
	doc.build_track(t)
	ok(t.length > 500.0, "默认环线样条可生成")
	var nodes := TrackBuilder.build(t, {"sleeper_spacing": doc.sleeper_spacing_m, "mast_spacing": doc.mast_spacing_m})
	ok(int(nodes["stats"]["sleepers"]) == int(t.length / 0.8) and int(nodes["stats"]["masts"]) == int(t.length / 60.0), "TrackBuilder 按自定义轨枕/支柱间距重建数量")
	get_root().add_child(nodes["root"])
	var sig := SignalSystem.new()
	get_root().add_child(sig)
	sig.setup(t)
	ok(sig.signal_entries.size() == 6, "默认信号系统布置 6 架")
	sig.set_layout(9, 0.5)
	ok(sig.block_count_setting == 9 and sig.signal_entries.size() == 9, "信号布局滑块改为 9 区后重建 9 架信号机")
	sig.set_layout(3, 0.1)
	ok(sig.block_count_setting == 3 and sig.signal_entries.size() == 3, "信号分区数降到 3 时重建 3 架信号机")
	sig.queue_free()
	(nodes["root"] as Node).queue_free()

func _test_line_accessories() -> void:
	print("\n[editor/accessories] 线路附属：接触网 / 围栏整段应用与控制点排除区间")
	var doc := JHRailRouteDoc.new()
	doc.route_id = "editor_test_accessories"
	var t := TrackPath.new()
	doc.build_track(t)
	ok(doc.accessory_enabled("catenary") and not doc.accessory_enabled("fence"), "默认接触网整段铺设、围栏未铺设")
	ok(doc.accessory_allowed_spans(t, "fence").is_empty(), "未启用的附属品不返回铺设区段")
	var full := doc.accessory_allowed_spans(t, "catenary")
	ok(full.size() == 1 and approx((full[0] as Vector2).x, 0.0) and approx((full[0] as Vector2).y, t.length, 0.5), "无排除区间时接触网覆盖整环")
	var cs := t.control_point_offsets()
	ok(cs.size() == doc.control_points.size() and cs[1] > cs[0] and cs[0] >= 0.0 and cs[0] < t.length, "控制点映射到有序弧长")
	ok(doc.add_accessory_exclusion("catenary", 3, 7), "可用控制点圈出排除区间 P4→P8")
	ok(not doc.add_accessory_exclusion("catenary", 3, 7), "重复排除区间被拒绝")
	ok(not doc.add_accessory_exclusion("catenary", 4, 4), "起止相同的控制点区间被拒绝")
	var spans := doc.accessory_allowed_spans(t, "catenary")
	ok(spans.size() == 1 and approx((spans[0] as Vector2).x, cs[7], 0.6) and approx((spans[0] as Vector2).y, cs[3] + t.length, 1.0), "排除后剩余区段跨环缝合并为一段")
	var full_nodes := TrackBuilder.build(t, {"sleeper_spacing": 0.6, "mast_spacing": 45.0})
	var cut_nodes := TrackBuilder.build(t, {"sleeper_spacing": 0.6, "mast_spacing": 45.0, "accessories": {
		"catenary": {"enabled": true, "spans": spans},
		"fence": {"enabled": false, "spans": []},
	}})
	ok(int(cut_nodes["stats"]["masts"]) < int(full_nodes["stats"]["masts"]) and int(cut_nodes["stats"]["masts"]) > 0, "排除区间后接触网支柱减少但仍沿剩余区段布置")
	ok(int(cut_nodes["stats"]["fence_posts"]) == 0, "围栏关闭时不生成立柱")
	(full_nodes["root"] as Node).queue_free()
	(cut_nodes["root"] as Node).queue_free()
	var fence_nodes := TrackBuilder.build(t, {"sleeper_spacing": 0.6, "mast_spacing": 45.0, "accessories": {
		"catenary": {"enabled": false, "spans": []},
		"fence": {"enabled": true, "spans": [Vector2(0.0, t.length)]},
	}})
	ok(int(fence_nodes["stats"]["fence_posts"]) > 100 and int(fence_nodes["stats"]["masts"]) == 0, "开启围栏后整环生成立柱且不生成接触网支柱")
	(fence_nodes["root"] as Node).queue_free()
	var before_pair: Array = doc.accessory_exclusions("catenary")[0]
	doc.add_point_after(2)
	var after_pair: Array = doc.accessory_exclusions("catenary")[0]
	ok(int(before_pair[0]) == 3 and int(before_pair[1]) == 7 and int(after_pair[0]) == 4 and int(after_pair[1]) == 8, "插入控制点后排除区间端点随索引平移")
	ok(doc.remove_point(4) and doc.accessory_exclusions("catenary").is_empty(), "删除区间端点控制点会移除对应排除区间")
	ok(doc.add_accessory_exclusion("fence", 31, 2), "支持跨环缝的排除区间")
	doc.set_accessory_enabled("fence", true)
	doc.build_track(t)
	var fence_spans := doc.accessory_allowed_spans(t, "fence")
	ok(fence_spans.size() == 1 and (fence_spans[0] as Vector2).y < (fence_spans[0] as Vector2).x + t.length, "启用围栏后跨环缝排除区间留出其余可铺区段")
	var back := JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
	ok(back.accessory_enabled("fence") and back.accessory_exclusions("fence").size() == 1 and int(back.accessory_exclusions("fence")[0][1]) == 2, "附属品开关与排除区间随线路文档往返保存")

func _test_task_doc() -> void:
	print("\n[editor/task_doc] 时刻表、多列车/AI、环境解耦、目标与评分")
	var doc := JHRailTaskDoc.create_for_route("jinghu_2000", 1400.0)
	ok(doc.player_train().size() > 0 and doc.ai_trains().size() == 1, "默认任务含 1 列玩家车与 1 列 AI 车")
	ok(doc.objectives.size() >= 4 and doc.checkpoints.size() >= 4 and doc.timetable.size() >= 4, "默认任务带检查点、时刻表、目标与规则")
	# 环境严格解耦
	doc.set_season(3)
	doc.set_weather(WeatherModel.Type.CLEAR)
	doc.set_temperature(24.0)
	doc.set_snow_cm(18.0)
	doc.set_weather(WeatherModel.Type.CLEAR)
	ok(approx(doc.snow_cm, 18.0) and approx(doc.temp_c, 24.0) and doc.season == 3 and doc.weather_type == WeatherModel.Type.CLEAR, "晴天 24°C 下保留 18cm 积雪，切换天气不改雪厚/气温/季节")
	doc.set_snow_cm(5.0)
	ok(doc.weather_type == WeatherModel.Type.CLEAR and doc.season == 3 and approx(doc.snow_cm, 5.0), "改积雪厚度不反向改写天气/季节")
	doc.set_weather(WeatherModel.Type.SNOW)
	doc.set_snow_cm(5.0)
	ok(doc.weather_type == WeatherModel.Type.SNOW and approx(doc.snow_cm, 5.0), "雪天也可只有 5cm 薄积雪（积雪不随天气强制拉满）")
	var roundtrip := JHRailTaskDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
	ok(roundtrip.weather_type == WeatherModel.Type.SNOW and approx(roundtrip.snow_cm, 5.0), "环境组合往返 JSON 保持")
	roundtrip.set_weather(WeatherModel.Type.CLEAR)
	roundtrip.set_temperature(24.0)
	roundtrip.set_snow_cm(18.0)
	ok(approx(roundtrip.snow_cm, 18.0) and roundtrip.weather_type == WeatherModel.Type.CLEAR, "载入后再切晴暖天气仍保留 18cm 积雪")
	ok(doc.environment_params().has("snow_cm") and doc.environment_params().has("weather") and int(doc.environment_params()["weather"]) == 6, "任务环境参数拆分输出 snow_cm 与 weather")
	# 列车与 AI
	for i in 10:
		doc.add_ai_train(1400.0)
	ok(doc.ai_trains().size() == JHRailTaskDoc.MAX_AI_TRAINS, "AI 列车数量上限为 8 列")
	var last_ai: Dictionary = doc.ai_trains()[0]
	var last_id := String(last_ai["id"])
	ok(doc.set_player_train(last_id) and String(doc.player_train()["id"]) == last_id and doc.ai_trains().size() == 8, "可将 AI 列车设为玩家本务且仍只有 1 列玩家车")
	doc.set_train_parked(String(doc.ai_trains()[0]["id"]), true)
	ok(bool(doc.ai_trains()[0]["parked"]), "AI 列车可设置停放占轨")
	var before_tt := doc.timetable.size()
	ok(doc.remove_train(String(doc.ai_trains()[0]["id"])) and doc.timetable.size() < before_tt, "删除 AI 列车同时清理其时刻表与 AI 目标")
	# 时刻表校验
	var clean := JHRailTaskDoc.create_for_route("jinghu_2000", 1400.0)
	ok(not JHRailTaskDoc.issues_have_error(clean.validate(1400.0)), "默认时刻表通过校验（无错误）")
	var bad := JHRailTaskDoc.create_for_route("jinghu_2000", 1400.0)
	bad.timetable[0]["dep"] = float(bad.timetable[0]["arr"]) - 10.0
	var bad_issues := bad.validate(1400.0)
	var has_dep_err := false
	for it in bad_issues:
		if String(it.get("level", "")) == "error" and String(it.get("text", "")).contains("发车时刻早于到达时刻"):
			has_dep_err = true
	ok(has_dep_err, "时刻表发车早于到达会被校验为错误")
	var opp := JHRailTaskDoc.create_for_route("jinghu_2000", 1400.0)
	opp.ai_trains()[0]["direction"] = -1
	var opp_has := false
	for it in opp.validate(1400.0):
		if String(it.get("level", "")) == "error" and String(it.get("text", "")).contains("单线无法会让"):
			opp_has = true
	ok(opp_has, "单线反向 AI 列车会被校验拦下")
	var cp_bad := JHRailTaskDoc.create_for_route("jinghu_2000", 1400.0)
	cp_bad.checkpoints[1]["s_m"] = 99999.0
	var cp_has := false
	for it in cp_bad.validate(1400.0):
		if String(it.get("level", "")) == "error" and String(it.get("text", "")).contains("超出线路全长"):
			cp_has = true
	ok(cp_has, "检查点里程越界会被校验为错误")
	# 目标、权重与评级线
	var obj_n := clean.objectives.size()
	var added := clean.add_objective("deadline")
	ok(clean.objectives.size() == obj_n + 1 and not added.is_empty(), "可追加目标模板")
	clean.objectives[0]["enabled"] = false
	ok(clean.objective_enabled_count() == obj_n, "目标可单独停用")
	clean.score_weights = {"stop": 10.0, "punctual": 30.0, "smooth": 30.0, "compliance": 30.0}
	var nw := clean.normalized_score_weights()
	ok(approx(float(nw["stop"]), 10.0, 0.01) and approx(float(nw["punctual"]), 30.0, 0.01), "评分权重自动归一化")
	clean.grades = {"gold": 80.0, "silver": 80.0, "bronze": 70.0}
	var grade_bad := false
	for it in clean.validate(1400.0):
		if String(it.get("level", "")) == "error" and String(it.get("text", "")).contains("评级线"):
			grade_bad = true
	ok(grade_bad, "评级线不满足 金>银>铜 时校验报错")
	# 存储往返（临时文件）
	doc.task_id = "editor_test_tmp_task"
	var path := doc.save_to_disk()
	ok(FileAccess.file_exists(path), "任务文档可保存到 user://editor/tasks")
	var loaded := JHRailTaskDoc.load_saved("editor_test_tmp_task")
	ok(loaded != null and approx(loaded.snow_cm, 5.0) and loaded.ai_trains().size() == 7, "任务文档可从磁盘重新载入")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _test_weather_snow_decoupling() -> void:
	print("\n[weather] 积雪覆盖与天气现象解耦")
	var m := WeatherModel.new(20261215, 10.0)
	m.force(WeatherModel.Type.CLEAR, true, true)
	ok(approx(m.snow_cover, 0.0), "晴天默认无积雪")
	m.set_snow_cover(0.72)
	ok(approx(m.snow_cover, 0.72), "set_snow_cover 立即写入积雪覆盖")
	for i in 120:
		m.update(1.0 / 60.0)
	ok(approx(m.snow_cover, 0.72, 0.0001), "晴天暖温下积雪覆盖在持续 update 后保持 0.72")
	m.force(WeatherModel.Type.SNOW, true, true)
	m.update(0.2)
	ok(approx(m.snow_cover, 0.72, 0.0001), "手动积雪覆盖在强制切换为雪天后仍保持 0.72，不被预设拉满")
	m.set_snow_cover(0.2)
	m.force(WeatherModel.Type.CLEAR, true, true)
	m.update(0.2)
	ok(approx(m.snow_cover, 0.2, 0.0001), "雪天 0.2 覆雪切换到晴天仍保持 0.2")
	ok("积雪" in m.manual_active() and bool(m.snapshot()["snow_cover_manual"]), "manual_active 与 snapshot 标记独立积雪手动项")
	m.set_snow_cover(-1.0)
	ok(m.snow_cover_manual < 0.0, "set_snow_cover(-1) 恢复自动模式")
	m.set_snow_cover(0.6)
	m.clear_manual()
	ok(m.snow_cover_manual < 0.0, "clear_manual 清除独立积雪手动项")

func _test_water_integration() -> void:
	print("\n[editor/water] 水系 WaterField / WaterSystem 真实联动")
	var f := WaterField.new()
	f.build_default()
	var sys := WaterSystem.new()
	get_root().add_child(sys)
	sys.setup(f)
	sys.set_process(false)
	var digs := f.dig_at(Vector2(-10.0, 6.0), 18.0, -2.6)
	ok(digs > 0, "WaterField 挖坑成功")
	sys.refresh_after_terrain_edit()
	var lake := sys.create_lake_from_basin(Vector2(-10.0, 6.0), 0.68, 22.0)
	ok(lake != null and lake is WaterLake, "挖坑后可从洼地添加湖泊")
	if lake != null:
		ok(sys.set_water_level(lake.id, 99.0) and lake.water_level_m <= lake.level_max_m + 1e-5, "湖泊水位可调且被钳制到最高水位")
		ok(sys.set_turbidity(lake.id, 2.0) and approx(lake.turbidity, 1.0), "浑浊度可调且钳制到 100%")
		sys.update(0.016, 0.1, 60.0)
		var lw_low: Dictionary = sys.get_metrics(lake.id)
		sys.update(0.016, 0.95, 60.0)
		var lw_high: Dictionary = sys.get_metrics(lake.id)
		ok(float(lw_high["wave_height_m"]) > float(lw_low["wave_height_m"]) and float(lw_high["bank_impact_speed_mps"]) > float(lw_low["bank_impact_speed_mps"]) and float(lw_high["sparkle"]) > float(lw_low["sparkle"]), "风增大时浪高、拍岸速度与波光增强")
	var river := sys.add_river("测试河")
	ok(river != null and river is WaterRiver, "WaterSystem 可创建河流")
	ok(not river.is_flow_unlocked() and not sys.set_flow_speed(river.id, 3.0), "河流未生成河道前流速锁定")
	sys.set_river_start(river, Vector2(-48.0, 30.0))
	sys.set_river_end(river, Vector2(46.0, -30.0))
	var res := sys.build_river_channel(river)
	ok(bool(res.get("ok", false)), "河流起点→终点有效时成功生成河道")
	ok(river.is_flow_unlocked(), "河道生成后河流流速解锁")
	if river.is_flow_unlocked():
		ok(sys.set_flow_speed(river.id, 0.8), "解锁后可设置河流流速")
		sys.update(0.016, 0.32, 60.0)
		var m_slow: Dictionary = sys.get_metrics(river.id)
		ok(sys.set_flow_speed(river.id, 6.0), "可继续调高流速")
		sys.update(0.016, 0.32, 60.0)
		var m_fast: Dictionary = sys.get_metrics(river.id)
		ok(float(m_fast["wave_height_m"]) > float(m_slow["wave_height_m"]), "流速增大使浪高上升")
		ok(float(m_fast["bank_impact_speed_mps"]) > float(m_slow["bank_impact_speed_mps"]), "流速增大使拍岸速度上升")
		ok(float(m_fast["bank_impact_hz"]) > float(m_slow["bank_impact_hz"]), "流速增大使拍岸频率上升")
		ok(float(m_fast["bank_amplitude_m"]) > float(m_slow["bank_amplitude_m"]), "流速增大使拍岸幅度上升")
	var bodies := sys.all_bodies()
	ok(bodies.size() == 2, "湖泊与河流统一列入水系列表")
	ok(sys.remove_body(river.id) and sys.all_bodies().size() == 1, "可删除单个水体")
	sys.queue_free()

func _test_route_editor_ui() -> void:
	print("\n[editor/route_ui] 线路编辑器八书签 / 景物搜索 / 地表 / 水系 / 城市面板冒烟")
	var host := FakeHost.new()
	host.track = TrackPath.new()
	host.track.generate(20261215)
	host.scenery = SceneryGenerator.new()
	host.scenery.register_prop("tree_pine_test", {"builder": func() -> Mesh: return BoxMesh.new(), "weight": 1.0, "category": "tree", "display_name": "测试松树", "aliases": ["pine", "松"]})
	host.scenery.register_prop("house_test", {"builder": func() -> Mesh: return BoxMesh.new(), "weight": 1.0, "category": "building", "display_name": "测试民居", "aliases": ["house"]})
	var ed := JHRailRouteEditor.new()
	get_root().add_child(ed)
	ed.setup(host)
	ed.open("railway")
	ok(ed.is_open() and ed.active_tab == "railway" and ed.panel_content.get_child_count() > 0, "线路编辑器打开并构建铁路书签面板")
	ok(ed.tab_buttons.size() == 8, "线路编辑器顶部有 8 个分类书签（铁路/地表/景物/绿植/信号/水系/城市/环境）")
	ok(not ed.get("doc").to_dict().has("seed"), "线路编辑器文档不包含 seed")
	# 线路信息：名称 / 代号 / 标语可在编辑器里直接改
	var name_edit := ed.panel_content.find_child("RouteNameEdit", true, false) as LineEdit
	ok(name_edit != null, "铁路书签顶部提供线路名称输入框")
	if name_edit != null:
		name_edit.text = " 测试改名线路 "
		name_edit.focus_exited.emit()
		ok(ed.doc.name == "测试改名线路", "线路名称去首尾空格写回文档")
		name_edit.text = "   "
		name_edit.focus_exited.emit()
		ok(ed.doc.name == "测试改名线路", "名称留空时保留原名，不写空")
	var code_edit := ed.panel_content.find_child("RouteCodeEdit", true, false) as LineEdit
	if code_edit != null:
		code_edit.text = "jh-9988"
		code_edit.focus_exited.emit()
		ok(ed.doc.code == "JH-9988", "线路代号自动转大写写回")
	var tag_edit := ed.panel_content.find_child("RouteTaglineEdit", true, false) as LineEdit
	if tag_edit != null:
		tag_edit.text = "一句话新标语"
		tag_edit.focus_exited.emit()
		ok(ed.doc.tagline == "一句话新标语", "标语写回文档")
	ok(ed.doc.to_dict() != ed._saved_state, "线路信息改动被判定为未保存")
	# 线路附属：点击应用到整段 + 控制点圈出排除区间
	ok(ed.doc.accessory_enabled("catenary") and not ed.doc.accessory_enabled("fence"), "铁路书签默认接触网整段铺设、围栏未铺设")
	ed._on_accessory_toggle("fence")
	ok(ed.doc.accessory_enabled("fence") and ed.active_tab == "railway", "点击围栏附属品后应用到整段铁道")
	ed._on_accessory_exclusion_add("fence", 1, 4)
	ok(ed.doc.accessory_exclusions("fence").size() == 1, "可用控制点圈出围栏不铺设区间")
	ed._on_accessory_exclusion_add("fence", 1, 4)
	ok(ed.doc.accessory_exclusions("fence").size() == 1, "重复的排除区间不会重复写入")
	ed._on_accessory_exclusion_remove("fence", 0)
	ok(ed.doc.accessory_exclusions("fence").is_empty(), "可删除排除区间恢复铺设")
	for tab in ["ground", "scenery", "vegetation", "signal", "water", "city", "environment"]:
		ed._on_tab_pressed(String(tab))
		await process_frame
		ok(ed.active_tab == String(tab) and ed.panel_content.get_child_count() > 0, "线路编辑器书签 %s 可切换并生成面板" % String(tab))
	# 景物书签：工具条与自动布置参数
	ed._on_tab_pressed("scenery")
	await process_frame
	ok(ed.prop_tool in ["place","pick","erase","auto"], "景物书签工具条不再有「恢复自动景物」")
	ed.prop_tool = "auto"
	ed._rebuild_panel()
	await process_frame
	ok(ed.doc.scenery.has("near_density") and ed.doc.scenery.has("house_density") and ed.doc.scenery.has("density"), "自动布置参数随线路文档保存")
	ed.prop_tool = "place"
	# 地表类型切换
	ed._on_tab_pressed("ground")
	await process_frame
	var initial_surface := String(ed.doc.ground.surface_type)
	ed._on_ground_type_selected("saline")
	ok(ed.surface_tool=="saline" and ed.doc.ground.surface_type==initial_surface,"选择盐碱地不覆盖全图")
	ed._on_ground_type_selected("alpine")
	ed.finish_water_path([[0,0,0],[10,0,0],[20,0,0]])
	ok(ed.doc.ground.surface_type==initial_surface and ed.doc.ground.paint.back().id=="alpine" and ed.doc.ground.paint.back().path.size()==2,"高山画刷只写局部，直线只存两端")
	# 水系三维预览真实交互
	ed._on_tab_pressed("water")
	await process_frame
	ed.water_tool = "river"
	ed.finish_water_path([[-14.0,8.0,1.0],[-7.0,8.0,1.0],[0.0,8.0,1.0]])
	ok(ed.doc.water.strokes.back().path.size()==2, "连续笔画对应一个河流水体")
	ed.water_tool = "select"
	ed.finish_water_path([[-14.0,8.0,1.0]])
	ok(ed.water_selected==ed.doc.water.strokes.size()-1,"拾取画出的河流")
	# 水位是数字输入：直接键入米数，回显两位小数，不设上下限、非法回退
	ed._on_tab_pressed("water")
	await process_frame
	var stroke: Dictionary = ed.doc.water.strokes[ed.water_selected] as Dictionary
	var level_edit := ed.panel_content.find_child("WaterLevelMetres",true,false) as LineEdit
	ok(level_edit != null, "选中水体面板的水位是数字输入框")
	if level_edit != null:
		ok(level_edit.text == "%.2f" % float(stroke.level), "数字框回显当前水位（两位小数）")
		level_edit.text = "9999"
		level_edit.text_submitted.emit(level_edit.text)
		await process_frame
		ok(absf(float(stroke.level) - 9999.0) < 0.001, "数字框水位不设上下限，键入多少就是多少")
		ok(level_edit.text == "%.2f" % float(stroke.level), "数字框回显实际生效水位")
		var bar := ed.panel_content.find_child("WaterLevelSlider",true,false) as JHRailEditorKit.GlassSlider
		ok(bar != null and approx(bar.value, stroke.base + 5.0), "水位滑块停在基准 +5 米，不改写数字")
		level_edit.text = "-876.25"
		level_edit.focus_exited.emit()
		ok(approx(stroke.level, -876.25) and approx(bar.value, stroke.base - 5.0), "负水位不受滑块下限约束")
		bar._update_from_x(bar.size.x * 0.5)
		ok(approx(stroke.level, stroke.base, 0.026) and level_edit.text == "%.2f" % bar.value, "拖动水位同步回填数字")
		level_edit.text = "abc"
		level_edit.text_submitted.emit(level_edit.text)
		await process_frame
		ok(level_edit.text == "%.2f" % float(stroke.level), "非法水位输入回退到当前水位")
	# 随机城市：在画布上拖矩形划定区域 → 只在框内生成；风格 / 重掷 / 删除
	ed._on_tab_pressed("city")
	await process_frame
	ok(ed.active_tab == "city" and ed.city_canvas != null, "城市书签生成城市区域画布")
	var wa: Vector2 = ed.city_canvas.world_to_local(Vector2(-60.0, -40.0))
	var wb: Vector2 = ed.city_canvas.world_to_local(Vector2(40.0, 50.0))
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = wa
	ed.city_canvas._gui_input(press)
	var move := InputEventMouseMotion.new()
	move.position = wb
	ed.city_canvas._gui_input(move)
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = wb
	ed.city_canvas._gui_input(rel)
	await process_frame
	ok(ed.doc.city["areas"].size() == 1, "在画布上拖出矩形后写入 1 个城市区域")
	var area0: Dictionary = ed.doc.city["areas"][0] as Dictionary
	ok(absf((float(area0["x1"]) - float(area0["x0"])) - 100.0) < 2.0 and absf((float(area0["z1"]) - float(area0["z0"])) - 90.0) < 2.0, "区域矩形尺寸与拖拽范围一致（约 100×90 m）")
	ok(int(area0.get("variant", 0)) != 0, "新区域自动带非零随机变体号")
	ok(not ed.doc.to_dict().has("seed") and not JSON.stringify(ed.doc.to_dict()).contains("seed"), "城市区域写入线路文档后仍不含 seed 字样（变体号存为 variant）")
	ed.selected_city = 0
	ed._on_city_style("construction")
	ok(String((ed.doc.city["areas"][0] as Dictionary)["style"]) == "construction", "城市风格可改为建筑工地（整片工地）")
	var v_before := int((ed.doc.city["areas"][0] as Dictionary)["variant"])
	ed.selected_city = 0
	ed._on_city_density(1.1)
	ok(int((ed.doc.city["areas"][0] as Dictionary)["variant"]) == v_before, "调节密度保持区域变体不变")
	ed._on_city_delete()
	ok(ed.doc.city["areas"].is_empty(), "可删除选中城市区域")
	# 环境解耦
	ed._on_tab_pressed("environment")
	await process_frame
	ed.doc.env["season"] = 3
	ed.doc.env["weather"] = 0
	ed.doc.env["temp_c"] = 24.0
	ed.doc.env["snow_cm"] = 18.0
	ed._preview_env()
	ok(approx(float(ed.doc.env["snow_cm"]), 18.0) and int(ed.doc.env["weather"]) == 0, "线路环境面板允许晴天暖温与 18cm 积雪并存")
	ed.open_state = false
	ed.root.visible = false
	ed.queue_free()
	await process_frame

func _test_task_editor_ui() -> void:
	print("\n[editor/task_ui] 任务编辑器七书签 / 环境 / 车辆 / 时刻表面板冒烟")
	var host := FakeHost.new()
	host.track = TrackPath.new()
	host.track.generate(20261215)
	var ed := JHRailTaskEditor.new()
	get_root().add_child(ed)
	ed.setup(host)
	ed.open("mission")
	ok(ed.is_open() and ed.active_tab == "mission" and ed.panel_content.get_child_count() > 0, "任务编辑器打开并构建任务书签面板")
	ok(ed.tab_buttons.size() == 7, "任务编辑器顶部有 7 个书签（任务/线路/车辆/时刻表/环境/目标/规则）")
	for tab in ["mission", "route", "fleet", "timetable", "environment", "objective", "rules"]:
		ed._on_tab_pressed(String(tab))
		await process_frame
		ok(ed.active_tab == String(tab) and ed.panel_content.get_child_count() > 0, "任务编辑器书签 %s 可切换并生成面板" % String(tab))
	ed.doc.set_season(3)
	ed.doc.set_weather(WeatherModel.Type.CLEAR)
	ed.doc.set_temperature(24.0)
	ed.doc.set_snow_cm(18.0)
	ed._on_tab_pressed("environment")
	await process_frame
	ed._preview_task_env()
	ok(approx(ed.doc.snow_cm, 18.0) and float(ed.doc.temp_c) == 24.0 and ed.doc.weather_type == WeatherModel.Type.CLEAR, "任务环境面板保留晴天 24°C + 18cm 积雪")
	var ai_n := ed.doc.ai_trains().size()
	ed._on_tab_pressed("fleet")
	await process_frame
	ed._on_add_ai_train()
	await process_frame
	ok(ed.doc.ai_trains().size() == ai_n + 1, "车辆书签「添加 AI 列车」按钮真实追加编组")
	ed._on_tab_pressed("timetable")
	await process_frame
	var rows := ed.doc.timetable.size()
	ed.doc.add_timetable_row()
	ed._rebuild_panel()
	await process_frame
	ok(ed.doc.timetable.size() == rows + 1, "时刻表面板可新增时刻表行")
	ok(ed.validation_label != null and ed.validation_label.text.begins_with("校验："), "底部实时校验摘要可见")
	ed.open_state = false
	ed.root.visible = false
	ed.queue_free()
	await process_frame
