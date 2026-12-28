class_name JHRailRemoteTrains
extends Node3D
## 对方车体：把联机频道里 5 Hz 上报的里程/速度/编组实例化成同一环线上的 TrainNode，
## 中间按速度外推 + 位置插值，引擎声与鸣笛用 3D 音源按距离衰减；线路不一致时只保留数据不摆车。

const ENGINE_AUDIO := "res://assets/audio/ss1_engine_loop.wav"
const HORN_AUDIO := "res://assets/audio/ss1_horn.wav"
const NEAR_SNAP_M := 45.0

var track: TrackPath
var voice_active := false

var _peers: Dictionary = {}
var _engine_stream: AudioStream
var _horn_stream: AudioStream
var _headlight_energy := 3.0
var _mist := 0.0
var _beam := 0.0
var _darkness := 0.0

func attach(p_track: TrackPath) -> void:
	track = p_track
	if _engine_stream == null and ResourceLoader.exists(ENGINE_AUDIO):
		var raw = load(ENGINE_AUDIO)
		if raw is AudioStreamWAV:
			var w := (raw as AudioStreamWAV).duplicate() as AudioStreamWAV
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = maxi(1, int(round(w.get_length() * float(w.mix_rate))))
			_engine_stream = w
		elif raw is AudioStream:
			_engine_stream = raw as AudioStream
	if _horn_stream == null and ResourceLoader.exists(HORN_AUDIO):
		_horn_stream = load(HORN_AUDIO) as AudioStream

func set_headlight(energy: float, mist: float, beam: float, darkness: float) -> void:
	_headlight_energy = energy
	_mist = mist
	_beam = beam
	_darkness = darkness

func has_peer(peer_id: String) -> bool:
	return _peers.has(peer_id)

func peer_ids() -> Array:
	return _peers.keys()

func peer_count() -> int:
	return _peers.size()

## st 来自中继转发：{s,v,thr,brk,dir,no,consist,len,route,horn,emg}
func apply_state(peer_id: String, st: Dictionary, current_route: String) -> void:
	var route := String(st.get("route", ""))
	if current_route != "" and route != "" and route != current_route:
		remove_peer(peer_id)
		return
	var now := Time.get_ticks_msec()
	var rec: Dictionary = _peers.get(peer_id, {})
	if rec.is_empty() or not is_instance_valid(rec.get("node")):
		rec = _spawn(peer_id, String(st.get("no", "")), String(st.get("consist", "solo")))
		if rec.is_empty():
			return
		_peers[peer_id] = rec
	rec["route"] = route
	rec["train_len"] = float(st.get("len", 20.0))
	rec["target_s"] = float(st.get("s", 0.0))
	var sign_ := int(st.get("dir", 1))
	rec["dir"] = sign_ if sign_ != 0 else 1
	rec["v"] = maxf(0.0, float(st.get("v", 0.0)))
	rec["stamp"] = now
	rec["thr"] = clampf(float(st.get("thr", 0.0)), 0.0, 1.0)
	rec["brk"] = clampf(float(st.get("brk", 0.0)), 0.0, 1.0)
	var sim: TrainSim = rec["sim"]
	sim.throttle = float(rec["thr"])
	sim.brake = float(rec["brk"])
	sim.v = float(rec["v"])
	sim.direction = int(rec["dir"])
	sim.travel_sign = int(rec["dir"])
	var horn_no := int(st.get("horn", 0))
	if horn_no != int(rec.get("horn", 0)):
		rec["horn"] = horn_no
		_play_horn(rec)
	# 首包直接落位，避免从 0 里程扫过整条线。
	if not bool(rec.get("placed", false)):
		rec["placed"] = true
		sim.s = float(rec["target_s"])
		rec["s"] = sim.s
		_sync(rec)

func remove_peer(peer_id: String) -> void:
	if not _peers.has(peer_id):
		return
	var rec: Dictionary = _peers[peer_id]
	var node = rec.get("node")
	if is_instance_valid(node):
		node.queue_free()
	_peers.erase(peer_id)

func clear_all() -> void:
	for id in _peers.keys():
		remove_peer(String(id))

func _spawn(peer_id: String, train_no: String, consist_preset: String) -> Dictionary:
	if track == null:
		return {}
	var consist := Consist.by_preset(consist_preset, train_no if train_no != "" else "559")
	var sim := TrainSim.new(consist)
	sim.direction = 1
	sim.travel_sign = 1
	var node := TrainNode.new()
	node.name = "PeerTrain_%s" % peer_id.substr(0, 6)
	node.remote_silent = true
	add_child(node)
	node.setup(sim, track)
	var engine := AudioStreamPlayer3D.new()
	engine.name = "PeerEngine"
	engine.stream = _engine_stream
	engine.unit_size = 14.0
	engine.max_distance = 460.0
	engine.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	engine.volume_db = -60.0
	node.add_child(engine)
	if _engine_stream != null:
		engine.play()
	var horn := AudioStreamPlayer3D.new()
	horn.name = "PeerHorn"
	horn.stream = _horn_stream
	horn.unit_size = 26.0
	horn.max_distance = 900.0
	horn.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	node.add_child(horn)
	return {
		"node": node,
		"sim": sim,
		"engine": engine,
		"horn_player": horn,
		"s": sim.s,
		"target_s": sim.s,
		"v": 0.0,
		"dir": 1,
		"stamp": Time.get_ticks_msec(),
		"horn": 0,
		"placed": false,
		"train_len": 20.0,
	}

func _play_horn(rec: Dictionary) -> void:
	var horn: AudioStreamPlayer3D = rec.get("horn_player")
	if horn == null or horn.stream == null:
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		var node = rec.get("node")
		if is_instance_valid(node) and node.global_position.distance_to(cam.global_position) > 900.0:
			return
	horn.play()

func _sync(rec: Dictionary) -> void:
	var node: TrainNode = rec.get("node")
	var sim: TrainSim = rec.get("sim")
	if node == null or sim == null or not is_instance_valid(node):
		return
	node.sim.s = sim.s
	node.sim.v = sim.v
	node.sync_to_track()
	node.set_headlight(_headlight_energy, _mist, _beam, _darkness)

func _process(delta: float) -> void:
	if _peers.is_empty() or track == null:
		return
	var now := Time.get_ticks_msec()
	for peer_id in _peers.keys():
		var rec: Dictionary = _peers[peer_id]
		var node: TrainNode = rec.get("node")
		var sim: TrainSim = rec.get("sim")
		if node == null or sim == null or not is_instance_valid(node):
			_peers.erase(peer_id)
			continue
		var v := float(rec.get("v", 0.0))
		var dir := int(rec.get("dir", 1))
		# 以最近一包为锚，按已过去的时间外推到"现在"，最多外推 0.8 秒。
		var age := clampf(float(now - int(rec.get("stamp", now))) / 1000.0, 0.0, 0.8)
		var predicted := float(rec.get("target_s", 0.0)) + v * float(dir) * age
		var s := float(rec.get("s", 0.0))
		var delta_s := predicted - s
		if track.curve.closed:
			var half := track.length * 0.5
			delta_s = fposmod(delta_s + half, track.length) - half
		if absf(delta_s) > NEAR_SNAP_M:
			s = predicted
		else:
			var blend := 1.0 - exp(-delta * 7.0)
			s += delta_s * blend
		# 两包之间没有新数据时按速度滑行，保持画面连续。
		if age >= 0.8:
			s += v * float(dir) * delta
		rec["s"] = s
		sim.s = s
		sim.v = v
		sim.travel_sign = dir
		node.sync_to_track()
		node.set_headlight(_headlight_energy, _mist, _beam, _darkness)
		_update_engine(rec, delta, v)

func _update_engine(rec: Dictionary, delta: float, v: float) -> void:
	var engine: AudioStreamPlayer3D = rec.get("engine")
	if engine == null or engine.stream == null:
		return
	var node: TrainNode = rec.get("node")
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var vol := -60.0
	var pitch := 0.78
	if cam != null and node != null and is_instance_valid(node):
		var d := node.global_position.distance_to(cam.global_position)
		var near := clampf(1.0 - d / 460.0, 0.0, 1.0)
		var thr := float(rec.get("thr", 0.0))
		vol = -46.0 + near * 34.0 + thr * 6.0
		pitch = 0.78 + clampf(v / 25.0, 0.0, 1.0) * 0.5 + thr * 0.1
		if d > 470.0:
			vol = -60.0
	engine.volume_db = lerpf(engine.volume_db, vol, clampf(delta * 4.0, 0.0, 1.0))
	engine.pitch_scale = lerpf(engine.pitch_scale, pitch, clampf(delta * 3.0, 0.0, 1.0))
	if vol > -55.0 and not engine.playing:
		engine.play()
