class_name PuddleLayer
extends MeshInstance3D
## 地面积水（水洼）渲染层：与地形同网格（251×251，4 m 格）贴合起伏地表，+世界坐标程序化着色器（puddle.gdshader）。
## - 随机分布：洼地倾向来自真实地形高度场（当前格低于 24 m 邻域均值 = 易汇水），再叠加由轨道种子偏移的
##   程序化噪声洼地；轨旁排水沟/露土（R 通道）更易汇水，轨道走廊（G 通道）内不生成；
## - 水位由 WeatherModel.standing_water 驱动：水位上升则水洼扩大、合并，下降则收缩、分裂直至消失；
## - 透明湿边与浅水只读深度，通过 PBR 反射环境，不抬高网格。

const Ballast := preload("res://src/core/ballast.gd")

const WORLD_SIZE := 1000.0
const SURFACE_OFFSET := 0.0       # 水洼顶点直接落在地形网格上，不抬高；防 z-fighting 由着色器深度偏置处理
const MASK_RES := 512
const MASK_HALF := WORLD_SIZE * 0.5
const MASK_CELL := WORLD_SIZE / float(MASK_RES)
const CORRIDOR_RADIUS := 18.0
const BASIN_BLUR_RADIUS := 6          # 4 m 格 × 6 ≈ 24 m 邻域均值，判断地形洼地
const BASIN_DEPTH_SCALE := 0.45       # 低于邻域均值多少米视为满强度洼地

var material: ShaderMaterial
var mask_texture: ImageTexture
var mask_digest: int = 0
var mask_stats: Dictionary = {}
var noise_seed: float = 1.37
var has_mask: bool = false
var level: float = 0.0
var _field: TerrainField
var _terrain_version := -99999
var ballast_material: ShaderMaterial
var _ballast_node: MeshInstance3D
var _ballast_mesh: ArrayMesh

func _init() -> void:
	name = "PuddleLayer"
	material = ShaderMaterial.new()
	material.shader = load("res://src/weather/puddle.gdshader")
	material.render_priority = -4  # 透明水洼先于雨花/涟漪绘制
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 24.0
	visible = false

## 地形高度变化（建筑地基/换线重铺）后，按最新高度场重建贴合地面的水洼网格。
func set_terrain(field: TerrainField) -> void:
	_field = field
	_ensure_terrain_mesh(field)

func _ensure_terrain_mesh(field: TerrainField, force: bool = false) -> void:
	if field == null:
		return
	if not force and field.version == _terrain_version and mesh != null:
		return
	field.ensure_baked()
	var cols := TerrainField.COLS
	var rows := TerrainField.ROWS
	var step := TerrainField.CELL_SIZE
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(cols * rows)
	norms.resize(cols * rows)
	uvs.resize(cols * rows)
	for iz in rows:
		var z := -TerrainField.HALF + float(iz) * step
		for ix in cols:
			var x := -TerrainField.HALF + float(ix) * step
			var k := iz * cols + ix
			verts[k] = Vector3(x, field.grid_height(ix, iz) + SURFACE_OFFSET, z)
			norms[k] = field.grid_normal(ix, iz)
			uvs[k] = Vector2(x, z) / 8.0
	var idx := PackedInt32Array()
	idx.resize((cols - 1) * (rows - 1) * 6)
	var t := 0
	for iz in rows - 1:
		for ix in cols - 1:
			if field.should_skip_terrain_cell(ix, iz):
				continue
			var a := iz * cols + ix
			var b := a + 1
			var c := a + cols
			var d := c + 1
			idx[t] = a; idx[t + 1] = b; idx[t + 2] = c
			idx[t + 3] = b; idx[t + 4] = d; idx[t + 5] = c
			t += 6
	idx.resize(t)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = surface
	position = Vector3.ZERO
	_terrain_version = field.version

func _ensure_ballast_node() -> void:
	if _ballast_node != null:
		return
	_ballast_node = MeshInstance3D.new()
	_ballast_node.name = "BallastPuddles"
	_ballast_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ballast_node.extra_cull_margin = 24.0
	_ballast_node.visible = false
	ballast_material = ShaderMaterial.new()
	ballast_material.shader = load("res://src/weather/ballast_puddle.gdshader")
	ballast_material.render_priority = -4
	_ballast_node.material_override = ballast_material
	add_child(_ballast_node)

### 直接复制实际道砟网格（逐顶点、逐三角形重合，不抬高）作为水洼壳；
## UV2 支撑遮罩由着色器把边坡、边缘和道砟外沿排除，水洼只贴在实际道床顶面/外侧平台内部。
func _ensure_ballast_mesh(track: TrackPath) -> void:
	_ensure_ballast_node()
	if track == null or ballast_material == null:
		return
	_ballast_mesh = Ballast.build_puddle_shell(track, TrackBuilder.BALLAST_TOP, TrackBuilder.BALLAST_BASE)
	_ballast_node.mesh = _ballast_mesh
	_ballast_node.visible = visible and level > 0.003

# 按轨道线形烘焙 512² 区域掩码：R = 轨旁汇水倾向（排水沟/露土），G = 轨道走廊阻挡，
## B = 真实地形洼地倾向（低于邻域均值），A = 相对高度。同一线路种子结果完全一致。
func build_for_track(track: TrackPath, field: TerrainField = null) -> void:
	if track == null:
		return
	noise_seed = float(absi(track.seed_value) % 10007) * 0.173 + 1.37
	_ensure_ballast_mesh(track)
	if ballast_material != null:
		ballast_material.set_shader_parameter("noise_seed", noise_seed)
	if field != null:
		_field = field
		_ensure_terrain_mesh(field, true)
	elif mesh == null:
		# 无高度场（仅测试/退化情形）：水平面
		var plane := PlaneMesh.new()
		plane.size = Vector2(WORLD_SIZE, WORLD_SIZE)
		mesh = plane
		position = Vector3(0.0, SURFACE_OFFSET, 0.0)
	var data := PackedByteArray()
	data.resize(MASK_RES * MASK_RES * 4)
	var conc_mean := 0.0
	var conc_max := 0.0
	if field != null:
		field.ensure_baked()
		var cols := TerrainField.COLS
		var rows := TerrainField.ROWS
		var gh := field.grid_heights()
		var R := BASIN_BLUR_RADIUS
		# 水平滑动均值（前缀和）
		var tmp := PackedFloat32Array()
		tmp.resize(cols * rows)
		var row_acc := PackedFloat32Array()
		row_acc.resize(rows * (cols + 1))
		for iz in rows:
			var base := iz * cols
			var rb := iz * (cols + 1)
			row_acc[rb] = 0.0
			for ix in cols:
				row_acc[rb + ix + 1] = row_acc[rb + ix] + gh[base + ix]
		for iz in rows:
			var base := iz * cols
			var rb := iz * (cols + 1)
			for ix in cols:
				var a := maxi(ix - R, 0)
				var b := mini(ix + R + 1, cols)
				tmp[base + ix] = (row_acc[rb + b] - row_acc[rb + a]) / float(b - a)
		# 垂直滑动均值
		var blur := PackedFloat32Array()
		blur.resize(cols * rows)
		var col_acc := PackedFloat32Array()
		col_acc.resize(cols * (rows + 1))
		for ix in cols:
			col_acc[ix] = 0.0
			for iz in rows:
				col_acc[(iz + 1) * cols + ix] = col_acc[iz * cols + ix] + tmp[iz * cols + ix]
		for iz in rows:
			var a := maxi(iz - R, 0)
			var b := mini(iz + R + 1, rows)
			for ix in cols:
				blur[iz * cols + ix] = (col_acc[b * cols + ix] - col_acc[a * cols + ix]) / float(b - a)
		var hr := field.height_range()
		var span := maxf(hr.y - hr.x, 0.01)
		var conc_sum := 0.0
		for iz in MASK_RES:
			var z := (float(iz) + 0.5) * MASK_CELL - MASK_HALF
			var gz := clampi(int(round((z + TerrainField.HALF) / TerrainField.CELL_SIZE)), 0, rows - 1)
			var gbase := gz * cols
			for ix in MASK_RES:
				var x := (float(ix) + 0.5) * MASK_CELL - MASK_HALF
				var gx := clampi(int(round((x + TerrainField.HALF) / TerrainField.CELL_SIZE)), 0, cols - 1)
				var k := gbase + gx
				var conc := clampf((blur[k] - gh[k]) / BASIN_DEPTH_SCALE, 0.0, 1.0)
				var hn := clampf((gh[k] - hr.x) / span, 0.0, 1.0)
				var off := (iz * MASK_RES + ix) * 4
				data[off + 2] = int(round(conc * 255.0))
				data[off + 3] = int(round(hn * 255.0))
				conc_sum += conc
				conc_max = maxf(conc_max, conc)
		conc_mean = conc_sum / float(MASK_RES * MASK_RES)
	# --- 沿轨道扫掠：走廊阻挡 + 轨旁汇水倾向 ---
	var steps := maxi(int(ceil(track.length / 3.0)), 16)
	var half_seg := track.length / float(steps) * 0.5 + MASK_CELL
	for i in steps:
		var s := track.length * float(i) / float(steps)
		var fr := track.sample_transform(s)
		var c := fr.origin
		var ux := Vector3(fr.basis.x.x, 0.0, fr.basis.x.z)
		if ux.length_squared() < 1e-8:
			continue
		ux = ux.normalized()
		var fw := Vector3(-fr.basis.z.x, 0.0, -fr.basis.z.z).normalized()
		var ix0 := clampi(int(floor((c.x - CORRIDOR_RADIUS) / MASK_CELL + MASK_RES * 0.5)), 0, MASK_RES - 1)
		var ix1 := clampi(int(ceil((c.x + CORRIDOR_RADIUS) / MASK_CELL + MASK_RES * 0.5)), 0, MASK_RES - 1)
		var iz0 := clampi(int(floor((c.z - CORRIDOR_RADIUS) / MASK_CELL + MASK_RES * 0.5)), 0, MASK_RES - 1)
		var iz1 := clampi(int(ceil((c.z + CORRIDOR_RADIUS) / MASK_CELL + MASK_RES * 0.5)), 0, MASK_RES - 1)
		for iz in range(iz0, iz1 + 1):
			var z := (float(iz) + 0.5) * MASK_CELL - MASK_HALF
			var dz := z - c.z
			for ix in range(ix0, ix1 + 1):
				var x := (float(ix) + 0.5) * MASK_CELL - MASK_HALF
				var dx := x - c.x
				var lon := dx * fw.x + dz * fw.z
				if absf(lon) > half_seg:
					continue
				var lat := absf(dx * ux.x + dz * ux.z)
				if lat > CORRIDOR_RADIUS:
					continue
				# 走廊阻挡：道砟平台（含半径 3 m 的道砟边坡）以内不生成地面水洼；
				# 道床/平台的薄水洼由 BallastPuddles 薄带负责，地面水洼从道砟外沿 (6.1~7.0 m) 才开始
				var block := 1.0 - smoothstep(6.1, 7.0, lat)
				var prop := smoothstep(3.4, 4.6, lat) * (1.0 - smoothstep(9.0, 18.0, lat))
				var idx := (iz * MASK_RES + ix) * 4
				var b := int(round(block * 255.0))
				var pv := int(round(prop * 255.0))
				if b > data[idx + 1]:
					data[idx + 1] = b
				if pv > data[idx]:
					data[idx] = pv
	# --- 摘要与统计（供测试/日志）---
	var digest := 2166136261
	var blocked_n := 0
	var verge_n := 0
	var total := MASK_RES * MASK_RES
	for i in total:
		var off := i * 4
		var rv := data[off]
		var gv := data[off + 1]
		if gv > 127:
			blocked_n += 1
		elif rv > 64:
			verge_n += 1
		if (i & 7) == 0:
			digest = int((digest ^ (rv + gv * 257 + data[off + 2] * 521 + data[off + 3] * 1031 + i)) * 16777619) & 0x7fffffff
	mask_digest = digest
	mask_stats = {
		"blocked_ratio": float(blocked_n) / float(total),
		"verge_ratio": float(verge_n) / float(total),
		"concavity_mean": conc_mean,
		"concavity_max": conc_max,
	}
	var img := Image.create_from_data(MASK_RES, MASK_RES, false, Image.FORMAT_RGBA8, data)
	img.generate_mipmaps()
	mask_texture = ImageTexture.create_from_image(img)
	material.set_shader_parameter("corridor_mask", mask_texture)
	material.set_shader_parameter("noise_seed", noise_seed)
	has_mask = true
	visible = level > 0.003
	var shell_rings := track.ballast_radius.size() * 4 + 1
	print("[weather] 积水层: 掩码 %d² | 走廊阻挡 %.1f%% | 轨旁汇水 %.1f%% | 洼地均值 %.3f 峰值 %.2f | 道砟水洼壳 %d 环(与道砟重合) | seed=%.2f | 摘要 %d" % [MASK_RES, float(mask_stats["blocked_ratio"]) * 100.0, float(mask_stats["verge_ratio"]) * 100.0, conc_mean, conc_max, shell_rings, noise_seed, digest])
	if _ballast_node != null:
		_ballast_node.visible = visible and _ballast_node.mesh != null

func set_camera(pos: Vector3) -> void:
	if material != null:
		material.set_shader_parameter("cam_pos", pos)
	if ballast_material != null:
		ballast_material.set_shader_parameter("cam_pos", pos)

func update_state(p_level: float, liquid: float, p_wetness: float, elapsed: float, cam: Camera3D, _wind: Vector2, _daylight: float, snow := 0.0) -> void:
	level = clampf(p_level, 0.0, 1.0)
	if material == null:
		return
	if _field != null and _field.version != _terrain_version:
		_ensure_terrain_mesh(_field)
	material.set_shader_parameter("snow_cover", snow)
	material.set_shader_parameter("standing_water", level)
	material.set_shader_parameter("rain_amount", clampf(liquid, 0.0, 1.0))
	material.set_shader_parameter("wetness", clampf(p_wetness, 0.0, 1.0))
	material.set_shader_parameter("time_s", elapsed)
	if ballast_material != null:
		ballast_material.set_shader_parameter("snow_cover", snow)
		ballast_material.set_shader_parameter("standing_water", level)
		ballast_material.set_shader_parameter("rain_amount", clampf(liquid, 0.0, 1.0))
		ballast_material.set_shader_parameter("wetness", clampf(p_wetness, 0.0, 1.0))
		ballast_material.set_shader_parameter("time_s", elapsed)
	if cam != null and is_instance_valid(cam):
		material.set_shader_parameter("cam_pos", cam.global_position)
		if ballast_material != null:
			ballast_material.set_shader_parameter("cam_pos", cam.global_position)
	visible = has_mask and (level > 0.003 or liquid > 0.35) and snow < 0.16
	if _ballast_node != null:
		_ballast_node.visible = visible and _ballast_node.mesh != null and ballast_material != null
