extends JHPlugin
## 示例内容插件：注册红砖小屋建筑。

const Factory = preload("res://src/core/prop_mesh_factory.gd")

func on_enable() -> void:
	api.register_prop("brick_hut", {
		"builder": func() -> Mesh: return Factory.brick_hut_mesh(),
		"weight": 1.0,
		"category": "building",
		"scale": Vector2(0.85, 1.15),
		"shadow": true,
	})
