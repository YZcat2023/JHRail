class_name RoadTrafficSystem
extends Node3D
## 公路交通仿真：右侧通行、按路面限速、弯道减速、车距保持、交叉口占用锁、断头路到达即消失。

const LOOKAHEAD := 28.0
const JUNCTION_RESERVE := 24.0
const SPAWN_CLEARANCE := 11.0

var network: RoadNetwork
var library: RoadVehicleLibrary
var agents: Array = []
var agent_root: Node3D
var rng := RandomNumberGenerator.new()
var target_count := 34
var seed_value := 20261216
var dead_end_bias := 0.34
var frozen := false
var total_spawned := 0
var total_despawned_dead_end := 0
var total_lane_transitions := 0
var total_steps := 0
var time_seconds := 0.0
var visited_lanes: Dictionary = {}
var models_used: Dictionary = {}
var max_speed_observed := 0.0
var _locks: Dictionary = {}
var _spawn_cooldown := 0
var _agent_serial := 0

func _ready() -> void:
	if agent_root == null:
		agent_root = Node3D.new()
		agent_root.name = "TrafficAgents"
		add_child(agent_root)
	set_process(true)

func setup(p_network: RoadNetwork, p_library: RoadVehicleLibrary, p_target_count: int = 34, p_seed: int = 20261216) -> void:
	network = p_network
	library = p_library
	target_count = clampi(p_target_count, 0, 120)
	seed_value = p_seed
	if agent_root == null:
		agent_root = Node3D.new()
		agent_root.name = "TrafficAgents"
		add_child(agent_root)
	reset_traffic(10.0)

func _process(delta: float) -> void:
	if not frozen and network != null:
		update_traffic(delta)

func clear_agents() -> void:
	for a in agents:
		var vis: Node = a["visual"]
		if vis != null and is_instance_valid(vis):
			vis.queue_free()
	agents.clear()
	_locks.clear()
	visited_lanes.clear()
	models_used.clear()

func reset_traffic(prewarm_seconds: float = 10.0) -> void:
	if network == null or library == null:
		return
	clear_agents()
	rng.seed = seed_value
	total_spawned = 0
	total_despawned_dead_end = 0
	total_lane_transitions = 0
	total_steps = 0
	time_seconds = 0.0
	max_speed_observed = 0.0
	_spawn_cooldown = 0
	_agent_serial = 0
	for _i in target_count:
		_spawn_agent()
	var steps := int(maxf(prewarm_seconds, 0.0) / 0.2)
	for _i in steps:
		_step(0.2)
	# 预热期间到达断头路并消失的车辆要补齐，保证初始时刻就是目标车流规模。
	for _i in range(agents.size(), target_count):
		if not _spawn_agent():
			break
	sync_visuals()

func update_traffic(delta: float) -> void:
	if network == null or agents.is_empty() and target_count <= 0:
		return
	var dt := clampf(delta, 0.0, 0.2)
	if dt <= 0.0:
		return
	var sub := maxi(1, int(ceil(dt / 0.05)))
	var sdt := dt / float(sub)
	for _i in sub:
		_step(sdt)
	sync_visuals(dt)

func _spawn_agent() -> bool:
	if network == null or network.lanes.is_empty():
		return false
	var total_len := 0.0
	var unvisited: Array = []
	for k in network.lanes.size():
		var l: Dictionary = network.lanes[k]
		total_len += float(l["length"])
		if float(l["length"]) >= 16.0 and not visited_lanes.has(k):
			unvisited.append(k)
	var entry := library.pick_entry(rng) if library != null else {}
	var incoming := float(entry.get("target_length_m", 4.2))
	var chosen := -1
	var chosen_s := 0.0
	for _try in 36:
		# 最后六条优先覆盖，其余 45% 的补车优先投向尚未驶过的路段，保证所有公路（含短碎石支路）都能得到车流覆盖。
		var li := 0
		if not unvisited.is_empty() and (unvisited.size() <= 6 or rng.randf() < 0.45):
			li = int(unvisited[rng.randi() % unvisited.size()])
		else:
			var r := rng.randf() * total_len
			for k in network.lanes.size():
				r -= float(network.lanes[k]["length"])
				if r <= 0.0:
					li = k
					break
		var lane_len := float(network.lanes[li]["length"])
		if lane_len < 16.0:
			continue
		var s := rng.randf_range(8.0, maxf(8.5, lane_len - 8.0))
		var free := true
		for b in agents:
			if int(b["lane"]) == li and absf(float(b["s"]) - s) < SPAWN_CLEARANCE + (float(b["length"]) + incoming) * 0.5:
				free = false
				break
		if free:
			chosen = li
			chosen_s = s
			break
	if chosen < 0:
		return false

	var visual: Node3D = null
	var model_id := "fallback"
	if not entry.is_empty():
		visual = library.instantiate_entry(entry)
		if visual != null:
			model_id = str(entry.get("id", "model"))
	if visual == null:
		visual = library.build_fallback(rng) if library != null else _empty_visual_stub()
		model_id = "fallback"
	if visual == null:
		return false
	agent_root.add_child(visual)
	var length := float(visual.get_meta("vehicle_length", 4.4))
	var width := float(visual.get_meta("vehicle_width", 1.85))
	_agent_serial += 1
	var factor := rng.randf_range(0.84, 1.10)
	if str(network.lanes[chosen]["surface"]) == "gravel":
		factor *= rng.randf_range(0.82, 0.96)
	var a := {
		"id": _agent_serial, "visual": visual, "model_id": model_id,
		"lane": chosen, "s": chosen_s, "speed": 0.0, "factor": factor,
		"length": length, "width": width, "next_lane": -1, "ahead_resolved": false,
		"bridge_node": "", "bridge_lane": -1, "active": true,
		"spawn_time": time_seconds,
	}
	agents.append(a)
	total_spawned += 1
	visited_lanes[chosen] = true
	models_used[model_id] = int(models_used.get(model_id, 0)) + 1
	var lane_len := float(network.lanes[chosen]["length"])
	a["speed"] = minf(_desired_speed(a), sqrt(maxf(0.0, 2.0 * 2.4 * maxf(lane_len - chosen_s, 0.0))))
	return true

func _empty_visual_stub() -> Node3D:
	var n := Node3D.new()
	n.set_meta("vehicle_length", 4.4)
	n.set_meta("vehicle_width", 1.85)
	n.set_meta("vehicle_model_id", "fallback")
	return n

func _desired_speed(a: Dictionary) -> float:
	var lane: Dictionary = network.lanes[int(a["lane"])]
	return minf(float(lane["speed_limit"]) * float(a["factor"]), 17.2)

func _turn_angle(lane_a: int, lane_b: int) -> float:
	var la: Dictionary = network.lanes[lane_a]
	var lb: Dictionary = network.lanes[lane_b]
	var sa := network.sample_lane(lane_a, maxf(float(la["length"]) - 1.2, 0.0))
	var sb := network.sample_lane(lane_b, 1.2)
	var d: float = (sa["tangent"] as Vector3).dot(sb["tangent"] as Vector3)
	return acos(clampf(d, -1.0, 1.0))

func _curve_limit(lane_idx: int, s: float) -> float:
	var lane: Dictionary = network.lanes[lane_idx]
	var length := float(lane["length"])
	if length - s < 3.0:
		return 30.0
	var a := network.sample_lane(lane_idx, s)
	var b := network.sample_lane(lane_idx, minf(s + 10.0, length))
	var ang := acos(clampf((a["tangent"] as Vector3).dot(b["tangent"] as Vector3), -1.0, 1.0))
	if ang > 0.34:
		return 6.0
	if ang > 0.16:
		return 8.2
	if ang > 0.07:
		return 11.0
	return 30.0

func _release_bridge_lock(a: Dictionary) -> void:
	var nid := str(a.get("bridge_node", ""))
	if nid != "":
		if int(_locks.get(nid, -1)) == int(a["id"]):
			_locks.erase(nid)
		a["bridge_node"] = ""
		a["bridge_lane"] = -1

func _step(dt: float) -> void:
	total_steps += 1
	time_seconds += dt
	_spawn_cooldown -= 1
	var i := agents.size() - 1
	while i >= 0:
		if i >= agents.size():
			i -= 1
			continue
		var a: Dictionary = agents[i]
		if not bool(a.get("active", true)):
			_drop_agent(i)
			i -= 1
			continue
		# 上一路口的占用锁：待车尾驶离路口中心后释放。
		if str(a.get("bridge_node", "")) != "":
			if int(a["lane"]) != int(a["bridge_lane"]) or float(a["s"]) > float(a["length"]) * 0.5 + 2.2:
				_release_bridge_lock(a)
		var lane_idx := int(a["lane"])
		var lane: Dictionary = network.lanes[lane_idx]
		var lane_len := float(lane["length"])
		var remaining := lane_len - float(a["s"])
		if not bool(a["ahead_resolved"]) and remaining <= LOOKAHEAD:
			a["next_lane"] = network.choose_next_lane(lane_idx, rng, dead_end_bias)
			a["ahead_resolved"] = true
		var nxt := int(a["next_lane"])
		var target := minf(_desired_speed(a), _curve_limit(lane_idx, float(a["s"])))
		var must_stop := false
		var stop_at_s := lane_len
		if bool(a["ahead_resolved"]):
			if nxt >= 0:
				var turn := _turn_angle(lane_idx, nxt)
				if turn > 0.95:
					target = minf(target, 4.8)
				elif turn > 0.50:
					target = minf(target, 6.4)
				elif turn > 0.22:
					target = minf(target, 8.8)
				# 交叉口互斥占用：同一节点任一时刻只允许一辆车通过。
				var node_id := str(lane["to_node"])
				if remaining <= JUNCTION_RESERVE and not network.is_dead_end_node(node_id):
					var owner := int(_locks.get(node_id, -1))
					if owner == -1 or owner == int(a["id"]):
						_locks[node_id] = int(a["id"])
					elif remaining <= 14.0:
						must_stop = true
						stop_at_s = lane_len - 0.45
			elif remaining < 16.0:
				# 断头路：减速到终点后消失。
				target = minf(target, 5.2)
		# 同车道前车距离。
		for b in agents:
			if b == a or not bool(b.get("active", true)):
				continue
			if int(b["lane"]) == lane_idx and float(b["s"]) > float(a["s"]):
				var gap := float(b["s"]) - float(a["s"]) - (float(a["length"]) + float(b["length"])) * 0.5
				var safe := 3.2 + float(a["speed"]) * 0.95
				if gap < safe:
					target = minf(target, maxf(0.0, float(b["speed"]) - (safe - gap) * 1.5))
				if gap < 2.2:
					must_stop = true
					stop_at_s = minf(stop_at_s, float(b["s"]) - (float(a["length"]) + float(b["length"])) * 0.5 - 1.2)
		# 不在无空间时堵住下一段车道起点。
		if bool(a["ahead_resolved"]) and nxt >= 0 and remaining < 15.0:
			for b in agents:
				if b == a or not bool(b.get("active", true)):
					continue
				if int(b["lane"]) == nxt and float(b["s"]) < float(a["length"]) * 0.5 + float(b["length"]) * 0.5 + 4.5:
					must_stop = true
					stop_at_s = minf(stop_at_s, lane_len - 0.6)
		if must_stop:
			var dist := maxf(stop_at_s - float(a["s"]), 0.0)
			var brake_limit := sqrt(maxf(0.0, 2.0 * 5.2 * dist))
			target = minf(target, brake_limit)
			if dist < 0.35:
				target = 0.0
		var dv := target - float(a["speed"])
		var rate := 2.9 if dv >= 0.0 else 5.8
		a["speed"] = maxf(0.0, float(a["speed"]) + clampf(dv, -rate * dt, rate * dt))
		max_speed_observed = maxf(max_speed_observed, float(a["speed"]))
		a["s"] = float(a["s"]) + float(a["speed"]) * dt
		# 到达边末端：进入下一段，或在断头路终点消失。
		if float(a["s"]) >= lane_len - 0.001:
			if bool(a["ahead_resolved"]) and nxt >= 0:
				var overshoot := float(a["s"]) - lane_len
				var old_node := str(lane["to_node"])
				var nl: Dictionary = network.lanes[nxt]
				_release_bridge_lock(a)
				a["prev_lane"] = lane_idx
				a["lane"] = nxt
				a["s"] = clampf(overshoot, 0.0, maxf(float(nl["length"]) - 0.05, 0.0))
				a["next_lane"] = -1
				a["ahead_resolved"] = false
				a["bridge_node"] = old_node
				a["bridge_lane"] = nxt
				a["speed"] = minf(float(a["speed"]), _desired_speed(a) * 0.86)
				total_lane_transitions += 1
				visited_lanes[nxt] = true
				# 进入断头路短段时下一轮再判断终点；若终点就在眼前，则直接标记待消失。
				if float(nl["length"]) - float(a["s"]) < 0.08 and network.is_dead_end_node(str(nl["to_node"])):
					a["ahead_resolved"] = true
					a["next_lane"] = -1
			elif bool(a["ahead_resolved"]) and nxt < 0:
				# 断头路终点：车辆在车道终点处立即从场景消失。
				total_despawned_dead_end += 1
				_drop_agent(i)
				i -= 1
				continue
		i -= 1
	# 保持目标车流：每 10 个物理步最多补 1 辆，避免瞬移式批量刷新。
	if agents.size() < target_count and _spawn_cooldown <= 0:
		if _spawn_agent():
			_spawn_cooldown = 10

func _drop_agent(idx: int) -> void:
	if idx < 0 or idx >= agents.size():
		return
	var a: Dictionary = agents[idx]
	var vis = a.get("visual")
	if vis != null and is_instance_valid(vis):
		(vis as Node).queue_free()
	var mid := str(a.get("model_id", ""))
	if models_used.has(mid):
		models_used[mid] = maxi(int(models_used[mid]) - 1, 0)
	agents.remove_at(idx)

# Round off the junction on the same cubic on both sides of the lane switch.
func _path_point(a: Dictionary, s: float) -> Vector3:
	var lane := int(a.lane)
	var total := float(network.lanes[lane].length)
	var after := s > total*.5
	var left := lane if after else int(a.get("prev_lane",-1))
	var right := int(a.next_lane) if after else lane
	var offset := s-total if after else s
	if left >= 0 and right >= 0:
		var span := minf(9.,.42*minf(network.lanes[left].length,network.lanes[right].length))
		if absf(offset)<span:
			var p := network.sample_lane(left,network.lanes[left].length-span)
			var q := network.sample_lane(right,span)
			var start: Vector3=p.pos
			var end: Vector3=q.pos
			var arm := span*2./3.
			return start.bezier_interpolate(start+p.tangent*arm,end-q.tangent*arm,end,.5+.5*offset/span)
	var point := network.sample_lane(lane,s)
	return point.pos + point.tangent*(s-clampf(s,0,total))

func sync_visuals(dt := 0.0) -> void:
	if network == null:
		return
	for a in agents:
		var vis := a.visual as Node3D
		if not is_instance_valid(vis):
			continue
		var half := float(vis.get_meta("wheelbase",a.length*.57))*.5
		var front := _path_point(a,a.s+half)
		var rear := _path_point(a,a.s-half)
		var center := _path_point(a,a.s)
		var dir := rear.direction_to(front)
		if dir.is_zero_approx():
			continue
		var heading := Basis.looking_at(dir,Vector3.UP)
		var target_y := (front.y+rear.y)*.5
		var angle := (center-rear).signed_angle_to(front-center,Vector3.UP)
		var steer := clampf(atan(2.*angle),-.65,.65)
		if dt>0 and a.has("last_pos"):
			var old: Vector3=a.last_pos
			var distance := old.distance_to(center)
			a.roll = fposmod(a.roll-distance/float(vis.get_meta("wheel_radius",.35)),TAU)
			heading=vis.basis.slerp(heading,1.-exp(-13.*dt))
			steer=lerpf(a.steer,steer,1.-exp(-9.*dt))
			# Critically damped suspension, follow steady slopes without a height lag.
			var err := vis.position.y-target_y
			var v: float = float(a.heave)-a.speed*dir.y
			var c := v+19.*err
			var decay := exp(-19.*dt)
			a.heave=(v-19.*c*dt)*decay+a.speed*dir.y
			target_y+=clampf((err+c*dt)*decay,-.095,.095)
		else:
			a.roll=0.
			a.heave=0.
		a.last_pos=center
		a.steer=steer
		center.y=target_y
		vis.transform=Transform3D(heading,center)
		if vis.has_meta("wheel_radius"):
			for hub in vis.get_children():
				if hub.name.begins_with("Front") or hub.name.begins_with("Rear"):
					hub.basis=Basis(Vector3.UP,steer if hub.position.z<0 else 0.)*Basis(Vector3.RIGHT,a.roll)

func get_stats() -> Dictionary:
	var gravel := 0
	for a in agents:
		if str(network.lanes[int(a["lane"])]["surface"]) == "gravel":
			gravel += 1
	return {
		"agents": agents.size(), "target": target_count, "spawned": total_spawned,
		"despawned_dead_end": total_despawned_dead_end, "lane_transitions": total_lane_transitions,
		"steps": total_steps, "visited_lanes": visited_lanes.size(),
		"lanes_total": network.lanes.size() if network != null else 0,
		"gravel_agents": gravel, "max_speed": max_speed_observed,
		"active_locks": _locks.size(), "models_used": models_used.duplicate(),
	}
