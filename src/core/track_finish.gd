extends RefCounted
## Shared track finish. Keep StandardMaterial3D for weather and snow passes.
const Ballast := preload("res://src/core/ballast.gd")
const BEDS := [{"id":"standard","name":"灰色碎石"}, {"id":"aged","name":"陈旧褐砟"}]
const TIES := [{"id":"concrete","name":"混凝土枕"}, {"id":"wood","name":"防腐木枕"}]
static var _grain: Texture2D
static var _grain_normal: Texture2D

static func materials(bed: String, ties: String) -> Dictionary:
	var gravel := Ballast.material()
	if bed == "aged":
		gravel.uv1_scale = Vector3(1.23,1.23,1)
		gravel.normal_scale = 1.12
		gravel.albedo_color = Color(0.48,0.38,0.30)
	var sleeper := StandardMaterial3D.new()
	sleeper.roughness = 0.9
	if ties == "wood":
		if not _grain:
			_make_grain()
		sleeper.albedo_color = Color(0.50,0.44,0.39)
		sleeper.albedo_texture = _grain
		sleeper.normal_enabled = true
		sleeper.normal_texture = _grain_normal
		sleeper.normal_scale = 0.77
		sleeper.vertex_color_use_as_albedo = true
		sleeper.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	else:
		sleeper.albedo_color = Color(0.52,0.50,0.46)
		SurfaceNormalManager.apply_builtin(sleeper,"track_sleeper")
	var head := StandardMaterial3D.new()
	head.albedo_color = Color(0.76,0.78,0.82)
	head.metallic = 1.0
	head.roughness = 0.24
	var body := StandardMaterial3D.new()
	body.albedo_color = Color(0.30,0.20,0.13)
	body.metallic = 0.35
	body.roughness = 0.82
	PropMeshFactory.attach_runoff(head)
	PropMeshFactory.attach_runoff(body)
	return {"rail":head,"rail_rust":body,"sleeper":sleeper,"ballast":gravel,
		"bed_color":gravel.albedo_color,"tie_color":sleeper.albedo_color,
		"bed_style":bed,"sleeper_style":ties}

# Bake once, not per sleeper. Long fibres bend around knots, thin checks
# follow the same displacement field as the grain.
static func _make_grain() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 1588
	noise.frequency = 1
	noise.fractal_octaves = 3
	var img := Image.create(768,256,false,Image.FORMAT_RGB8)
	for y in 256:
		for x in 768:
			var u := x/768.0
			var v := y/256.0
			var bend := noise.get_noise_2d(u*3,v*2)*0.023
			var r := Vector2((u-0.31)*8,(v-0.48)*4).length()
			var w := v + bend + 0.058*exp(-r*r*5.0)
			var fibre := noise.get_noise_2d(u*7,w*92)
			var crack := smoothstep(0.42,0.62,noise.get_noise_2d(u*4,w*63))
			var tone := 0.63 + 0.22*fibre + 0.12*noise.get_noise_2d(u*4,w*8)
			tone += 0.055*sin(380*w) + 0.065*noise.get_noise_2d(x,y)
			tone -= 0.4*crack + exp(-r*r*25)*(0.18+0.12*cos(r*104))
			img.set_pixel(x,y,Color(tone,tone*0.82,tone*0.69))
	img.generate_mipmaps()
	_grain = ImageTexture.create_from_image(img)
	img.bump_map_to_normal_map(2.4)
	img.generate_mipmaps()
	_grain_normal = ImageTexture.create_from_image(img)

static func bearer(length: float, seed_index: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shift := fposmod(seed_index*0.381966,1.0)
	var shade := 0.76 + 0.24*shift
	st.set_color(Color(shade,shade,shade))
	var profile := PackedVector2Array([Vector2(-0.12,-0.396),Vector2(-0.12,-0.198),
		Vector2(-0.109,-0.187),Vector2(0.109,-0.187),Vector2(0.12,-0.198),Vector2(0.12,-0.396)])
	var half := length*0.5
	for i in profile.size():
		var a := profile[i]
		var b := profile[(i+1)%profile.size()]
		var n := Vector3(0,b.x-a.x,a.y-b.y).normalized()
		st.set_normal(n)
		for j in 6:
			var pt := b if j in [2,4,5] else a
			var x := half if j in [1,2,4] else -half
			st.set_uv(Vector2(x/5.8+0.5,0.27+shift*0.46+(pt.x if i==2 else pt.y+0.29)*1.7))
			st.add_vertex(Vector3(x,pt.y,pt.x))
	for side: float in [-1,1]:
		st.set_normal(Vector3.RIGHT*side)
		for j in range(1,profile.size()-1):
			for idx in ([0,j,j+1] if side < 0 else [0,j+1,j]):
				var pt := profile[idx]
				st.set_uv(Vector2(pt.x,pt.y)*2.0)
				st.add_vertex(Vector3(side*half,pt.y,pt.x))
	st.generate_tangents()
	return st.commit()
