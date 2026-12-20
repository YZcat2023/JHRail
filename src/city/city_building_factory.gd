class_name CityBuildingFactory
extends RefCounted
## 1990s–2000s 旧城临街商铺楼：平屋顶女儿墙、卷帘门/敞开店面、雨棚、二层以上窗格与空调机、
## 屋顶水箱/楼梯间/蓝铁皮棚，以及挂在立面上的参数化随机招牌（CitySignFactory）。

const PLASTER_TEX_UV := 0.27
const CONCRETE_TEX_UV := 0.5

static func _lbox(batch: CityBatch, key: String, mat: Material, xf: Dictionary, uc: float, vc: float, yc: float, su: float, sv: float, sh: float, color: Color, uv_scale: float = 0.28, extra_basis: Basis = Basis.IDENTITY, rot_y: float = 0.0) -> void:
	var w := CityLayout.to_world(xf, uc, vc)
	var basis := CityLayout.basis_yaw(xf) * extra_basis
	if absf(rot_y) > 1e-5:
		basis = basis * Basis(Vector3.UP, rot_y)
	batch.box(key, mat, Vector3(w.x, yc, w.y), Vector3(su, sh, sv), basis, color, uv_scale)

static func build_shop(batch: CityBatch, mats: Dictionary, field: TerrainField, xf: Dictionary, spec: Dictionary, rng: RandomNumberGenerator, sign_parent: Node3D, stats: Dictionary) -> void:
	var side := float(spec.get("side", 1.0))
	var u0 := float(spec["u0"])
	var u1 := float(spec["u1"])
	var uc := (u0 + u1) * 0.5
	var bw := u1 - u0
	var depth := float(spec["depth"])
	var base_y := float(spec["base_y"])
	var front_abs := float(spec.get("front", CitySystem.SIDEWALK_OUT + 0.18))
	var v_front := front_abs * side
	var v_back := (front_abs + depth) * side
	var vc := (v_front + v_back) * 0.5
	var floors := clampi(int(spec.get("floors", 2)), 1, 4)
	var wall_col: Color = spec.get("wall_color", Color(0.86, 0.83, 0.76)) as Color
	var tile_wall := String(spec.get("wall_style", "plaster")) == "tile"
	var wall_key := "tile_wall" if tile_wall else "plaster"
	var wall_mat: Material = mats["tile_wall"] if tile_wall else mats["plaster"]
	var wall_uv := CONCRETE_TEX_UV if tile_wall else PLASTER_TEX_UV
	var plaster: Material = mats["plaster"]
	var concrete: Material = mats["concrete"]
	var plain: Material = mats["plain"]
	var glass: Material = mats["glass"]
	var metal: Material = mats["metal"]
	var ground_h := 3.5
	var upper_h := 3.0
	var parapet_h := 0.62
	var body_h := 0.3 + ground_h + float(floors - 1) * upper_h
	var roof_y := base_y + body_h
	var body_y0 := base_y - 0.5
	var body_y1 := roof_y

	# ---- 主体
	batch.box(wall_key, wall_mat, CityLayout.to_world3(xf, uc, vc, (body_y0 + body_y1) * 0.5), Vector3(bw, body_y1 - body_y0, depth), CityLayout.basis_yaw(xf), wall_col, wall_uv)

	# 只在无门窗的后墙生长，按原始层数排除高楼，不使用商铺模型的截断值。
	var back := CityLayout.to_world3(xf, uc, v_back, base_y)
	var facing := CityLayout.basis_yaw(xf) * Basis(Vector3.UP, PI if side < 0 else 0.0)
	if sign_parent != null:
		preload("res://src/scenery/wall_ivy.gd").grow(sign_parent, Transform3D(facing, back), bw, body_h + parapet_h + 0.08, int(spec.get("floors", 2)), hash([rng.seed, back, "ivy"]))

	# ---- 底层立面（贴面层）
	var base_col := wall_col.lerp(Color(0.56, 0.55, 0.52), 0.35)
	_lbox(batch, wall_key, wall_mat, xf, uc, v_front - side * 0.015, base_y + 0.3 + ground_h * 0.5 - 0.1, bw + 0.03, 0.07, ground_h - 0.2, base_col, wall_uv)
	# 底层墙裙（深色勒脚）
	_lbox(batch, "concrete", concrete, xf, uc, v_front - side * 0.03, base_y + 0.34, bw + 0.06, 0.10, 0.62, Color(0.62, 0.60, 0.56), CONCRETE_TEX_UV)

	# 店面开口
	var ow := clampf(bw - 1.55, 2.2, bw - 0.8)
	var oy0 := base_y + 0.32 + 0.62
	var oh := 2.06
	var oy1 := oy0 + oh
	var ocy := (oy0 + oy1) * 0.5
	var v_open := v_front - side * 0.075
	# 卷帘门盒 / 门楣
	_lbox(batch, "concrete", concrete, xf, uc, v_front - side * 0.11, oy1 + 0.14, ow + 0.24, 0.22, 0.26, Color(0.68, 0.66, 0.61), CONCRETE_TEX_UV)
	var open_shop := rng.randf() < 0.26
	if open_shop:
		# 敞开店面：暗室内 + 玻璃柜面 + 柜台
		_lbox(batch, "plain", plain, xf, uc, v_front - side * 0.045, ocy, ow, 0.05, oh, Color(0.055, 0.055, 0.05))
		var gw := ow * 0.34
		for sgn in [-1.0, 1.0]:
			_lbox(batch, "glass", glass, xf, uc + float(sgn) * ow * 0.30, v_open, oy0 + 0.95, gw, 0.05, 1.55, Color(0.72, 0.80, 0.84))
			_lbox(batch, "plain", plain, xf, uc + float(sgn) * ow * 0.30, v_open - side * 0.015, oy0 + 1.76, gw + 0.12, 0.06, 0.08, Color(0.72, 0.70, 0.64))
			_lbox(batch, "plain", plain, xf, uc + float(sgn) * ow * 0.30, v_open - side * 0.015, oy0 + 0.14, gw + 0.12, 0.06, 0.10, Color(0.42, 0.38, 0.33))
		_lbox(batch, "plain", plain, xf, uc, v_front - side * 0.36, oy0 + 0.5, ow * 0.92, 0.55, 0.92, Color(0.46, 0.36, 0.26))
		_lbox(batch, "plain", plain, xf, uc, v_front - side * 0.39, oy0 + 0.99, ow * 0.94, 0.62, 0.06, Color(0.70, 0.68, 0.60))
	else:
		# 卷帘门
		var shutter_cols := [Color(0.36, 0.43, 0.47), Color(0.23, 0.39, 0.31), Color(0.47, 0.32, 0.23), Color(0.70, 0.69, 0.62), Color(0.30, 0.33, 0.38)]
		var scol: Color = shutter_cols[rng.randi() % shutter_cols.size()]
		scol = scol.lerp(Color(0.30, 0.26, 0.21), rng.randf_range(0.0, 0.25))
		_lbox(batch, "plain", plain, xf, uc, v_open, ocy, ow, 0.06, oh, scol)
		var slat_n := 10
		for si in slat_n:
			var sy := oy0 + 0.12 + float(si) * (oh - 0.24) / float(slat_n - 1)
			_lbox(batch, "plain", plain, xf, uc, v_open - side * 0.035, sy, ow * 0.985, 0.03, 0.032, scol.darkened(0.34))
		_lbox(batch, "plain", plain, xf, uc, oy0 + 0.18, v_open - side * 0.05, 0.26, 0.05, 0.12, Color(0.62, 0.60, 0.55))
	# 门柱（两侧）
	for sgn in [-1.0, 1.0]:
		_lbox(batch, wall_key, wall_mat, xf, uc + float(sgn) * (bw * 0.5 - 0.26), v_front - side * 0.075, base_y + 0.3 + (ground_h - 0.3) * 0.5, 0.42, 0.15, ground_h - 0.3, wall_col.lightened(0.06), wall_uv)
	# 门前台阶
	_lbox(batch, "concrete", concrete, xf, uc, v_front - side * 0.38, base_y + 0.12, bw * 0.92, 0.92, 0.24, Color(0.74, 0.72, 0.67), CONCRETE_TEX_UV)

	# ---- 雨棚
	if rng.randf() < 0.56:
		var awn_cols := [Color(0.62, 0.24, 0.19), Color(0.24, 0.41, 0.51), Color(0.72, 0.70, 0.62), Color(0.27, 0.47, 0.37)]
		var acol: Color = awn_cols[rng.randi() % awn_cols.size()]
		acol = acol.lerp(Color(0.52, 0.50, 0.45), rng.randf_range(0.05, 0.35))
		var tilt := side * 0.26
		# 雨棚整体压低 0.12 m，贴墙一侧最高点 2.98 m，避免从街面低机位遮住招牌最下一行小字（招牌底 3.08 m）。
		_lbox(batch, "plain", plain, xf, uc, v_front - side * 0.66, base_y + 2.82, ow + 0.55, 1.26, 0.055, acol, 1.0, Basis(Vector3.RIGHT, tilt))
		_lbox(batch, "plain", plain, xf, uc, v_front - side * 1.26, base_y + 2.82 - 0.165, ow + 0.55, 0.05, 0.19, acol.darkened(0.18))
		var ns := maxi(2, int(round((ow + 0.55) / 1.4)))
		for k in ns:
			var pu := uc - (ow + 0.55) * 0.5 + 0.08 + float(k) * ((ow + 0.55) - 0.16) / float(maxi(ns - 1, 1))
			batch.beam("metal", metal, CityLayout.to_world3(xf, pu, v_front - side * 0.06, base_y + 2.60), CityLayout.to_world3(xf, pu, v_front - side * 1.22, base_y + 2.66), 0.035, 0.035, Color(0.26, 0.26, 0.26))

	# ---- 招牌：参数化随机生成（CitySignFactory）
	var sign_h := rng.randf_range(0.78, 1.04)
	var sign_w := clampf(bw - rng.randf_range(0.95, 1.45), 2.0, 6.4)
	var sign_cy := base_y + 3.08 + sign_h * 0.5
	var max_off := maxf(bw * 0.5 - sign_w * 0.5 - 0.22, 0.0)
	var sign_u := uc + rng.randf_range(-max_off, max_off)
	_lbox(batch, "plain", plain, xf, sign_u, v_front - side * 0.055, sign_cy, sign_w + 0.16, 0.07, sign_h + 0.16, Color(0.26, 0.25, 0.23))
	var sres := CitySignFactory.build(sign_w, sign_h, rng)
	var snode: Node3D = sres["node"] as Node3D
	var toward := CityLayout.perp3(xf) * (-side)
	var basis := Basis.looking_at(-toward, Vector3.UP)
	snode.name = "ParametricShopSign_%d" % int(stats.get("signs", 0))
	snode.transform = Transform3D(basis, CityLayout.to_world3(xf, sign_u, v_front - side * 0.19, sign_cy))
	sign_parent.add_child(snode)
	stats["signs"] = int(stats.get("signs", 0)) + 1

	# ---- 上层窗格、腰线、空调机
	for f in range(1, floors):
		var fy := base_y + 0.3 + ground_h + float(f - 1) * upper_h
		_lbox(batch, "concrete", concrete, xf, uc, v_front - side * 0.03, fy + 0.02, bw + 0.08, 0.22, 0.13, Color(0.78, 0.76, 0.71), CONCRETE_TEX_UV)
		var nwin := clampi(int(floor((bw - 1.0) / 1.95)), 2, 4)
		var spacing := (bw - 1.5) / float(maxi(nwin - 1, 1))
		var ww := 1.12
		var wh := 1.48
		var wy := fy + 1.58
		for wi in nwin:
			var wu := u0 + 0.75 + float(wi) * spacing
			var frame_col := Color(0.80, 0.79, 0.74) if rng.randf() < 0.6 else Color(0.55, 0.58, 0.55)
			_lbox(batch, "concrete", concrete, xf, wu, v_front - side * 0.055, wy, ww + 0.20, 0.08, wh + 0.20, frame_col, CONCRETE_TEX_UV)
			_lbox(batch, "glass", glass, xf, wu, v_front - side * 0.095, wy, ww, 0.045, wh, Color(0.62, 0.72, 0.78).lerp(Color(0.80, 0.78, 0.68), rng.randf_range(0.0, 0.4)))
			_lbox(batch, "plain", plain, xf, wu, v_front - side * 0.125, wy, 0.055, 0.035, wh, frame_col.darkened(0.12))
			_lbox(batch, "plain", plain, xf, wu, v_front - side * 0.125, wy + 0.22, ww, 0.035, 0.05, frame_col.darkened(0.12))
			_lbox(batch, "concrete", concrete, xf, wu, v_front - side * 0.12, wy - wh * 0.5 - 0.14, ww + 0.30, 0.24, 0.09, Color(0.82, 0.80, 0.75), CONCRETE_TEX_UV)
			if rng.randf() < 0.24 and wi < nwin - 1:
				# 窗边空调外机
				_lbox(batch, "plain", plain, xf, wu + ww * 0.5 + 0.45, v_front - side * 0.24, wy - 0.55, 0.74, 0.32, 0.52, Color(0.74, 0.74, 0.70))
				_lbox(batch, "metal", metal, xf, wu + ww * 0.5 + 0.45, v_front - side * 0.15, wy - 0.84, 0.60, 0.46, 0.05, Color(0.34, 0.33, 0.30))
		# 二层阳台（部分）
		if f == 1 and rng.randf() < 0.24:
			var bal_w := bw * 0.56
			_lbox(batch, "concrete", concrete, xf, uc, v_front - side * 0.42, fy + 0.10, bal_w, 0.78, 0.12, Color(0.78, 0.76, 0.70), CONCRETE_TEX_UV)
			_lbox(batch, "metal", metal, xf, uc, v_front - side * 0.80, fy + 1.02, bal_w, 0.045, 0.05, Color(0.28, 0.28, 0.28))
			var nb := 8
			for bi in nb:
				var bu := uc - bal_w * 0.5 + 0.05 + float(bi) * (bal_w - 0.1) / float(nb - 1)
				batch.beam("metal", metal, CityLayout.to_world3(xf, bu, v_front - side * 0.80, fy + 0.16), CityLayout.to_world3(xf, bu, v_front - side * 0.80, fy + 1.02), 0.035, 0.035, Color(0.28, 0.28, 0.28))

	# ---- 女儿墙 + 屋顶
	_lbox(batch, "plain", plain, xf, uc, vc, roof_y + 0.02, bw - 0.35, depth - 0.35, 0.08, Color(0.32, 0.31, 0.30))
	var par_col := wall_col.lightened(0.04)
	_lbox(batch, wall_key, wall_mat, xf, uc, v_front + side * 0.12, roof_y + parapet_h * 0.5, bw + 0.06, 0.22, parapet_h, par_col, wall_uv)
	_lbox(batch, wall_key, wall_mat, xf, uc, v_back - side * 0.12, roof_y + parapet_h * 0.5, bw + 0.06, 0.22, parapet_h, par_col, wall_uv)
	_lbox(batch, wall_key, wall_mat, xf, u0 + 0.12, vc, roof_y + parapet_h * 0.5, 0.22, depth, parapet_h, par_col, wall_uv)
	_lbox(batch, wall_key, wall_mat, xf, u1 - 0.12, vc, roof_y + parapet_h * 0.5, 0.22, depth, parapet_h, par_col, wall_uv)
	_lbox(batch, "concrete", concrete, xf, uc, v_front + side * 0.12, roof_y + parapet_h + 0.04, bw + 0.14, 0.30, 0.08, Color(0.82, 0.80, 0.75), CONCRETE_TEX_UV)
	_lbox(batch, "concrete", concrete, xf, uc, v_back - side * 0.12, roof_y + parapet_h + 0.04, bw + 0.14, 0.30, 0.08, Color(0.82, 0.80, 0.75), CONCRETE_TEX_UV)
	# 屋顶设施
	var roof_r := rng.randf()
	if roof_r < 0.36:
		_lbox(batch, "plain", plain, xf, uc + rng.randf_range(-bw * 0.2, bw * 0.2), vc + side * 0.8, roof_y + 1.55, 1.35, 1.35, 1.35, Color(0.62, 0.65, 0.68))
		_lbox(batch, "metal", metal, xf, uc, vc + side * 0.8, roof_y + 0.44, 1.2, 1.2, 0.06, Color(0.30, 0.30, 0.30))
	elif roof_r < 0.70:
		_lbox(batch, wall_key, wall_mat, xf, u0 + bw * 0.3, vc + side * 0.9, roof_y + 1.25, 2.3, 2.6, 2.5, par_col.darkened(0.10), wall_uv)
		_lbox(batch, "plain", plain, xf, u0 + bw * 0.3, vc + side * 0.9 - side * 1.32, roof_y + 1.05, 0.9, 0.06, 1.95, Color(0.25, 0.22, 0.19))
	else:
		var sheet_col := Color(0.24, 0.42, 0.56) if rng.randf() < 0.55 else Color(0.55, 0.26, 0.20)
		_lbox(batch, "plain", plain, xf, uc, vc + side * 1.1, roof_y + 2.25, bw * 0.62, depth * 0.48, 0.055, sheet_col, 1.0, Basis(Vector3.RIGHT, side * 0.10))
		for su in [-1.0, 1.0]:
			batch.beam("metal", metal, CityLayout.to_world3(xf, uc + float(su) * bw * 0.28, vc + side * 0.75, roof_y), CityLayout.to_world3(xf, uc + float(su) * bw * 0.28, vc + side * 1.3, roof_y + 2.25), 0.05, 0.05, Color(0.26, 0.26, 0.26))

	# 落水管
	_lbox(batch, "plain", plain, xf, u0 + 0.25, v_front - side * 0.08, base_y + body_h * 0.5, 0.085, 0.085, body_h - 0.2, Color(0.33, 0.33, 0.32))

	# ---- 竖挂招牌（部分商铺）
	if bw >= 5.6 and rng.randf() < 0.34:
		var vh := rng.randf_range(2.3, 3.4)
		var left_edge := rng.randf() < 0.5
		var vu := (u0 + 0.70) if left_edge else (u1 - 0.70)
		var vres := CitySignFactory.build_vertical(0.64, vh, rng)
		var vnode: Node3D = vres["node"] as Node3D
		var vface := CityLayout.dir3(xf) * (1.0 if left_edge else -1.0)
		vnode.name = "ParametricVerticalSign_%d" % int(stats.get("signs_vertical", 0))
		vnode.transform = Transform3D(Basis.looking_at(-vface, Vector3.UP), CityLayout.to_world3(xf, vu, v_front - side * 0.52, base_y + ground_h + 0.3 + vh * 0.5 + rng.randf_range(0.4, 1.4)))
		sign_parent.add_child(vnode)
		stats["signs_vertical"] = int(stats.get("signs_vertical", 0)) + 1

	stats["buildings"] = int(stats.get("buildings", 0)) + 1
	stats["building_floors"] = int(stats.get("building_floors", 0)) + floors
