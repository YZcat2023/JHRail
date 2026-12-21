class_name RoadMeshBuilder
extends RefCounted
## 将 RoadNetwork 扫掠成带 UV 的路面网格、碎石路肩、车道标线、交叉口铺面、示廓桩与断头路挡板。

const MARK_LIFT := 0.014
const PAD_LIFT := 0.005
const SHOULDER_ASPHALT := 0.95
const SHOULDER_GRAVEL := 0.72

static func build_meshes(net: RoadNetwork) -> Dictionary:
	var asphalt_st := SurfaceTool.new()
	var gravel_st := SurfaceTool.new()
	var mark_st := SurfaceTool.new()
	var bank := SurfaceTool.new()
	bank.begin(Mesh.PRIMITIVE_TRIANGLES)
	net._field.ensure_baked()
	asphalt_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	gravel_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	mark_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var counts := {"asphalt": 0, "gravel": 0, "mark": 0}
	for ei in net.edges.size():
		_emit_edge(net, ei, asphalt_st, gravel_st, mark_st, counts, bank)
	for nid in net.nodes.keys():
		_emit_junction_pad(net, String(nid), asphalt_st, gravel_st, counts, bank)
	var meshes := {}
	for key in ["asphalt", "gravel", "mark"]:
		if int(counts[key]) <= 0:
			meshes[key] = null
			continue
		var st: SurfaceTool = asphalt_st if key == "asphalt" else (gravel_st if key == "gravel" else mark_st)
		st.generate_tangents()
		meshes[key] = st.commit()
	if not net.edges.is_empty():
		bank.generate_tangents()
		meshes["bank"] = bank.commit()
	return meshes

# Close each exposed rim against every baked terrain triangle under its toe.
static func _bank_segment(st: SurfaceTool, field: TerrainField, a: Vector3, b: Vector3, da: Vector3, db: Vector3) -> void:
	var c := a + da
	var d := b + db
	var lo := ((Vector2(c.x, c.z).min(Vector2(d.x, d.z)) + Vector2.ONE * TerrainField.HALF) / TerrainField.CELL_SIZE).floor()
	var hi := ((Vector2(c.x, c.z).max(Vector2(d.x, d.z)) + Vector2.ONE * TerrainField.HALF) / TerrainField.CELL_SIZE).floor()
	var floor_y := minf(a.y, b.y)
	for z in range(int(lo.y), int(hi.y) + 2):
		for x in range(int(lo.x), int(hi.x) + 2):
			floor_y = minf(floor_y, field.grid_height(x, z))
	c.y = minf(a.y - 0.08, field.mesh_height_at(c.x,c.z) - 0.025)
	d.y = minf(b.y - 0.08, field.mesh_height_at(d.x,d.z) - 0.025)
	var bottom := minf(floor_y, minf(c.y,d.y)) - 0.08
	var pts := [a,b,c,d,Vector3(c.x,bottom,c.z),Vector3(d.x,bottom,d.z)]
	var width := a.distance_to(b)
	for k in [0,2]:
		var normal: Vector3 = (pts[k+2] - pts[k]).cross(pts[k+1] - pts[k]).normalized()
		for j in [0,1,2,2,1,3]:
			var q: Vector3 = pts[k+j]
			st.set_normal(normal)
			st.set_uv(Vector2(width * (j % 2), q.distance_to(pts[j % 2])) / RoadSurfaceFactory.GRAVEL_TILE_M)
			st.add_vertex(q)

static func _edge_tangent_right(c3: PackedVector3Array, i: int) -> Array:
	var n := c3.size()
	var im := maxi(i - 1, 0)
	var ip := mini(i + 1, n - 1)
	var t3 := c3[ip] - c3[im]
	t3 = t3.normalized() if t3.length_squared() > 1e-8 else Vector3.FORWARD
	var tan := Vector3(t3.x, 0.0, t3.z)
	tan = tan.normalized() if tan.length_squared() > 1e-8 else Vector3.FORWARD
	var right := Vector3(-tan.z, 0.0, tan.x)
	var normal := right.cross(t3).normalized()
	if normal.y < 0.0:
		normal = -normal
	return [tan, right, normal]

static func _outward(e: Dictionary, nid: String) -> Vector3:
	var points: PackedVector3Array = e["center"]
	var v := points[1] - points[0] if e["a"] == nid else points[-2] - points[-1]
	v.y = 0.0
	return v.normalized()

# A T junction keeps its through road intact, including the opposite shoulder.
static func _through_pair(net: RoadNetwork, nid: String) -> Array:
	var links: Array = net.nodes[nid].edges
	if links.size() != 3:
		return []
	for i in 3:
		var a: Dictionary = net.edges[links[i]]
		var b: Dictionary = net.edges[links[(i+1)%3]]
		if a.width == b.width and a.surface == b.surface and _outward(a,nid).dot(_outward(b,nid)) < -0.9:
			return [a.idx, b.idx]
	return []

# 同宽连续路段在节点共用角平分截面，路肩、路面和标线都取同一横向向量。
static func _join_right(net: RoadNetwork, e: Dictionary, nid: String) -> Vector3:
	var links: Array = net.nodes[nid]["edges"]
	if links.size() == 3:
		links = _through_pair(net, nid)
		if not links.has(e.idx):
			return Vector3.ZERO
	if links.size() != 2:
		return Vector3.ZERO
	var other: Dictionary = net.edges[links[1] if links[0] == e["idx"] else links[0]]
	if e["surface"] != other["surface"] or e["width"] != other["width"]:
		return Vector3.ZERO
	var v := _outward(e, nid)
	var bisector := (v - _outward(other, nid)).normalized()
	var scale := bisector.dot(v)
	if scale < 0.5:
		return Vector3.ZERO
	return Vector3(-bisector.z, 0.0, bisector.x) / scale * (1.0 if e["a"] == nid else -1.0)

static func _trim(net: RoadNetwork, e: Dictionary, nid: String) -> float:
	if net.nodes[nid].edges.size() == 2 and _join_right(net, e, nid) != Vector3.ZERO:
		return 0.0
	var links: Array = net.nodes[nid]["edges"]
	if links.size() == 1:
		return 2.2
	var v := _outward(e, nid)
	var distance := float(e["half_width"]) + 0.85
	for idx in links:
		if idx == e["idx"]:
			continue
		var other: Dictionary = net.edges[idx]
		var u := _outward(other, nid)
		var w := float(other["half_width"])
		distance = maxf(distance, w + 0.85)
		if v.dot(u) > -0.99:
			var reach := w + float(e["half_width"]) * v.dot(u)
			distance = maxf(distance, reach / maxf(v.cross(u).length(), 0.001) + 0.5)
	return distance

static func _emit_edge(net: RoadNetwork, ei: int, asphalt_st: SurfaceTool, gravel_st: SurfaceTool, mark_st: SurfaceTool, counts: Dictionary, bank: SurfaceTool) -> void:
	var e: Dictionary = net.edges[ei]
	var c3: PackedVector3Array = e["center"] as PackedVector3Array
	var cum: PackedFloat32Array = e["cum"] as PackedFloat32Array
	var n := c3.size()
	if n < 2:
		return
	# Stop the branch just under the through pavement, never draw coplanar
	# gravel across its centre. Keep the untrimmed lane graph for traffic.
	for nid in [e.a, e.b]:
		var pair := _through_pair(net, nid)
		if pair.is_empty() or pair.has(ei):
			continue
		var main: Dictionary = net.edges[pair[0]]
		var cut := minf(float(main.half_width) - 0.65, float(e.length) * 0.4)
		var start: bool = nid == e.a
		var s := cut if start else float(e.length) - cut
		var q: Vector3 = net.sample_edge_center(ei, s).pos
		q.y -= 0.004
		var j := cum.bsearch(s)
		if start:
			c3 = c3.slice(j-1)
			cum = cum.slice(j-1)
			c3[0] = q
			cum[0] = s
		else:
			c3 = c3.slice(0,j+1)
			cum = cum.slice(0,j+1)
			c3[-1] = q
			cum[-1] = s
		n = c3.size()
	var is_gravel:= String(e["surface"]) == "gravel"
	var road_st := gravel_st if is_gravel else asphalt_st
	var road_key := "gravel" if is_gravel else "asphalt"
	var tile := RoadSurfaceFactory.GRAVEL_TILE_M if is_gravel else RoadSurfaceFactory.ASPHALT_TILE_M
	var halfw := float(e["half_width"])
	var cols := [-1.0, -0.5, 0.0, 0.5, 1.0]
	var nc := cols.size()
	var rights := PackedVector3Array()
	for i in n:
		var axis := Vector3.ZERO
		if i == 0 or i == n - 1:
			axis = _join_right(net, e, e["a"] if i == 0 else e["b"])
		rights.append(axis if axis != Vector3.ZERO else _edge_tangent_right(c3, i)[1])
	var base := int(counts[road_key])
	for i in n:
		var tr := _edge_tangent_right(c3, i)
		var right: Vector3 = rights[i]
		var normal: Vector3 = tr[2]
		var p := c3[i]
		for f in cols:
			var q := p + right * (float(f) * halfw)
			road_st.set_normal(normal)
			road_st.set_uv(Vector2((float(f) * halfw + halfw) / tile, cum[i] / tile))
			road_st.add_vertex(q)
	for i in n - 1:
		for c in nc - 1:
			var a := base + i * nc + c
			var b := a + 1
			var cc := a + nc
			var d := cc + 1
			for idx in [a, cc, b, b, cc, d]:
				road_st.add_index(idx)
	counts[road_key] = base + n * nc
	# 碎石路肩：让路面边缘自然压入地形，避免像悬浮贴片。
	var sh_w := SHOULDER_GRAVEL if is_gravel else SHOULDER_ASPHALT
	var tile_g := RoadSurfaceFactory.GRAVEL_TILE_M
	var gbase := int(counts["gravel"])
	for side in [-1.0, 1.0]:
		var rim := PackedVector3Array()
		for i in n:
			var tr := _edge_tangent_right(c3, i)
			var right: Vector3 = rights[i]
			var normal: Vector3 = tr[2]
			var p := c3[i]
			# 列方向始终沿 +right 递增：左侧从外沿到内沿，右侧从内沿到外沿。
			var lats: Array = [-halfw - sh_w, -halfw] if side < 0.0 else [halfw, halfw + sh_w]
			var drops: Array = [-0.075, 0.0] if side < 0.0 else [0.0, -0.075]
			for k in 2:
				var q := p + right * float(lats[k]) + Vector3(0.0, float(drops[k]), 0.0)
				gravel_st.set_normal(normal)
				gravel_st.set_uv(Vector2((float(lats[k]) + halfw + sh_w) / tile_g, cum[i] / tile_g))
				gravel_st.add_vertex(q)
				if absf(lats[k]) > halfw:
					rim.append(q)
		for i in n - 1:
			var u := i if side > 0 else i + 1
			var v := i + 1 if side > 0 else i
			_bank_segment(bank, net._field, rim[u], rim[v], rights[u] * side * 0.52, rights[v] * side * 0.52)
			for c in 1:
				var a := gbase + i * 2 + c
				var b := a + 1
				var cc := a + 2
				var d := cc + 1
				for idx in [a, cc, b, b, cc, d]:
					gravel_st.add_index(idx)
		gbase += n * 2
	counts["gravel"] = gbase
	for i in [0, n-1]:
		var nid: String = e.a if i == 0 else e.b
		if net.nodes[nid].edges.size() != 1:
			continue
		var outward := -_outward(e,nid) * 0.52
		var axis := rights[i] if i == 0 else -rights[i]
		var lip := axis * (halfw + sh_w)
		var drop := Vector3.DOWN * 0.075
		var end := c3[i]
		var path := [end - lip + drop, end - axis * halfw, end + axis * halfw, end + lip + drop]
		var offsets := [-axis * 0.52, outward, outward, axis * 0.52]
		for j in 3:
			_bank_segment(bank, net._field, path[j], path[j+1], offsets[j], offsets[j+1])
	if not is_gravel :
		var full: PackedVector3Array = e.center
		if full.size() != n:
			rights.clear()
			for i in full.size():
				rights.append(_edge_tangent_right(full,i)[1])
		_emit_markings(net, ei, mark_st, counts, rights)

static func _emit_ribbon(net: RoadNetwork, ei: int, st: SurfaceTool, base: int, lateral: float, half_w: float, color: Color, s0: float, s1: float, rights: PackedVector3Array) -> int:
	var length := float(net.edges[ei]["length"])
	var a := clampf(s0, 0.0, length)
	var b := clampf(s1, 0.0, length)
	if b - a < 0.3:
		return base
	var cum: PackedFloat32Array = net.edges[ei]["cum"]
	var points: PackedVector3Array = net.edges[ei]["center"]
	var first := maxi(0, cum.bsearch(a, false) - 1)
	var last := mini(cum.size() - 1, cum.bsearch(b))
	var segs := last - first
	for i in range(first, last + 1):
		var s := clampf(cum[i], a, b)
		var j := mini(i, last - 1)
		var f := inverse_lerp(cum[j], cum[j + 1], s)
		var pos := points[j].lerp(points[j + 1], f)
		var right := rights[j].lerp(rights[j + 1], f)
		var normal := right.cross(points[j + 1] - points[j]).normalized()
		if normal.y < 0.0:
			normal = -normal
		var center := pos + right * lateral + Vector3(0.0, MARK_LIFT, 0.0)
		for side in [-1.0, 1.0]:
			st.set_normal(normal)
			st.set_color(color)
			st.set_uv(Vector2(0.0 if side < 0.0 else 1.0, s))
			st.add_vertex(center + right * (side * half_w))
	for i in segs:
		var k := base + i * 2
		for idx in [k, k + 2, k + 1, k + 1, k + 2, k + 3]:
			st.add_index(idx)
	return base + (segs + 1) * 2

static func _emit_markings(net: RoadNetwork, ei: int, st: SurfaceTool, counts: Dictionary, rights: PackedVector3Array) -> void:
	var e: Dictionary = net.edges[ei]
	var length := float(e["length"])
	var halfw := float(e["half_width"])
	var trim := _trim(net, e, e["a"])
	var finish := length - _trim(net, e, e["b"])
	var base := int(counts["mark"])
	var white := Color(0.80, 0.80, 0.75, 1.0)
	var yellow := Color(0.78, 0.59, 0.16, 1.0)
	# 丁字口只在支路一侧断开白线，对侧跟随连续路肩。
	for side in [-1.0, 1.0]:
		var begin := trim
		var end := finish
		for nid in [e.a, e.b]:
			var pair := _through_pair(net, nid)
			if not pair.has(ei):
				continue
			for idx in net.nodes[nid].edges:
				if pair.has(idx):
					continue
				var axis := rights[0] if nid == e.a else rights[-1]
				if axis.dot(_outward(net.edges[idx], nid)) * side < 0:
					if nid == e.a:
						begin = 0.0
					else:
						end = length
		base = _emit_ribbon(net, ei, st, base, side * (halfw - 0.36), 0.060, white, begin, end, rights)
	# 黄色中心虚线：3.2 m 线段 + 5.2 m 间隔
	if float(e["width"]) >= 6.0:
		var s := trim + 1.6
		while s + 3.2 < finish:
			base = _emit_ribbon(net, ei, st, base, 0.0, 0.070, yellow, s, s + 3.2, rights)
			s += 3.2 + 5.2
	counts["mark"] = base

static func _emit_junction_pad(net: RoadNetwork, nid: String, asphalt_st: SurfaceTool, gravel_st: SurfaceTool, counts: Dictionary, bank: SurfaceTool) -> void:
	var node: Dictionary = net.nodes[nid]
	var incident: Array = node["edges"] as Array
	if incident.size() < 2:
		return
	if not _through_pair(net, nid).is_empty() or _join_right(net, net.edges[incident[0]], nid) != Vector3.ZERO:
		return
	var all_gravel := true
	var max_half := 0.0
	for ei in incident:
		var e: Dictionary = net.edges[int(ei)]
		if String(e["surface"]) != "gravel":
			all_gravel = false
		max_half = maxf(max_half, float(e["half_width"]))
	var is_gravel := all_gravel
	var st := gravel_st if is_gravel else asphalt_st
	var key := "gravel" if is_gravel else "asphalt"
	var tile := RoadSurfaceFactory.GRAVEL_TILE_M if is_gravel else RoadSurfaceFactory.ASPHALT_TILE_M
	var p2: Vector2 = node["pos"]
	var center := Vector3(p2.x, node.y + PAD_LIFT, p2.y)
	var radius := max_half + 0.95
	var seg := 20
	var base := int(counts[key])
	st.set_normal(Vector3.UP)
	st.set_uv(Vector2(0.5, 0.5))
	st.add_vertex(center)
	var prev := center
	for k in seg + 1:
		var ang := TAU * float(k) / float(seg)
		var rp := center + Vector3(cos(ang), 0.0, sin(ang)) * radius
		if k > 0:
			_bank_segment(bank, net._field, rp, prev, (rp-center).normalized()*0.32, (prev-center).normalized()*0.32)
		prev = rp
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(0.5 + cos(ang) * radius / tile, 0.5 + sin(ang) * radius / tile))
		st.add_vertex(rp)
	for k in seg:
		for idx in [base, base + 1 + k, base + 2 + k]:
			st.add_index(idx)
	counts[key] = base + seg + 2

static func build_roadside_posts(net: RoadNetwork) -> Node3D:
	var root := Node3D.new()
	root.name = "RoadDelineators"
	var xfs: Array = []
	for ei in net.edges.size():
		var e: Dictionary = net.edges[ei]
		if String(e["surface"]) == "gravel":
			continue
		var length := float(e["length"])
		var s := 13.0
		while s < length - 12.0:
			var cs := net.sample_edge_center(ei, s)
			var pos: Vector3 = cs["pos"]
			var tan: Vector3 = cs["tangent"]
			tan.y = 0.0
			tan = tan.normalized() if tan.length_squared() > 1e-8 else Vector3.FORWARD
			var right := Vector3(-tan.z, 0.0, tan.x)
			for side in [-1.0, 1.0]:
				var p: Vector3 = pos + right * float(side) * (float(e["half_width"]) + 1.28)
				if net.underpass_structure_at(p.x, p.z, 0.9):
					continue
				p.y = net._field.mesh_height_at(p.x, p.z)
				var b := Basis.looking_at(tan, Vector3.UP)
				xfs.append(Transform3D(b, p))
			s += 24.0
	var white := StandardMaterial3D.new()
	white.resource_name = "DelineatorWhitePlastic"
	white.albedo_color = Color(0.80, 0.81, 0.78)
	white.roughness = 0.64
	white.metallic_specular = 0.35
	var black := StandardMaterial3D.new()
	black.resource_name = "DelineatorDarkBand"
	black.albedo_color = Color(0.045, 0.048, 0.052)
	black.roughness = 0.58
	var amber := StandardMaterial3D.new()
	amber.resource_name = "DelineatorAmberReflector"
	amber.albedo_color = Color(0.92, 0.30, 0.025)
	amber.roughness = 0.34
	amber.emission_enabled = true
	amber.emission = Color(0.92, 0.26, 0.02)
	amber.emission_energy_multiplier = 0.28
	var post_mesh := BoxMesh.new(); post_mesh.size = Vector3(0.10, 0.86, 0.10); post_mesh.material = white
	var band_mesh := BoxMesh.new(); band_mesh.size = Vector3(0.108, 0.16, 0.108); band_mesh.material = black
	var refl_mesh := BoxMesh.new(); refl_mesh.size = Vector3(0.116, 0.105, 0.022); refl_mesh.material = amber
	var post_xfs: Array = []
	var band_xfs: Array = []
	var refl_xfs: Array = []
	for xf in xfs:
		var t: Transform3D = xf
		post_xfs.append(Transform3D(t.basis, t.origin + Vector3(0.0, 0.43, 0.0)))
		band_xfs.append(Transform3D(t.basis, t.origin + Vector3(0.0, 0.63, 0.0)))
		for side_z in [-0.056, 0.056]:
			refl_xfs.append(Transform3D(t.basis, t.origin + Vector3(0.0, 0.63, float(side_z))))
	_add_mmi(root, "Posts", post_mesh, post_xfs, true)
	_add_mmi(root, "Bands", band_mesh, band_xfs, false)
	_add_mmi(root, "Reflectors", refl_mesh, refl_xfs, false)
	return root

static func _add_mmi(root: Node3D, name: String, mesh: Mesh, xfs: Array, shadow: bool) -> void:
	if xfs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = name
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mmi)

static func build_dead_end_barrier(width: float) -> Node3D:
	## 红白反光挡板：放在断头路终点前约 1 m，提示车辆路线到此终止。
	var root := Node3D.new()
	root.name = "DeadEndBarrier"
	var red := StandardMaterial3D.new()
	red.resource_name = "BarrierRedReflective"
	red.albedo_color = Color(0.72, 0.055, 0.035)
	red.roughness = 0.55
	red.metallic_specular = 0.40
	var white := StandardMaterial3D.new()
	white.resource_name = "BarrierWhiteReflective"
	white.albedo_color = Color(0.83, 0.82, 0.76)
	white.roughness = 0.62
	var steel := StandardMaterial3D.new()
	steel.resource_name = "BarrierSteelPost"
	steel.albedo_color = Color(0.20, 0.22, 0.24)
	steel.roughness = 0.46
	steel.metallic = 0.55
	var span := maxf(width - 0.35, 2.2)
	var half := span * 0.5
	for sx in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new(); pm.size = Vector3(0.12, 1.18, 0.14); pm.material = steel
		post.mesh = pm
		post.position = Vector3(sx * (half - 0.08), 0.59, 0.0)
		root.add_child(post)
	var stripe := 0.34
	var count := maxi(3, int(round(span / stripe)))
	var actual := span / float(count)
	for k in count:
		var bm := BoxMesh.new()
		bm.size = Vector3(actual + 0.006, 0.30, 0.10)
		bm.material = red if k % 2 == 0 else white
		var mi := MeshInstance3D.new()
		mi.name = "Stripe_%02d" % k
		mi.mesh = bm
		mi.position = Vector3(-half + actual * (float(k) + 0.5), 0.80, 0.0)
		root.add_child(mi)
	# 顶部两枚小反光块
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = Color(1.0, 0.58, 0.10)
	lamp_mat.roughness = 0.28
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1.0, 0.42, 0.06)
	lamp_mat.emission_energy_multiplier = 0.55
	for sx in [-1.0, 1.0]:
		var lm := BoxMesh.new(); lm.size = Vector3(0.16, 0.08, 0.115); lm.material = lamp_mat
		var li := MeshInstance3D.new()
		li.mesh = lm
		li.position = Vector3(sx * (half - 0.25), 1.16, 0.0)
		root.add_child(li)
	return root
