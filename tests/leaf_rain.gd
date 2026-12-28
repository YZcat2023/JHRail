extends SceneTree
## godot_console.exe --rendering-driver d3d12 --resolution 480x270 --fixed-fps 60 --script res://tests/leaf_rain.gd
## 两排相同的叶卡，分别无风和满风。风沿正交相机视线吹，屏幕上的高度差只可能来自雨击。

const Foliage := preload("res://addons/cosmo_tree_gen/core/foliage_gen.gd")
const LEAVES := preload("res://addons/cosmo_tree_gen/shaders/leaves.gdshader")
const CARDS := 32

func _initialize() -> void:
	_run.call_deferred()

func _cards() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var uvs := PackedVector2Array()
	for i in CARDS:
		var base := Vector3((i - 15.5) * 0.05, -0.08, 0)
		Foliage._append_quad(vertices, indices, uvs, base, Vector3.UP * 0.16, Vector3.RIGHT * 0.04)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

func _run() -> void:
	if RenderingServer.get_rendering_device() == null:
		push_error("叶片回归需要图形设备，不能使用 --headless")
		quit(1)
		return
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(480, 270)
	root.msaa_3d = Viewport.MSAA_DISABLED
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 0.9 # 300 px/m
	cam.position.z = 3.0
	cam.environment = Environment.new()
	cam.environment.background_mode = Environment.BG_COLOR
	cam.environment.background_color = Color.BLACK
	cam.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	cam.environment.ambient_light_color = Color.WHITE
	root.add_child(cam)
	var white := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	white.fill(Color.WHITE)
	var texture := ImageTexture.create_from_image(white)
	var mesh := _cards()
	for row in 2:
		var mat := ShaderMaterial.new()
		mat.shader = LEAVES
		mat.set_shader_parameter("albedo_texture", texture)
		PropMeshFactory._apply_wind(mat, float(row), Vector2(0, 1))
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.position.y = 0.15 - row * 0.30
		instance.material_override = mat
		root.add_child(instance)

	var failures := 0
	for rain in [0.0, 0.72, 0.0]:
		RenderingServer.global_shader_parameter_set(&"foliage_weather", Vector3(0, rain, 1))
		for i in 4:
			await RenderingServer.frame_post_draw
		var down := 0
		var rebound := 0
		for frame in (60 if rain > 0 else 4):
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			for i in CARDS:
				var x := 7 + 15 * i
				# 无雨时两行的上沿分别在 66、156，根部分别在 114、204。
				if img.get_pixel(x, 66).r < 0.1:
					down += 1
				if img.get_pixel(x, 65).r > 0.1:
					rebound += 1
				for y in range(60, 84):
					if (img.get_pixel(x, y).r > 0.1) != (img.get_pixel(x, y + 90).r > 0.1):
						failures += 1
				for y in [114, 204]:
					if img.get_pixel(x, y - 1).r < 0.1 or img.get_pixel(x, y).r > 0.1:
						failures += 1
		print("rain=", rain, " down=", down, " rebound=", rebound, " failures=", failures)
		if (down > 0) != (rain > 0) or (rebound > 0) != (rain > 0):
			failures += 1
	quit(1 if failures else 0)
