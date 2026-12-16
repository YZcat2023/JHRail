class_name BirdModelFactory
extends RefCounted
## 写实风格程序化飞鸟模型工厂（平滑着色 + 羽色贴图细节 + 真实尺寸比例）。
## 本地坐标约定：鸟头朝 -Z，双翼沿 ±X，尾羽朝 +Z，上方为 +Y。
## 原型节点：Core、WingL/R + OuterL/R、Tail、LegL/R；长颈涉禽另有 Neck + Head。
## 所有网格实例共享同一份 PBR 羽毛材质与灰阶羽纹贴图，仅顶点色不同。

const UP := Vector3.UP

static var _mat: StandardMaterial3D
static var _eye_mat: StandardMaterial3D
static var _leg_mat: StandardMaterial3D
static var _tex: ImageTexture
static var _nrm: ImageTexture

static func _feather_height(u: float, v: float) -> float:
	# 细长而略错位的羽枝起伏：只做低对比度微纹理，避免“鱼鳞/卡通羽片”感。
	return 0.50 * sin(TAU * (7.0 * u + 0.06 * sin(TAU * 2.0 * v))) + 0.32 * sin(TAU * (3.0 * u + 6.0 * v)) + 0.18 * sin(TAU * (13.0 * u - 2.0 * v))

static func _make_feather_texture() -> ImageTexture:
	if _tex != null:
		return _tex
	var w := 128
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	for y in h:
		var v := float(y) / float(h)
		for x in w:
			var u := float(x) / float(w)
			var val: float = 0.935 + 0.034 * _feather_height(u, v) + 0.016 * sin(TAU * (19.0 * u + 4.0 * v))
			val = clampf(val, 0.82, 1.0)
			img.set_pixel(x, y, Color(val, val * 0.997, val * 0.990))
	_tex = ImageTexture.create_from_image(img)
	return _tex

static func _make_feather_normal() -> ImageTexture:
	if _nrm != null:
		return _nrm
	var w := 128
	var h := 128
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var eps := 1.0 / float(w)
	for y in h:
		var v := float(y) / float(h)
		for x in w:
			var u := float(x) / float(w)
			var dx: float = _feather_height(u + eps, v) - _feather_height(u - eps, v)
			var dy: float = _feather_height(u, v + eps) - _feather_height(u, v - eps)
			var n := Vector3(-dx * 1.10, -dy * 1.10, 1.0).normalized()
			img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	_nrm = ImageTexture.create_from_image(img)
	return _nrm

static func bird_material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.resource_name = "JHRail Bird Feather PBR"
		_mat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
		_mat.albedo_texture = _make_feather_texture()
		_mat.normal_enabled = true
		_mat.normal_texture = _make_feather_normal()
		_mat.normal_scale = 0.62
		_mat.vertex_color_use_as_albedo = true
		_mat.roughness = 0.64
		_mat.metallic = 0.0
		_mat.metallic_specular = 0.38
		_mat.rim_enabled = true
		_mat.rim = 0.10
		_mat.rim_tint = 0.45
		_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
		_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return _mat

static func _eye_material() -> StandardMaterial3D:
	if _eye_mat == null:
		_eye_mat = StandardMaterial3D.new()
		_eye_mat.resource_name = "JHRail Bird Eye Glossy"
		_eye_mat.vertex_color_use_as_albedo = true
		_eye_mat.roughness = 0.06
		_eye_mat.metallic_specular = 0.85
		_eye_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _eye_mat

static func _leg_material() -> StandardMaterial3D:
	if _leg_mat == null:
		_leg_mat = StandardMaterial3D.new()
		_leg_mat.resource_name = "JHRail Bird Legs"
		_leg_mat.vertex_color_use_as_albedo = true
		_leg_mat.roughness = 0.62
		_leg_mat.metallic_specular = 0.30
		_leg_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _leg_mat

static func _begin(flat: bool = false) -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1 if flat else 0)
	return st

static func _commit(st: SurfaceTool, parent: Node3D, node_name: String, shadows: bool, mat: Material = null) -> MeshInstance3D:
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, mat if mat != null else bird_material())
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

# ─────────────────────────────────────────────────────────────── 基本图元（平滑法线由 generate_normals 统一计算）
static func _uv(p: Vector3) -> Vector2:
	return Vector2(p.x * 5.2 + p.z * 1.7 + 0.31, p.y * 5.2 + p.z * 0.9 + 0.17)

static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	if (b - a).cross(c - a).length_squared() < 1e-14:
		return
	st.set_color(col)
	st.set_uv(_uv(a))
	st.add_vertex(a)
	st.set_color(col)
	st.set_uv(_uv(b))
	st.add_vertex(b)
	st.set_color(col)
	st.set_uv(_uv(c))
	st.add_vertex(c)

static func _tri3(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color) -> void:
	if (b - a).cross(c - a).length_squared() < 1e-14:
		return
	st.set_color(ca)
	st.set_uv(_uv(a))
	st.add_vertex(a)
	st.set_color(cb)
	st.set_uv(_uv(b))
	st.add_vertex(b)
	st.set_color(cc)
	st.set_uv(_uv(c))
	st.add_vertex(c)

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_tri(st, a, b, c, col)
	_tri(st, a, c, d, col)

static func _ellipsoid(st: SurfaceTool, center: Vector3, radii: Vector3, top_col: Color, bottom_col: Color = Color(-1, -1, -1, -1), rings: int = 8, segs: int = 14) -> void:
	if bottom_col.a < 0.0:
		bottom_col = top_col
	var pts: Array = []
	for r in range(rings + 1):
		var lat := -PI * 0.5 + PI * float(r) / float(rings)
		var cl := cos(lat)
		var sl := sin(lat)
		for s in segs:
			var lon := TAU * float(s) / float(segs)
			var d := Vector3(cl * cos(lon), sl, cl * sin(lon))
			pts.append(center + d * radii)
	for r in rings:
		for s in segs:
			var s1 := (s + 1) % segs
			var a: Vector3 = pts[r * segs + s]
			var b: Vector3 = pts[r * segs + s1]
			var c: Vector3 = pts[(r + 1) * segs + s]
			var d2: Vector3 = pts[(r + 1) * segs + s1]
			# 外翻绕序 + 背深腹浅的渐变
			var n_ab := ((a + b + c) / 3.0 - center).normalized()
			var t_ab := clampf(0.42 - n_ab.y * 0.58, 0.0, 1.0)
			var col_ab: Color = top_col.lerp(bottom_col, t_ab)
			_tri(st, a, c, b, col_ab)
			var n_bd := ((b + d2 + c) / 3.0 - center).normalized()
			var t_bd := clampf(0.42 - n_bd.y * 0.58, 0.0, 1.0)
			var col_bd: Color = top_col.lerp(bottom_col, t_bd)
			_tri(st, b, c, d2, col_bd)

static func _ring_basis(dir: Vector3) -> Array:
	var d := dir.normalized()
	var ref := Vector3.UP if absf(d.y) < 0.92 else Vector3.RIGHT
	var u := d.cross(ref).normalized()
	var v := d.cross(u).normalized()
	return [d, u, v]

static func _cone(st: SurfaceTool, base: Vector3, dir: Vector3, length: float, radius: float, col: Color, tip_col: Color, sides: int = 8) -> void:
	if length <= 1e-5 or radius <= 1e-5:
		return
	var rb := _ring_basis(dir)
	var d: Vector3 = rb[0]
	var u: Vector3 = rb[1]
	var v: Vector3 = rb[2]
	var tip := base + d * length
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var r0 := u * cos(a0) + v * sin(a0)
		var r1 := u * cos(a1) + v * sin(a1)
		var p0 := base + r0 * radius
		var p1 := base + r1 * radius
		_tri3(st, p0, p1, tip, col, col, tip_col)
		_tri(st, base, p1, p0, col)

static func _segment(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, col_a: Color, col_b: Color, sides: int = 8, caps: bool = true) -> void:
	var dv := b - a
	var length := dv.length()
	if length <= 1e-5:
		return
	var basis := _ring_basis(dv)
	var d: Vector3 = basis[0]
	var u: Vector3 = basis[1]
	var v: Vector3 = basis[2]
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var r0 := u * cos(a0) + v * sin(a0)
		var r1 := u * cos(a1) + v * sin(a1)
		var p0 := a + r0 * ra
		var p1 := a + r1 * ra
		var q0 := b + r0 * rb
		var q1 := b + r1 * rb
		var c_a: Color = col_a.lerp(col_b, 0.33)
		var c_b: Color = col_a.lerp(col_b, 0.67)
		_tri3(st, p0, p1, q0, col_a, c_a, c_a)
		_tri3(st, p1, q1, q0, c_a, col_b, c_b)
	if caps:
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			var r0 := u * cos(a0) + v * sin(a0)
			var r1 := u * cos(a1) + v * sin(a1)
			_tri(st, a, a + r1 * ra, a + r0 * ra, col_a)
			_tri(st, b, b + r0 * rb, b + r1 * rb, col_b)

static func _tube(st: SurfaceTool, pts: Array, radii: Array, cols: Array, sides: int = 10) -> void:
	for i in range(pts.size() - 1):
		_segment(st, pts[i], pts[i + 1], float(radii[i]), float(radii[i + 1]), cols[i], cols[i + 1], sides, i == 0 or i == pts.size() - 2)


# ─────────────────────────────────────────────────────────────── 身体 / 翅膀 / 尾羽
static func _body_col(m: Dictionary, t: float, up: float, back: Color, belly: Color) -> Color:
	var col: Color = belly.lerp(back, smoothstep(-0.30, 0.42, up))
	var feats: Array = m.get("features", [])
	if feats.has("sunbird_red_breast"):
		var rc: Color = m.get("throat_col", Color(0.60, 0.11, 0.11))
		var w: float = smoothstep(0.06, 0.28, t) * (1.0 - smoothstep(0.72, 0.94, t)) * (1.0 - smoothstep(0.16, 0.55, up))
		col = col.lerp(rc, clampf(w, 0.0, 1.0))
	if feats.has("magpie_black_bib") or feats.has("blue_magpie_nape"):
		var bc: Color = m.get("bib_col", m.get("head_col", Color(0.07, 0.085, 0.10)))
		var w2: float = smoothstep(0.02, 0.22, t) * (1.0 - smoothstep(0.58, 0.80, t)) * (1.0 - smoothstep(0.05, 0.42, up))
		col = col.lerp(bc, clampf(w2, 0.0, 1.0))
	var mot: float = 1.0 + 0.040 * sin(t * 37.0 + up * 9.0) * sin(t * 13.0 - up * 17.0)
	return Color(clampf(col.r * mot, 0.0, 1.0), clampf(col.g * mot, 0.0, 1.0), clampf(col.b * mot, 0.0, 1.0))

static func _build_body(st: SurfaceTool, m: Dictionary) -> void:
	var body: Vector3 = m["body"]
	var bw: float = body.x
	var bh: float = body.y
	var bl: float = body.z
	var back: Color = m["back"]
	var belly: Color = m["belly"]
	var steps := 16
	var segs := 20
	var rings: Array = []
	for i in range(steps + 1):
		var t: float = -1.0 + 2.0 * float(i) / float(steps)
		var f: float = pow(maxf(0.0, 1.0 - t * t), 0.42)
		f = maxf(f, 0.035)
		var front_fat: float = 1.0 + 0.09 * smoothstep(0.02, 0.56, t)
		var tail_taper: float = 1.0 - 0.12 * (1.0 - smoothstep(-0.95, -0.35, t))
		var ring: Array = []
		for j in segs:
			var a: float = TAU * float(j) / float(segs)
			var up: float = sin(a)
			var x: float = cos(a) * bw * f * front_fat * tail_taper
			var y: float = up * bh * f * (1.0 + 0.05 * smoothstep(0.1, 0.8, t)) - bh * 0.04 * t
			var z: float = -t * bl
			ring.append(Vector3(x, y, z))
		rings.append(ring)
	for i in steps:
		var t_mid: float = -1.0 + 2.0 * (float(i) + 0.5) / float(steps)
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for j in segs:
			var j1: int = (j + 1) % segs
			var am: float = TAU * (float(j) + 0.5) / float(segs)
			var col: Color = _body_col(m, t_mid, sin(am), back, belly)
			_quad(st, r0[j], r1[j], r1[j1], r0[j1], col)

static func _wing_chord_at(m: Dictionary, t: float) -> float:
	var chord: float = float(m.get("wing_chord", 0.1))
	var ct: float = float(m.get("chord_tip", 0.62))
	return chord * lerpf(1.0, ct, pow(clampf(t, 0.0, 1.0), 1.15))

static func _wing_pt(m: Dictionary, side: float, L: float, t: float, cn: float) -> Vector3:
	var tc: float = clampf(t, 0.0, 1.0)
	var c: float = _wing_chord_at(m, tc)
	var sweep: float = float(m.get("wing_sweep", 0.08))
	var zc: float = c * 0.06 + sweep * L * pow(tc, 1.35)
	var z_le: float = zc - c * 0.52
	var z_te: float = zc + c * 0.48 + c * 0.05 * sin(PI * tc)
	var z: float = lerpf(z_le, z_te, cn)
	var dihedral: float = float(m.get("wing_lift", 0.045))
	var y: float = L * dihedral * tc + c * 0.052 * sin(PI * clampf(cn, 0.0, 1.0)) - c * 0.010 * (1.0 - clampf(cn, 0.0, 1.0))
	if tc > 0.78:
		y -= c * 0.07 * (tc - 0.78) / 0.22
	return Vector3(side * t * L, y, z)

static func _wing_col(m: Dictionary, t: float, cn: float) -> Color:
	var wing: Color = m.get("wing", Color(0.5, 0.5, 0.5))
	var rear: Color = m.get("wing_rear", wing)
	var tipc: Color = m.get("wing_tip", wing)
	var bar: Color = m.get("wing_bar", wing)
	var col: Color = wing.lerp(rear, smoothstep(0.28, 0.60, cn))
	var tip_start: float = float(m.get("wing_tip_start", 0.80))
	col = col.lerp(tipc, smoothstep(tip_start, minf(0.99, tip_start + 0.16), t))
	if bar != wing:
		var bt: Vector2 = m.get("wing_bar_t", Vector2(0.02, 0.36))
		var bc: Vector2 = m.get("wing_bar_c", Vector2(0.10, 0.66))
		var w: float = smoothstep(bt.x - 0.04, bt.x + 0.03, t) * (1.0 - smoothstep(bt.y - 0.03, bt.y + 0.04, t)) * smoothstep(bc.x - 0.05, bc.x + 0.06, cn) * (1.0 - smoothstep(bc.y - 0.06, bc.y + 0.05, cn))
		col = col.lerp(bar, clampf(w, 0.0, 1.0))
	var mot: float = 1.0 + 0.04 * sin(t * 43.0 + cn * 11.0) * sin(t * 17.0 - cn * 29.0)
	return Color(clampf(col.r * mot, 0.0, 1.0), clampf(col.g * mot, 0.0, 1.0), clampf(col.b * mot, 0.0, 1.0))

static func _build_wing_half(st: SurfaceTool, m: Dictionary, side: float, L: float, t0: float, t1: float) -> void:
	var origin := Vector3(side * t0 * L, 0.0, 0.0)
	var ts: Array = []
	var n: int = 4
	for i in n + 1:
		ts.append(lerpf(t0, t1, float(i) / float(n)))
	var cns: Array = [0.0, 0.12, 0.30, 0.55, 0.80, 1.0]
	var grid: Array = []
	for tv in ts:
		var row: Array = []
		for cv in cns:
			row.append(_wing_pt(m, side, L, float(tv), float(cv)) - origin)
		grid.append(row)
	for i in n:
		for j in cns.size() - 1:
			var a: Vector3 = grid[i][j]
			var b: Vector3 = grid[i + 1][j]
			var c: Vector3 = grid[i + 1][j + 1]
			var d: Vector3 = grid[i][j + 1]
			var col: Color = _wing_col(m, (float(ts[i]) + float(ts[i + 1])) * 0.5, (float(cns[j]) + float(cns[j + 1])) * 0.5)
			if side > 0.0:
				_quad(st, a, d, c, b, col)
			else:
				_quad(st, a, b, c, d, col)
	_build_wing_leading_edge(st, m, side, L, t0, t1, origin)

## 翼前缘的圆润厚度：从侧面看不再是一张纸片，也让滑翔姿态更有体积。
static func _build_wing_leading_edge(st: SurfaceTool, m: Dictionary, side: float, L: float, t0: float, t1: float, origin: Vector3) -> void:
	var pts: Array = []
	var radii: Array = []
	var cols: Array = []
	for i in 5:
		var t: float = lerpf(t0, t1, float(i) / 4.0)
		pts.append(_wing_pt(m, side, L, t, 0.055) - origin)
		var c: float = _wing_chord_at(m, t)
		radii.append(c * lerpf(0.050, 0.016, t))
		var base: Color = _wing_col(m, t, 0.06)
		cols.append(Color(base.r * 0.90, base.g * 0.90, base.b * 0.90))
	_tube(st, pts, radii, cols, 8)

static func _build_primaries(st: SurfaceTool, m: Dictionary, side: float, L: float, origin: Vector3) -> void:
	var fingers: int = maxi(4, int(m.get("primaries", 6)))
	var tipc: Color = m.get("wing_tip", m.get("wing", Color(0.5, 0.5, 0.5)))
	var base_c: Color = m.get("wing_rear", m.get("wing", tipc))
	var spread: float = float(m.get("primary_spread", 1.0))
	for i in fingers:
		var q: float = float(i) / float(maxi(1, fingers - 1))
		var tb: float = 0.70 + 0.24 * q
		var cb: float = 0.50 + 0.22 * q
		var tip_t: float = 0.99 + 0.20 * q * spread + 0.05 * sin(PI * q)
		var tip_c: float = 1.22 + 0.26 * (1.0 - q)
		var wb: float = _wing_chord_at(m, 1.0) * 0.115
		var p_base: Vector3 = _wing_pt(m, side, L, tb, cb) - origin + Vector3(0.0, 0.003, 0.0)
		var p_tip: Vector3 = _wing_pt(m, side, L, tip_t, tip_c) - origin + Vector3(0.0, -0.008, 0.0)
		var dirv: Vector3 = (p_tip - p_base).normalized()
		var sidev: Vector3 = dirv.cross(Vector3.UP)
		if sidev.length_squared() < 0.05:
			sidev = Vector3(0.0, 0.0, 1.0)
		sidev = sidev.normalized()
		var p_mid: Vector3 = p_base.lerp(p_tip, 0.55) + Vector3(0.0, 0.012, 0.0)
		var pb: Vector3 = sidev * wb
		var pm: Vector3 = sidev * wb * 0.92
		var col_b: Color = base_c.lerp(tipc, 0.35)
		_tri3(st, p_base - pb, p_mid - pm, p_mid + pm, col_b, col_b, col_b)
		_tri3(st, p_base - pb, p_mid + pm, p_base + pb, col_b, col_b, col_b)
		_tri3(st, p_mid - pm, p_tip, p_mid + pm, col_b, tipc, col_b)

static func _build_tail(st: SurfaceTool, m: Dictionary) -> void:
	var length: float = float(m.get("tail_len", 0.15))
	var width: float = float(m.get("tail_width", 0.10))
	var n: int = maxi(5, int(m.get("feathers", 7)))
	var fork: float = float(m.get("fork", 0.0))
	var graduated: float = float(m.get("graduated", 0.0))
	var base_col: Color = m.get("tail", Color(0.25, 0.25, 0.25))
	var tip_col: Color = m.get("tail_tip", base_col)
	for i in n:
		var t: float = (float(i) + 0.5) / float(n) * 2.0 - 1.0
		var feather_len: float = length * (1.0 - graduated * absf(t) * 0.72)
		if fork > 0.0:
			feather_len *= 1.0 - fork * (1.0 - pow(absf(t), 1.15)) * 0.86
		var rx: float = t * width * 0.16
		var tx: float = t * width * 0.50
		var rw: float = width / float(n) * 0.64
		var tw: float = width / float(n) * 0.46
		var p0 := Vector3(rx - rw, 0.020, 0.0)
		var p1 := Vector3(rx + rw, 0.020, 0.0)
		var mx: float = lerpf(rx, tx, 0.52)
		var mw: float = lerpf(rw, tw, 0.52)
		var p2 := Vector3(mx - mw, 0.030, feather_len * 0.52)
		var p3 := Vector3(mx + mw, 0.030, feather_len * 0.52)
		var p4 := Vector3(tx - tw, 0.010, feather_len)
		var p5 := Vector3(tx + tw, 0.010, feather_len)
		var c_mid: Color = base_col.lerp(tip_col, 0.55)
		_quad(st, p0, p2, p3, p1, base_col)
		_quad(st, p2, p4, p5, p3, c_mid.lerp(tip_col, 0.65))
	var streamers: float = float(m.get("streamers", 0.0))
	if streamers > 0.0:
		for side: float in [-1.0, 1.0]:
			var root := Vector3(side * width * 0.22, 0.014, length * (1.0 - fork * 0.55))
			var mid := Vector3(side * width * 0.44, 0.022, length * 0.90 + streamers * 0.38)
			var tip := Vector3(side * width * 0.64, 0.008, length + streamers)
			var w2: float = width * 0.055
			var p0b: Vector3 = root + Vector3(-w2, 0.0, 0.0)
			var p1b: Vector3 = root + Vector3(w2, 0.0, 0.0)
			var p2b: Vector3 = mid + Vector3(-w2 * 0.8, 0.0, 0.0)
			var p3b: Vector3 = mid + Vector3(w2 * 0.8, 0.0, 0.0)
			_quad(st, p0b, p2b, p3b, p1b, base_col)
			_tri(st, p2b, tip, p3b, tip_col if tip_col != base_col else base_col)

# ─────────────────────────────────────────────────────────────── 眼睛 / 嘴 / 腿
static func _add_eyes(st_eye: SurfaceTool, head_pos: Vector3, hr: float) -> void:
	var ec := Color(0.016, 0.016, 0.020)
	for side: float in [-1.0, 1.0]:
		var ep: Vector3 = head_pos + Vector3(side * hr * 0.79, hr * 0.14, -hr * 0.54)
		_ellipsoid(st_eye, ep, Vector3(hr * 0.112, hr * 0.112, hr * 0.112), ec, ec, 6, 10)

static func _add_bill(st: SurfaceTool, base: Vector3, length: float, radius: float, col: Color, tip_col: Color, curve: float) -> void:
	var seg_n: int = 6 if curve > 0.12 else 1
	var p := base
	for i in seg_n:
		var f0: float = float(i) / float(seg_n)
		var f1: float = float(i + 1) / float(seg_n)
		var fm: float = (f0 + f1) * 0.5
		var ang: float = curve * fm
		var dv := Vector3(0.0, -sin(ang), -cos(ang)).normalized()
		var np: Vector3 = p + dv * (length / float(seg_n))
		var r0: float = radius * (1.0 - 0.78 * f0)
		var r1: float = radius * (1.0 - 0.78 * f1) if i < seg_n - 1 else radius * 0.05
		_segment(st, p, np, r0, maxf(r1, radius * 0.04), col.lerp(tip_col, f0), col.lerp(tip_col, f1), 8, i == 0)
		p = np

static func _leg_mesh(length: float, radius: float, upper_col: Color, lower_col: Color, toe_len: float) -> ArrayMesh:
	var st := _begin()
	var knee := Vector3(0.0, -length * 0.42, -length * 0.05)
	var ankle := Vector3(0.0, -length, 0.0)
	_segment(st, Vector3.ZERO, knee, radius * 1.25, radius, upper_col, upper_col.lerp(lower_col, 0.4), 8, true)
	_segment(st, knee, ankle, radius, radius * 0.86, upper_col.lerp(lower_col, 0.4), lower_col, 8, true)
	var tl: float = maxf(0.03, toe_len)
	for dv: Vector3 in [Vector3(0.0, -0.10, -1.0), Vector3(0.60, -0.10, -0.80), Vector3(-0.60, -0.10, -0.80), Vector3(0.0, -0.08, 0.72)]:
		var d: Vector3 = dv.normalized()
		_cone(st, ankle, d, tl * (0.62 if d.z > 0.2 else 1.0), radius * 0.72, lower_col, lower_col, 6)
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	if mesh.get_surface_count() > 0:
		mesh.surface_set_material(0, _leg_material())
	return mesh

static func _add_legs(root: Node3D, m: Dictionary, attach_y: float, attach_z: float, attach_x: float) -> void:
	var leg_len: float = float(m.get("leg_len", 0.1))
	var leg_r: float = float(m.get("leg_r", 0.012))
	var leg_col: Color = m.get("leg_col", Color(0.14, 0.13, 0.12))
	var foot_col: Color = m.get("foot_col", leg_col)
	var lower_col: Color = foot_col if m.get("features", []).has("egret_yellow_foot") else leg_col.lerp(Color(0.02, 0.02, 0.02, 1.0), 0.20)
	var toe_len: float = clampf(leg_len * 0.26, 0.030, 0.15)
	var mesh := _leg_mesh(leg_len, leg_r, leg_col, lower_col, toe_len)
	for side: float in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.name = "LegR" if side > 0.0 else "LegL"
		pivot.position = Vector3(side * attach_x, attach_y, attach_z)
		root.add_child(pivot)
		var mi := MeshInstance3D.new()
		mi.name = "LegMesh"
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(mi)


# ─────────────────────────────────────────────────────────────── 短颈鸣禽类（按真实比例与自然羽色）
static func _add_short_head(st: SurfaceTool, st_eye: SurfaceTool, m: Dictionary, head_pos: Vector3, belly: Color) -> void:
	var hr: float = float(m.get("head_r", 0.07)) * 0.78
	var head_col: Color = m.get("head_col", Color(0.4, 0.4, 0.4))
	var crown_col: Color = m.get("crown_col", head_col)
	var cs: Vector3 = m.get("crown_size", Vector3(1.0, 0.55, 1.0))
	var features: Array = m.get("features", [])
	_ellipsoid(st, head_pos, Vector3(hr * 0.94, hr * 0.90, hr * 1.06), head_col, head_col.lerp(belly, 0.24), 8, 14)
	_ellipsoid(st, head_pos + Vector3(0.0, hr * 0.41, hr * 0.06), Vector3(hr * cs.x * 0.82, hr * cs.y * 0.58, hr * cs.z * 0.82), crown_col, crown_col, 6, 12)
	if features.has("sparrow_cheek_spot"):
		for side: float in [-1.0, 1.0]:
			_ellipsoid(st, head_pos + Vector3(side * hr * 0.79, -hr * 0.08, hr * 0.02), Vector3(hr * 0.19, hr * 0.30, hr * 0.36), Color(0.86, 0.84, 0.76), Color(0.82, 0.80, 0.72), 5, 10)
			_ellipsoid(st, head_pos + Vector3(side * hr * 0.89, -hr * 0.20, hr * 0.02), Vector3(hr * 0.075, hr * 0.115, hr * 0.135), Color(0.085, 0.075, 0.065), Color(0.085, 0.075, 0.065), 4, 8)
	if features.has("sparrow_bib") or features.has("bulbul_dark_cap") or features.has("magpie_black_bib") or features.has("sunbird_red_breast"):
		var bc: Color = m.get("bib_col", m.get("throat_col", head_col))
		_ellipsoid(st, head_pos + Vector3(0.0, -hr * 0.66, -hr * 0.50), Vector3(hr * 0.56, hr * 0.54, hr * 0.48), bc, bc, 5, 10)
	if features.has("bulbul_white_nape") or features.has("blue_magpie_nape"):
		var wc := Color(0.90, 0.90, 0.86) if features.has("bulbul_white_nape") else Color(0.86, 0.89, 0.93)
		var bw: float = 0.72 if features.has("bulbul_white_nape") else 0.62
		_ellipsoid(st, head_pos + Vector3(0.0, hr * 0.34, hr * 0.62), Vector3(hr * bw, hr * 0.54, hr * 0.42), wc, wc, 5, 10)
		for side: float in [-1.0, 1.0]:
			_ellipsoid(st, head_pos + Vector3(side * hr * 0.60, hr * 0.25, hr * 0.46), Vector3(hr * 0.26, hr * 0.46, hr * 0.40), wc, wc, 5, 10)
	if features.has("swallow_forehead"):
		var fc: Color = m.get("forehead_col", Color(0.63, 0.23, 0.11))
		_ellipsoid(st, head_pos + Vector3(0.0, hr * 0.62, -hr * 0.72), Vector3(hr * 0.56, hr * 0.30, hr * 0.34), fc, fc, 5, 10)
		var tc2: Color = m.get("throat_col", fc)
		_ellipsoid(st, head_pos + Vector3(0.0, -hr * 0.52, -hr * 0.52), Vector3(hr * 0.58, hr * 0.52, hr * 0.44), tc2, tc2, 5, 10)
	_add_eyes(st_eye, head_pos, hr)
	var bill_len: float = float(m.get("bill_len", 0.06))
	var bill_r: float = float(m.get("bill_r", 0.018))
	var bill_col: Color = m.get("bill_col", Color(0.10, 0.10, 0.10))
	var bill_tip: Color = m.get("bill_tip_col", bill_col)
	_add_bill(st, head_pos + Vector3(0.0, -hr * 0.04, -hr * 0.92), bill_len, bill_r, bill_col, bill_tip, float(m.get("bill_curve", 0.03)))
	var crest: float = float(m.get("crest_len", 0.0))
	if crest > 0.0:
		var cc: Color = m.get("crown_col", head_col)
		for k in 3:
			var dv: Vector3 = Vector3(0.18 * (float(k) - 1.0), 0.30, 1.0).normalized()
			_cone(st, head_pos + Vector3(0.0, hr * 0.84, hr * 0.10), dv, crest * (0.85 + 0.15 * float(k)), crest * 0.22, cc, cc, 6)

static func _build_songbird(spec: Dictionary, proto: Node3D, shadows: bool) -> void:
	var m: Dictionary = spec["model"]
	var body: Vector3 = m["body"]
	var bw: float = body.x
	var bh: float = body.y
	var bl: float = body.z
	var belly: Color = m["belly"]
	var back: Color = m["back"]
	var head_col: Color = m.get("head_col", back)
	var st := _begin()
	_build_body(st, m)
	# 颈部过渡体块
	_ellipsoid(st, Vector3(0.0, bh * 0.23, -bl * 0.75), Vector3(bw * 0.66, bh * 0.62, bl * 0.38), head_col.lerp(back, 0.35), belly, 8, 14)
	var head_pos := Vector3(0.0, bh * 0.46, -bl * 0.86)
	var st_eye := _begin()
	_add_short_head(st, st_eye, m, head_pos, belly)
	_commit(st, proto, "Core", shadows)
	_commit(st_eye, proto, "Eyes", false, _eye_material())
	# 双翼
	var span: float = float(m.get("wing_span", 0.24))
	var shoulder_x: float = bw * 0.70
	var each: float = maxf(0.05, span - shoulder_x)
	var inner_len: float = each * 0.48
	for side: float in [-1.0, 1.0]:
		var wing := Node3D.new()
		wing.name = "WingR" if side > 0.0 else "WingL"
		wing.position = Vector3(side * shoulder_x, bh * 0.30, -bl * 0.04)
		proto.add_child(wing)
		var sti := _begin()
		_build_wing_half(sti, m, side, each, 0.0, 0.50)
		_commit(sti, wing, "Inner", shadows)
		var outer := Node3D.new()
		outer.name = "OuterR" if side > 0.0 else "OuterL"
		outer.position = Vector3(side * inner_len, 0.0, 0.0)
		wing.add_child(outer)
		var sto := _begin()
		_build_wing_half(sto, m, side, each, 0.50, 1.0)
		_build_primaries(sto, m, side, each, Vector3(side * inner_len, 0.0, 0.0))
		_commit(sto, outer, "Outer", shadows)
	# 尾
	var tail := Node3D.new()
	tail.name = "Tail"
	tail.position = Vector3(0.0, bh * 0.08, bl * 0.86)
	proto.add_child(tail)
	var stt := _begin()
	var tw: float = float(m.get("tail_width", 0.10))
	_ellipsoid(stt, Vector3(0.0, 0.015, -tw * 0.10), Vector3(maxf(bw * 0.52, tw * 0.30), bh * 0.22, tw * 0.42), m.get("tail", Color(0.25, 0.25, 0.25)), belly, 5, 10)
	_build_tail(stt, m)
	_commit(stt, tail, "Fan", shadows)
	_add_legs(proto, m, -bh * 0.72, 0.01, bw * 0.30)

# ─────────────────────────────────────────────────────────────── 长颈涉禽类（鹤、鹭、天鹅）
static func _neck_points(m: Dictionary) -> Array:
	var length: float = float(m.get("neck_len", 0.5))
	var rise: float = float(m.get("neck_rise", 0.2))
	var s_curve: float = float(m.get("neck_s_curve", 0.0))
	var pts: Array = []
	if s_curve > 0.5:
		# 白鹭飞行时缩颈：向前上方拱起，再把头折回贴近肩背
		pts = [
			Vector3(0.0, 0.0, 0.0),
			Vector3(0.0, length * 0.10, -length * 0.24),
			Vector3(0.0, length * 0.23, -length * 0.44),
			Vector3(0.0, length * 0.36, -length * 0.52),
			Vector3(0.0, length * 0.47, -length * 0.46),
			Vector3(0.0, length * 0.54, -length * 0.34),
			Vector3(0.0, length * 0.56, -length * 0.22),
		]
	else:
		var n: int = 7
		for i in n:
			var s: float = float(i) / float(n - 1)
			var z: float = -length * s
			var y: float = rise * (0.25 * s + 0.75 * pow(s, 1.25)) - 0.06 * rise * sin(PI * s)
			pts.append(Vector3(0.0, y, z))
	return pts

static func _build_long_head(st: SurfaceTool, st_eye: SurfaceTool, m: Dictionary) -> void:
	var hr: float = float(m.get("head_r", 0.09)) * 0.88
	var head_col: Color = m.get("head_col", Color(0.9, 0.9, 0.9))
	var crown_col: Color = m.get("crown_col", head_col)
	var cs: Vector3 = m.get("crown_size", Vector3(0.9, 0.45, 0.9))
	var features: Array = m.get("features", [])
	_ellipsoid(st, Vector3.ZERO, Vector3(hr * 0.92, hr * 0.88, hr * 1.08), head_col, head_col.lerp(Color(0.70, 0.72, 0.72), 0.22), 8, 14)
	if features.has("blackneck_crown"):
		_ellipsoid(st, Vector3(0.0, hr * 0.74, hr * 0.04), Vector3(hr * cs.x * 0.66, hr * cs.y * 0.62, hr * cs.z * 0.62), crown_col, crown_col, 4, 10)
	else:
		_ellipsoid(st, Vector3(0.0, hr * 0.64, hr * 0.06), Vector3(hr * cs.x * 0.82, hr * cs.y * 0.62, hr * cs.z * 0.80), crown_col, crown_col, 5, 12)
	if features.has("nape_white"):
		_ellipsoid(st, Vector3(0.0, hr * 0.18, hr * 0.62), Vector3(hr * 0.70, hr * 0.52, hr * 0.42), Color(0.94, 0.93, 0.89), Color(0.94, 0.93, 0.89), 5, 10)
		for side: float in [-1.0, 1.0]:
			_ellipsoid(st, Vector3(side * hr * 0.58, hr * 0.08, hr * 0.44), Vector3(hr * 0.26, hr * 0.40, hr * 0.42), Color(0.94, 0.93, 0.89), Color(0.94, 0.93, 0.89), 5, 10)
	if features.has("crane_face_blacktrail"):
		for side: float in [-1.0, 1.0]:
			_ellipsoid(st, Vector3(side * hr * 0.70, -hr * 0.16, -hr * 0.18), Vector3(hr * 0.26, hr * 0.40, hr * 0.48), m["neck_col"], m["neck_col"], 5, 10)
	if features.has("blackneck_eye_patch"):
		for side: float in [-1.0, 1.0]:
			_ellipsoid(st, Vector3(side * hr * 0.74, hr * 0.18, hr * 0.10), Vector3(hr * 0.24, hr * 0.30, hr * 0.41), Color(0.90, 0.91, 0.89), Color(0.90, 0.91, 0.89), 5, 10)
	if features.has("egret_plumes"):
		for dv: Vector3 in [Vector3(0.0, 0.22, 1.0), Vector3(0.34, -0.02, 1.0), Vector3(-0.34, -0.02, 1.0)]:
			_cone(st, Vector3(0.0, hr * 0.24, hr * 0.76), dv.normalized(), hr * 2.6, hr * 0.10, head_col, head_col, 6)
	_add_eyes(st_eye, Vector3.ZERO, hr)
	var bill_len: float = float(m.get("bill_len", 0.2))
	var bill_r: float = float(m.get("bill_r", 0.03))
	var bill_col: Color = m.get("bill_col", Color(0.1, 0.1, 0.1))
	var bill_tip: Color = m.get("bill_tip_col", bill_col)
	var base := Vector3(0.0, -hr * 0.06, -hr * 0.93)
	_add_bill(st, base, bill_len, bill_r, bill_col, bill_tip, float(m.get("bill_curve", 0.02)))

static func _build_longbird(spec: Dictionary, proto: Node3D, shadows: bool) -> void:
	var m: Dictionary = spec["model"]
	var body: Vector3 = m["body"]
	var bw: float = body.x
	var bh: float = body.y
	var bl: float = body.z
	var belly: Color = m["belly"]
	var back: Color = m["back"]
	var st := _begin()
	_build_body(st, m)
	_commit(st, proto, "Core", shadows)
	# 长颈 + 头
	var neck := Node3D.new()
	neck.name = "Neck"
	neck.position = Vector3(0.0, bh * 0.30, -bl * 0.80)
	proto.add_child(neck)
	var pts := _neck_points(m)
	var nr: float = float(m.get("neck_radius", 0.07))
	var nc: Color = m.get("neck_col", back)
	var radii: Array = []
	var cols: Array = []
	for i in pts.size():
		var t: float = float(i) / float(pts.size() - 1)
		radii.append(nr * (1.22 - 0.52 * pow(t, 0.8)))
		cols.append(nc.lerp(belly, 0.18 * (1.0 - t)))
	var stn := _begin()
	_tube(stn, pts, radii, cols, 12)
	_ellipsoid(stn, Vector3(0.0, 0.0, 0.02), Vector3(nr * 1.45, nr * 1.32, nr * 1.70), nc, nc.lerp(belly, 0.4), 6, 12)
	_commit(stn, neck, "NeckMesh", shadows)
	var head := Node3D.new()
	head.name = "Head"
	head.position = pts[pts.size() - 1]
	neck.add_child(head)
	var sth := _begin()
	var st_eye := _begin()
	_build_long_head(sth, st_eye, m)
	_commit(sth, head, "HeadMesh", shadows)
	_commit(st_eye, head, "EyeMesh", false, _eye_material())
	# 双翼
	var span: float = float(m.get("wing_span", 1.0))
	var shoulder_x: float = bw * 0.72
	var each: float = maxf(0.08, span - shoulder_x)
	var inner_len: float = each * 0.48
	for side: float in [-1.0, 1.0]:
		var wing := Node3D.new()
		wing.name = "WingR" if side > 0.0 else "WingL"
		wing.position = Vector3(side * shoulder_x, bh * 0.32, -bl * 0.06)
		proto.add_child(wing)
		var sti := _begin()
		_build_wing_half(sti, m, side, each, 0.0, 0.50)
		_commit(sti, wing, "Inner", shadows)
		var outer := Node3D.new()
		outer.name = "OuterR" if side > 0.0 else "OuterL"
		outer.position = Vector3(side * inner_len, 0.0, 0.0)
		wing.add_child(outer)
		var sto := _begin()
		_build_wing_half(sto, m, side, each, 0.50, 1.0)
		_build_primaries(sto, m, side, each, Vector3(side * inner_len, 0.0, 0.0))
		_commit(sto, outer, "Outer", shadows)
	# 尾
	var tail := Node3D.new()
	tail.name = "Tail"
	tail.position = Vector3(0.0, bh * 0.06, bl * 0.86)
	proto.add_child(tail)
	var stt := _begin()
	var tw: float = float(m.get("tail_width", 0.2))
	_ellipsoid(stt, Vector3(0.0, 0.015, -tw * 0.10), Vector3(maxf(bw * 0.50, tw * 0.30), bh * 0.20, tw * 0.42), m.get("tail", Color(0.25, 0.25, 0.25)), belly, 5, 10)
	_build_tail(stt, m)
	_commit(stt, tail, "Fan", shadows)
	# 长腿：挂在身体后下方，飞行时由状态机向后伸展
	_add_legs(proto, m, -bh * 0.55, bl * 0.36, bw * 0.32)

static func _count_triangles(root: Node) -> int:
	var total := 0
	for child in root.get_children():
		if child is MeshInstance3D:
			var m: Mesh = (child as MeshInstance3D).mesh
			if m != null:
				total += int(m.get_faces().size() / 3)
		total += _count_triangles(child)
	return total

static func build_prototype(species_id: String) -> Node3D:
	var spec := BirdCatalog.species(species_id)
	if spec.is_empty():
		return null
	var proto := Node3D.new()
	proto.name = "BirdProto_" + species_id
	var build := String(spec.get("build", "songbird"))
	var shadows := not bool(spec.get("small", false))
	if build == "longbird":
		_build_longbird(spec, proto, shadows)
	else:
		_build_songbird(spec, proto, shadows)
	proto.set_meta("species_id", species_id)
	proto.set_meta("triangles", _count_triangles(proto))
	return proto

static func spawn_instance(species_id: String, prototype: Node3D = null) -> Node3D:
	var proto := prototype if prototype != null else build_prototype(species_id)
	if proto == null:
		return null
	var inst := proto.duplicate() as Node3D
	inst.name = "Bird"
	return inst
