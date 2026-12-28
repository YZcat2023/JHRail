extends SceneTree
## godot_console.exe --headless --script res://tests/grass_motion_lod.gd
## 测实际 MultiMesh 提交数量、网格与过渡，不从配置值推算帧率。

const DT := 1.0 / 30.0
var cam := Camera3D.new()
var weather := WeatherSystem.new()
var field := GrassField.new()
var failures := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(label: String, ok: bool) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _advance(speed: float, frames: int, mode := 0) -> void:
	for i in frames:
		cam.position.z += speed * DT / 3.6
		weather._motion_blur.advance(cam, mode, DT)
		field.update_motion_lod(weather.motion_speed_kmh(), DT)

func _layer(quality: String) -> OpenGrass3D:
	var node := OpenGrass3D.new()
	field.add_child(node)
	node.apply_quality(quality)
	node.radius = 32.0
	node.density = 10.0
	node.trails = false
	node.horizon_culling = false
	node._process(DT)
	return node

func _triangles(mm: MultiMesh) -> int:
	return (mm.mesh as ArrayMesh).surface_get_array_index_len(0) / 3

func _run() -> void:
	root.add_child(cam)
	root.add_child(field)
	weather._motion_blur = WeatherSystem.MotionBlur.new()
	var layer := _layer("high")
	field.open_grass = layer
	field._layer_nodes.append(layer)
	var painted := _layer("low")
	field._painted_nodes.append(painted)
	var mm := layer._meshes[0]
	var low := painted._meshes[0]
	var original := mm.mesh
	var far_mesh := layer._meshes[1].mesh
	var far_count := layer._meshes[1].visible_instance_count
	var count := mm.instance_count
	var blades := layer.blade_count()
	_advance(0.0, 3)
	cam.position.z += 500.0
	_advance(0.0, 1)
	_check("teleport", weather.motion_speed_kmh() == 0.0)
	_advance(89.5, 1, 1)
	_check("camera cut", weather.motion_speed_kmh() == 0.0)
	_advance(25.0, 25)
	_check("slow full", mm.visible_instance_count == count and _triangles(mm) == 7 and _triangles(low) == 5)
	_advance(55.0, 20)
	_check("partial density", absf(float(mm.visible_instance_count) / count - 0.8) < 0.01)
	_check("partial geometry", float(layer._material.get_shader_parameter(&"motion_morph")) > 0.0 and mm.mesh == original)
	_advance(89.5, 25)
	_check("fast density", mm.visible_instance_count == ceili(count * 0.6))
	_check("fast geometry", _triangles(mm) == 3 and _triangles(low) == 3)
	_check("painted layer", low.visible_instance_count == ceili(low.instance_count * 0.6))
	_check("far unchanged", layer._meshes[1].mesh == far_mesh and layer._meshes[1].visible_instance_count == far_count)
	_check("no rebuild", layer._meshes[0] == mm and not layer._dirty and layer.blade_count() < blades)
	var fast := mm.visible_instance_count
	_advance(0.0, 1)
	_check("stop fade", mm.visible_instance_count > fast and mm.visible_instance_count < count)
	_advance(0.0, 16)
	_check("stop restored", mm.mesh == original and layer.blade_count() == blades and _triangles(low) == 5)
	_advance(-89.5, 25)
	_check("reverse", mm.visible_instance_count == fast)
	var extra := _layer("high")
	field.quality = "high"
	field._apply_node_quality(extra)
	field._layer_nodes.append(extra)
	extra._process(DT)
	_check("new regional layer at speed", _triangles(extra._meshes[0]) == 3 and extra._meshes[0].visible_instance_count == fast)
	weather._motion_blur.shutter_hz = 0
	_advance(-89.5, 20)
	_check("shutter off", mm.visible_instance_count == count and mm.mesh == original)
	_check("regional layer restored", _triangles(extra._meshes[0]) == 7)
	weather._motion_blur = null
	_check("no compositor", weather.motion_speed_kmh() == 0.0)
	weather.mist.free() # 单测不构建天气场景，雾体尚未挂到节点树上。
	weather.free()
	print("grass motion LOD checks: ", checks, ", failures: ", failures)
	quit(1 if failures else 0)
