extends SceneTree

func _initialize():
	run.call_deferred()

func run():
	var bank = load("res://assets/treegen_library.res")
	var forms: Dictionary = bank.get_meta("forms")
	var models: Dictionary = bank.get_meta("models")
	assert(forms.size()==30)
	for suffix in ["","_pc"]:
		var data: Dictionary = load("res://assets/mobile_routes/xihe"+suffix+".res").get_meta("route")
		var counts := {}
		var totals := {"grass":0,"shrub":0,"tree":0}
		for c in data.chunks.values():
			var scene = c.scene.instantiate()
			for node in scene.get_children():
				if not node.has_meta("tg_level"): continue
				var level: int = node.get_meta("tg_level")
				var id := String(node.get_meta("tg_id",String(node.name).trim_prefix("MM_").trim_suffix("_LOD"+str(level))))
				if forms[id] != "grass":
					assert(node.has_meta("tg_indices"),id)
					var center: Vector3 = node.custom_aabb.get_center()
					for i in node.multimesh.instance_count:
						var pos: Vector3 = node.multimesh.get_instance_transform(i).origin
						assert(center.distance_to(pos) < (24.0 if forms[id]=="tree" else 16.0),id)
				assert(forms.has(id),id)
				if not counts.has(id): counts[id]=[0,0,0]
				var mm: MultiMesh = node.multimesh
				assert(mm.instance_count>0 and mm.mesh.get_aabb().size.y>0.05)
				assert(mm.get_instance_transform(0).basis.determinant()>0.01)
				counts[id][level]+=mm.instance_count
				if level==0: totals[forms[id]]+=mm.instance_count
			scene.free()
		print("ROUTE ",suffix,totals," species=",counts.size())
		for id in forms:
			assert(counts.has(id),id)
			assert(counts[id][0]==counts[id][1] and counts[id][1]==counts[id][2],id)
	var cam := Camera3D.new()
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	root.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees=Vector3(-45,-35,0)
	root.add_child(sun)
	var instance := MeshInstance3D.new()
	root.add_child(instance)
	root.transparent_bg=true
	for id in models:
		var pixels := []
		for mesh in models[id]:
			instance.mesh=mesh
			var box: AABB=mesh.get_aabb()
			cam.position=box.get_center()+Vector3(0,0,30)
			cam.size=box.size.length()
			await RenderingServer.frame_post_draw
			var img:=root.get_texture().get_image()
			var count:=0
			for y in range(0,img.get_height(),2):
				for x in range(0,img.get_width(),2):
					if img.get_pixel(x,y).a>0.5: count+=1
			pixels.append(count)
		print("PIX ",id,pixels)
		assert(pixels.min()>5,id)
	print("PASS 90")
	quit()

