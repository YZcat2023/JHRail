extends RefCounted
## Bake one sky-facing heightfield per prototype, not per frame/instance.
## UV.x = slope retention, UV.y = distance to a free edge (metres).
const CAP := preload("res://src/weather/ledge_snow.gdshader")

static func _patch(st: SurfaceTool, sky: TriangleMesh, box: AABB, pitch: float) -> int:
	# Divergent sky projection: vertical over the centre, oblique at the
	# perimeter. A lip below an overhang can still catch drifting snow.
	var centre := box.get_center()
	var span := Vector2(box.size.x,box.size.z)
	var spread := span.min(Vector2.ONE*box.size.y*0.8)*0.45
	var top := box.end.y+pitch
	var rect := Rect2(Vector2(centre.x,centre.z)-(span+spread)*0.5,span+spread).grow(pitch)
	var shear := spread/(span+spread+Vector2.ONE*pitch)/maxf(top-box.position.y,pitch)
	var nx := ceili(rect.size.x / pitch) + 1
	# Keep fine rows across the end fittings. Long straight flanks only
	# require the fine pitch across their width, not along their length.
	var rows := PackedFloat32Array()
	var row := rect.position.y
	while row <= rect.end.y+pitch:
		rows.append(row)
		var long_side := rect.size.y > 3.0*rect.size.x and absf(row-centre.z) < rect.size.y*0.39
		row += pitch * (3.0 if long_side else 1.0)
	var nz := rows.size()
	var seam := pitch * 1.65
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var edge := PackedFloat32Array()
	var ids := PackedInt32Array()
	points.resize(nx*nz)
	normals.resize(nx*nz)
	edge.resize(nx*nz)
	ids.resize(nx*nz)
	ids.fill(-1)
	var count := 0
	for z in nz:
		for x in nx:
			var k := z*nx+x
			var ray := Vector3(rect.position.x+x*pitch, top, rows[z])
			var dir := Vector3((centre.x-ray.x)*shear.x,-1,(centre.z-ray.z)*shear.y)
			var hit := sky.intersect_ray(ray, dir.normalized())
			if hit.is_empty():
				continue
			# A grazing ray may hit the vertical edge of a tile. Check for
			# adjacent support directly below, never across a storey or gap.
			if hit.normal.y < 0.58:
				var lip: Vector3 = hit.position
				hit = sky.intersect_ray(lip + Vector3.UP*pitch + (ray-lip).normalized()*0.001,Vector3.DOWN)
				if hit.is_empty() or absf(hit.position.y-lip.y)>seam or hit.normal.y < 0.58:
					continue
			points[k] = hit.position
			normals[k] = hit.normal
			edge[k] = 0.4
	# A raised tile lip can hide one sample. Interpolate only between
	# matching slopes across a single gap, never over a drop or a void.
	var support := normals.duplicate()
	for k in range(nx+1,points.size()-nx-1):
		if support[k].y > 0 or k%nx == 0 or k%nx == nx-1:
			continue
		for stride: int in [nx,1]:
			var a := k-stride
			var b := k+stride
			if support[a].dot(support[b]) < 0.96:
				continue
			var span3 := points[b]-points[a]
			if span3.length() > 3*pitch or absf(span3.dot(support[a])) > pitch:
				continue
			points[k] = points[a].lerp(points[b],0.5)
			normals[k] = (support[a]+support[b]).normalized()
			edge[k] = 0.4
			break
	# Two distance sweeps. A height discontinuity is an edge, not a snow bridge.
	for direction: int in [1,-1]:
		for i in points.size():
			var k := i if direction == 1 else points.size()-1-i
			if normals[k].y == 0:
				continue
			if k < nx or k >= points.size()-nx or k%nx == 0 or k%nx == nx-1:
				edge[k] = 0
				continue
			for j: int in [k-direction,k-direction*nx]:
				if normals[j].y == 0 or absf(points[k].y-points[j].y) > seam:
					edge[k] = 0
				else:
					edge[k] = minf(edge[k], edge[j]+pitch)
	# Soften stair steps at curved edges. Only blend within one shelf.
	for pass_id in 2:
		var smooth := edge.duplicate()
		for k in range(nx+1,points.size()-nx-1):
			if normals[k].y == 0 or edge[k] >= 0.39 or k%nx == 0 or k%nx == nx-1:
				continue
			var total := 2.0*edge[k]
			var weight := 2.0
			for j: int in [k-1,k+1,k-nx,k+nx]:
				if normals[j].y > 0 and absf(points[k].y-points[j].y) <= seam:
					total += edge[j]
					weight += 1.0
			smooth[k] = total/weight
		edge = smooth
	var cells := PackedByteArray()
	cells.resize(points.size())
	var triangles := 0
	for k in points.size():
		if normals[k].y == 0 or k <= nx or k%nx == 0:
			continue
		var a := k-nx-1
		var b := k-nx
		var c := k-1
		if normals[a].y == 0 or normals[b].y == 0 or normals[c].y == 0:
			continue
		var hi := maxf(maxf(points[a].y,points[b].y),maxf(points[c].y,points[k].y))
		var lo := minf(minf(points[a].y,points[b].y),minf(points[c].y,points[k].y))
		if hi-lo > seam or maxf(maxf(edge[a],edge[b]),maxf(edge[c],edge[k])) == 0:
			continue
		cells[k] = 1
	# Only relax exposed contour edges, never blur the texture or the interior.
	var rim := {}
	for k in cells.size():
		if not cells[k]:
			continue
		var a := k-nx-1
		for pair in [[k-nx,a,a+1],[k+1,a+1,k],[k+nx,k,k-1],[k-1,k-1,a]]:
			if pair[0] < cells.size() and cells[pair[0]]:
				continue
			for j: int in [pair[1],pair[2]]:
				if not rim.has(j):
					rim[j] = []
				rim[j].append(pair[1] if j == pair[2] else pair[2])
	for iteration in 4:
		var adjusted := points.duplicate()
		for k: int in rim:
			var neighbors: Array = rim[k]
			if neighbors.size() == 2:
				adjusted[k] = points[k].lerp((points[neighbors[0]]+points[neighbors[1]])*0.5,0.45)
		points = adjusted
	for k in points.size():
		if normals[k].y == 0:
			continue
		ids[k] = count
		count += 1
		st.set_normal(normals[k])
		st.set_uv(Vector2(smoothstep(0.58,0.96,normals[k].y),edge[k]))
		st.add_vertex(points[k]-Vector3.UP*0.001)
		if not cells[k]:
			continue
		var a := k-nx-1
		var b := k-nx
		var c := k-1
		triangles += 2
		for j: int in [a,b,k,a,k,c]:
			st.add_index(ids[j])
	# UV=0 anchors the perimeter just inside its supporting surface, even
	# after contour smoothing. Only the upper rim follows the snow height.
	var foot := {}
	for k: int in rim:
		foot[k] = count
		count += 1
		st.set_uv(Vector2.ZERO)
		st.set_normal(normals[k])
		st.add_vertex(points[k] - Vector3.UP * minf(0.006, pitch * 0.22))
	for k: int in rim:
		for j: int in rim[k]:
			if j > k:
				for id: int in [ids[k],ids[j],foot[j],ids[k],foot[j],foot[k]]:
					st.add_index(id)
	return triangles

static func _finish(st: SurfaceTool, target: ArrayMesh) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = CAP
	PropMeshFactory.register_snow_material(mat)
	st.set_material(mat)
	st.commit(target)

static func building(mesh: ArrayMesh) -> void:
	var box := mesh.get_aabb()
	var sky := mesh.generate_triangle_mesh()
	if sky == null:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := maxf(0.082, maxf(box.size.x,box.size.z)/160.0)
	var triangles := _patch(st,sky,box,step)
	if triangles <= 0:
		return
	# Preserve the existing rain/dirt chain, but do not inflate the roof twice.
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		while m != null:
			if m is ShaderMaterial and m.shader != null and m.shader.resource_path == PropMeshFactory.SNOW_COAT_SHADER_PATH:
				m.set_shader_parameter("geometry_snow",true)
			m = m.next_pass
	_finish(st,mesh)

static func locomotive(train: TrainNode, model: Node3D) -> void:
	var faces := PackedVector3Array()
	var bounds := AABB()
	for mi: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		if not mi.visible or mi.mesh == null or train._is_plugin_part_node(mi):
			continue
		var tr := mi.transform
		var parent := mi.get_parent()
		while parent != train:
			tr = parent.transform * tr
			parent = parent.get_parent()
		var box := tr * mi.get_aabb()
		bounds = box if faces.is_empty() else bounds.merge(box)
		faces.append_array(tr * mi.mesh.get_faces())
	if faces.is_empty():
		return
	var source := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces
	source.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var sky := source.generate_triangle_mesh()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := maxf(0.018, maxf(bounds.size.x,bounds.size.z)/1300.0)
	if _patch(st,sky,bounds,step) == 0:
		return
	var cap := MeshInstance3D.new()
	cap.name = "RoofSnow"
	var mesh := ArrayMesh.new()
	_finish(st,mesh)
	cap.mesh = mesh
	cap.extra_cull_margin = 0.5
	train.add_child(cap)
