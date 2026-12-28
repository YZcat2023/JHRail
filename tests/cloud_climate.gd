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
	_render_paths(false)
	_render_paths(true)
	print("cloud_climate checks=", checks, " failures=", failures)
	quit(1 if failures else 0)
