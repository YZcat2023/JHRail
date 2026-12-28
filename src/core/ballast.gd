extends RefCounted
## Shared tile, in metres. The stone rank in alpha is multiplied by shoulder density.
const TILE := 1.85
const CUT := 0.245
const OFFSETS := [0.0, 0.0, 0.16, 0.38, 0.68, 1.0]

## 每两环间每条横向带两个三角面，中央一带为道床，两侧各一带为边坡。
static func contact_region(face: int) -> String:
	var middle := OFFSETS.size()-1
	var band := absi(((face >> 1) % (2*middle+1))-middle)
	return "ballast_top" if band==0 else ("ballast_slope" if band==1 else "ballast_bench")

static func material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = preload("res://assets/textures/terrain/ballast.png")
	m.normal_texture = preload("res://assets/textures/terrain/ballast_normal.png")
	m.normal_enabled = true
	m.normal_scale = 0.72
	m.albedo_color = Color(0.58, 0.56, 0.53)
	m.roughness = 0.96
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.alpha_scissor_threshold = CUT
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func build(track: TrackPath, top: float, base: float) -> ArrayMesh:
	return _build(track, top, base, false)

## 与 build() 逐顶点、逐三角形完全重合的水洼壳：不抬高几何，只写 UV2 支撑遮罩供着色器挖水洼。
static func build_puddle_shell(track: TrackPath, top: float, base: float) -> ArrayMesh:
	return _build(track, top, base, true)

static func _build(track: TrackPath, top: float, base: float, shell: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var noise := FastNoiseLite.new()
	noise.seed = track.seed_value
	noise.frequency = 0.68
	# Four spans per segment include its midpoint and both boundaries.
	var steps := track.ballast_radius.size() * 4
	var repeats := roundf(track.length / TILE)
	var offsets := OFFSETS
	var density := [1.0, 0.93, 0.57, 0.39, 0.29, 0.19]
	var stride := offsets.size() * 2
	for i in range(steps + 1):
		var t := float(i) / steps
		var s := track.length * t if i < steps or not track.curve.closed else 0.0
		var fr := track.sample_transform(s)
		var radius := track.ballast_radius_at(s)
		var right := fr.basis.x.slide(Vector3.UP).normalized()
		var drift := noise.get_noise_2d(fr.origin.x, fr.origin.z)
		for j in stride:
			var side := -1.0 if j < offsets.size() else 1.0
			var row := mini(j, stride-1-j)
			row = offsets.size()-1-row
			var toe := fr.origin + right * side * 2.95
			var bank := noise.get_noise_2d(toe.x, toe.z)
			var w: float = 2.95 + bank*0.44 + radius*offsets[row]
			var p := fr.origin + right * side * w
			var r := noise.get_noise_2d(p.x, p.z)
			var normal := Vector3.UP
			var a: float = density[row]
			if row == 0:
				w = 1.72 + 0.09*bank
				p = fr * Vector3(side * w, top, 0)
				normal = (fr.basis.y + right * side * 0.11).normalized()
			else:
				p.y = fr.origin.y + base + (0.018 if row == 1 else 0.007)
				if row == 1:
					normal = (normal + right * side * 0.16).normalized()
				elif row < offsets.size()-1:
					# Modulate individual patches independently on the two shoulders.
					a += (r*0.18 + bank*0.09) * (1.0-offsets[row])
			var shade := (0.91 + r * 0.12) * lerpf(1.0, 0.56, sqrt(offsets[row]))
			st.set_color(Color(shade, shade, shade, a))
			st.set_normal(normal)
			st.set_uv(Vector2((side*w + drift*0.23)/TILE, t*repeats + r*0.09))
			if shell:
				# UV2.y: 1=顶面/平台内部，0=边坡及平台内沿；UV2.x: 横向边缘缓冲参数。
				var region := 1.0
				var lateral := 0.0
				if row == 0:
					region = 1.0
					lateral = 0.0 if side < 0.0 else 1.0
				elif row == 1:
					region = 0.0
					lateral = 0.0
				elif row == 2:
					lateral = 0.35
				elif row == 3:
					lateral = 0.65
				elif row == 4:
					lateral = 0.85
				else:
					lateral = 0.0
				st.set_uv2(Vector2(lateral, region))
			st.add_vertex(p)
			if i > 0 and j > 0:
				var k := i*stride+j
				for idx in [k-stride-1, k-1, k-stride, k-stride, k-1, k]:
					st.add_index(idx)
	if not shell:
		st.generate_tangents()
	return st.commit()
