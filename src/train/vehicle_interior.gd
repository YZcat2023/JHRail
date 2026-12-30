class_name VehicleInterior
extends Node3D
## 极简车内内饰（程序化）：只在「车内视角」显示；进入车内时外侧车体隐藏。
## 车辆本地坐标：原点在车体中心轨面上，+y 向上，车头朝 -z，+x 为车体右侧。

var eye_local := Vector3(0.0, 2.4, 2.0)
## 22B 车厢驾驶位：同一套客车内饰，只是把前端端墙改成带车窗的司机位。
var cab_view := false

static func build(spec: VehicleSpec) -> VehicleInterior:
	var it := VehicleInterior.new()
	it.name = "Interior"
	it.eye_local = eye_local_for(spec)
	if spec != null and spec.interior_scene != "" and ResourceLoader.exists(spec.interior_scene):
		var packed = load(spec.interior_scene)
		if packed is PackedScene:
			var scene := (packed as PackedScene).instantiate()
			if scene is Node3D:
				scene.name = "CustomInterior"
				it.add_child(scene)
				it.visible = false
				return it
	it._build(spec)
	it.visible = false
	return it

## 22B 车厢驾驶位：整段车厢的内饰 + 前端带窗的司机位，眼位在端窗后 1.05 m。
static func cab_eye_local_for(spec: VehicleSpec) -> Vector3:
	var length := spec.length_m if spec != null else 23.5
	var inner_len := length - 3.2
	return Vector3(0.0, 2.52, -(inner_len * 0.5 - 0.95))

static func build_coach_cab(spec: VehicleSpec) -> VehicleInterior:
	var it := VehicleInterior.new()
	it.name = "CoachCabInterior"
	it.cab_view = true
	it._build(spec)
	it.visible = false
	return it

## 与 _build 对应的相机眼位（车身本地坐标），供 CameraRig 定位车内机位。
static func eye_local_for(spec: VehicleSpec) -> Vector3:
	if spec == null:
		return Vector3(0.0, 2.4, 2.0)
	if spec.eye_local_overridden:
		return spec.eye_local
	var length := spec.length_m
	if spec.kind == "powered":
		return Vector3(0.0, 2.62, -length * 0.5 + 0.95 + 1.10)
	if spec.id == "boxcar":
		return Vector3(0.0, 2.36, (length - 2.2) * 0.5 - 1.5)
	if spec.id == "flatcar":
		return Vector3(0.0, 3.08, length * 0.5 - 2.0)
	return Vector3(0.32, 2.52, (length - 3.2) * 0.5 - 1.8)

func get_eye_local() -> Vector3:
	return eye_local

func _build(spec: VehicleSpec) -> void:
	eye_local = eye_local_for(spec)
	if spec.kind == "powered":
		_build_cab(spec.length_m)
	elif spec.id == "boxcar":
		_build_boxcar(spec.length_m)
	elif spec.id == "flatcar":
		_build_flatcar(spec.length_m)
	else:
		_build_coach(spec.length_m, cab_view)

# ---------------- 客车（25G 硬座） ----------------

func _build_coach(length: float, front_window := false) -> void:
	var inner_len := length - 3.2
	var half_l := inner_len * 0.5
	var half_w := 1.42
	var y0 := 1.18
	var y1 := 3.74
	var h := y1 - y0
	var wall := PropMeshFactory.mat(Color(0.74, 0.71, 0.61), 0.85, 0.05)
	var cream := PropMeshFactory.mat(Color(0.80, 0.78, 0.70), 0.9, 0.0)
	var floor_m := PropMeshFactory.mat(Color(0.24, 0.20, 0.15), 0.9, 0.05)
	var seat_m := PropMeshFactory.mat(Color(0.08, 0.27, 0.19), 0.62, 0.08)
	var trim_m := PropMeshFactory.mat(Color(0.30, 0.29, 0.27), 0.55, 0.5)
	var lamp_m := _emissive(Color(1.0, 0.93, 0.78), 2.4)
	# 地板 / 天花板
	_add_box(self, Vector3(half_w * 2.0, 0.08, inner_len), Vector3(0.0, y0, 0.0), floor_m)
	_add_box(self, Vector3(half_w * 2.0, 0.06, inner_len), Vector3(0.0, y1, 0.0), cream)
	# 两端端墙：司机位车厢把前端改成「下裙板 + 窗楣 + 侧柱」，中间留出端窗看线路。
	for sz in [-1.0, 1.0]:
		if front_window and sz < 0.0:
			continue
		_add_box(self, Vector3(half_w * 2.0, h, 0.10), Vector3(0.0, y0 + h * 0.5, sz * (half_l - 0.05)), wall)
	# 侧墙：窗下墙 + 窗楣 + 窗间立柱（窗洞留空，可直接看到车外）
	var win_bottom := 2.14
	var win_top := 2.98
	var span := inner_len - 1.0
	var n_win := 10
	var pitch := span / float(n_win)
	var pillar_w := 0.44
	for sx in [-1.0, 1.0]:
		var wx: float = float(sx) * (half_w - 0.03)
		_add_box(self, Vector3(0.06, win_bottom - y0, inner_len), Vector3(wx, (y0 + win_bottom) * 0.5, 0.0), wall)
		_add_box(self, Vector3(0.06, y1 - win_top, inner_len), Vector3(wx, (win_top + y1) * 0.5, 0.0), wall)
		for i in n_win + 1:
			var pz := -span * 0.5 + pitch * float(i)
			_add_box(self, Vector3(0.075, win_top - win_bottom, pillar_w), Vector3(wx, (win_bottom + win_top) * 0.5, pz), wall)
		# 窗台铜色饰条
		_add_box(self, Vector3(0.05, 0.05, inner_len - 0.4), Vector3(sx * (half_w - 0.075), win_bottom + 0.02, 0.0), trim_m)
	if front_window:
		var end_z := -(half_l - 0.05)
		var ws_bottom := 2.16
		var ws_top := 3.02
		var side_w := 0.28
		_add_box(self, Vector3(half_w * 2.0, ws_bottom - y0, 0.10), Vector3(0.0, (y0 + ws_bottom) * 0.5, end_z), wall)
		_add_box(self, Vector3(half_w * 2.0, y1 - ws_top, 0.10), Vector3(0.0, (ws_top + y1) * 0.5, end_z), wall)
		for sx2 in [-1.0, 1.0]:
			var px: float = float(sx2) * (half_w - side_w * 0.5)
			_add_box(self, Vector3(side_w, ws_top - ws_bottom, 0.10), Vector3(px, (ws_bottom + ws_top) * 0.5, end_z), wall)
		# 司机台 + 座椅：只用客车自己的结构件，不再另做驾驶室模型。
		_add_box(self, Vector3(half_w * 1.7, 0.10, 0.46), Vector3(0.0, y0 + 0.78, end_z + 0.62), trim_m)
		_add_box(self, Vector3(0.52, 0.34, 0.52), Vector3(-0.62, y0 + 0.19, end_z + 1.32), trim_m)
		_add_box(self, Vector3(0.54, 0.70, 0.14), Vector3(-0.62, y0 + 0.62, end_z + 1.58), seat_m)
		_add_light(self, Vector3(0.0, y1 - 0.24, end_z + 1.6), 0.9, 4.5, Color(1.0, 0.93, 0.80))
	# 座椅：两侧各一排，每排双人座
	var seat_pitch := 1.85
	var rows := int(floor((inner_len - 4.2) / seat_pitch)) + 1
	var z_start := -float(rows - 1) * seat_pitch * 0.5
	for r in rows:
		var z := z_start + float(r) * seat_pitch
		if front_window and z < -half_l + 2.8:
			continue
		for sx in [-1.0, 1.0]:
			var cx: float = float(sx) * 0.92
			_add_box(self, Vector3(0.84, 0.34, 0.48), Vector3(cx, y0 + 0.19, z), trim_m)
			_add_box(self, Vector3(0.86, 0.16, 0.58), Vector3(cx, y0 + 0.44, z), seat_m)
			_add_box(self, Vector3(0.86, 0.74, 0.14), Vector3(cx, y0 + 0.88, z + 0.31), seat_m)
	# 顶灯灯带 + 柔和照明
	for sx in [-1.0, 1.0]:
		_add_box(self, Vector3(0.10, 0.04, inner_len - 4.6), Vector3(sx * 0.55, y1 - 0.055, 0.0), lamp_m)
	for lz in [-inner_len * 0.27, 0.0, inner_len * 0.27]:
		_add_light(self, Vector3(0.0, y1 - 0.30, lz), 1.05, 9.5, Color(1.0, 0.92, 0.78))

# ---------------- 棚车 ----------------

func _build_boxcar(length: float) -> void:
	var inner_len := length - 2.2
	var half_l := inner_len * 0.5
	var half_w := 1.32
	var y0 := 1.18
	var y1 := 3.92
	var h := y1 - y0
	var wood := PropMeshFactory.mat(Color(0.33, 0.22, 0.13), 0.88, 0.03)
	var wood_dark := PropMeshFactory.mat(Color(0.21, 0.14, 0.08), 0.9, 0.03)
	var floor_m := PropMeshFactory.mat(Color(0.22, 0.17, 0.12), 0.92, 0.02)
	var roof_m := PropMeshFactory.mat(Color(0.26, 0.25, 0.24), 0.85, 0.1)
	var crate_m := PropMeshFactory.mat(Color(0.42, 0.30, 0.17), 0.85, 0.02)
	var lamp_m := _emissive(Color(1.0, 0.88, 0.68), 2.0)
	_add_box(self, Vector3(half_w * 2.0, 0.08, inner_len), Vector3(0.0, y0, 0.0), floor_m)
	_add_box(self, Vector3(half_w * 2.0, 0.06, inner_len), Vector3(0.0, y1, 0.0), roof_m)
	for sz in [-1.0, 1.0]:
		_add_box(self, Vector3(half_w * 2.0, h, 0.08), Vector3(0.0, y0 + h * 0.5, sz * (half_l - 0.04)), wood)
	for sx in [-1.0, 1.0]:
		var wx: float = float(sx) * (half_w - 0.04)
		_add_box(self, Vector3(0.08, h, inner_len), Vector3(wx, y0 + h * 0.5, 0.0), wood)
		# 内侧木立柱
		var n_ribs := 7
		for i in n_ribs:
			var rz := -half_l + 1.1 + (inner_len - 2.2) * float(i) / float(n_ribs - 1)
			_add_box(self, Vector3(0.05, h - 0.1, 0.14), Vector3(sx * (half_w - 0.105), y0 + h * 0.5, rz), wood_dark)
	# 顶梁
	for i in 6:
		var bz := -half_l + 1.2 + (inner_len - 2.4) * float(i) / 5.0
		_add_box(self, Vector3(half_w * 2.0 - 0.18, 0.10, 0.12), Vector3(0.0, y1 - 0.09, bz), wood_dark)
	# 吊灯 + 照明
	for lz in [-inner_len * 0.25, inner_len * 0.25]:
		_add_box(self, Vector3(0.16, 0.10, 0.36), Vector3(0.0, y1 - 0.20, lz), lamp_m)
		_add_light(self, Vector3(0.0, y1 - 0.55, lz), 0.95, 9.0, Color(1.0, 0.88, 0.70))
	# 几只木箱
	_add_box(self, Vector3(0.95, 0.82, 0.92), Vector3(0.62, y0 + 0.45, 3.35), crate_m)
	_add_box(self, Vector3(0.72, 0.60, 0.70), Vector3(0.55, y0 + 0.34, 2.36), crate_m)
	_add_box(self, Vector3(1.02, 0.78, 0.82), Vector3(-0.58, y0 + 0.43, -4.15), crate_m)

# ---------------- 敞车（露天平车） ----------------

func _build_flatcar(length: float) -> void:
	var half_l := length * 0.5 - 0.45
	var deck_m := PropMeshFactory.mat(Color(0.28, 0.27, 0.26), 0.66, 0.4)
	var bulk_m := PropMeshFactory.mat(Color(0.30, 0.29, 0.28), 0.66, 0.4)
	_add_box(self, Vector3(2.82, 0.07, half_l * 2.0), Vector3(0.0, 1.39, 0.0), deck_m)
	for sz in [-1.0, 1.0]:
		_add_box(self, Vector3(2.82, 0.82, 0.10), Vector3(0.0, 1.42 + 0.41, sz * half_l), bulk_m)
	# 极简货物：几块煤堆
	var coal_m := PropMeshFactory.mat(Color(0.06, 0.06, 0.065), 0.96, 0.0)
	_add_box(self, Vector3(2.2, 0.55, 2.4), Vector3(0.0, 1.43 + 0.275, -1.4), coal_m)
	_add_box(self, Vector3(1.7, 0.38, 1.8), Vector3(0.08, 1.43 + 0.19, -3.6), coal_m)

# ---------------- 机车驾驶室 ----------------

func _build_cab(length: float) -> void:
	var half_w := 1.32
	var y0 := 1.20
	var y1 := 3.62
	var z_front := -length * 0.5 + 0.95
	var z_back := z_front + 4.9
	var zc := (z_front + z_back) * 0.5
	var len_c := z_back - z_front
	var h := y1 - y0
	var wall := PropMeshFactory.mat(Color(0.42, 0.49, 0.42), 0.82, 0.05)
	var cream := PropMeshFactory.mat(Color(0.70, 0.71, 0.64), 0.88, 0.0)
	var floor_m := PropMeshFactory.mat(Color(0.17, 0.17, 0.16), 0.9, 0.05)
	var slate := PropMeshFactory.mat(Color(0.13, 0.14, 0.15), 0.5, 0.25)
	var seat_m := PropMeshFactory.mat(Color(0.20, 0.13, 0.09), 0.72, 0.05)
	var trim_m := PropMeshFactory.mat(Color(0.30, 0.29, 0.27), 0.55, 0.5)
	var lamp_m := _emissive(Color(1.0, 0.93, 0.78), 2.2)
	var gauge_m := _emissive(Color(0.30, 0.68, 0.60), 0.65)
	# 地板 / 天花板 / 后墙
	_add_box(self, Vector3(half_w * 2.0, 0.08, len_c), Vector3(0.0, y0, zc), floor_m)
	_add_box(self, Vector3(half_w * 2.0, 0.06, len_c), Vector3(0.0, y1, zc), cream)
	_add_box(self, Vector3(half_w * 2.0, h, 0.08), Vector3(0.0, y0 + h * 0.5, z_back - 0.04), wall)
	# 前墙：留出挡风玻璃洞（x∈[-0.92,0.92], y∈[2.28,3.14]）
	var ws_x := 0.92
	var ws_bottom := 2.28
	var ws_top := 3.14
	_add_box(self, Vector3(half_w * 2.0, ws_bottom - y0, 0.08), Vector3(0.0, (y0 + ws_bottom) * 0.5, z_front + 0.04), wall)
	_add_box(self, Vector3(half_w * 2.0, y1 - ws_top, 0.08), Vector3(0.0, (ws_top + y1) * 0.5, z_front + 0.04), wall)
	for sx in [-1.0, 1.0]:
		var side_w := half_w - ws_x
		_add_box(self, Vector3(side_w, ws_top - ws_bottom, 0.08), Vector3(sx * (ws_x + side_w * 0.5), (ws_bottom + ws_top) * 0.5, z_front + 0.04), wall)
	# 侧墙：窗下墙 + 窗楣 + 三根立柱
	var win_bottom := 2.24
	var win_top := 3.02
	for sx in [-1.0, 1.0]:
		var wx: float = float(sx) * (half_w - 0.03)
		_add_box(self, Vector3(0.06, win_bottom - y0, len_c), Vector3(wx, (y0 + win_bottom) * 0.5, zc), wall)
		_add_box(self, Vector3(0.06, y1 - win_top, len_c), Vector3(wx, (win_top + y1) * 0.5, zc), wall)
		for pz in [z_front + 0.10, zc, z_back - 0.10]:
			_add_box(self, Vector3(0.075, win_top - win_bottom, 0.30), Vector3(wx, (win_bottom + win_top) * 0.5, pz), wall)
	# 驾驶台 + 仪表
	var dash_z := z_front + 0.46
	_add_box(self, Vector3(2.46, 0.40, 0.52), Vector3(0.0, 2.16, dash_z), slate)
	_add_box(self, Vector3(2.46, 0.05, 0.56), Vector3(0.0, 2.39, dash_z), trim_m)
	for gx in [-0.42, 0.0, 0.42]:
		_add_box(self, Vector3(0.06, 0.016, 0.05), Vector3(float(gx), 2.428, dash_z - 0.02), gauge_m)
	# 司机座椅
	var seat_z := z_front + 1.05
	_add_box(self, Vector3(0.46, 0.55, 0.46), Vector3(0.0, y0 + 0.275, seat_z), slate)
	_add_box(self, Vector3(0.56, 0.14, 0.56), Vector3(0.0, y0 + 0.62, seat_z), seat_m)
	_add_box(self, Vector3(0.56, 0.74, 0.13), Vector3(0.0, y0 + 1.04, seat_z + 0.30), seat_m)
	# 顶灯 + 照明
	_add_box(self, Vector3(0.46, 0.04, 0.86), Vector3(0.0, y1 - 0.055, zc), lamp_m)
	_add_light(self, Vector3(0.0, y1 - 0.34, zc), 1.15, 8.5, Color(1.0, 0.92, 0.78))

# ---------------- 小工具 ----------------

func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi

func _add_light(parent: Node3D, pos: Vector3, energy: float, range_m: float, color: Color) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = pos
	l.light_energy = energy
	l.omni_range = range_m
	l.omni_attenuation = 1.2
	l.light_color = color
	l.shadow_enabled = false
	parent.add_child(l)
	return l

func _emissive(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.7
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m
