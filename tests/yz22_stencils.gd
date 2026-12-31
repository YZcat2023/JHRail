extends SceneTree
const Factory = preload("res://assets/yz22_rebuilt/factory.gd")

func _initialize() -> void:
	call_deferred("check")

# Check the rendered ink, not just the centres of the transparent quads.
func check_ink(marks: Node3D) -> void:
	for title in ["Model","CarNumber","Class"]:
		var label: MeshInstance3D = marks.get_node(title)
		var img: Image = label.mesh.material.albedo_texture.get_image()
		var cells := 6 if title=="CarNumber" else 1
		var width := img.get_width()/cells
		var height: float = label.mesh.size.y*label.scale.y
		if title=="Class":
			# Source ink is 233 units tall on a 672-unit wide canvas.
			assert(absf(label.mesh.size.x/(height*.92)-672./233.)<.002)
		for i in cells:
			var cell := img.get_region(Rect2(i*width,0,width,img.get_height()))
			var ink := cell.get_used_rect()
			var top := label.position.y+height*(.5-float(ink.position.y)/img.get_height())
			var bottom := label.position.y+height*(.5-float(ink.end.y)/img.get_height())
			assert(absf(top-1.673)<.002 and absf(bottom-1.535)<.002, "%s %d: %f %f"%[title,i,top,bottom])
	for title in ["Emblem","Bureau","Proof","Inspection","EndIndex"]:
		var labels := marks.find_children(title+"*","MeshInstance3D",false,false)
		assert(labels.size()==2)
		for label in labels:
			var img: Image = label.mesh.material.albedo_texture.get_image()
			var found := false
			for y in img.get_height():
				for x in img.get_width():
					var pixel := img.get_pixel(x,y)
					if pixel.a<.95: continue
					assert(pixel.r>.90 and pixel.g>.77 and pixel.b<.60, title)
					found=true
					break
				if found: break
			assert(found)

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
			assert(silver,"Reimport the six 22-series GLBs before running the window test")
		var previous: Texture2D
		for number in ["337945","303138","426080","412678"]:
			car.set_body_info({"number":number,"order":6},{"bureau":"京局京段"})
			var marks: Node3D=car.markings_root
			check_ink(marks)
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
		var raised: Array = car.markings_root.find_children("DirectionBoard*","MeshInstance3D",false,false)
		assert(raised.size()==2)
		var old: Texture2D = raised[0].mesh.material.albedo_texture
		assert(car.markings_root.find_children("BoardFrame*","MeshInstance3D",false,false).size()==2)
		for panel in raised:
			assert(panel.position.x*panel.basis.z.x>1.561)
			assert(panel.position.y+panel.mesh.size.y*.5<2.074)
			assert(is_zero_approx(panel.position.z))
		car.set_body_info({"number":"337945","order":6},{"origin":"天津","dest":"南京","train":"K33","mount":"flat"})
		var flat: Array = car.markings_root.find_children("DirectionBoard*","MeshInstance3D",false,false)
		assert(flat.size()==2 and flat[0].mesh.material.albedo_texture!=old)
		assert(car.markings_root.find_children("BoardFrame*","MeshInstance3D",false,false).is_empty())
		assert(flat[0].mesh==flat[1].mesh)
		car.free()
	print("PASS 22 series: both skins, three LODs and four editable serials")
	quit()
