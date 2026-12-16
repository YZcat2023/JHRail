extends RefCounted
## 八栋千禧年老建筑（按参考照片归纳的参数化体量）。每个函数在 kit 里累积几何，由 block.gd 提交为 ArrayMesh。

var k

func _init(kit) -> void:
	k = kit

func build(id: String) -> void:
	match id:
		"cinema": cinema()
		"civic": civic()
		"tile_corner": tile_corner()
		"round_crown": round_crown()
		"brick_walkup": brick_walkup()
		"telecom": telecom()
		"bay_apartments": bay_apartments()
		"spiral_tower": spiral_tower()

# ------------------------------------------------------------------ 1 老影剧院
func cinema() -> void:
	k.box(0.0, 0.225, 0.3, 33.2, 0.45, 13.8, "8d8779", "concrete")
	# 中央主楼与两翼
	k.box(0.0, 6.55, -0.45, 21.6, 12.2, 11.3, "c4baa6", "plaster")
	for sx: float in [-1.0, 1.0]:
		k.box(sx * 13.5, 5.2, 0.15, 5.4, 9.5, 10.8, "b7ad98", "plaster")
		k.box(sx * 13.5, 10.05, 0.15, 5.9, 0.30, 11.3, "c1b8a4", "concrete")
		k.box(sx * 13.5, 0.8, 5.62, 5.4, 1.0, 0.16, "8d8577", "concrete")
		for fl: int in 2:
			for j: int in 2:
				var wy := 3.2 + fl * 3.4
				var wx := sx * 13.5 + (float(j) - 0.5) * 2.5
				k.glazing(Vector3(wx, wy, 5.58), 1.5, 1.6, 0.0, {"glass": "2f3e36", "frame": "ccc6b6", "cols": 2, "frame_key": "metal", "fw": 0.06})
			for j: int in 2:
				var wy2 := 3.2 + fl * 3.4
				var wz := -2.2 + j * 4.4
				k.glazing(Vector3(sx * 16.22, wy2, wz), 1.3, 1.5, sx * PI * 0.5, {"glass": "2f3e36", "frame": "ccc6b6", "cols": 2, "frame_key": "metal", "fw": 0.06})
	# 中央立面：竖向肋柱
	for i: int in 7:
		var px := -10.8 + i * 3.6
		k.box(px, 6.85, 6.0, 0.88, 12.4, 0.74, "ded7c6", "plaster")
		k.box(px, 6.6, 6.38, 0.055, 11.6, 0.03, "a39b89", "concrete")
	# 层间横带
	for band in [[5.18, 0.66], [8.18, 1.14], [9.08, 0.66], [12.08, 1.14]]:
		k.box(0.0, band[0], 6.02, 21.6, band[1], 0.55, "d1c8b5", "plaster")
	# 二、三层横条窗
	for fl_y: float in [6.55, 10.45]:
		for i: int in 6:
			var wx := -9.0 + i * 3.6
			k.glazing(Vector3(wx, fl_y, 6.12), 2.70, 2.08, 0.0, {"glass": "2a443d", "frame": "283d34", "cols": 4, "rows": 1, "fw": 0.065, "frame_key": "metal", "sill": false})
			k.box(wx, fl_y + 0.62, 6.2, 2.74, 0.05, 0.08, "3a4f45", "metal")
	# 底层墙面与入口
	k.box(0.0, 2.62, 5.78, 21.6, 4.36, 0.42, "c9c0ac", "plaster")
	for i: int in 6:
		var wx2 := -9.0 + i * 3.6
		if i >= 1 and i <= 4:
			k.box(wx2, 2.9, 6.05, 2.55, 3.6, 0.16, "2a2521", "plaster")
			for leaf in 3:
				var lx := wx2 + (float(leaf) - 1.0) * 0.80
				k.box(lx, 2.25, 6.18, 0.70, 2.9, 0.08, "8f2f28", "paint")
				k.glazing(Vector3(lx, 2.55, 6.23), 0.52, 1.55, 0.0, {"glass": "3c5350", "frame": "7e2a24", "cols": 1, "fw": 0.04, "frame_key": "paint", "sill": false})
			k.box(wx2, 4.5, 6.14, 2.3, 0.36, 0.10, "7a2a22", "paint")
			k.box(wx2, 4.5, 6.21, 0.62, 0.16, 0.03, "c9a76a", "paint")
		else:
			k.glazing(Vector3(wx2, 2.85, 6.08), 2.3, 1.95, 0.0, {"glass": "2c443d", "frame": "2b3a33", "cols": 3, "fw": 0.06, "frame_key": "metal"})
	# 入口雨棚（悬挑板 + 深色横额）
	k.box(0.0, 4.74, 6.95, 23.4, 0.30, 2.3, "d8d0bd", "concrete")
	k.box(0.0, 4.64, 8.06, 23.4, 0.50, 0.16, "5a4638", "paint")
	for i: int in 7:
		k.box(-6.6 + i * 2.2, 4.64, 8.15, 0.55, 0.24, 0.04, "9b3829", "paint")
	for sx: float in [-1.0, 1.0]:
		k.box(sx * 10.9, 4.4, 7.9, 0.26, 0.9, 0.26, "c9c1ae", "concrete")
	# 顶部大挑檐白框
	k.box(0.0, 13.3, 6.5, 23.4, 1.2, 2.05, "dcd4c2", "concrete")
	k.box(0.0, 13.95, -0.4, 23.8, 0.34, 12.4, "c8c0ae", "concrete")
	for sx: float in [-1.0, 1.0]:
		k.box(sx * 11.25, 12.7, 6.05, 1.0, 2.5, 1.9, "d6cebb", "concrete")
	# 台阶
	k.box(0.0, 0.11, 7.9, 22.6, 0.16, 1.6, "a69f90", "concrete")
	k.box(0.0, 0.27, 7.4, 22.3, 0.16, 1.05, "aba495", "concrete")
	k.box(0.0, 0.43, 6.95, 22.0, 0.16, 0.55, "b0a999", "concrete")
	# 屋面杂物
	k.box(-6.5, 14.6, -3.5, 3.0, 1.3, 2.2, "a8a294", "concrete")
	k.box(5.5, 14.45, -4.0, 4.2, 1.0, 2.4, "a09a8c", "concrete")
	k.cyl(0.0, -2.8, 14.1, 0.10, 0.07, 5.2, 8, "5a564e", "metal", 3)
	# 背面窗
	for fl: int in 2:
		for i: int in 5:
			k.glazing(Vector3(-8.0 + i * 4.0, 6.5 + fl * 3.9, -6.12), 1.6, 1.5, PI, {"glass": "2c3c38", "frame": "b8b1a0", "cols": 2, "frame_key": "metal", "fw": 0.06})

# ------------------------------------------------------------------ 2 机关办公楼
func civic() -> void:
	var white := "d9d2c1"
	# 地台与主体
	k.box(-1.0, 0.15, 0.4, 31.8, 0.3, 14.2, "9a9486", "concrete")
	# 主楼（右 24m，x -10..14）
	k.box(2.0, 10.3, -0.5, 24.0, 10.6, 12.2, "cdc5b2", "plaster")
	# 左附楼（两层，x -16..-10）
	k.box(-13.0, 8.25, -0.7, 6.0, 6.5, 11.6, "d6d2c5", "tile")
	k.box(-13.0, 11.55, -0.7, 6.4, 0.28, 12.0, white, "concrete")
	# 底层墙（内缩，柱廊在后面）
	k.box(-1.0, 2.75, -1.8, 30.0, 4.3, 8.6, "6c6658", "concrete")
	# 底层柱廊柱
	for cx: float in [-16.0, -12.0, -8.0, -4.0, 0.0, 4.0, 8.0, 12.0, 13.6]:
		k.box(cx, 2.75, 5.35, 0.66, 4.3, 0.66, "cfc7b4", "concrete")
		k.box(cx, 4.72, 5.35, 0.86, 0.24, 0.86, "c2baa7", "concrete")
		k.box(cx, 0.72, 5.35, 0.82, 0.24, 0.82, "b8b09e", "concrete")
	# 主楼正面框架（7 肋柱、4 道横梁）
	for i: int in 7:
		var px := -10.0 + i * 4.0
		k.box(px, 10.55, 5.9, 0.92, 10.9, 0.74, white, "concrete")
	for by in [[5.25, 0.62], [8.82, 0.56], [12.22, 0.56], [15.55, 0.88]]:
		k.box(2.0, by[0], 5.9, 24.0, by[1], 0.72, white, "concrete")
	# 三层横条窗
	for row in [[7.05, 2.25, 4], [10.5, 2.0, 4], [13.8, 2.05, 4]]:
		for i: int in 6:
			var wx := -8.0 + i * 4.0
			k.glazing(Vector3(wx, row[0], 6.02), 3.22, row[1], 0.0, {"glass": "3d6f73", "frame": "a9ada3", "cols": row[2], "rows": 1, "fw": 0.06, "frame_key": "metal", "sill": false})
			k.box(wx, row[0] - row[1] * 0.5 - 0.35, 6.0, 3.3, 0.55, 0.36, "e2dccd", "tile")
	# 附楼窗与题字牌
	for fl in 3:
		for j: int in 2:
			k.glazing(Vector3(-14.5 + j * 3.0, 6.9 + fl * 2.1, 5.15), 1.8, 1.4, 0.0, {"glass": "3b6a6e", "frame": "b7b8ac", "cols": 2, "fw": 0.06, "frame_key": "metal"})
	k.box(-13.0, 6.55, 6.32, 4.5, 1.15, 0.16, "c9c5b4", "concrete")
	for j in 5:
		k.box(-14.8 + j * 0.9, 6.55, 6.42, 0.48, 0.52, 0.04, "39434a" if j % 2 == 0 else "83453a", "paint")
	# 二层前部栏杆/花格栏板（沿主楼正面）
	k.box(2.0, 5.08, 6.95, 24.6, 0.20, 1.55, "c7bfab", "concrete")
	k.box(2.0, 5.27, 7.72, 24.6, 0.14, 0.18, "d3ccb9", "concrete")
	k.box(2.0, 6.42, 7.72, 24.6, 0.14, 0.16, "d3ccb9", "concrete")
	for i in 19:
		var bx := -10.0 + i * 1.34
		k.box(bx, 5.86, 7.72, 0.12, 1.0, 0.14, "cfc8b5", "concrete")
		if i < 18:
			k.box(bx + 0.67, 5.86, 7.70, 1.0, 0.72, 0.08, "93a89b", "plaster")
			for q in 2:
				k.box(bx + 0.67 - 0.24 + q * 0.48, 5.86, 7.76, 0.05, 0.68, 0.04, "7a8d82", "plaster")
			k.box(bx + 0.67, 5.86, 7.76, 0.96, 0.05, 0.04, "7a8d82", "plaster")
	# 附楼屋顶栏杆
	for i: int in 6:
		k.box(-15.7 + i * 1.08, 12.2, 5.25, 0.10, 1.1, 0.10, "ded9c9", "concrete")
	k.box(-13.0, 12.72, 5.25, 6.4, 0.12, 0.14, "ded9c9", "concrete")
	# 底层入口与红灯笼
	for dx: float in [-8.0, 0.0, 8.0]:
		k.box(dx, 2.75, 2.32, 3.2, 3.9, 0.16, "3b342c", "plaster")
		k.glazing(Vector3(dx, 2.5, 2.45), 2.5, 3.1, 0.0, {"glass": "2d2823", "frame": "6f5a43", "cols": 3, "rows": 2, "fw": 0.09, "frame_key": "paint", "sill": false})
		k.box(dx, 4.32, 2.7, 2.9, 0.42, 0.10, "a58c4d", "paint")
	k.lamp_ball(-3.4, 4.25, 6.35, 0.36)
	k.lamp_ball(5.6, 4.25, 6.35, 0.36)
	# 台阶
	for s in 4:
		k.box(-1.0, 0.14 + s * 0.15, 8.2 + (3 - s) * 0.36, 30.6, 0.15, 0.42, "aaa393", "concrete")
	# 中央花坛
	k.box(0.0, 0.92, 9.2, 7.6, 0.85, 2.1, "b29a73", "plaster")
	k.box(0.0, 1.37, 9.2, 7.9, 0.10, 2.35, "c2aa82", "plaster")
	k.ball(Vector3(-2.2, 1.72, 9.2), Vector3(0.9, 0.6, 0.9), "3d5a34", "plaster")
	k.ball(Vector3(0.2, 1.95, 9.2), Vector3(1.2, 0.9, 1.0), "44653a", "plaster")
	k.ball(Vector3(2.4, 1.7, 9.2), Vector3(0.8, 0.55, 0.85), "3a5531", "plaster")
	for a in 8:
		var ang := TAU * a / 8.0
		k.box(0.2 + cos(ang) * 0.7, 2.35, 9.2 + sin(ang) * 0.55, 0.10, 1.6, 0.06, "44653a", "plaster", 0.0, ang)
	# 屋顶女儿墙与天线
	k.box(2.0, 16.05, 5.55, 24.4, 0.55, 0.30, "d3ccbb", "concrete")
	k.box(-11.7, 16.05, -0.5, 0.30, 0.55, 12.0, "d3ccbb", "concrete")
	k.box(14.0, 16.05, -0.5, 0.30, 0.55, 12.0, "d3ccbb", "concrete")
	k.box(0.0, 16.6, -0.5, 4.0, 0.9, 3.0, "b9b2a2", "concrete")
	k.cyl(0.0, -0.5, 16.8, 0.07, 0.04, 8.5, 6, "8b877e", "metal", 3)
	for a in 3:
		k.box(0.0, 18.4 + a * 1.7, -0.5, 1.3 - a * 0.22, 0.05, 0.05, "8b877e", "metal")
	# 背面窗
	for row: float in [7.05, 10.5, 13.8]:
		for i: int in 4:
			k.glazing(Vector3(-7.0 + i * 6.0, row, -6.62), 2.2, 1.8, PI, {"glass": "3a6468", "frame": "adafa5", "cols": 3, "frame_key": "metal"})

# ------------------------------------------------------------------ 3 白瓷砖蓝玻璃转角楼
func tile_corner() -> void:
	var fh := 3.3
	var yb := 0.3
	var top_l := yb + 9.0 * fh
	var top_r := yb + 7.0 * fh
	# 左主楼（带圆弧转角）与右翼
	k.box(-6.0, (yb + top_l) * 0.5, 0.0, 9.0, top_l - yb, 13.0, "e4e1d6", "tile")
	k.box(-12.75, (yb + top_l) * 0.5, -2.25, 4.5, top_l - yb, 8.5, "e4e1d6", "tile")
	k.arc_wall(-10.5, 2.0, 0.0, 4.5, PI * 0.5, PI, yb, top_l, 16, "e4e1d6", "tile", 15)
	k.box(8.25, (yb + top_r) * 0.5, 0.0, 13.5, top_r - yb, 13.0, "e2dfd5", "tile")
	# 蓝色玻璃幕墙塔（圆柱塔身 + 玻璃棱锥顶 + 天线）
	k.cyl(0.0, 4.4, yb, 2.95, 2.95, top_l + 7.9 - yb, 24, "2c6ab5", "curtain", 0)
	k.pyramid(0.0, top_l + 7.9, 4.4, 2.75, 2.75, 4.8, "3b82cc", "curtain")
	k.cyl(0.0, 4.4, top_l + 12.7, 0.045, 0.02, 3.6, 6, "8c8880", "metal", 3)
	# 左楼每层圆弧转角 + 正面蓝色带窗
	for f: int in 9:
		var base := yb + f * fh
		var wh := 2.05 if f == 0 else 1.62
		var wy := base + (1.9 if f == 0 else 1.72)
		# 正面带窗（左楼正面 x -10.4..-1.9）
		k.glazing(Vector3(-6.15, wy, 6.50), 8.45, wh, 0.0, {"glass": "2d5c94", "frame": "b8b7ad", "cols": 5, "rows": 1, "fw": 0.08, "frame_key": "metal", "sill": true, "sill_tint": "c7c3b7"})
		# 圆弧转角带窗
		k.arc_wall(-10.5, 2.0, 4.50, 4.57, PI * 0.5, PI, wy - wh * 0.5, wy + wh * 0.5, 12, "2d5c94", "glass", 3)
		# 窗上、窗下白色瓷砖线脚
		k.arc_wall(-10.5, 2.0, 4.45, 4.66, PI * 0.5, PI, wy - wh * 0.5 - 0.28, wy - wh * 0.5 - 0.1, 10, "e9e6dc", "tile_fine", 5)
	# 右翼窗与空调
	for f: int in 7:
		var base_r := yb + f * fh
		var wyr := base_r + 1.75
		for c: int in 3:
			var wx := 4.3 + c * 3.7
			k.glazing(Vector3(wx, wyr, 6.52), 2.25, 1.55, 0.0, {"glass": "2f5d90", "frame": "b9b8ae", "cols": 2, "fw": 0.07, "frame_key": "metal"})
			if (f + c) % 3 == 0:
				k.ac_unit(Vector3(wx + 0.55, wyr - 1.3, 6.55), 0.0)
		k.glazing(Vector3(15.02, wyr, 0.0), 7.6, 1.55, PI * 0.5, {"glass": "2f5d90", "frame": "b9b8ae", "cols": 4, "fw": 0.07, "frame_key": "metal"})
	# 左楼侧面与背面窗
	for f: int in 9:
		var base2 := yb + f * fh
		var wy2 := base2 + 1.7
		for c: int in 3:
			k.glazing(Vector3(-15.02, wy2, -4.3 + c * 2.6), 1.5, 1.55, -PI * 0.5, {"glass": "2f5d90", "frame": "b9b8ae", "cols": 2, "fw": 0.06, "frame_key": "metal"})
		if f < 7:
			for c: int in 3:
				k.glazing(Vector3(-10.0 + (c - 1.0) * 3.4, wy2, -6.52), 2.0, 1.5, PI, {"glass": "2f5d90", "frame": "b9b8ae", "cols": 2, "fw": 0.06, "frame_key": "metal"})
	# 屋顶女儿墙与弧形挑檐
	for pw in [[-6.0, top_l, 9.4, 0.28, 13.4], [8.25, top_r, 13.9, 0.28, 13.4]]:
		k.box(pw[0], pw[1] + 0.42, 0.0, pw[2], 0.84, 0.34, "e6e2d7", "tile")
	k.arc_wall(-10.5, 2.0, 4.30, 4.62, PI * 0.5, PI, top_l, top_l + 0.88, 14, "e6e2d7", "tile", 5)
	k.arc_wall(-10.5, 2.0, 3.55, 4.95, PI * 0.5, PI, top_l + 0.88, top_l + 1.14, 14, "eae7dc", "tile_fine", 15)
	k.box(-6.0, top_l + 0.3, 0.0, 9.2, 0.12, 13.2, "9b968b", "concrete")
	k.box(8.25, top_r + 0.3, 0.0, 13.7, 0.10, 13.2, "9b968b", "concrete")
	# 屋顶设备与入口
	k.box(8.5, top_r + 1.0, -3.0, 3.0, 1.5, 2.4, "c6c1b4", "concrete")
	k.box(-5.0, top_l + 0.8, -3.6, 2.5, 1.1, 2.0, "c6c1b4", "concrete")
	k.box(0.0, 2.35, 7.28, 3.4, 3.6, 0.30, "dcd9cd", "tile")
	k.glazing(Vector3(0.0, 2.25, 7.46), 2.7, 3.1, 0.0, {"glass": "2b5a94", "frame": "8a8d89", "cols": 3, "rows": 2, "fw": 0.08, "frame_key": "metal", "sill": false})
	k.box(0.0, 4.25, 7.75, 4.2, 0.24, 1.1, "dbd8cb", "tile")

# ------------------------------------------------------------------ 4 粉白瓷砖圆冠楼
func round_crown() -> void:
	var fh := 3.2
	var yb := 0.3
	var top := yb + 8.0 * fh
	k.box(0.0, (yb + top) * 0.5, 0.0, 15.0, top - yb, 12.0, "e3cfca", "tile_fine")
	k.box(10.0, 11.5, -0.5, 5.0, 22.4, 10.0, "dedacd", "tile_fine")
	k.box(0.0, 0.15, 0.0, 27.0, 0.30, 13.4, "8f897c", "concrete")
	# 正面窗阵
	for f: int in 8:
		var base := yb + f * fh
		var wy := base + 1.95
		for c: int in 4:
			var wx := -3.0 + c * 2.9
			if f == 0 and c == 1:
				k.glazing(Vector3(wx, 1.95, 6.08), 2.0, 3.0, 0.0, {"glass": "2a2d32", "frame": "d6d2c6", "cols": 2, "rows": 2, "fw": 0.10, "frame_key": "plaster", "sill": false})
				continue
			k.glazing(Vector3(wx, wy, 6.06), 1.72, 1.72, 0.0, {"glass": "2a2f35", "frame": "dedbd0", "cols": 2, "fw": 0.10, "frame_key": "plaster"})
	# 左前白色竖牌与立体字块
	k.box(-6.05, (yb + top) * 0.5, 6.08, 2.9, top - yb, 0.30, "ece7db", "tile_fine")
	for i: int in 3:
		k.box(-6.05, 19.8 - i * 3.3, 6.32, 0.95, 0.86, 0.10, "a79a8f", "paint")
		k.box(-6.05, 19.8 - i * 3.3, 6.39, 0.42, 0.38, 0.06, "8c7d74", "paint")
	# 右附楼窗
	for f: int in 7:
		var base2 := yb + f * fh
		for c: int in 2:
			k.glazing(Vector3(8.8 + c * 2.4, base2 + 1.7, 4.56), 1.45, 1.55, 0.0, {"glass": "2b3036", "frame": "d5d1c4", "cols": 1, "fw": 0.08, "frame_key": "plaster"})
		k.glazing(Vector3(12.52, base2 + 1.7, -0.5), 1.7, 1.5, PI * 0.5, {"glass": "2b3036", "frame": "d5d1c4", "cols": 2, "fw": 0.08, "frame_key": "plaster"})
	# 侧面与背面窗
	for f: int in 8:
		var wy3 := yb + f * fh + 1.85
		for c: int in 3:
			k.glazing(Vector3(-7.52, wy3, -4.0 + c * 4.0), 1.7, 1.7, -PI * 0.5, {"glass": "2b3036", "frame": "d5d1c4", "cols": 2, "fw": 0.09, "frame_key": "plaster"})
			k.glazing(Vector3(7.52, wy3, -4.2 + c * 3.0), 1.5, 1.7, PI * 0.5, {"glass": "2b3036", "frame": "d5d1c4", "cols": 1, "fw": 0.09, "frame_key": "plaster"})
		for c: int in 4:
			k.glazing(Vector3(-5.0 + c * 3.3, wy3, -6.06), 1.7, 1.7, PI, {"glass": "2b3036", "frame": "d5d1c4", "cols": 2, "fw": 0.09, "frame_key": "plaster"})
	# 圆冠：下鼓座、暗柱廊、挑环、上鼓座、顶盖
	k.cyl(0.0, 0.0, top, 8.35, 8.35, 0.38, 36, "cfa39d", "tile_fine", 3)
	k.cyl(0.0, 0.0, top + 0.38, 7.95, 7.95, 2.55, 36, "d6aaa4", "tile_fine", 0)
	k.cyl(0.0, 0.0, top + 2.93, 7.0, 7.0, 1.55, 28, "3a322e", "plaster", 0)
	for a in 16:
		var ang := TAU * a / 16.0
		k.obox(Vector3(cos(ang) * 7.48, top + 3.70, sin(ang) * 7.48), Vector3(0.52, 1.55, 0.52), Basis(Vector3.UP, -ang), "d2a49e", "tile_fine")
	k.cyl(0.0, 0.0, top + 4.48, 8.7, 8.7, 0.55, 36, "c99d97", "tile_fine", 3)
	k.cyl(0.0, 0.0, top + 5.03, 7.35, 7.35, 1.45, 32, "d7a6a1", "tile_fine", 0)
	k.cyl(0.0, 0.0, top + 5.75, 7.38, 7.38, 0.12, 32, "4a3a35", "plaster", 0)
	k.cyl(0.0, 0.0, top + 6.48, 8.2, 8.2, 0.42, 36, "c79a94", "tile_fine", 3)
	k.cyl(0.0, 0.0, top + 6.9, 6.6, 6.6, 0.10, 28, "574c46", "plaster", 1)
	# 红瓷砖裙楼（弧形感体量 + 白色拱券）
	k.box(-3.2, 3.85, 7.0, 8.7, 7.7, 2.2, "9a4a3f", "tile_fine")
	k.box(-3.2, 7.82, 7.0, 9.1, 0.22, 2.5, "b05a4c", "tile_fine")
	k.box(5.3, 1.85, 7.0, 4.5, 3.7, 2.1, "9a4a3f", "tile_fine")
	k.box(5.3, 3.78, 7.0, 4.8, 0.20, 2.4, "b05a4c", "tile_fine")
	for archinfo in [[-4.8, 1.32, 5.3], [-0.9, 1.32, 5.3], [5.3, 1.15, 3.55]]:
		var acx: float = archinfo[0]
		var ar: float = archinfo[1]
		var atop: float = archinfo[2]
		var abase: float = 0.9
		k.box(acx, (abase + atop) * 0.5, 8.12, ar * 2.0, atop - abase, 0.10, "241f1d", "plaster")
		k.box(acx - ar - 0.11, (abase + atop) * 0.5, 8.16, 0.22, atop - abase, 0.20, "e6e2d8", "concrete")
		k.box(acx + ar + 0.11, (abase + atop) * 0.5, 8.16, 0.22, atop - abase, 0.20, "e6e2d8", "concrete")
		for a in 9:
			var ang := PI * float(a) / 8.0
			var pos := Vector3(acx + cos(ang) * (ar + 0.11), atop + sin(ang) * (ar + 0.11), 8.16)
			k.obox(pos, Vector3(0.44, 0.22, 0.20), Basis(Vector3.BACK, ang - PI * 0.5), "e6e2d8", "concrete")

# ------------------------------------------------------------------ 5 红砖水泥玻璃阳台老楼
func brick_walkup() -> void:
	var top := 18.6
	k.box(0.0, (0.3 + top) * 0.5, 0.0, 22.0, top - 0.3, 11.0, "a65f48", "brick")
	# 转角水泥抹灰竖肋与水平腰线
	for sx: float in [-1.0, 1.0]:
		k.box(sx * 10.72, (0.3 + top) * 0.5, 5.46, 1.15, top - 0.3, 0.42, "aba392", "plaster")
		k.box(sx * 10.72, (0.3 + top) * 0.5, -5.46, 1.15, top - 0.3, 0.42, "aba392", "plaster")
		k.box(sx * 2.25, (0.3 + top) * 0.5, 5.46, 0.55, top - 0.3, 0.34, "b3ab99", "plaster")
		k.box(sx * 6.9, (0.3 + top) * 0.5, 5.46, 0.50, top - 0.3, 0.30, "b3ab99", "plaster")
	for f: int in 6:
		var base := 0.3 if f == 0 else 0.3 + 3.3 + (f - 1) * 3.0
		# 楼层腰线
		if f > 0:
			k.box(0.0, base + 0.18, 5.50, 22.0, 0.36, 0.24, "aca391", "plaster")
		# 中央楼梯间玻璃阳台（每层）
		if f > 0:
			k.box(0.0, base + 0.12, 6.55, 4.5, 0.24, 2.1, "9d9688", "concrete")
			k.box(0.0, base - 0.38, 7.46, 4.0, 0.80, 0.18, "b7ae9d", "plaster")
			k.glazing(Vector3(0.0, base + 1.42, 7.42), 3.75, 2.15, 0.0, {"glass": "4b6165", "frame": "c9c4b4", "cols": 4, "rows": 2, "fw": 0.07, "frame_key": "metal", "sill": false})
			for sx: float in [-1.0, 1.0]:
				k.glazing(Vector3(sx * 1.94, base + 1.42, 6.5), 1.62, 2.15, sx * PI * 0.5, {"glass": "4b6165", "frame": "c9c4b4", "cols": 2, "rows": 2, "fw": 0.07, "frame_key": "metal", "sill": false})
			k.box(0.0, base + 2.58, 6.55, 4.5, 0.20, 2.15, "a29b8c", "concrete")
		# 左翼 A：红砖墙开窗
		k.glazing(Vector3(-8.55, base + 1.72, 5.56), 1.55, 1.55, 0.0, {"glass": "39494b", "frame": "d2cfc2", "cols": 2, "fw": 0.07, "frame_key": "metal"})
		k.box(-8.55, base + 2.78, 5.62, 1.9, 0.16, 0.28, "b9b09e", "concrete")
		if k.rng.randf() < 0.55 and f > 0:
			k.ac_unit(Vector3(-7.75, base + 1.15, 5.56), 0.0)
		# 左翼 B：水泥抹灰板 + 窗
		k.box(-4.85, base + 1.55, 5.50, 2.55, 2.85, 0.20, "b5ad9c", "plaster")
		k.glazing(Vector3(-4.85, base + 1.72, 5.66), 1.5, 1.55, 0.0, {"glass": "36454a", "frame": "d0cdc0", "cols": 2, "fw": 0.07, "frame_key": "metal"})
		if f > 0 and k.rng.randf() < 0.45:
			k.ac_unit(Vector3(-4.1, base + 1.15, 5.66), 0.0)
		# 右翼 C：整列封窗阳台
		if f > 0:
			k.box(4.85, base + 0.12, 6.25, 3.55, 0.22, 1.6, "9e9789", "concrete")
			k.box(4.85, base - 0.36, 6.96, 3.15, 0.78, 0.16, "b6ad9c", "plaster")
			k.glazing(Vector3(4.85, base + 1.40, 6.98), 3.0, 2.10, 0.0, {"glass": "53696c", "frame": "cdc8b8", "cols": 3, "rows": 2, "fw": 0.07, "frame_key": "metal", "sill": false})
			for sx: float in [-1.0, 1.0]:
				k.glazing(Vector3(4.85 + sx * 1.56, base + 1.40, 6.22), 1.25, 2.10, sx * PI * 0.5, {"glass": "53696c", "frame": "cdc8b8", "cols": 2, "rows": 2, "fw": 0.07, "frame_key": "metal", "sill": false})
			k.box(4.85, base + 2.55, 6.25, 3.55, 0.20, 1.65, "a0998a", "concrete")
		# 右翼 D：红砖开窗 + 空调
		k.glazing(Vector3(8.55, base + 1.72, 5.56), 1.55, 1.55, 0.0, {"glass": "38474a", "frame": "d2cfc2", "cols": 2, "fw": 0.07, "frame_key": "metal"})
		if k.rng.randf() < 0.6 and f > 0:
			k.ac_unit(Vector3(9.35, base + 1.15, 5.56), 0.0)
		# 背面窗
		if f > 0:
			for c: int in 3:
				k.glazing(Vector3(-7.0 + c * 7.0, base + 1.7, -5.56), 1.6, 1.5, PI, {"glass": "38474a", "frame": "cbc8bb", "cols": 2, "fw": 0.07, "frame_key": "metal"})
	# 顶层楼梯间屋顶玻璃棚
	k.box(0.0, top + 0.14, 6.55, 4.6, 0.26, 2.3, "928b7e", "concrete")
	k.box(0.0, top + 1.25, 6.9, 4.2, 2.15, 1.7, "5e767a", "glass", 0.0, 0.0)
	k.glazing(Vector3(0.0, top + 1.27, 7.76), 3.7, 2.05, 0.0, {"glass": "5f777b", "frame": "8d8f89", "cols": 4, "rows": 2, "fw": 0.07, "frame_key": "metal", "sill": false})
	k.box(0.0, top + 2.45, 6.7, 4.5, 0.14, 2.2, "4b4945", "metal", 0.06)
	# 底层：卷帘门与小店
	k.box(-8.55, 1.95, 5.58, 2.7, 2.9, 0.14, "cfcbbf", "paint")
	for s in 11:
		k.box(-8.55, 0.65 + s * 0.26, 5.66, 2.72, 0.055, 0.05, "99958a", "metal")
	k.box(-4.85, 1.9, 5.64, 1.25, 2.5, 0.10, "39423d", "paint")
	k.glazing(Vector3(-4.85, 2.0, 5.72), 1.0, 1.9, 0.0, {"glass": "354344", "frame": "a7a89f", "cols": 1, "fw": 0.06, "frame_key": "metal", "sill": false})
	# 青蓝色铁皮小卖部（右前）
	k.box(7.25, 1.78, 7.55, 7.2, 3.15, 3.1, "4f9aa3", "paint")
	k.box(7.25, 3.43, 7.55, 7.55, 0.16, 3.4, "3d7f88", "paint")
	k.box(6.0, 1.8, 9.14, 3.4, 1.55, 0.10, "27383b", "glass", 0.0, 0.0)
	k.box(6.0, 1.8, 9.17, 3.5, 0.07, 0.08, "cfcabd", "metal")
	k.box(6.0, 1.8, 9.17, 0.07, 1.6, 0.08, "cfcabd", "metal")
	k.box(9.45, 1.75, 9.14, 1.05, 2.75, 0.10, "3b6268", "paint")
	k.box(5.7, 3.02, 9.20, 4.9, 0.44, 0.07, "b8483e", "paint")
	for t in 5:
		k.box(3.85 + t * 0.92, 3.02, 9.25, 0.52, 0.22, 0.04, "e7dfd2", "paint")
	# 屋面女儿墙、杂件与立管
	k.box(0.0, top + 0.38, 5.35, 22.4, 0.72, 0.30, "aba392", "plaster")
	k.box(0.0, top + 0.38, -5.35, 22.4, 0.72, 0.30, "aba392", "plaster")
	k.box(-10.85, top + 0.38, 0.0, 0.30, 0.72, 11.0, "aba392", "plaster")
	k.box(10.85, top + 0.38, 0.0, 0.30, 0.72, 11.0, "aba392", "plaster")
	k.box(-7.5, top + 0.8, -2.0, 3.0, 1.5, 2.4, "9f988a", "concrete")
	k.box(7.0, top + 0.75, -2.6, 2.6, 1.4, 2.0, "9c9588", "concrete")
	k.cyl(-10.55, -5.2, 0.3, 0.08, 0.08, top - 0.3, 6, "4e4a45", "metal", 3)
	k.cyl(5.2, 5.3, 3.4, 0.07, 0.07, top - 3.4, 6, "4e4a45", "metal", 3)
	k.cyl(-9.0, 1.0, top + 0.5, 0.05, 0.03, 5.0, 6, "6b665f", "metal", 3)

# ------------------------------------------------------------------ 6 电信白塔
func telecom() -> void:
	var top := 38.6
	k.box(0.0, (0.3 + top) * 0.5, -0.2, 26.0, top - 0.3, 12.6, "e6e3d8", "tile")
	# 每层横向青绿玻璃带窗 + 白色瓷砖竖梃
	for f: int in 11:
		var base := 0.3 + 4.2 + f * 3.1
		var wy := base + 1.86
		for seg in 6:
			var cx := -10.5 + seg * 4.2
			k.obox(Vector3(cx, wy, 6.16), Vector3(4.16, 1.58, 0.07), Basis.IDENTITY, "3c818d", "glass")
		k.box(0.0, wy - 0.86, 6.20, 25.4, 0.08, 0.14, "cfd1c8", "metal")
		k.box(0.0, wy + 0.86, 6.20, 25.4, 0.08, 0.14, "cfd1c8", "metal")
		for m in 14:
			var mx := -12.8 + m * 1.965
			k.box(mx, wy, 6.24, 0.16, 1.66, 0.18, "e6e3d8", "tile")
		# 右侧面带窗
		for seg in 5:
			var cz := -4.8 + seg * 2.4
			k.obox(Vector3(13.06, wy, cz), Vector3(0.07, 1.58, 2.36), Basis.IDENTITY, "3c818d", "glass")
		for m in 6:
			k.box(13.14, wy, -5.8 + m * 2.32, 0.16, 1.66, 0.16, "e6e3d8", "tile")
		# 背面带窗
		for seg in 4:
			k.obox(Vector3(-8.4 + seg * 5.6, wy, -6.52), Vector3(5.5, 1.5, 0.06), Basis.IDENTITY, "3c818d", "glass")
	# 中央深蓝玻璃竖条
	k.box(0.35, 21.6, 6.22, 3.1, 34.8, 0.30, "1e3e66", "curtain")
	# 金色徽标（抽象 TT 弧线）
	k.box(0.2, 27.0, 6.50, 1.7, 0.20, 0.06, "c9b23e", "paint", 0.22)
	k.box(0.82, 26.45, 6.50, 0.24, 1.05, 0.06, "c9b23e", "paint", 0.0)
	k.box(-0.42, 26.45, 6.50, 0.24, 1.05, 0.06, "c9b23e", "paint", 0.0)
	# 左侧圆角白色核心筒（双圆柱 + 青蓝玻璃竖缝）
	k.cyl(-11.4, 6.0, 0.3, 2.9, 2.9, 43.6, 26, "e9e6dc", "tile", 1)
	k.arc_wall(-11.4, 6.0, 2.90, 2.98, 0.32, 0.95, 5.2, 42.2, 6, "3f8794", "glass", 3)
	k.cyl(-13.3, 1.2, 0.3, 2.0, 2.0, 44.8, 22, "e9e6dc", "tile", 1)
	k.arc_wall(-13.3, 1.2, 2.0, 2.08, 0.45, 1.0, 6.0, 43.0, 5, "3f8794", "glass", 3)
	# 屋顶圆形塔楼与天线
	k.cyl(3.0, 0.0, 39.2, 4.4, 4.4, 2.55, 30, "e3dfd4", "tile", 0)
	k.cyl(3.0, 0.0, 40.25, 4.46, 4.46, 1.35, 30, "32636e", "glass", 0)
	for a in 14:
		var ang := TAU * a / 14.0
		k.obox(Vector3(3.0 + cos(ang) * 4.52, 40.93, sin(ang) * 4.52), Vector3(0.18, 1.42, 0.18), Basis(Vector3.UP, -ang), "e3dfd4", "tile")
	k.cyl(3.0, 0.0, 41.75, 4.42, 4.42, 0.5, 30, "e3dfd4", "tile", 0)
	k.cyl(3.0, 0.0, 42.25, 4.9, 4.9, 0.40, 30, "dedacd", "tile", 3)
	k.cyl(3.0, 0.0, 42.65, 4.25, 4.25, 0.62, 26, "e0dcd0", "tile", 0)
	k.cyl(3.0, 0.0, 43.27, 4.6, 4.6, 0.26, 30, "d6d2c4", "tile", 3)
	# 格构天线桅杆
	for seg in 7:
		var sy := 43.55 + seg * 2.0
		var col_tint := "c3473c" if seg % 2 == 0 else "e2dfd4"
		for lx: float in [-0.32, 0.32]:
			for lz: float in [-0.32, 0.32]:
				k.box(3.0 + lx, sy + 1.0, lz, 0.085, 2.0, 0.085, col_tint, "metal")
		for lvl in 2:
			var ry := sy + 0.55 + lvl * 0.9
			k.box(3.0, ry, 0.32, 0.66, 0.055, 0.055, "6f6b62", "metal")
			k.box(3.0, ry, -0.32, 0.66, 0.055, 0.055, "6f6b62", "metal")
			k.box(2.68, ry, 0.0, 0.055, 0.055, 0.66, "6f6b62", "metal")
			k.box(3.32, ry, 0.0, 0.055, 0.055, 0.66, "6f6b62", "metal")
		k.obox(Vector3(3.0, sy + 1.0, 0.32), Vector3(0.05, 2.15, 0.05), Basis(Vector3.RIGHT, 0.55), "6f6b62", "metal")
		k.obox(Vector3(3.0, sy + 1.0, -0.32), Vector3(0.05, 2.15, 0.05), Basis(Vector3.RIGHT, -0.55), "6f6b62", "metal")
		k.obox(Vector3(2.68, sy + 1.0, 0.0), Vector3(0.05, 2.15, 0.05), Basis(Vector3.BACK, 0.55), "6f6b62", "metal")
		k.obox(Vector3(3.32, sy + 1.0, 0.0), Vector3(0.05, 2.15, 0.05), Basis(Vector3.BACK, -0.55), "6f6b62", "metal")
	k.cyl(3.0, 0.0, 57.5, 0.06, 0.025, 4.0, 6, "8c8880", "metal", 3)
	k.ball(Vector3(3.0, 61.5, 0.0), Vector3(0.13, 0.13, 0.13), "b5302a", "lamp")
	k.box(3.0, 57.0, 0.0, 1.2, 0.05, 0.05, "6f6b62", "metal")
	k.box(3.0, 58.7, 0.0, 0.8, 0.05, 0.05, "6f6b62", "metal")
	# 屋顶设备、旗杆与入口
	k.box(-5.5, top + 0.85, -3.2, 4.2, 1.7, 3.2, "c9c4b6", "concrete")
	k.box(9.0, top + 0.7, -3.8, 3.0, 1.4, 2.4, "c3beb1", "concrete")
	k.cyl(9.6, 5.0, top, 0.05, 0.04, 3.6, 6, "8c8880", "metal", 3)
	k.box(10.15, top + 2.85, 5.0, 1.1, 0.68, 0.04, "bd2f2a", "paint")
	for sx: float in [-1.0, 1.0]:
		k.box(sx * 12.9, top + 0.42, 5.8, 0.30, 0.84, 0.30, "e5e1d6", "tile")
		k.box(sx * 12.9, top + 0.42, -6.2, 0.30, 0.84, 0.30, "e5e1d6", "tile")
	k.box(0.0, top + 0.42, 6.02, 26.2, 0.84, 0.30, "e5e1d6", "tile")
	k.box(0.0, top + 0.42, -6.42, 26.2, 0.84, 0.30, "e5e1d6", "tile")
	k.box(0.35, 2.45, 6.32, 6.4, 3.9, 0.3, "d8d9d1", "tile")
	k.glazing(Vector3(0.35, 2.35, 6.52), 5.4, 3.4, 0.0, {"glass": "2b4b57", "frame": "c3c6bf", "cols": 4, "rows": 2, "fw": 0.08, "frame_key": "metal", "sill": false})
	k.box(0.35, 4.55, 7.1, 8.6, 0.30, 2.0, "e2dfd4", "tile")
	k.box(0.35, 0.32, 7.0, 7.6, 0.34, 1.8, "b8b2a4", "concrete")
	k.box(0.35, 0.18, 8.0, 8.0, 0.16, 0.9, "aaa496", "concrete")
	# 右前白色低附楼
	k.box(8.6, 2.65, 8.2, 8.6, 4.8, 2.8, "e4e1d6", "tile")
	k.box(8.6, 5.08, 8.2, 9.0, 0.22, 3.1, "d8d4c7", "tile")
	k.obox(Vector3(8.6, 3.55, 9.64), Vector3(7.4, 1.35, 0.07), Basis.IDENTITY, "3c818d", "glass")
	for m in 5:
		k.box(5.4 + m * 1.6, 3.55, 9.70, 0.14, 1.42, 0.14, "e4e1d6", "tile")

# ------------------------------------------------------------------ 7 灰混凝土凸窗老公寓
func bay_apartments() -> void:
	var fh := 3.0
	var top := 0.3 + 8.0 * fh
	k.box(0.0, (0.3 + top) * 0.5, 0.0, 15.0, top - 0.3, 12.0, "aaa69b", "pebble")
	# 右侧与左侧竖向白灰色分隔肋
	for sx: float in [-1.0, 1.0]:
		k.box(sx * 7.44, (0.3 + top) * 0.5, 5.96, 0.45, top - 0.3, 0.25, "bdb8ac", "plaster")
		k.box(sx * 7.44, (0.3 + top) * 0.5, -5.96, 0.45, top - 0.3, 0.25, "bdb8ac", "plaster")
	for f: int in 8:
		var base := 0.3 + f * fh
		# 正面通长悬挑楼板 + 圆角楼板
		k.box(0.6, base + 0.12, 6.55, 13.4, 0.24, 1.35, "928d82", "concrete")
		k.arc_wall(-5.5, 6.0, 0.0, 2.06, 0.0, PI, base + 0.10, base + 0.34, 12, "948f83", "concrete", 15)
		if f == 0:
			# 底层门窗与入口
			k.glazing(Vector3(0.8, 1.85, 6.06), 3.2, 2.7, 0.0, {"glass": "2c3a3f", "frame": "cbc8bd", "cols": 3, "rows": 2, "fw": 0.07, "frame_key": "metal", "sill": false})
			k.box(0.8, 3.34, 6.55, 4.0, 0.20, 1.2, "b1aa9c", "concrete")
			for wx: float in [-4.6, 4.6]:
				k.glazing(Vector3(wx, 1.75, 6.06), 1.6, 1.45, 0.0, {"glass": "324449", "frame": "cbc8bd", "cols": 2, "fw": 0.07, "frame_key": "metal"})
			k.box(0.8, 0.32, 7.0, 4.0, 0.32, 1.2, "a09a8d", "concrete")
			continue
		# 左列：圆弧玻璃凸窗（包角）
		k.arc_wall(-5.5, 6.0, 1.87, 1.94, 0.0, PI, base + 0.95, base + 2.60, 12, "3a5058", "glass", 3)
		k.arc_wall(-5.5, 6.0, 1.87, 2.03, 0.0, PI, base + 0.34, base + 0.95, 12, "8f8a7f", "concrete", 1)
		k.arc_wall(-5.5, 6.0, 1.80, 2.08, 0.0, PI, base + 2.60, base + 2.82, 12, "938e83", "concrete", 15)
		for a in 5:
			var ang := PI * float(a) / 4.0
			k.obox(Vector3(-5.5 + cos(ang) * 1.97, base + 1.78, 6.0 + sin(ang) * 1.97), Vector3(0.08, 1.68, 0.12), Basis(Vector3.UP, -ang), "d0cec4", "metal")
		# 中列：矩形玻璃凸窗
		k.box(0.0, base + 0.12, 6.78, 3.8, 0.24, 1.65, "928d82", "concrete")
		k.box(0.0, base + 0.58, 7.55, 3.3, 0.72, 0.16, "9a9589", "concrete")
		k.glazing(Vector3(0.0, base + 1.79, 7.52), 3.32, 1.72, 0.0, {"glass": "3c535c", "frame": "d0cec4", "cols": 4, "rows": 2, "fw": 0.06, "frame_key": "metal", "sill": false})
		for sx: float in [-1.0, 1.0]:
			k.glazing(Vector3(sx * 1.72, base + 1.79, 6.78), 1.45, 1.72, sx * PI * 0.5, {"glass": "3c535c", "frame": "d0cec4", "cols": 2, "rows": 2, "fw": 0.06, "frame_key": "metal", "sill": false})
		k.box(0.0, base + 2.70, 6.80, 3.8, 0.20, 1.6, "9b968a", "concrete")
		# 右列：玻璃凸窗（略窄）
		k.box(5.35, base + 0.12, 6.72, 3.55, 0.24, 1.5, "928d82", "concrete")
		k.box(5.35, base + 0.58, 7.42, 3.05, 0.72, 0.16, "989387", "concrete")
		k.glazing(Vector3(5.35, base + 1.77, 7.40), 3.08, 1.68, 0.0, {"glass": "344a52", "frame": "cbc8bc", "cols": 3, "rows": 2, "fw": 0.06, "frame_key": "metal", "sill": false})
		for sx: float in [-1.0, 1.0]:
			k.glazing(Vector3(5.35 + sx * 1.58, base + 1.77, 6.72), 1.32, 1.68, sx * PI * 0.5, {"glass": "344a52", "frame": "cbc8bc", "cols": 2, "rows": 2, "fw": 0.06, "frame_key": "metal", "sill": false})
		k.box(5.35, base + 2.68, 6.74, 3.55, 0.20, 1.45, "9b968a", "concrete")
		# 凹凸窗之间的平窗与空调
		for wx2: float in [-2.75, 2.65]:
			k.glazing(Vector3(wx2, base + 1.72, 6.06), 1.4, 1.48, 0.0, {"glass": "30444b", "frame": "cbc9bf", "cols": 2, "fw": 0.07, "frame_key": "metal"})
		if f % 2 == 0:
			k.ac_unit(Vector3(-2.05, base + 0.95, 6.06), 0.0)
		if f % 3 != 1:
			k.ac_unit(Vector3(3.45, base + 0.95, 6.06), 0.0)
		# 右侧面两列凸窗与窗
		for zc: float in [-2.6, 2.6]:
			k.box(8.15, base + 0.12, zc, 1.5, 0.24, 3.2, "928d82", "concrete")
			k.box(8.92, base + 0.58, zc, 0.16, 0.72, 2.8, "989387", "concrete")
			k.glazing(Vector3(8.88, base + 1.77, zc), 2.82, 1.7, PI * 0.5, {"glass": "354b53", "frame": "cfcbc0", "cols": 3, "rows": 2, "fw": 0.06, "frame_key": "metal", "sill": false})
			k.box(8.15, base + 2.68, zc, 1.45, 0.20, 3.2, "9b968a", "concrete")
			if (f + int(zc)) % 2 == 0:
				k.ac_unit(Vector3(7.52, base + 0.95, zc + 0.9), PI * 0.5)
		# 背面普通窗
		for c: int in 3:
			k.glazing(Vector3(-4.6 + c * 4.6, base + 1.7, -6.06), 1.6, 1.5, PI, {"glass": "34474c", "frame": "c5c2b7", "cols": 2, "fw": 0.07, "frame_key": "metal"})
	# 屋顶：女儿墙、铁栏、玻璃棚与屋顶花园
	k.box(0.0, top + 0.36, 5.90, 15.4, 0.72, 0.26, "9c978c", "concrete")
	k.box(0.0, top + 0.36, -5.90, 15.4, 0.72, 0.26, "9c978c", "concrete")
	k.box(-7.44, top + 0.36, 0.0, 0.26, 0.72, 12.0, "9c978c", "concrete")
	k.box(7.44, top + 0.36, 0.0, 0.26, 0.72, 12.0, "9c978c", "concrete")
	k.railing(Vector3(0.0, top + 0.72, 5.86), 14.8, 0.0, 1.15, "4b3f37", "metal", 0.34)
	k.railing(Vector3(7.40, top + 0.72, 0.0), 11.6, PI * 0.5, 1.15, "4b3f37", "metal", 0.34)
	# 屋顶玻璃棚
	k.box(1.6, top + 1.75, 3.2, 3.6, 1.85, 2.4, "5a777c", "glass")
	k.glazing(Vector3(1.6, top + 1.75, 4.42), 3.3, 1.75, 0.0, {"glass": "5c7a80", "frame": "8b8d87", "cols": 3, "rows": 2, "fw": 0.06, "frame_key": "metal", "sill": false})
	k.box(1.6, top + 2.76, 3.2, 4.0, 0.14, 2.8, "4b4945", "metal")
	# 屋顶花园植物
	var greens := ["3c5936", "486b3e", "557449", "3f5f3a"]
	for i in 9:
		var gx := -5.6 + i * 1.35
		var gz := -1.6 + sin(i * 1.9) * 1.4
		var gr := 0.45 + 0.16 * sin(i * 2.3)
		k.box(gx, top + 0.32, gz, gr * 1.5, 0.55, gr * 1.4, "8f8a7e", "concrete")
		k.ball(Vector3(gx, top + 0.72 + gr * 0.5, gz), Vector3(gr, gr * 0.85, gr), greens[i % 4], "plaster")
	# 角落一棵小树
	k.cyl(-6.0, 3.4, top + 0.55, 0.08, 0.06, 2.0, 6, "4f4236", "plaster", 0)
	k.ball(Vector3(-6.0, top + 2.75, 3.4), Vector3(0.75, 0.6, 0.75), "44653a", "plaster")
	k.ball(Vector3(-5.5, top + 3.15, 3.3), Vector3(0.55, 0.45, 0.55), "527649", "plaster")

# ------------------------------------------------------------------ 8 米色螺旋外廊高楼 + 橙色圆顶
func spiral_tower() -> void:
	var top := 48.9
	var yb := 0.3
	k.box(0.0, (yb + top) * 0.5, 0.0, 14.0, top - yb, 12.0, "d8ceb4", "tile")
	# 窗户阵列（正面 5 列 × 15 层）
	for f: int in 15:
		var base := 3.9 + f * 3.0
		for c: int in 5:
			var wx := -2.9 + c * 2.0
			k.glazing(Vector3(wx, base + 1.68, 6.06), 1.15, 1.35, 0.0, {"glass": "2d3439", "frame": "d7d2c2", "cols": 2, "fw": 0.06, "frame_key": "metal"})
		for c: int in 4:
			var wz := -4.2 + c * 2.8
			k.glazing(Vector3(7.06, base + 1.68, wz), 1.15, 1.35, PI * 0.5, {"glass": "2d3439", "frame": "d7d2c2", "cols": 2, "fw": 0.06, "frame_key": "metal"})
		for c: int in 3:
			k.glazing(Vector3(-3.2 + c * 3.2, base + 1.68, -6.06), 1.2, 1.35, PI, {"glass": "2d3439", "frame": "d7d2c2", "cols": 2, "fw": 0.06, "frame_key": "metal"})
		# 空调外机
		if f % 2 == 0:
			k.ac_unit(Vector3(1.1, base + 0.78, 6.06), 0.0)
		if f % 3 == 0:
			k.ac_unit(Vector3(7.06, base + 0.78, 1.4), PI * 0.5)
	# 底层入口
	k.box(0.0, 0.55, 6.04, 14.2, 0.5, 0.22, "8a8171", "concrete")
	k.glazing(Vector3(0.6, 1.9, 6.06), 3.2, 2.8, 0.0, {"glass": "2a3338", "frame": "c9c3b1", "cols": 3, "rows": 2, "fw": 0.07, "frame_key": "metal", "sill": false})
	k.box(0.6, 3.42, 6.55, 4.4, 0.20, 1.25, "cfc5ab", "tile_fine")
	for sx: float in [-1.0, 1.0]:
		k.box(0.6 + sx * 2.0, 1.75, 7.05, 0.16, 3.3, 0.16, "c9bfa5", "tile_fine")
	# 顶部两層棕红瓷砖带
	k.box(0.0, 51.95, 0.0, 14.6, 6.1, 12.6, "7a4437", "tile")
	k.box(0.0, 55.12, 0.0, 15.4, 0.26, 13.4, "5e3d33", "tile_fine")
	for row_y: float in [50.35, 53.35]:
		for c: int in 5:
			k.glazing(Vector3(-5.2 + c * 2.6, row_y, 6.36), 1.7, 1.35, 0.0, {"glass": "2b3338", "frame": "6d493c", "cols": 2, "fw": 0.07, "frame_key": "paint", "sill": false})
		for c: int in 4:
			k.glazing(Vector3(7.36, row_y, -4.2 + c * 2.8), 1.7, 1.35, PI * 0.5, {"glass": "2b3338", "frame": "6d493c", "cols": 2, "fw": 0.07, "frame_key": "paint", "sill": false})
		for c: int in 3:
			k.glazing(Vector3(-3.6 + c * 3.6, row_y, -6.36), 1.9, 1.35, PI, {"glass": "2b3338", "frame": "6d493c", "cols": 2, "fw": 0.07, "frame_key": "paint", "sill": false})
	# 橙色圆形塔亭（观光/设备圆顶）
	k.cyl(0.0, 0.2, 55.25, 4.6, 4.6, 1.5, 30, "d37a44", "tile_fine", 0)
	k.cyl(0.0, 0.2, 56.75, 4.68, 4.68, 1.25, 30, "303b42", "glass", 0)
	for a in 18:
		var ang := TAU * a / 18.0
		k.obox(Vector3(cos(ang) * 4.76, 57.38, 0.2 + sin(ang) * 4.76), Vector3(0.20, 1.32, 0.20), Basis(Vector3.UP, -ang), "c96f3e", "tile_fine")
	k.cyl(0.0, 0.2, 58.0, 4.95, 4.95, 1.1, 30, "d98048", "tile_fine", 0)
	k.cyl(0.0, 0.2, 59.1, 5.35, 5.35, 0.42, 30, "c96e3d", "tile_fine", 3)
	k.cyl(0.0, 0.2, 59.52, 4.3, 3.0, 0.92, 26, "d17b46", "tile_fine", 3)
	# 塔顶天线
	k.cyl(0.0, 0.2, 60.4, 0.07, 0.03, 8.4, 6, "77736b", "metal", 3)
	k.cyl(-1.5, 0.2, 60.4, 0.05, 0.03, 5.2, 6, "77736b", "metal", 3)
	k.cyl(1.5, 0.2, 60.4, 0.05, 0.03, 5.2, 6, "77736b", "metal", 3)
	for h: float in [62.2, 64.0, 66.0]:
		k.box(0.0, h, 0.2, 1.8 if h < 65.0 else 1.0, 0.05, 0.05, "77736b", "metal")
	k.box(0.0, 62.8, 0.2, 0.05, 0.05, 1.5, "77736b", "metal")
	k.ball(Vector3(0.0, 68.9, 0.2), Vector3(0.12, 0.12, 0.12), "b5302a", "lamp")
	# 屋顶蓝色水箱与设备间
	k.box(-5.6, 56.4, -4.0, 2.0, 2.4, 2.2, "2f5fa8", "metal")
	k.box(-5.6, 57.66, -4.0, 2.1, 0.12, 2.3, "274d8a", "metal")
	k.box(4.6, 56.0, -4.1, 2.6, 1.6, 2.2, "6b4539", "tile_fine")
	# 左侧螺旋外廊（每层半圆挑台，左右交错）
	for f: int in 15:
		var base := 3.9 + f * 3.0
		var cx := -5.5 + 0.55 * sin(float(f) * 1.7)
		k.arc_wall(cx, 6.0, 0.0, 2.05, 0.0, PI, base + 0.45, base + 0.68, 12, "d2c8ae", "tile_fine", 15)
		k.arc_wall(cx, 6.0, 1.84, 2.02, 0.0, PI, base + 0.68, base + 1.55, 12, "cbc1a6", "tile_fine", 5)
		k.arc_wall(cx, 6.0, 1.98, 2.07, 0.0, PI, base + 1.52, base + 1.60, 12, "5a4b40", "metal", 7)
	k.box(0.0, top + 0.35, 5.94, 14.0, 0.70, 0.24, "c9bfa4", "tile_fine")
