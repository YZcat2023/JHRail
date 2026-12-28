extends RefCounted
## 物候：植被的黄绿由「纬度 + 月份」两个连续量共同决定，季节枚举只是它的粗粒度标签。
## 以前按季节二值开关（夏 autumn=0、秋 autumn=1）：8 月一片油绿、9 月整片枯黄，中间没有任何过渡。
## 现在给出 0..1 的连续权重：八月初梢头零星见黄，九月黄绿夹杂，十月基本全黄，入冬落叶落光。
## 纬度这一头：把四区物候表按纬度锚点线性插值（23.1/29.6/30.6/39.9/45.8°N），
## 再叠一个约 1 天/度 的北早南晚修正 —— 全程连续，不会在气候区边界跳档。
## 月份这一头：秋季起始月前 2 个月由 0 平滑升到 0.6，起始次月满黄。
## 南半球按当地月（+6 个月）换算；海拔、海陆与洋流差异仍未建模（与 route_calendar 一致）。

const BASE_LATITUDE := 30.6              # 华中参考纬度（同 route_calendar.REGION_LATITUDE）
const LAT_ANCHORS := [23.1, 29.6, 30.6, 39.9, 45.8]
const REGION_BY_LAT := ["south_china", "southwest", "central_china", "north_china", "northeast"]
const FALLBACK_STARTS := {
	"central_china": [3, 6, 9, 12],
	"north_china": [4, 6, 9, 11],
	"northeast": [4, 7, 9, 11],
	"southwest": [3, 5, 10, 12],
	"south_china": [2, 5, 11, 13],
}
const AUTUMN_TILT := 0.020               # 每北移 1 度，秋季提前约 0.6 天
const WINTER_TILT := 0.012
const AUTUMN_AT := 0.60                  # 秋季起始月（华中 9 月）：黄绿夹杂
const AUTUMN_FULL := 1.00                # 起始次月（华中 10 月）：满黄
const WINTER_AT := 0.60                  # 冬季起始月（华中 12 月）

static func _script_of(calendar):
	if calendar == null:
		return null
	return calendar.get_script()

## 四区物候表（季节起始月）。优先读 route_calendar 的常量表，读不到用本地副本。
static func table_starts(calendar) -> Dictionary:
	var script = _script_of(calendar)
	if script != null and script.has_method("get_script_constant_map"):
		var table = script.get_script_constant_map().get("STARTS", null)
		if table is Dictionary and table.size() >= 5:
			return table
	return FALLBACK_STARTS

## 按纬度在五个锚点之间线性插值取某个季节的起始月（连续）。
static func _lat_pick(lat: float, table: Dictionary, idx: int) -> float:
	var vals: Array = []
	for i in LAT_ANCHORS.size():
		var rid := String(REGION_BY_LAT[i])
		var arr: Array = table.get(rid, FALLBACK_STARTS[rid])
		vals.append(float(arr[idx]))
	if lat <= float(LAT_ANCHORS[0]):
		return float(vals[0])
	for i in range(1, LAT_ANCHORS.size()):
		if lat <= float(LAT_ANCHORS[i]):
			var k := (lat - float(LAT_ANCHORS[i - 1])) / (float(LAT_ANCHORS[i]) - float(LAT_ANCHORS[i - 1]))
			return lerpf(float(vals[i - 1]), float(vals[i]), k)
	return float(vals[vals.size() - 1])

static func latitude_of(calendar) -> float:
	return absf(float(calendar.latitude)) if calendar != null else BASE_LATITUDE

## 纬度修正后的（秋季起始月, 冬季起始月），可为小数。
static func onset_months(calendar) -> Vector2:
	var lat := latitude_of(calendar)
	var table := table_starts(calendar)
	var autumn := _lat_pick(lat, table, 2) - (lat - BASE_LATITUDE) * AUTUMN_TILT
	var winter := _lat_pick(lat, table, 3) - (lat - BASE_LATITUDE) * WINTER_TILT
	return Vector2(autumn, winter)

static func spring_month(calendar) -> float:
	return _lat_pick(latitude_of(calendar), table_starts(calendar), 0)

## 当地月（保留小数）。南半球按 +6 个月换算，与 RouteCalendar.local_month 一致。
static func local_month(month: float, calendar) -> float:
	var m := fposmod(month - 1.0, 12.0) + 1.0
	if calendar != null and bool(calendar.get("southern")):
		m = fposmod(m + 5.0, 12.0) + 1.0
	return m

## 返回 (秋季权重, 冬季权重)，均 0..1。month 可带小数（草种错峰用月份偏移）。
static func weights(month: float, calendar) -> Vector2:
	var m := local_month(month, calendar)
	var spring := spring_month(calendar)
	var on := onset_months(calendar)
	var autumn_start := on.x
	var winter_start := on.y
	var after := fposmod(m - autumn_start, 12.0)    # 距秋季起始月的月数
	var before := fposmod(autumn_start - m, 12.0)   # 离秋季起始月还有几个月
	var autumn := 0.0
	if after <= 1.0:
		autumn = lerpf(AUTUMN_AT, AUTUMN_FULL, after)
	else:
		var fall_from := maxf(fposmod(winter_start - autumn_start, 12.0), 1.0)
		var spring_from := fposmod(spring - autumn_start, 12.0)
		if spring_from <= fall_from + 0.5:
			spring_from = fall_from + 0.5
		if after <= fall_from:
			autumn = AUTUMN_FULL
		elif after <= spring_from:
			autumn = lerpf(AUTUMN_FULL, 0.0, (after - fall_from) / (spring_from - fall_from))
	# 秋季起始前 2 个月由 0 平滑升到 0.6：华中 8 月（前 1 个月）约 0.15，梢头先黄。
	if before < 2.0:
		var pre := 1.0 - before * 0.5
		autumn = maxf(autumn, AUTUMN_AT * pre * pre)
	var winter := 0.0
	var q := fposmod(m - winter_start, 12.0)
	var winter_spring := fposmod(spring - winter_start, 12.0)
	if winter_spring <= 2.5:
		winter_spring = 2.5
	if q <= 1.0:
		winter = lerpf(WINTER_AT, 1.0, q)
	elif q <= 2.0:
		winter = 1.0
	elif q <= winter_spring:
		winter = lerpf(1.0, 0.0, (q - 2.0) / (winter_spring - 2.0))
	var before_w := fposmod(winter_start - m, 12.0)
	if before_w < 2.0:
		var pre_w := 1.0 - before_w * 0.5
		winter = maxf(winter, WINTER_AT * pre_w * pre_w)
	return Vector2(clampf(autumn, 0.0, 1.0), clampf(winter, 0.0, 1.0))

## 是否处在「黄绿夹杂」的秋季过渡（0.2..0.85），供 HUD 与测试判断。
static func is_turning(month: float, calendar) -> bool:
	var wt := weights(month, calendar)
	return wt.x > 0.2 and wt.x < 0.85
