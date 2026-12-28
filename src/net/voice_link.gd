class_name JHRailVoiceLink
extends Node
## 公网联机会话：WebSocket 客户端 + 联机号房间 + 5 Hz 运行数据 + 语音帧转发 + 断线重连。
## 只负责协议与状态；采集/回放由 JHRailVoiceAudio，车体实体化由 JHRailRemoteTrains。

signal status_changed(state: String, detail: String)
signal peers_changed
signal peer_joined(peer: Dictionary)
signal peer_left(peer_id: String, reason: String)
signal peer_state(peer_id: String, state: Dictionary)
signal voice_downlink(payload: PackedByteArray, slot: int)
signal tone(kind: String)
signal log_line(text: String)

const STATE_OFFLINE := "offline"
const STATE_VALIDATING := "validating"
const STATE_CONNECTING := "connecting"
const STATE_ONLINE := "online"
const STATE_RETRYING := "retrying"

const DEFAULT_PORT := 8765
const STATE_SEND_INTERVAL := 0.2
const PING_INTERVAL := 2.0
const PONG_TIMEOUT := 9.0
const MAX_RETRY := 6
const CODE_ALPHABET := "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"

var state := STATE_OFFLINE
var status_detail := "未连接"
var address := ""
var session_code := ""
var nickname := "司机"
var self_id := ""
var self_slot := 0
var rtt_ms := 0
var peers: Dictionary = {}
var auto_reconnect := true
var last_error := ""

var _ws: WebSocketPeer
var _url := ""
var _hello_sent := false
var _state_timer := 0.0
var _ping_timer := 0.0
var _pong_age := 0.0
var _retry_timer := 0.0
var _retry_count := 0
var _local_state: Dictionary = {}
var _last_tone := ""

func _ready() -> void:
	session_code = make_session_code()
	_load_prefs()
	set_process(true)

func _exit_tree() -> void:
	_close_socket()

# ---------------- 公开接口 ----------------

func is_online() -> bool:
	return state == STATE_ONLINE

func is_busy() -> bool:
	return state == STATE_VALIDATING or state == STATE_CONNECTING or state == STATE_RETRYING

func peer_ids() -> Array:
	var out: Array = peers.keys()
	out.sort()
	return out

func peer_count() -> int:
	return peers.size()

static func make_session_code() -> String:
	var out := ""
	for i in 4:
		out += CODE_ALPHABET[randi() % CODE_ALPHABET.length()]
	return out

## 接受 1.2.3.4 / host:port / ws://host:port/路径 / wss://域名/路径 / http(s)://…
## 返回空串表示地址不合法。
static func normalize_address(raw: String) -> String:
	var text := raw.strip_edges()
	if text == "":
		return ""
	text = text.replace(" ", "")
	var scheme := "ws"
	var rest := text
	var sep := text.find("://")
	if sep >= 0:
		scheme = text.substr(0, sep).to_lower()
		rest = text.substr(sep + 3)
		match scheme:
			"http", "ws":
				scheme = "ws"
			"https", "wss":
				scheme = "wss"
			_:
				return ""
	if rest == "":
		return ""
	var path := "/"
	var slash := rest.find("/")
	if slash >= 0:
		path = rest.substr(slash)
		rest = rest.substr(0, slash)
	if rest == "":
		return ""
	var host := rest
	var port := 0
	var colon := rest.rfind(":")
	if colon > 0 and colon < rest.length() - 1:
		var maybe_port := rest.substr(colon + 1)
		if maybe_port.is_valid_int():
			host = rest.substr(0, colon)
			port = int(maybe_port)
	if host == "" or port < 0 or port > 65535:
		return ""
	if port == 0:
		port = DEFAULT_PORT
	var host_ok := RegEx.create_from_string("^[A-Za-z0-9._\\-\\[\\]:]+$")
	if host_ok == null or host_ok.search(host) == null:
		return ""
	return "%s://%s:%d%s" % [scheme, host, port, path if path != "" else "/"]

func begin(raw_address: String, code: String, name: String, local_state: Dictionary = {}) -> Dictionary:
	var url := normalize_address(raw_address)
	if url == "":
		last_error = "地址格式不对：请填 域名:端口，或 ws:// / wss:// 开头的完整地址。"
		_set_status(STATE_OFFLINE, last_error)
		tone.emit("error")
		return {"ok": false, "msg": last_error}
	var room := code.strip_edges().to_upper()
	if room == "":
		room = make_session_code()
	var room_ok := RegEx.create_from_string("^[A-Za-z0-9_-]{1,16}$")
	if room_ok == null or room_ok.search(room) == null:
		last_error = "联机号只能用 1-16 位字母、数字、下划线或短横线。"
		_set_status(STATE_OFFLINE, last_error)
		tone.emit("error")
		return {"ok": false, "msg": last_error}
	address = raw_address.strip_edges()
	session_code = room
	nickname = name.strip_edges() if name.strip_edges() != "" else "司机"
	if not local_state.is_empty():
		_local_state = local_state.duplicate(true)
	_url = url
	_save_prefs()
	peers.clear()
	self_id = ""
	_retry_count = 0
	_retry_timer = 0.0
	auto_reconnect = true
	_set_status(STATE_VALIDATING, "正在检查 %s" % url)
	tone.emit("connecting")
	_open_socket()
	peers_changed.emit()
	return {"ok": true, "msg": ""}

func disconnect_user() -> void:
	auto_reconnect = false
	_retry_count = 0
	_retry_timer = 0.0
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify({"t": "bye"}))
	_close_socket()
	peers.clear()
	self_id = ""
	_set_status(STATE_OFFLINE, "已断开")
	tone.emit("offline")
	peers_changed.emit()

## 本车运行数据；内部按 5 Hz 上行，调用方可以每帧喂。
func set_local_state(payload: Dictionary) -> void:
	_local_state = payload

func send_voice(payload: PackedByteArray) -> void:
	if state != STATE_ONLINE or _ws == null or payload.is_empty():
		return
	var packet := PackedByteArray()
	packet.resize(payload.size() + 1)
	packet[0] = 0x01
	for i in payload.size():
		packet[i + 1] = payload[i]
	_ws.send(packet, WebSocketPeer.WRITE_MODE_BINARY)

# ---------------- 内部 ----------------

func _open_socket() -> void:
	_close_socket()
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 65536
	_ws.outbound_buffer_size = 65536
	_hello_sent = false
	_pong_age = 0.0
	_ping_timer = 0.0
	_state_timer = STATE_SEND_INTERVAL
	var tls: TLSOptions = null
	if _url.begins_with("wss://"):
		tls = TLSOptions.client()
	var err := _ws.connect_to_url(_url, tls)
	if err != OK:
		last_error = "无法发起连接（错误码 %d）：%s" % [err, _url]
		_on_connect_failed(last_error)
		return
	_set_status(STATE_CONNECTING, "正在连接 %s" % _url)

func _close_socket() -> void:
	if _ws == null:
		return
	_ws.close()
	_ws = null
	_hello_sent = false

func _process(delta: float) -> void:
	if _ws == null:
		if state == STATE_RETRYING:
			_retry_timer -= delta
			if _retry_timer <= 0.0:
				_retry_timer = 0.0
				_open_socket()
		return
	_ws.poll()
	var ws_state := _ws.get_ready_state()
	match ws_state:
		WebSocketPeer.STATE_CONNECTING:
			pass
		WebSocketPeer.STATE_OPEN:
			if not _hello_sent:
				_send_hello()
			_drain_packets()
			_tick_timers(delta)
		WebSocketPeer.STATE_CLOSING:
			pass
		WebSocketPeer.STATE_CLOSED:
			_drain_packets()
			var code := _ws.get_close_code()
			var reason := _ws.get_close_reason()
			_ws = null
			_hello_sent = false
			if state == STATE_ONLINE:
				last_error = "连接被关闭（%d %s）" % [code, reason]
				_on_connect_failed(last_error)
			elif state == STATE_CONNECTING or state == STATE_VALIDATING:
				last_error = "连不上服务器（%d %s）；请确认地址、端口和防火墙。" % [code, reason]
				_on_connect_failed(last_error)

func _send_hello() -> void:
	_hello_sent = true
	var train: Dictionary = _local_state.get("train", {})
	_ws.send_text(JSON.stringify({
		"t": "hello",
		"room": session_code,
		"name": nickname,
		"train": train,
		"ver": 1,
	}))

func _drain_packets() -> void:
	if _ws == null:
		return
	while _ws.get_available_packet_count() > 0:
		var packet := _ws.get_packet()
		if _ws.was_string_packet():
			_handle_text(packet.get_string_from_utf8())
		else:
			_handle_binary(packet)

func _tick_timers(delta: float) -> void:
	_pong_age += delta
	if _pong_age > PONG_TIMEOUT:
		last_error = "服务器 %d 秒没有回应，按掉线处理。" % int(PONG_TIMEOUT)
		_close_socket()
		_on_connect_failed(last_error)
		return
	_ping_timer += delta
	if _ping_timer >= PING_INTERVAL:
		_ping_timer = 0.0
		_ws.send_text(JSON.stringify({"t": "ping", "ts": Time.get_ticks_msec()}))
	_state_timer += delta
	if _state_timer >= STATE_SEND_INTERVAL and state == STATE_ONLINE:
		_state_timer = 0.0
		var payload := _local_state.duplicate(true)
		payload["t"] = "state"
		_ws.send_text(JSON.stringify(payload))

func _handle_text(text: String) -> void:
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var msg: Dictionary = parsed
	match String(msg.get("t", "")):
		"relay":
			pass
		"welcome":
			self_id = String(msg.get("id", ""))
			self_slot = int(msg.get("slot", 0))
			var room := String(msg.get("room", session_code))
			var list: Array = msg.get("peers", [])
			peers.clear()
			var my_line := String((_local_state.get("train", {}) as Dictionary).get("line", ""))
			var my_label := String((_local_state.get("train", {}) as Dictionary).get("line_label", my_line))
			for raw_peer in list:
				if raw_peer is Dictionary:
					var p: Dictionary = (raw_peer as Dictionary).duplicate(true)
					var peer_train: Dictionary = p.get("train", {})
					var their_line := String(peer_train.get("line", ""))
					if my_line != "" and their_line != "" and their_line != my_line:
						last_error = "线路不一致，进不去：房间里跑的是 %s，你现在是 %s。" % [String(peer_train.get("line_label", their_line)), my_label]
						auto_reconnect = false
						_ws.close()
						_ws = null
						peers.clear()
						_set_status(STATE_OFFLINE, last_error)
						tone.emit("error")
						return
					peers[String(p.get("id", ""))] = p
			_retry_count = 0
			_pong_age = 0.0
			_set_status(STATE_ONLINE, "已联机 · 联机号 %s" % room)
			tone.emit("online")
			last_error = ""
			peers_changed.emit()
			log_line.emit("已连入中继 %s（联机号 %s，房里 %d 人）" % [_url, room, peers.size()])
		"peer_join":
			var peer: Dictionary = msg.get("peer", {})
			var pid := String(peer.get("id", ""))
			if pid == "" or pid == self_id:
				return
			peers[pid] = peer
			tone.emit("peer_join")
			peer_joined.emit(peer)
			peers_changed.emit()
		"peer_leave":
			var pid2 := String(msg.get("id", ""))
			if peers.has(pid2):
				peers.erase(pid2)
			tone.emit("peer_leave")
			peer_left.emit(pid2, String(msg.get("reason", "")))
			peers_changed.emit()
		"state":
			var pid3 := String(msg.get("id", ""))
			if pid3 == "" or pid3 == self_id:
				return
			peer_state.emit(pid3, msg)
		"pong":
			var ts := int(msg.get("ts", 0))
			if ts > 0:
				rtt_ms = maxi(0, Time.get_ticks_msec() - ts)
			_pong_age = 0.0
		"err":
			last_error = String(msg.get("msg", "服务器拒绝了请求"))
			if String(msg.get("code", "")) == "route_mismatch":
				auto_reconnect = false
				peers.clear()
			_set_status(STATE_OFFLINE if state != STATE_ONLINE else STATE_ONLINE, last_error)
			tone.emit("error")

func _handle_binary(packet: PackedByteArray) -> void:
	if packet.size() < 4:
		return
	if packet[0] != 0x01:
		return
	var slot := (int(packet[1]) << 8) | int(packet[2])
	voice_downlink.emit(packet.slice(3), slot)

func _on_connect_failed(detail: String) -> void:
	last_error = detail
	peers.clear()
	self_id = ""
	peers_changed.emit()
	if not auto_reconnect or _retry_count >= MAX_RETRY:
		_retry_count = 0
		_set_status(STATE_OFFLINE, detail)
		tone.emit("error")
		log_line.emit(detail)
		return
	_retry_count += 1
	var wait := minf(1.2 * pow(1.7, float(_retry_count - 1)), 10.0)
	_retry_timer = wait
	_set_status(STATE_RETRYING, "%s（%d 秒后重试 %d/%d）" % [detail, int(ceil(wait)), _retry_count, MAX_RETRY])
	tone.emit("offline")
	log_line.emit(detail)

func _set_status(next: String, detail: String) -> void:
	state = next
	status_detail = detail
	status_changed.emit(state, detail)

# ---------------- 偏好 ----------------

func _load_prefs() -> void:
	var prefs := JHRailPrefs.load_data()
	address = String(prefs.get("voice_address", ""))
	nickname = String(prefs.get("voice_name", "司机"))
	# 联机号是临时随机号：不落盘，每次启动重新生成，避免拿到一串早就没人用的旧号。

func _save_prefs() -> void:
	JHRailPrefs.save_patch({
		"voice_address": address,
		"voice_name": nickname,
	})
