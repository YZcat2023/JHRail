class_name TrailerVisual
extends Node3D
## 程序化拖车外观（棚车 / 敞车 / 客车），按编组顺序挂在机车后方，沿同一条连续轨道采样摆放。

var track: TrackPath
var consist: Consist
var include_first := false
var _items: Array = []
const LOCO_LENGTH := 21.5
const COUPLER_GAP := 1.35

## include_first=false：第一辆车交由 TrainNode 的机车模型显示（主列车）；
## include_first=true：整段编组全部由本节点绘制（解挂后独立留在轨道上的车列）。
func setup(p_track: TrackPath, p_consist: Consist, p_include_first: bool = false) -> void:
	track = p_track
	consist = p_consist
	include_first = p_include_first
	for c in get_children():
		c.queue_free()
	_items.clear()
	if consist.vehicles.is_empty():
		return
	var offsets := consist.placement_offsets()
	for i in consist.vehicles.size():
		if i == 0 and not include_first:
			# 第一辆车（主可动车辆）由 TrainNode 的 GLB / 回退模型显示。
			continue
		var v: VehicleSpec = consist.vehicles[i]
		var node := _build_car(v) if v.kind == "trailer" else _build_powered_visual(v)
		add_child(node)
		_items.append({"node": node, "behind": float(offsets[i]), "index": i, "interior": null})
	sync_to_track(0.0)

## 主列车解挂后截短到前缀编组：保留仍在运行的车辆节点，释放被解挂的后部节点。
func retain_prefix(new_consist: Consist) -> void:
	consist = new_consist
	var keep := new_consist.vehicles.size()
	var kept: Array = []
	for it in _items:
		if int(it.get("index", -1)) < keep:
			kept.append(it)
		else:
			var node := it.get("node", null) as Node3D
			if node != null and is_instance_valid(node):
				node.queue_free()
	_items = kept

func trailer_count() -> int:
	return _items.size()

func sync_to_track(head_s: float) -> void:
	for it in _items:
		var s: float = head_s - float(it["behind"])
		(it["node"] as Node3D).global_transform = track.sample_transform(s)

func _build_powered_visual(v: VehicleSpec) -> Node3D:
	# 仅当编组里有第二台及以上可动车辆时使用；首台可动车辆由 TrainNode 的 GLB 显示。
	var root := Node3D.new()
	root.name = "Powered_" + v.id
	var L := v.length_m
	var ext := Node3D.new()
	ext.name = "Exterior"
	root.add_child(ext)
	_box(ext, Vector3(3.05, 2.85, L - 0.7), Vector3(0, 2.25, 0), Color(0.07, 0.28, 0.17), 0.45, 0.35, true)
	_box(ext, Vector3(3.10, 0.48, L - 0.9), Vector3(0, 1.28, 0), Color(0.86, 0.84, 0.76), 0.5, 0.1, true)
	_box(ext, Vector3(2.45, 0.32, maxf(L - 4.2, 3.0)), Vector3(0, 3.82, 0.3), Color(0.08, 0.08, 0.09), 0.7, 0.3, true)
	for bz in [-L * 0.33, 0.0, L * 0.33]:
		_box(ext, Vector3(2.1, 0.42, 2.4), Vector3(0, 0.72, bz), Color(0.075, 0.075, 0.08), 0.7, 0.4)
		for wz in [-0.72, 0.72]:
			for sx in [-0.74, 0.74]:
				var wheel := MeshInstance3D.new()
				var wm := CylinderMesh.new()
				wm.top_radius = 0.58
				wm.bottom_radius = 0.58
				wm.height = 0.15
				wm.radial_segments = 14
				wheel.mesh = wm
				wheel.material_override = _mat(Color(0.07, 0.07, 0.075), 0.65, 0.5)
				wheel.rotation.z = PI * 0.5
				wheel.position = Vector3(sx, 0.58, bz + wz)
				ext.add_child(wheel)
	return root

func _mat(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m

func _box(root: Node3D, size: Vector3, pos: Vector3, color: Color, roughness: float, metallic: float, vehicle_paint: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	var m := _mat(color, roughness, metallic)
	if vehicle_paint:
		m.set_meta("jhrail_vehicle_paint", true)
	mi.material_override = m
	mi.position = pos
	root.add_child(mi)
	return mi

func _build_car(v: VehicleSpec) -> Node3D:
	var root := Node3D.new()
	root.name = "Trailer_" + v.id
	var L := v.length_m
	var ext := Node3D.new()
	ext.name = "Exterior"
	root.add_child(ext)
	if v.id == "boxcar":
		_box(ext, Vector3(3.05, 2.9, L - 0.5), Vector3(0, 2.55, 0), Color(0.40, 0.23, 0.16), 0.72, 0.15, true)
		_box(ext, Vector3(3.1, 0.24, L - 0.35), Vector3(0, 4.12, 0), Color(0.20, 0.21, 0.22), 0.8, 0.2, true)
		for zz in [-1.7, 1.7]:
			_box(ext, Vector3(3.12, 2.25, 1.9), Vector3(0, 2.5, zz), Color(0.33, 0.18, 0.12), 0.72, 0.15, true)
		for zz in [-4.6, 4.6]:
			_box(ext, Vector3(3.08, 0.08, 4.0), Vector3(0, 3.55, zz), Color(0.30, 0.17, 0.12), 0.75, 0.1, true)
	elif v.id == "flatcar":
		_box(ext, Vector3(3.0, 0.28, L - 0.4), Vector3(0, 1.25, 0), Color(0.30, 0.29, 0.28), 0.62, 0.45, true)
		for zz in [-L * 0.5 + 0.28, L * 0.5 - 0.28]:
			_box(ext, Vector3(3.0, 0.85, 0.12), Vector3(0, 1.78, zz), Color(0.30, 0.29, 0.28), 0.62, 0.45, true)
		_box(ext, Vector3(2.45, 0.85, L - 1.7), Vector3(0, 1.86, 0), Color(0.065, 0.065, 0.07), 0.96, 0.0)
		_box(ext, Vector3(1.9, 0.5, L - 3.4), Vector3(0, 2.5, 0), Color(0.055, 0.055, 0.06), 0.96, 0.0)
	else:
		_box(ext, Vector3(3.05, 2.85, L - 0.3), Vector3(0, 2.55, 0), Color(0.10, 0.25, 0.16), 0.48, 0.25, true)
		_box(ext, Vector3(3.1, 0.22, L - 0.2), Vector3(0, 4.05, 0), Color(0.33, 0.35, 0.37), 0.6, 0.3, true)
		for sx in [-1.55, 1.55]:
			_box(ext, Vector3(0.04, 0.62, L - 2.6), Vector3(sx, 2.95, 0), Color(0.09, 0.13, 0.18), 0.15, 0.5)
			_box(ext, Vector3(0.045, 0.12, L - 2.4), Vector3(sx * 1.005, 2.2, 0), Color(0.78, 0.68, 0.28), 0.5, 0.2, true)
	# 转向架 + 车轮
	for bz in [-L * 0.32, L * 0.32]:
		_box(ext, Vector3(2.3, 0.42, 3.1), Vector3(0, 0.72, bz), Color(0.08, 0.08, 0.085), 0.7, 0.4)
		for wz in [-0.95, 0.95]:
			for sx in [-0.72, 0.72]:
				var wheel := MeshInstance3D.new()
				var wm := CylinderMesh.new()
				wm.top_radius = 0.45
				wm.bottom_radius = 0.45
				wm.height = 0.14
				wm.radial_segments = 14
				wheel.mesh = wm
				wheel.material_override = _mat(Color(0.07, 0.07, 0.075), 0.65, 0.5)
				wheel.rotation.z = PI * 0.5
				wheel.position = Vector3(sx, 0.45, bz + wz)
				ext.add_child(wheel)
	# 车钩
	_box(ext, Vector3(0.25, 0.25, 0.95), Vector3(0, 0.95, L * 0.5 + 0.15), Color(0.12, 0.12, 0.13), 0.6, 0.6)
	_box(ext, Vector3(0.25, 0.25, 0.95), Vector3(0, 0.95, -L * 0.5 - 0.15), Color(0.12, 0.12, 0.13), 0.6, 0.6)
	return root

func get_vehicle_node(vehicle_index: int) -> Node3D:
	for it in _items:
		if int(it.get("index", -1)) == vehicle_index:
			return it["node"] as Node3D
	return null

## vehicle_index >= 0 时隐藏该车外侧网格并显示其极简内饰；-1 恢复全部外侧网格。
func set_interior_active(vehicle_index: int) -> void:
	for it in _items:
		var node := it["node"] as Node3D
		if node == null:
			continue
		var active := int(it.get("index", -1)) == vehicle_index
		var ext := node.get_node_or_null("Exterior") as Node3D
		if ext != null:
			ext.visible = not active
		var interior: VehicleInterior = it.get("interior", null)
		if active and interior == null:
			var idx := int(it["index"])
			interior = VehicleInterior.build(consist.vehicles[idx])
			node.add_child(interior)
			it["interior"] = interior
		if interior != null:
			interior.visible = active
