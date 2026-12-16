class_name CityConstructionFactory
extends RefCounted
## 旧城建筑 / 拆迁工地：蓝色瓦楞铁皮围挡、外露泥土地面、钢筋混凝土桩头与钢筋笼、
## 条基、碎砖堆、砂堆、砖垛、低多边形挖机、戴安全帽的工人、临时安全告示牌、可选塔吊。
## 全部几何由程序生成，不含任何真实施工单位名称或标识。

const BLUE_SHADES := [Color(0.065, 0.24, 0.58), Color(0.085, 0.29, 0.64), Color(0.055, 0.21, 0.52)]
const WORKER_SHIRTS := [Color(0.68, 0.16, 0.12), Color(0.82, 0.42, 0.12), Color(0.18, 0.36, 0.62), Color(0.14, 0.46, 0.44), Color(0.74, 0.68, 0.56)]
const BOARD_TEXTS := ["施工重地 注意安全", "安全生产 文明施工", "前方施工 车辆慢行", "施工区域 禁止入内"]

static func _lb(batch: CityBatch, key: String, mat: Material, xf: Dictionary, uc: float, vc: float, yc: float, su: float, sv: float, sh: float, color: Color, rot_y: float = 0.0, uv_scale: float = 1.0) -> void:
	var w := CityLayout.to_world(xf, uc, vc)
	var basis := CityLayout.basis_yaw(xf)
	if absf(rot_y) > 1e-5:
		basis = basis * Basis(Vector3.UP, rot_y)
	batch.box(key, mat, Vector3(w.x, yc, w.y), Vector3(su, sh, sv), basis, color, uv_scale)

static func _heap(batch: CityBatch, key: String, mat: Material, xf: Dictionary, uc: float, vc: float, base_y: float, radius: float, height: float, col: Color, segs: int = 8) -> void:
	var apex := CityLayout.to_world3(xf, uc + radius * 0.12, vc - radius * 0.08, base_y + height)
	for si in segs:
		var a0 := TAU * float(si) / float(segs)
		var a1 := TAU * float(si + 1) / float(segs)
		var r0 := radius * (0.82 + 0.25 * sin(a0 * 3.0 + uc))
		var r1 := radius * (0.82 + 0.25 * sin(a1 * 3.0 + uc))
		var p0 := CityLayout.to_world3(xf, uc + cos(a0) * r0, vc + sin(a0) * r0, base_y)
		var p1 := CityLayout.to_world3(xf, uc + cos(a1) * r1, vc + sin(a1) * r1, base_y)
		batch.tri(key, mat, p0, p1, apex, col.lerp(Color(0.58, 0.50, 0.40), 0.25 * sin(a0 * 2.0)), Vector2(0, 0), Vector2(1, 0), Vector2(0.5, 1))

static func _fence_panel(batch: CityBatch, mats: Dictionary, field: TerrainField, xf: Dictionary, ua: float, ub: float, v_const: float, along_u: bool, rng: RandomNumberGenerator, stats: Dictionary, lean: float = 0.0) -> void:
	var plain: Material = mats["plain"]
	var metal: Material = mats["metal"]
	var panels := maxi(1, int(round(absf(ub - ua) / 2.4)))
	var h_panel := 2.12
	for pi in panels:
		var t0 := float(pi) / float(panels)
		var t1 := float(pi + 1) / float(panels)
		var a0 := lerpf(ua, ub, t0)
		var a1 := lerpf(ua, ub, t1)
		var pa2: Vector2
		var pb2: Vector2
		if along_u:
			pa2 = CityLayout.to_world(xf, a0, v_const)
			pb2 = CityLayout.to_world(xf, a1, v_const)
		else:
			pa2 = CityLayout.to_world(xf, v_const, a0)
			pb2 = CityLayout.to_world(xf, v_const, a1)
		var ha := field.height_at(pa2.x, pa2.y)
		var hb := field.height_at(pb2.x, pb2.y)
		var base_col: Color = BLUE_SHADES[rng.randi() % BLUE_SHADES.size()]
		base_col = base_col.lerp(Color(0.34, 0.39, 0.46), rng.randf_range(0.0, 0.26))
		var stripes := 8
		for si in stripes:
			var s0 := float(si) / float(stripes)
			var s1 := float(si + 1) / float(stripes)
			var cu0 := lerpf(pa2.x, pb2.x, s0)
			var cz0 := lerpf(pa2.y, pb2.y, s0)
			var cu1 := lerpf(pa2.x, pb2.x, s1)
			var cz1 := lerpf(pa2.y, pb2.y, s1)
			var h0 := lerpf(ha, hb, s0)
			var h1 := lerpf(ha, hb, s1)
			var shade := 1.0 + (0.10 if si % 2 == 0 else -0.10) + rng.randf_range(-0.025, 0.025)
			var col := Color(base_col.r * shade, base_col.g * shade, base_col.b * shade)
			var p0 := Vector3(cu0, h0 - 0.06, cz0)
			var p1 := Vector3(cu1, h1 - 0.06, cz1)
			var p2 := Vector3(cu1, h1 + h_panel, cz1)
			var p3 := Vector3(cu0, h0 + h_panel, cz0)
			batch.quad_double("plain", plain, p0, p1, p2, p3, col)
		# 上下横梁与立柱
		batch.beam("metal", metal, Vector3(pa2.x, ha + h_panel + 0.02, pa2.y), Vector3(pb2.x, hb + h_panel + 0.02, pb2.y), 0.055, 0.055, Color(0.20, 0.22, 0.25))
		batch.beam("metal", metal, Vector3(pa2.x, ha + 0.12, pa2.y), Vector3(pb2.x, hb + 0.12, pb2.y), 0.045, 0.045, Color(0.20, 0.22, 0.25))
		# 立柱（每个面板左端）
		var pp := Vector3(pa2.x, ha + h_panel * 0.5, pa2.y)
		batch.box("metal", metal, pp, Vector3(0.09, h_panel + 0.35, 0.09), Basis.IDENTITY, Color(0.17, 0.19, 0.22))
		if pi == panels - 1:
			var pe := Vector3(pb2.x, hb + h_panel * 0.5, pb2.y)
			batch.box("metal", metal, pe, Vector3(0.09, h_panel + 0.35, 0.09), Basis.IDENTITY, Color(0.17, 0.19, 0.22))
		stats["fence_panels"] = int(stats.get("fence_panels", 0)) + 1

static func _worker(batch: CityBatch, mats: Dictionary, xf: Dictionary, u: float, v: float, ground_y: float, rng: RandomNumberGenerator) -> void:
	var plain: Material = mats["plain"]
	var yaw := rng.randf_range(0.0, TAU)
	var shirt: Color = WORKER_SHIRTS[rng.randi() % WORKER_SHIRTS.size()]
	var pants := Color(0.18, 0.20, 0.25) if rng.randf() < 0.6 else Color(0.30, 0.28, 0.24)
	var skin := Color(0.76, 0.60, 0.48).lerp(Color(0.66, 0.50, 0.38), rng.randf())
	var hat_col := Color(0.90, 0.76, 0.16) if rng.randf() < 0.55 else (Color(0.86, 0.84, 0.78) if rng.randf() < 0.5 else Color(0.78, 0.64, 0.36))
	var crouch := rng.randf() < 0.22
	var leg_h := 0.52 if crouch else 0.80
	var body_h := 0.56 if crouch else 0.60
	# 双腿
	for sx in [-1.0, 1.0]:
		_lb(batch, "plain", plain, xf, u, v, ground_y + leg_h * 0.5, 0.14, 0.20, leg_h, pants, yaw)
		var off := Basis(Vector3.UP, -yaw) * Vector3(float(sx) * 0.11, 0.0, 0.0)
		batch.box("plain", plain, Vector3(CityLayout.to_world(xf, u + off.x, v + off.z).x, ground_y + leg_h * 0.5, CityLayout.to_world(xf, u + off.x, v + off.z).y), Vector3(0.15, leg_h, 0.20), CityLayout.basis_yaw(xf) * Basis(Vector3.UP, yaw), pants)
	# 躯干
	_lb(batch, "plain", plain, xf, u, v, ground_y + leg_h + body_h * 0.5, 0.42, 0.26, body_h, shirt, yaw)
	# 手臂
	for sx in [-1.0, 1.0]:
		var off2 := Basis(Vector3.UP, -yaw) * Vector3(float(sx) * 0.255, 0.0, 0.0)
		var w2 := CityLayout.to_world(xf, u + off2.x, v + off2.z)
		batch.box("plain", plain, Vector3(w2.x, ground_y + leg_h + body_h * 0.55, w2.y), Vector3(0.11, 0.50, 0.15), CityLayout.basis_yaw(xf) * Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -0.25 * float(sx)), shirt.darkened(0.08))
	# 头与安全帽
	_lb(batch, "plain", plain, xf, u, v, ground_y + leg_h + body_h + 0.13, 0.22, 0.22, 0.23, skin, yaw)
	_lb(batch, "plain", plain, xf, u, v, ground_y + leg_h + body_h + 0.30, 0.32, 0.32, 0.09, hat_col, yaw)

static func _board_node(text_value: String, w: float, h: float, rng: RandomNumberGenerator) -> Node3D:
	var node := Node3D.new()
	node.name = "TempSafetyBoard"
	var plain_mat := StandardMaterial3D.new()
	plain_mat.albedo_color = Color(0.055, 0.26, 0.58).lerp(Color(0.12, 0.32, 0.60), rng.randf() * 0.6)
	plain_mat.roughness = 0.58
	plain_mat.metallic = 0.15
	var panel := MeshInstance3D.new()
	panel.name = "BoardPanel"
	var bm := BoxMesh.new()
	bm.size = Vector3(w, h, 0.05)
	panel.mesh = bm
	panel.material_override = plain_mat
	node.add_child(panel)
	var tm := TextMesh.new()
	tm.font = CitySignFactory._font("SimHei")
	tm.text = text_value
	tm.font_size = 48
	var measured := tm.font.get_string_size(text_value, HORIZONTAL_ALIGNMENT_LEFT, -1, 48)
	var px := minf((h * 0.42) / maxf(measured.y, 1.0), (w * 0.84) / maxf(measured.x, 1.0))
	tm.pixel_size = maxf(px, 0.002)
	tm.depth = 0.02
	var mi := MeshInstance3D.new()
	mi.name = "BoardText"
	mi.mesh = tm
	mi.position = Vector3(0.0, 0.0, 0.045)
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.94, 0.94, 0.90)
	white.roughness = 0.6
	mi.material_override = white
	node.add_child(mi)
	return node

static func build_site(batch: CityBatch, mats: Dictionary, field: TerrainField, xf: Dictionary, site: Dictionary, rng: RandomNumberGenerator, sign_parent: Node3D, stats: Dictionary) -> void:
	var side := float(site.get("side", 1.0))
	var u0 := float(site["u0"])
	var u1 := float(site["u1"])
	var v_in := float(site.get("v_inner", CitySystem.SIDEWALK_OUT + 0.16))
	var depth := float(site.get("depth", 8.0))
	var v_lo := (v_in) * side
	var v_hi := (v_in + depth) * side
	if v_lo > v_hi:
		var tmp := v_lo
		v_lo = v_hi
		v_hi = tmp
	var v_mid := (v_lo + v_hi) * 0.5
	var uc := (u0 + u1) * 0.5
	var su := u1 - u0
	var plain: Material = mats["plain"]
	var concrete: Material = mats["concrete"]
	var metal: Material = mats["metal"]
	var earth: Material = mats["earth"]
	var glass: Material = mats["glass"]

	# ---- 泥土地面
	var gu := 0.08
	var gu_end := u1 - 0.08
	var gv_lo := minf(v_lo, v_hi) + side * 0.04
	var gv_hi := maxf(v_lo, v_hi) - side * 0.04
	if gv_lo > gv_hi:
		var t2 := gv_lo
		gv_lo = gv_hi
		gv_hi = t2
	var ns := maxi(2, int(ceil(su / 2.4)))
	var nv := maxi(2, int(ceil(depth / 2.4)))
	for iu in ns:
		for iv in nv:
			var ua := lerpf(u0 + gu, u1 - gu, float(iu) / float(ns))
			var ub := lerpf(u0 + gu, u1 - gu, float(iu + 1) / float(ns))
			var va := lerpf(gv_lo, gv_hi, float(iv) / float(nv))
			var vb := lerpf(gv_lo, gv_hi, float(iv + 1) / float(nv))
			var p0 := CityLayout.to_world(xf, ua, vb)
			var p1 := CityLayout.to_world(xf, ub, vb)
			var p2 := CityLayout.to_world(xf, ub, va)
			var p3 := CityLayout.to_world(xf, ua, va)
			var y00 := field.height_at(p0.x, p0.y) + 0.06
			var y10 := field.height_at(p1.x, p1.y) + 0.06
			var y11 := field.height_at(p2.x, p2.y) + 0.06
			var y01 := field.height_at(p3.x, p3.y) + 0.06
			var b := rng.randf_range(0.78, 1.12)
			var col := Color(0.70 * b, 0.56 * b, 0.41 * b).lerp(Color(0.52, 0.45, 0.36), rng.randf_range(0.0, 0.45))
			batch.quad("earth", earth, Vector3(p0.x, y00, p0.y), Vector3(p1.x, y10, p1.y), Vector3(p2.x, y11, p2.y), Vector3(p3.x, y01, p3.y), col,
				Vector2(ua, vb) / 1.4, Vector2(ub, vb) / 1.4, Vector2(ub, va) / 1.4, Vector2(ua, va) / 1.4)

	# ---- 临街蓝色铁皮围挡 + 两侧围挡
	var gate_half := 2.15
	var gate_u := clampf(uc + rng.randf_range(-su * 0.18, su * 0.18), u0 + gate_half + 1.0, u1 - gate_half - 1.0)
	var has_gate := bool(site.get("gate", true)) and su > 10.0
	var fence_v := side * (v_in + 0.05)
	if has_gate:
		_fence_panel(batch, mats, field, xf, u0 + 0.05, gate_u - gate_half, fence_v, true, rng, stats)
		_fence_panel(batch, mats, field, xf, gate_u + gate_half, u1 - 0.05, fence_v, true, rng, stats)
		# 门柱 + 关闭的钢制大门（两扇带斜撑）
		for gu2 in [gate_u - gate_half, gate_u + gate_half]:
			var gp := CityLayout.to_world(xf, gu2, fence_v)
			var gh := field.height_at(gp.x, gp.y)
			batch.box("metal", metal, Vector3(gp.x, gh + 1.25, gp.y), Vector3(0.14, 2.55, 0.14), Basis.IDENTITY, Color(0.18, 0.20, 0.22))
		for sgn in [-1.0, 1.0]:
			var g_a := gate_u + float(sgn) * 0.08
			var g_b := gate_u + float(sgn) * (gate_half - 0.10)
			var pa2 := CityLayout.to_world(xf, g_a, fence_v)
			var pb2 := CityLayout.to_world(xf, g_b, fence_v)
			var hg := maxf(field.height_at(pa2.x, pa2.y), field.height_at(pb2.x, pb2.y))
			var gcol := Color(0.10, 0.26, 0.50)
			batch.quad_double("plain", plain, Vector3(pa2.x, hg + 0.08, pa2.y), Vector3(pb2.x, hg + 0.08, pb2.y), Vector3(pb2.x, hg + 2.05, pb2.y), Vector3(pa2.x, hg + 2.05, pa2.y), gcol)
			for yy in [0.12, 1.05, 2.02]:
				batch.beam("metal", metal, Vector3(pa2.x, hg + float(yy), pa2.y), Vector3(pb2.x, hg + float(yy), pb2.y), 0.06, 0.06, Color(0.18, 0.20, 0.24))
			batch.beam("metal", metal, Vector3(pa2.x, hg + 0.14, pa2.y), Vector3(pb2.x, hg + 2.0, pb2.y), 0.05, 0.05, Color(0.18, 0.20, 0.24))
			batch.beam("metal", metal, Vector3(pa2.x, hg + 2.0, pa2.y), Vector3(pb2.x, hg + 0.14, pb2.y), 0.05, 0.05, Color(0.18, 0.20, 0.24))
	else:
		_fence_panel(batch, mats, field, xf, u0 + 0.05, u1 - 0.05, fence_v, true, rng, stats)
	# 侧向围挡（沿 v 方向，在 u0 / u1 处）
	_fence_panel(batch, mats, field, xf, v_lo, v_hi, u0 + 0.06, false, rng, stats)
	_fence_panel(batch, mats, field, xf, v_lo, v_hi, u1 - 0.06, false, rng, stats)

	# ---- 临时公告牌（挂在围挡上，面向街道）
	var board_text := String(BOARD_TEXTS[rng.randi() % BOARD_TEXTS.size()])
	if has_gate:
		var bnode := _board_node(board_text, 2.2, 1.0, rng)
		var toward := CityLayout.perp3(xf) * (-side)
		bnode.transform = Transform3D(Basis.looking_at(-toward, Vector3.UP), CityLayout.to_world3(xf, gate_u - gate_half - 2.6, fence_v - side * 0.10, CityLayout.height_at_local(field, xf, gate_u - 2.6, fence_v) + 1.35))
		sign_parent.add_child(bnode)
	# 人行道边独立小蓝牌（面向来车方向）
	var lnode := _board_node(String(BOARD_TEXTS[(rng.randi() + 2) % BOARD_TEXTS.size()]), 1.05, 0.62, rng)
	var lu := clampf(u1 - 2.0, u0 + 1.0, u1 - 1.0)
	var lv := side * (CityPavingBuilder.SIDEWALK_IN + 0.25)
	var sign_choice: float = -1.0 if rng.randf() < 0.5 else 1.0
	var face_dir: Vector3 = CityLayout.dir3(xf) * sign_choice
	var ly: float = CityLayout.height_at_local(field, xf, lu, lv)
	lnode.transform = Transform3D(Basis.looking_at(-face_dir, Vector3.UP), CityLayout.to_world3(xf, lu, lv, ly + 0.85))
	sign_parent.add_child(lnode)
	_lb(batch, "metal", metal, xf, lu, lv, ly + 0.33, 0.06, 0.06, 0.66, Color(0.32, 0.33, 0.35))
	stats["sites"] = int(stats.get("sites", 0)) + 1

	var ground_at := func(uu: float, vv: float) -> float:
		return CityLayout.height_at_local(field, xf, uu, vv) + 0.06

	# ---- 桩基网格 + 钢筋笼 + 条基（占工地靠内的一块区域）
	var pile_u0 := u0 + 1.8
	var pile_u1 := u1 - 1.8
	var pile_v0 := minf(v_lo, v_hi) + 1.6
	var pile_v1 := maxf(v_lo, v_hi) - 1.4
	if pile_u1 - pile_u0 > 4.0 and pile_v1 - pile_v0 > 2.4:
		var pcols := clampi(int((pile_u1 - pile_u0) / 2.7), 2, 6)
		var prows := clampi(int((pile_v1 - pile_v0) / 2.6), 1, 4)
		var pu_span := (pile_u1 - pile_u0) - 0.8
		var pv_span := (pile_v1 - pile_v0) - 0.6
		for pr in prows:
			for pc in pcols:
				if rng.randf() < 0.12:
					continue
				var pu: float = lerpf(pile_u0 + 0.4, pile_u0 + 0.4 + pu_span, float(pc) / float(maxi(pcols - 1, 1)))
				var pv: float = lerpf(pile_v0 + 0.3, pile_v0 + 0.3 + pv_span, float(pr) / float(maxi(prows - 1, 1)))
				pv += rng.randf_range(-0.14, 0.14)
				pu += rng.randf_range(-0.12, 0.12)
				var gy: float = ground_at.call(pu, pv)
				var ph := rng.randf_range(0.42, 1.15)
				var pc_col := Color(0.74, 0.72, 0.67).lerp(Color(0.52, 0.47, 0.40), rng.randf_range(0.0, 0.55))
				_lb(batch, "concrete", concrete, xf, pu, pv, gy + ph * 0.5 - 0.05, 0.44, 0.44, ph + 0.1, pc_col, rng.randf_range(-0.12, 0.12), 0.7)
				# 外露钢筋束
				var rods := rng.randi_range(4, 6)
				for ri in rods:
					var ang := TAU * float(ri) / float(rods) + rng.randf_range(-0.2, 0.2)
					var ox := cos(ang) * 0.14
					var oz := sin(ang) * 0.14
					var rlen := rng.randf_range(0.45, 0.95)
					batch.beam("metal", metal, CityLayout.to_world3(xf, pu + ox, pv + oz, gy + ph), CityLayout.to_world3(xf, pu + ox + rng.randf_range(-0.04, 0.04), pv + oz + rng.randf_range(-0.04, 0.04), gy + ph + rlen), 0.032, 0.032, Color(0.34, 0.17, 0.10))
				stats["piles"] = int(stats.get("piles", 0)) + 1
			# 每排桩顶的混凝土条基（部分）
			if rng.randf() < 0.55:
				var bv: float = lerpf(pile_v0 + 0.3, pile_v0 + 0.3 + pv_span, float(pr) / float(maxi(prows - 1, 1)))
				var gyb: float = ground_at.call((pile_u0 + pile_u1) * 0.5, bv)
				_lb(batch, "concrete", concrete, xf, (pile_u0 + pile_u1) * 0.5, bv, gyb + 0.62, pu_span + 0.6, 0.34, 0.36, Color(0.72, 0.70, 0.65), 0.0, 0.5)

	# ---- 碎砖 / 混凝土块堆
	var rubble_n := clampi(int(su * depth / 28.0), 8, 26)
	for _i in rubble_n:
		var ru := rng.randf_range(u0 + 1.0, u1 - 1.0)
		var rv := rng.randf_range(minf(v_lo, v_hi) + 0.8, maxf(v_lo, v_hi) - 0.7)
		var gy2: float = ground_at.call(ru, rv)
		var rr := rng.randf_range(0.28, 0.95)
		var rh := rng.randf_range(0.16, 0.52)
		var rcol := Color(0.68, 0.64, 0.57).lerp(Color(0.58, 0.34, 0.24), rng.randf_range(0.0, 0.7)).lerp(Color(0.46, 0.40, 0.32), rng.randf_range(0.0, 0.5))
		_heap(batch, "earth", earth, xf, ru, rv, gy2, rr, rh, rcol, 6)
		# 零散砖块
		var bricks := rng.randi_range(1, 4)
		for _b in bricks:
			var bu := ru + rng.randf_range(-rr, rr) * 1.35
			var bv2 := rv + rng.randf_range(-rr, rr) * 1.0
			if bu < u0 + 0.5 or bu > u1 - 0.5 or bv2 < minf(v_lo, v_hi) + 0.5 or bv2 > maxf(v_lo, v_hi) - 0.5:
				continue
			var gyb2: float = ground_at.call(bu, bv2)
			_lb(batch, "earth", earth, xf, bu, bv2, gyb2 + 0.055, 0.24, 0.12, 0.11, Color(0.60, 0.32, 0.23).lerp(Color(0.70, 0.66, 0.60), rng.randf_range(0.0, 0.5)), rng.randf_range(-1.2, 1.2), 1.0)
		stats["rubble_heaps"] = int(stats.get("rubble_heaps", 0)) + 1

	# ---- 砂堆（1~2 个）
	for _s in rng.randi_range(1, 2):
		var spu := rng.randf_range(u0 + 2.2, u1 - 2.2)
		var spv := rng.randf_range(minf(v_lo, v_hi) + 1.5, maxf(v_lo, v_hi) - 1.4)
		if absf(spv - v_mid) > depth * 0.5:
			continue
		var gy3: float = ground_at.call(spu, spv)
		_heap(batch, "earth", earth, xf, spu, spv, gy3, rng.randf_range(0.85, 1.5), rng.randf_range(0.45, 0.85), Color(0.90, 0.78, 0.55).lerp(Color(0.76, 0.66, 0.48), rng.randf() * 0.5), 9)

	# ---- 砖垛 / 砌块垛
	for _k in rng.randi_range(2, 4):
		var ku := rng.randf_range(u0 + 1.6, u1 - 1.6)
		var kv := rng.randf_range(minf(v_lo, v_hi) + 1.2, maxf(v_lo, v_hi) - 1.2)
		var gy4: float = ground_at.call(ku, kv)
		var byaw := rng.randf_range(-0.35, 0.35)
		_lb(batch, "plain", plain, xf, ku, kv, gy4 + 0.07, 1.06, 0.60, 0.10, Color(0.42, 0.34, 0.24), byaw)
		var layers := rng.randi_range(3, 5)
		for li in layers:
			var off := (0.03 if li % 2 == 0 else -0.03)
			_lb(batch, "earth", earth, xf, ku + off, kv, gy4 + 0.14 + float(li) * 0.155 + 0.07, 0.94, 0.5, 0.15, Color(0.66, 0.34, 0.24).lerp(Color(0.62, 0.58, 0.52), rng.randf_range(0.0, 0.5)), byaw + (0.04 if li % 2 == 0 else -0.03), 1.0)
		stats["brick_stacks"] = int(stats.get("brick_stacks", 0)) + 1

	# ---- 小挖机
	if su >= 9.0 and depth >= 5.5 and rng.randf() < 0.72:
		var eu := lerpf(u0 + 2.6, u1 - 2.6, rng.randf_range(0.25, 0.75))
		var ev := rng.randf_range(minf(v_lo, v_hi) + depth * 0.35, maxf(v_lo, v_hi) - maxf(depth * 0.32, 1.5))
		var ey: float = ground_at.call(eu, ev)
		var eyaw := rng.randf_range(-0.6, 0.6) + (0.0 if rng.randf() < 0.5 else PI)
		_build_excavator(batch, mats, xf, eu, ev, ey, eyaw, rng)
		stats["excavators"] = int(stats.get("excavators", 0)) + 1

	# ---- 工人
	var worker_n := clampi(int(su * depth / 14.0), 4, 12)
	for _w in worker_n:
		var wu := rng.randf_range(u0 + 1.2, u1 - 1.2)
		var wv := rng.randf_range(minf(v_lo, v_hi) + 0.9, maxf(v_lo, v_hi) - 0.8)
		var gyw: float = ground_at.call(wu, wv)
		_worker(batch, mats, xf, wu, wv, gyw, rng)
		stats["workers"] = int(stats.get("workers", 0)) + 1

	# ---- 塔吊（可选，吊臂严格落在区域矩形内）
	if bool(site.get("crane", false)) and su >= 20.0:
		var jib_len := minf(12.5, su - 7.0)
		var mast_u := u0 + 4.0
		var mast_v := lerpf(minf(v_lo, v_hi) + depth * 0.35, maxf(v_lo, v_hi) - depth * 0.35, rng.randf())
		var gyc: float = ground_at.call(mast_u, mast_v)
		var mast_h := rng.randf_range(13.0, 19.0)
		_build_crane(batch, mats, xf, mast_u, mast_v, gyc, mast_h, jib_len, 1.0, rng)
		stats["cranes"] = int(stats.get("cranes", 0)) + 1

	stats["site_area_m2"] = float(stats.get("site_area_m2", 0.0)) + su * depth

static func _build_excavator(batch: CityBatch, mats: Dictionary, xf: Dictionary, eu: float, ev: float, ey: float, eyaw: float, rng: RandomNumberGenerator) -> void:
	var plain: Material = mats["plain"]
	var metal: Material = mats["metal"]
	var glass: Material = mats["glass"]
	var yellow := Color(0.88, 0.62, 0.10).lerp(Color(0.76, 0.50, 0.12), rng.randf_range(0.0, 0.5))
	var dark := Color(0.14, 0.14, 0.15)
	var rust := Color(0.30, 0.20, 0.14)
	var base_yaw := CityLayout.basis_yaw(xf) * Basis(Vector3.UP, eyaw)
	var origin := CityLayout.to_world3(xf, eu, ev, ey)
	var local := func(dx: float, dy: float, dz: float) -> Vector3:
		return origin + base_yaw * Vector3(dx, dy, dz)
	# 履带
	for sx in [-1.0, 1.0]:
		batch.box("plain", plain, local.call(0.0, 0.28, float(sx) * 0.72), Vector3(2.55, 0.42, 0.36), base_yaw, dark)
		batch.box("metal", metal, local.call(0.0, 0.50, float(sx) * 0.72), Vector3(2.1, 0.07, 0.30), base_yaw, rust)
	# 底盘与机身
	batch.box("plain", plain, local.call(0.0, 0.62, 0.0), Vector3(1.9, 0.22, 1.25), base_yaw, dark.lerp(yellow, 0.15))
	batch.box("plain", plain, local.call(0.0, 1.08, 0.0), Vector3(2.2, 0.74, 1.5), base_yaw, yellow)
	batch.box("plain", plain, local.call(-0.25, 1.08, 0.0), Vector3(1.1, 0.60, 1.54), base_yaw, yellow.darkened(0.08))
	# 驾驶室
	batch.box("plain", plain, local.call(0.62, 1.94, 0.36), Vector3(0.92, 1.02, 0.84), base_yaw, yellow.darkened(0.04))
	batch.box("glass", glass, local.call(0.62, 1.98, 0.80), Vector3(0.78, 0.78, 0.05), base_yaw, Color(0.55, 0.68, 0.74))
	batch.box("glass", glass, local.call(1.09, 1.98, 0.36), Vector3(0.05, 0.74, 0.68), base_yaw, Color(0.55, 0.68, 0.74))
	# 动臂 + 斗杆 + 铲斗
	var boom_a: Vector3 = local.call(1.10, 1.46, 0.0)
	var boom_b: Vector3 = local.call(2.55, 2.85, 0.0)
	var arm_c: Vector3 = local.call(3.35, 1.20, 0.0)
	batch.beam("plain", plain, boom_a, boom_b, 0.24, 0.32, yellow, 1.0)
	batch.beam("plain", plain, boom_b, arm_c, 0.20, 0.24, yellow.darkened(0.06), 1.0)
	batch.beam("plain", plain, boom_a.lerp(boom_b, 0.45) + base_yaw * Vector3(0.0, 0.25, 0.0), boom_b + base_yaw * Vector3(0.0, -0.05, 0.0), 0.07, 0.07, metal_color(), 1.0)
	batch.box("plain", plain, arm_c + base_yaw * Vector3(0.10, -0.30, 0.0), Vector3(0.55, 0.50, 0.74), base_yaw * Basis(Vector3.FORWARD, 0.3), dark.lerp(rust, 0.4))

static func metal_color() -> Color:
	return Color(0.32, 0.33, 0.34)

static func _build_crane(batch: CityBatch, mats: Dictionary, xf: Dictionary, mu: float, mv: float, gy: float, mast_h: float, jib_len: float, jib_dir: float, rng: RandomNumberGenerator) -> void:
	var plain: Material = mats["plain"]
	var metal: Material = mats["metal"]
	var concrete: Material = mats["concrete"]
	var yellow := Color(0.86, 0.62, 0.10).lerp(Color(0.72, 0.46, 0.10), rng.randf_range(0.0, 0.5))
	var dark := Color(0.20, 0.20, 0.20)
	var yaw_b := CityLayout.basis_yaw(xf)
	var origin := CityLayout.to_world3(xf, mu, mv, gy)
	var loc := func(x: float, y: float, z: float) -> Vector3:
		return origin + yaw_b * Vector3(x, y, z)
	# 基础
	batch.box("concrete", concrete, loc.call(0.0, 0.22, 0.0), Vector3(2.8, 0.5, 2.8), yaw_b, Color(0.70, 0.68, 0.63), 0.5)
	# 标准节立柱：四根主弦 + 横撑 + 斜撑
	var half := 0.42
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			batch.beam("plain", plain, loc.call(float(sx) * half, 0.45, float(sz) * half), loc.call(float(sx) * half, mast_h, float(sz) * half), 0.085, 0.085, yellow, 1.0)
	var levels := int(mast_h / 1.5)
	for li in levels:
		var y0 := 0.5 + float(li) * 1.5
		var y1 := minf(y0 + 1.5, mast_h)
		batch.beam("plain", plain, loc.call(-half, y1, half), loc.call(half, y1, half), 0.055, 0.055, yellow.darkened(0.08), 1.0)
		batch.beam("plain", plain, loc.call(-half, y1, -half), loc.call(half, y1, -half), 0.055, 0.055, yellow.darkened(0.08), 1.0)
		batch.beam("plain", plain, loc.call(half, y1, -half), loc.call(half, y1, half), 0.055, 0.055, yellow.darkened(0.08), 1.0)
		batch.beam("plain", plain, loc.call(-half, y1, -half), loc.call(-half, y1, half), 0.055, 0.055, yellow.darkened(0.08), 1.0)
		if li % 2 == 0:
			batch.beam("plain", plain, loc.call(-half, y0, half), loc.call(half, y1, half), 0.045, 0.045, yellow.darkened(0.15), 1.0)
	# 回转支承与司机室
	batch.box("plain", plain, loc.call(0.0, mast_h + 0.18, 0.0), Vector3(1.15, 0.34, 1.15), yaw_b, dark)
	batch.box("plain", plain, loc.call(0.55, mast_h + 0.78, 0.55), Vector3(0.92, 0.92, 0.86), yaw_b, yellow)
	batch.box("metal", metal, loc.call(0.55, mast_h + 0.85, 0.99), Vector3(0.72, 0.62, 0.05), yaw_b, Color(0.48, 0.56, 0.60))
	# 起重臂（沿 u 方向，落在区域内）
	var jy := mast_h + 0.72
	var jx0 := 0.0
	var jx1 := jib_len * jib_dir
	var top_h := 1.15
	var apex: Vector3 = loc.call(0.0, mast_h + 2.9, 0.0)
	# 塔帽
	batch.beam("plain", plain, loc.call(-0.36, mast_h + 0.35, 0.0), apex, 0.085, 0.085, yellow, 1.0)
	batch.beam("plain", plain, loc.call(0.36, mast_h + 0.35, 0.0), apex, 0.085, 0.085, yellow, 1.0)
	for sgn in [-1.0, 1.0]:
		var sidez := float(sgn) * 0.42
		batch.beam("plain", plain, loc.call(jx0, jy, sidez), loc.call(jx1, jy, sidez), 0.09, 0.09, yellow, 1.0)
		batch.beam("plain", plain, loc.call(jx0, jy + top_h, sidez), loc.call(jx1, jy + top_h, sidez), 0.075, 0.075, yellow, 1.0)
		# 腹杆
		var bays := maxi(4, int(absf(jx1 - jx0) / 1.6))
		for bi in bays:
			var xa := lerpf(jx0, jx1, float(bi) / float(bays))
			var xb := lerpf(jx0, jx1, float(bi + 1) / float(bays))
			if bi % 2 == 0:
				batch.beam("plain", plain, loc.call(xa, jy, sidez), loc.call(xb, jy + top_h, sidez), 0.045, 0.045, yellow.darkened(0.12), 1.0)
			else:
				batch.beam("plain", plain, loc.call(xa, jy + top_h, sidez), loc.call(xb, jy, sidez), 0.045, 0.045, yellow.darkened(0.12), 1.0)
	# 拉杆
	batch.beam("metal", metal, apex, loc.call(jx1 * 0.86, jy + top_h, 0.0), 0.03, 0.03, dark)
	batch.beam("metal", metal, apex, loc.call(-3.4, jy + 0.35, 0.0), 0.03, 0.03, dark)
	# 平衡臂 + 配重
	batch.beam("plain", plain, loc.call(0.0, jy, 0.0), loc.call(-3.8, jy, 0.0), 0.42, 0.22, yellow.darkened(0.06), 1.0)
	batch.box("concrete", concrete, loc.call(-3.4, jy - 0.18, 0.0), Vector3(1.15, 0.85, 1.15), yaw_b, Color(0.62, 0.60, 0.56), 0.5)
	# 小车、吊索与吊钩
	var trolley_x := jx1 * rng.randf_range(0.45, 0.85)
	batch.box("plain", plain, loc.call(trolley_x, jy + 0.08, 0.0), Vector3(0.7, 0.22, 0.85), yaw_b, dark)
	var drop := rng.randf_range(4.5, minf(9.0, jy - 1.5))
	var hook_y := jy - drop
	batch.beam("metal", metal, loc.call(trolley_x, jy, 0.0), loc.call(trolley_x, hook_y, 0.0), 0.035, 0.035, Color(0.22, 0.22, 0.22))
	batch.box("plain", plain, loc.call(trolley_x, hook_y - 0.25, 0.0), Vector3(0.42, 0.42, 0.34), yaw_b, yellow.darkened(0.2))
