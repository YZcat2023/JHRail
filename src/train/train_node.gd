class_name TrainNode
extends Node3D
## 列车视觉节点：第一辆可动车辆加载 HST 导出的韶山一型电力机车 GLB（自动适配长度/朝向/落地），
## 拖车与后续可动车辆交给 TrailerVisual 沿同一条 TrackPath 跟随；附带前照灯。

const LOCO_SCENE_PATH := "res://assets/models/ss1/ss1_r24.glb"
const MOBILE_LOD0_PATH := "res://assets/models/ss1/ss1_mobile_lod0.scn"
# 编组的车体基准，不含外伸车钩；间距由 Consist 另计。
const TARGET_LOCO_LENGTH := 19.4
# R24 在 0.16 比例下，轮缘比轨头上方的滚动踏面低约 29 mm。
const SS1_FLANGE_DEPTH := 0.029
const SS1_ROLL_RADIUS := 0.491
const SS1_WIRE_Y := preload("res://src/core/catenary.gd").HEIGHT
var _collectors: Array[Dictionary] = []
var _raised_end := 0
const SS1_HULL_PREFIX := "SS1 | 连续外蒙皮"
const SS1_BOGIE_PAINT := ["构架", "每轴外罩", "轴箱、均衡梁", "端盖、悬挂件", "簧圈", "管路与拉杆"]
const PLUGIN_PART_PREFIXES := ["bogey_", "wheel_", "wiper_", "pantograph_", "light_s_", "light_m_", "light_l_"]
# [能量倍率, 射程 m, 光锥半角 deg]；第三方便用 light_s / light_m / light_l 命名控制档位。
const LIGHT_TIER_CONFIG := {
	"l": [1.0, 95.0, 24.0],
	"m": [0.55, 34.0, 36.0],
	"s": [0.32, 16.0, 42.0],
}
# HST 导出的 GLB 把旧件留档/布尔刀具集合也带了出来（超长斜撑、悬空雨刮、旧受电弓等），
# 它们会把整体 AABB 拉到一百多米、把机车定位到半空；按名称 + 主壳包络剔除。
const SS1_DROP_KEYWORDS := ["前面竖撑", "翼端斜撑", "翼前斜撑", "侧翼与实腹梁连接", "雨刮臂", "雨刮片", "弓", "横轴", "平衡连杆", "滑板框", "线母件"]
const DEFAULT_HORN_AUDIO := "res://assets/audio/ss1_horn.wav"
const DEFAULT_ENGINE_AUDIO := "res://assets/audio/ss1_engine_loop.wav"
const DEFAULT_RAIL_JOINT_AUDIO := "res://assets/audio/default_rail_joint.wav"

var sim: TrainSim
var track: TrackPath
var model_root: Node3D
var loco_model: Node3D
const SS1_FAR_ENTER_M := 38.0
const SS1_FAR_EXIT_M := 32.0
var _ss1_far: MeshInstance3D
var _ss1_near_layers := {}
var _ss1_roof_snow: MeshInstance3D
var trailer_visual: TrailerVisual
var detached_root: Node3D
var detached_cuts: Array = []
var detached_seq := 0
var headlights: Array = []
var tail_lights: Array = []
var model_loaded := false
## 联机时对方车体：不要在本机播放它的引擎/风笛，声音由 JHRailRemoteTrains 用 3D 音源接管。
var remote_silent := false
var model_info: Dictionary = {"loaded": false}
var headlight_energy := 3.0
var _loco_interior: VehicleInterior
var engine_player: AudioStreamPlayer
var horn_player: AudioStreamPlayer
var joint_player: AudioStreamPlayer
var _joint_phase := 0.0
var _joint_distance := 18.0
var _engine_pitch := 0.78
var _engine_db := -36.0
var wiper_intensity := 0.0
var _wheel_rolls: Array = []
var _bogie_pivots: Array = []
var _simple_anims: Array = []
var _clip_anims: Array = []
var _anim_time := 0.0
## 上一次 sync_to_track 用的渲染里程（物理里程 + 本帧未消化的余量），轮对滚动也按它算。
var _render_s := 0.0
var _exterior_window_root: Node3D
var _window_rain_items: Array = []
var smoke_particles: GPUParticles3D
var _smoke_process: ParticleProcessMaterial

func setup(p_sim: TrainSim, p_track: TrackPath) -> void:
	add_to_group("rain_vehicles")
	sim = p_sim
	track = p_track
	_render_s = float(sim.s)
	_load_model()
	if not model_loaded:
		_add_fallback_loco()
	detached_root = Node3D.new()
	detached_root.name = "DetachedConsists"
	detached_root.top_level = true
	add_child(detached_root)
	trailer_visual = TrailerVisual.new()
	trailer_visual.name = "TrailingVehicles"
	# 拖车由轨道采样直接写世界变换；不继承机车父节点的中间帧变换，
	# 避免父节点与拖车层在渲染帧内不同步导致车厢闪烁。
	trailer_visual.top_level = true
	add_child(trailer_visual)
	trailer_visual.setup(track, sim.consist)
	# 全局参数化凹凸：给没有自定义法线的车体材质叠加 vehicle_gentle；必须在雪层 next_pass 之前。
	# SS1 GLB 的顶点仍以原始 121m 模型单位保存，整体由 model_root 缩放到 19.4m；
	# 三平面 UV 在物体空间计算，因此机车需按 model_root 缩放补偿，才能和程序化拖车保持同样的世界凹凸密度。
	var vehicle_def := {"surface_group": "vehicle"}
	var loco_def: Dictionary = vehicle_def.duplicate()
	if model_root != null:
		var ms := model_root.scale
		var loco_scale := maxf((absf(ms.x) + absf(ms.y) + absf(ms.z)) / 3.0, 0.0001)
		var vehicle_style := SurfaceNormalManager.describe_style(vehicle_def)
		loco_def["normal_uv_scale"] = float(vehicle_style.get("uv_scale", 0.2)) * loco_scale
	SurfaceNormalManager.apply_to_tree(model_root, loco_def, "vehicle")
	SurfaceNormalManager.apply_to_tree(trailer_visual, vehicle_def, "vehicle")
	# 车顶积雪：在运行时给机车 GLB / 程序化拖车的材质加 next_pass 雪层，不改模型本身。
	if model_loaded:
		var bogie_paints := {}
		for mi in model_root.find_children("*", "MeshInstance3D", true, false):
			var bogie: bool = model_info.get("model_path") == LOCO_SCENE_PATH and _has_same_plugin_prefix_ancestor(mi, "bogey_")
			# Tune the instance paint before the wetness system records its dry state.
			for surface in mi.mesh.get_surface_count():
				var paint := mi.get_active_material(surface) as StandardMaterial3D
				# 仅压深转向架灰漆，保留抛光轮箍、红轮心和闸瓦原色。
				if bogie and paint != null and paint.resource_name.get_slice(" | ", 0) in SS1_BOGIE_PAINT:
					if not bogie_paints.has(paint):
						var dark := paint.duplicate() as StandardMaterial3D
						dark.albedo_color = paint.albedo_color.darkened(0.42)
						bogie_paints[paint] = dark
					mi.set_surface_override_material(surface, bogie_paints[paint])
					continue
				if paint == null or not (paint.resource_name.begins_with("0809 外蒙皮") or paint.resource_name in ["象牙白 · 飘带", "SS1 灯座侧漆"]):
					continue
				paint = paint.duplicate() as StandardMaterial3D
				paint.roughness = 0.36
				paint.metallic_specular = 0.68
				paint.clearcoat_enabled = true
				paint.clearcoat = 0.65
				paint.clearcoat_roughness = 0.24
				paint.set_meta("jhrail_vehicle_paint", true)
				mi.set_surface_override_material(surface, paint)
			if str(mi.name).begins_with(SS1_HULL_PREFIX) or "主灯直筒" in mi.name:
				mi.set_meta("solid_snow", true)
			if str(mi.name).begins_with(SS1_HULL_PREFIX):
				mi.set_meta("rain_hull", true)
	PropMeshFactory.attach_snow_coat_to_tree(model_root, true)
	PropMeshFactory.attach_snow_coat_to_tree(trailer_visual, true)
	if model_loaded:
		preload("res://src/weather/ledge_snow.gd").locomotive(self, model_root)
	_setup_plugin_parts()
	_setup_smoke()
	if model_loaded:
		_build_exterior_window_rain()
	_add_lights()
	if model_info.get("model_path") == LOCO_SCENE_PATH and preload("res://src/core/render_profile.gd").mobile_geometry():
		_setup_mobile_ss1()
	tag_mobile_train()
	if not remote_silent:
		_setup_audio()
	sync_to_track()

# Layer 20 marks actual opaque train fragments in the mobile ASR pass.
func tag_mobile_train() -> void:
	if not OS.has_feature("jh_arm_asr") or remote_silent:
		return
	for part: GeometryInstance3D in find_children("*","GeometryInstance3D",true,false):
		if part.layers != 0:
			part.set_layer_mask_value(20,true)
		if _ss1_near_layers.has(part):
			_ss1_near_layers[part] |= 1 << 19

func _setup_mobile_ss1() -> void:
	# 车顶雪盖独立于车壳；无雪时跳过整个网格，而非提交后再由片元 discard。
	_ss1_roof_snow = get_node_or_null("RoofSnow") as MeshInstance3D
	if _ss1_roof_snow != null:
		_ss1_roof_snow.visible = false
		_ss1_roof_snow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 切远景只改 LOD0 的绘制层，不隐藏动画骨架、子灯和车内视角的父节点。
	for part: MeshInstance3D in loco_model.find_children("*", "MeshInstance3D", true, false):
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if part.visible and not String(part.name).begins_with("pantograph_") and not String(part.name).begins_with("light_") and not _has_same_plugin_prefix_ancestor(part, "light_"):
			_ss1_near_layers[part] = part.layers
	var shadow := MeshInstance3D.new()
	shadow.name = "SS1Shadow"
	shadow.mesh = load("res://assets/models/ss1/ss1_mobile_shadow.res")
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	model_root.add_child(shadow)
	_ss1_far = MeshInstance3D.new()
	_ss1_far.name = "SS1Far"
	_ss1_far.mesh = load("res://assets/models/ss1/ss1_mobile_far.res")
	_ss1_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ss1_far.visible = false
	model_root.add_child(_ss1_far)

func _update_mobile_ss1() -> void:
	if _ss1_roof_snow != null:
		# 与 ledge_snow.gdshader 的覆盖率阈值一致。
		_ss1_roof_snow.visible = model_root.visible and sim.snow >= 0.035
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var p := to_local(cam.global_position)
	var box := vehicle_pick_bounds(0)
	var distance := p.distance_to(p.clamp(box.position, box.end))
	var far := distance > (SS1_FAR_EXIT_M if _ss1_far.visible else SS1_FAR_ENTER_M)
	if far == _ss1_far.visible:
		return
	_ss1_far.visible = far
	for part: MeshInstance3D in _ss1_near_layers:
		part.layers = 0 if far else _ss1_near_layers[part]

func _subtree_aabb(node: Node3D, acc: Transform3D) -> AABB:
	var has := false
	var result := AABB()
	if node is MeshInstance3D:
		result = acc * (node as MeshInstance3D).get_aabb()
		has = true
	for c in node.get_children():
		if c is Node3D:
			var ca := _subtree_aabb(c as Node3D, acc * (c as Node3D).transform)
			if ca.size != Vector3.ZERO:
				if not has:
					result = ca
					has = true
				else:
					result = result.merge(ca)
	return result if has else AABB()

func _collect_meshes(node: Node, out: Array) -> void:
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		_collect_meshes(c, out)

func _collect_meshes_aabb(node: Node, acc: Transform3D, out: Array) -> void:
	var my := acc
	if node is Node3D:
		my = acc * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		out.append({"node": node, "aabb": my * (node as MeshInstance3D).mesh.get_aabb()})
	for c in node.get_children():
		_collect_meshes_aabb(c, my, out)

func _count_mesh_tris(mi: MeshInstance3D) -> int:
	var t := 0
	if mi.mesh == null:
		return 0
	if mi.mesh is PrimitiveMesh:
		# PrimitiveMesh exposes its one surface as arrays, not ArrayMesh lengths.
		var arrays := (mi.mesh as PrimitiveMesh).get_mesh_arrays()
		var ids = arrays[Mesh.ARRAY_INDEX]
		return int((ids.size() if ids != null and not ids.is_empty() else arrays[Mesh.ARRAY_VERTEX].size()) / 3)
	for s in mi.mesh.get_surface_count():
		var idx_len: int = int(mi.mesh.surface_get_array_index_len(s))
		var arr_len: int = int(mi.mesh.surface_get_array_len(s))
		t += int((idx_len if idx_len > 0 else arr_len) / 3)
	return t

func _primary_vehicle() -> VehicleSpec:
	if sim == null or sim.consist == null or sim.consist.vehicles.is_empty():
		return null
	return sim.consist.vehicles[0]

func _vehicle_by_index(idx: int) -> VehicleSpec:
	if sim == null or sim.consist == null or idx < 0 or idx >= sim.consist.vehicles.size():
		return null
	return sim.consist.vehicles[idx]

func _target_loco_length() -> float:
	var v := _primary_vehicle()
	return v.length_m if v != null and v.length_m > 0.0 else TARGET_LOCO_LENGTH

func _is_plugin_part_node(node: Node) -> bool:
	var p := node
	while p != null and p != loco_model:
		var s := String(p.name)
		for pre in PLUGIN_PART_PREFIXES:
			if s.begins_with(String(pre)):
				return true
		p = p.get_parent()
	return false

const VehicleEdits := preload("vehicle_edits.gd")

func _load_model(bake_source := false) -> void:
	var primary := _primary_vehicle()
	var scene_path := LOCO_SCENE_PATH
	var target_length := TARGET_LOCO_LENGTH
	if primary != null:
		if primary.model_path != "":
			scene_path = primary.model_path
		if primary.length_m > 0.0:
			target_length = primary.length_m
	var baked := not bake_source and scene_path == LOCO_SCENE_PATH and preload("res://src/core/render_profile.gd").mobile_geometry()
	var resource_path := MOBILE_LOD0_PATH if baked else scene_path
	var replaced := primary != null and VehicleEdits.replaced(primary)
	if replaced:
		loco_model = VehicleEdits.instantiate_model(primary)
	else:
		if resource_path == "" or not ResourceLoader.exists(resource_path):
			return
		var packed := load(resource_path) as PackedScene
		if packed == null:
			return
		loco_model = packed.instantiate() as Node3D
	if loco_model == null:
		return
	model_root = Node3D.new()
	model_root.name = "LocoModelRoot"
	add_child(model_root)
	model_root.add_child(loco_model)
	if primary != null:
		preload("res://src/train/body_info.gd").apply_to(loco_model, primary)
	var entries: Array = []
	_collect_meshes_aabb(loco_model, Transform3D.IDENTITY, entries)
	if entries.is_empty():
		return
	# 以主车壳（连续外蒙皮）的包络作为归一化基准；插件部件不参与旧件剔除与越界过滤。
	var hull := AABB()
	var has_hull := false
	for e in entries:
		if String((e["node"] as Node).name).begins_with(SS1_HULL_PREFIX):
			hull = e["aabb"]
			has_hull = true
			break
	if not has_hull:
		for e in entries:
			if _is_plugin_part_node(e["node"] as Node):
				continue
			var eb: AABB = e["aabb"]
			hull = eb if not has_hull else hull.merge(eb)
			has_hull = true
	if not has_hull:
		for e in entries:
			var eb: AABB = e["aabb"]
			hull = eb if not has_hull else hull.merge(eb)
			has_hull = true
	var hx0 := hull.position.x
	var hy0 := hull.position.y
	var hz0 := hull.position.z
	var hx1 := hull.position.x + hull.size.x
	var hy1 := hull.position.y + hull.size.y
	var hz1 := hull.position.z + hull.size.z
	var kept: Array = []
	var dropped := 0
	for e in entries:
		var mi := e["node"] as MeshInstance3D
		var nm := String(mi.name)
		var b: AABB = e["aabb"]
		var lo := b.position
		var hi := b.position + b.size
		var ok := true
		if not baked and not replaced and not _is_plugin_part_node(mi):
			for kw in SS1_DROP_KEYWORDS:
				if nm.find(String(kw)) >= 0:
					ok = false
					break
			if ok:
				ok = lo.x >= hx0 - 6.0 and hi.x <= hx1 + 6.0 and lo.y >= hy0 - 5.0 and hi.y <= hy1 + 3.6 and lo.z >= hz0 - 1.3 and hi.z <= hz1 + 1.3
		mi.visible = ok
		if not ok:
			dropped += 1
		else:
			kept.append(e)
	if kept.is_empty():
		# 保险：万一过滤规则全部误伤，则恢复全部网格，退回整体 AABB 归一化。
		for e in entries:
			(e["node"] as MeshInstance3D).visible = true
		kept = entries
		dropped = 0
		hull = AABB()
		var first := true
		for e in kept:
			var eb2: AABB = e["aabb"]
			hull = eb2 if first else hull.merge(eb2)
			first = false
	var union := AABB()
	var min_y := 1.0e9
	var max_y := -1.0e9
	var tris := 0
	for i in kept.size():
		var e: Dictionary = kept[i]
		var b2: AABB = e["aabb"]
		union = b2 if i == 0 else union.merge(b2)
		min_y = minf(min_y, b2.position.y)
		max_y = maxf(max_y, b2.position.y + b2.size.y)
		tris += _count_mesh_tris(e["node"] as MeshInstance3D)
	if baked:
		# 简化后车壳和轮缘的极值会变化；三个层级必须保持同一轴心和轨顶高度。
		hull.size = loco_model.get_meta("source_hull")
	var along_x := hull.size.x >= hull.size.z
	var raw_len := hull.size.x if along_x else hull.size.z
	var shell_length := TARGET_LOCO_LENGTH if scene_path == LOCO_SCENE_PATH else target_length
	var sc := shell_length / maxf(raw_len, 0.001)
	model_root.rotation = Vector3(0.0, PI * 0.5, 0.0) if along_x else Vector3.ZERO
	if primary and primary.raw.has("nose_reach_m") and primary.raw.get("yard_reverse",false):
		model_root.rotation.y += PI
	model_root.scale = Vector3.ONE * sc
	var center := hull.position + hull.size * 0.5
	# 保留烘焙资产的公共原点；近模、远模和投影代理统一从轮缘基准移至踏面基准。
	if scene_path == LOCO_SCENE_PATH:
		model_root.position.y = -SS1_FLANGE_DEPTH
	loco_model.position = loco_model.get_meta("source_origin") if baked else Vector3(-center.x, -min_y, -center.z)
	if not baked and scene_path == LOCO_SCENE_PATH:
		# Align each coupler with the consist gap midpoint, not the cab skin.
		# Mobile packs these into StaticParts, so apply exactly once before baking.
		for hook: MeshInstance3D in loco_model.find_children("R11 车钩*","MeshInstance3D",true,false):
			var box: AABB = _node_transform_in_train(hook) * hook.get_aabb()
			var end := signf(box.get_center().z)
			var outer := box.end.z if end > 0.0 else box.position.z
			var offset := Vector3(0.0, Consist.COUPLER_Y - box.get_center().y, end * (shell_length + Consist.VEHICLE_GAP_M) * 0.5 - outer)
			hook.position += _node_transform_in_train(hook.get_parent()).basis.inverse() * offset
	model_loaded = true
	model_info = {
		"loaded": true, "raw_size": union.size, "hull_size": hull.size, "scale": sc,
		"meshes": kept.size(), "dropped": dropped, "tris": tris, "length": target_length,
		"mode": "mobile_lod0" if baked else "glb", "model_path": scene_path, "resource_path": resource_path,
		"model_name": primary.model_name if primary != null else "",
		"plugin_parts": _count_plugin_parts(),
	}
	print("[train] %s %s loaded: meshes=%d dropped=%d tris=%d raw_aabb=%s hull=%s ground_y=%.3f scale=%.4f" % [model_info["model_name"], model_info.mode, kept.size(), dropped, tris, str(union.size), str(hull.size), min_y * sc, sc])

func _count_plugin_parts() -> Dictionary:
	var out: Dictionary = {}
	if model_root == null:
		return out
	for pre in PLUGIN_PART_PREFIXES:
		var n := 0
		for c in model_root.find_children(String(pre) + "*", "Node3D", true, false):
			if not _has_same_plugin_prefix_ancestor(c as Node3D, String(pre)):
				n += 1
		out[String(pre).trim_suffix("_")] = n
	return out

func _has_same_plugin_prefix_ancestor(node: Node3D, prefix: String) -> bool:
	if node == null or model_root == null:
		return false
	var p := node.get_parent()
	while p != null and p != model_root:
		if String(p.name).begins_with(prefix):
			return true
		p = p.get_parent()
	return false

func _add_fallback_loco() -> void:
	model_root = Node3D.new()
	model_root.name = "FallbackLoco"
	add_child(model_root)
	var green := PropMeshFactory.mat(Color(0.07, 0.28, 0.17), 0.45, 0.35)
	var ivory := PropMeshFactory.mat(Color(0.86, 0.84, 0.76), 0.5, 0.1)
	var dark := PropMeshFactory.mat(Color(0.08, 0.08, 0.09), 0.7, 0.3)
	_add_box(model_root, Vector3(3.1, 3.0, 20.4), Vector3(0, 2.2, 0), green)
	_add_box(model_root, Vector3(3.14, 0.5, 19.6), Vector3(0, 1.25, 0), ivory)
	_add_box(model_root, Vector3(2.5, 0.35, 17.0), Vector3(0, 3.85, 0.5), dark)
	for z in [-7.0, 0.0, 7.0]:
		for sx in [-1.0, 1.0]:
			var wheel := MeshInstance3D.new()
			var wm := CylinderMesh.new()
			wm.top_radius = 0.62
			wm.bottom_radius = 0.62
			wm.height = 0.18
			wm.radial_segments = 16
			wheel.mesh = wm
			wheel.rotation.z = PI * 0.5
			wheel.position = Vector3(sx * 0.78, 0.62, z)
			wheel.material_override = dark
			model_root.add_child(wheel)
	model_info = {"loaded": false, "mode": "fallback", "meshes": 8, "tris": 0, "length": 20.4}

func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi

func _light_scale_for(tier: String, default_scale: float) -> float:
	var v := _primary_vehicle()
	if v != null and v.lights.get("scale") is Dictionary:
		var scales: Dictionary = v.lights["scale"]
		if scales.has(tier):
			return maxf(float(scales[tier]), 0.0)
	return default_scale

func _node_transform_in_train(n: Node3D) -> Transform3D:
	var tr := Transform3D.IDENTITY
	var p: Node = n
	while p != null and p != self:
		if p is Node3D:
			tr = (p as Node3D).transform * tr
		p = p.get_parent()
	return tr

func _add_spot_for_node(n: Node3D, tier: String) -> void:
	var cfg: Array = LIGHT_TIER_CONFIG.get(tier, LIGHT_TIER_CONFIG["l"])
	var scale := _light_scale_for(tier, float(cfg[0]))
	var sl := SpotLight3D.new()
	sl.add_to_group("rain_lights")
	sl.name = "Headlight_" + String(n.name).replace(" ", "_")
	var tr := _node_transform_in_train(n)
	sl.transform = Transform3D(tr.basis.orthonormalized(), tr.origin)
	sl.spot_range = float(cfg[1])
	sl.spot_angle = float(cfg[2])
	sl.spot_angle_attenuation = 1.2
	sl.spot_attenuation = 0.8
	if tier == "s":
		sl.light_color = Color(1.0, 0.62, 0.36)
	elif tier == "m":
		sl.light_color = Color(1.0, 0.86, 0.66)
	else:
		sl.light_color = Color(1.0, 0.94, 0.82)
	sl.light_energy = headlight_energy * scale
	sl.shadow_enabled = false
	sl.set_meta("light_tier", tier)
	sl.set_meta("energy_scale", scale)
	add_child(sl)
	headlights.append(sl)

func _add_default_headlights() -> void:
	var half := _target_loco_length() * 0.5
	for sx in [-0.95, 0.95]:
		var sl := SpotLight3D.new()
		sl.add_to_group("rain_lights")
		sl.name = "Headlight_%s" % ("L" if sx < 0.0 else "R")
		sl.position = Vector3(sx, 2.0, -half - 0.35)
		sl.spot_range = 95.0
		sl.spot_angle = 24.0
		sl.spot_angle_attenuation = 1.2
		sl.spot_attenuation = 0.8
		sl.light_color = Color(1.0, 0.94, 0.82)
		sl.light_energy = headlight_energy
		sl.shadow_enabled = false
		sl.set_meta("light_tier", "l")
		sl.set_meta("energy_scale", 1.0)
		add_child(sl)
		headlights.append(sl)

## 标志灯只在灯位附近补光。
## 不能当第二组前照灯，否则它的 95m 光锥 + 体积雾散射会整片照到车尾后方（雨夜发雾时丁达尔光铺满追尾镜头）。
func _add_tail_for_node(n: Node3D, tier: String) -> OmniLight3D:
	var cfg: Array = LIGHT_TIER_CONFIG.get(tier, LIGHT_TIER_CONFIG["l"])
	var mod_scale := _light_scale_for(tier, float(cfg[0]))
	# 尾灯只是灯位附近的小红色点光源：范围 1.8~2.4m、不投影、零体积散射，
	# 不能像前照灯那样用 16m 以上的光锥把车尾端面、车钩和后方道床整片染红。
	var tl := OmniLight3D.new()
	tl.name = "TailLight_" + String(n.name).replace(" ", "_")
	var tr := _node_transform_in_train(n)
	tl.transform = Transform3D(tr.basis.orthonormalized(), tr.origin)
	tl.omni_range = 1.5 + 0.4 * mod_scale
	tl.omni_attenuation = 2.0
	tl.light_color = Color(1.0, 0.16, 0.10)
	tl.light_energy = 0.22 * mod_scale
	tl.shadow_enabled = false
	tl.light_volumetric_fog_energy = 0.0
	tl.set_meta("tail_light", true)
	add_child(tl)
	tail_lights.append(tl)
	return tl

var cab_lamp := OmniLight3D.new()
var _cab_fixtures: Node3D
var lamp_groups := [[],[],[]]
var lamp_state := [false, false, false, false, false]
var marker_lenses: Array = []
var _white_lenses: Array = []
var _lamp_sign := 1

func switch_lamp(index: int, enabled: bool) -> void:
	if index < 0 or index >= lamp_state.size():
		return
	lamp_state[index] = enabled
	if index == 4:
		if _cab_fixtures != null:
			_cab_fixtures.visible = enabled
		else:
			cab_lamp.visible = enabled
	elif index < 3:
		if loco_model != null and loco_model.has_method(&"set_exterior_lamp"):
			loco_model.call(&"set_exterior_lamp", index, enabled)
		for light in lamp_groups[index]:
			light.visible = enabled
		for lens in _white_lenses:
			if lens.group == index:
				lens.mat.emission_enabled = enabled and lens.sign == _lamp_sign
		if index == 2:
			for entry in marker_lenses:
				var lit: bool = enabled and entry.rear_right
				entry.mat.emission_enabled = lit
				entry.light.visible = lit

# 白灯的光束和灯面必须同步；内侧红玻璃熄灯时只有本色，绝不自发光。
func _ss1_lens(red: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("590b09") if red else Color("bdc4c7")
	mat.roughness = 0.22
	mat.emission = Color("ff2919") if red else Color("fff1d6")
	mat.emission_energy_multiplier = 2.4 if red else 2.0
	return mat

func _ss1_lights() -> void:
	# 灯座下一排从外到内分别是白副灯、红标志灯。A/B 两端共用三个可换向光束。
	var fronts := {}
	for n: MeshInstance3D in model_root.find_children("light_*", "MeshInstance3D", true, false):
		var nm := String(n.name)
		var tr := _node_transform_in_train(n)
		var end_sign := 1 if tr.origin.z < 0.0 else -1
		var group := 0 if nm.begins_with("light_l_") else 1
		var inner := group == 1 and nm.right(1) in ["2","3"]
		var mat := _ss1_lens(inner)
		if group == 0:
			# 原模型的主灯是空筒；把弧面玻璃收在 1.226 模型单位的内孔里。
			var lens := MeshInstance3D.new()
			var glass := SphereMesh.new()
			glass.radius = 1.22
			glass.height = 2.44
			glass.radial_segments = 48
			glass.rings = 12
			lens.mesh = glass
			lens.scale = Vector3(1.0,1.0,0.072)
			lens.position.z = 0.10
			lens.material_override = mat
			n.add_child(lens)
		else:
			n.set_surface_override_material(0, mat)
		if inner:
			var tail := _add_tail_for_node(n,"m")
			marker_lenses.append({"mesh":n, "mat":mat, "light":tail, "rear_right":false})
			continue
		var slot := 0 if group == 0 else signi(roundi(tr.origin.x * 10.0))
		var entry := {"node":n, "mat":mat, "group":group, "sign":end_sign, "slot":slot, "tr":tr}
		_white_lenses.append(entry)
		if end_sign == 1:
			_add_spot_for_node(n, "l" if group == 0 else "m")
			fronts[slot] = headlights.back()
	for entry in _white_lenses:
		entry.spot = fronts[entry.slot]
	_aim_ss1_lights()

func _aim_ss1_lights() -> void:
	_lamp_sign = sim.travel_sign
	for entry in _white_lenses:
		if entry.sign == _lamp_sign:
			var tr: Transform3D = entry.tr
			entry.spot.transform = Transform3D(tr.basis.orthonormalized(), tr.origin)
			entry.spot.name = "Headlight_" + String(entry.node.name).replace(" ", "_")
	for entry in marker_lenses:
		var pos: Vector3 = entry.light.position * _lamp_sign
		entry.rear_right = pos.z > 0.0 and pos.x > 0.0
		entry.light.set_meta("rear_right", entry.rear_right)
	for i in 3:
		switch_lamp(i,lamp_state[i])

func _add_lights() -> void:
	headlights.clear()
	tail_lights.clear()
	if model_loaded and model_info.get("model_path") == LOCO_SCENE_PATH:
		_ss1_lights()
	elif model_loaded and model_root != null:
		for n in model_root.find_children("light_*", "Node3D", true, false):
			var nm := String(n.name)
			if not (nm.begins_with("light_s_") or nm.begins_with("light_m_") or nm.begins_with("light_l_")):
				continue
			if _has_same_plugin_prefix_ancestor(n as Node3D, "light_"):
				continue
			var tier := nm.substr(6, 1).to_lower()
			# 车头朝 -Z：灯节点本地前向（-basis.z）在车体坐标里指向 +Z 的，是车尾灯组，不是前照灯。
			var tr := _node_transform_in_train(n as Node3D)
			var front := Vector3.FORWARD
			if loco_model.has_method("set_nose_coupled"):
				front = -model_root.transform.basis.z
			if (-tr.basis.z).dot(front) < 0.0:
				_add_tail_for_node(n as Node3D, tier)
				continue
			_add_spot_for_node(n as Node3D, tier)
	if headlights.is_empty():
		_add_default_headlights()
	var half := _target_loco_length() * .5
	for spot in headlights:
		var tier: String = spot.get_meta('light_tier')
		lamp_groups[{'l':0,'m':1,'s':2}[tier]].append(spot)
	if marker_lenses.is_empty():
		lamp_groups[2].append_array(tail_lights)
	for group in 3:
		if not lamp_groups[group].is_empty() or (group == 2 and not marker_lenses.is_empty()): continue
		for side in [-1,1]:
			var lamp := SpotLight3D.new()
			lamp.add_to_group("rain_lights")
			lamp.position = Vector3(side*1.0,2.3 if group!=0 else 3.7,-half-.1)
			lamp.spot_range = [95,42,2][group]
			lamp.spot_angle = [24,38,65][group]
			lamp.light_energy = [3.0,1.4,.35][group]
			lamp.light_color = Color('ffebcd')
			add_child(lamp)
			lamp_groups[group].append(lamp)
	var vehicle := _primary_vehicle()
	if model_loaded and vehicle != null and vehicle.raw.has("cab_lights"):
		_cab_fixtures = model_root.find_child(String(vehicle.raw.cab_lights),true,false) as Node3D
	cab_lamp.position = Vector3(0,3.4,-half+3.4)
	cab_lamp.omni_range = 3.3
	cab_lamp.light_energy = 1.6
	cab_lamp.light_color = Color('ffe6bc')
	cab_lamp.visible = false
	add_child(cab_lamp)
	for i in lamp_state.size():
		switch_lamp(i, lamp_state[i])

# ---------------- 车窗雨滴（GLB window / SS1 窗框兜底） ----------------

func _window_pane_mesh(w: float, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := [
		Vector3(-w * 0.5, -h * 0.5, 0.0), Vector3(w * 0.5, -h * 0.5, 0.0),
		Vector3(w * 0.5, h * 0.5, 0.0), Vector3(-w * 0.5, h * 0.5, 0.0),
	]
	var uvs := [Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 1.0), Vector2(0.0, 1.0)]
	for i in 4:
		st.set_normal(Vector3(0.0, 0.0, 1.0))
		st.set_uv(uvs[i])
		st.add_vertex(pts[i])
	for idx in [0, 1, 2, 0, 2, 3]:
		st.add_index(idx)
	return st.commit()

func _add_window_pane(parent: Node3D, pane_name: String, center: Vector3, right_axis: Vector3, up_axis: Vector3, width_m: float, height_m: float, wiper_enabled: bool, pivot_uv: Vector2) -> void:
	if parent == null or width_m < 0.15 or height_m < 0.15:
		return
	var r := right_axis.normalized()
	var u := up_axis.normalized()
	var basis := Basis(r, u, r.cross(u).normalized())
	var mi := MeshInstance3D.new()
	mi.name = pane_name
	mi.mesh = _window_pane_mesh(width_m, height_m)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.transform = Transform3D(basis, center)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://src/weather/window_rain.gdshader")
	mat.set_shader_parameter("rain", 0.0)
	mat.set_shader_parameter("train_speed", 0.0)
	mat.set_shader_parameter("time_s", 0.0)
	mat.set_shader_parameter("wiper_enabled", 1.0 if wiper_enabled else 0.0)
	mat.set_shader_parameter("wipe_active", 0.0)
	mat.set_shader_parameter("wipe_lo", deg_to_rad(-55.0))
	mat.set_shader_parameter("wipe_hi", deg_to_rad(55.0))
	mat.set_shader_parameter("wipe_edge", 0.0)
	mat.set_shader_parameter("wipe_strength", 0.97)
	mat.set_shader_parameter("since_wipe", 9.0)
	mat.set_shader_parameter("pivot_uv", pivot_uv)
	mat.set_shader_parameter("pane_size", Vector2(width_m, height_m))
	mat.set_shader_parameter("along_z", r.z)
	mi.material_override = mat
	mi.visible = false
	parent.add_child(mi)
	_window_rain_items.append({"node": mi, "mat": mat, "wiper": wiper_enabled})

func _bound_merge(bounds: Dictionary, key: Variant, p: Vector3) -> void:
	if not bounds.has(key):
		bounds[key] = [p, p, 1]
		return
	var b: Array = bounds[key]
	b[0] = Vector3(minf(b[0].x, p.x), minf(b[0].y, p.y), minf(b[0].z, p.z))
	b[1] = Vector3(maxf(b[1].x, p.x), maxf(b[1].y, p.y), maxf(b[1].z, p.z))
	b[2] = int(b[2]) + 1
	bounds[key] = b

func _build_generic_window_panes(nodes: Array, wiper_pivots: Array) -> void:
	for node in nodes:
		var root := node as Node3D
		if root == null:
			continue
		var total := AABB()
		var has := false
		var meshes: Array = root.find_children("*", "MeshInstance3D", true, false)
		if root is MeshInstance3D:
			meshes.append(root)
		for mi in meshes:
			var m := mi as MeshInstance3D
			if m == null or m.mesh == null:
				continue
			var bb: AABB = _node_transform_in_train(m) * m.get_aabb()
			total = bb if not has else total.merge(bb)
			has = true
		if not has:
			continue
		# 只给尺寸像单扇窗的 window 节点贴片；横跨整车的合并大网格不盲贴。
		if total.size.x > 7.0 or total.size.y > 5.0 or total.size.z > 7.0:
			continue
		var sz := total.size
		var thin := 2
		if sz.x <= sz.y and sz.x <= sz.z:
			thin = 0
		elif sz.y <= sz.x and sz.y <= sz.z:
			thin = 1
		if sz[thin] > 0.45:
			continue
		var right := Vector3.RIGHT
		var width := sz.x - 0.08
		var height := sz.y - 0.08
		if thin == 0:
			right = Vector3(0.0, 0.0, 1.0)
			width = sz.z - 0.08
		elif thin == 1:
			right = Vector3.RIGHT
			width = sz.x - 0.08
			height = sz.z - 0.08
		var center := total.position + total.size * 0.5
		var low := String(root.name).to_lower()
		var wiper_on := low.contains("front") or String(root.name).contains("挡风") or String(root.name).contains("前窗")
		wiper_on = wiper_on and not wiper_pivots.is_empty()
		var piv := Vector2(0.5, 1.15)
		if wiper_on:
			var p3: Vector3 = wiper_pivots[0]
			var x0 := center.x - width * 0.5
			var y0 := center.y - height * 0.5
			piv = Vector2((p3.x - x0) / maxf(width, 0.01), (p3.y - y0) / maxf(height, 0.01))
		_add_window_pane(_exterior_window_root, "WindowRain_" + String(root.name).replace(" ", "_"), center, right, Vector3.UP, width, height, wiper_on, piv)

func _build_exterior_window_rain() -> void:
	if model_root == null:
		return
	_window_rain_items.clear()
	_exterior_window_root = Node3D.new()
	_exterior_window_root.name = "WindowRainExterior"
	add_child(_exterior_window_root)
	var wiper_pivots: Array = []
	for n in model_root.find_children("wiper_*", "Node3D", true, false):
		if n is Node3D:
			wiper_pivots.append(_node_transform_in_train(n as Node3D).origin)
	var generic_nodes: Array = []
	for n in model_root.find_children("*", "Node3D", true, false):
		if not String(n.name).to_lower().contains("window"):
			continue
		# 若上层已经是 window 分组节点，只处理该分组，避免父子节点重复贴片。
		var nested := false
		var par := n.get_parent()
		while par != null and par != model_root and par != self:
			if String(par.name).to_lower().contains("window"):
				nested = true
				break
			par = par.get_parent()
		if not nested:
			generic_nodes.append(n)
	if not generic_nodes.is_empty():
		_build_generic_window_panes(generic_nodes, wiper_pivots)
		return
	# SS1 当前 GLB 没有字面量 window 节点：按中文窗框节点取顶点簇，排除窗檐/扶手等周边件。
	var bounds := {}
	var any_frame := false
	for mi in model_root.find_children("*", "MeshInstance3D", true, false):
		var nm := String(mi.name)
		var is_front := nm.contains("双幅前挡风窗")
		var is_side := nm.contains("司机室侧窗") and nm.contains("胶条")
		if not (is_front or is_side):
			continue
		any_frame = true
		var xf := _node_transform_in_train(mi)
		for s in mi.mesh.get_surface_count():
			var arr: Array = mi.mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for v in verts:
				var p: Vector3 = xf * v
				if is_front:
					_bound_merge(bounds, Vector2i(0 if p.x >= 0.0 else 1, 0 if p.z >= 0.0 else 1), p)
				else:
					_bound_merge(bounds, Vector2i(2 if p.x >= 0.0 else 3, 0 if p.z >= 0.0 else 1), p)
	if not any_frame:
		return
	for key in bounds.keys():
		var b: Array = bounds[key]
		if int(b[2]) < 24:
			continue
		var lo: Vector3 = b[0]
		var hi: Vector3 = b[1]
		var k: Vector2i = key
		if k.x <= 1:
			var x0 := lo.x + 0.060
			var x1 := hi.x - 0.060
			var y0 := lo.y + 0.070
			var y1 := hi.y - 0.070
			var end_sign := -1.0 if k.y == 0 else 1.0
			var pane_z := (lo.z - 0.010) if end_sign < 0.0 else (hi.z + 0.010)
			var w := x1 - x0
			var h := y1 - y0
			if w < 0.2 or h < 0.2:
				continue
			var center := Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, pane_z)
			var piv := Vector2(0.5, 1.15)
			var pivot_found := false
			var cx := (x0 + x1) * 0.5
			for wp in wiper_pivots:
				var p3: Vector3 = wp
				if signf(p3.z) == end_sign and signf(p3.x) == signf(cx):
					piv = Vector2((p3.x - x0) / w, (p3.y - y0) / h)
					pivot_found = true
					break
			_add_window_pane(_exterior_window_root, "FrontWindowRain_%d_%d" % [k.x, k.y], center, Vector3.RIGHT, Vector3.UP, w, h, pivot_found, piv)
		else:
			var side_sign := 1.0 if k.x == 2 else -1.0
			var z0 := lo.z + 0.060
			var z1 := hi.z - 0.060
			var y0 := lo.y + 0.070
			var y1 := hi.y - 0.070
			var pane_x := (hi.x + 0.010) if side_sign > 0.0 else (lo.x - 0.010)
			var w := z1 - z0
			var h := y1 - y0
			if w < 0.2 or h < 0.2:
				continue
			var center := Vector3(pane_x, (y0 + y1) * 0.5, (z0 + z1) * 0.5)
			var right_axis := Vector3(0.0, 0.0, -1.0) if side_sign > 0.0 else Vector3(0.0, 0.0, 1.0)
			_add_window_pane(_exterior_window_root, "SideWindowRain_%d_%d" % [k.x, k.y], center, right_axis, Vector3.UP, w, h, false, Vector2(0.5, 1.15))

func _add_interior_window_panes(interior: Node3D) -> void:
	if interior == null or sim == null or sim.consist.vehicles.is_empty():
		return
	var length := float(sim.consist.vehicles[0].length_m)
	var z_front := -length * 0.5 + 0.95
	var z_back := z_front + 4.9
	var zc := (z_front + z_back) * 0.5
	# 车内视角的前挡风打开洞（与 VehicleInterior._build_cab 的洞口一致）。
	var x_half := 0.92
	var y0 := 2.28
	var y1 := 3.14
	var pane_z := z_front + 0.02
	for sgn_v in [-1.0, 1.0]:
		var sgn: float = float(sgn_v)
		var xa: float = 0.0 if sgn > 0.0 else -x_half
		var xb := x_half if sgn > 0.0 else 0.0
		var w := xb - xa
		var h := y1 - y0
		var center := Vector3((xa + xb) * 0.5, (y0 + y1) * 0.5, pane_z)
		# 与 GLB 雨刷轴心一致：右侧 x=+0.736，左侧 x=-0.736，y=3.865。
		var pivot := Vector2(((0.736 * sgn) - xa) / w, (3.865 - y0) / h)
		_add_window_pane(interior, "InteriorFrontRain_%s" % ("R" if sgn > 0.0 else "L"), center, Vector3.RIGHT, Vector3.UP, w, h, true, pivot)
	# 两侧司机室窗洞（立柱之间两段）。
	var win_y0 := 2.24
	var win_y1 := 3.02
	for sgn_v in [-1.0, 1.0]:
		var sgn: float = float(sgn_v)
		var px: float = 1.305 * sgn
		for seg in [[z_front + 0.25, zc - 0.15], [zc + 0.15, z_back - 0.25]]:
			var z0: float = seg[0]
			var z1: float = seg[1]
			var w := z1 - z0
			var h := win_y1 - win_y0
			var center := Vector3(px, (win_y0 + win_y1) * 0.5, (z0 + z1) * 0.5)
			var right_axis := Vector3(0.0, 0.0, -1.0) if sgn > 0.0 else Vector3(0.0, 0.0, 1.0)
			_add_window_pane(interior, "InteriorSideRain_%s_%d" % ["R" if sgn > 0.0 else "L", int(z0 * 10.0)], center, right_axis, Vector3.UP, w, h, false, Vector2(0.5, 1.15))

func update_window_rain(rain: float, speed: float, time_s: float, wipe_active: bool, wipe_lo: float, wipe_hi: float, wipe_edge: float, since_wipe: float) -> void:
	var show := rain > 0.02
	for it in _window_rain_items:
		var mi := it["node"] as MeshInstance3D
		if mi == null or not is_instance_valid(mi):
			continue
		mi.visible = show
		var mat := it["mat"] as ShaderMaterial
		if mat == null:
			continue
		mat.set_shader_parameter("rain", rain)
		mat.set_shader_parameter("train_speed", speed)
		mat.set_shader_parameter("time_s", time_s)
		mat.set_shader_parameter("since_wipe", since_wipe)
		if bool(it["wiper"]):
			mat.set_shader_parameter("wipe_active", 1.0 if wipe_active else 0.0)
			mat.set_shader_parameter("wipe_lo", wipe_lo)
			mat.set_shader_parameter("wipe_hi", wipe_hi)
			mat.set_shader_parameter("wipe_edge", wipe_edge)
		else:
			mat.set_shader_parameter("wipe_active", 0.0)

func _setup_plugin_parts() -> void:
	_wheel_rolls.clear()
	_bogie_pivots.clear()
	_simple_anims.clear()
	_clip_anims.clear()
	_anim_time = 0.0
	if not model_loaded or model_root == null:
		return
	var spec := _primary_vehicle()
	if spec != null and spec.bogey_specified:
		for n in model_root.find_children("bogey*", "Node3D", true, false):
			var nm := String(n.name)
			var keep := false
			for pat in spec.bogey_nodes:
				if String(pat) == "*" or nm == String(pat) or nm.match(String(pat)):
					keep = true
					break
			(n as Node3D).visible = keep
	for n in model_root.find_children("bogey*", "Node3D", true, false):
		if not (n as Node3D).visible:
			continue
		if model_info.get("model_path") == LOCO_SCENE_PATH:
			# The r24 pivots are in model X; centre the bogie and its three axles.
			var bogie := n as Node3D
			bogie.position.x = signf(bogie.position.x) * 5.2 / model_root.scale.x
			for axle: Node3D in bogie.find_children("wheel_*","Node3D",false,false):
				var slot := clampi(roundi(axle.position.x * model_root.scale.x / 2.3),-1,1)
				axle.position.x = slot * 2.3 / model_root.scale.x
		var btr := _node_transform_in_train(n as Node3D)
		# 车辆本地 -Z 是车头：沿 +s 的偏移等于 -z。
		_bogie_pivots.append({"node": n, "offset": -btr.origin.z, "rest_y": (n as Node3D).rotation.y})
	for n in model_root.find_children("wheel*", "Node3D", true, false):
		if _has_same_plugin_prefix_ancestor(n as Node3D, "wheel_"):
			continue
		var aabb := _subtree_aabb(n as Node3D, Transform3D.IDENTITY)
		var raw_r := maxf(aabb.size.x, aabb.size.y) * 0.5
		if raw_r <= 0.001:
			raw_r = maxf(aabb.size.z * 0.5, 0.1)
		var radius := maxf(raw_r * absf(model_root.scale.x), 0.05)
		if model_info.get("model_path") == LOCO_SCENE_PATH:
			radius = SS1_ROLL_RADIUS
		_wheel_rolls.append({"node": n as Node3D, "radius": radius, "rest_z": (n as Node3D).rotation.z})
	_collectors.clear()
	_raised_end = 0
	if model_info.get("model_path") == LOCO_SCENE_PATH:
		for part: MeshInstance3D in loco_model.find_children("pantograph_*","MeshInstance3D",true,false):
			var tr := _node_transform_in_train(part)
			var top := (SS1_WIRE_Y-tr.origin.y)/tr.basis.y.y
			var mirror := 1.0 if part.name == "pantograph_A" else -1.0
			var raised := preload("res://src/train/ss1_collector.gd").raised(part.mesh,mirror,top)
			_collectors.append({"mesh":part,"rest":part.mesh,"raised":raised,"end":signi(roundi(tr.origin.z)),
				"mirror":mirror,"top":top,"lift":0.0})
		_sync_collectors()
	if spec != null:
		for cfg in spec.animations:
			if cfg is Dictionary:
				_register_animation(cfg as Dictionary)

func _sync_collectors(delta: float = INF) -> void:
	if _collectors.is_empty() or sim == null:
		return
	var rear := sim.travel_sign if sim.pantograph_up else 0
	_raised_end = rear
	for item in _collectors:
		var target := 1.0 if rear == item.end else 0.0
		var lift := move_toward(item.lift,target,delta / (2.4 if target > 0 else 1.6))
		if lift == item.lift: continue
		item.lift = lift
		if lift == target:
			item.mesh.mesh = item.raised if target > 0 else item.rest
		else:
			var top := lerpf(item.rest.get_aabb().end.y,item.top,smoothstep(0.0,1.0,lift))
			item.mesh.mesh = preload("res://src/train/ss1_collector.gd").raised(item.rest,item.mirror,top)

func _register_animation(cfg: Dictionary) -> void:
	var typ := String(cfg.get("type", "simple")).to_lower()
	if typ == "clip" or typ == "animation" or typ == "animation_player" or cfg.has("clip"):
		_register_clip_animation(cfg)
		return
	var pattern = cfg.get("nodes", cfg.get("node", ""))
	var patterns: Array = []
	if pattern is Array:
		patterns = pattern
	elif pattern is String and String(pattern) != "":
		patterns = [pattern]
	var prop := String(cfg.get("property", "rotation:z"))
	var pp := prop.split(":")
	var prop_base := pp[0].to_lower()
	var axis := pp[1].to_lower() if pp.size() > 1 else "z"
	var axis_idx := 2 if axis == "z" else (1 if axis == "y" else 0)
	var from_v := float(cfg.get("from", 0.0))
	var to_v := float(cfg.get("to", 0.0))
	if prop_base == "rotation" and String(cfg.get("unit", "deg")).to_lower() == "deg":
		from_v = deg_to_rad(from_v)
		to_v = deg_to_rad(to_v)
	var duration := maxf(float(cfg.get("duration", cfg.get("period", 1.0))), 0.001)
	for pat in patterns:
		for n in _animation_nodes(String(pat)):
			_simple_anims.append({
				"name": String(cfg.get("name", "")), "node": n, "prop": prop_base, "axis": axis_idx,
				"rest": _get_axis_value(n, prop_base, axis_idx), "from": from_v, "to": to_v,
				"duration": duration, "driver": String(cfg.get("driver", "time")).to_lower(),
				"phase": float(cfg.get("phase", 0.0)), "speed_scale": float(cfg.get("speed_scale", 1.0)),
				"loop": bool(cfg.get("loop", true)),
			})

func _animation_nodes(pattern: String) -> Array:
	var out: Array = []
	if pattern == "" or model_root == null:
		return out
	for n in model_root.find_children(pattern, "Node3D", true, false):
		if not out.has(n):
			out.append(n)
	if out.is_empty() and not pattern.contains("*") and not pattern.contains("?"):
		var exact := model_root.find_child(pattern, true, false)
		if exact is Node3D:
			out.append(exact)
	return out

func _find_animation_player(player_path: String) -> AnimationPlayer:
	if player_path != "":
		var direct := model_root.get_node_or_null(player_path)
		if direct is AnimationPlayer:
			return direct as AnimationPlayer
		if loco_model != null:
			direct = loco_model.get_node_or_null(player_path)
			if direct is AnimationPlayer:
				return direct as AnimationPlayer
	for n in model_root.find_children("*", "AnimationPlayer", true, false):
		if n is AnimationPlayer:
			return n as AnimationPlayer
	return null

func _register_clip_animation(cfg: Dictionary) -> void:
	var clip_name := String(cfg.get("clip", ""))
	if clip_name == "":
		return
	var player := _find_animation_player(String(cfg.get("player", "")))
	if player == null or not player.has_animation(clip_name):
		push_warning("[train] 动画片段不存在: %s" % clip_name)
		return
	var play_clip := clip_name
	if bool(cfg.get("loop", false)):
		var anim := player.get_animation(clip_name).duplicate() as Animation
		anim.loop_mode = Animation.LOOP_LINEAR
		play_clip = clip_name + "__plugin_loop"
		var lib: AnimationLibrary
		if player.has_animation_library(""):
			lib = player.get_animation_library("")
		else:
			lib = AnimationLibrary.new()
			player.add_animation_library("", lib)
		if lib.has_animation(play_clip):
			lib.remove_animation(play_clip)
		lib.add_animation(play_clip, anim)
	var rec := {
		"name": String(cfg.get("name", clip_name)), "player": player, "clip": play_clip,
		"speed": float(cfg.get("speed_scale", 1.0)), "autoplay": bool(cfg.get("autoplay", true)),
	}
	rec.driver = String(cfg.get("driver", ""))
	rec.metres_per_cycle = float(cfg.get("metres_per_cycle", 0.0))
	rec.phase = -1.0
	_clip_anims.append(rec)
	if rec.driver in ["distance", "pantograph"]:
		player.play(play_clip)
		player.pause()
		sync_driven_clips(_render_s, INF)
		return
	if bool(rec["autoplay"]):
		player.speed_scale = float(rec["speed"])
		player.play(play_clip)

func _get_axis_value(n: Node3D, prop: String, axis_idx: int) -> float:
	var v: Vector3 = n.rotation
	match prop:
		"position": v = n.position
		"scale": v = n.scale
	return float(v[axis_idx])

func _set_axis_value(n: Node3D, prop: String, axis_idx: int, value: float) -> void:
	var v: Vector3
	match prop:
		"rotation":
			v = n.rotation
			v[axis_idx] = value
			n.rotation = v
		"position":
			v = n.position
			v[axis_idx] = value
			n.position = v
		"scale":
			v = n.scale
			v[axis_idx] = value
			n.scale = v

func _driver_gain(driver: String) -> float:
	match driver:
		"rain": return clampf(wiper_intensity, 0.0, 1.0)
		"speed": return clampf(absf(sim.v) / maxf(sim.max_speed_mps, 1.0), 0.0, 1.0) if sim != null else 0.0
		"throttle": return clampf(sim.throttle, 0.0, 1.0) if sim != null else 0.0
		"brake": return clampf(sim.brake, 0.0, 1.0) if sim != null else 0.0
	return 1.0

func _update_wheel_roll() -> void:
	if _wheel_rolls.is_empty() or sim == null:
		return
	var dist := _render_s
	var spec := _primary_vehicle()
	if spec and spec.raw.has("nose_reach_m") and spec.raw.get("yard_reverse",false):
		dist = -dist
	for w in _wheel_rolls:
		var n := w["node"] as Node3D
		if not is_instance_valid(n):
			continue
		n.rotation.z = float(w["rest_z"]) - dist / float(w["radius"])

## WeatherSystem 读取当前雨刷动画状态，让玻璃雨滴的扇形清洁与 3D 雨刷共用同一相位。
func get_wiper_state() -> Dictionary:
	var fallback := {
		"active": false, "gain": 0.0, "phase": 0.0, "angle_deg": 0.0,
		"rest_deg": 0.0, "from_deg": -55.0, "to_deg": 55.0,
	}
	for a in _simple_anims:
		if String(a["driver"]) != "rain":
			continue
		var gain := _driver_gain("rain")
		var phase := fposmod(_anim_time * float(a["speed_scale"]) / float(a["duration"]) + float(a["phase"]), 1.0)
		var tri := 0.5 - 0.5 * cos(TAU * phase)
		var rest_deg := rad_to_deg(float(a["rest"]))
		var from_deg := rad_to_deg(float(a["from"]))
		var to_deg := rad_to_deg(float(a["to"]))
		var angle_deg := rest_deg + lerpf(from_deg, to_deg, tri) * gain
		return {
			"active": gain > 0.01, "gain": gain, "phase": phase, "angle_deg": angle_deg,
			"rest_deg": rest_deg, "from_deg": from_deg, "to_deg": to_deg,
		}
	return fallback

func sync_driven_clips(distance: float, delta: float) -> void:
	for rec in _clip_anims:
		var phase: float
		if rec.driver == "distance" and rec.metres_per_cycle > 0.0:
			phase = fposmod(distance / float(rec.metres_per_cycle), 1.0)
		elif rec.driver == "pantograph" and sim != null:
			var target := 1.0 if sim.pantograph_up else 0.0
			phase = move_toward(rec.phase, target, delta / (2.4 if target > 0.0 else 1.6))
		else:
			continue
		if rec.phase == phase:
			continue
		rec.phase = phase
		var player := rec.player as AnimationPlayer
		player.seek(phase * player.current_animation_length, true)

func _update_plugin_animations(delta: float) -> void:
	sync_driven_clips(_render_s, delta)
	_anim_time += delta
	for a in _simple_anims:
		var n := a["node"] as Node3D
		if not is_instance_valid(n):
			continue
		var driver := String(a["driver"])
		var gain := _driver_gain(driver)
		var val := float(a["rest"])
		if driver == "time" or gain > 0.0001:
			var t := fposmod(_anim_time * float(a["speed_scale"]) / float(a["duration"]) + float(a["phase"]), 1.0)
			var tri := 0.5 - 0.5 * cos(TAU * t)
			val = float(a["rest"]) + lerpf(float(a["from"]), float(a["to"]), tri) * gain
		_set_axis_value(n, String(a["prop"]), int(a["axis"]), val)

func set_wiper_intensity(v: float) -> void:
	wiper_intensity = clampf(v, 0.0, 1.0)

func play_plugin_animation(anim_name: String) -> bool:
	for c in _clip_anims:
		if String(c["name"]) == anim_name:
			var p := c["player"] as AnimationPlayer
			if p != null:
				p.speed_scale = float(c["speed"])
				p.play(String(c["clip"]))
				return true
	return false

func _primary_powered_vehicle() -> PoweredVehicle:
	if sim == null or sim.consist == null:
		return null
	for vh in sim.consist.powered_vehicles():
		if vh is PoweredVehicle:
			return vh as PoweredVehicle
	return null

func _audio_stream_from_path(path: String, loop: bool) -> AudioStream:
	if path == "" or not ResourceLoader.exists(path):
		return null
	var raw = load(path)
	if raw is AudioStreamWAV:
		var wav := (raw as AudioStreamWAV).duplicate() as AudioStreamWAV
		if loop:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = maxi(1, int(round(wav.get_length() * float(wav.mix_rate))))
		else:
			wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
		return wav
	if raw is AudioStream:
		return raw as AudioStream
	return null

func _setup_audio() -> void:
	var powered := _primary_powered_vehicle()
	if powered == null:
		return
	var engine_path := powered.engine_sound_path if powered.engine_sound_path != "" else DEFAULT_ENGINE_AUDIO
	var horn_path := powered.horn_sound_path if powered.horn_sound_path != "" else DEFAULT_HORN_AUDIO

	engine_player = AudioStreamPlayer.new()
	engine_player.name = "EngineAudio"
	engine_player.stream = _audio_stream_from_path(engine_path, true)
	engine_player.volume_db = -36.0
	engine_player.pitch_scale = 0.78
	add_child(engine_player)
	if engine_player.stream != null:
		engine_player.play()

	horn_player = AudioStreamPlayer.new()
	horn_player.name = "HornAudio"
	horn_player.stream = _audio_stream_from_path(horn_path, false)
	horn_player.volume_db = -4.0
	add_child(horn_player)
	joint_player = AudioStreamPlayer.new()
	joint_player.name = "RailJointAudio"
	joint_player.stream = _audio_stream_from_path(DEFAULT_RAIL_JOINT_AUDIO, false)
	if joint_player.stream == null:
		joint_player.stream = _make_joint_stream()
	joint_player.volume_db = -28.0
	add_child(joint_player)

## 按插件清单的 smoke 段建立排气/蒸汽烟粒子：位置为车辆本地坐标，size 0.1..1.0 控制烟团尺度。
func _setup_smoke() -> void:
	var pv := _primary_powered_vehicle()
	if pv == null or not pv.has_smoke():
		return
	var steam := pv.smoke_type == "steam"
	var sz := clampf(pv.smoke_size, 0.1, 1.0)
	_smoke_process = ParticleProcessMaterial.new()
	_smoke_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_smoke_process.emission_sphere_radius = 0.08 + 0.22 * sz
	_smoke_process.direction = Vector3(0.0, 1.0, 0.0)
	_smoke_process.spread = 18.0 if steam else 10.0
	_smoke_process.initial_velocity_min = 1.2 + 1.8 * sz
	_smoke_process.initial_velocity_max = 2.2 + 2.6 * sz
	_smoke_process.gravity = Vector3(0.0, 1.5 if steam else 0.9, 0.0)
	_smoke_process.damping_min = 0.25
	_smoke_process.damping_max = 0.55
	_smoke_process.scale_min = 0.35 + 0.9 * sz
	_smoke_process.scale_max = 0.75 + 2.0 * sz
	_smoke_process.angle_min = -180.0
	_smoke_process.angle_max = 180.0
	_smoke_process.lifetime_randomness = 0.35
	_smoke_process.color = Color(0.92, 0.94, 0.94, 0.55) if steam else Color(0.17, 0.17, 0.16, 0.5)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 1.0, 1.0, 0.0))
	ramp.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	ramp.add_point(0.18, Color(1.0, 1.0, 1.0, 0.75))
	ramp.add_point(0.55, Color(1.0, 1.0, 1.0, 0.38))
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	_smoke_process.color_ramp = ramp_tex

	smoke_particles = GPUParticles3D.new()
	smoke_particles.name = "ExhaustSmoke"
	smoke_particles.position = pv.smoke_position
	smoke_particles.amount = int(round(18.0 + 30.0 * sz))
	smoke_particles.lifetime = 3.4 if steam else 4.2
	smoke_particles.local_coords = false
	smoke_particles.visibility_aabb = AABB(Vector3(-24.0, -4.0, -24.0), Vector3(48.0, 36.0, 48.0))
	smoke_particles.process_material = _smoke_process
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _smoke_texture()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = mat
	smoke_particles.draw_pass_1 = quad
	add_child(smoke_particles)

func _smoke_texture() -> ImageTexture:
	var size_px := 64
	var img := Image.create_empty(size_px, size_px, false, Image.FORMAT_RGBA8)
	var c := (size_px - 1) * 0.5
	for y in size_px:
		for x in size_px:
			var d := Vector2(float(x) - c, float(y) - c).length() / c
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a * a))
	return ImageTexture.create_from_image(img)

func _update_smoke(_delta: float) -> void:
	if smoke_particles == null or sim == null:
		return
	var pv := _primary_powered_vehicle()
	if pv == null:
		return
	var running := true
	var load := 1.0
	if pv.smoke_type == "diesel":
		running = sim.engine_running
		load = 0.35 + 0.65 * clampf(sim.throttle, 0.0, 1.0)
		if sim.max_speed_mps > 0.0:
			load = minf(1.0, load + 0.2 * clampf(sim.v / sim.max_speed_mps, 0.0, 1.0))
	else:
		load = 0.25 + 0.75 * maxf(clampf(sim.throttle, 0.0, 1.0), clampf(sim.v / maxf(sim.max_speed_mps, 1.0), 0.0, 1.0))
	smoke_particles.emitting = running
	smoke_particles.amount_ratio = clampf(load, 0.15, 1.0)

func blow_horn() -> bool:
	if horn_player == null or horn_player.stream == null:
		return false
	if sim != null and sim.motored_count <= 0:
		return false
	horn_player.stop()
	horn_player.play()
	return true

func is_horn_playing() -> bool:
	return horn_player != null and horn_player.playing

func set_sun_height(height: float) -> void:
	if loco_model and loco_model.has_method("set_sun_height"):
		loco_model.call("set_sun_height",height)

func _process(delta: float) -> void:
	if loco_model and loco_model.has_method("set_sun_height") and get_tree().current_scene:
		var weather := get_tree().current_scene.get_node_or_null("Weather") as WeatherSystem
		if weather and weather.model: set_sun_height(weather.model.sun_direction(weather.model.time_hours).y)
	_sync_collectors(delta)
	if _ss1_far != null:
		_update_mobile_ss1()
	_update_engine_audio(delta)
	_update_joint_audio(delta)
	_update_smoke(delta)
	_update_wheel_roll()
	_update_plugin_animations(delta)

func _make_joint_stream() -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = 44100
	wav.stereo = false
	var data := PackedByteArray()
	for i in 1323:
		var t := float(i) / 44100.0
		var env := exp(-t * 42.0)
		var sample := sin(TAU * (92.0 + 210.0 * exp(-t * 28.0)) * t) * env
		sample += sin(TAU * 640.0 * t) * env * 0.18
		var v := clampi(roundi(sample * 13000.0), -32768, 32767)
		data.append(v & 0xff)
		data.append((v >> 8) & 0xff)
	wav.data = data
	return wav

func _update_joint_audio(delta: float) -> void:
	if joint_player == null or sim == null or track == null:
		return
	var speed := absf(sim.v)
	if speed < 1.2:
		_joint_phase = 0.0
		return
	_joint_phase += speed * delta
	var interval := 18.0
	# 接缝冲击随速度升高而略缩短，保持听感与枕木节奏一致。
	var threshold := interval
	if _joint_phase >= threshold:
		_joint_phase = fmod(_joint_phase, threshold)
		joint_player.pitch_scale = clampf(0.82 + speed / 42.0, 0.82, 1.45)
		joint_player.volume_db = clampf(-34.0 + speed * 0.22, -34.0, -19.0)
		joint_player.play()

func _update_engine_audio(delta: float) -> void:
	if engine_player == null:
		return
	var target_pitch := 0.78
	var target_db := -60.0
	if sim != null and sim.motored_count > 0 and sim.traction_ready():
		var speed_ratio := clampf(sim.v / maxf(sim.max_speed_mps, 1.0), 0.0, 1.0)
		var throttle := clampf(sim.throttle, 0.0, 1.0)
		target_pitch = 0.78 + speed_ratio * 0.68 + throttle * 0.12
		target_db = -29.0 + throttle * 13.0 + speed_ratio * 6.0
	var blend := 1.0 if delta <= 0.0 else (1.0 - exp(-delta * 5.0))
	_engine_pitch = lerpf(_engine_pitch, target_pitch, blend)
	_engine_db = lerpf(_engine_db, target_db, blend)
	engine_player.pitch_scale = _engine_pitch
	engine_player.volume_db = _engine_db
	if engine_player.stream != null and not engine_player.playing and _engine_db > -50.0:
		engine_player.play()

var _last_mist := 0.0
var _last_beam := -1.0
var _last_dark := -1.0

## beam_scatter: 车灯体积散射系数（WeatherSystem.beam_scatter）；darkness: 0 白天 → 1 深夜。
## 雨雪夜 mist_factor 会归零，不能再拿它同时当「夜间/遮挡」开关：夜间或雾天必须投影阴影，
## 体积散射能量按 beam_scatter 压低，避免丁达尔光穿过车体把车尾后方也照亮。
func set_headlight(energy: float, mist_factor: float = 0.0, beam_scatter: float = -1.0, darkness: float = -1.0) -> void:
	if beam_scatter < 0.0:
		beam_scatter = clampf(0.25 * mist_factor, 0.0, 0.45)
	if darkness < 0.0:
		darkness = clampf((energy - 6.5) / 9.0, 0.0, 1.0)
	if absf(energy - headlight_energy) < 0.05 and is_equal_approx(mist_factor, _last_mist) \
			and absf(beam_scatter - _last_beam) < 0.003 and absf(darkness - _last_dark) < 0.01:
		return
	headlight_energy = energy
	_last_mist = mist_factor
	_last_beam = beam_scatter
	_last_dark = darkness
	var cast_shadow := darkness > 0.2 or mist_factor > 0.05
	for l in headlights:
		var spot := l as SpotLight3D
		var scale := float(spot.get_meta("energy_scale", 1.0))
		spot.light_energy = energy * scale
		spot.shadow_enabled = cast_shadow
		spot.light_volumetric_fog_energy = beam_scatter * scale

func get_tail_behind_m() -> float:
	return sim.tail_behind_first_m() if sim != null else TARGET_LOCO_LENGTH * 0.5

func set_track(p_track: TrackPath) -> void:
	# 切换线路时同时更新车头与 TrailerVisual 的轨道引用，避免拖车仍按旧线形摆放。
	track = p_track
	if trailer_visual != null:
		trailer_visual.track = p_track
	sync_to_track()

func _heading_of_basis(b: Basis) -> float:
	var f := -b.z
	return atan2(-f.x, -f.z)

## 转向架绕自身立轴偏转：取该转向架里程处的轨道切线，与车体航向求差。
## 车体仍固定在同一个渲染里程的采样点，外部定位/拾取语义不变，只有转向架相对车体转动。
func _sync_bogie_yaw(s: float) -> void:
	if _bogie_pivots.is_empty() or track == null or sim == null:
		return
	var body_yaw := _heading_of_basis(global_transform.basis)
	for b in _bogie_pivots:
		var n := b["node"] as Node3D
		if n == null or not is_instance_valid(n):
			continue
		var xf := track.sample_transform(s + float(b["offset"]))
		var delta := wrapf(_heading_of_basis(xf.basis) - body_yaw, -PI, PI)
		n.rotation.y = float(b["rest_y"]) + delta

## s_override 传本帧的渲染里程（物理里程 sim.s 再加帧内未消化的余量）；
## 不传时退回物理里程，供切换线路、恢复存档这类一次性摆车使用。
## 渲染里程只影响外观，sim.s 仍是物理与信号系统的唯一依据。
func sync_to_track(s_override: float = NAN) -> void:
	if not _white_lenses.is_empty() and sim.travel_sign != _lamp_sign:
		_aim_ss1_lights()
	if track == null or sim == null:
		return
	# self 的原点始终是第一辆可动车辆（韶山一型电力机车）的中心。
	var s := float(sim.s) if is_nan(s_override) else s_override
	_render_s = s
	global_transform = track.sample_transform(s)
	_sync_bogie_yaw(s)
	if trailer_visual != null:
		trailer_visual.sync_to_track(s)
	PropMeshFactory.set_vehicle_frame(global_position, global_transform.basis, sim.v * float(sim.travel_sign))

## 在第 gap_index 与 gap_index+1 节车之间解挂：后部编组留在原地独立渲染并返回信息。
func uncouple_at(gap_index: int) -> Dictionary:
	if sim == null or sim.consist == null or track == null:
		return {"ok": false, "reason": "列车尚未就绪"}
	var vehicles: Array[VehicleSpec] = sim.consist.vehicles
	var n := vehicles.size()
	if gap_index < 0 or gap_index >= n - 1:
		return {"ok": false, "reason": "连接口无效"}
	var offsets: Array = sim.consist.placement_offsets()
	if gap_index + 1 >= offsets.size():
		return {"ok": false, "reason": "连接口偏移缺失"}
	var tail_head_s := float(sim.s) - float(offsets[gap_index + 1])
	var tail_velocity := float(sim.v) * float(sim.travel_sign)
	var tail_consist := Consist.new().set_train_number(sim.consist.train_number)
	for i in range(gap_index + 1, n):
		tail_consist.add(vehicles[i])
	var tail_length := tail_consist.total_length_with_gaps_m()
	if detached_root == null:
		detached_root = Node3D.new()
		detached_root.name = "DetachedConsists"
		detached_root.top_level = true
		add_child(detached_root)
	detached_seq += 1
	var cut_visual := TrailerVisual.new()
	cut_visual.name = "DetachedCut_%d" % detached_seq
	detached_root.add_child(cut_visual)
	cut_visual.setup(track, tail_consist, true)
	_dress_trailer_visual(cut_visual)
	cut_visual.sync_to_track(tail_head_s)
	detached_cuts.append({
		"visual": cut_visual,
		"consist": tail_consist,
		"head_s": tail_head_s,
		"velocity": tail_velocity,
		"length": tail_length,
		"vehicles": tail_consist.vehicles.size(),
		"cut_gap": gap_index,
	})
	var front_consist := Consist.new().set_train_number(sim.consist.train_number)
	for i in range(0, gap_index + 1):
		front_consist.add(vehicles[i])
	sim.set_consist(front_consist)
	if trailer_visual != null:
		trailer_visual.retain_prefix(front_consist)
	sync_to_track()
	return {
		"ok": true,
		"gap_index": gap_index,
		"front_vehicles": front_consist.vehicles.size(),
		"detached_vehicles": tail_consist.vehicles.size(),
		"tail_head_s": tail_head_s,
		"tail_velocity_mps": tail_velocity,
		"tail_length": tail_length,
		"train_length_m": sim.train_length_m,
	}

## 解挂后的独立车列：继承初速度，在自然阻力下惯性溜行并逐渐停稳。
## 返回本步发生的自动连挂事件（主车列 absorbed，或停留车列之间合并）。
func step_detached(dt: float) -> Array:
	var events: Array = []
	if track == null or detached_cuts.is_empty():
		return events
	for item in detached_cuts:
		if item is Dictionary:
			var cut: Dictionary = item
			_advance_detached_cut(cut, dt)
			var visual: Variant = cut.get("visual", null)
			if visual != null and is_instance_valid(visual):
				(visual as TrailerVisual).sync_to_track(float(cut.get("head_s", 0.0)))
	_try_auto_couple_main(events)
	_auto_couple_cuts(events)
	return events

func _advance_detached_cut(cut: Dictionary, dt: float) -> void:
	var vel := float(cut.get("velocity", 0.0))
	if absf(vel) <= 1e-6:
		cut["velocity"] = 0.0
		return
	var con := cut.get("consist", null) as Consist
	if con == null or con.vehicles.is_empty():
		cut["velocity"] = 0.0
		return
	var speed := absf(vel)
	var mass := maxf(con.total_mass_kg(), 1.0)
	var f_res := 0.0
	for vh in con.vehicles:
		f_res += vh.resistance_n(speed)
	var decel := f_res / mass
	var next_speed := speed - decel * dt
	if next_speed <= 0.01:
		next_speed = 0.0
	var dir := 1.0 if vel > 0.0 else -1.0
	cut["velocity"] = dir * next_speed
	if next_speed > 0.0:
		cut["head_s"] = float(cut.get("head_s", 0.0)) + dir * next_speed * dt

func _wrapped_delta(from_s: float, to_s: float) -> float:
	if track == null or track.length <= 0.0 or not track.curve.closed:
		return to_s - from_s
	return wrapf(to_s - from_s, -track.length * 0.5, track.length * 0.5)

## 两段车列的端面间隙（正=还有空隙）与是否正在接近；间距回到连挂车钩间距以内即挂上。
func _couple_ready(front_con: Consist, front_head_s: float, front_v: float, rear_con: Consist, rear_head_s: float, rear_v: float) -> bool:
	if front_con == null or rear_con == null or front_con.vehicles.is_empty() or rear_con.vehicles.is_empty():
		return false
	var front_rear := front_head_s - front_con.tail_behind_first_m()
	var rear_front := rear_head_s + rear_con.vehicles[0].length_m * 0.5
	var gap := _wrapped_delta(rear_front, front_rear)
	var closing := (front_v - rear_v) < -1e-5
	var target:=Consist.gap_between(front_con.vehicles.back(),rear_con.vehicles[0])
	return gap <= target + 0.02 and (closing or gap <= target - 0.06)

func _try_auto_couple_main(events: Array) -> void:
	if sim == null or sim.consist == null or sim.consist.vehicles.is_empty():
		return
	var i := 0
	while i < detached_cuts.size():
		var cut: Dictionary = detached_cuts[i]
		var con := cut.get("consist", null) as Consist
		if con == null or con.vehicles.is_empty():
			i += 1
			continue
		var cut_head := float(cut.get("head_s", 0.0))
		# 正常行车时解挂车列位于主车列后方（s 更小）；只从后方接触时自动连挂。
		if _wrapped_delta(sim.s, cut_head) >= 0.0:
			i += 1
			continue
		var main_v := float(sim.v) * float(sim.travel_sign)
		var cut_v := float(cut.get("velocity", 0.0))
		if _couple_ready(sim.consist, sim.s, main_v, con, cut_head, cut_v):
			_couple_cut_into_main(i, events)
		else:
			i += 1

func join_parked(cars:Consist,events:Array)->void:
	detached_cuts.append({"consist":cars,"velocity":0.0,"cut_gap":sim.consist.vehicles.size()-1})
	_couple_cut_into_main(detached_cuts.size()-1,events)

func _couple_cut_into_main(cut_index: int, events: Array) -> void:
	var cut: Dictionary = detached_cuts[cut_index]
	var tail_con := cut.get("consist", null) as Consist
	if tail_con == null or tail_con.vehicles.is_empty():
		return
	var main_con := sim.consist
	var main_v := float(sim.v) * float(sim.travel_sign)
	var tail_v := float(cut.get("velocity", 0.0))
	var m_main := maxf(main_con.total_mass_kg(), 1.0)
	var m_tail := maxf(tail_con.total_mass_kg(), 1.0)
	var merged_v := (m_main * main_v + m_tail * tail_v) / (m_main + m_tail)
	var merged := Consist.new().set_train_number(main_con.train_number)
	for vh in main_con.vehicles:
		merged.add(vh)
	for vh in tail_con.vehicles:
		merged.add(vh)
	var visual: Variant = cut.get("visual", null)
	if visual != null and is_instance_valid(visual):
		var vnode := visual as Node
		if vnode.get_parent() != null:
			vnode.get_parent().remove_child(vnode)
		vnode.queue_free()
	detached_cuts.remove_at(cut_index)
	sim.set_consist(merged)
	sim.set_state(sim.s, absf(merged_v))
	if absf(merged_v) > 1e-4:
		var sgn := 1 if merged_v > 0.0 else -1
		sim.travel_sign = sgn
		if sim.direction != 0:
			sim.direction = sgn
	else:
		sim.v = 0.0
	if trailer_visual != null:
		trailer_visual.setup(track, merged, false)
		_dress_trailer_visual(trailer_visual)
	sync_to_track()
	events.append({
		"type": "couple_main",
		"vehicles": tail_con.vehicles.size(),
		"total_vehicles": merged.vehicles.size(),
		"speed_kmh": absf(merged_v) * 3.6,
		"cut_gap": int(cut.get("cut_gap", -1)),
	})

func _auto_couple_cuts(events: Array) -> void:
	var merged_any := true
	while merged_any and detached_cuts.size() >= 2:
		merged_any = false
		for i in detached_cuts.size():
			for j in range(i + 1, detached_cuts.size()):
				if _try_couple_cut_pair(i, j, events):
					merged_any = true
					break
			if merged_any:
				break

func _try_couple_cut_pair(i: int, j: int, events: Array) -> bool:
	var a: Dictionary = detached_cuts[i]
	var b: Dictionary = detached_cuts[j]
	var ca := a.get("consist", null) as Consist
	var cb := b.get("consist", null) as Consist
	if ca == null or cb == null or ca.vehicles.is_empty() or cb.vehicles.is_empty():
		return false
	var ha := float(a.get("head_s", 0.0))
	var hb := float(b.get("head_s", 0.0))
	var front_i := i
	var rear_i := j
	if _wrapped_delta(ha, hb) < 0.0:
		front_i = j
		rear_i = i
	var front: Dictionary = detached_cuts[front_i]
	var rear: Dictionary = detached_cuts[rear_i]
	var front_con := front.get("consist", null) as Consist
	var rear_con := rear.get("consist", null) as Consist
	var front_v := float(front.get("velocity", 0.0))
	var rear_v := float(rear.get("velocity", 0.0))
	if not _couple_ready(front_con, float(front.get("head_s", 0.0)), front_v, rear_con, float(rear.get("head_s", 0.0)), rear_v):
		return false
	var m_front := maxf(front_con.total_mass_kg(), 1.0)
	var m_rear := maxf(rear_con.total_mass_kg(), 1.0)
	var merged_v := (m_front * front_v + m_rear * rear_v) / (m_front + m_rear)
	var merged := Consist.new().set_train_number(front_con.train_number)
	for vh in front_con.vehicles:
		merged.add(vh)
	for vh in rear_con.vehicles:
		merged.add(vh)
	var rear_visual: Variant = rear.get("visual", null)
	if rear_visual != null and is_instance_valid(rear_visual):
		var rnode := rear_visual as Node
		if rnode.get_parent() != null:
			rnode.get_parent().remove_child(rnode)
		rnode.queue_free()
	detached_cuts.remove_at(rear_i)
	front["consist"] = merged
	front["vehicles"] = merged.vehicles.size()
	front["length"] = merged.total_length_with_gaps_m()
	front["velocity"] = merged_v
	var front_visual := front.get("visual", null) as TrailerVisual
	if front_visual != null and is_instance_valid(front_visual):
		front_visual.setup(track, merged, true)
		_dress_trailer_visual(front_visual)
		front_visual.sync_to_track(float(front.get("head_s", 0.0)))
	events.append({
		"type": "couple_cuts",
		"vehicles": rear_con.vehicles.size(),
		"total_vehicles": merged.vehicles.size(),
		"speed_kmh": absf(merged_v) * 3.6,
	})
	return true

## 为运行时新建的解挂车列补齐与主编组一致的材质/积雪/雨水附着层。
func _dress_trailer_visual(tv: TrailerVisual) -> void:
	if tv == null:
		return
	SurfaceNormalManager.apply_to_tree(tv, {"surface_group": "vehicle"}, "vehicle")
	PropMeshFactory.attach_snow_coat_to_tree(tv, true)

func clear_detached_cuts() -> void:
	for item in detached_cuts:
		var cut: Dictionary = item
		var visual: Variant = cut.get("visual", null)
		if visual != null and is_instance_valid(visual):
			var vnode := visual as Node
			if vnode.get_parent() != null:
				vnode.get_parent().remove_child(vnode)
			vnode.queue_free()
	detached_cuts.clear()
	detached_seq = 0

# ---------------- 车辆查询 / 拾取包围盒 / 车内视角切换 ----------------

func vehicle_count() -> int:
	return sim.consist.vehicles.size() if sim != null and sim.consist != null else 0

func vehicle_id(idx: int) -> String:
	if sim == null or idx < 0 or idx >= sim.consist.vehicles.size():
		return ""
	return sim.consist.vehicles[idx].id

func vehicle_length(idx: int) -> float:
	if sim == null or idx < 0 or idx >= sim.consist.vehicles.size():
		return 20.0
	return sim.consist.vehicles[idx].length_m

func vehicle_display_name(idx: int) -> String:
	if sim == null or idx < 0 or idx >= sim.consist.vehicles.size():
		return ""
	return sim.consist.vehicles[idx].display_name

func vehicle_world_transform(idx: int) -> Transform3D:
	if sim == null or idx < 0 or idx >= sim.consist.vehicles.size():
		return global_transform
	var frame := global_transform
	if idx>0 and trailer_visual:
		var node := trailer_visual.get_vehicle_node(idx)
		if node: frame = node.global_transform
	var spec := sim.consist.vehicles[idx]
	if spec.raw.has("nose_reach_m") and spec.raw.get("yard_reverse",false):
		frame = frame.rotated_local(Vector3.UP,PI)
	return frame

## 车辆本地坐标下的近似拾取包围盒（原点在车体中心轨面，+y 向上，车头朝 -z）。
func vehicle_pick_bounds(idx: int) -> AABB:
	var spec := _vehicle_by_index(idx)
	if spec != null and spec.pick_bounds_overridden:
		return spec.pick_bounds
	var length := vehicle_length(idx)
	if idx == 0:
		return AABB(Vector3(-1.75, 0.05, -length * 0.5), Vector3(3.5, 4.0, length))
	match vehicle_id(idx):
		"boxcar":
			return AABB(Vector3(-1.68, 0.05, -length * 0.5), Vector3(3.36, 4.25, length))
		"flatcar":
			return AABB(Vector3(-1.58, 0.05, -length * 0.5), Vector3(3.16, 2.95, length))
	return AABB(Vector3(-1.6, 0.05, -length * 0.5), Vector3(3.2, 4.2, length))

func vehicle_orbit_anchor(idx: int) -> Vector3:
	var spec := _vehicle_by_index(idx)
	if spec != null and spec.orbit_anchor_overridden:
		return spec.orbit_anchor
	var vid := vehicle_id(idx)
	if vid == "flatcar":
		return Vector3(0.0, 1.70, 0.0)
	if vid == "boxcar":
		return Vector3(0.0, 2.20, 0.0)
	if idx == 0:
		return Vector3(0.0, 2.0, 0.0)
	return Vector3(0.0, 2.15, 0.0)

func vehicle_eye_local(idx: int) -> Vector3:
	if sim == null or idx < 0 or idx >= sim.consist.vehicles.size():
		return Vector3(0.0, 2.4, 0.0)
	return VehicleInterior.eye_local_for(sim.consist.vehicles[idx])

## idx >= 0 时显示该车内饰并隐藏其外侧车体；idx < 0 恢复所有外侧车体并隐藏内饰。
## 22B 车厢驾驶位：隐藏本务车体，把目标客车换成带端窗的司机位内饰。
func set_coach_cab_vehicle(idx: int) -> void:
	if idx < 0:
		if trailer_visual != null and trailer_visual.has_method("set_cab_view_active"):
			trailer_visual.set_cab_view_active(-1)
		set_interior_vehicle(-1)
		return
	if model_root != null:
		model_root.visible = false
	if _exterior_window_root != null and is_instance_valid(_exterior_window_root):
		_exterior_window_root.visible = false
	if _loco_interior != null:
		_loco_interior.visible = false
	if trailer_visual != null:
		if trailer_visual.has_method("set_cab_view_active"):
			trailer_visual.set_cab_view_active(idx)

func vehicle_cab_eye_local(idx: int) -> Vector3:
	var spec := _vehicle_by_index(idx)
	return VehicleInterior.cab_eye_local_for(spec)

func set_interior_vehicle(idx: int) -> void:
	if idx==0 and _primary_vehicle() and _primary_vehicle().raw.get("integrated_interior",false):
		# The custom mesh already contains a complete interior and glazing.
		idx=-1
	if model_root != null:
		model_root.visible = idx != 0
	if _exterior_window_root != null and is_instance_valid(_exterior_window_root):
		_exterior_window_root.visible = idx != 0
	if idx == 0:
		_ensure_loco_interior()
		if _loco_interior != null:
			_loco_interior.visible = true
	elif _loco_interior != null:
		_loco_interior.visible = false
	if trailer_visual != null:
		trailer_visual.set_interior_active(idx)

func _ensure_loco_interior() -> void:
	if _loco_interior != null and is_instance_valid(_loco_interior):
		return
	if sim == null or sim.consist.vehicles.is_empty():
		return
	_loco_interior = VehicleInterior.build(sim.consist.vehicles[0])
	_loco_interior.visible = false
	add_child(_loco_interior)
	_add_interior_window_panes(_loco_interior)
