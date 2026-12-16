class_name CityPavingBuilder
extends RefCounted
## 旧城街道 + 人行道铺装：
##  - 沥青街面与磨损标线
##  - 路缘石（分段、带高差）
##  - 每块 0.42 m 压模方砖逐块生成（图集 8 种款式，随机拼花、翻面、脏污）
##  - 破损区：缺砖露出砂垫层、翘起、错位、开裂成两半、下沉

const ROAD_HALF := 3.0
const KERB_W := 0.22
const KERB_TOP := 0.17
const TILE := 0.42
const TILE_ROWS := 6
const SIDEWALK_IN := KERB_W + ROAD_HALF
const SIDEWALK_OUT := SIDEWALK_IN + TILE * float(TILE_ROWS)
const ROAD_Y := 0.045
const TILE_Y := 0.105
const BED_Y := 0.022
const ROAD_TILE_UV := 4.2
const BED_TILE_UV := 1.3

static func _ground_quad(batch: CityBatch, key: String, mat: Material, field: TerrainField, xf: Dictionary, ua: float, ub: float, va: float, vb: float, y_off: float, color: Color, uv_scale: float) -> void:
	# 对角顺序保证法线朝 +Y：p0(ua,vb) -> p1(ub,vb) -> p2(ub,va) -> p3(ua,va)
	var p0 := CityLayout.to_world3(xf, ua, vb, field.height_at(CityLayout.to_world(xf, ua, vb).x, CityLayout.to_world(xf, ua, vb).y) + y_off)
	var p1 := CityLayout.to_world3(xf, ub, vb, field.height_at(CityLayout.to_world(xf, ub, vb).x, CityLayout.to_world(xf, ub, vb).y) + y_off)
	var p2 := CityLayout.to_world3(xf, ub, va, field.height_at(CityLayout.to_world(xf, ub, va).x, CityLayout.to_world(xf, ub, va).y) + y_off)
	var p3 := CityLayout.to_world3(xf, ua, va, field.height_at(CityLayout.to_world(xf, ua, va).x, CityLayout.to_world(xf, ua, va).y) + y_off)
	batch.quad(key, mat, p0, p1, p2, p3, color,
		Vector2(ua, vb) * uv_scale, Vector2(ub, vb) * uv_scale, Vector2(ub, va) * uv_scale, Vector2(ua, va) * uv_scale)

static func build_streets(batch: CityBatch, mats: Dictionary, field: TerrainField, xf: Dictionary, u0: float, u1: float, rng: RandomNumberGenerator, opts: Dictionary, stats: Dictionary) -> Array:
	var asphalt: Material = mats["asphalt"]
	var markings: Material = mats["markings"]
	var paving_mat: Material = mats["paving"]
	var curb_mat: Material = mats["curb"]
	var bed_mat: Material = mats["bed"]
	var styles: Array = opts.get("paving_styles", [3, 4, 7, 1])
	var has_sidewalk: bool = bool(opts.get("sidewalk", true))
	var patches: Array = []
	var span := maxf(u1 - u0, 1.0)

	# ---- 沥青街面
	var seg := 2.5
	var ns := maxi(1, int(ceil(span / seg)))
	for i in ns:
		var ua := lerpf(u0, u1, float(i) / float(ns))
		var ub := lerpf(u0, u1, float(i + 1) / float(ns))
		_ground_quad(batch, "asphalt", asphalt, field, xf, ua, ub, -ROAD_HALF, ROAD_HALF, ROAD_Y, Color(0.86, 0.86, 0.86), 1.0 / ROAD_TILE_UV)
	# ---- 标线：中心虚线 + 两侧边线
	var dash_len := 2.2
	var dash_step := 6.5
	var u := u0 + 1.6
	while u + dash_len < u1 - 1.0:
		_ground_quad(batch, "markings", markings, field, xf, u, u + dash_len, -0.065, 0.065, ROAD_Y + 0.012, Color(0.86, 0.82, 0.66), 1.0)
		u += dash_step
	var ne := maxi(1, int(ceil(span / 3.0)))
	for i in ne:
		var ua := lerpf(u0, u1, float(i) / float(ne))
		var ub := lerpf(u0, u1, float(i + 1) / float(ne))
		for sd in [-1.0, 1.0]:
			var vc: float = 2.72 * float(sd)
			_ground_quad(batch, "markings", markings, field, xf, ua, ub, vc - 0.055, vc + 0.055, ROAD_Y + 0.011, Color(0.82, 0.80, 0.72), 1.0)

	if not has_sidewalk:
		return patches

	# ---- 破损点（先抽，再铺砖）
	var damage_n := int(opts.get("damage_patches", 2))
	if span > 10.0 and damage_n > 0:
		for _k in damage_n:
			var uc := rng.randf_range(u0 + 3.0, u1 - 3.0)
			var sd := 1.0 if rng.randf() < 0.5 else -1.0
			var vc := sd * rng.randf_range(3.85, 5.15)
			var r := rng.randf_range(1.7, 3.15)
			patches.append({"u": uc, "v": vc, "r": r})

	# ---- 砂垫层 + 路缘石 + 逐块铺砖
	var tile_at_start := u0 + 0.06
	var row_count := int(floor((span - 0.06) / TILE))
	for sd in [1.0, -1.0]:
		var s: float = float(sd)
		var v_inner := SIDEWALK_IN * s
		var v_outer := SIDEWALK_OUT * s
		var v_lo := minf(v_inner, v_outer)
		var v_hi := maxf(v_inner, v_outer)
		# 垫层
		var nb := maxi(1, int(ceil(span / 3.0)))
		for i in nb:
			var ua := lerpf(u0, u1, float(i) / float(nb))
			var ub := lerpf(u0, u1, float(i + 1) / float(nb))
			_ground_quad(batch, "bed", bed_mat, field, xf, ua, ub, v_lo, v_hi, BED_Y, Color(1.0, 0.86, 0.63), 1.0 / BED_TILE_UV)
		# 路缘石
		var kseg := 0.98
		var nk := maxi(1, int(floor((span - 0.04) / (kseg + 0.02))))
		var kstart := u0 + (span - float(nk) * (kseg + 0.02) + 0.02) * 0.5
		var kva := 3.0 * s if s > 0.0 else -(3.0 + KERB_W)
		var kvb := kva + KERB_W
		var kv_c := (kva + kvb) * 0.5
		for i in nk:
			var uc := kstart + float(i) * (kseg + 0.02) + kseg * 0.5
			var hc := CityLayout.height_at_local(field, xf, uc, kv_c)
			var wc := CityLayout.to_world(xf, uc, kv_c)
			var br := rng.randf_range(0.84, 1.0)
			var kerb_col := Color(0.93 * br, 0.90 * br, 0.83 * br)
			if rng.randf() < 0.22:
				kerb_col = kerb_col.lerp(Color(0.56, 0.52, 0.45), 0.45)
			var lift := rng.randf_range(-0.012, 0.018)
			batch.box("curb", curb_mat, Vector3(wc.x, hc + KERB_TOP * 0.5 - 0.02 + lift, wc.y), Vector3(kseg, KERB_TOP + 0.06, KERB_W), CityLayout.basis_yaw(xf), kerb_col, 0.6)

		# 逐块方砖
		for row in TILE_ROWS:
			var va := (SIDEWALK_IN + float(row) * TILE) * s
			if s < 0.0:
				va = -(SIDEWALK_IN + float(row + 1) * TILE)
			var vb := va + TILE
			var vc := (va + vb) * 0.5
			for col in row_count:
				var uc := tile_at_start + (float(col) + 0.5) * TILE
				var hc := CityLayout.height_at_local(field, xf, uc, vc)
				var wc2 := CityLayout.to_world(xf, uc, vc)
				# 是否落在破损区
				var w_best := 0.0
				for p in patches:
					var du: float = uc - float(p["u"])
					var dv: float = vc - float(p["v"])
					var dd := sqrt(du * du + dv * dv)
					var w: float = 1.0 - dd / float(p["r"])
					if w > w_best:
						w_best = w
				var state := "ok"
				if w_best > 0.0:
					var roll := rng.randf()
					var miss_p := clampf(0.12 + 0.95 * w_best, 0.0, 0.9)
					if w_best > 0.30 and roll < miss_p:
						state = "missing"
					else:
						var r2 := rng.randf()
						if w_best > 0.12 and r2 < 0.36:
							state = "lifted"
						elif w_best > 0.12 and r2 < 0.64:
							state = "cracked"
						elif w_best > 0.12 and r2 < 0.86:
							state = "sunken"
				if state == "missing":
					# 缺砖：露出砂垫层并略微隆起
					_ground_quad(batch, "bed", bed_mat, field, xf, uc - TILE * 0.5, uc + TILE * 0.5, va, vb, BED_Y + 0.045, Color(1.02, 0.88, 0.65), 1.0 / BED_TILE_UV)
					stats["tiles_missing"] = int(stats.get("tiles_missing", 0)) + 1
					stats["tiles"] = int(stats.get("tiles", 0)) + 1
					continue
				var style := int(styles[rng.randi() % styles.size()])
				if rng.randf() < 0.11:
					style = rng.randi_range(0, 7)
				var br2 := rng.randf_range(0.84, 1.04)
				var col_top := Color(br2, br2, br2)
				var dirt := rng.randf_range(0.0, 0.20) + clampf(w_best, 0.0, 1.0) * 0.25
				if rng.randf() < 0.10:
					dirt += 0.14
				col_top = col_top.lerp(Color(0.50, 0.41, 0.31), clampf(dirt, 0.0, 0.55))
				if state == "sunken":
					col_top = col_top.lerp(Color(0.46, 0.40, 0.33), 0.25)
				var side_col := col_top.darkened(0.42)
				var flip_u := rng.randf() < 0.5
				var flip_v := rng.randf() < 0.5
				if state == "cracked":
					# 裂成两半：沿 u 或 v 方向分开，各自带不同倾斜
					var split_u := rng.randf() < 0.5
					var gap := rng.randf_range(0.018, 0.05)
					if split_u:
						_emit_tile_piece(batch, paving_mat, xf, uc - TILE * 0.25 - gap * 0.5, vc, TILE * 0.5 - gap * 0.5, TILE, hc, style, flip_u, flip_v, col_top, side_col, rng, TILE_Y - 0.02, 0.05)
						_emit_tile_piece(batch, paving_mat, xf, uc + TILE * 0.25 + gap * 0.5, vc, TILE * 0.5 - gap * 0.5, TILE, hc, style, flip_u, flip_v, col_top.darkened(0.06), side_col, rng, TILE_Y - 0.035, 0.06)
					else:
						_emit_tile_piece(batch, paving_mat, xf, uc, vc - TILE * 0.25 - gap * 0.5, TILE, TILE * 0.5 - gap * 0.5, hc, style, flip_u, flip_v, col_top, side_col, rng, TILE_Y - 0.025, 0.05)
						_emit_tile_piece(batch, paving_mat, xf, uc, vc + TILE * 0.25 + gap * 0.5, TILE, TILE * 0.5 - gap * 0.5, hc, style, flip_u, flip_v, col_top.darkened(0.06), side_col, rng, TILE_Y - 0.04, 0.06)
					stats["tiles_cracked"] = int(stats.get("tiles_cracked", 0)) + 1
				elif state == "lifted":
					var lift_s := rng.randf_range(0.022, 0.085)
					_emit_tile_piece(batch, paving_mat, xf, uc + rng.randf_range(-0.05, 0.05), vc + rng.randf_range(-0.05, 0.05), TILE * 0.985, TILE * 0.985, hc, style, flip_u, flip_v, col_top, side_col, rng, TILE_Y + lift_s, rng.randf_range(0.05, 0.13))
					stats["tiles_lifted"] = int(stats.get("tiles_lifted", 0)) + 1
				elif state == "sunken":
					_emit_tile_piece(batch, paving_mat, xf, uc, vc, TILE * 0.99, TILE * 0.99, hc, style, flip_u, flip_v, col_top, side_col, rng, TILE_Y - rng.randf_range(0.018, 0.04), rng.randf_range(0.02, 0.06))
					stats["tiles_sunken"] = int(stats.get("tiles_sunken", 0)) + 1
				else:
					_emit_tile_piece(batch, paving_mat, xf, uc, vc, TILE * 0.992, TILE * 0.992, hc, style, flip_u, flip_v, col_top, side_col, rng, TILE_Y + rng.randf_range(-0.004, 0.005), 0.012)
				stats["tiles"] = int(stats.get("tiles", 0)) + 1
	# 破损区中央再撒一点砂土堆
	for p in patches:
		var pu: float = p["u"]
		var pv: float = p["v"]
		var pr: float = p["r"]
		var pc := CityLayout.to_world(xf, pu, pv)
		var ph := field.height_at(pc.x, pc.y)
		var lumps := rng.randi_range(2, 5)
		for _j in lumps:
			var lu := pu + rng.randf_range(-0.45, 0.45) * pr
			var lv := pv + rng.randf_range(-0.4, 0.4)
			lv = clampf(lv, minf(SIDEWALK_IN, SIDEWALK_OUT) + 0.2, maxf(SIDEWALK_IN, SIDEWALK_OUT) - 0.2)
			var lw := CityLayout.to_world(xf, lu, lv)
			var lh := field.height_at(lw.x, lw.y)
			var yb := lh + BED_Y + 0.07
			var rad := rng.randf_range(0.18, 0.55)
			var hh := rng.randf_range(0.06, 0.17)
			var segs := 7
			var c := CityLayout.to_world3(xf, lu, lv, yb + hh)
			for si in segs:
				var a0 := TAU * float(si) / float(segs)
				var a1 := TAU * float(si + 1) / float(segs)
				var p0 := CityLayout.to_world3(xf, lu + cos(a0) * rad, lv + sin(a0) * rad, yb)
				var p1 := CityLayout.to_world3(xf, lu + cos(a1) * rad, lv + sin(a1) * rad, yb)
				# 确保锥面朝外
				batch.quad("bed", bed_mat, p0, p1, c, c, Color(0.96, 0.82, 0.60).lerp(Color(0.72, 0.62, 0.48), rng.randf_range(0.0, 0.5)), Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(0.5, 1.0), Vector2(0.5, 1.0))
	return patches

static func _emit_tile_piece(batch: CityBatch, paving_mat: Material, xf: Dictionary, uc: float, vc: float, size_u: float, size_v: float, hc: float, style: int, flip_u: bool, flip_v: bool, col_top: Color, side_col: Color, rng: RandomNumberGenerator, y_off: float, tilt: float) -> void:
	var hs_u := size_u * 0.5
	var hs_v := size_v * 0.5
	var yaw := rng.randf_range(-0.7, 0.7) * tilt
	var tilt_u := rng.randf_range(-1.0, 1.0) * tilt
	var tilt_v := rng.randf_range(-1.0, 1.0) * tilt
	var cy := cos(yaw)
	var sy := sin(yaw)
	# 四角局部偏移（与 quad 顶面顺序一致，从上看逆时针：c0(-u,+v), c1(+u,+v), c2(+u,-v), c3(-u,-v)）
	var lc := [Vector2(-hs_u, hs_v), Vector2(hs_u, hs_v), Vector2(hs_u, -hs_v), Vector2(-hs_u, -hs_v)]
	var top: Array = []
	var bot: Array = []
	var thick := 0.075
	for i in 4:
		var l: Vector2 = lc[i] as Vector2
		var ru := l.x * cy - l.y * sy
		var rv := l.x * sy + l.y * cy
		var y := hc + y_off + tilt_u * l.x + tilt_v * l.y
		var w := CityLayout.to_world(xf, uc + ru, vc + rv)
		top.append(Vector3(w.x, y, w.y))
		bot.append(Vector3(w.x, y - thick, w.y))
	var rect := PavingSurfaceFactory.style_uv_rect(style)
	var uv: Array = []
	for i in 4:
		var l: Vector2 = lc[i] as Vector2
		var s := (l.x + hs_u) / maxf(size_u, 0.001)
		var t := (l.y + hs_v) / maxf(size_v, 0.001)
		if flip_u:
			s = 1.0 - s
		if flip_v:
			t = 1.0 - t
		uv.append(Vector2(rect.position.x + rect.size.x * s, rect.position.y + rect.size.y * t))
	batch.quad("paving", paving_mat, top[0], top[1], top[2], top[3], col_top, uv[0], uv[1], uv[2], uv[3])
	# 四个侧边
	var mid_uv: Vector2 = rect.position + rect.size * 0.5
	for i in 4:
		var j := (i + 1) % 4
		batch.quad("paving", paving_mat, bot[i], bot[j], top[j], top[i], side_col, mid_uv, mid_uv, mid_uv, mid_uv)
