extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	var library := RoadVehicleLibrary.new()
	library.load_catalog()
	var weather := preload("res://src/weather/weather_model.gd").new()
	var count := 0
	for entry in library.entries:
		if entry.get("kind") != "coach":
			continue
		var bus = library.instantiate_entry(entry)
		root.add_child(bus)
		assert(bus.lamps.size()==2)
		for hour in [12.,19.,21.983333,22.,23.99,0.,3.,12.]:
			bus.apply_time(hour,weather.daylight(hour))
			assert(bus.cabin.visible==(hour==19. or hour==21.983333))
			assert(bus.exterior.visible==(hour!=12.))
			for lamp in bus.lamps:
				assert(lamp.emission_enabled==bus.exterior.visible)
		bus.interior_lights = true
		assert(not bus.exterior.visible and bus.cabin.visible)
		bus.free()
		count+=1
	assert(count==7)
	print("PASS seven coach lamp schedules")
	quit()
