class_name TrackBuilder
extends RefCounted
## 沿 TrackPath 连续曲线扫掠生成轨道几何：道砟、两条钢轨（轨头抛光面+轨腰锈面）、轨枕、接触网支柱与导线。

const Ballast := preload("res://src/core/ballast.gd")
const BALLAST_TOP := -0.37
const BALLAST_BASE := -0.77
const CORRIDOR_Y := -0.76
const SLEEPER_TOP := -0.17
const RAIL_HALF_GAUGE := 0.7175
const MAST_SPACING := 45.0

static func build(track: TrackPath) -> Dictionary:
	var root := Node3D.new()
	root.name = "Track"
	var mats := {}
	var ballast_mat := Ballast.material()
	mats["ballast"] = ballast_mat
	var sleeper_mat := _simple_mat(Color(0.52, 0.50, 0.46), 0.0, 0.9)
	SurfaceNormalManager.apply_builtin(sleeper_mat, "track_sleeper")
	mats["sleeper"] = sleeper_mat
	var rail_shiny := _simple_mat(Color(0.76, 0.78, 0.82), 1.0, 0.24)
	mats["rail"] = rail_shiny
	var rail_rust := _simple_mat(Color(0.30, 0.20, 0.13), 0.35, 0.82)
	mats["rail_rust"] = rail_rust
	var mast_mat := _simple_mat(Color(0.58, 0.60, 0.61), 0.0, 0.88)
	mats["mast"] = mast_mat
	var wire_mat := _simple_mat(Color(0.10, 0.10, 0.11), 0.6, 0.45)
	wire_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["wire"] = wire_mat
	for surface in [rail_rust, rail_shiny, mast_mat]:
		PropMeshFactory.attach_runoff(surface)

	# --- 道砟：梯形断面沿连续中心线扫掠 ---
	var ballast := MeshInstance3D.new()
	ballast.name = "Ballast"
	ballast.mesh = Ballast.build(track, BALLAST_TOP, BALLAST_BASE)
	ballast.material_override = ballast_mat
	root.add_child(ballast)

	# --- 钢轨：沿连续曲线扫掠真实截面（轨头亮面 + 轨腰/轨底锈面），随曲率超高侧倾 ---
	for side in [-1.0, 1.0]:
		var lat: float = side * RAIL_HALF_GAUGE
		var top_prof := [Vector2(lat - 0.036, 0.0), Vector2(lat + 0.036, 0.0)]
		var top := MeshInstance3D.new()
		top.name = "RailTop_%s" % ("L" if side < 0 else "R")
		top.mesh = _build_sweep(track, top_prof, 1.5, 0.4)
		top.material_override = rail_shiny
		root.add_child(top)
		var body_prof := [
			Vector2(lat - 0.036, 0.0), Vector2(lat - 0.05, -0.045), Vector2(lat - 0.02, -0.11),
			Vector2(lat - 0.075, -0.16), Vector2(lat - 0.075, -0.175), Vector2(lat + 0.075, -0.175),
			Vector2(lat + 0.075, -0.16), Vector2(lat + 0.02, -0.11), Vector2(lat + 0.05, -0.045),
			Vector2(lat + 0.036, 0.0),
		]
		var body := MeshInstance3D.new()
		body.name = "RailBody_%s" % ("L" if side < 0 else "R")
		body.mesh = _build_sweep(track, body_prof, 1.5, 0.5)
		body.material_override = rail_rust
		root.add_child(body)

	# --- 轨枕：沿弧长连续排布 + 微小随机抖动 ---
	var spacing := 0.6
	var count := int(track.length / spacing)
	var sleeper_box := BoxMesh.new()
	sleeper_box.size = Vector3(2.6, 0.2, 0.26)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sleeper_box
	mm.instance_count = count
	var srng := RandomNumberGenerator.new()
	srng.seed = 9917
	for i in count:
		var s := (float(i) + 0.5) * spacing
		var fr := track.sample_transform(s)
		var jitter := Transform3D(Basis(Vector3.UP, srng.randf_range(-0.018, 0.018)), Vector3(srng.randf_range(-0.02, 0.02), SLEEPER_TOP - 0.1, srng.randf_range(-0.025, 0.025)))
		mm.set_instance_transform(i, fr * jitter)
	var sleepers := MultiMeshInstance3D.new()
	sleepers.name = "Sleepers"
	sleepers.multimesh = mm
	sleepers.material_override = sleeper_mat
	root.add_child(sleepers)

	# --- 接触网：支柱与腕臂（沿连续曲线布置）---
	var mast_count := preload("res://src/core/catenary.gd").new().build(root, track, MAST_SPACING, mast_mat, wire_mat, [Vector2(0.0, track.length)])

	return {
		"root": root,
		"materials": mats,
		"stats": {"sleepers": count, "masts": mast_count},
	}

static func _simple_mat(albedo: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metallic
	m.roughness = roughness
	return m

static func _build_sweep(track: TrackPath, profile: Array, s_step: float, uv_scale: float) -> ArrayMesh:
	var n := maxi(int(round(track.length / s_step)), 8)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var seg_count := profile.size() - 1
	var edge_normals: Array = []
	var edge_u: Array = []
	var acc := 0.0
	for j in seg_count:
		var e: Vector2 = profile[j + 1] - profile[j]
		edge_normals.append(Vector2(-e.y, e.x).normalized())
		edge_u.append(acc)
		acc += e.length()
	edge_u.append(acc)
	var prev_frame := track.sample_transform(0.0)
	var prev_points: Array = []
	for j in profile.size():
		var pr: Vector2 = profile[j]
		prev_points.append(prev_frame.origin + prev_frame.basis.x * pr.x + prev_frame.basis.y * pr.y)
	for i in range(1, n + 1):
		var s := track.length * float(i) / float(n)
		var fr := track.sample_transform(s)
		var cur_points: Array = []
		for j in profile.size():
			var pr: Vector2 = profile[j]
			cur_points.append(fr.origin + fr.basis.x * pr.x + fr.basis.y * pr.y)
		for j in seg_count:
			var n2: Vector2 = edge_normals[j]
			var n_world := (fr.basis.x * n2.x + fr.basis.y * n2.y).normalized()
			var base := verts.size()
			verts.append(prev_points[j]); verts.append(prev_points[j + 1]); verts.append(cur_points[j]); verts.append(cur_points[j + 1])
			normals.append(n_world); normals.append(n_world); normals.append(n_world); normals.append(n_world)
			var v0 := float(i - 1) * s_step * uv_scale
			var v1 := s * uv_scale
			uvs.append(Vector2(float(edge_u[j]) * uv_scale, v0)); uvs.append(Vector2(float(edge_u[j + 1]) * uv_scale, v0))
			uvs.append(Vector2(float(edge_u[j]) * uv_scale, v1)); uvs.append(Vector2(float(edge_u[j + 1]) * uv_scale, v1))
			indices.append(base); indices.append(base + 2); indices.append(base + 1)
			indices.append(base + 1); indices.append(base + 2); indices.append(base + 3)
		prev_points = cur_points
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
