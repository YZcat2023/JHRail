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
	Color(0.035, 0.04, 0.045), Color(0.04, 0.045, 0.05), Color(0.04, 0.045, 0.05),
	Color(0.045, 0.115, 0.08), Color(0.055, 0.085, 0.145),
]
const MAZA_CLOTH := [Color(0.16, 0.22, 0.32), Color(0.46, 0.40, 0.26), Color(0.30, 0.12, 0.10)]

static var _detail_shader: Shader

static func create_materials() -> Dictionary:
	var mats: Dictionary = {}
	mats["plain"] = _mat("Clutter_Plain", 0.88, 0.0, 0.22, false, 42.0, 0.22, 6.5, 0.18, 0.10, 0.0, 0.10, 0.0)
	mats["plastic"] = _mat("Clutter_Plastic", 0.38, 0.0, 0.55, false, 56.0, 0.07, 7.0, 0.22, 0.045, 0.0, 0.10, 0.0)
	mats["metal"] = _mat("Clutter_Metal", 0.44, 0.55, 0.55, false, 46.0, 0.14, 8.5, 0.26, 0.07, 0.0, 0.20, 0.10)
	mats["cloth"] = _mat("Clutter_Cloth", 0.95, 0.0, 0.10, true, 76.0, 0.18, 9.0, 0.20, 0.05, 0.0, 0.04, 0.0)
	mats["ceramic"] = _mat("Clutter_Ceramic", 0.32, 0.0, 0.65, false, 64.0, 0.06, 5.0, 0.18, 0.035, 0.0, 0.14, 0.0)
	return mats

static func _get_detail_shader() -> Shader:
	if _detail_shader != null:
		return _detail_shader
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_back;
uniform float grain_scale = 46.0;
uniform float grain_amount = 0.16;
uniform float mottle_scale = 7.0;
uniform float mottle_amount = 0.20;
uniform float speckle_amount = 0.06;
uniform float roughness_base = 0.8;
uniform float roughness_var = 0.12;
uniform float metallic_base = 0.0;
uniform float metallic_var = 0.0;
uniform float specular_base = 0.4;
uniform float rust_amount = 0.0;
uniform float weave_strength = 0.0;
varying vec3 obj_pos;
float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}
float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash31(i + vec3(0.0, 0.0, 0.0));
	float b = hash31(i + vec3(1.0, 0.0, 0.0));
	float c = hash31(i + vec3(0.0, 1.0, 0.0));
	float d = hash31(i + vec3(1.0, 1.0, 0.0));
	float e = hash31(i + vec3(0.0, 0.0, 1.0));
	float g = hash31(i + vec3(1.0, 0.0, 1.0));
	float h = hash31(i + vec3(0.0, 1.0, 1.0));
	float k = hash31(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(a, b, f.x), mix(c, d, f.x), f.y), mix(mix(e, g, f.x), mix(h, k, f.x), f.y), f.z);
}
void vertex() { obj_pos = VERTEX; }
void fragment() {
	vec3 base = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	float n1 = vnoise(obj_pos * grain_scale);
	float n2 = vnoise(obj_pos * mottle_scale + vec3(13.1, 4.7, 8.3));
	float micro = (n1 - 0.5) * grain_amount + (n2 - 0.5) * mottle_amount;
	base *= 1.0 + micro;
	float sp = step(1.0 - speckle_amount * 0.45, hash31(floor(obj_pos * grain_scale * 2.4) + 3.1));
	base *= 1.0 - sp * speckle_amount * 1.9;
	if (weave_strength > 0.0) {
		float wx = sin(obj_pos.x * 165.0 + sin(obj_pos.y * 41.0) * 1.4);
		float wy = sin(obj_pos.y * 165.0 + sin(obj_pos.x * 37.0) * 1.4);
		base *= 1.0 + (wx * wy) * weave_strength;
	}
	if (rust_amount > 0.0) {
		float rn = smoothstep(1.0 - rust_amount, 1.0 - rust_amount + 0.10, vnoise(obj_pos * vec3(17.0, 5.0, 17.0) + vec3(1.7, 9.1, 4.3)));
		float streak = vnoise(obj_pos * vec3(5.0, 1.0, 5.0) + vec3(3.3, 1.1, 7.7));
		rn = clamp(rn + smoothstep(0.72, 0.92, streak) * 0.35, 0.0, 1.0);
		base = mix(base, vec3(0.24, 0.085, 0.022), rn * 0.62);
	}
	ALBEDO = base;
	ROUGHNESS = clamp(roughness_base + (0.5 - n1) * roughness_var + (n2 - 0.5) * 0.22, 0.06, 1.0);
	METALLIC = clamp(metallic_base + (n2 - 0.55) * metallic_var, 0.0, 1.0);
	SPECULAR = specular_base;
}"""
	_detail_shader = sh
	return sh

static func _mat(nm: String, rough: float, metal: float, spec: float, double_sided: bool, grain_scale: float = 46.0, grain_amount: float = 0.16, mottle_scale: float = 7.0, mottle_amount: float = 0.20, speckle_amount: float = 0.06, weave_strength: float = 0.0, roughness_var: float = 0.12, rust_amount: float = 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.resource_name = nm
	m.shader = _get_detail_shader()
	m.set_shader_parameter("grain_scale", grain_scale)
	m.set_shader_parameter("grain_amount", grain_amount)
	m.set_shader_parameter("mottle_scale", mottle_scale)
	m.set_shader_parameter("mottle_amount", mottle_amount)
	m.set_shader_parameter("speckle_amount", speckle_amount)
	m.set_shader_parameter("roughness_base", rough)
	m.set_shader_parameter("roughness_var", roughness_var)
	m.set_shader_parameter("metallic_base", metal)
	m.set_shader_parameter("metallic_var", 0.18 if metal > 0.0 else 0.0)
	m.set_shader_parameter("specular_base", spec)
	m.set_shader_parameter("rust_amount", rust_amount)
	m.set_shader_parameter("weave_strength", weave_strength)
	if double_sided:
		m.shader = _get_detail_shader_double()
	return m

static var _detail_shader_double: Shader

static func _get_detail_shader_double() -> Shader:
	if _detail_shader_double != null:
		return _detail_shader_double
	var sh := Shader.new()
	sh.code = _get_detail_shader().code.replace("cull_back", "cull_disabled")
	_detail_shader_double = sh
	return sh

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
	# 2000s 珠江式红色方凳：座高约 30 cm、座面 35 cm，厚卷边 + 内凹座面 + 拱形围板 + 厚腿。
	var H := 0.305
	var top := 0.175
	var bot := 0.205
	var yt := H - 0.036
	var leg_inset := 0.040
	if lod == 1:
		_boxc(batch, key, mat, xf, Vector3(0.0, H - 0.018, 0.0), Vector3(top * 2.0, 0.036, top * 2.0), Basis.IDENTITY, col, seed, 0.30, 0.0, 0.20, 0.0)
		_boxc(batch, key, mat, xf, Vector3(0.0, yt - 0.048, 0.0), Vector3(top * 2.0 - 0.025, 0.096, top * 2.0 - 0.025), Basis.IDENTITY, col, seed, 0.25, 0.0, 0.40, 0.16)
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_beamc(batch, key, mat, xf, Vector3(float(sx) * bot, 0.0, float(sz) * bot), Vector3(float(sx) * (top - leg_inset), yt, float(sz) * (top - leg_inset)), 0.056, 0.056, col.darkened(0.04), seed, 0.22, 0.0, 0.58, 0.10)
		return
	# 座面 5×5 细分：外圈为厚边框，中间内凹 7 mm，倒角处自然过渡。
	var inset := 0.032
	var mid := 0.070
	var coords: Array = [-top, -inset, -mid, mid, inset, top]
	for ix in 5:
		for iz in 5:
			var x0 := float(coords[ix])
			var x1 := float(coords[ix + 1])
			var z0 := float(coords[iz])
			var z1 := float(coords[iz + 1])
			var inner := ix > 0 and ix < 4 and iz > 0 and iz < 4
			var yy := H - (0.0075 if inner else 0.0)
			var cc := col * (0.94 if inner else 1.05)
			_q(batch, key, mat, xf, Vector3(x0, yy, z1), Vector3(x1, yy, z1), Vector3(x1, yy, z0), Vector3(x0, yy, z0), cc, seed, 0.42, 0.0, 0.18, 0.0)
	var sides := [
		[Vector3(0, 0, 1), Vector3(1, 0, 0)], [Vector3(0, 0, -1), Vector3(-1, 0, 0)],
		[Vector3(1, 0, 0), Vector3(0, 0, -1)], [Vector3(-1, 0, 0), Vector3(0, 0, 1)],
	]
	for sd in sides:
		var n: Vector3 = sd[0] as Vector3
		var t: Vector3 = sd[1] as Vector3
		# 座面四周倒角（外向绕序）与座面下沿立面。
		_q(batch, key, mat, xf, n * (top - 0.012) + t * (-top) + Vector3(0, H - 0.012, 0), n * (top - 0.012) + t * top + Vector3(0, H - 0.012, 0), n * top + t * top + Vector3(0, H, 0), n * top + t * (-top) + Vector3(0, H, 0), col * 1.03, seed, 0.35, 0.0, 0.15, 0.0)
		_q(batch, key, mat, xf, n * top + t * (-top) + Vector3(0, yt, 0), n * top + t * top + Vector3(0, yt, 0), n * top + t * top + Vector3(0, H - 0.012, 0), n * top + t * (-top) + Vector3(0, H - 0.012, 0), col, seed, 0.38, 0.0, 0.20, 0.0)
		# 座面下卷边内收，避免侧壁一根直筒。
		_q(batch, key, mat, xf, n * (top - 0.018) + t * (-top + 0.008) + Vector3(0, yt - 0.018, 0), n * (top - 0.018) + t * (top - 0.008) + Vector3(0, yt - 0.018, 0), n * top + t * top + Vector3(0, yt, 0), n * top + t * (-top) + Vector3(0, yt, 0), col.darkened(0.10), seed, 0.30, 0.0, 0.25, 0.0)
	# 四条外八字厚腿 + 防滑脚垫
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var lp_a := Vector3(float(sx) * bot, 0.0, float(sz) * bot)
			var lp_b := Vector3(float(sx) * (top - leg_inset), yt - 0.004, float(sz) * (top - leg_inset))
			_beamc(batch, key, mat, xf, lp_a, lp_b, 0.058, 0.058, col.darkened(0.035), seed, 0.34, 0.0, 0.68, 0.11)
			_boxc(batch, key, mat, xf, Vector3(float(sx) * (bot + 0.004), 0.011, float(sz) * (bot + 0.004)), Vector3(0.074, 0.022, 0.074), Basis.IDENTITY, col.darkened(0.11), seed, 0.28, 0.0, 0.80, 0.08)
	# 座面下加强圈 + 四侧低位拉梁（真实方凳注塑结构）
	var lw := top - leg_inset - 0.014
	var ly := yt - 0.042
	for sz in [-1.0, 1.0]:
		_beamc(batch, key, mat, xf, Vector3(-lw, ly, float(sz) * lw), Vector3(lw, ly, float(sz) * lw), 0.034, 0.038, col.darkened(0.05), seed, 0.28, 0.0, 0.45, 0.20)
		_beamc(batch, key, mat, xf, Vector3(float(sz) * lw, ly, -lw), Vector3(float(sz) * lw, ly, lw), 0.034, 0.038, col.darkened(0.05), seed, 0.28, 0.0, 0.45, 0.20)
	var yb_low := 0.070
	var fb := lerpf(bot, top - leg_inset, yb_low / yt)
	for sz in [-1.0, 1.0]:
		_beamc(batch, key, mat, xf, Vector3(-fb, yb_low, float(sz) * fb), Vector3(fb, yb_low, float(sz) * fb), 0.032, 0.024, col.darkened(0.08), seed + 1.2, 0.32, 0.0, 0.62, 0.22)
		_beamc(batch, key, mat, xf, Vector3(float(sz) * fb, yb_low, -fb), Vector3(float(sz) * fb, yb_low, fb), 0.032, 0.024, col.darkened(0.08), seed + 1.2, 0.32, 0.0, 0.62, 0.22)
	# 四侧拱形镂空围板：拱顶约 0.248 m，脚口保留足够通透感。
	var r_h := 0.098
	var y_c := 0.154
	var w_s := top - 0.034
	var ss: Array = [-w_s, -r_h, -r_h * 0.92, -r_h * 0.70, -r_h * 0.36, 0.0, r_h * 0.36, r_h * 0.70, r_h * 0.92, r_h, w_s]
	for sd in sides:
		var n: Vector3 = sd[0] as Vector3
		var t: Vector3 = sd[1] as Vector3
		for i in ss.size() - 1:
			var s0 := float(ss[i])
			var s1 := float(ss[i + 1])
			var yb0 := y_c + sqrt(maxf(0.0, r_h * r_h - s0 * s0)) if absf(s0) < r_h else y_c
			var yb1 := y_c + sqrt(maxf(0.0, r_h * r_h - s1 * s1)) if absf(s1) < r_h else y_c
			var d0 := lerpf(bot, top - leg_inset, clampf(yb0 / yt, 0.0, 1.0)) + 0.027
			var d1 := lerpf(bot, top - leg_inset, clampf(yb1 / yt, 0.0, 1.0)) + 0.027
			var d2 := top - 0.001
			var p0 := n * d0 + t * s0 + Vector3(0.0, yb0, 0.0)
			var p1 := n * d1 + t * s1 + Vector3(0.0, yb1, 0.0)
			var p2 := n * d2 + t * s1 + Vector3(0.0, yt, 0.0)
			var p3 := n * d2 + t * s0 + Vector3(0.0, yt, 0.0)
			_qd(batch, key, mat, xf, p0, p1, p2, p3, col, seed, 0.34, 0.0, 0.52, 0.14)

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
		_ring_xy(batch, "clutter_plain", mat_rubber, xf, c, R, R - 0.028, 0.028, TIRE, seed, segs, 0.18, 0.0, 0.52, 0.0)
		_ring_xy(batch, "clutter_plain", mat_rubber, xf, c, R - 0.028, R - 0.056, 0.020, TIRE * 1.16, seed + 0.4, segs, 0.18, 0.0, 0.52, 0.0)
		_ring_xy(batch, "clutter_metal", mat_metal, xf, c, R - 0.055, R - 0.067, 0.012, CHROME * 0.94, seed + 1.3, segs, 0.22, 0.46, 0.26, 0.0)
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
		_ring_xy(batch, "clutter_plain", mat_rubber, xf, c, R, R - 0.056, 0.026, TIRE, seed, segs, 0.16, 0.0, 0.52, 0.0)
		_ring_xy(batch, "clutter_metal", mat_metal, xf, c, R - 0.056, R - 0.067, 0.011, CHROME * 0.90, seed + 1.3, segs, 0.22, 0.46, 0.26, 0.0)
		_tube(batch, "clutter_metal", mat_metal, xf, c + Vector3(0.0, 0.0, -0.045), c + Vector3(0.0, 0.0, 0.045), 0.026, 0.026, CHROME * 0.8, seed + 2.1, 6, 0.2, 0.5, 0.2, 0.0, true, true)
		for i in 8:
			var a := TAU * float(i) / 8.0
			var dir := Vector3(cos(a), sin(a), 0.0)
			_tube(batch, "clutter_metal", mat_metal, xf, c + dir * 0.025, c + dir * (R - 0.060), 0.004, 0.004, CHROME, seed, 2, 0.15, 0.35, 0.2, 0.0)

static func _frame_tube(batch: CityBatch, metal: Material, xf: Transform3D, a: Vector3, b: Vector3, r: float, col: Color, seed: float, lod: int) -> void:
	var segs := 10 if lod == 0 else 5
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
	_frame_tube(batch, metal, xf, BB, SC, 0.024, frame_col, seed, lod)
	_frame_tube(batch, metal, xf, SC, HT, 0.022, frame_col, seed, lod)
	_frame_tube(batch, metal, xf, HL, BB, 0.025, frame_col, seed, lod)
	_frame_tube(batch, metal, xf, HL, HT, 0.032, frame_col, seed, lod)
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
		_boxc(batch, "clutter_plain", rubber, xf, Vector3(-0.255, 0.995, 0.0), Vector3(0.23, 0.05, 0.17), Basis.IDENTITY, Color(0.060, 0.045, 0.038), seed, 0.35, 0.0, 0.20, 0.0)
		_boxc(batch, "clutter_plain", rubber, xf, Vector3(-0.135, 0.988, 0.0), Vector3(0.12, 0.038, 0.075), Basis.IDENTITY, Color(0.060, 0.045, 0.038), seed, 0.35, 0.0, 0.20, 0.0)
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
	# 加宽挡泥板 + 镀铬压边条 + 支撑
	var fsegs := 20 if lod == 0 else 6
	_arc_strip(batch, "clutter_metal", metal, xf, RA, R + 0.036, 0.044, deg_to_rad(24.0), deg_to_rad(226.0), fsegs, frame_col.lightened(0.05), seed, 0.28, 0.44, 0.2, 0.0)
	_arc_strip(batch, "clutter_metal", metal, xf, FA, R + 0.036, 0.044, deg_to_rad(10.0), deg_to_rad(174.0), fsegs, frame_col.lightened(0.05), seed, 0.28, 0.44, 0.2, 0.0)
	if lod == 0:
		for szf in [-1.0, 1.0]:
			var sff: float = float(szf)
			_arc_strip(batch, "clutter_metal", metal, xf, RA + Vector3(0.0, 0.0, sff * 0.042), R + 0.036, 0.006, deg_to_rad(24.0), deg_to_rad(226.0), fsegs, CHROME * 0.72, seed + 1.1, 0.24, 0.48, 0.2, 0.0)
			_arc_strip(batch, "clutter_metal", metal, xf, FA + Vector3(0.0, 0.0, sff * 0.042), R + 0.036, 0.006, deg_to_rad(10.0), deg_to_rad(174.0), fsegs, CHROME * 0.72, seed + 1.3, 0.24, 0.48, 0.2, 0.0)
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
	var col := Color(0.060, 0.045, 0.038)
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
		[-0.705, 0.328, 0.374, 0.026],
		[-0.610, 0.305, 0.397, 0.039],
		[-0.465, 0.279, 0.417, 0.047],
		[-0.300, 0.249, 0.431, 0.052],
		[-0.120, 0.207, 0.434, 0.054],
		[0.015, 0.228, 0.418, 0.046],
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
	# 镀铬压边线与链罩侧面的固定螺栓
	for szc in [-1.0, 1.0]:
		var sc: float = float(szc)
		for k in stations.size() - 1:
			var ca: Array = stations[k] as Array
			var cb: Array = stations[k + 1] as Array
			_tube(batch, "clutter_metal", metal, xf, Vector3(float(ca[0]), float(ca[2]) - 0.006, sc * (float(ca[3]) + 0.002)), Vector3(float(cb[0]), float(cb[2]) - 0.006, sc * (float(cb[3]) + 0.002)), 0.005, 0.005, CHROME * 0.72, seed, 5, 0.20, 0.45, 0.18, 0.16, true, true)
	for bx in [-0.54, -0.28, -0.06]:
		var bxc: float = float(bx)
		_tube(batch, "clutter_metal", metal, xf, Vector3(bxc, 0.340, 0.050), Vector3(bxc, 0.340, 0.061), 0.010, 0.008, CHROME * 0.78, seed, 8, 0.2, 0.45, 0.2, 0.16, true, true)
		_tube(batch, "clutter_metal", metal, xf, Vector3(bxc, 0.340, -0.050), Vector3(bxc, 0.340, -0.061), 0.010, 0.008, CHROME * 0.78, seed, 8, 0.2, 0.45, 0.2, 0.16, true, true)

# ============================================================ 马扎（折叠凳）
static func _maza(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	# 2000s 折叠马扎：加宽木条 X 架、下垂编织座布、两端圆木横档、铆钉和布带包边。
	var wood: Material = mats["plain"] as Material
	var cloth: Material = mats["cloth"] as Material
	var metal: Material = mats["metal"] as Material
	var wood_col := Color(0.47, 0.305, 0.165).lerp(Color(0.38, 0.24, 0.13), rng.randf())
	var cloth_col: Color = MAZA_CLOTH[rng.randi() % MAZA_CLOTH.size()]
	cloth_col = cloth_col.lerp(Color(0.53, 0.49, 0.40), rng.randf_range(0.0, 0.26))
	for sz in [-1.0, 1.0]:
		var s: float = float(sz)
		if lod == 0:
			# 木条断面约 26×50 mm：从侧面看应是有厚度的木板，而非细木棍。
			_beamc(batch, "clutter_plain", wood, xf, Vector3(-0.215, 0.0, s * 0.150), Vector3(0.185, 0.430, s * 0.150), 0.026, 0.050, wood_col, seed, 0.42, 0.0, 0.62, 0.10)
			_beamc(batch, "clutter_plain", wood, xf, Vector3(0.215, 0.0, s * 0.150), Vector3(-0.185, 0.430, s * 0.150), 0.026, 0.050, wood_col.darkened(0.06), seed + 1.7, 0.42, 0.0, 0.62, 0.10)
			# 脚口磨圆包铁片与磨白端面
			_boxc(batch, "clutter_plain", wood, xf, Vector3(-0.212, 0.020, s * 0.150), Vector3(0.040, 0.038, 0.031), Basis.IDENTITY, wood_col.darkened(0.15), seed, 0.36, 0.0, 0.72, 0.08)
			_boxc(batch, "clutter_plain", wood, xf, Vector3(0.212, 0.020, s * 0.150), Vector3(0.040, 0.038, 0.031), Basis.IDENTITY, wood_col.darkened(0.15), seed, 0.36, 0.0, 0.72, 0.08)
			# 交叉轴与铆钉帽
			_tube(batch, "clutter_metal", metal, xf, Vector3(0.0, 0.214, s * 0.142), Vector3(0.0, 0.214, s * 0.184), 0.019, 0.015, Color(0.22, 0.19, 0.16), seed, 10, 0.28, 0.55, 0.22, 0.0, true, true)
			_tube(batch, "clutter_metal", metal, xf, Vector3(0.0, 0.214, s * 0.176), Vector3(0.0, 0.214, s * 0.188), 0.026, 0.018, CHROME * 0.78, seed, 10, 0.25, 0.5, 0.18, 0.0, true, true)
		else:
			_beamc(batch, "clutter_plain", wood, xf, Vector3(-0.215, 0.0, s * 0.150), Vector3(0.185, 0.430, s * 0.150), 0.040, 0.045, wood_col, seed, 0.36, 0.0, 0.58, 0.10)
			_beamc(batch, "clutter_plain", wood, xf, Vector3(0.215, 0.0, s * 0.150), Vector3(-0.185, 0.430, s * 0.150), 0.040, 0.045, wood_col.darkened(0.06), seed + 1.7, 0.36, 0.0, 0.58, 0.10)
	# 座面布带：8×4 网格，中部自然下垂，横向稍内收；交替色带表现织纹。
	var nx := 8 if lod == 0 else 1
	var nz := 4 if lod == 0 else 1
	for ix in nx:
		for iz in nz:
			var t00 := float(ix) / float(nx)
			var t10 := float(ix + 1) / float(nx)
			var u0 := float(iz) / float(nz)
			var u1 := float(iz + 1) / float(nz)
			var x0 := lerpf(-0.186, 0.186, t00)
			var x1 := lerpf(-0.186, 0.186, t10)
			var s00 := sin(t00 * PI)
			var s10 := sin(t10 * PI)
			var y00 := 0.442 - 0.032 * s00 - 0.006 * s00 * (1.0 - pow(u0 * 2.0 - 1.0, 2.0))
			var y10 := 0.442 - 0.032 * s10 - 0.006 * s10 * (1.0 - pow(u0 * 2.0 - 1.0, 2.0))
			var y01 := 0.442 - 0.032 * s00 - 0.006 * s00 * (1.0 - pow(u1 * 2.0 - 1.0, 2.0))
			var y11 := 0.442 - 0.032 * s10 - 0.006 * s10 * (1.0 - pow(u1 * 2.0 - 1.0, 2.0))
			var w0 := 0.174 - 0.007 * s00
			var w1 := 0.174 - 0.007 * s10
			var z00 := lerpf(-w0, w0, u0)
			var z01 := lerpf(-w0, w0, u1)
			var z10 := lerpf(-w1, w1, u0)
			var z11 := lerpf(-w1, w1, u1)
			var stripe := 1.0
			if lod == 0:
				stripe = 1.10 if ix % 2 == 0 else 0.88
				if iz == 0 or iz == nz - 1:
					stripe *= 0.84
			var cc := cloth_col * stripe
			_qd(batch, "clutter_cloth", cloth, xf, Vector3(x0, y00, z00), Vector3(x0, y01, z01), Vector3(x1, y11, z11), Vector3(x1, y10, z10), cc, seed + float(ix) * 0.31, 0.32, 0.0, 0.40, 0.0)
	if lod == 0:
		# 两侧布边包条（跟随下垂曲线）
		for sz in [-1.0, 1.0]:
			var se: float = float(sz)
			var prev := Vector3(-0.186, 0.443, se * 0.174)
			for k in 8:
				var tt := float(k + 1) / 8.0
				var sag := sin(tt * PI) * 0.032
				var nxt := Vector3(lerpf(-0.186, 0.186, tt), 0.443 - sag, se * (0.174 - 0.007 * sin(tt * PI)))
				_tube(batch, "clutter_cloth", cloth, xf, prev, nxt, 0.010, 0.010, cloth_col.darkened(0.28), seed, 5, 0.30, 0.0, 0.42, 0.0, true, true)
				prev = nxt
	# 两端圆木横档
	for ex in [-0.190, 0.190]:
		var exf: float = float(ex)
		_tube(batch, "clutter_plain", wood, xf, Vector3(exf, 0.448, -0.195), Vector3(exf, 0.448, 0.195), 0.019, 0.019, wood_col.darkened(0.08), seed + exf * 2.0, 10 if lod == 0 else 6, 0.38, 0.0, 0.30, 0.0, true, true, 2 if lod == 0 else 1)
		if lod == 0:
			# 布带绕过横档的两道包箍与端头木塞
			for ez in [-0.128, 0.128]:
				_tube(batch, "clutter_cloth", cloth, xf, Vector3(exf, 0.448, float(ez) - 0.022), Vector3(exf, 0.448, float(ez) + 0.022), 0.024, 0.024, cloth_col.darkened(0.20), seed, 10, 0.25, 0.0, 0.35, 0.0, true, true)
			for ez2 in [-0.200, 0.200]:
				_tube(batch, "clutter_metal", metal, xf, Vector3(exf, 0.448, float(ez2)), Vector3(exf, 0.448, float(ez2) + signf(float(ez2)) * 0.008), 0.014, 0.010, wood_col.lightened(0.20), seed, 8, 0.28, 0.0, 0.50, 0.0, true, true)

# ============================================================ 蜂窝煤炉 + 蜂窝煤
static func _honeycomb_face(batch: CityBatch, key: String, mat: Material, xf: Transform3D, cy: float, rr: float, seed: float, segs: int = 8) -> void:
	# 蜂窝煤顶面：中心 1 孔 + 两圈各 6 孔
	var holes: Array = [Vector2.ZERO]
	for i in 6:
		var a := TAU * float(i) / 6.0
		holes.append(Vector2(cos(a) * rr * 0.34, sin(a) * rr * 0.34))
	for i in 6:
		var a2 := TAU * (float(i) + 0.5) / 6.0
		holes.append(Vector2(cos(a2) * rr * 0.68, sin(a2) * rr * 0.68))
	for h in holes:
		var hv: Vector2 = h as Vector2
		_disc_y(batch, key, mat, xf, Vector3(hv.x, cy, hv.y), rr * 0.115, Color(0.012, 0.011, 0.010), seed, segs, 0.0, 0.0, 0.0, 0.0)

static func _coal_stove(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	# 2000s 家用蜂窝煤炉：搪瓷铁皮炉身、铸铁炉口/锅支脚、耐火泥内胆、下炉门与蜂窝煤摞。
	var plain: Material = mats["plain"] as Material
	var metal: Material = mats["metal"] as Material
	var body_col := Color(0.53, 0.51, 0.45).lerp(Color(0.39, 0.44, 0.43), rng.randf())
	if rng.randf() < 0.28:
		body_col = Color(0.42, 0.46, 0.38)
	var band_col := Color(0.43, 0.145, 0.085) if rng.randf() < 0.55 else Color(0.49, 0.32, 0.11)
	var soot := Color(0.105, 0.095, 0.085)
	var iron := Color(0.135, 0.125, 0.115)
	var cols := rng.randi_range(2, 3)
	var hgts: Array = []
	for ci in cols:
		hgts.append(rng.randi_range(3, 4))
	var sides := 22 if lod == 0 else 8
	if lod == 0:
		# 炉身分五段：圈足、下段奶白/灰绿搪瓷、窄色带、熏黑上段、外翻炉口。
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.142, 0.0), Vector2(0.160, 0.018), Vector2(0.160, 0.042)], sides, body_col.darkened(0.24), seed, 0.32, 0.62, 0.62, 0.12, true, false)
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.158, 0.042), Vector2(0.156, 0.12), Vector2(0.154, 0.222)], sides, body_col, seed + 0.3, 0.32, 0.55, 0.50, 0.16, false, false)
		# 炉身中部浅加强筋
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.153, 0.112), Vector2(0.160, 0.122), Vector2(0.153, 0.132)], sides, body_col.darkened(0.10), seed + 0.5, 0.28, 0.58, 0.44, 0.16, false, false)
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.154, 0.222), Vector2(0.155, 0.287)], sides, band_col, seed + 0.7, 0.42, 0.52, 0.34, 0.20, false, false)
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.155, 0.287), Vector2(0.157, 0.345), Vector2(0.169, 0.378), Vector2(0.178, 0.390), Vector2(0.178, 0.410)], sides, body_col.lerp(soot, 0.46), seed + 1.0, 0.34, 0.60, 0.42, 0.20, false, false)
		# 上下两道压边钢丝
		for ry in [0.222, 0.287]:
			var ryf: float = float(ry)
			_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.152, ryf - 0.008), Vector2(0.161, ryf), Vector2(0.152, ryf + 0.008)], sides, body_col.darkened(0.22), seed + ryf, 0.28, 0.60, 0.40, 0.20, false, false)
	else:
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.142, 0.0), Vector2(0.160, 0.035), Vector2(0.156, 0.22)], sides, body_col, seed, 0.32, 0.56, 0.56, 0.16, true, false)
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.156, 0.22), Vector2(0.156, 0.287)], sides, band_col, seed + 0.7, 0.38, 0.52, 0.40, 0.20, false, false)
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.156, 0.287), Vector2(0.170, 0.378), Vector2(0.178, 0.410)], sides, body_col.lerp(soot, 0.40), seed + 1.0, 0.34, 0.58, 0.44, 0.20, false, false)
	# 铸铁炉口圈：外沿厚、内口下收，顶面略高于炉身
	_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.180, 0.408), Vector2(0.184, 0.424), Vector2(0.176, 0.438), Vector2(0.104, 0.438), Vector2(0.098, 0.420), Vector2(0.098, 0.386)], sides, iron, seed + 1.4, 0.32, 0.48, 0.32, 0.0, false, false)
	# 耐火泥内胆（上口熏黑、下段土黄）
	_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.098, 0.398), Vector2(0.096, 0.365)], sides, Color(0.34, 0.26, 0.19), seed + 2.0, 0.38, 0.0, 0.42, 0.0, false, false)
	_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.096, 0.365), Vector2(0.090, 0.275)], sides, Color(0.53, 0.39, 0.27), seed + 2.2, 0.36, 0.0, 0.30, 0.0, false, false)
	# 炉膛上沿露出的正在烧的蜂窝煤顶面
	var cy := 0.368
	var coal_segs := 14 if lod == 0 else 6
	_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.090, 0.275), Vector2(0.090, cy), Vector2(0.086, cy + 0.005)], coal_segs, Color(0.075, 0.070, 0.067), seed + 3.1, 0.30, 0.0, 0.18, 0.0, false, true)
	if lod == 0:
		_honeycomb_face(batch, "clutter_plain", plain, xf, cy + 0.007, 0.088, seed, 8)
		# 三个铸铁锅支脚（宽底凸耳）
		for li in 3:
			var la := TAU * float(li) / 3.0 + 0.35
			var lp := Vector3(cos(la) * 0.136, 0.450, sin(la) * 0.136)
			_boxc(batch, "clutter_metal", metal, xf, lp, Vector3(0.064, 0.028, 0.056), Basis(Vector3.UP, -la), Color(0.16, 0.15, 0.14), seed + 3.6, 0.30, 0.52, 0.24, 0.0)
			_boxc(batch, "clutter_metal", metal, xf, lp + Vector3(0.0, 0.012, 0.0), Vector3(0.044, 0.018, 0.034), Basis(Vector3.UP, -la), Color(0.19, 0.18, 0.17), seed + 3.8, 0.28, 0.50, 0.20, 0.0)
		# 两侧提手：两个立耳 + 横提梁
		for sz in [-1.0, 1.0]:
			var s: float = float(sz)
			for hx in [-0.055, 0.055]:
				_boxc(batch, "clutter_metal", metal, xf, Vector3(float(hx), 0.385, s * 0.168), Vector3(0.020, 0.070, 0.022), Basis.IDENTITY, iron, seed + 4.0, 0.30, 0.55, 0.30, 0.0)
			_tube(batch, "clutter_metal", metal, xf, Vector3(-0.075, 0.405, s * 0.184), Vector3(0.075, 0.405, s * 0.184), 0.011, 0.011, iron.lightened(0.10), seed + 4.2, 8, 0.30, 0.55, 0.25, 0.0, true, true)
	# 下部炉门：门框、门板、通风缝、铰链和插销
	var door_y := 0.102
	_boxc(batch, "clutter_plain", plain, xf, Vector3(0.154, door_y, 0.0), Vector3(0.012, 0.102, 0.126), Basis.IDENTITY, Color(0.025, 0.023, 0.021), seed, 0.0, 0.0, 0.0, 0.0)
	if lod == 0:
		_boxc(batch, "clutter_metal", metal, xf, Vector3(0.166, door_y, 0.0), Vector3(0.014, 0.112, 0.142), Basis.IDENTITY, body_col.darkened(0.24), seed + 5.0, 0.32, 0.62, 0.48, 0.10)
		_boxc(batch, "clutter_metal", metal, xf, Vector3(0.175, door_y + 0.005, 0.0), Vector3(0.008, 0.078, 0.104), Basis.IDENTITY, body_col.darkened(0.36), seed + 5.2, 0.30, 0.62, 0.42, 0.10)
		for vi in 3:
			_boxc(batch, "clutter_plain", plain, xf, Vector3(0.1805, door_y + 0.004, -0.028 + float(vi) * 0.028), Vector3(0.004, 0.052, 0.008), Basis.IDENTITY, Color(0.018, 0.016, 0.015), seed, 0.0, 0.0, 0.0, 0.0)
		for hy in [door_y - 0.052, door_y + 0.052]:
			_tube(batch, "clutter_metal", metal, xf, Vector3(0.176, float(hy), -0.058), Vector3(0.176, float(hy), -0.034), 0.007, 0.007, iron, seed, 6, 0.30, 0.55, 0.30, 0.0, true, true)
		# 炉门插销与把手
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.184, door_y + 0.004, 0.040), Vector3(0.205, door_y + 0.004, 0.040), 0.006, 0.006, CHROME * 0.55, seed, 6, 0.28, 0.50, 0.26, 0.0, true, true)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.204, door_y + 0.004, 0.040), Vector3(0.204, door_y + 0.030, 0.052), 0.006, 0.006, CHROME * 0.50, seed, 6, 0.28, 0.50, 0.26, 0.0, true, true)
	else:
		_boxc(batch, "clutter_metal", metal, xf, Vector3(0.164, door_y, 0.0), Vector3(0.012, 0.110, 0.130), Basis.IDENTITY, body_col.darkened(0.28), seed + 5.0, 0.32, 0.58, 0.48, 0.10)
	# 炉底进风口栅条
	for gi in 4:
		_boxc(batch, "clutter_metal", metal, xf, Vector3(0.151, 0.028, -0.036 + float(gi) * 0.024), Vector3(0.008, 0.018, 0.007), Basis.IDENTITY, iron, seed, 0.28, 0.58, 0.42, 0.08)
	# 旁边叠放的蜂窝煤摞：每块 12 孔、边缘略掉渣、顶面有灰白 ash 高光。
	var stacks := [Vector2(0.285, -0.145), Vector2(0.455, 0.030), Vector2(0.292, 0.152)]
	for ci in cols:
		var sp: Vector2 = stacks[ci % stacks.size()] as Vector2
		var xf_stack := xf * Transform3D(Basis.IDENTITY, Vector3(sp.x, 0.0, sp.y))
		for h in int(hgts[ci]):
			var py := 0.040 + float(h) * 0.078
			var bcol := Color(0.085, 0.080, 0.076).lerp(Color(0.115, 0.105, 0.095), rng.randf() * 0.6)
			_lathe(batch, "clutter_plain", plain, xf_stack, [Vector2(0.079, py - 0.038), Vector2(0.081, py - 0.030), Vector2(0.080, py + 0.030), Vector2(0.074, py + 0.038)], 16 if lod == 0 else 6, bcol, seed + float(ci) * 2.7 + float(h) * 0.9, 0.48, 0.0, 0.42, 0.08, true, true)
			if lod == 0 and h == int(hgts[ci]) - 1:
				_honeycomb_face(batch, "clutter_plain", plain, xf_stack, py + 0.0405, 0.071, seed + float(ci), 7)
	if lod == 0:
		# 铁火钳：两片扁铁铆接成夹钳，平放在炉旁地面，不遮挡炉身主体。
		var tc := Color(0.20, 0.135, 0.085)
		var cx := 0.180
		for sgn in [-1.0, 1.0]:
			var s: float = float(sgn)
			var tip := Vector3(cx + 0.010 * s, 0.020, 0.020)
			var elbow := Vector3(cx + 0.010 * s, 0.030, 0.180)
			var grip0 := Vector3(cx + 0.030 * s, 0.028, 0.300)
			var grip1 := Vector3(cx + 0.042 * s, 0.025, 0.435)
			_beamc(batch, "clutter_metal", metal, xf, tip, elbow, 0.014, 0.010, tc, seed + s * 0.7, 0.36, 0.72, 0.55, 0.10)
			_beamc(batch, "clutter_metal", metal, xf, elbow, grip0, 0.015, 0.011, tc.darkened(0.08), seed + s * 0.8, 0.34, 0.68, 0.45, 0.10)
			_tube(batch, "clutter_plain", plain, xf, grip0, grip1, 0.010, 0.008, Color(0.075, 0.055, 0.040), seed + s, 7, 0.34, 0.0, 0.52, 0.06, true, true)
		_tube(batch, "clutter_metal", metal, xf, Vector3(cx, 0.020, 0.180), Vector3(cx, 0.044, 0.180), 0.011, 0.008, CHROME * 0.55, seed, 8, 0.28, 0.55, 0.28, 0.08, true, true)

# ============================================================ 石墩 / 水泥墩
static func _bollard(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	# 2000s 人行道石墩/水泥墩：低矮粗壮、圆帽倒角、红漆带大块磨掉并露水泥，底部积灰。
	var plain: Material = mats["plain"] as Material
	var col := Color(0.41, 0.40, 0.37).lerp(Color(0.49, 0.48, 0.44), rng.randf())
	col = col.lerp(Color(0.35, 0.36, 0.33), rng.randf_range(0.0, 0.35))
	var band := Color(0.47, 0.105, 0.070).lerp(Color(0.34, 0.18, 0.12), rng.randf_range(0.0, 0.22))
	var sides := 18 if lod == 0 else 9
	if lod == 0:
		# 宽底座 + 直筒身 + 圆肩帽
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.198, 0.0), Vector2(0.210, 0.022), Vector2(0.214, 0.046), Vector2(0.204, 0.069), Vector2(0.184, 0.083)], sides, col.darkened(0.08), seed, 0.50, 0.0, 0.72, 0.14, true, false)
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.184, 0.083), Vector2(0.179, 0.125), Vector2(0.174, 0.312)], sides, col, seed + 0.4, 0.48, 0.0, 0.62, 0.22, false, false)
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.174, 0.312), Vector2(0.178, 0.386)], sides, band, seed + 1.1, 0.62, 0.0, 0.42, 0.20, false, false)
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.178, 0.386), Vector2(0.181, 0.410), Vector2(0.194, 0.430), Vector2(0.190, 0.456), Vector2(0.168, 0.478), Vector2(0.118, 0.493), Vector2(0.056, 0.502), Vector2(0.0, 0.505)], sides, col, seed + 2.0, 0.52, 0.0, 0.66, 0.22, false, false)
		# 红漆带脱落处：随机 8 块水泥露底，边缘参差。
		for ci in 8:
			var ang := rng.randf_range(0.0, TAU)
			var t := Vector3(-sin(ang), 0.0, cos(ang))
			var d := Vector3(cos(ang), 0.0, sin(ang))
			var y0c := rng.randf_range(0.316, 0.345)
			var y1c := rng.randf_range(0.355, 0.386)
			var da := rng.randf_range(0.012, 0.035)
			var r := 0.1795
			var p0 := d * r + t * da + Vector3(0.0, y0c, 0.0)
			var p1 := d * r - t * da + Vector3(0.0, y0c - rng.randf_range(0.0, 0.012), 0.0)
			var p2 := d * r - t * (da * 0.7) + Vector3(0.0, y1c, 0.0)
			var p3 := d * r + t * (da * 0.8) + Vector3(0.0, y1c - rng.randf_range(0.0, 0.010), 0.0)
			_q(batch, "clutter_plain", plain, xf, p0, p1, p2, p3, col * 1.03, seed + float(ci) * 1.3, 0.55, 0.0, 0.42, 0.20)
		# 顶部与腰线细裂痕：用暗色窄片贴在石面上
		for ci in 3:
			var ang2 := rng.randf_range(0.0, TAU)
			var d2 := Vector3(cos(ang2), 0.0, sin(ang2))
			var t2 := Vector3(-sin(ang2), 0.0, cos(ang2))
			var rr2 := 0.195 if ci == 0 else 0.176
			var yy2 := 0.425 if ci == 0 else rng.randf_range(0.15, 0.27)
			var p0b := d2 * rr2 + t2 * 0.004 + Vector3(0.0, yy2, 0.0)
			var p1b := d2 * rr2 - t2 * 0.004 + Vector3(0.0, yy2 - 0.012, 0.0)
			var p2b := d2 * rr2 - t2 * 0.002 + Vector3(0.0, yy2 + 0.045, 0.0)
			var p3b := d2 * rr2 + t2 * 0.002 + Vector3(0.0, yy2 + 0.038, 0.0)
			_q(batch, "clutter_plain", plain, xf, p0b, p1b, p2b, p3b, Color(0.16, 0.15, 0.14), seed + float(ci), 0.10, 0.0, 0.20, 0.10)
	else:
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.200, 0.0), Vector2(0.214, 0.045), Vector2(0.184, 0.083), Vector2(0.176, 0.386)], sides, col, seed, 0.48, 0.0, 0.66, 0.20, true, false)
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.176, 0.312), Vector2(0.178, 0.386)], sides, band, seed + 1.1, 0.60, 0.0, 0.42, 0.20, false, false)
		_lathe(batch, "clutter_plain", plain, xf, [Vector2(0.178, 0.386), Vector2(0.194, 0.430), Vector2(0.168, 0.478), Vector2(0.056, 0.502), Vector2(0.0, 0.505)], sides, col, seed + 2.0, 0.50, 0.0, 0.64, 0.22, false, false)

# ============================================================ 水缸 + 木盖 + 葫芦瓢
static func _vat(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	var plain: Material = mats["plain"] as Material
	var ceramic: Material = mats["ceramic"] as Material
	var key := "clutter_ceramic"
	var glaze := Color(0.36, 0.19, 0.105).lerp(Color(0.43, 0.24, 0.13), rng.randf())
	var sides := 22 if lod == 0 else 10
	if lod == 0:
		# 陶缸口沿下加厚、鼓腹、圈足，外壁带拉坯弦纹；釉色保留红褐陶的层次而非一团黑。
		_lathe(batch, key, ceramic, xf, [Vector2(0.245, 0.0), Vector2(0.258, 0.022), Vector2(0.292, 0.065), Vector2(0.300, 0.08)], sides, Color(0.46, 0.32, 0.21), seed, 0.42, 0.0, 0.58, 0.14, true, false)
		_lathe(batch, key, ceramic, xf, [Vector2(0.300, 0.08), Vector2(0.336, 0.14), Vector2(0.364, 0.25), Vector2(0.374, 0.37), Vector2(0.366, 0.49), Vector2(0.340, 0.60), Vector2(0.316, 0.672), Vector2(0.326, 0.700), Vector2(0.342, 0.712), Vector2(0.342, 0.730), Vector2(0.320, 0.742), Vector2(0.286, 0.734), Vector2(0.278, 0.690), Vector2(0.274, 0.64)], sides, glaze, seed + 0.4, 0.38, 0.0, 0.46, 0.25, false, false)
		# 拉坯弦纹：四道细凸棱，在釉面形成可读的明暗层次。
		for ring in [[0.19, 0.326], [0.31, 0.358], [0.43, 0.369], [0.55, 0.352]]:
			var rr := float((ring as Array)[1])
			var yy := float((ring as Array)[0])
			_lathe(batch, key, ceramic, xf, [Vector2(rr - 0.010, yy - 0.010), Vector2(rr + 0.009, yy), Vector2(rr - 0.010, yy + 0.010)], sides, glaze.lightened(0.08), seed + yy * 2.0, 0.32, 0.0, 0.36, 0.25, false, false)
		# 缸内水面：留出前半圈，能从木盖缺口看到暗绿水面与一点反光。
		_disc_y(batch, key, ceramic, xf, Vector3(0.0, 0.642, 0.0), 0.274, Color(0.085, 0.125, 0.105), seed + 1.5, 20, 0.0, 0.0, 0.0, 0.0)
		# 后半圈木盖（4 块木板留缝 + 2 条横撑 + 提手），前半圈敞口。
		var wood_col := Color(0.43, 0.34, 0.22)
		for i in 4:
			var px := -0.165 + float(i) * 0.110
			var wlen := 2.0 * sqrt(maxf(0.01, 0.292 * 0.292 - px * px)) * 0.62
			_boxc(batch, key, plain, xf, Vector3(px, 0.754, -0.135), Vector3(0.095, 0.026, wlen), Basis(Vector3.UP, (float(i) - 1.5) * 0.012), wood_col.lerp(Color(0.52, 0.42, 0.28), 0.25 * float(i % 2)), seed + float(i) * 1.3, 0.40, 0.0, 0.42, 0.0)
			# 板缝暗线
			if i < 3:
				_boxc(batch, key, plain, xf, Vector3(px + 0.055, 0.740, -0.135), Vector3(0.012, 0.010, wlen * 0.92), Basis.IDENTITY, Color(0.12, 0.09, 0.06), seed, 0.15, 0.0, 0.25, 0.0)
		for bz in [-0.245, -0.035]:
			_boxc(batch, key, plain, xf, Vector3(0.0, 0.772, float(bz)), Vector3(0.48, 0.020, 0.042), Basis.IDENTITY, wood_col.darkened(0.18), seed + 2.2, 0.34, 0.0, 0.40, 0.0)
			for hx in [-0.19, 0.19]:
				_tube(batch, key, plain, xf, Vector3(float(hx), 0.755, float(bz)), Vector3(float(hx), 0.765, float(bz)), 0.007, 0.007, Color(0.19, 0.18, 0.17), seed, 6, 0.25, 0.55, 0.30, 0.0, true, true)
		# 木盖提手
		_boxc(batch, key, plain, xf, Vector3(0.0, 0.802, -0.135), Vector3(0.18, 0.032, 0.042), Basis.IDENTITY, wood_col.darkened(0.10), seed, 0.34, 0.0, 0.32, 0.0)
		for hx in [-0.060, 0.060]:
			_boxc(batch, key, plain, xf, Vector3(float(hx), 0.782, -0.135), Vector3(0.034, 0.022, 0.038), Basis.IDENTITY, wood_col.darkened(0.16), seed, 0.30, 0.0, 0.32, 0.0)
		# 葫芦瓢：搭在木盖前沿，浅黄葫芦壳 + 长柄
		var gourd := Color(0.72, 0.55, 0.29).lerp(Color(0.62, 0.46, 0.24), rng.randf())
		_lathe(batch, key, plain, xf, [Vector2(0.0, 0.806), Vector2(0.050, 0.806), Vector2(0.078, 0.826), Vector2(0.083, 0.852), Vector2(0.069, 0.862), Vector2(0.060, 0.842), Vector2(0.040, 0.824), Vector2(0.0, 0.820)], 12, gourd, seed + 5.0, 0.32, 0.0, 0.18, 0.0, false, false)
		_beamc(batch, key, plain, xf, Vector3(0.075, 0.846, 0.025), Vector3(0.245, 0.856, 0.095), 0.034, 0.018, gourd.darkened(0.08), seed, 0.30, 0.0, 0.18, 0.0)
	else:
		_lathe(batch, key, ceramic, xf, [Vector2(0.250, 0.0), Vector2(0.330, 0.10), Vector2(0.372, 0.34), Vector2(0.340, 0.61), Vector2(0.320, 0.70), Vector2(0.340, 0.73), Vector2(0.286, 0.734), Vector2(0.274, 0.64)], sides, glaze, seed, 0.34, 0.0, 0.46, 0.24, true, false)
		_disc_y(batch, key, ceramic, xf, Vector3(0.0, 0.640, 0.0), 0.274, Color(0.085, 0.125, 0.105), seed + 1.5, 10, 0.0, 0.0, 0.0, 0.0)
		_boxc(batch, key, plain, xf, Vector3(0.0, 0.752, -0.13), Vector3(0.46, 0.026, 0.34), Basis.IDENTITY, Color(0.43, 0.34, 0.22), seed, 0.36, 0.0, 0.40, 0.0)
		_boxc(batch, key, plain, xf, Vector3(0.11, 0.778, 0.08), Vector3(0.18, 0.030, 0.05), Basis.IDENTITY, Color(0.68, 0.52, 0.28), seed, 0.32, 0.0, 0.18, 0.0)

# ============================================================ 草垛
static func _straw_stack(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	# 2000s 华北农家草垛：宽底圆顶的压实麦秸垛，草绳腰箍 + 顺坡垂草，不用夸张尖刺轮廓。
	var plain: Material = mats["plain"] as Material
	var key := "clutter_plain"
	var col := Color(0.55, 0.445, 0.26).lerp(Color(0.46, 0.375, 0.22), rng.randf())
	var prof: Array = [
		Vector2(0.88, 0.02), Vector2(0.98, 0.17), Vector2(0.99, 0.36), Vector2(0.96, 0.56),
		Vector2(0.90, 0.76), Vector2(0.80, 0.94), Vector2(0.66, 1.10), Vector2(0.49, 1.23),
		Vector2(0.31, 1.32), Vector2(0.15, 1.37), Vector2(0.0, 1.39),
	] if lod == 0 else [Vector2(0.88, 0.02), Vector2(0.98, 0.22), Vector2(0.93, 0.68), Vector2(0.72, 1.05), Vector2(0.36, 1.30), Vector2(0.0, 1.39)]
	var sides := 28 if lod == 0 else 10
	# 壳面：沿径向只做 ±4% 缓和起伏，保证仍是扎实、圆润的垛体。
	for k in prof.size() - 1:
		var pr0: Vector2 = prof[k] as Vector2
		var pr1: Vector2 = prof[k + 1] as Vector2
		if pr1.x < 1e-4:
			for i in sides:
				var a0 := TAU * float(i) / float(sides)
				var a1 := TAU * float(i + 1) / float(sides)
				var j0 := 1.0 + 0.045 * sin(a0 * 3.0 + seed * 0.7 + float(k))
				var j1 := 1.0 + 0.045 * sin(a1 * 3.0 + seed * 0.7 + float(k))
				var p0 := Vector3(cos(a0) * pr0.x * j0, pr0.y, sin(a0) * pr0.x * j0)
				var p1 := Vector3(cos(a1) * pr0.x * j1, pr0.y, sin(a1) * pr0.x * j1)
				var apex := Vector3(0.0, pr1.y, 0.0)
				var cc := col.lerp(Color(0.66, 0.56, 0.36), 0.30 + 0.25 * _n3(p0 * 2.4, seed))
				_tri(batch, key, plain, xf, p0, apex, p1, cc, seed, 0.40, 0.0, 0.35, 0.55)
			continue
		for i in sides:
			var a0 := TAU * float(i) / float(sides)
			var a1 := TAU * float(i + 1) / float(sides)
			var j0 := 1.0 + 0.042 * sin(a0 * 3.0 + float(k) * 1.1 + seed)
			var j1 := 1.0 + 0.042 * sin(a1 * 3.0 + float(k) * 1.1 + seed)
			var j0b := 1.0 + 0.042 * sin(a0 * 3.0 + float(k + 1) * 1.1 + seed)
			var j1b := 1.0 + 0.042 * sin(a1 * 3.0 + float(k + 1) * 1.1 + seed)
			var p0 := Vector3(cos(a0) * pr0.x * j0, pr0.y, sin(a0) * pr0.x * j0)
			var p1 := Vector3(cos(a0) * pr1.x * j0b, pr1.y, sin(a0) * pr1.x * j0b)
			var p2 := Vector3(cos(a1) * pr1.x * j1b, pr1.y, sin(a1) * pr1.x * j1b)
			var p3 := Vector3(cos(a1) * pr0.x * j1, pr0.y, sin(a1) * pr0.x * j1)
			var nvar := _n3(Vector3(cos(a0) * 2.3, pr0.y * 1.4, sin(a0) * 2.3), seed + float(k) * 0.7)
			var cc := col.lerp(Color(0.67, 0.57, 0.36), 0.18 + nvar * 0.38)
			if k >= prof.size() - 3:
				cc = cc.lerp(Color(0.70, 0.63, 0.47), 0.38)
			_q(batch, key, plain, xf, p0, p1, p2, p3, cc, seed + float(k) * 0.31, 0.42, 0.0, 0.48, 0.55)
	if lod == 1:
		# LOD1 只留三道简化草绳箍，控制远景面数。
		for ry in [0.36, 0.78, 1.08]:
			var rf: float = float(ry)
			var rr := 0.93 - maxf(0.0, rf - 0.46) * 0.52
			_lathe(batch, key, plain, xf, [Vector2(rr - 0.010, rf - 0.020), Vector2(rr + 0.010, rf), Vector2(rr - 0.010, rf + 0.020)], 10, Color(0.30, 0.22, 0.12), seed + rf, 0.30, 0.0, 0.50, 0.55, false, false)
		return
	# 草绳腰箍：两道粗麻绳略微勒进草垛。
	for spec in [[0.34, 0.990, 0.018], [0.77, 0.912, 0.017], [1.05, 0.748, 0.015]]:
		var sp: Array = spec as Array
		var ry2 := float(sp[0])
		var rr2 := float(sp[1])
		var th := float(sp[2])
		_lathe(batch, key, plain, xf, [Vector2(rr2 - 0.012, ry2 - th), Vector2(rr2 + th, ry2 - th * 0.35), Vector2(rr2 + th, ry2 + th * 0.35), Vector2(rr2 - 0.012, ry2 + th)], sides, Color(0.30, 0.215, 0.115), seed + ry2 * 3.0, 0.36, 0.0, 0.55, 0.52, false, false)
		# 绳结与垂下的绳头
		var ka := 0.35 + ry2 * 1.8
		var kp := Vector3(cos(ka) * (rr2 + th), ry2, sin(ka) * (rr2 + th))
		_boxc(batch, key, plain, xf, kp, Vector3(0.055, 0.055, 0.045), Basis(Vector3.UP, -ka), Color(0.27, 0.19, 0.10), seed + 3.0, 0.35, 0.0, 0.45, 0.52)
		_tube(batch, key, plain, xf, kp, kp + Vector3(cos(ka) * 0.045, -0.16, sin(ka) * 0.045), 0.012, 0.008, Color(0.28, 0.20, 0.11), seed, 5, 0.32, 0.0, 0.50, 0.52, true, true)
	# 顺坡垂落的草束：成对细长草秆，贴在垛面，不再向外炸成尖刺。
	for i in 54:
		var a := rng.randf_range(0.0, TAU)
		var yh := rng.randf_range(0.18, 1.22)
		var rt := 0.0
		for k in prof.size() - 2:
			var u0: Vector2 = prof[k] as Vector2
			var u1: Vector2 = prof[k + 1] as Vector2
			if yh >= u0.y and yh <= u1.y:
				rt = lerpf(u0.x, u1.x, clampf((yh - u0.y) / maxf(u1.y - u0.y, 0.001), 0.0, 1.0))
				break
		var dir := Vector3(cos(a), 0.0, sin(a))
		var tang := Vector3(-sin(a), 0.0, cos(a))
		for side_i in 2:
			var off_t := (float(side_i) - 0.5) * rng.randf_range(0.035, 0.075)
			var hh := rng.randf_range(0.15, 0.32)
			var pa := dir * (rt * 0.985) + Vector3(0.0, yh, 0.0) + tang * off_t
			var pb := dir * (rt * 1.035 + 0.018) + Vector3(0.0, maxf(0.025, yh - hh), 0.0) + tang * (off_t + rng.randf_range(-0.03, 0.03))
			var sc := Color(0.64, 0.54, 0.34).lerp(Color(0.43, 0.34, 0.20), rng.randf())
			_tube(batch, key, plain, xf, pa, pb, 0.0075, 0.0022, sc, seed + float(i) * 0.73 + float(side_i), 4, 0.42, 0.0, 0.35, 0.55)
	# 垛脚散草：贴地的扁草束，围出一圈松散但完整的底部。
	for i in 24:
		var a2 := TAU * float(i) / 24.0 + rng.randf_range(-0.10, 0.10)
		var d2 := Vector3(cos(a2), 0.0, sin(a2))
		var t2 := Vector3(-sin(a2), 0.0, cos(a2))
		var p0b := d2 * rng.randf_range(0.78, 0.90) + Vector3(0.0, 0.020, 0.0)
		var p1b := d2 * rng.randf_range(1.04, 1.20) + t2 * rng.randf_range(-0.08, 0.08) + Vector3(0.0, 0.010, 0.0)
		_tube(batch, key, plain, xf, p0b, p1b, 0.011, 0.003, Color(0.53, 0.43, 0.25), seed + float(i) * 0.5, 4, 0.40, 0.0, 0.62, 0.12)

# ============================================================ 绿漆铁皮垃圾桶
static func _trash_bin(batch: CityBatch, mats: Dictionary, xf: Transform3D, seed: float, rng: RandomNumberGenerator, lod: int) -> void:
	# 2000s 绿漆铁皮垃圾桶：横向压筋桶身、卷边桶盖、后铰链、前搭扣与挂锁；下半截掉漆生锈。
	var metal: Material = mats["metal"] as Material
	var g := Color(0.135, 0.325, 0.235).lerp(Color(0.18, 0.37, 0.275), rng.randf())
	var g_rib := g.darkened(0.10)
	var sides := 24 if lod == 0 else 10
	if lod == 0:
		# 桶身：底部卷边后，每 ~5 cm 一道横向压筋，轮廓有真实铁皮桶的节奏。
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.148, 0.0), Vector2(0.170, 0.012), Vector2(0.180, 0.040)], sides, g.darkened(0.16), seed, 0.36, 0.68, 0.68, 0.18, true, false)
		var body_prof: Array = []
		var y_cur := 0.040
		body_prof.append(Vector2(0.180, y_cur))
		for ri in 8:
			var yb := 0.040 + float(ri) * 0.069
			body_prof.append(Vector2(0.185, yb + 0.010))
			body_prof.append(Vector2(0.193, yb + 0.027))
			body_prof.append(Vector2(0.195, yb + 0.034))
			body_prof.append(Vector2(0.193, yb + 0.041))
			body_prof.append(Vector2(0.185, yb + 0.058))
		for pi in body_prof.size() - 1:
			var pa: Vector2 = body_prof[pi] as Vector2
			var pb: Vector2 = body_prof[pi + 1] as Vector2
			var is_rib := (pi % 5 == 2 or pi % 5 == 3)
			_lathe(batch, "clutter_metal", metal, xf, [pa, pb], sides, g_rib if is_rib else g, seed + float(pi) * 0.11, 0.36, 0.64, 0.52 if is_rib else 0.44, 0.20, false, false)
		# 桶口加厚卷边
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.186, 0.592), Vector2(0.203, 0.606), Vector2(0.210, 0.622), Vector2(0.207, 0.640), Vector2(0.195, 0.648)], sides, g.darkened(0.05), seed + 1.2, 0.38, 0.62, 0.45, 0.20, false, false)
		# 桶盖：浅拱顶 + 外翻盖沿
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.212, 0.640), Vector2(0.216, 0.654), Vector2(0.212, 0.670), Vector2(0.199, 0.682), Vector2(0.175, 0.696), Vector2(0.130, 0.709), Vector2(0.070, 0.718), Vector2(0.0, 0.721)], sides, g.lightened(0.08), seed + 1.9, 0.40, 0.58, 0.32, 0.0, false, false)
		# 盖顶提手：立耳 + 握梁
		for hx in [-0.045, 0.045]:
			_boxc(batch, "clutter_metal", metal, xf, Vector3(float(hx), 0.733, 0.0), Vector3(0.016, 0.030, 0.026), Basis.IDENTITY, Color(0.16, 0.20, 0.18), seed + 2.2, 0.28, 0.58, 0.20, 0.0)
		_boxc(batch, "clutter_metal", metal, xf, Vector3(0.0, 0.751, 0.0), Vector3(0.128, 0.022, 0.030), Basis.IDENTITY, Color(0.18, 0.22, 0.20), seed + 2.3, 0.30, 0.55, 0.18, 0.0)
		# 两侧提耳
		for sz in [-1.0, 1.0]:
			var s: float = float(sz)
			for hx in [-0.040, 0.040]:
				_boxc(batch, "clutter_metal", metal, xf, Vector3(float(hx), 0.470, s * 0.197), Vector3(0.016, 0.058, 0.022), Basis.IDENTITY, g.darkened(0.25), seed + 2.5, 0.30, 0.64, 0.28, 0.18)
			_tube(batch, "clutter_metal", metal, xf, Vector3(-0.057, 0.486, s * 0.214), Vector3(0.057, 0.486, s * 0.214), 0.010, 0.010, g.darkened(0.32), seed + 2.6, 8, 0.30, 0.64, 0.25, 0.18, true, true)
		# 后铰链（-X 侧）
		for hz in [-0.075, 0.075]:
			_boxc(batch, "clutter_metal", metal, xf, Vector3(-0.205, 0.642, float(hz)), Vector3(0.025, 0.045, 0.042), Basis.IDENTITY, Color(0.14, 0.16, 0.15), seed + 2.8, 0.30, 0.64, 0.30, 0.18)
		# 前搭扣与挂锁（+X 侧）
		_boxc(batch, "clutter_metal", metal, xf, Vector3(0.199, 0.555, 0.0), Vector3(0.014, 0.075, 0.070), Basis.IDENTITY, g.darkened(0.30), seed + 3.0, 0.32, 0.66, 0.30, 0.18)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.210, 0.570, -0.028), Vector3(0.210, 0.570, 0.028), 0.009, 0.009, Color(0.16, 0.13, 0.10), seed + 3.2, 8, 0.30, 0.58, 0.20, 0.0, true, true)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.210, 0.545, 0.0), Vector3(0.218, 0.535, 0.0), 0.006, 0.006, Color(0.16, 0.13, 0.10), seed + 3.3, 6, 0.30, 0.58, 0.20, 0.0, true, true)
		_boxc(batch, "clutter_metal", metal, xf, Vector3(0.224, 0.512, 0.0), Vector3(0.030, 0.045, 0.038), Basis.IDENTITY, Color(0.24, 0.16, 0.075), seed + 3.4, 0.40, 0.58, 0.30, 0.0)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.224, 0.535, -0.012), Vector3(0.224, 0.556, -0.012), 0.005, 0.005, Color(0.18, 0.14, 0.10), seed, 6, 0.30, 0.62, 0.25, 0.0, false, true)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.224, 0.535, 0.012), Vector3(0.224, 0.556, 0.012), 0.005, 0.005, Color(0.18, 0.14, 0.10), seed, 6, 0.30, 0.62, 0.25, 0.0, false, true)
		_tube(batch, "clutter_metal", metal, xf, Vector3(0.224, 0.556, -0.012), Vector3(0.224, 0.556, 0.012), 0.005, 0.005, Color(0.18, 0.14, 0.10), seed, 6, 0.30, 0.62, 0.25, 0.0, true, true)
	else:
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.148, 0.0), Vector2(0.180, 0.04), Vector2(0.193, 0.11), Vector2(0.185, 0.17), Vector2(0.195, 0.24), Vector2(0.185, 0.31), Vector2(0.195, 0.38), Vector2(0.185, 0.45), Vector2(0.195, 0.52), Vector2(0.190, 0.60), Vector2(0.210, 0.635)], sides, g, seed, 0.36, 0.62, 0.54, 0.20, true, false)
		_lathe(batch, "clutter_metal", metal, xf, [Vector2(0.212, 0.640), Vector2(0.216, 0.658), Vector2(0.199, 0.682), Vector2(0.130, 0.709), Vector2(0.0, 0.721)], sides, g.lightened(0.08), seed + 1.9, 0.38, 0.55, 0.32, 0.0, false, false)
		_boxc(batch, "clutter_metal", metal, xf, Vector3(0.0, 0.740, 0.0), Vector3(0.12, 0.022, 0.028), Basis.IDENTITY, Color(0.18, 0.22, 0.20), seed + 2.3, 0.28, 0.55, 0.18, 0.0)
