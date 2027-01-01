class_name TrackBuilder
extends RefCounted
## 沿 TrackPath 连续曲线扫掠生成轨道几何：道砟、两条钢轨（轨头抛光面+轨腰锈面）、轨枕、接触网支柱与导线。

const Ballast := preload("res://src/core/ballast.gd")
const BALLAST_TOP := -0.37
const BALLAST_BASE := -0.77
const CORRIDOR_Y := -0.76
const SLEEPER_TOP := -0.187 # 轨底 -0.175，下垫 12 mm
const SLEEPER_PROFILE := [
	Vector2(0.30, -0.252), Vector2(0.34, -0.249),
	Vector2(0.49, -0.191), Vector2(0.52, SLEEPER_TOP),
	Vector2(0.93, SLEEPER_TOP), Vector2(1.26, -0.209), Vector2(1.30, -0.232)
]
const Finish := preload("res://src/core/track_finish.gd")
const RAIL_HALF_GAUGE := TrackPath.GAUGE / 2.0
const RAIL_BODY := [
	Vector2(-0.036,0), Vector2(-0.05,-0.045), Vector2(-0.02,-0.11),
	Vector2(-0.075,-0.16), Vector2(-0.075,-0.175), Vector2(0.075,-0.175),
	Vector2(0.075,-0.16), Vector2(0.02,-0.11), Vector2(0.05,-0.045), Vector2(0.036,0)
]
const MAST_SPACING := 45.0
const TIES_PER_BATCH := 64

static func build(track: TrackPath, options: Dictionary = {}) -> Dictionary:
	if track.seed_value == 20001021:
		var stream := preload("res://src/core/qingling.gd").new()
		stream.init_line(track, options)
		return stream.result
	var sleeper_spacing := clampf(float(options.get("sleeper_spacing", 0.6)), 0.45, 1.0)
	var mobile := preload("res://src/core/render_profile.gd").mobile_geometry()
	var mast_spacing := clampf(float(options.get("mast_spacing", MAST_SPACING)), 25.0, 90.0)
	var root := Node3D.new()
	root.name = "Track"
	var mats: Dictionary = options.get("shared_finish", {})
	if mats.is_empty():
		mats = Finish.materials(options.get("bed_style","standard"), options.get("sleeper_style","concrete"))
	var ballast_mat: StandardMaterial3D = mats.ballast
	var sleeper_mat: StandardMaterial3D = mats.sleeper
	var rail_shiny: StandardMaterial3D = mats.rail
	var rail_rust: StandardMaterial3D = mats.rail_rust
	var mast_mat := _simple_mat(Color(0.58, 0.60, 0.61), 0.0, 0.88)
	mats["mast"] = mast_mat
	var wire_mat := _simple_mat(Color(0.10, 0.10, 0.11), 0.6, 0.45)
	wire_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["wire"] = wire_mat
	var fence_mat := _simple_mat(Color(0.60, 0.59, 0.56), 0.0, 0.92)
	mats["fence"] = fence_mat
	var fence_rail_mat := _simple_mat(Color(0.33, 0.34, 0.35), 0.55, 0.58)
	mats["fence_rail"] = fence_rail_mat
	for surface in [mast_mat, fence_mat, fence_rail_mat]:
		PropMeshFactory.attach_runoff(surface)

	# --- 道砟：梯形断面沿连续中心线扫掠 ---
	var ballast := MeshInstance3D.new()
	ballast.name = "Ballast"
	ballast.mesh = Ballast.build(track, BALLAST_TOP, BALLAST_BASE)
	ballast.material_override = ballast_mat
	root.add_child(ballast)

	# --- 钢轨：沿连续曲线扫掠真实截面（轨头亮面 + 轨腰/轨底锈面），随曲率超高侧倾 ---
	for side in [-1.0, 1.0]:
		var lat: float = side * RAIL_HALF_GAUGE
		var body_prof := []
		for point: Vector2 in RAIL_BODY:
			body_prof.append(point + Vector2(lat,0))
		var top_prof := [body_prof.front(),body_prof.back()]
		var top := MeshInstance3D.new()
		top.name = "RailTop_%s" % ("L" if side < 0 else "R")
		top.mesh = _build_sweep(track, top_prof, 1.5, 0.4)
		top.material_override = rail_shiny
		root.add_child(top)
		var body := MeshInstance3D.new()
		body.name = "RailBody_%s" % ("L" if side < 0 else "R")
		body.mesh = _build_sweep(track, body_prof, 1.5, 0.5)
		body.material_override = rail_rust
		root.add_child(body)
		if mobile:
			top.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var caster := MeshInstance3D.new()
			caster.name = "Shadow_" + String(body.name)
			caster.mesh = _build_sweep(track, [Vector2(lat-0.049,-0.175), Vector2(lat-0.035,-0.005),
					Vector2(lat+0.035,-0.005), Vector2(lat+0.049,-0.175)], 1.5, 1.0)
			caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			root.add_child(caster)

	# --- 轨枕：沿弧长连续排布 + 微小随机抖动 ---
	var spacing := sleeper_spacing
	var count := int(track.length / spacing)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var timber: bool = mats.sleeper_style == "wood"
	mm.use_colors = timber
	mm.mesh = Finish.bearer(2.65,0) if timber else _sleeper_mesh()
	mm.instance_count = count
	var srng := RandomNumberGenerator.new()
	srng.seed = 9917
	for i in count:
		var s := (float(i) + 0.5) * spacing
		mm.set_instance_transform(i, track.sample_transform(s + srng.randf_range(-0.012, 0.012)))
		if timber:
			var tone := 0.80 + 0.38 * fposmod(i * 0.618034,1.0)
			mm.set_instance_color(i,Color(tone,tone,tone))
	if mobile:
		# 统一保留原始弧长、抖动、木枕色差；渲染批次各自计算包围盒，按块剔除。
		var proxy := _tie_shadow_mesh(timber)
		for start in range(0, count, TIES_PER_BATCH):
			var batch := _tie_batch(mm, start, mm.mesh, timber)
			var sleepers := _add_ties(root, batch, sleeper_mat, start)
			sleepers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var shadow := MultiMeshInstance3D.new()
			shadow.name = "ShadowTies_%d" % start
			shadow.multimesh = _tie_batch(mm, start, proxy, false)
			shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			root.add_child(shadow)
	else:
		_add_ties(root, mm, sleeper_mat, 0)
	_add_fasteners(root, mm, mobile)

	# --- 线路附属：接触网 / 围栏（按允许弧长区段成段布置；缺省为接触网铺满整环、围栏关闭）---
	var accessories: Dictionary = options.get("accessories", {}) if options.get("accessories", {}) is Dictionary else {}
	var cat_spans: Array = [Vector2(0.0, track.length)]
	if accessories.has("catenary"):
		cat_spans = []
		var cat_cfg = accessories["catenary"]
		if cat_cfg is Dictionary and bool(cat_cfg.get("enabled", false)):
			var raw_cat = cat_cfg.get("spans", [])
			if raw_cat is Array:
				cat_spans = raw_cat
	var fence_spans: Array = []
	if accessories.has("fence"):
		var fence_cfg = accessories["fence"]
		if fence_cfg is Dictionary and bool(fence_cfg.get("enabled", false)):
			var raw_fence = fence_cfg.get("spans", [])
			if raw_fence is Array:
				fence_spans = raw_fence
	# 隧道区间内不立接触网支柱/围栏，洞内由隧道生成器铺设刚性接触网。
	var tunnel_blocked := _normalize_tunnel_blocks(options.get("tunnel_spans", []), track.length)
	if not tunnel_blocked.is_empty():
		cat_spans = _subtract_spans(cat_spans, tunnel_blocked, track.length)
		fence_spans = _subtract_spans(fence_spans, tunnel_blocked, track.length)
	var mast_count := 0
	if not cat_spans.is_empty() and accessories.get("catenary",{}).has("module_mesh"):
		mast_count = _modules(root,track,cat_spans,accessories.catenary.module_mesh,false)
	elif not cat_spans.is_empty():
		mast_count = preload("res://src/core/catenary.gd").new().build(root, track, mast_spacing, mast_mat, wire_mat, cat_spans)
	var fence_posts := 0
	if not fence_spans.is_empty() and accessories.fence.has("module_mesh"):
		fence_posts = _modules(root,track,fence_spans,accessories.fence.module_mesh,true)
	elif not fence_spans.is_empty():
		var fence := preload("res://src/core/fence.gd").new()
		fence.fixed_style = int(accessories.fence.get("style",0))
		fence_posts = fence.build(root,track,fence_spans,fence_mat,fence_rail_mat)

	var stations := []
	if track.seed_value in [TrackPath.DEFAULT, TrackPath.DEFAULT]:
		stations = preload("res://src/core/default_route.gd").stations(root,track)
	return {
		"stations": stations,
		"root": root,
		"materials": mats,
		"stats": {
			"sleepers": count, "masts": mast_count, "fence_posts": fence_posts,
			"sleeper_spacing": sleeper_spacing, "mast_spacing": mast_spacing,
		},
	}

static func sleeper_height(x: float) -> float:
	var prev: Vector2 = SLEEPER_PROFILE[0]
	for p: Vector2 in SLEEPER_PROFILE:
		if absf(x) <= p.x:
			return prev.y if p == prev else lerpf(prev.y, p.y, inverse_lerp(prev.x, p.x, absf(x)))
		prev = p
	return prev.y

# 新Ⅲ型外形：沿枕长放样，顶缘倒角，底部埋入道床。
static func _sleeper_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sections := SLEEPER_PROFILE.duplicate()
	for p: Vector2 in SLEEPER_PROFILE:
		sections.push_front(Vector2(-p.x, p.y))
	var last := PackedVector3Array()
	for p: Vector2 in sections:
		var x := p.x
		var h := p.y
		var w := 0.105 if absf(x) <= 0.34 else 0.119
		var ring := PackedVector3Array([
			Vector3(x,-0.417,-0.15), Vector3(x,h-0.014,-w-0.014),
			Vector3(x,h,-w), Vector3(x,h,w),
			Vector3(x,h-0.014,w+0.014), Vector3(x,-0.417,0.15)])
		if not last.is_empty():
			# 仅在原有倒角带内插值，宽平面保留面法线。
			var faces := PackedVector3Array()
			for j in ring.size():
				var k := (j + 1) % ring.size()
				faces.append((ring[k] - ring[j]).cross(ring[j] - last[j]).normalized())
			for j in ring.size():
				var k := (j + 1) % ring.size()
				var n0 := faces[j]
				var n1 := faces[j]
				if j == 1 or j == 3:
					n0 = n0.lerp(faces[j-1], 0.65).normalized()
					n1 = n1.lerp(faces[j+1], 0.65).normalized()
				for v: Vector3 in [last[j],ring[j],ring[k],last[j],ring[k],last[k]]:
					st.set_normal(n0 if v == last[j] or v == ring[j] else n1)
					st.set_uv(Vector2(v.x, v.z if j == 2 or j == 5 else v.y))
					st.add_vertex(v)
		if is_equal_approx(absf(x), 1.30):
			var cap := ring.duplicate()
			if x > 0:
				cap.reverse()
			st.set_normal(Vector3.RIGHT * signf(x))
			for j in range(1,ring.size()-1):
				for v: Vector3 in [cap[0],cap[j],cap[j+1]]:
					st.set_uv(Vector2(v.z,v.y))
					st.add_vertex(v)
		last = ring
	st.generate_tangents()
	st.index()
	return st.commit()

# 垫板、扣座、螺帽和弯折弹条共享一套近景网格，分段裁剪。
static func _add_ties(root: Node3D, batch: MultiMesh, mat: Material, start: int) -> MultiMeshInstance3D:
	var sleepers := MultiMeshInstance3D.new()
	sleepers.name = "Sleepers" if start == 0 else "Sleepers_%d" % start
	sleepers.multimesh = batch
	sleepers.material_override = mat
	root.add_child(sleepers)
	return sleepers

static func _tie_batch(ties: MultiMesh, start: int, mesh: Mesh, colors: bool) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = colors
	batch.mesh = mesh
	batch.instance_count = mini(TIES_PER_BATCH, ties.instance_count - start)
	for i in batch.instance_count:
		batch.set_instance_transform(i, ties.get_instance_transform(start+i))
		if colors:
			batch.set_instance_color(i, ties.get_instance_color(start+i))
	return batch

static func _tie_shadow_mesh(timber: bool) -> ArrayMesh:
	# 轨枕和两侧扣件共用一个投影批次，不让螺帽、弹条逐个进入级联。
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tie := BoxMesh.new()
	tie.size = Vector3(2.62 if timber else 2.56, 0.18, 0.226)
	st.append_from(tie, 0, Transform3D(Basis.IDENTITY, Vector3(0, -0.293, 0)))
	var pad := BoxMesh.new()
	pad.size = Vector3(0.31, 0.045, 0.14)
	for x in [-RAIL_HALF_GAUGE, RAIL_HALF_GAUGE]:
		st.append_from(pad, 0, Transform3D(Basis.IDENTITY, Vector3(x, -0.165, 0)))
	return st.commit()

static func _add_fasteners(root: Node3D, ties: MultiMesh, mobile: bool) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pad := BoxMesh.new()
	pad.size = Vector3(0.18,0.012,0.20)
	var seat := BoxMesh.new()
	seat.size = Vector3(0.089,0.031,0.15)
	var nut := CylinderMesh.new()
	nut.radial_segments = 6
	nut.rings = 0
	nut.top_radius = 0.025
	nut.bottom_radius = 0.025
	nut.height = 0.044
	var rod := CylinderMesh.new()
	rod.radial_segments = 6
	rod.rings = 0
	rod.top_radius = 0.010
	rod.bottom_radius = 0.010
	rod.cap_top = false
	rod.cap_bottom = false
	for x: float in [-RAIL_HALF_GAUGE, RAIL_HALF_GAUGE]:
		st.append_from(pad,0,Transform3D(Basis.IDENTITY,Vector3(x,-0.181,0)))
		for d: float in [-1.0,1.0]:
			st.append_from(seat,0,Transform3D(Basis.IDENTITY,Vector3(x+d*0.121,-0.1715,0)))
			st.append_from(nut,0,Transform3D(Basis.IDENTITY,Vector3(x+d*0.121,-0.134,0)))
			var path := [Vector3(0.068,-0.148,-0.048),Vector3(0.133,-0.126,-0.046),
				Vector3(0.155,-0.148,0),Vector3(0.133,-0.126,0.046),Vector3(0.068,-0.148,0.048)]
			for i in range(1,path.size()):
				var axis: Vector3 = path[i] - path[i-1]
				var mid: Vector3 = (path[i] + path[i-1]) * 0.5
				axis.x *= d
				rod.height = axis.length() + 0.009
				var rot := Basis(Quaternion(Vector3.UP,axis.normalized()))
				st.append_from(rod,0,Transform3D(rot,Vector3(x+d*mid.x,mid.y,mid.z)))
	var mesh := st.commit()
	mesh.surface_set_material(0,_simple_mat(Color(0.19,0.155,0.135),0.48,0.72))
	for start in range(0,ties.instance_count,TIES_PER_BATCH):
		var clips := MultiMeshInstance3D.new()
		clips.name = "Fasteners_%d" % start
		clips.multimesh = _tie_batch(ties, start, mesh, false)
		if mobile:
			clips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		clips.visibility_range_end = 90.0
		root.add_child(clips)

static func _normalize_tunnel_blocks(raw: Variant, length: float) -> Array:
	var out: Array = []
	if not (raw is Array) or length <= 0.0:
		return out
	for item in (raw as Array):
		var a := 0.0
		var b := 0.0
		if item is Vector2:
			a = (item as Vector2).x
			b = (item as Vector2).y
		elif item is Dictionary:
			a = float((item as Dictionary).get("s0", 0.0))
			b = float((item as Dictionary).get("s1", 0.0))
		else:
			continue
		a = clampf(a, 0.0, length)
		b = minf(b, a + length)
		# 两端各外扩 1.8 m：接触网支柱落在洞门墙前而不是正贴洞口。
		b = minf(b + 1.8, a + length)
		a = maxf(a - 1.8, 0.0)
		if b - a <= 0.2:
			continue
		if b <= length:
			out.append(Vector2(a, b))
		else:
			if length - a > 0.2:
				out.append(Vector2(a, length))
			if b - length > 0.2:
				out.append(Vector2(0.0, b - length))
	out.sort_custom(func(p, q): return p.x < q.x)
	return out

static func _subtract_spans(spans: Array, blocked: Array, length: float) -> Array:
	if blocked.is_empty():
		return spans
	var raw_segs: Array = []
	for raw in spans:
		var a := 0.0
		var b := 0.0
		if raw is Vector2:
			a = clampf((raw as Vector2).x, 0.0, length)
			b = clampf((raw as Vector2).y, a, a + length)
		elif raw is Array and (raw as Array).size() >= 2:
			a = clampf(float((raw as Array)[0]), 0.0, length)
			b = clampf(float((raw as Array)[1]), a, a + length)
		else:
			continue
		if b - a <= 0.2:
			continue
		if b <= length:
			raw_segs.append(Vector2(a, b))
		else:
			if length - a > 0.2:
				raw_segs.append(Vector2(a, length))
			if b - length > 0.2:
				raw_segs.append(Vector2(0.0, b - length))
	var out: Array = []
	for seg in raw_segs:
		var pieces: Array = [seg]
		for blk in blocked:
			var next: Array = []
			for pc in pieces:
				var p: Vector2 = pc
				var q: Vector2 = blk
				if q.y <= p.x or q.x >= p.y:
					next.append(p)
					continue
				if q.x > p.x + 0.05:
					next.append(Vector2(p.x, minf(q.x, p.y)))
				if q.y < p.y - 0.05:
					next.append(Vector2(maxf(q.y, p.x), p.y))
			pieces = next
		for pc in pieces:
			var v: Vector2 = pc
			if v.y - v.x > 0.5:
				out.append(v)
	out.sort_custom(func(p, q): return p.x < q.x)
	return out

static func _simple_mat(albedo: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metallic
	m.roughness = roughness
	return m

static func _build_sweep(track: TrackPath, profile: Array, s_step: float, uv_scale: float) -> ArrayMesh:
	var n := maxi(int(round(track.length / s_step)), 8)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var seg_count := profile.size() - 1
	var edge_normals: Array = []
	var edge_u: Array = []
	var acc := 0.0
	for j in seg_count:
		var e: Vector2 = profile[j + 1] - profile[j]
		edge_normals.append(Vector2(-e.y, e.x).normalized())
		edge_u.append(acc)
		acc += e.length()
	edge_u.append(acc)
	var prev_frame := track.sample_transform(0.0)
	var prev_points: Array = []
	for j in profile.size():
		var pr: Vector2 = profile[j]
		prev_points.append(prev_frame.origin + prev_frame.basis.x * pr.x + prev_frame.basis.y * pr.y)
	for i in range(1, n + 1):
		var s := track.length * float(i) / float(n)
		var fr := track.sample_transform(s)
		var cur_points: Array = []
		for j in profile.size():
			var pr: Vector2 = profile[j]
			cur_points.append(fr.origin + fr.basis.x * pr.x + fr.basis.y * pr.y)
		for j in seg_count:
			var n2: Vector2 = edge_normals[j]
			var n_world := (fr.basis.x * n2.x + fr.basis.y * n2.y).normalized()
			var base := verts.size()
			verts.append(prev_points[j]); verts.append(prev_points[j + 1]); verts.append(cur_points[j]); verts.append(cur_points[j + 1])
			normals.append(n_world); normals.append(n_world); normals.append(n_world); normals.append(n_world)
			var v0 := float(i - 1) * s_step * uv_scale
			var v1 := s * uv_scale
			uvs.append(Vector2(float(edge_u[j]) * uv_scale, v0)); uvs.append(Vector2(float(edge_u[j + 1]) * uv_scale, v0))
			uvs.append(Vector2(float(edge_u[j]) * uv_scale, v1)); uvs.append(Vector2(float(edge_u[j + 1]) * uv_scale, v1))
			indices.append(base); indices.append(base + 2); indices.append(base + 1)
			indices.append(base + 1); indices.append(base + 2); indices.append(base + 3)
		prev_points = cur_points
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

# Cache editable spans by their four Catmull-Rom control points, not by
# mileage: inserting a point must not invalidate every subsequent span.
static func edit_sections(track: TrackPath, opts: Dictionary, previous: Dictionary) -> Dictionary:
	var cache: Dictionary = previous.get("sections",{})
	var shell: Node3D = previous.root if previous.has("sections") else Node3D.new()
	var mats: Dictionary = previous.get("materials",{})
	var next := {}
	var stats := {"sleepers":0,"masts":0,"fence_posts":0,"rebuilt":0}
	var pts := track.control_points
	var n := pts.size()
	var blocks := _normalize_tunnel_blocks(opts.tunnel_spans,track.length)
	var Section = preload("res://src/core/qingling.gd").Section
	for i in n:
		var a := 0.0 if i==0 else track.control_s[i]
		var b := track.length if i==n-1 else track.control_s[i+1]
		if b-a < 0.5:
			continue
		var local := {}
		for key in opts.accessories:
			var config: Dictionary = opts.accessories[key]
			var spans := []
			for interval in _subtract_spans(config.spans,blocks,track.length):
				var lo := maxf(a,interval.x)
				var hi := minf(b,interval.y)
				if hi-lo>0.2:
					spans.append(Vector2(lo-a,hi-a))
			local[key] = config.duplicate()
			local[key].spans = spans
		var signature := [opts.bed_style,opts.sleeper_style,opts.sleeper_spacing,opts.mast_spacing]
		for j in range(i-2,i+4):
			signature.append(pts[posmod(j,n)])
		for key in local:
			signature.append(local[key].enabled)
			for span in local[key].spans:
				signature.append(span.snapped(Vector2.ONE*0.5))
		var part: Dictionary = cache.get(signature,{})
		if part.is_empty():
			var section: TrackPath = Section.new(track,a,b,false)
			var options := opts.duplicate()
			options.accessories = local
			options.tunnel_spans = []
			options.shared_finish = mats
			part = build(section,options)
			mats = part.materials
			shell.add_child(part.root)
			stats.rebuilt += 1
		next[signature] = part
		for key in ["sleepers","masts","fence_posts"]:
			stats[key] += part.stats[key]
	for key in cache:
		if not next.has(key):
			var old: Node3D = cache[key].root
			shell.remove_child(old)
			old.queue_free()
	return {"root":shell,"materials":mats,"sections":next,"stats":stats}

# Registered modules span local X. Fence origin is at the foot; overhead
# modules are centered on rail top and include their own suspension.
static func _modules(parent: Node3D,line: TrackPath,spans: Array,mesh: Mesh,fence: bool) -> int:
	var frames: Array[Transform3D] = []
	var width := maxf(0.5,mesh.get_aabb().size.x)
	for span in spans:
		var n := maxi(1,roundi((span.y-span.x)/width))
		for side in ([-1,1] if fence else [0]):
			for i in n:
				var a := line.point_at(lerpf(span.x,span.y,float(i)/n),4.8*side)
				var b := line.point_at(lerpf(span.x,span.y,float(i+1)/n),4.8*side)
				if a.distance_to(b)<0.01: continue
				var axis := (b-a).normalized()
				var basis := Basis(axis*a.distance_to(b)/width,Vector3.UP,axis.cross(Vector3.UP).normalized())
				frames.append(Transform3D(basis,(a+b)*0.5-basis.x*mesh.get_aabb().get_center().x-Vector3.UP*(TrackPath.BASE_Y if fence else 0.0)))
	var node := MultiMeshInstance3D.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = frames.size()
	for i in frames.size(): batch.set_instance_transform(i,frames[i])
	node.multimesh = batch
	parent.add_child(node)
	return frames.size()



