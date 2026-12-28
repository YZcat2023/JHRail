extends SceneTree
## godot_console --headless --path . --script res://tests/route_calendar.gd
const Calendar := preload("res://src/weather/route_calendar.gd")
const Plant := preload("res://src/scenery/horseweed.gd")
var checked := 0
var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, note: String) -> void:
	checked += 1
	if not condition:
		failed += 1
		push_error(note)

func _run() -> void:
	var model := WeatherModel.new()
	var central := [3, 3, 0, 0, 0, 1, 1, 1, 2, 2, 2, 3]
	for i in 12:
		model.set_month(i + 1)
		check(model.season == central[i], "华中月份 %d" % (i + 1))
	var south := Calendar.new("north_china", -33.867, 151.207)
	for loc in [south, Calendar.new("north_china"), Calendar.new("south_china"), Calendar.new("southwest"), Calendar.new("northeast")]:
		model.set_calendar(loc)
		for s in 4:
			model.set_season(s)
			check(model.season == s and model.calendar.season_at(model.month) == s, "四季快捷键反查")
	for i in 12:
		check(south.season_at(i + 1) == central[(i + 6) % 12], "南半球月份")
	check(Calendar.new("northeast", 0, 0).region == "south_china", "0,0 是有效坐标")
	check(Calendar.new("northeast", 23.1, 113.3).region == "south_china", "坐标优先")
	check(Calendar.new("north_china", 30, 105).region == "southwest", "西南经度区间")
	check(Calendar.new("north_china", 30, 114).region == "central_china", "华中经度区间")
	check(Calendar.new("south_china", 39.9, 116.4).place == "华北", "国内坐标显示华北")
	check(Calendar.new("north_china", 30.6, 114.3).place == "华中", "国内坐标显示华中")
	check(Calendar.new("north_china", 23.1, 113.3).place == "华南", "国内坐标显示华南")
	check(Calendar.new("north_china", 40.71, -74.0).place == "北纬40.71°", "海外只显示纬度")
	for pair in [[-91, 0], [90, 181], [null, 20], [12, null], ["30", 12], [NAN, INF]]:
		check(Calendar.new("north_china", pair[0], pair[1]).region == "north_china", "无效坐标不覆盖地区")
	var old := JHRailRouteDoc.from_dict({"route_id":"guangnan_2001", "env":{"season":2}})
	check(old.climate_region == "south_china" and old.calendar().season_at(old.env.month) == 2, "旧档地区与季节")
	var doc := JHRailRouteDoc.from_catalog(JHCatalog.route_by_id("jinghu_2000"), null)
	doc.set_month(7)
	doc.read_coordinates({"latitude":-33.867,"longitude":151.207})
	var loaded := JHRailRouteDoc.from_dict(JSON.parse_string(JSON.stringify(doc.to_dict())))
	check(loaded.env.month == 7 and loaded.env.season == 3 and loaded.climate_region == "north_china" and is_equal_approx(loaded.latitude, -33.867) and is_equal_approx(loaded.longitude, 151.207), "坐标和月份随线路保存")
	var panel := WeatherPanel.new()
	root.add_child(panel)
	panel.setup(model)
	panel.set_panel_visible(true)
	model.set_calendar(south)
	panel.month_slider.value = 7
	check(model.season == 3 and panel._month_value.text == "冬季，南纬33.87°" and panel._month_marks.size() == 12, "驾驶面板南半球冬季")
	check(panel.month_slider.get_theme_stylebox("grabber_area") is StyleBoxEmpty and panel.month_slider.get_theme_stylebox("grabber_area_highlight") is StyleBoxEmpty, "无进度填充")
	check(panel.month_slider.tooltip_text.is_empty() and panel._month_marks[6].text == "7", "仅刻度显示月份")
	model.set_snow_cover(0.9)
	model.set_calendar(Calendar.new("north_china"))
	panel.refresh()
	check(model.month == 7 and model.season == 1 and model.snow_cover == 0 and panel._month_value.text == "夏季，华北", "换线保留月份，不带入旧雪")
	model.set_season(2)
	panel.refresh()
	check(panel.month_slider.value == model.month, "季节热键回写滑杆")
	model.toggle_season_demo()
	for i in 40:
		model.update(1.0)
		check(model.season == model.calendar.season_at(model.month), "演示与月份同步")
	panel.free()
	var editor := JHRailRouteEditor.new()
	editor.fonts = JHRailHomeWidgets.Fonts.new()
	editor.doc = loaded
	var content := VBoxContainer.new()
	editor._build_environment_panel(content)
	var lat := content.find_child("Latitude", true, false) as LineEdit
	var lon := content.find_child("Longitude", true, false) as LineEdit
	lat.text = "91"
	lat.text_changed.emit(lat.text)
	check(editor._coordinate_error and loaded.env.season == 3 and loaded.latitude < 0, "拒绝无效输入")
	lat.text = ""
	lon.text = ""
	lon.text_changed.emit(lon.text)
	check(not editor._coordinate_error and loaded.latitude == null and loaded.env.season == 1, "清空后恢复线路地区")
	content.free()
	editor.free()
	_test_plant()
	_test_strip()
	print("route_calendar checks=", checked, " failed=", failed)
	quit(1 if failed else 0)

func _test_plant() -> void:
	var mat := Plant.material()
	for i in 2:
		for stage in range(1, Plant.Stage.DRY + 1):
			var plant := Plant.new()
			var mesh := plant.build(stage, i, false, mat)
			var lod := Plant.new()
			lod.build(stage, i, true, mat)
			var triangles := plant.indices.size() / 3
			check(mesh.get_aabb().end.y < 1.1 and triangles < 7000 and lod.indices.size() / 3 < 1300, "高度与近远景预算")
			check((plant.flowers > 0) == (stage in [Plant.Stage.EARLY, Plant.Stage.BLOOM, Plant.Stage.LATE]), "白花阶段")
			check((plant.pappus > 0) == (stage in [Plant.Stage.LATE, Plant.Stage.FRUIT]), "冠毛阶段")
			if stage == Plant.Stage.BLOOM:
				print("bloom cohort=",i," tris=",triangles," lod=",lod.indices.size()/3," heads=",plant.heads," flowers=",plant.flowers)
		for month in range(1, 13):
			for region in Calendar.NAMES:
				var stage := Plant.stage_for(month, region, i)
				if stage in [Plant.Stage.EARLY, Plant.Stage.BLOOM, Plant.Stage.LATE]:
					check(month >= 5 and month <= 9, "北半球花期")
	check(Plant.stage_for(5, Calendar.BASE) == Plant.Stage.EARLY and Plant.stage_for(9, Calendar.BASE, 1) == Plant.Stage.LATE, "华中首末月有花")

func _test_strip() -> void:
	var track := TrackPath.new()
	track.generate(20261215)
	var field := TerrainField.new()
	field.build(track, 20261232)
	var mask := Image.create(128, 128, false, Image.FORMAT_R8)
	var grass := GrassField.new()
	grass.field = field
	grass.track = track
	grass._herb_mask = mask
	grass.set_calendar(7, Calendar.new("north_china"))
	grass.register_herb("horseweed", preload("res://src/scenery/horseweed.gd"), {
		"name": "小蓬草",
		"latin": "Erigeron canadensis",
		"regional_rates": {"central_china": 48, "north_china": 38},
		"cluster_size": [32, 72],
	})
	grass.register_herb("crepidiastrum", preload("res://src/scenery/crepidiastrum.gd"), {
		"name": "尖裂假还阳参",
		"latin": "Crepidiastrum sonchifolium",
		"regional_rates": {"central_china": 31, "north_china": 39},
		"cluster_size": [14, 32],
	})
	var strip: TracksideHerbLayer = grass.herb_layers["horseweed"]
	check(strip.plant_count == 0, "禁植遮罩")
	mask.fill(Color.WHITE)
	grass._herb_mask = mask
	grass._scatter_herbs()
	var crepidiastrum: TracksideHerbLayer = grass.herb_layers["crepidiastrum"]
	print("north china plants: horseweed=", strip.plant_count, " crepidiastrum=", crepidiastrum.plant_count)
	check(strip.plant_count > 1000, "华北小蓬草高丰度成丛出苗")
	check(crepidiastrum.plant_count > 500, "未排除时尖裂假还阳参也参与散布")
	var eye := track.point_at(20.0, 0.0)
	grass.set_calendar(7, Calendar.new())
	strip.stream(eye)
	var visible := 0
	for batch in strip._batches:
		visible += batch.multimesh.visible_instance_count
	check(visible > 0, "按摄像机分批出苗")
	strip.set_clear([{"x":eye.x,"z":eye.z,"r":40.0}])
	strip.stream(eye)
	for batch in strip._batches:
		check(batch.multimesh.visible_instance_count == 0, "擦除区不长草")
	strip.set_clear([])
	grass.set_calendar(7, Calendar.new("north_china", -33.867, 151.207))
	strip.stream(eye)
	for batch in strip._batches:
		check(batch.multimesh.visible_instance_count == 0, "南半球七月休眠")
	grass._snow_ground = 0.31
	grass._refresh_grass_visibility()
	check(not strip.visible and not strip.is_processing(), "雪埋隐藏")
	grass.free()
