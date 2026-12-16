# 第三方实现（vendor）：UltimateWeather3D - LightningBolt (MIT License)
# 来源: https://github.com/iammodev/Godot-Weather-System-3D/blob/main/addons/ultimate_weather_3d/systems/environment/lightning_bolt.gd
# 版权: Copyright (c) 2026 Aslan Devecioglu（完整许可见同目录 LICENSE_UltimateWeather3D.txt）
# 本地修改: 着色器 res:// 路径改为本目录；get_viewport()/相机判空、哑渲染器无材质时跳过闪烁以兼容无头模式；_animate_flash 首帧满亮后闪烁衰减（便于即时截图与更接近真实落雷）

extends MeshInstance3D
class_name LightningBolt

## Generates a jagged 3D lightning bolt mesh

func _ready() -> void:
	# Create a custom shader material for the glow effect
	var mat = ShaderMaterial.new()
	mat.shader = load("res://src/weather/lightning/lightning.gdshader")
	material_override = mat
	
	# Disable shadows for performance and look
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func generate(start: Vector3, end: Vector3, segments: int = 15, jaggedness: float = 2.0, width: float = 0.5) -> void:
	var mesh_data = ImmediateMesh.new()
	var points = _calculate_jagged_points(start, end, segments, jaggedness)
	
	mesh_data.clear_surfaces()
	mesh_data.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	
	# Create a ribbon that always faces somewhat towards the camera
	# (For a perfect billboard, we'd do this in the vertex shader, but this is cheaper)
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	var cam_pos = cam.global_position if cam else Vector3.ZERO
	
	for i in range(points.size()):
		var p = points[i]
		var dir_to_cam = (cam_pos - p).normalized()
		var bolt_dir = (end - start).normalized()
		var side = bolt_dir.cross(dir_to_cam).normalized() * width
		
		# UV.x = 0 (left edge), UV.x = 1 (right edge)
		# UV.y = progress along bolt (0 to 1)
		var t = float(i) / float(points.size())
		
		mesh_data.surface_set_uv(Vector2(0.0, t))
		mesh_data.surface_add_vertex(p - side)
		
		mesh_data.surface_set_uv(Vector2(1.0, t))
		mesh_data.surface_add_vertex(p + side)
		
	mesh_data.surface_end()
	mesh = mesh_data
	
	# Force AABB to avoid culling
	custom_aabb = AABB(Vector3(-1000, -1000, -1000), Vector3(2000, 2000, 2000))
	
	_animate_flash()

func _calculate_jagged_points(start: Vector3, end: Vector3, segments: int, jaggedness: float) -> PackedVector3Array:
	var points: PackedVector3Array = []
	points.append(start)
	
	var axis = end - start
	var step = axis / segments
	
	for i in range(1, segments):
		var base_pos = start + (step * i)
		
		# Random offset
		var offset = Vector3(
			randf_range(-jaggedness, jaggedness),
			randf_range(-jaggedness, jaggedness),
			randf_range(-jaggedness, jaggedness)
		)
		points.append(base_pos + offset)
		
	points.append(end)
	return points

func _animate_flash() -> void:
	var mat = material_override as ShaderMaterial
	if mat == null:
		# 无头/哑渲染器下着色器不可用，跳过闪烁并回收，避免空引用报错。
		queue_free()
		return
	# 本地修改：闪电首帧即满亮（原实现 0→1 渐入使刚落雷的 1–2 帧完全透明），随后闪烁衰减。
	mat.set_shader_parameter("alpha", 1.0)
	var tween = create_tween()
	tween.tween_interval(0.06)
	tween.tween_method(func(v): mat.set_shader_parameter("alpha", v), 1.0, 0.55, 0.04)
	tween.tween_method(func(v): mat.set_shader_parameter("alpha", v), 0.55, 1.0, 0.04)
	tween.tween_method(func(v): mat.set_shader_parameter("alpha", v), 1.0, 0.0, 0.22)
	tween.tween_callback(queue_free)
