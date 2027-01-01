class_name TrackPath
extends RefCounted
## 程序化连续轨道线形。
## 由种子生成带随机谐波的闭合半径函数（C∞ 连续曲率，无拼接缝），再用 Catmull-Rom 样条平滑；
## 轨道几何沿连续曲线扫掠，不使用预制轨道块拼接。

const GAUGE := 1.435
const BASE_Y := 0.77          # 轨顶相对地面(y=0)的高度：道砟底面(轨顶-0.77)正好落地
const SAMPLE_STEP := 4.0

var seed_value: int = 0
var curve: Curve3D = Curve3D.new()
var length: float = 0.0
var control_points: PackedVector3Array = PackedVector3Array()
var min_radius: float = 0.0
var max_radius: float = 0.0
var max_cant: float = 0.0
# One radius in metres per ~4 m sample interval, indexed from the loop origin.
var ballast_radius := PackedFloat32Array()
# Arc length (m) of each editable control point, in control-point order.
var control_s := PackedFloat32Array()
var _n: int = 0
var _curv: PackedFloat32Array = PackedFloat32Array()
var _cant: PackedFloat32Array = PackedFloat32Array()
var _samples: PackedVector3Array = PackedVector3Array()

const XIHE := 20010416
const DEFAULT := 20010102
const BLANK := 20010417

func generate(p_seed: int) -> void:
	seed_value = p_seed
	if p_seed == XIHE or p_seed == DEFAULT or p_seed == BLANK:
		var points := []
		if p_seed == BLANK:
			for x in range(-35,36,10): points.append(Vector2(x,0))
		else:
			# 3 km 标定直线。端点与地面格边对齐，整条线横向八格。
			for x in range(-1500,1501,60):
				points.append(Vector2(x,0))
		from_control_points(points,BASE_Y,true,p_seed)
		return
	if p_seed == 20001021:
		var points := []
		# 四段谷地直线，转弯处半径 120 m，两端独立。
		for row in 4:
			var sign_x := 1 if row % 2 == 0 else -1
			for j in 21:
				points.append(Vector2(sign_x * (-310 + 31*j), -360 + row*240))
			if row < 3:
				for j in range(1, 12):
					var a := j * PI / 12
					points.append(Vector2(sign_x * (310 + 120*sin(a)), -240 + row*240 - 120*cos(a)))
		from_control_points(points, BASE_Y, true)
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = p_seed
	curve = Curve3D.new()
	curve.closed = true
	curve.bake_interval = 1.0
	var n_ctrl := 36
	var r0 := 215.0 + rng.randf_range(-8.0, 12.0)
	var harmonics: Array = []
	for k in [2, 3, 4, 5, 6]:
		harmonics.append([k, rng.randf_range(-1.0, 1.0) * (15.0 / float(k - 1)) / (1.0 + 0.3 * float(k)), rng.randf_range(0.0, TAU)])
	control_points = PackedVector3Array()
	for i in n_ctrl:
		var th := TAU * float(i) / float(n_ctrl)
		var r := r0
		for h in harmonics:
			r += float(h[1]) * sin(float(h[0]) * th + float(h[2]))
		control_points.append(Vector3(cos(th) * r, BASE_Y, sin(th) * r))
	for i in n_ctrl:
		var prev := control_points[(i - 1 + n_ctrl) % n_ctrl]
		var nxt := control_points[(i + 1) % n_ctrl]
		var tangent := (nxt - prev) / 6.0
		curve.add_point(control_points[i], -tangent, tangent)
	length = curve.get_baked_length()
	_build_samples()

## 由用户编辑的闭合控制点多边形重建线形：Catmull-Rom 切线，无随机项。
func from_control_points(points: Array, y: float = BASE_Y, open_line := false, route_seed := 20001021) -> void:
	seed_value = route_seed if open_line else 0
	curve = Curve3D.new()
	curve.closed = not open_line
	curve.bake_interval = 1.0
	control_points = PackedVector3Array()
	for raw in points:
		var v := Vector2.ZERO
		if raw is Vector3:
			v = Vector2(raw.x, raw.z)
		elif raw is Vector2:
			v = raw
		control_points.append(Vector3(v.x, y, v.y))
	var n_ctrl := control_points.size()
	if n_ctrl < 3:
		return
	for i in n_ctrl:
		var prev := control_points[(i - 1 + n_ctrl) % n_ctrl]
		var nxt := control_points[(i + 1) % n_ctrl]
		if not curve.closed:
			if i == 0: prev = control_points[i]*2 - nxt
			if i == n_ctrl-1: nxt = control_points[i]*2 - prev
		var tangent := (nxt - prev) / 6.0
		curve.add_point(control_points[i], -tangent, tangent)
	length = curve.get_baked_length()
	_build_samples()

func control_points_xz() -> Array[Vector2]:
	var out: Array[Vector2] = []
	for p in control_points:
		out.append(Vector2(p.x, p.z))
	return out

func _build_samples() -> void:
	_n = maxi(8, int(ceil(length / SAMPLE_STEP)))
	_samples = PackedVector3Array()
	_curv = PackedFloat32Array()
	_cant = PackedFloat32Array()
	_samples.resize(_n)
	var settings: Dictionary = preload("res://config/ballast.json").data
	ballast_radius.resize(_n)
	ballast_radius.fill(maxf(0.0, settings.radius))
	for key in settings.segments:
		if key.is_valid_int() and int(key) >= 0 and int(key) < _n:
			ballast_radius[int(key)] = maxf(0.0, settings.segments[key].radius)
	_curv.resize(_n)
	_cant.resize(_n)
	# 让采样步长近似均匀
	var ds := length / float(_n)
	for i in _n:
		_samples[i] = _sample_position(length * float(i) / float(_n))
	# 数值曲率（水平面内航向角对弧长的变化率），并据此求真实曲线半径与平衡超高
	for i in _n:
		var p0 := _samples[(i - 1 + _n) % _n]
		var p1 := _samples[i]
		var p2 := _samples[(i + 1) % _n]
		var p3 := _samples[(i + 2) % _n]
		var t0 := (p1 - p0).normalized()
		var t1 := (p3 - p2).normalized()
		var yaw0 := atan2(t0.x, t0.z)
		var yaw1 := atan2(t1.x, t1.z)
		var kappa := wrapf(yaw1 - yaw0, -PI, PI) / ds
		if not curve.closed and (i == 0 or i >= _n-2): kappa = 0.0
		_curv[i] = kappa
		# 平衡超高：按设计速度 25 m/s 计算，限制在 ±0.12 m
		var cant_m := clampf(kappa * GAUGE * 25.0 * 25.0 / 9.81, -0.12, 0.12)
		_cant[i] = atan(cant_m / GAUGE)
	min_radius = 1e12
	max_radius = 0.0
	var max_abs_k := 0.0
	var min_abs_k := 1e12
	for k in _curv:
		var ak := absf(k)
		if ak > 1e-7:
			max_abs_k = maxf(max_abs_k, ak)
			min_abs_k = minf(min_abs_k, ak)
	if max_abs_k > 1e-7:
		min_radius = 1.0 / max_abs_k
	if min_abs_k < 1e11:
		max_radius = 1.0 / min_abs_k
	max_cant = 0.0
	for c in _cant:
		max_cant = maxf(max_cant, absf(c))
	_map_control_points()

## 把每个控制点吸附到最近的曲线弧长，供「按控制点圈定区间」使用。
func _map_control_points() -> void:
	control_s.clear()
	if _n <= 0 or control_points.is_empty() or length <= 0.0:
		return
	control_s.resize(control_points.size())
	for k in control_points.size():
		var cp := control_points[k]
		var cx := cp.x
		var cz := cp.z
		var best_i := 0
		var best_d := INF
		for i in _n:
			var sp := _samples[i]
			var d := (sp.x - cx) * (sp.x - cx) + (sp.z - cz) * (sp.z - cz)
			if d < best_d:
				best_d = d
				best_i = i
		var base_s := length * float(best_i) / float(_n)
		var refine_s := base_s
		for step_i in range(-16, 17):
			var s := at_distance(base_s + float(step_i) * 0.25)
			var p := _sample_position(s)
			var d2 := (p.x - cx) * (p.x - cx) + (p.z - cz) * (p.z - cz)
			if d2 < best_d:
				best_d = d2
				refine_s = s
		control_s[k] = refine_s

func control_point_offsets() -> PackedFloat32Array:
	return control_s

func at_distance(s: float) -> float:
	return fposmod(s,length) if curve.closed else clampf(s, 0, length)

func line_offset(s: float) -> float:
	if seed_value != 20001021: return 0.0
	# 洞口渐变为两座单线洞，明线中心距 6.4 m。
	return 6.4 + 11.6 * (1.0 - smoothstep(112.0, 270.0, absf(s - (length*0.5 + 498.5))))

## u 已规整到 [0, length]。闭环烘焙数组首尾重合，但 sample_baked 的三次插值
## 在两端重复端点作邻点，导致匀速过缝时先快后慢。只给首末段补上环另一侧的邻点。
func _sample_position(u: float) -> Vector3:
	if curve.closed and minf(u, length - u) <= curve.bake_interval:
		var pts := curve.get_baked_points()
		var first := pts[0].distance_to(pts[1])
		if u < first:
			return pts[0].cubic_interpolate(pts[1], pts[-2], pts[2], u / first)
		var last := pts[-2].distance_to(pts[-1])
		if length - u < last:
			return pts[-2].cubic_interpolate(pts[-1], pts[-3], pts[1], 1.0 - (length - u) / last)
	return curve.sample_baked(u, true)

func sample_transform(s: float) -> Transform3D:
	var u := at_distance(s)
	var p := _sample_position(u)
	var p_prev := _sample_position(at_distance(u - 2.0))
	var p_next := _sample_position(at_distance(u + 2.0))
	var fwd := (p_next - p_prev).normalized()
	if fwd.length() < 0.5:
		fwd = Vector3.FORWARD
	var f := u / length * float(_n)
	var i0 := mini(int(floor(f)), _n-1)
	var i1 := (i0 + 1) % _n
	var a: float = f - floor(f)
	var roll := lerp_angle(_cant[i0], _cant[i1], a)
	var b := Basis.looking_at(fwd, Vector3.UP)
	b = b.rotated(b.z, roll)
	return Transform3D(b, p)

func point_at(s: float, lateral: float, height: float = 0.0) -> Vector3:
	var xf := sample_transform(s)
	return xf.origin + xf.basis.x * lateral + xf.basis.y * height

func offset_transform(s: float, lateral: float, height: float = 0.0) -> Transform3D:
	var xf := sample_transform(s)
	xf.origin += xf.basis.x * lateral + xf.basis.y * height
	return xf

## 把世界坐标投影回线路里程（只用平面距离，摄像机高度不影响结果）。
## 先按 4 m 采样粗查，再两级细化到约 0.4 m；摄像机脱离列车时景物仍按它加载。
func closest_s(p: Vector3) -> float:
	if _n <= 0 or length <= 0.0:
		return 0.0
	var ds := length / float(_n)
	var best_d := INF
	var best_s := 0.0
	for i in _n:
		var q := _samples[i]
		var d := (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z)
		if d < best_d:
			best_d = d
			best_s = float(i) * ds
	var span := ds * 0.25
	for _pass in 2:
		var center := best_s
		for k in range(-8, 9):
			var s := _wrap_s(center + float(k) * span)
			var q := _sample_position(s)
			var d := (q.x - p.x) * (q.x - p.x) + (q.z - p.z) * (q.z - p.z)
			if d < best_d:
				best_d = d
				best_s = s
		span *= 0.25
	return best_s

func _wrap_s(v: float) -> float:
	return fposmod(v, length) if curve.closed else clampf(v, 0.0, length)

func curvature_at(s: float) -> float:
	var u := at_distance(s)
	var f := u / length * float(_n)
	var i0 := mini(int(floor(f)), _n-1)
	var i1 := (i0 + 1) % _n
	return lerpf(_curv[i0], _curv[i1], f - floor(f))



func ballast_radius_at(s: float) -> float:
	var f := at_distance(s) * _n / length - 0.5
	var i := floori(f)
	return lerpf(ballast_radius[posmod(i, _n)], ballast_radius[(i+1)%_n], smoothstep(0.0, 1.0, f-i))

func live_blocks(s: float) -> Array:
	var u := clampf(6.0*s/length,0.0,5.99999)
	var i := floori(u)
	var neighbor := i + (1 if u-i >= 0.5 else -1)
	return [i,neighbor] if neighbor >= 0 and neighbor < 6 else [i]
