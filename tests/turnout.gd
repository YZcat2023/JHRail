extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	for left in [false, true]:
		var points := preload("res://src/core/turnout.gd").new()
		points.left_hand = left
		root.add_child(points)
		for t in [0.0, 0.5, 1.0, 0.0]:
			if t == 0.5:
				assert(points.request_route(true))
				points._process(1.25)
				assert(not points.request_route(false))
			elif t == 1.0:
				points._process(1.25)
			elif points.travel == 1.0:
				assert(points.request_route(false))
				points._process(2.5)
			assert(points.travel == t)
			for blade in points._blades:
				var tip: Vector3 = blade.to_global(Vector3(0, 0, 6))
				var local_x := tip.x * (-1 if left else 1)
				assert(absf(tip.z) < 0.0001)
				assert(absf(local_x - points._moving.position.x - signf(local_x)*0.6015) < 0.0001)
		points.queue_free()
	print("Turnout: both hands and return stroke OK")
	quit()
