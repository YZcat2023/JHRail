extends SceneTree
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var main = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 8:
		await process_frame
	var cap := main.train_node.get_node_or_null("RoofSnow") as MeshInstance3D
	if cap == null:
		print("NO RoofSnow")
		quit(); return
	var mesh := cap.mesh
	print("aabb=", mesh.get_aabb(), " vertices=", mesh.surface_get_array_len(0), " indices=", mesh.surface_get_array_index_len(0))
	var arr := mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	# Count indices where any vertex shoulder>threshold and bin by x,z ranges
	var grid: Dictionary = {}
	for tri in range(0, idx.size(), 3):
		for k in 3:
			var p: Vector3 = v[idx[tri+k]]
			var u: float = uv[idx[tri+k]].x
			if u > 0.02:
				var key := Vector2i(floori(p.x/0.2), floori(p.z/0.2))
				grid[key] = maxf(float(grid.get(key, 0.0)), u)
	print("cells u>0.02: ", grid.size())
	# print cross-section at z = 0, 4, 6, 8, 9, 9.8, 10.4
	for zq in [0.0, 3.0, 6.0, 7.0, 8.0, 8.5, 9.0, 9.5, 10.0, 10.4]:
		var best := Vector2(99.0, -99.0)
		var yv := -1.0
		var xs: Array = []
		for i in v.size():
			if absf(v[i].z - zq) < 0.021 and uv[i].x > 0.1:
				xs.append(snappedf(v[i].x, 0.01))
				yv = maxf(yv, v[i].y)
		if xs.size() > 0:
			xs.sort()
			print("z=%.1f u>0.1 x=[%.2f..%.2f] n=%d ymax=%.3f" % [zq, xs[0], xs[xs.size()-1], xs.size(), yv])
		else:
			print("z=%.1f none" % zq)
	# save shoulder heatmap
	var img := Image.create(172, 538, false, Image.FORMAT_RGB8)
	img.fill(Color.BLACK)
	for i in v.size():
		var ix := clampi(int(round((v[i].x + 1.72) / 0.04)), 0, 171)
		var iz := clampi(int(round((v[i].z + 10.76) / 0.04)), 0, 537)
		if v[i].y > 0.1:
			var u: float = clampf(uv[i].x, 0.0, 1.0)
			img.set_pixel(171 - ix, iz, Color(u, clampf((v[i].y - 4.2) / 1.2, 0.0, 1.0), 0.2 * (1.0 if v[i].y > 4.4 else 0.0)))
	img.save_png("res://captures/_roof_mask_probe.png")
	var mat := cap.material_override as ShaderMaterial
	print("mat=", mat, " shader=", mat.shader.resource_path if mat and mat.shader else "null")
	quit()
