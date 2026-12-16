class_name TerrainField
extends RefCounted
## 1 km × 1 km 自然起伏地表高度场（4 m 栅格 251×251）。
## - 自然高度：多尺度确定性噪声叠加（波长约 190 m 的缓丘 → 80 m → 34 m → 15 m → 7 m），坡度整体平缓；
## - 轨道走廊：道砟基底下一定宽度整平到轨面标高，向外平滑过渡回自然起伏；
## - 建筑地基（pads）：物体（建筑）坐着的位置整平到落点高度，向外平滑过渡，景物生成后由主程序登记；
## - 查询接口：height_at / slope_at / ground_normal / natural_height_at / distance_to_track；
## - 烘焙：ensure_baked() 生成网格高度/法线缓存，供 Terrain、积雪探针与雪面着色器共用。

const WORLD_SIZE := 1000.0
const HALF := 500.0
const TRACK_OFFSET_Y := -0.77       # 平面高度(0) - 轨顶标高(0.77)：道砟底面正好贴地
const COLS := 251
const ROWS := 251
const CELL_SIZE := 4.0
const FLAT_RADIUS := 9.0            # 轨心整平半径（覆盖道砟基底 + 4 m 网格插值误差）
const BLEND_WIDTH := 22.0           # 走廊整平 → 自然起伏的平滑过渡宽度
const CORR_N := 501                 # 2 m 轨道距离/整平权重栅格
const CORR_STEP := 2.0
const STAMP_RADIUS := FLAT_RADIUS + BLEND_WIDTH + 1.0

# 多尺度自然起伏：[频率(周期/m), 振幅(m)]；单层 simplex 噪声，确定性可复现。
const RELIEF_LAYERS := [
	[0.0052, 1.55],
	[0.0125, 0.62],
	[0.0290, 0.38],
	[0.0650, 0.140],
	[0.1400, 0.045],
]

const TRACK_HEIGHT := TrackPath.BASE_Y + TRACK_OFFSET_Y

var track: TrackPath
var seed_value := 0
var cols := COLS
var rows := ROWS
var version := 0
var _color_noise: FastNoiseLite
var _detail_noise: FastNoiseLite
var _layers: Array = []
var _track_pts: PackedVector3Array = PackedVector3Array()
var _track_dist: PackedFloat32Array = PackedFloat32Array()
var _corr_w: PackedFloat32Array = PackedFloat32Array()
var _pads: Array = []
var _baked_version := -1
var _grid_h := PackedFloat32Array()
var _grid_n := PackedVector3Array()

func build(p_track: TrackPath, p_seed: int) -> void:
	track = p_track
	seed_value = p_seed
	_color_noise = FastNoiseLite.new()
	_color_noise.seed = p_seed
	_color_noise.frequency = 0.012
	_color_noise.fractal_octaves = 3
	_detail_noise = FastNoiseLite.new()
	_detail_noise.seed = p_seed + 7
	_detail_noise.frequency = 0.05
	_detail_noise.fractal_octaves = 3
	_build_layers()
	_build_track_grid()
	_pads.clear()
	version += 1
	_baked_version = -1

func _build_layers() -> void:
	_layers.clear()
	for i in RELIEF_LAYERS.size():
		var spec: Array = RELIEF_LAYERS[i]
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.fractal_type = FastNoiseLite.FRACTAL_NONE
		n.seed = seed_value + 101 + i * 173
		n.frequency = float(spec[0])
		_layers.append([n, float(spec[1])])

func _build_track_grid() -> void:
	var n := maxi(8, int(ceil(track.length / 3.0)))
	_track_pts.resize(n)
	for i in n:
		_track_pts[i] = track.sample_transform(track.length * float(i) / float(n)).origin
	_track_dist.resize(CORR_N * CORR_N)
	_track_dist.fill(STAMP_RADIUS)
	for p in _track_pts:
		var ix0 := clampi(int(floor((p.x - STAMP_RADIUS + HALF) / CORR_STEP)), 0, CORR_N - 1)
		var ix1 := clampi(int(ceil((p.x + STAMP_RADIUS + HALF) / CORR_STEP)), 0, CORR_N - 1)
		var iz0 := clampi(int(floor((p.z - STAMP_RADIUS + HALF) / CORR_STEP)), 0, CORR_N - 1)
		var iz1 := clampi(int(ceil((p.z + STAMP_RADIUS + HALF) / CORR_STEP)), 0, CORR_N - 1)
		for iz in range(iz0, iz1 + 1):
			var gz := -HALF + float(iz) * CORR_STEP
			var dz := gz - p.z
			var row := iz * CORR_N
			for ix in range(ix0, ix1 + 1):
				var gx := -HALF + float(ix) * CORR_STEP
				var dx := gx - p.x
				var d2 := dx * dx + dz * dz
				if d2 >= STAMP_RADIUS * STAMP_RADIUS:
					continue
				var idx := row + ix
				var old_d := _track_dist[idx]
				if d2 < old_d * old_d:
					_track_dist[idx] = sqrt(d2)
	_corr_w.resize(CORR_N * CORR_N)
	for i in CORR_N * CORR_N:
		_corr_w[i] = 1.0 - smoothstep(FLAT_RADIUS, FLAT_RADIUS + BLEND_WIDTH, _track_dist[i])

func _bilinear(arr: PackedFloat32Array, x: float, z: float) -> float:
	var fx := clampf((x + HALF) / CORR_STEP, 0.0, float(CORR_N - 1))
	var fz := clampf((z + HALF) / CORR_STEP, 0.0, float(CORR_N - 1))
	var ix := mini(int(floor(fx)), CORR_N - 2)
	var iz := mini(int(floor(fz)), CORR_N - 2)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var i00 := iz * CORR_N + ix
	var v00 := arr[i00]
	var v10 := arr[i00 + 1]
	var v01 := arr[i00 + CORR_N]
	var v11 := arr[i00 + CORR_N + 1]
	return lerpf(lerpf(v00, v10, tx), lerpf(v01, v11, tx), tz)

## 纯自然起伏（不含轨道走廊与建筑地基约束）。
func natural_height_at(x: float, z: float) -> float:
	var h := 0.0
	for layer in _layers:
		h += (layer[0] as FastNoiseLite).get_noise_2d(x, z) * float(layer[1])
	return h

## 轨道走廊 + 建筑地基约束后的最终地表高度。
func height_at(x: float, z: float) -> float:
	var h := natural_height_at(x, z)
	var w := _bilinear(_corr_w, x, z)
	if w > 0.0:
		h = lerpf(h, TRACK_HEIGHT, w)
	for pad in _pads:
		var dx := x - float(pad["x"])
		var dz := z - float(pad["z"])
		var r := float(pad["radius"])
		var rr := r + float(pad["blend"])
		var d2 := dx * dx + dz * dz
		if d2 >= rr * rr:
			continue
		var k := 1.0 - smoothstep(r, rr, sqrt(d2))
		h = lerpf(h, float(pad["y"]), k)
	return h

## 不含建筑地基时的轨道走廊高度（供景物按落点计算）。
func corridor_height_at(x: float, z: float) -> float:
	var h := natural_height_at(x, z)
	var w := _bilinear(_corr_w, x, z)
	if w > 0.0:
		h = lerpf(h, TRACK_HEIGHT, w)
	return h

func _slope_vec(x: float, z: float) -> Vector2:
	var e := 1.0
	var dx := (height_at(x + e, z) - height_at(x - e, z)) / (2.0 * e)
	var dz := (height_at(x, z + e) - height_at(x, z - e)) / (2.0 * e)
	return Vector2(dx, dz)

func slope_at(x: float, z: float) -> float:
	return _slope_vec(x, z).length()

func ground_normal(x: float, z: float) -> Vector3:
	var g := _slope_vec(x, z)
	return Vector3(-g.x, 1.0, -g.y).normalized()

func in_bounds(x: float, z: float, margin: float = 0.0) -> bool:
	return absf(x) <= HALF - margin and absf(z) <= HALF - margin

func distance_to_track(x: float, z: float) -> float:
	return _bilinear(_track_dist, x, z)

# ---------------------------------------------------------------- 建筑地基约束
func add_pad(x: float, z: float, y: float, radius: float, blend: float = 7.0) -> void:
	_pads.append({"x": x, "z": z, "y": y, "radius": maxf(radius, 0.5), "blend": maxf(blend, 0.1)})
	version += 1

func clear_pads() -> void:
	if _pads.is_empty():
		return
	_pads.clear()
	version += 1

func set_pads(pads: Array) -> void:
	_pads.clear()
	for pad in pads:
		if pad is Dictionary:
			var d: Dictionary = pad
			_pads.append({
				"x": float(d.get("x", 0.0)), "z": float(d.get("z", 0.0)),
				"y": float(d.get("y", 0.0)),
				"radius": maxf(float(d.get("radius", 3.0)), 0.5),
				"blend": maxf(float(d.get("blend", 7.0)), 0.1),
			})
	version += 1

func pads_count() -> int:
	return _pads.size()

# ---------------------------------------------------------------- 烘焙缓存
func ensure_baked() -> void:
	if _baked_version == version and _grid_h.size() == COLS * ROWS:
		return
	_grid_h.resize(COLS * ROWS)
	_grid_n.resize(COLS * ROWS)
	for iz in ROWS:
		var z := -HALF + float(iz) * CELL_SIZE
		var row := iz * COLS
		for ix in COLS:
			_grid_h[row + ix] = height_at(-HALF + float(ix) * CELL_SIZE, z)
	for iz in ROWS:
		var iz0 := maxi(iz - 1, 0)
		var iz1 := mini(iz + 1, ROWS - 1)
		var dz := float(iz1 - iz0) * CELL_SIZE
		for ix in COLS:
			var ix0 := maxi(ix - 1, 0)
			var ix1 := mini(ix + 1, COLS - 1)
			var dx := float(ix1 - ix0) * CELL_SIZE
			var dhx := (_grid_h[iz * COLS + ix1] - _grid_h[iz * COLS + ix0]) / dx
			var dhz := (_grid_h[iz1 * COLS + ix] - _grid_h[iz0 * COLS + ix]) / dz
			_grid_n[iz * COLS + ix] = Vector3(-dhx, 1.0, -dhz).normalized()
	_baked_version = version

func grid_height(ix: int, iz: int) -> float:
	return _grid_h[clampi(iz, 0, ROWS - 1) * COLS + clampi(ix, 0, COLS - 1)]

func grid_normal(ix: int, iz: int) -> Vector3:
	return _grid_n[clampi(iz, 0, ROWS - 1) * COLS + clampi(ix, 0, COLS - 1)]

func grid_heights() -> PackedFloat32Array:
	ensure_baked()
	return _grid_h

func grid_normals() -> PackedVector3Array:
	ensure_baked()
	return _grid_n

func height_range() -> Vector2:
	ensure_baked()
	var lo := 1e9
	var hi := -1e9
	for h in _grid_h:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return Vector2(lo, hi)

func ground_color(x: float, z: float, season: int = 1) -> Color:
	# 写实林地贴图自带绿苔/枯枝/土壤色：顶点色乘上去，只做宏观冷暖明暗与近轨土色过渡。
	# 秋季转枯黄底调、冬季转冷灰枯草，避免地表贴图还是春夏的绿。
	var n1 := _color_noise.get_noise_2d(x, z)
	var n2 := _detail_noise.get_noise_2d(x, z)
	var t := clampf(n1 * 0.5 + 0.5, 0.0, 1.0)
	var d2 := clampf(n2 * 0.5 + 0.5, 0.0, 1.0)
	var c := Color(0.82, 0.94, 0.80).lerp(Color(1.0, 1.0, 0.92), t)
	c = c.lerp(Color(0.90, 0.98, 0.86), d2 * 0.35)
	if season == 2:
		c = Color(1.00, 0.86, 0.62).lerp(Color(1.14, 1.00, 0.78), t)
		c = c.lerp(Color(1.06, 0.90, 0.66), d2 * 0.35)
	elif season == 3:
		c = Color(0.88, 0.86, 0.80).lerp(Color(1.04, 1.01, 0.94), t)
		c = c.lerp(Color(0.95, 0.93, 0.88), d2 * 0.35)
	var d := distance_to_track(x, z)
	if d < 18.0:
		var k := clampf(1.0 - (d - 5.2) / 12.8, 0.0, 1.0)
		c = c.lerp(Color(0.84, 0.72, 0.56), k * 0.9)
	return c
