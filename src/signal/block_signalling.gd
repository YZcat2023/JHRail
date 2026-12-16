class_name BlockSignalling
extends RefCounted
## 1980 年代中国铁路三显示自动闭塞的纯逻辑模型。
## - 轨道电路闭路式检查：分区空闲→轨道继电器吸起；列车占用/断轨→落下。
## - 三显示：红灯=本分区占用；黄灯=本分区空闲、下一分区占用；绿灯=本分区及下一分区均空闲。
## - 灯丝监督：绿灯或黄灯断丝→自动转红灯；红灯断丝→禁止开放并灭灯，按停车办理。
## 该模型不包含道岔与站内进路联锁，站内 6502 逻辑见调研文档中的边界说明。

enum Aspect { RED = 0, YELLOW = 1, GREEN = 2, DARK = 3 }

const ASPECT_NAMES := ["红灯", "黄灯", "绿灯", "灭灯"]
const ASPECT_SHORT := ["红", "黄", "绿", "灭"]
const ASPECT_CODES := ["R", "Y", "G", "D"]
const LAMP_RED := 0
const LAMP_YELLOW := 1
const LAMP_GREEN := 2
const DEFAULT_BLOCK_COUNT := 6
## 让 0 m 起点落在分区内部，避免列车出生在线路信号机正下方。
const DEFAULT_OFFSET_RATIO := 0.35

var block_count: int = DEFAULT_BLOCK_COUNT
var track_length: float = 1.0
var block_length: float = 0.0
var boundary_offset: float = 0.0
var occupied := PackedByteArray()
var train_occupied := PackedByteArray()
var manual_occupied := PackedByteArray()
var command_aspects := PackedInt32Array()
var aspects := PackedInt32Array()
## 展平存储：索引 = signal_index * 3 + lamp_index（0 红、1 黄、2 绿）。
var lamp_faults := PackedByteArray()

func configure(p_track_length: float, p_block_count: int = DEFAULT_BLOCK_COUNT, p_offset_ratio: float = DEFAULT_OFFSET_RATIO) -> void:
	track_length = maxf(p_track_length, 1.0)
	block_count = maxi(p_block_count, 3)
	block_length = track_length / float(block_count)
	boundary_offset = fposmod(block_length * p_offset_ratio, block_length)
	occupied.resize(block_count)
	train_occupied.resize(block_count)
	manual_occupied.resize(block_count)
	command_aspects.resize(block_count)
	aspects.resize(block_count)
	lamp_faults.resize(block_count * 3)
	for i in block_count:
		occupied[i] = 0
		train_occupied[i] = 0
		manual_occupied[i] = 0
		command_aspects[i] = Aspect.GREEN
		aspects[i] = Aspect.GREEN
	for i in block_count * 3:
		lamp_faults[i] = 0

func signal_boundary(signal_index: int) -> float:
	var i := posmod(signal_index, block_count)
	return fposmod(boundary_offset + float(i) * block_length, track_length)

func block_start(block_index: int) -> float:
	return signal_boundary(block_index)

func block_end(block_index: int) -> float:
	var i := posmod(block_index, block_count)
	return signal_boundary(i + 1)

func block_index_at(s: float) -> int:
	var u := fposmod(s, track_length)
	if u + 0.000001 < boundary_offset:
		return block_count - 1
	return clampi(int(floor((u - boundary_offset) / block_length)), 0, block_count - 1)

func distance_to_signal_ahead(s: float, signal_index: int) -> float:
	var d := fposmod(signal_boundary(signal_index) - s, track_length)
	# 列车正压在信号机位置时，下一架应取沿运行方向再往前的一架。
	if block_count > 1 and d <= 0.00001:
		d += track_length
	return d

func next_signal_index(s: float) -> int:
	var best := 0
	var best_d := INF
	for i in block_count:
		var d := distance_to_signal_ahead(s, i)
		if d < best_d:
			best_d = d
			best = i
	return best

func signal_order_from(s: float) -> Array:
	var order: Array = []
	for i in block_count:
		order.append({"index": i, "distance": distance_to_signal_ahead(s, i)})
	order.sort_custom(func(a, b) -> bool: return float(a["distance"]) < float(b["distance"]))
	return order

func update_train_occupancy(head_s: float, train_length: float = 0.0) -> void:
	var length := clampf(train_length, 0.0, track_length - 0.01)
	var tail_s := head_s - length
	for i in block_count:
		train_occupied[i] = 0
		var b := signal_boundary(i)
		var base := int(floor((head_s - b) / track_length))
		for k in range(base - 1, base + 2):
			var bs := b + float(k) * track_length
			var be := bs + block_length
			if head_s >= bs - 0.000000001 and tail_s < be - 0.000000001:
				train_occupied[i] = 1
				break

func recompute_aspects() -> void:
	# 先把所有区段的轨道继电器状态合并完毕，再判下一区段；否则环线末尾会读到上一轮旧状态。
	for i in block_count:
		occupied[i] = 1 if (train_occupied[i] != 0 or manual_occupied[i] != 0) else 0
	for i in block_count:
		var cmd := Aspect.GREEN
		if occupied[i] != 0:
			cmd = Aspect.RED
		elif occupied[(i + 1) % block_count] != 0:
			cmd = Aspect.YELLOW
		command_aspects[i] = cmd
		aspects[i] = _resolve_lamp_fault(i, cmd)

func _resolve_lamp_fault(signal_index: int, commanded: int) -> int:
	# 红灯灯丝继电器落下时，红灯无法证明完好：信号不得开放，按灭灯处理。
	if lamp_faults[signal_index * 3 + LAMP_RED] != 0:
		return Aspect.DARK
	if commanded == Aspect.RED:
		return Aspect.RED
	if commanded == Aspect.YELLOW and lamp_faults[signal_index * 3 + LAMP_YELLOW] != 0:
		return Aspect.RED
	if commanded == Aspect.GREEN and lamp_faults[signal_index * 3 + LAMP_GREEN] != 0:
		return Aspect.RED
	return commanded

func refresh(head_s: float, train_length: float = 0.0) -> void:
	update_train_occupancy(head_s, train_length)
	recompute_aspects()

func set_manual_occupied(block_index: int, value: bool) -> void:
	if block_index < 0 or block_index >= block_count:
		return
	manual_occupied[block_index] = 1 if value else 0
	recompute_aspects()

func clear_manual_occupancy() -> void:
	for i in block_count:
		manual_occupied[i] = 0
	recompute_aspects()

func set_lamp_fault(signal_index: int, lamp_index: int, failed: bool) -> void:
	if signal_index < 0 or signal_index >= block_count or lamp_index < 0 or lamp_index > 2:
		return
	lamp_faults[signal_index * 3 + lamp_index] = 1 if failed else 0
	recompute_aspects()

func clear_lamp_faults() -> void:
	for i in block_count * 3:
		lamp_faults[i] = 0
	recompute_aspects()

func is_lamp_failed(signal_index: int, lamp_index: int) -> bool:
	if signal_index < 0 or signal_index >= block_count or lamp_index < 0 or lamp_index > 2:
		return false
	return lamp_faults[signal_index * 3 + lamp_index] != 0

func is_stop_aspect(aspect: int) -> bool:
	return aspect == Aspect.RED or aspect == Aspect.DARK

static func aspect_name(aspect: int) -> String:
	if aspect >= 0 and aspect < ASPECT_NAMES.size():
		return ASPECT_NAMES[aspect]
	return "未知"

static func aspect_short(aspect: int) -> String:
	if aspect >= 0 and aspect < ASPECT_SHORT.size():
		return ASPECT_SHORT[aspect]
	return "?"

## 返回列车从 prev_head 前进到 head_s 途中压过的第一架信号机；无跨越返回 -1。
## 调用前应先按 prev_head 刷新占用与显示，才能检查“越过瞬间”的信号显示。
func signal_crossed(prev_head: float, head_s: float) -> int:
	var ds := head_s - prev_head
	if ds <= 0.0 or ds >= track_length:
		return -1
	var best := -1
	var best_d := INF
	for i in block_count:
		var d := fposmod(signal_boundary(i) - prev_head, track_length)
		if d > 0.000001 and d <= ds + 0.000001 and d < best_d:
			best_d = d
			best = i
	return best

func occupied_reason(block_index: int) -> String:
	if block_index < 0 or block_index >= block_count:
		return "未知"
	var t := train_occupied[block_index] != 0
	var m := manual_occupied[block_index] != 0
	if t and m:
		return "列车 + 人工占用"
	if t:
		return "列车占用"
	if m:
		return "人工占用（试验）"
	return "空闲"
