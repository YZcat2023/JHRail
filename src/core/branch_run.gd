extends TrackPath
## 临时走行径路。正线里程在支线内锁在入口，不跨越被绕开的信号。
## 车辆用连续走行距离采样，直到最后一辆清岔再释放径路。
var main: TrackPath
var entry := 0.0
var merge := INF
var progress := 0.0
var span := 0.0
var switches: Array = []
var links: Array = []
var locked := false

func clear() -> void:
	for blade in switches:
		if is_instance_valid(blade):
			blade.target = 0.0
	switches.clear()
	links.clear()
	main = null
	locked = false
	merge = INF
	curve = Curve3D.new()

func toggle(doc: JHRailRouteDoc, track: TrackPath, nodes: Array, sim: TrainSim) -> String:
	if main != null:
		if locked or -progress <= sim.consist.vehicles[0].length_m*0.5+sim.v*2.5+1:
			return "列车接近或占用道岔，进路已锁闭"
		clear()
		return "道岔：正线直行"
	if doc == null or nodes.size() != doc.rail_links.size() or sim.travel_sign < 0:
		return "当前无可选正向进路"
	var best := INF
	var first := -1
	var source := -1
	for i in nodes.size():
		var edge: Array = doc.rail_links[i]
		for j in 2:
			var id: int = edge[j]
			if id < 0 or id >= track.control_s.size(): continue
			var at := float(track.control_s[id])
			var xf := track.sample_transform(at)
			var delta := doc.rail_pos(edge[1-j]) - doc.rail_pos(id)
			if Vector3(delta.x,0,delta.y).dot(-xf.basis.z) <= 0: continue
			var ahead := at - track.at_distance(sim.s)
			if track.curve.closed: ahead = fposmod(ahead,track.length)
			if ahead >= 0 and ahead < best:
				best = ahead
				first = i
				source = id
	if first < 0: return "前方无顺向道岔"
	if best < sim.consist.vehicles[0].length_m * 0.5 + sim.v * 2.5 + 1:
		return "距离不足，无法安全转换道岔"
	main = track
	length = track.length
	entry = sim.s + best
	progress = -best
	curve.bake_interval = 0.5
	if not _trace(doc,nodes,first,source):
		clear()
		return "支线不连续或道岔不可用"
	span = curve.get_baked_length()
	for blade in switches:
		if not blade.request_route(true):
			clear()
			return "道岔转换中"
	return "F6 切回正线 · 前方 %.0f m 支线（%s）" % [best,"尽头停车" if is_inf(merge) else "汇回正线"]

func _append(p: Vector3) -> void:
	if curve.point_count == 0 or curve.get_point_position(curve.point_count-1).distance_to(p) > 0.001:
		curve.add_point(p)

func _trace(doc: JHRailRouteDoc, nodes: Array, index: int, source: int) -> bool:
	while index >= 0:
		var node: Node = nodes[index]
		if node in links or not node.has_meta("line"): return false
		var line := node.get_meta("line") as TrackPath
		if line == null or line.length < 0.5: return false
		links.append(node)
		var edge: Array = doc.rail_links[index]
		var reverse := int(edge[1]) == source
		var dest: int = edge[0] if reverse else edge[1]
		for child in node.get_children():
			if child.has_method("request_route"): switches.append(child)
		var a := doc.rail_pos(source)
		var b := doc.rail_pos(dest)
		_connector(Vector3(a.x,doc.rail_height(source),a.y),true)
		var points := line.curve.get_baked_points()
		if reverse: points.reverse()
		for p in points: _append(p)
		_connector(Vector3(b.x,doc.rail_height(dest),b.y),false)
		if dest >= 0:
			if dest >= main.control_s.size(): return false
			var out := float(main.control_s[dest])
			var xf := main.sample_transform(out)
			if Vector3(b.x-a.x,0,b.y-a.y).dot(-xf.basis.z) > 0:
				merge = out
				if main.curve.closed:
					merge = entry + fposmod(out-entry,main.length)
			break
		# 非正线节点只有唯一后继时才续走，未定向岔口按尽头防护。
		var next := doc.rail_neighbors(dest)
		next.erase(source)
		if next.size() != 1: break
		source = dest
		index = doc.rail_links.find([source,next[0]])
		if index < 0: index = doc.rail_links.find([next[0],source])
	return curve.point_count >= 2

func _connector(p: Vector3, outward: bool) -> void:
	if outward: _append(p)
	for blade in switches:
		if blade.position.distance_to(p) > 0.01: continue
		var side := -1.0 if blade.left_hand else 1.0
		for i in range(1,33):
			var z: float = (GAUGE+1.375)*blade.number*float(i if outward else 33-i)/32.0
			_append(blade.transform * Vector3(side*blade._offset(z),0,-z))
		break
	if not outward: _append(p)

func sample_transform(s: float) -> Transform3D:
	var d := s-entry
	if d <= 0: return main.sample_transform(s)
	if d >= span and is_finite(merge): return main.sample_transform(merge+d-span)
	var p := curve.sample_baked(d)
	var axis := curve.sample_baked(minf(d+1,span))-curve.sample_baked(maxf(d-1,0))
	return Transform3D(Basis.looking_at(axis.normalized()),p)

func render(train: TrainNode, s: float) -> void:
	if main == null:
		train.sync_to_track(s)
		return
	train.track = self
	if train.trailer_visual != null: train.trailer_visual.track = self
	train.sync_to_track(entry+progress+s-train.sim.s)
	train.track = main
	if train.trailer_visual != null: train.trailer_visual.track = main

func _blocked(system: SignalSystem) -> bool:
	if is_inf(merge): return true
	if system == null: return false
	var blocks := system.signalling
	var idx := blocks.block_index_at(merge)
	if blocks.manual_occupied[idx] != 0: return true
	if blocks.aspects[idx] == BlockSignalling.Aspect.DARK: return true
	# 短支线可能与入口共用闭塞分区，不能被本车车尾锁死。
	return blocks.aspects[idx] == BlockSignalling.Aspect.RED and blocks.train_occupied[idx] == 0

## 返回供正线信号扫描的起点。尽头防护使用 TrainSim 原有车鼻余量和里程表截断。
func step(sim: TrainSim, dt: float, cap: float, track: TrackPath, system: SignalSystem) -> float:
	var prev := sim.s
	var limit := INF if track.curve.closed else track.length
	if main != null:
		for node in links:
			if not is_instance_valid(node) or node.is_queued_for_deletion() or main != track:
				clear()
				sim.v = 0
				sim.throttle = 0
				sim.brake = 1
				break
	if main == null:
		sim.update(dt,cap,limit)
		return prev
	var nose := sim.consist.vehicles[0].length_m * 0.5
	if progress >= -nose-1: locked = true
	if progress >= -maxf(25,sim.v*3): cap = minf(cap,BlockSignalling.GUIDE_KMH)
	if sim.travel_sign > 0 and progress < span:
		limit = INF
		if _blocked(system): limit = prev + maxf(span-progress,nose+1)
		for blade in switches:
			if blade.travel != 1.0: limit = prev + maxf(-progress,nose+1)
	elif sim.travel_sign < 0 and progress > 0:
		limit = INF
	sim.update(dt,cap,limit)
	var old := progress
	progress += sim.s-prev
	if progress < 0:
		sim.s = entry+progress
		if sim.travel_sign < 0 and progress < -nose-1: clear()
		return entry if old >= 0 else prev
	locked = true
	if progress >= span and is_finite(merge):
		sim.s = merge+progress-span
		var start := merge if old < span else prev
		if progress > span+sim.train_length_m+2: clear()
		return start
	sim.s = entry
	return entry if old >= 0 else prev

func signal_step(system: SignalSystem, start: float, sim: TrainSim, parked: Array) -> void:
	var occupied := sim.train_length_m
	if main != null and progress >= 0:
		occupied = maxf(0,sim.train_length_m-progress)
		if progress >= span and is_finite(merge):
			if occupied > 0: parked.append({"head_s":entry,"length":occupied})
			occupied = minf(sim.train_length_m,progress-span)
	system.set_parked_segments(parked)
	if main != null and progress >= sim.train_length_m and progress < span:
		# BlockSignalling 将零长度也算作点占用；整列离开正线后释放入口。
		var blocks := system.signalling
		blocks.train_occupied.fill(0)
		for cut in parked:
			blocks._mark_train_segment(cut.head_s,cut.length,blocks.train_occupied)
		blocks.recompute_aspects()
		system._update_visuals()
		return
	system.on_train_step(start,sim.s,occupied,sim.speed_kmh())
