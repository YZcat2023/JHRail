extends SceneTree

func _initialize() -> void:
	call_deferred("_check")

func _check() -> void:
	var spec := VehicleRegistry.build("yz25g_zy")
	assert(spec!=null and spec.variant_of=="yz25g" and is_equal_approx(spec.max_speed_kmh(),120.))
	assert(spec.model_path.ends_with("yz25g_zy.tscn"))
	var plug = load(VehicleRegistry.build("yz25g").model_path).instantiate()
	var zy = load(spec.model_path).instantiate()
	root.add_child(plug)
	root.add_child(zy)
	var manager := JHRailPluginManagerWindow.new()
	var found := false
	for entry in manager._collect_entries():
		if entry.dir==spec.manifest_path.get_base_dir():
			print("Manager: ",entry.name)
			found = entry.enabled and entry.name.contains("ZY")
	assert(found)
	manager.free()
	for c in [plug,zy]:
		assert(c.is_g and c.leaves.size()==4 and c.hoses.size()==2)
		c.set_sun_height(-.1)
		assert(c.night and c.cabin_lights[0].visible)
		c.set_sun_height(.5)
		assert(not c.night)
		var previous := 100000000
		for i in 3:
			var path := "Exterior/LOD%d"%i
			var m:Mesh = c.get_node(path).mesh
			assert(plug.get_node(path).mesh!=zy.get_node(path).mesh)
			var total := 0
			for k in m.get_surface_count():
				total+=maxi(m.surface_get_array_index_len(k),m.surface_get_array_len(k))/3
			assert(total<previous)
			previous=total
			print(c.name," LOD ",i,": ",total)
			for key in c.leaves:
				var leaf_path := "LOD%d"%i
				var mesh:Mesh = c.leaves[key].get_node(leaf_path).mesh
				assert(plug.leaves[key].get_node(leaf_path).mesh!=zy.leaves[key].get_node(leaf_path).mesh)
				assert((mesh.get_aabb().position.y>1.28)==(c==zy))
		for side: int in [-1,1]:
			c.set_doors(side,true)
			c.advance_doors(3.)
			for end: int in [-1,1]:
				var leaf:Node3D=c.leaves[Vector2i(side,end)]
				if c==zy:
					assert(absf(leaf.rotation.y)>1.5 and absf(leaf.position.z)>12.5)
				else:
					assert(absf(leaf.position.z)>.93 and is_zero_approx(leaf.rotation.y))
				assert(is_zero_approx(c.leaves[Vector2i(-side,end)].rotation.y))
			c.set_doors(side,false)
			c.advance_doors(3.)
			assert(is_zero_approx(c.leaves[Vector2i(side,1)].rotation.y))
	plug.free()
	zy.free()
	print("PASS G ZY")
	quit()
