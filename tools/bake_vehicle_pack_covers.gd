extends SceneTree
## 车辆包封面与单车缩略图烘焙：
## - 每个 plugins/vehicles/<包>/ 渲染一张包封面 <包>/jhr_preview.png（包里第一辆有模型的车型）
## - 包里每辆车型再各渲一张 jhr_item_<id>.png，供插件管理的层叠卡片用
## 用法：godot_console.exe --resolution 640x360 --path <项目根> --script tools/bake_vehicle_pack_covers.gd

const COVER_NAME := "jhr_preview.png"
const ITEM_PREFIX := "jhr_item_"

const COVER_SIZE := Vector2i(336, 296)
const ITEM_SIZE := Vector2i(256, 160)


func _init() -> void:
	var packs := {}
	for spec in VehicleRegistry.catalog():
		# 只写项目内置的缩略图，不加载用户安装的车辆场景。
		if not spec.manifest_path.begins_with("res://plugins/vehicles/"):
			continue
		var folder := spec.manifest_path.get_base_dir()
		if not packs.has(folder):
			packs[folder] = []
		(packs[folder] as Array).append(spec)
	var covers := 0
	var items := 0
	for folder in packs:
		var specs: Array = packs[folder]
		var first_done := false
		for spec in specs:
			var path := String(spec.model_path)
			if not path.begins_with("res://") or not ResourceLoader.exists(path) or not String(spec.id).is_valid_filename():
				continue
			var item_target := String(folder).path_join(ITEM_PREFIX + String(spec.id) + ".png")
			if await _render(path, ITEM_SIZE, item_target):
				items += 1
			if not first_done:
				if await _render(path, COVER_SIZE, String(folder).path_join(COVER_NAME)):
					covers += 1
					first_done = true
	var expected := 0
	for specs in packs.values():
		expected += specs.size()
	print("covers=", covers, " items=", items, " packs=", packs.size())
	quit(0 if covers == packs.size() and items == expected else 1)


func _render(scene_path: String, size: Vector2i, target: String) -> bool:
	var packed := load(scene_path) as PackedScene
	if packed == null:
		print("skip ", scene_path, "：载入失败")
		return false
	var img := await preload("res://src/ui/vehicle_thumbnail.gd").render(root, packed.instantiate(), size)
	return img != null and not img.is_empty() and img.save_png(target) == OK
