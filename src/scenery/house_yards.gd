extends RefCounted

const X := 6.6
const Z := 7.8
const GATE := 1.95
const SURFACE := preload("res://src/scenery/yard.gdshader")
var vehicles := RoadVehicleLibrary.new()
var materials := {}

func populate(chunks: Array, pads: Array, field: TerrainField, world_seed: int) -> void:
	var locations := {}
	for pad in pads:
		locations[Vector2(pad.x, pad.z)] = pad
	for chunk in chunks:
		for item in chunk.layout:
			if item.type not in ["house", "house_1", "house_2", "house_3", "house_4", "house_5", "house_6", "house_7", "house_8", "house_9", "house_10", "house_11", "house_12"]:
				continue
			var xf: Transform3D = item.transform
			if xf.basis.get_scale().abs().length_squared() > 3.31 or xf.origin.y > field.height_at(xf.origin.x, xf.origin.z) + 0.1:
				continue
			var p := Vector2(xf.origin.x, xf.origin.z)
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([world_seed, p, "yard"])
			if rng.randf() >= 0.65 or field.distance_to_track(p.x, p.y) < 21.0:
				continue
			var clear := true
			for other in pads:
				var d := p.distance_to(Vector2(other.x, other.z))
				if d > 0.0 and d < 13.0 + other.radius + other.blend:
					clear = false
					break
			if not clear:
				continue
			var pad: Dictionary = locations[p]
			pad.radius = 13.0
			pad.yard = true
			var yard := Node3D.new()
			yard.name = "Courtyard"
			yard.transform = Transform3D(xf.basis.orthonormalized(), Vector3(p.x, pad.y + 0.055, p.y))
			chunk.root.add_child(yard, true)
			_build(yard, rng)

func _box(st: SurfaceTool, size: Vector3, pos: Vector3) -> void:
	var box := BoxMesh.new()
	box.size = size
	st.append_from(box, 0, Transform3D(Basis.IDENTITY, pos))

func _build(yard: Node3D, rng: RandomNumberGenerator) -> void:
	var white := rng.randf() < 0.5
	var h := rng.randf_range(1.45, 1.85)
	var mesh := MeshInstance3D.new()
	mesh.name = "Whitewash" if white else "Blockwork"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(st, Vector3(2*X+0.2, 0.25, 2*Z+0.2), Vector3(0,-0.125,0))
	for cap in [false,true]:
		var thick := 0.26 if cap else 0.19
		var dy := 0.08 if cap else h
		var y := h+0.04 if cap else h/2
		_box(st, Vector3(2*X+thick,dy,thick), Vector3(0,y,-Z))
		for side: float in [-1.0,1.0]:
			_box(st, Vector3(thick,dy,2*Z-thick), Vector3(side*X,y,0))
			_box(st, Vector3(X-GATE+thick/2,dy,thick), Vector3(side*((X+GATE)/2+thick/4),y,Z))
	for side: float in [-1.0,1.0]:
		_box(st, Vector3(0.38,h+0.21,0.38), Vector3(side*GATE,(h+0.21)/2,Z))
		_box(st, Vector3(0.46,0.09,0.46), Vector3(side*GATE,h+0.255,Z))
	if not materials.has(white):
		var mat := ShaderMaterial.new()
		mat.shader = SURFACE
		mat.set_shader_parameter("whitewash", white)
		PropMeshFactory.attach_snow_coat_auto(mat)
		materials[white] = mat
	mesh.mesh = st.commit()
	mesh.material_override = materials[white]
	mesh.visibility_range_end = 620.0
	yard.add_child(mesh)
	if rng.randf() < 0.6:
		if not vehicles.catalog_loaded:
			vehicles.load_catalog()
		var entry := vehicles.pick_entry(rng, "sedan" if rng.randf() < 0.6 else "hatchback")
		var car := vehicles.instantiate_entry(entry)
		if car != null:
			car.name = "ParkedCar"
			car.position = Vector3(3.35 if rng.randf()<0.5 else -3.35,0,6.05)
			car.rotation.y = (PI/2 if rng.randf()<0.5 else -PI/2) + rng.randf_range(-0.065,0.065)
			yard.add_child(car)
