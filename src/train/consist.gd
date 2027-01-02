class_name Consist
extends RefCounted
## 列车编组：可动车辆（PoweredVehicle）+ 拖车（TrailerVehicle）列表。
## 只有可动车辆产生牵引力；拖车只能被牵引（可多节，动力分散列车也可多辆可动车辆）。

const COUPLER_Y := 0.88
const VEHICLE_GAP_M := 1.35
const DEFAULT_TRAIN_NUMBER := "559"

const Info = preload("body_info.gd")
var formation: Dictionary = {}
var _numbered := 0

func set_formation(value: Dictionary) -> Consist:
	formation = Info.formation(value)
	for member in vehicles:
		var fixed := str(Info.rules(member).get("fixed_bureau",""))
		if not fixed.is_empty():
			formation.bureau = fixed
			break
	_numbered = 0
	for car in vehicles:
		Info.assign_shared(car.raw,formation)
		_assign_position(car)
	return self

func _assign_position(car: VehicleSpec) -> void:
	if not car.raw.get("body_info",{}).get("order",false): return
	Info.assign_order(car.raw,_numbered)
	_numbered += 1

var train_number: String = DEFAULT_TRAIN_NUMBER
var vehicles: Array[VehicleSpec] = []

func set_train_number(value: String) -> Consist:
	var cleaned := value.strip_edges().trim_suffix("次")
	train_number = cleaned if cleaned != "" else DEFAULT_TRAIN_NUMBER
	return self

func train_number_label() -> String:
	var cleaned := train_number.strip_edges().trim_suffix("次")
	return (cleaned if cleaned != "" else DEFAULT_TRAIN_NUMBER) + "次"

func add(v: VehicleSpec) -> Consist:
	# Splits inherit the original value. On coupling, the configured head wins.
	if formation.is_empty() and v.raw.has("formation"):
		set_formation(v.raw.formation)
	if v.raw.get("body_info",{}).get("legacy_coach",false) and not v.raw.has("coach_options"):
		var settings := preload("res://assets/yz22_rebuilt/settings.gd")
		v.raw.coach_options = settings.randomize_record(settings.saved())
	var fixed := str(Info.rules(v).get("fixed_bureau",""))
	if not fixed.is_empty():
		var shared := Info.formation(formation)
		shared.bureau = fixed
		set_formation(shared)
	if not formation.is_empty(): Info.assign_shared(v.raw,formation)
	if v.raw.has("body_info") and not v.raw.has("body") and not Info.rules(v).get("legacy_coach",false):
		var used := {}
		for other in vehicles:
			if other.raw.has("body"): used[other.raw.body.number] = true
		Info.ensure(v.raw,Info.rules(v),used)
	_assign_position(v)
	vehicles.append(v)
	return self

func powered_vehicles() -> Array:
	var out: Array = []
	for v in vehicles:
		if v.kind == "powered":
			out.append(v)
	return out

func trailers() -> Array:
	var out: Array = []
	for v in vehicles:
		if v.kind == "trailer":
			out.append(v)
	return out

func powered_count() -> int:
	return powered_vehicles().size()

func trailer_count() -> int:
	return trailers().size()

func total_mass_kg() -> float:
	var m := 0.0
	for v in vehicles:
		m += v.mass_kg
		if v is TrailerVehicle:
			m += (v as TrailerVehicle).payload_kg
	return m

func total_length_m() -> float:
	var l := 0.0
	for v in vehicles:
		l += v.length_m
	return l

# Only facing nose ends of compatible cabs engage the retractable coupler.
# Track order is decreasing s; travel direction does not change the join.
static func nose_pair(a: VehicleSpec, b: VehicleSpec) -> bool:
	return a.raw.has("nose_reach_m") and b.raw.has("nose_reach_m") \
		and bool(a.raw.get("yard_reverse",false)) and not bool(b.raw.get("yard_reverse",false))

# Coupling pitch on some EMU drawings already includes the end connections.
static func gap_between(a:VehicleSpec,b:VehicleSpec)->float:
	if nose_pair(a,b): return float(a.raw.nose_reach_m)+float(b.raw.nose_reach_m)
	return 0. if a.raw.get("integral_coupling",false) and b.raw.get("integral_coupling",false) else VEHICLE_GAP_M

func total_length_with_gaps_m() -> float:
	var total:=total_length_m()
	for i in range(1,vehicles.size()):
		total+=gap_between(vehicles[i-1],vehicles[i])
	return total

func placement_offsets() -> Array:
	# 每辆车中心相对第一辆车中心的纵向偏移（向车尾为正）。
	var offsets: Array = []
	for i in vehicles.size():
		if i == 0:
			offsets.append(0.0)
			continue
		var prev_v: VehicleSpec = vehicles[i - 1]
		var cur_v: VehicleSpec = vehicles[i]
		offsets.append(float(offsets[i - 1]) + prev_v.length_m * 0.5 + gap_between(prev_v,cur_v) + cur_v.length_m * 0.5)
	return offsets

func tail_behind_first_m() -> float:
	if vehicles.is_empty():
		return 0.0
	var offsets := placement_offsets()
	var last: VehicleSpec = vehicles[vehicles.size() - 1]
	return float(offsets[offsets.size() - 1]) + last.length_m * 0.5

func summary() -> String:
	var p := powered_vehicles()
	var t := trailers()
	var head := "可动车辆 %d 辆" % p.size()
	if not p.is_empty():
		var pn: Array = []
		for v in p:
			pn.append(v.display_name)
		head += " (" + "、".join(PackedStringArray(pn)) + ")"
	var tail := "拖车 %d 辆" % t.size()
	if not t.is_empty():
		var counts := {}
		for v in t:
			counts[v.display_name] = int(counts.get(v.display_name, 0)) + 1
		var tn: Array = []
		for k in counts.keys():
			tn.append("%s×%d" % [String(k), int(counts[k])])
		tail += " (" + "、".join(PackedStringArray(tn)) + ")"
	return "%s + %s" % [head, tail]

static func single_ss1(train_number: String = DEFAULT_TRAIN_NUMBER) -> Consist:
	return Consist.new().set_train_number(train_number).add(PoweredVehicle.ss1_0809())

## 保持默认单机。显式客车预设使用已注册的 22 型硬座。
static func by_preset(preset: String, train_number: String = DEFAULT_TRAIN_NUMBER) -> Consist:
	var result := single_ss1(train_number)
	if preset in ["passenger","yz22"]:
		for i in 3:
			var spec := VehicleRegistry.build("yz22")
			if spec == null or spec.used_fallback or spec.id != "yz22":
				push_error("未找到 YZ22 车辆清单")
				break
			result.add(spec)
	return result

