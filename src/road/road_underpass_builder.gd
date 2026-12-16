class_name RoadUnderpassBuilder
extends RefCounted
## 程序化铁路框架桥（双孔下穿立交）网格构建：
## 桥台、中墩、顶板、底板、檐口、八字翼墙与桥内壁灯，全部使用参数化混凝土 PBR 材质；
## 模板采用局部坐标：X 横跨公路（右为正），Y 向上，Z 沿公路方向（桥孔轴向）。

const CONCRETE := Color(1.0, 1.0, 1.0)
const CONCRETE_INNER := Color(0.72, 0.75, 0.74)
const CONCRETE_FLOOR := Color(0.58, 0.61, 0.60)

class MeshBuf:
	extends RefCounted
	var st: SurfaceTool
	var count := 0

	func _init() -> void:
		st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func face(pts: Array, normal: Vector3, color: Color, tile: float, texture_uv: bool = true) -> void:
		if pts.size() != 4:
			return
		var n := normal.normalized()
		if n.length_squared() < 1e-6:
			return
		var p0: Vector3 = pts[0]
		var p1: Vector3 = pts[1]
		var p2: Vector3 = pts[2]
		var p3: Vector3 = pts[3]
		# Godot 正面为顺时针：保证 (p1-p0)×(p2-p0) 与法线反向。
		if (p1 - p0).cross(p2 - p0).dot(n) > 0.0:
			var tmp := p1
			p1 = p3
			p3 = tmp
		for p in [p0, p1, p2, p3]:
			st.set_normal(n)
			st.set_color(color)
			if texture_uv:
				st.set_uv(MeshBuf.uv_for(n, p, tile))
			else:
				st.set_uv(Vector2.ZERO)
			st.add_vertex(p)
		for tri in [[0, 1, 2], [0, 2, 3]]:
			st.add_index(count + int(tri[0]))
			st.add_index(count + int(tri[1]))
			st.add_index(count + int(tri[2]))
		count += 4

	static func uv_for(normal: Vector3, p: Vector3, tile: float) -> Vector2:
		var t := maxf(tile, 0.05)
		if absf(normal.x) > 0.5:
			return Vector2(p.z, -p.y) / t
		if absf(normal.y) > 0.5:
			return Vector2(p.x, p.z) / t
		return Vector2(p.x, -p.y) / t

	func box(x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, tile: float, default_color: Color, face_colors: Dictionary = {}, skip: Array = [], texture_uv: bool = true) -> void:
		var cx := (x0 + x1) * 0.5
		var cy := (y0 + y1) * 0.5
		var cz := (z0 + z1) * 0.5
		var hx := (x1 - x0) * 0.5
		var hy := (y1 - y0) * 0.5
		var hz := (z1 - z0) * 0.5
		# 每个面给出与法线构成右手系的 (u, v) 轴以及半长。
		var specs := [
			["+x", Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1), hy, hz, Vector3(x1, cy, cz)],
			["-x", Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0), hz, hy, Vector3(x0, cy, cz)],
			["+y", Vector3(0, 1, 0), Vector3(0, 0, 1), Vector3(1, 0, 0), hz, hx, Vector3(cx, y1, cz)],
			["-y", Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), hx, hz, Vector3(cx, y0, cz)],
			["+z", Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0), hx, hy, Vector3(cx, cy, z1)],
			["-z", Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0), hy, hx, Vector3(cx, cy, z0)],
		]
		for sp in specs:
			var key := String(sp[0])
			if key in skip:
				continue
			var n: Vector3 = sp[1]
			var u: Vector3 = sp[2]
			var v: Vector3 = sp[3]
			var hu := float(sp[4])
			var hv := float(sp[5])
			var center: Vector3 = sp[6]
			var col: Color = face_colors.get(key, default_color)
			var a := center - u * hu - v * hv
			var b := center + u * hu - v * hv
			var c := center + u * hu + v * hv
			var d := center - u * hu + v * hv
			face([a, b, c, d], n, col, tile, texture_uv)

static func build_all(network: RoadNetwork, mats: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Underpasses"
	var tile := float(mats.get("tile_m", ConcreteSurfaceFactory.TILE_M))
	var concrete_mat: Material = mats.get("concrete") as Material
	var count := 0
	for raw in network.underpasses:
		if not (raw is Dictionary):
			continue
		var c: Dictionary = raw
		var node := _build_one(c, tile, concrete_mat)
		root.add_child(node)
		count += 1
	root.set_meta("count", count)
	return root

static func _build_one(c: Dictionary, tile: float, concrete_mat: Material) -> Node3D:
	var node := Node3D.new()
	node.name = String(c.get("id", "underpass"))
	node.set_meta("underpass", c)
	var dir: Vector2 = c["dir"]
	var right: Vector2 = c["right"]
	var pt: Vector2 = c["point"]
	# 右手坐标系：X = 路面右侧，Y = 上，Z = 沿路反方向（桥体关于 Z 对称，不影响几何）。
	var basis := Basis(
		Vector3(right.x, 0.0, right.y),
		Vector3.UP,
		Vector3(-dir.x, 0.0, -dir.y))
	node.transform = Transform3D(basis, Vector3(pt.x, 0.0, pt.y))

	var buf := MeshBuf.new()
	_add_structure(buf, c, tile)
	buf.st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = "ConcreteFrame"
	mi.mesh = buf.st.commit()
	mi.material_override = concrete_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	node.add_child(mi)
	_add_signs(node, c)
	_add_lamps(node, c)
	return node

# ---------------------------------------------------------------- 主体结构
static func _add_structure(buf: MeshBuf, c: Dictionary, tile: float) -> void:
	var hl := float(c["half_len"])
	var oh := float(c["outer_half"])
	var ch := float(c["clear_half"])
	var ph := float(c["pier_half"])
	var top := RoadUnderpass.DECK_TOP_Y
	var under := RoadUnderpass.UNDERSIDE_Y
	var road_y := float(c["road_bottom_y"])
	var slab_top := road_y - 0.085
	var floor_y := -RoadUnderpass.CARVE_DEPTH - 0.12

	for zs in [-1.0, 1.0]:
		var z0: float = float(zs) * hl
		var z1: float = float(zs) * (hl + 0.18)
		buf.box(-oh - 0.14, oh + 0.14, top - 0.18, top + 0.075, minf(z0, z1), maxf(z0, z1), tile, CONCRETE)
	# 两侧实心桥台（同时充当翼墙/路堑挡土结构）
	buf.box(ch, oh, floor_y, under, -hl, hl, tile, CONCRETE, {"-x": CONCRETE_INNER}, ["+y", "-y"])
	buf.box(-oh, -ch, floor_y, under, -hl, hl, tile, CONCRETE, {"+x": CONCRETE_INNER}, ["+y", "-y"])
	# 中墩（从底板顶面到顶板底面）
	buf.box(-ph, ph, slab_top, under, -hl, hl, tile, CONCRETE, {"+x": CONCRETE_INNER, "-x": CONCRETE_INNER}, ["+y", "-y"])
	# 顶板
	buf.box(-oh, oh, under, top, -hl, hl, tile, CONCRETE, {"-y": CONCRETE_INNER}, [])
	# 底板 / 桥下混凝土铺装基层
	buf.box(-ch, ch, floor_y, slab_top, -hl, hl, tile, CONCRETE, {"+y": CONCRETE_FLOOR}, ["+x", "-x", "-y"])
	# 四个八字翼墙：顺路堑边坡向外张开并逐渐降低
	for zs in [-1.0, 1.0]:
		for xs in [-1.0, 1.0]:
			_add_wing_wall(buf, c, xs, zs, floor_y, tile)

static func _add_wing_wall(buf: MeshBuf, c: Dictionary, xs: float, zs: float, floor_y: float, tile: float) -> void:
	var hl := float(c["half_len"])
	var flat := float(c["flat_inner"])
	var top := RoadUnderpass.DECK_TOP_Y
	var z0 := zs * (hl + 0.02)
	var z1 := zs * (hl + 6.2)
	var x0 := xs * (flat + 0.35)
	var x1 := xs * (flat + 0.35 + 3.3)
	var top1 := -2.55
	var c0b := Vector3(x0, floor_y, z0)
	var c1b := Vector3(x1, floor_y, z1)
	var c0t := Vector3(x0, top, z0)
	var c1t := Vector3(x1, top1, z1)
	var run2 := Vector2(x1 - x0, z1 - z0).normalized()
	var perp2 := Vector2(-run2.y, run2.x)
	var off := Vector3(perp2.x, 0.0, perp2.y) * 0.18
	var n_side := Vector3(perp2.x, 0.0, perp2.y).normalized()
	var n_side2 := -n_side
	var n_run := Vector3(run2.x, 0.0, run2.y).normalized()
	buf.face([c0b + off, c1b + off, c1t + off, c0t + off], n_side, CONCRETE, tile)
	buf.face([c0b - off, c0t - off, c1t - off, c1b - off], n_side2, CONCRETE, tile)
	buf.face([c0t + off, c0t - off, c1t - off, c1t + off], Vector3.UP, CONCRETE, tile)
	buf.face([c0b + off, c0b - off, c0t - off, c0t + off], -n_run, CONCRETE, tile)
	buf.face([c1b - off, c1b + off, c1t + off, c1t - off], n_run, CONCRETE, tile)

# ---------------------------------------------------------------- 标志与灯具
static func _add_signs(node: Node3D, c: Dictionary) -> void:
	var hl := float(c["half_len"])
	var ch := float(c["clear_half"])
	var ph := float(c["pier_half"])
	var sign_root := Node3D.new()
	sign_root.name = "ClearanceSigns"
	var board := StandardMaterial3D.new()
	board.resource_name = "UnderpassLimitSignYellow"
	board.albedo_color = Color(0.86, 0.70, 0.10)
	board.roughness = 0.48
	board.metallic_specular = 0.35
	var border := StandardMaterial3D.new()
	border.resource_name = "UnderpassLimitSignBorder"
	border.albedo_color = Color(0.055, 0.055, 0.05)
	border.roughness = 0.55
	var cx := ph + (ch - ph) * 0.5
	for zs in [-1.0, 1.0]:
		for xs in [-1.0, 1.0]:
			var frame := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(1.20, 0.40, 0.035)
			bm.material = border
			frame.mesh = bm
			frame.position = Vector3(xs * cx, -0.335, zs * (hl + 0.02))
			sign_root.add_child(frame)
			var plate := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(1.10, 0.31, 0.045)
			pm.material = board
			plate.mesh = pm
			plate.position = Vector3(xs * cx, -0.335, zs * (hl + 0.032))
			sign_root.add_child(plate)
			var label := Label3D.new()
			label.name = "LimitLabel"
			label.text = "4.5m"
			label.font_size = 64
			label.pixel_size = 0.0034
			label.modulate = Color(0.045, 0.045, 0.04)
			label.outline_size = 0
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			label.position = Vector3(xs * cx, -0.335, zs * (hl + 0.060))
			label.rotation.y = 0.0 if zs > 0.0 else PI
			sign_root.add_child(label)
	node.add_child(sign_root)

static func _add_lamps(node: Node3D, c: Dictionary) -> void:
	var hl := float(c["half_len"])
	var ch := float(c["clear_half"])
	var under := RoadUnderpass.UNDERSIDE_Y
	var buf := MeshBuf.new()
	var z := -hl + 1.1
	while z <= hl - 1.0:
		for xs in [-1.0, 1.0]:
			var x0: float = float(xs) * (ch - 0.085)
			var x1: float = float(xs) * (ch - 0.015)
			buf.box(minf(x0, x1), maxf(x0, x1), under - 0.62, under - 0.46, z - 0.24, z + 0.24, 1.0, Color(1, 1, 1), {}, [], false)
		z += 1.9
	if buf.count == 0:
		return
	buf.st.generate_tangents()
	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.resource_name = "UnderpassWallLampWarm"
	lamp_mat.albedo_color = Color(0.96, 0.90, 0.76)
	lamp_mat.roughness = 0.42
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1.0, 0.84, 0.56)
	lamp_mat.emission_energy_multiplier = 1.5
	var mi := MeshInstance3D.new()
	mi.name = "WallLamps"
	mi.mesh = buf.st.commit()
	mi.material_override = lamp_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mi)
