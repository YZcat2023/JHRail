extends RefCounted

static func mobile_geometry() -> bool:
	return OS.has_feature("mobile") or RenderingServer.get_current_rendering_method() == "mobile" \
			or OS.get_cmdline_user_args().has("--mobile-render") or OS.get_cmdline_args().has("--mobile-render")

# Resolve NVIDIA-only properties dynamically so standard Godot can still import this project.
static func supported(profile: String, report := true) -> bool:
	if profile in ["standard", "enhanced"]:
		return true
	if profile != "rtx" or not ClassDB.class_has_method("Environment", "set_pathtracing_enabled") or not ClassDB.class_has_method("Viewport", "set_use_pathtracing") or not Engine.has_singleton("Streamline"):
		if report:
			push_error("[RTX] Requires NVIDIA-RTX/godot nvidia-pt-dlss with Streamline. No raster fallback.")
		return false
	var sl := Engine.get_singleton("Streamline")
	for feature in ["STREAMLINE_CAPABILITY_DLSS", "STREAMLINE_CAPABILITY_DLSS_RR"]:
		if not ClassDB.class_has_integer_constant("Streamline", feature) or not sl.call("get_capability", ClassDB.class_get_integer_constant("Streamline", feature)):
			if report:
				push_error("[RTX] Missing capability: " + feature)
			return false
	return true

static func configure(vp: Viewport, env: Environment, profile: String) -> bool:
	if profile == "standard":
		return true
	if profile == "enhanced":
		env.sdfgi_cascades = 4
		env.sdfgi_min_cell_size = 0.4
		env.sdfgi_energy = 0.85
		env.sdfgi_enabled = true
		env.ssr_max_steps = 64
		print("[JHRail] Enhanced raster: SDFGI + SSR, not hardware RT")
		return true
	var mode := ClassDB.class_get_integer_constant("Viewport", "SCALING_3D_MODE_DLSS")
	var rr := ClassDB.class_get_integer_constant("RenderingServer", "PT_DENOISER_DLSS_RAY_RECONSTRUCTION")
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.use_taa = false
	vp.set("scaling_3d_mode", mode)
	vp.scaling_3d_scale = 0.66
	vp.set("use_pathtracing", true)
	env.set("pathtracing_samples_per_pixel", 1)
	env.set("pathtracing_max_bounces", 2)
	env.set("pathtracing_sky_shader_enabled", true)
	env.set("pathtracing_denoiser", rr)
	env.set("pathtracing_enabled", true)
	if not env.get("pathtracing_enabled") or not vp.get("use_pathtracing") or vp.scaling_3d_mode != mode or env.get("pathtracing_denoiser") != rr:
		push_error("[RTX] Renderer rejected requested settings")
		return false
	print("[RTX] Requested PT 1 spp / 2 bounces, DLSS Quality + RR; scale=", vp.scaling_3d_scale)
	verify_instances(vp)
	return true

static func verify_instances(vp: Viewport) -> void:
	if not ClassDB.class_has_integer_constant("Viewport", "RENDER_INFO_RT_TLAS_INSTANCES"):
		push_warning("[RTX] No TLAS counter; hardware path unverified")
		return
	var counter := ClassDB.class_get_integer_constant("Viewport", "RENDER_INFO_RT_TLAS_INSTANCES")
	for i in 180:
		await RenderingServer.frame_post_draw
		if not is_instance_valid(vp):
			return
		var count := int(vp.call("get_render_info", Viewport.RENDER_INFO_TYPE_VISIBLE, counter))
		if count > 0:
			print("[RTX] TLAS instances=", count)
			return
	push_error("[RTX] No TLAS instances after 180 frames. Hardware tracing not confirmed.")
