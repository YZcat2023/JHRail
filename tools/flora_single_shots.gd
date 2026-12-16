extends SceneTree
## Offline D3D12 specimen renderer for regional_flora woody plants.
## Usage:
##   godot_console.exe --path <project> --rendering-driver d3d12 \
##      --script res://tools/flora_single_shots.gd -- --out=<absolute dir> [--only=id1,id2]

const DEFAULT_OUT := "res://captures/regional_flora_single/raw"
const CATALOG_PATH := "res://plugins/regional_flora/data/regions.json"
const PLUGIN_PATH := "res://plugins/regional_flora/plugin.gd"
const IMG_W := 1200
const IMG_H := 1400

var _out_dir := ""
var _only: Array[String] = []
var _sv: SubViewport
var _world: Node3D
var _cam: Camera3D
var _plant: MeshInstance3D
var _key: DirectionalLight3D
var _fill: DirectionalLight3D
var _rim: DirectionalLight3D
var _api: PluginAPI
var _scenery: SceneryGenerator
var _plugin
var _failed: Array[String] = []
var _rendered := 0

func _initialize() -> void:
	_out_dir = ProjectSettings.globalize_path(DEFAULT_OUT)
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out_dir = s.substr(6)
		elif s.begins_with("--only="):
			for sid in s.substr(7).split(",", false):
				var clean := sid.strip_edges()
				if clean != "":
					_only.append(clean)
	_run.call_deferred()

func _wait_frames(n: int) -> void:
	for _i in n:
		await process_frame

func _setup_plugin() -> void:
	_api = PluginAPI.new()
	_scenery = SceneryGenerator.new()
	_scenery.name = "FloraSpecimenScenery"
	root.add_child(_scenery)
	_api.scenery = _scenery
	_api.current_plugin_id = "regional_flora"
	_plugin = load(PLUGIN_PATH).new()
	_plugin.plugin_id = "regional_flora"
	_plugin.api = _api
	_plugin.on_load()
	_plugin.on_enable()

func _make_ground_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
uniform vec3 center_color : source_color = vec3(0.44, 0.51, 0.46);
uniform vec3 edge_color : source_color = vec3(0.61, 0.68, 0.65);
varying vec3 world_pos;
void vertex() { world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float k = smoothstep(2.0, 26.0, length(world_pos.xz));
	ALBEDO = mix(center_color, edge_color, k);
	ROUGHNESS = 0.96;
	SPECULAR = 0.12;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat

func _setup_world() -> void:
	_sv = SubViewport.new()
	_sv.name = "FloraSpecimenViewport"
	_sv.size = Vector2i(IMG_W, IMG_H)
	_sv.own_world_3d = true
	_sv.transparent_bg = false
	_sv.msaa_3d = Viewport.MSAA_4X
	_sv.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	_sv.use_hdr_2d = false
	_sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_sv.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	root.add_child(_sv)

	_world = Node3D.new()
	_world.name = "FloraSpecimenWorld"
	_sv.add_child(_world)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.72, 0.80, 0.76, 1.0)
	env.background_energy_multiplier = 1.0
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.82, 0.84, 1.0)
	env.ambient_light_energy = 0.82
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.tonemap_white = 1.25
	env.ssao_enabled = true
	env.ssao_radius = 1.5
	env.ssao_intensity = 1.6
	env.ssao_power = 1.4
	env.ssao_detail = 0.5
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.06

	var we := WorldEnvironment.new()
	we.environment = env
	_world.add_child(we)

	var pm := PlaneMesh.new()
	pm.size = Vector2(2400.0, 2400.0)
	pm.material = _make_ground_material()
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = pm
	ground.position = Vector3(0.0, -0.015, 0.0)
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(ground)

	_key = DirectionalLight3D.new()
	_key.name = "KeySun"
	_key.light_color = Color(1.0, 0.955, 0.87, 1.0)
	_key.light_energy = 1.34
	_key.shadow_enabled = true
	_key.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_key.directional_shadow_max_distance = 80.0
	_key.directional_shadow_fade_start = 0.82
	_key.directional_shadow_split_1 = 0.10
	_key.directional_shadow_split_2 = 0.24
	_key.directional_shadow_split_3 = 0.52
	_key.shadow_blur = 1.3
	_key.shadow_bias = 0.04
	_key.shadow_normal_bias = 1.2
	_key.light_angular_distance = 0.45
	_world.add_child(_key)
	_key.look_at_from_position(Vector3(-7.0, 12.0, 9.0), Vector3(0.0, 3.0, 0.0), Vector3.UP)

	_fill = DirectionalLight3D.new()
	_fill.name = "FillSky"
	_fill.light_color = Color(0.72, 0.84, 1.0, 1.0)
	_fill.light_energy = 0.28
	_fill.shadow_enabled = false
	_world.add_child(_fill)
	_fill.look_at_from_position(Vector3(9.0, 5.0, 6.0), Vector3(0.0, 2.0, 0.0), Vector3.UP)

	_rim = DirectionalLight3D.new()
	_rim.name = "RimLight"
	_rim.light_color = Color(0.93, 0.97, 1.0, 1.0)
	_rim.light_energy = 0.24
	_rim.shadow_enabled = false
	_world.add_child(_rim)
	_rim.look_at_from_position(Vector3(3.0, 9.0, -11.0), Vector3(0.0, 4.0, 0.0), Vector3.UP)

	_plant = MeshInstance3D.new()
	_plant.name = "Specimen"
	_plant.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_world.add_child(_plant)

	_cam = Camera3D.new()
	_cam.name = "SpecimenCamera"
	_cam.fov = 34.0
	_cam.near = 0.05
	_cam.far = 3000.0
	_cam.current = true
	_world.add_child(_cam)

func _prepare_materials(mesh: Mesh) -> void:
	for si in mesh.get_surface_count():
		var mat := mesh.surface_get_material(si)
		if mat is ShaderMaterial:
			var sm := mat as ShaderMaterial
			sm.set_shader_parameter("season_winter", 0.0)
			sm.set_shader_parameter("season_autumn", 0.0)
			sm.set_shader_parameter("snow_cover", 0.0)
			sm.set_shader_parameter("wind_strength", 0.015)

func _frame_camera(bb: AABB) -> void:
	var w := bb.size.x
	var h := bb.size.y
	var d := bb.size.z
	var r_xz := 0.5 * maxf(w, d)
	var aspect := float(IMG_W) / float(IMG_H)
	var half_v := deg_to_rad(_cam.fov * 0.5)
	var half_h := atan(tan(half_v) * aspect)
	var dist_v := (h * 0.5) / (tan(half_v) * 0.80)
	var dist_h := r_xz / (tan(half_h) * 0.83)
	var dist := maxf(dist_v, dist_h) + r_xz * 0.72
	var center := Vector3(0.0, h * 0.50, 0.0)
	var view_dir := Vector3(0.55, 0.20, 0.81).normalized()
	_cam.position = center + view_dir * dist
	_cam.look_at(center, Vector3.UP)
	_key.directional_shadow_max_distance = clampf(dist * 2.8 + 14.0, 38.0, 180.0)

func _capture(path: String, wait_n: int = 7) -> bool:
	await _wait_frames(wait_n)
	await RenderingServer.frame_post_draw
	var img := _sv.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("empty viewport image for " + path)
		return false
	img.convert(Image.FORMAT_RGBA8)
	var err := img.save_png(path)
	if err != OK:
		push_error("save_png failed for %s: %d" % [path, err])
		return false
	print("[flora_shot] %s | %dx%d | %d bytes" % [path, img.get_width(), img.get_height(), img.get_data().size()])
	return true

func _run() -> void:
	var t0 := Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_setup_plugin()
	_setup_world()
	await _wait_frames(8)

	var raw = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if not (raw is Dictionary):
		push_error("regional_flora catalog parse failed")
		quit(2)
		return
	var jobs: Array[Dictionary] = []
	for rv in (raw as Dictionary).get("regions", []):
		var reg: Dictionary = rv
		var rid := String(reg.get("id", ""))
		var rname := String(reg.get("name", rid))
		for sv in reg.get("species", []):
			var sp: Dictionary = sv
			var form := String(sp.get("form", ""))
			if form != "tree" and form != "shrub":
				continue
			var sid := String(sp.get("id", ""))
			var pid := "flora_%s_%s" % [rid, sid]
			if not _only.is_empty() and not (pid in _only) and not (sid in _only):
				continue
			jobs.append({
				"pid": pid,
				"sid": sid,
				"rid": rid,
				"region_name": rname,
				"name_cn": String(sp.get("name_cn", sid)),
				"latin": String(sp.get("latin", "")),
				"form": form,
				"archetype": String(sp.get("archetype", "")),
			})
	if jobs.is_empty():
		push_error("no matching jobs")
		quit(3)
		return

	print("[flora_shot] driver=%s method=%s adapter=%s jobs=%d out=%s" % [
		RenderingServer.get_current_rendering_driver_name(),
		RenderingServer.get_current_rendering_method(),
		RenderingServer.get_video_adapter_name(),
		jobs.size(), _out_dir,
	])

	var summary: Array[Dictionary] = []
	for ji in jobs.size():
		var job: Dictionary = jobs[ji]
		var pid := String(job["pid"])
		var mesh: Mesh = _plugin._get_mesh(pid, false)
		if mesh == null:
			_failed.append(pid)
			print("[flora_shot] FAILED mesh null: ", pid)
			continue
		_prepare_materials(mesh)
		var bb := mesh.get_aabb()
		_plant.mesh = mesh
		_plant.position = Vector3(
			-(bb.position.x + bb.size.x * 0.5),
			-bb.position.y,
			-(bb.position.z + bb.size.z * 0.5)
		)
		_frame_camera(bb)
		var rel := String(job["rid"]).path_join(String(job["sid"]) + ".png")
		var path := _out_dir.path_join(rel)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var wait_n := 14 if ji == 0 else 6
		var ok := await _capture(path, wait_n)
		if not ok:
			_failed.append(pid)
			continue
		_rendered += 1
		var stats_models: Dictionary = _plugin.get_stats().get("models", {})
		var mst: Dictionary = stats_models.get(pid, {})
		summary.append({
			"pid": pid, "sid": String(job["sid"]), "rid": String(job["rid"]),
			"region_name": String(job["region_name"]),
			"name_cn": String(job["name_cn"]), "latin": String(job["latin"]),
			"form": String(job["form"]), "archetype": String(job["archetype"]),
			"tris_lod0": int(mst.get("tris_lod0", 0)),
			"tris_far": int(mst.get("tris_far", 0)),
			"height_m": float(mst.get("height_m", bb.size.y)),
			"spread_m": float(mst.get("spread_m", maxf(bb.size.x, bb.size.z))),
			"raw_file": rel,
		})
		if ji % 8 == 7 or ji == jobs.size() - 1:
			print("[flora_shot] progress %d/%d | elapsed %.1fs" % [ji + 1, jobs.size(), float(Time.get_ticks_msec() - t0) / 1000.0])

	var manifest_path := _out_dir.path_join("_raw_manifest.json")
	var mf := FileAccess.open(manifest_path, FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify({"img_w": IMG_W, "img_h": IMG_H, "rendered": _rendered, "failed": _failed, "jobs": summary}, "  "))
		mf.close()
	print("[flora_shot] DONE rendered=%d failed=%d elapsed=%.1fs manifest=%s" % [
		_rendered, _failed.size(), float(Time.get_ticks_msec() - t0) / 1000.0, manifest_path
	])
	if not _failed.is_empty():
		print("[flora_shot] FAILED_IDS ", ",".join(PackedStringArray(_failed)))
	quit(0 if _failed.is_empty() else 4)



