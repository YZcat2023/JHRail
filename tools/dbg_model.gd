extends SceneTree
func walk(node: Node, out: Array) -> void:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		var mi := node as MeshInstance3D
		var bb: AABB = mi.global_transform * mi.mesh.get_aabb()
		out.append({"name": String(mi.name), "path": str(mi.get_path()), "aabb": bb})
	for c in node.get_children():
		walk(c, out)
func _initialize() -> void:
	var packed = load("res://assets/models/ss1/ss1_r24.glb")
	var inst = (packed as PackedScene).instantiate() as Node3D
	get_root().add_child(inst)
	var arr: Array = []
	walk(inst, arr)
	arr.sort_custom(func(a, b): return (a["aabb"] as AABB).size.length() > (b["aabb"] as AABB).size.length())
	print("meshes=", arr.size())
	for i in mini(25, arr.size()):
		var d: Dictionary = arr[i]
		var bb: AABB = d["aabb"]
		print(i, " ", d["name"], " pos=", bb.position, " size=", bb.size, " | ", String(d["path"]).substr(String(d["path"]).length()-80))
	print("--- key nodes ---")
	for d in arr:
		var nm := String(d["name"])
		if "车壳" in nm or "司机室" in nm or "轮对" in nm or "车顶设备" in nm or "受电弓" in nm:
			var bb: AABB = d["aabb"]
			print(nm, " pos=", bb.position, " size=", bb.size)
	quit()
