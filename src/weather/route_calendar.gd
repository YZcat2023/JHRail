extends RefCounted
## 演示线路的整月物候表，不是城市气象预报。华中为基准；地点决定四季的起始月。
## 编号沿用 WeatherModel.Season：春 0、夏 1、秋 2、冬 3。13 表示当年 12 月仍是秋。
const BASE := "central_china"
const NAMES := {
	"central_china": "华中", "north_china": "华北", "northeast": "东北",
	"southwest": "西南", "south_china": "华南",
}
const STARTS := {
	"central_china": [3, 6, 9, 12],
	"north_china": [4, 6, 9, 11],
	"northeast": [4, 7, 9, 11],
	"southwest": [3, 5, 10, 12],
	"south_china": [2, 5, 11, 13],
}

# 旧线路只有气候区时，沿用该区的代表纬度。有效坐标优先，纬度保留南北符号。
const REGION_LATITUDE := {
	"central_china": 30.6, "north_china": 39.9, "northeast": 45.8,
	"southwest": 29.6, "south_china": 23.1,
}
var latitude: float
var region := BASE
var southern := false
var detail: String
var place: String

static func valid_pair(lat: Variant, lon: Variant) -> bool:
	return (lat is float or lat is int) and (lon is float or lon is int) \
		and absf(lat) <= 90.0 and absf(lon) <= 180.0

func _init(area: String = BASE, lat: Variant = null, lon: Variant = null) -> void:
	region = region_id(area)
	latitude = REGION_LATITUDE[region]
	place = NAMES[region]
	detail = "按线路地区换算季节"
	if not valid_pair(lat, lon):
		return
	# 仅作物候近似，不反查地名。相同纬度的海拔、海陆与洋流差异未建模。
	var distance := absf(lat)
	latitude = float(lat)
	southern = lat < 0.0
	if lat >= 24.0 and lat < 34.0 and lon >= 98.0 and lon < 110.0:
		region = "southwest"
	elif distance < 26.0:
		region = "south_china"
	elif distance < 35.0:
		region = BASE
	elif distance < 43.0:
		region = "north_china"
	else:
		region = "northeast"
	detail = "按线路坐标估算季节 · " + ("南半球" if southern else "北半球")
	# 物候可以借用同纬度的模板，地名却不能：海外线路不标成中国地区。
	place = ("南纬" if southern else "北纬") + ("%.2f°" % distance)
	if lat == 0.0:
		place = "赤道"
	# 游戏内区域的参考范围，不把经纬度当作精确行政区划。
	if region == "north_china" and lat > 0 and lon >= 110 and lon <= 120:
		place = NAMES[region]
	elif region == BASE and lat > 0 and lon >= 110 and lon <= 116.5:
		place = NAMES[region]
	elif region == "south_china" and lat >= 18 and lon >= 105 and lon <= 117:
		place = NAMES[region]

func local_month(month: int) -> int:
	return (month + 5) % 12 + 1 if southern else month

static func region_id(id: String) -> String:
	return id if STARTS.has(id) else BASE

func season_at(month: int) -> int:
	month = local_month(month)
	var starts: Array = STARTS[region]
	for i in range(3, -1, -1):
		if month >= int(starts[i]):
			return i
	return 3

## 旧任务、四季演示与快捷键使用当地季节的代表月，反查必须仍是同一个季节。
func month_for(season: int) -> int:
	var starts: Array = STARTS[region]
	var i := clampi(season, 0, 3)
	if i == 3:
		return local_month(1)
	return local_month(floori((int(starts[i]) + int(starts[i + 1])) * 0.5))
