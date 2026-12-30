extends Node3D
var tip:=Vector3.ZERO
var amount:=0.0
var direction:=1
var target:Node3D
var offset:=0.0
var rods:Array[MeshInstance3D]=[]
var collar:MeshInstance3D
func setup(end:int)->void:
    direction=end
    var black:=StandardMaterial3D.new()
    black.albedo_color=Color("231f1d")
    black.roughness=.82
    var material:=StandardMaterial3D.new()
    material.albedo_color=Color("725e45")
    material.metallic=.66
    for i in 13:
        var mesh:=CylinderMesh.new()
        mesh.radial_segments=8
        mesh.rings=0
        mesh.top_radius=.028 if i<12 else .05
        mesh.bottom_radius=mesh.top_radius
        mesh.height=1
        mesh.material=black if i<12 else material
        var piece:=MeshInstance3D.new()
        piece.mesh=mesh
        add_child(piece)
        if i<12:rods.append(piece)
        else:collar=piece

func fit(piece:MeshInstance3D,a:Vector3,b:Vector3)->void:
    var y:=(b-a).normalized()
    var x:=y.cross(Vector3.RIGHT).normalized()
    if x.length_squared()<.1:x=y.cross(Vector3.UP).normalized()
    piece.transform=Transform3D(Basis(x,y*(a.distance_to(b)+.005),x.cross(y)),(a+b)*.5)

func _process(delta:float)->void:
    var paired:=is_instance_valid(target) and target.is_inside_tree() and not target.is_queued_for_deletion()
    var old:=amount
    amount=move_toward(amount,1.0 if paired else 0.0,delta*2)
    if old==0 and amount==0 and tip!=Vector3.ZERO:return
    var start:=Vector3(direction*.47,.938,direction*11.82)
    var loose:=Vector3(direction*.33,.288,direction*12.065)
    var aligned:=Vector3(direction*.47,.55,direction*12.425)
    if paired:
        var anchor:=to_local(target.to_global(Vector3(-direction*.47,.938,-direction*offset)))
        aligned=(start+anchor)*.5-Vector3.UP*.419
    tip=loose.lerp(aligned,smoothstep(0.,1.,amount))
    var last:=start
    for i in 12:
        var t:=(i+1)/12.0
        var p:=start.lerp(tip,t)+Vector3(0,-.097,direction*.066)*sin(t*PI)
        fit(rods[i],last,p)
        if i==11:fit(collar,p+(last-p).normalized()*.065,p)
        last=p
