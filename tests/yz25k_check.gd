extends SceneTree
func _initialize():
	var spec := VehicleRegistry.build("yz25k")
	assert(spec != null and spec.id=="yz25k")
	var tv := TrailerVisual.new()
	var car := tv._build_car(spec)
	root.add_child(car)
	assert(car.name=="YZ25K")
	assert(tv._collect_bogies(car).size()==2 and tv._collect_wheels(car).size()==4)
	for i in 3:
		var count := 0
		for m in car.find_children("LOD%d"%i,"MeshInstance3D",true,false):
			count += m.mesh.get_faces().size()/3
		print("yz25k ",i," ",count)
	car.free()
	tv.free()
	print("PASS")
	quit()
