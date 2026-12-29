extends JHPlugin

const Kit = preload("res://plugins/old_station/kit.gd")
const Regional = preload("res://plugins/old_station/regional.gd")
const EXTRA = {"flat":"苏雄平顶站房与宣传栏", "radio":"黄墙红顶通信站房", "mountain":"山间凸窗小站",
	"heritage":"碧色寨站房与双水塔", "gallery":"双山花外廊站楼", "crossing":"公铁平交道口（封闭）"}
const ITEMS = {"hall":"红砖站房与混凝土雨棚", "hut":"道班值守小屋", "board":"长河碥站牌", "deck":"低站台 6米", "fence":"水泥透空围栏", "yard":"长河碥老站整组"}

func on_enable() -> void:
	for key in ITEMS.keys() + EXTRA.keys():
		api.register_prop("old_station_" + key, {"builder": _build.bind(key), "display_name": ITEMS.get(key, EXTRA.get(key)),
			"category":"老站设施", "capabilities":["fence","endpoints"] if key=="fence" else ([] if key=="hut" else ["rail_snap"]), "weight":0.0, "scale":Vector2.ONE, "shadow":true})

func _build(key: String) -> Mesh:
	if EXTRA.has(key): return Regional.new().build(key)
	return Kit.new().build(key)
