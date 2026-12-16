extends RefCounted
## 千禧年老建筑几何工具箱：盒体 / 圆柱 / 圆弧墙 / 棱锥 / 球体 + 窗、空调、栏杆、灯。
## 所有表面写入 metres UV（供 PBR 着色器做纹理与面砖分缝），玻璃用 UV2.x 携带房间号。

const FACADE_SHADER := preload("res://plugins/millennium_buildings/facade.gdshader")
const GLASS_SHADER := preload("res://plugins/millennium_buildings/glass.gdshader")
const CURTAIN_SHADER := preload("res://plugins/millennium_buildings/curtain.gdshader")
const TEX_BUILD := "res://assets/textures/buildings/"
const TEX_CONC := "res://assets/textures/concrete/"
const TEX_WEATHER := "res://assets/textures/weather/"
const FINISH := {"plaster": 0, "tile": 1, "tile_fine": 2, "brick": 3, "concrete": 4, "pebble": 5, "metal": 6, "paint": 7}
const KEYS := ["plaster", "tile", "tile_fine", "brick", "concrete", "pebble", "metal", "paint", "glass", "curtain", "lamp"]

var groups := {}
var used := {}
var cube := BoxMesh.new().get_mesh_arrays()
var sphere_arrays: Array
var room := 0
var rng := RandomNumberGenerator.new()

func make_materials(spec: Dictionary) -> Dictionary:
	var mats := {}
	var plaster_tex: Texture2D = load(TEX_BUILD + "clay_plaster_Diffuse_1k.jpg")
	var plaster_nor: Texture2D = load(TEX_BUILD + "clay_plaster_nor_gl_1k.jpg")
	var brick_tex: Texture2D = load(TEX_BUILD + "brick_wall_001_Diffuse_1k.jpg")
	var brick_nor: Texture2D = load(TEX_BUILD + "brick_wall_001_nor_gl_1k.jpg")
	var concrete_tex: Texture2D = load(TEX_CONC + "concrete_albedo.png")
	var concrete_nor: Texture2D = load(TEX_CONC + "concrete_normal.png")
	var dirt_tex: Texture2D = load(TEX_WEATHER + "grime_mask.png")
	for key in FINISH:
		var sm := ShaderMaterial.new()
		sm.shader = FACADE_SHADER
		sm.set_shader_parameter("finish", int(FINISH[key]))
		sm.set_shader_parameter("age", float(spec.get("age", 0.8)))
		sm.set_shader_parameter("plaster_tex", plaster_tex)
		sm.set_shader_parameter("plaster_nor", plaster_nor)
		sm.set_shader_parameter("brick_tex", brick_tex)
		sm.set_shader_parameter("brick_nor", brick_nor)
		sm.set_shader_parameter("concrete_tex", concrete_tex)
		sm.set_shader_parameter("concrete_nor", concrete_nor)
		sm.set_shader_parameter("dirt_tex", dirt_tex)
		if key == "tile":
			sm.set_shader_parameter("tile_sx", 0.24)
			sm.set_shader_parameter("tile_sy", 0.06)
		elif key == "tile_fine":
			sm.set_shader_parameter("tile_sx", 0.11)
			sm.set_shader_parameter("tile_sy", 0.11)
		mats[key] = sm
	var gl := ShaderMaterial.new()
	gl.shader = GLASS_SHADER
	gl.set_shader_parameter("lit", float(spec.get("lit", 0.55)))
	gl.set_shader_parameter("curtain_amt", float(spec.get("curtain", 0.42)))
	gl.set_shader_parameter("reflect", float(spec.get("reflect", 0.12)))
	mats["glass"] = gl
	var cu := ShaderMaterial.new()
	cu.shader = CURTAIN_SHADER
	cu.set_shader_parameter("lit", float(spec.get("curtain_lit", 0.30)))
	cu.set_shader_parameter("age", float(spec.get("curtain_age", 0.35)))
	cu.set_shader_parameter("dirt_tex", dirt_tex)
	cu.set_shader_parameter("panel", spec.get("panel", Vector2(1.10, 1.55)))
	mats["curtain"] = cu
	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color("b5302a")
	lamp.emission_enabled = true
	lamp.emission = Color(0.95, 0.25, 0.12)
	lamp.emission_energy_multiplier = 0.85
	lamp.roughness = 0.55
	mats["lamp"] = lamp
	return mats

func begin(mats: Dictionary, p_seed: int) -> void:
	groups.clear()
	used.clear()
	for key in KEYS:
		if mats.has(key):
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			groups[key] = st
	room = 0
	rng.seed = p_seed

func st_for(key: String) -> SurfaceTool:
	if not groups.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		groups[key] = st
	used[key] = true
	return groups[key]

func commit(mats: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for key in KEYS:
		if not used.has(key) or not groups.has(key):
			continue
		var st: SurfaceTool = groups[key]
		st.index()
		st.generate_tangents()
		st.set_material(mats[key])
		st.commit(mesh)
	return mesh

func _room01(room_id: int) -> Vector2:
	var id := room_id
	if id < 0:
		room += 1
		id = room
	var a := fposmod(float(id) * 0.6180339887, 1.0)
	var b := fposmod(rng.randf() + 0.137, 1.0)
	return Vector2(a, b)

func _proj_uv(p: Vector3, n: Vector3) -> Vector2:
	if absf(n.y) > 0.7:
		return Vector2(p.x, p.z)
	if absf(n.x) > absf(n.z):
		return Vector2(p.z, -p.y)
	return Vector2(p.x, -p.y)

func box(x: float, y: float, z: float, w: float, h: float, d: float, tint: String, key: String = "plaster", pitch: float = 0.0, yaw: float = 0.0, room_id: int = -1) -> void:
	obox(Vector3(x, y, z), Vector3(w, h, d), Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch), tint, key, room_id)

func obox(center: Vector3, size: Vector3, basis: Basis, tint: String, key: String = "plaster", room_id: int = -1) -> void:
	var st := st_for(key)
	var col := Color(tint)
	var idx: PackedInt32Array = cube[Mesh.ARRAY_INDEX]
	var verts: PackedVector3Array = cube[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = cube[Mesh.ARRAY_NORMAL]
	var is_glass := key == "glass" or key == "curtain"
	var u2 := Vector2.ZERO
	if is_glass:
		u2 = _room01(room_id)
	for i in idx:
		var lp: Vector3 = verts[i] * size
		var ln: Vector3 = norms[i]
		var p: Vector3 = center + basis * lp
		var n: Vector3 = (basis * ln).normalized()
		st.set_color(col)
		st.set_normal(n)
		st.set_uv(_proj_uv(p, n))
		if is_glass:
			st.set_uv2(u2)
		st.add_vertex(p)

func _tri(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, n0: Vector3, n1: Vector3, n2: Vector3, uv0: Vector2, uv1: Vector2, uv2: Vector2, col: Color, u2: Vector2, to_uv2: bool) -> void:
	st.set_color(col); st.set_normal(n0); st.set_uv(uv0)
	if to_uv2: st.set_uv2(u2)
	st.add_vertex(p0)
	st.set_color(col); st.set_normal(n1); st.set_uv(uv1)
	if to_uv2: st.set_uv2(u2)
	st.add_vertex(p1)
	st.set_color(col); st.set_normal(n2); st.set_uv(uv2)
	if to_uv2: st.set_uv2(u2)
	st.add_vertex(p2)

func _quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n0: Vector3, n1: Vector3, n2: Vector3, n3: Vector3, uv0: Vector2, uv1: Vector2, uv2: Vector2, uv3: Vector2, col: Color, u2: Vector2, to_uv2: bool) -> void:
	_tri(st, p0, p1, p2, n0, n1, n2, uv0, uv1, uv2, col, u2, to_uv2)
	_tri(st, p0, p2, p3, n0, n2, n3, uv0, uv2, uv3, col, u2, to_uv2)

## 竖直圆柱/圆台。caps: 1 只封顶, 2 只封底, 3 都封。
func cyl(cx: float, cz: float, y0: float, r_bottom: float, r_top: float, h: float, seg: int, tint: String, key: String = "concrete", caps: int = 1, room_id: int = -1) -> void:
	var st := st_for(key)
	var col := Color(tint)
	var is_glass := key == "glass" or key == "curtain"
	var u2 := _room01(room_id) if is_glass else Vector2.ZERO
	var y1 := y0 + h
	var r_avg := (r_bottom + r_top) * 0.5
	var slope := atan2(r_bottom - r_top, h)
	var cs := cos(slope)
	var sn := sin(slope)
	for i in seg:
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var n0 := (d0 * cs + Vector3.UP * sn).normalized()
		var n1 := (d1 * cs + Vector3.UP * sn).normalized()
		var b0 := Vector3(cx, y0, cz) + d0 * r_bottom
		var b1 := Vector3(cx, y0, cz) + d1 * r_bottom
		var t0 := Vector3(cx, y1, cz) + d0 * r_top
		var t1 := Vector3(cx, y1, cz) + d1 * r_top
		var u0 := a0 * r_avg
		var u1 := a1 * r_avg
		_quad(st, b0, b1, t1, t0, n0, n1, n1, n0, Vector2(u0, -y0), Vector2(u1, -y0), Vector2(u1, -y1), Vector2(u0, -y1), col, u2, is_glass)
	if caps & 1 and r_top > 0.001:
		for i in seg:
			var a0 := TAU * float(i) / float(seg)
			var a1 := TAU * float(i + 1) / float(seg)
			var p0 := Vector3(cx + cos(a0) * r_top, y1, cz + sin(a0) * r_top)
			var p1 := Vector3(cx + cos(a1) * r_top, y1, cz + sin(a1) * r_top)
			var c := Vector3(cx, y1, cz)
			_tri(st, c, p0, p1, Vector3.UP, Vector3.UP, Vector3.UP, Vector2(cx, cz), Vector2(p0.x, p0.z), Vector2(p1.x, p1.z), col, u2, is_glass)
	if caps & 2 and r_bottom > 0.001:
		for i in seg:
			var a0 := TAU * float(i) / float(seg)
			var a1 := TAU * float(i + 1) / float(seg)
			var p0 := Vector3(cx + cos(a0) * r_bottom, y0, cz + sin(a0) * r_bottom)
			var p1 := Vector3(cx + cos(a1) * r_bottom, y0, cz + sin(a1) * r_bottom)
			var c := Vector3(cx, y0, cz)
			_tri(st, c, p0, p1, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector2(cx, cz), Vector2(p0.x, p0.z), Vector2(p1.x, p1.z), col, u2, is_glass)

## 圆弧墙/环板：a0..a1 为弧度，角度 0 指向 +X，PI/2 指向 +Z。flags: 1 外壁 2 内壁 4 顶面 8 底面。
func arc_wall(cx: float, cz: float, r_in: float, r_out: float, a0: float, a1: float, y0: float, y1: float, seg: int, tint: String, key: String = "tile", flags: int = 7, room_id: int = -1) -> void:
	var st := st_for(key)
	var col := Color(tint)
	var is_glass := key == "glass" or key == "curtain"
	var u2 := _room01(room_id) if is_glass else Vector2.ZERO
	for i in seg:
		var t0 := a0 + (a1 - a0) * float(i) / float(seg)
		var t1 := a0 + (a1 - a0) * float(i + 1) / float(seg)
		var d0 := Vector3(cos(t0), 0.0, sin(t0))
		var d1 := Vector3(cos(t1), 0.0, sin(t1))
		if flags & 1:
			var o00 := Vector3(cx, y0, cz) + d0 * r_out
			var o10 := Vector3(cx, y0, cz) + d1 * r_out
			var o01 := Vector3(cx, y1, cz) + d0 * r_out
			var o11 := Vector3(cx, y1, cz) + d1 * r_out
			_quad(st, o00, o10, o11, o01, d0, d1, d1, d0, Vector2(t0 * r_out, -y0), Vector2(t1 * r_out, -y0), Vector2(t1 * r_out, -y1), Vector2(t0 * r_out, -y1), col, u2, is_glass)
		if flags & 2 and r_in > 0.001:
			var i00 := Vector3(cx, y0, cz) + d0 * r_in
			var i10 := Vector3(cx, y0, cz) + d1 * r_in
			var i01 := Vector3(cx, y1, cz) + d0 * r_in
			var i11 := Vector3(cx, y1, cz) + d1 * r_in
			_quad(st, i00, i10, i11, i01, -d0, -d1, -d1, -d0, Vector2(t0 * r_in, -y0), Vector2(t1 * r_in, -y0), Vector2(t1 * r_in, -y1), Vector2(t0 * r_in, -y1), col, u2, is_glass)
		if flags & 4:
			var t00 := Vector3(cx, y1, cz) + d0 * r_out
			var t10 := Vector3(cx, y1, cz) + d1 * r_out
			var t11 := Vector3(cx, y1, cz) + d1 * r_in
			var t01 := Vector3(cx, y1, cz) + d0 * r_in
			_quad(st, t00, t10, t11, t01, Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, Vector2(t00.x, t00.z), Vector2(t10.x, t10.z), Vector2(t11.x, t11.z), Vector2(t01.x, t01.z), col, u2, is_glass)
		if flags & 8:
			var b00 := Vector3(cx, y0, cz) + d0 * r_out
			var b10 := Vector3(cx, y0, cz) + d1 * r_out
			var b11 := Vector3(cx, y0, cz) + d1 * r_in
			var b01 := Vector3(cx, y0, cz) + d0 * r_in
			_quad(st, b00, b10, b11, b01, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector3.DOWN, Vector2(b00.x, b00.z), Vector2(b10.x, b10.z), Vector2(b11.x, b11.z), Vector2(b01.x, b01.z), col, u2, is_glass)

func pyramid(cx: float, y0: float, cz: float, hx: float, hz: float, h: float, tint: String, key: String = "curtain", room_id: int = -1) -> void:
	var st := st_for(key)
	var col := Color(tint)
	var is_glass := key == "glass" or key == "curtain"
	var u2 := _room01(room_id) if is_glass else Vector2.ZERO
	var corners := [Vector3(-hx, 0.0, hz), Vector3(hx, 0.0, hz), Vector3(hx, 0.0, -hz), Vector3(-hx, 0.0, -hz)]
	var apex := Vector3(cx, y0 + h, cz)
	var mid := Vector3(cx, y0 + h * 0.3, cz)
	for i in 4:
		var a: Vector3 = Vector3(cx, y0, cz) + corners[i]
		var b: Vector3 = Vector3(cx, y0, cz) + corners[(i + 1) % 4]
		var n := (b - a).cross(apex - a).normalized()
		if n.dot((a + b) * 0.5 - mid) < 0.0:
			n = -n
		_tri(st, a, b, apex, n, n, n, _proj_uv(a, n), _proj_uv(b, n), _proj_uv(apex, n), col, u2, is_glass)

func ball(center: Vector3, radii: Vector3, tint: String, key: String = "plaster") -> void:
	if sphere_arrays.is_empty():
		var sm := SphereMesh.new()
		sm.radial_segments = 10
		sm.rings = 6
		sphere_arrays = sm.get_mesh_arrays()
	var st := st_for(key)
	var col := Color(tint)
	var idx: PackedInt32Array = sphere_arrays[Mesh.ARRAY_INDEX]
	var verts: PackedVector3Array = sphere_arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = sphere_arrays[Mesh.ARRAY_NORMAL]
	for i in idx:
		var lv: Vector3 = verts[i] * radii
		var ln: Vector3 = norms[i]
		var p := center + lv
		st.set_color(col)
		st.set_normal(ln)
		st.set_uv(Vector2(p.x, p.z + p.y))
		st.add_vertex(p)

## 通用开窗：center 为窗中心，yaw=0 朝 +Z，PI/2 朝 +X。opts 可传 glass/frame/cols/rows/fw/depth/frame_key/glass_key/sill/sill_tint。
func glazing(center: Vector3, w: float, h: float, yaw: float, opts: Dictionary = {}) -> void:
	var R := Basis(Vector3.UP, yaw)
	var glass_tint: String = opts.get("glass", "31474f")
	var frame_tint: String = opts.get("frame", "c8c6bb")
	var cols: int = opts.get("cols", 2)
	var rows: int = opts.get("rows", 1)
	var fw: float = opts.get("fw", 0.07)
	var depth: float = opts.get("depth", 0.14)
	var frame_key: String = opts.get("frame_key", "metal")
	var glass_key: String = opts.get("glass_key", "glass")
	var sill: bool = opts.get("sill", true)
	var sill_tint: String = opts.get("sill_tint", "b0a999")
	var room_id: int = opts.get("room", -1)
	obox(center + R * Vector3(0.0, 0.0, 0.02), Vector3(w, h, 0.04), R, glass_tint, glass_key, room_id)
	# 外框
	obox(center + R * Vector3(0.0, h * 0.5 + fw * 0.5, 0.05), Vector3(w + fw * 2.0, fw, depth), R, frame_tint, frame_key)
	obox(center + R * Vector3(0.0, -h * 0.5 - fw * 0.5, 0.05), Vector3(w + fw * 2.0, fw, depth), R, frame_tint, frame_key)
	obox(center + R * Vector3(-w * 0.5 - fw * 0.5, 0.0, 0.05), Vector3(fw, h, depth), R, frame_tint, frame_key)
	obox(center + R * Vector3(w * 0.5 + fw * 0.5, 0.0, 0.05), Vector3(fw, h, depth), R, frame_tint, frame_key)
	for c in range(1, cols):
		var x := -w * 0.5 + w * float(c) / float(cols)
		obox(center + R * Vector3(x, 0.0, 0.06), Vector3(fw * 0.72, h, depth * 0.8), R, frame_tint, frame_key)
	for rr in range(1, rows):
		var y := -h * 0.5 + h * float(rr) / float(rows)
		obox(center + R * Vector3(0.0, y, 0.06), Vector3(w, fw * 0.72, depth * 0.8), R, frame_tint, frame_key)
	if sill:
		obox(center + R * Vector3(0.0, -h * 0.5 - fw - 0.04, 0.13), Vector3(w + 0.30, 0.09, 0.34), R, sill_tint, "concrete")

func ac_unit(center: Vector3, yaw: float, tint: String = "d5cebd") -> void:
	var R := Basis(Vector3.UP, yaw)
	obox(center + R * Vector3(0.0, 0.0, 0.16), Vector3(0.80, 0.52, 0.32), R, tint, "paint")
	obox(center + R * Vector3(-0.08, 0.0, 0.33), Vector3(0.48, 0.44, 0.03), R, "3c3a37", "metal")
	for i in 4:
		obox(center + R * Vector3(-0.08, 0.15 - i * 0.10, 0.35), Vector3(0.46, 0.028, 0.02), R, tint, "metal")
	obox(center + R * Vector3(0.0, -0.30, 0.12), Vector3(0.86, 0.05, 0.40), R, "6b655c", "metal")
	obox(center + R * Vector3(0.0, 0.29, 0.05), Vector3(0.86, 0.05, 0.10), R, "6b655c", "metal")

func railing(center: Vector3, width: float, yaw: float, height: float = 1.0, tint: String = "5a4a3c", key: String = "metal", spacing: float = 0.18) -> void:
	var R := Basis(Vector3.UP, yaw)
	obox(center + R * Vector3(0.0, height, 0.0), Vector3(width, 0.05, 0.05), R, tint, key)
	obox(center + R * Vector3(0.0, height * 0.55, 0.0), Vector3(width, 0.035, 0.035), R, tint, key)
	var n := int(width / spacing)
	if n > 0:
		for i in n + 1:
			var x := -width * 0.5 + width * float(i) / float(n)
			obox(center + R * Vector3(x, height * 0.5, 0.0), Vector3(0.025, height, 0.025), R, tint, key)

func lamp_ball(cx: float, cy: float, cz: float, r: float) -> void:
	ball(Vector3(cx, cy, cz), Vector3(r, r * 0.86, r), "b5302a", "lamp")
	cyl(cx, cz, cy + r * 0.82, r * 0.32, r * 0.32, 0.08, 8, "8f6b2f", "metal", 3)
	cyl(cx, cz, cy - r * 0.82 - 0.08, r * 0.32, r * 0.32, 0.08, 8, "8f6b2f", "metal", 3)
	box(cx, cy + r * 0.9 + 0.12, cz, 0.02, 0.3, 0.02, "2b2a28", "metal")
