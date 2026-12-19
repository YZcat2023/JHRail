extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var impacts := RainImpacts.new()
	root.add_child(impacts)
	impacts.setup(WeatherModel.new())
	impacts.rng.seed = 735
	var times: Array[int] = []
	for frame in 300:
		var start := Time.get_ticks_usec()
		impacts.step(1.0 / 60.0, 1.0, 0.0, 0.0, Vector2.ZERO, null, Vector3.ZERO)
		if frame >= 60:
			times.append(Time.get_ticks_usec() - start)
	times.sort()
	print("RainImpacts full rain us median=", times[120], " p95=", times[227], " rings=", impacts.active_rings())
	quit()
