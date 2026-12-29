extends RefCounted
## Private draw meshes for the baked mobile route. Do not mutate shared resources.
const Snow = preload("res://src/weather/fence_snow.gd")
const OFF := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
const ONLY := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
var cache := {}

static func ranges(n: GeometryInstance3D, bounds: AABB, level: int, split: Vector2, limit: float) -> void:
	n.set_meta("rail_level",level)
	n.custom_aabb = bounds
	n.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	n.visibility_range_begin_margin = 0
	n.visibility_range_end_margin = 0
	n.visibility_range_begin = [0.0,split.x,split.y][level]
	n.visibility_range_end = [split.x,split.y,limit][level]

static func _box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var box := BoxMesh.new()
	box.size = size
	st.append_from(box,0,Transform3D(Basis.IDENTITY,center))

static func _built(key: String, level: int, original: Mesh) -> Mesh:
	if key in ["SnowRail","SnowPost"]:
		return Snow.shelf(4 if level == 1 else 2)
	if key in ["SnowCoil","SnowWire"]:
		return Snow.wire(key == "SnowCoil",level)
	if original is CylinderMesh:
		var tube := CylinderMesh.new()
		tube.height = original.height
		tube.top_radius = original.top_radius
		tube.bottom_radius = original.bottom_radius
		tube.rings = 0
		tube.radial_segments = 5 if level == 1 else 3
		tube.cap_top = false
		tube.cap_bottom = false
		return tube
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bb := original.get_aabb()
	match key:
		"Masts":
			if level == 1:
				for side in [-1,1]:
					_box(st,Vector3(side*0.19,2.13,0),Vector3(0.095,5.61,0.26))
				for j in 12:
					_box(st,Vector3(0,-0.675+0.51*j,0),Vector3(0.37,0.15,0.26))
				_box(st,Vector3(0,-0.9175,0),Vector3(0.53,0.485,0.26))
				_box(st,Vector3(0,6.6475,0),Vector3(0.37,3.425,0.26))
			else:
				_box(st,bb.get_center(),Vector3(0.39,bb.size.y,0.26))
		"Sleepers":
			if level == 1:
				_box(st,Vector3(0,-0.31,0),Vector3(2.6,0.16,0.28))
				for side in [-1,1]:
					_box(st,Vector3(side*0.73,-0.2085,0),Vector3(0.51,0.043,0.25))
			else:
				_box(st,bb.get_center(),bb.size)
		"Fasteners":
			for side in [-1,1]:
				var x: float = side*TrackPath.GAUGE*0.5
				_box(st,Vector3(x,-0.17,0),Vector3(0.33,0.034,0.19))
				if level == 1:
					for k in [-1,1]:
						_box(st,Vector3(x+k*0.12,-0.136,0),Vector3(0.064,0.04,0.108))
		_:
			# Box components: drop the bottom, then one end cap; keep both broad faces.
			var box := BoxMesh.new()
			var arrays := box.get_mesh_arrays()
			var ind := PackedInt32Array()
			for i in range(0,36,3):
				var normal: Vector3 = arrays[Mesh.ARRAY_NORMAL][arrays[Mesh.ARRAY_INDEX][i]]
				if normal.y > -0.5 and (level == 1 or normal.x < 0.5):
					ind.append_array(arrays[Mesh.ARRAY_INDEX].slice(i,i+3))
			arrays[Mesh.ARRAY_INDEX] = ind
			var result := ArrayMesh.new()
			result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			return result
	var mesh := st.commit()
	mesh.surface_set_material(0,original.surface_get_material(0))
	return mesh

func batches(rail: Node3D, snow: Array[MultiMeshInstance3D], wire: Material, coil: Material) -> void:
	for obj in rail.find_children("*","MultiMeshInstance3D",true,false):
		var node := obj as MultiMeshInstance3D
		if node.cast_shadow == ONLY:
			continue
		var key := String(node.name).rstrip("0123456789_")
		var panel := node.material_override == wire or node.material_override == coil
		var split := Vector2(85,205)
		if node.get_parent().name == &"LineFence":
			split = Vector2(24,43) if node.visibility_range_end == 55 else Vector2(52,98)
			if panel:
				key = "MeshPanel" if node.material_override == wire else "CoilPanel"
		elif key == "Fasteners":
			split = Vector2(22,36)
		elif key == "Sleepers":
			split = Vector2(55,135)
		elif node.get_parent().name == &"CatenaryMasts" or key in ["ContactWire","MessengerWire"]:
			split = Vector2(65,100) if node.visibility_range_end == 125 else Vector2(80,185)
		else:
			continue
		var limit := node.visibility_range_end
		var bounds := node.multimesh.get_aabb()
		var base := node.multimesh.mesh
		var parts := [node,node.duplicate(),node.duplicate()]
		for level in 3:
			var part: MultiMeshInstance3D = parts[level]
			part.set_meta("rail_kind",key)
			ranges(part,bounds,level,split,limit)
			if level == 0:
				continue
			var slot := key+str(level)
			if panel:
				if not cache.has(slot):
					var mat := ShaderMaterial.new()
					mat.shader = Shader.new()
					var code: String = (node.material_override as ShaderMaterial).shader.code
					if key == "MeshPanel":
						code = code.replace("0.077,0.17","0.154,0.34" if level == 1 else "0.308,0.68")
						code = code.replace("0.0035","0.007" if level == 1 else "0.014")
					else:
						code = code.replace("31.4159265","18.849556" if level == 1 else "6.283185")
					mat.shader.code = code
					cache[slot] = mat
				part.material_override = cache[slot]
			else:
				if not cache.has(slot):
					cache[slot] = _built(key,level,base)
				part.multimesh = node.multimesh.duplicate()
				part.multimesh.mesh = cache[slot]
			if key.begins_with("Snow"):
				snow.append(part)
			node.get_parent().add_child(part,true)

# Adjacent sections share exact baked end rings, even at different LODs.
# Rail head and web share the same longitudinal samples and bounds.
static func sweeps(rail: Node3D) -> void:
	var rails := ["RailTop_L","RailBody_L","RailTop_R","RailBody_R"]
	# The two simplified shadow sweeps have three quads per segment.
	# Give them the same longitudinal cut points as the colour meshes.
	for id in ["Shadow_RailBody_L","Shadow_RailBody_R"]:
		if rail.has_node(id):
			rails.append(id)
	for names in [rails,["Ballast"]]:
		var bed: bool = names.size() == 1
		var source := {}
		for id in names:
			var original := rail.get_node(id) as MeshInstance3D
			source[id] = original.mesh.surface_get_arrays(0)
		var total: int = source[names[0]][Mesh.ARRAY_VERTEX].size()/12-1 if bed else source[names[0]][Mesh.ARRAY_VERTEX].size()/4
		var sections := ceili(total / (60.0 if bed else 40.0))
		for j in sections:
			var first := j*total/sections
			var last := (j+1)*total/sections
			var bounds := AABB()
			var parts := []
			for id in names:
				var original := rail.get_node(id) as MeshInstance3D
				var stride := 12 if bed or id.begins_with("Shadow_") else (4 if id.begins_with("RailTop") else 36)
				var arrays: Array = source[id]
				var local := []
				local.resize(Mesh.ARRAY_MAX)
				var end := (last+int(bed))*stride
				for ch in [Mesh.ARRAY_VERTEX,Mesh.ARRAY_NORMAL,Mesh.ARRAY_TANGENT,Mesh.ARRAY_TEX_UV,Mesh.ARRAY_COLOR]:
					if arrays[ch] != null:
						var scale := 4 if ch == Mesh.ARRAY_TANGENT else 1
						local[ch] = arrays[ch].slice(first*stride*scale,end*scale)
				for level in 3:
					var idx := PackedInt32Array()
					var step := 1 << level
					for k in range(0,last-first,step):
						var next := mini(k+step,last-first)
						for face in (11 if bed else stride/4):
							var a := k*stride+face*(1 if bed else 4)
							var b := next*stride+face if bed else (next-1)*stride+face*4+2
							idx.append_array(PackedInt32Array([a,b,a+1,a+1,b,b+1]))
					local[Mesh.ARRAY_INDEX] = idx
					var mesh := ArrayMesh.new()
					mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,local)
					var part := MeshInstance3D.new()
					part.name = "%s_%d_L%d" % [id,j,level]
					part.mesh = mesh
					part.material_override = original.material_override
					part.cast_shadow = original.cast_shadow
					part.set_meta("rail_kind",id)
					bounds = mesh.get_aabb() if parts.is_empty() else bounds.merge(mesh.get_aabb())
					parts.append(part)
			for i in parts.size():
				ranges(parts[i],bounds,i%3,Vector2(73,170),0)
				rail.add_child(parts[i])
		for id in names:
			rail.get_node(id).hide()

# Preserve trunks and full leaf cards; a reduced set of larger cards preserves
# crown coverage and the very same wind, season and snow material instances.
static func tree_far(m: Mesh) -> ArrayMesh:
	if m.has_meta(&"jh_lod2"):
		return m.get_meta(&"jh_lod2")
	var out := ArrayMesh.new()
	for i in m.get_surface_count():
		var a := m.surface_get_arrays(i)
		var mat := m.surface_get_material(i)
		var ids: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if mat is ShaderMaterial and mat.shader.resource_path.ends_with("/leaves.gdshader"):
			var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var chosen := PackedInt32Array()
			for first in range(0,ids.size(),18):
				var center := Vector3.ZERO
				var base := (first/6)*4
				for j in 4:
					center += verts[base+j]*0.25
				for j in 4:
					verts[base+j] = center + (verts[base+j]-center)*1.48
				chosen.append_array(ids.slice(first,first+6))
			a[Mesh.ARRAY_VERTEX] = verts
			a[Mesh.ARRAY_INDEX] = chosen
		elif mat is ShaderMaterial and mat.shader.resource_path.ends_with("/forsythia.gdshader"):
			var chosen := PackedInt32Array()
			var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
			for j in range(0,ids.size(),6):
				var kind := uv[ids[j]].x
				if (kind >= 1.5 and kind < 5.5) or j%18 == 0:
					chosen.append_array(ids.slice(j,j+6))
			a[Mesh.ARRAY_INDEX] = chosen
		elif ids.is_empty() and mat is ShaderMaterial:
			# Non-indexed seasonal flower/fruit clusters.
			var chosen := PackedInt32Array()
			for j in range(0,a[Mesh.ARRAY_VERTEX].size(),36):
				for k in range(j,mini(j+12,a[Mesh.ARRAY_VERTEX].size())):
					chosen.append(k)
			a[Mesh.ARRAY_INDEX] = chosen
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
		out.surface_set_material(i,mat)
	m.set_meta(&"jh_lod2",out)
	return out
