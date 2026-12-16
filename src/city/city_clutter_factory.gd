class_name CityClutterFactory
extends RefCounted
## 2000s 城乡杂物：全部由程序化几何 + 顶点色做旧生成（无图片贴图、无外部模型）。
## 约定：本地坐标 +Y 向上、+X 为正面 / 车头方向、原点在地面中心，由 xf 变换到世界。
## LOD：lod=0 为近景高细节（LOD0），lod=1 为远景低面数（LOD1）。低面数模型只用于 LOD1，
## 城市/院落按可见距离在两组网格之间淡入淡出（见 apply_lod_ranges）。

const RUST := Color(0.34, 0.155, 0.06)
const DIRT := Color(0.18, 0.155, 0.12)
const CHROME := Color(0.56, 0.58, 0.60)
const TIRE := Color(0.045, 0.045, 0.05)
const LOD0_END := 88.0
const LOD1_BEGIN := 72.0
const LOD1_END := 420.0

const KINDS := ["stool", "umbrella", "bicycle", "maza", "coal_stove", "bollard", "vat", "straw_stack", "trash_bin"]
const STOOL_COLORS := [
	Color(0.56, 0.045, 0.035), Color(0.56, 0.045, 0.035), Color(0.56, 0.045, 0.035),
	Color(0.10, 0.22, 0.50), Color(0.74, 0.72, 0.66), Color(0.10, 0.36, 0.22),
]
const CANOPY_COLORS := [
	Color(0.55, 0.09, 0.07), Color(0.55, 0.09, 0.07), Color(0.10, 0.24, 0.50),
	Color(0.68, 0.63, 0.52), Color(0.12, 0.34, 0.20),
]
const BIKE_FRAMES := [
	Color(0.055, 0.06, 0.065), Color(0.055, 0.06, 0.065), Color(0.05, 0.13, 0.09),
	Color(0.24, 0.055, 0.045), Color(0.075, 0.10, 0.16),
]
const MAZA_CLOTH := [Color(0.16, 0.22, 0.32), Color(0.46, 0.40, 0.26), Color(0.30, 0.12, 0.10)]

static func create_materials() -> Dictionary:
	var mats: Dictionary = {}
	mats["plain"] = _mat("Clutter_Plain", 0.86, 0.0, 0.22, false)
	mats["plastic"] = _mat("Clutter_Plastic", 0.40, 0.0, 0.55, false)
	mats["metal"] = _mat("Clutter_Metal", 0.46, 0.55, 0.50, false)
	mats["cloth"] = _mat("Clutter_Cloth", 0.95, 0.0, 0.12, true)
	return mats

static func _mat(nm: String, rough: float, metal: float, spec: float, double_sided: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = nm
	m.albedo_color = Color(1.0, 1.0, 1.0)
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = spec
	if double_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

## 给一组已提交的杂物网格设置可见距离：LOD0 近景带阴影，LOD1 远景关闭投影。
static func apply_lod_ranges(mi: GeometryInstance3D, lod: int, near_end: float = LOD0_END, far_end: float = LOD1_END) -> void:
	if lod == 0:
		mi.visibility_range_end = near_end
		mi.visibility_range_end_margin = 14.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	else:
		mi.visibility_range_begin = near_end - 16.0
		mi.visibility_range_begin_margin = 14.0
		mi.visibility_range_end = far_end
		mi.visibility_range_end_margin = 60.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _bump(stats: Dictionary, kind: String) -> void:
	stats["clutter_" + kind] = int(stats.get("clutter_" + kind, 0)) + 1
	stats["clutter_total"] = int(stats.get("clutter_total", 0)) + 1

## 只生成一组（默认 LOD0），供预览工具/测试使用。
static func build(batch: CityBatch, mats: Dictionary, base: Vector3, yaw: float, kind: String, rng: RandomNumberGenerator, stats: Dictionary, lod: int = 0) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw), base)
	build_xf(batch, mats, xf, kind, rng, stats, lod)

static func build_xf(batch: CityBatch, mats: Dictionary, xf: Transform3D, kind: String, rng: RandomNumberGenerator, stats: Dictionary, lod: int = 0) -> void:
	if lod == 0:
		_bump(stats, kind)
	_dispatch(batch, mats, xf, kind, rng, stats, lod)

## 一次生成同一实例的 LOD0 与 LOD1：两边用同一随机状态，颜色/叠放数量一致，统计只记一次。
static func build_lod(batch_lod0: CityBatch, batch_lod1: CityBatch, mats: Dictionary, xf: Transform3D, kind: String, rng: RandomNumberGenerator, stats: Dictionary) -> void:
	var s := rng.randi()
	var r0 := RandomNumberGenerator.new()
	var r1 := RandomNumberGenerator.new()
	r0.seed = s
	r1.seed = s
	_bump(stats, kind)
	_dispatch(batch_lod0, mats, xf, kind, r0, stats, 0)
	_dispatch(batch_lod1, mats, xf, kind, r1, {}, 1)

static func _dispatch(batch: CityBatch, mats: Dictionary, xf: Transform3D, kind: String, rng: RandomNumberGenerator, stats: Dictionary, lod: int) -> void:
	var seed := rng.randf_range(0.0, 100.0)
	match kind:
		"stool":
			_stool(batch, mats, xf, seed, rng, lod)
		"umbrella":
			_umbrella(batch, mats, xf, seed, rng, stats, lod)
		"bicycle":
			_bicycle(batch, mats, xf, seed, rng, lod)
		"maza":
			_maza(batch, mats, xf, seed, rng, lod)
		"coal_stove":
			_coal_stove(batch, mats, xf, seed, rng, lod)
		"bollard":
			_bollard(batch, mats, xf, seed, rng, lod)
		"vat":
			_vat(batch, mats, xf, seed, rng, lod)
		"straw_stack":
			_straw_stack(batch, mats, xf, seed, rng, lod)
		"trash_bin":
			_trash_bin(batch, mats, xf, seed, rng, lod)

# ============================================================ 做旧 / 基础图元

static func _n3(p: Vector3, seed: float) -> float:
	var x := p.x * 1.9 + p.y * 0.7 + seed * 0.37
	var y := p.y * 2.3 + p.z * 0.9 + seed * 0.53
	var z := p.z * 1.7 + p.x * 0.5 + seed * 0.71
	var s := sin(x + sin(y * 1.9 + 0.6)) * 0.5 + 0.5
	var s2 := sin(z * 2.7 + sin(x * 1.3) * 1.1) * 0.5 + 0.5
	return clampf(s * 0.6 + s2 * 0.4, 0.0, 1.0)

static func _tint(col: Color, p: Vector3, seed: float, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.35, floor_h: float = 0.32) -> Color:
	var n := _n3(p, seed)
	var n2 := _n3(p * 3.1 + Vector3(4.3, 1.7, 9.1), seed + 3.7)
	var c := col * (0.78 + 0.40 * n)
	if floor_h > 0.0 and p.y < floor_h:
		var f := 1.0 - clampf(p.y / floor_h, 0.0, 1.0)
		c = c.lerp(DIRT, dirt * f * f * (0.5 + 0.5 * n2))
	if rust > 0.0:
		var rn := clampf((n2 - (1.0 - rust * 0.9)) / maxf(rust * 0.9, 0.001), 0.0, 1.0)
		var low := 1.0 - clampf(p.y / 0.55, 0.0, 1.0)
		rn = clampf(rn * 0.65 + low * rust * 0.55, 0.0, 1.0)
		c = c.lerp(RUST * (0.75 + 0.5 * n), rn)
	if wear > 0.0 and n2 > 0.78:
		c = c.lerp(Color(0.80, 0.78, 0.72), clampf((n2 - 0.78) * 4.2, 0.0, 1.0) * wear)
	return c

static func _q(batch: CityBatch, key: String, mat: Material, xf: Transform3D, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, col: Color, seed: float, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.35, floor_h: float = 0.32) -> void:
	batch.quad4(key, mat, xf * p0, xf * p1, xf * p2, xf * p3, _tint(col, p0, seed, wear, rust, dirt, floor_h), _tint(col, p1, seed, wear, rust, dirt, floor_h), _tint(col, p2, seed, wear, rust, dirt, floor_h), _tint(col, p3, seed, wear, rust, dirt, floor_h))

static func _qd(batch: CityBatch, key: String, mat: Material, xf: Transform3D, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, col: Color, seed: float, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.35, floor_h: float = 0.32) -> void:
	var c0 := _tint(col, p0, seed, wear, rust, dirt, floor_h)
	var c1 := _tint(col, p1, seed, wear, rust, dirt, floor_h)
	var c2 := _tint(col, p2, seed, wear, rust, dirt, floor_h)
	var c3 := _tint(col, p3, seed, wear, rust, dirt, floor_h)
	batch.quad4(key, mat, xf * p0, xf * p1, xf * p2, xf * p3, c0, c1, c2, c3)
	batch.quad4(key, mat, xf * p1, xf * p0, xf * p3, xf * p2, c1, c0, c3, c2)

static func _tri(batch: CityBatch, key: String, mat: Material, xf: Transform3D, p0: Vector3, p1: Vector3, p2: Vector3, col: Color, seed: float, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.35, floor_h: float = 0.32) -> void:
	batch.tri3(key, mat, xf * p0, xf * p1, xf * p2, _tint(col, p0, seed, wear, rust, dirt, floor_h), _tint(col, p1, seed, wear, rust, dirt, floor_h), _tint(col, p2, seed, wear, rust, dirt, floor_h))

static func _boxc(batch: CityBatch, key: String, mat: Material, xf: Transform3D, center: Vector3, size: Vector3, basis: Basis, col: Color, seed: float, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.35, floor_h: float = 0.32) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var faces: Array = [
		[Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)],
		[Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz)],
		[Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz)],
		[Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz)],
		[Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz)],
		[Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz)],
	]
	for f in faces:
		var q: Array = f as Array
		_q(batch, key, mat, xf, center + basis * (q[0] as Vector3), center + basis * (q[1] as Vector3), center + basis * (q[2] as Vector3), center + basis * (q[3] as Vector3), col, seed, wear, rust, dirt, floor_h)

static func _beamc(batch: CityBatch, key: String, mat: Material, xf: Transform3D, a: Vector3, b: Vector3, w: float, h: float, col: Color, seed: float, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.3, floor_h: float = 0.32) -> void:
	var d := b - a
	var length := d.length()
	if length < 1e-4:
		return
	var y_axis := d / length
	var up := Vector3.UP
	if absf(y_axis.dot(up)) > 0.98:
		up = Vector3.RIGHT
	var x_axis := y_axis.cross(up).normalized()
	var z_axis := x_axis.cross(y_axis).normalized()
	_boxc(batch, key, mat, xf, (a + b) * 0.5, Vector3(w, length, h), Basis(x_axis, y_axis, z_axis), col, seed, wear, rust, dirt, floor_h)

static func _tube(batch: CityBatch, key: String, mat: Material, xf: Transform3D, a: Vector3, b: Vector3, r0: float, r1: float, col: Color, seed: float, segs: int = 6, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.3, floor_h: float = 0.32, cap_a: bool = false, cap_b: bool = false, rings: int = 1) -> void:
	var d := b - a
	var length := d.length()
	if length < 1e-5:
		return
	var axis := d / length
	var ref := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var u := axis.cross(ref).normalized()
	var v := axis.cross(u).normalized()
	var nr := maxi(1, rings)
	for r in nr:
		var ta := float(r) / float(nr)
		var tb := float(r + 1) / float(nr)
		var pa := a + d * ta
		var pb := a + d * tb
		var ra := lerpf(r0, r1, ta)
		var rb := lerpf(r0, r1, tb)
		for i in segs:
			var a0 := TAU * float(i) / float(segs)
			var a1 := TAU * float(i + 1) / float(segs)
			var u0 := u * cos(a0) + v * sin(a0)
			var u1 := u * cos(a1) + v * sin(a1)
			_q(batch, key, mat, xf, pa + u0 * ra, pa + u1 * ra, pb + u1 * rb, pb + u0 * rb, col, seed, wear, rust, dirt, floor_h)
	if cap_a:
		_cap(batch, key, mat, xf, a, u, v, r0, segs, false, col, seed, wear, rust, dirt, floor_h)
	if cap_b:
		_cap(batch, key, mat, xf, b, u, v, r1, segs, true, col, seed, wear, rust, dirt, floor_h)

static func _cap(batch: CityBatch, key: String, mat: Material, xf: Transform3D, c: Vector3, u: Vector3, v: Vector3, r: float, segs: int, up: bool, col: Color, seed: float, wear: float, rust: float, dirt: float, floor_h: float) -> void:
	var cc := _tint(col, c, seed, wear, rust, dirt, floor_h)
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var p0 := c + (u * cos(a0) + v * sin(a0)) * r
		var p1 := c + (u * cos(a1) + v * sin(a1)) * r
		var c0 := _tint(col, p0, seed, wear, rust, dirt, floor_h)
		var c1 := _tint(col, p1, seed, wear, rust, dirt, floor_h)
		if up:
			batch.tri3(key, mat, xf * c, xf * p1, xf * p0, cc, c1, c0)
		else:
			batch.tri3(key, mat, xf * c, xf * p0, xf * p1, cc, c0, c1)

static func _lathe(batch: CityBatch, key: String, mat: Material, xf: Transform3D, profile: Array, sides: int, col: Color, seed: float, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.35, floor_h: float = 0.32, cap_bottom: bool = true, cap_top: bool = true) -> void:
	for k in profile.size() - 1:
		var pr0: Vector2 = profile[k] as Vector2
		var pr1: Vector2 = profile[k + 1] as Vector2
		var r0 := pr0.x
		var y0 := pr0.y
		var r1 := pr1.x
		var y1 := pr1.y
		if r0 < 1e-5 and r1 < 1e-5:
			continue
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			var d0 := Vector3(cos(a0), 0.0, sin(a0))
			var d1 := Vector3(cos(a1), 0.0, sin(a1))
			var p0 := d0 * r0 + Vector3(0.0, y0, 0.0)
			var p1 := d1 * r0 + Vector3(0.0, y0, 0.0)
			var p2 := d1 * r1 + Vector3(0.0, y1, 0.0)
			var p3 := d0 * r1 + Vector3(0.0, y1, 0.0)
			_q(batch, key, mat, xf, p0, p3, p2, p1, col, seed, wear, rust, dirt, floor_h)
	if cap_bottom:
		_fan_y(batch, key, mat, xf, profile[0] as Vector2, sides, false, col, seed, wear, rust, dirt, floor_h)
	if cap_top:
		_fan_y(batch, key, mat, xf, profile[profile.size() - 1] as Vector2, sides, true, col, seed, wear, rust, dirt, floor_h)

static func _fan_y(batch: CityBatch, key: String, mat: Material, xf: Transform3D, pr: Vector2, sides: int, up: bool, col: Color, seed: float, wear: float, rust: float, dirt: float, floor_h: float) -> void:
	var r := pr.x
	var y := pr.y
	if r < 1e-5:
		return
	var c := Vector3(0.0, y, 0.0)
	var cc := _tint(col, c, seed, wear, rust, dirt, floor_h)
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var p0 := Vector3(cos(a0) * r, y, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, y, sin(a1) * r)
		var c0 := _tint(col, p0, seed, wear, rust, dirt, floor_h)
		var c1 := _tint(col, p1, seed, wear, rust, dirt, floor_h)
		if up:
			batch.tri3(key, mat, xf * c, xf * p1, xf * p0, cc, c1, c0)
		else:
			batch.tri3(key, mat, xf * c, xf * p0, xf * p1, cc, c0, c1)

static func _disc_y(batch: CityBatch, key: String, mat: Material, xf: Transform3D, c: Vector3, r: float, col: Color, seed: float, segs: int = 8, wear: float = 0.2, rust: float = 0.0, dirt: float = 0.2, floor_h: float = 0.0) -> void:
	var cc := _tint(col, c, seed, wear, rust, dirt, floor_h)
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var p0 := Vector3(c.x + cos(a0) * r, c.y, c.z + sin(a0) * r)
		var p1 := Vector3(c.x + cos(a1) * r, c.y, c.z + sin(a1) * r)
		batch.tri3(key, mat, xf * c, xf * p1, xf * p0, cc, _tint(col, p1, seed, wear, rust, dirt, floor_h), _tint(col, p0, seed, wear, rust, dirt, floor_h))

static func _ring_xy(batch: CityBatch, key: String, mat: Material, xf: Transform3D, center: Vector3, ro: float, ri: float, hw: float, col: Color, seed: float, segs: int = 16, wear: float = 0.2, rust: float = 0.0, dirt: float = 0.35, floor_h: float = 0.0) -> void:
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var d0 := Vector3(cos(a0), sin(a0), 0.0)
		var d1 := Vector3(cos(a1), sin(a1), 0.0)
		var o0 := center + d0 * ro + Vector3(0.0, 0.0, -hw)
		var o1 := center + d1 * ro + Vector3(0.0, 0.0, -hw)
		var o2 := center + d1 * ro + Vector3(0.0, 0.0, hw)
		var o3 := center + d0 * ro + Vector3(0.0, 0.0, hw)
		_q(batch, key, mat, xf, o0, o1, o2, o3, col, seed, wear, rust, dirt, floor_h)
		var i0 := center + d0 * ri + Vector3(0.0, 0.0, -hw)
		var i1 := center + d1 * ri + Vector3(0.0, 0.0, -hw)
		var i2 := center + d1 * ri + Vector3(0.0, 0.0, hw)
		var i3 := center + d0 * ri + Vector3(0.0, 0.0, hw)
		_q(batch, key, mat, xf, i1, i0, i3, i2, col, seed, wear, rust, dirt, floor_h)
		_q(batch, key, mat, xf, i3, o3, o2, i2, col, seed, wear, rust, dirt, floor_h)
		_q(batch, key, mat, xf, i0, i1, o1, o0, col, seed, wear, rust, dirt, floor_h)

static func _arc_strip(batch: CityBatch, key: String, mat: Material, xf: Transform3D, center: Vector3, r: float, half_w: float, a0: float, a1: float, segs: int, col: Color, seed: float, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.3, floor_h: float = 0.0) -> void:
	for i in segs:
		var t0 := lerpf(a0, a1, float(i) / float(segs))
		var t1 := lerpf(a0, a1, float(i + 1) / float(segs))
		var d0 := Vector3(cos(t0), sin(t0), 0.0)
		var d1 := Vector3(cos(t1), sin(t1), 0.0)
		var p0 := center + d0 * r + Vector3(0.0, 0.0, -half_w)
		var p1 := center + d1 * r + Vector3(0.0, 0.0, -half_w)
		var p2 := center + d1 * r + Vector3(0.0, 0.0, half_w)
		var p3 := center + d0 * r + Vector3(0.0, 0.0, half_w)
		_qd(batch, key, mat, xf, p0, p1, p2, p3, col, seed, wear, rust, dirt, floor_h)

# ============================================================ 塑料方凳

static func _stool(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	var mat: Material = mats["plastic"] as Material
	var key := "clutter_plastic"
	var col: Color = STOOL_COLORS[rng.randi() % STOOL_COLORS.size()]
	var fade := rng.randf_range(0.0, 0.26)
	col = col.lerp(Color(col.r * 0.80 + 0.17, col.g * 0.80 + 0.11, col.b * 0.80 + 0.09), fade)
	var stack := 1
	if rng.randf() < 0.30:
		stack = 2 + (1 if rng.randf() < 0.4 else 0)
	for si in stack:
		var yy := float(si) * 0.058
		var c2 := col.darkened(0.06 * float(si))
		var jx := rng.randf_range(-0.012, 0.012)
		var jz := rng.randf_range(-0.012, 0.012)
		var ja := rng.randf_range(-0.20, 0.20)
		var xf2 := xf * Transform3D(Basis(Vector3.UP, ja), Vector3(jx, yy, jz))
		_stool_one(batch, mat, key, xf2, seed + float(si) * 3.1, c2, lod)

static func _stool_one(batch: CityBatch, mat: Material, key: String, xf: Transform3D, seed: float, col: Color, lod: int) -> void:
	var H := 0.45
	var slab := 0.030
	var top := 0.165
	var bot := 0.195
	var s_top := top - 0.012
	var yt := H - slab
	var leg_inset := 0.026
	if lod == 1:
		_q(batch, key, mat, xf, Vector3(-top, H, top), Vector3(top, H, top), Vector3(top, H, -top), Vector3(-top, H, -top), col, seed, 0.30, 0.0, 0.20, 0.0)
		_boxc(batch, key, mat, xf, Vector3(0.0, yt - 0.05, 0.0), Vector3(top * 2.0 - 0.02, 0.10, top * 2.0 - 0.02), Basis.IDENTITY, col, seed, 0.25, 0.0, 0.40, 0.12)
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_beamc(batch, key, mat, xf, Vector3(float(sx) * bot, 0.0, float(sz) * bot), Vector3(float(sx) * (top - leg_inset), yt, float(sz) * (top - leg_inset)), 0.05, 0.05, col.darkened(0.04), seed, 0.22, 0.0, 0.60, 0.10)
		return
	# LOD0：座面细分 3×3，顶点色噪声能表现污渍和褪色；四周倒角、底缘与腿间横撑。
	var xs := [-s_top, -s_top / 3.0, s_top / 3.0, s_top]
	for ix in 3:
		for iz in 3:
			var x0 := float(xs[ix])
			var x1 := float(xs[ix + 1])
			var z0 := float(xs[iz])
			var z1 := float(xs[iz + 1])
			_q(batch, key, mat, xf, Vector3(x0, H, z1), Vector3(x1, H, z1), Vector3(x1, H, z0), Vector3(x0, H, z0), col * 1.04, seed, 0.38, 0.0, 0.20, 0.0)
	var sides := [
		[Vector3(0, 0, 1), Vector3(1, 0, 0)], [Vector3(0, 0, -1), Vector3(-1, 0, 0)],
		[Vector3(1, 0, 0), Vector3(0, 0, -1)], [Vector3(-1, 0, 0), Vector3(0, 0, 1)],
	]
	for sd in sides:
		var n: Vector3 = sd[0] as Vector3
		var t: Vector3 = sd[1] as Vector3
		_q(batch, key, mat, xf, n * top + t * (-s_top) + Vector3(0, H - 0.012, 0), n * top + t * s_top + Vector3(0, H - 0.012, 0), n * s_top + t * s_top + Vector3(0, H, 0), n * s_top + t * (-s_top) + Vector3(0, H, 0), col * 1.03, seed, 0.35, 0.0, 0.15, 0.0)
		_q(batch, key, mat, xf, n * top + t * (-top) + Vector3(0, yt, 0), n * top + t * top + Vector3(0, yt, 0), n * top + t * top + Vector3(0, H - 0.012, 0), n * top + t * (-top) + Vector3(0, H - 0.012, 0), col, seed, 0.35, 0.0, 0.15, 0.0)
	# 四条外八字腿 + 脚垫
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var lp_a := Vector3(float(sx) * bot, 0.0, float(sz) * bot)
			var lp_b := Vector3(float(sx) * (top - leg_inset), yt, float(sz) * (top - leg_inset))
			_beamc(batch, key, mat, xf, lp_a, lp_b, 0.048, 0.048, col.darkened(0.03), seed, 0.30, 0.0, 0.65, 0.11)
			_boxc(batch, key, mat, xf, Vector3(float(sx) * (bot + 0.004), 0.010, float(sz) * (bot + 0.004)), Vector3(0.064, 0.020, 0.064), Basis.IDENTITY, col.darkened(0.08), seed, 0.25, 0.0, 0.75, 0.08)
	# 座面下加强圈（四条横撑）
	var lw := top - leg_inset - 0.012
	var ly := yt - 0.032
	for sz in [-1.0, 1.0]:
		_beamc(batch, key, mat, xf, Vector3(-lw, ly, float(sz) * lw), Vector3(lw, ly, float(sz) * lw), 0.030, 0.034, col.darkened(0.04), seed, 0.26, 0.0, 0.45, 0.18)
		_beamc(batch, key, mat, xf, Vector3(float(sz) * lw, ly, -lw), Vector3(float(sz) * lw, ly, lw), 0.030, 0.034, col.darkened(0.04), seed, 0.26, 0.0, 0.45, 0.18)
	# 四侧拱形镂空围板（参考 2000s 珠江红色方凳）
	var r_h := 0.104
	var y_c := 0.262
	var w_s := top - 0.030
	var ss: Array = [-w_s, -r_h, -r_h * 0.93, -r_h * 0.72, -r_h * 0.38, 0.0, r_h * 0.38, r_h * 0.72, r_h * 0.93, r_h, w_s]
	for sd in sides:
		var n: Vector3 = sd[0] as Vector3
		var t: Vector3 = sd[1] as Vector3
		for i in ss.size() - 1:
			var s0 := float(ss[i])
			var s1 := float(ss[i + 1])
			var yb0 := y_c + sqrt(maxf(0.0, r_h * r_h - s0 * s0)) if absf(s0) < r_h else y_c
			var yb1 := y_c + sqrt(maxf(0.0, r_h * r_h - s1 * s1)) if absf(s1) < r_h else y_c
			var d0 := lerpf(bot, top - leg_inset, clampf(yb0 / yt, 0.0, 1.0)) + 0.022
			var d1 := lerpf(bot, top - leg_inset, clampf(yb1 / yt, 0.0, 1.0)) + 0.022
			var d2 := top - 0.002
			var p0 := n * d0 + t * s0 + Vector3(0.0, yb0, 0.0)
			var p1 := n * d1 + t * s1 + Vector3(0.0, yb1, 0.0)
			var p2 := n * d2 + t * s1 + Vector3(0.0, yt, 0.0)
			var p3 := n * d2 + t * s0 + Vector3(0.0, yt, 0.0)
			_qd(batch, key, mat, xf, p0, p1, p2, p3, col, seed, 0.30, 0.0, 0.50, 0.12)

# ============================================================ 大遮阳伞 + 塑料凳
static func _umbrella(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, stats: Dictionary, lod: int) -> void:
	var cloth: Material = mats["cloth"] as Material
	var metal: Material = mats["metal"] as Material
	var plain: Material = mats["plain"] as Material
	var col: Color = CANOPY_COLORS[rng.randi() % CANOPY_COLORS.size()]
	var fade := rng.randf_range(0.0, 0.28)
	col = col.lerp(Color(col.r * 0.80 + 0.19, col.g * 0.80 + 0.15, col.b * 0.80 + 0.12), fade)
	var n_stool := rng.randi_range(2, 4)
	# 混凝土配重底座 + 立杆（LOD0 加倒角与金属插套）
	if lod == 0:
		_boxc(batch, "clutter_plain", plain, xf, Vector3(0, 0.038, 0), Vector3(0.46, 0.076, 0.46), Basis.IDENTITY, Color(0.48, 0.47, 0.44), seed, 0.35, 0.0, 0.65, 0.12)
		_boxc(batch, "clutter_plain", plain, xf, Vector3(0, 0.090, 0), Vector3(0.40, 0.028, 0.40), Basis.IDENTITY, Color(0.45, 0.44, 0.41), seed, 0.35, 0.0, 0.55, 0.10)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0, 0.10, 0), Vector3(0, 0.20, 0), 0.048, 0.042, Color(0.24, 0.25, 0.26), seed, 8, 0.25, 0.55, 0.25, 0.25, false, true, 2)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0, 0.18, 0), Vector3(0, 2.47, 0), 0.022, 0.019, Color(0.42, 0.43, 0.44), seed, 8, 0.25, 0.42, 0.25, 0.30, false, true, 5)
	else:
		_boxc(batch, "clutter_plain", plain, xf, Vector3(0, 0.055, 0), Vector3(0.46, 0.11, 0.46), Basis.IDENTITY, Color(0.48, 0.47, 0.44), seed, 0.35, 0.0, 0.65, 0.12)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0, 0.10, 0), Vector3(0, 2.46, 0), 0.022, 0.020, Color(0.42, 0.43, 0.44), seed, 4, 0.25, 0.45, 0.25, 0.30, false, true, 1)
	var ribs := 16 if lod == 0 else 8
	var apex := Vector3(0.0, 2.49, 0.0)
	var y_mid := 2.31
	var y_rim := 2.03
	for k in ribs:
		var a0 := TAU * float(k) / float(ribs)
		var a1 := TAU * float(k + 1) / float(ribs)
		var am := (a0 + a1) * 0.5
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var dm := Vector3(cos(am), 0.0, sin(am))
		var c0 := d0 * 1.27 + Vector3(0.0, y_rim, 0.0)
		var cm := dm * 1.225 + Vector3(0.0, y_rim - 0.030, 0.0)
		var c1 := d1 * 1.27 + Vector3(0.0, y_rim, 0.0)
		var pc := col * (0.93 + 0.10 * float(k % 2))
		if lod == 0:
			var m0 := d0 * 0.60 + Vector3(0.0, y_mid, 0.0)
			var mm := dm * 0.565 + Vector3(0.0, y_mid + 0.012, 0.0)
			var m1 := d1 * 0.60 + Vector3(0.0, y_mid, 0.0)
			# 伞面两圈布片（布料材质本身双面，无需镜像几何）
			_tri(batch, "clutter_cloth", cloth, xf, apex, m0, mm, pc, seed, 0.18, 0.0, 0.28, 0.0)
			_tri(batch, "clutter_cloth", cloth, xf, apex, mm, m1, pc, seed, 0.18, 0.0, 0.28, 0.0)
			_q(batch, "clutter_cloth", cloth, xf, m0, mm, cm, c0, pc, seed, 0.20, 0.0, 0.32, 0.0)
			_q(batch, "clutter_cloth", cloth, xf, mm, m1, c1, cm, pc, seed, 0.20, 0.0, 0.32, 0.0)
			# 檐边垂布（两段，随扇区起伏）
			var c0b := d0 * 1.25 + Vector3(0.0, y_rim - 0.125, 0.0)
			var cmb := dm * 1.205 + Vector3(0.0, y_rim - 0.135, 0.0)
			var c1b := d1 * 1.25 + Vector3(0.0, y_rim - 0.125, 0.0)
			_q(batch, "clutter_cloth", cloth, xf, c0b, cmb, cm, c0, pc * 0.84, seed, 0.18, 0.0, 0.42, 0.0)
			_q(batch, "clutter_cloth", cloth, xf, cmb, c1b, c1, cm, pc * 0.84, seed, 0.18, 0.0, 0.42, 0.0)
			# 伞骨（两段）+ 撑杆
			_tube(batch, "clutter_metal", metal, xf, Vector3(d0.x * 0.045, 2.45, d0.z * 0.045), m0, 0.007, 0.006, Color(0.26, 0.27, 0.28), seed, 4, 0.2, 0.5, 0.2, 0.3)
			_tube(batch, "clutter_metal", metal, xf, m0, c0, 0.006, 0.005, Color(0.26, 0.27, 0.28), seed, 4, 0.2, 0.5, 0.2, 0.3)
			if k % 2 == 0:
				_tube(batch, "clutter_metal", metal, xf, Vector3(d0.x * 0.075, 1.70, d0.z * 0.075), m0, 0.005, 0.005, Color(0.30, 0.31, 0.32), seed, 3, 0.2, 0.45, 0.2, 0.3)
		else:
			_tri(batch, "clutter_cloth", cloth, xf, apex, c0, c1, pc, seed, 0.18, 0.0, 0.30, 0.0)
			var c0b2 := d0 * 1.25 + Vector3(0.0, y_rim - 0.12, 0.0)
			var c1b2 := d1 * 1.25 + Vector3(0.0, y_rim - 0.12, 0.0)
			_q(batch, "clutter_cloth", cloth, xf, c0b2, c1b2, c1, c0, pc * 0.84, seed, 0.18, 0.0, 0.40, 0.0)
	# 顶部小帽
	if lod == 0:
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.034, 2.435), Vector2(0.040, 2.47), Vector2(0.028, 2.53), Vector2(0.018, 2.56)], 8, Color(0.28, 0.29, 0.30), seed, 0.2, 0.45, 0.15, 0.3, false, true)
		# 手摇柄
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.022, 1.38, 0.0), Vector3(0.105, 1.38, 0.0), 0.010, 0.010, Color(0.30, 0.30, 0.31), seed, 5, 0.2, 0.5, 0.2, 0.3, true, true)
		_tube(batch, "clutter_plain", plain, xf, Vector3(0.100, 1.38, 0.0), Vector3(0.100, 1.48, 0.0), 0.014, 0.014, Color(0.07, 0.06, 0.05), seed, 6, 0.2, 0.0, 0.25, 0.3, true, true)
	else:
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.0, 2.46, 0.0), Vector3(0.0, 2.55, 0.0), 0.022, 0.012, Color(0.30, 0.31, 0.32), seed, 5, 0.2, 0.45, 0.15, 0.3, true, true)
	# 伞下/周边散放塑料凳（LOD1 也保留，但用低面数凳）
	for i in n_stool:
		var ang := rng.randf_range(0.0, TAU)
		var rad := rng.randf_range(0.62, 1.20)
		var off := Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
		var syaw := rng.randf_range(0.0, TAU)
		var sx := xf * Transform3D(Basis(Vector3.UP, syaw), off)
		_bump(stats, "stool")
		_stool(batch, mats, sx, seed + 11.0 + float(i) * 2.3, rng, lod)

# ============================================================ 二八大杠自行车

static func _bike_wheel(batch: CityBatch, mat_rubber: Material, mat_metal: Material, xf: Transform3D, c: Vector3, seed: float, lod: int) -> void:
	var R := 0.35
	var segs := 28 if lod == 0 else 12
	if lod == 0:
		_ring_xy(batch, "clutter_plain", mat_rubber, xf, c, R, R - 0.020, 0.022, TIRE, seed, segs, 0.16, 0.0, 0.55, 0.0)
		_ring_xy(batch, "clutter_plain", mat_rubber, xf, c, R - 0.020, R - 0.048, 0.016, TIRE * 1.18, seed + 0.4, segs, 0.16, 0.0, 0.55, 0.0)
		_ring_xy(batch, "clutter_metal", mat_metal, xf, c, R - 0.047, R - 0.060, 0.010, CHROME * 0.82, seed + 1.3, segs, 0.25, 0.55, 0.3, 0.0)
		_tube(batch, "clutter_metal", mat_metal, xf, c + Vector3(0.0, 0.0, -0.055), c + Vector3(0.0, 0.0, 0.055), 0.024, 0.024, CHROME * 0.8, seed + 2.1, 8, 0.2, 0.5, 0.2, 0.0, true, true, 1)
		for sz in [-1.0, 1.0]:
			_tube(batch, "clutter_metal", mat_metal, xf, c + Vector3(0.0, 0.0, float(sz) * 0.032), c + Vector3(0.0, 0.0, float(sz) * 0.040), 0.038, 0.038, CHROME * 0.72, seed + 2.6, 10, 0.2, 0.45, 0.2, 0.0, true, true, 1)
		var n := 24
		for i in n:
			var a := TAU * float(i) / float(n)
			var dir := Vector3(cos(a), sin(a), 0.0)
			var zoff := 0.036 if i % 2 == 0 else -0.036
			var a2 := a + (0.26 if i % 2 == 0 else -0.26)
			var dir2 := Vector3(cos(a2), sin(a2), 0.0)
			_tube(batch, "clutter_metal", mat_metal, xf, c + Vector3(0.0, 0.0, zoff) + dir * 0.030, c + dir2 * (R - 0.060), 0.0028, 0.0028, CHROME, seed, 3, 0.15, 0.35, 0.2, 0.0)
		# 气门嘴
		_tube(batch, "clutter_metal", mat_metal, xf, c + Vector3(0.0, R - 0.065, 0.0), c + Vector3(0.0, R + 0.010, 0.0), 0.006, 0.005, CHROME * 0.9, seed, 5, 0.15, 0.3, 0.2, 0.0, true, true)
	else:
		_ring_xy(batch, "clutter_plain", mat_rubber, xf, c, R, R - 0.050, 0.020, TIRE, seed, segs, 0.15, 0.0, 0.55, 0.0)
		_ring_xy(batch, "clutter_metal", mat_metal, xf, c, R - 0.050, R - 0.060, 0.009, CHROME * 0.80, seed + 1.3, segs, 0.22, 0.5, 0.3, 0.0)
		_tube(batch, "clutter_metal", mat_metal, xf, c + Vector3(0.0, 0.0, -0.045), c + Vector3(0.0, 0.0, 0.045), 0.026, 0.026, CHROME * 0.8, seed + 2.1, 6, 0.2, 0.5, 0.2, 0.0, true, true)
		for i in 8:
			var a := TAU * float(i) / 8.0
			var dir := Vector3(cos(a), sin(a), 0.0)
			_tube(batch, "clutter_metal", mat_metal, xf, c + dir * 0.025, c + dir * (R - 0.060), 0.004, 0.004, CHROME, seed, 2, 0.15, 0.35, 0.2, 0.0)

static func _frame_tube(batch: CityBatch, metal: Material, xf: Transform3D, a: Vector3, b: Vector3, r: float, col: Color, seed: float, lod: int) -> void:
	var segs := 8 if lod == 0 else 5
	var rings := (2 if (b - a).length() > 0.32 else 1) if lod == 0 else 1
	_tube(batch, "clutter_metal", metal, xf, a, b, r, r, col, seed, segs, 0.28, 0.42, 0.22, 0.16, false, false, rings)

static func _bicycle(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	var metal: Material = mats["metal"] as Material
	var rubber: Material = mats["plain"] as Material
	var frame_col: Color = BIKE_FRAMES[rng.randi() % BIKE_FRAMES.size()]
	frame_col = frame_col.lerp(Color(0.20, 0.20, 0.19), rng.randf_range(0.0, 0.18))
	var R := 0.35
	var RA := Vector3(-0.56, R, 0.0)
	var FA := Vector3(0.56, R, 0.0)
	_bike_wheel(batch, rubber, metal, xf, RA, seed + 0.1, lod)
	_bike_wheel(batch, rubber, metal, xf, FA, seed + 0.7, lod)
	var BB := Vector3(-0.04, 0.30, 0.0)
	var SC := Vector3(-0.20, 0.86, 0.0)
	var HT := Vector3(0.40, 0.95, 0.0)
	var HL := Vector3(0.44, 0.76, 0.0)
	# 车架主三角
	_frame_tube(batch, metal, xf, BB, SC, 0.021, frame_col, seed, lod)
	_frame_tube(batch, metal, xf, SC, HT, 0.019, frame_col, seed, lod)
	_frame_tube(batch, metal, xf, HL, BB, 0.022, frame_col, seed, lod)
	_frame_tube(batch, metal, xf, HL, HT, 0.028, frame_col, seed, lod)
	if lod == 0:
		# 五通壳与立管、头管碗组
		_tube(batch, "clutter_metal", metal, xf, BB + Vector3(0.0, 0.0, -0.050), BB + Vector3(0.0, 0.0, 0.050), 0.034, 0.034, frame_col.darkened(0.15), seed, 10, 0.25, 0.45, 0.25, 0.16, true, true, 1)
		_tube(batch, "clutter_metal", metal, xf, HT + Vector3(-0.010, 0.005, 0.0), HT + Vector3(0.010, 0.065, 0.0), 0.020, 0.016, CHROME * 0.72, seed, 8, 0.2, 0.45, 0.15, 0.0, true, true, 1)
		_tube(batch, "clutter_metal", metal, xf, SC + Vector3(-0.010, -0.015, 0.0), SC + Vector3(0.010, 0.030, 0.0), 0.028, 0.026, frame_col.darkened(0.1), seed, 8, 0.25, 0.42, 0.2, 0.16, true, true, 1)
	# 后上叉 / 后下叉 / 前叉
	for sz in [-1.0, 1.0]:
		var s: float = float(sz)
		_frame_tube(batch, metal, xf, SC + Vector3(0.0, 0.0, s * 0.03), RA + Vector3(0.0, 0.0, s * 0.034), 0.012, frame_col, seed, lod)
		_frame_tube(batch, metal, xf, BB + Vector3(0.0, 0.0, s * 0.04), RA + Vector3(0.0, 0.0, s * 0.04), 0.013, frame_col, seed, lod)
		if lod == 0:
			var fmid := Vector3(0.505, 0.56, s * 0.050)
			_frame_tube(batch, metal, xf, HL + Vector3(0.0, 0.0, s * 0.045), fmid, 0.015, frame_col, seed, lod)
			_frame_tube(batch, metal, xf, fmid, FA + Vector3(0.0, 0.0, s * 0.045), 0.012, frame_col, seed, lod)
		else:
			_frame_tube(batch, metal, xf, HL + Vector3(0.0, 0.0, s * 0.045), FA + Vector3(0.0, 0.0, s * 0.045), 0.013, frame_col, seed, lod)
	# 坐管 / 把立
	_tube(batch, "clutter_metal", metal, xf, SC, Vector3(-0.225, 0.965, 0.0), 0.012, 0.012, CHROME, seed, 8 if lod == 0 else 5, 0.2, 0.5, 0.15, 0.0, true, true, 2 if lod == 0 else 1)
	_tube(batch, "clutter_metal", metal, xf, HT + Vector3(0.0, 0.040, 0.0), Vector3(0.385, 1.040, 0.0), 0.014, 0.012, CHROME, seed, 8 if lod == 0 else 5, 0.2, 0.5, 0.15, 0.0, true, true, 2 if lod == 0 else 1)
	# 后掠车把 + 橡胶把套
	var hb := Vector3(0.385, 1.040, 0.0)
	for sz in [-1.0, 1.0]:
		var s2: float = float(sz)
		var p1 := Vector3(0.38, 1.045, s2 * 0.15)
		var p2 := Vector3(0.35, 1.050, s2 * 0.235)
		var p3 := Vector3(0.27, 1.025, s2 * 0.275)
		var p4 := Vector3(0.21, 1.015, s2 * 0.285)
		var hs := 7 if lod == 0 else 4
		_tube(batch, "clutter_metal", metal, xf, hb, p1, 0.011, 0.011, CHROME, seed, hs, 0.2, 0.45, 0.15, 0.0)
		_tube(batch, "clutter_metal", metal, xf, p1, p2, 0.011, 0.011, CHROME, seed, hs, 0.2, 0.45, 0.15, 0.0)
		_tube(batch, "clutter_metal", metal, xf, p2, p3, 0.011, 0.011, CHROME, seed, hs, 0.2, 0.45, 0.15, 0.0)
		_tube(batch, "clutter_plain", rubber, xf, p3, p4, 0.016, 0.015, Color(0.055, 0.05, 0.045), seed, 8 if lod == 0 else 5, 0.25, 0.0, 0.35, 0.0, true, true, 2 if lod == 0 else 1)
		if lod == 0:
			# 刹车拉杆（老式杆刹）
			_tube(batch, "clutter_metal", metal, xf, Vector3(0.295, 1.018, s2 * 0.270), Vector3(0.335, 0.995, s2 * 0.235), 0.005, 0.004, CHROME * 0.8, seed, 4, 0.2, 0.45, 0.15, 0.0, true, true)
			_tube(batch, "clutter_metal", metal, xf, Vector3(0.335, 0.995, s2 * 0.235), Vector3(0.405, 0.925, s2 * 0.060), 0.004, 0.004, CHROME * 0.8, seed, 4, 0.2, 0.45, 0.15, 0.0)
			if s2 > 0.0:
				_tube(batch, "clutter_metal", metal, xf, Vector3(0.405, 0.925, 0.060), Vector3(0.565, 0.705, 0.050), 0.004, 0.004, CHROME * 0.8, seed, 4, 0.2, 0.45, 0.15, 0.0)
			else:
				_tube(batch, "clutter_metal", metal, xf, Vector3(0.405, 0.925, -0.060), Vector3(0.12, 0.955, -0.060), 0.004, 0.004, CHROME * 0.8, seed, 4, 0.2, 0.45, 0.15, 0.0)
				_tube(batch, "clutter_metal", metal, xf, Vector3(0.12, 0.955, -0.060), Vector3(-0.30, 0.885, -0.060), 0.004, 0.004, CHROME * 0.8, seed, 4, 0.2, 0.45, 0.15, 0.0)
	# 鞍座 + 弹簧
	if lod == 0:
		_saddle(batch, rubber, xf, seed)
		for sz in [-1.0, 1.0]:
			var s3: float = float(sz)
			var prev := Vector3(-0.315, 0.905, s3 * 0.060)
			for k in 6:
				var ny := 0.905 + float(k + 1) * 0.0125
				var nxt := Vector3(-0.315 + cos(float(k + 1) * 1.9) * 0.006, ny, s3 * (0.060 + sin(float(k + 1) * 1.9) * 0.020))
				_tube(batch, "clutter_metal", metal, xf, prev, nxt, 0.0045, 0.0045, CHROME * 0.78, seed, 5, 0.2, 0.5, 0.15, 0.0)
				prev = nxt
			_tube(batch, "clutter_metal", metal, xf, Vector3(-0.325, 0.900, s3 * 0.060), Vector3(-0.335, 0.985, s3 * 0.070), 0.007, 0.006, CHROME * 0.75, seed, 5, 0.2, 0.5, 0.15, 0.0)
	else:
		_boxc(batch, "clutter_plain", rubber, xf, Vector3(-0.255, 0.995, 0.0), Vector3(0.23, 0.05, 0.17), Basis.IDENTITY, Color(0.075, 0.055, 0.04), seed, 0.35, 0.0, 0.20, 0.0)
		_boxc(batch, "clutter_plain", rubber, xf, Vector3(-0.135, 0.988, 0.0), Vector3(0.12, 0.038, 0.075), Basis.IDENTITY, Color(0.075, 0.055, 0.04), seed, 0.35, 0.0, 0.20, 0.0)
	# 后货架
	var rack_y := 0.705
	var rack_col := Color(0.17, 0.17, 0.18)
	for sz in [-1.0, 1.0]:
		var s4: float = float(sz)
		_tube(batch, "clutter_metal", metal, xf, Vector3(-0.34, rack_y, s4 * 0.085), Vector3(-0.92, rack_y, s4 * 0.085), 0.009, 0.009, rack_col, seed, 6 if lod == 0 else 4, 0.25, 0.5, 0.15, 0.0, false, false, 3 if lod == 0 else 1)
		_tube(batch, "clutter_metal", metal, xf, Vector3(-0.86, rack_y, s4 * 0.085), RA + Vector3(0.0, 0.0, s4 * 0.045), 0.008, 0.008, rack_col, seed, 5 if lod == 0 else 3, 0.25, 0.5, 0.35, 0.25)
		_tube(batch, "clutter_metal", metal, xf, Vector3(-0.36, rack_y, s4 * 0.085), SC + Vector3(0.0, -0.05, s4 * 0.035), 0.007, 0.007, rack_col, seed, 5 if lod == 0 else 3, 0.25, 0.5, 0.15, 0.0)
	var rack_xs: Array = [-0.36, -0.50, -0.64, -0.78, -0.90] if lod == 0 else [-0.38, -0.68, -0.90]
	for rx in rack_xs:
		var rxf: float = float(rx)
		_tube(batch, "clutter_metal", metal, xf, Vector3(rxf, rack_y, -0.085), Vector3(rxf, rack_y, 0.085), 0.008, 0.008, rack_col, seed, 5 if lod == 0 else 3, 0.25, 0.5, 0.15, 0.0)
	if lod == 0:
		# 货架弹簧夹
		var clip_col := Color(0.20, 0.20, 0.21)
		_tube(batch, "clutter_metal", metal, xf, Vector3(-0.42, rack_y + 0.012, -0.055), Vector3(-0.42, rack_y + 0.075, -0.055), 0.005, 0.005, clip_col, seed, 4, 0.2, 0.5, 0.2, 0.0)
		_tube(batch, "clutter_metal", metal, xf, Vector3(-0.42, rack_y + 0.075, -0.055), Vector3(-0.82, rack_y + 0.075, -0.055), 0.005, 0.005, clip_col, seed, 4, 0.2, 0.5, 0.2, 0.0)
		_tube(batch, "clutter_metal", metal, xf, Vector3(-0.82, rack_y + 0.075, -0.055), Vector3(-0.82, rack_y + 0.012, -0.055), 0.005, 0.005, clip_col, seed, 4, 0.2, 0.5, 0.2, 0.0)
	# 挡泥板 + 支撑
	var fsegs := 18 if lod == 0 else 6
	_arc_strip(batch, "clutter_metal", metal, xf, RA, R + 0.032, 0.030, deg_to_rad(28.0), deg_to_rad(220.0), fsegs, frame_col, seed, 0.25, 0.40, 0.2, 0.0)
	_arc_strip(batch, "clutter_metal", metal, xf, FA, R + 0.032, 0.030, deg_to_rad(12.0), deg_to_rad(168.0), fsegs, frame_col, seed, 0.25, 0.40, 0.2, 0.0)
	if lod == 0:
		for ang in [150.0, 48.0]:
			var d := Vector3(cos(deg_to_rad(float(ang))), sin(deg_to_rad(float(ang))), 0.0)
			for sz in [-1.0, 1.0]:
				_tube(batch, "clutter_metal", metal, xf, RA + Vector3(0.0, 0.0, float(sz) * 0.045), RA + d * (R + 0.020) + Vector3(0.0, 0.0, float(sz) * 0.030), 0.004, 0.004, CHROME * 0.7, seed, 3, 0.2, 0.45, 0.2, 0.0)
		for ang in [120.0, 40.0]:
			var d2 := Vector3(cos(deg_to_rad(float(ang))), sin(deg_to_rad(float(ang))), 0.0)
			for sz in [-1.0, 1.0]:
				_tube(batch, "clutter_metal", metal, xf, FA + Vector3(0.0, 0.0, float(sz) * 0.045), FA + d2 * (R + 0.020) + Vector3(0.0, 0.0, float(sz) * 0.030), 0.004, 0.004, CHROME * 0.7, seed, 3, 0.2, 0.45, 0.2, 0.0)
	# 链盒 / 链轮 / 链条
	if lod == 0:
		_chain_case(batch, metal, xf, frame_col.darkened(0.2), seed)
		_ring_xy(batch, "clutter_metal", metal, xf, BB + Vector3(0.0, 0.0, 0.070), 0.098, 0.074, 0.006, CHROME * 0.62, seed, 16, 0.2, 0.45, 0.25, 0.16)
		_ring_xy(batch, "clutter_metal", metal, xf, RA + Vector3(0.0, 0.0, 0.070), 0.045, 0.028, 0.005, CHROME * 0.62, seed, 12, 0.2, 0.45, 0.25, 0.16)
		_boxc(batch, "clutter_metal", metal, xf, Vector3(-0.30, 0.373, 0.068), Vector3(0.50, 0.012, 0.010), Basis.IDENTITY, Color(0.12, 0.12, 0.12), seed, 0.2, 0.5, 0.25, 0.16)
		_boxc(batch, "clutter_metal", metal, xf, Vector3(-0.30, 0.240, 0.068), Vector3(0.50, 0.012, 0.010), Basis.IDENTITY, Color(0.12, 0.12, 0.12), seed, 0.2, 0.5, 0.25, 0.16)
	else:
		_boxc(batch, "clutter_metal", metal, xf, Vector3(-0.31, 0.325, 0.058), Vector3(0.56, 0.105, 0.022), Basis.IDENTITY, frame_col, seed, 0.25, 0.40, 0.25, 0.20)
	# 曲柄与脚踏
	for sz in [-1.0, 1.0]:
		var s5: float = float(sz)
		_tube(batch, "clutter_metal", metal, xf, BB + Vector3(0.0, 0.0, s5 * 0.05), BB + Vector3(0.0, 0.0, s5 * 0.090), 0.018, 0.018, CHROME * 0.7, seed, 8 if lod == 0 else 5, 0.2, 0.45, 0.15, 0.0, true, true, 1)
		var cr := Vector3(0.090, -0.135, s5 * 0.105) if s5 > 0.0 else Vector3(-0.090, 0.135, s5 * 0.105)
		_tube(batch, "clutter_metal", metal, xf, BB + Vector3(0.0, 0.0, s5 * 0.090), BB + cr, 0.010, 0.009, CHROME * 0.8, seed, 6 if lod == 0 else 4, 0.2, 0.45, 0.15, 0.0, false, false, 1)
		_boxc(batch, "clutter_plain", rubber, xf, BB + cr + Vector3(0.0, 0.0, s5 * 0.045), Vector3(0.095, 0.024, 0.070), Basis.IDENTITY, Color(0.05, 0.05, 0.055), seed, 0.25, 0.0, 0.25, 0.0)
		if lod == 0:
			for pz in [-0.030, 0.030]:
				_boxc(batch, "clutter_metal", metal, xf, BB + cr + Vector3(0.0, 0.018, s5 * 0.045 + float(pz)), Vector3(0.102, 0.012, 0.012), Basis.IDENTITY, Color(0.12, 0.12, 0.13), seed, 0.2, 0.45, 0.25, 0.0)
	# 脚撑
	_tube(batch, "clutter_metal", metal, xf, Vector3(-0.24, 0.31, 0.04), Vector3(-0.42, 0.0, 0.16), 0.009, 0.008, Color(0.15, 0.15, 0.16), seed, 6 if lod == 0 else 4, 0.2, 0.5, 0.30, 0.30, true, true, 2 if lod == 0 else 1)
	# 车铃 / 打气筒
	if lod == 0:
		var xf_bell := xf * Transform3D(Basis.IDENTITY, Vector3(0.37, 1.046, 0.100))
		_lathe(batch, "clutter_metal", metal, xf_bell, [Vector2(0.026, 0.0), Vector2(0.030, 0.015), Vector2(0.022, 0.034), Vector2(0.0, 0.044)], 10, CHROME, seed, 0.15, 0.35, 0.10, 0.0, false, false)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.37, 1.040, 0.100), Vector3(0.37, 1.070, 0.100), 0.006, 0.006, CHROME * 0.7, seed, 5, 0.2, 0.45, 0.15, 0.0, true, true)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.04, 0.875, 0.040), Vector3(0.27, 0.915, 0.040), 0.014, 0.014, frame_col.darkened(0.08), seed, 7, 0.25, 0.40, 0.22, 0.16, true, true, 2)

static func _saddle(batch: CityBatch, rubber: Material, xf: Transform3D, seed: float) -> void:
	var xs: Array = [-0.350, -0.270, -0.160, -0.070, -0.015]
	var ws: Array = [0.070, 0.090, 0.078, 0.040, 0.020]
	var ys: Array = [1.000, 0.994, 0.985, 0.980, 0.978]
	var col := Color(0.075, 0.052, 0.038)
	var th := 0.030
	for k in xs.size() - 1:
		var x0 := float(xs[k])
		var x1 := float(xs[k + 1])
		var w0 := float(ws[k])
		var w1 := float(ws[k + 1])
		var y0 := float(ys[k])
		var y1 := float(ys[k + 1])
		_qd(batch, "clutter_plain", rubber, xf, Vector3(x0, y0, -w0), Vector3(x1, y1, -w1), Vector3(x1, y1, w1), Vector3(x0, y0, w0), col, seed, 0.38, 0.0, 0.22, 0.0)
		_qd(batch, "clutter_plain", rubber, xf, Vector3(x0, y0 - th, w0 * 0.82), Vector3(x1, y1 - th, w1 * 0.82), Vector3(x1, y1 - th, -w1 * 0.82), Vector3(x0, y0 - th, -w0 * 0.82), col.darkened(0.2), seed, 0.30, 0.0, 0.30, 0.0)
		for sz in [-1.0, 1.0]:
			var s: float = float(sz)
			_qd(batch, "clutter_plain", rubber, xf, Vector3(x0, y0 - th, s * w0 * 0.82), Vector3(x1, y1 - th, s * w1 * 0.82), Vector3(x1, y1, s * w1), Vector3(x0, y0, s * w0), col.darkened(0.06), seed, 0.34, 0.0, 0.26, 0.0)
	_qd(batch, "clutter_plain", rubber, xf, Vector3(-0.350, 1.000 - th, -0.070 * 0.82), Vector3(-0.350, 1.000 - th, 0.070 * 0.82), Vector3(-0.350, 1.000, 0.070), Vector3(-0.350, 1.000, -0.070), col.darkened(0.08), seed, 0.34, 0.0, 0.26, 0.0)
	_qd(batch, "clutter_plain", rubber, xf, Vector3(-0.015, 0.978 - th, 0.020 * 0.82), Vector3(-0.015, 0.978 - th, -0.020 * 0.82), Vector3(-0.015, 0.978, -0.020), Vector3(-0.015, 0.978, 0.020), col.darkened(0.08), seed, 0.34, 0.0, 0.26, 0.0)

static func _chain_case(batch: CityBatch, metal: Material, xf: Transform3D, col: Color, seed: float) -> void:
	# 全长链罩：沿 X 轴取 5 个截面，外轮廓圆滑收口
	var stations: Array = [
		[-0.690, 0.300, 0.398, 0.034],
		[-0.560, 0.282, 0.418, 0.046],
		[-0.360, 0.255, 0.438, 0.052],
		[-0.150, 0.205, 0.455, 0.056],
		[0.020, 0.225, 0.440, 0.048],
	]
	for k in stations.size() - 1:
		var a: Array = stations[k] as Array
		var b: Array = stations[k + 1] as Array
		var x0 := float(a[0])
		var y0b := float(a[1])
		var y0t := float(a[2])
		var hw0 := float(a[3])
		var x1 := float(b[0])
		var y1b := float(b[1])
		var y1t := float(b[2])
		var hw1 := float(b[3])
		for sz in [-1.0, 1.0]:
			var s: float = float(sz)
			_qd(batch, "clutter_metal", metal, xf, Vector3(x0, y0b, s * hw0), Vector3(x1, y1b, s * hw1), Vector3(x1, y1t, s * hw1), Vector3(x0, y0t, s * hw0), col, seed, 0.30, 0.46, 0.28, 0.20)
		_qd(batch, "clutter_metal", metal, xf, Vector3(x0, y0t, -hw0), Vector3(x1, y1t, -hw1), Vector3(x1, y1t, hw1), Vector3(x0, y0t, hw0), col * 1.05, seed, 0.30, 0.46, 0.22, 0.20)
		_qd(batch, "clutter_metal", metal, xf, Vector3(x0, y0b, hw0), Vector3(x1, y1b, hw1), Vector3(x1, y1b, -hw1), Vector3(x0, y0b, -hw0), col.darkened(0.15), seed, 0.30, 0.46, 0.30, 0.20)
	for st in [stations[0], stations[stations.size() - 1]]:
		var q: Array = st as Array
		var xx := float(q[0])
		var yb := float(q[1])
		var yt := float(q[2])
		var hw := float(q[3])
		_qd(batch, "clutter_metal", metal, xf, Vector3(xx, yb, -hw), Vector3(xx, yb, hw), Vector3(xx, yt, hw), Vector3(xx, yt, -hw), col.darkened(0.1), seed, 0.30, 0.46, 0.28, 0.20)
	for bx in [-0.54, -0.28, -0.06]:
		_tube(batch, "clutter_metal", metal, xf, Vector3(float(bx), 0.335, 0.053), Vector3(float(bx), 0.335, 0.062), 0.010, 0.008, CHROME * 0.7, seed, 6, 0.2, 0.45, 0.2, 0.16, true, true)

# ============================================================ 马扎（折叠凳）
static func _maza(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	var wood: Material = mats["plain"] as Material
	var cloth: Material = mats["cloth"] as Material
	var wood_col := Color(0.42, 0.29, 0.17)
	var cloth_col: Color = MAZA_CLOTH[rng.randi() % MAZA_CLOTH.size()]
	cloth_col = cloth_col.lerp(Color(0.55, 0.52, 0.45), rng.randf_range(0.0, 0.35))
	for sz in [-1.0, 1.0]:
		var s: float = float(sz)
		_beamc(batch, "clutter_plain", wood, xf, Vector3(-0.21, 0.0, s * 0.155), Vector3(0.18, 0.45, s * 0.155), 0.040, 0.016, wood_col, seed, 0.30, 0.0, 0.55, 0.10)
		_beamc(batch, "clutter_plain", wood, xf, Vector3(0.21, 0.0, s * 0.155), Vector3(-0.18, 0.45, s * 0.155), 0.040, 0.016, wood_col, seed + 1.7, 0.30, 0.0, 0.55, 0.10)
		if lod == 0:
			_tube(batch, "clutter_metal", mats["metal"] as Material, xf, Vector3(0.0, 0.235, s * 0.146), Vector3(0.0, 0.235, s * 0.180), 0.014, 0.014, CHROME * 0.68, seed, 8, 0.2, 0.5, 0.15, 0.0, true, true)
	# 座面布带
	var nseg := 8 if lod == 0 else 1
	for i in nseg:
		var t0 := float(i) / float(nseg)
		var t1 := float(i + 1) / float(nseg)
		var x0 := lerpf(0.18, -0.18, t0)
		var x1 := lerpf(0.18, -0.18, t1)
		var y0 := 0.452 - 0.030 * sin(t0 * PI)
		var y1 := 0.452 - 0.030 * sin(t1 * PI)
		_q(batch, "clutter_cloth", cloth, xf, Vector3(x0, y0, -0.16), Vector3(x1, y1, -0.16), Vector3(x1, y1, 0.16), Vector3(x0, y0, 0.16), cloth_col, seed, 0.30, 0.0, 0.35, 0.0)
	# 两端横档（木棍）
	_tube(batch, "clutter_plain", wood, xf, Vector3(0.18, 0.452, -0.175), Vector3(0.18, 0.452, 0.175), 0.014, 0.014, wood_col.darkened(0.1), seed, 8 if lod == 0 else 5, 0.30, 0.0, 0.25, 0.0, true, true, 2 if lod == 0 else 1)
	_tube(batch, "clutter_plain", wood, xf, Vector3(-0.18, 0.452, -0.175), Vector3(-0.18, 0.452, 0.175), 0.014, 0.014, wood_col.darkened(0.1), seed, 8 if lod == 0 else 5, 0.30, 0.0, 0.25, 0.0, true, true, 2 if lod == 0 else 1)
	if lod == 0:
		for bx in [0.165, -0.165]:
			_boxc(batch, "clutter_plain", wood, xf, Vector3(float(bx), 0.455, 0.0), Vector3(0.024, 0.018, 0.335), Basis.IDENTITY, wood_col.darkened(0.06), seed, 0.30, 0.0, 0.28, 0.0)
			for bz in [-0.13, 0.0, 0.13]:
				_tube(batch, "clutter_metal", mats["metal"] as Material, xf, Vector3(float(bx), 0.464, float(bz)), Vector3(float(bx), 0.472, float(bz)), 0.007, 0.006, CHROME * 0.7, seed, 6, 0.2, 0.45, 0.15, 0.0, true, true)

# ============================================================ 蜂窝煤炉 + 蜂窝煤
static func _coal_stove(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	var plain: Material = mats["plain"] as Material
	var metal: Material = mats["metal"] as Material
	var body_col := Color(0.34, 0.34, 0.32) if rng.randf() < 0.5 else Color(0.48, 0.46, 0.42)
	var band_col := Color(0.58, 0.28, 0.07) if rng.randf() < 0.5 else Color(0.60, 0.44, 0.10)
	var cols := rng.randi_range(2, 3)
	var hgts: Array = []
	for ci in cols:
		hgts.append(rng.randi_range(3, 4))
	var sides := 16 if lod == 0 else 10
	if lod == 0:
		# 三段铁皮炉身：下段 + 烤漆色带 + 上段，全部带锈蚀与近地积灰
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.145, 0.0), Vector2(0.158, 0.045), Vector2(0.158, 0.20)], sides, body_col, seed, 0.30, 0.58, 0.58, 0.16, false, false)
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.158, 0.20), Vector2(0.159, 0.265), Vector2(0.159, 0.335)], sides, band_col, seed + 0.6, 0.42, 0.55, 0.35, 0.22, false, false)
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.159, 0.335), Vector2(0.160, 0.39), Vector2(0.172, 0.42), Vector2(0.172, 0.452)], sides, body_col, seed + 1.1, 0.32, 0.58, 0.45, 0.22, false, false)
	else:
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.145, 0.0), Vector2(0.158, 0.05), Vector2(0.158, 0.40), Vector2(0.170, 0.42), Vector2(0.170, 0.45)], sides, body_col, seed, 0.30, 0.55, 0.55, 0.16, false, false)
	# 炉口顶圈（铸铁）
	_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.172, 0.452), Vector2(0.172, 0.470), Vector2(0.100, 0.470), Vector2(0.100, 0.448)], sides, Color(0.16, 0.15, 0.14), seed + 1.3, 0.25, 0.52, 0.20, 0.0, false, false)
	# 内壁耐火泥
	_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.100, 0.448), Vector2(0.098, 0.34), Vector2(0.092, 0.27)], sides, Color(0.56, 0.44, 0.32), seed + 2.2, 0.30, 0.0, 0.25, 0.30, false, false)
	# 炉膛里的蜂窝煤（上表面 + 7 个孔）
	var cy := 0.402
	var coal_segs := 14 if lod == 0 else 9
	_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.092, 0.30), Vector2(0.092, cy), Vector2(0.090, cy + 0.004)], coal_segs, Color(0.075, 0.07, 0.068), seed + 3.1, 0.25, 0.0, 0.15, 0.0, false, true)
	if lod == 0:
		for hi in 7:
			var ha := TAU * float(hi) / 6.0
			var hr := 0.0 if hi == 6 else 0.043
			var hc := Vector3(cos(ha) * hr, cy + 0.006, sin(ha) * hr)
			_disc_y(batch, "clutter_plain", plain, xf, hc, 0.013, Color(0.012, 0.012, 0.011), seed, 8, 0.0, 0.0, 0.0, 0.0)
		# 锅支脚（三个铸铁凸耳）
		for li in 3:
			var la := TAU * float(li) / 3.0 + 0.4
			_boxc(batch, "clutter_metal", metal, xf, Vector3(cos(la) * 0.128, 0.477, sin(la) * 0.128), Vector3(0.060, 0.022, 0.045), Basis(Vector3.UP, -la), Color(0.17, 0.16, 0.15), seed, 0.25, 0.55, 0.15, 0.0)
		# 两侧提手
		for sz in [-1.0, 1.0]:
			_boxc(batch, "clutter_metal", metal, xf, Vector3(0.0, 0.40, float(sz) * 0.180), Vector3(0.12, 0.035, 0.022), Basis.IDENTITY, Color(0.16, 0.15, 0.14), seed, 0.25, 0.55, 0.2, 0.0)
			_boxc(batch, "clutter_metal", metal, xf, Vector3(0.0, 0.40, float(sz) * 0.197), Vector3(0.09, 0.070, 0.016), Basis.IDENTITY, Color(0.14, 0.13, 0.12), seed, 0.25, 0.55, 0.2, 0.0)
	# 底部进风口 + 炉门
	_boxc(batch, "clutter_plain", plain, xf, Vector3(0.159, 0.075, 0.0), Vector3(0.012, 0.080, 0.105), Basis.IDENTITY, Color(0.025, 0.025, 0.025), seed, 0.0, 0.0, 0.0, 0.0)
	if lod == 0:
		_boxc(batch, "clutter_metal", metal, xf, Vector3(0.169, 0.095, 0.0), Vector3(0.010, 0.105, 0.13), Basis.IDENTITY, Color(0.18, 0.17, 0.16), seed, 0.25, 0.6, 0.25, 0.12)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.176, 0.095, -0.040), Vector3(0.176, 0.095, 0.040), 0.008, 0.008, Color(0.12, 0.11, 0.10), seed, 6, 0.2, 0.5, 0.2, 0.1, true, true)
	# 炉旁叠放的蜂窝煤（2~3 摞，放在 +X/+Z 可见侧）
	var stacks := [
		Vector2(0.285, -0.13), Vector2(0.455, 0.015), Vector2(0.290, 0.150),
	]
	for ci in cols:
		var sp: Vector2 = stacks[ci % stacks.size()] as Vector2
		var xf_stack := xf * Transform3D(Basis.IDENTITY, Vector3(sp.x, 0.0, sp.y))
		for h in int(hgts[ci]):
			var py := 0.044 + float(h) * 0.084
			_lathe(batch, "clutter_plain", plain, xf_stack, [Vector2(0.064, py - 0.040), Vector2(0.064, py + 0.038), Vector2(0.048, py + 0.044)], 12 if lod == 0 else 8, Color(0.070, 0.068, 0.066), seed + float(ci) * 2.7 + float(h) * 0.9, 0.28, 0.0, 0.30, 0.14, true, true)
		if lod == 0 and int(hgts[ci]) > 0:
			var top_y := 0.044 + float(int(hgts[ci]) - 1) * 0.084 + 0.045
			for hi in 7:
				var ha := TAU * float(hi) / 6.0
				var hr := 0.0 if hi == 6 else 0.030
				_disc_y(batch, "clutter_plain", plain, xf, Vector3(sp.x + cos(ha) * hr, top_y + 0.002, sp.y + sin(ha) * hr), 0.010, Color(0.014, 0.014, 0.013), seed, 7, 0.0, 0.0, 0.0, 0.0)
	if lod == 0:
		# 火钳（两根交叉细铁条）
		var tc := Color(0.22, 0.20, 0.19)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.10, 0.0, 0.34), Vector3(0.20, 0.56, 0.26), 0.007, 0.006, tc, seed, 5, 0.25, 0.58, 0.35, 0.25, true, true)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.17, 0.0, 0.32), Vector3(0.13, 0.56, 0.24), 0.007, 0.006, tc, seed, 5, 0.25, 0.58, 0.35, 0.25, true, true)

# ============================================================ 石墩 / 水泥墩
static func _bollard(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	var plain: Material = mats["plain"] as Material
	var col := Color(0.42, 0.41, 0.38).lerp(Color(0.52, 0.50, 0.45), rng.randf())
	var band := Color(0.56, 0.14, 0.10).lerp(col, rng.randf_range(0.25, 0.55))
	if lod == 0:
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.195, 0.0), Vector2(0.205, 0.035), Vector2(0.200, 0.075), Vector2(0.168, 0.105), Vector2(0.162, 0.335)], 14, col, seed, 0.44, 0.0, 0.58, 0.22, true, false)
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.162, 0.335), Vector2(0.163, 0.375), Vector2(0.161, 0.430)], 14, band, seed + 1.1, 0.55, 0.0, 0.35, 0.25, false, false)
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.161, 0.430), Vector2(0.184, 0.455), Vector2(0.186, 0.495), Vector2(0.166, 0.520), Vector2(0.108, 0.550), Vector2(0.050, 0.566), Vector2(0.0, 0.572)], 14, col, seed + 2.0, 0.44, 0.0, 0.55, 0.25, false, false)
	else:
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.195, 0.0), Vector2(0.195, 0.09), Vector2(0.162, 0.42), Vector2(0.180, 0.49), Vector2(0.0, 0.565)], 8, col, seed, 0.42, 0.0, 0.55, 0.22, true, false)

# ============================================================ 水缸 + 木盖 + 葫芦瓢
static func _vat(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	var plain: Material = mats["plain"] as Material
	var glaze := Color(0.19, 0.11, 0.065).lerp(Color(0.26, 0.17, 0.10), rng.randf())
	var sides := 20 if lod == 0 else 10
	if lod == 0:
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.150, 0.0), Vector2(0.185, 0.035), Vector2(0.250, 0.10), Vector2(0.292, 0.22), Vector2(0.312, 0.36), Vector2(0.305, 0.52), Vector2(0.278, 0.64), Vector2(0.282, 0.69), Vector2(0.302, 0.715), Vector2(0.288, 0.735), Vector2(0.258, 0.725), Vector2(0.245, 0.67), Vector2(0.246, 0.615)], sides, glaze, seed, 0.34, 0.0, 0.48, 0.24, true, false)
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.246, 0.620), Vector2(0.210, 0.616), Vector2(0.150, 0.613), Vector2(0.0, 0.612)], 16, Color(0.06, 0.085, 0.075), seed + 1.5, 0.15, 0.0, 0.0, 0.0, false, false)
		# 木盖（5 块木板 + 2 根横撑）
		var wood_col := Color(0.36, 0.30, 0.22)
		for i in 5:
			var px := -0.170 + float(i) * 0.085
			_boxc(batch, "clutter_plain", plain, xf, Vector3(px, 0.748, 0.0), Vector3(0.078, 0.022, 0.460 - absf(px) * 0.30), Basis(Vector3.UP, (float(i) - 2.0) * 0.015), wood_col, seed + float(i) * 1.3, 0.34, 0.0, 0.38, 0.0)
		for bz in [-0.14, 0.14]:
			_boxc(batch, "clutter_plain", plain, xf, Vector3(0.0, 0.764, float(bz)), Vector3(0.40, 0.016, 0.036), Basis.IDENTITY, wood_col.darkened(0.12), seed, 0.30, 0.0, 0.32, 0.0)
		# 葫芦瓢
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.0, 0.770), Vector2(0.045, 0.772), Vector2(0.070, 0.800), Vector2(0.066, 0.832), Vector2(0.058, 0.835), Vector2(0.056, 0.806), Vector2(0.036, 0.786), Vector2(0.0, 0.782)], 12, Color(0.68, 0.56, 0.32), seed + 5.0, 0.26, 0.0, 0.15, 0.0, false, false)
		_boxc(batch, "clutter_plain", plain, xf, Vector3(0.112, 0.824, 0.012), Vector3(0.150, 0.022, 0.024), Basis(Vector3(0.0, 0.0, 1.0), 0.24), Color(0.62, 0.50, 0.28), seed, 0.26, 0.0, 0.15, 0.0)
	else:
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.150, 0.0), Vector2(0.250, 0.10), Vector2(0.310, 0.36), Vector2(0.280, 0.65), Vector2(0.300, 0.72), Vector2(0.246, 0.67), Vector2(0.246, 0.615)], sides, glaze, seed, 0.30, 0.0, 0.45, 0.22, true, false)
		_disc_y(batch, "clutter_plain", plain, xf, Vector3(0.0, 0.615, 0.0), 0.246, Color(0.06, 0.085, 0.075), seed + 1.5, 10, 0.15, 0.0, 0.0, 0.0)
		_boxc(batch, "clutter_plain", plain, xf, Vector3(-0.08, 0.748, 0.0), Vector3(0.20, 0.022, 0.44), Basis.IDENTITY, Color(0.36, 0.30, 0.22), seed, 0.34, 0.0, 0.38, 0.0)
		_boxc(batch, "clutter_plain", plain, xf, Vector3(0.09, 0.748, 0.0), Vector3(0.18, 0.022, 0.42), Basis.IDENTITY, Color(0.34, 0.28, 0.20), seed, 0.34, 0.0, 0.38, 0.0)

# ============================================================ 草垛
static func _straw_stack(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	var plain: Material = mats["plain"] as Material
	var col := Color(0.63, 0.49, 0.23).lerp(Color(0.52, 0.40, 0.18), rng.randf())
	var prof := [Vector2(0.90, 0.0), Vector2(0.86, 0.22), Vector2(0.78, 0.44), Vector2(0.64, 0.68), Vector2(0.48, 0.92), Vector2(0.31, 1.12), Vector2(0.15, 1.30), Vector2(0.04, 1.42), Vector2(0.0, 1.44)] if lod == 0 else [Vector2(0.90, 0.0), Vector2(0.74, 0.42), Vector2(0.46, 0.92), Vector2(0.18, 1.26), Vector2(0.0, 1.44)]
	var sides := 18 if lod == 0 else 8
	for k in prof.size() - 1:
		var pr0: Vector2 = prof[k] as Vector2
		var pr1: Vector2 = prof[k + 1] as Vector2
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			var j0 := 0.78 + 0.42 * _n3(Vector3(cos(a0) * 3.0, float(k) * 1.7, sin(a0) * 3.0), seed)
			var j1 := 0.78 + 0.42 * _n3(Vector3(cos(a1) * 3.0, float(k) * 1.7, sin(a1) * 3.0), seed)
			var j0b := 0.78 + 0.42 * _n3(Vector3(cos(a0) * 3.0, float(k + 1) * 1.7, sin(a0) * 3.0), seed)
			var j1b := 0.78 + 0.42 * _n3(Vector3(cos(a1) * 3.0, float(k + 1) * 1.7, sin(a1) * 3.0), seed)
			var d0 := Vector3(cos(a0), 0.0, sin(a0))
			var d1 := Vector3(cos(a1), 0.0, sin(a1))
			var p0 := d0 * (pr0.x * j0) + Vector3(0.0, pr0.y, 0.0)
			var p1 := d1 * (pr0.x * j1) + Vector3(0.0, pr0.y, 0.0)
			var p2 := d1 * (pr1.x * j1b) + Vector3(0.0, pr1.y, 0.0)
			var p3 := d0 * (pr1.x * j0b) + Vector3(0.0, pr1.y, 0.0)
			_q(batch, "clutter_plain", plain, xf, p0, p3, p2, p1, col, seed, 0.45, 0.0, 0.50, 0.28)
	if lod == 0:
		# 草绳腰箍
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.665, 0.690), Vector2(0.695, 0.725), Vector2(0.665, 0.760)], 16, Color(0.30, 0.22, 0.12), seed + 4.0, 0.35, 0.0, 0.55, 0.28, false, false)
	# 探出的散草秆
	var nst := 60 if lod == 0 else 8
	for i in nst:
		var a := rng.randf_range(0.0, TAU)
		var h := rng.randf_range(0.10, 1.24)
		var rr := lerpf(0.88, 0.22, h / 1.4)
		var p_in := Vector3(cos(a) * rr * 0.82, h, sin(a) * rr * 0.82)
		var p_out := Vector3(cos(a) * rr * 1.22, h + rng.randf_range(-0.12, 0.16), sin(a) * rr * 1.22)
		_tube(batch, "clutter_plain", plain, xf, p_in, p_out, 0.012, 0.004, col * 1.26, seed + float(i), 4 if lod == 0 else 2, 0.40, 0.0, 0.30, 0.28)

# ============================================================ 绿漆铁皮垃圾桶
static func _trash_bin(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	var metal: Material = mats["metal"] as Material
	var g := Color(0.10, 0.28, 0.20).lerp(Color(0.14, 0.34, 0.26), rng.randf())
	var sides := 16 if lod == 0 else 9
	if lod == 0:
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.155, 0.0), Vector2(0.180, 0.035), Vector2(0.185, 0.10), Vector2(0.186, 0.30), Vector2(0.187, 0.50), Vector2(0.190, 0.58), Vector2(0.205, 0.625), Vector2(0.212, 0.655)], sides, g, seed, 0.34, 0.50, 0.62, 0.20, true, false)
		# 桶盖（略拱）+ 卷边
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.216, 0.655), Vector2(0.216, 0.675), Vector2(0.200, 0.690), Vector2(0.150, 0.708), Vector2(0.060, 0.722), Vector2(0.0, 0.726)], sides, g.darkened(0.12), seed + 1.9, 0.36, 0.48, 0.25, 0.0, false, false)
		# 三道箍
		for ry in [0.14, 0.36, 0.54]:
			var ryf: float = float(ry)
			_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.184, ryf), Vector2(0.193, ryf + 0.012), Vector2(0.193, ryf + 0.026), Vector2(0.185, ryf + 0.038)], sides, g.darkened(0.17), seed + ryf, 0.32, 0.55, 0.28, 0.0, false, false)
		# 盖顶提手
		_boxc(batch, "clutter_metal", metal, xf, Vector3(0.0, 0.742, 0.0), Vector3(0.105, 0.020, 0.022), Basis.IDENTITY, Color(0.20, 0.20, 0.20), seed, 0.25, 0.55, 0.15, 0.0)
		for hx in [-0.036, 0.036]:
			_boxc(batch, "clutter_metal", metal, xf, Vector3(float(hx), 0.730, 0.0), Vector3(0.016, 0.028, 0.020), Basis.IDENTITY, Color(0.18, 0.18, 0.18), seed, 0.25, 0.55, 0.15, 0.0)
		# 两侧提耳
		for sz in [-1.0, 1.0]:
			var s: float = float(sz)
			_boxc(batch, "clutter_metal", metal, xf, Vector3(0.0, 0.47, s * 0.198), Vector3(0.080, 0.026, 0.018), Basis.IDENTITY, Color(0.16, 0.21, 0.18), seed, 0.28, 0.55, 0.2, 0.0)
			_boxc(batch, "clutter_metal", metal, xf, Vector3(0.0, 0.47, s * 0.214), Vector3(0.052, 0.064, 0.014), Basis.IDENTITY, Color(0.14, 0.19, 0.16), seed, 0.28, 0.55, 0.2, 0.0)
		# 盖子铰链
		for hx in [-0.07, 0.07]:
			_boxc(batch, "clutter_metal", metal, xf, Vector3(float(hx), 0.662, -0.200), Vector3(0.040, 0.032, 0.022), Basis.IDENTITY, Color(0.14, 0.14, 0.14), seed, 0.25, 0.60, 0.15, 0.0)
	else:
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.155, 0.0), Vector2(0.185, 0.04), Vector2(0.186, 0.58), Vector2(0.205, 0.63), Vector2(0.205, 0.655)], sides, g, seed, 0.32, 0.50, 0.60, 0.20, true, false)
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.212, 0.655), Vector2(0.212, 0.675), Vector2(0.150, 0.705), Vector2(0.0, 0.720)], sides, g.darkened(0.12), seed + 1.9, 0.32, 0.45, 0.25, 0.0, false, false)
		_boxc(batch, "clutter_metal", metal, xf, Vector3(0.0, 0.735, 0.0), Vector3(0.11, 0.022, 0.02), Basis.IDENTITY, Color(0.20, 0.20, 0.20), seed, 0.25, 0.5, 0.15, 0.0)
