extends Node3D
## 青岭复线。两股道共享同一里程基准；返向轨以反向局部里程采样。
const Kit = preload("res://plugins/old_station/kit.gd")
const Regional = preload("res://plugins/old_station/regional.gd")
const Fence = preload("res://src/core/fence.gd")
const DELAY := 120.0
const CRUISE := 13.0
const RAMP := 20.0
var line: TrackPath
var opts: Dictionary
var result: Dictionary
var blocks := {}
var elapsed := -1.0
var ai_s := 0.0
var other: TrainNode
var reverse_line: Section
var down_signals := SignalSystem.new()
var stats := {"masts":0,"sleepers":0,"fence_posts":0}

class Section extends TrackPath:
	var source: TrackPath
	var start: float
	var reverse: bool
	func _init(t: TrackPath,a: float,b: float,rev: bool):
		source = t
		start = b if rev else a
		length = b-a
		reverse = rev
		curve.closed = false
		ballast_radius.resize(ceili(length/4))
		ballast_radius.fill(t.ballast_radius_at(a))
	func sample_transform(u: float) -> Transform3D:
		if not reverse: return source.sample_transform(start+u)
		var s := clampf(start-u,0,source.length)
		var fr := source.sample_transform(s)
		var p := fr.origin - Vector3(fr.basis.x.x,0,fr.basis.x.z).normalized()*source.line_offset(s)
		p.y = fr.origin.y
		var a := source.point_at(s-1,-source.line_offset(s-1))
		var b := source.point_at(s+1,-source.line_offset(s+1))
		var dir := Vector3(a.x-b.x,0,a.z-b.z).normalized()
		return Transform3D(Basis.looking_at(dir,Vector3.UP),p)
	func ballast_radius_at(u: float) -> float:
		return source.ballast_radius_at(start-u if reverse else start+u)

func init_line(t: TrackPath, options: Dictionary) -> void:
	name = "Track"
	line = t
	opts = options
	reverse_line = Section.new(t,0,t.length,true)
	add_child(down_signals)
	down_signals.setup(reverse_line)
	result = {"root":self,"stream":self,"stats":stats, "stations":[
		{"name":"禾川站", "s":line.length * 0.03},
		{"name":"青岭站", "s":line.length * 0.97},
	]}
	restart()

func restart() -> void:
	elapsed = -1
	ai_s = line.length*0.97
	stream(line.length*0.03)

func advance(sim: TrainSim, dt: float) -> void:
	if elapsed < 0 and sim.v > 0.05: elapsed = 0
	if elapsed >= 0: elapsed += dt
	var t := maxf(0,elapsed-DELAY)
	var run := line.length*0.94
	var duration := run/CRUISE+RAMP
	var remain := maxf(0,duration-t)
	var d := CRUISE*(t-RAMP/2)
	if t < RAMP: d = CRUISE*t*t/(2*RAMP)
	if remain < RAMP: d = run-CRUISE*remain*remain/(2*RAMP)
	ai_s = line.length*0.97-d
	down_signals.refresh_occupancy(line.length-ai_s,TrainNode.TARGET_LOCO_LENGTH)
	stream(sim.s)

func stream(s: float) -> void:
	var wanted := line.live_blocks(s)
	for k in blocks.keys():
		if wanted.has(k): continue
		var old: Node3D = blocks[k]
		for key in stats: stats[key] -= int(old.get_meta(key))
		remove_child(old)
		old.queue_free()
		blocks.erase(k)
	for k in wanted:
		if not blocks.has(k): _load(k)
	var active := wanted.has(clampi(floori(ai_s*6/line.length),0,5))
	if active and other == null and is_inside_tree():
		other = TrainNode.new()
		other.name = "DownSS1"
		add_child(other)
		other.setup(TrainSim.new(Consist.single_ss1("单5701")),reverse_line)
	elif not active and other != null:
		remove_child(other)
		other.queue_free()
		other = null
	if other != null:
		other.sim.s = line.length-ai_s
		other.sim.v = CRUISE*clampf(minf(elapsed-DELAY,line.length*0.94/CRUISE+RAMP-elapsed+DELAY)/RAMP,0,1)
		other.sync_to_track()

func _load(k: int) -> void:
	var root := Node3D.new()
	root.name = "Section%d" % k
	blocks[k] = root
	add_child(root)
	for key in stats: root.set_meta(key,0)
	var a := line.length*k/6.0
	var b := line.length*(k+1)/6.0
	for rev in [false,true]:
		var part := Section.new(line,a,b,rev)
		var local := opts.duplicate(true)
		var skips := []
		for sp in opts.get("tunnel_spans",[]):
			if sp.s1 <= a or sp.s0 >= b: continue
			skips.append({"s0":b-sp.s1 if rev else sp.s0-a,"s1":b-sp.s0 if rev else sp.s1-a,"length":sp.length})
		local.tunnel_spans = skips
		var gaps := []
		if k == 0 or k == 5:
			var center := line.length*(0.03 if k==0 else 0.97)-a
			if rev: center = part.length-center
			gaps.append(Vector2(center-46,center+46))
		if k == 2:
			var bridge := line.length*0.5-498.5-a
			if rev: bridge = part.length-bridge
			gaps.append(Vector2(bridge-52,bridge+52))
		var allowed := TrackBuilder._subtract_spans([Vector2(0,part.length)],gaps,part.length)
		if k in [0,5]:
			var mid: float = (gaps[0].x+gaps[0].y)*0.5
			var location := part.sample_transform(mid).origin
			_box(root,Vector3(location.x,6.77,location.z),Vector3(92.2,0.03,0.03),"363532")
			_box(root,Vector3(location.x,8.19,location.z),Vector3(92.2,0.035,0.035),"393837")
			for dx in [-40,-20,0,20,40]:
				_box(root,Vector3(location.x+dx,7.48,location.z),Vector3(0.022,1.42,0.022),"413f38")
		local.accessories = {"catenary":{"enabled":true,"spans":allowed}}
		if result.has("materials"): local.shared_finish = result.materials
		var built := TrackBuilder.build(part,local)
		root.add_child(built.root)
		if not result.has("materials"): result.materials = built.materials
		if not skips.is_empty():
			var f := TerrainField.new()
			f.tunnel_spans = skips
			var bore := TunnelGenerator.build(part,f,{"plaque_text":"北岭隧道"})
			root.add_child(bore.root)
			gaps.append(Vector2(skips[0].s0-12,skips[0].s1+12))
		var fence := Fence.new()
		fence.outer_only = true
		fence.fixed_style = 4 if k in [0,5] else 2
		var spans := TrackBuilder._subtract_spans([Vector2(0,part.length)],gaps,part.length)
		built.stats.fence_posts = fence.build(built.root,part,spans,StandardMaterial3D.new(),StandardMaterial3D.new())
		built.stats.fence_posts = int(built.stats.fence_posts/2)
		for key in stats:
			var n := int(built.stats[key])
			stats[key] += n
			root.set_meta(key,int(root.get_meta(key))+n)
	if k == 0 or k == 5: _station(root,k==5)
	if k == 2: _bridge(root)

func _prop(parent: Node3D,mesh: Mesh,at: Vector3) -> MeshInstance3D:
	var obj := MeshInstance3D.new()
	obj.mesh = mesh
	obj.position = at
	parent.add_child(obj)
	return obj

func _box(parent: Node3D,at: Vector3,extent: Vector3,color: String) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = extent
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(color)
	mesh.material = mat
	return _prop(parent,mesh,at)

func _station(root: Node3D, end: bool) -> void:
	var st := Node3D.new()
	var station: Dictionary = result.stations[1 if end else 0]
	st.name = station.name
	var frame := line.sample_transform(station.s)
	st.position = frame.origin - Vector3.UP*TrackPath.BASE_Y
	st.rotation.y = 0 if end else PI
	root.add_child(st)
	var deck: Mesh = Kit.new().build("deck")
	for side in 2:
		var z := -5.4 if side==0 else 11.8
		_box(st,Vector3(0,0.32,z),Vector3(84,0.64,5.92),"736e62")
		for j in 14:
			_prop(st,deck,Vector3((j-6.5)*6,0.775,z))
	var hall := "mountain" if end else "gallery"
	_box(st,Vector3(0,0.635,-12.3),Vector3(19 if end else 27,1.27,8),"978375")
	_prop(st,Regional.new().build(hall,{"name":str(st.name),"banner":"禾 川 站"}),Vector3(0,1.27,-12.3))
	_prop(st,Regional.new().build("radio" if end else "flat"),Vector3(-29,0,-16))
	_prop(st,Kit.new().build("hut"),Vector3(31,0,-12))
	_box(st,Vector3(0,0.04,-23),Vector3(83,0.08,10),"ada89c")
	# 流式站房绕过 SceneryGenerator；只登记本区块，随站房出树自动移除。
	for part in st.get_children():
		if not part is MeshInstance3D:
			continue
		for surface in part.mesh.get_surface_count():
			var mat: Material = part.get_active_material(surface)
			if mat is StandardMaterial3D and not mat.emission_enabled and mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
				PropMeshFactory.register_building_surface(mat)
				PropMeshFactory.attach_surface_wet_after(mat, part.mesh == deck)
		if part.mesh.has_meta("rain_eaves"):
			part.add_to_group("rain_eaves")
		if part.mesh == deck or part.mesh.has_meta("rain_eaves"):
			part.add_to_group("rain_receivers")
	for x in [-24,24]:
		var post := Label3D.new()
		post.text = st.name
		post.font_size = 80
		post.pixel_size = 0.009
		post.position = Vector3(x,3.48,14.1)
		post.rotation.y = PI
		st.add_child(post)
		_box(st,Vector3(x,3.48,14.14),Vector3(3.5,1.18,0.055),"214d65")
		for dx in [-1.35,1.35]:
			_box(st,Vector3(x+dx,2.15,14.14),Vector3(0.07,1.8,0.07),"757876")

func _bridge(root: Node3D) -> void:
	var br := Node3D.new()
	br.name = "禾水双线大桥"
	br.position.z = -116.8
	root.add_child(br)
	_box(br,Vector3(0,-3,0),Vector3(86,0.12,175),"427678")
	_box(br,Vector3(0,-0.73,0),Vector3(104,1.44,15.2),"737979")
	for x in [-48,0,48]:
		_box(br,Vector3(x,-5,0),Vector3(3.6,7.5,14.8),"897e70")
		_box(br,Vector3(x,-1.78,0),Vector3(4.7,0.86,15.4),"aba492")
	for z in [-7.4,7.4]:
		for y in [0.24,8.8]:
			_box(br,Vector3(0,y,z),Vector3(104,0.44,0.48),"35504e")
		for j in 13:
			var x := -48+j*8
			var diag := _box(br,Vector3(x,4.52,z),Vector3(11.72,0.35,0.32),"4d6862")
			diag.rotation.z = 0.819 if j%2==0 else -0.819
	for j in 14:
		var x := -52+j*8
		_box(br,Vector3(x,8.8,0),Vector3(0.38,0.4,15.2),"354f4a")
		for z in [-7.4,7.4]:
			_box(br,Vector3(x,4.5,z),Vector3(0.32,8.6,0.32),"385650")
	for z in [-3.2,3.2]:
		_box(br,Vector3(0,6.77,z),Vector3(106,0.035,0.035),"292929")

# Keep the running train and the opposite train alive. A block's bounds
# depend on total chainage, so compare its sampled frames before reuse.
func edit_line(options: Dictionary, prior_frames: Dictionary) -> void:
	opts = options
	reverse_line.start = line.length
	reverse_line.length = line.length
	ai_s = clampf(ai_s,0.0,line.length)
	result.stations[0].s = line.length*0.03
	result.stations[1].s = line.length*0.97
	down_signals.reset_for_track(reverse_line)
	for k in blocks.keys():
		if prior_frames.get(k,[]) == block_frames(k):
			continue
		var old: Node3D = blocks[k]
		for key in stats:
			stats[key] -= int(old.get_meta(key))
		remove_child(old)
		old.queue_free()
		blocks.erase(k)
		_load(k)

func block_frames(k: int) -> Array:
	var frames := []
	for i in 129:
		var s := line.length*(k+i/128.0)/6.0
		var frame := line.sample_transform(s)
		frames.append(frame.origin.snapped(Vector3.ONE*0.001))
		frames.append(snappedf(line.line_offset(s),0.001))
	return frames
