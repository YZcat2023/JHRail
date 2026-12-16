class_name SlopeProtection
extends Node3D
## 自动拱形骨架植草护坡：
## - 读取 TerrainField 的路堑切坡（自然地面高于轨面、被工程切坡削低的一侧）；
## - 仅当同一里程处轨道左右两侧都有高大地形（两侧切深均 >= MIN_HIGH_TERRAIN_DEPTH）的区段才排布骨架；
## - 沿轨道里程按跨自动排布混凝土骨架：坡脚挡墙、竖向肋柱、逐层横梁与半圆拱圈；
## - 骨架贴合渲染地形网格表面，格内保留草地（由 OpenGrass 在坡面长草）；
## - 混凝土使用程序化 PBR 贴图（反照率 / 法线 / 粗糙度-AO），世界三平面投影。

const BAY_W := 2.6
const RIB_W := 0.42
const RIB_H := 0.27
const EMBED := 0.09
const MIN_CUT_DEPTH := 0.34
## 只有轨道两侧都是高大地形（挖方切深均不低于该值）的区段才生成护坡。
const MIN_HIGH_TERRAIN_DEPTH := 2.5
const WALL_HEIGHT := 0.95
const WALL_BURY := 0.22
const WALL_WIDTH := 0.40
const WALL_FRONT_INSET := 0.62          # 挡墙迎轨面距整平带外缘（9 m）的横向退距
const CONCRETE_TILE_M := 1.55
const TEX_DIR := "res://assets/textures/slope/"

var track: TrackPath
var field: TerrainField
var mesh_instance: MeshInstance3D
var concrete_material: StandardMaterial3D

var _verts := PackedVector3Array()
var _norms := PackedVector3Array()
var _cols := PackedColorArray()
var _idx := PackedInt32Array()
var _tri_count := 0
var _bay_count := 0
var _run_count := 0
var _color_seq := 0
var _total_cut_length := 0.0

func setup(p_track: TrackPath, p_field: TerrainField) -> void:
	track = p_track
	field = p_field
	_clear_mesh()
	_verts = PackedVector3Array()
	_norms = PackedVector3Array()
	_cols = PackedColorArray()
	_idx = PackedInt32Array()
	_tri_count = 0
	_bay_count = 0
	_run_count = 0
	_color_seq = 0
	_total_cut_length = 0.0
	if track == null or field == null or track.length <= 0.0:
		return
	field.ensure_baked()
	_ensure_material()
	var n_bays := int(floor(track.length / BAY_W))
	if n_bays > 0:
		var bd_left := _sample_boundary_depths(-1.0, n_bays)
		var md_left := _sample_mid_depths(-1.0, n_bays)
		var bd_right := _sample_boundary_depths(1.0, n_bays)
		var md_right := _sample_mid_depths(1.0, n_bays)
		_build_side(-1.0, bd_left, md_left, bd_right, md_right)
		_build_side(1.0, bd_right, md_right, bd_left, md_left)
	if _idx.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _norms
	arrays[Mesh.ARRAY_COLOR] = _cols
	arrays[Mesh.ARRAY_INDEX] = _idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, concrete_material)
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "ArchSkeleton"
	mesh_instance.mesh = mesh
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mesh_instance)

func get_stats() -> Dictionary:
	return {
		"triangles": _tri_count,
		"bays": _bay_count,
		"runs": _run_count,
		"cut_length": _total_cut_length,
		"has_mesh": mesh_instance != null,
		"has_albedo": concrete_material != null and concrete_material.albedo_texture != null,
		"has_normal": concrete_material != null and concrete_material.normal_enabled and concrete_material.normal_texture != null,
	}

func _clear_mesh() -> void:
	if mesh_instance != null and is_instance_valid(mesh_instance):
		if mesh_instance.get_parent() == self:
			remove_child(mesh_instance)
		mesh_instance.queue_free()
	mesh_instance = null

func _ensure_material() -> void:
	if concrete_material != null:
		return
	concrete_material = StandardMaterial3D.new()
	concrete_material.resource_name = "拱形骨架混凝土"
	var albedo := TEX_DIR + "concrete_albedo.png"
	var normal := TEX_DIR + "concrete_normal.png"
	var orm := TEX_DIR + "concrete_orm.png"
	if ResourceLoader.exists(albedo):
		concrete_material.albedo_texture = load(albedo)
		concrete_material.albedo_color = Color(1.0, 1.0, 1.0)
		if ResourceLoader.exists(normal):
			concrete_material.normal_enabled = true
			concrete_material.normal_texture = load(normal)
			concrete_material.normal_scale = 0.9
		if ResourceLoader.exists(orm):
			var orm_tex: Texture2D = load(orm)
			concrete_material.roughness = 1.0
			concrete_material.roughness_texture = orm_tex
			concrete_material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			concrete_material.ao_enabled = true
			concrete_material.ao_texture = orm_tex
			concrete_material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
			concrete_material.ao_light_affect = 0.35
	else:
		concrete_material.albedo_color = Color(0.66, 0.65, 0.62)
		concrete_material.roughness = 0.9
	concrete_material.metallic = 0.0
	concrete_material.metallic_specular = 0.32
	concrete_material.vertex_color_use_as_albedo = true
	concrete_material.uv1_triplanar = true
	concrete_material.uv1_world_triplanar = true
	var inv_tile := 1.0 / CONCRETE_TILE_M
	concrete_material.uv1_scale = Vector3(inv_tile, inv_tile, inv_tile)
	concrete_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

# ------------------------------------------------------------------ 切坡判定
## 按 (里程 s, 左右侧 side) 求切坡高度（轨面以上 m）；无切坡返回 0。
func _cut_depth_at(s: float, side: float) -> float:
	var run := TerrainField.CUT_RUN_PER_RISE
	var d_start := TerrainField.FLAT_RADIUS
	var p0 := track.point_at(s, side * (d_start + 0.02), 0.0)
	if field.natural_height_at(p0.x, p0.z) <= TerrainField.TRACK_HEIGHT + 0.025:
		return 0.0
	# 隧道洞身/洞门过渡段与公路下穿路堑不铺拱形骨架（由隧道与框架桥自身结构处理）。
	if not field.is_cut_face(p0.x, p0.z) or field.road_cut_factor(p0.x, p0.z) > 0.01:
		return 0.0
	var prev_d := d_start + 0.12
	var pp := track.point_at(s, side * prev_d, 0.0)
	var prev_diff := (TerrainField.TRACK_HEIGHT + (prev_d - d_start) / run) - field.natural_height_at(pp.x, pp.z)
	var max_d := d_start + run * 30.0
	while prev_d < max_d:
		var nd := prev_d + 0.25
		var np := track.point_at(s, side * nd, 0.0)
		if field.road_cut_factor(np.x, np.z) > 0.01:
			return 0.0
		var face := TerrainField.TRACK_HEIGHT + (nd - d_start) / run
		var diff := face - field.natural_height_at(np.x, np.z)
		if diff >= 0.0:
			if prev_diff < 0.0:
				var frac := clampf(-prev_diff / maxf(diff - prev_diff, 1e-5), 0.0, 1.0)
				var cross_d := lerpf(prev_d, nd, frac)
				return maxf((cross_d - d_start) / run, 0.0)
			return (prev_d - d_start) / run
		prev_d = nd
		prev_diff = diff
	return (prev_d - d_start) / run

# ------------------------------------------------------------------ 排布骨架
func _sample_boundary_depths(side: float, n_bays: int) -> PackedFloat32Array:
	var bd := PackedFloat32Array()
	bd.resize(n_bays + 1)
	for i in n_bays + 1:
		bd[i] = _cut_depth_at(float(i) * BAY_W, side)
	return bd

func _sample_mid_depths(side: float, n_bays: int) -> PackedFloat32Array:
	var md := PackedFloat32Array()
	md.resize(n_bays)
	for i in n_bays:
		md[i] = _cut_depth_at((float(i) + 0.5) * BAY_W, side)
	return md

func _build_side(side: float, bd: PackedFloat32Array, md: PackedFloat32Array,
		opp_bd: PackedFloat32Array, opp_md: PackedFloat32Array) -> void:
	var n_bays := md.size()
	if n_bays <= 0:
		return
	var active := PackedByteArray()
	var bay_depth := PackedFloat32Array()
	active.resize(n_bays)
	bay_depth.resize(n_bays)
	for i in n_bays:
		var dep := minf(md[i], minf(bd[i], bd[i + 1]))
		var opp_dep := minf(opp_md[i], minf(opp_bd[i], opp_bd[i + 1]))
		bay_depth[i] = dep
		# 必须是两侧同时具有高大地形（深切挖方）才形成护坡。
		active[i] = 1 if dep >= MIN_HIGH_TERRAIN_DEPTH and opp_dep >= MIN_HIGH_TERRAIN_DEPTH else 0
	var i := 0
	while i < n_bays:
		if active[i] == 0:
			i += 1
			continue
		var i0 := i
		while i < n_bays and active[i] == 1:
			i += 1
		var i1 := i
		_run_count += 1
		_total_cut_length += float(i1 - i0) * BAY_W
		_add_wall(float(i0) * BAY_W, float(i1) * BAY_W, side)
		for j in range(i0, i1 + 1):
			var col_depth := maxf(bd[j], MIN_CUT_DEPTH)
			_add_column(float(j) * BAY_W, side, col_depth)
		for bi in range(i0, i1):
			_build_bay(bi, side, bay_depth[bi])

func _build_bay(bi: int, side: float, depth: float) -> void:
	_bay_count += 1
	var s_a := float(bi) * BAY_W
	var s_b := s_a + BAY_W
	var d_toe := TerrainField.FLAT_RADIUS + 0.02
	var crest_d := TerrainField.FLAT_RADIUS + depth * TerrainField.CUT_RUN_PER_RISE
	var span := crest_d - d_toe
	if span < 0.22:
		return
	var n_rows := maxi(1, int(round(span / BAY_W)))
	var row_d := span / float(n_rows)
	for r in n_rows:
		var d_bot := d_toe + row_d * float(r)
		var d_top := d_bot + row_d
		_add_cross_rib(s_a, s_b, d_bot, side)
		_add_arch_rib(s_a, s_b, d_bot, d_top, side)
	_add_cross_rib(s_a, s_b, crest_d, side)

# ------------------------------------------------------------------ 路径采样与网格
func _surface_point(s: float, lateral: float) -> Vector3:
	var p := track.point_at(s, lateral, 0.0)
	return Vector3(p.x, field.mesh_height_at(p.x, p.z), p.z)

func _add_column(s: float, side: float, depth: float) -> void:
	var d_toe := TerrainField.FLAT_RADIUS
	var crest_d := d_toe + depth * TerrainField.CUT_RUN_PER_RISE
	var segs := maxi(3, int(ceil((crest_d - d_toe) / 0.45)))
	var pts := PackedVector3Array()
	pts.resize(segs + 1)
	for k in segs + 1:
		var d := lerpf(d_toe, crest_d, float(k) / float(segs))
		pts[k] = _surface_point(s, side * d)
	_add_ribbon(pts, RIB_W, RIB_H, _next_color())

func _add_cross_rib(s_a: float, s_b: float, d: float, side: float) -> void:
	var segs := maxi(2, int(ceil(absf(s_b - s_a) / 0.45)))
	var pts := PackedVector3Array()
	pts.resize(segs + 1)
	for k in segs + 1:
		var s := lerpf(s_a, s_b, float(k) / float(segs))
		pts[k] = _surface_point(s, side * d)
	_add_ribbon(pts, RIB_W, RIB_H, _next_color())

func _add_arch_rib(s_a: float, s_b: float, d_base: float, d_top: float, side: float) -> void:
	var bay_w := s_b - s_a
	var half_w := bay_w * 0.5 - RIB_W * 0.42
	if half_w < 0.18:
		half_w = maxf(bay_w * 0.28, 0.12)
	var span := d_top - d_base
	var rise := minf(span * 0.64, bay_w * 0.44)
	if rise < 0.10:
		rise = maxf(span * 0.45, 0.06)
	var spring := d_top - rise
	var s_c := (s_a + s_b) * 0.5
	var segs := 12
	var pts := PackedVector3Array()
	pts.resize(segs + 1)
	for k in segs + 1:
		var phi := PI * float(k) / float(segs)
		var s := s_c - cos(phi) * half_w
		var d := spring + sin(phi) * rise
		pts[k] = _surface_point(s, side * d)
	_add_ribbon(pts, RIB_W, RIB_H, _next_color())

func _add_ribbon(pts: PackedVector3Array, width: float, height: float, base_color: Color) -> void:
	var count := pts.size()
	if count < 2:
		return
	var hw := width * 0.5
	var normals: Array[Vector3] = []
	var sides: Array[Vector3] = []
	var base_l := PackedVector3Array()
	var base_r := PackedVector3Array()
	var top_l := PackedVector3Array()
	var top_r := PackedVector3Array()
	var n_l := PackedVector3Array()
	var n_r := PackedVector3Array()
	for i in count:
		var p := pts[i]
		var n := field.mesh_normal_at(p.x, p.z)
		if n.length_squared() < 1e-8:
			n = Vector3.UP
		var prev_p := pts[maxi(i - 1, 0)]
		var next_p := pts[mini(i + 1, count - 1)]
		var tangent := next_p - prev_p
		if tangent.length_squared() < 1e-8:
			tangent = Vector3.FORWARD
		tangent = tangent.normalized()
		var side := tangent.cross(n)
		if side.length_squared() < 1e-8:
			side = Vector3.RIGHT
		side = side.normalized()
		normals.append(n)
		sides.append(side)
		# 保证侧面方向清晰：随路径方向翻转不影响，取统一朝外法线。
		var left_n := (-side * 0.88 + n * 0.48).normalized()
		var right_n := (side * 0.88 + n * 0.48).normalized()
		base_l.append(p - side * hw - n * EMBED)
		base_r.append(p + side * hw - n * EMBED)
		top_l.append(p - side * hw + n * height)
		top_r.append(p + side * hw + n * height)
		n_l.append(left_n)
		n_r.append(right_n)
	var top_col := base_color
	var side_col := Color(base_color.r * 0.84, base_color.g * 0.84, base_color.b * 0.83, 1.0)
	for i in range(count - 1):
		var j := i + 1
		var ni := normals[i]
		var nj := normals[j]
		_add_quad(top_l[i], top_r[i], top_r[j], top_l[j], ni, ni, nj, nj, top_col)
		_add_quad(base_l[i], top_l[i], top_l[j], base_l[j], n_l[i], n_l[i], n_l[j], n_l[j], side_col)
		_add_quad(base_r[i], top_r[i], top_r[j], base_r[j], n_r[i], n_r[i], n_r[j], n_r[j], side_col)
	# 端头封口
	var t_start := (pts[1] - pts[0]).normalized()
	var t_end := (pts[count - 1] - pts[count - 2]).normalized()
	_add_quad(base_l[0], base_r[0], top_r[0], top_l[0], -t_start, -t_start, -t_start, -t_start, side_col)
	_add_quad(base_l[count - 1], base_r[count - 1], top_r[count - 1], top_l[count - 1], t_end, t_end, t_end, t_end, side_col)

func _add_wall(s0: float, s1: float, side: float) -> void:
	var length := s1 - s0
	if length <= 0.2:
		return
	var segs := maxi(1, int(ceil(length / 1.8)))
	var d_front := TerrainField.FLAT_RADIUS - WALL_FRONT_INSET
	var d_back := d_front + WALL_WIDTH
	var y_bot := TerrainField.TRACK_HEIGHT - WALL_BURY
	var y_top := TerrainField.TRACK_HEIGHT + WALL_HEIGHT
	var fb := PackedVector3Array()
	var ft := PackedVector3Array()
	var bb := PackedVector3Array()
	var bt := PackedVector3Array()
	var fn := PackedVector3Array()
	for k in segs + 1:
		var s := lerpf(s0, s1, float(k) / float(segs))
		var pf := track.point_at(s, side * d_front, 0.0)
		var pb := track.point_at(s, side * d_back, 0.0)
		var fv := Vector3(pf.x, y_bot, pf.z)
		var ftv := Vector3(pf.x, y_top, pf.z)
		var bv := Vector3(pb.x, y_bot, pb.z)
		var btv := Vector3(pb.x, y_top, pb.z)
		var outward := Vector3(pf.x - pb.x, 0.0, pf.z - pb.z)
		if outward.length_squared() < 1e-8:
			outward = Vector3.RIGHT
		outward = outward.normalized()
		fb.append(fv)
		ft.append(ftv)
		bb.append(bv)
		bt.append(btv)
		fn.append(outward)
	for i in segs:
		var j := i + 1
		var shade := 0.88 + 0.10 * _hash01(_color_seq + i * 7)
		var seg_col := Color(shade, shade * 0.992, shade * 0.978, 1.0)
		var top_col := Color(minf(shade + 0.03, 1.0), minf(shade * 0.995 + 0.03, 1.0), minf(shade * 0.98 + 0.03, 1.0), 1.0)
		_add_quad(fb[i], ft[i], ft[j], fb[j], fn[i], fn[i], fn[j], fn[j], seg_col)
		_add_quad(bb[i], bt[i], bt[j], bb[j], -fn[i], -fn[i], -fn[j], -fn[j], _mul_color(seg_col, 0.92))
		_add_quad(ft[i], bt[i], bt[j], ft[j], Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP, top_col)
	# 端面
	var p_a := track.point_at(s0, side * (d_front + WALL_WIDTH * 0.5), 0.0)
	var p_b := track.point_at(s1, side * (d_front + WALL_WIDTH * 0.5), 0.0)
	var tan0 := (_track_xz(s0 + 0.5, side, d_front) - _track_xz(s0 - 0.5, side, d_front)).normalized()
	var tan1 := (_track_xz(s1 + 0.5, side, d_front) - _track_xz(s1 - 0.5, side, d_front)).normalized()
	_add_quad(fb[0], bb[0], bt[0], ft[0], -tan0, -tan0, -tan0, -tan0, Color(0.80, 0.79, 0.77, 1.0))
	_add_quad(fb[segs], bb[segs], bt[segs], ft[segs], tan1, tan1, tan1, tan1, Color(0.80, 0.79, 0.77, 1.0))
	_color_seq += 11

func _track_xz(s: float, side: float, d: float) -> Vector3:
	var p := track.point_at(s, side * d, 0.0)
	return Vector3(p.x, TerrainField.TRACK_HEIGHT, p.z)

func _mul_color(c: Color, k: float) -> Color:
	return Color(c.r * k, c.g * k, c.b * k, c.a)

func _next_color() -> Color:
	_color_seq += 1
	var shade := 0.90 + 0.09 * _hash01(_color_seq * 3 + 5)
	return Color(shade, shade * 0.992, shade * 0.975, 1.0)

func _hash01(n: int) -> float:
	return fposmod(sin(float(n) * 12.9898 + 4.1414) * 43758.5453, 1.0)

func _add_quad(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		n0: Vector3, n1: Vector3, n2: Vector3, n3: Vector3, col: Color) -> void:
	_emit_tri(p0, p1, p2, n0, n1, n2, col)
	_emit_tri(p0, p2, p3, n0, n2, n3, col)

func _emit_tri(a: Vector3, b: Vector3, c: Vector3,
		na: Vector3, nb: Vector3, nc: Vector3, col: Color) -> void:
	# Godot 正面为顺时针：由期望法线决定是否交换 b/c。
	var gn := (b - a).cross(c - a)
	var want := na + nb + nc
	if gn.dot(want) > 0.0:
		var tp := b
		b = c
		c = tp
		var tn := nb
		nb = nc
		nc = tn
	var base := _verts.size()
	_verts.append(a); _verts.append(b); _verts.append(c)
	_norms.append(na.normalized()); _norms.append(nb.normalized()); _norms.append(nc.normalized())
	_cols.append(col); _cols.append(col); _cols.append(col)
	_idx.append(base); _idx.append(base + 1); _idx.append(base + 2)
	_tri_count += 1
