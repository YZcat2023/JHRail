extends Node
## Only explicitly classified geometry gets an overlay. Never take over a weather overlay.
var finishes := {}

func _ready() -> void:
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		get_tree().node_added.connect(_added)

func _added(node: Node) -> void:
	if node is MeshInstance3D or node is MultiMeshInstance3D:
		_attach.call_deferred(weakref(node))

func _attach(ref: WeakRef) -> void:
	var obj := ref.get_ref() as GeometryInstance3D
	if not is_instance_valid(obj) or not obj.is_inside_tree() or obj.material_overlay != null:
		return
	if _vegetation(obj):
		return
	if not finishes.has("default"):
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://src/core/edge_finish.gdshader")
		mat.render_priority = -127
		finishes["default"] = mat
	obj.material_overlay = finishes["default"]

const PLANTS := ["tree","trees","trunk","bark","branches","leaves","leaf","foliage","grass","grasses","vegetation","plant","plants","shrub","shrubs","bush","bushes","hedge","hedges","crop","crops","wheat","maize","corn","paddy","rice","reeds","reed","flowers","flower","sapling","bamboo","canopy","weed","weeds","orchard","conifer","pine","poplar","willow","fern","vines","wildflowers","hay","苗","树","草","灌木","绿植","植被","作物","麦田","稻田"]

func _plant_label(label: String) -> bool:
	if label.is_empty():
		return false
	var normalized := label.to_snake_case()
	for sep in ["/",".","-"," ","@"]:
		normalized = normalized.replace(sep, "_")
	for word in normalized.split("_", false):
		var stem: String = word.rstrip("0123456789")
		if stem in PLANTS:
			return true
	for token in ["树木","树叶","树干","草丛","草地","绿植","植被","灌木","作物"]:
		if label.contains(token):
			return true
	return false

func _vegetation(obj: GeometryInstance3D) -> bool:
	var node: Node = obj
	while node != null and node != get_tree().root:
		if node.is_in_group("vegetation") or node.get_meta("vegetation", false) or _plant_label(node.name) or _plant_label(node.scene_file_path):
			return true
		node = node.get_parent()
	var source: Mesh
	if obj is MeshInstance3D:
		source = obj.mesh
	elif obj is MultiMeshInstance3D and obj.multimesh != null:
		source = obj.multimesh.mesh
	if source == null:
		return true
	if (_plant_label(source.resource_name) or _plant_label(source.resource_path)):
		return true
	for i in source.get_surface_count():
		var mat := obj.material_override
		if mat == null:
			mat = obj.get_active_material(i) if obj is MeshInstance3D else source.surface_get_material(i)
		if mat == null:
			continue
		if _plant_label(mat.resource_name) or _plant_label(mat.resource_path):
			return true
		if mat is ShaderMaterial and mat.shader != null and _plant_label(mat.shader.resource_path):
			return true
		if mat is BaseMaterial3D and mat.albedo_texture != null and _plant_label(mat.albedo_texture.resource_path):
			return true
	return false
