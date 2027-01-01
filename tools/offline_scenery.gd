extends SceneryGenerator

func generate(p_track: TrackPath, p_field: TerrainField, p_seed: int, p_overrides: Dictionary = {}) -> void:
	_clear_chunks()
	track = p_track
	field = p_field
	# 布点时按无建筑地基的自然地形取值；生成完由主程序把 building_pads 交给 TerrainField 并重铺地形。
	if field != null:
		field.clear_pads()
	building_pads.clear()
	rain_eaves.clear()
	base_seed = p_seed
	density = float(p_overrides.get("density", 1.0))
	rail_scatter = bool(p_overrides.get("rail_scatter", false))
	tree_density_scale = clampf(float(p_overrides.get("tree_density", 1.0)), 0.0, 2.5)
	house_density_scale = clampf(float(p_overrides.get("house_density", 1.0)), 0.0, 2.5)
	near_density_scale = clampf(float(p_overrides.get("near_density", 1.0)), 0.0, 2.5)
	prop_weights = p_overrides.get("weights", {}) if p_overrides.get("weights", {}) is Dictionary else {}
	manual_placements = p_overrides.get("manual", [])
	set_prop_clear(p_overrides.get("prop_clear", []))
	keep_clear = p_overrides.get("keep_clear", []) if p_overrides.get("keep_clear", []) is Array else []
	var t_mesh := Time.get_ticks_msec()
	_ensure_meshes()
	last_timings = {"mesh_ms": Time.get_ticks_msec() - t_mesh}
	catalog_fingerprint = _fingerprint()
	if track.seed_value == 20001021:
		layout_signature = catalog_fingerprint
		total_instances = 0
		_pending_catalog_rebuild = false
		_stream_line(0.0)
		generated.emit(get_stats())
		return
	var n_chunks := maxi(int(ceil(track.length / chunk_len)), 4 if track.curve.closed else 1)
	chunks.resize(n_chunks)
	var manual_by_chunk := {}
	for m in manual_placements:
		if not (m is Dictionary):
			continue
		var d: Dictionary = m
		var sv := fposmod(float(d.get("s", 0.0)), track.length)
		var ci := int(floor(sv / chunk_len)) % n_chunks
		if not manual_by_chunk.has(ci):
			manual_by_chunk[ci] = []
		manual_by_chunk[ci].append(d)
	var sig_parts := PackedStringArray()
	total_instances = 0
	var t_chunks := Time.get_ticks_msec()
	for ci in n_chunks:
		var ml: Array = manual_by_chunk.get(ci, [])
		var chunk := _generate_chunk(ci, ml)
		chunks[ci] = chunk
		total_instances += int(chunk["count"])
		sig_parts.append("%d|%s" % [ci, String(chunk["sig"])])
	last_timings["chunk_ms"] = Time.get_ticks_msec() - t_chunks
	var t_yards := Time.get_ticks_msec()
	preload("res://src/scenery/house_yards.gd").new().populate(chunks, building_pads, field, base_seed)
	last_timings["yard_ms"] = Time.get_ticks_msec() - t_yards
	layout_signature = "\n".join(sig_parts).sha256_text()
	_pending_catalog_rebuild = false
	update_streaming(0.0)
	generated.emit(get_stats())

func _ensure_meshes() -> void:
	var ms_build := 0
	var ms_post := 0
	var ms_normal := 0
	var ms_mat := 0
	var ms_ledge := 0
	var ledge_jobs: Array = []
	var slow: Array = []
	for id in catalog.keys():
		var e: Dictionary = catalog[id]
		if not _prop_allowed_in_region(e):
			continue
		if not e.has("_mesh"):
			var t_b := Time.get_ticks_msec()
			var mesh = (e["builder"] as Callable).call()
			var dt_b := Time.get_ticks_msec() - t_b
			ms_build += dt_b
			slow.append([dt_b, String(id)])
			if mesh == null:
				push_warning("景物 builder 返回空网格: " + String(id))
				continue
			e["_mesh"] = mesh
			var t_p := Time.get_ticks_msec()
			SurfaceNormalManager.apply_to_mesh(mesh, e, String(e.get("plugin_id", "builtin")))
			ms_normal += Time.get_ticks_msec() - t_p
			var t_m := Time.get_ticks_msec()
			for surface in mesh.get_surface_count():
				var surface_mat: Material = mesh.surface_get_material(surface)
				if e["category"] == "building":
					PropMeshFactory.register_building_surface(surface_mat)
				# 全局天气层：所有建筑/景物默认自动覆雪，无需各 builder/plugin 额外接入。
				PropMeshFactory.attach_snow_coat_auto(surface_mat)
				PropMeshFactory.attach_grime(surface_mat)
				PropMeshFactory.attach_runoff(surface_mat)
			PropMeshFactory.set_runoff_bounds(mesh)
			ms_mat += Time.get_ticks_msec() - t_m
			if e["category"] == "building" and mesh is ArrayMesh:
				ledge_jobs.append(mesh)
			ms_post += Time.get_ticks_msec() - t_p
		if e.has("builder_far") and (e["builder_far"] as Callable).is_valid() and not e.has("_mesh_far"):
			var t_f := Time.get_ticks_msec()
			var far_mesh = (e["builder_far"] as Callable).call()
			ms_build += Time.get_ticks_msec() - t_f
			if far_mesh != null:
				e["_mesh_far"] = far_mesh
				var t_pf := Time.get_ticks_msec()
				SurfaceNormalManager.apply_to_mesh(far_mesh, e, String(e.get("plugin_id", "builtin")))
				if e["category"] == "building":
					for surface in far_mesh.get_surface_count():
						PropMeshFactory.register_building_surface(far_mesh.surface_get_material(surface))
				ms_post += Time.get_ticks_msec() - t_pf

	var t_l := Time.get_ticks_msec()
	# 檐雪烘焙会创建三角网格资源，放到工作线程里实测会阻塞，保持主线程串行。
	for mesh in ledge_jobs:
		preload("res://src/weather/ledge_snow.gd").building(mesh)
	ms_ledge = Time.get_ticks_msec() - t_l
	slow.sort_custom(func(a, b): return int(a[0]) > int(b[0]))
	print("[scenery] 网格细分：构建 %d ms / 后处理 %d ms（法线 %d / 材质 %d / 檐雪 %d）| 最慢 %s" % [ms_build, ms_post, ms_normal, ms_mat, ms_ledge, str(slow.slice(0, 5))])

func _fingerprint() -> String:
	var ids: Array = catalog.keys()
	ids.sort()
	var s := ""
	for id in ids:
		var e: Dictionary = catalog[id]
		if not _prop_allowed_in_region(e):
			continue
		# Track-edge scrub has its own deterministic strip below. Keeping it out of
		# the woodland fingerprint preserves the existing tree/house scatter seed.
		if bool(e.get("trackside_scrub", false)):
			continue
		s += "%s:%.2f:%s;%s:%s;" % [String(id), float(e["weight"]), String(e["category"]), str(e["scale"]), "1" if e.has("_mesh_far") else "0"]
	return s.sha256_text()

func _ids_in_category(cat: String) -> Array:
	var out: Array = []
	for id in catalog.keys():
		var e: Dictionary = catalog[id]
		if not e.get("brush_only",false) and String(e["category"]) == cat and e.has("_mesh") and _prop_allowed_in_region(e):
			out.append(String(id))
	out.sort()
	return out

func _weighted_pick(rng: RandomNumberGenerator, ids: Array) -> String:
	if ids.is_empty():
		return ""
	var total := 0.0
	for id in ids:
		total += maxf(float(catalog[id]["weight"]) * float(prop_weights.get(String(id), 1.0)), 0.0)
	if total <= 0.0:
		return ""
	var r := rng.randf() * total
	for id in ids:
		r -= maxf(float(catalog[id]["weight"]) * float(prop_weights.get(String(id), 1.0)), 0.0)
		if r <= 0.0:
			return String(id)
	for i in range(ids.size() - 1, -1, -1):
		if float(prop_weights.get(String(ids[i]), 1.0)) > 0.0:
			return String(ids[i])
	return String(ids[ids.size() - 1])

func _rand_scale(rng: RandomNumberGenerator, id: String) -> float:
	var sr: Vector2 = catalog[id]["scale"]
	return rng.randf_range(sr.x, sr.y)

func _add_item(item_map: Dictionary, type_id: String, xf: Transform3D, ignore_road: bool = false) -> void:
	if field != null and not field.in_bounds(xf.origin.x,xf.origin.z): return
	if track.seed_value == TrackPath.BLANK and not ignore_road: return
	if track.seed_value == TrackPath.DEFAULT and not ignore_road:
		if preload("res://src/core/default_route.gd").reserved(xf.origin.x,xf.origin.z): return
		if field.distance_to_track(xf.origin.x,xf.origin.z)<6.0: return
	if track.seed_value == 20001021 and not ignore_road:
		var p := xf.origin
		if absf(p.x) < 55 and absf(p.z + 117) < 110: return
		if absf(p.x) < 140 and absf(p.z - 111) < 110: return
		if field.distance_to_track(p.x, p.z) < 6.0: return
	if not ignore_road and road_clearance_query.is_valid():
		var cat := String((catalog.get(type_id, {}) as Dictionary).get("category", ""))
		var clr := 13.0 if cat == "building" else (7.5 if cat == "tree" else 3.0)
		if bool(road_clearance_query.call(xf.origin.x, xf.origin.z, clr)):
			return
	if not item_map.has(type_id):
		item_map[type_id] = []
	item_map[type_id].append(xf)

const START_DECIDUOUS_RADIUS := 150.0

# 偏向近轨带，保留原线路未启用散布时的随机序列。
static func rail_tree_offset(u: float) -> float:
	return 14.0 + 36.0 * u * u

func _outside_rail_band(pos: Vector3) -> bool:
	if not rail_scatter:
		return false
	var distance := field.distance_to_track(pos.x, pos.z)
	return distance < 12.5 or distance > 50.0

func _generate_chunk(ci: int, manual_list: Array) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:%d:%s" % [base_seed, ci, catalog_fingerprint])
	var s0 := float(ci) * chunk_len
	var item_map := {}
	var houses: Array = []
	var litter_xf: Array = []
	var litter_custom: Array = []
	# 1) 用户手动指定（优先，始终生成）
	for m in manual_list:
		var d: Dictionary = m
		var t := String(d.get("type", "rock"))
		if not catalog.has(t) or not catalog[t].has("_mesh"):
			continue
		var ms := fposmod(float(d.get("s", 0.0)), track.length)
		var mlat := float(d.get("lateral", 18.0))
		var pos := track.point_at(ms, mlat, 0.0)
		pos.y = field.height_at(pos.x, pos.z) + float(d.get("y_offset", 0.0))
		var sc := float(d.get("scale", 1.0))
		var rot := float(d.get("rot", 0.0))
		var xf := Transform3D(Basis(Vector3.UP, rot).scaled(Vector3(sc, sc, sc)), pos)
		_add_item(item_map, t, xf, true)
		if _is_deciduous(t):
			_add_litter_around(litter_xf, litter_custom, rng, xf, field, t)
		if String(catalog[t]["category"]) == "building":
			houses.append(Vector2(pos.x, pos.z))
	var manual_counts := {}
	for id in item_map:
		manual_counts[id] = item_map[id].size()
	# 2) 建筑（低概率，随机位置，避开既有建筑）
	var building_ids := _ids_in_category("building") if track.curve.closed else []
	if not building_ids.is_empty() and house_density_scale > 0.01 and rng.randf() < clampf(0.56 * density * house_density_scale, 0.0, 0.95):
		for b in (1 + (1 if rng.randf() < 0.25 else 0)):
			var bs := s0 + rng.randf_range(10.0, chunk_len - 10.0)
			var side := -1.0 if rng.randf() < 0.5 else 1.0
			var blat := side * rng.randf_range(20.0, 48.0)
			var bp := track.point_at(bs, blat, 0.0)
			if field != null and field.is_in_tunnel_sector(bp.x, bp.z, 12.0, 58.0):
				continue
			var bxz := Vector2(bp.x, bp.z)
			var ok := true
			for hxz in houses:
				if (hxz as Vector2).distance_to(bxz) < 28.0:
					ok = false
					break
			if not ok:
				continue
			bp.y = field.height_at(bp.x, bp.z) - 0.25
			var bt := String(building_ids[rng.randi() % building_ids.size()])
			var bsc := _rand_scale(rng, bt)
			var bb := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(bsc, bsc, bsc))
			_add_item(item_map, bt, Transform3D(bb, bp))
			houses.append(bxz)
	# 3) 近轨随机杂草/灌木/碎石（高密度，随机抖动）
	var near_ids := _ids_in_category("near")
	if not near_ids.is_empty():
		var n_near := int(round(chunk_len * 0.72 * density * near_density_scale))
		for i in n_near:
			var ts := s0 + rng.randf() * chunk_len
			var tside := -1.0 if rng.randf() < 0.5 else 1.0
			var tlat := tside * rng.randf_range(3.9, 13.5)
			var tp := track.point_at(ts, tlat, 0.0)
			var tg := _weighted_pick(rng, near_ids)
			if tg == "":
				continue
			tp.y = field.height_at(tp.x, tp.z) - 0.03
			var scn := _rand_scale(rng, tg)
			var nb := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(scn, scn, scn))
			_add_item(item_map, tg, Transform3D(nb, tp))
	# 4) 随机树丛：簇中心随机 + 簇内正态随机偏移 → 自然聚散
	var all_tree_ids := [] if track.seed_value==TrackPath.BLANK else _ids_in_category("tree")
	var scrub_ids: Array = all_tree_ids.filter(func(id: String) -> bool:
		return bool(catalog[id].get("trackside_scrub", false)))
	var tree_ids: Array = all_tree_ids.filter(func(id: String) -> bool:
		return not bool(catalog[id].get("trackside_scrub", false)))
	if not tree_ids.is_empty():
		# 环线首尾在同一机位，按树的实际平面位置筛选。替换及新增落叶不消耗布局随机流。
		var start := track.point_at(0.0, 0.0, 0.0)
		var center := Vector2(start.x, start.z)
		var deciduous := tree_ids.filter(_is_deciduous)
		var local_rng := RandomNumberGenerator.new()
		local_rng.seed = hash([base_seed, ci, "start_deciduous"])
		var cluster_count := int(round(rng.randf_range(2.2, 5.2) * clampf(density, 0.2, 1.6) * tree_density_scale))
		for c in cluster_count:
			var cs := s0 + rng.randf() * chunk_len
			var cside := -1.0 if rng.randf() < 0.5 else 1.0
			var clat := cside * (rail_tree_offset(rng.randf()) if rail_scatter else rng.randf_range(20.0, 70.0))
			var crad := rng.randf_range(6.0, 19.0)
			var ccount := rng.randi_range(5, 15)
			for k in ccount:
				var s_off: float = rng.randfn(0.0, crad * 0.55)
				var lat_off: float = rng.randfn(0.0, crad * 0.5)
				var ws := s0 + fposmod(cs - s0 + s_off, chunk_len)
				var wlat := clat + lat_off
				if absf(wlat) < 12.5 or absf(wlat) > MAX_LATERAL:
					continue
				var wp := track.point_at(ws, wlat, 0.0)
				var wxz := Vector2(wp.x, wp.z)
				var blocked := false
				for hxz in houses:
					if (hxz as Vector2).distance_to(wxz) < 11.0:
						blocked = true
						break
				if blocked and absf(wlat) + 14.0 <= MAX_LATERAL:
					# 房屋附近不直接少一棵树：把候选树向外侧让开，保持自然密度与布局稳定。
					wlat += 14.0 if wlat >= 0.0 else -14.0
					wp = track.point_at(ws, wlat, 0.0)
					wxz = Vector2(wp.x, wp.z)
					blocked = false
					for hxz in houses:
						if (hxz as Vector2).distance_to(wxz) < 11.0:
							blocked = true
							break
				if blocked or _outside_rail_band(wp) or field.slope_at(wp.x, wp.z) > 0.62 or field.is_cut_face(wp.x, wp.z) or _in_keep_clear(wp.x, wp.z):
					continue
				wp.y = field.height_at(wp.x, wp.z) - 0.08
				var tt := _weighted_pick(rng, tree_ids)
				var replaced := track.curve.closed and wxz.distance_to(center) <= START_DECIDUOUS_RADIUS and not _is_deciduous(tt)
				if replaced:
					tt = _weighted_pick(local_rng, deciduous)
				if tt == "":
					continue
				var sct := _rand_scale(rng, tt)
				var tb := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sct, sct, sct))
				var txf := Transform3D(tb, wp)
				_add_item(item_map, tt, txf)
				if _is_deciduous(tt):
					_add_litter_around(litter_xf, litter_custom, local_rng if replaced else rng, txf, field, tt)
		# 5) 稀疏孤树/孤石，补足随机性
		var n_single := int(round(rng.randf_range(4.0, 11.0) * density * tree_density_scale))
		for i in n_single:
			var ss := s0 + rng.randf() * chunk_len
			var sside := -1.0 if rng.randf() < 0.5 else 1.0
			var slat := sside * (rail_tree_offset(rng.randf()) if rail_scatter else rng.randf_range(13.0, 54.0))
			var sp := track.point_at(ss, slat, 0.0)
			var sxz := Vector2(sp.x, sp.z)
			var blk := false
			for hxz in houses:
				if (hxz as Vector2).distance_to(sxz) < 11.0:
					blk = true
					break
			if blk and absf(slat) + 14.0 <= MAX_LATERAL:
				slat += 14.0 if slat >= 0.0 else -14.0
				sp = track.point_at(ss, slat, 0.0)
				sxz = Vector2(sp.x, sp.z)
				blk = false
				for hxz in houses:
					if (hxz as Vector2).distance_to(sxz) < 11.0:
						blk = true
						break
			if blk or _outside_rail_band(sp) or field.slope_at(sp.x, sp.z) > 0.66 or field.is_cut_face(sp.x, sp.z) or _in_keep_clear(sp.x, sp.z):
				continue
			sp.y = field.height_at(sp.x, sp.z) - 0.08
			var st := _weighted_pick(rng, tree_ids)
			var replaced := track.curve.closed and sxz.distance_to(center) <= START_DECIDUOUS_RADIUS and not _is_deciduous(st)
			if replaced:
				st = _weighted_pick(local_rng, deciduous)
			if st == "":
				continue
			var scs := _rand_scale(rng, st)
			var sb := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(scs, scs, scs))
			var sxf := Transform3D(sb, sp)
			_add_item(item_map, st, sxf)
			if _is_deciduous(st):
				_add_litter_around(litter_xf, litter_custom, local_rng if replaced else rng, sxf, field, st)
	# Wild, unnamed trackside scrub: a dense, irregular hillside belt on one side
	# at a time. Separate RNG and a 360 m side run keep the planting from flickering
	# across both sides or reshuffling the existing woodland.
	if not scrub_ids.is_empty():
		var scrub_rng := RandomNumberGenerator.new()
		scrub_rng.seed = hash([base_seed, ci, "trackside_scrub"])
		var side_run := int(floor(s0 / (chunk_len * 3.0)))
		var scrub_side := -1.0 if int(hash([base_seed, side_run, "scrub_side"])) % 2 == 0 else 1.0
		var scrub_pressure := clampf(density * tree_density_scale, 0.0, 1.6)
		var scrub_rows := 0
		if scrub_pressure > 0.01:
			scrub_rows = 1 + int(scrub_pressure >= 0.30) + int(scrub_pressure >= 0.65) + int(scrub_pressure >= 1.0)
		var scrub_spacing := lerpf(5.0, 2.35, clampf(scrub_pressure / 1.6, 0.0, 1.0))
		var scrub_steps := int(ceil(chunk_len / scrub_spacing))
		for row in scrub_rows:
			for plant_index in scrub_steps:
				if scrub_rng.randf() > 0.94:
					continue
				var plant_s := s0 + (float(plant_index) + scrub_rng.randf_range(-0.30, 0.30)) * scrub_spacing
				if plant_s >= s0 + chunk_len:
					continue
				var lateral := track.line_offset(plant_s) + 5.5 + float(row) * 3.7 + scrub_rng.randfn(0.0, 1.7)
				lateral = maxf(track.line_offset(plant_s) + 4.6, lateral)
				if lateral > MAX_LATERAL - 4.0:
					continue
				var shrub_pos := track.point_at(plant_s, scrub_side * lateral, 0.0)
				if field.slope_at(shrub_pos.x, shrub_pos.z) > 0.86 or field.is_cut_face(shrub_pos.x, shrub_pos.z):
					continue
				if field.is_in_tunnel_sector(shrub_pos.x, shrub_pos.z, 8.0, MAX_LATERAL) or _in_keep_clear(shrub_pos.x, shrub_pos.z):
					continue
				var shrub_xz := Vector2(shrub_pos.x, shrub_pos.z)
				var house_blocked := false
				for house_xz in houses:
					if (house_xz as Vector2).distance_to(shrub_xz) < 11.0:
						house_blocked = true
						break
				if house_blocked:
					continue
				shrub_pos.y = field.height_at(shrub_pos.x, shrub_pos.z) - 0.04
				var shrub_id := _weighted_pick(scrub_rng, scrub_ids)
				if shrub_id == "":
					continue
				var shrub_scale := _rand_scale(scrub_rng, shrub_id)
				var shrub_basis := Basis(Vector3.UP, scrub_rng.randf() * TAU).scaled(Vector3.ONE * shrub_scale)
				var shrub_xf := Transform3D(shrub_basis, shrub_pos)
				_add_item(item_map, shrub_id, shrub_xf)
				if _is_deciduous(shrub_id):
					_add_litter_around(litter_xf, litter_custom, scrub_rng, shrub_xf, field, shrub_id)
	if track.seed_value == TrackPath.DEFAULT:
		landscape(self,ci,item_map)
	if track.seed_value == 20001021 and ci == 19:
		_ridge_grove(item_map)
	# 登记建筑地基：建筑坐在整平的地基上（占地包围圆 + 平滑过渡），避免坡地上悬空/穿地。
	if track.seed_value == 20001021 and ci in [0,29]:
		var side := -1 if ci == 0 else 1
		var styles := ["dorm","ochre","gallery","blue","peach"]
		for j in 7:
			for row in 2:
				var id := "old_flat_%s_%d" % [styles[(j+row+ci)%5],(j+row)%2]
				if catalog.has(id) and catalog[id].has("_mesh"):
					var pos := Vector3(-273+j*32,0,side*(302-row*36))
					_add_item(item_map,id,Transform3D(Basis(Vector3.UP,PI if side < 0 else 0),pos),true)
	var pad_margin := 0.8
	var pad_blend := 7.0
	for t in item_map.keys():
		if not catalog.has(t):
			continue
		var pe: Dictionary = catalog[t]
		if String(pe.get("category", "")) != "building":
			continue
		var pm = pe.get("_mesh")
		if not (pm is Mesh):
			continue
		var ab: AABB = (pm as Mesh).get_aabb()
		var reach_x := maxf(absf(ab.position.x), absf(ab.end.x))
		var reach_z := maxf(absf(ab.position.z), absf(ab.end.z))
		var base_radius := sqrt(reach_x * reach_x + reach_z * reach_z)
		for xf_item in (item_map[t] as Array):
			var bxf: Transform3D = xf_item
			var bo := bxf.origin
			var bscale := maxf(bxf.basis.x.length(), bxf.basis.z.length())
			building_pads.append({
				"x": bo.x, "z": bo.z,
				"y": field.height_at(bo.x, bo.z),
				"radius": base_radius * bscale + pad_margin,
				"blend": pad_blend,
			})
	# 建节点：每种景物一个 MultiMeshInstance3D
	var root := Node3D.new()
	root.name = "Chunk_%02d" % ci
	add_child(root)
	var litter_mat: ShaderMaterial = null
	if not litter_xf.is_empty():
		litter_mat = _build_litter_node(root, litter_xf, litter_custom)
	var count := 0
	var sig_parts := PackedStringArray()
	var layout: Array = []
	var keys: Array = item_map.keys()
	keys.sort()
	for t in keys:
		var list: Array = item_map[t]
		if list.is_empty():
			continue
		var entry: Dictionary = catalog[t]
		if entry.has("_distant"):
			tree_batch(root,t,entry,list,load_distance)
			count += list.size()
			for xf in list:
				layout.append({"type":String(t),"transform":xf})
				sig_parts.append("%s:%s" % [t,xf])
			continue
		var use_scrub_tint := bool(entry.get("trackside_scrub", false))
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = use_scrub_tint
		mm.mesh = entry["_mesh"]
		mm.instance_count = list.size()
		var has_far := entry.has("_mesh_far")
		var mm_far: MultiMesh = null
		if has_far:
			mm_far = MultiMesh.new()
			mm_far.transform_format = MultiMesh.TRANSFORM_3D
			mm_far.use_custom_data = use_scrub_tint
			mm_far.mesh = entry["_mesh_far"]
			mm_far.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
			if mm_far != null:
				mm_far.set_instance_transform(i, list[i])
			if use_scrub_tint:
				var instance_tint := _trackside_scrub_tint(String(t), ci, list[i])
				mm.set_instance_custom_data(i, instance_tint)
				if mm_far != null:
					mm_far.set_instance_custom_data(i, instance_tint)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MM_" + String(t)
		mmi.multimesh = mm
		var mesh_bb := mm.mesh.get_aabb()
		mmi.set_instance_shader_parameter("grime_floor", mesh_bb.position.y)
		if mm.mesh.has_meta("rain_eaves"):
			var edges: PackedVector3Array = mm.mesh.get_meta("rain_eaves")
			if edges.size() >= 2:
				mmi.set_instance_shader_parameter("grime_eave", Vector3(absf(edges[0].x), edges[0].y, absf(edges[0].z)))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(entry["shadow"]) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if has_far:
			mmi.visibility_range_end = _near_lod_end()
			mmi.visibility_range_end_margin = _lod_margin(32.0)
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		else:
			mmi.visibility_range_end = _far_lod_end()
			mmi.visibility_range_end_margin = _lod_margin(60.0)
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		root.add_child(mmi)
		# 建筑插件也可在 Mesh 上声明成对的 rain_eaves 局部端点。
		if mm.mesh.has_meta("rain_eaves"):
			var edges: PackedVector3Array = mm.mesh.get_meta("rain_eaves")
			for xf: Transform3D in list:
				for j in range(0, edges.size() - 1, 2):
					rain_eaves.append({"owner": mmi, "a": xf * edges[j], "b": xf * edges[j+1], "acc": 0.0})
		if mm_far != null:
			var mmi_far := MultiMeshInstance3D.new()
			mmi_far.name = "MM_%s_LOD1" % String(t)
			mmi_far.multimesh = mm_far
			mmi_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi_far.visibility_range_begin = _far_lod_begin()
			mmi_far.visibility_range_begin_margin = _lod_margin(32.0)
			mmi_far.visibility_range_end = _far_lod_end()
			mmi_far.visibility_range_end_margin = _lod_margin(60.0)
			mmi_far.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			root.add_child(mmi_far)
		count += list.size()
		for xf in list:
			layout.append({"type": String(t), "transform": xf})
			var o: Vector3 = (xf as Transform3D).origin
			var sc = (xf as Transform3D).basis.get_scale().x
			sig_parts.append("%s:%.2f,%.2f,%.2f,%.2f" % [String(t), o.x, o.y, o.z, sc])
	if not _prop_grid.is_empty():
		_mask_chunk(root, manual_counts, _prop_grid, layout, ci, true)
	if not _painted_clear.is_empty():
		_mask_chunk(root, manual_counts, _clear_grid(_painted_clear), layout, ci)
	return {"index": ci, "start_s": s0, "manual_counts": manual_counts, "root": root, "count": count, "sig": ",".join(sig_parts), "layout": layout, "active": true, "litter_count": litter_xf.size(), "litter_mat": litter_mat}

func _in_keep_clear(x: float, z: float, extra: float = 0.0) -> bool:
	if keep_clear.is_empty():
		return false
	for c in keep_clear:
		if not (c is Dictionary):
			continue
		var cd: Dictionary = c
		if cd.has("rect"):
			if JHRailRouteDoc.clear_rect(cd).grow(extra+0.0001).has_point(Vector2(x,z)): return true
			continue
		var r := float(cd.get("r", 6.0)) + extra
		if Vector2(x - float(cd.get("x", 0.0)), z - float(cd.get("z", 0.0))).length() <= r:
			return true
	return false

func _is_deciduous(id: String) -> bool:
	if not catalog.has(id):
		return false
	var e: Dictionary = catalog[id]
	return String(e.get("category", "")) == "tree" and bool(e.get("deciduous", false))

func _ensure_litter_quad() -> QuadMesh:
	if _litter_quad == null:
		_litter_quad = QuadMesh.new()
		_litter_quad.size = Vector2(0.30, 0.42)
	return _litter_quad

func _add_litter_around(out_xf: Array, out_custom: Array, rng: RandomNumberGenerator, tree_xf: Transform3D, p_field: TerrainField, tree_id: String) -> void:
	if p_field == null:
		return
	var entry: Dictionary = catalog.get(tree_id, {})
	var form := String(entry.get("leaf_form", _leaf_form_for_tree(tree_id, entry)))
	if form == "none":
		return
	var ts := clampf(tree_xf.basis.get_scale().x, 0.55, 1.8)
	var n := int(round(rng.randf_range(28.0, 42.0) * (0.80 + 0.22 * ts) * (0.46 if form == "fine" else 1.0)))
	var origin := tree_xf.origin
	var bounds := (catalog[tree_id]["_mesh"] as Mesh).get_aabb()
	var crown := minf(bounds.size.x, bounds.size.z) * 0.35 * ts
	for _i in n:
		var ang := rng.randf() * TAU
		# 树冠半径内均匀散布，少量飘到冠缘外（r 用 sqrt 保持面积均匀）。
		var r := sqrt(rng.randf()) * rng.randf_range(2.0, 5.3) * ts
		if _i % 4 == 0:
			r = minf(r, crown)
		var x := origin.x + cos(ang) * r
		var z := origin.z + sin(ang) * r
		var y := p_field.height_at(x, z) + 0.055 + rng.randf_range(0.0, 0.030)
		var yaw := rng.randf() * TAU
		var tilt := rng.randf_range(0.02, 0.20)
		var roll := rng.randf_range(-0.45, 0.45)
		var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -PI * 0.5 + tilt) * Basis(Vector3.UP, roll)
		var sc := rng.randf_range(0.78, 1.28) * (0.88 + 0.13 * ts)
		b = b.scaled(Vector3(sc, sc, sc))
		var shape_roll := rng.randf()
		var tile := 1
		match form:
			"lobed":
				tile = 0 if shape_roll < 0.25 else 4
			"fine":
				tile = 6
			"willow":
				tile = 2 if shape_roll < 0.72 else 7
			"broad", "acacia":
				tile = 1 if shape_roll < 0.48 else (5 if shape_roll < 0.84 else 7)
			_:
				tile = 1 if shape_roll < 0.45 else (5 if shape_roll < 0.73 else (6 if shape_roll < 0.9 else 7))
		var data := Color(rng.randf(), (float(tile) + rng.randf_range(0.04, 0.20)) / 8.0, rng.randf(), rng.randf())
		# 蓝通道：正值为离地出发高度，负值为静止的地面枯叶。
		data.b = maxf(0.5, origin.y + bounds.end.y * ts * lerpf(0.52, 0.88, data.b) - y) if _i % 4 == 0 else -1.0
		if not p_field.in_bounds(x,z,0.25) or not p_field.in_bounds(origin.x,origin.z): continue
		out_xf.append(Transform3D(b, Vector3(x, y, z)))
		out_custom.append(data)

func _leaf_form_for_tree(tree_id: String, entry: Dictionary) -> String:
	if bool(entry.get("builtin", false)) or String(entry.get("category", "")) != "tree":
		return "none"
	var sid := String(entry.get("species_id", tree_id))
	var name := String(entry.get("name_cn", ""))
	var archetype := String(entry.get("archetype", ""))
	if not bool(entry.get("deciduous", true)):
		return "none"
	if archetype == "conifer_deciduous" or sid == "xinganluoyesong":
		return "fine"
	if sid in ["fengxiang", "wutong", "fengxiangshu"] or name.contains("枫香") or name.contains("梧桐"):
		return "lobed"
	if archetype == "weeping" or sid in ["hanliu", "liu"]:
		return "willow"
	if archetype == "broad_airy":
		return "fine"
	if archetype in ["broad_fastigiate", "broad_pagoda", "broad_spreading", "broad_acacia"]:
		return "broad"
	return "oval"

func _build_litter_node(root: Node3D, xfs: Array, customs: Array) -> ShaderMaterial:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _ensure_litter_quad()
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		mm.set_instance_custom_data(i, customs[i])
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://src/weather/leaf_litter.gdshader")
	sm.render_priority = 0
	PropMeshFactory.register_season_material(sm)
	PropMeshFactory.register_wind_material(sm)
	var mmi := preload("res://src/weather/leaf_flight.gd").new()
	mmi.name = "LeafLitter"
	mmi.multimesh = mm
	mmi.material_override = sm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = _litter_end()
	mmi.visibility_range_end_margin = _lod_margin(36.0)
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	root.add_child(mmi)
	return sm

func _stream_line(ref_s: float) -> void:
	_last_stream_s = ref_s
	var wanted := track.live_blocks(ref_s)
	if chunks.size() == wanted.size()*5 and chunks.all(func(c): return wanted.has(c.block)):
		return
	var present := {}
	building_pads.clear()
	rain_eaves.clear()
	for c in chunks.duplicate():
		if wanted.has(c.block):
			present[c.block] = true
			continue
		var lm: ShaderMaterial = c.litter_mat
		if lm != null:
			PropMeshFactory.unregister_season_material(lm)
			PropMeshFactory.unregister_wind_material(lm)
		c.root.queue_free()
		chunks.erase(c)
	for block in wanted:
		if present.has(block): continue
		for j in 5:
			var ci: int = block*5+j
			var ml := manual_placements.filter(func(m): return floori(float(m.get("s",0))/chunk_len)==ci)
			var pad_start := building_pads.size()
			var eaves_start := rain_eaves.size()
			var c := _generate_chunk(ci,ml)
			c["pads"] = building_pads.slice(pad_start)
			c["eaves"] = rain_eaves.slice(eaves_start)
			c["block"] = block
			chunks.append(c)
	building_pads.clear()
	rain_eaves.clear()
	for c in chunks:
		building_pads.append_array(c.pads)
		rain_eaves.append_array(c.eaves)
	last_active_chunks = chunks.size()
	total_instances = 0
	for c in chunks: total_instances += int(c.count)
	last_active_instances = total_instances

func _ridge_grove(items: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5710
	for layer in 2:
		var pool := []
		for key in (["cosmo_spruce","cosmo_spruce_b","cosmo_ash"] if layer == 0 else ["cosmo_bush","cosmo_bush_b"]):
			if catalog.has(key) and catalog[key].has("_mesh"): pool.append(key)
		if pool.is_empty(): continue
		var step := 6 if layer == 0 else 4
		for x in range(-123,124,step):
			for z in range(10,214,step):
				var px := x + rng.randf_range(-0.42,0.42)*step
				var pz := z + rng.randf_range(-0.42,0.42)*step
				if rng.randf() > density*tree_density_scale*(0.78 if layer == 0 else 0.57): continue
				if rail_scatter:
					var dist := field.distance_to_track(px, pz)
					if dist < 12.5 or dist > 50.0 or rng.randf() > 1.0 - smoothstep(16.0, 50.0, dist):
						continue
				if field.natural_height_at(px,pz) < 1.2 or _in_keep_clear(px,pz): continue
				if absf(px)>69 and minf(absf(pz-120),absf(pz-102)) < 11: continue
				var h := field.mesh_height_at(px,pz)
				if h < 0.7 or (field.distance_to_track(px,pz)<8 and h<9): continue
				var size := rng.randf_range(0.83,1.38)
				var b := Basis(Vector3.UP, rng.randf()*TAU).scaled(Vector3.ONE*size)
				_add_item(items,pool[rng.randi()%pool.size()],Transform3D(b,Vector3(px,h-0.17,pz)),true)
static func landscape(gen,ci: int,items: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 721+ci
	var herbs: Array = gen.catalog.keys().filter(func(key): return gen.catalog[key].get("flora_form")=="grass")
	var bushes: Array = gen.catalog.keys().filter(func(key): return gen.catalog[key].get("flora_form")=="shrub" and not gen.catalog[key].get("brush_only",false))
	assert(herbs.size()==10 and bushes.size()==10)
	# Group neighbouring plants by species, varying the mix between chunks.
	for side in [-1,1]:
		for patch in 48:
			var shrub := patch%6==0
			var pool: Array = bushes if shrub else herbs
			var index := (ci*3+int(side)+int(patch/12)+10)%pool.size()
			var station: float = ci*gen.chunk_len+rng.randf_range(2.0,gen.chunk_len-2.0)
			var lateral := rng.randf_range(12,32) if shrub else rng.randf_range(7,19)
			for stem in (2 if shrub else 12):
				var u := station+rng.randf_range(-1.9,1.9)
				if u>=gen.track.length: continue
				var pos: Vector3 = gen.track.point_at(u,side*(lateral+rng.randf_range(-1.0,1.0)))
				if gen._in_keep_clear(pos.x,pos.z): continue
				pos.y = gen.field.mesh_height_at(pos.x,pos.z)-0.015
				var size := rng.randf_range(0.55,0.87) if shrub else rng.randf_range(0.68,1.08)
				var basis := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*size)
				gen._add_item(items,pool[index],Transform3D(basis,pos))
	# 里程起止、侧别、横距、株距、树种与保留率。交错留出瞭望空隙。
	var belts := [
		[10,910,-1,60,14,"ash",0.71],[490,1430,1,63,16,"ash",0.65],
		[1050,1720,-1,49,13,"ash",0.64],[1630,2790,-1,67,11,"spruce",0.83],
		[2100,2940,1,57,13,"spruce",0.75],
		[65,315,1,32,11,"ash",0.72],[840,1170,1,29,15,"ash",0.6],
		[1330,1680,-1,32,12,"ash",0.7],[1850,2680,-1,31,9,"spruce",0.8],
		[2700,2985,1,32,11,"spruce",0.65],
		[25,110,-1,15,9,"ash",0.95],[250,740,1,15,10,"ash",0.92],
		[410,830,-1,11,4,"bush",0.61],[775,1090,-1,15,7,"ash",0.74],
		[990,1420,1,12,4,"bush",0.72],[1280,1410,-1,15,12,"ash",0.89],
		[1580,1930,1,15,8,"ash",0.8],[1610,2130,-1,11,5,"bush",0.55],
		[1940,2640,-1,16,6,"spruce",0.90],[2110,2370,-1,11,6,"spruce",0.73],
		[2280,2700,1,14,5,"bush",0.64],[2900,2980,1,14,7,"spruce",0.86]]
	for band in belts:
		var pool := []
		for id in {"ash":["tg_golden_ash","tg_siberian_elm","tg_black_locust","tg_white_poplar","tg_ginkgo","tg_chinese_pistache","tg_japanese_zelkova","tg_white_willow"],"spruce":["tg_scots_pine","tg_dawn_redwood"],"bush":bushes}[band[5]]:
			if gen.catalog.has(id): pool.append(id)
		if pool.is_empty(): continue
		for u in range(band[0],band[1],band[4]):
			if floori(u/gen.chunk_len)!=ci: continue
			if rng.randf()>gen.tree_density_scale*gen.density*float(band[6]): continue
			var pos: Vector3 = gen.track.point_at(u+rng.randf_range(-1.5,1.5),band[2]*(band[3]+rng.randf_range(-0.8,0.8)))
			if gen._in_keep_clear(pos.x,pos.z): continue
			pos.y = gen.field.height_at(pos.x,pos.z)-0.09
			var basis := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*rng.randf_range(0.79,1.16))
			gen._add_item(items,pool[rng.randi()%pool.size()],Transform3D(basis,pos))


