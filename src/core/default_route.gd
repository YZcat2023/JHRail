extends RefCounted
## 溪河单线，东行。西埠街区与石岙站在南侧，柳塘站背靠北岸村落。
const Regional = preload("res://plugins/old_station/regional.gd")
const Kit = preload("res://plugins/old_station/kit.gd")

static func reserved(x: float,z: float) -> bool:
	return minf(absf(x),absf(absf(x)-1320)) < 67 and absf(z) <= 21

static func part(root: Node3D,mesh: Mesh,pos: Vector3,reach := 0.0) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = pos
	node.visibility_range_end = reach
	node.visibility_range_end_margin = 0
	root.add_child(node)
	return node

static func stations(root: Node3D,track: TrackPath) -> Array:
	var out := []
	var deck := Kit.new().build("deck")
	var hut := Kit.new().build("hut")
	var names := JHCatalog.station_names("default")
	for i in names.size():
		var st := Node3D.new()
		st.name = names[i]
		var s := float(JHCatalog.station_progress("default")[i])*track.length
		var frame := track.sample_transform(s)
		st.position = frame.origin - Vector3.UP*TrackPath.BASE_Y
		st.rotation.y = atan2(frame.basis.z.z,-frame.basis.z.x) + (0.0 if i==1 else PI)
		root.add_child(st)
		out.append({"name":names[i],"s":s})
		var n := 12 if i==1 else 18
		var plinth := BoxMesh.new()
		plinth.size = Vector3(n*6,0.76,5.92)
		var concrete := StandardMaterial3D.new()
		concrete.albedo_color = Color("928e82")
		plinth.material = concrete
		part(st,plinth,Vector3(0,0.37,-5.55))
		for j in n: part(st,deck,Vector3((j-(n-1)*0.5)*6,0.76,-5.55),175)
		var hall := Regional.new().build(["gallery","flat","mountain"][i],{"name":names[i],"banner":"西 埠 站"})
		part(st,hall,Vector3(0,0,-13))
		part(st,hut,Vector3(28,0,-13),270)
		if i==0: part(st,Regional.new().build("radio"),Vector3(-35,0,-12),320)
		for x in [-25,25]:
			var board := Label3D.new()
			board.text = names[i]
			board.outline_size = 12
			board.modulate = Color("faf7df")
			board.outline_modulate = Color("153348")
			board.pixel_size = 0.014
			board.font_size = 53
			board.position = Vector3(x,2.9,-8.0)
			board.visibility_range_end = 110
			st.add_child(board)
	return out

