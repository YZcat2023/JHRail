extends JHPlugin
## 目录提供单株预览；运行时由草地层按月分批渲染，不挤占树种和近轨杂物的抽选名额。
var plant: GDScript

func on_enable() -> void:
	var id := String(manifest.preview_prop)
	var spec: Dictionary = manifest.herb
	if api.register_prop(id, {
		"category": "herb", "flora_form": "herb", "species_id": id,
		"display_name": spec.name, "latin": spec.latin, "aliases": manifest.tags,
		"builder": _preview_mesh, "weight": 1.0, "shadow": false,
	}):
		if api.grass != null:
			api.grass.register_herb(id, plant, spec)

func on_disable() -> void:
	if api.grass != null:
		api.grass.unregister_herb(String(manifest.preview_prop))

func _preview_mesh() -> Mesh:
	return plant.new().build(plant.Stage.BLOOM, 0, false, plant.material())
