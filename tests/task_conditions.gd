extends SceneTree

const Rules := preload("res://src/editor/task_conditions.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var doc := JHRailTaskDoc.new()
	doc.objectives.clear()
	doc.briefing = "注意信号。{speedlimit<90}{dwell@河湾所>=22:10}"
	doc.prestart_hint = "提前制动。"
	var content := doc.task_content()
	check(content.errors.is_empty() and content.rules.size() == 2, "解析多个条件")
	check(content.description == "注意信号。 提前制动。", "合并描述和原提示")
	var limit: Dictionary = content.rules[0]
	check(limit.ban and Rules.matches(limit, 89.99) and not Rules.matches(limit, 90), "严格限速边界")
	var dwell: Dictionary = content.rules[1]
	check(not dwell.ban and dwell.text.contains("22:10") and dwell.unit == "时刻", "停留时刻显示")
	check(not Rules.matches(dwell, 79799) and Rules.matches(dwell, 79800), "22:10 发车边界")
	doc.set_description("{dwell@河湾所>=20}{arrival@河湾所<=22:10:30}{departure@河湾所>22:10}")
	var times := doc.task_content()
	check(times.rules.size() == 3 and times.rules[0].value == 20 and times.rules[0].unit == "s", "兼容旧版秒数")
	check(times.rules[1].value == 79830 and not Rules.matches(times.rules[2],79800), "秒级时刻与严格比较")
	check(doc.display_time(79800) == "22:10" and doc.display_time(79801) == "22:10:01", "整分省略秒")
	doc.set_description("{dwell@河湾所>=24:00}{dwell@河湾所>=22:60}{missing=0}{speedlimit<}")
	check(doc.task_content().errors.size() == 4 and doc.issues_have_error(doc.validate(1400)), "无效条件必须报错")
	doc.checkpoints.append(doc.checkpoints[2].duplicate())
	doc.set_description("{dwell@河湾所>=22:10}{dwell@#3>=22:10}")
	check(doc.task_content().errors.size() == 1 and doc.task_content().rules.size() == 1, "检查点重名时用序号消歧")
	var menu := JHRailHUD.new()
	root.add_child(menu)
	menu.setup(null)
	doc = JHRailTaskDoc.new()
	doc.set_description("正文。{speedlimit<90}{dwell@河湾所>=22:10}")
	menu.show_task(doc)
	var red := false
	var green := false
	for label in menu.task_goals.get_children():
		check(not label.text.contains("（玩家）"), "要求不重复玩家身份")
		if label.text.contains("90 km/h"):
			red = label.get_theme_color("font_color").is_equal_approx(Rules.BAN)
		if label.text.contains("22:10"):
			green = label.get_theme_color("font_color").is_equal_approx(Rules.MUST)
	check(red and green, "红色禁止与绿色强制")
	check(menu.task_info.get_child(-1).text == "正文。", "任务描述不显示语法")
	menu.free()
	print("TASK CONDITIONS failures=", failures)
	quit(1 if failures else 0)
