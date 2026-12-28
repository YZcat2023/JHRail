extends RefCounted
## 任务描述中的声明式条件。只解析数据，不执行脚本或表达式。
const BAN := Color("ff8585")
const MUST := Color("82efae")
const HELP := "示例：{speedlimit<90} {dwell@河湾所>=22:10}。时刻写成 22:10 或 22:10:30；纯数字表示秒数。"
# 字段：名称、单位、允许的比较符、是否需要检查点
const TYPES := {
	"speedlimit": ["车速", "km/h", ["<", "<="], false],
	"distance": ["累计行驶里程", "m", [">", ">="], false],
	"elapsed": ["任务用时", "s", ["<", "<="], false],
	"punctual": ["到发时间偏差", "s", ["<", "<="], false],
	"trips": ["冒进次数", "次", ["<", "<=", "="], false],
	"overspeed": ["超速次数", "次", ["<", "<=", "="], false],
	"smoothness": ["冲动指数", "", ["<", "<="], false],
	"stop": ["停车位置偏差", "m", ["<", "<="], true],
	"dwell": ["停留至", "时刻或秒数", [">", ">="], true],
	"arrival": ["到达时间", "时刻", ["<", "<="], true],
	"departure": ["出发时间", "时刻", [">", ">="], true],
	"pass": ["通过速度", "km/h", ["<", "<="], true],
}
const SYMBOL := {"<":"<", "<=":"≤", ">":">", ">=":"≥", "=":"="}
const INVERSE := {"<":"≥", "<=":">", ">":"≤", ">=":"<"}

static func help_text() -> String:
	var lines := PackedStringArray()
	for key in TYPES:
		var spec: Array = TYPES[key]
		var unit := String(spec[1])
		if unit == "时刻":
			unit = "HH:MM 或 HH:MM:SS"
		lines.append("%s%s  %s  %s%s" % [key, "@检查点" if spec[3] else "", " / ".join(spec[2]), spec[0], "（%s）" % unit if unit != "" else ""])
	return "\n".join(lines)

static func matches(rule: Dictionary, actual: float) -> bool:
	var limit := float(rule.value)
	match rule.op:
		"<": return actual < limit
		"<=": return actual <= limit
		">": return actual > limit
		">=": return actual >= limit
		"=": return actual == limit
	return false

static func _condition(token: String, checkpoints: Array) -> Dictionary:
	var rx := RegEx.create_from_string(r"^\s*([a-zA-Z]+)(?:\s*@\s*([^{}<>!=@]+))?\s*(<=|>=|<|>|=)\s*([0-9.:]+)\s*$")
	var m := rx.search(token)
	if m == null:
		return {"error":"请按 条件名@检查点 比较符 数值 填写"}
	var key := m.get_string(1).to_lower()
	var target := m.get_string(2).strip_edges()
	var op := m.get_string(3)
	var raw := m.get_string(4)
	if not TYPES.has(key):
		return {"error":"未知条件 " + key}
	var spec: Array = TYPES[key]
	if op not in spec[2]:
		return {"error":"允许的比较符：" + " / ".join(spec[2])}
	var idx := -1
	if spec[3]:
		if target == "":
			return {"error":"缺少 @检查点名 或 @#序号"}
		if target.begins_with("#") and target.substr(1).is_valid_int():
			idx = int(target.substr(1)) - 1
		else:
			for i in checkpoints.size():
				if checkpoints[i].get("name", "") == target:
					if idx != -1:
						return {"error":"检查点重名，请用 @#序号（从 1 开始）"}
					idx = i
		if idx < 0 or idx >= checkpoints.size():
			return {"error":"找不到检查点 " + target}
		target = String(checkpoints[idx].get("name", target))
	elif target != "":
		return {"error":"此条件不接受检查点"}
	var unit := String(spec[1])
	if key == "dwell":
		unit = "时刻" if raw.contains(":") else "s"
	var value := 0.0
	if unit == "时刻":
		if RegEx.create_from_string(r"^(?:[01][0-9]|2[0-3]):[0-5][0-9](?::[0-5][0-9])?$").search(raw) == null:
			return {"error":"请输入有效的 HH:MM 或 HH:MM:SS"}
		var parts := raw.split(":")
		value = float(parts[0]) * 3600 + float(parts[1]) * 60 + (float(parts[2]) if parts.size() == 3 else 0.0)
	else:
		if RegEx.create_from_string(r"^[0-9]+(?:\.[0-9]+)?$").search(raw) == null or not is_finite(float(raw)):
			return {"error":"请填写非负数，省略单位"}
		value = float(raw)
		if unit == "次" and (not raw.is_valid_int() or (op == "=" and value != 0)):
			return {"error":"次数须为整数，等号仅支持 =0"}
		if op == "<" and value == 0:
			return {"error":"严格上限须大于零"}
	if unit == "时刻" and raw.length() == 8 and raw.ends_with(":00"):
		raw = raw.substr(0, 5)
	var number := raw + (" " + unit if unit not in ["", "时刻"] else "")
	var ban := key in ["speedlimit", "pass", "trips", "overspeed", "elapsed", "smoothness"]
	var caption := String(spec[0])
	if unit == "时刻":
		match key:
			"dwell":
				caption = ("停留至 %s 方可发车" if op == ">=" else "须在 %s 之后发车") % raw
			"arrival":
				caption = ("最晚 %s 到达" if op == "<=" else "在 %s 前到达") % raw
			"departure":
				caption = ("最早 %s 发车" if op == ">=" else "在 %s 之后发车") % raw
	elif key == "dwell":
		caption = ("至少停留 %s 秒" if op == ">=" else "停留超过 %s 秒") % raw
	elif unit == "次" and ((op in ["=", "<="] and value == 0) or (op == "<" and value == 1)):
		caption = "冒进停车信号" if key == "trips" else "超速行驶"
	elif ban:
		caption += " " + String(INVERSE[op]) + " " + number
	else:
		caption += " " + String(SYMBOL[op]) + " " + number
	if idx >= 0:
		caption = target + " · " + caption
	return {"key":key, "checkpoint":idx, "op":op, "value":value, "unit":unit, "ban":ban, "text":caption}

static func parse(source: String, checkpoints: Array) -> Dictionary:
	var rules := []
	var errors := PackedStringArray()
	var text := ""
	var cursor := 0
	while cursor < source.length():
		var start := source.find("{", cursor)
		if start < 0:
			text += source.substr(cursor)
			break
		text += source.substr(cursor, start - cursor)
		var end := source.find("}", start + 1)
		if end < 0:
			errors.append("缺少右花括号：" + source.substr(start))
			break
		var token := source.substr(start + 1, end - start - 1)
		var rule := _condition(token, checkpoints)
		if rule.has("error"):
			errors.append("{%s}：%s" % [token, rule.error])
		elif rule not in rules:
			rules.append(rule)
		cursor = end + 1
	if text.contains("}"):
		errors.append("存在多余的右花括号")
	return {"description":text.strip_edges(), "rules":rules, "errors":errors}
