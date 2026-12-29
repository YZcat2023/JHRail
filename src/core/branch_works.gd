extends RefCounted
## Profile the ungraded surface, not the bed left by an earlier edit.
var bridge_drop := 5.0
var portal_kind := "auto"
const STEP := 2.0
const HALF_DECK := 3.1
var tunnels := []
var bridges := []
var slopes := []
var sections := []
var _batches := {}

func analyse(line: TrackPath,field: TerrainField) -> void:
	var count := maxi(1,ceili(line.length/STEP))
	var start := 0.0
	var mode := ""
	for k in count+1:
		var s := line.length*k/count
		var kind := ""
		if k<count:
			var fr := line.sample_transform(line.length*(k+0.5)/count)
			var gap := INF
			var max_gap := -INF
			for offset: float in [-3.5,0.0,3.5]:
				var p := fr.origin+fr.basis.x*offset
				var height := field.ungraded_height(p.x,p.z)-fr.origin.y
				gap = minf(gap,height)
				max_gap = maxf(max_gap,height)
			if gap>=field.tunnel_trigger_m and s>=6 and s<line.length-6:
				kind = "tunnel"
			elif max_gap < -bridge_drop:
				kind = "bridge"
			elif max_gap>1.5 or gap < -2.5:
				kind = "slope"
		if kind==mode: continue
		var run := {"s0":start,"s1":s,"length":s-start}
		if mode=="tunnel" and s-start>=TerrainField.TUNNEL_MIN_LENGTH:
			tunnels.append(run)
		elif mode=="bridge" and s-start>=12:
			bridges.append(run)
		elif not mode.is_empty():
			slopes.append(run)
		start = s
		mode = kind
	var path := PackedVector3Array()
	for k in count+1:
		var s := line.length*k/count
		path.append(line.sample_transform(s).origin)
		if k==count: break
		var span_mode := 0
		for tunnel in tunnels:
			if s>=tunnel.s0 and s<tunnel.s1: span_mode = 1
		for bridge in bridges:
			if s>=bridge.s0 and s<bridge.s1: span_mode = 2
		sections.append(span_mode)
	sections.push_front(path)

func _beam(a: Vector3,b: Vector3,width: float,height: float,kind: String) -> void:
	var delta := b-a
	if delta.length()<0.001: return
	var basis := Basis.looking_at(delta.normalized(),Vector3.FORWARD if absf(delta.normalized().y)>0.99 else Vector3.UP)
	_batches.get_or_add(kind,[]).append(Transform3D(basis*Basis.from_scale(Vector3(width,height,delta.length()+0.025)),(a+b)*0.5))

func build(root: Node,line: TrackPath,field: TerrainField,preview := false) -> void:
	if not tunnels.is_empty():
		var profile := TerrainField.new()
		profile.tunnel_spans = tunnels
		root.add_child(TunnelGenerator.build(line,profile,{"plaque_text":"铁路隧道","portal_kind":portal_kind}).root)
	for span in bridges:
		var count := ceili(span.length/3.0)
		for k in count:
			var a := line.sample_transform(lerpf(span.s0,span.s1,float(k)/count))
			var b := line.sample_transform(lerpf(span.s0,span.s1,float(k+1)/count))
			_beam(a.origin-Vector3.UP*0.98,b.origin-Vector3.UP*0.98,HALF_DECK*2,0.54,"Deck")
			for side: float in [-1,1]:
				var x := side*(HALF_DECK-0.14)
				var l := a.origin+a.basis.x*x
				var r := b.origin+b.basis.x*x
				_beam(l-Vector3.UP*0.65,r-Vector3.UP*0.65,0.27,0.4,"Deck")
				_beam(l-Vector3.UP*0.47,l+Vector3.UP*0.5,0.075,0.075,"Rail")
				_beam(l+Vector3.UP*0.5,r+Vector3.UP*0.5,0.085,0.085,"Rail")
				_beam(l-Vector3.UP*0.02,r-Vector3.UP*0.02,0.055,0.055,"Rail")
		var bays := ceili(span.length/18.0)
		for k in bays+1:
			var fr := line.sample_transform(lerpf(span.s0,span.s1,float(k)/bays))
			var top := fr.origin-Vector3.UP*1.48
			var bottom := Vector3(top.x,-9.0 if preview else field.ungraded_height(top.x,top.z)-0.65,top.z)
			if bottom.y>=top.y: continue
			_beam(bottom,top,3.2,2.1,"Pier")
			_beam(top-fr.basis.x*2.9,top+fr.basis.x*2.9,2.65,0.62,"Deck")
	for span in slopes:
		var count := maxi(1,ceili(span.length/4.0))
		for i in count:
			for side: float in [-1,1]:
				var last := Vector3.ZERO
				for k in 2:
					var frame := line.sample_transform(lerpf(span.s0,span.s1,float(i+k)/count))
					var toe := frame.origin+frame.basis.x*side*8.7
					var rim := frame.origin+frame.basis.x*side*18.5
					toe.y = field.mesh_height_at(toe.x,toe.z)+0.08
					rim.y = field.mesh_height_at(rim.x,rim.z)+0.08
					if absf(toe.y-rim.y)<1.2: continue
					var prev := toe
					for j in range(1,6):
						var pt := toe.lerp(rim,j/5.0)
						pt.y = field.mesh_height_at(pt.x,pt.z)+0.08
						if k==0: _beam(prev,pt,0.22,0.20,"Slope")
						prev = pt
					if k==0: last = toe
					elif last!=Vector3.ZERO: _beam(last,toe,0.32,0.26,"Slope")
	for kind in _batches:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		var unit := BoxMesh.new()
		unit.size = Vector3.ONE
		batch.mesh = unit
		batch.instance_count = _batches[kind].size()
		for i in batch.instance_count:
			batch.set_instance_transform(i,_batches[kind][i])
		var node := MultiMeshInstance3D.new()
		node.name = kind
		node.multimesh = batch
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("495554") if kind=="Rail" else Color("918f84")
		mat.roughness = 0.91
		node.material_override = mat
		root.add_child(node)
	_batches.clear()
