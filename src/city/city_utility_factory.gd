class_name CityUtilityFactory
extends RefCounted
## 2000s–2010s 中国城乡电力与道路照明设施工厂。
## 覆盖：混凝土电线杆（双横担、针式绝缘子、柱上变压器、杆挂钠灯）、
## 2000s–2010s 风格路灯（单臂高压钠灯 / 双挑臂钠灯 / 玉兰灯 / 灯笼灯）、下垂架空导线。
## 约定：所有几何在传入的 world_xf 局部坐标中构造：+X 沿线路/街道方向，+Y 向上，+Z 垂直街道。
## 电线杆与路灯原点位于地面中心；材质统一由 create_materials() 提供。

const DIRT := Color(0.19, 0.17, 0.14)
const RUST := Color(0.35, 0.16, 0.065)

static func create_materials() -> Dictionary:
	var m: Dictionary = {}
	m["concrete"] = _mat("Utility_Concrete", 0.92, 0.0, 0.28, false)
	m["steel"] = _mat("Utility_Steel", 0.56, 0.48, 0.46, false)
	m["wire"] = _mat("Utility_Wire", 0.70, 0.36, 0.34, false)
	m["ceramic"] = _mat("Utility_Ceramic", 0.27, 0.0, 0.58, false)
	m["wood"] = _mat("Utility_CrossarmWood", 0.88, 0.0, 0.20, false)
	m["lamp_sodium"] = _emissive("Utility_LampSodium", Color(0.50, 0.33, 0.15), Color(1.0, 0.43, 0.10), 0.0, 0.30, 0.42)
	m["lamp_white"] = _emissive("Utility_LampWarmWhite", Color(0.56, 0.55, 0.50), Color(1.0, 0.86, 0.62), 0.0, 0.34, 0.46)
	m["lamp_red"] = _emissive("Utility_LampLanternWarm", Color(0.66, 0.58, 0.36), Color(1.0, 0.88, 0.52), 0.0, 0.44, 0.50)
	return m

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

static func _emissive(nm: String, albedo: Color, emission: Color, energy: float, rough: float, spec: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.resource_name = nm
	m.albedo_color = albedo
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = rough
	m.metallic = 0.0
	m.metallic_specular = spec
	m.emission_enabled = true
	m.emission = emission
	m.emission_energy_multiplier = energy
	return m

static func apply_night(mats: Dictionary, darkness: float) -> void:
	var d := clampf(darkness, 0.0, 1.0)
	if mats.has("lamp_sodium"):
		(mats["lamp_sodium"] as StandardMaterial3D).emission_energy_multiplier = d * 8.0
	if mats.has("lamp_white"):
		(mats["lamp_white"] as StandardMaterial3D).emission_energy_multiplier = d * 5.8
	if mats.has("lamp_red"):
		(mats["lamp_red"] as StandardMaterial3D).emission_energy_multiplier = d * 4.6

static func apply_weather(mats: Dictionary, wet: float, frost: float) -> void:
	var w := clampf(wet, 0.0, 1.0)
	var fr := clampf(frost, 0.0, 1.0) * (1.0 - w * 0.4)
	if mats.has("concrete"):
		var c := mats["concrete"] as StandardMaterial3D
		c.roughness = lerpf(0.92, 0.64, w) + fr * 0.04
	if mats.has("steel"):
		var s := mats["steel"] as StandardMaterial3D
		s.roughness = lerpf(0.56, 0.30, w)
	if mats.has("wire"):
		var wr := mats["wire"] as StandardMaterial3D
		wr.roughness = lerpf(0.70, 0.42, w)

# ============================================================ 程序化做旧基础图元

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
		var low := 1.0 - clampf(p.y / 0.7, 0.0, 1.0)
		rn = clampf(rn * 0.62 + low * rust * 0.48, 0.0, 1.0)
		c = c.lerp(RUST * (0.75 + 0.5 * n), rn)
	if wear > 0.0 and n2 > 0.78:
		c = c.lerp(Color(0.80, 0.78, 0.72), clampf((n2 - 0.78) * 4.2, 0.0, 1.0) * wear)
	return c

static func _q(batch: CityBatch, key: String, mat: Material, xf: Transform3D, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, col: Color, seed: float, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.35, floor_h: float = 0.32) -> void:
	batch.quad4(key, mat, xf * p0, xf * p1, xf * p2, xf * p3, _tint(col, p0, seed, wear, rust, dirt, floor_h), _tint(col, p1, seed, wear, rust, dirt, floor_h), _tint(col, p2, seed, wear, rust, dirt, floor_h), _tint(col, p3, seed, wear, rust, dirt, floor_h))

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

static func _tube(batch: CityBatch, key: String, mat: Material, xf: Transform3D, a: Vector3, b: Vector3, r0: float, r1: float, col: Color, seed: float, segs: int = 6, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.3, floor_h: float = 0.32, cap_a: bool = false, cap_b: bool = false) -> void:
	var d := b - a
	var length := d.length()
	if length < 1e-5:
		return
	var axis := d / length
	var ref := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var u := axis.cross(ref).normalized()
	var v := axis.cross(u).normalized()
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var u0 := u * cos(a0) + v * sin(a0)
		var u1 := u * cos(a1) + v * sin(a1)
		_q(batch, key, mat, xf, a + u0 * r0, a + u1 * r0, b + u1 * r1, b + u0 * r1, col, seed, wear, rust, dirt, floor_h)
	if cap_a:
		_cap(batch, key, mat, xf, a, u, v, r0, segs, false, col, seed, wear, rust, dirt, floor_h)
	if cap_b:
		_cap(batch, key, mat, xf, b, u, v, r1, segs, true, col, seed, wear, rust, dirt, floor_h)

static func _cap(batch: CityBatch, key: String, mat: Material, xf: Transform3D, c: Vector3, u: Vector3, v: Vector3, r: float, segs: int, up: bool, col: Color, seed: float, wear: float, rust: float, dirt: float, floor_h: float) -> void:
	if r < 1e-5:
		return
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

static func _lathe(batch: CityBatch, key: String, mat: Material, xf: Transform3D, profile: Array, sides: int, col: Color, seed: float, wear: float = 0.25, rust: float = 0.0, dirt: float = 0.35, floor_h: float = 0.32, cap_bottom: bool = false, cap_top: bool = false) -> void:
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
			if r0 < 1e-5:
				var c0 := _tint(col, p0, seed, wear, rust, dirt, floor_h)
				var c2 := _tint(col, p2, seed, wear, rust, dirt, floor_h)
				var c3 := _tint(col, p3, seed, wear, rust, dirt, floor_h)
				batch.tri3(key, mat, xf * p0, xf * p3, xf * p2, c0, c3, c2)
			elif r1 < 1e-5:
				var c0b := _tint(col, p0, seed, wear, rust, dirt, floor_h)
				var c1b := _tint(col, p1, seed, wear, rust, dirt, floor_h)
				var c3b := _tint(col, p3, seed, wear, rust, dirt, floor_h)
				batch.tri3(key, mat, xf * p0, xf * p3, xf * p1, c0b, c3b, c1b)
			else:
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

# ============================================================ 导线

## 两挂点间的抛物线垂度导线（7 段折线拟合，视觉连续）。
static func build_wire(batch: CityBatch, mats: Dictionary, a: Vector3, b: Vector3, sag: float, thickness: float = 0.027, segments: int = 7) -> int:
	var wire: Material = mats["wire"] as Material
	var prev := a
	for i in range(1, segments + 1):
		var t := float(i) / float(segments)
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t) * maxf(0.35, minf(1.0, a.distance_to(b) / 28.0))
		batch.beam("utility_wire", wire, prev, p, thickness, thickness, Color(0.095, 0.095, 0.10))
		prev = p
	return segments

# ============================================================ 混凝土电线杆

static func _insulator(batch: CityBatch, mats: Dictionary, xf: Transform3D, pos: Vector3, scale_k: float, brown: bool, seed: float) -> Vector3:
	var ceramic: Material = mats["ceramic"] as Material
	var col := Color(0.36, 0.155, 0.085) if brown else Color(0.72, 0.69, 0.60)
	var r := 0.082 * scale_k if brown else 0.062 * scale_k
	var h := 0.216 * scale_k if brown else 0.172 * scale_k
	var sub := xf * Transform3D(Basis.IDENTITY, pos)
	var pin_r := 0.026 * scale_k
	var prof: Array = [
		Vector2(pin_r * 1.25, 0.0), Vector2(pin_r * 1.25, h * 0.20),
		Vector2(r, h * 0.30), Vector2(r, h * 0.44), Vector2(r * 0.58, h * 0.50),
		Vector2(r * 0.92, h * 0.60), Vector2(r * 0.92, h * 0.76), Vector2(r * 0.48, h * 0.83),
		Vector2(r * 0.36, h * 0.93), Vector2(r * 0.22, h), Vector2(0.0, h),
	]
	_lathe(batch, "utility_ceramic", ceramic, sub, prof, 8, col, seed, 0.16, 0.0, 0.22, 0.0, false, false)
	return xf * (pos + Vector3(0.0, h, 0.0))

static func build_utility_pole(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, opts: Dictionary, stats: Dictionary) -> Dictionary:
	var concrete: Material = mats["concrete"] as Material
	var steel: Material = mats["steel"] as Material
	var wood: Material = mats["wood"] as Material
	var road_sign := float(opts.get("road_sign", 1.0))
	var wood_arm := bool(opts.get("wood_arm", false))
	var arm_mat: Material = wood if wood_arm else steel
	var arm_col := Color(0.36, 0.28, 0.19) if wood_arm else Color(0.39, 0.41, 0.42)
	var steel_col := Color(0.34, 0.36, 0.37)

	# 根部混凝土护墩（略入土）
	_boxc(batch, "utility_concrete", concrete, xf, Vector3(0.0, 0.12, 0.0), Vector3(0.50, 0.34, 0.50), Basis.IDENTITY, Color(0.58, 0.57, 0.53), seed + 0.2, 0.32, 0.0, 0.65, 0.30)

	# 拔梢混凝土杆身（10 kV 常见 9 m 杆）
	var pole_prof: Array = [
		Vector2(0.185, -0.16), Vector2(0.178, 0.32), Vector2(0.160, 2.4),
		Vector2(0.136, 5.0), Vector2(0.112, 7.4), Vector2(0.095, 8.75),
		Vector2(0.075, 9.05), Vector2(0.0, 9.13),
	]
	_lathe(batch, "utility_concrete", concrete, xf, pole_prof, 9, Color(0.60, 0.59, 0.55), seed, 0.30, 0.0, 0.55, 1.25, false, false)

	# 杆号牌（黄底黑边，2000s 供电所常见样式）
	_boxc(batch, "utility_steel", steel, xf, Vector3(0.0, 2.05, road_sign * 0.185), Vector3(0.17, 0.25, 0.022), Basis.IDENTITY, Color(0.82, 0.76, 0.38), seed + 0.4, 0.40, 0.20, 0.38, 0.0)
	_boxc(batch, "utility_steel", steel, xf, Vector3(0.0, 2.05, road_sign * 0.199), Vector3(0.095, 0.12, 0.012), Basis.IDENTITY, Color(0.13, 0.13, 0.12), seed + 0.6, 0.10, 0.0, 0.1, 0.0)

	# 双层横担：上层 3 线 10 kV，下层 4 线 0.4 kV
	var top_y := 8.48
	var low_y := 7.72
	_boxc(batch, "utility_steel" if not wood_arm else "utility_wood", arm_mat, xf, Vector3(0.0, top_y, 0.0), Vector3(0.085, 0.085, 1.96), Basis.IDENTITY, arm_col, seed + 1.1, 0.28, 0.34, 0.36, 0.0)
	_boxc(batch, "utility_steel" if not wood_arm else "utility_wood", arm_mat, xf, Vector3(0.0, low_y, 0.0), Vector3(0.075, 0.075, 1.62), Basis.IDENTITY, arm_col.darkened(0.05), seed + 1.3, 0.28, 0.34, 0.36, 0.0)
	# 横担斜撑
	for sz in [-1.0, 1.0]:
		var s: float = float(sz)
		_tube(batch, "utility_steel", steel, xf, Vector3(0.0, top_y - 0.55, 0.0), Vector3(0.0, top_y - 0.04, s * 0.72), 0.022, 0.022, steel_col, seed + 1.5, 5, 0.24, 0.30, 0.20, 0.0)
		_tube(batch, "utility_steel", steel, xf, Vector3(0.0, low_y - 0.42, 0.0), Vector3(0.0, low_y - 0.035, s * 0.58), 0.019, 0.019, steel_col, seed + 1.7, 5, 0.24, 0.30, 0.20, 0.0)
	# 横担抱箍
	_boxc(batch, "utility_steel", steel, xf, Vector3(0.0, top_y, 0.0), Vector3(0.25, 0.13, 0.12), Basis.IDENTITY, Color(0.30, 0.31, 0.32), seed + 1.9, 0.22, 0.35, 0.20, 0.0)
	_boxc(batch, "utility_steel", steel, xf, Vector3(0.0, low_y, 0.0), Vector3(0.22, 0.12, 0.11), Basis.IDENTITY, Color(0.30, 0.31, 0.32), seed + 2.0, 0.22, 0.35, 0.20, 0.0)

	var anchors: Array = []
	for z_off in [-0.84, 0.0, 0.84]:
		anchors.append(_insulator(batch, mats, xf, Vector3(0.0, top_y + 0.045, float(z_off)), 1.0, true, seed + 2.1 + float(z_off)))
	for z_off in [-0.58, -0.20, 0.20, 0.58]:
		anchors.append(_insulator(batch, mats, xf, Vector3(0.0, low_y + 0.04, float(z_off)), 0.74, false, seed + 2.8 + float(z_off)))

	var out := {"anchors": anchors, "light": null, "has_transformer": false}
	# 柱上变压器（约占 15–25%）
	if bool(opts.get("transformer", false)):
		out["has_transformer"] = true
		stats["transformer_poles"] = int(stats.get("transformer_poles", 0)) + 1
		var tz := road_sign * 0.46
		var ty := 6.35
		var tank_col := Color(0.48, 0.50, 0.49)
		var tank_xf := xf * Transform3D(Basis.IDENTITY, Vector3(0.0, ty, tz))
		_lathe(batch, "utility_steel", steel, tank_xf, [Vector2(0.0, -0.52), Vector2(0.24, -0.52), Vector2(0.30, -0.42), Vector2(0.30, 0.42), Vector2(0.23, 0.52), Vector2(0.0, 0.52)], 10, tank_col, seed + 3.1, 0.26, 0.42, 0.32, 0.0, true, true)
		for fi in 8:
			var fa := TAU * float(fi) / 8.0
			var fdir := Vector3(cos(fa), 0.0, sin(fa))
			var fc := Vector3(fdir.x * 0.305, 0.0, fdir.z * 0.305)
			var fb := Basis(Vector3.UP, -fa)
			_boxc(batch, "utility_steel", steel, tank_xf, fc, Vector3(0.055, 0.58, 0.075), fb, Color(0.40, 0.42, 0.42), seed + 3.3 + float(fi), 0.26, 0.45, 0.32, 0.0)
		# 高压瓷套管 3 只（沿罐顶排布）
		for bi in 3:
			var boff := -0.15 + float(bi) * 0.15
			var bx := tank_xf * Transform3D(Basis.IDENTITY, Vector3(boff, 0.52, 0.0))
			_lathe(batch, "utility_ceramic", mats["ceramic"] as Material, bx, [Vector2(0.030, 0.0), Vector2(0.050, 0.045), Vector2(0.032, 0.085), Vector2(0.055, 0.13), Vector2(0.030, 0.17), Vector2(0.0, 0.20)], 7, Color(0.44, 0.22, 0.12), seed + 3.6 + float(bi), 0.14, 0.0, 0.18, 0.0, false, false)
		# 支架与熔断器箱
		_boxc(batch, "utility_steel", steel, xf, Vector3(0.0, ty + 0.42, tz * 0.5), Vector3(0.10, 0.12, 0.62), Basis.IDENTITY, Color(0.32, 0.33, 0.34), seed + 3.8, 0.26, 0.38, 0.25, 0.0)
		_boxc(batch, "utility_steel", steel, xf, Vector3(0.0, ty - 0.45, tz * 0.48), Vector3(0.10, 0.10, 0.54), Basis.IDENTITY, Color(0.32, 0.33, 0.34), seed + 3.9, 0.26, 0.38, 0.25, 0.0)
		_boxc(batch, "utility_steel", steel, xf, Vector3(0.17, ty + 0.34, road_sign * 0.27), Vector3(0.16, 0.36, 0.12), Basis.IDENTITY, Color(0.30, 0.32, 0.32), seed + 4.1, 0.25, 0.35, 0.25, 0.0)
		# 下引电缆
		_tube(batch, "utility_wire", mats["wire"] as Material, xf, Vector3(0.13, ty - 0.45, tz * 0.7), Vector3(0.13, 4.25, 0.12), 0.022, 0.022, Color(0.075, 0.075, 0.08), seed + 4.2, 5, 0.2, 0.0, 0.25, 0.0)

	# 杆挂钠灯（老城区/乡镇常见：在电杆上夹装 1.5 m 挑臂）
	if bool(opts.get("clamp_lamp", false)):
		var hz := road_sign
		var arm_pts: Array = [
			Vector3(0.0, 6.55, 0.0), Vector3(0.0, 6.86, hz * 0.38),
			Vector3(0.0, 7.06, hz * 0.92), Vector3(0.0, 7.10, hz * 1.42),
		]
		for i in arm_pts.size() - 1:
			_tube(batch, "utility_steel", steel, xf, arm_pts[i] as Vector3, arm_pts[i + 1] as Vector3, 0.032, 0.028, steel_col, seed + 5.0 + float(i), 6, 0.24, 0.28, 0.25, 0.0)
		_boxc(batch, "utility_steel", steel, xf, Vector3(0.0, 6.55, 0.0), Vector3(0.24, 0.10, 0.24), Basis.IDENTITY, Color(0.30, 0.31, 0.32), seed + 5.4, 0.22, 0.35, 0.2, 0.0)
		var head_local := Vector3(0.0, 7.00, hz * 1.86)
		_cobra_head(batch, mats, xf, head_local, hz, 0.85, seed + 5.6, false)
		out["light"] = {"pos": xf * (head_local + Vector3(0.0, -0.17, hz * 0.05)), "color": Color(1.0, 0.56, 0.23), "energy": 1.5, "range": 15.0, "kind": "sodium"}
		stats["pole_lamps"] = int(stats.get("pole_lamps", 0)) + 1
	return out

# ============================================================ 路灯

static func _cobra_head(batch: CityBatch, mats: Dictionary, xf: Transform3D, center_local: Vector3, dir_sign: float, scale_k: float, seed: float, warm_white: bool) -> void:
	var steel: Material = mats["steel"] as Material
	var lens_mat: Material = mats["lamp_white"] as Material if warm_white else mats["lamp_sodium"] as Material
	var body_col := Color(0.36, 0.39, 0.41)
	var s := scale_k
	var b := Basis.IDENTITY
	# 灯壳（纵向沿局部 Z）
	_boxc(batch, "utility_steel", steel, xf, center_local, Vector3(0.25 * s, 0.13 * s, 0.54 * s), b, body_col, seed, 0.24, 0.30, 0.26, 0.0)
	_boxc(batch, "utility_steel", steel, xf, center_local + Vector3(0.0, 0.085 * s, -dir_sign * 0.02 * s), Vector3(0.20 * s, 0.055 * s, 0.42 * s), b, body_col.lightened(0.06), seed + 0.3, 0.24, 0.28, 0.20, 0.0)
	_boxc(batch, "utility_steel", steel, xf, center_local + Vector3(0.0, -0.015 * s, dir_sign * 0.29 * s), Vector3(0.22 * s, 0.095 * s, 0.15 * s), b, body_col.darkened(0.06), seed + 0.5, 0.24, 0.30, 0.24, 0.0)
	# 底部灯罩（发光面）
	var lens_col := Color(0.92, 0.78, 0.50) if warm_white else Color(0.95, 0.60, 0.26)
	_boxc(batch, "utility_lamp_white" if warm_white else "utility_lamp_sodium", lens_mat, xf, center_local + Vector3(0.0, -0.088 * s, dir_sign * 0.02 * s), Vector3(0.205 * s, 0.035 * s, 0.45 * s), b, lens_col, seed + 0.7, 0.0, 0.0, 0.0, 0.0)
	for sx in [-1.0, 1.0]:
		var sxf: float = float(sx)
		_boxc(batch, "utility_steel", steel, xf, center_local + Vector3(sxf * 0.118 * s, -0.070 * s, dir_sign * 0.02 * s), Vector3(0.026 * s, 0.040 * s, 0.49 * s), b, body_col.darkened(0.12), seed + 0.8, 0.22, 0.32, 0.22, 0.0)
	for ri in 3:
		_boxc(batch, "utility_steel", steel, xf, center_local + Vector3(0.0, 0.095 * s, -dir_sign * (0.12 + float(ri) * 0.055) * s), Vector3(0.16 * s, 0.045 * s, 0.026 * s), b, body_col.darkened(0.10), seed + 0.9 + float(ri), 0.20, 0.32, 0.20, 0.0)

static func _lamp_base(batch: CityBatch, mats: Dictionary, xf: Transform3D, col: Color, seed: float, base_r: float, plinth_r: float) -> void:
	var steel: Material = mats["steel"] as Material
	_lathe(batch, "utility_concrete", mats["concrete"] as Material, xf, [Vector2(plinth_r, 0.0), Vector2(plinth_r, 0.14), Vector2(plinth_r - 0.04, 0.23), Vector2(base_r + 0.03, 0.27), Vector2(base_r, 0.34)], 8, Color(0.55, 0.54, 0.50), seed + 0.2, 0.28, 0.0, 0.55, 0.28, true, false)
	_lathe(batch, "utility_steel", steel, xf, [Vector2(base_r + 0.02, 0.26), Vector2(base_r + 0.02, 0.40), Vector2(base_r - 0.015, 0.46)], 8, col.darkened(0.08), seed + 0.4, 0.22, 0.26, 0.30, 0.20, false, false)

static func _steel_pole(batch: CityBatch, mats: Dictionary, xf: Transform3D, height: float, base_r: float, top_r: float, col: Color, seed: float, has_plinth: bool = true) -> void:
	var steel: Material = mats["steel"] as Material
	if has_plinth:
		_lamp_base(batch, mats, xf, col, seed, base_r, base_r + 0.15)
	var prof: Array = [
		Vector2(base_r, 0.28 if has_plinth else 0.0),
		Vector2(base_r * 0.96, 1.3),
		Vector2(base_r * 0.82, height * 0.48),
		Vector2(top_r * 1.25, height * 0.82),
		Vector2(top_r, height),
	]
	_lathe(batch, "utility_steel", steel, xf, prof, 9, col, seed + 0.7, 0.24, 0.20, 0.40, 0.52, false, true)
	_boxc(batch, "utility_steel", steel, xf, Vector3(0.0, 1.05, -base_r * 0.96), Vector3(0.10, 0.26, 0.025), Basis.IDENTITY, col.darkened(0.24), seed + 0.9, 0.20, 0.28, 0.25, 0.0)

static func _curved_arm(batch: CityBatch, mats: Dictionary, xf: Transform3D, pts: Array, r0: float, r1: float, col: Color, seed: float) -> void:
	var steel: Material = mats["steel"] as Material
	for i in pts.size() - 1:
		var t0 := float(i) / float(maxi(1, pts.size() - 1))
		var t1 := float(i + 1) / float(maxi(1, pts.size() - 1))
		_tube(batch, "utility_steel", steel, xf, pts[i] as Vector3, pts[i + 1] as Vector3, lerpf(r0, r1, t0), lerpf(r0, r1, t1), col, seed + float(i) * 0.3, 7, 0.22, 0.24, 0.26, 0.0)

static func _globe(batch: CityBatch, mats: Dictionary, xf: Transform3D, center: Vector3, radius: float, seed: float) -> void:
	var mat: Material = mats["lamp_white"] as Material
	var prof: Array = []
	for i in 6:
		var a := -PI * 0.5 + PI * float(i) / 5.0
		prof.append(Vector2(cos(a) * radius, sin(a) * radius))
	var sub := xf * Transform3D(Basis.IDENTITY, center)
	_lathe(batch, "utility_lamp_white", mat, sub, prof, 9, Color(0.96, 0.90, 0.74), seed, 0.0, 0.0, 0.0, 0.0, false, false)
	var steel: Material = mats["steel"] as Material
	_lathe(batch, "utility_steel", steel, sub, [Vector2(radius * 0.55, -radius - 0.035), Vector2(radius * 0.55, -radius - 0.01), Vector2(0.0, -radius - 0.01)], 8, Color(0.34, 0.36, 0.38), seed + 0.2, 0.2, 0.25, 0.2, 0.0, false, false)
	_lathe(batch, "utility_steel", steel, sub, [Vector2(radius * 0.40, radius + 0.005), Vector2(radius * 0.42, radius + 0.055), Vector2(radius * 0.18, radius + 0.095), Vector2(0.0, radius + 0.10)], 8, Color(0.34, 0.36, 0.38), seed + 0.3, 0.2, 0.25, 0.2, 0.0, false, true)

static func _build_sodium_single(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, opts: Dictionary, stats: Dictionary) -> Array:
	var road := float(opts.get("road_sign", -1.0))
	var rural := bool(opts.get("rural", false))
	var palette: Array = [Color(0.42, 0.46, 0.49), Color(0.32, 0.34, 0.36), Color(0.50, 0.51, 0.50)]
	if rural:
		palette = [Color(0.36, 0.38, 0.38), Color(0.31, 0.32, 0.33), Color(0.43, 0.44, 0.43)]
	var col: Color = palette[rng.randi() % palette.size()]
	var h := 6.35 if rural else 7.15
	var arm_len := 1.55 if rural else 1.92
	_steel_pole(batch, mats, xf, h - 0.25, 0.13 if rural else 0.15, 0.062, col, seed)
	var by := h - 0.28
	var k := arm_len / 1.92
	var pts: Array = [
		Vector3(0.0, by, 0.0), Vector3(0.0, by + 0.30, road * 0.36 * k),
		Vector3(0.0, by + 0.48, road * 0.72 * k),
		Vector3(0.0, by + 0.52, road * 1.12 * k),
		Vector3(0.0, by + 0.46, road * arm_len),
	]
	_curved_arm(batch, mats, xf, pts, 0.060, 0.036, col, seed + 1.0)
	var head_local := Vector3(0.0, by + 0.41, road * (arm_len + 0.25))
	_cobra_head(batch, mats, xf, head_local, road, 1.0, seed + 1.3, false)
	stats["lamps"] = int(stats.get("lamps", 0)) + 1
	stats["lamps_sodium"] = int(stats.get("lamps_sodium", 0)) + 1
	if rural:
		stats["lamps_rural"] = int(stats.get("lamps_rural", 0)) + 1
	return [{"pos": xf * (head_local + Vector3(0.0, -0.18, road * 0.05)), "color": Color(1.0, 0.55, 0.22), "energy": 1.45, "range": 17.0, "kind": "sodium"}]

static func _build_sodium_double(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, opts: Dictionary, stats: Dictionary) -> Array:
	var road := float(opts.get("road_sign", -1.0))
	var palette: Array = [Color(0.30, 0.36, 0.42), Color(0.32, 0.34, 0.36), Color(0.40, 0.42, 0.41)]
	var col: Color = palette[rng.randi() % palette.size()]
	var h := 7.75
	_steel_pole(batch, mats, xf, h - 0.25, 0.16, 0.064, col, seed)
	var by := h - 0.30
	var pts: Array = [
		Vector3(0.0, by, 0.0), Vector3(0.0, by + 0.30, road * 0.40),
		Vector3(0.0, by + 0.50, road * 0.82), Vector3(0.0, by + 0.54, road * 1.26),
		Vector3(0.0, by + 0.47, road * 1.72),
	]
	_curved_arm(batch, mats, xf, pts, 0.064, 0.038, col, seed + 1.0)
	var head_a := Vector3(0.0, by + 0.42, road * 1.98)
	_cobra_head(batch, mats, xf, head_a, road, 1.0, seed + 1.2, false)
	var pts2: Array = [
		Vector3(0.0, by + 0.10, 0.0), Vector3(0.0, by + 0.30, -road * 0.20),
		Vector3(0.0, by + 0.40, -road * 0.38),
	]
	_curved_arm(batch, mats, xf, pts2, 0.048, 0.032, col, seed + 2.0)
	var head_b := Vector3(0.0, by + 0.37, -road * 0.53)
	_cobra_head(batch, mats, xf, head_b, -road, 0.66, seed + 2.2, false)
	stats["lamps"] = int(stats.get("lamps", 0)) + 1
	stats["lamps_sodium"] = int(stats.get("lamps_sodium", 0)) + 1
	stats["lamps_double"] = int(stats.get("lamps_double", 0)) + 1
	return [
		{"pos": xf * (head_a + Vector3(0.0, -0.18, road * 0.05)), "color": Color(1.0, 0.55, 0.22), "energy": 1.55, "range": 19.0, "kind": "sodium"},
		{"pos": xf * (head_b + Vector3(0.0, -0.13, -road * 0.03)), "color": Color(1.0, 0.58, 0.25), "energy": 0.85, "range": 13.0, "kind": "sodium"},
	]

static func _build_yulan(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, opts: Dictionary, stats: Dictionary) -> Array:
	var steel: Material = mats["steel"] as Material
	# 参考图：银白/浅灰灯杆 + 金色花冠 + 白色乳白球罩。
	var palette: Array = [Color(0.69, 0.72, 0.73), Color(0.64, 0.67, 0.69), Color(0.58, 0.63, 0.66)]
	var col: Color = palette[rng.randi() % palette.size()]
	var gold := Color(0.62, 0.48, 0.21)
	var h := 6.55
	_steel_pole(batch, mats, xf, h, 0.145, 0.070, col, seed, true)
	_lathe(batch, "utility_steel", steel, xf, [Vector2(0.10, h - 0.04), Vector2(0.20, h + 0.04), Vector2(0.24, h + 0.15), Vector2(0.17, h + 0.24), Vector2(0.08, h + 0.27)], 10, gold, seed + 0.8, 0.22, 0.24, 0.3, 0.0, false, true)
	_tube(batch, "utility_steel", steel, xf, Vector3(0.0, h + 0.18, 0.0), Vector3(0.0, h + 0.64, 0.0), 0.046, 0.038, gold, seed + 0.9, 7, 0.22, 0.22, 0.26, 0.0)
	_globe(batch, mats, xf, Vector3(0.0, h + 0.88, 0.0), 0.25, seed + 1.0)
	var n := 5
	var ring_r := 0.66
	for i in n:
		var ang := TAU * float(i) / float(n) + 0.25
		var end := Vector3(cos(ang) * ring_r, h + 0.30, sin(ang) * ring_r)
		var pts: Array = [
			Vector3(cos(ang) * 0.16, h + 0.13, sin(ang) * 0.16),
			Vector3(cos(ang) * 0.34, h + 0.34, sin(ang) * 0.34),
			Vector3(cos(ang) * 0.54, h + 0.43, sin(ang) * 0.54),
			end,
		]
		_curved_arm(batch, mats, xf, pts, 0.038, 0.026, gold, seed + 1.5 + float(i))
		var cup := xf * Transform3D(Basis.IDENTITY, end + Vector3(0.0, 0.02, 0.0))
		_lathe(batch, "utility_steel", steel, cup, [Vector2(0.07, -0.02), Vector2(0.13, 0.03), Vector2(0.14, 0.09), Vector2(0.08, 0.13)], 8, gold.darkened(0.06), seed + 2.0 + float(i), 0.2, 0.24, 0.24, 0.0, false, false)
		_globe(batch, mats, xf, end + Vector3(0.0, 0.28, 0.0), 0.172, seed + 2.5 + float(i))
	stats["lamps"] = int(stats.get("lamps", 0)) + 1
	stats["lamps_yulan"] = int(stats.get("lamps_yulan", 0)) + 1
	return [{"pos": xf * Vector3(0.0, h + 0.82, 0.0), "color": Color(1.0, 0.86, 0.64), "energy": 1.8, "range": 22.0, "kind": "white"}]

static func _build_lantern(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, opts: Dictionary, stats: Dictionary) -> Array:
	## 参考图：灯杆顶部为钠灯挑臂，灯杆两侧各竖排三只灯笼（浅黄灯罩、金色上下口、流苏），左右对称。
	var road := float(opts.get("road_sign", -1.0))
	var steel: Material = mats["steel"] as Material
	var warm_mat: Material = mats["lamp_red"] as Material
	var palette: Array = [Color(0.34, 0.39, 0.43), Color(0.31, 0.32, 0.33), Color(0.42, 0.43, 0.42)]
	var col: Color = palette[rng.randi() % palette.size()]
	var h := 7.15
	_steel_pole(batch, mats, xf, h - 0.25, 0.15, 0.064, col, seed)
	var by := h - 0.28
	var pts: Array = [
		Vector3(0.0, by, 0.0), Vector3(0.0, by + 0.30, road * 0.36),
		Vector3(0.0, by + 0.48, road * 0.72), Vector3(0.0, by + 0.52, road * 1.12),
		Vector3(0.0, by + 0.46, road * 1.92),
	]
	_curved_arm(batch, mats, xf, pts, 0.060, 0.036, col, seed + 1.0)
	var head_local := Vector3(0.0, by + 0.41, road * 2.17)
	_cobra_head(batch, mats, xf, head_local, road, 1.0, seed + 1.3, false)
	var lights: Array = [{"pos": xf * (head_local + Vector3(0.0, -0.18, road * 0.05)), "color": Color(1.0, 0.55, 0.22), "energy": 1.45, "range": 17.0, "kind": "sodium"}]
	# 横担沿街道方向（局部 X），两侧灯笼列位于 x=±0.55，不占人行道外侧净宽。
	var bar_y := 6.48
	var col_x := 0.55
	_tube(batch, "utility_steel", steel, xf, Vector3(-0.70, bar_y, 0.0), Vector3(0.70, bar_y, 0.0), 0.030, 0.030, Color(0.30, 0.31, 0.32), seed + 1.8, 6, 0.22, 0.30, 0.24, 0.0)
	_boxc(batch, "utility_steel", steel, xf, Vector3(0.0, bar_y, 0.0), Vector3(0.20, 0.11, 0.19), Basis.IDENTITY, Color(0.28, 0.29, 0.30), seed + 1.9, 0.22, 0.32, 0.22, 0.0)
	for sz in [-1.0, 1.0]:
		var s: float = float(sz)
		var lx := s * col_x
		for li in 3:
			var ly := 6.10 - float(li) * 0.41
			# 吊杆/绳结
			_tube(batch, "utility_steel", steel, xf, Vector3(lx, ly + 0.19, 0.0), Vector3(lx, bar_y, 0.0), 0.010, 0.010, Color(0.34, 0.31, 0.25), seed + 2.0 + s + float(li) * 0.2, 5, 0.18, 0.25, 0.15, 0.0)
			var prof: Array = [
				Vector2(0.0, -0.175), Vector2(0.105, -0.175), Vector2(0.190, -0.095),
				Vector2(0.218, 0.0), Vector2(0.190, 0.095), Vector2(0.105, 0.175), Vector2(0.0, 0.175),
			]
			var body_xf := xf * Transform3D(Basis.IDENTITY, Vector3(lx, ly, 0.0))
			_lathe(batch, "utility_lamp_warm", warm_mat, body_xf, prof, 10, Color(0.96, 0.86, 0.58), seed + 3.0 + s + float(li) * 0.17, 0.0, 0.0, 0.0, 0.0, false, false)
			for cap_y in [-0.180, 0.180]:
				var cy: float = float(cap_y)
				_lathe(batch, "utility_steel", steel, body_xf, [Vector2(0.0, cy - 0.022), Vector2(0.105, cy - 0.022), Vector2(0.105, cy + 0.022), Vector2(0.0, cy + 0.022)], 8, Color(0.66, 0.50, 0.18), seed + 3.3 + s + cy + float(li) * 0.1, 0.20, 0.22, 0.2, 0.0, true, true)
			_tube(batch, "utility_wire", mats["wire"] as Material, xf, Vector3(lx, ly - 0.19, 0.0), Vector3(lx, ly - 0.43, 0.0), 0.013, 0.008, Color(0.74, 0.56, 0.24), seed + 3.6 + s + float(li) * 0.2, 5, 0.2, 0.0, 0.2, 0.0)
		lights.append({"pos": xf * Vector3(lx, 5.70, 0.0), "color": Color(1.0, 0.88, 0.56), "energy": 1.05, "range": 12.0, "kind": "warm"})
	stats["lamps"] = int(stats.get("lamps", 0)) + 1
	stats["lamps_sodium"] = int(stats.get("lamps_sodium", 0)) + 1
	stats["lamps_lantern"] = int(stats.get("lamps_lantern", 0)) + 1
	return lights

## 构建一盏 2000s–2010s 风格路灯，返回灯头世界坐标光点数组（供夜间照明池使用）。
static func build_street_lamp(batch: CityBatch, mats: Dictionary, xf: Transform3D, style: String, rng: RandomNumberGenerator, stats: Dictionary, opts: Dictionary = {}) -> Array:
	var seed := rng.randf_range(0.0, 100.0)
	match style:
		"yulan":
			return _build_yulan(batch, mats, xf, seed, rng, opts, stats)
		"lantern":
			return _build_lantern(batch, mats, xf, seed, rng, opts, stats)
		"sodium_double":
			return _build_sodium_double(batch, mats, xf, seed, rng, opts, stats)
		_:
			return _build_sodium_single(batch, mats, xf, seed, rng, opts, stats)
