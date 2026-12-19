extends Node
const Cache := preload("res://src/core/surface_bake.gd")
var shared := {}
var finishes := {}

func _ready() -> void:
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		get_tree().node_added.connect(_added)

func _added(node: Node) -> void:
	if node is MeshInstance3D or node is MultiMeshInstance3D:
		_attach.call_deferred(weakref(node))

func _attach(ref: WeakRef) -> void:
	var obj := ref.get_ref() as GeometryInstance3D
	if not is_instance_valid(obj) or not obj.is_inside_tree() or obj.has_meta("edge_applied") or obj.name == "BakedEdgeStrips":
		return
	if _vegetation(obj):
		return
	var source: Mesh = obj.mesh if obj is MeshInstance3D else obj.multimesh.mesh
	var id := source.get_instance_id()
	if not shared.has(id):
		shared[id] = Cache.strips(source)
	var strips: ArrayMesh = shared[id]
	if strips == null:
		return
	if not finishes.has("default"):
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://src/core/edge_finish.gdshader")
		# 共面叠加：排在不透明物体之后画，再靠顶点级深度偏置压住本体。
		mat.render_priority = 127
		finishes["default"] = mat
	var layer: GeometryInstance3D
	if obj is MeshInstance3D:
		var single := MeshInstance3D.new()
		single.mesh = strips
		layer = single
	else:
		var copies := MultiMeshInstance3D.new()
		copies.multimesh = obj.multimesh.duplicate()
		copies.multimesh.mesh = strips
		layer = copies
	layer.name = "BakedEdgeStrips"
	layer.material_override = finishes["default"]
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.layers = obj.layers
	layer.visibility_range_end = obj.visibility_range_end
	layer.visibility_range_begin = obj.visibility_range_begin
	obj.set_meta("edge_applied", true)
	obj.add_child(layer,false,Node.INTERNAL_MODE_BACK)

const PLANTS := ["pedestrian","pedestrians","human","humans","person","people","passenger","passengers","animal","animals","wildlife","birds","bird","dog","cat","horse","sheep","cow","chicken","deer","crowd","driver","npc","行人","动物","乘客","鸟","tree","trees","trunk","bark","branches","leaves","leaf","foliage","grass","grasses","vegetation","plant","plants","shrub","shrubs","bush","bushes","hedge","hedges","crop","crops","wheat","maize","corn","paddy","rice","reeds","reed","flowers","flower","sapling","bamboo","canopy","weed","weeds","orchard","conifer","pine","poplar","willow","fern","vines","wildflowers","hay","苗","树","草","灌木","绿植","植被","作物","麦田","稻田"]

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
		var script := node.get_script() as Script
		if script and (script.resource_path.contains("/pedestrians/") or script.resource_path.contains("/wildlife/")):
			return true
		if node.is_in_group("animal") or node.is_in_group("human") or node.is_in_group("vegetation") or node.get_meta("vegetation", false) or _plant_label(node.name) or _plant_label(node.scene_file_path):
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
