extends MeshInstance3D
## A single pass for the main 3D viewport, before transparent weather and HUD.
func _ready() -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return
	var screen := QuadMesh.new()
	screen.size = Vector2(2, 2)
	mesh = screen
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ignore_occlusion_culling = true
	extra_cull_margin = 16384.0
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://src/core/edge_finish.gdshader")
	finish.render_priority = -127
	material_override = finish

func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	visible = camera != null
	if camera != null:
		global_position = camera.global_position
