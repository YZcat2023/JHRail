class_name RainImpacts
extends Node3D
## 雨滴撞击表现（CPU 粒子池 + MultiMesh + 近景水面波场）：
## - 地面/道砟/轨枕/轨顶的落地水花（冠状飞溅 + 次级反弹水滴）与扩散涟漪；
## - 可动车辆/拖车车顶的溅水与车顶檐口滴水（雨停后仍会滴一段时间）；
## - 滴水落地再触发小水花与涟漪（“嘀嗒”）。
## 全部参数由 WeatherModel 的有效雨强、雪量、风驱动；纯逻辑与渲染分离，可无头测试。

const MAX_SPLASH := 2048
const MAX_RING := 3072
const MAX_DRIP := 200
const MAX_SPRAY := 96
# 近景雨滴：人眼/相机在 4 m 外拍不到雨滴，所以发射盒只需覆盖相机周围这一小圈，
# 粒子数相应收窄，避免把 46 m 盒里的绝大多数粒子浪费在不可见处。
const RAIN_VISIBLE_DIST := 4.0
const RAIN_COUNT := 2600
const RAIN_LIFETIME := 1.45
const RAIN_EMITTER_WIDTH := 8.4
const SNOW_EMITTER_WIDTH := 46.0
# 把原来分散到 27×27 m、只取 1/4 的预算集中到可分辨的近景；
# 最后一段下落、水花与涟漪共享落点和碰撞时刻。
const FLUX := 5.5
const CONTACT_RADIUS := 7.6
const GROUND_SPAWN_RATE := FLUX * PI * CONTACT_RADIUS * CONTACT_RADIUS
const LIGHT_RANGE := 34.
const LIGHT_RATE := 940.
const MAX_LIGHTS := 5

static func liquid_amount(rain: float, _snow: float) -> float:
	# 面板各天气项可叠加：雨与雪同时开启时各自生效，雪不再把雨量乘成 0。
	return clampf(rain, 0.0, 1.0)

const GRAVITY := 9.81
const GCELL := 2.0
const GN := 500                   # 覆盖 -500..500 的 2m 高度栅格
const GN_HALF := 250
const GROUND_GRID_RADIUS := 7.2   # 覆盖道砟顶面/边坡/外侧平台（外沿最大约 6.4m）+ 余量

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
var eave_hits := 0

var air_draw: ShaderMaterial
var _fall_mm: MultiMesh
var _fall_mat: ShaderMaterial
var _splash_mm: MultiMesh
var _splash_mat: ShaderMaterial
var _crown_mm: MultiMesh
var _crown_mat: ShaderMaterial
const CROWN_SIDES := 22
const CROWN_BEADS := 7
const CROWN_NEAR := 1.85
const CROWN_FAR := 2.65
var _spray_mat: ShaderMaterial
# 有符号波形在受雨面上合成，不再绘制逐圈透明面片。
const WAVE_CELLS := 40
const WAVE_STEP := .4
const WAVE_SLOTS := 6
var _waves := Image.create(WAVE_CELLS*WAVE_SLOTS*2,WAVE_CELLS,false,Image.FORMAT_RGBAF)
var _wave_tex: ImageTexture
var _wave_counts := PackedByteArray()
var _wave_active := false
var _hidden := false
var _drip_mm: MultiMesh
var _spray_mm: MultiMesh
var _spray_n := 0

# --- 水花池（地面 + 车顶）---
var _s_pos := PackedVector3Array()
var _s_vel := PackedVector3Array()
var _s_fall := PackedVector3Array()
var _s_lit := PackedByteArray()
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
var _r_launch := PackedFloat32Array()
var _r_nrm := PackedVector3Array()
var _r_n: int = 0

# --- 滴水池 ---
var _d_pos := PackedVector3Array()
var _d_vel := PackedVector3Array()
var _d_age := PackedFloat32Array()
var _d_life := PackedFloat32Array()
var _d_size := PackedFloat32Array()
var _d_seed := PackedFloat32Array()
var _d_source: Array[Dictionary] = []
var _d_anchor := PackedVector3Array()
var _d_car_vel := PackedVector3Array()
var _d_hang := PackedFloat32Array()
var _receivers: Array[Dictionary] = []
var _nearby_vehicles := {}
var _d_eave := PackedByteArray()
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
var _light_accum := 0.0
var _light_cursor := 0
var _light_candidates: Array[Light3D] = []
var _airflow := Vector3.ZERO
var _train_velocity := Vector3.ZERO
var _last_eye := Vector3.INF
var _eye_velocity := Vector2.ZERO
var _contact_top := 0.
var _cover_boxes: Array[Dictionary] = []
var _cam: Camera3D
var _cam_right := Vector3.RIGHT
var _cam_up := Vector3.UP
var ballast_shell: ArrayMesh
var _ballast_tri: TriangleMesh

func setup(p_model: WeatherModel, p_track: TrackPath = null, p_train: Node3D = null, p_field: TerrainField = null) -> void:
	model = p_model
	track = p_track
	train_node = p_train
	field = p_field
	rng.seed = 20261215
	_resize_pools()
	_build_visuals()
	_build_ground_grid()

func attach_world(p_track: TrackPath, p_train: Node3D, p_field: TerrainField = null) -> void:
	track = p_track
	train_node = p_train
	field = p_field
	_vehicles_built = false
	_vehicles.clear()
	_build_ground_grid()

func set_terrain(p_field: TerrainField) -> void:
	field = p_field

## 轨道走廊以外的受雨面：跟随自然起伏地表；未挂高度场时退回平地。
func _terrain_surface(x: float, z: float) -> Dictionary:
	if field != null:
		return PuddleLayer.rain_surface(field,x,z,model.standing_water if model != null else 0.)
	return {"y": 0.0, "normal": Vector3.UP, "kind": "terrain"}

func refresh_vehicles() -> void:
	_vehicles_built = false
	_vehicles.clear()

func roof_wetness() -> float:
	return _roof_wetness

func active_splashes() -> int:
	var count := 0
	for i in _s_n:
		count += int(_s_age[i]>=0.)
	return count

func active_rings() -> int:
	var count := 0
	for i in _r_n:
		count += int(_r_age[i]>=0.)
	return count

func active_drips() -> int:
	return _d_n

func prime_precipitation(amount: float = 1.0) -> void:
	# 截图/快进用：直接进入“已下了一段时间雨”的湿润状态
	_roof_wetness = clampf(amount, 0.0, 1.0)

func _resize_pools() -> void:
	_s_pos.resize(MAX_SPLASH); _s_vel.resize(MAX_SPLASH); _s_age.resize(MAX_SPLASH)
	_s_fall.resize(MAX_SPLASH); _s_lit.resize(MAX_SPLASH)
	_s_life.resize(MAX_SPLASH); _s_size.resize(MAX_SPLASH); _s_seed.resize(MAX_SPLASH); _s_nrm.resize(MAX_SPLASH)
	_r_velocity.resize(MAX_RING)
	_r_pos.resize(MAX_RING); _r_age.resize(MAX_RING); _r_life.resize(MAX_RING)
	_r_size.resize(MAX_RING); _r_launch.resize(MAX_RING); _r_nrm.resize(MAX_RING)
	_d_pos.resize(MAX_DRIP); _d_vel.resize(MAX_DRIP); _d_age.resize(MAX_DRIP)
	_d_life.resize(MAX_DRIP); _d_size.resize(MAX_DRIP); _d_seed.resize(MAX_DRIP)
	_d_source.resize(MAX_DRIP)
	_d_anchor.resize(MAX_DRIP); _d_car_vel.resize(MAX_DRIP); _d_hang.resize(MAX_DRIP)
	_d_eave.resize(MAX_DRIP)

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
	# 水花与水滴必须在透明湿膜之后合成，否则高水位会把水冠遮掉。
	mat.render_priority = 3 if not plane else 2
	node.material_override = mat
	add_child(node)
	return mm

func set_view_hidden(hidden: bool) -> void:
	_hidden = hidden
	for nm in ["ContactRain", "SplashMultiMesh", "CrownMultiMesh", "DripMultiMesh", "SprayMultiMesh"]:
		var node := get_node_or_null(nm) as MultiMeshInstance3D
		if node != null:
			node.visible = not hidden

# 一份共用的开口薄壳（3 圈）和离散八面体小滴，144 三角形/次撞击。
# UV.x 是角度/小滴序号，UV.y 区分薄壳与小滴。顶点动画只依赖本次撞击。
static func _crown_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var uv := PackedVector2Array()
	var indices := PackedInt32Array()
	for row in 3:
		for j in CROWN_SIDES:
			var a := TAU*j/CROWN_SIDES
			vertices.append(Vector3(cos(a),row*.5,sin(a)))
			uv.append(Vector2(a,0.))
			if row > 0:
				var k := row*CROWN_SIDES+j
				var n := row*CROWN_SIDES+(j+1)%CROWN_SIDES
				indices.append_array(PackedInt32Array([k,n,k-CROWN_SIDES,n,n-CROWN_SIDES,k-CROWN_SIDES]))
	for i in CROWN_BEADS:
		var base := vertices.size()
		for dir in [Vector3.UP,Vector3.DOWN,Vector3.RIGHT,Vector3.BACK,Vector3.LEFT,Vector3.FORWARD]:
			vertices.append(dir)
			uv.append(Vector2(i,1.))
		for j in 4:
			var a := base+2+j
			var b := base+2+(j+1)%4
			indices.append_array(PackedInt32Array([base,a,b,base+1,b,a]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return result

func _build_visuals() -> void:
	_fall_mm = _make_multimesh(MAX_SPLASH,"res://src/weather/precipitation.gdshader","ContactRain",false)
	_fall_mat = get_node("ContactRain").material_override
	_fall_mat.set_shader_parameter("contact_drop",true)
	_fall_mat.set_shader_parameter("visible_dist",RAIN_VISIBLE_DIST)
	_splash_mm = _make_multimesh(MAX_SPLASH, "res://src/weather/rain_splash.gdshader", "SplashMultiMesh", false)
	_crown_mm = _make_multimesh(MAX_SPLASH,"res://src/weather/rain_crown.gdshader","CrownMultiMesh",false)
	_crown_mm.mesh = _crown_mesh()
	_crown_mat = get_node("CrownMultiMesh").material_override
	_wave_counts.resize(WAVE_CELLS*WAVE_CELLS)
	_wave_tex = ImageTexture.create_from_image(_waves)
	_drip_mm = _make_multimesh(MAX_DRIP, "res://src/weather/rain_drip.gdshader", "DripMultiMesh", false)
	_spray_mm = _make_multimesh(MAX_SPRAY, "res://src/weather/train_spray.gdshader", "SprayMultiMesh", false)
	_spray_mat = get_node("SprayMultiMesh").material_override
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
	_grid_ready = false
	ballast_shell = null
	_ballast_tri = null
	if track == null:
		return
	if field != null and not field.baked_weather.is_empty():
		var grid: Dictionary = field.baked_weather.rain
		for key in grid: set(key,grid[key])
		_ballast_tri = ballast_shell.generate_triangle_mesh()
		return
	ballast_shell = TrackBuilder.Ballast.build_puddle_shell(track,TrackBuilder.BALLAST_TOP,TrackBuilder.BALLAST_BASE)
	_ballast_tri = ballast_shell.generate_triangle_mesh()
	_ground_station.resize(GN * GN)
	_ground_station.fill(-1)
	_ground_dist.resize(GN * GN)
	_ground_dist.fill(1e9)
	_frame_pos.clear(); _frame_x.clear(); _frame_y.clear(); _frame_f.clear()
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
## 轨枕按默认间距与枕面保守内区判定；道砟平台用真实三角面。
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
	var kind := "terrain"
	var py := 0.0
	if absf(a - RAIL_HALF_GAUGE) <= RAIL_TOP_HALF:
		kind = "rail"
		py = 0.0
	else:
		var sleeper_center: float = (floorf(s_est / SLEEPER_SPACING) + 0.5) * SLEEPER_SPACING
		var on_sleeper := absf(lat_h) <= SLEEPER_HALF and absf(s_est - sleeper_center) <= SLEEPER_HALF_LEN
		if on_sleeper:
			kind = "sleeper"
			py = TrackBuilder.sleeper_height(lat_h)
		else:
			# 复用道砟水洼壳的原始三角面。不要再按独立噪声和估算坡度重建第二套高度。
			var hit := _ballast_tri.intersect_ray(Vector3(x,c.y+1.,z),Vector3.DOWN)
			if hit.is_empty():
				return _terrain_surface(x,z)
			kind = TrackBuilder.Ballast.contact_region(hit.face_index)
			return {"y":hit.position.y,"normal":hit.normal,"kind":kind,"lat":lat_h,"s":s_est}
	var y := c.y + (lat_h-py*ay.dot(u))*ax.y/maxf(.01,ax.dot(u)) + py * ay.y
	var n := ay
	if kind == "sleeper":
		var slope := (TrackBuilder.sleeper_height(lat_h + 0.001) - TrackBuilder.sleeper_height(lat_h - 0.001)) / 0.002
		n = (ay - ax * slope).normalized()
	return {"y": y, "normal": n, "kind": kind, "lat": lat_h, "s": s_est}

func ground_y(x: float, z: float) -> float:
	return float(_surface_at(x, z)["y"])

func ground_normal(x: float, z: float) -> Vector3:
	return _surface_at(x, z)["normal"]

## 整圈支撑只用于判断能否扩散大波纹，窄面仍有局部水花。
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
				var a := (inv * _world_xform(mi)) * mi.mesh.get_aabb()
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
		for ch in cur.get_children():
			stack.append(ch)
	var out: Array = []
	for item in all_nodes:
		var mi: MeshInstance3D = item[0]
		var tri := mi.mesh.generate_triangle_mesh()
		if tri == null:
			continue
		var xf: Transform3D = item[1]
		if not is_zero_approx(xf.basis.determinant()):
			out.append({"mesh": tri, "xform": xf, "inv": xf.affine_inverse(),"bounds":xf*mi.mesh.get_aabb()})
	return out

func _sample_vehicle_roof(v: Dictionary, lx: float, lz: float) -> Dictionary:
	var aabb: AABB = v["aabb"]
	var roof_y := aabb.position.y + aabb.size.y
	var surfaces: Array = v.get("roof_surfaces", [])
	if surfaces.is_empty():
		return {"position": Vector3(lx, roof_y, lz), "normal": Vector3.UP}
	var from_p := Vector3(lx, roof_y + 0.6, lz)
	return _vehicle_hit(surfaces,from_p,Vector3.DOWN)

func _vehicle_hit(surfaces: Array, from_p: Vector3, direction: Vector3) -> Dictionary:
	var nearest := INF
	var best_pos := Vector3.ZERO
	var best_n := Vector3.UP
	var found := false
	for s in surfaces:
		if s.has("bounds") and s.bounds.intersects_ray(from_p,direction) == null:
			continue
		var mesh: TriangleMesh = s["mesh"]
		var inv: Transform3D = s["inv"]
		var hit := mesh.intersect_ray(inv * from_p, inv.basis * direction)
		if hit.is_empty():
			continue
		var xf: Transform3D = s["xform"]
		var hp: Vector3 = xf * (hit["position"] as Vector3)
		var distance := hp.distance_squared_to(from_p)
		if distance >= nearest:
			continue
		var ln: Vector3 = inv.basis.transposed() * (hit["normal"] as Vector3)
		if ln.length_squared() < 1e-8:
			continue
		nearest = distance
		best_pos = hp
		best_n = ln.normalized()
		found = true
	if not found or best_n.dot(direction) >= 0.:
		return {}
	return {"position": best_pos, "normal": best_n}

func _normal_world(xform: Transform3D, n: Vector3) -> Vector3:
	var wn := xform.basis.inverse().transposed() * n
	if wn.length_squared() < 1e-8:
		return Vector3.UP
	return wn.normalized()

func _add_vehicle_record(node: Node3D, local: AABB, roof_src: Node3D = null, cut := {}, independent := false) -> void:
	if node == null or not is_instance_valid(node):
		return
	var ngt := _world_xform(node)
	if ngt.basis.determinant() == 0.0:
		return
	
	if local.size.x < 0.2 or local.size.z < 0.2 or local.size.y < 0.2:
		return
	var src: Node3D = roof_src if roof_src != null else node
	var rec := {"node": node, "aabb": local, "anchors": {}, "cut": cut, "spray": 0.0,
		"velocity": Vector3.ZERO, "roof_surfaces": _collect_roof_surfaces(src, node),
		"roof_accum": rng.randf(), "drip_accum": rng.randf()}
	if independent:
		rec["last_pos"] = ngt.origin
		_nearby_vehicles[node.get_instance_id()] = rec
	else:
		_vehicles.append(rec)

## 其他列车、道路车、停放车同一入口。不遍历全场景，只给近处车辆懒建受雨面。
func _nearby_motion(dt: float, rain: float) -> void:
	if _cam == null or not is_inside_tree() or (rain < .01 and _nearby_vehicles.is_empty()):
		return
	for id in _nearby_vehicles.keys():
		var item: Variant = _nearby_vehicles[id].node
		if not is_instance_valid(item) or item == train_node or not item.is_visible_in_tree() or item.global_position.distance_to(_cam.global_position)>40.:
			_nearby_vehicles.erase(id)
	for node in get_tree().get_nodes_in_group("rain_vehicles"):
		if node == train_node or not node.is_visible_in_tree() or node.global_position.distance_to(_cam.global_position)>36.:
			continue
		var id := node.get_instance_id()
		if rain < .01 and not _nearby_vehicles.has(id):
			continue
		if not _nearby_vehicles.has(id):
			var src: Node3D = node.model_root if node is TrainNode else node
			if src == null:
				continue
			_add_vehicle_record(node,_subtree_local_aabb(src,node),src,{},true)
		if not _nearby_vehicles.has(id):
			continue
		var rec: Dictionary = _nearby_vehicles[id]
		var speed: float = (node.global_position-rec.last_pos).dot(-node.global_basis.z.normalized())/dt
		rec.last_pos = node.global_position
		if node is TrainNode and node.sim != null:
			speed = node.sim.v*node.sim.travel_sign
			node.update_window_rain(rain,speed,_runoff_time,false,0.,0.,0.,9.)
		rec.cut.velocity = speed if absf(speed)<75. else 0.
		if rain < .01 and rec.spray < .004:
			_nearby_vehicles.erase(id)

# 在真实外壳两侧横射，沿上肩与下缘建立少量固定汇水点；不从车内的包围盒角点发射。
# 懒采样且按车厢/槽缓存，远处车厢不做这一步。
func _side_anchor(v: Dictionary, slot: int) -> Vector3:
	var anchors: Dictionary = v.anchors
	if anchors.has(slot):
		return anchors[slot]
	var box: AABB = v.aabb
	var side := 1.0 if slot % 2 == 0 else -1.0
	var z := box.position.z + box.size.z * (.045 + .91 * (floori(slot / 4.0) + .5) / 22.)
	var high := slot % 4 < 2
	var best := Vector3.INF
	var ray := Vector3.LEFT * side
	var outer := box.get_center().x * side + box.size.x * .5
	# 机车弧顶找肩线，货车优先取外伸的顶沿；下部从底向上找首个足够宽的截面。
	for ratio in ([.978,.925,.86,.78] if high else [.012,.06,.18,.29,.36]):
		var from := Vector3((outer+.15)*side, box.position.y + box.size.y * float(ratio), z)
		for surface in v.roof_surfaces:
			var inv: Transform3D = surface.inv
			var hit: Dictionary = surface.mesh.intersect_ray(inv * from, inv.basis * ray)
			if hit.is_empty():
				continue
			var p: Vector3 = surface.xform * hit.position
			if p.x*side < outer - .16:
				continue
			if best == Vector3.INF or p.x*side > best.x*side:
				best = p
		if best != Vector3.INF and (not high or best.x*side >= outer-.02):
			break
	if best != Vector3.INF:
		best.x += side*.004
	anchors[slot] = best
	return best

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
			var state := {"velocity": 0.0}
			if train_node is TrainNode:
				for entry in train_node.detached_cuts:
					if entry.visual == cut:
						state = entry
						break
			for n in cut.get_children():
				if n is Node3D and is_instance_valid(n):
					var dnode := n as Node3D
					var dwa := _subtree_local_aabb(dnode, dnode)
					if dwa.size != Vector3.ZERO:
						_add_vehicle_record(dnode, dwa, dnode, state)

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
		ring_size: float, ring_life: float, fall := Vector3.ZERO, delay := 0., lit := false) -> void:
	var p := Vector3(x, float(surf["y"]), z)
	var gn: Vector3 = surf["normal"]
	if surf.kind not in ["terrain","receiver"] and not _ground_edge_safe(x,z,ring_size*.5):
		size = minf(size,.048)
		ring_size = minf(ring_size,.057)
	_strike(p,gn,Vector3.ZERO,size,life,ring_size,ring_life,fall,delay,lit)

# 普通、受灯光照明、檐滴和车顶撞击都在此成对分配。即使池满，也不能只留下大圈。
func _strike(pos: Vector3, normal: Vector3, vel: Vector3, size: float, life: float,
		diameter: float, duration: float, fall := Vector3.ZERO, delay := 0., lit := false) -> void:
	if _s_n >= MAX_SPLASH or _r_n >= MAX_RING:
		return
	_spawn_splash(pos,normal,vel,size,life,fall,delay,lit)
	_spawn_ring(pos,normal,diameter,duration,vel,delay,size)

# ---------------------------------------------------------------- 生成器
func _spawn_splash(pos: Vector3, normal: Vector3, vel: Vector3, size: float, life: float,
		fall := Vector3.ZERO, delay := 0., lit := false) -> void:
	if _s_n >= MAX_SPLASH:
		return
	var i := _s_n
	_s_n += 1
	_s_pos[i] = pos
	_s_nrm[i] = normal.normalized() if normal.length_squared() > 1e-8 else Vector3.UP
	_s_vel[i] = vel
	_s_age[i] = -delay
	_s_fall[i] = fall
	_s_lit[i] = int(lit)
	_s_life[i] = maxf(life, 0.02)
	_s_size[i] = size
	_s_seed[i] = rng.randf()
	spawned_splashes += 1

func _spawn_ring(pos: Vector3, normal: Vector3, size: float, life: float, velocity := Vector3.ZERO,
		delay := 0., crown := 0.) -> void:
	if _r_n >= MAX_RING:
		return
	var i := _r_n
	_r_n += 1
	_r_pos[i] = pos
	_r_nrm[i] = normal.normalized() if normal.length_squared() > 1e-8 else Vector3.UP
	_r_velocity[i] = velocity
	_r_age[i] = -delay
	_r_life[i] = maxf(life, 0.02)
	_r_size[i] = size
	_r_launch[i] = clampf(crown/size,.0,.5)
	spawned_rings += 1

func _drip_visibility(pos: Vector3) -> float:
	if _cam == null:
		return 1.0
	var limits := PropMeshFactory.RUNOFF_RANGE
	return 1.0 - smoothstep(limits.x, limits.y, pos.distance_to(_cam.global_position))

func _building_drips(dt: float, wet: float) -> void:
	if _cam == null or wet < 0.025:
		return
	_drip_edges(building_eaves,dt,wet)
	if is_inside_tree():
		for host in get_tree().get_nodes_in_group("rain_eaves"):
			if not host.has_meta("drain_spans"):
				var edges: PackedVector3Array = host.mesh.get_meta("rain_eaves")
				var spans := []
				for j in range(0,edges.size()-1,2):
					spans.append({"a":edges[j],"b":edges[j+1],"acc":0.})
				host.set_meta("drain_spans",spans)
			_drip_edges(host.get_meta("drain_spans"),dt,wet,host)

# 流式场景中的承雨面用真实网格截住水滴，不依赖站名、世界高度或朝向。
func _collect_receivers() -> void:
	_receivers.clear()
	if _cam == null or not is_inside_tree():
		return
	for item in get_tree().get_nodes_in_group("rain_receivers"):
		if not item is GeometryInstance3D or not item.is_visible_in_tree():
			continue
		var xf: Transform3D = item.global_transform
		var box: AABB = xf * item.get_aabb()
		if box.get_center().distance_to(_cam.global_position) > PropMeshFactory.RUNOFF_RANGE.y + box.size.length()*.5:
			continue
		if item is MeshInstance3D and item.mesh != null:
			_add_receiver(item.mesh,xf,box)
		elif item is MultiMeshInstance3D and item.multimesh != null:
			var mm: MultiMesh = item.multimesh
			if mm.mesh == null:
				continue
			var bounds := mm.mesh.get_aabb()
			for i in (mm.instance_count if mm.visible_instance_count < 0 else mm.visible_instance_count):
				var world := xf * mm.get_instance_transform(i)
				var extent := world * bounds
				if extent.grow(PropMeshFactory.RUNOFF_RANGE.y).has_point(_cam.global_position):
					_add_receiver(mm.mesh,world,extent)

func _add_receiver(mesh: Mesh, xf: Transform3D, box: AABB) -> void:
	if is_zero_approx(xf.basis.determinant()):
		return
	var tri := mesh.generate_triangle_mesh()
	if tri != null:
		_receivers.append({"box":box,"xf":xf,"inv":xf.affine_inverse(),"tri":tri})

func _intercept(from: Vector3, to: Vector3, surf: Dictionary) -> Dictionary:
	for rec in _receivers:
		var box: AABB = rec.box
		if to.y > box.end.y or from.y < box.position.y or box.end.y < surf.y:
			continue
		if maxf(from.x,to.x)<box.position.x or minf(from.x,to.x)>box.end.x or maxf(from.z,to.z)<box.position.z or minf(from.z,to.z)>box.end.z:
			continue
		var hit: Dictionary = rec.tri.intersect_segment(rec.inv*from,rec.inv*to)
		if hit.is_empty():
			continue
		var pos: Vector3 = rec.xf*hit.position
		var n := _normal_world(rec.xf,hit.normal)
		if n.y>0. and pos.y > surf.y:
			surf = {"y":pos.y,"normal":n,"kind":"receiver","position":pos}
	return surf

func _drip_edges(edges: Array, dt: float, wet: float, host: Node3D = null) -> void:
	for edge in edges:
		var ref: Variant = edge.get("owner",host)
		if not is_instance_valid(ref):
			continue
		var owner: Node3D = ref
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
		var lanes := maxi(1, roundi(length_m * 3.4))
		# 固定汇水点，不规则间距；重雨时一颗大滴后常跟一颗小滴。
		var count := minf(6.0, float(edge["acc"]) + dt * minf(length_m,12.) * wet * (1.6 + wet * 4.8) * fade)
		edge["acc"] = fmod(count, 1.0)
		for i in int(count):
			var lane := rng.randi_range(0, lanes - 1)
			if rng.randf() < .45:
				lane -= lane % 4
			var t := (lane + 0.5 + 0.33 * sin(lane * 73.13 + a.x + a.z)) / lanes
			var pos := a.lerp(b, t)
			var hang := rng.randf_range(0.17, 0.53)
			_spawn_drip(pos, Vector3.DOWN * 0.09, rng.randf_range(0.87, 1.34), hang)
			if rng.randf() < wet * 0.52:
				_spawn_drip(pos, Vector3.DOWN * 0.14, 0.68, hang + 0.09)

func _spawn_drip(pos: Vector3, vel: Vector3, size: float, hang := 0.0, car := {}, anchor := Vector3.ZERO) -> void:
	if _drip_visibility(pos) <= 0.0:
		return
	var i: int
	if _d_n < MAX_DRIP:
		i = _d_n
		_d_n += 1
	else:
		return
	_d_source[i] = car
	_d_eave[i] = int(car.is_empty())
	_d_anchor[i] = anchor
	_d_car_vel[i] = Vector3.ZERO
	_d_hang[i] = hang
	_d_pos[i] = pos
	_d_vel[i] = vel
	_d_age[i] = -hang
	_d_life[i] = 2.0
	_d_size[i] = size
	_d_seed[i] = rng.randf()
	spawned_drips += 1

# 可见体积内的雨沿风下落；近地段由同一份落点数据反推，不向 GPU 回读粒子。
func _fall_speed() -> Vector3:
	return _airflow + Vector3(rng.randf_range(-.95,.95),-rng.randf_range(10.,15.),rng.randf_range(-.95,.95))

func _contact_surface(x: float, z: float) -> Dictionary:
	var surf := _surface_at(x,z)
	if not _receivers.is_empty():
		var bottom := Vector3(x,surf.y,z)
		surf = _intercept(bottom+Vector3.UP*24.,bottom,surf)
	return surf

func _covered(p: Vector3) -> bool:
	for cover in _cover_boxes:
		var local: Vector3 = cover.inv*p
		var box: AABB = cover.box
		if local.y < box.end.y and local.x > box.position.x and local.x < box.end.x \
				and local.z > box.position.z and local.z < box.end.z:
			return true
	return field != null and field.is_in_tunnel_sector(p.x,p.z,0.,TerrainField.TUNNEL_FOOT_HALF)

func _rain_strike(p: Vector3, surf: Dictionary, rain: float, velocity: Vector3, delay: float, lit: bool) -> void:
	if _covered(p):
		return
	var weight := rng.randf()
	var size := lerpf(.047,.091,weight)*(.85+.24*rain)
	_emit_ground_impact(p.x,p.z,surf,size,rng.randf_range(.165,.26),
		lerpf(.085,.234,weight),rng.randf_range(.32,.68),velocity,delay,lit)

func _ground_rain(dt: float, rain: float) -> void:
	var eye := _cam.global_position if _cam != null else Vector3.ZERO
	var floor_y := ground_y(eye.x,eye.z)
	_contact_top = minf(eye.y+1.45,floor_y+5.2)
	if air_draw != null:
		air_draw.set_shader_parameter("contact_top",_contact_top)
	_fall_mat.set_shader_parameter("contact_top",_contact_top)
	_spawn_accum = minf(72.,_spawn_accum+rain*GROUND_SPAWN_RATE*dt)
	var budget := int(_spawn_accum)
	_spawn_accum -= budget
	# 移动机位要向前预留落地时间，不能把整片水花落在已经驶过的地方。
	var lead := maxf(0.,(_contact_top-floor_y)/12.5)
	var center := Vector2(eye.x,eye.z)+_eye_velocity*(lead+.055)
	var patch := center
	var forward := _cam_up.cross(_cam_right)
	var bearing := Vector2(forward.x,forward.z).angle()
	var view_bias := .59*(1.-smoothstep(.52,.94,absf(forward.y)))
	for j in budget:
		# 留出大片空隙，部分雨滴在一小片区域紧接着落下；格子不参与采样。
		if j == 0 or rng.randf() > .28*rain:
			var radius := CONTACT_RADIUS*pow(rng.randf(),.82)
			var angle := bearing+rng.randf_range(-1.32,1.32) if rng.randf()<view_bias else rng.randf()*TAU
			patch = center + Vector2.from_angle(angle)*radius
		var q := patch + Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(.015,.37)
		var surf := _contact_surface(q.x,q.y)
		var velocity := _fall_speed()
		var delay := clampf((_contact_top-surf.y)/-velocity.y,0.,.62) if _cam != null else 0.
		_rain_strike(Vector3(q.x,surf.y,q.y),surf,rain,velocity,delay-rng.randf()*dt,false)

# 对真实光源做重要性采样：直接在光锥截面内放入有世界速度的雨滴。
# 射灯按局部 -Z，路灯池的点光源只取灯头下半部。散射由实际照明决定。
func _lit_rain(dt: float, rain: float) -> void:
	_light_candidates.clear()
	if _cam == null or not is_inside_tree() or _hidden or rain <= .01:
		_light_accum = 0.
		return
	var eye := _cam.global_position
	for light in get_tree().get_nodes_in_group("rain_lights"):
		if not (light is SpotLight3D or light is OmniLight3D) or not light.is_visible_in_tree() or light.light_energy<=.01:
			continue
		var distance := eye.distance_squared_to(light.global_position)
		if distance > LIGHT_RANGE*LIGHT_RANGE:
			continue
		var j := 0
		while j < _light_candidates.size() and eye.distance_squared_to(_light_candidates[j].global_position)<=distance:
			j += 1
		if j < MAX_LIGHTS:
			_light_candidates.insert(j,light)
			if _light_candidates.size()>MAX_LIGHTS:
				_light_candidates.pop_back()
	if _light_candidates.is_empty():
		_light_accum = 0.
		return
	_light_accum += minf(48.,LIGHT_RATE*sqrt(rain)*dt)
	var budget := int(_light_accum)
	_light_accum -= budget
	for i in budget:
		_light_cursor = (_light_cursor+1)%_light_candidates.size()
		var light := _light_candidates[_light_cursor]
		var spot := light as SpotLight3D
		var reach := minf(15.,spot.spot_range if spot else (light as OmniLight3D).omni_range)
		var angle := deg_to_rad(minf(58.,spot.spot_angle) if spot else 35.)
		var axis := light.global_basis.orthonormalized() if spot else Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP)
		var d := reach*lerpf(.055,.96,pow(rng.randf(),1.4))
		var disk := Vector2.from_angle(rng.randf()*TAU)*sqrt(rng.randf())*tan(angle)*d*.92
		var start := light.global_position + axis*Vector3(disk.x,disk.y,-d).limit_length(reach*.98)
		var vel := _fall_speed()
		var delay := (start.y-ground_y(start.x,start.z))/-vel.y
		if delay<=.0:
			continue
		var p := start+vel*delay
		var surf := _surface_at(p.x,p.z)
		delay = (start.y-surf.y)/-vel.y
		if delay<=.0:
			continue
		p = start+vel*delay
		surf = _surface_at(p.x,p.z)
		if not _receivers.is_empty():
			surf = _intercept(start,p+Vector3.DOWN*.05,surf)
			p = surf.get("position",p)
		p.y = surf.y
		delay = (start.y-p.y)/-vel.y
		if delay > .0:
			_rain_strike(p,surf,rain,vel,delay,true)

# ---------------------------------------------------------------- 每帧推进
func step(dt: float, rain: float, snow: float, _wind: float, _wind_vec: Vector2, cam: Camera3D, train_vel: Vector3) -> void:
	if dt <= 0.0:
		return
	if _splash_mat != null and model != null:
		var day := model.daylight(model.time_hours)
		_splash_mat.set_shader_parameter("daylight",day)
		_crown_mat.set_shader_parameter("daylight",day)
		_spray_mat.set_shader_parameter("daylight",day)
		_fall_mat.set_shader_parameter("daylight",day)
	if not _vehicles_built and train_node != null:
		_rebuild_vehicles()
	_cam = cam
	_update_view_vectors()
	_eye_velocity = Vector2.ZERO
	if _cam != null and _last_eye.is_finite():
		var dv := (_cam.global_position-_last_eye)/dt
		if dv.length_squared() < 75.*75.:
			_eye_velocity = Vector2(dv.x,dv.z)
	_last_eye = _cam.global_position if _cam != null else Vector3.INF
	# 降雨、降雪可独立叠加；已积雪的表面不再产生自由流水。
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
	if runoff>.001 or _d_n>0:
		_collect_receivers()
	_building_drips(dt, _roof_wetness * gate)
	_nearby_motion(dt,runoff)

	_step_splashes(dt)
	_step_rings(dt)
	_cover_boxes.clear()
	_airflow = Vector3(_wind_vec.x,0.,_wind_vec.y)*_wind*7.5
	_train_velocity = train_vel

	# 车顶溅水 + 檐口滴水
	_spray_n = 0
	var signed_speed := 0.0
	if is_instance_valid(train_node):
		signed_speed = train_vel.dot(-_world_xform(train_node).basis.z.normalized())
	var cars := _vehicles if _nearby_vehicles.is_empty() else _vehicles + _nearby_vehicles.values()
	for v: Dictionary in cars:
		var node_ref: Variant = v.get("node", null)
		if node_ref == null or not is_instance_valid(node_ref):
			continue
		var node := node_ref as Node3D
		if node == null:
			continue
		var gx := _world_xform(node)
		var distance_m := gx.origin.distance_to(_cam.global_position) if _cam != null else 0.0
		if distance_m > 85.0:
			v.spray = 0.
			continue
		var aabb: AABB = v["aabb"]
		var speed := float(v.cut.get("velocity", signed_speed))
		var velocity := -gx.basis.z.normalized() * speed
		v.velocity = velocity
		var sheltered := liquid>.01 and field != null and field.is_in_tunnel_sector(gx.origin.x,gx.origin.z)
		_car_spray(v, gx, dt, speed, 0.0 if sheltered else liquid * gate, distance_m)
		if distance_m > PropMeshFactory.RUNOFF_RANGE.y + aabb.size.length()*.5:
			continue
		_cover_boxes.append({"inv":gx.affine_inverse(),"box":aabb})
		var car_scale := minf(1.,aabb.size.z/12.)
		if liquid > 0.01 and not sheltered and not _hidden:
			v["roof_accum"] = float(v["roof_accum"]) + liquid * FLUX * aabb.size.x * aabb.size.z * 0.84 * 0.90 * dt
			var b2 := 0
			while float(v["roof_accum"]) >= 1.0 and b2 < 80:
				v["roof_accum"] = float(v["roof_accum"]) - 1.0
				b2 += 1
				var fall := _fall_speed()
				var relative := (gx.basis.inverse()*(fall-velocity)).normalized()
				# 按相对来雨方向在包围盒迎雨面按投影面积抽样，再取真实网格首个交点。
				var area := relative.abs()*Vector3(aabb.size.y*aabb.size.z,aabb.size.x*aabb.size.z,aabb.size.x*aabb.size.y)
				var pick := rng.randf()*(area.x+area.y+area.z)
				var axis := 0 if pick<area.x else (1 if pick<area.x+area.y else 2)
				var entry := aabb.position+aabb.size*Vector3(rng.randf(),rng.randf(),rng.randf())
				entry[axis] = aabb.position[axis] if relative[axis]>0. else aabb.end[axis]
				var hit := _vehicle_hit(v.roof_surfaces,entry-relative*.05,relative)
				if hit.is_empty():
					continue
				var lp: Vector3 = hit["position"]
				var ln: Vector3 = hit["normal"]
				var wn := _normal_world(gx, ln)
				var wp := gx * lp
				if not _receivers.is_empty() and _intercept(wp+Vector3.UP*24.,wp,{"y":wp.y}).y > wp.y:
					continue
				var size := rng.randf_range(.043,.078)
				var ring_size := rng.randf_range(.067,.161)
				if wn.y < .7:
					ring_size = .046
				elif not _roof_edge_safe(v,lp.x,lp.z,ring_size*.5,lp,ln):
					size = minf(.036,size)
					ring_size = .046
				var delay := clampf((_cam.global_position.y+1.45-wp.y)/-fall.y,0.,.52) if _cam != null else 0.
				delay -= rng.randf()*dt
				_strike(wp,wn,velocity,size,rng.randf_range(.17,.26),ring_size,rng.randf_range(.31,.5),fall,delay)
		# 檐口滴水（依赖车顶湿润度：雨停后还会持续约十几秒）
		var wet := _roof_wetness * gate
		if wet > 0.03 and not sheltered:
			var rush := smoothstep(0.,24.,absf(speed))
			v["drip_accum"] = minf(8., float(v["drip_accum"]) + (8.0 + 32.0 * wet + rush*40.) * wet * dt * car_scale)
			var b3 := 0
			while float(v["drip_accum"]) >= 1.0 and b3 < 8:
				v["drip_accum"] = float(v["drip_accum"]) - 1.0
				b3 += 1
				var ep := _side_anchor(v, rng.randi_range(0,87))
				if ep == Vector3.INF:
					continue
				var hang := rng.randf_range(.17,.54) * (1.-.86*rush)
				_spawn_drip(gx*ep, Vector3.ZERO, rng.randf_range(.82,1.30), hang, v, ep)

	if liquid > .01 and not _hidden:
		_ground_rain(dt,liquid)
	else:
		_spawn_accum = 0.
	_lit_rain(dt,liquid)
	_step_drips(dt, _wind_vec * _wind)
	_render_pools()

func _car_spray(car: Dictionary, frame: Transform3D, dt: float, speed: float, rain: float, dist: float) -> void:
	var target := smoothstep(.65,21.,absf(speed))*rain*(1.-smoothstep(54.,85.,dist))
	car.spray = move_toward(car.spray, target, dt*1.45)
	if car.spray < .004 or _cam == null:
		return
	if absf(speed) > .1:
		car["direction"] = signf(speed)
	var rear := frame.basis.z.normalized() * float(car.get("direction",1.))
	var box: AABB = car.aabb
	var amount: float = car.spray
	var axis := rear.slide(_cam_right.cross(_cam_up))
	var right := axis.normalized() if axis.length_squared()>.06 else _cam_right
	var up := _cam_right.cross(_cam_up).cross(right).normalized()
	if up.y < 0.: up = -up
	# 同一批面片包围真实车身。下部密，外侧向上卷到车顶，端部薄；
	# 保留车体深度遮挡，不能拿屏幕蒙版盖住前景。
	var count := clampi(ceili(box.size.z/3.3),2,7)
	var height := maxf(.8,box.size.y)
	var along := box.size.z/count
	var eye := _cam.global_position
	var face_on := absf(rear.dot(_cam_right.cross(_cam_up)))
	var strength := amount*(1.-.55*face_on)
	for side: float in [-1.,1.]:
		for j in count:
			for layer in 2:
				if _spray_n >= MAX_SPRAY:
					return
				var seed := j*.381+side*.21+layer*.47
				var phase := fposmod(_runoff_time*(.61+.23*amount)+seed,1.)
				var low := layer == 0
				var loc := Vector3(box.get_center().x+side*(box.size.x*.5+height*(.027+phase*.1)),
					box.position.y+height*((.075+phase*.17) if low else (.46+.24*phase)),
					box.position.z+along*(j+.5))
				var center := frame*loc+rear*along*(phase-.29)*(.62+amount*.42)
				var alpha := strength*sin(phase*PI)*1.24*smoothstep(.35,1.9,center.distance_to(eye))
				var width := along*(2.45+phase*.51)
				var h := height*((.60+.2*phase) if low else (1.35+.28*phase))
				var b := Basis(right*width,up*h,_cam_right.cross(_cam_up))
				_spray_mm.set_instance_transform(_spray_n,Transform3D(b,center))
				_spray_mm.set_instance_custom_data(_spray_n,Color(alpha,phase,seed*21.,float(layer)))
				_spray_n += 1
	# 迎风端、尾流和车顶，正面及高机位不能只看见车侧两条雾带。
	for end: float in [-1.,1.]:
		if _spray_n >= MAX_SPRAY:
			break
		var cap := frame*box.get_center()+rear*end*(box.size.z*.5+.18)
		var fade := smoothstep(.65,2.,cap.distance_to(eye))
		var b := Basis(_cam_right*box.size.x*1.85,_cam_up*height*1.72,_cam_right.cross(_cam_up))
		_spray_mm.set_instance_transform(_spray_n,Transform3D(b,cap))
		_spray_mm.set_instance_custom_data(_spray_n,Color(amount*fade,_runoff_time*.5,end*81.,1.))
		_spray_n += 1

func _update_view_vectors() -> void:
	if _cam != null and is_instance_valid(_cam):
		var cb := _cam.global_transform.basis
		_cam_right = cb.x.normalized()
		_cam_up = cb.y.normalized()
	else:
		_cam_right = Vector3.RIGHT
		_cam_up = Vector3.UP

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
				_s_fall[i] = _s_fall[last]
				_s_lit[i] = _s_lit[last]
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
				_r_launch[i] = _r_launch[last]
			_r_n -= 1
		i -= 1

func _step_drips(dt: float, airflow: Vector2) -> void:
	var i := _d_n - 1
	while i >= 0:
		_d_age[i] += dt
		var source := _d_source[i]
		if not source.is_empty():
			if not is_instance_valid(source.node):
				_remove_drip(i)
				i -= 1
				continue
			var car := _world_xform(source.node)
			var inherited: Vector3 = source.velocity
			var anchor := _d_anchor[i]
			_d_pos[i] = car*anchor
			_d_car_vel[i] = inherited
			if _d_age[i] >= 0.:
				var rush := smoothstep(0.,25.,inherited.length())
				var outward := car.basis.x.normalized()*signf(anchor.x-source.aabb.get_center().x)
				_d_vel[i] = inherited*(.91-.14*rush) + outward*(.22+.96*rush) + Vector3.DOWN*(.19+.53*rush)
				_d_pos[i] -= inherited*minf(_d_age[i],dt)
				_d_source[i] = {}
		var outside := _drip_visibility(_d_pos[i]) <= 0.0
		if outside:
			_remove_drip(i)
			i -= 1
			continue
		if _d_age[i] < 0.0:
			i -= 1
			continue
		var elapsed := minf(_d_age[i],dt)
		var v := _d_vel[i]
		v.y -= GRAVITY * elapsed
		var drag := 1.-exp(-.94*elapsed)
		v.x = lerpf(v.x, airflow.x*3., drag)
		v.z = lerpf(v.z, airflow.y*3., drag)
		_d_vel[i] = v
		var start := _d_pos[i]
		var p := start + v * elapsed
		_d_pos[i] = p
		var surf := _surface_at(p.x, p.z)
		if not _receivers.is_empty():
			surf = _intercept(start,p,surf)
			p = surf.get("position",p)
		var gy: float = surf["y"]
		var hit := p.y <= gy + 0.03
		var expired := _d_age[i] >= _d_life[i]
		if hit or expired:
			if hit:
				if _d_eave[i]:
					_eave_impact(p,surf,_d_size[i])
				else:
					_emit_ground_impact(p.x, p.z, surf, rng.randf_range(0.050, 0.095), rng.randf_range(0.16, 0.26), rng.randf_range(0.11, 0.21), rng.randf_range(0.28, 0.42))
			_remove_drip(i)
		i -= 1

func _eave_impact(pos: Vector3, surf: Dictionary, size: float) -> void:
	# 檐口汇成的大滴：更大、更长的水冠，随后有较小的溅回；沿用水花和涟漪池。
	pos.y = surf.y
	var crown := clampf(.125*size,.092,.158)
	var ring := crown*2.12
	eave_hits += 1
	_emit_ground_impact(pos.x,pos.z,surf,crown,.31,ring,.72)
	if size > .95 and (surf.kind == "receiver" or _ground_edge_safe(pos.x,pos.z,.08)):
		var offset := Vector3(rng.randf_range(-.043,.043),0.,rng.randf_range(-.043,.043))
		_spawn_splash(pos+offset.slide(surf.normal),surf.normal,Vector3.ZERO,crown*.54,.22)

func _remove_drip(i: int) -> void:
	_d_n -= 1
	if i != _d_n:
		_d_pos[i] = _d_pos[_d_n]
		_d_vel[i] = _d_vel[_d_n]
		_d_age[i] = _d_age[_d_n]
		_d_life[i] = _d_life[_d_n]
		_d_size[i] = _d_size[_d_n]
		_d_seed[i] = _d_seed[_d_n]
		_d_source[i] = _d_source[_d_n]
		_d_car_vel[i] = _d_car_vel[_d_n]
		_d_anchor[i] = _d_anchor[_d_n]
		_d_hang[i] = _d_hang[_d_n]
		_d_eave[i] = _d_eave[_d_n]
	_d_source[_d_n] = {}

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

func _exit_tree() -> void:
	if _wave_active:
		RenderingServer.global_shader_parameter_set(&"rain_wave_grid", Vector4.ZERO)

func _wave_field() -> void:
	if _r_n == 0 or _hidden or _cam == null:
		if _wave_active:
			RenderingServer.global_shader_parameter_set(&"rain_wave_grid", Vector4.ZERO)
			_wave_active = false
		return
	var eye := _cam.global_position
	var origin := (Vector2(eye.x,eye.z)/WAVE_STEP).floor()*WAVE_STEP - Vector2.ONE*(WAVE_CELLS*WAVE_STEP*.5)
	_wave_counts.fill(0)
	_waves.fill(Color(0.,0.,0.,0.))
	for i in _r_n:
		var p := _r_pos[i]
		if _r_age[i]<0. or p.distance_squared_to(eye)>CONTACT_RADIUS*CONTACT_RADIUS:
			continue
		var center := Vector2(p.x,p.z)-origin
		var r := _r_size[i]*.5
		var lo := Vector2i(((center-Vector2.ONE*r)/WAVE_STEP).floor())
		var hi := Vector2i(((center+Vector2.ONE*r)/WAVE_STEP).floor())
		var age := _r_age[i]/_r_life[i]
		var n := _r_nrm[i]
		for z in range(maxi(lo.y,0),mini(hi.y+1,WAVE_CELLS)):
			for x in range(maxi(lo.x,0),mini(hi.x+1,WAVE_CELLS)):
				var k := x+z*WAVE_CELLS
				var slot := _wave_counts[k]
				if slot>=WAVE_SLOTS:
					continue
				var u := (x*WAVE_SLOTS+slot)*2
				_waves.set_pixel(u,z,Color(p.x,p.y,p.z,r))
				_waves.set_pixel(u+1,z,Color(n.x,n.z,_r_launch[i],age))
				_wave_counts[k] += 1
	_wave_tex.update(_waves)
	if not _wave_active:
		RenderingServer.global_shader_parameter_set(&"rain_wave_data",_wave_tex)
		_wave_active = true
	RenderingServer.global_shader_parameter_set(&"rain_wave_grid",Vector4(origin.x,origin.y,1./WAVE_STEP,WAVE_SLOTS))

func _render_pools() -> void:
	if _splash_mm == null:
		return
	var right := _cam_right
	var up := _cam_up
	var nz := right.cross(up).normalized()
	var hits := 0
	var crowns := 0
	var falling := 0
	var eye := _cam.global_position if _cam != null else Vector3.INF
	for i in _s_n:
		if _s_age[i]<0.:
			var vel := _s_fall[i]
			var p := _s_pos[i]+(vel-_s_vel[i])*_s_age[i]
			var rel := (vel-_train_velocity)/maxf(-vel.y,1.)
			_fall_mm.set_instance_transform(falling,Transform3D(Basis.IDENTITY,p))
			_fall_mm.set_instance_custom_data(falling,Color(float(_s_lit[i]),_s_seed[i],rel.x,rel.z))
			falling += 1
			continue
		var age_k := clampf(_s_age[i] / maxf(_s_life[i], 0.001), 0.0, 1.0)
		var dist := _s_pos[i].distance_to(eye)
		var lod := smoothstep(CROWN_NEAR,CROWN_FAR,dist)
		var nrm := _s_nrm[i]
		if lod < 1.:
			var axes := _ring_basis(nrm,_s_size[i])
			axes.y *= _s_size[i]
			_crown_mm.set_instance_transform(crowns,Transform3D(axes,_s_pos[i]+nrm*.0008))
			_crown_mm.set_instance_custom_data(crowns,Color(age_k,_s_seed[i],_s_life[i],1.-lod))
			crowns += 1
			if lod <= 0.:
				continue
		var pulse := smoothstep(0.0, 0.42, age_k) * (1.0 - smoothstep(0.42, 1.0, age_k))
		var near_k := 1.0-smoothstep(3.6,7.35,dist)
		var size := _s_size[i] * lerpf(.62+.38*pulse,1.,near_k)
		# 水花仍然朝向相机，但“向上”方向取受雨面法线在相机平面内的投影。
		var up_dir := _splash_up(nrm, up, nz)
		var right_dir := up_dir.cross(nz).normalized()
		var b := Basis(right_dir * size * 1.55, up_dir * size, nz)
		# 水花底边贴合受雨面：沿受雨面法线抬 2 mm 防穿插，而不是把整张面片浮在法线上。
		var anchor := _s_pos[i] + up_dir * (size * 0.5) + nrm * 0.002
		_splash_mm.set_instance_transform(hits, Transform3D(b, anchor))
		_splash_mm.set_instance_custom_data(hits, Color(age_k, _s_seed[i], near_k, lod))
		hits += 1
	_fall_mm.visible_instance_count = falling
	_crown_mm.visible_instance_count = crowns
	_splash_mm.visible_instance_count = hits

	_wave_field()

	_spray_mm.visible_instance_count = _spray_n
	_drip_mm.visible_instance_count = _d_n
	
	for i in _d_n:
		var sz := _d_size[i]
		var hanging := _d_age[i] < 0.
		var growth := smoothstep(-maxf(.001,_d_hang[i]),0.,_d_age[i])
		var w := .0072 * sz * lerpf(.27,1.,growth)
		var relative := Vector3.DOWN if hanging else _d_vel[i]-_d_car_vel[i]
		var h := w*(1.28+.78*growth) if hanging else w*1.45 + minf(.088,relative.length()*.006)
		var axis := -relative.slide(nz)
		var along := axis.normalized() if axis.length_squared() > 0.0001 else up
		var b := Basis(along.cross(nz) * w, along * h, nz)
		var center := _d_pos[i] - along*h*.46 if hanging else _d_pos[i]
		_drip_mm.set_instance_transform(i, Transform3D(b, center))
		_drip_mm.set_instance_custom_data(i, Color(_drip_visibility(_d_pos[i]), _d_seed[i], float(hanging), growth))
