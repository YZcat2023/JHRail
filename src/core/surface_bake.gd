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

static func strips(source: Mesh) -> ArrayMesh:
	var data := source.get_faces()
	if data.is_empty():
		return null
	var path := key("edges-v4-", data.to_byte_array())
	var baked: Variant = read(path)
	if not baked is Array:
		baked = _generate(data)
		write(path,baked)
	if baked.is_empty():
		return null
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,baked)
	return result

static func _generate(points: PackedVector3Array) -> Array:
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
			_side(st,a,b,c,n,other[0],seed_value,false)
			_side(st,b,a,other[1],other[0],n,seed_value,true)
	return st.commit_to_arrays() if found else []

static func _side(st: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,n: Vector3,adj: Vector3,seed_value: int,flip: bool) -> void:
	var length_m := a.distance_to(b)
	var altitude := (b-a).normalized().cross(c-a).length()
	var width := minf(0.05,altitude*0.42)
	var inset := width/maxf(altitude,0.000001)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var segments := clampi(ceili(length_m/0.16),1,32)
	var profile := PackedFloat32Array()
	for k in segments+1:
		# Fixed broad wear zones, with occasional nearly untouched sections.
		var level := rng.randf()
		profile.append(0.04 + 0.96*smoothstep(0.23,0.72,level))
	var phase := rng.randf_range(0,100)
	for k in segments:
		for idx in [0,1,2,2,1,3]:
			var step_id: int = k+(idx%2)
			var ratio := float(step_id)/segments
			var along := 1.0-ratio if flip else ratio
			var p := a.lerp(b,ratio)
			var v := 1.0 if idx>=2 else 0.0
			st.set_normal(n)
			st.set_color(Color(adj.x*0.5+0.5,adj.y*0.5+0.5,adj.z*0.5+0.5,profile[segments-step_id if flip else step_id]))
			st.set_uv(Vector2(along*length_m+phase,v))
			st.add_vertex(p.lerp(c,v*inset))
