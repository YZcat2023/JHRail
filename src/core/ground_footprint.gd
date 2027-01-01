extends RefCounted
## 10 m 单元按格心采样，10 × 10 格的起步地以落点为中心。
## 只登记非空的 160 m 瓦片，彼此隔开的笔画不分配中间的空间。
const STEP := 10.0
const WIDTH := 16
static func starter(at := Vector2.ZERO) -> Array:
	return [{"box":true,"start":true,"path":[[at.x-50,at.y-50],[at.x+50,at.y+50]]}]
var bounds := Rect2()
var tiles := {}
var strokes: Array = []
var flat_start := Rect2()

func reset(paths: Array) -> void:
	tiles.clear()
	strokes = paths.duplicate(true)
	flat_start = JHRailRouteDoc.path_rect(paths[0].path) if not paths.is_empty() and paths[0].get("start",false) else Rect2()
	for path in paths:
		stamp(path)
	bounds = Rect2()
	for tile in tiles.values():
		for cell in tile:
			var rect := Rect2(Vector2(cell)*STEP,Vector2.ONE*STEP)
			bounds = bounds.merge(rect) if bounds.has_area() else rect

static func snap_center(point: Vector2,radius: float) -> Vector2:
	var offset := Vector2.ONE*fposmod(radius,STEP)
	return ((point-offset)/STEP+Vector2.ONE*0.5).floor()*STEP+offset

static func tile_key(cell: Vector2i) -> Vector2i:
	return Vector2i((Vector2(cell)/WIDTH).floor())

func has_cell(cell: Vector2i) -> bool:
	var tile = tiles.get(tile_key(cell))
	return tile != null and tile.has(cell)

func contains(x: float,z: float) -> bool:
	return has_cell(Vector2i(floori(x/STEP),floori(z/STEP)))

func stamp(stroke: Dictionary) -> void:
	var path: Array = stroke.path
	if path.is_empty(): return
	var erase := bool(stroke.get("erase",false))
	var box := bool(stroke.get("box",false))
	var r := 0.0 if box else float(stroke.radius)
	var a := Vector2(path[0][0],path[0][1])
	for i in range(1,maxi(2,path.size())):
		var p: Array = path[mini(i,path.size()-1)]
		var b := Vector2(p[0],p[1])
		var lo := Vector2i(((a.min(b)-Vector2.ONE*r)/STEP-Vector2.ONE*0.5).ceil())
		var hi := Vector2i(((a.max(b)+Vector2.ONE*r)/STEP-Vector2.ONE*0.5).floor())
		for z in range(lo.y,hi.y+1):
			for x in range(lo.x,hi.x+1):
				var cell := Vector2i(x,z)
				var at := (Vector2(cell)+Vector2.ONE*0.5)*STEP
				if not box and at.distance_squared_to(Geometry2D.get_closest_point_to_segment(at,a,b)) > r*r:
					continue
				var key := tile_key(cell)
				if erase:
					if tiles.has(key):
						tiles[key].erase(cell)
						if tiles[key].is_empty(): tiles.erase(key)
				else:
					tiles.get_or_add(key,{})[cell] = true
		a = b

static func for_track(track: TrackPath) -> Array:
	if track == null or track.control_points.is_empty() or track.seed_value in [0,TrackPath.BLANK]: return starter()
	var path := []
	for p in track.control_points:
		path.append([p.x,p.z])
	if track.curve.closed: path.append(path[0])
	var radius := 280.0 if track.curve.closed else 188.0
	if track.seed_value in [TrackPath.DEFAULT, TrackPath.DEFAULT]:
		var a := track.control_points[0]
		var b := track.control_points[-1]
		return [{"box":true,"path":[[a.x,a.z-80.0],[b.x,b.z+80.0]]}]
	return [{"path":path,"radius":radius}]


