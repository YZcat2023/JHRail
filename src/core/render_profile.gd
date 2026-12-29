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
	_prepare_rt_materials(vp)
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

static func _prepare_rt_materials(vp: Viewport) -> void:
	var cache := {}
	for node in vp.find_children("*", "GeometryInstance3D", true, false):
		_rt_instance(node, cache)
	vp.get_tree().node_added.connect(func(node: Node):
		if node is GeometryInstance3D and node.get_viewport() == vp:
			_rt_instance.call_deferred(node, cache)
	)

static func _rt_instance(node: Node, cache: Dictionary) -> void:
	if not is_instance_valid(node):
		return
	var geom := node as GeometryInstance3D
	var mesh: Mesh
	if geom is MeshInstance3D:
		mesh = geom.mesh
	elif geom is MultiMeshInstance3D and geom.multimesh != null:
		mesh = geom.multimesh.mesh
	if mesh == null:
		return
	if geom.material_override:
		geom.material_override = _rt_material(geom.material_override, cache)
		return
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i)
		if geom is MeshInstance3D:
			mat = geom.get_active_material(i)
		var compatible := _rt_material(mat, cache)
		if compatible == mat:
			continue
		if geom is MeshInstance3D:
			geom.set_surface_override_material(i, compatible)
		elif mesh.get_surface_count() == 1:
			geom.material_override = compatible

static func _rt_material(mat: Material, cache: Dictionary) -> Material:
	if mat == null:
		return null
	if cache.has(mat):
		return cache[mat]
	if mat is StandardMaterial3D and (mat.detail_enabled or mat.uv1_triplanar or mat.uv2_triplanar):
		# The RT hit shader needs mesh UVs, not the raster triplanar varyings.
		var ground := mat.duplicate() as StandardMaterial3D
		ground.detail_enabled = false
		ground.uv1_triplanar = false
		ground.uv2_triplanar = false
		ground.uv1_world_triplanar = false
		ground.uv2_world_triplanar = false
		ground.cull_mode = BaseMaterial3D.CULL_DISABLED
		cache[mat] = ground
		return ground
	if mat is ShaderMaterial and mat.shader:
		var path := String(mat.shader.resource_path).to_lower()
		if "leaf" in path or "foliage" in path or "grass" in path or "leaves" in path:
			var canopy := StandardMaterial3D.new()
			canopy.cull_mode = BaseMaterial3D.CULL_DISABLED
			canopy.albedo_color = Color("658442")
			canopy.roughness = 0.9
			for uniform in mat.shader.get_shader_uniform_list():
				var key := String(uniform.name)
				if "albedo" in key or "diffuse" in key or "leaf_texture" in key:
					var value: Variant = mat.get_shader_parameter(key)
					if value is Texture2D:
						canopy.albedo_texture = value
						canopy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
						canopy.alpha_scissor_threshold = 0.4
					elif value is Color:
						canopy.albedo_color = value
			cache[mat] = canopy
			return canopy
	cache[mat] = mat
	return mat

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
