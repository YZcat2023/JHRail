extends SceneTree
func walk(node: Node, acc: Transform3D, out: Array) -> void:
	var my := acc
	if node is Node3D:
		my = acc * (node as Node3D).transform
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		var bb: AABB = my * mi.mesh.get_aabb()
		out.append({"name": String(mi.name), "aabb": bb})
	for c in node.get_children():
		walk(c, my, out)
func _initialize() -> void:
	var packed = load("res://assets/models/ss1/ss1_r24.glb")
	var inst = (packed as PackedScene).instantiate() as Node3D
	var arr: Array = []
	walk(inst, Transform3D.IDENTITY, arr)
	# main hull bounds from the named skin
	for d in arr:
		if String(d["name"]).begins_with("SS1 | 连续外蒙皮"):
			print("HULL ", d["aabb"])
	var text := ""
	for d in arr:
		var b: AABB = d["aabb"]
		text += "%s\t%s\t%s\n" % [d["name"], str(b.position), str(b.size)]
	var f := FileAccess.open("res://tools/ss1_mesh_dump.tsv", FileAccess.WRITE)
	f.store_string(text)
	f.close()
	# outliers relative to body envelope x[-66,66] y[-6,26] z[-11,11]
	var out_count := 0
	for d in arr:
		var b: AABB = d["aabb"]
		var lo := b.position; var hi := b.position + b.size
		if lo.x < -67.0 or hi.x > 67.0 or lo.y < -6.5 or hi.y > 27.5 or lo.z < -12.0 or hi.z > 12.0:
			out_count += 1
			print("OUT ", d["name"], " pos=", b.position, " size=", b.size)
	print("outliers=", out_count, " total=", arr.size())
	# non-mesh node classes
	var seen := {}
	for c in inst.get_children():
		seen[c.get_class()] = int(seen.get(c.get_class(), 0)) + 1
	print(seen)
	quit()
