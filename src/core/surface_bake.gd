extends RefCounted
const DIR := "user://bake_cache/v3/"
static var hits := 0
static var builds := 0

static func key(prefix: String, data: PackedByteArray) -> String:
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(data)
	return DIR + prefix + digest.finish().hex_encode() + ".bin"

static func read(path: String) -> Variant:
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f and f.get_length() > 8:
			var bytes := f.get_buffer(f.get_length()-4)
			if hash(bytes) == f.get_32():
				hits += 1
				return bytes_to_var(bytes)
	return null

static func write(path: String, value: Variant) -> void:
	builds += 1
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if not f:
		push_error("Bake cache write failed: " + path)
		return
	var bytes := var_to_bytes(value)
	f.store_buffer(bytes)
	f.store_32(hash(bytes))
	f.close()

## 倒角深度基准（米）：按网格自身最大尺寸分级。螺栓/五金件 1.5 mm 级，家具与车辆厘米级，建筑封顶 5 cm。
## 以前所有物体统一 min(0.05, 边高*0.42)，等于 5 cm 的螺丝和 30 m 车体共用同一个倒角，近看只有一条贴平面的亮暗带。
static func base_depth_m(scale_m: float) -> float:
	return clampf(0.0115 * pow(maxf(scale_m, 0.02), 0.62), 0.0035, 0.06)

static func mesh_scale_m(source: Mesh) -> float:
	var aabb := source.get_aabb()
	return maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))

static func strips(source: Mesh) -> ArrayMesh:
	var data := source.get_faces()
	if data.is_empty():
		return null
	var wide := mesh_scale_m(source)
	var path := key("edges-v5-", data.to_byte_array())
	var baked: Variant = read(path)
	if not baked is Array:
		baked = _generate(data, base_depth_m(wide))
		write(path,baked)
	if baked.is_empty():
		return null
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,baked)
	return result

static func _generate(points: PackedVector3Array, base_depth: float) -> Array:
	var pairs := {}
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var found := false
	for i in range(0,points.size(),3):
		var n := (points[i+2]-points[i]).cross(points[i+1]-points[i]).normalized()
		if n.is_zero_approx():
			continue
		for j in 3:
			var a := points[i+j]
			var b := points[i+(j+1)%3]
			var c := points[i+(j+2)%3]
			var reverse := [b,a]
			if not pairs.has(reverse):
				pairs[[a,b]] = [n,c]
				continue
			var other: Array = pairs[reverse]
			pairs.erase(reverse)
			if n.dot(other[0]) > 0.78 or n.dot(other[0]) < -0.99:
				continue
			found = true
			var seed_value := hash([a,b])
			_side(st,a,b,c,n,other[0],seed_value,false,base_depth)
			_side(st,b,a,other[1],other[0],n,seed_value,true,base_depth)
	return st.commit_to_arrays() if found else []

static func edge_segments(length_m: float) -> int:
	return clampi(ceili(length_m / 0.16), 2, 48)

## 一条边上的倒角深度序列（米）：3~10 个深浅不同的“段”，段间平滑过渡、每个截面再抖 ±8%，
## 这样同一条直边上同时存在宽窄不一的倒角，而不是整条边一个固定值。
static func edge_depth_profile(rng: RandomNumberGenerator, segments: int, altitude: float, base_depth: float) -> PackedFloat32Array:
	var knot_count := clampi(int(round(float(segments) / 3.0)), 2, 10)
	var knots: Array[float] = []
	for i in knot_count + 1:
		knots.append(rng.randf_range(0.32, 1.0))
	var profile := PackedFloat32Array()
	for k in segments + 1:
		var t := float(k) / float(maxi(segments, 1)) * float(knot_count)
		var i0 := clampi(int(floor(t)), 0, knot_count)
		var i1 := clampi(i0 + 1, 0, knot_count)
		var level := lerpf(knots[i0], knots[i1], smoothstep(0.0, 1.0, t - float(i0)))
		level = clampf(level * rng.randf_range(0.92, 1.08), 0.22, 1.0)
		profile.append(minf(base_depth * level, altitude * 0.5))
	return profile

static func _side(st: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,n: Vector3,adj: Vector3,seed_value: int,flip: bool,base_depth: float) -> void:
	var length_m := a.distance_to(b)
	var altitude := (b-a).normalized().cross(c-a).length()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ (0x51ed27 if flip else 0)
	var segments := edge_segments(length_m)
	var profile := edge_depth_profile(rng, segments, altitude, base_depth)
	var phase := rng.randf_range(0,100)
	var denom := maxf(base_depth, 0.000001)
	for k in segments:
		for idx in [0,1,2,2,1,3]:
			var step_id: int = k+(idx%2)
			var ratio := float(step_id)/segments
			var along := 1.0-ratio if flip else ratio
			var p := a.lerp(b,ratio)
			var v := 1.0 if idx>=2 else 0.0
			var depth := profile[segments-step_id if flip else step_id]
			st.set_normal(n)
			st.set_color(Color(adj.x*0.5+0.5,adj.y*0.5+0.5,adj.z*0.5+0.5,clampf(depth/denom,0.0,1.0)))
			st.set_uv(Vector2(along*length_m+phase,v))
			st.add_vertex(p.lerp(c,v*(depth/maxf(altitude,0.000001))))
