class_name SignalSystem
extends Node3D
## 区间四显示自动闭塞 + 轨道电路 + 透镜式色灯信号机的三维实现。
## 负责与 TrackPath / TrainSim 对接、每帧占用刷新、灯位显示、断丝降级与冒进检测。
## 站内 6502 联锁（道岔、进路锁闭/解锁）不在本单线闭环内；详见 docs/铁路信号调研_1986.md。

const SIGNAL_LATERAL := 2.78
const BLOCK_COUNT := 6
const LAMP_ORDER := [BlockSignalling.LAMP_RED, BlockSignalling.LAMP_YELLOW, BlockSignalling.LAMP_GREEN]
const LAMP_HEIGHTS := [2.12, 2.66, 3.20]  # 下红、中黄、上绿
const ASPECT_GLOW := [
	Color(1.0, 0.20, 0.13),
	Color(1.0, 0.74, 0.16),
	Color(0.22, 1.0, 0.50),
	Color(0.0, 0.0, 0.0),
]
const ASPECT_OFF := [
	Color(0.16, 0.032, 0.025),
	Color(0.18, 0.125, 0.035),
	Color(0.030, 0.13, 0.055),
	Color(0.04, 0.04, 0.04),
]

var signalling: BlockSignalling = BlockSignalling.new()
var track: TrackPath
var signals_root: Node3D
var signal_entries: Array = []
var trip_active := false
var trip_count := 0
var last_trip: Dictionary = {}
var last_event: Dictionary = {}
var signal_models := []
var block_count_setting := BLOCK_COUNT
var offset_ratio_setting := BlockSignalling.DEFAULT_OFFSET_RATIO

func setup(p_track: TrackPath) -> void:
	track = p_track
	trip_active = false
	trip_count = 0
	last_trip = {}
	last_event = {}
	if not track.curve.closed:
		signalling.configure(track.length, 8, 0.36)
	else:
		signalling.configure(track.length, block_count_setting, offset_ratio_setting)
	_build_signal_nodes()
	_update_visuals(true)

func reset_for_track(p_track: TrackPath) -> void:
	if signals_root != null and is_instance_valid(signals_root):
		signals_root.queue_free()
	signals_root = null
	signal_entries.clear()
	setup(p_track)

## 线路编辑器「信号」面板：分区数量与首架偏移可直接编辑并重建站外信号机。
func set_layout(p_block_count: int, p_offset_ratio: float) -> void:
	block_count_setting = clampi(p_block_count, 3, 12)
	offset_ratio_setting = clampf(p_offset_ratio, 0.0, 0.95)
	if track == null:
		return
	if signals_root != null and is_instance_valid(signals_root):
		signals_root.queue_free()
	signals_root = null
	signal_entries.clear()
	if not track.curve.closed:
		signalling.configure(track.length, 8, 0.36)
	else:
		signalling.configure(track.length, block_count_setting, offset_ratio_setting)
	_build_signal_nodes()
	_update_visuals(true)

func reset_runtime(head_s: float = 0.0, train_length: float = 0.0) -> void:
	signalling.clear_manual_occupancy()
	signalling.clear_lamp_faults()
	trip_active = false
	trip_count = 0
	last_trip = {}
	last_event = {}
	signalling.refresh(head_s, train_length)
	_update_visuals(true)

func set_parked_segments(items: Array) -> void:
	signalling.set_extra_segments(items)

func refresh_occupancy(head_s: float, train_length: float = 0.0) -> void:
	signalling.refresh(head_s, train_length)
	_update_visuals()

func _simple_mat(albedo: Color, metallic: float = 0.35, roughness: float = 0.65) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metallic
	m.roughness = roughness
	PropMeshFactory.attach_runoff(m)
	return m

func _lamp_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.08, 0.08, 0.08)
	m.metallic = 0.15
	m.roughness = 0.22
	m.emission_enabled = false
	return m

func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, node_name: String = "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if node_name != "":
		mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi

func _add_cylinder(parent: Node3D, radius_top: float, radius_bottom: float, height: float, pos: Vector3, mat: Material, name_text: String = "", along_z: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if name_text != "":
		mi.name = name_text
	var cm := CylinderMesh.new()
	cm.top_radius = radius_top
	cm.bottom_radius = radius_bottom
	cm.height = height
	cm.radial_segments = 18
	mi.mesh = cm
	mi.position = pos
	if along_z:
		mi.rotation.x = PI * 0.5
	mi.material_override = mat
	parent.add_child(mi)
	return mi

func _build_signal_nodes() -> void:
	signals_root = Node3D.new()
	signals_root.name = "WaysideSignals"
	add_child(signals_root)
	signal_entries.clear()
	if track == null:
		return
	var mast_mat := _simple_mat(Color(0.38, 0.40, 0.39), 0.45, 0.58)
	var base_mat := _simple_mat(Color(0.42, 0.42, 0.39), 0.0, 0.92)
	var board_rim_mat := _simple_mat(Color(0.78, 0.77, 0.70), 0.1, 0.7)
	var board_mat := _simple_mat(Color(0.035, 0.037, 0.038), 0.15, 0.72)
	var rim_mat := _simple_mat(Color(0.045, 0.047, 0.048), 0.45, 0.52)
	var plate_mat := _simple_mat(Color(0.86, 0.84, 0.77), 0.1, 0.68)
	var ground_local := -TrackPath.BASE_Y
	for i in signalling.block_count:
		var s_pos := signalling.signal_boundary(i)
		var fr := track.sample_transform(s_pos)
		var pos := fr.origin + fr.basis.x * SIGNAL_LATERAL
		var fwd := -fr.basis.z
		fwd.y = 0.0
		if fwd.length() < 0.001:
			fwd = Vector3.FORWARD
		fwd = fwd.normalized()
		# +Z 朝向来车方向，底面保持铅垂，不跟随曲线超高侧倾。
		var basis := Basis.looking_at(fwd, Vector3.UP)
		var group := Node3D.new()
		group.name = "Signal_T%d" % (i + 1)
		group.transform = Transform3D(basis, pos)
		signals_root.add_child(group)

		# 全站统一用矮型信号机：不再立 4.4 m 长杆三灯，灯位仍保留红/黄/绿三路逻辑。
		var dwarf: bool = i>=signal_models.size() or signal_models[i]!="mast"
		if dwarf:
			_add_box(group, Vector3(.55,.76,.52), Vector3(0,ground_local+.33,0), base_mat, "Footing")
			_add_box(group, Vector3(.44,.36,.24), Vector3(0,.47,-.07), board_mat, "Backboard")
			_add_box(group,Vector3(.41,.05,.39),Vector3(0,-.035,0),mast_mat,"Anchor")
			_add_cylinder(group,.084,.112,.18,Vector3(0,.06,0),mast_mat,"Neck")
			for y in [.29,.65]:
				_add_cylinder(group,.22,.22,.24,Vector3(0,y,-.07),board_mat,"RoundedBack",true)
			for x in [-.16,.16]:
				_add_cylinder(group,.019,.019,.032,Vector3(x,0,.145),mast_mat,"Bolt")
			_add_box(group, Vector3(.34,.18,.03), Vector3(0,-.21,.275), plate_mat, "NumberPlate")
		else:
			_add_cylinder(group, 0.29, 0.33, 0.38, Vector3(0.0, ground_local + 0.19, 0.0), base_mat, "Footing")
			_add_cylinder(group, 0.085, 0.125, 4.42, Vector3(0.0, ground_local + 2.21, 0.0), mast_mat, "Mast")
			_add_box(group, Vector3(0.86, 1.86, 0.06), Vector3(0.0, 2.66, 0.010), board_rim_mat, "BackboardRim")
			_add_box(group, Vector3(0.78, 1.78, 0.08), Vector3(0.0, 2.66, 0.032), board_mat, "Backboard")
			_add_box(group, Vector3(0.44, 0.21, 0.045), Vector3(0.0, 1.46, 0.135), plate_mat, "NumberPlate")
		var label := Label3D.new()
		label.name = "NumberLabel"
		label.text = "T%d" % (i + 1)
		label.font_size = 42
		label.pixel_size = 0.0025
		label.modulate = Color(0.06, 0.06, 0.055)
		label.outline_size = 0
		label.position = Vector3(0.0, 1.46, 0.160)
		if dwarf:
			label.position = Vector3(0,-.21,.30)
		group.add_child(label)

		var mats: Array = []
		var lights: Array = []
		for lamp in 3:
			var y: float = .29 + .36*mini(lamp,1) if dwarf else float(LAMP_HEIGHTS[lamp])
			if dwarf and lamp != 1:
				_add_cylinder(group,.178,.178,.29,Vector3(0,y,-.03),board_mat,"Housing%d" % lamp,true)
				for j in 11:
					var angle := (j-5)*PI/11
					var hood := _add_box(group,Vector3(.052,.013,.135+.16*cos(angle)),Vector3(.169*sin(angle),y+.169*cos(angle),.173+.08*cos(angle)),rim_mat)
					hood.rotation.z = -angle
			if not dwarf or lamp != 1:
				_add_cylinder(group, 0.155, 0.155, 0.065, Vector3(0.0, y, 0.082), rim_mat, "LampRim_%d" % lamp, true)
			var lm := _lamp_mat()
			_add_cylinder(group, 0.122, 0.122, 0.055, Vector3(0.0, y, 0.132), lm, "Lamp_%d" % lamp, true)
			mats.append(lm)
			var light := OmniLight3D.new()
			light.name = "LampLight_%d" % lamp
			light.position = Vector3(0.0, y, 0.44)
			light.omni_range = 13.0
			light.omni_attenuation = 1.4
			light.light_energy = 2.0
			light.shadow_enabled = false
			light.visible = false
			group.add_child(light)
			lights.append(light)
		signal_entries.append({"node": group, "mats": mats, "lights": lights, "last_aspect": -1})

func _update_visuals(force: bool = false) -> void:
	for i in signal_entries.size():
		var entry: Dictionary = signal_entries[i]
		var asp := int(signalling.aspects[i]) if i < signalling.aspects.size() else BlockSignalling.Aspect.DARK
		if not force and int(entry["last_aspect"]) == asp:
			continue
		entry["last_aspect"] = asp
		var mats: Array = entry["mats"]
		var lights: Array = entry["lights"]
		for lamp in 3:
			var mat: StandardMaterial3D = mats[lamp]
			var light: OmniLight3D = lights[lamp]
			var white := asp == BlockSignalling.Aspect.WHITE and lamp == BlockSignalling.LAMP_YELLOW
			var active := asp == lamp or white
			if asp == BlockSignalling.Aspect.GREEN_YELLOW:
				active = lamp != BlockSignalling.LAMP_RED
			elif asp == BlockSignalling.Aspect.RED_YELLOW:
				active = lamp != BlockSignalling.LAMP_GREEN
			if active:
				var glow: Color = Color.WHITE if white else ASPECT_GLOW[lamp]
				mat.albedo_color = glow.lerp(Color.WHITE, 0.18)
				mat.emission_enabled = true
				mat.emission = glow
				mat.emission_energy_multiplier = 6.0
				light.light_color = glow
				light.light_energy = 2.4
				light.visible = true
			else:
				mat.albedo_color = ASPECT_OFF[lamp]
				mat.emission_enabled = false
				light.visible = false

		# 矮型机只有两个透镜位：三路逻辑灯共用，绿黄同亮时黄灯移到下方。
		var group: Node3D = entry["node"]
		var yellow := group.get_node("Lamp_1") as MeshInstance3D
		var green_on: bool = lights[2].visible
		yellow.visible = lights[1].visible
		yellow.position.y = .29 if green_on else .65
		lights[1].position.y = yellow.position.y
		group.get_node("Lamp_0").visible = not (yellow.visible and green_on)
		group.get_node("Lamp_2").visible = green_on or not yellow.visible

func refresh_at(head_s: float, train_length: float = 0.0) -> void:
	signalling.refresh(head_s, train_length)
	_update_visuals()

func set_manual_occupied(block_index: int, occupied: bool, head_s: float = 0.0, train_length: float = 0.0) -> void:
	signalling.set_manual_occupied(block_index, occupied)
	signalling.refresh(head_s, train_length)
	_update_visuals()

func set_lamp_fault(signal_index: int, lamp_index: int, failed: bool, head_s: float = 0.0, train_length: float = 0.0) -> void:
	signalling.set_lamp_fault(signal_index, lamp_index, failed)
	signalling.refresh(head_s, train_length)
	_update_visuals()

func clear_manual_occupancy(head_s: float = 0.0, train_length: float = 0.0) -> void:
	signalling.clear_manual_occupancy()
	signalling.refresh(head_s, train_length)
	_update_visuals()

func apply_quick_test(kind: String, head_s: float = 0.0, train_length: float = 0.0) -> void:
	signalling.clear_manual_occupancy()
	signalling.clear_lamp_faults()
	var cur := signalling.block_index_at(head_s)
	var target := (cur + 1) % signalling.block_count
	if kind == "green_yellow":
		signalling.set_manual_occupied((cur + 3) % signalling.block_count, true)
	elif kind == "red_yellow":
		signalling.guide_index = target
		signalling.set_manual_occupied(target, true)
	elif kind == "white":
		signalling.white_index = target
	elif kind == "yellow":
		# 本车在 Bcur，下一分区 Bcur+1 空闲、再下一分区 Bcur+2 占用 → 下一架信号黄灯。
		signalling.set_manual_occupied((cur + 2) % signalling.block_count, true)
	elif kind == "red":
		# 下一分区被占用 → 下一架信号红灯。
		signalling.set_manual_occupied((cur + 1) % signalling.block_count, true)
	signalling.refresh(head_s, train_length)
	_update_visuals(true)

func guide_limit_active(head_s: float) -> bool:
	var idx := signalling.guide_index
	if idx < 0:
		return false
	return signalling.block_index_at(head_s) == idx or (signalling.next_signal_index(head_s) == idx and signalling.aspects[idx] == BlockSignalling.Aspect.RED_YELLOW)

func is_trip_active() -> bool:
	return trip_active

func acknowledge_trip(speed_kmh: float) -> bool:
	if not trip_active:
		return false
	if speed_kmh > 0.5:
		return false
	trip_active = false
	return true

## 每个物理子步调用：先按 prev_head 判定越过的信号，再按新 head 刷新占用。
func on_train_step(prev_head: float, head_s: float, train_length: float, speed_kmh: float) -> Dictionary:
	var event: Dictionary = {}
	if signalling.block_count <= 0 or track == null:
		return event
	signalling.refresh(prev_head, train_length)
	_update_visuals()
	var crossed := signalling.signal_crossed(prev_head, head_s)
	if crossed >= 0:
		var asp := signalling.aspects[crossed]
		if signalling.is_stop_aspect(asp) or (asp == BlockSignalling.Aspect.RED_YELLOW and speed_kmh > BlockSignalling.GUIDE_KMH):
			var detail := {
				"signal_index": crossed,
				"signal_id": "T%d" % (crossed + 1),
				"block_id": "B%d" % (crossed + 1),
				"aspect": asp,
				"aspect_name": BlockSignalling.aspect_name(asp),
				"speed_kmh": speed_kmh,
				"head_s": head_s,
				"time": Time.get_datetime_string_from_system(),
			}
			if not trip_active:
				trip_active = true
				trip_count += 1
				last_trip = detail.duplicate(true)
				last_event = {"type": "spad", "signal_id": detail["signal_id"], "aspect_name": detail["aspect_name"], "speed_kmh": speed_kmh}
				event = last_event.duplicate(true)
	signalling.refresh(head_s, train_length)
	_update_visuals()
	return event

func _range_text(start: float, raw_end: float) -> String:
	if raw_end <= signalling.track_length + 0.5:
		return "%.0f–%.0f m" % [start, raw_end]
	return "%.0f–%.0f + 0–%.0f m" % [start, signalling.track_length, raw_end - signalling.track_length]

func build_snapshot(head_s: float, speed_kmh: float = 0.0) -> Dictionary:
	var n := signalling.block_count
	var cur := signalling.block_index_at(head_s)
	var order := signalling.signal_order_from(head_s)
	var upcoming: Array = []
	for k in mini(3, order.size()):
		var idx := int(order[k]["index"])
		var b_idx := idx
		upcoming.append({
			"index": idx,
			"signal_id": "T%d" % (idx + 1),
			"block_id": "B%d" % (b_idx + 1),
			"distance": float(order[k]["distance"]),
			"aspect": int(signalling.aspects[idx]),
			"aspect_name": BlockSignalling.aspect_name(signalling.aspects[idx]),
			"aspect_short": BlockSignalling.aspect_short(signalling.aspects[idx]),
		})
	var signals_out: Array = []
	var blocks_out: Array = []
	for i in n:
		var start := signalling.block_start(i)
		var raw_end := start + fposmod(signalling.block_end(i)-start,signalling.track_length)
		var range_text := _range_text(start, raw_end)
		var asp := int(signalling.aspects[i])
		var cmd := int(signalling.command_aspects[i])
		var faults: Array = []
		for lamp in 3:
			faults.append(signalling.is_lamp_failed(i, lamp))
		signals_out.append({
			"index": i,
			"signal_id": "T%d" % (i + 1),
			"boundary": signalling.signal_boundary(i),
			"block_index": i,
			"block_id": "B%d" % (i + 1),
			"aspect": asp,
			"command_aspect": cmd,
			"aspect_name": BlockSignalling.aspect_name(asp),
			"aspect_short": BlockSignalling.aspect_short(asp),
			"faults": faults,
			"range_text": range_text,
		})
		blocks_out.append({
			"index": i,
			"block_id": "B%d" % (i + 1),
			"signal_id": "T%d" % (i + 1),
			"start": start,
			"end": fposmod(raw_end, signalling.track_length),
			"raw_end": raw_end,
			"range_text": range_text,
			"occupied": signalling.occupied[i] != 0,
			"train_occupied": signalling.train_occupied[i] != 0,
			"manual_occupied": signalling.manual_occupied[i] != 0,
			"reason": signalling.occupied_reason(i),
			"aspect": asp,
			"aspect_name": BlockSignalling.aspect_name(asp),
			"command_aspect": cmd,
		})
	var next_info: Dictionary = upcoming[0] if not upcoming.is_empty() else {}
	return {
		"track_length": signalling.track_length,
		"block_count": n,
		"block_length": signalling.block_length,
		"boundary_offset": signalling.boundary_offset,
		"current_block": cur,
		"current_block_id": "B%d" % (cur + 1),
		"signal_count": signal_entries.size(),
		"next": next_info,
		"upcoming": upcoming,
		"signals": signals_out,
		"blocks": blocks_out,
		"trip_active": trip_active,
		"trip_count": trip_count,
		"last_trip": last_trip.duplicate(true),
		"speed_kmh": speed_kmh,
		"head_s": head_s,
	}

static func layout_points(layout: Dictionary, length: float) -> Array:
	var result := []
	if layout.get("manual",false):
		for value in layout.get("positions",[]):
			if value >= 0 and value < length and not result.has(float(value)):
				result.append(float(value))
		result.sort()
		if result.size()>=3:
			return result
		result.clear()
	var spacing := clampf(float(layout.get("spacing_m",length/maxi(3,int(layout.get("block_count",6))))),minf(10,length/3),length/3)
	var start := clampf(float(layout.get("offset_m",spacing*float(layout.get("offset_ratio",0.35)))),0,length-2*spacing-0.01)
	var n := maxi(3,floori((length-start-0.001)/spacing)+1)
	for i in n:
		result.append(start+i*spacing)
	return result

func apply_layout(layout: Dictionary) -> void:
	if track == null: return
	signal_models = layout.get("models",[]).duplicate() if layout.get("manual",false) else []
	var points := layout_points(layout,track.length)
	if is_instance_valid(signals_root):
		signals_root.hide()
		signals_root.queue_free()
	signal_entries.clear()
	signalling.configure(track.length,points.size(),0)
	signalling.positions = PackedFloat64Array(points)
	signalling.boundary_offset = points[0]
	signalling.block_length = points[1]-points[0]
	_build_signal_nodes()
	_update_visuals(true)
