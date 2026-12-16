class_name TunnelGenerator
extends RefCounted
## 自动隧道生成器：在 TerrainField 检测到的高山体区间生成洞门、洞身衬砌与洞内接触网。
## 两种默认洞门样式：
##   - masonry  石砌洞门：风化条石墙面 + 浅色石拱圈 + 压顶/隅石 + 斜顶翼墙（参考图一）
##   - concrete 现浇混凝土洞门：风化模板混凝土墙面 + 壁柱/阶梯女儿墙 + 浅色混凝土拱圈 + 题名石碑（参考图二）
## 所有主材质都使用独立 PBR 贴图（反照率 / OpenGL 法线 / 粗糙度）。

const OPENING_HALF := 2.8
const SPRING_Y := 3.45
const CROWN_Y := 6.25
const FOOT_Y := -1.05
const WALL_HALF := 7.6
const WALL_TOP := 7.35
const PORTAL_DEPTH := 1.4
const TEX_DIR := "res://assets/textures/tunnel/"
const TILE_MASONRY := 3.2
const TILE_TRIM := 2.4
const TILE_CONCRETE := 2.4
const KIND_NAMES := {"masonry": "石砌洞门", "concrete": "混凝土洞门"}


class Geo:
	## 按材质键收集四边形面片，提交时转成带切线（法线贴图所需）的 MeshInstance3D。
	var data: Dictionary = {}

	func _entry(key: String) -> Dictionary:
		if not data.has(key):
			data[key] = {"v": PackedVector3Array(), "n": PackedVector3Array(), "uv": PackedVector2Array(), "idx": PackedInt32Array()}
		return data[key]

	func add_quad_uv(key: String, pts: Array, n: Vector3, uvs: Array) -> void:
		var e := _entry(key)
		var p: Array = [pts[0], pts[1], pts[2], pts[3]]
		var u: Array = [uvs[0], uvs[1], uvs[2], uvs[3]]
		# Godot 正面为顺时针：三角 (0,2,1)/(1,2,3) 的右手法线需与目标法线相反才可见。
		var gn: Vector3 = (p[2] - p[0]).cross(p[1] - p[0])
		if gn.dot(n) > 0.0:
			p = [p[0], p[3], p[2], p[1]]
			u = [u[0], u[3], u[2], u[1]]
		var v_arr: PackedVector3Array = e["v"]
		var n_arr: PackedVector3Array = e["n"]
		var uv_arr: PackedVector2Array = e["uv"]
		var idx_arr: PackedInt32Array = e["idx"]
		var base: int = v_arr.size()
		for i in 4:
			v_arr.append(p[i])
			n_arr.append(n.normalized())
			uv_arr.append(u[i])
		# 四边形按循环顶点 0-1-2-3 拆成 (0,2,1) 与 (0,3,2)，共用对角线 0-2。
		idx_arr.append(base)
		idx_arr.append(base + 2)
		idx_arr.append(base + 1)
		idx_arr.append(base)
		idx_arr.append(base + 3)
		idx_arr.append(base + 2)
		e["v"] = v_arr
		e["n"] = n_arr
		e["uv"] = uv_arr
		e["idx"] = idx_arr

	func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
			u_axis: Vector3, v_axis: Vector3, uv_scale: float, origin: Vector3 = Vector3.ZERO) -> void:
		var uvs: Array = []
		for p in [a, b, c, d]:
			uvs.append(Vector2((p - origin).dot(u_axis), (p - origin).dot(v_axis)) * uv_scale)
		add_quad_uv(key, [a, b, c, d], n, uvs)

	func quad_uv(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3,
			u0: Vector2, u1: Vector2, u2: Vector2, u3: Vector2) -> void:
		add_quad_uv(key, [a, b, c, d], n, [u0, u1, u2, u3])

	func box(key: String, xf: Transform3D, size: Vector3, uv_scale: float, uv_off: Vector2 = Vector2.ZERO) -> void:
		var h := size * 0.5
		var faces := [
			# 局部顶点 + 局部 UV + 局部法线
			[[Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)],
				[Vector2(-h.x, h.y), Vector2(h.x, h.y), Vector2(h.x, -h.y), Vector2(-h.x, -h.y)], Vector3(0, 0, 1)],
			[[Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z)],
				[Vector2(-h.x, h.y), Vector2(h.x, h.y), Vector2(h.x, -h.y), Vector2(-h.x, -h.y)], Vector3(0, 0, -1)],
			[[Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z)],
				[Vector2(-h.z, h.y), Vector2(h.z, h.y), Vector2(h.z, -h.y), Vector2(-h.z, -h.y)], Vector3(1, 0, 0)],
			[[Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z)],
				[Vector2(-h.z, h.y), Vector2(h.z, h.y), Vector2(h.z, -h.y), Vector2(-h.z, -h.y)], Vector3(-1, 0, 0)],
			[[Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z)],
				[Vector2(-h.x, h.z), Vector2(h.x, h.z), Vector2(h.x, -h.z), Vector2(-h.x, -h.z)], Vector3(0, 1, 0)],
			[[Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z)],
				[Vector2(-h.x, -h.z), Vector2(h.x, -h.z), Vector2(h.x, h.z), Vector2(-h.x, h.z)], Vector3(0, -1, 0)],
		]
		for f in faces:
			var src: Array = f[0]
			var src_uv: Array = f[1]
			var ln: Vector3 = f[2]
			var pts: Array = []
			var uvs: Array = []
			for i in 4:
				pts.append(xf * (src[i] as Vector3))
				uvs.append((src_uv[i] as Vector2) * uv_scale + uv_off)
			var world_n := (xf.basis * ln).normalized()
			add_quad_uv(key, pts, world_n, uvs)

	func rod(key: String, a: Vector3, b: Vector3, radius: float, uv_scale: float = 0.5) -> void:
		var axis := b - a
		if axis.length() < 0.001:
			return
		var dir := axis.normalized()
		var ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
		var s1 := dir.cross(ref).normalized()
		var s2 := dir.cross(s1).normalized()
		var corners := [s1 + s2, -s1 + s2, -s1 - s2, s1 - s2]
		for i in 4:
			var c0: Vector3 = corners[i] * radius
			var c1: Vector3 = corners[(i + 1) % 4] * radius
			var n := ((c0 + c1) * 0.5).normalized()
			quad(key, a + c0, a + c1, b + c1, b + c0, n, Vector3.RIGHT, Vector3.UP, uv_scale, a)

	func commit(materials: Dictionary, parent: Node3D, node_name: String) -> Node3D:
		var holder := Node3D.new()
		holder.name = node_name
		parent.add_child(holder)
		for key in data.keys():
			var e: Dictionary = data[key]
			var v_arr: PackedVector3Array = e["v"]
			if v_arr.is_empty():
				continue
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var n_arr: PackedVector3Array = e["n"]
			var uv_arr: PackedVector2Array = e["uv"]
			var idx_arr: PackedInt32Array = e["idx"]
			for vi in idx_arr:
				st.set_normal(n_arr[vi])
				st.set_uv(uv_arr[vi])
				st.add_vertex(v_arr[vi])
			st.generate_tangents()
			var mesh := st.commit()
			if mesh == null:
				continue
			var mi := MeshInstance3D.new()
			mi.name = String(key)
			mi.mesh = mesh
			var mat: Material = materials.get(String(key), null)
			if mat != null:
				mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			holder.add_child(mi)
		return holder


static func _load_tex(file_name: String) -> Texture2D:
	var path := TEX_DIR + file_name
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


static func _load_tex_rel(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


static func _pbr_material(prefix: String, tint: Color, roughness_mul: float,
		normal_scale: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = _load_tex(prefix + "_albedo.png")
	m.normal_enabled = true
	m.normal_texture = _load_tex(prefix + "_normal.png")
	m.normal_scale = normal_scale
	m.roughness = roughness_mul
	m.roughness_texture = _load_tex(prefix + "_rough.png")
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE
	m.metallic = 0.0
	m.metallic_specular = 0.36
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_scale = Vector3(1, 1, 1)
	return m


static func make_materials() -> Dictionary:
	var mats := {}
	var masonry := _pbr_material("masonry", Color(1.0, 0.97, 0.92), 1.0, 1.15)
	PropMeshFactory.attach_grime(masonry)
	mats["masonry_wall"] = masonry
	var trim := _pbr_material("arch_stone", Color(1.0, 0.98, 0.93), 1.0, 1.05)
	PropMeshFactory.attach_grime(trim)
	mats["masonry_trim"] = trim
	var conc := _pbr_material("concrete", Color(0.98, 0.96, 0.92), 1.0, 1.15)
	PropMeshFactory.attach_grime(conc)
	mats["concrete_wall"] = conc
	var conc_light := _pbr_material("concrete_light", Color(1.0, 0.99, 0.96), 1.0, 1.05)
	PropMeshFactory.attach_grime(conc_light)
	mats["concrete_trim"] = conc_light
	# 洞内衬砌：沿用 PBR 法线/粗糙度，压暗反照率，让洞内自然沉入阴影。
	var mason_inner := _pbr_material("masonry", Color(0.36, 0.34, 0.31), 1.0, 1.2)
	mats["masonry_inner"] = mason_inner
	var conc_inner := _pbr_material("concrete", Color(0.32, 0.315, 0.30), 1.0, 1.2)
	mats["concrete_inner"] = conc_inner
	var floor_m := StandardMaterial3D.new()
	floor_m.albedo_color = Color(0.40, 0.38, 0.34)
	floor_m.albedo_texture = _load_tex_rel("res://assets/textures/road/gravel_albedo.png")
	floor_m.normal_enabled = true
	floor_m.normal_texture = _load_tex_rel("res://assets/textures/road/gravel_normal.png")
	floor_m.normal_scale = 0.9
	floor_m.roughness = 1.0
	floor_m.roughness_texture = _load_tex_rel("res://assets/textures/road/gravel_orm.png")
	floor_m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	floor_m.metallic = 0.0
	floor_m.metallic_specular = 0.28
	floor_m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mats["floor"] = floor_m
	var apron_m := floor_m.duplicate() as StandardMaterial3D
	apron_m.albedo_color = Color(0.50, 0.47, 0.41)
	mats["apron"] = apron_m
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.085, 0.082, 0.078)
	dark.roughness = 0.94
	dark.metallic = 0.0
	mats["plaque_dark"] = dark
	var wire := StandardMaterial3D.new()
	wire.albedo_color = Color(0.11, 0.115, 0.12)
	wire.metallic = 0.55
	wire.roughness = 0.48
	mats["wire"] = wire
	for key in ["masonry_wall", "masonry_trim", "concrete_wall", "concrete_trim"]:
		PropMeshFactory.attach_runoff(mats[key])
	return mats


static func build(track: TrackPath, field: TerrainField, options: Dictionary = {}) -> Dictionary:
	var root := Node3D.new()
	root.name = "Tunnels"
	var mats := make_materials()
	var spans: Array = field.tunnel_spans if field != null else []
	var forced_kind := String(options.get("portal_kind", ""))
	var plaque_text := String(options.get("plaque_text", "京沪隧道"))
	var stats := {"tunnels": 0, "portals": 0, "total_length": 0.0, "kinds": {}, "spans": []}
	for i in spans.size():
		var sp: Dictionary = spans[i]
		var kind := forced_kind if forced_kind in ["masonry", "concrete"] else ("masonry" if i % 2 == 0 else "concrete")
		var s0 := float(sp["s0"])
		var s1 := float(sp["s1"])
		var entry_frame := _level_frame(track, s0, true)
		var exit_frame := _level_frame(track, s1, false)
		var pnode := _build_portal(track, field, entry_frame, kind, false, plaque_text, mats)
		root.add_child(pnode)
		var enode := _build_portal(track, field, exit_frame, kind, true, plaque_text, mats)
		root.add_child(enode)
		var tube := _build_tube(track, field, s0, s1, kind, mats)
		root.add_child(tube)
		stats["tunnels"] = int(stats["tunnels"]) + 1
		stats["portals"] = int(stats["portals"]) + 2
		stats["total_length"] = float(stats["total_length"]) + float(sp["length"])
		var kd: Dictionary = stats["kinds"]
		kd[kind] = int(kd.get(kind, 0)) + 1
		(stats["spans"] as Array).append({"s0": s0, "s1": s1, "length": float(sp["length"]), "kind": kind})
	return {"root": root, "stats": stats, "materials": mats}


static func _level_frame(track: TrackPath, s: float, inward_forward: bool) -> Transform3D:
	var fr := track.sample_transform(s)
	var fwd := -fr.basis.z
	if not inward_forward:
		fwd = -fwd
	fwd.y = 0.0
	if fwd.length_squared() < 1e-6:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var b := Basis.looking_at(fwd, Vector3.UP)
	return Transform3D(b, Vector3(fr.origin.x, TrackPath.BASE_Y, fr.origin.z))


static func _arch_y(x: float) -> float:
	return SPRING_Y + sqrt(maxf(OPENING_HALF * OPENING_HALF - x * x, 0.0))


static func _build_portal(_track: TrackPath, _field: TerrainField, frame: Transform3D, kind: String,
		is_exit: bool, plaque_text: String, mats: Dictionary) -> Node3D:
	var geo := Geo.new()
	var masonry := kind == "masonry"
	var wall_key := "masonry_wall" if masonry else "concrete_wall"
	var trim_key := "masonry_trim" if masonry else "concrete_trim"
	var front_scale := 1.0 / (TILE_MASONRY if masonry else TILE_CONCRETE)
	var trim_scale := 1.0 / TILE_TRIM
	var w := OPENING_HALF
	var wh := WALL_HALF
	var top := WALL_TOP
	var depth := PORTAL_DEPTH
	var ux := Vector3.RIGHT
	var vy := Vector3.DOWN

	# --- 正面墙：洞口左右墙垛与拱顶上方墙体 ---
	geo.quad(wall_key, Vector3(-wh, FOOT_Y, 0), Vector3(-w, FOOT_Y, 0), Vector3(-w, top, 0), Vector3(-wh, top, 0),
		Vector3(0, 0, 1), ux, vy, front_scale)
	geo.quad(wall_key, Vector3(w, FOOT_Y, 0), Vector3(wh, FOOT_Y, 0), Vector3(wh, top, 0), Vector3(w, top, 0),
		Vector3(0, 0, 1), ux, vy, front_scale)
	var seg_n := 28
	for i in seg_n:
		var xa := -w + 2.0 * w * float(i) / float(seg_n)
		var xb := -w + 2.0 * w * float(i + 1) / float(seg_n)
		var ya := _arch_y(xa)
		var yb := _arch_y(xb)
		geo.quad(wall_key, Vector3(xa, ya, 0), Vector3(xb, yb, 0), Vector3(xb, top, 0), Vector3(xa, top, 0),
			Vector3(0, 0, 1), ux, vy, front_scale)
	# 背面（朝洞内/山体，厚度闭合）
	geo.quad(wall_key, Vector3(-wh, FOOT_Y, -depth), Vector3(-wh, top, -depth), Vector3(-w, top, -depth), Vector3(-w, FOOT_Y, -depth),
		Vector3(0, 0, -1), ux, vy, front_scale)
	geo.quad(wall_key, Vector3(wh, FOOT_Y, -depth), Vector3(w, FOOT_Y, -depth), Vector3(w, top, -depth), Vector3(wh, top, -depth),
		Vector3(0, 0, -1), ux, vy, front_scale)
	for i in seg_n:
		var xa2 := -w + 2.0 * w * float(i) / float(seg_n)
		var xb2 := -w + 2.0 * w * float(i + 1) / float(seg_n)
		var ya2 := _arch_y(xa2)
		var yb2 := _arch_y(xb2)
		geo.quad(wall_key, Vector3(xa2, ya2, -depth), Vector3(xa2, top, -depth), Vector3(xb2, top, -depth), Vector3(xb2, yb2, -depth),
			Vector3(0, 0, -1), ux, vy, front_scale)
	# 墙顶与外侧封边
	geo.quad(wall_key, Vector3(-wh, top, -depth), Vector3(-wh, top, 0), Vector3(wh, top, 0), Vector3(wh, top, -depth),
		Vector3(0, 1, 0), ux, Vector3(0, 0, -1), front_scale)
	geo.quad(wall_key, Vector3(-wh, FOOT_Y, 0), Vector3(-wh, FOOT_Y, -depth), Vector3(-wh, top, -depth), Vector3(-wh, top, 0),
		Vector3(-1, 0, 0), Vector3(0, 0, 1), vy, front_scale)
	geo.quad(wall_key, Vector3(wh, FOOT_Y, -depth), Vector3(wh, FOOT_Y, 0), Vector3(wh, top, 0), Vector3(wh, top, -depth),
		Vector3(1, 0, 0), Vector3(0, 0, -1), vy, front_scale)

	# --- 洞口内壁（拱腹与两侧直墙）---
	var arch_n := 28
	var reveal_uv_scale := 1.0 / (TILE_MASONRY if masonry else TILE_CONCRETE)
	var arc_len := 0.0
	for i in arch_n:
		var a := PI * float(i) / float(arch_n)
		var b := PI * float(i + 1) / float(arch_n)
		var x0 := cos(a) * w
		var y0 := SPRING_Y + sin(a) * w
		var x1 := cos(b) * w
		var y1 := SPRING_Y + sin(b) * w
		var mid := (a + b) * 0.5
		var n := Vector3(-cos(mid), -sin(mid), 0)
		var seg_len := (b - a) * w
		geo.quad_uv(wall_key,
			Vector3(x0, y0, 0), Vector3(x1, y1, 0), Vector3(x1, y1, -depth), Vector3(x0, y0, -depth), n,
			Vector2(arc_len, 0) * reveal_uv_scale, Vector2(arc_len + seg_len, 0) * reveal_uv_scale,
			Vector2(arc_len + seg_len, depth) * reveal_uv_scale, Vector2(arc_len, depth) * reveal_uv_scale)
		arc_len += seg_len
	geo.quad(wall_key, Vector3(-w, FOOT_Y, 0), Vector3(-w, SPRING_Y, 0), Vector3(-w, SPRING_Y, -depth), Vector3(-w, FOOT_Y, -depth),
		Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3.DOWN, reveal_uv_scale)
	geo.quad(wall_key, Vector3(w, FOOT_Y, -depth), Vector3(w, SPRING_Y, -depth), Vector3(w, SPRING_Y, 0), Vector3(w, FOOT_Y, 0),
		Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3.DOWN, reveal_uv_scale)

	# --- 拱圈（浅色条石 / 浅色混凝土预制块）---
	var ring_w := 0.64 if masonry else 0.56
	var ring_proj := 0.20 if masonry else 0.13
	var ring_n := 15 if masonry else 13
	for i in ring_n:
		var gap := 0.010 if masonry else 0.006
		var a := PI * float(i) / float(ring_n) + gap
		var b := PI * float(i + 1) / float(ring_n) - gap
		var r_in := w
		var r_out := w + ring_w + (0.025 if masonry and i % 2 == 1 else 0.0)
		var zf := ring_proj + (0.012 if masonry and i % 3 == 0 else 0.0)
		var p_in_a := Vector3(cos(a) * r_in, SPRING_Y + sin(a) * r_in, 0)
		var p_in_b := Vector3(cos(b) * r_in, SPRING_Y + sin(b) * r_in, 0)
		var p_out_a := Vector3(cos(a) * r_out, SPRING_Y + sin(a) * r_out, 0)
		var p_out_b := Vector3(cos(b) * r_out, SPRING_Y + sin(b) * r_out, 0)
		# 正面
		geo.quad(trim_key, p_in_a + Vector3(0, 0, zf), p_in_b + Vector3(0, 0, zf),
			p_out_b + Vector3(0, 0, zf), p_out_a + Vector3(0, 0, zf), Vector3(0, 0, 1), ux, vy, trim_scale)
		# 外弧面与内弧面
		var mid := (a + b) * 0.5
		var radial := Vector3(cos(mid), sin(mid), 0)
		geo.quad(trim_key, p_out_a, p_out_b, p_out_b + Vector3(0, 0, zf), p_out_a + Vector3(0, 0, zf),
			radial, Vector3(-sin(mid), cos(mid), 0), Vector3(0, 0, -1), trim_scale)
		geo.quad(trim_key, p_in_a, p_in_a + Vector3(0, 0, zf), p_in_b + Vector3(0, 0, zf), p_in_b,
			-radial, Vector3(-sin(mid), cos(mid), 0), Vector3(0, 0, -1), trim_scale)
		# 两侧接缝面
		var side_a := Vector3(-sin(a), cos(a), 0)
		geo.quad(trim_key, p_in_a, p_out_a, p_out_a + Vector3(0, 0, zf), p_in_a + Vector3(0, 0, zf),
			-side_a, Vector3(cos(a), sin(a), 0), Vector3(0, 0, -1), trim_scale)
		var side_b := Vector3(-sin(b), cos(b), 0)
		geo.quad(trim_key, p_in_b, p_in_b + Vector3(0, 0, zf), p_out_b + Vector3(0, 0, zf), p_out_b,
			side_b, Vector3(cos(b), sin(b), 0), Vector3(0, 0, -1), trim_scale)

	# 拱脚两侧门框石（竖直）
	if masonry:
		var jamb_rows := 7
		var row_h := (SPRING_Y - FOOT_Y) / float(jamb_rows)
		for side in [-1.0, 1.0]:
			for r in jamb_rows:
				var y0 := FOOT_Y + float(r) * row_h + 0.008
				var y1 := FOOT_Y + float(r + 1) * row_h - 0.008
				var jw := ring_w + (0.02 if r % 2 == 0 else 0.0)
				var cx := float(side) * (w + jw * 0.5)
				var zf := ring_proj + 0.006
				geo.box(trim_key, Transform3D(Basis.IDENTITY, Vector3(cx, (y0 + y1) * 0.5, zf * 0.5)),
					Vector3(jw, y1 - y0, zf + 0.04), trim_scale)
	else:
		for side in [-1.0, 1.0]:
			var cx := float(side) * (w + ring_w * 0.5)
			geo.box(trim_key, Transform3D(Basis.IDENTITY, Vector3(cx, (FOOT_Y + SPRING_Y) * 0.5, ring_proj * 0.5)),
				Vector3(ring_w, SPRING_Y - FOOT_Y, ring_proj + 0.04), trim_scale)

	if masonry:
		_build_masonry_details(geo, wall_key, trim_key, front_scale, trim_scale)
	else:
		_build_concrete_details(geo, wall_key, trim_key, front_scale, trim_scale)

	# 洞口前碎石裙板：略低于轨旁整平地面，只在洞口处地形网格断口露出来时遮住天空。
	var apron_half := wh + 2.6
	geo.quad("apron", Vector3(-apron_half, -0.785, 5.8), Vector3(apron_half, -0.785, 5.8),
		Vector3(apron_half, -0.785, -0.6), Vector3(-apron_half, -0.785, -0.6),
		Vector3.UP, ux, Vector3(0, 0, -1), 1.0 / 1.85)

	var node := Node3D.new()
	node.name = "Portal_%s%s" % [kind, "_exit" if is_exit else "_entry"]
	node.transform = frame
	var holder := geo.commit(mats, node, "PortalMesh")

	if not masonry:
		_add_plaque_text(node, plaque_text, trim_key, trim_scale, geo, holder, mats)
	return node


static func _build_masonry_details(geo: Geo, wall_key: String, trim_key: String,
		front_scale: float, trim_scale: float) -> void:
	var wh := WALL_HALF
	var top := WALL_TOP
	# 压顶条石与檐口线脚
	geo.box(trim_key, Transform3D(Basis.IDENTITY, Vector3(0, top + 0.14, -0.10)),
		Vector3(wh * 2.0 + 0.36, 0.32, PORTAL_DEPTH + 0.34), trim_scale)
	geo.box(trim_key, Transform3D(Basis.IDENTITY, Vector3(0, top - 0.30, 0.10)),
		Vector3(wh * 2.0 + 0.16, 0.20, 0.24), trim_scale)
	# 拱顶拱心石
	geo.box(trim_key, Transform3D(Basis.IDENTITY, Vector3(0, CROWN_Y + 0.36, 0.14)),
		Vector3(0.52, 0.58, 0.26), trim_scale)
	# 两侧隅石（石砌墙角交替长短块）
	for side in [-1.0, 1.0]:
		var y := FOOT_Y + 0.3
		var row := 0
		while y < top - 0.55:
			var h := 0.48 if row % 2 == 0 else 0.40
			var len_x := 0.62 if row % 2 == 0 else 0.40
			var cx := float(side) * (wh - len_x * 0.5 + 0.03)
			geo.box(trim_key, Transform3D(Basis.IDENTITY, Vector3(cx, y + h * 0.5, 0.075)),
				Vector3(len_x, h - 0.018, 0.20), trim_scale)
			y += h
			row += 1
	# 两侧斜顶翼墙（石砌挡墙，向山体后收）
	for side in [-1.0, 1.0]:
		_wing_wall(geo, wall_key, side, wh, wh + 5.4, FOOT_Y - 0.25, top - 0.42, top - 2.55,
			-0.22, -1.85, 1.05, front_scale)


static func _build_concrete_details(geo: Geo, wall_key: String, trim_key: String,
		front_scale: float, trim_scale: float) -> void:
	var wh := WALL_HALF
	var top := WALL_TOP
	# 壁柱与阶梯女儿墙：内侧两柱较高，角柱略低，柱顶带压顶帽。
	var piers := [
		[-(OPENING_HALF + 1.55), 0.60, top + 0.58],
		[(OPENING_HALF + 1.55), 0.60, top + 0.58],
		[-(wh - 0.42), 0.80, top + 0.34],
		[(wh - 0.42), 0.80, top + 0.34],
	]
	for p in piers:
		var px := float(p[0])
		var pw := float(p[1])
		var ph := float(p[2])
		geo.box(wall_key, Transform3D(Basis.IDENTITY, Vector3(px, (FOOT_Y + ph) * 0.5, 0.10)),
			Vector3(pw, ph - FOOT_Y, 0.74), front_scale)
		# 柱顶压顶帽（浅色混凝土）
		geo.box(trim_key, Transform3D(Basis.IDENTITY, Vector3(px, ph + 0.10, 0.10)),
			Vector3(pw + 0.20, 0.20, 0.90), trim_scale)
	# 檐口/压顶连续线脚
	geo.box(trim_key, Transform3D(Basis.IDENTITY, Vector3(0, top + 0.05, 0.06)),
		Vector3(wh * 2.0 + 0.10, 0.16, 0.52), trim_scale)
	# 两侧斜顶现浇混凝土翼墙
	for side in [-1.0, 1.0]:
		_wing_wall(geo, wall_key, side, wh, wh + 6.2, FOOT_Y - 0.25, top - 0.10, top - 2.35,
			-0.18, -2.05, 1.10, front_scale)


static func _wing_wall(geo: Geo, key: String, side: float, x_in: float, x_out: float,
		y_base: float, y_top_in: float, y_top_out: float,
		z_front_in: float, z_front_out: float, thick: float, uv_scale: float) -> void:
	var xi := side * x_in
	var xo := side * x_out
	var nt := Vector3(0, 0, 1)
	var ux := Vector3.RIGHT
	var vy := Vector3.DOWN
	# 正面
	geo.quad(key, Vector3(xi, y_base, z_front_in), Vector3(xo, y_base, z_front_out),
		Vector3(xo, y_top_out, z_front_out), Vector3(xi, y_top_in, z_front_in),
		nt, ux, vy, uv_scale)
	# 顶面
	geo.quad(key, Vector3(xi, y_top_in, z_front_in), Vector3(xo, y_top_out, z_front_out),
		Vector3(xo, y_top_out, z_front_out - thick), Vector3(xi, y_top_in, z_front_in - thick),
		Vector3.UP, ux, Vector3(0, 0, -1), uv_scale)
	# 外端面
	var ns := Vector3(side, 0, 0)
	geo.quad(key, Vector3(xo, y_base, z_front_out), Vector3(xo, y_base, z_front_out - thick),
		Vector3(xo, y_top_out, z_front_out - thick), Vector3(xo, y_top_out, z_front_out),
		ns, Vector3(0, 0, 1), vy, uv_scale)
	# 背面
	geo.quad(key, Vector3(xi, y_base, z_front_in - thick), Vector3(xi, y_top_in, z_front_in - thick),
		Vector3(xo, y_top_out, z_front_out - thick), Vector3(xo, y_base, z_front_out - thick),
		Vector3(0, 0, -1), ux, vy, uv_scale)
	# 顶面压顶条（薄板，略挑出）
	var cap_t := 0.16
	var cap_w := 0.12
	geo.quad(key, Vector3(xi, y_top_in + cap_t, z_front_in + cap_w), Vector3(xo, y_top_out + cap_t, z_front_out + cap_w),
		Vector3(xo, y_top_out + cap_t, z_front_out - thick - cap_w), Vector3(xi, y_top_in + cap_t, z_front_in - thick - cap_w),
		Vector3.UP, ux, Vector3(0, 0, -1), uv_scale)
	geo.quad(key, Vector3(xi, y_top_in, z_front_in), Vector3(xo, y_top_out, z_front_out),
		Vector3(xo, y_top_out + cap_t, z_front_out + cap_w), Vector3(xi, y_top_in + cap_t, z_front_in + cap_w),
		nt, ux, vy, uv_scale)


static func _add_plaque_text(parent: Node3D, text_value: String, trim_key: String, trim_scale: float,
		_geo: Geo, _holder: Node3D, mats: Dictionary) -> void:
	# 题名石碑：浅色混凝土板 + 深色凹槽边 + 立体字。
	var slab := Geo.new()
	var px := 0.0
	var py := 7.07
	slab.box(trim_key, Transform3D(Basis.IDENTITY, Vector3(px, py, 0.15)), Vector3(2.92, 0.46, 0.20), trim_scale)
	slab.box("plaque_dark", Transform3D(Basis.IDENTITY, Vector3(px, py, 0.245)), Vector3(2.62, 0.31, 0.030), 1.0)
	slab.commit(mats, parent, "PlaqueMesh")
	if text_value.strip_edges() == "":
		return
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Noto Serif SC", "Source Han Serif SC", "SimSun", "Microsoft YaHei UI", "Noto Sans SC", "sans-serif"])
	font.font_weight = 700
	var lbl := Label3D.new()
	lbl.name = "PlaqueText"
	lbl.text = text_value
	lbl.font = font
	lbl.font_size = 96
	lbl.pixel_size = 0.0034
	lbl.modulate = Color(0.82, 0.77, 0.62)
	lbl.outline_size = 0
	lbl.shaded = true
	lbl.double_sided = false
	lbl.no_depth_test = false
	lbl.position = Vector3(px, py - 0.005, 0.272)
	lbl.rotation = Vector3.ZERO
	parent.add_child(lbl)


static func _ring_point(frame: Transform3D, x: float, y: float) -> Vector3:
	return frame.origin + frame.basis.x * x + Vector3.UP * y


static func _cross_profile() -> Array:
	# 返回 [x, y, nx, ny, cumulative_length]
	var out: Array = []
	var w := OPENING_HALF
	var arc_n := 22
	var acc := 0.0
	out.append([-w, -0.78, 1.0, 0.0, 0.0])
	acc += SPRING_Y - (-0.78)
	out.append([-w, SPRING_Y, 1.0, 0.0, acc])
	for i in arc_n:
		var a := PI - PI * float(i) / float(arc_n)
		var x := cos(a) * w
		var y := SPRING_Y + sin(a) * w
		var nx := -cos(a)
		var ny := -sin(a)
		if i > 0:
			acc += (PI / float(arc_n)) * w
		out.append([x, y, nx, ny, acc])
	acc += SPRING_Y - (-0.78)
	out.append([w, SPRING_Y, -1.0, 0.0, acc])
	out.append([w, -0.78, -1.0, 0.0, acc])
	return out


static func _build_tube(track: TrackPath, _field: TerrainField, s0: float, s1: float,
		kind: String, mats: Dictionary) -> Node3D:
	var geo := Geo.new()
	var length := s1 - s0
	var n := maxi(2, int(ceil(length / 3.0)))
	var inner_key := "masonry_inner" if kind == "masonry" else "concrete_inner"
	var uv_scale := 1.0 / (TILE_MASONRY if kind == "masonry" else TILE_CONCRETE)
	var profile := _cross_profile()
	# 按里程生成逐环顶点，再连成内表面
	var rings: Array = []
	var frames: Array = []
	for i in n + 1:
		var s := s0 + length * float(i) / float(n)
		var fr := track.sample_transform(s)
		var fwd := (-fr.basis.z)
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length_squared() > 1e-6 else Vector3.FORWARD
		var basis := Basis.looking_at(fwd, Vector3.UP)
		var frame := Transform3D(basis, Vector3(fr.origin.x, TrackPath.BASE_Y, fr.origin.z))
		frames.append(frame)
		var ring: Array = []
		for pt in profile:
			var p := frame.origin + frame.basis.x * float(pt[0]) + Vector3.UP * float(pt[1])
			ring.append(p)
		rings.append(ring)
	for i in n:
		var s_a := s0 + length * float(i) / float(n)
		var s_b := s0 + length * float(i + 1) / float(n)
		var fa: Transform3D = frames[i]
		var fb: Transform3D = frames[i + 1]
		for j in profile.size() - 1:
			var pa: Array = profile[j]
			var pb: Array = profile[j + 1]
			var na_a := fa.basis.x * float(pa[2]) + Vector3.UP * float(pa[3])
			var na_b := fa.basis.x * float(pb[2]) + Vector3.UP * float(pb[3])
			var nb_a := fb.basis.x * float(pa[2]) + Vector3.UP * float(pa[3])
			var nb_b := fb.basis.x * float(pb[2]) + Vector3.UP * float(pb[3])
			var p0: Vector3 = (rings[i] as Array)[j]
			var p1: Vector3 = (rings[i] as Array)[j + 1]
			var p2: Vector3 = (rings[i + 1] as Array)[j + 1]
			var p3: Vector3 = (rings[i + 1] as Array)[j]
			var n_avg := (na_a + na_b + nb_a + nb_b).normalized()
			# 分别写入每个顶点的法线，用两个三角面拼一个四边形
			var u0 := float(pa[4]) * uv_scale
			var u1 := float(pb[4]) * uv_scale
			var v0 := s_a * uv_scale
			var v1 := s_b * uv_scale
			_add_tube_tri(geo, inner_key, p0, p1, p2, na_a, na_b, nb_b, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), n_avg)
			_add_tube_tri(geo, inner_key, p0, p2, p3, na_a, nb_b, nb_a, Vector2(u0, v0), Vector2(u1, v1), Vector2(u0, v1), n_avg)
		# 洞内地面（遮住地形断口下方的空隙）
		var w_floor := OPENING_HALF + 0.35
		var y_floor := -0.80
		var f0 := Vector3(fa.origin.x - fa.basis.x.x * w_floor, fa.origin.y + y_floor, fa.origin.z - fa.basis.x.z * w_floor)
		var f1 := Vector3(fa.origin.x + fa.basis.x.x * w_floor, fa.origin.y + y_floor, fa.origin.z + fa.basis.x.z * w_floor)
		var f2 := Vector3(fb.origin.x + fb.basis.x.x * w_floor, fb.origin.y + y_floor, fb.origin.z + fb.basis.x.z * w_floor)
		var f3 := Vector3(fb.origin.x - fb.basis.x.x * w_floor, fb.origin.y + y_floor, fb.origin.z - fb.basis.x.z * w_floor)
		var floor_uv := 1.0 / 1.85
		var u_w := (w_floor * 2.0) * floor_uv
		geo.quad_uv("floor", f0, f1, f2, f3, Vector3.UP,
			Vector2(0, s_a * floor_uv), Vector2(u_w, s_a * floor_uv),
			Vector2(u_w, s_b * floor_uv), Vector2(0, s_b * floor_uv))

	# 洞内刚性接触网：接触线 + 吊柱（每 18 m）与洞顶支撑
	var wire_y := 6.0
	var wire_step := 6.0
	var wn := maxi(2, int(ceil(length / wire_step)))
	var prev_pt := Vector3.ZERO
	for i in wn + 1:
		var s := s0 + length * float(i) / float(wn)
		var fr := track.sample_transform(s)
		var fwd := -fr.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length_squared() > 1e-6 else Vector3.FORWARD
		var basis := Basis.looking_at(fwd, Vector3.UP)
		var origin := Vector3(fr.origin.x, TrackPath.BASE_Y, fr.origin.z)
		var stagger := 0.14 if i % 2 == 0 else -0.14
		var pt := origin + basis.x * stagger + Vector3.UP * wire_y
		if i > 0:
			geo.rod("wire", prev_pt, pt, 0.014)
		prev_pt = pt
	# 吊柱/支撑
	var sup_n := maxi(1, int(floor(length / 18.0)))
	for i in sup_n + 1:
		var s := s0 + minf(length, float(i) * length / float(maxi(sup_n, 1)))
		var fr := track.sample_transform(s)
		var fwd := -fr.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length_squared() > 1e-6 else Vector3.FORWARD
		var basis := Basis.looking_at(fwd, Vector3.UP)
		var origin := Vector3(fr.origin.x, TrackPath.BASE_Y, fr.origin.z)
		var ceil_pt := origin + Vector3.UP * (CROWN_Y - 0.02)
		var wire_pt := origin + Vector3.UP * wire_y
		geo.rod("wire", wire_pt, ceil_pt, 0.022)
		geo.box("wire", Transform3D(basis, ceil_pt + Vector3.UP * -0.05), Vector3(0.55, 0.10, 0.10), 0.5)
	return _commit_tube(geo, mats)


static func _add_tube_tri(geo: Geo, key: String, p0: Vector3, p1: Vector3, p2: Vector3,
		n0: Vector3, n1: Vector3, n2: Vector3, uv0: Vector2, uv1: Vector2, uv2: Vector2, n_hint: Vector3) -> void:
	var e := geo._entry(key)
	var v_arr: PackedVector3Array = e["v"]
	var n_arr: PackedVector3Array = e["n"]
	var uv_arr: PackedVector2Array = e["uv"]
	var idx: PackedInt32Array = e["idx"]
	var base: int = v_arr.size()
	for p in [p0, p1, p2]:
		v_arr.append(p)
	n_arr.append(n0.normalized())
	n_arr.append(n1.normalized())
	n_arr.append(n2.normalized())
	uv_arr.append(uv0)
	uv_arr.append(uv1)
	uv_arr.append(uv2)
	# 正面为顺时针：右手法线与目标法线相反时可见。
	var cross0 := (p1 - p0).cross(p2 - p0)
	if cross0.dot(n_hint) < 0.0:
		idx.append(base); idx.append(base + 1); idx.append(base + 2)
	else:
		idx.append(base); idx.append(base + 2); idx.append(base + 1)
	e["v"] = v_arr
	e["n"] = n_arr
	e["uv"] = uv_arr
	e["idx"] = idx


static func _commit_tube(geo: Geo, mats: Dictionary) -> Node3D:
	var holder := Node3D.new()
	holder.name = "Tube"
	geo.commit(mats, holder, "TubeMesh")
	return holder
