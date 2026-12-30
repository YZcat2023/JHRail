extends SceneTree
## 离线烘焙：godot_console.exe --headless --path . --script res://tools/bake_ss1_mobile.gd
## 沿用 TrainNode 的旧件过滤和车壳对中。输出在 model_root 局部空间，
## 运行时与原模型共用缩放、方向和轨道姿态，不在手机上拆读 GLB 顶点。
const OUT := "res://assets/models/ss1/"

class Batch:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	var material: StandardMaterial3D

	func append_surface(a: Array, xf: Transform3D, grid: float, color: Color, shadow: bool) -> void:
		var vertices: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var ids: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var remap := PackedInt32Array()
		remap.resize(vertices.size())
		var cells := {}
		var normal_xf := xf.basis.inverse().transposed()
		for i in vertices.size():
			var v := xf * vertices[i]
			var key := Vector3i((v / grid).round())
			var j: int = cells.get(key, -1)
			if j == -1:
				j = points.size()
				cells[key] = j
				points.append(v)
				if not shadow:
					normals.append((normal_xf * a[Mesh.ARRAY_NORMAL][i]).normalized())
					colors.append(color)
					uv.append(a[Mesh.ARRAY_TEX_UV][i] if a[Mesh.ARRAY_TEX_UV] != null else Vector2.ZERO)
			remap[i] = j
		var seen := {}
		var indexed := not ids.is_empty()
		var reverse := xf.basis.determinant() < 0.0
		for i in range(0, ids.size() if indexed else vertices.size(), 3):
			var x := remap[ids[i] if indexed else i]
			var y := remap[ids[i+1] if indexed else i+1]
			var z := remap[ids[i+2] if indexed else i+2]
			if x == y or x == z or y == z:
				continue
			var low := mini(x, mini(y,z))
			var high := maxi(x, maxi(y,z))
			var face := Vector3i(low, x + y + z - low - high, high)
			if seen.has(face):
				continue
			seen[face] = true
			indices.append(x)
			indices.append(z if reverse else y)
			indices.append(y if reverse else z)

	func emit(mesh: ArrayMesh) -> void:
		if indices.is_empty():
			return
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = points
		a[Mesh.ARRAY_INDEX] = indices
		if material != null:
			a[Mesh.ARRAY_NORMAL] = normals
			a[Mesh.ARRAY_COLOR] = colors
			if material.albedo_texture != null:
				a[Mesh.ARRAY_TEX_UV] = uv
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		if material != null:
			mesh.surface_set_material(mesh.get_surface_count()-1, material)

# 在本机 Godot 4.8 的导入网格里选已有简化层，实际只写入被引用的顶点。
# 按材质和运动根合批；不用一个静态外壳取代车轮、转向架、雨刷和灯具。
class SurfaceBatch:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	var paint: StandardMaterial3D

	func append(mi: MeshInstance3D, s: int, xf: Transform3D, far: bool) -> void:
		var mesh := mi.mesh as ArrayMesh
		var arrays := mesh.surface_get_arrays(s)
		var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normal: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var src: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var nm := String(mi.name)
		var emblem := nm.contains("老式路徽")
		var error := 0.18 if not far else 0.75
		# 章面贴着曲面车壳，通用 LOD 会把红釉压进车皮。保住搪瓷、滚边的
		# 曲率；浮雕单独处理，不让弧拱和钢轨断面的硬边法线串到正面。
		if emblem:
			error = 0.006 if nm.contains("搪瓷") else 0.06
		elif nm.begins_with("SS1 | 连续外蒙皮"):
			error = 0.04 if not far else 0.40
		elif nm.contains("百叶") or nm.contains("斜叶"):
			error = 0.22 if not far else 0.65
		elif nm.begins_with("light_") or nm.contains("窗") or nm.contains("灯"):
			error = 0.085 if not far else 0.32
		var raw: Dictionary = mesh.get("_surfaces")[s]
		var levels: Array = raw.get("lods", [])
		for k in range(0, levels.size(), 2):
			if float(levels[k]) > error:
				break
			var data: PackedByteArray = levels[k + 1]
			var stride := 2 if pos.size() < 65536 else 4
			if data.size() < 12 * stride:
				break
			src = PackedInt32Array()
			src.resize(data.size() / stride)
			for i in src.size():
				src[i] = data.decode_u16(i * 2) if stride == 2 else data.decode_u32(i * 4)
		var remap := {}
		var normal_xf := xf.basis.inverse().transposed()
		var relief := emblem and (nm.contains("钢轨断面") or nm.contains("弧拱"))
		var face := PackedInt32Array([0,0,0])
		for i in src.size():
			var id := src[i]
			var key: Variant = id
			if relief:
				var cell := Vector3i((pos[id] / 0.018).round())
				key = Vector4i(cell.x, cell.y, cell.z, roundi(normal[id].x))
			if not remap.has(key):
				remap[key] = vertices.size()
				vertices.append(xf * pos[id])
				var n := normal[id]
				if relief and absf(n.x) > 0.5:
					n = Vector3(signf(n.x), 0.0, 0.0)
				normals.append((normal_xf * n).normalized())
				if paint.albedo_texture != null:
					uv.append(arrays[Mesh.ARRAY_TEX_UV][id])
			face[i % 3] = remap[key]
			if i % 3 == 2 and face[0] != face[1] and face[1] != face[2] and face[2] != face[0]:
				indices.append_array(face)

	func emit(mesh: ArrayMesh) -> void:
		if indices.is_empty():
			return
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = vertices
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_INDEX] = indices
		if not uv.is_empty():
			a[Mesh.ARRAY_TEX_UV] = uv
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		mesh.surface_set_material(mesh.get_surface_count()-1, paint)

func _bake_lod0(train: TrainNode) -> int:
	var root := Node3D.new()
	root.name = "SS1MobileLOD0"
	var groups := {}
	var paints := {}
	var parents := {train.loco_model:root}
	for n: Node3D in train.loco_model.find_children("*", "Node3D", true, false):
		if not n.visible:
			continue
		var p := n.get_parent()
		var parent: Node3D = parents[p]
		if not n is MeshInstance3D:
			var pivot := Node3D.new()
			pivot.name = n.name
			pivot.transform = n.transform
			parent.add_child(pivot)
			pivot.owner = root
			parents[n] = pivot
			continue
		var mi := n as MeshInstance3D
		var nm := String(mi.name)
		var keep := nm.begins_with(TrainNode.SS1_HULL_PREFIX) or nm.contains("双幅前挡风窗") or nm.contains("司机室侧窗")
		for prefix: String in TrainNode.PLUGIN_PART_PREFIXES:
			if nm.begins_with(prefix):
				keep = true
		var key := nm if keep else "StaticParts"
		if not groups.has(parent):
			groups[parent] = {}
		if not groups[parent].has(key):
			var part := MeshInstance3D.new()
			part.name = key
			if keep:
				part.transform = mi.transform
			parent.add_child(part)
			part.owner = root
			groups[parent][key] = {"node":part,"batches":{}}
		var group: Dictionary = groups[parent][key]
		parents[n] = group.node
		for i in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(i) as StandardMaterial3D
			if not paints.has(mat):
				paints[mat] = mat.duplicate()
			# Preserve the R24 arm, knuckle and shoe surface indices for the rigid linkage.
			var batch_key: Variant = i if nm.begins_with("pantograph_") else mat
			if not group.batches.has(batch_key):
				var batch := SurfaceBatch.new()
				batch.paint = paints[mat]
				group.batches[batch_key] = batch
			group.batches[batch_key].append(mi, i, Transform3D.IDENTITY if keep else mi.transform, false)
	var tris := 0
	var surfaces := 0
	for group_list: Dictionary in groups.values():
		for group: Dictionary in group_list.values():
			var mesh := ArrayMesh.new()
			for batch: SurfaceBatch in group.batches.values():
				batch.emit(mesh)
				tris += batch.indices.size() / 3
			group.node.mesh = mesh
			surfaces += mesh.get_surface_count()
	root.set_meta("source_hull", train.model_info.hull_size)
	root.set_meta("source_origin", train.loco_model.position)
	var scene := PackedScene.new()
	var result := scene.pack(root)
	if result == OK:
		result = ResourceSaver.save(scene, OUT + "ss1_mobile_lod0.scn", ResourceSaver.FLAG_COMPRESS)
	print("Baked LOD0 triangles=", tris, " surfaces=", surfaces)
	root.free()
	return result

func _initialize() -> void:
	var train := TrainNode.new()
	# 烘焙只加载车壳，不调用会挂载司机室灯的完整 setup。
	train.add_child(train.cab_lamp)
	train._load_model(true)
	if _bake_lod0(train) != OK:
		train.free()
		quit(1)
		return
	if OS.get_cmdline_user_args().has("--lod0-only"):
		train.free()
		quit()
		return
	# Match the calibrated bogie offsets. The two moving collectors remain
	# independent at every distance, like the lights.
	train._setup_plugin_parts()
	var batches := {}
	var shadow := Batch.new()
	var scale_m := train.model_root.scale.x
	for node: MeshInstance3D in train.loco_model.find_children("*","MeshInstance3D",true,false):
		if not node.visible or node.mesh == null or String(node.name).begins_with("light_") or String(node.name).begins_with("pantograph_"):
			continue
		var xf := train.model_root.transform.affine_inverse() * train._node_transform_in_train(node)
		var size := (xf * node.get_aabb()).size * scale_m
		if size.length() < 0.11:
			continue
		for s in node.mesh.get_surface_count():
			var mat := node.get_active_material(s) as StandardMaterial3D
			var tex: Texture2D = mat.albedo_texture if mat else null
			var a := node.mesh.surface_get_arrays(s)
			if not batches.has(tex):
				var batch := Batch.new()
				batch.material = StandardMaterial3D.new()
				batch.material.vertex_color_use_as_albedo = true
				batch.material.vertex_color_is_srgb = true
				batch.material.albedo_texture = tex
				batch.material.roughness = 0.55
				batches[tex] = batch
			var b: Batch = batches[tex]
			var tint := mat.albedo_color if mat else Color.WHITE
			# 带涂装的连续外壳保留原 UV；其余表面按部件和材质分别聚类。
			b.append_surface(a, xf, (0.001 if tex else 0.081) / scale_m, tint, false)
			if size.length() > 0.40 and node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow.append_surface(a, xf, 0.22 / scale_m, Color.WHITE, true)
	var far_mesh := ArrayMesh.new()
	for b: Batch in batches.values():
		b.emit(far_mesh)
	var shadow_mesh := ArrayMesh.new()
	shadow.emit(shadow_mesh)
	for item in [["ss1_mobile_far.res",far_mesh],["ss1_mobile_shadow.res",shadow_mesh]]:
		var mesh: ArrayMesh = item[1]
		var err := ResourceSaver.save(mesh, OUT + item[0], ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			push_error(error_string(err))
			quit(1)
			return
		var tris := 0
		for i in mesh.get_surface_count():
			tris += mesh.surface_get_array_index_len(i) / 3
		print("Baked ",item[0]," triangles=",tris," surfaces=",mesh.get_surface_count())
	train.free()
	quit()
