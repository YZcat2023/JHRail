class_name JHRailRouteDoc
extends RefCounted
## 线路编辑文档：线路元数据、可编辑控制点、地表、景物/绿植、信号、环境基线与水系数据。
## 不包含任何随机种子/骰子，也不包含车辆；线路编辑只维护静态世界本身。

const SAVE_DIR := "user://editor/routes"
# 删除线路时先把存档移到回收目录，误删还能从文件系统找回。
const TRASH_DIR := "user://editor/routes_trash"
# 线路缩略图与存档分开存：一个线路一张 PNG，随存档一起删除。
const THUMB_DIR := "user://editor/routes/thumbs"
const THUMB_MAX := Vector2i(640, 360)
const ACCENTS := [
	{"id": "vermilion", "name": "朱砂", "color": Color(0.88, 0.34, 0.24), "hint": "老胡桃木 · 灰钢 · 黄铜刻度"},
	{"id": "gold", "name": "鎏金", "color": Color(0.86, 0.68, 0.34), "hint": "暖金刻度 · 深胡桃木 · 哑光钢"},
	{"id": "jade", "name": "青玉", "color": Color(0.34, 0.72, 0.62), "hint": "青玉色点缀 · 冷银拉丝钢"},
]
const WEATHER_OPTIONS := [
	{"id": 0, "name": "晴"}, {"id": 1, "name": "多云"}, {"id": 2, "name": "阴"}, {"id": 3, "name": "雨"},
	{"id": 4, "name": "雷雨"}, {"id": 5, "name": "雷暴"}, {"id": 6, "name": "雪"}, {"id": 7, "name": "雾"},
]
const Calendar := preload("res://src/weather/route_calendar.gd")
const SEASON_NAMES := ["春", "夏", "秋", "冬"]
const GRASS_QUALITY_NAMES := {"off": "关闭", "low": "低", "medium": "中", "high": "高", "ultra": "极致"}
const GROUND_TYPE_IDS := ["meadow", "saline", "alpine", "bare", "wetland", "desert", "tundra", "snowfield"]
const ACCESSORY_SPECS := [
	{"id": "catenary", "name": "接触网", "hint": "沿轨道布置支柱、腕臂与接触悬挂导线；排除区间不立支柱、不架导线。"},
	{"id": "fence", "name": "围栏", "hint": "沿轨道两侧连续布置路侧围栏；排除区间整段留空。"},
]

var storage_id := ""
var route_id := "custom_route"
var climate_region := Calendar.BASE
# 空值表示未填，不能用 0 代替：赤道和本初子午线均有效。
var latitude: Variant = null
var longitude: Variant = null
var code := "JH-2000"
var name := "空白线路"
var tagline := "新世纪的第一班电力客车"
var year := "2000.12"
var accent := "vermilion"
var control_points: Array[Vector2] = []
# Extra points use negative IDs (-2, -3, ...); -1 is no selection.
var rail_datum: Variant = null
var rail_heights := {}

func rail_height(id: int) -> float:
	if id>=0: return TrackPath.BASE_Y
	return float(rail_heights.get(str(id),TrackPath.BASE_Y if rail_datum==null else rail_datum))

func begin_grade(source: int,field: TerrainField) -> void:
	if rail_datum!=null: return
	var pos := rail_pos(source)
	rail_datum = TrackPath.BASE_Y if source>=0 or field==null else snappedf(field.ungraded_height(pos.x,pos.y)-TrackBuilder.CORRIDOR_Y,0.01)

var rail_nodes := {}
var rail_links: Array = []

func rail_pos(id: int) -> Vector2:
	return control_points[id] if id>=0 else rail_nodes[id]

func rail_ids() -> Array:
	var ids := [] if route_id=="blank" else range(control_points.size())
	ids.append_array(rail_nodes.keys())
	return ids

func rail_neighbors(id: int) -> Array:
	var out := []
	if id>=0:
		var n := control_points.size()
		if id>0 or not JHCatalog.is_open_line(route_id): out.append(posmod(id-1,n))
		if id<n-1 or not JHCatalog.is_open_line(route_id): out.append((id+1)%n)
	for link in rail_links:
		if link[0]==id: out.append(link[1])
		if link[1]==id: out.append(link[0])
	return out

func add_rail_node(pos: Vector2, source: int = -1) -> int:
	var id := -2
	while rail_nodes.has(id):
		id -= 1
	rail_nodes[id] = pos
	if source != -1:
		rail_links.append([source,id])
	return id

func detach_rail_node(id: int) -> void:
	for i in range(rail_links.size()-1,-1,-1):
		var link: Array = rail_links[i]
		if link.has(id):
			rail_links.remove_at(i)
		elif id>=0:
			for j in 2:
				if link[j]>id: link[j] -= 1
	rail_nodes.erase(id)
	rail_heights.erase(str(id))

var rail_paint := {}
var speed_limit_kmh := 90.0
var bed_style := "standard"
var sleeper_style := "concrete"
var sleeper_spacing_m := 0.6
var mast_spacing_m := 45.0
const Footprint = preload("res://src/core/ground_footprint.gd")
var ground := {"coverage":Footprint.starter(), "surface_type": "meadow", "relief_strength": 1.0, "relief_scale": 1.0, "leveling_width": 22.0, "tunnel_trigger_m": 7.5}
var scenery := {"density": 1.0, "tree_density": 1.0, "near_density": 1.0, "house_density": 1.0, "weights": {}, "manual": []}
var grass_quality := "medium"
## 绿植手工编辑：用户自建树种/草种「组」（组内成员各带丰度）、手植树木实例、
## 手绘草区、禁植刷绘制的禁植区，以及画刷的当前状态。全部随线路文档保存。
var vegetation := {
	"groups": [],
	"trees": [],
	"grass": [],
	"keep_clear": [],
	"grass_clear": [],
	"tool": {},
}
const VEG_TOOL_MODES := ["tree_brush", "tree_single", "grass_brush", "auto_scatter", "keep_clear", "erase"]
const VEG_DEFAULT_TOOL := {
	"mode": "tree_brush", "tree_species": "", "tree_group": "", "grass_group": "",
	"radius": 10.0, "density": 0.30, "scale": 1.0, "size_jitter": 0.2,
}
var signal_layout := {"block_count": 6, "offset_ratio": 0.35}
var env := {"time_hours": 6.5, "month": 1, "season": 3, "temp_c": -3.0, "weather": 0, "snow_cm": 8.0, "wind_pct": 20.0, "time_flow_x": 1.0}
var water := {"bodies": [], "dig": [], "version": 0}
## 随机城市区域：用户在平面图上划定的矩形；每个区域带一个随机变体号（variant），只在框内生成。
var city := {"areas": [], "version": 0}
## 线路附属品：整段应用 + 按控制点圈出的排除区间（[start_idx, end_idx]，沿递增索引方向）。
var accessories := {
	"catenary": {"enabled": true, "exclusions": []},
	"fence": {"enabled": false, "exclusions": [], "style": 0},
}

static func accessory_name(id: String) -> String:
	for spec in ACCESSORY_SPECS:
		if String(spec["id"]) == id:
			return String(spec["name"])
	return id

func _accessory_state(id: String) -> Dictionary:
	if not accessories.has(id) or not (accessories[id] is Dictionary):
		accessories[id] = {"enabled": id == "catenary", "exclusions": []}
	var st: Dictionary = accessories[id]
	if not (st.get("exclusions", []) is Array):
		st["exclusions"] = []
	return st

func accessory_enabled(id: String) -> bool:
	return bool(_accessory_state(id).get("enabled", false))

func set_accessory_enabled(id: String, enabled: bool) -> void:
	_accessory_state(id)["enabled"] = enabled

func accessory_exclusions(id: String) -> Array:
	var raw = _accessory_state(id)["exclusions"]
	return raw if raw is Array else []

func add_accessory_exclusion(id: String, a: int, b: int) -> bool:
	var n := control_points.size()
	if n < 3:
		return false
	var ia := posmod(a, n)
	var ib := posmod(b, n)
	if ia == ib:
		return false
	var exs := accessory_exclusions(id)
	for pair in exs:
		if pair is Array and int(pair[0]) == ia and int(pair[1]) == ib:
			return false
	exs.append([ia, ib])
	return true

func remove_accessory_exclusion(id: String, idx: int) -> bool:
	var exs := accessory_exclusions(id)
	if idx < 0 or idx >= exs.size():
		return false
	exs.remove_at(idx)
	return true

func _shift_accessory_exclusions_for_insert(insert_at: int) -> void:
	for spec in ACCESSORY_SPECS:
		var exs := accessory_exclusions(String(spec["id"]))
		for k in exs.size():
			var pair = exs[k]
			if not (pair is Array) or (pair as Array).size() < 2:
				continue
			var a := int(pair[0])
			var b := int(pair[1])
			if a >= insert_at:
				a += 1
			if b >= insert_at:
				b += 1
			exs[k] = [a, b]

func _drop_accessory_exclusions_at(removed_idx: int) -> void:
	for spec in ACCESSORY_SPECS:
		var exs := accessory_exclusions(String(spec["id"]))
		var kept: Array = []
		for pair in exs:
			if not (pair is Array) or (pair as Array).size() < 2:
				continue
			var a := int(pair[0])
			var b := int(pair[1])
			if a == removed_idx or b == removed_idx:
				continue
			if a > removed_idx:
				a -= 1
			if b > removed_idx:
				b -= 1
			kept.append([a, b])
		exs.clear()
		exs.append_array(kept)

## 返回该附属品当前允许铺设的弧长区段 [Vector2(start_s, end_s)]。
## 关闭或整环被排除时返回 []；区段 end 允许超过 track.length 一次以跨环缝。
func accessory_allowed_spans(track: TrackPath, id: String) -> Array:
	var base := _automatic_spans(track,id)
	if track==null or not rail_paint.has(id): return base
	var intervals := []
	var holes := []
	for span in base:
		intervals.append(Vector2(span.x,minf(span.y,track.length)))
		if span.y>track.length: intervals.append(Vector2(0,span.y-track.length))
	for row in rail_paint[id]:
		if row[0]>=track.length: continue
		var interval := Vector2(row[0],minf(row[1],track.length))
		if row[2]>0: intervals.append(interval)
		else: holes.append(interval)
	intervals.sort()
	var union := []
	for iv in intervals:
		if union.is_empty() or union.back().y < iv.x:
			union.append(iv)
		else:
			union[-1] = Vector2(union.back().x,maxf(union.back().y,iv.y))
	return TrackBuilder._subtract_spans(union,holes,track.length)

func _automatic_spans(track: TrackPath, id: String) -> Array:
	if not accessory_enabled(id):
		return []
	if track == null or track.length <= 0.0:
		return []
	var length := track.length
	var n := control_points.size()
	var cs := track.control_point_offsets()
	if n < 3 or cs.size() != n:
		return [Vector2(0.0, length)]
	var intervals: Array = []
	for pair in accessory_exclusions(id):
		if not (pair is Array) or (pair as Array).size() < 2:
			continue
		var a := int(pair[0])
		var b := int(pair[1])
		if a < 0 or b < 0 or a >= n or b >= n or a == b:
			continue
		var sa := cs[a]
		var sb := cs[b]
		if absf(sb - sa) <= 0.05:
			continue
		if sb > sa:
			intervals.append(Vector2(sa, sb))
		else:
			intervals.append(Vector2(sa, length))
			intervals.append(Vector2(0.0, sb))
	if intervals.is_empty():
		return [Vector2(0.0, length)]
	intervals.sort_custom(func(x: Vector2, y: Vector2) -> bool: return x.x < y.x)
	var merged: Array = []
	for raw in intervals:
		var iv: Vector2 = raw
		if iv.y - iv.x <= 0.05:
			continue
		if merged.is_empty():
			merged.append(iv)
			continue
		var last: Vector2 = merged[merged.size() - 1]
		if iv.x > last.y + 0.05:
			merged.append(iv)
		else:
			last.y = maxf(last.y, iv.y)
			merged[merged.size() - 1] = last
	if merged.is_empty():
		return [Vector2(0.0, length)]
	var spans: Array = []
	var m := merged.size()
	var first: Vector2 = merged[0]
	for k in m:
		var cur: Vector2 = merged[k]
		var next_start := 0.0
		if k == m - 1:
			next_start = first.x + length
		else:
			var nxt: Vector2 = merged[k + 1]
			next_start = nxt.x
		if next_start - cur.y > 0.5:
			spans.append(Vector2(cur.y, next_start))
	if spans.size() == 1:
		var only: Vector2 = spans[0]
		if only.x <= 0.5 and only.y >= length - 0.5:
			return [Vector2(0.0, length)]
	return spans

static func normalize_accent(id: String) -> String:
	var raw := id.strip_edges().to_lower()
	if raw == "vermillion" or raw == "dim_placeholder" or raw == "":
		return "vermilion"
	for a in ACCENTS:
		if String(a["id"]) == raw:
			return raw
	return "vermilion"

static func accent_spec(id: String) -> Dictionary:
	var nid := normalize_accent(id)
	for a in ACCENTS:
		if String(a["id"]) == nid:
			return a
	return ACCENTS[0]

func reset_default_loop(radius: float = 230.0, n_points: int = 32) -> void:
	control_points.clear()
	for i in n_points:
		var th := TAU * float(i) / float(n_points)
		var r := radius * (1.0 + 0.07 * sin(3.0 * th + 0.4) + 0.035 * cos(5.0 * th))
		control_points.append(Vector2(cos(th) * r, sin(th) * r))

static func from_catalog(route: Dictionary, track: TrackPath) -> JHRailRouteDoc:
	var doc := JHRailRouteDoc.new()
	doc.route_id = String(route.get("id", "custom_route"))
	doc.climate_region = Calendar.region_id(String(route.get("climate_region", Calendar.BASE)))
	doc.read_coordinates(route)
	doc.code = String(route.get("code", "JH-2000")).to_upper()
	doc.name = String(route.get("name", "自定义环线"))
	doc.tagline = String(route.get("tagline", ""))
	doc.year = String(route.get("year", "2000.12"))
	doc.accent = normalize_accent(String(route.get("accent", "dim_placeholder")))
	if track != null:
		doc.control_points = track.control_points_xz()
	if doc.control_points.size() < 6:
		doc.reset_default_loop()
	# 给三条内置线路不同的初始地表类型，便于一打开就能看到具体类型的效果
	if track != null: doc.ground.coverage = Footprint.for_track(track)
	match doc.route_id:
		"default":
			doc.set_accessory_enabled("catenary",true)
			doc.signal_layout = {"block_count":8,"offset_ratio":0.36}
		"blank":
			doc.ground.relief_strength = 0.0
			# 自建线路不写目录里的占位代号（"EDIT" 之类），代号留空，由用户在首页「信息」里自己填。
			doc.code = ""
		"qingling":
			doc.set_accessory_enabled("catenary", true)
			doc.set_accessory_enabled("fence", true)
			doc.signal_layout = {"block_count":8, "offset_ratio":0.36}
		"chengyu_1999":
			doc.ground["surface_type"] = "alpine"
			doc.ground["relief_strength"] = 1.35
		"guangnan_2001":
			doc.ground["surface_type"] = "wetland"
			doc.env["weather"] = 1
			doc.env["temp_c"] = 18.0
			doc.env["snow_cm"] = 5.0
		_:
			doc.ground["surface_type"] = "meadow"
	return doc

static func default_catalog_route() -> Dictionary:
	return JHCatalog.route_by_id(JHCatalog.DEFAULT_ROUTE)

func build_track(p_track: TrackPath) -> void:
	if control_points.size() < 3:
		reset_default_loop()
	p_track.from_control_points(control_points, TrackPath.BASE_Y, JHCatalog.is_open_line(route_id),int(JHCatalog.route_by_id(route_id).get("seed",0)))

func point_count() -> int:
	return control_points.size()

func move_point(idx: int, x: float, z: float) -> void:
	if idx < 0 or idx >= control_points.size():
		return
	control_points[idx] = Vector2(x,z)

func add_point_after(idx: int) -> int:
	if control_points.size() == 0:
		reset_default_loop()
		return control_points.size() - 1
	if control_points.size() >= 72:
		return clampi(idx, 0, control_points.size() - 1)
	var i := posmod(idx, control_points.size())
	var a := control_points[i]
	var b := control_points[(i + 1) % control_points.size()]
	var np := (a + b) * 0.5
	for link in rail_links:
		for j in 2:
			if link[j]>i: link[j]+=1
	control_points.insert(i + 1, np)
	_shift_accessory_exclusions_for_insert(i + 1)
	return i + 1

func remove_point(idx: int) -> int:
	if control_points.size() <= 8:
		return clampi(idx, 0, control_points.size() - 1)
	var i := clampi(idx, 0, control_points.size() - 1)
	detach_rail_node(i)
	control_points.remove_at(i)
	_drop_accessory_exclusions_at(i)
	return mini(i, control_points.size() - 1)

func read_coordinates(source: Dictionary) -> void:
	var valid := Calendar.valid_pair(source.get("latitude"), source.get("longitude"))
	latitude = source.latitude if valid else null
	longitude = source.longitude if valid else null
	set_month(env["month"])

func calendar() -> Calendar:
	return Calendar.new(climate_region, latitude, longitude)

func set_month(value: int) -> void:
	env["month"] = clampi(value, 1, 12)
	env["season"] = calendar().season_at(int(env["month"]))

func set_code(value: String) -> void:
	code = value.strip_edges().to_upper().substr(0, 16)

func set_accent(id: String) -> void:
	accent = normalize_accent(id)

func to_dict() -> Dictionary:
	var pts: Array = []
	for p in control_points:
		pts.append([p.x, p.y])
	var nodes := []
	for id in rail_nodes:
		nodes.append([id,rail_nodes[id].x,rail_nodes[id].y])
	var g := ground.duplicate(true)
	g["surface_type"] = String(g.get("surface_type", "meadow"))
	return {
		"kind": "jhrail_route", "version": 1,
		"route_id": route_id, "climate_region": climate_region, "latitude": latitude, "longitude": longitude,
		"code": code, "name": name, "tagline": tagline, "year": year, "accent": accent,
		"rail_paint":rail_paint.duplicate(true),"rail_datum":rail_datum,"rail_heights":rail_heights.duplicate(),"rail_nodes":nodes,"rail_links":rail_links.duplicate(true),"control_points": pts, "speed_limit_kmh": speed_limit_kmh,
		"bed_style": bed_style, "sleeper_style": sleeper_style,
		"sleeper_spacing_m": sleeper_spacing_m, "mast_spacing_m": mast_spacing_m,
		"ground": g, "scenery": scenery.duplicate(true), "grass_quality": grass_quality,
		"vegetation": _vegetation_doc_dict(),
		"signal": signal_layout.duplicate(true), "env": env.duplicate(true), "water": water.duplicate(true),
		"city": _city_doc_dict(), "accessories": accessories.duplicate(true),
	}

static func from_dict(d: Dictionary) -> JHRailRouteDoc:
	var doc := JHRailRouteDoc.new()
	doc.route_id = String(d.get("route_id", doc.route_id))
	var preset := JHCatalog.route_by_id(doc.route_id)
	doc.climate_region = Calendar.region_id(String(d.get("climate_region", preset.get("climate_region", Calendar.BASE))))
	doc.read_coordinates(d if d.has("latitude") or d.has("longitude") else preset)
	doc.code = String(d.get("code", doc.code)).to_upper()
	doc.name = String(d.get("name", doc.name))
	if doc.route_id == "jinghu_2000" and doc.name == "京沪·千禧试验线":
		doc.name = "旧线路存档"
	doc.tagline = String(d.get("tagline", doc.tagline))
	doc.year = String(d.get("year", doc.year))
	doc.accent = normalize_accent(String(d.get("accent", doc.accent)))
	doc.control_points.clear()
	var pts: Array = d.get("control_points", [])
	for raw in pts:
		if raw is Array and (raw as Array).size() >= 2:
			doc.control_points.append(Vector2(float(raw[0]), float(raw[1])))
	if doc.control_points.size() < 6:
		doc.reset_default_loop()
	doc.rail_datum = d.get("rail_datum",null)
	doc.rail_heights = d.get("rail_heights",{}).duplicate()
	for row in d.get("rail_nodes",[]):
		if row is Array and row.size()==3 and int(row[0]) < -1:
			doc.rail_nodes[int(row[0])] = Vector2(row[1],row[2])
	for edge in d.get("rail_links",[]):
		if edge is Array and edge.size()==2 and doc.rail_ids().has(int(edge[0])) and doc.rail_ids().has(int(edge[1])) and int(edge[0])!=int(edge[1]) and not doc.rail_neighbors(int(edge[0])).has(int(edge[1])):
			doc.rail_links.append([int(edge[0]),int(edge[1])])
	doc.rail_paint = d.get("rail_paint",{}).duplicate(true)
	doc.speed_limit_kmh = float(d.get("speed_limit_kmh", doc.speed_limit_kmh))
	doc.bed_style = String(d.get("bed_style", doc.bed_style))
	doc.sleeper_style = String(d.get("sleeper_style", doc.sleeper_style))
	doc.sleeper_spacing_m = clampf(float(d.get("sleeper_spacing_m", doc.sleeper_spacing_m)), 0.45, 1.0)
	doc.mast_spacing_m = clampf(float(d.get("mast_spacing_m", doc.mast_spacing_m)), 25.0, 90.0)
	var g: Dictionary = d.get("ground", {})
	if not g.has("coverage"):
		var old := TrackPath.new()
		doc.build_track(old)
		doc.ground.coverage = Footprint.for_track(old)
	for k in g.keys():
		doc.ground[k] = g[k]
	if not GROUND_TYPE_IDS.has(String(doc.ground.get("surface_type", "meadow"))):
		doc.ground["surface_type"] = "meadow"
	var sc: Dictionary = d.get("scenery", {})
	for k in sc.keys():
		doc.scenery[k] = sc[k]
	var gq := String(d.get("grass_quality", doc.grass_quality))
	doc.grass_quality = gq if GRASS_QUALITY_NAMES.has(gq) else "medium"
	doc._load_vegetation(d.get("vegetation", {}))
	var sg: Dictionary = d.get("signal", {})
	for k in sg.keys():
		doc.signal_layout[k] = sg[k]
	var ev: Dictionary = d.get("env", {})
	for k in ev.keys():
		doc.env[k] = ev[k]
	doc.env["weather"] = clampi(int(doc.env.get("weather", 0)), 0, 7)
	# 旧存档只有季节；新存档以月份和线路地点为准。
	doc.set_month(int(ev.get("month", doc.calendar().month_for(int(doc.env["season"])))))
	doc.env["snow_cm"] = clampf(float(doc.env.get("snow_cm", 8.0)), 5.0, 26.0)
	doc.env.snow_depth_set = bool(ev.get("snow_depth_set",doc.env.snow_cm != 8.0))
	doc.env["temp_c"] = clampf(float(doc.env.get("temp_c", 0.0)), -20.0, 40.0)
	doc.env["time_hours"] = fposmod(float(doc.env.get("time_hours", 6.5)), 24.0)
	var wt: Dictionary = d.get("water", {})
	for k in wt.keys():
		doc.water[k] = wt[k]
	doc.merge_water_bodies()
	var ci: Dictionary = d.get("city", {}) if d.get("city", {}) is Dictionary else {}
	doc.city = {"areas": [], "version": int(ci.get("version", 0))}
	var raw_areas = ci.get("areas", [])
	if raw_areas is Array:
		for raw in raw_areas:
			var na := CitySystem.normalize_area(raw)
			if not na.is_empty():
				(doc.city["areas"] as Array).append(CitySystem.to_doc_area(na))
	var acc: Dictionary = d.get("accessories", {}) if d.get("accessories", {}) is Dictionary else {}
	for spec in ACCESSORY_SPECS:
		var aid := String(spec["id"])
		var st := doc._accessory_state(aid)
		var src = acc.get(aid, null)
		if not (src is Dictionary):
			continue
		st["enabled"] = bool(src.get("enabled", aid == "catenary"))
		if aid == "fence":
			st["style"] = clampi(int(src.get("style", 0)), 0, 5)
		st["model_id"] = String(src.get("model_id",""))
		var exs: Array = []
		var raw_exs = src.get("exclusions", [])
		if raw_exs is Array:
			for pair in raw_exs:
				if not (pair is Array) or (pair as Array).size() < 2:
					continue
				var a := int(pair[0])
				var b := int(pair[1])
				if a >= 0 and b >= 0 and a < doc.control_points.size() and b < doc.control_points.size() and a != b:
					exs.append([a, b])
		st["exclusions"] = exs
	return doc

func _city_doc_dict() -> Dictionary:
	var out: Array = []
	var raw_areas = city.get("areas", [])
	if raw_areas is Array:
		for raw in raw_areas:
			var na := CitySystem.normalize_area(raw)
			if not na.is_empty():
				out.append(CitySystem.to_doc_area(na))
	return {"areas": out, "version": int(city.get("version", 0))}

func city_areas() -> Array:
	var out: Array = []
	var raw_areas = city.get("areas", [])
	if raw_areas is Array:
		for raw in raw_areas:
			var na := CitySystem.normalize_area(raw)
			if not na.is_empty():
				out.append(na)
	return out

func set_city_areas(areas: Array) -> void:
	var out: Array = []
	for raw in areas:
		var na := CitySystem.normalize_area(raw)
		if not na.is_empty():
			out.append(CitySystem.to_doc_area(na))
	city["areas"] = out
	city["version"] = int(city.get("version", 0)) + 1

func doc_path() -> String:
	return saved_path(storage_id if storage_id != "" else route_id)

func save_blank_as(title: String) -> String:
	title = title.strip_edges()
	if route_id != "blank" or title.is_empty(): return ""
	var key := "line_" + Crypto.new().generate_random_bytes(16).hex_encode()
	if has_saved(key): return ""
	var data := to_dict()
	data["name"] = title
	var path := _write_doc(saved_path(key), data)
	if not path.is_empty():
		storage_id = key
		name = title
	return path

static func saved_path(route_id: String) -> String:
	return "%s/%s.json" % [SAVE_DIR, route_id.validate_filename()]

static func has_saved(route_id: String) -> bool:
	return FileAccess.file_exists(saved_path(route_id))

func save_to_disk() -> String:
	if route_id == "blank" and storage_id.is_empty(): return ""
	return _write_doc(doc_path(), to_dict())

static func _write_doc(path: String, data: Dictionary) -> String:
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR)) != OK: return ""
	var tmp := path + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null: return ""
	var ok := file.store_string(JSON.stringify(data, "\t"))
	file.flush()
	ok = ok and file.get_error() == OK
	file.close()
	if not ok or DirAccess.rename_absolute(tmp, path) != OK: return ""
	return path

static func load_saved(route_id: String) -> JHRailRouteDoc:
	var path := saved_path(route_id)
	if not FileAccess.file_exists(path):
		return null
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		var loaded := from_dict(parsed)
		loaded.storage_id = route_id
		return loaded
	return null

static func list_saved_ids() -> PackedStringArray:
	var out := PackedStringArray()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return out
	for name in dir.get_files():
		if name.ends_with(".json"):
			out.append(name.get_basename())
	out.sort()
	return out

## 删除自建线路：只移入回收目录并保留时间戳，不直接抹掉存档。
static func delete_saved(route_id: String) -> bool:
	var path := saved_path(route_id)
	if not FileAccess.file_exists(path):
		return false
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TRASH_DIR)) != OK:
		return false
	var stamp := Time.get_datetime_string_from_system().replace("-", "").replace(":", "")
	var base := "%s/%s-%s" % [TRASH_DIR, route_id.validate_filename(), stamp]
	var target := base + ".json"
	if FileAccess.file_exists(target):
		target = "%s-%d.json" % [base, Time.get_ticks_usec()]
	if DirAccess.rename_absolute(path, target) != OK:
		return false
	var tmp := path + ".tmp"
	if FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(tmp)
	# 缩略图跟着存档一起进回收目录，避免残影留在下次同名线路上。
	remove_user_thumb(route_id)
	return true

## ---------------------------------------------------------------- 线路缩略图

static func thumb_path(route_id: String) -> String:
	return "%s/%s.png" % [THUMB_DIR, route_id.validate_filename()]

static func has_user_thumb(route_id: String) -> bool:
	return FileAccess.file_exists(thumb_path(route_id))

## 缩略图取用顺序：用户指定/生成的优先，其次包内预置 res://assets/route_thumbs/<id>.png。
static func thumb_texture(route_id: String) -> Texture2D:
	var path := thumb_path(route_id)
	if FileAccess.file_exists(path):
		var img := Image.new()
		if img.load(path) != OK:
			return null
		return ImageTexture.create_from_image(img)
	var packed := "res://assets/route_thumbs/%s.png" % route_id.validate_filename()
	if ResourceLoader.exists(packed):
		return load(packed) as Texture2D
	return null

## 统一把缩略图压到 640×360 以内，避免把整张原图塞进存档。
static func store_thumb_image(route_id: String, img: Image) -> bool:
	if img == null or img.is_empty():
		return false
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(THUMB_DIR)) != OK:
		return false
	var work: Image = img.duplicate()
	if work.is_compressed():
		work.decompress()
	if work.get_format() != Image.FORMAT_RGB8 and work.get_format() != Image.FORMAT_RGBA8:
		work.convert(Image.FORMAT_RGBA8)
	var w := work.get_width()
	var h := work.get_height()
	if w > THUMB_MAX.x or h > THUMB_MAX.y:
		var scale := minf(float(THUMB_MAX.x) / float(w), float(THUMB_MAX.y) / float(h))
		work.resize(maxi(1, int(round(float(w) * scale))), maxi(1, int(round(float(h) * scale))), Image.INTERPOLATE_LANCZOS)
	return work.save_png(thumb_path(route_id)) == OK

static func store_thumb_file(route_id: String, src_path: String) -> bool:
	var img := Image.new()
	if img.load(src_path) != OK:
		return false
	return store_thumb_image(route_id, img)

static func remove_user_thumb(route_id: String) -> bool:
	var path := thumb_path(route_id)
	if not FileAccess.file_exists(path):
		return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TRASH_DIR))
	var stamp := Time.get_datetime_string_from_system().replace("-", "").replace(":", "")
	var target := "%s/thumb-%s-%s.png" % [TRASH_DIR, route_id.validate_filename(), stamp]
	if FileAccess.file_exists(target):
		target = "%s-%d.png" % [target.get_basename(), Time.get_ticks_usec()]
	return DirAccess.rename_absolute(path, target) == OK

func _vegetation_doc_dict() -> Dictionary:
	var groups: Array = []
	for g in vegetation.get("groups", []):
		if g is Dictionary:
			var gg: Dictionary = g
			groups.append({
				"id": String(gg.get("id", "")),
				"name": String(gg.get("name", "")),
				"kind": String(gg.get("kind", "tree")),
				"members": (gg.get("members", []) as Array).duplicate(true) if gg.get("members", []) is Array else [],
			})
	var trees: Array = []
	for t in vegetation.get("trees", []):
		if t is Dictionary:
			var tt: Dictionary = t
			trees.append({
				"species": String(tt.get("species", "")),
				"x": float(tt.get("x", 0.0)), "z": float(tt.get("z", 0.0)),
				"scale": float(tt.get("scale", 1.0)), "rot": float(tt.get("rot", 0.0)),
			})
	var grass: Array = []
	for z in vegetation.get("grass", []):
		if z is Dictionary:
			var zz: Dictionary = z
			grass.append({
				"cuts": _grass_cuts(zz),
				"group": String(zz.get("group", "")),
				"x": float(zz.get("x", 0.0)), "z": float(zz.get("z", 0.0)),
				"r": float(zz.get("r", 4.0)), "density": float(zz.get("density", 0.5)),
			})
	var clear: Array = []
	for c in vegetation.get("keep_clear", []):
		if c is Dictionary:
			var cc: Dictionary = c
			if cc.has("rect"):
				clear.append(cc.duplicate(true))
				continue
			clear.append({"x": float(cc.get("x", 0.0)), "z": float(cc.get("z", 0.0)), "r": float(cc.get("r", 6.0))})
	var erased: Array = []
	for c in vegetation.get("grass_clear", []):
		if c is Dictionary:
			var ec: Dictionary = c
			if ec.has("rect"):
				erased.append(ec.duplicate(true))
				continue
			erased.append({"x": float(ec.get("x", 0.0)), "z": float(ec.get("z", 0.0)), "r": float(ec.get("r", 6.0))})
	return {
		"groups": groups, "trees": trees, "grass": grass, "keep_clear": clear, "grass_clear": erased,
		"tool": (vegetation.get("tool", {}) as Dictionary).duplicate(true) if vegetation.get("tool", {}) is Dictionary else {},
	}

func _load_vegetation(raw) -> void:
	vegetation = {"groups": [], "trees": [], "grass": [], "keep_clear": [], "grass_clear": [], "tool": {}}
	if not (raw is Dictionary):
		vegetation["tool"] = VEG_DEFAULT_TOOL.duplicate(true)
		return
	var rd: Dictionary = raw
	var raw_groups = rd.get("groups", [])
	if raw_groups is Array:
		for g in raw_groups:
			if not (g is Dictionary):
				continue
			var gd: Dictionary = g
			var gid := String(gd.get("id", "")).strip_edges()
			var kind := String(gd.get("kind", "tree"))
			if gid == "" or not (kind == "tree" or kind == "grass"):
				continue
			var members: Array = []
			var raw_members = gd.get("members", [])
			if raw_members is Array:
				for m in raw_members:
					if not (m is Dictionary):
						continue
					var md: Dictionary = m
					var mid := String(md.get("id", "")).strip_edges()
					if mid == "":
						continue
					members.append({"id": mid, "abundance": clampf(float(md.get("abundance", 1.0)), 0.0, 10.0)})
			(vegetation["groups"] as Array).append({
				"id": gid, "name": String(gd.get("name", gid)), "kind": kind, "members": members,
			})
	var raw_trees = rd.get("trees", [])
	if raw_trees is Array:
		for t in raw_trees:
			if not (t is Dictionary):
				continue
			var td: Dictionary = t
			var sp := String(td.get("species", "")).strip_edges()
			if sp == "":
				continue
			(vegetation["trees"] as Array).append({
				"species": sp, "x": float(td.get("x", 0.0)),
				"z": float(td.get("z", 0.0)),
				"scale": clampf(float(td.get("scale", 1.0)), 0.3, 3.0), "rot": float(td.get("rot", 0.0)),
			})
	var raw_grass = rd.get("grass", [])
	if raw_grass is Array:
		for z in raw_grass:
			if not (z is Dictionary):
				continue
			var zd: Dictionary = z
			var gid2 := String(zd.get("group", "")).strip_edges()
			if gid2 == "":
				continue
			(vegetation["grass"] as Array).append({
				"cuts": _grass_cuts(zd),
				"group": gid2, "x": float(zd.get("x", 0.0)), "z": float(zd.get("z", 0.0)),
				"r": clampf(float(zd.get("r", 4.0)), 1.0, 40.0), "density": clampf(float(zd.get("density", 0.5)), 0.02, 1.0),
			})
	# A single-species stroke is self-describing, even in old files missing the group.
	for zone in vegetation.grass:
		var key := String(zone.group)
		if not key.begins_with("grass_single_") or not vegetation_group(key).is_empty(): continue
		var preset := key.trim_prefix("grass_single_")
		if OpenGrassPresets.GRASSES.has(preset):
			upsert_vegetation_group({"id":key,"kind":"grass","members":[{"id":preset,"abundance":1.0}]})
	var raw_clear = rd.get("keep_clear", [])
	if raw_clear is Array:
		for c in raw_clear:
			if not (c is Dictionary):
				continue
			var cd: Dictionary = c
			if cd.has("rect") and cd.rect is Array and cd.rect.size()==4:
				vegetation.keep_clear.append(cd.duplicate(true))
				continue
			(vegetation["keep_clear"] as Array).append({
				"x": float(cd.get("x", 0.0)), "z": float(cd.get("z", 0.0)),
				"r": clampf(float(cd.get("r", 6.0)), 1.0, 40.0),
			})
	# 橡皮擦掉的草区：只压草，不封树种，和禁植区分开存。
	var raw_erased = rd.get("grass_clear", [])
	if raw_erased is Array:
		for c in raw_erased:
			if not (c is Dictionary):
				continue
			var ed: Dictionary = c
			if ed.has("rect") and ed.rect is Array and ed.rect.size() == 4:
				vegetation.grass_clear.append(ed.duplicate(true))
				continue
			(vegetation["grass_clear"] as Array).append({
				"x": float(ed.get("x", 0.0)), "z": float(ed.get("z", 0.0)),
				"r": clampf(float(ed.get("r", 6.0)), 1.0, 40.0),
			})
	var tool: Dictionary = VEG_DEFAULT_TOOL.duplicate(true)
	var rd_tool = rd.get("tool", {})
	if rd_tool is Dictionary:
		var rt: Dictionary = rd_tool
		var mode := String(rt.get("mode", tool["mode"]))
		tool["mode"] = mode if VEG_TOOL_MODES.has(mode) else "tree_brush"
		for key in ["tree_species", "tree_group", "grass_group"]:
			tool[key] = String(rt.get(key, tool[key]))
		tool["radius"] = clampf(float(rt.get("radius", tool["radius"])), 1.5, 40.0)
		tool["density"] = clampf(float(rt.get("density", tool["density"])), 0.0, 1.0)
		tool["scale"] = clampf(float(rt.get("scale", tool["scale"])), 0.3, 3.0)
		tool["size_jitter"] = clampf(float(rt.get("size_jitter",0.2)),0.0,0.8)
	vegetation["tool"] = tool

func vegetation_groups(kind: String = "") -> Array:
	var out: Array = []
	for g in vegetation.get("groups", []):
		if g is Dictionary and (kind == "" or String(g.get("kind", "tree")) == kind):
			out.append(g)
	return out

func vegetation_group(id: String) -> Dictionary:
	for g in vegetation.get("groups", []):
		if g is Dictionary and String(g.get("id", "")) == id:
			return g
	return {}

func upsert_vegetation_group(group: Dictionary) -> void:
	var gid := String(group.get("id", "")).strip_edges()
	if gid == "":
		return
	var kind := String(group.get("kind", "tree"))
	var clean_members: Array = []
	var raw_members = group.get("members", [])
	if raw_members is Array:
		for m in raw_members:
			if m is Dictionary and String(m.get("id", "")).strip_edges() != "":
				clean_members.append({"id": String(m["id"]), "abundance": clampf(float(m.get("abundance", 1.0)), 0.0, 10.0)})
	var clean := {"id": gid, "name": String(group.get("name", gid)), "kind": kind, "members": clean_members}
	var groups: Array = vegetation["groups"]
	for i in groups.size():
		if groups[i] is Dictionary and String(groups[i].get("id", "")) == gid:
			groups[i] = clean
			return
	groups.append(clean)

func remove_vegetation_group(id: String) -> void:
	var groups: Array = vegetation["groups"]
	for i in range(groups.size() - 1, -1, -1):
		if groups[i] is Dictionary and String(groups[i].get("id", "")) == id:
			groups.remove_at(i)

func vegetation_tool() -> Dictionary:
	if not (vegetation.get("tool", {}) is Dictionary) or (vegetation["tool"] as Dictionary).is_empty():
		vegetation["tool"] = VEG_DEFAULT_TOOL.duplicate(true)
	return vegetation["tool"]

func painted_trees() -> Array:
	return vegetation.get("trees", []) if vegetation.get("trees", []) is Array else []

func add_painted_tree(rec: Dictionary) -> void:
	var trees: Array = vegetation["trees"]
	trees.append(rec)

func remove_painted_tree_at(idx: int) -> void:
	var trees: Array = vegetation["trees"]
	if idx >= 0 and idx < trees.size():
		trees.remove_at(idx)

func grass_zones() -> Array:
	return vegetation.get("grass", []) if vegetation.get("grass", []) is Array else []

func keep_clear_areas() -> Array:
	return vegetation.get("keep_clear", []) if vegetation.get("keep_clear", []) is Array else []

## 橡皮擦掉的草区：自动散草和手绘草都要让开，用户手上的动作永远优先于自动生成。
func grass_clear_areas() -> Array:
	return vegetation.get("grass_clear", []) if vegetation.get("grass_clear", []) is Array else []

func terrain_params() -> Dictionary:
	return {
		"coverage":ground.coverage,
		"surface_type": String(ground.get("surface_type", "meadow")),
		"relief_strength": float(ground.get("relief_strength", 1.0)),
		"relief_scale": float(ground.get("relief_scale", 1.0)),
		"leveling_width": float(ground.get("leveling_width", 22.0)),
		"tunnel_trigger_m": clampf(float(ground.get("tunnel_trigger_m", 7.5)), 7.5, 14.0),
	}

func environment_params() -> Dictionary:
	return env.duplicate(true)

func _grass_cuts(zone: Dictionary) -> Array:
	var cuts: Array = []
	if zone.get("cuts") is Array:
		for c in zone.cuts:
			if c is Dictionary and c.has_all(["x","z","r"]):
				cuts.append({"x":float(c.x),"z":float(c.z),"r":clampf(float(c.r),0,40)})
	return cuts

# Preserve individual brush radii, depths and path breaks in one connected body.
static func water_radius_at(body: Dictionary, point: Array) -> float:
	return float(point[3]) if point.size()>3 else float(body.radius)

## 河流不是另一种水体：任何一片水都能用「起点 → 终点」定义水流方向。
static func is_flowing(body: Dictionary) -> bool:
	return body.get("start") is Array and body.get("end") is Array

## 取点设起点或终点；两端都有了就把笔迹排成从起点流向终点。
func set_water_flow(index: int, which: String, at: Vector2) -> bool:
	if which != "start" and which != "end":
		return false
	var bodies: Array = water.get("strokes", [])
	if index < 0 or index >= bodies.size():
		return false
	var body: Dictionary = bodies[index]
	if not (body.get("path") is Array) or (body.path as Array).is_empty():
		return false
	body[which] = [at.x, at.y]
	if is_flowing(body):
		apply_water_flow(body)
	water["version"] = int(water.get("version", 0)) + 1
	return true

func clear_water_flow(index: int) -> bool:
	var bodies: Array = water.get("strokes", [])
	if index < 0 or index >= bodies.size():
		return false
	var body: Dictionary = bodies[index]
	body.erase("start")
	body.erase("end")
	# 不设起点/终点时仍然是流动的水：方向回到笔迹本身的走向。
	water["version"] = int(water.get("version", 0)) + 1
	return true

## 把笔迹转成「起点在前、终点在后」：先转到离起点最近的笔迹点，再看要不要整条反转。
func apply_water_flow(body: Dictionary) -> void:
	if not is_flowing(body):
		return
	var path: Array = (body.path as Array).duplicate(true)
	if path.is_empty():
		return
	var start := Vector2(float(body.start[0]), float(body.start[1]))
	var end := Vector2(float(body.end[0]), float(body.end[1]))
	var best := 0
	var best_d := INF
	for i in path.size():
		var p := Vector2(float(path[i][0]), float(path[i][1]))
		var d := p.distance_squared_to(start)
		if d < best_d:
			best_d = d
			best = i
	if best > 0:
		path = path.slice(best) + path.slice(0, best)
	var head := Vector2(float(path[0][0]), float(path[0][1]))
	var tail := Vector2(float(path[path.size() - 1][0]), float(path[path.size() - 1][1]))
	if head.distance_squared_to(end) < tail.distance_squared_to(start):
		path.reverse()
	path[0][0] = start.x
	path[0][1] = start.y
	path[path.size() - 1][0] = end.x
	path[path.size() - 1][1] = end.y
	body.path = path
	body["kind"] = "river"
	if float(body.get("speed", 0.0)) <= 0.0:
		body["speed"] = 1.2

## 水流箭头的两个落点：设了起点/终点就用它，否则取笔迹的两端。
static func flow_anchors(body: Dictionary) -> Array:
	if not (body.get("path") is Array) or (body.path as Array).is_empty():
		return []
	var start := Vector2.ZERO
	var end := Vector2.ZERO
	if is_flowing(body):
		start = Vector2(float(body.start[0]), float(body.start[1]))
		end = Vector2(float(body.end[0]), float(body.end[1]))
	else:
		var path: Array = body.path
		start = Vector2(float(path[0][0]), float(path[0][1]))
		end = Vector2(float(path[path.size() - 1][0]), float(path[path.size() - 1][1]))
	if start.distance_squared_to(end) < 0.25:
		return []
	return [start, end]

static func _water_touches(a: Dictionary, b: Dictionary) -> bool:
	var samples := sample_path(b)
	for p in sample_path(a):
		var r := water_radius_at(a,p)
		for q in samples:
			var reach := r + water_radius_at(b,q)
			if Vector2(p[0]-q[0],p[1]-q[1]).length_squared() <= reach*reach:
				return true
	return false

func merge_water_bodies() -> int:
	var items: Array = water.get("strokes",[])
	var selected := items.size()-1
	for i in items.size():
		if i >= items.size():
			break
		var body: Dictionary = items[i]
		if body.kind not in ["lake","river"]:
			continue
		var j := i+1
		while j < items.size():
			var other: Dictionary = items[j]
			if other.kind not in ["lake","river"] or not _water_touches(body,other):
				j += 1
				continue
			for k in other.path.size():
				var p: Array = other.path[k]
				body.path.append([p[0],p[1],p[2],water_radius_at(other,p),p[4] if p.size()>4 else other.depth,k==0 or (p.size()>5 and p[5])])
			if body.kind=="lake" and other.kind=="river":
				body.kind = "river"
				body.speed = other.speed
			# 水流是水体的属性：合并后哪一边设了起点/终点就沿用，并重新排一遍方向。
			if not is_flowing(body) and is_flowing(other):
				body["start"] = (other.start as Array).duplicate()
				body["end"] = (other.end as Array).duplicate()
			if is_flowing(body):
				apply_water_flow(body)
			items.remove_at(j)
			if selected==j:
				selected = i
			elif selected>j:
				selected -= 1
			j = i+1
	return selected

func speed_at(s: float,length: float,closed: bool) -> float:
	var u := fposmod(s,length) if closed else s
	for span in rail_paint.get("speed",[]):
		if u>=span[0] and u<span[1]: return float(span[2])
	return speed_limit_kmh

func paint_span(kind: String,a: float,b: float,value: float) -> void:
	if b<=a: return
	var intervals := []
	for old in rail_paint.get(kind,[]):
		if old[1]<=a or old[0]>=b:
			intervals.append(old)
		else:
			if old[0]<a: intervals.append([old[0],a,old[2]])
			if old[1]>b: intervals.append([b,old[1],old[2]])
	if value>0 or kind in ["catenary","fence"]: intervals.append([a,b,value])
	intervals.sort_custom(func(x,y): return x[0]<y[0])
	var merged := []
	for row in intervals:
		if not merged.is_empty() and row[0]<=merged.back()[1]+0.001 and row[2]==merged.back()[2]:
			merged.back()[1] = row[1]
		else:
			merged.append(row)
	rail_paint[kind] = merged

# Douglas-Peucker in world metres. Breaks between strokes are not interpolated.
static func compact_path(path: Array,radius: float) -> Array:
	if path.size()<3: return path.duplicate(true)
	var kept := {0:true}
	kept[path.size()-1] = true
	var stack := [Vector2i(0,path.size()-1)]
	while not stack.is_empty():
		var pair: Vector2i = stack.pop_back()
		var a := Vector2(path[pair.x][0],path[pair.x][1])
		var b := Vector2(path[pair.y][0],path[pair.y][1])
		var best := minf(0.3,radius*0.02)
		var idx := -1
		for j in range(pair.x+1,pair.y):
			var pt := Vector2(path[j][0],path[j][1])
			var dist := pt.distance_to(Geometry2D.get_closest_point_to_segment(pt,a,b))
			if dist>best:
				best = dist
				idx = j
		if idx>=0:
			kept[idx] = true
			stack.append(Vector2i(pair.x,idx))
			stack.append(Vector2i(idx,pair.y))
	var result := []
	for i in path.size():
		if kept.has(i): result.append(path[i].duplicate())
	return result

static func sample_path(body: Dictionary) -> Array:
	var result := []
	var prev := Vector2.ZERO
	for point in body.path:
		var pos := Vector2(point[0],point[1])
		if not result.is_empty() and not (point.size()>5 and point[5]):
			var steps := ceili(prev.distance_to(pos)/maxf(0.5,water_radius_at(body,point)*0.35))
			for j in range(1,steps):
				var mid := prev.lerp(pos,float(j)/steps)
				var copy: Array = point.duplicate()
				copy[0]=mid.x
				copy[1]=mid.y
				result.append(copy)
		result.append(point)
		prev = pos
	return result

static func clear_rect(area: Dictionary) -> Rect2:
	return Rect2(area.rect[0],area.rect[1],area.rect[2],area.rect[3])

static func path_rect(path: Array) -> Rect2:
	var a := Vector2(path[0][0],path[0][1])
	var b := Vector2(path.back()[0],path.back()[1])
	return Rect2(a,b-a).abs()

func accessory_options(id: String, catalog: Dictionary, spans: Array) -> Dictionary:
	var st := _accessory_state(id)
	var options := {"enabled":not spans.is_empty(),"spans":spans,"style":int(st.get("style",0))}
	var model_id := String(st.get("model_id",""))
	var entry: Dictionary = catalog.get(model_id,{})
	if not model_id.is_empty() and SceneryGenerator.supports_prop(entry,id):
		var mesh := entry.get("_mesh") as Mesh
		if mesh==null and entry.get("builder") is Callable:
			mesh = entry.builder.call() as Mesh
			if mesh!=null: entry["_mesh"] = mesh
		if mesh!=null: options["module_mesh"] = mesh
	return options

func connect_rail(a: int,b: int) -> bool:
	if a==b or not rail_ids().has(a) or not rail_ids().has(b): return false
	var left := rail_neighbors(a)
	var right := rail_neighbors(b)
	if left.has(b) or left.size()>=3 or right.size()>=3: return false
	var required := 1.0+20.0*int(left.size()==2)+20.0*int(right.size()==2)
	if rail_pos(a).distance_to(rail_pos(b))<required: return false
	rail_links.append([a,b])
	return true
