extends SceneTree
const Factory = preload("res://assets/yz22_rebuilt/factory.gd")

func _initialize() -> void:
	call_deferred("check")

func check() -> void:
	for ac in [false,true]:
		var car=Factory.create({"ac":ac,"paint":0,"serial":337945,"order":6})
		root.add_child(car)
		for stage in ["Near","Medium","Far"]:
			var shell: MeshInstance3D = car.get_node(stage).find_child("Body",true,false)
			var silver := false
			for i in shell.mesh.get_surface_count():
				var paint := shell.get_active_material(i) as StandardMaterial3D
				if not paint or not paint.resource_name.begins_with("Window aluminium"): continue
				assert(paint.cull_mode==BaseMaterial3D.CULL_BACK)
				silver=true
			if not silver:
				for j in shell.mesh.get_surface_count(): print("SURF ", shell.mesh.surface_get_material(j).resource_name)
			assert(silver,"Reimport the six 22-series GLBs before running the window test")
		var previous: Texture2D
		for number in ["337945","303138","426080"]:
			car.set_body_info({"number":number,"order":6},{"bureau":"京局京段"})
			var marks: Node3D=car.markings_root
			var labels := marks.find_children("CarNumber*","MeshInstance3D",false,false)
			var orders := marks.find_children("Order*","MeshInstance3D",false,false)
			assert(labels.size()==4 and orders.size()==4)
			var atlas: Texture2D=labels[0].mesh.material.albedo_texture
			assert(atlas!=previous and not atlas.get_image().is_invisible())
			previous=atlas
			var corners := {}
			for label in labels:
				assert(label.mesh.material.albedo_texture==atlas)
				assert(label.position.y>1.48 and label.position.y<1.73)
				assert(absf(label.position.z)>8.5 and absf(label.position.z)<10.)
				assert(label.basis.z.x*label.position.x>0.)
				corners[Vector2(signf(label.position.x),signf(label.position.z))]=true
			assert(corners.size()==4)
			for order in orders: assert(order.position.y>3.16)
			assert(marks.find_children("EndSpeed*","MeshInstance3D",false,false).is_empty())
			assert(marks.find_children("Proof*","MeshInstance3D",false,false).size()==2)
		car.free()
	print("PASS 22 series: both skins, three LODs and four editable serials")
	quit()
