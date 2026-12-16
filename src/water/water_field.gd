class_name WaterField
extends RefCounted
## 水系实验室地形高度场（180 m × 180 m，109×109 栅格，约 1.667 m/格）。
## - 挖坑 / 抬升：以平滑笔刷直接改高度，边界 2 格锁定以保持与外围平原无缝；
## - depression_info：优先洪水法找溢流口，判断“这里是不是一个能蓄水的坑”；
## - find_low_cost_path + smooth_polyline + carve_channel：河流起点终点生成河道；
## - flood_lake_mask：从湖心向外求低于水位的四连通水域，生成 R8 掩码贴图；
## - height_texture：R32F 高度贴图，供水面着色器读取实际水深、岸坡与岸边浪。

const WORLD_HALF := 90.0
const WORLD_SIZE := 180.0
const COLS := 109
const ROWS := 109
const CELL_SIZE := 1.6666667
const N := COLS * ROWS
const EDGE_BASE_Y := -1.2
const EDGE_FADE_CELLS := 7
const HEIGHT_ENC_MIN := -12.0
const HEIGHT_ENC_MAX := 12.0
const HEIGHT_MIN := -9.5
const HEIGHT_MAX := 7.5
const LOCKED_BORDER_CELLS := 2
const DEFAULT_SEED := 20261216

var heights: PackedFloat32Array = PackedFloat32Array()
var version: int = 0
var default_seed: int = DEFAULT_SEED
var height_texture: ImageTexture
var _heap_k: PackedFloat64Array = PackedFloat64Array()
var _heap_v: PackedInt32Array = PackedInt32Array()

func _init() -> void:
	build_default(DEFAULT_SEED)

func build_default(rng_seed: int = DEFAULT_SEED) -> void:
	default_seed = rng_seed
	heights.resize(N)
	var broad := FastNoiseLite.new()
	broad.seed = rng_seed
	broad.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	broad.frequency = 0.016
	broad.fractal_type = FastNoiseLite.FRACTAL_FBM
	broad.fractal_octaves = 3
	broad.fractal_gain = 0.45
	var fine := FastNoiseLite.new()
	fine.seed = rng_seed + 31
	fine.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fine.frequency = 0.052
	fine.fractal_type = FastNoiseLite.FRACTAL_FBM
	fine.fractal_octaves = 2
	for iz in ROWS:
		var z := -WORLD_HALF + float(iz) * CELL_SIZE
		for ix in COLS:
			var x := -WORLD_HALF + float(ix) * CELL_SIZE
			var h := -0.10 + broad.get_noise_2d(x, z) * 1.25 + fine.get_noise_2d(x, z) * 0.26
			# 右侧远山给河流切山提供可见的落差；左侧保持开阔缓丘，便于挖湖。
			var dhx := x - 48.0
			var dhz := z + 31.0
			h += 2.45 * exp(-(dhx * dhx + dhz * dhz) / (2.0 * 23.0 * 23.0))
			var dhx2 := x + 9.0
			var dhz2 := z + 56.0
			h += 1.15 * exp(-(dhx2 * dhx2 + dhz2 * dhz2) / (2.0 * 18.0 * 18.0))
			var edge := float(mini(mini(ix, iz), mini(COLS - 1 - ix, ROWS - 1 - iz)))
			var fade := smoothstep(0.0, float(EDGE_FADE_CELLS), edge)
			heights[iz * COLS + ix] = clampf(lerpf(EDGE_BASE_Y, h, fade), HEIGHT_MIN, HEIGHT_MAX)
	version += 1
	rebuild_texture()

func rebuild_texture() -> void:
	# R32F 存归一化高度：0 → HEIGHT_ENC_MIN，1 → HEIGHT_ENC_MAX（着色器按 mix(min,max,r) 解码回米）。
	var norm := PackedFloat32Array()
	norm.resize(N)
	var inv_span := 1.0 / (HEIGHT_ENC_MAX - HEIGHT_ENC_MIN)
	for i in N:
		norm[i] = clampf((heights[i] - HEIGHT_ENC_MIN) * inv_span, 0.0, 1.0)
	var bytes := norm.to_byte_array()
	var img := Image.create_from_data(COLS, ROWS, false, Image.FORMAT_RF, bytes)
	if height_texture == null:
		height_texture = ImageTexture.create_from_image(img)
	else:
		height_texture.update(img)

func grid_to_world(ix: int, iz: int) -> Vector2:
	return Vector2(-WORLD_HALF + float(ix) * CELL_SIZE, -WORLD_HALF + float(iz) * CELL_SIZE)

func world_to_grid(p: Vector2) -> Vector2i:
	return Vector2i(
		clampi(int(round((p.x + WORLD_HALF) / CELL_SIZE)), 0, COLS - 1),
		clampi(int(round((p.y + WORLD_HALF) / CELL_SIZE)), 0, ROWS - 1)
	)

func in_bounds(x: float, z: float, margin: float = 0.0) -> bool:
	return absf(x) <= WORLD_HALF - margin and absf(z) <= WORLD_HALF - margin

func height_at(x: float, z: float) -> float:
	var fx := clampf((x + WORLD_HALF) / CELL_SIZE, 0.0, float(COLS - 1))
	var fz := clampf((z + WORLD_HALF) / CELL_SIZE, 0.0, float(ROWS - 1))
	var ix := mini(int(floor(fx)), COLS - 2)
	var iz := mini(int(floor(fz)), ROWS - 2)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	var i00 := iz * COLS + ix
	var h00 := heights[i00]
	var h10 := heights[i00 + 1]
	var h01 := heights[i00 + COLS]
	var h11 := heights[i00 + COLS + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

func height_at_grid(ix: int, iz: int) -> float:
	return heights[clampi(iz, 0, ROWS - 1) * COLS + clampi(ix, 0, COLS - 1)]

func normal_at(x: float, z: float, eps: float = 0.8) -> Vector3:
	var hx := height_at(x + eps, z) - height_at(x - eps, z)
	var hz := height_at(x, z + eps) - height_at(x, z - eps)
	return Vector3(-hx / (2.0 * eps), 1.0, -hz / (2.0 * eps)).normalized()

func height_range() -> Vector2:
	var lo := INF
	var hi := -INF
	for h in heights:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	return Vector2(lo, hi)

## 在地面点挖（delta_m<0）或抬（delta_m>0）。返回被修改的栅格数。
func dig_at(center: Vector2, radius: float, delta_m: float) -> int:
	if radius <= 0.5 or absf(delta_m) < 0.00001:
		return 0
	if not in_bounds(center.x, center.y, 4.0):
		return 0
	var r := clampf(radius, 2.0, 45.0)
	var ix0 := clampi(int(floor((center.x - r + WORLD_HALF) / CELL_SIZE)), LOCKED_BORDER_CELLS, COLS - 1 - LOCKED_BORDER_CELLS)
	var ix1 := clampi(int(ceil((center.x + r + WORLD_HALF) / CELL_SIZE)), LOCKED_BORDER_CELLS, COLS - 1 - LOCKED_BORDER_CELLS)
	var iz0 := clampi(int(floor((center.y - r + WORLD_HALF) / CELL_SIZE)), LOCKED_BORDER_CELLS, ROWS - 1 - LOCKED_BORDER_CELLS)
	var iz1 := clampi(int(ceil((center.y + r + WORLD_HALF) / CELL_SIZE)), LOCKED_BORDER_CELLS, ROWS - 1 - LOCKED_BORDER_CELLS)
	var changed := 0
	for iz in range(iz0, iz1 + 1):
		var z := -WORLD_HALF + float(iz) * CELL_SIZE
		for ix in range(ix0, ix1 + 1):
			var x := -WORLD_HALF + float(ix) * CELL_SIZE
			var d := center.distance_to(Vector2(x, z))
			if d >= r:
				continue
			var k := 1.0 - smoothstep(r * 0.18, r, d)
			var idx := iz * COLS + ix
			var nh := clampf(heights[idx] + delta_m * k, HEIGHT_MIN, HEIGHT_MAX)
			if absf(nh - heights[idx]) > 0.00001:
				heights[idx] = nh
				changed += 1
	if changed > 0:
		version += 1
		rebuild_texture()
	return changed

## 以优先洪水法找溢流口：只有点击处确实低于周围溢流口，才认为这里是可蓄水的坑。
func depression_info(center: Vector2, search_radius: float = 24.0) -> Dictionary:
	var result := {
		"ok": false, "reason": "这里没有可蓄水的坑", "center": center, "spill": 0.0,
		"center_height": 0.0, "lowest_height": 0.0, "level_min": 0.0, "level_max": 0.0,
		"depth": 0.0, "basin_depth": 0.0, "basin_radius": clampf(search_radius, 10.0, 32.0),
	}
	if not in_bounds(center.x, center.y, 6.0):
		result["reason"] = "太靠近地形边缘，无法围出完整湖盆"
		return result
	var cg := world_to_grid(center)
	var cidx := cg.y * COLS + cg.x
	var h_center := heights[cidx]
	var radius := clampf(search_radius, 10.0, 34.0)
	var req := PackedFloat32Array()
	req.resize(N)
	req.fill(INF)
	req[cidx] = h_center
	_heap_clear()
	_heap_push(h_center, cidx)
	var spill := INF
	var inside_min := h_center
	var inside_cells := 0
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while _heap_v.size() > 0:
		var top := _heap_pop()
		var level := float(top[0])
		var idx := int(top[1])
		if level > req[idx] + 0.00001:
			continue
		if level > spill + 0.00001:
			break
		var ix := idx % COLS
		var iz := idx / COLS
		var wp := grid_to_world(ix, iz)
		if wp.distance_to(center) > radius:
			spill = minf(spill, level)
			continue
		inside_cells += 1
		inside_min = minf(inside_min, heights[idx])
		for d in dirs:
			var nx: int = ix + d.x
			var nz: int = iz + d.y
			if nx < LOCKED_BORDER_CELLS or nx >= COLS - LOCKED_BORDER_CELLS or nz < LOCKED_BORDER_CELLS or nz >= ROWS - LOCKED_BORDER_CELLS:
				spill = minf(spill, level)
				continue
			var nidx := nz * COLS + nx
			var nl := maxf(level, heights[nidx])
			if nl + 0.00001 < req[nidx] and nl <= spill + 0.00001:
				req[nidx] = nl
				_heap_push(nl, nidx)
	if not is_finite(spill):
		result["reason"] = "搜索范围内找不到溢流边界，请扩大范围"
		return result
	var center_depth := spill - h_center
	var basin_depth := spill - inside_min
	result["spill"] = spill
	result["center_height"] = h_center
	result["lowest_height"] = inside_min
	result["depth"] = center_depth
	result["basin_depth"] = basin_depth
	result["basin_radius"] = radius
	if center_depth < 0.50 or basin_depth < 0.80 or inside_cells < 6:
		result["reason"] = "这里没有可蓄水的坑；先切到『挖坑』挖出洼地，再添加湖泊"
		return result
	result["level_min"] = inside_min + 0.08
	result["level_max"] = spill - 0.05
	result["ok"] = true
	result["reason"] = "可蓄水：溢流口 %.2f m，盆深 %.2f m" % [spill, basin_depth]
	return result

## A* 低代价河道：优先短、平、低处；返回世界坐标折线。
func find_low_cost_path(start: Vector2, end: Vector2) -> PackedVector2Array:
	var sg := world_to_grid(start)
	var eg := world_to_grid(end)
	sg.x = clampi(sg.x, LOCKED_BORDER_CELLS + 1, COLS - 1 - LOCKED_BORDER_CELLS - 1)
	sg.y = clampi(sg.y, LOCKED_BORDER_CELLS + 1, ROWS - 1 - LOCKED_BORDER_CELLS - 1)
	eg.x = clampi(eg.x, LOCKED_BORDER_CELLS + 1, COLS - 1 - LOCKED_BORDER_CELLS - 1)
	eg.y = clampi(eg.y, LOCKED_BORDER_CELLS + 1, ROWS - 1 - LOCKED_BORDER_CELLS - 1)
	var sidx := sg.y * COLS + sg.x
	var eidx := eg.y * COLS + eg.x
	if sidx == eidx:
		return PackedVector2Array([start, end])
	var g_score := PackedFloat32Array()
	g_score.resize(N)
	g_score.fill(INF)
	var came := PackedInt32Array()
	came.resize(N)
	came.fill(-1)
	var closed := PackedByteArray()
	closed.resize(N)
	closed.fill(0)
	g_score[sidx] = 0.0
	_heap_clear()
	_heap_push(_grid_heuristic(sg, eg), sidx)
	var found := false
	while _heap_v.size() > 0:
		var top := _heap_pop()
		var cur := int(top[1])
		if closed[cur] != 0:
			continue
		closed[cur] = 1
		if cur == eidx:
			found = true
			break
		var cx := cur % COLS
		var cz := cur / COLS
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				if dx == 0 and dz == 0:
					continue
				var nx := cx + dx
				var nz := cz + dz
				if nx < LOCKED_BORDER_CELLS + 1 or nx > COLS - 1 - LOCKED_BORDER_CELLS - 1 or nz < LOCKED_BORDER_CELLS + 1 or nz > ROWS - 1 - LOCKED_BORDER_CELLS - 1:
					continue
				var nidx := nz * COLS + nx
				if closed[nidx] != 0:
					continue
				var step := CELL_SIZE * (1.41421356 if dx != 0 and dz != 0 else 1.0)
				var dh := absf(heights[nidx] - heights[cur])
				var edge_cost := step * (1.0 + 0.58 * dh / step + 0.055 * maxf(heights[nidx], 0.0))
				var ng := g_score[cur] + edge_cost
				if ng + 0.00002 < g_score[nidx]:
					g_score[nidx] = ng
					came[nidx] = cur
					_heap_push(ng + _grid_heuristic(Vector2i(nx, nz), eg), nidx)
	if not found:
		return PackedVector2Array()
	var rev: Array[Vector2i] = []
	var cur_i := eidx
	var guard := 0
	while cur_i != -1 and guard < N + 4:
		rev.append(Vector2i(cur_i % COLS, cur_i / COLS))
		if cur_i == sidx:
			break
		cur_i = came[cur_i]
		guard += 1
	if rev.is_empty() or rev[rev.size() - 1] != sg:
		return PackedVector2Array()
	var pts := PackedVector2Array()
	for i in range(rev.size() - 1, -1, -1):
		pts.append(grid_to_world(rev[i].x, rev[i].y))
	pts[0] = start
	pts[pts.size() - 1] = end
	return pts

func _grid_heuristic(a: Vector2i, b: Vector2i) -> float:
	return Vector2(float(a.x - b.x), float(a.y - b.y)).length() * CELL_SIZE

## Chaikin 圆角 + 等距重采样，去掉栅格折线的锯齿。
func smooth_polyline(raw: PackedVector2Array, iterations: int = 3, spacing: float = 2.5) -> PackedVector2Array:
	if raw.size() < 2:
		return raw
	var pts := raw
	for _it in maxi(iterations, 0):
		var out := PackedVector2Array()
		out.append(pts[0])
		for i in range(pts.size() - 1):
			var a := pts[i]
			var b := pts[i + 1]
			out.append(a.lerp(b, 0.25))
			out.append(a.lerp(b, 0.75))
		out.append(pts[pts.size() - 1])
		pts = out
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i - 1].distance_to(pts[i])
	if total < 0.01:
		return pts
	var n := maxi(2, int(ceil(total / maxf(spacing, 0.5))))
	var res := PackedVector2Array()
	res.resize(n + 1)
	res[0] = pts[0]
	var seg := 0
	var seg_start := 0.0
	var seg_len := pts[0].distance_to(pts[1])
	for k in range(1, n + 1):
		var target := total * float(k) / float(n)
		while seg < pts.size() - 2 and target > seg_start + seg_len + 0.00001:
			seg_start += seg_len
			seg += 1
			seg_len = pts[seg].distance_to(pts[seg + 1])
		var t := 0.0 if seg_len < 0.00001 else clampf((target - seg_start) / seg_len, 0.0, 1.0)
		res[k] = pts[seg].lerp(pts[seg + 1], t)
	res[n] = pts[pts.size() - 1]
	return res

## 沿折线开挖河槽：中心最深处 = water_level - center_depth，岸顶 = water_level + 0.70。
## 只削高不填低，避免在既有低地/湖面上堆出人工堤坝。
func carve_channel(points: PackedVector2Array, half_width: float, center_depth: float, water_level: float, bank_blend: float = 6.0) -> Dictionary:
	if points.size() < 2:
		return {"ok": false, "cells": 0}
	var w := clampf(half_width, 3.0, 12.0)
	var depth := clampf(center_depth, 0.7, 4.0)
	var blend := maxf(bank_blend, 1.0)
	var reach := w + blend
	var best_d := PackedFloat32Array()
	best_d.resize(N)
	best_d.fill(INF)
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var ab := b - a
		var len2 := ab.length_squared()
		var ix0 := maxi(LOCKED_BORDER_CELLS, int(floor((minf(a.x, b.x) - reach + WORLD_HALF) / CELL_SIZE)))
		var ix1 := mini(COLS - 1 - LOCKED_BORDER_CELLS, int(ceil((maxf(a.x, b.x) + reach + WORLD_HALF) / CELL_SIZE)))
		var iz0 := maxi(LOCKED_BORDER_CELLS, int(floor((minf(a.y, b.y) - reach + WORLD_HALF) / CELL_SIZE)))
		var iz1 := mini(ROWS - 1 - LOCKED_BORDER_CELLS, int(ceil((maxf(a.y, b.y) + reach + WORLD_HALF) / CELL_SIZE)))
		for iz in range(iz0, iz1 + 1):
			var z := -WORLD_HALF + float(iz) * CELL_SIZE
			for ix in range(ix0, ix1 + 1):
				var x := -WORLD_HALF + float(ix) * CELL_SIZE
				var p := Vector2(x, z)
				var t := 0.0 if len2 < 1e-8 else clampf((p - a).dot(ab) / len2, 0.0, 1.0)
				var d := p.distance_to(a + ab * t)
				var idx := iz * COLS + ix
				if d < best_d[idx]:
					best_d[idx] = d
	var changed := 0
	for idx in N:
		var d := best_d[idx]
		if d >= reach:
			continue
		var old_h := heights[idx]
		if d < w:
			var q := d / w
			# 河床在中心最深，到 q=1 时抬到水面以上 0.22 m：水线落在槽内陡坡上，岸线更干净。
			var bed := water_level + 0.22 - (depth + 0.22) * (1.0 - q * q)
			if old_h > bed:
				heights[idx] = bed
				changed += 1
		else:
			var k := 1.0 - smoothstep(w, reach, d)
			var bank_top := water_level + 0.70
			if old_h > bank_top:
				heights[idx] = lerpf(old_h, bank_top, k)
				changed += 1
	if changed > 0:
		version += 1
		rebuild_texture()
	return {"ok": true, "cells": changed, "water_level": water_level}

## 从湖心做四连通 BFS，生成低于水位的湖面掩码（R8: 0 或 255）。
func flood_lake_mask(center: Vector2, water_level: float, max_radius: float) -> Dictionary:
	var mask := PackedByteArray()
	mask.resize(N)
	mask.fill(0)
	var cg := world_to_grid(center)
	cg.x = clampi(cg.x, LOCKED_BORDER_CELLS + 1, COLS - 1 - LOCKED_BORDER_CELLS - 1)
	cg.y = clampi(cg.y, LOCKED_BORDER_CELLS + 1, ROWS - 1 - LOCKED_BORDER_CELLS - 1)
	var seed_idx := -1
	var seed_best := INF
	# 湖心可能因后续挖掘变成小岛：在中心 5×5 格内找最低的干栅格作为新种子。
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var ix := cg.x + dx
			var iz := cg.y + dz
			var h := heights[iz * COLS + ix]
			if h < seed_best:
				seed_best = h
				seed_idx = iz * COLS + ix
	var empty_tex := ImageTexture.create_from_image(Image.create_from_data(COLS, ROWS, false, Image.FORMAT_R8, mask))
	if seed_idx < 0 or seed_best >= water_level:
		return {"bytes": mask, "texture": empty_tex, "area_cells": 0, "mean_depth": 0.0, "max_depth": 0.0, "coverage": 0.0}
	var r2 := max_radius * max_radius
	var queue := PackedInt32Array()
	queue.resize(N)
	var head := 0
	var tail := 1
	queue[0] = seed_idx
	mask[seed_idx] = 255
	var area := 0
	var depth_sum := 0.0
	var max_depth := 0.0
	while head < tail:
		var idx := queue[head]
		head += 1
		var ix := idx % COLS
		var iz := idx / COLS
		var wp := grid_to_world(ix, iz)
		var depth := water_level - heights[idx]
		area += 1
		depth_sum += depth
		max_depth = maxf(max_depth, depth)
		for off in [1, -1, COLS, -COLS]:
			var nidx: int = idx + off
			if nidx < 0 or nidx >= N or mask[nidx] != 0:
				continue
			var nx := nidx % COLS
			var nz := nidx / COLS
			if nx < LOCKED_BORDER_CELLS or nx >= COLS - LOCKED_BORDER_CELLS or nz < LOCKED_BORDER_CELLS or nz >= ROWS - LOCKED_BORDER_CELLS:
				continue
			if heights[nidx] >= water_level:
				continue
			var np := grid_to_world(nx, nz)
			if np.distance_squared_to(wp) > r2 and np.distance_squared_to(center) > r2:
				continue
			mask[nidx] = 255
			queue[tail] = nidx
			tail += 1
	# 向外膨胀一圈（8 邻域）：掩码只负责限定连通水域范围，真正的岸线由着色器按双线性水深等值线裁出，避免栅格锯齿。
	var r8 := mask.duplicate()
	for iz in range(1, ROWS - 1):
		for ix in range(1, COLS - 1):
			var ci := iz * COLS + ix
			if mask[ci] != 0:
				continue
			for oz in range(-1, 2):
				for ox in range(-1, 2):
					if mask[(iz + oz) * COLS + (ix + ox)] != 0:
						r8[ci] = 255
						break
				if r8[ci] != 0:
					break
	var img := Image.create_from_data(COLS, ROWS, false, Image.FORMAT_R8, r8)
	var tex := ImageTexture.create_from_image(img)
	var circle_cells := maxf(PI * max_radius * max_radius / (CELL_SIZE * CELL_SIZE), 1.0)
	return {
		"bytes": mask, "texture": tex, "area_cells": area,
		"mean_depth": depth_sum / float(maxi(area, 1)), "max_depth": max_depth,
		"coverage": clampf(float(area) / circle_cells, 0.0, 1.0),
	}

func _heap_clear() -> void:
	_heap_k = PackedFloat64Array()
	_heap_v = PackedInt32Array()

func _heap_push(key: float, value: int) -> void:
	var i := _heap_k.size()
	_heap_k.append(key)
	_heap_v.append(value)
	while i > 0:
		var parent := (i - 1) >> 1
		if _heap_k[parent] <= key:
			break
		_heap_k[i] = _heap_k[parent]
		_heap_v[i] = _heap_v[parent]
		i = parent
	_heap_k[i] = key
	_heap_v[i] = value

func _heap_pop() -> Array:
	var n := _heap_k.size()
	if n == 0:
		return [INF, -1]
	var rk := _heap_k[0]
	var rv := _heap_v[0]
	var lk := _heap_k[n - 1]
	var lv := _heap_v[n - 1]
	_heap_k.resize(n - 1)
	_heap_v.resize(n - 1)
	var m := n - 1
	if m > 0:
		var i := 0
		while true:
			var l := i * 2 + 1
			if l >= m:
				break
			var r := l + 1
			var c := l
			if r < m and _heap_k[r] < _heap_k[l]:
				c = r
			if _heap_k[c] >= lk:
				break
			_heap_k[i] = _heap_k[c]
			_heap_v[i] = _heap_v[c]
			i = c
		_heap_k[i] = lk
		_heap_v[i] = lv
	return [rk, rv]