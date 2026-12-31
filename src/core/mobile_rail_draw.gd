extends Node
## Mobile-only draw representation. Everything comes from existing baked transforms.
const Levels = preload("res://src/core/mobile_lod.gd")
const OFF := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
const ONLY := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
var _snow: Array[MultiMeshInstance3D] = []
var _snow_mat: ShaderMaterial
var _covered := false
var _elapsed := 0.0
var _panel := QuadMesh.new()
var _wire := ShaderMaterial.new()
var _coil := ShaderMaterial.new()

func mount(rail: Node3D, terrain: Terrain) -> void:
	_panel.size = Vector2.ONE
	_wire.shader = Shader.new()
	_wire.shader.code = """
shader_type spatial;
render_mode cull_disabled;
varying vec2 dimensions;
void vertex() {
	dimensions = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
}
void fragment() {
	vec2 pitch = vec2(0.077,0.17);
	vec2 count = max(vec2(1.0),round(dimensions/pitch));
	vec2 p = UV*count;
	vec2 dist = abs(fract(p+0.5)-0.5)*dimensions/count;
	if (min(dist.x,dist.y)>0.0035) discard;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	ALBEDO = vec3(0.015,0.056,0.046);
	ROUGHNESS = 0.55;
}
"""
	_coil.shader = Shader.new()
	_coil.shader.code = """
shader_type spatial;
render_mode cull_disabled;
void fragment() {
	float wave = sin(UV.x*31.4159265);
	if (abs(UV.y-0.5+0.49*wave)>0.016) discard;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	ALBEDO = vec3(0.185,0.19,0.185);
	ROUGHNESS = 0.5;
}
"""
	for n in rail.find_children("*", "MultiMeshInstance3D", true, false):
		var node := n as MultiMeshInstance3D
		var key := String(node.name).rstrip("0123456789_")
		if node.get_parent().name == &"LineFence":
			if key.begins_with("Snow"):
				_snow.append(node)
				_snow_mat = node.material_override
				node.hide()
			elif key == "Wire":
				_wire_panels(node)
			elif key == "Zinc":
				_coils(node)
			elif key == "Frame":
				node.cast_shadow = OFF
		elif key == "Fasteners":
			node.visibility_range_end = 48.0
		elif key in ["ContactWire","MessengerWire"] or node.get_parent().name == &"CatenaryMasts":
			if key not in ["Masts","Cantilevers","Braces"]:
				node.cast_shadow = OFF
			if key in ["Clips","Bands","Insulators","Droppers"]:
				node.visibility_range_end = 125.0
			_partition(node, 120.0)
	var levels := Levels.new()
	levels.batches(rail,_snow,_wire,_coil)
	levels.sweeps(rail)
	_sync_snow()
	if terrain.tiles != null: return
	_terrain_occluder(terrain)
	var ground := terrain.mesh_instance
	_tile_ground(ground)
	ground.mesh.changed.connect(_tile_ground.bind(ground), CONNECT_DEFERRED)

func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= 0.25:
		_elapsed = 0.0
		_sync_snow()

func _sync_snow() -> void:
	if _snow_mat == null:
		return
	var cover = _snow_mat.get_shader_parameter("snow_cover")
	var present := cover != null and float(cover) >= 0.035
	if present != _covered:
		_covered = present
		for n in _snow:
			if is_instance_valid(n):
				n.visible = present

# A panel consists of alternating vertical and bent wires followed by crossbars.
# Measure this from the batch rather than assuming a fixed panel count or slope.
func _wire_panels(node: MultiMeshInstance3D) -> void:
	var mm := node.multimesh
	var faces: Array[Transform3D] = []
	var i := 0
	while i < mm.instance_count:
		var start := i
		while i < mm.instance_count and mm.get_instance_transform(i).basis.x.length() < 0.02:
			i += 1
		if i == mm.instance_count or i-start < 4 or (i-start)%2 != 0:
			push_error("Unexpected fence wire pattern: " + str(node.name))
			return
		var upright := mm.get_instance_transform(start)
		var tip := mm.get_instance_transform(start+1)
		var width := mm.get_instance_transform(i).basis.x
		var offset := width * (0.5 - 1.0 / (1.0 + (i-start)/2.0))
		for part in [upright,tip]:
			var up: Vector3 = part.basis.y
			faces.append(Transform3D(Basis(width, up, width.cross(up).normalized()), part.origin + offset))
		while i < mm.instance_count and mm.get_instance_transform(i).basis.x.length() >= 0.02:
			i += 1
	_replace_panels(node, faces, _wire)

func _coils(node: MultiMeshInstance3D) -> void:
	# Per fence.gd: one post, one straight support, then 100 helix links.
	var mm := node.multimesh
	if mm.instance_count % 102 != 0:
		push_error("Unexpected coil batch")
		return
	var faces: Array[Transform3D] = []
	var supports: Array = []
	for i in range(0,mm.instance_count,102):
		var wire := mm.get_instance_transform(i+1)
		faces.append(Transform3D(Basis(wire.basis.x, Vector3.UP*0.398, wire.basis.z.normalized()),wire.origin))
		supports.append(i)
		supports.append(i+1)
	var coil := node.duplicate() as MultiMeshInstance3D
	node.get_parent().add_child(coil)
	_replace_panels(coil, faces, _coil)
	node.multimesh = _subset(mm,supports)
	node.visibility_range_end = 55.0

func _replace_panels(node: MultiMeshInstance3D, faces: Array[Transform3D], mat: Material) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _panel
	mm.instance_count = faces.size()
	for i in faces.size():
		mm.set_instance_transform(i,faces[i])
	node.multimesh = mm
	node.material_override = mat
	node.cast_shadow = OFF
	node.visibility_range_end = 55.0
	_partition(node,20.0)

static func _subset(src: MultiMesh, ids: Array) -> MultiMesh:
	var out := MultiMesh.new()
	out.transform_format = MultiMesh.TRANSFORM_3D
	out.mesh = src.mesh
	out.use_colors = src.use_colors
	out.use_custom_data = src.use_custom_data
	out.instance_count = ids.size()
	for j in ids.size():
		var i: int = ids[j]
		out.set_instance_transform(j,src.get_instance_transform(i))
		if src.use_custom_data:
			out.set_instance_custom_data(j,src.get_instance_custom_data(i))
		if src.use_colors:
			out.set_instance_color(j,src.get_instance_color(i))
	return out

static func _cells(mm: MultiMesh, size: float) -> Dictionary:
	var cells := {}
	for i in mm.instance_count:
		var p := mm.get_instance_transform(i).origin
		cells.get_or_add(Vector2i(floori(p.x/size),floori(p.z/size)),[]).append(i)
	return cells

static func _partition(node: MultiMeshInstance3D, size: float) -> void:
	var src := node.multimesh
	var cells := _cells(src,size)
	if cells.size() < 2:
		return
	var first := true
	for ids in cells.values():
		var part := node if first else node.duplicate() as MultiMeshInstance3D
		part.multimesh = _subset(src,ids)
		if not first:
			node.get_parent().add_child(part,true)
		first = false

# Use only tiles whose entire 4x4 group of terrain cells has both baked faces.
# Every proxy sits below the lowest vertex. Never span removed tunnel cells.
static func _terrain_occluder(ground: Terrain) -> void:
	var vertices: PackedVector3Array = ground._verts
	var indices: PackedInt32Array = ground._arrays[Mesh.ARRAY_INDEX]
	var cols := TerrainField.COLS
	var tiles := (cols-1)/4
	var counts := PackedInt32Array()
	counts.resize(tiles*tiles)
	for i in range(0,indices.size(),3):
		var k := mini(indices[i],mini(indices[i+1],indices[i+2]))
		var x := k%cols
		var z := k/cols
		if x < tiles*4 and z < tiles*4:
			counts[(z/4)*tiles+x/4] += 1
	var verts := PackedVector3Array()
	var faces := PackedInt32Array()
	for j in counts.size():
		if counts[j] != 32:
			continue
		var at := (j/tiles)*4*cols + (j%tiles)*4
		var low := INF
		for dz in 5:
			for dx in 5:
				low = minf(low,vertices[at+dz*cols+dx].y)
		var start := verts.size()
		for offset in [0,4,4*cols,4*cols+4]:
			var v := vertices[at+offset]
			v.y = low-0.25
			verts.append(v)
		for n in [0,1,2,1,3,2]:
			faces.append(start+n)
	var occ := ArrayOccluder3D.new()
	occ.set_arrays(verts,faces)
	var proxy := OccluderInstance3D.new()
	proxy.name = "MobileTerrainOccluder"
	proxy.occluder = occ
	ground.mesh_instance.add_child(proxy)
	ground.set_meta("mobile_proxy",proxy)
	print("[mobile] terrain occluder faces=", faces.size()/3)

# Keep the original batches as the edit/masking source. Only their regional
# children draw, with the same bounds for both LODs at the hand-off.
static func trees(root: Node3D, distance: float) -> void:
	var group := root.get_node_or_null("MobileTreeCells")
	if group != null:
		group.free()
	group = Node3D.new()
	group.name = "MobileTreeCells"
	root.add_child(group)
	for n in root.get_children():
		var near := n as MultiMeshInstance3D
		if near == null or not (String(n.name).begins_with("MM_flora_") or String(n.name).begins_with("MM_cosmo_")):
			continue
		var far := root.get_node_or_null(NodePath(String(n.name)+"_LOD1")) as MultiMeshInstance3D
		if far == null or near.multimesh.instance_count != far.multimesh.instance_count:
			continue
		near.hide()
		far.hide()
		for ids in _cells(near.multimesh,30.0).values():
			var a := near.duplicate() as MultiMeshInstance3D
			var b := far.duplicate() as MultiMeshInstance3D
			a.multimesh = _subset(near.multimesh,ids)
			b.multimesh = _subset(far.multimesh,ids)
			var c := far.duplicate() as MultiMeshInstance3D
			c.multimesh = _subset(far.multimesh,ids)
			c.multimesh.mesh = Levels.tree_far(far.multimesh.mesh)
			var bounds := a.multimesh.get_aabb().merge(b.multimesh.get_aabb()).merge(c.multimesh.get_aabb())
			var level := 0
			for item: MultiMeshInstance3D in [a,b,c]:
				item.set_meta("rail_kind",String(near.name))
				item.set_meta("rail_level",level)
				level += 1
				item.custom_aabb = bounds
				item.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
				item.visibility_range_begin_margin = 0.0
				item.visibility_range_end_margin = 0.0
				item.cast_shadow = OFF
				item.show()
				group.add_child(item,true)
			if near.cast_shadow != OFF:
				var caster := b.duplicate() as MultiMeshInstance3D
				caster.cast_shadow = ONLY
				group.add_child(caster,true)
	tree_ranges(group,distance)

static func tree_ranges(group: Node, distance: float) -> void:
	var split := clampf(distance*0.34,75.0,150.0)
	for n in group.get_children():
		var item := n as MultiMeshInstance3D
		if item.cast_shadow == ONLY:
			item.visibility_range_begin = 0.0
			item.visibility_range_end = minf(distance,150.0)
		else:
			Levels.ranges(item,item.custom_aabb,item.get_meta("rail_level"),Vector2(split,split*2.0),distance*(620.0/470.0))

# Keep the source for paint/season edits and the occluder. Only tile meshes draw.
# Partition actual indices, not a reconstructed grid: tunnel openings stay open.
static func _tile_ground(source: MeshInstance3D) -> void:
	if not is_instance_valid(source) or not source.is_inside_tree() or source.is_queued_for_deletion():
		return
	if source.has_meta("tile_frame") and source.get_meta("tile_frame") == Engine.get_process_frames():
		return
	source.set_meta("tile_frame",Engine.get_process_frames())
	var group := source.get_node_or_null("GroundCells")
	if group != null:
		group.free()
	group = Node3D.new()
	group.name = "GroundCells"
	source.add_child(group)
	if not source.has_meta("original_layers"):
		source.set_meta("original_layers",source.layers)
		source.set_meta("original_shadow",source.cast_shadow)
	source.layers = 0
	source.cast_shadow = OFF
	const SIDE := 25
	const WIDTH := TerrainField.COLS
	for surface in source.mesh.get_surface_count():
		var arrays := source.mesh.surface_get_arrays(surface)
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var buckets := {}
		for i in range(0,indices.size(),3):
			var k := mini(indices[i],mini(indices[i+1],indices[i+2]))
			# The second triangle starts at the upper RIGHT vertex.
			var left := mini(indices[i]%WIDTH,mini(indices[i+1]%WIDTH,indices[i+2]%WIDTH))
			var start := ((k / WIDTH) / SIDE) * SIDE * WIDTH + (left / SIDE) * SIDE
			var bucket: Array = buckets.get_or_add(start,[])
			for j in 3:
				var offset := indices[i+j]-start
				bucket.append((offset / WIDTH)*(SIDE+1) + offset % WIDTH)
		for start: int in buckets:
			var part := []
			part.resize(Mesh.ARRAY_MAX)
			for slot in Mesh.ARRAY_INDEX:
				if arrays[slot] == null: continue
				var stride := 4 if slot == Mesh.ARRAY_TANGENT else 1
				var values = arrays[slot].slice(0,0)
				for row in SIDE+1:
					var first := (start+row*WIDTH)*stride
					values.append_array(arrays[slot].slice(first,first+(SIDE+1)*stride))
				part[slot] = values
			part[Mesh.ARRAY_INDEX] = PackedInt32Array(buckets[start])
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,part)
			mesh.surface_set_material(0,source.get_active_material(surface))
			var tile := MeshInstance3D.new()
			tile.mesh = mesh
			tile.layers = source.get_meta("original_layers")
			tile.cast_shadow = source.get_meta("original_shadow")
			group.add_child(tile)
