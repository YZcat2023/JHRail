extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var profile := preload("res://src/core/render_profile.gd")
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	world.environment = Environment.new()
	root.add_child(world)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	var cube := MeshInstance3D.new()
	cube.mesh = BoxMesh.new()
	cube.position.z = -3
	root.add_child(cube)
	var addon := Engine.get_singleton("LatencyUpscaling") if Engine.has_singleton("LatencyUpscaling") else null
	print("CHECK ",RenderingServer.get_current_rendering_method()," ",RenderingServer.get_current_rendering_driver_name()," ",root.size," ",RenderingServer.get_video_adapter_name()," hybrid=",profile.hybrid_supported())
	if addon:
		print("CHECK ",addon.is_dlss_supported()," ",addon.get_dlss_status())
		for p in addon.get_property_list():
			if "dlss" in p.name: print("CHECK ",p," ",addon.get(p.name))
		addon.set("dlss_enabled",true)
	profile.configure(root,world.environment,"standard")
	var effect = root.get_meta("jh_hybrid") if root.has_meta("jh_hybrid") else null
	if effect: effect.enabled = true
	for i in 45: await process_frame
	if addon:
		print("CHECK DLSS ",addon.is_dlss_active()," ",addon.get_dlss_status()," ",addon.get_render_size()," -> ",addon.get_target_size())
		addon.set("dlss_enabled",false)
	for i in 10: await process_frame
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	root.scaling_3d_scale = 0.67
	for i in 30: await process_frame
	print("CHECK FSR ",root.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR2," ",root.scaling_3d_scale," DLSS ",addon.get_dlss_status() if addon else "absent"," RT ",effect._jh_dispatched if effect else false)
	quit()
