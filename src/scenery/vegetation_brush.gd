class_name VegetationBrush
extends Node3D
## 绿植画刷：在主视角里直接对地表作画。
## 模式（doc.vegetation.tool.mode）：
##   tree_brush  —— 按所选树种或「组」（组内成员按丰度加权）在笔画范围内随机撒树/灌木；
##   tree_single —— 单击种下所选树种的单株；
##   grass_brush —— 按所选草种或「草组」画出草区（OpenGrass 按组生成独立草层）；
##   keep_clear  —— 清除植株并记录禁植区；
##   erase       —— 擦除手植树木与草，不限制补种。
## 落点用相机射线与地形高度场求交，不依赖物理碰撞体；右键作画，左键与滚轮保留驾驶视角操作。

signal changed(reason: String)
signal status(text: String)

const TREE_MAX_SLOPE := 0.62
const STAMP_MIN_STEP := 1.6     # 笔画采样最小步长（米）
const KEEP_CLEAR_MAX := 500
const GRASS_CLEAR_MAX := 800

var field: TerrainField
var track: TrackPath
var catalog: Dictionary = {}
var layer: VegetationLayer
var doc = null
var cam: Camera3D
## (x, z, clearance) -> bool；true 表示公路挡住，不种。
var road_block: Callable = Callable()
var building_pads: Callable = Callable()

var active := false
var hover_valid := false
var hover_pos := Vector3.ZERO
var stroke_active := false
var _last_screen := Vector2(-1.0, -1.0)
var _last_stamp_pos := Vector2.ZERO
var _rng := RandomNumberGenerator.new()
var ring: MeshInstance3D
var _ring_mat: StandardMaterial3D
var _fill: MeshInstance3D
var _fill_mat: StandardMaterial3D
var box_editor: JHRailRouteEditor
var box_active := false
var box_start := Vector2.ZERO
var box_end := Vector2.ZERO
var water_editor: JHRailRouteEditor
var water_path: Array = []
var _stamps := 0
var _cells := {}
var _path := {}
var _stroke_grass := ""
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _owner_doc
const HISTORY_LIMIT := 10

const EDIT_FIELDS := ["control_points","rail_datum","rail_heights","rail_nodes","rail_links","rail_paint","speed_limit_kmh","bed_style","sleeper_style","sleeper_spacing_m","mast_spacing_m","ground","scenery","grass_quality","vegetation","signal_layout","env","water","accessories","latitude","longitude","climate_region"]
var _baseline := {}
var restored_fields := []

func _snapshot() -> Dictionary:
	var state := {}
	for key in EDIT_FIELDS:
		var value = doc.get(key)
		state[key] = value.duplicate(true) if value is Array or value is Dictionary else value
	state.vegetation.erase("tool")
	return state

func watch_document(value: JHRailRouteDoc) -> void:
	doc = value
	if _owner_doc!=doc:
		_owner_doc = doc
		_undo.clear()
		_redo.clear()
		_baseline = _snapshot()

var restored_scenery := []

func _copy_value(v):
	return v.duplicate(true) if v is Array or v is Dictionary else v

# Keep only changed leaves and array runs. A missing key differs from a null value.
func _diff(old, now, path: Array, ops: Array) -> void:
	if old == now: return
	if old is Dictionary and now is Dictionary:
		for k in old:
			if not now.has(k):
				ops.append([path+[k],old[k],null,true,false])
			elif old[k] != now[k]:
				_diff(old[k],now[k],path+[k],ops)
		for k in now:
			if not old.has(k):
				ops.append([path+[k],null,_copy_value(now[k]),false,true])
	elif old is Array and now is Array:
		var first := 0
		var n := mini(old.size(),now.size())
		while first<n and old[first]==now[first]: first += 1
		var tail := 0
		while tail<n-first and old[old.size()-1-tail]==now[now.size()-1-tail]: tail += 1
		if old.size()==now.size():
			for i in range(first,n-tail):
				if old[i]!=now[i]: _diff(old[i],now[i],path+[i],ops)
		else:
			# An eraser stroke can remove separated runs. Keep surviving records in place.
			if old.size()>now.size():
				var runs := []
				var j := first
				var start := -1
				for i in range(first,old.size()-tail):
					if j<now.size()-tail and old[i]==now[j]:
						if start>=0: runs.append([path,old.slice(start,i),[],start])
						start = -1
						j += 1
					elif start<0:
						start = i
				if j==now.size()-tail:
					if start>=0: runs.append([path,old.slice(start,old.size()-tail),[],start])
					runs.reverse()
					ops.append_array(runs)
					return
			ops.append([path,old.slice(first,old.size()-tail),now.slice(first,now.size()-tail,1,true),first])
	else:
		ops.append([path,old,_copy_value(now),true,true])

func _apply_delta(state, ops: Array, forward: bool) -> void:
	for index in ops.size():
		var op: Array = ops[index if forward else ops.size()-1-index]
		var path: Array = op[0]
		var parent = state
		for i in range(path.size()-1): parent = parent[path[i]]
		var key = path.back()
		var value = op[2 if forward else 1]
		if op.size()==4:
			var items: Array = parent[key]
			var at: int = op[3]
			for i in op[1 if forward else 2].size(): items.remove_at(at)
			for i in value.size(): items.insert(at+i,_copy_value(value[i]))
		elif op[4 if forward else 3]:
			parent[key] = _copy_value(value)
		else:
			parent.erase(key)

func checkpoint() -> void:
	if doc==null or stroke_active: return
	watch_document(doc)
	var patch := {}
	for key in EDIT_FIELDS:
		var value = doc.get(key)
		if key=="vegetation":
			value = value.duplicate()
			value.erase("tool")
		var ops := []
		_diff(_baseline[key],value,[key],ops)
		if not ops.is_empty():
			patch[key] = ops
			_apply_delta(_baseline,ops,true)
	if not patch.is_empty():
		_undo.append(patch)
		if _undo.size()>HISTORY_LIMIT: _undo.pop_front()
		_redo.clear()

func _begin_stroke() -> void:
	_stroke_grass = ""
	checkpoint()
	_cells.clear()
	_path.clear()

func can_restore(redo: bool) -> bool:
	return not stroke_active and doc == _owner_doc and not (_redo if redo else _undo).is_empty()

func restore(redo: bool) -> bool:
	checkpoint()
	if not can_restore(redo): return false
	var source := _redo if redo else _undo
	var target := _undo if redo else _redo
	var saved: Dictionary = source.pop_back()
	restored_fields = saved.keys()
	restored_scenery.clear()
	for key in saved:
		for op in saved[key]:
			if key=="scenery": restored_scenery.append(op[0][1])
		_apply_delta(doc,saved[key],redo)
		_apply_delta(_baseline,saved[key],redo)
	target.append(saved)
	return true

func _include_disc(at: Vector3) -> void:
	var r := radius()
	var center := Vector2(at.x, at.z)
	for x in range(floori(at.x-r), ceili(at.x+r)):
		for z in range(floori(at.z-r), ceili(at.z+r)):
			var key := Vector2i(x,z)
			if not _cells.has(key) and center.distance_squared_to(Vector2(x+0.5,z+0.5)) <= r*r:
				_cells[key] = center


func setup(p_field: TerrainField, p_track: TrackPath, p_catalog: Dictionary, p_layer: VegetationLayer, p_doc) -> void:
	field = p_field
	track = p_track
	catalog = p_catalog
	layer = p_layer
	doc = p_doc
	_rng.seed = 20261219
	_build_ring()

func _build_ring() -> void:
	ring = MeshInstance3D.new()
	ring.name = "VegBrushRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.93
	torus.outer_radius = 1.0
	torus.rings = 48
	torus.ring_segments = 6
	ring.mesh = torus
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color = Color(0.60, 0.92, 0.55, 0.92)
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring.material_override = _ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	add_child(ring)
	_fill = MeshInstance3D.new()
	_fill.name = "VegBrushFill"
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.01
	disc.radial_segments = 40
	_fill.mesh = disc
	_fill_mat = StandardMaterial3D.new()
	_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fill_mat.albedo_color = Color(0.60, 0.92, 0.55, 0.10)
	_fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_fill.material_override = _fill_mat
	_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fill.visible = false
	add_child(_fill)

func set_active_on(on: bool) -> void:
	active = on
	if _zone_outline != null:
		_zone_outline.visible = on
	if not on:
		release()
		hover_valid = false
		stroke_active = false
		if ring != null:
			ring.visible = false
		if _fill != null:
			_fill.visible = false

func tool() -> Dictionary:
	if water_editor != null:
		if water_editor.drawing_ground(): return {"mode":"water","radius":water_editor.ground_radius}
		return {"mode":"water", "radius":1.5 if water_editor.active_tab=="water" and water_editor.water_tool=="select" else water_editor.water_radius}
	if doc == null:
		return {}
	return doc.vegetation_tool()

func radius() -> float:
	if water_editor != null and water_editor.drawing_ground(): return water_editor.ground_radius
	return clampf(float(tool().get("radius", 10.0)), 1.5, 40.0)

func _mode_color(mode: String) -> Color:
	if mode == "water":
		return Color(0.32,0.82,1.0,0.94)
	match mode:
		"tree_single":
			return Color(1.0, 0.82, 0.42, 0.95)
		"grass_brush":
			return Color(0.72, 0.92, 0.42, 0.95)
		"keep_clear":
			return ZONE_PINK
		"erase":
			return Color(1.0, 0.42, 0.38, 0.95)
		_:
			return Color(0.60, 0.92, 0.55, 0.95)

func _refresh_ring_color() -> void:
	var mode := String(tool().get("mode", "tree_brush"))
	var c := _mode_color(mode)
	if _ring_mat != null:
		_ring_mat.albedo_color = c
	if _fill_mat != null:
		_fill_mat.albedo_color = Color(c.r, c.g, c.b, 0.10)

## 鼠标位置 -> 地表交点；打不中（天空/地形外）返回 false。
func pick(screen_pos: Vector2) -> bool:
	_last_screen = screen_pos
	if cam == null or field == null:
		clear_hover()
		return false
	var origin := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	# Hit the surface before the submerged bed, including at shallow angles.
	if water_editor != null and water_editor.active_tab=="water" and water_editor.water_tool=="select" and dir.y < -0.0005:
		var nearest := INF
		for body in doc.water.get("strokes",[]):
			if body.kind not in ["lake","river"]:
				continue
			var travel := (float(body.level)-origin.y)/dir.y
			if travel < 0 or travel >= nearest:
				continue
			var surface := origin + dir*travel
			for point in JHRailRouteDoc.sample_path(body):
				if Vector2(surface.x-point[0],surface.z-point[1]).length() <= JHRailRouteDoc.water_radius_at(body,point):
					nearest = travel
					break
		if nearest < INF:
			hover_pos = origin + dir*nearest
			hover_valid = true
			_place_ring()
			return true
	if dir.y > -0.0005:
		clear_hover()
		return false
	var t := 1.0
	var prev_t := 0.0
	var hit := Vector3(NAN, NAN, NAN)
	var extend := water_editor != null and water_editor.drawing_ground()
	while t <= cam.far:
		var p := origin + dir * t
		if (extend or field.in_bounds(p.x,p.z)) and p.y <= field.height_at(p.x, p.z):
			var lo := prev_t
			var hi := t
			for _k in 18:
				var mid := (lo + hi) * 0.5
				var q := origin + dir * mid
				if (extend or field.in_bounds(q.x,q.z)) and q.y <= field.height_at(q.x, q.z):
					hi = mid
				else:
					lo = mid
			var g := origin + dir * hi
			hit = Vector3(g.x, field.height_at(g.x, g.z), g.z)
			break
		prev_t = t
		t += 1.5
	if is_nan(hit.x):
		clear_hover()
		return false
	if extend and not water_editor.uses_box():
		var center := TerrainField.Footprint.snap_center(Vector2(hit.x,hit.z),radius())
		hit = Vector3(center.x,field.height_at(center.x,center.y),center.y)
	hover_pos = hit
	hover_valid = true
	_place_ring()
	return true

func _place_ring() -> void:
	if ring == null:
		return
	_refresh_ring_color()
	var r := radius()
	var mode := String(tool().get("mode", "tree_brush"))
	if box_editor != null and box_editor.uses_box():
		ring.hide()
		_fill.hide()
		return
	var visual_r := r if mode != "tree_single" else 1.2
	ring.visible = active and hover_valid
	_fill.visible = active and hover_valid and mode != "tree_single"
	ring.position = hover_pos + Vector3(0.0, 0.10, 0.0)
	ring.scale = Vector3(visual_r, visual_r, visual_r)
	_fill.position = hover_pos + Vector3(0.0, 0.07, 0.0)
	_fill.scale = Vector3(visual_r, 1.0, visual_r)

func press(screen_pos: Vector2) -> bool:
	if not active:
		return false
	if not pick(screen_pos):
		return false
	_begin_stroke()
	stroke_active = true
	_last_stamp_pos = Vector2(hover_pos.x, hover_pos.z)
	_stamps = 0
	box_active = box_editor != null and box_editor.uses_box()
	if box_active:
		box_start = _last_stamp_pos
		box_end = box_start
		ring.hide()
		_fill.hide()
		return true
	_apply_at(hover_pos)
	return true

func drag(screen_pos: Vector2) -> bool:
	if not active:
		return false
	_last_screen = screen_pos
	pick(screen_pos)
	if not stroke_active or not hover_valid:
		return stroke_active
	var p2 := Vector2(hover_pos.x, hover_pos.z)
	if box_active:
		box_end = p2
		ring.hide()
		_fill.hide()
		return true
	var step := STAMP_MIN_STEP
	var mode := String(tool().get("mode", "tree_brush"))
	if mode == "tree_single":
		return true
	step = maxf(0.5, radius() * 0.35)
	var distance := p2.distance_to(_last_stamp_pos)
	while distance >= step:
		_last_stamp_pos = _last_stamp_pos.move_toward(p2, step)
		_apply_at(Vector3(_last_stamp_pos.x, hover_pos.y, _last_stamp_pos.y))
		distance = p2.distance_to(_last_stamp_pos)
	return true

func release() -> void:
	if not stroke_active:
		return
	if box_active:
		box_active = false
		var rect := Rect2(box_start,box_end-box_start).abs()
		if rect.has_area():
			if water_editor!=null:
				water_editor.finish_water_path([[box_start.x,box_start.y,0.0],[box_end.x,box_end.y,0.0]],true)
			else:
				_mark_box(rect)
	if not water_path.is_empty():
		if water_editor != null:
			water_editor.finish_water_path(water_path)
		water_path.clear()
	if not _cells.is_empty():
		_paint_trees(Vector3.ZERO, false)
	for at in _path.values():
		_paint_grass(at)
	_cells.clear()
	_path.clear()
	stroke_active = false
	checkpoint()

func clear_hover() -> void:
	hover_valid = false
	if ring != null:
		ring.visible = false
	if _fill != null:
		_fill.visible = false

func _apply_at(at: Vector3) -> void:
	if water_editor != null:
		water_path.append([at.x,at.z,field.height_at(at.x,at.z)])
		return
	var mode := String(tool().get("mode", "tree_brush"))
	_stamps += 1
	match mode:
		"tree_brush":
			_include_disc(at)
		"tree_single":
			_plant_single(at)
		"grass_brush":
			_path[Vector2i((Vector2(at.x, at.z) / (radius() * 0.2)).round())] = at
		"keep_clear":
			_paint_keep_clear(at)
		"erase":
			_erase(at)

func _mark_box(rect: Rect2) -> void:
	doc.vegetation.keep_clear.append({"rect":[rect.position.x,rect.position.y,rect.size.x,rect.size.y]})
	doc.vegetation["grass_clear"].append({"rect":[rect.position.x,rect.position.y,rect.size.x,rect.size.y]})
	doc.vegetation.trees = doc.painted_trees().filter(func(tree): return not rect.grow(0.0001).has_point(Vector2(tree.x,tree.z)))
	doc.vegetation.grass = doc.grass_zones().filter(func(zone):
		return not rect.encloses(Rect2(Vector2(zone.x,zone.z)-Vector2.ONE*zone.r,Vector2.ONE*zone.r*2))
	)
	if layer != null: layer.apply(doc.painted_trees())
	changed.emit("erase")

func _within_keep_clear(x: float, z: float, extra: float = 0.0) -> bool:
	for c in doc.keep_clear_areas():
		if c.has("rect"):
			var box := JHRailRouteDoc.clear_rect(c).grow(extra+0.0001)
			if box.has_area() and box.has_point(Vector2(x,z)): return true
			continue
		if not (c is Dictionary):
			continue
		var r := float(c.get("r", 6.0)) + extra
		if Vector2(x - float(c.get("x", 0.0)), z - float(c.get("z", 0.0))).length() <= r:
			return true
	return false

func _valid_tree_spot(x: float, z: float) -> bool:
	if field == null:
		return false
	if not field.in_bounds(x,z,4.0):
		return false
	if field.slope_at(x, z) > TREE_MAX_SLOPE or field.is_cut_face(x, z):
		return false
	if field.is_in_tunnel_sector(x, z, 12.0, 58.0):
		return false
	if road_block.is_valid() and bool(road_block.call(x, z, 7.5)):
		return false
	if _within_keep_clear(x, z, 0.0):
		return false
	return true

func _pick_species(group_kind: String, group_id: String, species_id: String) -> Dictionary:
	if group_id != "" and doc != null:
		var g: Dictionary = doc.vegetation_group(group_id)
		if not g.is_empty():
			var members: Array = g.get("members", [])
			var total := 0.0
			for m in members:
				if m is Dictionary:
					total += maxf(float(m.get("abundance", 1.0)), 0.0)
			if total > 0.0:
				var r := _rng.randf() * total
				for m in members:
					if not (m is Dictionary):
						continue
					var w := maxf(float(m.get("abundance", 1.0)), 0.0)
					r -= w
					if r <= 0.0:
						return {"id": String(m.get("id", "")), "abundance": w}
				var last: Dictionary = members[members.size() - 1]
				return {"id": String(last.get("id", "")), "abundance": maxf(float(last.get("abundance", 1.0)), 0.0)}
	if species_id != "":
		return {"id": species_id, "abundance": 1.0}
	return {"id": "", "abundance": 0.0}

func _rand_scale() -> float:
	var t := tool()
	var size := clampf(float(t.get("scale",1.0)),0.3,3.0)
	var spread := clampf(float(t.get("size_jitter",0.2)),0.0,0.8)
	return _rng.randf_range(maxf(0.3,size*(1.0-spread)),minf(3.0,size*(1.0+spread)))

func _paint_trees(at: Vector3, single: bool) -> void:
	var t := tool()
	var gid := String(t.get("tree_group", ""))
	var sid := String(t.get("tree_species", ""))
	var dens := clampf(float(t.get("density", 0.3)), 0.0, 1.0)
	var count := maxi(1, roundi(_cells.size() * (0.0035 + 0.055 * dens)))
	var candidates := _cells.keys()
	if gid == "" and (sid == "" or not catalog.has(sid) or catalog[sid].get("_mesh") == null):
		status.emit("树刷：请选择可用树种或树组")
		return
	var batch: Array[Dictionary] = []
	while batch.size() < count and not candidates.is_empty():
		var idx := _rng.randi_range(0, candidates.size()-1)
		var cell: Vector2i = candidates[idx]
		candidates[idx] = candidates.back()
		candidates.pop_back()
		var x := cell.x + _rng.randf()
		var z := cell.y + _rng.randf()
		var center: Vector2 = _cells[cell]
		if center.distance_squared_to(Vector2(x,z)) > radius()*radius():
			continue
		if not _valid_tree_spot(x, z):
			continue
		var pick := _pick_species("tree", gid, sid)
		var id := String(pick.get("id", ""))
		if id == "" or not catalog.has(id) or catalog[id].get("_mesh", null) == null:
			continue
		var rec := {"species": id, "x": x, "z": z, "scale": _rand_scale(), "rot": _rng.randf() * TAU}
		doc.add_painted_tree(rec)
		batch.append(rec)
	var placed := batch.size()
	if placed > 0:
		if layer != null:
			layer.add_trees(batch)
		status.emit("树刷：%s 撒下 %d 株（组/种 %s）" % ["单株" if single else "笔画", placed, gid if gid != "" else sid])
		changed.emit("trees")

func _plant_single(at: Vector3) -> void:
	var t := tool()
	var sid := String(t.get("tree_species", ""))
	if sid == "":
		var g := String(t.get("tree_group", ""))
		if g != "":
			sid = String(_pick_species("tree", g, "").get("id", ""))
	if sid == "":
		status.emit("单株种植：还没有选择树种")
		return
	var x := at.x
	var z := at.z
	if not _valid_tree_spot(x, z):
		status.emit("单株种植：这里不长树（边界/坡面/隧道/禁植区/公路）")
		return
	var sc := _rand_scale()
	var rec := {"species": sid, "x": x, "z": z, "scale": sc, "rot": _rng.randf() * TAU}
	doc.add_painted_tree(rec)
	if layer != null:
		layer.add_tree(rec)
	status.emit("单株种植：%s @ (%.0f, %.0f)" % [sid, x, z])
	changed.emit("trees")

func _paint_grass(at: Vector3) -> void:
	if _within_keep_clear(at.x, at.z, -radius()):
		return
	var t := tool()
	var gid := String(t.get("grass_group", ""))
	if gid.is_empty():
		# 一次拖动包含多个采样点，只在第一个可种植点抽取草种。
		if _stroke_grass.is_empty():
			var keys := OpenGrassPresets.GRASSES.keys()
			var pick := String(keys[_rng.randi_range(0, keys.size() - 1)])
			_stroke_grass = "grass_single_" + pick
			if doc.vegetation_group(_stroke_grass).is_empty():
				doc.upsert_vegetation_group({"id": _stroke_grass, "name": "单种草：" + pick,
					"kind": "grass", "members": [{"id": pick, "abundance": 1.0}]})
		gid = _stroke_grass
	var r := radius()
	var dens := clampf(float(t.get("density", 0.3)), 0.02, 1.0)
	var zones: Array = doc.vegetation["grass"]
	zones.append({"group": gid, "x": at.x, "z": at.z, "r": r, "density": dens})
	if zones.size() > 900:
		zones.remove_at(0)
	status.emit("草刷：%s 草区 @ (%.0f, %.0f) r=%.1f m" % [gid, at.x, at.z, r])
	changed.emit("grass")

func _paint_keep_clear(at: Vector3) -> void:
	_erase(at, true)

func _erase(at: Vector3, marking := false) -> void:
	var r := radius()
	if layer != null:
		layer.remove_in_disc(at.x, at.z, r)
	var trees: Array = doc.vegetation["trees"]
	var kept: Array = []
	for rec in trees:
		if not (rec is Dictionary):
			continue
		var d: Dictionary = rec
		if Vector2(float(d.get("x", 0.0)) - at.x, float(d.get("z", 0.0)) - at.z).length() <= r:
			continue
		kept.append(d)
	doc.vegetation["trees"] = kept
	var zones: Array = doc.vegetation["grass"]
	var zkept: Array = []
	for zone in zones:
		if not (zone is Dictionary):
			continue
		var zd: Dictionary = zone
		var distance := Vector2(float(zd.x)-at.x, float(zd.z)-at.z).length()
		var zr := float(zd.r)
		if distance + zr <= r:
			continue
		# Cuts belong to this old grass patch only, never to a future stroke.
		if not marking and distance < zr + r:
			if not zd.has("cuts"):
				zd["cuts"] = []
			zd.cuts.append({"x":at.x, "z":at.z, "r":r})
		zkept.append(zd)
	doc.vegetation["grass"] = zkept
	if marking and not _within_keep_clear(at.x, at.z, -r):
		var clear: Array = doc.vegetation["keep_clear"]
		clear.append({"x":at.x, "z":at.z, "r":r})
		if clear.size() > KEEP_CLEAR_MAX:
			clear.remove_at(0)
	if not marking:
		# 橡皮也要压住自动散草：用户擦过的地方以后不再自己长草（只压草，不封树种）。
		var erased: Array = doc.vegetation["grass_clear"]
		erased.append({"x":at.x, "z":at.z, "r":r})
		if erased.size() > GRASS_CLEAR_MAX:
			erased.remove_at(0)
	status.emit(("禁植：" if marking else "橡皮：") + "清除手植树木 %d 株 · 半径 %.1f 米" % [trees.size()-kept.size(), r])
	changed.emit("erase")

func stats() -> Dictionary:
	if doc == null:
		return {}
	return {
		"trees": doc.painted_trees().size(),
		"grass": doc.grass_zones().size(),
		"keep_clear": doc.keep_clear_areas().size(),
		"mode": String(tool().get("mode", "tree_brush")),
	}

const ZONE_PINK := Color(1.0, 0.35, 0.65, 0.68)
var _zone_outline: MeshInstance3D
var _zone_tint: MeshInstance3D
var _zone_hash := -1
var _zone_field: TerrainField

func _process(_delta: float) -> void:
	if not active or field == null or doc == null:
		return
	var areas: Array = doc.keep_clear_areas() if water_editor == null else []
	if box_active:
		var r := Rect2(box_start,box_end-box_start).abs()
		areas = areas.duplicate()
		areas.append({"rect":[r.position.x,r.position.y,r.size.x,r.size.y]})
	var signature := hash(areas)
	if signature == _zone_hash and field == _zone_field:
		return
	_zone_hash = signature
	_zone_field = field
	if _zone_outline == null:
		_zone_outline = MeshInstance3D.new()
		_zone_outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.albedo_color = ZONE_PINK
		_zone_outline.material_override = mat
		add_child(_zone_outline)
		_zone_tint = MeshInstance3D.new()
		_zone_tint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tint := mat.duplicate() as StandardMaterial3D
		tint.albedo_color = Color(1.0, 0.35, 0.65, 0.15)
		_zone_tint.material_override = tint
		_zone_outline.add_child(_zone_tint)
	var discs: Array[Vector3] = []
	var boxes: Array[Rect2] = []
	for area in areas:
		if area.has("rect"):
			boxes.append(JHRailRouteDoc.clear_rect(area))
			continue
		if area is Dictionary and float(area.get("r", 0)) > 0:
			discs.append(Vector3(area.x, area.z, area.r))
	var vertices := PackedVector3Array()
	for i in discs.size():
		_zone_arcs(discs, i, vertices)
	for rect in boxes:
		var corners := [rect.position,Vector2(rect.end.x,rect.position.y),rect.end,Vector2(rect.position.x,rect.end.y)]
		for i in 4:
			var a: Vector2 = corners[i]
			var b: Vector2 = corners[(i+1)%4]
			var offset := (b-a).normalized().orthogonal()*0.09
			var steps := maxi(1,ceili(a.distance_to(b)))
			for j in steps:
				var l := a.lerp(b,float(j)/steps)
				var h := a.lerp(b,float(j+1)/steps)
				for pt in [l-offset,l+offset,h-offset,h-offset,l+offset,h+offset]:
					vertices.append(Vector3(pt.x,field.height_at(pt.x,pt.y)+0.12,pt.y))
	_zone_tint.mesh = _zone_fill_mesh(discs,boxes)
	_zone_outline.mesh = null
	if not vertices.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		var outline := ArrayMesh.new()
		outline.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_zone_outline.mesh = outline

# Subtract covered angular intervals before tessellating the exposed arcs.
func _zone_arcs(discs: Array[Vector3], i: int, vertices: PackedVector3Array) -> void:
	var disc := discs[i]
	var center := Vector2(disc.x, disc.y)
	var r := disc.z
	var covered: Array[Vector2] = []
	for j in discs.size():
		if i == j:
			continue
		var other := discs[j]
		var offset := Vector2(other.x, other.y) - center
		var d := offset.length()
		if d == 0 and other.z == r and j > i:
			continue
		if d + r <= other.z:
			return
		if d >= r + other.z or d + other.z <= r:
			continue
		var half_angle := acos(clampf((d*d + r*r - other.z*other.z) / (2.0*d*r), -1.0, 1.0))
		var start := fposmod(offset.angle() - half_angle, TAU)
		var stop := start + 2.0 * half_angle
		covered.append(Vector2(start, stop))
		if stop > TAU:
			covered.append(Vector2(0, stop - TAU))
	covered.sort()
	var cursor := 0.0
	covered.append(Vector2(TAU, TAU))
	for interval in covered:
		if interval.x > cursor:
			_zone_strip(center, r, cursor, interval.x, vertices)
		cursor = maxf(cursor, interval.y)

func _zone_strip(center: Vector2, r: float, a: float, b: float, vertices: PackedVector3Array) -> void:
	var steps := maxi(1, ceili((b-a) * maxf(12.0, r / 0.75)))
	var width := clampf(r * 0.012, 0.065, 0.18)
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	for k in range(steps + 1):
		var dir := Vector2.from_angle(lerpf(a, b, float(k) / steps))
		var l := center + dir * (r - width)
		var h := center + dir * (r + width)
		var left := Vector3(l.x, field.height_at(l.x, l.y) + 0.12, l.y)
		var right := Vector3(h.x, field.height_at(h.x, h.y) + 0.12, h.y)
		if k > 0:
			vertices.append_array(PackedVector3Array([prev_l, prev_r, left, left, prev_r, right]))
		prev_l = left
		prev_r = right

# Merge horizontal spans before drawing so overlapping stamps never darken.
func _zone_fill_mesh(discs: Array[Vector3],boxes: Array[Rect2]) -> ArrayMesh:
	var rows := {}
	const STEP := 0.5
	for rect in boxes:
		for k in range(floori(rect.position.y/STEP),ceili(rect.end.y/STEP)):
			rows.get_or_add(k,[]).append(Vector2(rect.position.x,rect.end.x))
	for disc in discs:
		for k in range(floori((disc.y-disc.z)/STEP), ceili((disc.y+disc.z)/STEP)):
			var dz := (k+0.5)*STEP-disc.y
			if absf(dz) >= disc.z:
				continue
			var dx := sqrt(disc.z*disc.z-dz*dz)
			if not rows.has(k):
				rows[k] = []
			rows[k].append(Vector2(disc.x-dx,disc.x+dx))
	var points := PackedVector3Array()
	for k in rows:
		var spans: Array = rows[k]
		spans.sort()
		var span: Vector2 = spans[0]
		for i in range(1, spans.size()+1):
			if i < spans.size() and spans[i].x <= span.y:
				span.y = maxf(span.y, spans[i].y)
				continue
			var z := float(k)*STEP
			var x := span.x
			var a := Vector3(x, field.height_at(x,z)+0.09,z)
			var b := Vector3(x, field.height_at(x,z+STEP)+0.09,z+STEP)
			while x < span.y:
				x = minf(x+1.0,span.y)
				var c := Vector3(x,field.height_at(x,z)+0.09,z)
				var d := Vector3(x,field.height_at(x,z+STEP)+0.09,z+STEP)
				points.append_array(PackedVector3Array([a,b,c,c,b,d]))
				a = c
				b = d
			if i < spans.size():
				span = spans[i]
	if points.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result
