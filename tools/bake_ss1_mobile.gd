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

func _initialize() -> void:
	var train := TrainNode.new()
	# 烘焙只加载车壳，不调用会挂载司机室灯的完整 setup。
	train.add_child(train.cab_lamp)
	train._load_model()
	var batches := {}
	var shadow := Batch.new()
	var scale_m := train.model_root.scale.x
	for node: MeshInstance3D in train.loco_model.find_children("*","MeshInstance3D",true,false):
		if not node.visible or node.mesh == null or String(node.name).begins_with("light_"):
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

