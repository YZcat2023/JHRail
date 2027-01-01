class_name JHRailVoiceAudio
extends Node
## 语音采集与回放：麦克风 -> AudioEffectCapture -> 16 kHz 单声道 G.711 μ-law 上行；
## 对端 μ-law -> AudioStreamGenerator -> 扬声器。PTT 未按下时只测电平，不上行。

const RATE := 16000
const FRAME_SAMPLES := 640  # 40 ms
const CAPTURE_BUS := "JHRailVoiceMic"
const SINK_BUS := "JHRailVoiceSink"
const MAX_QUEUE := 16000 * 2

signal voice_frame(payload: PackedByteArray)

var capture: AudioEffectCapture
var mic_level := 0.0
var peer_level := 0.0
var transmitting := false
var mic_enabled := false
var mic_gain := 1.0
var output_gain := 1.0
var mic_device := ""
var output_device := ""
var available := false
var last_error := ""

var _mic_bus := -1
var _sink_bus := -1
var _mic_player: AudioStreamPlayer
var _play_player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _pending := PackedFloat32Array()
var _send_acc := PackedFloat32Array()
var _resample_pos := 0.0
var _prev_sample := 0.0
var _decode := PackedFloat32Array()
var _silence_sent := 0.0
# 简易自动增益：不同机器的麦克风增益差别很大，按块把峰值往 0.5 拉，避免直接削顶。
var _agc_gain := 1.0
var _agc_peak := 0.05

func _ready() -> void:
	_build_decode_table()
	_setup_buses()
	_setup_mic_player()
	_setup_playback()
	refresh_devices()
	set_process(true)

func _exit_tree() -> void:
	if _mic_player != null:
		_mic_player.stop()
	if _play_player != null:
		_play_player.stop()

func _build_decode_table() -> void:
	_decode.resize(256)
	for i in 256:
		var u := (~i) & 0xFF
		var t := ((u & 0x0F) << 3) + 0x84
		t = t << ((u & 0x70) >> 4)
		var s := (0x84 - t) if (u & 0x80) != 0 else (t - 0x84)
		_decode[i] = clampf(float(s) / 32768.0, -1.0, 1.0)

func _setup_buses() -> void:
	_mic_bus = AudioServer.get_bus_index(CAPTURE_BUS)
	if _mic_bus < 0:
		AudioServer.add_bus()
		_mic_bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_mic_bus, CAPTURE_BUS)
	_sink_bus = AudioServer.get_bus_index(SINK_BUS)
	if _sink_bus < 0:
		AudioServer.add_bus()
		_sink_bus = AudioServer.bus_count - 1
		AudioServer.set_bus_name(_sink_bus, SINK_BUS)
	# 采集总线本身出声会变成啸叫：把它的输送到一条静音总线，效果链仍照常处理采样。
	AudioServer.set_bus_mute(_sink_bus, true)
	AudioServer.set_bus_volume_db(_sink_bus, -80.0)
	AudioServer.set_bus_send(_mic_bus, SINK_BUS)
	capture = null
	if AudioServer.get_bus_effect_count(_mic_bus) > 0:
		capture = AudioServer.get_bus_effect(_mic_bus, 0) as AudioEffectCapture
	if capture == null:
		capture = AudioEffectCapture.new()
		capture.buffer_length = 0.25
		AudioServer.add_bus_effect(_mic_bus, capture)

func _setup_mic_player() -> void:
	if OS.has_feature("android"):
		OS.request_permission("android.permission.RECORD_AUDIO")
	_mic_player = AudioStreamPlayer.new()
	_mic_player.name = "MicCapture"
	_mic_player.stream = AudioStreamMicrophone.new()
	_mic_player.bus = CAPTURE_BUS
	_mic_player.volume_db = 0.0
	add_child(_mic_player)
	# 隐私默认关闭：节点存在，但不启动麦克风采集。
	mic_enabled = false

func set_mic_enabled(on: bool) -> void:
	on = bool(on)
	if on == mic_enabled:
		return
	mic_enabled = on
	if _mic_player == null:
		return
	if on:
		_mic_player.play()
		if capture != null:
			capture.clear_buffer()
	else:
		_mic_player.stop()
		transmitting = false
		_send_acc.clear()
		if capture != null:
			capture.clear_buffer()
		mic_level = 0.0

func _setup_playback() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = float(RATE)
	gen.buffer_length = 0.30
	_play_player = AudioStreamPlayer.new()
	_play_player.name = "PeerVoice"
	_play_player.stream = gen
	_play_player.volume_db = 0.0
	add_child(_play_player)
	_play_player.play()
	_playback = _play_player.get_stream_playback() as AudioStreamGeneratorPlayback

# ---------------- 设备 ----------------

func refresh_devices() -> void:
	var inputs := AudioServer.get_input_device_list()
	var outputs := AudioServer.get_output_device_list()
	available = not inputs.is_empty()
	mic_device = AudioServer.input_device
	output_device = AudioServer.output_device
	if not inputs.is_empty() and (mic_device == "" or not inputs.has(mic_device)):
		mic_device = String(inputs[0])
		AudioServer.input_device = mic_device

func input_devices() -> PackedStringArray:
	var list := AudioServer.get_input_device_list()
	if list.is_empty():
		list = PackedStringArray(["默认输入设备"])
	return list

func output_devices() -> PackedStringArray:
	var list := AudioServer.get_output_device_list()
	if list.is_empty():
		list = PackedStringArray(["默认输出设备"])
	return list

func select_input_device(name: String) -> bool:
	var list := AudioServer.get_input_device_list()
	if not list.is_empty() and list.has(name):
		AudioServer.input_device = name
		mic_device = name
		return true
	return false

func select_output_device(name: String) -> bool:
	var list := AudioServer.get_output_device_list()
	if not list.is_empty() and list.has(name):
		AudioServer.output_device = name
		output_device = name
		return true
	return false

func cycle_input_device(step: int = 1) -> String:
	var list := input_devices()
	if list.size() <= 1:
		return mic_device
	var idx := list.find(mic_device)
	idx = posmod(idx + step, list.size())
	select_input_device(String(list[idx]))
	return mic_device

func cycle_output_device(step: int = 1) -> String:
	var list := output_devices()
	if list.size() <= 1:
		return output_device
	var idx := list.find(output_device)
	idx = posmod(idx + step, list.size())
	select_output_device(String(list[idx]))
	return output_device

# ---------------- 上行 ----------------

func set_transmitting(on: bool) -> void:
	on = bool(on)
	# 只有按住 PTT 时才打开采集；松开立即关闭。
	set_mic_enabled(on)
	if on == transmitting:
		return
	transmitting = on
	_send_acc.clear()
	_resample_pos = 0.0
	if on and capture != null:
		capture.clear_buffer()

func _process(delta: float) -> void:
	_read_capture()
	_pump_playback(delta)
	if _playback == null and _play_player != null and _play_player.playing:
		_playback = _play_player.get_stream_playback() as AudioStreamGeneratorPlayback
	mic_level = maxf(0.0, mic_level - delta * 3.2)
	peer_level = maxf(0.0, peer_level - delta * 2.6)

func _read_capture() -> void:
	if not mic_enabled or capture == null:
		return
	var frames := capture.get_frames_available()
	if frames <= 0:
		return
	var buf := capture.get_buffer(frames)
	var mix := maxf(AudioServer.get_mix_rate(), 8000.0)
	var step := mix / float(RATE)
	var peak := 0.0
	var agc_target := clampf(0.5 / maxf(_agc_peak, 0.02), 0.5, 4.0)
	_agc_gain = lerpf(_agc_gain, agc_target, 0.12)
	for i in buf.size():
		var fr: Vector2 = buf[i]
		var mono := clampf((fr.x + fr.y) * 0.5 * mic_gain * _agc_gain, -1.0, 1.0)
		peak = maxf(peak, absf(mono))
		if not transmitting:
			continue
		# 线性重采样到 16 kHz：输入采样按 1 计数，累计到 step(=mix/16000) 才吐一个输出采样。
		# 48 kHz 时正好 3 个输入采样换 1 个输出采样，上行固定 16 kHz。
		_resample_pos += 1.0
		while _resample_pos >= step:
			_resample_pos -= step
			_send_acc.append(clampf(lerpf(_prev_sample, mono, 1.0 - _resample_pos / step), -1.0, 1.0))
		_prev_sample = mono
		if _send_acc.size() >= FRAME_SAMPLES:
			var chunk := _send_acc.slice(0, FRAME_SAMPLES)
			_send_acc = _send_acc.slice(FRAME_SAMPLES)
			voice_frame.emit(_encode_ulaw(chunk))
	_agc_peak = maxf(peak, _agc_peak * 0.85)
	mic_level = clampf(maxf(mic_level, peak), 0.0, 1.0)

func _encode_ulaw(samples: PackedFloat32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(samples.size())
	for i in samples.size():
		var s := int(clampf(samples[i], -1.0, 1.0) * 32767.0)
		var sign_bit := 0
		if s < 0:
			sign_bit = 0x80
			s = -s
		s = mini(s, 32635) + 0x84
		var exponent := 7
		var mask := 0x4000
		while exponent > 0 and (s & mask) == 0:
			exponent -= 1
			mask >>= 1
		var mantissa := (s >> (exponent + 3)) & 0x0F
		out[i] = (~(sign_bit | (exponent << 4) | mantissa)) & 0xFF
	return out

# ---------------- 下行 ----------------

func push_downlink(payload: PackedByteArray) -> void:
	if payload.is_empty():
		return
	if _pending.size() > MAX_QUEUE:
		_pending = _pending.slice(_pending.size() - MAX_QUEUE * 0.5)
	var peak := 0.0
	for b in payload:
		var v := _decode[int(b) & 0xFF] * output_gain
		peak = maxf(peak, absf(v))
		_pending.append(v)
	peer_level = clampf(maxf(peer_level, peak * 1.6), 0.0, 1.0)

func _pump_playback(delta: float) -> void:
	if _playback == null:
		return
	# 抖动缓冲：攒到 60 ms 再放，避免每个 40 ms 包都欠载一次。
	if _pending.size() < int(RATE * 0.06):
		_silence_sent += delta
		if _silence_sent > 0.5 and _playback.get_frames_available() > 0:
			_push_silence(mini(_playback.get_frames_available(), 256))
		return
	_silence_sent = 0.0
	var room := _playback.get_frames_available()
	if room <= 0:
		return
	var n := mini(room, _pending.size())
	for i in n:
		var v := _pending[i]
		_playback.push_frame(Vector2(v, v))
	_pending = _pending.slice(n)

func _push_silence(n: int) -> void:
	for i in n:
		_playback.push_frame(Vector2.ZERO)

## 本机测试：只走扬声器，验证输出设备与音量（不需要联机）。
func play_test_tone(seconds: float = 0.45) -> bool:
	if _playback == null:
		return false
	var count := int(RATE * seconds)
	for i in count:
		var t := float(i) / float(RATE)
		var env := minf(1.0, t * 12.0) * minf(1.0, (seconds - t) * 6.0)
		var v := sin(TAU * 660.0 * t) * 0.22 * maxf(env, 0.0)
		_playback.push_frame(Vector2(v, v))
	return true

## 说话中的电平（给首页电平条用）。
func is_transmitting() -> bool:
	return transmitting and mic_enabled


