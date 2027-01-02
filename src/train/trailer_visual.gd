class_name TrailerVisual
extends Node3D
## 程序化拖车外观（棚车 / 敞车 / 客车），按编组顺序挂在机车后方，沿同一条连续轨道采样摆放。

var track: TrackPath
var consist: Consist
var include_first := false
var _items: Array = []
var _last_head_s := NAN
var _roll_distance := 0.0
const COUPLER_GAP := 1.35

var _door_targets := {-1:false,1:false}

func command_doors(side: int, opened: bool, speed_kmh: float) -> bool:
	if not _door_targets.has(side) or (opened and absf(speed_kmh)>.01):
		return false
	var supported := false
	for item in _items:
		if item.node.has_method("set_doors"):
			item.node.set_doors(side,opened)
			supported = true
	_door_targets[side] = opened and supported
	return supported

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or event.get_modifiers_mask()!=0:
		return
	if event.keycode not in [KEY_COMMA,KEY_PERIOD] or include_first:
		return
	var scene := get_tree().current_scene
	var train := get_parent() as TrainNode
	if not scene or not train or train.sim==null or scene.get_node_or_null("Train")!=train:
		return
	if train.trailer_visual!=self or get_viewport().gui_get_focus_owner() is LineEdit or get_viewport().gui_get_focus_owner() is TextEdit:
		return
	if scene.get("_paused") or (scene.get("home") and scene.home.is_open()) or (scene.get("hud") and scene.hud.is_overlay_open()):
		return
	var side := -1 if event.keycode==KEY_COMMA else 1
	if command_doors(side,not _door_targets[side],train.sim.speed_kmh()):
		get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	var scene := get_tree().current_scene
	if not scene or _items.is_empty():
		return
	var sky := scene.get_node_or_null("Weather") as WeatherSystem
	if sky and sky.model:
		var height := sky.model.sun_direction(sky.model.time_hours).y
		for item in _items:
			if item.node.has_method("set_sun_height"):
				item.node.set_sun_height(height)
	if not include_first and (_door_targets[-1] or _door_targets[1]):
		var train := get_parent() as TrainNode
		if train and train.sim and absf(train.sim.speed_kmh())>.01:
			for side in [-1,1]:
				if _door_targets[side]: command_doors(side,false,0.)

## include_first=false：第一辆车交由 TrainNode 的机车模型显示（主列车）；
## include_first=true：整段编组全部由本节点绘制（解挂后独立留在轨道上的车列）。
func setup(p_track: TrackPath, p_consist: Consist, p_include_first: bool = false) -> void:
	track = p_track
	consist = p_consist
	include_first = p_include_first
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_items.clear()
	_door_targets = {-1:false,1:false}
	if consist.vehicles.is_empty():
		return
	var offsets := consist.placement_offsets()
	for i in consist.vehicles.size():
		if i == 0 and not include_first:
			# 第一辆车（主可动车辆）由 TrainNode 的 GLB / 回退模型显示。
			continue
		var v: VehicleSpec = consist.vehicles[i]
		var node := _build_car(v) if v.kind == "trailer" or (v.raw.get("scene_trailer",false) and v.raw.get("integrated_interior",false)) else _build_powered_visual(v)
		if node == null:
			return
		add_child(node)
		_items.append({"node": node, "behind": float(offsets[i]), "index": i, "interior": null, "bogies": _collect_bogies(node), "wheels": _collect_wheels(node)})
	sync_to_track(0.0)
	_link_air_lines()
	_update_tail_signal()

func _sync_noses() -> void:
	for i in consist.vehicles.size():
		var spec: VehicleSpec = consist.vehicles[i]
		if not spec.raw.has("nose_reach_m"): continue
		var instance := get_vehicle_node(i)
		if i==0 and not include_first: instance = get_parent() as Node3D
		var body: Node3D = instance.loco_model if instance is TrainNode else instance
		if body == null or not body.has_method("set_nose_coupled"): continue
		var first := i if spec.raw.get("yard_reverse",false) else i-1
		var joined := first>=0 and first+1<consist.vehicles.size() \
			and Consist.nose_pair(consist.vehicles[first],consist.vehicles[first+1])
		body.call("set_nose_coupled",joined)

func _update_tail_signal() -> void:
	_sync_noses()
	for item in _items:
		var coach: Node3D = item.node
		if coach.has_method("set_tail_end"):
			coach.call("set_tail_end",1 if int(item.index)==consist.vehicles.size()-1 else 0)

# Only neighbours in this consist are coupled; nearby static rolling stock is unrelated.
func _link_air_lines() -> void:
	for it in _items:
		var car: Node3D = it.node
		if not car.has_method("link_end"): continue
		for end in [-1,1]:
			var index: int = int(it.index) + int(end)
			var neighbour := get_vehicle_node(index)
			if index==0 and not include_first and get_parent() is TrainNode:
				var lead:Node3D=(get_parent() as TrainNode).loco_model
				if lead and lead.has_method("link_end") and consist.vehicles[0].raw.get("integrated_interior",false):
					neighbour=lead
					lead.link_end(1,car,consist.vehicles[int(it.index)].length_m*.5)
			if index < 0 or index >= consist.vehicles.size():
				car.link_end(end,null)
				continue
			if neighbour != null and neighbour.has_method("link_end"):
				car.link_end(end,neighbour,consist.vehicles[index].length_m*.5)
				continue
			var half := consist.vehicles[index].length_m*.5
			if neighbour == null:
				neighbour = Node3D.new()
				neighbour.name = "LeadPipePivot"
				add_child(neighbour)
				neighbour.global_transform = track.sample_transform(_last_head_s) if track != null else Transform3D.IDENTITY
			car.link_end(end,neighbour,half)
			var pipe := preload("res://assets/yz22_rebuilt/train_pipe.gd").new()
			pipe.name = "MatingPipe"
			pipe.setup(-end)
			pipe.position.z = -end*(half-11.82)
			pipe.target = car
			pipe.offset = 11.82
			neighbour.add_child(pipe)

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
				node.hide()
				node.queue_free()
	_items = kept
	_update_tail_signal()
	if not include_first and keep == 1:
		var pivot := get_node_or_null("LeadPipePivot")
		if pivot != null:
			remove_child(pivot)
			pivot.queue_free()
	for it in _items:
		if int(it.index) == keep-1:
			if it.node.has_method("link_end"): it.node.link_end(1,null)
			for part in it.node.get_children():
				if part.name.begins_with("MatingPipe") and part.direction == 1: part.queue_free()

func trailer_count() -> int:
	return _items.size()

func sync_to_track(head_s: float) -> void:
	if track == null:
		return
	if not is_nan(_last_head_s):
		var ds := wrapf(head_s - _last_head_s, -track.length * 0.5, track.length * 0.5)
		# 传送/换线会造成大跳变，不把它算成走行距离，避免轮对瞬间狂转。
		if absf(ds) <= 5.0:
			_roll_distance += ds
	_last_head_s = head_s
	var lead := get_node_or_null("LeadPipePivot") as Node3D
	if lead != null: lead.global_transform = track.sample_transform(head_s)
	for it in _items:
		var s: float = head_s - float(it["behind"])
		var node := it["node"] as Node3D
		if node == null:
			continue
		node.global_transform = track.sample_transform(s)
		_sync_bogies(it, s)
		_sync_wheels(it)
		if node is TrainNode:
			node.sync_driven_clips(_roll_distance, INF)

func _heading_of(b: Basis) -> float:
	var f := -b.z
	return atan2(-f.x, -f.z)

## 每台转向架绕自身立轴偏转：取其里程处的轨道切线，与车体航向求差。
## 车体仍保持在原采样点，因此外部定位/拾取语义不变，只有转向架相对车体转动。
func _sync_bogies(it: Dictionary, s: float) -> void:
	var node := it["node"] as Node3D
	if node == null:
		return
	var body_yaw := _heading_of(node.global_transform.basis)
	for b in it.get("bogies", []):
		var n := b["node"] as Node3D
		if n == null or not is_instance_valid(n):
			continue
		var xf := track.sample_transform(s + float(b["offset"]))
		var delta := wrapf(_heading_of(xf.basis) - body_yaw, -PI, PI)
		n.rotation.y = float(b["rest_y"]) + delta

func _sync_wheels(it: Dictionary) -> void:
	var spec: VehicleSpec = consist.vehicles[int(it.index)]
	var sign_z := -1.0 if spec.raw.has("nose_reach_m") and spec.raw.get("yard_reverse",false) else 1.0
	for w in it.get("wheels", []):
		var n := w["node"] as Node3D
		if n == null or not is_instance_valid(n):
			continue
		var angle:=sign_z*_roll_distance / maxf(float(w["radius"]), 0.05)
		if w.has("rest_z"):
			n.rotation.z=float(w.rest_z)-angle
		else:
			n.rotation.y=float(w.rest_y)-angle

func _collect_bogies(root: Node3D) -> Array:
	var out: Array = []
	for n in root.find_children("bogey_*", "Node3D", true, false):
		var tr := _local_transform_in(root, n as Node3D)
		out.append({"node": n, "offset": -tr.origin.z, "rest_y": (n as Node3D).rotation.y})
	return out

func _collect_wheels(root: Node3D) -> Array:
	var out: Array = []
	for n in root.find_children("wheel_*", "Node3D", true, false):
		var radius := float(n.get_meta("roll_radius", 0.0))
		if radius <= 0.0:
			continue
		if n.get_meta("roll_axis","y")=="z":
			out.append({"node":n,"radius":radius,"rest_z":(n as Node3D).rotation.z})
		else:
			out.append({"node": n, "radius": radius, "rest_y": (n as Node3D).rotation.y})
	return out

func _local_transform_in(root: Node3D, n: Node3D) -> Transform3D:
	var tr := Transform3D.IDENTITY
	var p: Node = n
	while p != null and p != root:
		if p is Node3D:
			tr = (p as Node3D).transform * tr
		p = p.get_parent()
	return tr

func _build_powered_visual(v: VehicleSpec) -> Node3D:
	# Use the same model normalization and plugin pivots as the lead unit.
	var unit := TrainNode.new()
	unit.name = "Powered_" + v.id
	unit.remote_silent = true
	unit.sim = TrainSim.new(Consist.new().add(v))
	unit._load_model()
	if not unit.model_loaded:
		push_error("无法加载编组机车模型：" + v.id)
	else:
		unit._setup_plugin_parts()
	unit.set_process(false)
	return unit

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
	if preload("vehicle_edits.gd").replaced(v):
		return preload("vehicle_edits.gd").fitted_model(v)
	if v.raw.get("scene_trailer", false) and v.model_path.begins_with("res://plugins/vehicles/"):
		var scene := load(v.model_path) as PackedScene
		var car := scene.instantiate() as Node3D
		preload("body_info.gd").apply_to(car,v)
		return car
	if v.id == "yz22":
		var settings := preload("res://assets/yz22_rebuilt/settings.gd")
		if not v.raw.has("coach_options"): v.raw["coach_options"] = settings.randomize_record(settings.saved())
		var config: Dictionary = v.raw.coach_options.duplicate(true)
		config.open = false
		if v.raw.has("formation"):
			config.merge(v.raw.formation,true)
		if not v.raw.has("formation") and consist != null and settings.valid_train(consist.train_number): config.train = consist.train_number
		return preload("res://assets/yz22_rebuilt/factory.gd").create(config)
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
	# 转向架 + 车轮：轮对收进转向架枢轴，过弯时整台转向架绕立轴偏转。
	var car_bogie_index := 0
	for bz in [-L * 0.32, L * 0.32]:
		var bogie := Node3D.new()
		bogie.name = "bogey_%d" % car_bogie_index
		bogie.position = Vector3(0, 0, bz)
		ext.add_child(bogie)
		_box(bogie, Vector3(2.3, 0.42, 3.1), Vector3(0, 0.72, 0), Color(0.08, 0.08, 0.085), 0.7, 0.4)
		var axle_index := 0
		for wz in [-0.95, 0.95]:
			for sx in [-0.72, 0.72]:
				var axle := Node3D.new()
				axle.rotation.z = PI * 0.5
				axle.position = Vector3(sx, 0.45, wz)
				bogie.add_child(axle)
				var wheel := MeshInstance3D.new()
				wheel.name = "wheel_%d_%d" % [car_bogie_index, axle_index]
				var wm := CylinderMesh.new()
				wm.top_radius = 0.45
				wm.bottom_radius = 0.45
				wm.height = 0.14
				wm.radial_segments = 14
				wheel.mesh = wm
				wheel.material_override = _mat(Color(0.07, 0.07, 0.075), 0.65, 0.5)
				wheel.set_meta("roll_radius", 0.45)
				axle.add_child(wheel)
				axle_index += 1
		car_bogie_index += 1
	# 车钩
	var hook_center := (L + Consist.VEHICLE_GAP_M - 0.95) * 0.5
	for end in [-1.0, 1.0]:
		_box(ext, Vector3(0.25, 0.25, 0.95), Vector3(0, Consist.COUPLER_Y, end * hook_center), Color(0.12, 0.12, 0.13), 0.6, 0.6)
	return root

func get_vehicle_node(vehicle_index: int) -> Node3D:
	for it in _items:
		if int(it.get("index", -1)) == vehicle_index:
			return it["node"] as Node3D
	return null

## 22B 车厢驾驶位：隐藏这节车自己的车体网格，换成「整段内饰 + 前端带窗司机位」。
## YZ22 的节点本身就是 GLB 根（带 link_end），所以只隐藏它的车体子节点，内饰作为兄弟留在同一节点下。
func set_cab_view_active(vehicle_index: int) -> void:
	for it in _items:
		var node := it["node"] as Node3D
		if node == null:
			continue
		var active := int(it.get("index", -1)) == vehicle_index
		var cab: VehicleInterior = it.get("cab_interior", null)
		if active and cab == null:
			var idx := int(it["index"])
			if idx < 0 or idx >= consist.vehicles.size():
				continue
			cab = VehicleInterior.build_coach_cab(consist.vehicles[idx])
			node.add_child(cab)
			it["cab_interior"] = cab
		if node.has_method("set_exterior_enabled"):
			node.set_exterior_enabled(not active)
		else:
			for child in node.get_children():
				if child is Node3D and child != cab and child != it.interior:
					child.visible = not active
		if cab != null:
			cab.visible = active
		var plain: VehicleInterior = it.get("interior", null)
		if plain != null and active:
			plain.visible = false

## vehicle_index >= 0 时隐藏该车外侧网格并显示其极简内饰；-1 恢复全部外侧网格。
func set_interior_active(vehicle_index: int) -> void:
	for it in _items:
		var node := it["node"] as Node3D
		if node == null:
			continue
		var active := int(it.get("index", -1)) == vehicle_index
		if node.has_method("link_end") or consist.vehicles[int(it.index)].raw.get("integrated_interior",false): continue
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
