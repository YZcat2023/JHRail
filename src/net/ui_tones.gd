class_name JHRailUiTones
extends Node
## 联机提示音：全部在运行时用正弦合成，不新增音频资源文件。
## 连接中 / 上线 / 失败 / 对方进出 / 麦克风开合 / 扬声器测试各有独立音型。

const RATE := 44100

## [频率 Hz, 时长 ms, 增益 0..1]
const SEQUENCES := {
	"tap": [[880.0, 22, 0.10]],
	"connecting": [[523.0, 70, 0.16], [698.0, 90, 0.15]],
	"online": [[659.0, 70, 0.17], [880.0, 70, 0.17], [1175.0, 150, 0.16]],
	"offline": [[620.0, 90, 0.16], [466.0, 150, 0.16]],
	"error": [[392.0, 110, 0.18], [311.0, 170, 0.18]],
	"peer_join": [[1047.0, 60, 0.14], [1319.0, 90, 0.13]],
	"peer_leave": [[740.0, 70, 0.14], [523.0, 110, 0.13]],
	"mic_on": [[1319.0, 26, 0.09]],
	"mic_off": [[880.0, 26, 0.08]],
	"test": [[660.0, 260, 0.20], [880.0, 260, 0.18]],
}

var _player: AudioStreamPlayer
var _cache: Dictionary = {}

func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.name = "TonePlayer"
	add_child(_player)

func play(kind: String) -> void:
	if _player == null or not SEQUENCES.has(kind):
		return
	var stream := _stream_for(kind)
	if stream == null:
		return
	_player.stream = stream
	_player.play()

func _stream_for(kind: String) -> AudioStreamWAV:
	if _cache.has(kind):
		return _cache[kind] as AudioStreamWAV
	var seq: Array = SEQUENCES[kind]
	var total := 0
	for step in seq:
		total += int(round(float(step[1]) * 0.001 * float(RATE)))
	var data := PackedByteArray()
	data.resize(total * 2)
	var pos := 0
	for step in seq:
		var freq := float(step[0])
		var dur := float(step[1]) * 0.001
		var gain := float(step[2])
		var count := int(round(dur * float(RATE)))
		var attack := maxi(1, int(dur * 0.12 * float(RATE)))
		var release := maxi(1, int(dur * 0.45 * float(RATE)))
		for i in count:
			var t := float(i) / float(RATE)
			var env := 1.0
			if i < attack:
				env = float(i) / float(attack)
			elif i > count - release:
				env = maxf(0.0, float(count - i) / float(release))
			env = env * env * (3.0 - 2.0 * env)
			# 基频 + 一点八度泛音，听起来像旧式电子提示音而不是纯正弦。
			var v := sin(TAU * freq * t) * 0.82 + sin(TAU * freq * 2.0 * t) * 0.18
			var s := int(clampf(v * gain * env, -1.0, 1.0) * 32000.0)
			if pos + 1 < data.size():
				data[pos] = s & 0xFF
				data[pos + 1] = (s >> 8) & 0xFF
			pos += 2
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	_cache[kind] = wav
	return wav
