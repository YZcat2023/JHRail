extends RefCounted
## 同一块地只挂一个网格。远模合并完整的格组，外围保留全部顶点，
## 相邻瓦片处于不同 LOD 时仍逐边吻合。缺格、洞口和挖空处不跨接。
const Footprint = preload("res://src/core/ground_footprint.gd")
var frozen := false
const W := Footprint.WIDTH
const STEP := Footprint.STEP
const SIZE := W*STEP
var active := {}
var prepared := {}
var field: TerrainField
var material: StandardMaterial3D
var phenology: Vector2
var masks := {}
var overlays := {}
var count := 0

func setup(terrain: Terrain) -> void:
	field = terrain.field
	material = terrain.material
	phenology = terrain.phenology
	for stroke in terrain.paint_paths:
		var id: String = stroke.id
		if not overlays.has(id):
			var mat := material.duplicate() as StandardMaterial3D
			mat.next_pass = null
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_texture = terrain._base_texture_for(id,terrain.season)
			mat.albedo_color = Terrain.season_base_color_for(terrain.season,id)
			overlays[id] = mat
		var box := bool(stroke.get("box",false))
		var rect := JHRailRouteDoc.path_rect(stroke.path)
		var samples := [stroke.path[0]] if box else JHRailRouteDoc.sample_path(stroke)
		var coverage := {}
		for sample in samples:
			var p := Vector2(sample[0],sample[1])
			var bounds := rect if box else Rect2(p,Vector2.ZERO).grow(stroke.radius)
			var lo := Vector2i((bounds.position/STEP).floor())
			var hi := Vector2i((bounds.end/STEP).ceil())+Vector2i.ONE
			for z in range(lo.y,hi.y+1):
				for x in range(lo.x,hi.x+1):
					var at := vertex_at(Vector2i(x,z))
					var d := float(stroke.radius)-p.distance_to(at)

					if box: d = minf(minf(at.x-rect.position.x,rect.end.x-at.x),minf(at.y-rect.position.y,rect.end.y-at.y))
					if d > -1: coverage[at] = maxf(coverage.get(at,0.0),smoothstep(-1.0,3.0,d))
		for at in coverage:
			var weights: Dictionary = masks.get_or_add(at,{})
			weights.get_or_add(id,0.0)
			for k in weights: weights[k] = lerpf(weights[k],float(k==id),coverage[at])

static func vertex_at(cell: Vector2i) -> Vector2:
	return Vector2(cell)*STEP

func update(root: Node3D, eye: Vector3, limit: float) -> void:
	var point := Vector2(eye.x,eye.z)
	var low := Vector2i(((point-Vector2.ONE*(limit+STEP))/SIZE).floor())
	var high := Vector2i(((point+Vector2.ONE*(limit+STEP))/SIZE).floor())
	var wanted := {}
	for z in range(low.y,high.y+1):
		for x in range(low.x,high.x+1):
			var key := Vector2i(x,z)
			if not field.footprint.tiles.has(key): continue
			var a := vertex_at(key*W)
			var dist := point.distance_to(point.clamp(a,a+Vector2.ONE*SIZE))
			if dist >= limit: continue
			wanted[key] = true
			if not active.has(key):
				var node := MeshInstance3D.new()
				node.name = "Ground_%d_%d" % [x,z]
				root.add_child(node)
				var entry: Dictionary = prepared[key] if frozen or prepared.has(key) else build_tile(key)
				entry.node = node
				entry.level = -1
				active[key] = entry
				count += entry.indices[0].size()/3
			var tile: Dictionary = active[key]
			var bounds: AABB = tile.bounds
			dist = eye.distance_to(eye.clamp(bounds.position,bounds.end))
			var level := 0 if dist < limit*0.32 else (1 if dist < limit*0.64 else 2)
			tile.node.visible = dist < limit
			if tile.level != level:
				tile.level = level
				if not frozen and tile.meshes[level] == null: tile.meshes[level] = mesh_for(tile,level)
				tile.node.mesh = tile.meshes[level]
	for key in active.keys():
		if wanted.has(key): continue
		var tile: Dictionary = active[key]
		count -= tile.indices[0].size()/3
		root.remove_child(tile.node)
		tile.node.queue_free()
		active.erase(key)

# 先按 10 m 格的坡度及中点误差选 5 m 候选，再以子格变化决定 2 m。
var refinement := {}
var histogram := {10:0,5:0,2:0}
var samples := {}

func elevation(p: Vector2) -> float:
	if not samples.has(p): samples[p] = field._bed_grid_limit(p,field.height_at(p.x,p.y))
	return samples[p]

func spacing(cell: Vector2i) -> int:
	if refinement.has(cell): return refinement[cell]
	if not field.footprint.has_cell(cell): return 10
	var a := vertex_at(cell)
	var slope := 0.0
	var error := 0.0
	for z in 3:
		for x in 3:
			var p := a+Vector2(x,z)*5
			var h := elevation(p)
			if x>0: slope = maxf(slope,absf(h-elevation(p-Vector2(5,0)))/5)
			if z>0: slope = maxf(slope,absf(h-elevation(p-Vector2(0,5)))/5)
			if x==1: error = maxf(error,absf(h-0.5*(elevation(p-Vector2(5,0))+elevation(p+Vector2(5,0)))))
			if z==1: error = maxf(error,absf(h-0.5*(elevation(p-Vector2(0,5))+elevation(p+Vector2(0,5)))))
	var r := INF
	for stroke in field.sculpt.get(cell,{}).values(): r = minf(r,stroke.radius)
	var step := 10
	if slope>=0.10 or error>=0.15 or r<10:
		step = 5
		if slope>=0.20 or error>=0.35 or r<5: step = 2
	refinement[cell] = step
	histogram[step] += 1
	return step

func detail(cell: Vector2i,vertices: Dictionary) -> PackedInt32Array:
	var step := spacing(cell)
	var local := {}
	var corners := [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE,Vector2i.DOWN]
	var neighbors := [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]
	for i in 4:
		var edge := mini(step,spacing(cell+neighbors[i]))
		var start := Vector2(corners[i])*STEP
		var dir := Vector2(corners[(i+1)%4]-corners[i])
		for j in range(0,10,edge): local[start+dir*j] = true
	if step==10 and local.size()==4: return PackedInt32Array()
	for z in range(step,10,step):
		for x in range(step,10,step): local[Vector2(x,z)] = true
	var origin := vertex_at(cell)
	for stroke in field.sculpt.get(cell,{}).values():
		for center in stroke.points:
			var q: Vector2 = center-origin
			if q.x>0.001 and q.x<9.999 and q.y>0.001 and q.y<9.999: local[q] = true
	var pts := PackedVector2Array(local.keys())
	var ids := PackedInt32Array()
	for p in pts:
		var key := origin+p
		ids.append(vertices.get_or_add(key,vertices.size()))
	var tri := Geometry2D.triangulate_delaunay(pts)
	var out := PackedInt32Array()
	for j in range(0,tri.size(),3):
		var a := tri[j]
		var b := tri[j+1]
		var c := tri[j+2]
		if (pts[b]-pts[a]).cross(pts[c]-pts[a])<0: out.append_array([ids[a],ids[c],ids[b]])
		else: out.append_array([ids[a],ids[b],ids[c]])
	return out

func build_tile(key: Vector2i) -> Dictionary:
	var vertices := {}
	var indices := [PackedInt32Array(),PackedInt32Array(),PackedInt32Array()]
	var cells := {}
	for cell: Vector2i in field.footprint.tiles[key]:
		var grid := cell+Vector2i.ONE*int(TerrainField.HALF/STEP)
		if grid.x>=0 and grid.y>=0 and grid.x<TerrainField.COLS-1 and grid.y<TerrainField.ROWS-1 and field.should_skip_terrain_cell(grid.x,grid.y): continue
		cells[cell] = true
		for delta in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
			vertices.get_or_add(vertex_at(cell+delta),vertices.size())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uv := PackedVector2Array()
	var colors := PackedColorArray()
	var tangents := PackedFloat32Array()
	var bounds := AABB()
	var protected_cells := {}
	var detailed := {}
	for cell: Vector2i in cells:
		var sub := detail(cell,vertices)
		if not sub.is_empty():
			detailed[cell] = sub
			protected_cells[cell] = true
	for p: Vector2 in vertices:
		var cell := Vector2i((p/STEP).floor())
		var v := Vector3(p.x,elevation(p),p.y)
		var normal := field.ground_normal(p.x,p.y)
		if masks.has(p) or normal.y < 0.97 or field.water_offsets.has(cell):
			for delta in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
				protected_cells[cell-delta] = true
		bounds = AABB(v,Vector3.ZERO) if verts.is_empty() else bounds.expand(v)
		verts.append(v)
		normals.append(normal)
		uv.append(p/Terrain.UV_TILE_M)
		colors.append(field.ground_color_w(p.x,p.y,phenology.x,phenology.y))
		var tangent := normal.cross(Vector3.BACK).normalized()
		tangents.append_array([tangent.x,tangent.y,tangent.z,-1.0])
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TANGENT] = tangents
	for level in 3:
		var stride: Vector2i = [Vector2i.ONE,Vector2i(4,4),Vector2i(8,4)][level]
		var grouped := {}
		for cell: Vector2i in cells:
			var group := Vector2i((Vector2(cell)/Vector2(stride)).floor())*stride
			if not protected_cells.has(cell): grouped[group] = grouped.get(group,0)+1
		var idx := PackedInt32Array()
		for cell: Vector2i in cells:
			var group := Vector2i((Vector2(cell)/Vector2(stride)).floor())*stride
			if detailed.has(cell):
				idx.append_array(detailed[cell])
			elif level>0 and grouped.get(group,0)==stride.x*stride.y:
				if cell != group: continue
				var center: int = vertices[vertex_at(cell+stride/2)]
				var at := cell
				for delta in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]:
					for j in (stride.x if delta.x!=0 else stride.y):
						idx.append(center)
						idx.append(vertices[vertex_at(at)])
						at += delta
						idx.append(vertices[vertex_at(at)])
			else:
				var b: int = vertices[vertex_at(cell+Vector2i.RIGHT)]
				var c: int = vertices[vertex_at(cell+Vector2i.DOWN)]
				idx.append_array([vertices[vertex_at(cell)],b,c,b,vertices[vertex_at(cell+Vector2i.ONE)],c])
		indices[level] = idx
	return {"node":null,"level":-1,"meshes":[null,null,null],"bounds":bounds,"arrays":arrays,"indices":indices}

func mesh_for(tile: Dictionary,level: int) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var arrays: Array = tile.arrays.duplicate()
	var idx: PackedInt32Array = tile.indices[level]
	if idx.is_empty(): return mesh
	arrays[Mesh.ARRAY_INDEX] = idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,material)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for id in overlays:
		var colors: PackedColorArray = tile.arrays[Mesh.ARRAY_COLOR].duplicate()
		for i in verts.size():
			colors[i].a = masks.get(Vector2(verts[i].x,verts[i].z),{}).get(id,0.0)
		var cut := PackedInt32Array()
		for j in range(0,idx.size(),3):
			if colors[idx[j]].a+colors[idx[j+1]].a+colors[idx[j+2]].a>0:
				cut.append_array(idx.slice(j,j+3))
		if cut.is_empty(): continue
		arrays[Mesh.ARRAY_INDEX] = cut
		arrays[Mesh.ARRAY_COLOR] = colors
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		mesh.surface_set_material(mesh.get_surface_count()-1,overlays[id])
	return mesh
