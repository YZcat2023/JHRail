extends SceneTree
const SRC := "res://plugins/vehicles/cr400af/lod0.scn"
const OUT := "res://plugins/vehicles/cr400af/lod0_bogie.scn"

func mat(name:String, color:Color, rough:=0.65, metal:=0.0) -> StandardMaterial3D:
 var m:=StandardMaterial3D.new()
 m.resource_name=name
 m.albedo_color=color
 m.roughness=rough
 m.metallic=metal
 return m

func box(parent:Node3D, name:String, size:Vector3, pos:Vector3, material:Material) -> MeshInstance3D:
 var mi:=MeshInstance3D.new()
 mi.name=name
 var mesh:=BoxMesh.new()
 mesh.size=size
 mi.mesh=mesh
 mi.position=pos
 mi.material_override=material
 parent.add_child(mi)
 return mi

func cyl(parent:Node3D, name:String, radius:float, height:float, pos:Vector3, material:Material, sides:=16) -> MeshInstance3D:
 var mi:=MeshInstance3D.new()
 mi.name=name
 var mesh:=CylinderMesh.new()
 mesh.top_radius=radius
 mesh.bottom_radius=radius
 mesh.height=height
 mesh.radial_segments=sides
 mesh.rings=1
 mi.mesh=mesh
 mi.position=pos
 mi.material_override=material
 parent.add_child(mi)
 return mi

func cyl_between(parent:Node3D, name:String, a:Vector3, b:Vector3, radius:float, material:Material, sides:=12) -> MeshInstance3D:
 var d:=b-a
 var mi:=cyl(parent,name,radius,d.length(),(a+b)*.5,material,sides)
 mi.quaternion=Quaternion(Vector3.UP,d.normalized())
 return mi

func add_bogie_detail(b:Node3D, tag:String) -> void:
 if b.find_child("CR400AF_BogieDetail",false,false)!=null:
  return
 var root:=Node3D.new()
 root.name="CR400AF_BogieDetail"
 b.add_child(root)
 var frame:=mat("CR400AF bogie frame",Color("6f7477"),.48,.28)
 var dark:=mat("CR400AF bogie rubber",Color("1e2427"),.9,.02)
 var steel:=mat("CR400AF bogie steel",Color("b8b8b1"),.32,.72)
 var white:=mat("CR400AF bogie actuator",Color("d5d5d0"),.30,.22)
 var hose:=mat("CR400AF bogie hose",Color("302d2a"),.74,.05)
 # Primary bolster / transverse beam visible above the axle boxes.
 box(root,"BolsterBeam",Vector3(2.24,.24,.42),Vector3(0,.72,0),frame)
 box(root,"BolsterCap",Vector3(1.42,.12,.52),Vector3(0,.88,0),steel)
 # Two vertical secondary air springs.
 for side in [-1,1]:
  var x:=float(side)*.57
  cyl(root,"AirSpring_%s"%side,.205,.26,Vector3(x,.98,0),dark,20)
  cyl(root,"AirSpringMetal_%s"%side,.158,.20,Vector3(x,1.10,0),steel,20)
  box(root,"SpringSeat_%s"%side,Vector3(.48,.08,.48),Vector3(x,.82,0),white)
 # Diagonal dampers and the central actuator/guide, seen in the reference.
 for side in [-1,1]:
  var x:=float(side)
  cyl_between(root,"Damper_%s"%side,Vector3(x*.98,.28,-.78),Vector3(x*.60,.88,-.08),.075,white,14)
  cyl_between(root,"DamperRear_%s"%side,Vector3(x*.98,.28,.78),Vector3(x*.60,.88,.08),.075,white,14)
  cyl_between(root,"BrakePipe_%s"%side,Vector3(x*1.23,.30,-.92),Vector3(x*1.23,.30,.92),.026,hose,10)
 # central traction / brake actuator, kept behind the side frame.
 box(root,"CenterActuator",Vector3(.46,.26,.74),Vector3(0,.60,0),white)
 cyl(root,"CenterRod",.065,.92,Vector3(0,.42,0),steel,14)
 # Four small fastener bosses, not a dense cut-geometry grille.
 for z in [-.92,.92]:
  for side in [-1,1]:
   cyl(root,"Fastener_%s_%s"%[side,z],.035,.08,Vector3(side*1.20,.79,z),steel,10)

func own_tree(n:Node, owner:Node) -> void:
 for c in n.get_children():
  c.owner=owner
  own_tree(c,owner)

func _initialize():
 var scene:=load(SRC) as PackedScene
 if scene==null:
  push_error("missing source scene")
  quit(1)
  return
 var root:=scene.instantiate() as Node3D
 add_bogie_detail(root.find_child("bogey_A",true,false),"A")
 add_bogie_detail(root.find_child("bogey_B",true,false),"B")
 own_tree(root,root)
 var packed:=PackedScene.new()
 var err:=packed.pack(root)
 if err!=OK:
  push_error("pack failed: "+error_string(err)); quit(1); return
 err=ResourceSaver.save(packed,OUT,ResourceSaver.FLAG_COMPRESS)
 print("saved ",OUT," err=",err)
 root.free()
 quit(0)





