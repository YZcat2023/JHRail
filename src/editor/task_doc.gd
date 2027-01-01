class_name JHRailTaskDoc
extends RefCounted
## 任务编辑文档：基本信息、线路引用、多列车/AI 列车、时刻表、环境（季节/气温/天气/积雪独立）、目标与规则评分。
## 仅保存与校验运营配置；不进入驾驶 HUD，也不在内部直接启动模拟。

const SAVE_DIR := "user://editor/tasks"
const TASK_TYPES := [
	{"id": "free", "name": "自由驾驶"}, {"id": "timetable", "name": "时刻表运营"},
	{"id": "challenge", "name": "驾驶挑战"}, {"id": "emergency", "name": "应急演练"},
]
const CONSIST_PRESETS := [
	{"id": "passenger", "name": "SS1 + 3 辆 YZ22"},
	{"id": "freight", "name": "货车编组"}, {"id": "solo", "name": "单机 SS1"},
]
const AI_STYLES := [
	{"id": "cautious", "name": "保守"}, {"id": "standard", "name": "标准"}, {"id": "aggressive", "name": "果断"},
]
const BRAKE_MARGINS := [
	{"id": "early", "name": "早"}, {"id": "medium", "name": "中"}, {"id": "late", "name": "晚"},
]
const EVENT_KINDS := [
	{"id": "depart", "name": "始发"}, {"id": "pass", "name": "通过"},
	{"id": "stop", "name": "停靠"}, {"id": "arrive", "name": "终到"},
]
const OBJECTIVE_TYPES := [
	{"id": "punctual", "name": "时刻表准点"},
	{"id": "stop_accuracy", "name": "定点停车对标"},
	{"id": "signal", "name": "信号遵守"},
	{"id": "ai_ops", "name": "AI 运营"},
	{"id": "distance", "name": "行驶里程"},
	{"id": "deadline", "name": "限时到达"},
	{"id": "smoothness", "name": "平稳操纵"},
]
const WEATHER_OPTIONS := [
	{"id": 0, "name": "晴"}, {"id": 1, "name": "多云"}, {"id": 2, "name": "阴"}, {"id": 3, "name": "雨"},
	{"id": 4, "name": "雷雨"}, {"id": 5, "name": "雷暴"}, {"id": 6, "name": "雪"}, {"id": 7, "name": "雾"},
]
const SEASON_NAMES := ["春", "夏", "秋", "冬"]
const MAX_AI_TRAINS := 8
const MIN_HEADWAY_S := 90.0

var task_id := "morning_first"
var name := "清晨首班"
var task_type := "timetable"
var difficulty := 2
var briefing := "按时刻表完成清晨首班，在指定位置平稳停车并正点到达。"
var prestart_hint := "雪后轨面湿滑，注意提前制动。"
var route_id := JHCatalog.DEFAULT_ROUTE
var fleet: Array = []
var start_sec := 6.0 * 3600.0
var end_sec := 6.0 * 3600.0 + 600.0
var unlimited := false
var checkpoints: Array = []
var timetable: Array = []
var season := 3
var temp_c := -3.0
var weather_type := 0
var snow_cm := 8.0
var snow_depth_set := false
var wind_pct := 20.0
var manual_weather := {"temp":-3.0,"wind":.2}
var time_flow_x := 1.0
var objectives: Array = []
var rules := {
	"fail_timeout": true, "fail_overspeed": true, "fail_signal": true, "fail_collision": true,
	"manual_exit_fails": false, "allow_pause": true, "allow_reset": true,
}
var score_weights := {"stop": 25.0, "punctual": 35.0, "smooth": 25.0, "compliance": 15.0}
var grades := {"gold": 90.0, "silver": 80.0, "bronze": 70.0}

func _init() -> void:
	reset_template(1400.0)

func reset_template(track_length: float = 1400.0) -> void:
	var L := maxf(track_length, 400.0)
	checkpoints = [
		{"name": "试验站", "s_m": 0.0},
		{"name": "东郊所", "s_m": round(L * 0.33)},
		{"name": "河湾所", "s_m": round(L * 0.66)},
		{"name": "回到试验站", "s_m": round(L)},
	]
	fleet = [
		{
			"id": "player", "code": Consist.DEFAULT_TRAIN_NUMBER, "role": "player", "consist": "solo", "direction": 1,
			"start_s": 0.0, "start_speed_kmh": 0.0, "ai_style": "standard", "speed_margin": 0.95,
			"brake_margin": "medium", "parked": false,
		},
		{
			"id": "ai_1", "code": "K561", "role": "ai", "consist": "solo", "direction": 1,
			"start_s": round(L * 0.5), "start_speed_kmh": 25.0, "ai_style": "standard", "speed_margin": 0.95,
			"brake_margin": "medium", "parked": false,
		},
	]
	start_sec = 6.0 * 3600.0
	end_sec = 6.0 * 3600.0 + 600.0
	unlimited = false
	timetable = [
		{"train_id": "player", "kind": "depart", "cp": 0, "arr": 21600.0, "dep": 21600.0, "tol": 30.0},
		{"train_id": "ai_1", "kind": "depart", "cp": 0, "arr": 21720.0, "dep": 21720.0, "tol": 30.0},
		{"train_id": "player", "kind": "pass", "cp": 1, "arr": 21660.0, "dep": 21660.0, "tol": 30.0},
		{"train_id": "ai_1", "kind": "pass", "cp": 2, "arr": 21850.0, "dep": 21850.0, "tol": 30.0},
		{"train_id": "player", "kind": "stop", "cp": 2, "arr": 21750.0, "dep": 21770.0, "tol": 30.0},
		{"train_id": "ai_1", "kind": "stop", "cp": 1, "arr": 21910.0, "dep": 21925.0, "tol": 30.0},
		{"train_id": "player", "kind": "arrive", "cp": 3, "arr": 21860.0, "dep": 21860.0, "tol": 30.0},
		{"train_id": "ai_1", "kind": "arrive", "cp": 3, "arr": 22040.0, "dep": 22040.0, "tol": 30.0},
	]
	objectives = [
		{"id": "punctual", "type": "punctual", "enabled": true, "params": {"train_id": "player", "tolerance_s": 30}},
		{"id": "stop", "type": "stop_accuracy", "enabled": true, "params": {"train_id": "player", "checkpoint": 2, "tolerance_m": 1.5}},
		{"id": "signal", "type": "signal", "enabled": true, "params": {"train_id": "player", "max_trips": 0, "max_overspeed_kmh": 5, "overspeed_hold_s": 2}},
		{"id": "ai_ops", "type": "ai_ops", "enabled": true, "params": {"train_id": "ai_1", "completion_pct": 100, "punctual_pct": 90}},
	]
	season = 3
	temp_c = -3.0
	weather_type = 0
	snow_cm = 8.0
	snow_depth_set = false
	wind_pct = 20.0
	manual_weather = {"temp":temp_c,"wind":.2}
	time_flow_x = 1.0
	rules = {
		"fail_timeout": true, "fail_overspeed": true, "fail_signal": true, "fail_collision": true,
		"manual_exit_fails": false, "allow_pause": true, "allow_reset": true,
	}
	score_weights = {"stop": 25.0, "punctual": 35.0, "smooth": 25.0, "compliance": 15.0}
	grades = {"gold": 90.0, "silver": 80.0, "bronze": 70.0}

static func create_for_route(p_route_id: String, track_length: float) -> JHRailTaskDoc:
	var doc := JHRailTaskDoc.new()
	doc.route_id = p_route_id
	doc.reset_template(track_length)
	if p_route_id == "default":
		doc.task_id = "default_run"
		doc.name = "DEFAULT · 单线试车"
		if OS.has_feature("jh_shared_default"):
			doc.briefing = "沿 DEFAULT 线路自由试车。"
			doc.prestart_hint = "注意线路尽头。"
			doc.checkpoints.clear()
			doc.timetable.clear()
			doc.objectives.clear()
			doc.fleet.resize(1)
			doc.fleet[0].start_s = 0.0
			return doc
		doc.briefing = "从西埠站出发，经过柳塘站，在石岙站停车。"
		doc.prestart_hint = "确认出站信号，注意终点停车。"
		doc.checkpoints.clear()
		var names := JHCatalog.station_names(p_route_id)
		var stops := JHCatalog.station_progress(p_route_id)
		for i in names.size(): doc.checkpoints.append({"name":names[i],"s_m":track_length*stops[i]})
		doc.fleet.resize(1)
		doc.fleet[0].start_s = doc.checkpoints[0].s_m
		doc.objectives.resize(3)
		doc.timetable.clear()
		for i in 3:
			var t := doc.start_sec + i*120
			doc.timetable.append({"train_id":"player","kind":["depart","pass","arrive"][i],"cp":i,"arr":t,"dep":t,"tol":30.0})
	if p_route_id == "qingling":
		doc.task_id = "qingling_return"
		doc.name = "青岭线 · 本务回送"
		doc.briefing = "驾驶韶山一型电力机车单机由禾川回送青岭。起动两分钟后，对向单机自青岭发车。"
		doc.prestart_hint = "确认出站信号，过桥穿隧后在青岭站停车。"
		doc.checkpoints = [{"name":"禾川站", "s_m":track_length*0.03}, {"name":"青岭站", "s_m":track_length*0.97}]
		for i in 2:
			doc.fleet[i].merge({"code":"单5700" if i == 0 else "单5701", "consist":"solo",
				"start_s":doc.checkpoints[i].s_m, "direction":1 if i == 0 else -1, "start_speed_kmh":0.0}, true)
		doc.timetable = []
		for i in 2:
			for j in 2:
				var t := doc.start_sec + 120*i + 300*j
				doc.timetable.append({"train_id":doc.fleet[i].id, "kind":"depart" if j == 0 else "arrive",
					"cp":j if i == 0 else 1-j, "arr":t, "dep":t, "tol":30.0})
		doc.objectives[1].params.checkpoint = 1
	return doc

# ---------------------------------------------------------------- 时间
static func format_sec(sec: float) -> String:
	var s := int(round(sec))
	var day := int(floor(float(s) / 86400.0))
	var m := posmod(s, 86400)
	var out := "%02d:%02d:%02d" % [m / 3600, (m % 3600) / 60, m % 60]
	if day > 0:
		out += " +%d" % day
	return out

static func parse_time(text: String) -> float:
	var t := text.strip_edges().replace("：", ":").replace(" ", "")
	if t == "":
		return -1.0
	var day_extra := 0
	if t.contains("+"):
		var parts := t.split("+", false)
		t = parts[0]
		if parts.size() > 1:
			day_extra = int(parts[1])
	var bits := t.split(":", false)
	if bits.size() < 2:
		return -1.0
	var hh := int(bits[0])
	var mm := int(bits[1])
	var ss := int(bits[2]) if bits.size() >= 3 else 0
	if hh < 0 or hh > 23 or mm < 0 or mm > 59 or ss < 0 or ss > 63:
		return -1.0
	return float(day_extra * 86400 + hh * 3600 + mm * 60 + ss)

static func window_span(start_s: float, end_s: float) -> float:
	var span := end_s - start_s
	if span < 0.0:
		span += 86400.0
	return span

static func relative_time(sec: float, start_s: float) -> float:
	return sec if sec >= start_s else sec + 86400.0

# ---------------------------------------------------------------- 列车编组
func train_by_id(train_id: String) -> Dictionary:
	for tr in fleet:
		if String(tr.get("id", "")) == train_id:
			return tr
	return {}

func player_train() -> Dictionary:
	for tr in fleet:
		if String(tr.get("role", "")) == "player":
			return tr
	return {}

func ai_trains() -> Array:
	var out: Array = []
	for tr in fleet:
		if String(tr.get("role", "")) == "ai":
			out.append(tr)
	return out

func next_train_code() -> String:
	var used := {}
	for tr in fleet:
		used[String(tr.get("code", ""))] = true
	var n := 561
	while used.has("K%d" % n):
		n += 1
	return "K%d" % n

func add_ai_train(track_length: float) -> Dictionary:
	if ai_trains().size() >= MAX_AI_TRAINS:
		return {}
	var used_ids := {}
	for tr in fleet:
		used_ids[String(tr.get("id", ""))] = true
	var idx := 1
	while used_ids.has("ai_%d" % idx):
		idx += 1
	var tr := {
		"id": "ai_%d" % idx, "code": next_train_code(), "role": "ai", "consist": "solo", "direction": 1,
		"start_s": round(maxf(track_length, 400.0) * 0.5), "start_speed_kmh": 20.0, "ai_style": "standard",
		"speed_margin": 0.92, "brake_margin": "medium", "parked": false,
	}
	fleet.append(tr)
	var t0 := start_sec + 180.0
	timetable.append({"train_id": String(tr["id"]), "kind": "depart", "cp": 0, "arr": t0, "dep": t0, "tol": 30.0})
	timetable.append({"train_id": String(tr["id"]), "kind": "arrive", "cp": maxi(checkpoints.size() - 1, 0), "arr": t0 + 360.0, "dep": t0 + 360.0, "tol": 30.0})
	return tr

func remove_train(train_id: String) -> bool:
	var tr := train_by_id(train_id)
	if tr.is_empty() or String(tr.get("role", "")) == "player":
		return false
	fleet.erase(tr)
	var kept: Array = []
	for e in timetable:
		if String(e.get("train_id", "")) != train_id:
			kept.append(e)
	timetable = kept
	var ok: Array = []
	for o in objectives:
		var params: Dictionary = o.get("params", {})
		if String(params.get("train_id", "")) != train_id:
			ok.append(o)
	objectives = ok
	return true

func set_player_train(train_id: String) -> bool:
	var target := train_by_id(train_id)
	if target.is_empty():
		return false
	for tr in fleet:
		if String(tr.get("id", "")) == train_id:
			tr["role"] = "player"
			tr["parked"] = false
		elif String(tr.get("role", "")) == "player":
			tr["role"] = "ai"
	return true

func set_train_parked(train_id: String, parked: bool) -> void:
	var tr := train_by_id(train_id)
	if tr.is_empty() or String(tr.get("role", "")) == "player":
		return
	tr["parked"] = parked

# ---------------------------------------------------------------- 检查点与时刻表
func add_checkpoint(name_text: String, s_m: float) -> int:
	checkpoints.append({"name": name_text, "s_m": s_m})
	return checkpoints.size() - 1

func remove_checkpoint(idx: int) -> void:
	if idx < 0 or idx >= checkpoints.size() or checkpoints.size() <= 2:
		return
	checkpoints.remove_at(idx)
	for e in timetable:
		var cp := int(e.get("cp", 0))
		if cp == idx:
			e["cp"] = -1
		elif cp > idx:
			e["cp"] = cp - 1
	for o in objectives:
		var params: Dictionary = o.get("params", {})
		if params.has("checkpoint"):
			var c := int(params["checkpoint"])
			if c == idx:
				params["checkpoint"] = 0
			elif c > idx:
				params["checkpoint"] = c - 1

func add_timetable_row(train_id: String = "") -> Dictionary:
	var tid := train_id
	if tid == "" and fleet.size() > 0:
		tid = String(fleet[0].get("id", "player"))
	var row := {"train_id": tid, "kind": "pass", "cp": mini(1, maxi(checkpoints.size() - 1, 0)), "arr": start_sec, "dep": start_sec, "tol": 30.0}
	timetable.append(row)
	return row

func remove_timetable_row(idx: int) -> void:
	if idx >= 0 and idx < timetable.size():
		timetable.remove_at(idx)

# ---------------------------------------------------------------- 环境（严格解耦）
func set_weather(idx: int) -> void:
	weather_type = clampi(idx, 0, 7)

func set_temperature(value: float) -> void:
	temp_c = clampf(value, -20.0, 40.0)
	manual_weather["temp"] = temp_c

func set_season(idx: int) -> void:
	season = clampi(idx, 0, 3)

func set_snow_cm(value: float) -> void:
	snow_depth_set = true
	snow_cm = clampf(value, 5.0, 26.0)

func set_wind_pct(value: float) -> void:
	wind_pct = clampf(value, 0.0, 100.0)
	manual_weather["wind"] = wind_pct/100.

func weather_name(idx: int = -1) -> String:
	var i := weather_type if idx < 0 else idx
	for w in WEATHER_OPTIONS:
		if int(w["id"]) == clampi(i, 0, 7):
			return String(w["name"])
	return "晴"

func environment_params() -> Dictionary:
	return {
		"season": season, "temp_c": temp_c, "weather": weather_type, "snow_cm": snow_cm, "snow_depth_set":snow_depth_set,
		"wind_pct": wind_pct, "time_flow_x": time_flow_x, "manual_weather":manual_weather.duplicate(),
		"time_hours": fposmod(start_sec / 3600.0, 24.0),
	}

# ---------------------------------------------------------------- 目标与规则
func objective_title(type_id: String) -> String:
	for o in OBJECTIVE_TYPES:
		if String(o["id"]) == type_id:
			return String(o["name"])
	return type_id

const Conditions := preload("res://src/editor/task_conditions.gd")

static func display_time(sec: float) -> String:
	var stamp := format_sec(sec)
	if roundi(sec) % 60 == 0:
		return stamp.left(5) + stamp.substr(8)
	return stamp

func description_source() -> String:
	var main := briefing.strip_edges()
	var hint := prestart_hint.strip_edges()
	if hint.is_empty() or main.ends_with(hint):
		return main
	return (main + " " + hint).strip_edges()

func set_description(value: String) -> void:
	briefing = value
	prestart_hint = ""

func objective_lines(obj: Dictionary) -> Array:
	var p: Dictionary = obj.get("params", {})
	var tr := train_by_id(String(p.get("train_id", "player")))
	var prefix := ""
	if tr.get("role") == "ai":
		prefix = String(tr.get("code", "")).trim_suffix("次") + "次 · "
	var rows := []
	var cp := int(p.get("checkpoint", 0))
	var place := String(checkpoints[cp].get("name", "")) if cp >= 0 and cp < checkpoints.size() else "指定检查点"
	match String(obj.get("type", "")):
		"punctual":
			rows.append({"ban":false, "text":"各检查点到发时间偏差 ≤ %d 秒" % int(p.get("tolerance_s", 30))})
		"stop_accuracy":
			rows.append({"ban":false, "text":"在%s停稳，停车位置偏差 ≤ %.1f 米" % [place, float(p.get("tolerance_m", 1.5))]})
		"signal":
			var trips := int(p.get("max_trips", 0))
			rows.append({"ban":true, "text":"冒进停车信号" if trips == 0 else "冒进次数超过 %d 次" % trips})
			rows.append({"ban":true, "text":"超出限速 %d km/h 并持续 %d 秒" % [int(p.get("max_overspeed_kmh", 5)), int(p.get("overspeed_hold_s", 2))]})
		"ai_ops":
			rows.append({"ban":false, "text":"完成率 ≥ %d%%，准点率 ≥ %d%%" % [int(p.get("completion_pct", 100)), int(p.get("punctual_pct", 90))]})
		"distance":
			rows.append({"ban":false, "text":"累计行驶里程 ≥ %d 米" % int(p.get("distance_m", 500))})
		"deadline":
			rows.append({"ban":false, "text":"在 %s 前到达%s" % [display_time(float(p.get("deadline_sec", start_sec + 300.0))), place]})
		"smoothness":
			rows.append({"ban":true, "text":"冲动指数 > %.1f" % float(p.get("limit", 2.0))})
	for row in rows:
		row.text = prefix + row.text
	return rows

func objective_summary(obj: Dictionary) -> String:
	var lines := PackedStringArray()
	for row in objective_lines(obj):
		lines.append(("禁止  " if row.ban else "强制  ") + row.text)
	return "；".join(lines)

func task_content() -> Dictionary:
	var content := Conditions.parse(description_source(), checkpoints)
	for obj in objectives:
		if obj.get("enabled", true):
			for row in objective_lines(obj):
				content.rules.append(row)
	return content

func add_objective(type_id: String) -> Dictionary:
	var params := {}
	match type_id:
		"punctual": params = {"train_id": "player", "tolerance_s": 30}
		"stop_accuracy": params = {"train_id": "player", "checkpoint": 1, "tolerance_m": 1.5}
		"signal": params = {"train_id": "player", "max_trips": 0, "max_overspeed_kmh": 5, "overspeed_hold_s": 2}
		"ai_ops":
			var ai := ai_trains()
			params = {"train_id": String(ai[0].get("id", "ai_1")) if ai.size() > 0 else "player", "completion_pct": 100, "punctual_pct": 90}
		"distance": params = {"distance_m": 500}
		"deadline": params = {"checkpoint": maxi(checkpoints.size() - 1, 0), "deadline_sec": start_sec + 300.0}
		"smoothness": params = {"limit": 2.0}
		_: params = {}
	var oid := "%s_%d" % [type_id, objectives.size() + 1]
	var obj := {"id": oid, "type": type_id, "enabled": true, "params": params}
	objectives.append(obj)
	return obj

func remove_objective(idx: int) -> void:
	if idx >= 0 and idx < objectives.size():
		objectives.remove_at(idx)

func objective_enabled_count() -> int:
	var n := 0
	for o in objectives:
		if bool(o.get("enabled", true)):
			n += 1
	return n

func score_weight_sum() -> float:
	var total := 0.0
	for k in score_weights.keys():
		total += maxf(float(score_weights[k]), 0.0)
	return total

func normalized_score_weights() -> Dictionary:
	var total := maxf(score_weight_sum(), 0.001)
	var out := {}
	for k in score_weights.keys():
		out[k] = maxf(float(score_weights[k]), 0.0) / total * 100.0
	return out

# ---------------------------------------------------------------- 校验
func validate(track_length: float) -> Array:
	var issues: Array = []
	for message in Conditions.parse(description_source(), checkpoints).errors:
		issues.append({"level":"error", "text":"任务描述：" + message})
	var L := maxf(track_length, 1.0)
	# 检查点
	if checkpoints.size() < 2:
		issues.append({"level": "error", "text": "至少需要两个检查点"})
	for i in checkpoints.size():
		var sm := float(checkpoints[i].get("s_m", 0.0))
		if sm < -0.5 or sm > L + 0.5:
			issues.append({"level": "error", "text": "检查点「%s」里程 %.0f m 超出线路全长 %.0f m" % [String(checkpoints[i].get("name", "")), sm, L]})
		if i > 0 and sm < float(checkpoints[i - 1].get("s_m", 0.0)) - 0.01:
			issues.append({"level": "warn", "text": "检查点「%s」里程小于前一个检查点，建议按运行方向递增" % String(checkpoints[i].get("name", ""))})
	# 运营时段
	var span := window_span(start_sec, end_sec)
	if not unlimited and span <= 0.0:
		issues.append({"level": "error", "text": "结束时间必须晚于开始时间"})
	elif not unlimited and span > 6.0 * 3600.0:
		issues.append({"level": "warn", "text": "运营时段超过 6 小时，检查点与时刻表可能跨日"})
	# 列车
	var players := 0
	var ai_n := 0
	var opposite: Array = []
	var seen_ids := {}
	for tr in fleet:
		var role := String(tr.get("role", "ai"))
		var code_s := String(tr.get("code", "?"))
		if seen_ids.has(String(tr.get("id", ""))):
			issues.append({"level": "error", "text": "列车 ID 重复：%s" % String(tr.get("id", ""))})
		seen_ids[String(tr.get("id", ""))] = true
		if role == "player":
			players += 1
		elif role == "ai":
			ai_n += 1
			if not bool(tr.get("parked", false)) and int(tr.get("direction", 1)) < 0:
				opposite.append(code_s)
		if String(tr.get("code", "")).strip_edges() == "":
			issues.append({"level": "warn", "text": "有列车未填写车次"})
	if players != 1:
		issues.append({"level": "error", "text": "必须有且仅有 1 列玩家列车（当前 %d 列）" % players})
	if ai_n > MAX_AI_TRAINS:
		issues.append({"level": "error", "text": "AI 列车最多 %d 列" % MAX_AI_TRAINS})
	if opposite.size() > 0 and route_id != "qingling":
		issues.append({"level": "error", "text": "单线无法会让：反向 AI 列车 %s 与其它列车在同一运营窗口重叠" % "、".join(PackedStringArray(opposite))})
	# 时刻表逐条
	for idx in timetable.size():
		var e: Dictionary = timetable[idx]
		var tid := String(e.get("train_id", ""))
		var tr := train_by_id(tid)
		if tr.is_empty():
			issues.append({"level": "warn", "text": "时刻表第 %d 行引用了不存在的列车 %s" % [idx + 1, tid]})
			continue
		var cp := int(e.get("cp", -1))
		if cp < 0 or cp >= checkpoints.size():
			issues.append({"level": "error", "text": "%s 的时刻表第 %d 行未指向有效检查点" % [String(tr.get("code", "")), idx + 1]})
			continue
		var arr_s := float(e.get("arr", 0.0))
		var dep_s := float(e.get("dep", arr_s))
		if dep_s + 0.5 < arr_s:
			issues.append({"level": "error", "text": "%s 在 %s 的发车时刻早于到达时刻" % [String(tr.get("code", "")), String(checkpoints[cp].get("name", ""))]})
		if not unlimited:
			for mark in [[arr_s, "到达"], [dep_s, "发车"]]:
				var rel := relative_time(float(mark[0]), start_sec)
				if rel < start_sec - 0.5 or rel > start_sec + span + 0.5:
					issues.append({"level": "error", "text": "%s 在 %s 的%s时刻 %s 超出运营时段" % [String(tr.get("code", "")), String(checkpoints[cp].get("name", "")), String(mark[1]), format_sec(float(mark[0]))]})
					break
	# 每列车时序与粗略可行性
	for tr in fleet:
		var tid_s := String(tr.get("id", ""))
		var evs: Array = []
		for e in timetable:
			if String(e.get("train_id", "")) == tid_s and int(e.get("cp", -1)) >= 0 and int(e.get("cp", -1)) < checkpoints.size():
				evs.append(e)
		if evs.is_empty():
			if String(tr.get("role", "")) == "player":
				issues.append({"level": "warn", "text": "玩家列车 %s 还没有时刻表条目" % String(tr.get("code", ""))})
			continue
		evs.sort_custom(func(a, b): return int(a["cp"]) < int(b["cp"]))
		if int(tr.get("direction",1)) < 0: evs.reverse()
		var prev_rel := -INF
		for e in evs:
			var rel := relative_time(float(e.get("dep", e.get("arr", 0.0))), start_sec)
			if rel < prev_rel - 1.0:
				issues.append({"level": "warn", "text": "%s 的时刻表顺序与运行方向不一致（%s）" % [String(tr.get("code", "")), String(checkpoints[int(e["cp"])].get("name", ""))]})
			prev_rel = maxf(prev_rel, rel)
		if evs.size() >= 2:
			var first_e: Dictionary = evs[0]
			var last_e: Dictionary = evs[evs.size() - 1]
			var dist := absf(float(checkpoints[int(last_e["cp"])].get("s_m", 0.0)) - float(checkpoints[int(first_e["cp"])].get("s_m", 0.0)))
			var planned := relative_time(float(last_e.get("arr", 0.0)), start_sec) - relative_time(float(first_e.get("dep", first_e.get("arr", 0.0))), start_sec)
			var estimate := dist / (80.0 / 3.6) + 35.0
			if dist > 100.0 and planned > 0.0 and planned + 5.0 < estimate:
				issues.append({"level": "warn", "text": "%s 计划用时 %s 短于粗略动力估算（约 %s）" % [String(tr.get("code", "")), format_sec(planned), format_sec(estimate)]})
			elif dist > 100.0 and planned > estimate * 2.5 + 120.0:
				issues.append({"level": "warn", "text": "%s 计划用时明显宽裕（%s，估算约 %s）" % [String(tr.get("code", "")), format_sec(planned), format_sec(estimate)]})
	# 同向追踪间隔（同检查点、同方向、不同列车）
	for i in checkpoints.size():
		for a in range(fleet.size()):
			for b in range(a + 1, fleet.size()):
				var ta: Dictionary = fleet[a]
				var tb: Dictionary = fleet[b]
				if bool(ta.get("parked", false)) or bool(tb.get("parked", false)):
					continue
				if int(ta.get("direction", 1)) != int(tb.get("direction", 1)):
					continue
				var ea: Dictionary = {}
				var eb: Dictionary = {}
				for e in timetable:
					if int(e.get("cp", -1)) == i and String(e.get("train_id", "")) == String(ta.get("id", "")):
						ea = e
					if int(e.get("cp", -1)) == i and String(e.get("train_id", "")) == String(tb.get("id", "")):
						eb = e
				if ea.is_empty() or eb.is_empty():
					continue
				var gap := absf(relative_time(float(ea.get("dep", ea.get("arr", 0.0))), start_sec) - relative_time(float(eb.get("dep", eb.get("arr", 0.0))), start_sec))
				if gap < 30.0:
					issues.append({"level": "error", "text": "%s 与 %s 在 %s 间隔仅 %.0f s，低于最小追踪间隔" % [String(ta.get("code", "")), String(tb.get("code", "")), String(checkpoints[i].get("name", "")), gap]})
				elif gap < MIN_HEADWAY_S:
					issues.append({"level": "warn", "text": "%s 与 %s 在 %s 追踪间隔 %.0f s，小于建议 %d s" % [String(ta.get("code", "")), String(tb.get("code", "")), String(checkpoints[i].get("name", "")), gap, int(MIN_HEADWAY_S)]})
	if objective_enabled_count() == 0:
		issues.append({"level": "warn", "text": "尚未启用任何任务目标"})
	if score_weight_sum() <= 0.001:
		issues.append({"level": "error", "text": "评分权重之和不能为 0"})
	else:
		for k in score_weights.keys():
			if float(score_weights[k]) < 0.0:
				issues.append({"level": "error", "text": "评分权重不能为负"})
				break
	var g_gold := float(grades.get("gold", 90.0))
	var g_silver := float(grades.get("silver", 80.0))
	var g_bronze := float(grades.get("bronze", 70.0))
	if not (g_gold > g_silver and g_silver > g_bronze and g_bronze > 0.0 and g_gold <= 100.0):
		issues.append({"level": "error", "text": "评级线需满足 金 > 银 > 铜"})
	if issues.is_empty():
		issues.append({"level": "ok", "text": "校验通过：时刻表、编组、目标与评分均可保存"})
	return issues

static func issues_have_error(issues: Array) -> bool:
	for it in issues:
		if String(it.get("level", "")) == "error":
			return true
	return false

# ---------------------------------------------------------------- 存盘
func to_dict() -> Dictionary:
	return {
		"kind": "jhrail_task", "version": 1,
		"task_id": task_id, "name": name, "task_type": task_type, "difficulty": difficulty,
		"briefing": briefing, "prestart_hint": prestart_hint, "route_id": route_id,
		"fleet": fleet.duplicate(true), "start_sec": start_sec, "end_sec": end_sec, "unlimited": unlimited,
		"checkpoints": checkpoints.duplicate(true), "timetable": timetable.duplicate(true),
		"season": season, "temp_c": temp_c, "weather_type": weather_type, "snow_cm": snow_cm, "snow_depth_set":snow_depth_set,
		"wind_pct": wind_pct, "time_flow_x": time_flow_x, "manual_weather":manual_weather.duplicate(),
		"objectives": objectives.duplicate(true), "rules": rules.duplicate(true),
		"score_weights": score_weights.duplicate(true), "grades": grades.duplicate(true),
	}

static func from_dict(d: Dictionary) -> JHRailTaskDoc:
	var doc := JHRailTaskDoc.new()
	doc.task_id = String(d.get("task_id", doc.task_id))
	doc.name = String(d.get("name", doc.name))
	doc.task_type = String(d.get("task_type", doc.task_type))
	doc.difficulty = clampi(int(d.get("difficulty", doc.difficulty)), 1, 3)
	doc.briefing = String(d.get("briefing", doc.briefing))
	doc.prestart_hint = String(d.get("prestart_hint", doc.prestart_hint))
	doc.route_id = String(d.get("route_id", doc.route_id))
	if d.get("fleet", []) is Array and (d.get("fleet", []) as Array).size() > 0:
		doc.fleet = (d["fleet"] as Array).duplicate(true)
	if d.get("checkpoints", []) is Array and (d.get("checkpoints", []) as Array).size() >= 2:
		doc.checkpoints = (d["checkpoints"] as Array).duplicate(true)
	if d.get("timetable", []) is Array:
		doc.timetable = (d["timetable"] as Array).duplicate(true)
	if d.get("objectives", []) is Array:
		doc.objectives = (d["objectives"] as Array).duplicate(true)
	doc.start_sec = float(d.get("start_sec", doc.start_sec))
	doc.end_sec = float(d.get("end_sec", doc.end_sec))
	doc.unlimited = bool(d.get("unlimited", doc.unlimited))
	doc.season = clampi(int(d.get("season", doc.season)), 0, 3)
	doc.temp_c = clampf(float(d.get("temp_c", doc.temp_c)), -20.0, 40.0)
	doc.weather_type = clampi(int(d.get("weather_type", doc.weather_type)), 0, 7)
	doc.snow_cm = clampf(float(d.get("snow_cm", doc.snow_cm)), 5.0, 26.0)
	doc.snow_depth_set = bool(d.get("snow_depth_set",doc.snow_cm != 8.0))
	doc.wind_pct = clampf(float(d.get("wind_pct", doc.wind_pct)), 0.0, 100.0)
	doc.manual_weather = d.get("manual_weather",{"temp":doc.temp_c,"wind":doc.wind_pct/100.}).duplicate()
	doc.time_flow_x = clampf(float(d.get("time_flow_x", doc.time_flow_x)), 0.0, 3.0)
	if d.get("rules", {}) is Dictionary:
		for k in (d["rules"] as Dictionary).keys():
			doc.rules[k] = (d["rules"] as Dictionary)[k]
	if d.get("score_weights", {}) is Dictionary:
		for k in (d["score_weights"] as Dictionary).keys():
			doc.score_weights[k] = float((d["score_weights"] as Dictionary)[k])
	if d.get("grades", {}) is Dictionary:
		for k in (d["grades"] as Dictionary).keys():
			doc.grades[k] = float((d["grades"] as Dictionary)[k])
	return doc

func doc_path() -> String:
	return "%s/%s.json" % [SAVE_DIR, task_id.validate_filename()]

static func saved_path(task_id: String) -> String:
	return "%s/%s.json" % [SAVE_DIR, task_id.validate_filename()]

static func has_saved(task_id: String) -> bool:
	return FileAccess.file_exists(saved_path(task_id))

func save_to_disk() -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	var path := doc_path()
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(to_dict(), "\t"))
		f.close()
	return path

static func load_saved(task_id: String) -> JHRailTaskDoc:
	var path := saved_path(task_id)
	if not FileAccess.file_exists(path):
		return null
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return from_dict(parsed)
	return null

static func list_saved_ids() -> PackedStringArray:
	var out := PackedStringArray()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return out
	for fn in dir.get_files():
		if fn.ends_with(".json"):
			out.append(fn.get_basename())
	out.sort()
	return out


