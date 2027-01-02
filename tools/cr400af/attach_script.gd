extends SceneTree
func _initialize():
 var scene=load("res://plugins/vehicles/cr400af/lod0_bogie.scn") as PackedScene
 var root=scene.instantiate()
 root.set_script(load("res://plugins/vehicles/cr400af/cr400af.gd"))
 var packed=PackedScene.new(); var e=packed.pack(root)
 if e==OK: e=ResourceSaver.save(packed,"res://plugins/vehicles/cr400af/lod0_bogie.scn",ResourceSaver.FLAG_COMPRESS)
 print("attached CR400AF SVG material controller; save=",e)
 root.free(); quit(0 if e==OK else 1)
