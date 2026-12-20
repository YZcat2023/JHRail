extends SceneTree

const Turnout := preload("res://src/core/turnout.gd")

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	for n in Turnout.NUMBERS:
		for left in [false,true]:
			var points := Turnout.new()
			points.number = n
			points.left_hand = left
			root.add_child(points)
			check_layout(points)
			for branch in [true,false]:
				assert(points.request_route(branch))
				for step in 10:
					points._process(0.25)
					if step < 9:
						assert(not points.request_route(not branch))
					check_links(points)
				assert(is_equal_approx(points.travel, float(branch)))
			print("OK 1:", n, " LH=" ,left, " crossing=",points.crossing)
			points.queue_free()
	quit()

func check_layout(p: Turnout) -> void:
	var c := p.crossing
	assert(is_equal_approx(p._offset(c), 2*p.G))
	assert(is_equal_approx(p._offset(c+p.number)-p._offset(c),1.0))
	assert(p.heel < c-p.GAP*p.number)
	assert(p._bars.size() >= 2)
	# Catch a mixed indexed/non-indexed surface discarding the fixed rails.
	var faces := p.get_child(0).get_node("RunningFaces") as MeshInstance3D
	assert(faces.mesh.surface_get_array_index_len(0) <= 0)
	# One six-vertex polished strip per segment; the section has no bevel strips.
	var segments := ceili(p.heel/0.4) + ceili((p.finish-p.heel)/0.4)
	assert(faces.mesh.surface_get_array_len(0) >= 6*(segments+4))
	assert(is_equal_approx(faces.get_aabb().size.z,p.finish+3.0))
	for i in 49:
		var s := p.heel * i/48
		var space := p._closed(-1,s)+p.G - 0.036*(1+p._width(s))
		assert(space >= -0.00001)

func check_links(p: Turnout) -> void:
	for blade in p._blades:
		var side := signf(blade.position.x)
		for bar in p._bars:
			var s := -bar.position.z
			var x := p._closed(side,s)
			var joint := blade.to_global(Vector3(x-blade.position.x,0,p.heel-s))
			var pin := bar.to_global(Vector3(x-side*p.THROW*0.5*(1-s/p.heel),0,0))
			assert(joint.distance_to(pin) < 0.00001)
		var tip := blade.to_global(Vector3(p._closed(side,0)-blade.position.x,0,p.heel))
		var opening := p.G-absf(tip.x)-p.TIP
		var fraction := p.travel if side > 0 else 1-p.travel
		assert(absf(opening - fraction*p.THROW) < 0.00001)
