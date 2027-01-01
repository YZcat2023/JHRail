extends Node3D
## 三线检修库。重复的梁、窗格、扣件按材质合批，不给每个构件单独挂节点。
const SPACING := 18.0
const STEEL := "344d55"
const GIRDER := "536e76"
const DARK := "1d3038"
const ZINC := "8aa0a7"
const PALE := "b4c6c4"
const TEAL := "296374"
const YELLOW := "f5af24"
const BLACK := "21282a"
const WINDOW := "d4eff5"
const SKYGLASS := "skyglass"
const LAMP := "fff6dc"
const RAIL := "858b8e"
const FLOOR := "floor"
const CRANE := "crane"
const MASK := "shadow_mask"
# 不透明屋面、桁架和墙体遮光；采光带的玻璃不投影。
const TRUSS_CHORD := "truss_chord"
const TRUSS_WEB := "truss_web"
const TRUSS_PAINT := {"truss_chord": "344d55", "truss_web": "536e76"}

var _windows := ShaderMaterial.new()
var _skyglass := ShaderMaterial.new()
var _bulbs := StandardMaterial3D.new()
var _sun := DirectionalLight3D.new()
var _fill := DirectionalLight3D.new()
var _lamps := Node3D.new()
var _env := Environment.new()
var _hour := -1.0

const CRANE_Z := [-24.0, 9.0, 30.0]
const BEAM_Y := 9.16
const BEAM_OFFSET := 1.05
const BANNER_Y := 9.34
const LAMP_ENERGY := 6.0
var _banners := {}
var _ink := Color("c4bcaa")

var floor_paint := ShaderMaterial.new()
var _batches := {}

func build() -> void:
	name = "InspectionHall"
	floor_paint.shader = preload("res://src/ui/garage_floor.gdshader")
	floor_paint.set_shader_parameter("bay_spacing", SPACING)
	floor_paint.set_shader_parameter("epoxy", preload("res://assets/textures/normals/ground_mid_nor_gl.png"))
	floor_paint.set_shader_parameter("concrete", preload("res://assets/textures/concrete/concrete_normal.png"))
	floor_paint.set_shader_parameter("slab", preload("res://assets/textures/concrete/concrete_albedo.png"))
	_windows.shader = preload("res://src/ui/garage_glass.gdshader")
	_skyglass.shader = preload("res://src/ui/garage_sky_glass.gdshader")
	# 轨顶 y=0；沿三条轨道为地沟预留开口。
	for side in [-1, 1]:
		_box(FLOOR, side * SPACING * 0.5, -0.28, 0, SPACING - 1.2, 0.24, 84)
		_box(FLOOR, side * 20.8, -0.28, 0, 4.4, 0.24, 84)
	for i in [-1, 0, 1]:
		_track(i * SPACING)
		_end_door(i * SPACING, -1, i + 2)
		_end_door(i * SPACING, 1, 2 - i)
	for side in [-1, 1]:
		_wall(side)
		_box(STEEL, 0, 7, side * 42, 46, 15, 0.3)
		_box(PALE, 0, 5, side * 41.8, 46, 10, 0.2)
		_box(TEAL, 0, 0.9, side * 41.6, 46, 2.1, 0.25)
	for z in range(-42, 43, 6):
		_truss(z)
	for x in range(-22, 23, 2):
		_box(STEEL, x, 13.95, 0, 0.12, 0.24, 84)
	# 屋面主梁按天窗洞分段，不能整块横铺把四个洞盖死（用户 2026-12-29 追问透光）。
	for seg: Array in [[-20.8, 4.4], [-11.5, 7.8], [0.0, 8.8], [11.5, 7.8], [20.8, 4.4]]:
		_box(GIRDER, seg[0], 14.4, 0, seg[1], 0.32, 84)
	# 天窗是屋面真开口（用户 2026-12-29）：四条 3.2 m 宽的洞，其余铺钢板。
	for hole: float in [-17.0, -6.0, 6.0, 17.0]:
		for side: float in [-1.0, 1.0]:
			_box(STEEL, hole + side * 1.62, 14.28, 0, 0.10, 0.30, 84)
		for z in range(-36, 37, 6):
			_box(STEEL, hole, 14.24, z, 3.2, 0.08, 0.10)
		# 天窗洞上盖真玻璃：半透明、不投影，阳光穿过玻璃照进库内（用户 2026-12-29）。
		_box(SKYGLASS, hole, 14.31, 0, 3.2, 0.04, 84)
	var deck_from := -23.0
	for hole: float in [-17.0, -6.0, 6.0, 17.0]:
		var deck_to: float = hole - 1.6
		_box(STEEL, (deck_from + deck_to) * 0.5, 14.30, 0, deck_to - deck_from, 0.26, 84)
		deck_from = hole + 1.6
	_box(STEEL, (deck_from + 23.0) * 0.5, 14.30, 0, 23.0 - deck_from, 0.26, 84)
	for z in CRANE_Z:
		_crane(z)
	_flush()
	_hanging_lamps()
	_lighting()

func _track(x: float) -> void:
	# 沿轨面连续铺设沟口、槽钢、轨腰和反光踏面。
	_box("0f1a20", x, -1.52, 0, 1.2, 0.12, 84)
	for side in [-1, 1]:
		var rx: float = x + side * 0.754
		_box(DARK, rx, -0.81, 0, 0.36, 1.44, 84)
		_box(STEEL, rx, -0.081, 0, 0.045, 0.126, 84)
		_box(RAIL, rx, -0.018, 0, 0.074, 0.036, 84)
		_box(ZINC, x + side * 0.96, -0.093, 0, 0.06, 0.044, 84)
		for z in range(-41, 42):
			_box(GIRDER, rx, -0.08, z, 0.31, 0.045, 0.17)
		for z in range(-38, 40, 4):
			_box(LAMP, x + side * 0.56, -0.36, z, 0.045, 0.07, 1.55)

func _end_door(x: float, side: int, index: int) -> void:
	var z := side * 41.4
	_box(DARK, x, 3.3, z, 6.6, 7.0, 0.42)
	_box(TEAL, x, 3.2, z - side * 0.24, 6.0, 6.6, 0.2)
	for row in 17:
		_box(STEEL, x, row * 0.39, z - side * 0.36, 6, 0.038, 0.05)
	for i in range(-2, 3):
		_box(WINDOW, x + i * 1.1, 3.4, z - side * 0.4, 0.94, 0.65, 0.08)
	_box(DARK, x, 7.45, z, 6.4, 1.15, 0.33)
	var sign := Label3D.new()
	sign.text = "%02d   检  修  工  位" % index
	sign.font_size = 60
	sign.pixel_size = 0.0105
	sign.outline_size = 0
	sign.shaded = false
	sign.position = Vector3(x, 7.45, z - side * 0.25)
	sign.rotation.y = PI if side > 0 else 0.0
	add_child(sign)

func _wall(side: int) -> void:
	var x := 22.5 * side
	_box(ZINC, x, 7, 0, 0.4, 15, 84)
	_box(PALE, x - side * 0.27, 2.85, 0, 0.18, 6, 84)
	_box(TEAL, x - side * 0.38, 0.85, 0, 0.12, 2.05, 84)
	# 只有窗洞透光；独立投影几何和不透明的室外亮窗分开。
	for band in [[1.34, 2.74], [7.24, 4.22], [13.1, 2.7]]:
		_box(MASK, x, band[0], 0, 0.1, band[1], 84)
	for z in range(-42, 43, 6):
		_box(MASK, x, 7, z, 0.1, 15, 1.0)
		_box(STEEL, x - side * 0.6, 7, z, 0.64, 14, 0.27)
		for s in [-1, 1]:
			_box(DARK, x - side * 0.6, 7, z + s * 0.16, 0.7, 14, 0.06)
		_box(YELLOW, x - side * 0.68, 0.72, z, 0.87, 1.8, 0.62)
		for y in [0.26, 0.94]:
			_box(BLACK, x - side * 0.68, y, z, 0.9, 0.29, 0.66)
		if z == 42:
			continue
		for y in [3.92, 10.56]:
			_box(DARK, x - side * 0.46, y, z + 3, 0.16, 2.64, 5.36)
			_box(MASK, x, y, z + 3, 0.1, 0.12, 5.36)
			for bar in 4:
				_box(MASK, x, y, z + 1.485 + bar * 1.01, 0.1, 2.65, 0.105)
			for i in 5:
				for j in 2:
					_box(WINDOW, x - side * 0.56, y + (j-0.5)*1.21, z + 0.98 + i*1.01, 0.08, 1.13, 0.94)
		# 沿墙的电控箱、通风栅及红色消防管。
		_box(GIRDER, x - side, 0.84, z + 1.24, 1.2, 2, 1.26)
		_box(ZINC, x - side * 1.64, 0.85, z + 1.24, 0.08, 1.84, 1.11)
		for k in 5:
			_box(STEEL, x - side * 1.7, 1.21 + k * 0.08, z + 1.24, 0.04, 0.03, 0.8)
	for y in [5.9, 6.25, 6.6]:
		_box("974d38" if y == 6.6 else STEEL, x - side, y, 0, 0.14, 0.13, 84)
	_box(YELLOW, x - side * 1.25, 8.0, 0, 0.66, 0.75, 84)
	for y in [7.59, 8.41]:
		_box(STEEL, x - side * 1.25, y, 0, 0.85, 0.1, 84)

func _truss(z: float) -> void:
	for y in [12.15, 13.8]:
		_box(TRUSS_CHORD, 0, y, z, 44.4, 0.21, 0.24)
	for i in 22:
		_box(TRUSS_WEB, -21 + i * 2, 13.0, z, 2.57, 0.13, 0.14, 0.69 if i % 2 else -0.69)

func _hanging_lamps() -> void:
	# 吊杆竖直，灯头和光轴绕吊点同向偏转。最低处仍高过桥吊护栏。
	_lamps.name = "WorkLights"
	add_child(_lamps)
	var enamel := StandardMaterial3D.new()
	enamel.albedo_color = Color("41545a")
	enamel.metallic = 0.45
	enamel.roughness = 0.48
	enamel.normal_enabled = true
	enamel.normal_texture = preload("res://assets/textures/normals/concrete_nor_gl.png")
	enamel.normal_scale = 0.19
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color("adbac0")
	const PIVOT_Y := 11.61
	var mounts: Array[Transform3D] = []
	for x in [-15, -5, 5, 15]:
		var tilt := deg_to_rad(-23.0 if abs(x) == 5 else 18.0) * signi(x)
		for z in range(-36, 37, 6):
			var mount := Transform3D(Basis(Vector3.BACK, tilt), Vector3(x, PIVOT_Y, z))
			mounts.append(mount)
			# 中间工位每盏独立投光，侧线合并照明区。
			if abs(x) == 5 or z % 12 == 0:
				var light := SpotLight3D.new()
				_lamps.add_child(light)
				light.transform = mount * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.DOWN * 0.62)
				light.spot_range = 19.0
				light.spot_angle = 35.0 if abs(x) == 5 else 39.0
				light.spot_angle_attenuation = 1.3
				light.spot_attenuation = 0.70
				light.light_color = Color("fff0d6")
				light.light_energy = LAMP_ENERGY
				light.light_volumetric_fog_energy = 7.0
				# 车体要有落地阴影：中间工位整排灯 + 两侧工位各一盏都投影（2048 图集够用）。
				light.shadow_enabled = (abs(x) == 5 and z % 12 == 0) or (abs(x) == 15 and z == 0)
				light.shadow_bias = 0.06
				light.shadow_normal_bias = 1.4
	for part in [[0.033, 0.033, 0.48, 11.82, enamel], [0.155, 0.155, 0.25, 11.52, enamel],
			[0.175, 0.48, 0.30, 11.26, enamel], [0.50, 0.50, 0.072, 11.09, rim],
			[0.46, 0.43, 0.065, 11.05, _bulbs]]:
		var shape := CylinderMesh.new()
		shape.top_radius = part[0]
		shape.bottom_radius = part[1]
		shape.height = part[2]
		shape.radial_segments = 24
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = shape
		batch.instance_count = mounts.size()
		for i in mounts.size():
			var mount := mounts[i]
			if part[3] > PIVOT_Y:
				mount.basis = Basis.IDENTITY
			batch.set_instance_transform(i, mount.translated_local(Vector3.UP * (float(part[3]) - PIVOT_Y)))
		var fixture := MultiMeshInstance3D.new()
		fixture.multimesh = batch
		fixture.material_override = part[4]
		add_child(fixture)

func _crane(z: float) -> void:
	for dz in [-BEAM_OFFSET, BEAM_OFFSET]:
		_box(CRANE, 0, BEAM_Y, z + dz, 43, 0.93, 0.48)
		for y in [8.65, 9.66, 10.4]:
			_box(YELLOW, 0, y, z + dz, 43, 0.085, 0.62 if y < 10.0 else 0.07)
		for x in range(-21, 22, 2):
			_box(YELLOW, x, 10, z + dz, 0.065, 0.85, 0.065)
	var tx := 13.4 if z > 0.0 else -12.4
	_box(STEEL, tx, 10.05, z, 3.5, 0.82, 3.1)
	_box(YELLOW, tx, 10.55, z, 3.0, 0.4, 2.55)
	for dx in [-0.36, 0.36]:
		_box(BLACK, tx + dx, 8.44, z, 0.052, 3.05, 0.052)
	_box(YELLOW, tx, 6.95, z, 1.04, 0.6, 0.55)

## 用真实横梁的局部包围盒，不用固定屏幕热区。被车辆挡住的梁不能点穿。
func pick_crane(camera: Camera3D, pixel: Vector2, cars: Array[AABB]) -> int:
	var origin := camera.project_ray_origin(pixel)
	var ray := camera.project_ray_normal(pixel)
	if ray.y <= 0.0:
		return -1
	var nearest := INF
	var hit := -1
	for i in CRANE_Z.size():
		for side in [-1.0, 1.0]:
			var z: float = CRANE_Z[i] + side * BEAM_OFFSET
			var beam := AABB(Vector3(-21.5, BEAM_Y - 0.56, z - 0.32), Vector3(43, 1.12, 0.64))
			var t := CameraRig.ray_aabb(origin, ray, beam)
			if t >= 0.0 and t < nearest:
				nearest = t
				hit = i
		if _banners.has(i):
			for face: MeshInstance3D in _banners[i].get_children():
				var t := CameraRig.ray_aabb(origin, ray, face.global_transform * face.get_aabb())
				if t >= 0.0 and t < nearest:
					nearest = t
					hit = i
	if hit >= 0:
		for box in cars:
			var t := CameraRig.ray_aabb(origin, ray, box)
			if t >= 0.0 and t < nearest:
				return -1
	return hit

## 一台行车一条横幅，两侧向外排字；中文和西文按实际字宽缩放，不拉伸字形。
func set_banner(index: int, message: String, font: Font) -> void:
	if _banners.has(index):
		_banners[index].free()
		_banners.erase(index)
	if message.is_empty():
		return
	var group := Node3D.new()
	group.name = "CraneBanner%d" % index
	group.position = Vector3(0, BANNER_Y, CRANE_Z[index])
	add_child(group)
	_banners[index] = group
	const SIZE := 96
	var ink := font.get_string_size(message, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE)
	var scale_m := minf(1.15 / maxf(ink.y, 1.0), 38.5 / maxf(ink.x, 1.0))
	var cloth := QuadMesh.new()
	cloth.size = Vector2(maxf(5.0, ink.x * scale_m + 1.8), 1.36)
	var fabric := ShaderMaterial.new()
	fabric.shader = preload("res://src/ui/garage_banner.gdshader")
	fabric.set_shader_parameter("dimensions", cloth.size)
	cloth.material = fabric
	for side in [-1.0, 1.0]:
		var face := MeshInstance3D.new()
		face.mesh = cloth
		face.position.z = side * (BEAM_OFFSET + 0.35)
		face.rotation.y = PI if side < 0.0 else 0.0
		group.add_child(face)
		var lettering := Label3D.new()
		lettering.text = message
		lettering.font = font
		lettering.font_size = SIZE
		lettering.pixel_size = scale_m
		lettering.modulate = _ink
		lettering.outline_size = 0
		lettering.double_sided = false
		lettering.position.z = 0.012
		face.add_child(lettering)

func _box(key: String, x: float, y: float, z: float, w: float, h: float, d: float, tilt := 0.0) -> void:
	if not _batches.has(key):
		_batches[key] = []
	var basis := Basis(Vector3.BACK, tilt) * Basis.from_scale(Vector3(w, h, d))
	_batches[key].append(Transform3D(basis, Vector3(x, y, z)))

func _flush() -> void:
	for key: String in _batches:
		var batch: Array = _batches[key]
		var node := MultiMeshInstance3D.new()
		var mesh := MultiMesh.new()
		mesh.transform_format = MultiMesh.TRANSFORM_3D
		mesh.mesh = BoxMesh.new()
		mesh.instance_count = batch.size()
		for i in batch.size():
			mesh.set_instance_transform(i, batch[i])
		node.multimesh = mesh
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if key in [TRUSS_CHORD, TRUSS_WEB, STEEL, GIRDER]:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if key == CRANE:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if key == MASK:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		elif key == FLOOR:
			node.material_override = floor_paint
		elif key == WINDOW:
			node.material_override = _windows
		elif key == SKYGLASS:
			node.material_override = _skyglass
		elif key == LAMP:
			node.material_override = _bulbs
		elif key == RAIL:
			var steel := StandardMaterial3D.new()
			steel.albedo_color = Color(key)
			steel.roughness = 0.32
			steel.metallic = 0.62
			steel.normal_enabled = true
			steel.normal_texture = preload("res://assets/textures/normals/ground_mid_nor_gl.png")
			steel.normal_scale = 0.13
			steel.uv1_scale = Vector3(0.6, 4.0, 72.0)
			steel.uv1_world_triplanar = true
			steel.uv1_triplanar = true
			node.material_override = steel
		else:
			var mat := ShaderMaterial.new()
			mat.shader = preload("res://src/ui/garage_steel.gdshader")
			var paint_key: String = TRUSS_PAINT.get(key, key)
			mat.set_shader_parameter("paint", Color(YELLOW if key == CRANE else paint_key))
			mat.set_shader_parameter("crane", key == CRANE)
			mat.set_shader_parameter("masonry", key in [PALE, TEAL])
			mat.set_shader_parameter("relief", preload("res://assets/textures/normals/concrete_rough_nor_gl.png") if key in [PALE, TEAL] else preload("res://assets/textures/normals/concrete_nor_gl.png"))
			node.material_override = mat
		add_child(node)
	_batches.clear()

func _lighting() -> void:
	var world := WorldEnvironment.new()
	# 不做天空：天窗上是玻璃，洞外只留纯色底（用户 2026-12-29）。
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color("b6d2da")
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color("dbeaf5")
	_env.tonemap_exposure = 0.86
	_env.tonemap_white = 3.1
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.adjustment_enabled = true
	_env.adjustment_contrast = 1.10
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		# 只在库内做短距体积散射；按需重绘不能依赖上一帧的雾历史。
		_env.volumetric_fog_enabled = true
		_env.volumetric_fog_length = 92.0
		_env.volumetric_fog_detail_spread = 1.1
		_env.volumetric_fog_temporal_reprojection_enabled = false
		_env.volumetric_fog_anisotropy = 0.68
		_env.volumetric_fog_albedo = Color("c0d1d9")
		# 环境注入压到中等，太低整片雾发黑、太高光柱被糊平。
		_env.volumetric_fog_ambient_inject = 0.022
		_env.ssao_enabled = true
		_env.ssao_radius = 1.35
		_env.ssao_intensity = 2.8
		_env.ssr_enabled = true
		_env.ssr_max_steps = 40
		_env.glow_enabled = true
		_env.glow_intensity = 0.48
		# 梁下与高窗一带的浮尘比轨面浓，近车不罩一层灰。
		var dust := FogVolume.new()
		dust.size = Vector3(44, 7.6, 81)
		dust.position.y = 9.4
		var haze := FogMaterial.new()
		haze.density = 0.005
		haze.albedo = Color("d1dadf")
		haze.edge_fade = 0.35
		dust.material = haze
		add_child(dust)
	world.environment = _env
	add_child(world)
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 120.0
	_sun.directional_shadow_pancake_size = 50.0
	# 采光天窗的光柱（丁达尔）：光角收小、体积雾能量加大（用户 2026-12-29 追问）。
	_sun.light_angular_distance = 0.05
	_sun.light_volumetric_fog_energy = 6.5
	add_child(_sun)
	_fill.rotation_degrees = Vector3(-38, -46, 0)
	_fill.light_color = Color("c2e9ff")
	_fill.light_volumetric_fog_energy = 0.0
	add_child(_fill)
	_bulbs.albedo_color = Color("cbcebf")
	_bulbs.emission = Color(LAMP)

## 当地钟点（含分秒）。黎明 05–07、黄昏 17–19：所有发光面、光源与雾共享同一连续相位。
func apply_mobile_high_shadows() -> void:
	# Keep the full hall in shadow; place the orbiting camera's subject
	# (~24 m away) in the second cascade rather than the far half.
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	_sun.directional_shadow_max_distance = 100.0
	_sun.directional_shadow_split_1 = 0.12
	_sun.directional_shadow_split_2 = 0.32
	_sun.directional_shadow_split_3 = 0.56
	_sun.directional_shadow_blend_splits = true
	_sun.shadow_blur = 0.85

func apply_mobile_quality(shadows: bool, glow: bool) -> void:
	_env.glow_enabled = glow
	_env.glow_intensity = 0.48
	if not shadows:
		for light in find_children("*", "Light3D", true, false):
			(light as Light3D).shadow_enabled = false

func set_hour(hour: float) -> bool:
	hour = fposmod(hour, 24.0)
	var night := hour <= 5.0 or hour >= 19.0
	var unchanged := hour == _hour or (night and _hour >= 0.0 and (_hour <= 5.0 or _hour >= 19.0))
	_hour = hour
	if unchanged:
		return false
	var day := smoothstep(5.0, 7.0, hour) * (1.0 - smoothstep(17.0, 19.0, hour))
	var twilight := 4.0 * day * (1.0 - day)
	var warmth := Color("ffbe91") if hour < 12.0 else Color("ff895b")
	var noon := maxf(0.0, sin((hour - 5.0) * PI / 14.0))
	_env.background_color = Color("0b141a").lerp(Color("b6d2da"), day).lerp(warmth, twilight * 0.76)
	_env.ambient_light_color = Color("b7cbec").lerp(Color("dbeaf5"), day).lerp(warmth, twilight * 0.30)
	_env.ambient_light_energy = lerpf(0.14, 0.26, day)
	_fill.light_energy = lerpf(0.17, 0.27, day)
	# 天窗的太阳和体积光共用带投影的平行光，随太阳高度穿过屋面开口与桁架。
	_sun.rotation_degrees = Vector3(-28.0 - noon * 20.0, -90.0 + (hour - 12.0) * 4.5, 0.0)
	_sun.light_color = Color("ffc285").lerp(Color("fff4dc"), noon).lerp(warmth, twilight)
	_sun.light_energy = day * (1.7 + noon * 1.4)
	_sun.visible = day > 0.0
	if _env.volumetric_fog_enabled:
		_env.volumetric_fog_density = lerpf(0.0048, 0.006, day)
	_windows.set_shader_parameter("daylight", day)
	_windows.set_shader_parameter("sunlight", Color.WHITE.lerp(warmth, twilight))
	_skyglass.set_shader_parameter("glow", Color("80add1").lerp(warmth, twilight))
	_skyglass.set_shader_parameter("glow_energy", lerpf(0.02, 0.5, day))
	# 白字是印在布上的油墨，夜间不应比白天更抢眼；不影响灯光和曝光。
	var ink := Color("969183").lerp(Color("c4bcaa"), day)
	if ink != _ink:
		_ink = ink
		for group: Node3D in _banners.values():
			for face: MeshInstance3D in group.get_children():
				(face.get_child(0) as Label3D).modulate = _ink
	var electric := 1.0 - day
	for lamp: SpotLight3D in _lamps.get_children():
		lamp.light_energy = LAMP_ENERGY * electric
	_lamps.visible = electric > 0.0
	_bulbs.emission_enabled = electric > 0.0
	_bulbs.emission_energy_multiplier = 5.6 * electric
	return true
