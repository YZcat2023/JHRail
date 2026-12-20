extends RefCounted

const Ivy = preload("res://src/scenery/wall_ivy.gd")
const House = preload("res://src/scenery/rural_house.gd")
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
			var kind := int(String(item.type).trim_prefix("house_")) if item.type != "house" else 0
			var floors := House.floor_count(kind)
			var rear := Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0.4, -float(House.DEPTHS[kind]) * 0.5))
			var pad_y := field.height_at(xf.origin.x, xf.origin.z)
			var ground_y := (pad_y - xf.origin.y) / xf.basis.y.length() - 0.4
			var rise := float(House.RISES[kind])
			var overhang := 1.63 if kind in [2,4,7] else 0.65
			var run := (float(House.DEPTHS[kind]) + overhang + 0.56) * 0.5
			var roof := Vector2(run, rise) if rise > 0.0 else Vector2.ZERO
			Ivy.grow(chunk.root, xf * rear, House.WIDTHS[kind], floors * 3.1, floors, hash([world_seed, xf.origin, "ivy"]), ground_y, 0.06, null, roof)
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
	for side: float in [-1.0, 1.0]:
		var flank := Transform3D(Basis(Vector3.UP, side * PI * 0.5), Vector3(side * (X + 0.095), 0, 0))
		Ivy.grow(yard, flank, 2.0 * Z - 0.4, h, 0, hash([rng.seed, side, "flank"]), -0.055)
		var front := Transform3D(Basis.IDENTITY, Vector3(side * ((X + GATE) * 0.5 + 0.1), 0, Z + 0.095))
		Ivy.grow(yard, front, X - GATE - 0.4, h, 0, hash([rng.seed, side, "front"]), -0.055)
	Ivy.grow(yard, Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -Z - 0.095)), 2.0 * X, h, 0, hash([rng.seed, "back"]), -0.055)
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
	_build_clutter(yard, rng)

## 农家院落杂物：全部程序化几何 + 顶点色做旧；按院落原点切 LOD0/LOD1。
func _build_clutter(yard: Node3D, rng: RandomNumberGenerator) -> void:
	var mats := CityClutterFactory.create_materials()
	var b0 := CityBatch.new()
	var b1 := CityBatch.new()
	var stats: Dictionary = {}
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var spots: Array = [
		{"kind": "straw_stack", "x": side * 4.55, "z": -4.9, "yaw": rng.randf_range(0.0, TAU)},
		{"kind": "vat", "x": -side * 5.2, "z": -5.6, "yaw": rng.randf_range(0.0, TAU)},
		{"kind": "coal_stove", "x": side * 3.9, "z": 2.7, "yaw": rng.randf_range(0.0, TAU)},
		{"kind": "bicycle", "x": -side * 6.0, "z": -1.7, "yaw": (PI * 0.5 if rng.randf() < 0.5 else -PI * 0.5) + rng.randf_range(-0.06, 0.06)},
		{"kind": "stool", "x": -0.80, "z": 2.80, "yaw": rng.randf_range(0.0, TAU)},
		{"kind": "stool", "x": -1.32, "z": 3.05, "yaw": rng.randf_range(0.0, TAU)},
		{"kind": "maza", "x": 0.55, "z": 3.20, "yaw": rng.randf_range(0.0, TAU)},
		{"kind": "trash_bin", "x": -1.60, "z": 4.50, "yaw": rng.randf_range(0.0, TAU)},
	]
	if rng.randf() < 0.55:
		spots.append({"kind": "bicycle", "x": side * 6.0, "z": 0.8, "yaw": (PI * 0.5 if rng.randf() < 0.5 else -PI * 0.5) + rng.randf_range(-0.06, 0.06)})
	for raw in spots:
		var sp: Dictionary = raw as Dictionary
		var pos := Vector3(float(sp["x"]), 0.0, float(sp["z"]))
		var xf := Transform3D(Basis(Vector3.UP, float(sp["yaw"])), pos)
		CityClutterFactory.build_lod(b0, b1, mats, xf, String(sp["kind"]), rng, stats)
	var before := yard.get_child_count()
	var n0 := b0.commit(yard, "YardClutter_LOD0")
	var n1 := b1.commit(yard, "YardClutter_LOD1")
	for i in range(before, yard.get_child_count()):
		var mi := yard.get_child(i) as MeshInstance3D
		if mi == null:
			continue
		CityClutterFactory.apply_lod_ranges(mi, 0 if i < before + n0 else 1, 58.0, 360.0)
	yard.set_meta("clutter_stats", stats)
