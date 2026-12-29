extends RefCounted

static func mobile_geometry() -> bool:
	return OS.has_feature("mobile") or RenderingServer.get_current_rendering_method() == "mobile" \
			or OS.get_cmdline_user_args().has("--mobile-render") or OS.get_cmdline_args().has("--mobile-render")

static func supported(profile: String) -> bool:
	return profile in ["standard","enhanced"]

static func configure(vp: Viewport, env: Environment, profile: String) -> bool:
	if profile == "enhanced":
		env.sdfgi_enabled = true
		env.ssr_max_steps = 64
	if not OS.has_feature("windows") or mobile_geometry() or RenderingServer.get_current_rendering_method() != "forward_plus":
		return true
	if not hybrid_supported():
		return true
	var world := vp.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if not world:
		push_error("Missing WorldEnvironment")
		return false
	var effect = load("res://addons/True_Ray_Tracing/RayTracing.gd").new()
	effect.hybrid_mode = true
	effect.enabled = bool(JHRailPrefs.load_data().get("rtx", true))
	vp.set_meta("jh_hybrid", effect)
	effect.rt_radius = 100.0
	var comp := Compositor.new()
	var ensure := func():
		if world.compositor == null:
			world.compositor = comp
		var effects := world.compositor.compositor_effects
		if not effects.has(effect):
			effects.append(effect)
			world.compositor.compositor_effects = effects
			print("[Hybrid] installed ",effect.hybrid_mode)
	ensure.call()
	vp.get_tree().process_frame.connect(ensure)
	return true


static func hybrid_supported() -> bool:
	if not OS.has_feature("windows") or mobile_geometry() or RenderingServer.get_current_rendering_method() != "forward_plus":
		return false
	return bool(load("res://addons/True_Ray_Tracing/RayTracing.gd").hardware_supported())
