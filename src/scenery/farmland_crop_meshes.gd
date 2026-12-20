class_name FarmlandCropMeshes
extends RefCounted
## 按作物 archetype 生成低面数但可近看的写实植株网格（非水密，适合 MultiMesh）。
## UV.y = 根部 0 → 顶端 1，用于风摆与积雪；UV2.x = 部件类型：
## 0 叶片/植株、1 花、2 穗/荚/果实、3 茎秆/支架、4 枯叶、5 菜心/叶柄、6 荷叶、7 花梗、8 荷花、9 花心。

const Catalog = preload("res://src/scenery/farmland_catalog.gd")

static func build(crop: Dictionary, lod: int = 0) -> ArrayMesh:
	var b := B.new()
	b.detail = clampi(lod, 0, 2)
	var arch := String(crop.get("archetype", "cereal"))
	var g: Dictionary = crop.get("geom", {})
	var g_c: Color = Catalog.color3(crop.get("leaf"), Color(0.25, 0.47, 0.16))
	var f_c: Color = Catalog.color3(crop.get("fruit_color"), Color(0.8, 0.68, 0.3))
	var fl_c: Color = Catalog.color3(crop.get("flower"), Color(0.95, 0.8, 0.15))
	match arch:
		"cereal": _cereal(b, crop, g)
		"rice": _rice(b, crop, g)
		"rapeseed": _rapeseed(b, crop, g)
		"corn": _corn(b, crop, g)
		"sorghum": _sorghum(b, crop, g)
		"sugarcane": _sugarcane(b, crop, g)
		"broadleaf": _broadleaf(b, crop, g, g_c, f_c)
		"bush": _bush(b, crop, g, g_c, f_c)
		"legume": _legume(b, crop, g, g_c, f_c)
		"potato": _potato(b, crop, g)
		"sweetpotato": _sweetpotato(b, crop, g)
		"root": _root(b, crop, g, g_c, f_c)
		"allium": _allium(b, crop, g, g_c, f_c)
		"vine": _vine(b, crop, g, g_c, f_c, fl_c)
		"taro": _taro(b, crop, g, g_c, f_c)
		"lotus": _lotus(b, crop, g, g_c, f_c, fl_c)
		_: _cereal(b, crop, g)
	return b.commit()

static func _rng(crop: Dictionary) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = int(hash(String(crop.get("id", "crop"))) & 0x7fffffff) + 91
	return r

static func _cereal(b: B, crop: Dictionary, g: Dictionary) -> void:
	var rng := _rng(crop)
	var h := float(crop.get("height", 0.9))
	var gc: Color = Catalog.color3(crop.get("leaf"))
	var fc: Color = Catalog.color3(crop.get("fruit_color"))
	var blades := int(g.get("blades", 11))
	for i in b.n(blades):
		var yaw := rng.randf() * TAU
		var base := Vector3(rng.randf_range(-0.06, 0.06), 0.0, rng.randf_range(-0.06, 0.06))
		var dir := Vector3(cos(yaw), 0.0, sin(yaw))
		b.blade(base, dir, h * rng.randf_range(0.78, 1.08), float(g.get("blade_width", 0.032)) * rng.randf_range(0.85, 1.15), float(g.get("lean", 0.4)), gc, 0, 4)
	var ears := int(g.get("ears", 6))
	for i in b.n(ears):
		var yaw := TAU * (float(i) / float(maxi(ears, 1))) + rng.randf_range(-0.3, 0.3)
		var dir := Vector3(cos(yaw), 0.0, sin(yaw))
		var top := Vector3(rng.randf_range(-0.06, 0.06), h * rng.randf_range(0.84, 0.98), rng.randf_range(-0.06, 0.06))
		b.ear(top, yaw, rng.randf_range(0.14, 0.20), float(g.get("blade_width", 0.032)) * rng.randf_range(1.4, 1.95), fc, 2, 3, 0.03, float(g.get("awn", 0.0)))
		if float(g.get("plume", 0.0)) > 0.0:
			b.sphere(top + dir * 0.07 + Vector3(0, 0.09, 0), float(g.get("plume", 0.2)) * 0.32, fc, 2, Vector3(0.85, 1.7, 0.85), 4, 6)

static func _rice(b: B, crop: Dictionary, g: Dictionary) -> void:
	## 一蔸稻丛：多分蘖细长叶片从蔸心向四周披垂 + 穗顶弯垂的金色稻穗。
	var rng := _rng(crop)
	var h := float(crop.get("height", 0.96))
	var gc: Color = Catalog.color3(crop.get("leaf"))
	var gc2: Color = gc.darkened(0.12)
	var fc: Color = Catalog.color3(crop.get("fruit_color"))
	var blades := int(g.get("blades", 26))
	for i in b.n(blades):
		var yaw := TAU * float(i) / float(maxi(blades, 1)) + rng.randf_range(-0.32, 0.32)
		var dir := Vector3(cos(yaw), 0.0, sin(yaw))
		var rad := rng.randf_range(0.012, 0.115)
		var base := dir * rad + Vector3(rng.randf_range(-0.02, 0.02), 0.0, rng.randf_range(-0.02, 0.02))
		var lean := rng.randf_range(0.24, 0.72) * (0.62 + 0.65 * rad / 0.115)
		var bh := h * rng.randf_range(0.72, 1.16)
		var bw := rng.randf_range(0.011, 0.017)
		b.blade(base, dir, bh, bw, lean, gc if (i % 3) != 0 else gc2, 0, 4)
	var panicles := int(g.get("panicles", 10))
	for i in b.n(panicles):
		var yaw := TAU * float(i) / float(maxi(panicles, 1)) + rng.randf_range(-0.28, 0.28)
		var dir := Vector3(cos(yaw), 0.0, sin(yaw))
		var rad := rng.randf_range(0.015, 0.085)
		var base := dir * rad + Vector3(0.0, h * rng.randf_range(0.58, 0.80), 0.0)
		b.droop_head(base, yaw, rng.randf_range(0.17, 0.25), rng.randf_range(0.030, 0.040), fc, 2, 4, rng.randf_range(0.72, 1.02))

static func _rapeseed(b: B, crop: Dictionary, g: Dictionary) -> void:
	var rng := _rng(crop)
	var h := float(g.get("height", 1.42))
	var gc: Color = Catalog.color3(crop.get("leaf"))
	var fc: Color = Catalog.color3(crop.get("fruit_color"))
	var flc: Color = Catalog.color3(crop.get("flower"))
	b.tube([Vector3.ZERO, Vector3(0, h * 0.40, 0), Vector3(0.015, h * 0.78, -0.01)], 0.022, gc.darkened(0.12), 3, 5)
	for i in b.n(10):
		var yaw := TAU * float(i) / 10.0 + rng.randf_range(-0.25, 0.25)
		b.leaf(Vector3(rng.randf_range(-0.04, 0.04), 0.02 + float(i % 3) * 0.04, rng.randf_range(-0.04, 0.04)), yaw, rng.randf_range(0.30, 0.47), rng.randf_range(0.15, 0.23), rng.randf_range(0.15, 0.30), 0.07, gc, 0, 4)
	var branches := int(g.get("branches", 5))
	for i in b.n(branches):
		var yaw := TAU * float(i) / float(branches) + rng.randf_range(-0.28, 0.28)
		var dir := Vector3(cos(yaw), 0.0, sin(yaw))
		var start := Vector3(rng.randf_range(-0.025, 0.025), h * rng.randf_range(0.18, 0.42), rng.randf_range(-0.025, 0.025))
		var reach := rng.randf_range(0.25, 0.40)
		var top := start + dir * reach + Vector3(0, h * rng.randf_range(0.50, 0.62), 0)
		var midp := start.lerp(top, 0.55) + dir * 0.06
		b.tube([start, midp, top], 0.012, gc.darkened(0.10), 3, 4)
		for k in b.n(3):
			var lx := float(k + 1) / 4.0
			var lp := start.lerp(top, lx)
			b.leaf(lp, yaw + (0.9 if k % 2 == 0 else -0.9), rng.randf_range(0.16, 0.25), rng.randf_range(0.075, 0.11), rng.randf_range(0.04, 0.10), 0.035, gc, 0, 3)
		# 花：顶端密集十字/小球花簇（春季显花）
		for k in b.n(7):
			var off := Vector3(rng.randf_range(-0.10, 0.10), rng.randf_range(-0.05, 0.20), rng.randf_range(-0.10, 0.10))
			b.sphere(top + off, rng.randf_range(0.034, 0.056), flc, 1, Vector3(1.0, 0.62, 1.0), 3, 6)
		# 角果：花谢后沿枝顶长出细长荚果
		for k in b.n(4):
			var pyaw := yaw + (float(k) - 1.5) * 0.34
			var pbase := top + dir * rng.randf_range(-0.05, 0.08) - Vector3(0, 0.10, 0)
			b.ear(pbase, pyaw + PI * 0.5, rng.randf_range(0.11, 0.17), 0.024, fc, 2, 2, 0.0)

static func _corn(b: B, crop: Dictionary, g: Dictionary) -> void:
	var rng := _rng(crop)
	var h := float(crop.get("height", 2.25))
	var gc: Color = Catalog.color3(crop.get("leaf"))
	var fc: Color = Catalog.color3(crop.get("fruit_color"))
	b.tube([Vector3.ZERO, Vector3(0.025, h * 0.5, 0), Vector3(-0.01, h * 0.92, 0.02)], 0.036, gc.darkened(0.25), 3, 6)
	var leaves := int(g.get("leaves", 9))
	for i in b.n(leaves):
		var y := h * (0.14 + 0.78 * float(i) / float(maxi(b.n(leaves) - 1, 1)))
		var yaw := float(i) * 2.4 + rng.randf_range(-0.2, 0.2)
		b.leaf(Vector3(0.0, y, 0.0), yaw, rng.randf_range(0.66, 0.94), rng.randf_range(0.10, 0.15), rng.randf_range(0.12, 0.34), 0.05, gc, 0, 5)
	for i in b.n(int(g.get("ears", 2))):
		var yaw := 0.8 + float(i) * PI + rng.randf_range(-0.25, 0.25)
		var dir := Vector3(cos(yaw), 0, sin(yaw))
		var base := Vector3(dir.x * 0.06, h * rng.randf_range(0.44, 0.58), dir.z * 0.06)
		b.ear(base, yaw, 0.25, 0.085, fc, 2, 3, 0.12)
		b.leaf(base, yaw, 0.30, 0.06, 0.02, 0.05, gc.lightened(0.06), 0, 3)
	# 雄穗
	b.sphere(Vector3(-0.01, h * 0.95, 0.02), 0.045, fc, 1, Vector3(0.7, 2.3, 0.7), 3, 5)
	for i in b.n(4):
		var ya := float(i) * 1.55
		b.ear(Vector3(-0.01, h * 0.93, 0.02), ya, 0.20, 0.035, fc, 1, 2, 0.28)

static func _sorghum(b: B, crop: Dictionary, g: Dictionary) -> void:
	var rng := _rng(crop)
	var h := float(crop.get("height", 2.0))
	var gc: Color = Catalog.color3(crop.get("leaf"))
	var fc: Color = Catalog.color3(crop.get("fruit_color"))
	b.tube([Vector3.ZERO, Vector3(0.02, h * 0.5, 0), Vector3(0, h * 0.88, 0.015)], 0.032, gc.darkened(0.22), 3, 5)
	for i in b.n(int(g.get("leaves", 8))):
		var y := h * (0.16 + 0.72 * float(i) / float(maxi(int(g.get("leaves", 8)) - 1, 1)))
		b.leaf(Vector3(0, y, 0), float(i) * 2.5 + rng.randf(), rng.randf_range(0.56, 0.78), rng.randf_range(0.06, 0.09), rng.randf_range(0.08, 0.20), 0.05, gc, 0, 4)
	for i in b.n(int(g.get("panicles", 5))):
		var ya := TAU * float(i) / 5.0
		b.ear(Vector3(0, h * 0.86, 0), ya, 0.25, 0.065, fc, 2, 3, 0.35)
	b.sphere(Vector3(0, h * 0.90, 0.015), 0.085, fc, 2, Vector3(0.80, 1.35, 0.80), 4, 7)

static func _sugarcane(b: B, crop: Dictionary, g: Dictionary) -> void:
	var rng := _rng(crop)
	var h := float(g.get("height", 2.25))
	var gc: Color = Catalog.color3(crop.get("leaf"))
	var stalks := int(g.get("stalks", 6))
	for i in b.n(stalks):
		var yaw := TAU * float(i) / float(stalks) + rng.randf_range(-0.25, 0.25)
		var base := Vector3(cos(yaw), 0, sin(yaw)) * rng.randf_range(0.05, 0.22)
		var dir := Vector3(cos(yaw), 0, sin(yaw))
		var top := base + dir * rng.randf_range(0.05, 0.18) + Vector3(0, h * rng.randf_range(0.84, 1.05), 0)
		b.tube([base, base.lerp(top, 0.45) + dir * 0.04, top], 0.026, gc.lerp(Color(0.54, 0.40, 0.22), 0.55), 3, 6)
		for k in b.n(int(g.get("leaves", 7))):
			var p := base.lerp(top, 0.34 + 0.56 * float(k) / 6.0)
			b.leaf(p, yaw + float(k) * 2.2 + rng.randf(), rng.randf_range(0.62, 0.90), rng.randf_range(0.06, 0.095), rng.randf_range(0.14, 0.24), 0.05, gc, 0, 5)

static func _broadleaf(b: B, crop: Dictionary, g: Dictionary, gc: Color, _fc: Color) -> void:
	var rng := _rng(crop)
	var leaves := int(g.get("leaves", 14))
	var llen := float(g.get("len", 0.42))
	var ww := float(g.get("width", 0.28))
	var rise := float(g.get("rise", 0.45))
	var cup := float(g.get("cup", 0.14))
	for i in b.n(leaves):
		var yaw := float(i) * 2.399963 + rng.randf_range(-0.22, 0.22)
		var ring := float(i) / float(maxi(leaves, 1))
		var base := Vector3(cos(yaw), 0, sin(yaw)) * rng.randf_range(0.015, 0.07)
		var lr := rise * lerpf(0.55, 1.25, ring) * rng.randf_range(0.88, 1.1)
		var ll := llen * lerpf(1.15, 0.72, ring) * rng.randf_range(0.88, 1.10)
		b.leaf(base, yaw, ll, ww * lerpf(1.08, 0.75, ring), lr, cup * lerpf(0.75, 1.2, ring), gc, 0, 5)
	if int(g.get("core", 0)) != 0:
		var cr := float(g.get("core_r", 0.15))
		var ch := float(g.get("core_h", 0.20))
		b.sphere(Vector3(0, ch + cr * 0.35, 0), cr, gc.lerp(Color(0.78, 0.80, 0.52), 0.42), 5, Vector3(1.0, maxf(ch / maxf(cr, 0.01), 0.65), 1.0), 5, 9)
		for i in b.n(5):
			var ya := float(i) * 2.399 + rng.randf()
			b.leaf(Vector3(cos(ya), 0, sin(ya)) * 0.025 + Vector3(0, ch * 0.25, 0), ya, llen * 0.68, ww * 0.66, ch * 1.15, cup * 1.1, gc.lightened(0.04), 0, 4)

static func _bush(b: B, crop: Dictionary, g: Dictionary, gc: Color, fc: Color) -> void:
	var rng := _rng(crop)
	var h := float(g.get("height", crop.get("height", 0.9)))
	b.tube([Vector3.ZERO, Vector3(0.02, h * 0.45, 0), Vector3(-0.02, h * 0.78, 0.01)], 0.028, gc.darkened(0.28), 3, 5)
	for i in b.n(5):
		var ya := TAU * float(i) / 5.0 + rng.randf_range(-0.3, 0.3)
		var dir := Vector3(cos(ya), 0, sin(ya))
		var base := Vector3(0, h * rng.randf_range(0.22, 0.5), 0)
		var top := base + dir * rng.randf_range(0.22, 0.38) + Vector3(0, h * rng.randf_range(0.24, 0.40), 0)
		b.tube([base, top], 0.015, gc.darkened(0.22), 3, 4)
	var leaves := int(g.get("leaves", 32))
	var llen := float(g.get("leaf_len", 0.15))
	var lw := float(g.get("leaf_w", 0.10))
	for i in b.n(leaves):
		var y := h * rng.randf_range(0.20, 0.96)
		var ya := rng.randf() * TAU
		var rad := rng.randf_range(0.05, 0.34) * (0.55 + 0.55 * (1.0 - y / maxf(h, 0.1)))
		var p := Vector3(cos(ya) * rad, y, sin(ya) * rad)
		b.leaf(p, ya + rng.randf_range(-0.7, 0.7), llen * rng.randf_range(0.75, 1.2), lw * rng.randf_range(0.75, 1.15), rng.randf_range(0.02, 0.11), 0.028, gc, 0, 3)
	var fruits := int(g.get("fruits", 0))
	var fr := float(g.get("fruit_r", 0.05))
	var fshape := int(g.get("fruit_shape", 0))
	for i in b.n(fruits):
		var ya := TAU * float(i) / float(maxi(fruits, 1)) + rng.randf_range(-0.35, 0.35)
		var y := h * rng.randf_range(0.25, 0.78)
		var rad := rng.randf_range(0.14, 0.31)
		var p := Vector3(cos(ya) * rad, y, sin(ya) * rad)
		var sc := Vector3(1.0, 1.0, 1.0)
		if fshape == 2:
			sc = Vector3(0.72, 1.55, 0.72)
		elif fshape == 1:
			sc = Vector3(1.0, 0.92, 1.0)
		b.sphere(p, fr * rng.randf_range(0.85, 1.18), fc, 2, sc, 4, 7)
	if String(crop.get("id", "")) == "cotton":
		for i in b.n(5):
			var ya2 := rng.randf() * TAU
			b.sphere(Vector3(cos(ya2) * 0.22, h * rng.randf_range(0.36, 0.68), sin(ya2) * 0.22), 0.07, fc, 2, Vector3(1, 0.95, 1), 4, 7)

static func _legume(b: B, crop: Dictionary, g: Dictionary, gc: Color, fc: Color) -> void:
	var rng := _rng(crop)
	var h := float(g.get("height", 0.6))
	for i in b.n(4):
		var ya := TAU * float(i) / 4.0 + rng.randf()
		var dir := Vector3(cos(ya), 0, sin(ya))
		var top := dir * rng.randf_range(0.08, 0.15) + Vector3(0, h * rng.randf_range(0.70, 0.95), 0)
		b.tube([dir * 0.02, top], 0.014, gc.darkened(0.18), 3, 4)
	var leaves := int(g.get("leaves", 30))
	var ll := float(g.get("leaf_len", 0.12))
	var lw := float(g.get("leaf_w", 0.075))
	for i in b.n(leaves):
		var ya := rng.randf() * TAU
		var y := rng.randf_range(0.12, h * 0.95)
		var p := Vector3(cos(ya) * rng.randf_range(0.03, 0.19), y, sin(ya) * rng.randf_range(0.03, 0.19))
		if String(crop.get("id", "")) == "peanut":
			b.leaf(p, ya + rng.randf_range(-0.5, 0.5), ll * rng.randf_range(0.8, 1.2), lw, 0.025, 0.025, gc, 0, 2)
		else:
			for k in b.n(3):
				b.leaf(p, ya + float(k) * TAU / 3.0 + rng.randf_range(-0.2, 0.2), ll * rng.randf_range(0.8, 1.15), lw, 0.045, 0.025, gc, 0, 2)
	for i in b.n(int(g.get("pods", 0))):
		var ya := rng.randf() * TAU
		var p := Vector3(cos(ya) * rng.randf_range(0.09, 0.22), rng.randf_range(0.18, h * 0.72), sin(ya) * rng.randf_range(0.09, 0.22))
		b.sphere(p, float(g.get("fruit_r", 0.02)), fc, 2, Vector3(1.0, 2.5, 0.8), 3, 5)
	for i in b.n(5):
		var ya := rng.randf() * TAU
		b.sphere(Vector3(cos(ya) * 0.17, h * rng.randf_range(0.35, 0.75), sin(ya) * 0.17), 0.028, Catalog.color3(crop.get("flower")), 1, Vector3.ONE, 3, 6)

static func _potato(b: B, crop: Dictionary, g: Dictionary) -> void:
	var rng := _rng(crop)
	var h := float(g.get("height", 0.56))
	var gc: Color = Catalog.color3(crop.get("leaf"))
	for i in b.n(5):
		var ya := TAU * float(i) / 5.0 + rng.randf()
		var base := Vector3(cos(ya), 0, sin(ya)) * 0.05
		var top := base + Vector3(cos(ya) * 0.10, h * rng.randf_range(0.6, 0.9), sin(ya) * 0.10)
		b.tube([base, top], 0.015, gc.darkened(0.2), 3, 4)
	for i in b.n(int(g.get("leaves", 30))):
		var ya := rng.randf() * TAU
		var y := rng.randf_range(0.10, h * 0.95)
		var p := Vector3(cos(ya) * rng.randf_range(0.04, 0.25), y, sin(ya) * rng.randf_range(0.04, 0.25))
		b.leaf(p, ya + rng.randf_range(-0.6, 0.6), rng.randf_range(0.10, 0.16), rng.randf_range(0.06, 0.09), rng.randf_range(0.02, 0.07), 0.025, gc, 0, 3)
	var fc: Color = Catalog.color3(crop.get("flower"), Color(0.85, 0.82, 0.92))
	for i in b.n(int(g.get("flowers", 7))):
		var ya := rng.randf() * TAU
		b.sphere(Vector3(cos(ya) * 0.20, h * rng.randf_range(0.46, 0.86), sin(ya) * 0.20), 0.036, fc, 1, Vector3(1.0, 0.75, 1.0), 3, 6)

static func _sweetpotato(b: B, crop: Dictionary, g: Dictionary) -> void:
	var rng := _rng(crop)
	var gc: Color = Catalog.color3(crop.get("leaf"))
	for i in b.n(int(g.get("vines", 6))):
		var ya := TAU * float(i) / float(maxi(int(g.get("vines", 6)), 1)) + rng.randf_range(-0.25, 0.25)
		var dir := Vector3(cos(ya), 0, sin(ya))
		var pts: Array = []
		for k in b.n(5):
			var t := float(k) / 4.0
			pts.append(dir * (0.62 * t) + Vector3(-dir.z, 0, dir.x) * sin(t * 5.0 + i) * 0.055 + Vector3(0, 0.025, 0))
		b.tube(pts, 0.012, gc.darkened(0.12), 3, 4)
		for k in b.n(int(g.get("leaves", 9))):
			var t := 0.12 + 0.86 * float(k) / float(maxi(int(g.get("leaves", 9)) - 1, 1))
			var p: Vector3 = dir * (0.62 * t) + Vector3(0, 0.07 + rng.randf() * 0.12, 0)
			b.leaf(p, ya + rng.randf_range(-1.0, 1.0), rng.randf_range(0.10, 0.16), rng.randf_range(0.08, 0.12), rng.randf_range(0.03, 0.08), 0.025, gc, 0, 3)
	for i in b.n(3):
		var ya := rng.randf() * TAU
		b.sphere(Vector3(cos(ya) * 0.16, 0.075, sin(ya) * 0.16), 0.065, Catalog.color3(crop.get("fruit_color")), 2, Vector3(1.6, 0.72, 0.95), 4, 7)

static func _root(b: B, crop: Dictionary, g: Dictionary, gc: Color, fc: Color) -> void:
	var rng := _rng(crop)
	var rr := float(g.get("root_r", 0.07))
	var rh := float(g.get("root_h", 0.09))
	b.sphere(Vector3(0, rh * 0.42, 0), rr, fc, 2, Vector3(1.0, maxf(rh / maxf(rr, 0.01), 0.65), 1.0), 4, 8)
	for i in b.n(int(g.get("leaves", 10))):
		var ya := float(i) * 2.39996 + rng.randf_range(-0.25, 0.25)
		b.leaf(Vector3(cos(ya), 0, sin(ya)) * rr * 0.55 + Vector3(0, rh * 0.65, 0), ya, float(g.get("len", 0.3)) * rng.randf_range(0.78, 1.15), float(g.get("width", 0.1)) * rng.randf_range(0.80, 1.12), float(g.get("rise", 0.6)) * rng.randf_range(0.78, 1.12), 0.035, gc, 0, 4)

static func _allium(b: B, crop: Dictionary, g: Dictionary, gc: Color, fc: Color) -> void:
	var rng := _rng(crop)
	var h := float(g.get("height", crop.get("height", 0.45)))
	if int(g.get("bulb", 1)) != 0:
		var br := float(g.get("radius", 0.06))
		b.sphere(Vector3(0, br * 0.45, 0), br, fc, 2, Vector3(1.0, 0.82, 1.0), 4, 8)
		b.leaf(Vector3(0, br * 0.8, 0), 0.0, 0.09, 0.03, 0.07, 0.01, fc.lightened(0.08), 5, 2)
	for i in b.n(int(g.get("blades", 7))):
		var ya := TAU * float(i) / float(maxi(int(g.get("blades", 7)), 1)) + rng.randf_range(-0.3, 0.3)
		var dir := Vector3(cos(ya), 0, sin(ya))
		b.blade(dir * 0.015, dir, h * rng.randf_range(0.72, 1.06), float(g.get("blade_w", 0.025)), rng.randf_range(0.18, 0.36), gc, 0, 4)

static func _vine(b: B, crop: Dictionary, g: Dictionary, gc: Color, fc: Color, flc: Color) -> void:
	var rng := _rng(crop)
	var trellis := int(g.get("trellis", 0)) != 0
	var h := float(g.get("height", 1.2))
	var leaves := int(g.get("leaves", 26))
	var ll := float(g.get("leaf_len", 0.2))
	var lw := float(g.get("leaf_w", 0.18))
	if trellis:
		b.tube([Vector3.ZERO, Vector3(0, h * 0.55, 0), Vector3(0.03, h, 0)], 0.026, gc.darkened(0.36), 3, 4)
		for i in b.n(leaves):
			var y := h * rng.randf_range(0.12, 1.02)
			var ya := rng.randf() * TAU
			var rad := rng.randf_range(0.04, 0.32)
			b.leaf(Vector3(cos(ya) * rad, y, sin(ya) * rad), ya, ll * rng.randf_range(0.78, 1.18), lw * rng.randf_range(0.78, 1.15), rng.randf_range(0.04, 0.16), 0.045, gc, 0, 3)
		for i in b.n(int(g.get("fruits", 6))):
			var ya := TAU * float(i) / float(maxi(int(g.get("fruits", 6)), 1)) + rng.randf_range(-0.3, 0.3)
			var p := Vector3(cos(ya) * rng.randf_range(0.13, 0.27), h * rng.randf_range(0.30, 0.78), sin(ya) * rng.randf_range(0.13, 0.27))
			var fl := float(g.get("fruit_len", 0.25))
			b.sphere(p, float(g.get("fruit_r", 0.036)), fc, 2, Vector3(1.0, fl / maxf(float(g.get("fruit_r", 0.036)) * 2.0, 0.01), 1.0), 4, 6)
		for i in b.n(6):
			var ya := rng.randf() * TAU
			b.sphere(Vector3(cos(ya) * 0.24, h * rng.randf_range(0.25, 0.8), sin(ya) * 0.24), 0.038, flc, 1, Vector3(1, 0.6, 1), 3, 6)
	else:
		var vines := 5
		for i in b.n(vines):
			var ya := TAU * float(i) / float(vines) + rng.randf_range(-0.25, 0.25)
			var dir := Vector3(cos(ya), 0, sin(ya))
			var pts: Array = []
			for k in b.n(5):
				var t := float(k) / 4.0
				pts.append(dir * (0.72 * t) + Vector3(-dir.z, 0, dir.x) * sin(t * 4.4 + i * 1.7) * 0.08 + Vector3(0, 0.035 + 0.035 * sin(t * 3.1 + i), 0))
			b.tube(pts, 0.016, gc.darkened(0.18), 3, 4)
		for i in b.n(leaves):
			var ya := rng.randf() * TAU
			var rad := rng.randf_range(0.08, 0.68)
			var p := Vector3(cos(ya) * rad, rng.randf_range(0.10, 0.24), sin(ya) * rad)
			b.leaf(p, ya + rng.randf_range(-0.7, 0.7), ll * rng.randf_range(0.78, 1.18), lw * rng.randf_range(0.78, 1.15), rng.randf_range(0.06, 0.17), 0.055, gc, 0, 4)
		for i in b.n(int(g.get("fruits", 3))):
			var ya := TAU * float(i) / float(maxi(int(g.get("fruits", 3)), 1)) + rng.randf_range(-0.3, 0.3)
			var fr := float(g.get("fruit_r", 0.17))
			var p := Vector3(cos(ya) * rng.randf_range(0.15, 0.38), fr * 0.78, sin(ya) * rng.randf_range(0.15, 0.38))
			var sc := Vector3(1.12, 0.85, 1.0) if int(g.get("squash", 0)) != 0 else Vector3(1.0, 0.92, 1.0)
			b.sphere(p, fr * rng.randf_range(0.85, 1.08), fc, 2, sc, 5, 9)
		for i in b.n(6):
			var ya := rng.randf() * TAU
			b.sphere(Vector3(cos(ya) * rng.randf_range(0.20, 0.52), 0.19, sin(ya) * rng.randf_range(0.20, 0.52)), 0.045, flc, 1, Vector3(1, 0.55, 1), 3, 6)

static func _taro(b: B, crop: Dictionary, g: Dictionary, gc: Color, fc: Color) -> void:
	var rng := _rng(crop)
	var h := float(g.get("height", 1.1))
	b.sphere(Vector3(0, 0.10, 0), 0.10, fc, 2, Vector3(1.0, 0.85, 1.0), 4, 8)
	for i in b.n(int(g.get("leaves", 7))):
		var ya := float(i) * 2.39996 + rng.randf_range(-0.25, 0.25)
		var dir := Vector3(cos(ya), 0, sin(ya))
		var top := dir * rng.randf_range(0.18, 0.48) + Vector3(0, h * rng.randf_range(0.46, 0.92), 0)
		b.tube([dir * 0.04, top], 0.017, gc.lerp(Color(0.54, 0.62, 0.36), 0.42), 3, 4)
		b.leaf(top, ya, rng.randf_range(0.42, 0.60), rng.randf_range(0.30, 0.42), rng.randf_range(0.05, 0.11), 0.085, gc, 0, 5)

static func _lotus(b: B, crop: Dictionary, g: Dictionary, gc: Color, _fc: Color, flc: Color) -> void:
	var rng := _rng(crop)
	var h := float(g.get("height", 1.1))
	var count := [7, 5, 3][b.detail] as int
	var sides := [16, 9, 6][b.detail] as int
	for i in count:
		var ya := float(i) * 2.4
		var dir := Vector3(cos(ya), 0, sin(ya))
		var level := 0.08 if i % 3 == 0 else rng.randf_range(0.38, 0.84)
		var top := dir * rng.randf_range(0.24, 0.64) + Vector3.UP * h * level
		b.tube([dir * 0.03, top], 0.012, gc, 3, 3)
		var radius := rng.randf_range(0.26, 0.41) * (1.0 + b.detail * 0.17)
		var center := b._v(top, Vector3.UP, gc, 6, 0.0, level)
		for j in sides:
			var a := TAU * j / sides
			var radial := Vector3(cos(a), 0, sin(a))
			var lip := 0.14 + 0.08 * sin(5.0 * a + ya) + 0.19 * dir.dot(radial)
			var edge := top + radius * (radial + Vector3.UP * lip)
			b._v(edge, Vector3.UP - radial * lip, gc, 6, 1.0, level)
			b.idx.append_array(PackedInt32Array([center, center + 1 + j, center + 1 + (j + 1) % sides]))
	for i in 1:
		var ya := 0.8 + float(i) * 2.7
		var dir := Vector3(cos(ya), 0, sin(ya))
		var base := dir * rng.randf_range(0.10, 0.24) + Vector3(0, h * rng.randf_range(0.72, 0.94), 0)
		b.tube([dir * 0.02, base], 0.012, gc.darkened(0.10), 7, 4)
		for k in 7:
			var pa := TAU * float(k) / 7.0
			var pd := Vector3(cos(pa), 0, sin(pa))
			b.leaf(base, pa, 0.15, 0.085, 0.14, 0.04, flc, 8, 3)
		b.sphere(base + Vector3(0, 0.06, 0), 0.045, Color(0.88, 0.77, 0.34), 9, Vector3(1, 0.9, 1), 4, 7)

# ---------------------------------------------------------------- mesh builder
class B extends RefCounted:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var idx := PackedInt32Array()
	var detail := 0

	func n(k: int) -> int:
		if detail <= 0:
			return k
		return maxi(1, int(ceil(float(k) * (0.46 if detail == 1 else 0.17))))

	func _segs(v: int) -> int:
		if detail <= 0:
			return v
		return mini(v, 2 if detail == 1 else 1)

	func _sides(v: int) -> int:
		if detail <= 0:
			return v
		return mini(v, 4 if detail == 1 else 3)

	func _rings(v: int) -> int:
		if detail <= 0:
			return v
		return mini(v, 3 if detail == 1 else 2)

	func _v(p: Vector3, n: Vector3, c: Color, part: int, u: float, t: float) -> int:
		var k := verts.size()
		verts.append(p)
		norms.append(n.normalized() if n.length_squared() > 1e-8 else Vector3.UP)
		cols.append(c)
		uvs.append(Vector2(u, t))
		uv2s.append(Vector2(float(part), 0.0))
		return k

	func _grid(rows: Array, nrms: Array, c: Color, part: int, ts: Array, u_coords: Array = []) -> void:
		if rows.size() < 2:
			return
		var cols_n: int = (rows[0] as Array).size()
		var base := verts.size()
		for r in rows.size():
			var row: Array = rows[r]
			var nrow: Array = nrms[r]
			for cix in cols_n:
				var u := float(cix) / float(maxi(cols_n - 1, 1))
				if not u_coords.is_empty():
					u = float(u_coords[cix])
				var nn: Vector3 = nrow[cix] if nrow[cix] is Vector3 else nrow[cix]
				_v(row[cix], nn, c, part, u, float(ts[r]))
		for r in rows.size() - 1:
			for cix in cols_n - 1:
				var a := base + r * cols_n + cix
				var b0 := a + 1
				var c0 := a + cols_n
				var d0 := c0 + 1
				idx.append(a); idx.append(b0); idx.append(c0)
				idx.append(b0); idx.append(d0); idx.append(c0)

	func blade(base: Vector3, dir: Vector3, height: float, width: float, lean: float, color: Color, part: int, segs: int = 4) -> void:
		segs = _segs(segs)
		var d := Vector3(dir.x, 0, dir.z).normalized()
		if d.length_squared() < 0.5:
			d = Vector3(1, 0, 0)
		var side := Vector3(-d.z, 0, d.x)
		var rows: Array = []
		var nrms: Array = []
		var ts: Array = []
		for i in segs + 1:
			var t := float(i) / float(segs)
			var center := base + d * lean * height * pow(t, 2.15) + Vector3(0, height * (t - 0.24 * t * t * t), 0)
			var w := width * (1.0 - 0.90 * t) * (0.72 + 0.28 * sin(PI * clampf(t * 0.94 + 0.03, 0.0, 1.0)))
			w = maxf(w, 0.003)
			rows.append([center - side * w, center + side * w])
			var n0 := (Vector3.UP * 0.68 - side * 0.72).normalized()
			var n1 := (Vector3.UP * 0.68 + side * 0.72).normalized()
			nrms.append([n0, n1])
			ts.append(t)
		_grid(rows, nrms, color, part, ts)

	func leaf(base: Vector3, yaw: float, length: float, width: float, rise: float, cup: float, color: Color, part: int, segs: int = 4) -> void:
		segs = _segs(segs)
		var d := Vector3(cos(yaw), 0, sin(yaw))
		var side := Vector3(-d.z, 0, d.x)
		var rows: Array = []
		var nrms: Array = []
		var ts: Array = []
		for i in segs + 1:
			var t := float(i) / float(segs)
			var center := base + d * (length * 0.88 * t) + Vector3(0, rise * (t - 0.12 * t * t) + length * 0.07 * sin(PI * t), 0)
			var profile := pow(maxf(sin(PI * clampf(t * 0.94 + 0.035, 0.0, 1.0)), 0.0), 0.62)
			var halfw := maxf(width * 0.5 * profile, 0.003)
			var edge_lift := cup * profile
			var p_l := center - side * halfw + Vector3(0, edge_lift, 0)
			var p_c := center + Vector3(0, cup * 0.10 * profile, 0)
			var p_r := center + side * halfw + Vector3(0, edge_lift, 0)
			rows.append([p_l, p_c, p_r])
			var nl := (Vector3.UP * 0.82 - side * 0.58).normalized()
			var nc := (Vector3.UP + d * 0.14).normalized()
			var nr := (Vector3.UP * 0.82 + side * 0.58).normalized()
			nrms.append([nl, nc, nr])
			ts.append(t)
		_grid(rows, nrms, color, part, ts, [0.0, 0.5, 1.0])

	func ear(base: Vector3, yaw: float, length: float, width: float, color: Color, part: int = 2, segs: int = 3, droop: float = 0.0, awn: float = 0.0) -> void:
		segs = _segs(segs)
		var d := Vector3(cos(yaw), 0, sin(yaw))
		var side := Vector3(-d.z, 0, d.x)
		for plane in 2:
			var sdir := side if plane == 0 else d
			var rows: Array = []
			var nrms: Array = []
			var ts: Array = []
			for i in segs + 1:
				var t := float(i) / float(segs)
				var center := base + d * (length * (0.12 * t + droop * t * t)) + Vector3(0, length * (t - droop * 0.42 * t * t), 0)
				var prof := 0.30 + 0.80 * sin(PI * clampf(t * 0.90 + 0.08, 0.0, 1.0))
				var halfw := maxf(width * 0.5 * prof, 0.004)
				rows.append([center - sdir * halfw, center + sdir * halfw])
				var nn := (Vector3.UP * 0.55 + Vector3(-d.z, 0, d.x) * (0.8 if plane == 0 else -0.8)).normalized()
				nrms.append([nn, nn])
				ts.append(t)
			_grid(rows, nrms, color, part, ts)
		if awn > 0.0:
			blade(base + d * length * 0.34 + Vector3(0, length * 0.78, 0), d, awn, maxf(width * 0.10, 0.006), 0.18, color.lightened(0.12), part, 2)

	## 下垂穗头：两片交叉窄面，先上扬后弯垂，低面数表现水稻/谷子穗。
	func droop_head(base: Vector3, yaw: float, length: float, width: float, color: Color, part: int = 2, segs: int = 4, droop: float = 0.9) -> void:
		segs = _segs(segs)
		var d := Vector3(cos(yaw), 0, sin(yaw))
		var side := Vector3(-d.z, 0, d.x)
		for plane in 2:
			var sdir := side if plane == 0 else d
			var rows: Array = []
			var nrms: Array = []
			var ts: Array = []
			for i in segs + 1:
				var t := float(i) / float(segs)
				var center := base + d * (length * (0.30 * t + 0.58 * t * t * droop)) + Vector3(0, length * (0.64 * t - 0.88 * t * t * droop), 0)
				var prof := 0.26 + 0.74 * sin(PI * clampf(t * 0.94 + 0.05, 0.0, 1.0))
				var halfw := maxf(width * 0.5 * prof, 0.004)
				rows.append([center - sdir * halfw, center + sdir * halfw])
				var nn := (Vector3.UP * 0.62 + side * (0.55 if plane == 0 else -0.55) + d * 0.22).normalized()
				nrms.append([nn, nn])
				ts.append(t)
			_grid(rows, nrms, color, part, ts)

	func panicle(top: Vector3, dir: Vector3, length: float, color: Color, grains: int = 12) -> void:
		grains = n(grains)
		var d := Vector3(dir.x, 0, dir.z).normalized()
		if d.length_squared() < 0.5:
			d = Vector3(1, 0, 0)
		var side := Vector3(-d.z, 0, d.x)
		for i in grains:
			var t := float(i) / float(maxi(grains - 1, 1))
			var curve := t * t
			var p := top + d * (length * (0.30 * t + 0.42 * curve)) + Vector3(0, length * (0.20 * t - 0.66 * curve), 0)
			p += side * sin(t * 17.0 + float(i) * 0.8) * 0.045 * (0.35 + 0.65 * t)
			var gr := lerpf(0.036, 0.026, t)
			sphere(p, gr, color, 2, Vector3(1.25, 0.72, 0.86), 2, 5)
		# 穗轴
		var pts: Array = []
		for k in 4:
			var t := float(k) / 3.0
			pts.append(top + d * (length * (0.30 * t + 0.42 * t * t)) + Vector3(0, length * (0.20 * t - 0.66 * t * t), 0))
		tube(pts, 0.008, color.darkened(0.16), 3, 3)

	func sphere(center: Vector3, radius: float, color: Color, part: int, scale: Vector3 = Vector3.ONE, rings: int = 4, segs: int = 7) -> void:
		rings = _rings(rings)
		segs = _sides(segs)
		var rows: Array = []
		var nrms: Array = []
		var ts: Array = []
		for r in rings + 1:
			var t := float(r) / float(rings)
			var lat := lerpf(-PI * 0.5, PI * 0.5, t)
			var cl := cos(lat)
			var sl := sin(lat)
			var prow: Array = []
			var nrow: Array = []
			for s in segs + 1:
				var u := float(s) / float(segs)
				var lon := u * TAU
				var n := Vector3(cos(lon) * cl, sl, sin(lon) * cl)
				prow.append(center + Vector3(n.x * scale.x, n.y * scale.y, n.z * scale.z) * radius)
				nrow.append(Vector3(n.x / maxf(scale.x, 0.01), n.y / maxf(scale.y, 0.01), n.z / maxf(scale.z, 0.01)).normalized())
			rows.append(prow)
			nrms.append(nrow)
			ts.append(0.25 + 0.75 * t)
		_grid(rows, nrms, color, part, ts)

	func tube(points: Array, radius: float, color: Color, part: int = 3, sides: int = 5) -> void:
		if points.size() < 2:
			return
		sides = _sides(sides)
		if detail == 1 and points.size() > 3:
			points = [points[0], points[points.size() / 2], points[points.size() - 1]]
		elif detail >= 2 and points.size() > 2:
			points = [points[0], points[points.size() - 1]]
		var rows: Array = []
		var nrms: Array = []
		var ts: Array = []
		var total := 0.0
		var lens: Array = [0.0]
		for i in range(1, points.size()):
			total += (points[i] as Vector3).distance_to(points[i - 1])
			lens.append(total)
		total = maxf(total, 0.001)
		for i in points.size():
			var p: Vector3 = points[i]
			var prev: Vector3 = points[maxi(i - 1, 0)]
			var nxt: Vector3 = points[mini(i + 1, points.size() - 1)]
			var tangent := (nxt - prev).normalized()
			if tangent.length_squared() < 0.5:
				tangent = Vector3.UP
			var ref := Vector3.RIGHT if absf(tangent.x) < 0.8 else Vector3.FORWARD
			var s1 := tangent.cross(ref).normalized()
			var s2 := tangent.cross(s1).normalized()
			var r0 := radius * lerpf(1.0, 0.65, float(i) / float(maxi(points.size() - 1, 1)))
			var prow: Array = []
			var nrow: Array = []
			for s in sides + 1:
				var a := TAU * float(s) / float(sides)
				var n := (s1 * cos(a) + s2 * sin(a)).normalized()
				prow.append(p + n * r0)
				nrow.append(n)
			rows.append(prow)
			nrms.append(nrow)
			ts.append(clampf(float(lens[i]) / total, 0.0, 1.0))
		_grid(rows, nrms, color, part, ts)

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		arrays[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return m
