extends SceneTree
func _initialize():
 var spec=VehicleRegistry.build("cr400af")
 assert(spec!=null and not spec.used_fallback)
 print("profile=",spec.raw.get("body_info",{})," model=",spec.model_path)
 var scene=load(spec.model_path) as PackedScene
 assert(scene!=null)
 var car=scene.instantiate() as Node3D
 root.add_child(car)
 await process_frame
 print("script=",car.get_script().resource_path if car.get_script() else "none")
 print("svg surfaces=",car.find_children("SVG_*","MeshInstance3D",true,false).size())
 car.set_body_info({"number":"0216"},{})
 print("body info applied=",car.has_method("set_body_info"))
 for n:MeshInstance3D in car.find_children("SVG_*","MeshInstance3D",true,false):
  print(n.name," surfaces=",n.mesh.get_surface_count()," texture=",n.get_active_material(0).albedo_texture!=null if n.mesh.get_surface_count()>0 else false)
 quit()
