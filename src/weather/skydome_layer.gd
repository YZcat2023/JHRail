extends MeshInstance3D
## GamesNotDeveloped/godot-skydome @ 7eab998cb0c37a6e1a6b00eb251bd4dd0681e6d2
## clouds_2d.gdshaderinc: Marcin Nowak, MPL-2.0 (addons/gnd_skydome/LICENSE).
var mat := ShaderMaterial.new()

func _init() -> void:
	name = "SkydomeClouds"
	mesh = QuadMesh.new()
	mesh.size = Vector2(2,2)
	extra_cull_margin = 16384
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mat.shader = preload("res://src/weather/skydome_layer.gdshader")
	# Near-planar projection: no radial warp or circular clearing overhead.
	mat.set_shader_parameter("cloud_plane_height", 0.02)
	mat.set_shader_parameter("cloud_plane_curve", 0.0)
	mat.set_shader_parameter("cloud_top_fade", 0.0)
	mat.render_priority = -127
	material_override = mat
	for i in 2:
		var noise := FastNoiseLite.new()
		noise.seed = 1357 + i
		noise.frequency = 0.025 + i * 0.024
		var tex := NoiseTexture2D.new()
		tex.seamless = true
		tex.noise = noise
		mat.set_shader_parameter("cloud_tex_a" if i == 0 else "cloud_tex_b",tex)

func sync_sky(direction: Vector3, day: float, amount: float, drift: Vector2, seconds: float) -> void:
	mat.set_shader_parameter("custom_sun_dir",direction)
	mat.set_shader_parameter("daylight",day)
	mat.set_shader_parameter("cloud_coverage",lerpf(.31,1.,amount))
	mat.set_shader_parameter("cloud_opacity",smoothstep(0.,.09,amount)*lerpf(.68,1.,amount))
	mat.set_shader_parameter("cloud_wind_direction",-drift.normalized() if not drift.is_zero_approx() else Vector2.RIGHT)
	mat.set_shader_parameter("cloud_motion_time",drift.length()*.1)
	mat.set_shader_parameter("cloud_evolution_time",seconds*.04)
