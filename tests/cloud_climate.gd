extends SceneTree
## godot_console --headless --path . --script res://tests/cloud_climate.gd
const Climate := preload("res://src/weather/cloud_climate.gd")
var failures := 0
var checks := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	_run.call_deferred()

func _sun() -> void:
	var m := WeatherModel.new()
	for latitude in [39.9, -39.9, 0.0, 80.0, -80.0]:
		m.set_calendar(WeatherModel.Calendar.new("north_china", latitude, 116.4))
		var lengths: Array[int] = []
		for month in [6, 12]:
			m.set_month(month)
			var minutes := 0
			var rise := -1
			var fall := -1
			for i in 1440:
				var h := i / 60.0
				if m.sun_direction(h).y > 0.0:
					if rise < 0:
						rise = i
					fall = i
					minutes += 1
			lengths.append(minutes)
			print("lat=", latitude, " month=", month, " lit_minutes=", minutes, " first=", rise, " last=", fall)
			check(m.sun_direction(8.0).is_normalized() and m.sun_direction(8.0).x > 0.0 and m.sun_direction(16.0).x < 0.0, "日出向东、日落向西")
		if latitude == 0.0:
			check(absi(lengths[0] - 720) <= 1 and absi(lengths[1] - 720) <= 1, "赤道昼长")
		elif absf(latitude) > 70:
			check(lengths == ([1440, 0] if latitude > 0 else [0, 1440]), "极昼/极夜")
		else:
			check((lengths[0] - lengths[1]) * signf(latitude) > 300.0, "南北半球冬夏反向")

func _climate() -> void:
	var m := WeatherModel.new(77, 5.0)
	var cloud := Climate.new(142)
	var dawns := {}
	var dusks := {}
	var genera := {}
	m.time_scale = 24.0
	for i in 64:
		m.update(1.0)
		m.set_time(5.0)
		cloud.sample(m, i, 0.02, 0.0)
		var style := cloud.dawn
		dawns[style] = true
		dusks[cloud.dusk] = true
		m.set_time(19.0)
		cloud.sample(m, i, 0.045, 0.0)
		var start := cloud.afterglow
		var early_pattern := cloud.pattern
		cloud.sample(m, i, -0.015, 0.0)
		var middle := cloud.afterglow
		cloud.sample(m, i, -0.085, 0.0)
		if cloud.dusk == Climate.Dusk.GOLD_TO_CRIMSON:
			check(start < middle and middle < cloud.afterglow and early_pattern == cloud.pattern, "同一云场金黄转深红")
		else:
			check(start == 0.0 and cloud.afterglow == 0.0, "独立晚霞不叠加第二路线")
		m.set_time(5.1)
		cloud.sample(m, i, 0.01, 1.0)
		check(cloud.dawn == style and cloud.twilight == 0.0, "雨雾遮蔽不重抽")
	check(dawns.size() == 3 and dusks.size() == 2 and m.day_index == 64, "朝三晚二、跨日重抽")
	m.time_scale = 0.0
	var saved_state := m.rng.state
	for k in 64:
		cloud = Climate.new(k)
		for i in [0, 1, 2, 3, 5, 7]:
			m.snap_to(i)
			saved_state = m.rng.state
			cloud.sample(m, 0.0, 0.72, 0.0)
			genera[cloud.genus] = true
			check(m.rng.state == saved_state and cloud.layer.y > 0.0, "独立云随机流")
			if i == 5:
				check(cloud.genus == Climate.Genus.CB, "雷暴积雨云")
	check(genera.size() == 10, "十属均可随机出现")
	m.snap_to(1)
	cloud.sample(m, 1.0, 0.8, 0.0)
	var initial := cloud.layer
	cloud.sample(m, 200.0, 0.8, 0.0)
	check(initial == cloud.layer, "定时换云起点连续")
	cloud.sample(m, 245.0, 0.8, 0.0)
	check(initial != cloud.layer, "固定天气也有云型变化")
	m.set_manual("cloud", 0.0)
	m.update(0.1)
	cloud.sample(m, 246.0, 0.02, 0.0)
	check(cloud.coverage == 0.0, "手动清空云层在朝霞也有效")

func _tower_draws() -> void:
	var m := WeatherModel.new(9, 12.0)
	m.set_month(6)
	m.time_scale = 0.0
	m.snap_to(WeatherModel.Type.CLEAR)
	var c := Climate.new(442)
	var hits := 0
	var repeat_hits := 0
	var rng_state := m.rng.state
	for i in 10000:
		var previous := c.genus
		c.sample(m, i, m.sun_direction(12.0).y, 0.0, true)
		if c.genus == Climate.Genus.CB:
			hits += 1
			if previous == c.genus:
				repeat_hits += 1
	print("clear daylight: ", hits, "/10000, consecutive=", repeat_hits)
	check(hits >= 1850 and hits <= 2150 and repeat_hits > 0, "白天晴空每抽独立 1/5")
	check(m.rng.state == rng_state, "重抽不改变天气事件序列")
	for hour in [0.0, 6.0, 9.99, 16.0, 18.0, 23.0]:
		m.set_time(hour)
		var towers := 0
		for i in 128:
			c.sample(m, i, m.sun_direction(hour).y, 0.0, true)
			towers += int(c.genus == Climate.Genus.CB or c.layer.y > 2000.0)
		check(towers == 0, "晴天早晚禁高塔 %s" % hour)
	m.set_time(12.0)
	c.sample(m, 0.0, 0.1, 0.0, true)
	check(not c._tower_allowed, "高纬度正午低太阳不出高塔")
	for weather in [WeatherModel.Type.PARTLY_CLOUDY, WeatherModel.Type.OVERCAST, WeatherModel.Type.FOG, WeatherModel.Type.SNOW]:
		m.set_month(1)
		m.snap_to(weather)
		var towers := 0
		for i in 128:
			c.sample(m, i, 0.80, 0.0, true)
			towers += int(c.genus == Climate.Genus.CB or c.layer.y > 2000.0)
		check(towers == 0, "其他无雨天气不出高塔 %s" % weather)
	for hour in [0.0, 5.0, 12.0, 18.0]:
		m.set_time(hour)
		for weather in [WeatherModel.Type.RAIN, WeatherModel.Type.THUNDER_RAIN, WeatherModel.Type.THUNDERSTORM]:
			m.snap_to(weather)
			var towers := 0
			for i in 128:
				c.sample(m, i, m.sun_direction(hour).y, 1.0, true)
				towers += int(c.genus == Climate.Genus.CB and c.layer.y > 6000.0)
			check(towers > 0 and towers < 128 if weather == WeatherModel.Type.RAIN else towers == 128, "雨天不限时 %s/%s" % [weather, hour])
	m.set_manual("rain", 0.0)
	m.update(0.1)
	c.sample(m, 128.0, 0.0, 1.0)
	check(c.genus != Climate.Genus.CB and c.layer.y < 2000.0, "手动停雨后退出积雨云")
	m.clear_manual()
	m.snap_to(WeatherModel.Type.CLEAR)
	m.set_time(15.9)
	for i in 100:
		c.sample(m, 130.0, 0.6, 0.0, true)
		if c.genus == Climate.Genus.CB:
			break
	check(c.genus == Climate.Genus.CB, "时段内有高塔")
	m.set_time(16.0)
	c.sample(m, 130.1, 0.6, 0.0)
	check(c.genus != Climate.Genus.CB and c.layer.y < 2000.0, "跨出时段无高塔残留")

func _render_paths(mobile: bool) -> void:
	var m := WeatherModel.new()
	m.set_month(6)
	m.set_calendar(WeatherModel.Calendar.new("north_china", 39.9, 116.4))
	m.snap_to(1)
	var w := WeatherSystem.new()
	w.mobile_clouds = mobile
	w.volumetric_allowed = not mobile
	w.climate = Climate.new(22)
	root.add_child(w)
	w.setup(m)
	m.set_time(4.4)
	w._apply()
	check(w.sun.light_energy < 0.02 and w.env.ambient_light_sky_contribution == 0.0, "日出前地面不提前亮")
	m.set_time(4.8)
	w._apply()
	var incoming := w.sun.global_basis.z
	check(incoming.is_equal_approx(m.sun_direction(4.8)) and w.sun.shadow_enabled, "单向投影")
	check(w.sun.light_energy > 0.1 and w.sun.light_energy < 1.2 and incoming.y < 0.05 and w.env.ambient_light_energy < 0.12, "掠射光只照迎光面")
	var top: Color = w.sky_twilight_mat.get_shader_parameter("zenith_color")
	check(top.b - top.r < 0.06, "晨昏天空不残留饱和蓝底")
	for hour in [7.83333, 8.5, 16.0, 17.5]:
		m.set_time(hour)
		w._apply()
		top = w.sky_twilight_mat.get_shader_parameter("zenith_color")
		check(w._sky_mode == 1 and top.b - top.r < 0.06, "夏季早晚禁蓝底 %s" % hour)
	m.set_time(12.0)
	w._apply()
	check(w._sky_mode == 0, "晴朗正午保留蓝天")
	m.set_time(4.8)
	w._apply()
	var panel := WeatherPanel.new()
	root.add_child(panel)
	panel.setup(m)
	var shuffle := panel.find_child("RandomClouds", true, false) as JHRailHomeWidgets.GlassButton
	var slider := panel._sliders["cloud"] as HSlider
	check(shuffle != null and shuffle.get_index() == slider.get_index() + 1, "随机按钮紧跟云量滑杆")
	check(shuffle.text.is_empty() and not shuffle.label.visible and shuffle.icon_view.kind == "refresh", "仅显示圆形回转箭头")
	var before := w.climate.origin
	var dawn := w.climate.dawn
	var dusk := w.climate.dusk
	m.set_manual("cloud", 0.31)
	var state := m.snapshot()
	shuffle.pressed.emit()
	check(before != w.climate.origin and dawn == w.climate.dawn and dusk == w.climate.dusk, "重抽云场，不重抽霞光")
	check(state == m.snapshot() and m.cloud_manual == 0.31, "不影响滑杆、降水、时钟")
	if mobile:
		var bank_uv: Vector2 = w._mobile_cloud_cache.volume_material.get_shader_parameter("bank_offset")
		check(bank_uv.is_equal_approx((-w.climate.origin).posmod(1.0)), "移动缓存当下刷新")
	else:
		var off := w._clouds3_layer.coverage_noise_offset
		check(Vector2(off.x, off.z).is_equal_approx(w.climate.origin * Climate.TILE_M), "桌面覆盖图当下刷新")
	panel.free()
	var camera := Camera3D.new()
	w.add_child(camera)
	camera.position = Vector3(12500.0, 18.0, -7200.0)
	w.camera = camera
	w._apply()
	check(is_equal_approx(w.sky_twilight_mat.get_shader_parameter("dome_radius"), Climate.DOME_RADIUS_M), "晨昏和手机半球使用同一弧度")
	if not mobile:
		var centre := Vector3(camera.position.x, 0.0, camera.position.z)
		check(w.clouds3.spherical_planet and is_zero_approx(w.clouds3.get_cloud_height(centre)), "行车后球顶仍在相机正上方")
		for axis in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			var drop := w.clouds3.get_cloud_height(centre + axis * 20000.0)
			check(absf(drop - 142.85) < 0.5, "云层四周等距下弯：%.2f m" % drop)
	m.clear_manual()
	m.set_time(12.0)
	m.snap_to(5)
	w._apply()
	if mobile:
		check(w.clouds3 == null and w._mobile_cloud_cache.size == Vector2i(640, 288) and is_equal_approx(w.MobileCloudCache.UPDATE_INTERVAL, 1.0 / 6.0), "手机缓存与合成器分离")
	else:
		check(w.world_env.compositor == w._clouds3_comp and not w.clouds3.atmosphere_enabled and w.clouds3.coverage > 0.0, "雷暴保留 Sunshine")
	w.free()

func _run() -> void:
	_sun()
	_climate()
	_tower_draws()
	_render_paths(false)
	_render_paths(true)
	print("cloud_climate checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
