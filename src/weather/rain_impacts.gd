class_name RainImpacts
extends Node3D
## 雨滴撞击表现（CPU 粒子池 + MultiMesh，单批绘制）：
## - 地面/道砟/轨枕/轨顶的落地水花（冠状飞溅 + 次级反弹水滴）与扩散涟漪；
## - 可动车辆/拖车车顶的溅水与车顶檐口滴水（雨停后仍会滴一段时间）；
## - 滴水落地再触发小水花与涟漪（“嘀嗒”）。
## 全部参数由 WeatherModel 的有效雨强、雪量、风驱动；纯逻辑与渲染分离，可无头测试。

const MAX_SPLASH := 1280
const MAX_RING := 3072
const MAX_DRIP := 200
# 近景雨滴：人眼/相机在 4 m 外拍不到雨滴，所以发射盒只需覆盖相机周围这一小圈，
# 粒子数相应收窄，避免把 46 m 盒里的绝大多数粒子浪费在不可见处。
const RAIN_VISIBLE_DIST := 4.0
const RAIN_COUNT := 2600
const RAIN_LIFETIME := 1.45
const RAIN_EMITTER_WIDTH := 8.4
const SNOW_EMITTER_WIDTH := 46.0
# 降水通量（滴 / s / m²）沿用旧标定：决定地面水花与车顶溅水密度，不随渲染盒收窄而改变。
const EMITTER_WIDTH := 46.0
const SPLASH_HALF := 13.5
const FLUX := 12500.0 / (RAIN_LIFETIME * EMITTER_WIDTH * EMITTER_WIDTH)
# Only a fraction of hits produce a visible crown and ring.
const GROUND_SPAWN_RATE := FLUX * 4.0 * SPLASH_HALF * SPLASH_HALF * 0.25

static func liquid_amount(rain: float, _snow: float) -> float:
	# 面板各天气项可叠加：雨与雪同时开启时各自生效，雪不再把雨量乘成 0。
	return clampf(rain, 0.0, 1.0)

const FOCUS_DIST := 9.0
const GRAVITY := 9.81
const GCELL := 2.0
const GN := 500                   # 覆盖 -500..500 的 2m 高度栅格
const GN_HALF := 250
const GROUND_GRID_RADIUS := 7.2   # 覆盖道砟顶面/边坡/外侧平台（外沿最大约 6.4m）+ 余量

const KIND_GROUND := 0
const KIND_ROOF := 1
const BALLAST_TOP := -0.37
const BALLAST_BASE := -0.77
const BALLAST_BENCH_TOP := -0.763      # 道砟外侧平台面（base + 0.007）
const BALLAST_BENCH_LIP := -0.752      # 平台内沿一行（base + 0.018）
const BALLAST_TOE_BASE := 2.95
const SLEEPER_HALF := 1.30
const SLEEPER_SPACING := 0.6
const SLEEPER_HALF_LEN := 0.093        # 枕中半宽扣除纵向抖动
const RAIL_HALF_GAUGE := 0.7175
const RAIL_TOP_HALF := 0.05

var model: WeatherModel
var track: TrackPath
var train_node: Node3D
var field: TerrainField
var rng := RandomNumberGenerator.new()

var spawned_splashes: int = 0
var spawned_rings: int = 0
var spawned_drips: int = 0

var _splash_mm: MultiMesh
var _splash_mat: ShaderMaterial
var _ring_mm: MultiMesh
var _drip_mm: MultiMesh

# --- 水花池（地面 + 车顶）---
var _s_pos := PackedVector3Array()
var _s_vel := PackedVector3Array()
var _s_age := PackedFloat32Array()
var _s_life := PackedFloat32Array()
var _s_size := PackedFloat32Array()
var _s_seed := PackedFloat32Array()
var _s_nrm := PackedVector3Array()
var _s_n: int = 0

# --- 涟漪池 ---
var _r_pos := PackedVector3Array()
var _r_velocity := PackedVector3Array()
var _r_age := PackedFloat32Array()
var _r_life := PackedFloat32Array()
var _r_size := PackedFloat32Array()
var _r_seed := PackedFloat32Array()
var _r_nrm := PackedVector3Array()
var _r_n: int = 0

# --- 滴水池 ---
var _d_pos := PackedVector3Array()
var _d_vel := PackedVector3Array()
var _d_age := PackedFloat32Array()
var _d_life := PackedFloat32Array()
var _d_size := PackedFloat32Array()
var _d_seed := PackedFloat32Array()
var _d_n: int = 0

var _ground_station := PackedInt32Array()
var _ground_dist := PackedFloat32Array()
var _frame_pos := PackedVector3Array()
var _frame_x := PackedVector3Array()
var _frame_y := PackedVector3Array()
var _frame_f := PackedVector3Array()
var _grid_ready := false
var _vehicles: Array = []
var _vehicles_built := false
var building_eaves: Array = []
var _runoff_time := 0.0
var _roof_wetness := 0.0
var _spawn_accum := 0.0
var _cam: Camera3D
var _focus := Vector3(0.0, 0.0, -9.0)
var _cam_right := Vector3.RIGHT
var _cam_up := Vector3.UP
var _ballast_noise: FastNoiseLite

func setup(p_model: WeatherModel, p_track: TrackPath = null, p_train: Node3D = null, p_field: TerrainField = null) -> void:
	model = p_model
	track = p_track
	train_node = p_train
	field = p_field
	rng.seed = 20261215
	_resize_pools()
	_build_visuals()
	if track != null:
		_init_ballast_profile()
		_build_ground_grid()

func attach_world(p_track: TrackPath, p_train: Node3D, p_field: TerrainField = null) -> void:
	track = p_track
	train_node = p_train
	field = p_field
	_vehicles_built = false
	_vehicles.clear()
	if track != null:
		_init_ballast_profile()
		_build_ground_grid()

func set_terrain(p_field: TerrainField) -> void:
	field = p_field

## 轨道走廊以外的受雨面：跟随自然起伏地表；未挂高度场时退回平地。
func _terrain_surface(x: float, z: float) -> Dictionary:
	if field != null:
		return {"y": field.height_at(x, z), "normal": field.ground_normal(x, z), "kind": "terrain"}
	return {"y": 0.0, "normal": Vector3.UP, "kind": "terrain"}

func _init_ballast_profile() -> void:
	_ballast_noise = FastNoiseLite.new()
	if track != null:
		_ballast_noise.seed = track.seed_value
	_ballast_noise.frequency = 0.68

## 与 Ballast.build() 相同的断面噪声/半径规则，得到该里程处道砟顶宽、平台内沿/外沿半径。
func _band_limits(si: int, lat_signed: float, s_est: float) -> Dictionary:
	if _ballast_noise == null:
		_init_ballast_profile()
	var ax := _frame_x[si]
	var side := -1.0 if lat_signed < 0.0 else 1.0
	var right := Vector3(ax.x, 0.0, ax.z)
	if right.length_squared() < 1e-8:
		right = Vector3.RIGHT
	right = right.normalized()
	var toe := _frame_pos[si] + right * side * BALLAST_TOE_BASE
	var bank := _ballast_noise.get_noise_2d(toe.x, toe.z)
	var radius := track.ballast_radius_at(clampf(s_est, 0.0, maxf(track.length - 0.001, 0.0))) if track != null else 3.0
	var base_shift := BALLAST_TOE_BASE + bank * 0.44
	return {
		"w_top": 1.72 + 0.09 * bank,
		"w1": base_shift + radius * 0.16,
		"w5": base_shift + radius,
	}

func refresh_vehicles() -> void:
	_vehicles_built = false
	_vehicles.clear()

func roof_wetness() -> float:
	return _roof_wetness

func active_splashes() -> int:
	return _s_n

func active_rings() -> int:
	return _r_n

func active_drips() -> int:
	return _d_n

func prime_precipitation(amount: float = 1.0) -> void:
	# 截图/快进用：直接进入“已下了一段时间雨”的湿润状态
	_roof_wetness = clampf(amount, 0.0, 1.0)

func _resize_pools() -> void:
	_s_pos.resize(MAX_SPLASH); _s_vel.resize(MAX_SPLASH); _s_age.resize(MAX_SPLASH)
	_s_life.resize(MAX_SPLASH); _s_size.resize(MAX_SPLASH); _s_seed.resize(MAX_SPLASH); _s_nrm.resize(MAX_SPLASH)
	_r_velocity.resize(MAX_RING)
	_r_pos.resize(MAX_RING); _r_age.resize(MAX_RING); _r_life.resize(MAX_RING)
	_r_size.resize(MAX_RING); _r_seed.resize(MAX_RING); _r_nrm.resize(MAX_RING)
	_d_pos.resize(MAX_DRIP); _d_vel.resize(MAX_DRIP); _d_age.resize(MAX_DRIP)
	_d_life.resize(MAX_DRIP); _d_size.resize(MAX_DRIP); _d_seed.resize(MAX_DRIP)

func _make_multimesh(cap: int, shader_path: String, node_name: String, plane: bool) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	if plane:
		var pm := PlaneMesh.new()
		pm.size = Vector2(1.0, 1.0)
		mm.mesh = pm
	else:
		var qm := QuadMesh.new()
		qm.size = Vector2(1.0, 1.0)
		mm.mesh = qm
	mm.instance_count = cap
	mm.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = mm
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 120.0
	var mat := ShaderMaterial.new()
	mat.shader = load(shader_path)
	node.material_override = mat
	add_child(node)
	return mm

func set_view_hidden(hidden: bool) -> void:
	for nm in ["SplashMultiMesh", "RippleMultiMesh", "DripMultiMesh"]:
		var node := get_node_or_null(nm) as MultiMeshInstance3D
		if node != null:
			node.visible = not hidden

func _build_visuals() -> void:
	_splash_mm = _make_multimesh(MAX_SPLASH, "res://src/weather/rain_splash.gdshader", "SplashMultiMesh", false)
	_ring_mm = _make_multimesh(MAX_RING, "res://src/weather/rain_ripple.gdshader", "RippleMultiMesh", true)
	_drip_mm = _make_multimesh(MAX_DRIP, "res://src/weather/rain_drip.gdshader", "DripMultiMesh", false)
	# 水花翻页图集（4×5 帧，取自参考 demo 的 Splash.png）
	var sn := get_node_or_null("SplashMultiMesh") as MultiMeshInstance3D
	if sn != null:
		_splash_mat = sn.material_override as ShaderMaterial
		if _splash_mat != null:
			_splash_mat.set_shader_parameter("splash_atlas", load("res://assets/textures/weather/splash_flipbook.png"))
			_splash_mat.set_shader_parameter("frame_cols", 4.0)
			_splash_mat.set_shader_parameter("frame_rows", 5.0)

# ---------------------------------------------------------------- 地面高度栅格
func _build_ground_grid() -> void:
	_ground_station.resize(GN * GN)
	_ground_station.fill(-1)
	_ground_dist.resize(GN * GN)
	_ground_dist.fill(1e9)
	_frame_pos.clear(); _frame_x.clear(); _frame_y.clear(); _frame_f.clear()
	_grid_ready = false
	if track == null:
		return
	var steps := maxi(int(ceil(track.length)), 16)
	_frame_pos.resize(steps); _frame_x.resize(steps); _frame_y.resize(steps); _frame_f.resize(steps)
	for i in steps:
		var fr := track.sample_transform(float(i))
		_frame_pos[i] = fr.origin
		_frame_x[i] = fr.basis.x.normalized()
		_frame_y[i] = fr.basis.y.normalized()
		_frame_f[i] = (-fr.basis.z).normalized()
		var lat_axis := Vector3(_frame_x[i].x, 0.0, _frame_x[i].z)
		if lat_axis.length_squared() < 1e-8:
			continue
		lat_axis = lat_axis.normalized()
		var c := fr.origin
		var gr := GROUND_GRID_RADIUS
		var ix0 := clampi(int(floor((c.x - gr) / GCELL)) + GN_HALF, 0, GN - 1)
		var ix1 := clampi(int(floor((c.x + gr) / GCELL)) + GN_HALF, 0, GN - 1)
		var iz0 := clampi(int(floor((c.z - gr) / GCELL)) + GN_HALF, 0, GN - 1)
		var iz1 := clampi(int(floor((c.z + gr) / GCELL)) + GN_HALF, 0, GN - 1)
		for iz in range(iz0, iz1 + 1):
			var cz := (float(iz - GN_HALF) + 0.5) * GCELL
			for ix in range(ix0, ix1 + 1):
				var cx := (float(ix - GN_HALF) + 0.5) * GCELL
				var dx := cx - c.x
				var dz := cz - c.z
				var d2 := dx * dx + dz * dz
				if d2 > gr * gr:
					continue
				var idx := iz * GN + ix
				if d2 < _ground_dist[idx]:
					_ground_dist[idx] = d2
					_ground_station[idx] = i
	_grid_ready = true

## 返回任意 (x, z) 处受雨面的真实高度、法线与类别（rail/sleeper/ballast_top/ballast_slope/ballast_bench/terrain）。
## 轨枕按默认间距与枕面保守内区判定；道砟平台按其噪声后的真实边界判定。
func _surface_at(x: float, z: float) -> Dictionary:
	if not _grid_ready:
		return _terrain_surface(x, z)
	var ix := int(floor(x / GCELL)) + GN_HALF
	var iz := int(floor(z / GCELL)) + GN_HALF
	if ix < 0 or ix >= GN or iz < 0 or iz >= GN:
		return _terrain_surface(x, z)
	var si := _ground_station[iz * GN + ix]
	if si < 0:
		return _terrain_surface(x, z)
	var c := _frame_pos[si]
	var ax := _frame_x[si]
	var ay := _frame_y[si]
	var fw := _frame_f[si]
	var u := Vector3(ax.x, 0.0, ax.z)
	if u.length_squared() < 1e-8:
		return _terrain_surface(x, z)
	u = u.normalized()
	var d := Vector3(x - c.x, 0.0, z - c.z)
	var lat_h := d.dot(u)
	var a := absf(lat_h)
	if a > GROUND_GRID_RADIUS:
		return _terrain_surface(x, z)
	var lon := d.dot(fw)
	var s_est := clampf(float(si) + lon, 0.0, maxf(track.length - 0.001, 0.0)) if track != null else float(si)
	var lim := _band_limits(si, lat_h, s_est)
	var w_top: float = lim["w_top"]
	var w1: float = lim["w1"]
	var w5: float = lim["w5"]
	var kind := "terrain"
	var py := 0.0
	var world_y := false
	if absf(a - RAIL_HALF_GAUGE) <= RAIL_TOP_HALF:
		kind = "rail"
		py = 0.0
	else:
		var sleeper_center: float = (floorf(s_est / SLEEPER_SPACING) + 0.5) * SLEEPER_SPACING
		var on_sleeper := absf(lat_h) <= SLEEPER_HALF and absf(s_est - sleeper_center) <= SLEEPER_HALF_LEN
		if on_sleeper:
			kind = "sleeper"
			py = TrackBuilder.sleeper_height(lat_h)
		elif a <= w_top:
			kind = "ballast_top"
			py = BALLAST_TOP
		elif a < w1:
			kind = "ballast_slope"
			var t_slope := clampf((a - w_top) / maxf(w1 - w_top, 0.01), 0.0, 1.0)
			py = lerpf(BALLAST_TOP, BALLAST_BENCH_LIP, t_slope)
		elif a <= w5:
			kind = "ballast_bench"
			var t_bench := clampf((a - w1) / maxf(w5 - w1, 0.01), 0.0, 1.0)
			py = lerpf(BALLAST_BENCH_LIP, BALLAST_BENCH_TOP, smoothstep(0.0, 0.15, t_bench))
			world_y = true
		else:
			return _terrain_surface(x, z)
	if world_y:
		return {"y": c.y + py, "normal": Vector3.UP, "kind": kind, "lat": lat_h, "s": s_est}
	var y := c.y + lat_h * ax.y + py * ay.y
	var n := ay
	if kind == "sleeper":
		var slope := (TrackBuilder.sleeper_height(lat_h + 0.001) - TrackBuilder.sleeper_height(lat_h - 0.001)) / 0.002
		n = (ay - ax * slope).normalized()
	if kind == "ballast_slope":
		var dh := (BALLAST_BENCH_LIP - BALLAST_TOP) / maxf(w1 - w_top, 0.01)
		n = (ax * signf(lat_h) + ay * dh).normalized().cross(fw).normalized()
		if n.y < 0.0:
			n = -n
	return {"y": y, "normal": n, "kind": kind, "lat": lat_h, "s": s_est}

func ground_y(x: float, z: float) -> float:
	return float(_surface_at(x, z)["y"])

func ground_normal(x: float, z: float) -> Vector3:
	return _surface_at(x, z)["normal"]

## 支撑检查：中心周围整圈采样必须落在同一类表面且高度连续，水花/涟漪才不会跨到钢轨、轨枕、
## 道砟边坡、平台外沿或地形与道砟的交界边缘上。
func _ground_edge_safe(x: float, z: float, radius: float) -> bool:
	var center := _surface_at(x, z)
	var kind := str(center.get("kind", "terrain"))
	if kind == "rail" or kind == "ballast_slope":
		return false
	var cy := float(center["y"])
	var n := 8
	for i in n:
		var ang := TAU * float(i) / float(n)
		var sp := _surface_at(x + cos(ang) * radius, z + sin(ang) * radius)
		if str(sp.get("kind", "terrain")) != kind:
			return false
		var dy := absf(float(sp["y"]) - cy)
		var limit := 0.021 if kind != "terrain" else 0.020 + 0.24 * radius
		if dy > limit:
			return false
		if kind == "terrain" and (sp["normal"] as Vector3).y < 0.78:
			return false
	return true

# ---------------------------------------------------------------- 车辆车顶/檐口
func _subtree_local_aabb(node: Node3D, vehicle: Node3D) -> AABB:
	var inv := _world_xform(vehicle).affine_inverse()
	var has := false
	var result := AABB()
	var stack: Array = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null and mi.visible:
				var a := (inv * _world_xform(mi)) * mi.get_aabb()
				if str(mi.name).begins_with("SS1 | 连续外蒙皮"):
					return a
				if not has:
					result = a
					has = true
				else:
					result = result.merge(a)
		for ch in cur.get_children():
			stack.append(ch)
	return result if has else AABB()

func _world_xform(node: Node3D) -> Transform3D:
	# 场景树就绪时直接取 global_transform；测试/尚未入树时沿父链累乘本地变换。
	if node.is_inside_tree():
		return node.global_transform
	var t := node.transform
	var p := node.get_parent()
	while p != null and p is Node3D:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t

func _collect_roof_surfaces(node: Node3D, vehicle: Node3D) -> Array:
	var inv_vehicle := _world_xform(vehicle).affine_inverse()
	var hull_nodes: Array = []
	var all_nodes: Array = []
	var stack: Array = [node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null and mi.visible and mi.mesh.get_surface_count() > 0:
				var xf := inv_vehicle * _world_xform(mi)
				var pair := [mi, xf]
				all_nodes.append(pair)
				if str(mi.name).begins_with("SS1 | 连续外蒙皮"):
					hull_nodes.append(pair)
		for ch in cur.get_children():
			stack.append(ch)
	var chosen: Array = hull_nodes if not hull_nodes.is_empty() else all_nodes
	var out: Array = []
	for item in chosen:
		var mi: MeshInstance3D = item[0]
		var tri := mi.mesh.generate_triangle_mesh()
		if tri == null or tri.get_faces().is_empty():
			continue
		var xf: Transform3D = item[1]
		out.append({"mesh": tri, "xform": xf, "inv": xf.affine_inverse()})
	return out

func _sample_vehicle_roof(v: Dictionary, lx: float, lz: float) -> Dictionary:
	var aabb: AABB = v["aabb"]
	var roof_y := aabb.position.y + aabb.size.y
	var surfaces: Array = v.get("roof_surfaces", [])
	if surfaces.is_empty():
		return {"position": Vector3(lx, roof_y, lz), "normal": Vector3.UP}
	var from_p := Vector3(lx, roof_y + 0.6, lz)
	var best_y := -1e20
	var best_pos := Vector3.ZERO
	var best_n := Vector3.UP
	var found := false
	for s in surfaces:
		var mesh: TriangleMesh = s["mesh"]
		var inv: Transform3D = s["inv"]
		var hit := mesh.intersect_ray(inv * from_p, inv.basis * Vector3.DOWN)
		if hit.is_empty():
			continue
		var xf: Transform3D = s["xform"]
		var hp: Vector3 = xf * (hit["position"] as Vector3)
		if hp.y <= best_y:
			continue
		var ln: Vector3 = inv.basis.transposed() * (hit["normal"] as Vector3)
		if ln.length_squared() < 1e-8:
			continue
		best_y = hp.y
		best_pos = hp
		best_n = ln.normalized()
		found = true
	if not found or best_n.y < 0.15:
		return {}
	return {"position": best_pos, "normal": best_n}

func _normal_world(xform: Transform3D, n: Vector3) -> Vector3:
	var wn := xform.basis.inverse().transposed() * n
	if wn.length_squared() < 1e-8:
		return Vector3.UP
	return wn.normalized()

func _add_vehicle_record(node: Node3D, local: AABB, roof_src: Node3D = null) -> void:
	if node == null or not is_instance_valid(node):
		return
	var ngt := _world_xform(node)
	if ngt.basis.determinant() == 0.0:
		return
	
	if local.size.x < 0.2 or local.size.z < 0.2 or local.size.y < 0.2:
		return
	var roof_y := local.position.y + local.size.y
	var half_x := maxf(local.size.x * 0.5 * 0.88, 0.4)
	var half_z := maxf(local.size.z * 0.5 * 0.92, 1.0)
	var eaves: Array = []
	for side in [-1.0, 1.0]:
		for k in 6:
			var t := (float(k) + 0.5) / 6.0
			eaves.append(Vector3(side * half_x, roof_y - 0.12, lerpf(-half_z, half_z, t)))
	var src: Node3D = roof_src if roof_src != null else node
	_vehicles.append({"node": node, "aabb": local, "eaves": eaves, "roof_surfaces": _collect_roof_surfaces(src, node), "roof_accum": rng.randf(), "drip_accum": rng.randf()})

func _rebuild_vehicles() -> void:
	_vehicles.clear()
	_vehicles_built = true
	if train_node == null or not is_instance_valid(train_node):
		return
	var head_src: Node3D = train_node.get("model_root") as Node3D
	if head_src == null:
		head_src = train_node
	var wa := _subtree_local_aabb(head_src, train_node)
	if wa.size != Vector3.ZERO:
		_add_vehicle_record(train_node, wa, head_src)
	var trailer_root := train_node.get_node_or_null("TrailingVehicles")
	var trailing: Variant = trailer_root.get_children() if trailer_root != null else train_node.get("trailing_nodes")
	if trailing is Array:
		for n in (trailing as Array):
			if n is Node3D and is_instance_valid(n):
				var node := n as Node3D
				var twa := _subtree_local_aabb(node, node)
				if twa.size != Vector3.ZERO:
					_add_vehicle_record(node, twa, node)
	# 解挂后留在原地的独立车列：每节车同样参与车顶溅水与檐口滴水。
	var detached_root := train_node.get_node_or_null("DetachedConsists")
	if detached_root != null:
		for cut in detached_root.get_children():
			if not (cut is Node3D) or not is_instance_valid(cut):
				continue
			for n in cut.get_children():
				if n is Node3D and is_instance_valid(n):
					var dnode := n as Node3D
					var dwa := _subtree_local_aabb(dnode, dnode)
					if dwa.size != Vector3.ZERO:
						_add_vehicle_record(dnode, dwa, dnode)

## 用真实车顶网格采样整圈支撑点：任何一点落空、偏离中心处的切平面、法线突变（檐口/凸起/折角）都拒绝。
## 以中心命中点的局部切平面为基准，倾斜平顶（如 20° 屋面）可通过，边缘外悬会被拒绝。
func _roof_edge_safe(v: Dictionary, lx: float, lz: float, radius: float, center_pos: Vector3, center_n: Vector3) -> bool:
	var diag := radius * 0.70710678
	var offs := [
		Vector2(radius, 0.0), Vector2(-radius, 0.0), Vector2(0.0, radius), Vector2(0.0, -radius),
		Vector2(diag, diag), Vector2(-diag, diag), Vector2(diag, -diag), Vector2(-diag, -diag),
	]
	var cn := center_n.normalized() if center_n.length_squared() > 1e-8 else Vector3.UP
	if cn.y < 0.12:
		return false
	for o in offs:
		var hit := _sample_vehicle_roof(v, lx + o.x, lz + o.y)
		if hit.is_empty():
			return false
		var hp: Vector3 = hit["position"]
		var dx := hp.x - center_pos.x
		var dz := hp.z - center_pos.z
		var plane_y := center_pos.y - (cn.x * dx + cn.z * dz) / maxf(cn.y, 0.05)
		if absf(hp.y - plane_y) > 0.045:
			return false
		var hn: Vector3 = hit["normal"]
		if hn.length_squared() < 1e-8 or hn.normalized().dot(cn) < 0.72:
			return false
	return true

func _emit_ground_impact(x: float, z: float, surf: Dictionary, size: float, life: float,
		ring_size: float, ring_life: float, ring_vel: Vector3 = Vector3.ZERO) -> bool:
	var edge_r := maxf(size * 0.775, ring_size * 0.5) + 0.035
	if not _ground_edge_safe(x, z, edge_r):
		return false
	var p := Vector3(x, float(surf["y"]), z)
	var gn: Vector3 = surf["normal"]
	_spawn_splash(p, gn, ring_vel, size, life, KIND_GROUND)
	_spawn_ring(p, gn, ring_size, ring_life, ring_vel)
	return true

# ---------------------------------------------------------------- 生成器
func _spawn_splash(pos: Vector3, normal: Vector3, vel: Vector3, size: float, life: float, _kind: int) -> void:
	var i: int
	if _s_n < MAX_SPLASH:
		i = _s_n
		_s_n += 1
	else:
		i = rng.randi() % MAX_SPLASH
	_s_pos[i] = pos
	_s_nrm[i] = normal.normalized() if normal.length_squared() > 1e-8 else Vector3.UP
	_s_vel[i] = vel
	_s_age[i] = 0.0
	_s_life[i] = maxf(life, 0.02)
	_s_size[i] = size
	_s_seed[i] = rng.randf()
	spawned_splashes += 1

func _spawn_ring(pos: Vector3, normal: Vector3, size: float, life: float, velocity := Vector3.ZERO) -> void:
	var i: int
	if _r_n < MAX_RING:
		i = _r_n
		_r_n += 1
	else:
		i = rng.randi() % MAX_RING
	_r_pos[i] = pos
	_r_nrm[i] = normal.normalized() if normal.length_squared() > 1e-8 else Vector3.UP
	_r_velocity[i] = velocity
	_r_age[i] = 0.0
	_r_life[i] = maxf(life, 0.02)
	_r_size[i] = size
	_r_seed[i] = rng.randf()
	spawned_rings += 1

func _drip_visibility(pos: Vector3) -> float:
	if _cam == null:
		return 1.0
	var limits := PropMeshFactory.RUNOFF_RANGE
	return 1.0 - smoothstep(limits.x, limits.y, pos.distance_to(_cam.global_position))

func _building_drips(dt: float, wet: float) -> void:
	if _cam == null or wet < 0.025:
		return
	for edge in building_eaves:
		var owner: Node3D = edge["owner"]
		if not owner.is_visible_in_tree():
			continue
		var xf := owner.global_transform
		var a: Vector3 = xf * edge["a"]
		var b: Vector3 = xf * edge["b"]
		var closest := Geometry3D.get_closest_point_to_segment(_cam.global_position, a, b)
		var fade := _drip_visibility(closest)
		if fade <= 0.0:
			continue
		var length_m := a.distance_to(b)
		var lanes := maxi(1, roundi(length_m * 2.8))
		# 固定汇水点，不规则间距；重雨时一颗大滴后常跟一颗小滴。
		var count := minf(8.0, float(edge["acc"]) + dt * length_m * wet * (7.0 + wet * 24.0) * fade)
		edge["acc"] = fmod(count, 1.0)
		for i in int(count):
			var lane := rng.randi_range(0, lanes - 1)
			var t := (lane + 0.5 + 0.33 * sin(lane * 73.13 + a.x + a.z)) / lanes
			var pos := a.lerp(b, t) - Vector3.UP * 0.006
			var hang := rng.randf_range(0.06, 0.27)
			_spawn_drip(pos, Vector3.DOWN * 0.09, rng.randf_range(0.72, 1.02), hang)
			if rng.randf() < wet * 0.52:
				_spawn_drip(pos, Vector3.DOWN * 0.14, 0.85, hang + 0.09)

func _spawn_drip(pos: Vector3, vel: Vector3, size: float, hang := 0.0) -> void:
	if _drip_visibility(pos) <= 0.0:
		return
	var i: int
	if _d_n < MAX_DRIP:
		i = _d_n
		_d_n += 1
	else:
		i = rng.randi() % MAX_DRIP
	_d_pos[i] = pos
	_d_vel[i] = vel
	_d_age[i] = -hang
	_d_life[i] = 1.6
	_d_size[i] = size
	_d_seed[i] = rng.randf()
	spawned_drips += 1

# ---------------------------------------------------------------- 每帧推进
func step(dt: float, rain: float, snow: float, _wind: float, _wind_vec: Vector2, cam: Camera3D, train_vel: Vector3) -> void:
	if dt <= 0.0:
		return
	if _splash_mat != null and model != null:
		_splash_mat.set_shader_parameter("daylight", model.daylight(model.time_hours))
	if not _vehicles_built and train_node != null:
		_rebuild_vehicles()
	_cam = cam
	_update_view_vectors()
	# 液态雨：雪很大时大部分变成固态降水，不产生水花
	var liquid := liquid_amount(rain, snow)
	if liquid > 0.02:
		_roof_wetness = move_toward(_roof_wetness, clampf(liquid * 1.3, 0.0, 1.0), dt / 2.5)
	else:
		_roof_wetness = move_toward(_roof_wetness, 0.0, dt / 13.0)

	_runoff_time += dt
	var cover := model.snow_cover if model != null else 0.0
	var gate := 1.0 - smoothstep(0.03, 0.16, cover)
	var runoff := maxf(liquid, _roof_wetness) * gate
	PropMeshFactory.update_runoff(runoff, _runoff_time)
	_building_drips(dt, _roof_wetness * gate)

	# 地面水花与涟漪
	if liquid > 0.01:
		_spawn_accum = minf(32.0, _spawn_accum + liquid * GROUND_SPAWN_RATE * dt)
		var budget := int(_spawn_accum)
		_spawn_accum -= budget
		for hit in budget:

			var x := _focus.x + rng.randf_range(-SPLASH_HALF, SPLASH_HALF)
			var z := _focus.z + rng.randf_range(-SPLASH_HALF, SPLASH_HALF)
			var surf := _surface_at(x, z)
			# 对照 3.1 m 宽的 SS1 车身：雨滴水花 3-8 cm、涟漪直径 7-16 cm，不再是几十厘米大的水柱。
			var size := rng.randf_range(0.035, 0.080) * (0.78 + 0.42 * liquid)
			var life := rng.randf_range(0.15, 0.25)
			var ring_size := rng.randf_range(0.07, 0.16)
			var ring_life := rng.randf_range(0.40, 0.66)
			_emit_ground_impact(x, z, surf, size, life, ring_size, ring_life)
	else:
		_spawn_accum = 0.0

	# 车顶溅水 + 檐口滴水
	for vi in _vehicles.size():
		var v: Dictionary = _vehicles[vi]
		var node_ref: Variant = v.get("node", null)
		if node_ref == null or not is_instance_valid(node_ref):
			continue
		var node := node_ref as Node3D
		if node == null:
			continue
		var gx := _world_xform(node)
		if _cam != null and is_instance_valid(_cam) and gx.origin.distance_to(_cam.global_position) > 85.0:
			continue
		var aabb: AABB = v["aabb"]
		var cx := aabb.position.x + aabb.size.x * 0.5
		var cz := aabb.position.z + aabb.size.z * 0.5
		var roof_y := aabb.position.y + aabb.size.y
		if liquid > 0.01:
			v["roof_accum"] = float(v["roof_accum"]) + liquid * FLUX * aabb.size.x * aabb.size.z * 0.84 * 0.90 * dt
			var b2 := 0
			while float(v["roof_accum"]) >= 1.0 and b2 < 80:
				v["roof_accum"] = float(v["roof_accum"]) - 1.0
				b2 += 1
				var lx := cx + rng.randf_range(-aabb.size.x * 0.42, aabb.size.x * 0.42)
				var lz := cz + rng.randf_range(-aabb.size.z * 0.45, aabb.size.z * 0.45)
				var hit := _sample_vehicle_roof(v, lx, lz)
				if hit.is_empty():
					continue
				var lp: Vector3 = hit["position"]
				var ln: Vector3 = hit["normal"]
				var wn := _normal_world(gx, ln)
				if wn.y < 0.12:
					continue
				var size := rng.randf_range(0.030, 0.068)
				var life := rng.randf_range(0.21, 0.32)
				var ring_size := rng.randf_range(0.06, 0.13)
				var ring_life := rng.randf_range(0.28, 0.44)
				var edge_r := maxf(size * 0.775, ring_size * 0.5) + 0.035
				if not _roof_edge_safe(v, lx, lz, edge_r, lp, ln):
					continue
				var wp := gx * lp
				_spawn_splash(wp, wn, train_vel * 0.95, size, life, KIND_ROOF)
				_spawn_ring(wp, wn, ring_size, ring_life, train_vel)
		# 檐口滴水（依赖车顶湿润度：雨停后还会持续约十几秒）
		var wet := _roof_wetness * gate
		if wet > 0.03 and (_cam == null or gx.origin.distance_to(_cam.global_position) < PropMeshFactory.RUNOFF_RANGE.y + aabb.size.length()):
			v["drip_accum"] = float(v["drip_accum"]) + (7.0 + 26.0 * wet) * wet * dt
			var b3 := 0
			while float(v["drip_accum"]) >= 1.0 and b3 < 8:
				v["drip_accum"] = float(v["drip_accum"]) - 1.0
				b3 += 1
				var eaves: Array = v["eaves"]
				var ep: Vector3 = eaves[rng.randi() % eaves.size()]
				var wpos := gx * ep
				var dvel := train_vel * 0.72 + Vector3(rng.randf_range(-0.25, 0.25), -0.15, rng.randf_range(-0.25, 0.25))
				_spawn_drip(wpos, dvel, rng.randf_range(0.58, 0.82))

	_step_splashes(dt)
	_step_rings(dt)
	_step_drips(dt, _wind_vec * _wind)
	_render_pools()

func _update_view_vectors() -> void:
	if _cam != null and is_instance_valid(_cam):
		var cb := _cam.global_transform.basis
		_cam_right = cb.x.normalized()
		_cam_up = cb.y.normalized()
		var fwd := -cb.z
		fwd.y = 0.0
		if fwd.length_squared() < 0.0001:
			fwd = Vector3(0.0, 0.0, -1.0)
		_focus = _cam.global_position + fwd.normalized() * FOCUS_DIST
	else:
		_cam_right = Vector3.RIGHT
		_cam_up = Vector3.UP
		_focus = Vector3(0.0, 0.0, -FOCUS_DIST)

func _step_splashes(dt: float) -> void:
	var i := _s_n - 1
	while i >= 0:
		_s_age[i] += dt
		_s_pos[i] = _s_pos[i] + _s_vel[i] * dt
		if _s_age[i] >= _s_life[i]:
			var last := _s_n - 1
			if i != last:
				_s_pos[i] = _s_pos[last]
				_s_nrm[i] = _s_nrm[last]
				_s_vel[i] = _s_vel[last]
				_s_age[i] = _s_age[last]
				_s_life[i] = _s_life[last]
				_s_size[i] = _s_size[last]
				_s_seed[i] = _s_seed[last]
			_s_n -= 1
		i -= 1

func _step_rings(dt: float) -> void:
	var i := _r_n - 1
	while i >= 0:
		_r_age[i] += dt
		_r_pos[i] += _r_velocity[i] * dt
		if _r_age[i] >= _r_life[i]:
			var last := _r_n - 1
			if i != last:
				_r_velocity[i] = _r_velocity[last]
				_r_pos[i] = _r_pos[last]
				_r_nrm[i] = _r_nrm[last]
				_r_age[i] = _r_age[last]
				_r_life[i] = _r_life[last]
				_r_size[i] = _r_size[last]
				_r_seed[i] = _r_seed[last]
			_r_n -= 1
		i -= 1

func _step_drips(dt: float, airflow: Vector2) -> void:
	var i := _d_n - 1
	while i >= 0:
		_d_age[i] += dt
		var outside := _drip_visibility(_d_pos[i]) <= 0.0
		if _d_age[i] < 0.0 and not outside:
			i -= 1
			continue
		var v := _d_vel[i]
		v.y -= GRAVITY * dt
		v += Vector3(airflow.x, 0.0, airflow.y) * 3.0 * dt
		_d_vel[i] = v
		var p := _d_pos[i] + v * dt
		_d_pos[i] = p
		var surf := _surface_at(p.x, p.z)
		var gy: float = surf["y"]
		var gn: Vector3 = surf["normal"]
		var hit := p.y <= gy + 0.03
		var expired := _d_age[i] >= _d_life[i]
		if outside or hit or expired:
			if not outside and (hit or p.y <= gy + 0.5):
				_emit_ground_impact(p.x, p.z, surf, rng.randf_range(0.050, 0.095), rng.randf_range(0.16, 0.26), rng.randf_range(0.11, 0.21), rng.randf_range(0.28, 0.42))
			var last := _d_n - 1
			if i != last:
				_d_pos[i] = _d_pos[last]
				_d_vel[i] = _d_vel[last]
				_d_age[i] = _d_age[last]
				_d_life[i] = _d_life[last]
				_d_size[i] = _d_size[last]
				_d_seed[i] = _d_seed[last]
			_d_n -= 1
		i -= 1

func _splash_up(normal: Vector3, cam_up: Vector3, nz: Vector3) -> Vector3:
	var up_dir := normal - nz * normal.dot(nz)
	if up_dir.length_squared() < 0.0025:
		up_dir = cam_up - nz * cam_up.dot(nz)
	if up_dir.length_squared() < 0.0001:
		up_dir = Vector3.UP
	return up_dir.normalized()

func _ring_basis(normal: Vector3, s: float) -> Basis:
	var n := normal.normalized() if normal.length_squared() > 1e-8 else Vector3.UP
	var ref := Vector3.RIGHT
	if absf(n.x) > 0.9:
		ref = Vector3.FORWARD
	var tx := (ref - n * ref.dot(n)).normalized()
	var tz := tx.cross(n).normalized()
	return Basis(tx * s, n, tz * s)

func _render_pools() -> void:
	if _splash_mm == null:
		return
	var right := _cam_right
	var up := _cam_up
	var nz := right.cross(up).normalized()
	_splash_mm.visible_instance_count = _s_n
	for i in _s_n:
		var age_k := clampf(_s_age[i] / maxf(_s_life[i], 0.001), 0.0, 1.0)
		var pulse := smoothstep(0.0, 0.42, age_k) * (1.0 - smoothstep(0.42, 1.0, age_k))
		var size := _s_size[i] * (0.22 + 0.78 * pulse)
		var nrm := _s_nrm[i]
		# 水花仍然朝向相机，但“向上”方向取受雨面法线在相机平面内的投影。
		var up_dir := _splash_up(nrm, up, nz)
		var right_dir := up_dir.cross(nz).normalized()
		var b := Basis(right_dir * size * 1.55, up_dir * size, nz)
		# 水花底边贴合受雨面：沿受雨面法线抬 2 mm 防穿插，而不是把整张面片浮在法线上。
		var anchor := _s_pos[i] + up_dir * (size * 0.5) + nrm * 0.002
		_splash_mm.set_instance_transform(i, Transform3D(b, anchor))
		_splash_mm.set_instance_custom_data(i, Color(age_k, _s_seed[i], 0.0, 0.0))

	_ring_mm.visible_instance_count = _r_n
	for i in _r_n:
		var age_k := clampf(_r_age[i] / maxf(_r_life[i], 0.001), 0.0, 1.0)
		var s := _r_size[i]
		var rn := _r_nrm[i]
		var b := _ring_basis(rn, s)
		_ring_mm.set_instance_transform(i, Transform3D(b, _r_pos[i] + rn * 0.003))
		_ring_mm.set_instance_custom_data(i, Color(age_k, _r_seed[i], rn.x, rn.z))

	_drip_mm.visible_instance_count = _d_n
	
	for i in _d_n:
		var sz := _d_size[i]
		var speed := _d_vel[i].length()
		var growth := smoothstep(-0.27, 0.0, _d_age[i])
		# 檐口滴水：真实大水滴约 4-6 mm 宽，下落拉长到 2-3 cm 细线。
		var w := 0.0055 * sz * lerpf(0.35, 1.0, growth)
		# 檐口滴水随车速被拉成更长的斜向水丝（静止时仍是 2-3 cm 小水滴）。
		var speed_k := clampf(speed / 25.0, 0.0, 1.0)
		var h := w * lerpf(1.30, 3.20, speed_k) + speed * 0.0062
		var axis := -_d_vel[i].slide(nz)
		var along := axis.normalized() if axis.length_squared() > 0.0001 else up
		var b := Basis(along.cross(nz) * w, along * h, nz)
		_drip_mm.set_instance_transform(i, Transform3D(b, _d_pos[i]))
		_drip_mm.set_instance_custom_data(i, Color(_drip_visibility(_d_pos[i]), _d_seed[i], 0.0, 0.0))
