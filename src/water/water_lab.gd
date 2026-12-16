extends Node3D
## JHRail 水系实验室：可独立运行的 180 m 地形/水体编辑器。
## 左键 = 当前工具；右键拖动 = 环绕；滚轮 = 缩放；WASD = 平移目标；R = 重置视角。

enum Tool { BROWSE, DIG, RAISE, ADD_LAKE, PICK_START, PICK_END }

const ACCENT := Color(0.36, 0.91, 0.82)
const WARN := Color(1.0, 0.72, 0.38)
const TEXT := Color(0.93, 0.96, 0.98)
const MUTED := Color(0.64, 0.72, 0.79)
const DIM := Color(0.48, 0.57, 0.65)
const SUN_DIR := Vector3(-0.30, 0.54, 0.78)
const SUN_COLOR := Color(1.0, 0.88, 0.72)
const DEMO_LAKE_CENTER := Vector2(-24.0, 10.0)
const DEMO_RIVER_START := Vector2(54.0, -56.0)
const DEMO_RIVER_END := Vector2(24.0, 56.0)

var field: WaterField
var system: WaterSystem
var terrain_instance: MeshInstance3D
var outer_plain: MeshInstance3D
var terrain_material: StandardMaterial3D
var camera: Camera3D
var sun_light: DirectionalLight3D
var world_env: WorldEnvironment

var selected_id: StringName = &""
var active_tool: Tool = Tool.BROWSE
var brush_radius: float = 13.0
var brush_strength: float = 2.6
var wind01: float = 0.32
var gust_enabled: bool = true

var _cam_target := Vector3(10.0, -0.6, 0.0)
var _cam_yaw := 0.26
var _cam_pitch := 0.72
var _cam_dist := 108.0
var _cam_target_goal := Vector3(10.0, -0.6, 0.0)
var _cam_yaw_goal := 0.26
var _cam_pitch_goal := 0.72
var _cam_dist_goal := 108.0

var _mouse_pos := Vector2.ZERO
var _lmb_down := false
var _rmb_down := false
var _edit_accum := 0.0
var _hover_valid := false
var _hover_point := Vector2.ZERO
var _cursor_ring: MeshInstance3D
var _cursor_mat: StandardMaterial3D
var _ring_radius_built := -1.0
var _start_marker: Node3D
var _end_marker: Node3D
var _syncing_ui := false

# UI 节点
var _tool_group: ButtonGroup
var _body_group: ButtonGroup
var _tool_buttons: Dictionary = {}
var _body_buttons: Array = []
var _body_list: VBoxContainer
var _body_title: Label
var _body_kind: Label
var _brush_radius_value: Label
var _brush_strength_value: Label
var _turbidity_slider: HSlider
var _turbidity_value: Label
var _level_slider: HSlider
var _level_value: Label
var _flow_slider: HSlider
var _flow_value: Label
var _flow_hint: Label
var _wind_slider: HSlider
var _wind_value: Label
var _gust_btn: Button
var _channel_label: Label
var _status_label: Label
var _card_title: Label
var _card_wind: Label
var _stat_values: Dictionary = {}
var _left_scroll: ScrollContainer

# 截图/自动验收参数
var _capture_path := ""
var _capture_wait := 2.2
var _capture_wind := NAN
var _capture_turbidity := NAN
var _capture_flow := NAN
var _capture_level := NAN
var _capture_select := ""
var _capture_gust := -1

func _ready() -> void:
	_parse_capture_args()
	_build_world()
	_build_ui()
	_push_camera(true)
	_reset_example(false)
	if not _capture_path.is_empty():
		_run_capture.call_deferred()

# ===================================================================== 场景与环境
func _build_world() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.19, 0.42, 0.78)
	sky_mat.sky_horizon_color = Color(0.74, 0.84, 0.93)
	sky_mat.sky_curve = 0.11
	sky_mat.ground_horizon_color = Color(0.64, 0.72, 0.78)
	sky_mat.ground_bottom_color = Color(0.32, 0.40, 0.43)
	sky_mat.ground_curve = 0.08
	sky_mat.sun_angle_max = 16.0
	sky_mat.sun_curve = 0.08
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.65
	env.ambient_light_energy = 0.58
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.42
	env.glow_strength = 0.95
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.15
	env.fog_enabled = true
	env.fog_light_color = Color(0.69, 0.77, 0.87)
	env.fog_light_energy = 0.55
	env.fog_density = 0.0011
	env.fog_sky_affect = 0.28
	env.fog_aerial_perspective = 0.35
	env.fog_sun_scatter = 0.22
	world_env = WorldEnvironment.new()
	world_env.name = "WaterLabEnvironment"
	world_env.environment = env
	add_child(world_env)

	sun_light = DirectionalLight3D.new()
	sun_light.name = "WaterLabSun"
	sun_light.light_color = SUN_COLOR
	sun_light.light_energy = 2.25
	sun_light.light_angular_distance = 1.0
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun_light.directional_shadow_max_distance = 260.0
	sun_light.directional_shadow_blend_splits = true
	sun_light.shadow_blur = 2.0
	add_child(sun_light)
	sun_light.look_at_from_position(SUN_DIR.normalized() * 120.0, Vector3.ZERO, Vector3.UP)

	camera = Camera3D.new()
	camera.name = "WaterLabCamera"
	camera.fov = 46.0
	camera.near = 0.4
	camera.far = 900.0
	add_child(camera)
	camera.current = true

	var ui_layer := CanvasLayer.new()
	ui_layer.name = "WaterLabUI"
	ui_layer.layer = 20
	add_child(ui_layer)
	set_meta("ui_layer", ui_layer)

	_cursor_mat = StandardMaterial3D.new()
	_cursor_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_cursor_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_cursor_mat.no_depth_test = true
	_cursor_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cursor_mat.albedo_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.9)
	_cursor_ring = MeshInstance3D.new()
	_cursor_ring.name = "BrushRing"
	_cursor_ring.material_override = _cursor_mat
	_cursor_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cursor_ring.visible = false
	add_child(_cursor_ring)
	_start_marker = _build_marker(Color(0.37, 0.92, 0.83))
	_end_marker = _build_marker(Color(1.0, 0.66, 0.34))
	add_child(_start_marker)
	add_child(_end_marker)

func _build_marker(color: Color) -> Node3D:
	var root := Node3D.new()
	root.visible = false
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.no_depth_test = true
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.4
	var pole := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.10
	cm.bottom_radius = 0.22
	cm.height = 4.4
	cm.radial_segments = 10
	cm.rings = 1
	pole.mesh = cm
	pole.material_override = mat
	pole.position.y = 2.2
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(pole)
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.72
	sm.height = 1.44
	sm.radial_segments = 16
	sm.rings = 8
	ball.mesh = sm
	ball.material_override = mat
	ball.position.y = 4.9
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ball)
	return root

func _ensure_terrain_material() -> void:
	if terrain_material != null:
		return
	terrain_material = StandardMaterial3D.new()
	terrain_material.albedo_texture = load("res://assets/textures/terrain/forrest_ground_01_Diffuse_2k.jpg") as Texture2D
	terrain_material.albedo_color = Color(0.94, 0.98, 0.86)
	terrain_material.vertex_color_use_as_albedo = true
	terrain_material.roughness = 0.94
	terrain_material.metallic = 0.0
	terrain_material.metallic_specular = 0.32
	terrain_material.normal_enabled = true
	terrain_material.normal_texture = load("res://assets/textures/terrain/forrest_ground_01_nor_gl_2k.jpg") as Texture2D
	terrain_material.normal_scale = 1.0
	terrain_material.detail_enabled = true
	terrain_material.detail_normal = load("res://assets/textures/normals/ground_mid_nor_gl.png") as Texture2D
	terrain_material.detail_blend_mode = 3
	terrain_material.detail_uv_layer = BaseMaterial3D.DETAIL_UV_2
	terrain_material.uv2_triplanar = true
	terrain_material.uv2_world_triplanar = true
	terrain_material.uv2_scale = Vector3(1.0 / 6.0, 1.0 / 6.0, 1.0 / 6.0)
	terrain_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

func _build_outer_plain() -> void:
	if outer_plain != null:
		return
	_ensure_terrain_material()
	var far := 700.0
	var y := WaterField.EDGE_BASE_Y - 0.002
	var rects := [
		[-far, -WaterField.WORLD_HALF, far, -far],
		[WaterField.WORLD_HALF, -WaterField.WORLD_HALF, far, WaterField.WORLD_HALF],
		[-far, WaterField.WORLD_HALF, far, far],
		[-far, -WaterField.WORLD_HALF, -WaterField.WORLD_HALF, WaterField.WORLD_HALF],
	]
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for r in rects:
		var base := verts.size()
		var x0 := float(r[0]); var z0 := float(r[1]); var x1 := float(r[2]); var z1 := float(r[3])
		for p in [Vector2(x0, z0), Vector2(x1, z0), Vector2(x0, z1), Vector2(x1, z1)]:
			verts.append(Vector3(p.x, y, p.y))
			norms.append(Vector3.UP)
			uvs.append(p / 10.0)
			cols.append(Color(0.80, 0.82, 0.68))
		idx.append_array(PackedInt32Array([base, base + 1, base + 2, base + 1, base + 3, base + 2]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, terrain_material)
	outer_plain = MeshInstance3D.new()
	outer_plain.name = "OuterPlain"
	outer_plain.mesh = mesh
	outer_plain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(outer_plain)

func _rebuild_terrain_mesh() -> void:
	_ensure_terrain_material()
	if terrain_instance == null:
		terrain_instance = MeshInstance3D.new()
		terrain_instance.name = "LabTerrain"
		add_child(terrain_instance)
	var cols := WaterField.COLS
	var rows := WaterField.ROWS
	var heights := field.heights
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols_arr := PackedColorArray()
	var idx := PackedInt32Array()
	verts.resize(WaterField.N)
	norms.resize(WaterField.N)
	uvs.resize(WaterField.N)
	cols_arr.resize(WaterField.N)
	for iz in rows:
		var z := -WaterField.WORLD_HALF + float(iz) * WaterField.CELL_SIZE
		for ix in cols:
			var x := -WaterField.WORLD_HALF + float(ix) * WaterField.CELL_SIZE
			var k := iz * cols + ix
			var h := heights[k]
			verts[k] = Vector3(x, h, z)
			uvs[k] = Vector2(x, z) / 10.0
			var ix0 := maxi(ix - 1, 0); var ix1 := mini(ix + 1, cols - 1)
			var iz0 := maxi(iz - 1, 0); var iz1 := mini(iz + 1, rows - 1)
			var dhx := (heights[iz * cols + ix1] - heights[iz * cols + ix0]) / (float(ix1 - ix0) * WaterField.CELL_SIZE)
			var dhz := (heights[iz1 * cols + ix] - heights[iz0 * cols + ix]) / (float(iz1 - iz0) * WaterField.CELL_SIZE)
			norms[k] = Vector3(-dhx, 1.0, -dhz).normalized()
			var slope := sqrt(dhx * dhx + dhz * dhz)
			var c := Color(0.92, 0.95, 0.86)
			c = c.lerp(Color(0.76, 0.63, 0.44), clampf((-0.55 - h) / 3.2, 0.0, 0.82))
			c = c.lerp(Color(0.85, 0.83, 0.76), clampf((h - 2.3) / 2.6, 0.0, 0.65))
			c = c.lerp(Color(0.70, 0.58, 0.40), clampf((slope - 0.30) / 0.70, 0.0, 0.78))
			c.a = 1.0
			cols_arr[k] = c
	idx.resize((cols - 1) * (rows - 1) * 6)
	var w := 0
	for iz in rows - 1:
		for ix in cols - 1:
			var a := iz * cols + ix
			var b := a + 1
			var c := a + cols
			var d := c + 1
			idx[w] = a; idx[w + 1] = b; idx[w + 2] = c; w += 3
			idx[w] = b; idx[w + 1] = d; idx[w + 2] = c; w += 3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = cols_arr
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, terrain_material)
	terrain_instance.mesh = mesh
	terrain_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

# ===================================================================== 示例场景
func _reset_example(announce: bool = true) -> void:
	field = WaterField.new()
	field.build_default(WaterField.DEFAULT_SEED)
	# 示例湖：主坑 + 两个侧湾，添加湖泊时由 depression_info 找溢流口。
	field.dig_at(Vector2(-24.0, 10.0), 24.0, -3.05)
	field.dig_at(Vector2(-36.0, 20.0), 12.0, -2.15)
	field.dig_at(Vector2(-11.5, 2.0), 10.5, -1.75)
	_ensure_terrain_material()
	if outer_plain == null:
		_build_outer_plain()
	if system == null:
		system = WaterSystem.new()
		system.name = "WaterSystem"
		add_child(system)
	system.setup(field)
	system.set_atmosphere_fog(Color(0.69, 0.77, 0.87), 0.00035)
	system.set_gust_enabled(true)
	system.set_wind(wind01, 62.0)
	_rebuild_terrain_mesh()
	var lake := system.create_lake_from_basin(DEMO_LAKE_CENTER, 0.70, 28.0)
	if lake != null:
		lake.display_name = "镜湖"
		lake.set_turbidity(0.16)
		system.set_water_level(lake.id, lerpf(lake.level_min_m, lake.level_max_m, 0.70))
	var river := system.add_river("青溪")
	system.set_river_start(river, DEMO_RIVER_START)
	system.set_river_end(river, DEMO_RIVER_END)
	var res := system.build_river_channel(river)
	if bool(res.get("ok", false)):
		system.set_turbidity(river.id, 0.22)
		system.set_flow_speed(river.id, 2.1)
	_rebuild_terrain_mesh()
	if lake != null:
		system.set_water_level(lake.id, lake.water_level_m)
		selected_id = lake.id
	elif river != null:
		selected_id = river.id
	else:
		selected_id = &""
	active_tool = Tool.BROWSE
	_edit_accum = 0.0
	_lmb_down = false
	_rebuild_body_list()
	_sync_ui_from_selection()
	_update_markers()
	if announce:
		_set_status("已恢复示例场景：镜湖 + 青溪；可继续挖坑、加湖或重设河道。", ACCENT)

# ===================================================================== 交互与每帧更新
func _input(event: InputEvent) -> void:
	# 鼠标在 UI 上松开时 _unhandled_input 收不到，这里只做状态兜底复位。
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		_mouse_pos = mb.position
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			_lmb_down = false
		elif mb.button_index == MOUSE_BUTTON_RIGHT and not mb.pressed:
			_rmb_down = false
	elif event is InputEventMouseMotion:
		_mouse_pos = (event as InputEventMouseMotion).position

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		_mouse_pos = mb.position
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_down = mb.pressed
			Input.set_default_cursor_shape(Input.CURSOR_DRAG if mb.pressed else Input.CURSOR_ARROW)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			_lmb_down = mb.pressed
			if mb.pressed:
				_on_primary_pressed(mb.position)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cam_dist_goal = clampf(_cam_dist_goal * 0.90, 42.0, 170.0)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cam_dist_goal = clampf(_cam_dist_goal * 1.11, 42.0, 170.0)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_mouse_pos = mm.position
		if _rmb_down:
			_cam_yaw_goal -= mm.relative.x * 0.0052
			_cam_pitch_goal = clampf(_cam_pitch_goal + mm.relative.y * 0.0042, 0.36, 1.34)
	elif event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			if key.keycode == KEY_R:
				_reset_camera()
			elif key.keycode == KEY_ESCAPE and active_tool != Tool.BROWSE:
				_set_active_tool(Tool.BROWSE)
				_set_status("已切回浏览模式。", MUTED)

func _process(delta: float) -> void:
	_update_camera(delta)
	_update_hover()
	if _lmb_down and (active_tool == Tool.DIG or active_tool == Tool.RAISE) and _hover_valid:
		_edit_accum += delta
		if _edit_accum >= 0.045:
			var dh := (-brush_strength if active_tool == Tool.DIG else brush_strength) * _edit_accum
			field.dig_at(_hover_point, brush_radius, dh)
			system.refresh_after_terrain_edit()
			_rebuild_terrain_mesh()
			_edit_accum = 0.0
	_update_cursor_ring()
	if system != null:
		system.camera_world_pos = camera.global_position
		_update_live_ui()

func _update_camera(delta: float) -> void:
	if camera == null:
		return
	var f := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): f.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): f.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): f.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): f.x += 1.0
	if f.length_squared() > 0.001:
		f = f.normalized()
		var cy := cos(_cam_yaw_goal)
		var sy := sin(_cam_yaw_goal)
		var forward := Vector3(-sy, 0.0, -cy)
		var right := Vector3(cy, 0.0, -sy)
		var speed := 27.0 if Input.is_key_pressed(KEY_SHIFT) else 16.0
		_cam_target_goal += (forward * (-f.y) + right * f.x) * speed * delta
		_cam_target_goal.x = clampf(_cam_target_goal.x, -62.0, 62.0)
		_cam_target_goal.z = clampf(_cam_target_goal.z, -62.0, 62.0)
	var k := 1.0 - exp(-10.0 * delta)
	_cam_target = _cam_target.lerp(_cam_target_goal, k)
	_cam_yaw = lerpf(_cam_yaw, _cam_yaw_goal, k)
	_cam_pitch = lerpf(_cam_pitch, _cam_pitch_goal, k)
	_cam_dist = lerpf(_cam_dist, _cam_dist_goal, k)
	_push_camera(false)

func _push_camera(snap: bool) -> void:
	if snap:
		_cam_target = _cam_target_goal
		_cam_yaw = _cam_yaw_goal
		_cam_pitch = _cam_pitch_goal
		_cam_dist = _cam_dist_goal
	var horiz := cos(_cam_pitch) * _cam_dist
	var offset := Vector3(sin(_cam_yaw) * horiz, sin(_cam_pitch) * _cam_dist, cos(_cam_yaw) * horiz)
	if camera != null:
		camera.global_position = _cam_target + offset
		camera.look_at(_cam_target, Vector3.UP)

func _reset_camera() -> void:
	_cam_target_goal = Vector3(10.0, -0.6, 0.0)
	_cam_yaw_goal = 0.26
	_cam_pitch_goal = 0.72
	_cam_dist_goal = 108.0

func _update_hover() -> void:
	_hover_valid = false
	if camera == null or field == null:
		return
	var hit = _pick_ground(_mouse_pos)
	if hit != null:
		_hover_valid = true
		_hover_point = hit

## 屏幕坐标 → 地形高度场交点（光线步进 + 二分）。点击 UI 时不会进入此函数。
func _pick_ground(screen_pos: Vector2):
	if camera == null or field == null:
		return null
	var o := camera.project_ray_origin(screen_pos)
	var d := camera.project_ray_normal(screen_pos)
	if absf(d.y) < 0.0001:
		return null
	var prev := o
	var prev_f := o.y - field.height_at(o.x, o.z)
	var t := 0.0
	while t < 330.0:
		t += 0.75
		var p := o + d * t
		if p.y < -11.0 and d.y > 0.0:
			break
		var f := p.y - field.height_at(p.x, p.z)
		if f <= 0.0 and prev_f > 0.0:
			var lo := prev
			var hi := p
			for _i in 11:
				var mid := (lo + hi) * 0.5
				if mid.y - field.height_at(mid.x, mid.z) > 0.0:
					lo = mid
				else:
					hi = mid
			var hit_p := (lo + hi) * 0.5
			if field.in_bounds(hit_p.x, hit_p.z, 0.5):
				return Vector2(hit_p.x, hit_p.z)
			return null
		prev = p
		prev_f = f
	return null
func _on_primary_pressed(screen_pos: Vector2) -> void:
	var hit = _pick_ground(screen_pos)
	if hit == null:
		_set_status("点击位置在地形范围之外。", WARN)
		return
	var p: Vector2 = hit
	match active_tool:
		Tool.BROWSE:
			var picked := system.pick_body(p)
			if picked != null:
				_select_body(picked.id)
				_set_status("已选中 %s（%s）。" % [picked.display_name, picked.kind_label()], MUTED)
			else:
				_set_status("这里没有水体；点水体、或从左侧列表选择。", MUTED)
		Tool.ADD_LAKE:
			_add_lake_at(p)
		Tool.PICK_START:
			_pick_endpoint(true, p)
		Tool.PICK_END:
			_pick_endpoint(false, p)
		Tool.DIG, Tool.RAISE:
			_edit_accum = 0.0

func _add_lake_at(p: Vector2) -> void:
	var lake := system.create_lake_from_basin(p, 0.70, 28.0)
	if lake == null:
		_set_status(system.last_error if not system.last_error.is_empty() else "这里没有可蓄水的坑。", WARN)
		return
	var idx := system.lakes.size()
	lake.display_name = "湖泊 %d" % idx if idx > 1 else "新湖泊"
	selected_id = lake.id
	active_tool = Tool.BROWSE
	_rebuild_body_list()
	_sync_ui_from_selection()
	_update_markers()
	_set_status("已添加 %s：水位 %.2f m，可调浑浊度与水位。" % [lake.display_name, lake.water_level_m], ACCENT)

func _ensure_target_river() -> WaterRiver:
	var body := system.find_body(selected_id)
	if body is WaterRiver:
		return body as WaterRiver
	if not system.rivers.is_empty():
		var last: WaterRiver = system.rivers[system.rivers.size() - 1]
		_select_body(last.id)
		return last
	var river := system.add_river()
	selected_id = river.id
	_rebuild_body_list()
	_sync_ui_from_selection()
	return river

func _pick_endpoint(is_start: bool, p: Vector2) -> void:
	var river := _ensure_target_river()
	if river == null:
		return
	if is_start:
		system.set_river_start(river, p)
	else:
		system.set_river_end(river, p)
	selected_id = river.id
	active_tool = Tool.BROWSE
	_sync_ui_from_selection()
	_update_markers()
	if river.has_start and river.has_end:
		_finish_river(river)
	else:
		_set_status("已设置%s；%s。" % ["起点" if is_start else "终点", river.flow_unlock_hint()], MUTED)

func _finish_river(river: WaterRiver) -> void:
	var res := system.build_river_channel(river)
	if bool(res.get("ok", false)):
		_rebuild_terrain_mesh()
		active_tool = Tool.BROWSE
		_sync_ui_from_selection()
		_update_markers()
		_set_status("河道已生成：长 %.0f m，流速已解锁。拖动『流速』观察拍岸速度/幅度与浪高变化。" % float(res.get("length_m", 0.0)), ACCENT)
	else:
		_sync_ui_from_selection()
		_update_markers()
		_set_status(String(res.get("reason", "河道生成失败")) + "；流速仍锁定。", WARN)

func _select_body(id: StringName) -> void:
	selected_id = id
	for b in _body_buttons:
		if is_instance_valid(b):
			b.set_pressed_no_signal(b.get_meta("body_id", &"") == selected_id)
	_sync_ui_from_selection()
	_update_markers()

func _set_active_tool(tool: Tool) -> void:
	active_tool = tool
	if tool == Tool.PICK_START or tool == Tool.PICK_END:
		_ensure_target_river()
	_sync_tool_buttons()
	_update_markers()

func _sync_tool_buttons() -> void:
	_syncing_ui = true
	for t in _tool_buttons.keys():
		var btn: Button = _tool_buttons[t]
		if is_instance_valid(btn):
			btn.set_pressed_no_signal(int(t) == int(active_tool))
	_syncing_ui = false

func _update_markers() -> void:
	if system == null:
		return
	var body := system.find_body(selected_id)
	var is_river := body is WaterRiver
	if _start_marker != null:
		_start_marker.visible = is_river and (body as WaterRiver).has_start
		if _start_marker.visible:
			var r: WaterRiver = body as WaterRiver
			_start_marker.position = Vector3(r.start_xz.x, field.height_at(r.start_xz.x, r.start_xz.y) - 0.05, r.start_xz.y)
	if _end_marker != null:
		_end_marker.visible = is_river and (body as WaterRiver).has_end
		if _end_marker.visible:
			var r2: WaterRiver = body as WaterRiver
			_end_marker.position = Vector3(r2.end_xz.x, field.height_at(r2.end_xz.x, r2.end_xz.y) - 0.05, r2.end_xz.y)

func _update_cursor_ring() -> void:
	var show := _hover_valid and (active_tool == Tool.DIG or active_tool == Tool.RAISE or active_tool == Tool.ADD_LAKE)
	_cursor_ring.visible = show
	if not show:
		return
	var rr := brush_radius
	if active_tool == Tool.ADD_LAKE:
		rr = 5.0
	if absf(rr - _ring_radius_built) > 0.01:
		_ring_radius_built = rr
		_cursor_ring.mesh = _build_ring_mesh(rr)
	_cursor_ring.position = Vector3(_hover_point.x, field.height_at(_hover_point.x, _hover_point.y) + 0.14, _hover_point.y)
	var col := ACCENT
	if active_tool == Tool.RAISE:
		col = Color(1.0, 0.84, 0.45)
	elif active_tool == Tool.ADD_LAKE:
		col = Color(0.55, 0.80, 1.0)
	_cursor_mat.albedo_color = Color(col.r, col.g, col.b, 0.92)

func _build_ring_mesh(radius: float) -> ArrayMesh:
	var segs := 72
	var inner := maxf(radius - 0.16, 0.2)
	var outer := radius + 0.16
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for i in segs:
		var a := TAU * float(i) / float(segs)
		var ca := cos(a); var sa := sin(a)
		verts.append(Vector3(ca * inner, 0.0, sa * inner))
		verts.append(Vector3(ca * outer, 0.0, sa * outer))
	for i in segs:
		var a0 := i * 2
		var b0 := ((i + 1) % segs) * 2
		idx.append_array(PackedInt32Array([a0, a0 + 1, b0, a0 + 1, b0 + 1, b0]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

# ===================================================================== UI 构建
func _sb(bg: Color, radius: int = 12, border: Color = Color(1, 1, 1, 0.10), border_w: int = 1, pad: int = 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(border_w)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s

func _style_button(btn: Button, accent: bool = false, fontSize: int = 13) -> void:
	var normal_bg := Color(1, 1, 1, 0.055)
	var hover_bg := Color(1, 1, 1, 0.115)
	var pressed_bg := Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.25) if accent else Color(1, 1, 1, 0.20)
	var pressed_border := Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.95)
	btn.add_theme_stylebox_override("normal", _sb(normal_bg, 9, Color(1, 1, 1, 0.09), 1, 7))
	btn.add_theme_stylebox_override("hover", _sb(hover_bg, 9, Color(1, 1, 1, 0.20), 1, 7))
	btn.add_theme_stylebox_override("pressed", _sb(pressed_bg, 9, pressed_border, 1, 7))
	btn.add_theme_stylebox_override("focus", _sb(Color(0, 0, 0, 0), 9, Color(1, 1, 1, 0.0), 0, 7))
	btn.add_theme_stylebox_override("disabled", _sb(Color(1, 1, 1, 0.025), 9, Color(1, 1, 1, 0.05), 1, 7))
	btn.add_theme_color_override("font_color", TEXT)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", Color(0.88, 1.0, 0.97) if accent else Color.WHITE)
	btn.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	btn.add_theme_color_override("font_focus_color", TEXT)
	btn.add_theme_color_override("font_disabled_color", DIM)
	btn.add_theme_font_size_override("font_size", fontSize)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

func _style_slider(sl: HSlider, accent: bool = true) -> void:
	sl.custom_minimum_size = Vector2(0.0, 22.0)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col := ACCENT if accent else Color(0.70, 0.78, 0.86)
	var bg := _sb(Color(1, 1, 1, 0.11), 3, Color(1, 1, 1, 0.0), 0, 2)
	var fill := _sb(Color(col.r, col.g, col.b, 0.86), 3, Color(1, 1, 1, 0.0), 0, 2)
	sl.add_theme_stylebox_override("slider", bg)
	sl.add_theme_stylebox_override("grabber_area", fill)
	sl.add_theme_stylebox_override("grabber_area_highlight", _sb(Color(col.r, col.g, col.b, 1.0), 3, Color(0, 0, 0, 0), 0, 2))
	sl.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	sl.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	sl.focus_mode = Control.FOCUS_NONE

func _label(text: String, size: int = 13, color: Color = TEXT, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

func _section(parent: VBoxContainer, title: String, note: String = "") -> void:
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 5.0
	parent.add_child(spacer)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var bar := ColorRect.new()
	bar.color = ACCENT
	bar.custom_minimum_size = Vector2(3.0, 15.0)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(bar)
	row.add_child(_label(title, 14, Color(0.94, 0.98, 1.0)))
	parent.add_child(row)
	if not note.is_empty():
		parent.add_child(_label(note, 11, MUTED, true))

func _slider_block(parent: VBoxContainer, title: String, minv: float, maxv: float, stepv: float) -> Array:
	var head := HBoxContainer.new()
	var name_l := _label(title, 13, Color(0.86, 0.91, 0.95))
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_l)
	var val_l := _label("", 13, ACCENT)
	val_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(val_l)
	parent.add_child(head)
	var sl := HSlider.new()
	sl.min_value = minv
	sl.max_value = maxv
	sl.step = stepv
	_style_slider(sl)
	parent.add_child(sl)
	return [head, name_l, val_l, sl]
func _build_ui() -> void:
	var layer: CanvasLayer = get_meta("ui_layer")
	var root := Control.new()
	root.name = "LabUIRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 0.0; root.offset_top = 0.0; root.offset_right = 0.0; root.offset_bottom = 0.0
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	_tool_group = ButtonGroup.new()
	_tool_group.allow_unpress = false
	_body_group = ButtonGroup.new()
	_body_group.allow_unpress = false

	# ---------- 左侧编辑面板 ----------
	var left := PanelContainer.new()
	left.name = "LeftPanel"
	left.anchor_left = 0.0; left.anchor_top = 0.0; left.anchor_right = 0.0; left.anchor_bottom = 1.0
	left.offset_left = 16.0; left.offset_top = 16.0; left.offset_right = 358.0; left.offset_bottom = -16.0
	left.add_theme_stylebox_override("panel", _sb(Color(0.055, 0.075, 0.105, 0.88), 18, Color(1, 1, 1, 0.13), 1, 10))
	root.add_child(left)
	_left_scroll = ScrollContainer.new()
	_left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(_left_scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.custom_minimum_size = Vector2(304.0, 0.0)
	col.add_theme_constant_override("separation", 7)
	_left_scroll.add_child(col)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 8)
	var mark := ColorRect.new()
	mark.color = ACCENT
	mark.custom_minimum_size = Vector2(4.0, 40.0)
	title_row.add_child(mark)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 1)
	titles.add_child(_label("JHRail · 水系实验室", 23, Color(0.95, 0.98, 1.0)))
	titles.add_child(_label("挖坑成湖 · 引水成河 · 风起浪生", 11, MUTED))
	title_row.add_child(titles)
	col.add_child(title_row)

	_section(col, "地形塑造", "先在场景里挖坑，再到下方『添加湖泊』点坑内。按住左键拖动可连续塑形。")
	var tool_row1 := HBoxContainer.new()
	tool_row1.add_theme_constant_override("separation", 6)
	col.add_child(tool_row1)
	for pair in [[Tool.BROWSE, "浏览"], [Tool.DIG, "挖坑"], [Tool.RAISE, "抬升"]]:
		var b := Button.new()
		b.text = String(pair[1]); b.toggle_mode = true; b.button_group = _tool_group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 32.0
		_style_button(b, true, 13)
		b.pressed.connect(_on_tool_button.bind(int(pair[0])))
		tool_row1.add_child(b)
		_tool_buttons[int(pair[0])] = b
	var rb := _slider_block(col, "笔刷半径", 5.0, 24.0, 0.5)
	_brush_radius_value = rb[2]; var sl_r: HSlider = rb[3]
	sl_r.value = brush_radius
	_brush_radius_value.text = "%.1f m" % brush_radius
	sl_r.value_changed.connect(_on_brush_radius_changed)
	var sbk := _slider_block(col, "笔刷强度", 0.8, 5.0, 0.1)
	_brush_strength_value = sbk[2]; var sl_s: HSlider = sbk[3]
	sl_s.value = brush_strength
	_brush_strength_value.text = "%.1f m/s" % brush_strength
	sl_s.value_changed.connect(_on_brush_strength_changed)

	_section(col, "水系工具", "『添加湖泊』需点在挖好的坑里；河流先点『起点』再点『终点』，两点有效后自动挖槽并解锁流速。")
	var tool_row2 := HBoxContainer.new()
	tool_row2.add_theme_constant_override("separation", 6)
	col.add_child(tool_row2)
	for pair in [[Tool.ADD_LAKE, "添加湖泊"], [Tool.PICK_START, "起点"], [Tool.PICK_END, "终点"]]:
		var b := Button.new()
		b.text = String(pair[1]); b.toggle_mode = true; b.button_group = _tool_group
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 32.0
		_style_button(b, true, 13)
		b.pressed.connect(_on_tool_button.bind(int(pair[0])))
		tool_row2.add_child(b)
		_tool_buttons[int(pair[0])] = b
	var new_river_btn := Button.new()
	new_river_btn.text = "新建一条空白河流"
	new_river_btn.custom_minimum_size.y = 30.0
	_style_button(new_river_btn, false, 12)
	new_river_btn.pressed.connect(_on_new_river_pressed)
	col.add_child(new_river_btn)
	_channel_label = _label("", 11, MUTED, true)
	col.add_child(_channel_label)

	_section(col, "风场", "风越大，浪越高、碎波越密，太阳波光越明显；阵风让浪成阵。")
	var wb := _slider_block(col, "风力", 0.0, 100.0, 1.0)
	_wind_value = wb[2]; _wind_slider = wb[3]
	_wind_slider.value = round(wind01 * 100.0)
	_wind_value.text = "%d%% · %.1f m/s" % [int(round(wind01 * 100.0)), WaterBody.wind_to_speed_mps(wind01)]
	_wind_slider.value_changed.connect(_on_wind_changed)
	var grow := HBoxContainer.new()
	grow.add_theme_constant_override("separation", 8)
	col.add_child(grow)
	_gust_btn = Button.new()
	_gust_btn.text = "阵风：开"
	_gust_btn.toggle_mode = true
	_gust_btn.button_pressed = true
	_gust_btn.custom_minimum_size = Vector2(104.0, 28.0)
	_style_button(_gust_btn, true, 12)
	_gust_btn.toggled.connect(_on_gust_toggled)
	grow.add_child(_gust_btn)
	grow.add_child(_label("周期起伏，风越大浪越成阵", 11, MUTED))

	_section(col, "水体列表", "湖泊和河流都属于水系；点击列表项或浏览模式下点击水面切换。")
	_body_list = VBoxContainer.new()
	_body_list.add_theme_constant_override("separation", 5)
	col.add_child(_body_list)

	_section(col, "选中水体")
	_body_title = _label("尚未选择水体", 17, Color(0.95, 0.99, 1.0))
	col.add_child(_body_title)
	_body_kind = _label("用『添加湖泊』或『新建一条空白河流』开始", 11, MUTED)
	col.add_child(_body_kind)
	var tb := _slider_block(col, "浑浊度", 0.0, 100.0, 1.0)
	_turbidity_value = tb[2]; _turbidity_slider = tb[3]
	_turbidity_slider.value_changed.connect(_on_turbidity_changed)
	var lb := _slider_block(col, "水位", 0.0, 1000.0, 1.0)
	_level_value = lb[2]; _level_slider = lb[3]
	_level_slider.value_changed.connect(_on_level_changed)
	var fb := _slider_block(col, "流速", 0.0, 800.0, 5.0)
	_flow_value = fb[2]; _flow_slider = fb[3]
	_flow_slider.value_changed.connect(_on_flow_changed)
	_flow_hint = _label("", 11, MUTED, true)
	col.add_child(_flow_hint)

	var status_box := PanelContainer.new()
	status_box.add_theme_stylebox_override("panel", _sb(Color(0.0, 0.0, 0.0, 0.22), 9, Color(1, 1, 1, 0.06), 1, 8))
	col.add_child(status_box)
	_status_label = _label("准备就绪。", 12, TEXT, true)
	status_box.add_child(_status_label)
	var reset_btn := Button.new()
	reset_btn.text = "恢复示例场景"
	reset_btn.custom_minimum_size.y = 31.0
	_style_button(reset_btn, false, 12)
	reset_btn.pressed.connect(_on_reset_pressed)
	col.add_child(reset_btn)

	# ---------- 右上实时指标卡 ----------
	var card := PanelContainer.new()
	card.name = "MetricsCard"
	card.anchor_left = 1.0; card.anchor_top = 0.0; card.anchor_right = 1.0; card.anchor_bottom = 0.0
	card.offset_left = -338.0; card.offset_top = 16.0; card.offset_right = -16.0; card.offset_bottom = 254.0
	card.add_theme_stylebox_override("panel", _sb(Color(0.055, 0.075, 0.105, 0.86), 18, Color(1, 1, 1, 0.13), 1, 14))
	root.add_child(card)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 6)
	card.add_child(cv)
	cv.add_child(_label("实时水面指标", 11, ACCENT))
	_card_title = _label("—", 19, Color(0.96, 0.99, 1.0))
	cv.add_child(_card_title)
	_card_wind = _label("", 12, MUTED)
	cv.add_child(_card_wind)
	var sep := ColorRect.new()
	sep.color = Color(1, 1, 1, 0.08)
	sep.custom_minimum_size = Vector2(0.0, 1.0)
	cv.add_child(sep)
	for pair in [["wave", "浪高"], ["wavelength", "波长"], ["bank_speed", "拍岸速度"], ["bank_hz", "拍岸频率"], ["bank_amp", "拍岸幅度"], ["sparkle", "波光强度"], ["flow", "河道流速"]]:
		var row := HBoxContainer.new()
		var nl := _label(String(pair[1]), 13, MUTED)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nl)
		var vl := _label("—", 14, Color(0.91, 0.97, 1.0))
		vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(vl)
		cv.add_child(row)
		_stat_values[String(pair[0])] = vl

	# ---------- 底部操作提示 ----------
	var hint_panel := PanelContainer.new()
	hint_panel.name = "HintBar"
	hint_panel.anchor_left = 0.5; hint_panel.anchor_top = 1.0; hint_panel.anchor_right = 0.5; hint_panel.anchor_bottom = 1.0
	hint_panel.offset_left = -300.0; hint_panel.offset_top = -52.0; hint_panel.offset_right = 300.0; hint_panel.offset_bottom = -16.0
	hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.add_theme_stylebox_override("panel", _sb(Color(0.045, 0.06, 0.085, 0.78), 12, Color(1, 1, 1, 0.10), 1, 8))
	root.add_child(hint_panel)
	var hint := _label("左键：当前工具  ·  右键拖动：环绕  ·  滚轮：缩放  ·  W A S D：平移  ·  R：重置视角", 12, Color(0.82, 0.88, 0.93))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_panel.add_child(hint)
func _rebuild_body_list() -> void:
	if _body_list == null:
		return
	for c in _body_list.get_children():
		_body_list.remove_child(c)
		c.queue_free()
	_body_buttons.clear()
	if system == null:
		return
	var bodies := system.all_bodies()
	if bodies.is_empty():
		_body_list.add_child(_label("尚无水体，先从上方工具开始。", 12, DIM))
		return
	for body in bodies:
		var btn := Button.new()
		var wb: WaterBody = body
		btn.text = "●  %s     %s" % [wb.display_name, wb.kind_label()]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.toggle_mode = true
		btn.button_group = _body_group
		btn.set_meta("body_id", wb.id)
		btn.custom_minimum_size.y = 31.0
		_style_button(btn, true, 13)
		btn.set_pressed_no_signal(wb.id == selected_id)
		btn.pressed.connect(_on_body_button_pressed.bind(wb.id))
		_body_list.add_child(btn)
		_body_buttons.append(btn)

func _endpoint_text(p: Vector2) -> String:
	return "(%.0f, %.0f)" % [p.x, p.y]

func _sync_ui_from_selection() -> void:
	if system == null or _turbidity_slider == null:
		return
	var body := system.find_body(selected_id)
	if body == null and not system.all_bodies().is_empty():
		body = system.all_bodies()[0]
		selected_id = body.id
	_syncing_ui = true
	_sync_tool_buttons()
	for b in _body_buttons:
		if is_instance_valid(b):
			b.set_pressed_no_signal(b.get_meta("body_id", &"") == selected_id)
	if body == null:
		_body_title.text = "尚未选择水体"
		_body_kind.text = "用『添加湖泊』或『新建一条空白河流』开始"
		_turbidity_slider.editable = false; _level_slider.editable = false; _flow_slider.editable = false
		_turbidity_value.text = "—"; _level_value.text = "—"; _flow_value.text = "—"
		_channel_label.text = "湖泊先挖坑再添加；河流先点起终点再选流速。"
		_channel_label.add_theme_color_override("font_color", MUTED)
		_flow_hint.text = ""
		_card_title.text = "—"
		_syncing_ui = false
		return
	_body_title.text = body.display_name
	_body_kind.text = "%s · %s" % [body.kind_label(), String(body.id)]
	_turbidity_slider.editable = true
	_turbidity_slider.value = round(body.turbidity * 100.0)
	_turbidity_value.text = "%d%%" % int(round(body.turbidity * 100.0))
	_level_slider.editable = true
	_level_slider.value = round(body.water_level_normalized() * 1000.0)
	_level_value.text = "%.2f m" % body.water_level_m
	if body is WaterRiver:
		var river := body as WaterRiver
		if river.is_flow_unlocked():
			_flow_slider.editable = true
			_flow_slider.value = river.flow_speed_mps() * 100.0
			_flow_value.text = "%.2f m/s" % river.flow_speed_mps()
			_flow_value.add_theme_color_override("font_color", ACCENT)
			_flow_hint.text = "起点 → 终点已生效，沿中心线流动；流速越大，浪高与拍岸速度/幅度/频率越高。"
			_flow_hint.add_theme_color_override("font_color", MUTED)
			_channel_label.text = "河道已生效 · 长 %.0f m · 起点 %s → 终点 %s" % [river.path_length, _endpoint_text(river.start_xz), _endpoint_text(river.end_xz)]
			_channel_label.add_theme_color_override("font_color", ACCENT)
		else:
			_flow_slider.editable = false
			_flow_slider.value = 0.0
			_flow_value.text = "锁定"
			_flow_value.add_theme_color_override("font_color", WARN)
			_flow_hint.text = river.flow_unlock_hint() + "；设置好起点、终点并生成河道后，流速滑杆才会解锁。"
			_flow_hint.add_theme_color_override("font_color", Color(1.0, 0.82, 0.58))
			var st := _endpoint_text(river.start_xz) if river.has_start else "未设置"
			var en := _endpoint_text(river.end_xz) if river.has_end else "未设置"
			_channel_label.text = "起点：%s    终点：%s" % [st, en]
			_channel_label.add_theme_color_override("font_color", WARN)
	else:
		_flow_slider.editable = false
		_flow_slider.value = 0.0
		_flow_value.text = "— 静水"
		_flow_value.add_theme_color_override("font_color", MUTED)
		_flow_hint.text = "湖泊为静水，没有流速；浪高与拍岸由风场驱动。"
		_flow_hint.add_theme_color_override("font_color", MUTED)
		_channel_label.text = "水流工具仅对河流生效；选中河流后用『起点』『终点』在场景中依次点击。"
		_channel_label.add_theme_color_override("font_color", MUTED)
	_syncing_ui = false
	_update_markers()
	_update_live_ui()

func _update_live_ui() -> void:
	if system == null or _card_wind == null:
		return
	var body := system.find_body(selected_id)
	if body == null:
		return
	if _card_title.text != body.display_name:
		_card_title.text = body.display_name
	_card_wind.text = "风场 %d%% · %.1f m/s  ·  阵风%s" % [int(round(system.get_effective_wind01() * 100.0)), system.get_effective_wind_mps(), "开" if gust_enabled else "关"]
	var m := system.get_metrics(selected_id)
	if m.is_empty():
		return
	_stat_values["wave"].text = "%.3f m" % float(m.get("wave_height_m", 0.0))
	_stat_values["wavelength"].text = "%.1f m" % float(m.get("wavelength_m", 0.0))
	_stat_values["bank_speed"].text = "%.2f m/s" % float(m.get("bank_impact_speed_mps", 0.0))
	_stat_values["bank_hz"].text = "%.2f Hz" % float(m.get("bank_impact_hz", 0.0))
	_stat_values["bank_amp"].text = "%.3f m" % float(m.get("bank_amplitude_m", 0.0))
	_stat_values["sparkle"].text = "%d%%" % int(round(float(m.get("sparkle", 0.0)) * 100.0))
	if body is WaterRiver:
		var r := body as WaterRiver
		if r.is_flow_unlocked():
			_stat_values["flow"].text = "%.2f m/s" % r.flow_speed_mps()
			_stat_values["flow"].add_theme_color_override("font_color", Color(0.91, 0.97, 1.0))
		else:
			_stat_values["flow"].text = "锁定"
			_stat_values["flow"].add_theme_color_override("font_color", WARN)
	else:
		_stat_values["flow"].text = "— 静水"
		_stat_values["flow"].add_theme_color_override("font_color", MUTED)

func _set_status(text: String, color: Color = TEXT) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", color)

# ===================================================================== UI 回调
func _on_tool_button(tool: int) -> void:
	if _syncing_ui:
		return
	active_tool = tool
	if active_tool == Tool.PICK_START or active_tool == Tool.PICK_END:
		_ensure_target_river()
		_sync_ui_from_selection()
		_set_status("请在场景中点击河流%s位置（已有%s会自动保留）。" % ["起点" if active_tool == Tool.PICK_START else "终点", "终点" if active_tool == Tool.PICK_START else "起点"], Color(0.82, 0.93, 1.0))
	elif active_tool == Tool.ADD_LAKE:
		_set_status("在已经挖好的坑内点击，系统会检查洼地并添加湖泊。", Color(0.80, 0.92, 1.0))
	elif active_tool == Tool.DIG:
		_set_status("挖坑：在场景中按住左键拖动，笔刷内持续下降；先挖出洼地。", ACCENT)
	elif active_tool == Tool.RAISE:
		_set_status("抬升：按住左键拖动可堆岸、造丘或修整地形。", Color(1.0, 0.90, 0.70))
	else:
		_set_status("浏览：左键点击水面选中；右键拖动环绕；滚轮缩放。", MUTED)
	_sync_tool_buttons()
	_update_markers()

func _on_new_river_pressed() -> void:
	var river := system.add_river()
	if river == null:
		return
	selected_id = river.id
	active_tool = Tool.PICK_START
	_rebuild_body_list()
	_sync_ui_from_selection()
	_set_status("已新建 %s：请在场景中点击河流起点。" % river.display_name, ACCENT)

func _on_body_button_pressed(id: StringName) -> void:
	if _syncing_ui or system == null:
		return
	active_tool = Tool.BROWSE
	_select_body(id)
	_sync_tool_buttons()
	var body := system.find_body(id)
	if body != null:
		_set_status("已选中 %s（%s）。" % [body.display_name, body.kind_label()], MUTED)

func _on_reset_pressed() -> void:
	_reset_example(true)

func _on_brush_radius_changed(v: float) -> void:
	brush_radius = clampf(v, 5.0, 24.0)
	if _brush_radius_value != null:
		_brush_radius_value.text = "%.1f m" % brush_radius
	_ring_radius_built = -1.0

func _on_brush_strength_changed(v: float) -> void:
	brush_strength = clampf(v, 0.8, 5.0)
	if _brush_strength_value != null:
		_brush_strength_value.text = "%.1f m/s" % brush_strength

func _on_wind_changed(v: float) -> void:
	if _syncing_ui:
		return
	wind01 = clampf(v / 100.0, 0.0, 1.0)
	if system != null:
		system.set_wind(wind01)
	if _wind_value != null:
		_wind_value.text = "%d%% · %.1f m/s" % [int(round(wind01 * 100.0)), WaterBody.wind_to_speed_mps(wind01)]

func _on_gust_toggled(on: bool) -> void:
	if _syncing_ui:
		return
	gust_enabled = on
	if system != null:
		system.set_gust_enabled(on)
	if _gust_btn != null:
		_gust_btn.text = "阵风：开" if on else "阵风：关"

func _on_turbidity_changed(v: float) -> void:
	if _syncing_ui or system == null:
		return
	var body := system.find_body(selected_id)
	if body == null:
		return
	system.set_turbidity(selected_id, v / 100.0)
	_turbidity_value.text = "%d%%" % int(round(body.turbidity * 100.0))

func _on_level_changed(ratio: float) -> void:
	if _syncing_ui or system == null:
		return
	var body := system.find_body(selected_id)
	if body == null:
		return
	var lv := lerpf(body.level_min_m, body.level_max_m, clampf(ratio / 1000.0, 0.0, 1.0))
	system.set_water_level(selected_id, lv)
	_level_value.text = "%.2f m" % body.water_level_m

func _on_flow_changed(v: float) -> void:
	if _syncing_ui or system == null:
		return
	var river := system.find_river(selected_id)
	if river == null:
		return
	if not river.is_flow_unlocked():
		_sync_ui_from_selection()
		return
	system.set_flow_speed(selected_id, v / 100.0)
	_flow_value.text = "%.2f m/s" % river.flow_speed_mps()

# ===================================================================== 自动验收截图
func _parse_capture_args() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if not s.begins_with("--"):
			continue
		var body := s.substr(2)
		var eq := body.find("=")
		var key := body if eq < 0 else body.substr(0, eq)
		var val := "1" if eq < 0 else body.substr(eq + 1)
		match key:
			"capture": _capture_path = val
			"capture-wait": _capture_wait = float(val)
			"capture-wind": _capture_wind = float(val)
			"capture-turbidity": _capture_turbidity = float(val)
			"capture-flow": _capture_flow = float(val)
			"capture-level": _capture_level = float(val)
			"capture-select": _capture_select = val.to_lower()
			"capture-gust": _capture_gust = int(val)

func _run_capture() -> void:
	if not _capture_select.is_empty():
		if _capture_select == "river" and not system.rivers.is_empty():
			_select_body(system.rivers[0].id)
		elif _capture_select == "lake" and not system.lakes.is_empty():
			_select_body(system.lakes[0].id)
	if _capture_gust >= 0:
		gust_enabled = _capture_gust != 0
		if _gust_btn != null:
			_syncing_ui = true
			_gust_btn.button_pressed = gust_enabled
			_gust_btn.text = "阵风：开" if gust_enabled else "阵风：关"
			_syncing_ui = false
		system.set_gust_enabled(gust_enabled)
	if not is_nan(_capture_wind):
		wind01 = clampf(_capture_wind, 0.0, 1.0)
		system.set_wind(wind01)
		_syncing_ui = true
		if _wind_slider != null:
			_wind_slider.value = round(wind01 * 100.0)
		_syncing_ui = false
		if _wind_value != null:
			_wind_value.text = "%d%% · %.1f m/s" % [int(round(wind01 * 100.0)), WaterBody.wind_to_speed_mps(wind01)]
	var body := system.find_body(selected_id)
	if body != null:
		if not is_nan(_capture_turbidity):
			system.set_turbidity(selected_id, _capture_turbidity)
		if not is_nan(_capture_level):
			system.set_water_level(selected_id, lerpf(body.level_min_m, body.level_max_m, clampf(_capture_level, 0.0, 1.0)))
		if not is_nan(_capture_flow) and body is WaterRiver:
			system.set_flow_speed(selected_id, _capture_flow)
	_sync_ui_from_selection()
	if _capture_path.is_empty():
		return
	await get_tree().create_timer(_capture_wait).timeout
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var out := _capture_path
	if out.begins_with("res://") or out.begins_with("user://"):
		out = ProjectSettings.globalize_path(out)
	var err := img.save_png(out)
	print("[water_lab] capture=%s size=%dx%d err=%d selected=%s wind=%.2f" % [out, img.get_width(), img.get_height(), err, String(selected_id), wind01])
	get_tree().quit(0 if err == OK else 3)