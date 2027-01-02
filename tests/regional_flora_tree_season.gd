extends SceneTree

const FLORA := preload("res://plugins/regional_flora/plugin.gd")
var _failed := false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var flora = FLORA.new()
	flora._load_catalog()
	var north: Dictionary = flora._regions.get("north_china", {})
	var elm: Dictionary = _find_species(north, "yushu")
	var poplar: Dictionary = _find_species(north, "maobaiyang")
	var data := _read_json("res://plugins/regional_flora/data/regions.json")
	var manifest := _read_json("res://plugins/regional_flora/plugin.json")
	_check(JHRailJhrPackage.category_code_for(String(manifest.get("category", ""))) == "03", "区域植被归入插件库03类")
	for plugin_path in ["res://plugins/regional_flora/plugin.json", "res://plugins/cosmo_trees/plugin.json", "res://plugins/horseweed/plugin.json", "res://plugins/crepidiastrum/plugin.json"]:
		var plant_manifest := _read_json(plugin_path)
		_check(String(plant_manifest.get("category", "")) == "植被与树林", "植被插件类别：" + plugin_path)
		_check(bool(plant_manifest.get("default_enabled", false)) and String(plant_manifest.get("id", "")).begins_with("03"), "未手动排除的植被插件默认启用：" + plugin_path)
	var total_species := 0
	var total_trees := 0
	var total_woody := 0
	var unique_woody := {}
	for region in data.get("regions", []):
		total_species += (region.get("species", []) as Array).size()
		for species in region.get("species", []):
			var form := String(species.get("form", ""))
			if form == "tree":
				total_trees += 1
			if form == "tree" or form == "shrub":
				total_woody += 1
				unique_woody[String(species.get("latin", species.get("name_cn", "")))] = true
		_check(int(region.get("species_count", -1)) == (region.get("species", []) as Array).size(), "区域物种计数：" + String(region.get("id", "")))
	_check(total_species == int(data.get("catalog_summary", {}).get("cards_total", -1)), "植被目录总卡数同步")
	_check(total_woody == int(data.get("catalog_summary", {}).get("woody_cards", -1)), "木本汇总卡数同步")
	_check(total_trees == int(data.get("catalog_summary", {}).get("woody_forms", {}).get("tree", -1)), "乔木汇总同步")
	_check(unique_woody.size() == int(data.get("catalog_summary", {}).get("woody_unique_species", -1)), "木本去重汇总同步")
	_check(not elm.is_empty(), "华北榆树目录")
	_check(not poplar.is_empty(), "华北毛白杨目录")
	_check(String(elm.get("archetype", "")) == "broad_elm", "榆树使用独立树形")
	_check(String(poplar.get("archetype", "")) == "broad_poplar", "毛白杨使用独立舒展树形")
	_check(String(elm.get("flower", {}).get("kind", "")) == "cluster", "榆树簇生小花")
	_check(String(elm.get("fruit", {}).get("kind", "")) == "samaras", "榆树翅果物候")
	_check(String(poplar.get("flower", {}).get("kind", "")) == "catkin", "杨树柔荑花序")
	var forsythia := _find_species(north, "lianqiao")
	_check(String(forsythia.get("latin", "")).begins_with("Forsythia suspensa"), "连翘独立收录")
	_check(String(forsythia.get("archetype", "")) == "arched_canes", "连翘使用拱垂枝模型")
	_check(int(poplar.get("leafout_month", 0)) == 4, "毛白杨4月展叶")
	_check(int(elm.get("leafout_month", 0)) == 4, "华北榆树4月展叶")
	_test_plugin_registration(manifest)
	if elm.is_empty() or poplar.is_empty():
		quit(1)
	var elm_mesh := _build_species(flora, elm)
	var poplar_mesh := _build_species(flora, poplar)
	_check(elm_mesh != null and elm_mesh.get_surface_count() >= 3, "榆树含树体/花/翅果表面")
	_check(poplar_mesh != null and poplar_mesh.get_surface_count() >= 2, "杨树含树体/柔荑花序表面")
	_check(poplar_mesh == null or maxf(poplar_mesh.get_aabb().size.x, poplar_mesh.get_aabb().size.z) > 5.0, "毛白杨树冠不再挤成狭窄枝束")
	if elm_mesh != null:
		_check(_season_value(flora, elm_mesh, "flora_cluster", 3, "bloom_visible") == 1.0, "榆树3月开花")
		_check(_season_value(flora, elm_mesh, "samaras", 3, "bloom_visible") == 0.0, "榆树3月尚无翅果")
		_check(_season_value(flora, elm_mesh, "flora_cluster", 4, "bloom_visible") == 1.0, "榆树4月花期")
		_check(_season_value(flora, elm_mesh, "samaras", 4, "bloom_visible") == 1.0, "榆树4月结果")
		_check(_season_value(flora, elm_mesh, "flora_cluster", 6, "bloom_visible") == 0.0, "榆树6月花已谢")
		_check(_season_value(flora, elm_mesh, "samaras", 6, "bloom_visible") == 0.0, "榆树6月翅果已过期")
		_check(_season_value(flora, elm_mesh, "", 3, "leaf_visible") == 0.0, "榆树花期仍未展叶")
		_check(_season_value(flora, elm_mesh, "", 4, "leaf_visible") == 1.0, "榆树4月展叶")
	if poplar_mesh != null:
		_check(_season_value(flora, poplar_mesh, "flora_catkin", 3, "bloom_visible") == 1.0, "毛白杨3月柔荑花序")
		_check(_season_value(flora, poplar_mesh, "flora_catkin", 5, "bloom_visible") == 0.0, "毛白杨5月花期结束")
	_check(elm_mesh == null or flora._tri_count(elm_mesh) < 10000, "榆树LOD0低于1万三角面")
	_check(poplar_mesh == null or flora._tri_count(poplar_mesh) < 10000, "杨树LOD0低于1万三角面")
	_test_weighted_exclusion()
	print("[test] regional flora tree season: elm=%d tris, poplar=%d tris" % [flora._tri_count(elm_mesh) if elm_mesh != null else 0, flora._tri_count(poplar_mesh) if poplar_mesh != null else 0])
	flora.on_unload()
	quit(1 if _failed else 0)

func _find_species(region: Dictionary, species_id: String) -> Dictionary:
	for entry in region.get("species", []):
		if String(entry.get("id", "")) == species_id:
			return entry
	return {}

func _read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

func _test_plugin_registration(manifest: Dictionary) -> void:
	var scenery := SceneryGenerator.new()
	var api := PluginAPI.new()
	api.scenery = scenery
	var plugin = FLORA.new()
	plugin.api = api
	plugin.plugin_id = String(manifest.get("id", ""))
	plugin.manifest = manifest
	api.current_plugin_id = plugin.plugin_id
	api.current_manifest = manifest
	api.current_instance = plugin
	plugin.on_load()
	plugin.on_enable()
	_check(plugin.set_region("north_china"), "华北植被区域启用")
	var elm_id := "flora_north_china_yushu"
	var poplar_id := "flora_north_china_maobaiyang"
	var forsythia_id := "flora_north_china_lianqiao"
	_check(scenery.catalog.has(elm_id) and scenery.catalog.has(poplar_id) and scenery.catalog.has(forsythia_id), "榆树、毛白杨与连翘注册到随机景物目录")
	if scenery.catalog.has(elm_id) and scenery.catalog.has(poplar_id) and scenery.catalog.has(forsythia_id):
		_check(String(scenery.catalog[elm_id].get("category", "")) == "tree", "榆树进入乔木抽选池")
		_check(float(scenery.catalog[elm_id].get("weight", 0.0)) > 0.0, "榆树默认权重大于0")
		_check(scenery._prop_allowed_in_region(scenery.catalog[elm_id]), "华北环线可抽到榆树")
		_check(scenery._prop_allowed_in_region(scenery.catalog[poplar_id]), "华北环线可抽到杨树")
		_check(scenery._prop_allowed_in_region(scenery.catalog[forsythia_id]), "华北环线可抽到连翘")
		var shrub_mesh: Mesh = (scenery.catalog[forsythia_id]["builder"] as Callable).call()
		_check(shrub_mesh != null and plugin._model_stats.get(forsythia_id, {}).get("tris_lod0", 999999) < 14000, "连翘近景面数预算")
		_check(int(plugin._model_stats.get(forsythia_id, {}).get("fruits", 0)) > 0, "连翘夏秋蒴果进入模型")
		plugin.set_month(3)
		var shrub_mat := shrub_mesh.surface_get_material(0) as ShaderMaterial if shrub_mesh != null else null
		_check(shrub_mat != null and is_equal_approx(float(shrub_mat.get_shader_parameter("season_month")), 3.0), "连翘按月份显示早春花期")
		plugin.set_month(5)
		_check(shrub_mat != null and is_equal_approx(float(shrub_mat.get_shader_parameter("season_month")), 5.0), "连翘花后切换展叶季相")
	api.release_owned(plugin.plugin_id)
	plugin.on_unload()
	scenery.free()

func _test_weighted_exclusion() -> void:
	var scenery := SceneryGenerator.new()
	scenery.catalog = {"elm": {"weight": 2.6}, "poplar": {"weight": 2.8}}
	scenery.prop_weights = {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 270312
	var seen := {}
	for i in 64:
		seen[scenery._weighted_pick(rng, ["elm", "poplar"])] = true
	_check(seen.has("elm") and seen.has("poplar"), "未排除时榆树和杨树都进入随机池")
	scenery.prop_weights = {"elm": 0.0}
	for i in 16:
		_check(scenery._weighted_pick(rng, ["elm", "poplar"]) == "poplar", "丰度0排除榆树")
	scenery.free()
	var grass := GrassField.new()
	var herb := TracksideHerbLayer.new()
	herb.spec = {"abundance": 1.0}
	grass.herb_layers["horseweed"] = herb
	grass.set_herb_weights({"horseweed": 0.0})
	_check(is_zero_approx(float(herb.spec["abundance"])), "草本丰度0关闭该种散布")
	grass.set_herb_weights({})
	_check(is_equal_approx(float(herb.spec["abundance"]), 1.0), "未设置草本排除时恢复默认丰度")
	grass.free()
	herb.free()

func _build_species(flora, sp: Dictionary) -> Mesh:
	var preset: CosmoTreePreset = flora._make_preset(sp)
	_check(preset != null and preset.create_foliage, String(sp.get("name_cn", "tree")) + "有叶层")
	if preset == null:
		return null
	var tree := CosmoTreeGen.new()
	tree.auto_generate = false
	tree.apply_preset(preset)
	tree.noise_seed = int(hash("season-smoke:" + String(sp.get("id", ""))) & 0x7fffffff)
	tree.generate_lod = true
	tree.generate()
	var mesh: Mesh = flora._lod_mesh(tree, 0)
	tree.free()
	if mesh == null:
		return null
	mesh = flora._attach_blossoms(mesh, sp, false)
	mesh = flora._attach_samaras(mesh, sp, false)
	flora._winter_mesh(mesh, bool(sp.get("deciduous", true)), int(sp.get("leafout_month", 1)))
	return mesh

func _season_value(flora, mesh: Mesh, surface_name: String, month: int, parameter: String) -> float:
	flora.set_month(month)
	for i in mesh.get_surface_count():
		var current_name: String = mesh.surface_get_name(i)
		if surface_name != "" and mesh.surface_get_name(i) != surface_name:
			continue
		var mat := mesh.surface_get_material(i) as ShaderMaterial
		if mat != null:
			var value: Variant = mat.get_shader_parameter(parameter)
			if value != null:
				return float(value)
	return -1.0

func _check(ok: bool, label: String) -> void:
	if not ok:
		_failed = true
		push_error("[test] failed: " + label)
