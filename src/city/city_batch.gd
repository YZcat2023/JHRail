class_name CityBatch
extends RefCounted
## 城市几何批处理器：按材质名把大量四边形/盒体/梁/基础网格合并到少数 SurfaceTool 流里，
## 最后每个流提交为一个 ArrayMesh + MeshInstance3D，避免成百上千个小节点。
## 约定：quad() 的四角按「从正面看逆时针」给出（p0 左下、p1 右下、p2 右上、p3 左上）。

var streams: Dictionary = {}

func stream(key: String, mat: Material, use_color: bool = true) -> SurfaceTool:
	if not streams.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		streams[key] = {"st": st, "mat": mat, "color": use_color}
	return (streams[key] as Dictionary)["st"] as SurfaceTool

func quad(key: String, mat: Material, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, color: Color = Color.WHITE, uv0: Vector2 = Vector2.ZERO, uv1: Vector2 = Vector2(1.0, 0.0), uv2: Vector2 = Vector2(1.0, 1.0), uv3: Vector2 = Vector2(0.0, 1.0)) -> void:
	var n := (p1 - p0).cross(p3 - p0)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	var st := stream(key, mat, true)
	st.set_normal(n); st.set_color(color); st.set_uv(uv0); st.add_vertex(p0)
	st.set_normal(n); st.set_color(color); st.set_uv(uv2); st.add_vertex(p2)
	st.set_normal(n); st.set_color(color); st.set_uv(uv1); st.add_vertex(p1)
	st.set_normal(n); st.set_color(color); st.set_uv(uv0); st.add_vertex(p0)
	st.set_normal(n); st.set_color(color); st.set_uv(uv3); st.add_vertex(p3)
	st.set_normal(n); st.set_color(color); st.set_uv(uv2); st.add_vertex(p2)

## 双面四边形（围挡板、招牌底板等需要从两侧看到的面）。
func quad_double(key: String, mat: Material, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, color: Color = Color.WHITE, uv0: Vector2 = Vector2.ZERO, uv1: Vector2 = Vector2(1.0, 0.0), uv2: Vector2 = Vector2(1.0, 1.0), uv3: Vector2 = Vector2(0.0, 1.0)) -> void:
	quad(key, mat, p0, p1, p2, p3, color, uv0, uv1, uv2, uv3)
	quad(key, mat, p1, p0, p3, p2, color, uv1, uv0, uv3, uv2)

## 凹入式四边形：四个顶点各自带颜色，用于程序化做旧（污渍/锈斑/褪色渐变）。
func quad4(key: String, mat: Material, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, c0: Color, c1: Color, c2: Color, c3: Color, uv0: Vector2 = Vector2.ZERO, uv1: Vector2 = Vector2(1.0, 0.0), uv2: Vector2 = Vector2(1.0, 1.0), uv3: Vector2 = Vector2(0.0, 1.0)) -> void:
	var n := (p1 - p0).cross(p3 - p0)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	var st := stream(key, mat, true)
	st.set_normal(n); st.set_color(c0); st.set_uv(uv0); st.add_vertex(p0)
	st.set_normal(n); st.set_color(c2); st.set_uv(uv2); st.add_vertex(p2)
	st.set_normal(n); st.set_color(c1); st.set_uv(uv1); st.add_vertex(p1)
	st.set_normal(n); st.set_color(c0); st.set_uv(uv0); st.add_vertex(p0)
	st.set_normal(n); st.set_color(c3); st.set_uv(uv3); st.add_vertex(p3)
	st.set_normal(n); st.set_color(c2); st.set_uv(uv2); st.add_vertex(p2)

func tri(key: String, mat: Material, p0: Vector3, p1: Vector3, p2: Vector3, color: Color = Color.WHITE, uv0: Vector2 = Vector2.ZERO, uv1: Vector2 = Vector2(1.0, 0.0), uv2: Vector2 = Vector2(1.0, 1.0)) -> void:
	var n := (p1 - p0).cross(p2 - p0)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	var st := stream(key, mat, true)
	st.set_normal(n); st.set_color(color); st.set_uv(uv0); st.add_vertex(p0)
	st.set_normal(n); st.set_color(color); st.set_uv(uv2); st.add_vertex(p2)
	st.set_normal(n); st.set_color(color); st.set_uv(uv1); st.add_vertex(p1)


## 三角形，三个顶点各自带颜色（程序化做旧用）。
func tri3(key: String, mat: Material, p0: Vector3, p1: Vector3, p2: Vector3, c0: Color, c1: Color, c2: Color) -> void:
	var n := (p1 - p0).cross(p2 - p0)
	if n.length_squared() < 1e-10:
		return
	n = n.normalized()
	var st := stream(key, mat, true)
	st.set_normal(n); st.set_color(c0); st.set_uv(Vector2.ZERO); st.add_vertex(p0)
	st.set_normal(n); st.set_color(c2); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(p2)
	st.set_normal(n); st.set_color(c1); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(p1)

func box(key: String, mat: Material, center: Vector3, size: Vector3, basis: Basis = Basis.IDENTITY, color: Color = Color.WHITE, uv_scale: float = 1.0) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	# 六个面：局部角点按外表面逆时针排列。
	var faces: Array = [
		[Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz)],     # +Z
		[Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz)], # -Z
		[Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz)],     # +X
		[Vector3(-hx, -hy, -hz), Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(-hx, hy, -hz)], # -X
		[Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz)],     # +Y
		[Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz)], # -Y
	]
	for fi in faces.size():
		var f: Array = faces[fi]
		var w0: Vector3 = center + basis * (f[0] as Vector3)
		var w1: Vector3 = center + basis * (f[1] as Vector3)
		var w2: Vector3 = center + basis * (f[2] as Vector3)
		var w3: Vector3 = center + basis * (f[3] as Vector3)
		var u0: Vector2
		var u1: Vector2
		var u2: Vector2
		var u3: Vector2
		if fi < 2:
			u0 = Vector2((f[0] as Vector3).x, (f[0] as Vector3).y) * uv_scale
			u1 = Vector2((f[1] as Vector3).x, (f[1] as Vector3).y) * uv_scale
			u2 = Vector2((f[2] as Vector3).x, (f[2] as Vector3).y) * uv_scale
			u3 = Vector2((f[3] as Vector3).x, (f[3] as Vector3).y) * uv_scale
		elif fi < 4:
			u0 = Vector2((f[0] as Vector3).z, (f[0] as Vector3).y) * uv_scale
			u1 = Vector2((f[1] as Vector3).z, (f[1] as Vector3).y) * uv_scale
			u2 = Vector2((f[2] as Vector3).z, (f[2] as Vector3).y) * uv_scale
			u3 = Vector2((f[3] as Vector3).z, (f[3] as Vector3).y) * uv_scale
		else:
			u0 = Vector2((f[0] as Vector3).x, (f[0] as Vector3).z) * uv_scale
			u1 = Vector2((f[1] as Vector3).x, (f[1] as Vector3).z) * uv_scale
			u2 = Vector2((f[2] as Vector3).x, (f[2] as Vector3).z) * uv_scale
			u3 = Vector2((f[3] as Vector3).x, (f[3] as Vector3).z) * uv_scale
		quad(key, mat, w0, w1, w2, w3, color, u0, u1, u2, u3)

## 两点之间的矩形截面梁（电线、钢筋、吊臂、灯臂等）。
func beam(key: String, mat: Material, a: Vector3, b: Vector3, width: float, height: float, color: Color = Color.WHITE, uv_scale: float = 1.0) -> void:
	var d := b - a
	var length := d.length()
	if length < 1e-4:
		return
	var y_axis := d / length
	var up := Vector3.UP
	if absf(y_axis.dot(up)) > 0.98:
		up = Vector3.RIGHT
	var x_axis := y_axis.cross(up).normalized()
	var z_axis := x_axis.cross(y_axis).normalized()
	# box 的局部 Y 轴对准梁方向。
	var basis := Basis(x_axis, y_axis, z_axis)
	box(key, mat, (a + b) * 0.5, Vector3(width, length, height), basis, color, uv_scale)

## 追加一个引擎自带的 PrimitiveMesh（圆柱、球体等）。该流不使用顶点色。
func primitive(key: String, mat: Material, mesh: Mesh, xform: Transform3D) -> void:
	var st := stream(key, mat, false)
	st.append_from(mesh, 0, xform)

func commit(parent: Node3D, prefix: String = "CityMesh") -> int:
	var n := 0
	for key in streams.keys():
		var rec: Dictionary = streams[key]
		var st: SurfaceTool = rec["st"]
		var mesh := st.commit()
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "%s_%s" % [prefix, String(key)]
		mi.mesh = mesh
		mi.material_override = rec["mat"] as Material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		parent.add_child(mi)
		n += 1
	streams.clear()
	return n
