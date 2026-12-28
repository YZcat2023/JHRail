class_name RoadVehicleLibrary
extends RefCounted
## 公路车辆素材库：读取 assets/models/road_vehicles/catalog.json，按目标车长归一化 GLB，
## 无可用素材或加载失败时生成写实配色的程序化回退车辆。车辆前向统一为本地 -Z，原点位于车底中心。

const CATALOG_PATH := "res://assets/models/road_vehicles/catalog.json"
const FALLBACK_COLORS := [
	Color(0.82, 0.84, 0.86), Color(0.075, 0.085, 0.10), Color(0.32, 0.035, 0.03),
	Color(0.06, 0.12, 0.24), Color(0.20, 0.23, 0.20), Color(0.58, 0.57, 0.53),
	Color(0.70, 0.68, 0.60), Color(0.30, 0.16, 0.06),
]

var entries: Array = []
var warnings: Array = []
var catalog_loaded := false
var _scene_cache: Dictionary = {}
var rng := RandomNumberGenerator.new()

func load_catalog() -> void:
	entries.clear()
	warnings.clear()
	catalog_loaded = true
	if not FileAccess.file_exists(CATALOG_PATH):
		warnings.append("catalog missing: " + CATALOG_PATH)
		return
	var f := FileAccess.open(CATALOG_PATH, FileAccess.READ)
	if f == null:
		warnings.append("cannot open catalog")
		return
	var parsed = JSON.parse_string(f.get_as_text())
	if not (parsed is Dictionary):
		warnings.append("catalog JSON invalid")
		return
	var raw_models = (parsed as Dictionary).get("models", [])
	if not (raw_models is Array):
		return
	for item in (raw_models as Array):
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		if not bool(d.get("enabled", true)):
			continue
		var path := String(d.get("path", ""))
		var is_proc := bool(d.get("procedural", false))
		if not is_proc and (path == "" or not FileAccess.file_exists(path)):
			warnings.append("missing model: " + String(d.get("id", "?")))
			continue
		var e := d.duplicate(true)
		e["weight"] = maxf(float(e.get("weight", 1.0)), 0.01)
		e["target_length_m"] = maxf(float(e.get("target_length_m", 4.5)), 2.5)
		entries.append(e)
	for model in preload("res://src/road/period_vehicles.gd").entries():
		if model.category not in ["cycle", "farm"]:
			entries.append(model)

func entry_count() -> int:
	return entries.size()

func catalog_summary() -> Dictionary:
	var packs := {}
	for e in entries:
		var p := String(e.get("pack", "other"))
		packs[p] = int(packs.get(p, 0)) + 1
	return {"models": entries.size(), "packs": packs, "warnings": warnings.size()}

func pick_entry(rng: RandomNumberGenerator, filter_category: String = "") -> Dictionary:
	if entries.is_empty():
		return {}
	var total := 0.0
	var cands: Array = []
	for e in entries:
		if filter_category != "" and String(e.get("category", "")) != filter_category:
			continue
		cands.append(e)
		total += float(e.get("weight", 1.0))
	if cands.is_empty():
		return {}
	var r := rng.randf() * total
	for e in cands:
		r -= float(e.get("weight", 1.0))
		if r <= 0.0:
			return e
	return cands[cands.size() - 1]

func instantiate_entry(entry: Dictionary) -> Node3D:
	if entry.get("kind") == "period":
		var vehicle := preload("res://src/road/period_vehicles.gd").new().build(int(entry.style), rng, true)
		_attach_vehicle_snow(vehicle)
		return vehicle
	if entry.get("kind") == "coach":
		var bus := preload("res://src/road/coach.gd").new().build(entry, rng)
		_attach_vehicle_snow(bus)
		return bus
	if bool(entry.get("procedural", false)):
		return build_fallback(rng, String(entry.get("kind", "")))
	var path := String(entry.get("path", ""))
	if path == "":
		return null
	var packed: PackedScene = null
	if _scene_cache.has(path):
		packed = _scene_cache[path]
	elif ResourceLoader.exists(path):
		var res = load(path)
		if res is PackedScene:
			packed = res as PackedScene
			_scene_cache[path] = packed
	if packed != null:
		var inst = packed.instantiate()
		if inst is Node3D:
			return _normalize_model(inst as Node3D, entry)
		if inst != null:
			inst.free()
	var runtime := _load_runtime_glb(path)
	if runtime != null:
		return _normalize_model(runtime, entry)
	warnings.append("failed to instantiate: " + path)
	return null

func _load_runtime_glb(path: String) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var abs_path := ProjectSettings.globalize_path(path)
	var err := doc.append_from_file(abs_path, state)
	if err != OK:
		return null
	var node := doc.generate_scene(state)
	return node as Node3D

func _normalize_model(scene: Node3D, entry: Dictionary) -> Node3D:
	var aabb := _collect_scene_aabb(scene)
	if aabb.size.length_squared() < 1e-8:
		scene.queue_free()
		return null
	var yaw := deg_to_rad(float(entry.get("yaw_deg", 0.0)))
	if bool(entry.get("auto_axis", true)) and aabb.size.x > aabb.size.z * 1.06:
		yaw += PI * 0.5
	scene.rotation = Vector3(0.0, yaw, 0.0)
	aabb = _collect_scene_aabb(scene)
	var center := aabb.get_center()
	scene.position -= Vector3(center.x, aabb.position.y, center.z)
	var target_len := maxf(float(entry.get("target_length_m", 4.5)), 2.5)
	var src_len := maxf(aabb.size.z, 0.01)
	var s := target_len / src_len
	var wrapper := Node3D.new()
	wrapper.name = "Vehicle_" + String(entry.get("id", "model"))
	wrapper.scale = Vector3(s, s, s)
	wrapper.add_child(scene)
	wrapper.set_meta("vehicle_model_id", String(entry.get("id", "model")))
	wrapper.set_meta("vehicle_length", target_len)
	wrapper.set_meta("vehicle_width", maxf(aabb.size.x * s, 1.5))
	wrapper.set_meta("vehicle_height", maxf(aabb.size.y * s, 1.1))
	wrapper.set_meta("vehicle_fallback", false)
	_attach_vehicle_snow(wrapper)
	return wrapper

func _collect_scene_aabb(scene: Node3D) -> AABB:
	var acc: Array = [null]
	_walk_aabb(scene, Transform3D.IDENTITY, acc)
	return acc[0] as AABB if acc[0] != null else AABB()

func _walk_aabb(node: Node, parent_xf: Transform3D, acc: Array) -> void:
	var next_xf := parent_xf
	if node is Node3D:
		next_xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var box := _transform_aabb(mi.mesh.get_aabb(), next_xf)
			if acc[0] == null:
				acc[0] = box
			else:
				acc[0] = (acc[0] as AABB).merge(box)
	for ch in node.get_children():
		_walk_aabb(ch, next_xf, acc)

static func _transform_aabb(box: AABB, xf: Transform3D) -> AABB:
	var out := AABB(xf * box.position, Vector3.ZERO)
	for i in 8:
		var c := box.position + Vector3(
			box.size.x if (i & 1) != 0 else 0.0,
			box.size.y if (i & 2) != 0 else 0.0,
			box.size.z if (i & 4) != 0 else 0.0)
		out = out.expand(xf * c)
	return out

func build_fallback(rng: RandomNumberGenerator, kind: String = "") -> Node3D:
	var k := kind
	if k == "":
		var r := rng.randf()
		k = "sedan" if r < 0.50 else ("suv" if r < 0.72 else ("van" if r < 0.90 else "truck"))
	var palette := FALLBACK_COLORS
	var paint := StandardMaterial3D.new()
	paint.albedo_color = palette[rng.randi() % palette.size()]
	paint.metallic = 0.55
	paint.roughness = 0.30
	paint.metallic_specular = 0.55
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.025, 0.035, 0.045, 0.94)
	glass.metallic = 0.30
	glass.roughness = 0.10
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color(0.028, 0.028, 0.030)
	rubber.roughness = 0.92
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color(0.55, 0.57, 0.60)
	rim.metallic = 0.82
	rim.roughness = 0.28
	var head := StandardMaterial3D.new()
	head.albedo_color = Color(0.95, 0.93, 0.84)
	head.roughness = 0.18
	head.emission_enabled = true
	head.emission = Color(1.0, 0.92, 0.72)
	head.emission_energy_multiplier = 0.45
	var tail := StandardMaterial3D.new()
	tail.albedo_color = Color(0.52, 0.025, 0.02)
	tail.roughness = 0.25
	tail.emission_enabled = true
	tail.emission = Color(0.85, 0.025, 0.015)
	tail.emission_energy_multiplier = 0.32
	var root := Node3D.new()
	root.name = "Fallback_" + k
	var length := 4.45
	var width := 1.82
	var body_h := 0.56
	var body_y := 0.44 + body_h * 0.5
	var cabin_l := length * 0.50
	var cabin_h := 0.50
	var cabin_z := 0.10
	var wheel_r := 0.33
	if k == "suv":
		length = 4.75; width = 1.94; body_h = 0.68; body_y = 0.50 + body_h * 0.5; cabin_l = length * 0.56; cabin_h = 0.62; cabin_z = 0.18; wheel_r = 0.37
	elif k == "van":
		length = 5.15; width = 2.0; body_h = 0.78; body_y = 0.48 + body_h * 0.5; cabin_l = length * 0.70; cabin_h = 0.78; cabin_z = 0.32; wheel_r = 0.36
	elif k == "truck":
		length = 6.6; width = 2.18; body_h = 0.72; body_y = 0.58 + body_h * 0.5; cabin_l = 1.85; cabin_h = 1.15; cabin_z = -1.95; wheel_r = 0.45
	_add_box(root, "Body", Vector3(width, body_h, length), Vector3(0.0, body_y, 0.0), paint)
	if k == "truck":
		_add_box(root, "CargoBox", Vector3(width + 0.08, 1.95, length * 0.62), Vector3(0.0, 1.72, 0.95), paint)
		_add_box(root, "Cab", Vector3(width * 0.94, cabin_h, cabin_l), Vector3(0.0, 0.72 + cabin_h * 0.5, cabin_z), paint)
		_add_box(root, "Windshield", Vector3(width * 0.80, 0.52, 0.04), Vector3(0.0, 1.42, cabin_z - cabin_l * 0.5 - 0.022), glass)
		for sx in [-1.0, 1.0]:
			_add_box(root, "SideGlass", Vector3(0.04, 0.48, cabin_l * 0.52), Vector3(sx * (width * 0.472), 1.40, cabin_z - 0.10), glass)
	else:
		_add_box(root, "CabinGlass", Vector3(width * 0.84, cabin_h, cabin_l), Vector3(0.0, body_y + body_h * 0.5 + cabin_h * 0.5 - 0.03, cabin_z), glass)
		_add_box(root, "Roof", Vector3(width * 0.78, 0.085, cabin_l * 0.78), Vector3(0.0, body_y + body_h * 0.5 + cabin_h + 0.01, cabin_z + 0.04), paint)
		# 引擎盖与后备厢的轻微高低层次
		_add_box(root, "Hood", Vector3(width * 0.90, 0.10, length * 0.26), Vector3(0.0, body_y + body_h * 0.5 + 0.02, -length * 0.33), paint)
		_add_box(root, "Trunk", Vector3(width * 0.90, 0.09, length * 0.18), Vector3(0.0, body_y + body_h * 0.5 + 0.015, length * 0.37), paint)
	var wheel_z := length * 0.31
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var wm := CylinderMesh.new()
			wm.top_radius = wheel_r
			wm.bottom_radius = wheel_r
			wm.height = 0.24
			wm.radial_segments = 20
			wm.rings = 2
			wm.material = rubber
			var wi := MeshInstance3D.new()
			wi.name = "Wheel"
			wi.mesh = wm
			wi.position = Vector3(sx * (width * 0.5 - 0.05), wheel_r, sz * wheel_z)
			wi.rotation.z = PI * 0.5
			root.add_child(wi)
			var hm := CylinderMesh.new()
			hm.top_radius = wheel_r * 0.56
			hm.bottom_radius = wheel_r * 0.56
			hm.height = 0.255
			hm.radial_segments = 16
			hm.rings = 1
			hm.material = rim
			var hi := MeshInstance3D.new()
			hi.name = "Rim"
			hi.mesh = hm
			hi.position = wi.position
			hi.rotation.z = PI * 0.5
			root.add_child(hi)
	for sx in [-1.0, 1.0]:
		_add_box(root, "Headlight", Vector3(0.34, 0.14, 0.045), Vector3(sx * width * 0.32, body_y + 0.06, -length * 0.5 - 0.012), head)
		_add_box(root, "Taillight", Vector3(0.32, 0.13, 0.045), Vector3(sx * width * 0.32, body_y + 0.05, length * 0.5 + 0.012), tail)
	root.set_meta("vehicle_model_id", "fallback_" + k)
	root.set_meta("vehicle_length", length)
	root.set_meta("vehicle_width", width)
	root.set_meta("vehicle_height", 1.6 if k != "truck" else 2.8)
	root.set_meta("vehicle_fallback", true)
	_attach_vehicle_snow(root)
	return root

## 公路车辆（车流与院落停放车共用）统一接入全局天气层：下雪时车顶/引擎盖按全局雪量与雪厚覆雪，
## 与房屋、铁路车辆共用同一个 snow_coat 材质链，不需要任何单车单独配置。
func _attach_vehicle_snow(root: Node3D) -> void:
	if root == null:
		return
	root.add_to_group("rain_vehicles")
	PropMeshFactory.attach_snow_coat_to_tree(root, false, Transform3D.IDENTITY, null, true)

static func _add_box(parent: Node3D, name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi
