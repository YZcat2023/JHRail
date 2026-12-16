extends JHPlugin

const Kit = preload("res://plugins/old_station/kit.gd")
const ITEMS = {"hall":"红砖站房与混凝土雨棚", "hut":"道班值守小屋", "board":"长河碥站牌", "deck":"低站台 6米", "fence":"水泥透空围栏", "yard":"长河碥老站整组"}

func on_enable() -> void:
	for key in ITEMS:
		api.register_prop("old_station_" + key, {"builder": _build.bind(key), "display_name": ITEMS[key],
			"category":"老站设施", "weight":0.0, "scale":Vector2.ONE, "shadow":true})

func _build(key: String) -> Mesh:
	return Kit.new().build(key)
