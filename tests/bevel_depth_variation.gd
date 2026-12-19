extends SceneTree
## 倒角回归：同一条直边上必须有多段深浅不同的倒角深度，且深度按物体尺度分级（不再全局 5 cm）。
func _initialize() -> void:
	var bake := preload("res://src/core/surface_bake.gd")
	var bad := 0
	# 1) 尺度分级：小件毫米级、家具厘米级、车体/建筑封顶 5 cm
	var small := bake.base_depth_m(0.05)
	var bolt := bake.base_depth_m(0.12)
	var chair := bake.base_depth_m(1.2)
	var coach := bake.base_depth_m(26.0)
	var block := bake.base_depth_m(60.0)
	print("[bevel] base_depth 0.05m=%.3f m, 0.12m=%.3f m, 1.2m=%.3f m, 26m=%.3f m, 60m=%.3f m" % [small, bolt, chair, coach, block])
	if not (small >= 0.003 and small <= 0.0045 and chair > 0.008 and coach > 0.03 and coach <= 0.06 and block <= 0.06):
		push_error("倒角基准深度没有按物体尺度分级")
		bad += 1
	# 2) 同一条 26 m 长边上，必须出现多段不同深度（最大/最小 ≥ 2 倍），且段数 ≥ 3
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x7a11
	var segments := bake.edge_segments(26.0)
	var profile: PackedFloat32Array = bake.edge_depth_profile(rng, segments, 1.0, coach)
	var lo := INF
	var hi := -INF
	var plateau := {}
	for v in profile:
		lo = minf(lo, v)
		hi = maxf(hi, v)
		plateau[int(round(v * 100.0))] = true
	print("[bevel] segments=%d depth=%.3f..%.3f m, distinct=%d" % [segments, lo, hi, plateau.size()])
	if not (hi / maxf(lo, 0.000001) >= 2.0 and plateau.size() >= 3):
		push_error("一条边上没有多段深浅不同的倒角")
		bad += 1
	# 3) 深度不得超过对侧面高度的一半（否则带子越过三角面）
	var alt := 1.0
	var capped: PackedFloat32Array = bake.edge_depth_profile(rng, bake.edge_segments(8.0), alt, coach)
	for v in capped:
		if v > alt * 0.5 + 0.000001:
			push_error("倒角带宽越过三角面: %.3f > %.3f" % [v, alt * 0.5])
			bad += 1
			break
	# 4) 同一条边两侧（flip=false/true）深度序列不同：两侧各自风化，不镜像
	var r1 := RandomNumberGenerator.new()
	r1.seed = 0x7a11
	var r2 := RandomNumberGenerator.new()
	r2.seed = 0x7a11 ^ 0x51ed27
	var p1: PackedFloat32Array = bake.edge_depth_profile(r1, bake.edge_segments(6.0), 0.5, chair)
	var p2: PackedFloat32Array = bake.edge_depth_profile(r2, bake.edge_segments(6.0), 0.5, chair)
	if p1 == p2:
		push_error("同一条边两侧的倒角深度完全相同（缺少各自的风化差异）")
		bad += 1
	print("RESULT ", "FAIL " + str(bad) if bad > 0 else "PASS")
	quit(1 if bad > 0 else 0)
